// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module csr_unit import cpu_pkg::*; #(parameter xword_t HART_ID = '0) (
    input logic clk, reset, accept, fp_write,
    input logic [4:0] fp_flags,
    output funct3_t frm,
    output logic fp_enabled,
    input privilege_mode_t privilege,
    output supervisor_traps_t supervisor_traps,
    input mode_action_t mode_action,
    input xword_t trap_pc, trap_cause, trap_value,
    output privilege_mode_t target_mode,
    output xword_t target_pc,
    input logic [11:0] addr,
    input csr_op_t op,
    input logic read_intent, write_intent,
    input xword_t operand,
    output xword_t old_value,
    output logic illegal,
    output logic irq_pending,
    output logic [3:0] irq_code,
    input irq_inputs_t irq
);
    // SIE/SPIE/SPP are shared with sstatus. MIE/MPIE/MPP are machine-only.
    localparam xword_t FS_MASK = 64'h6000;
    localparam xword_t SSTATUS_MASK = 64'h122 | FS_MASK;
    localparam xword_t MSTATUS_MASK = SSTATUS_MASK | 64'h1888 | (64'h7 << 20);
    localparam xword_t UXL64 = 64'd2 << 32, SXL64 = 64'd2 << 34;
    localparam xword_t SSIP = 64'd1 << 1;
    localparam xword_t S_IRQS = 64'h222, M_IRQS = 64'h888;
    // Misaligned accesses, access faults, illegal instruction, breakpoint and U/S ECALL.
    localparam xword_t DELEG_EXCEPTIONS = 64'h3ff;

    xword_t status, medeleg, mideleg, mie, mip;
    xword_t mtvec, mscratch, mepc, mcause, mtval;
    xword_t stvec, sscratch, sepc, scause, stval;
    xword_t visible, candidate, next_status;
    logic present;
    logic [7:0] fcsr;
    assign frm = fcsr[7:5];
    xword_t dirty_summary;
    assign fp_enabled = status[14:13] != 0;
    // M bypasses these controls. U is restricted by the usual privilege checks.
    assign supervisor_traps = privilege == PRIV_S ? status[22:20] : '0;
    assign dirty_summary = status[14:13] == 2'b11 ? 64'd1 << 63 : '0;

    xword_t pending, enabled, machine_irqs, supervisor_irqs, eligible;
    always_comb begin
        pending = mip;
        pending[11] = irq.machine_external;
        pending[7] = irq.machine_timer;
        pending[3] = irq.machine_software;
        pending[9] = mip[9] || irq.supervisor_external;
        pending[5] = mip[5] || irq.supervisor_timer;
    end
    assign enabled = pending & mie;
    assign machine_irqs = (privilege != PRIV_M || status[3]) ? enabled & ~mideleg : '0;
    assign supervisor_irqs = (privilege == PRIV_U || (privilege == PRIV_S && status[1]))
                             ? enabled & mideleg : '0;
    assign eligible = (|machine_irqs) ? machine_irqs : supervisor_irqs;
    assign irq_pending = |eligible;
    always_comb begin
        if (eligible[11]) irq_code = 11;
        else if (eligible[3]) irq_code = 3;
        else if (eligible[7]) irq_code = 7;
        else if (eligible[9]) irq_code = 9;
        else if (eligible[1]) irq_code = 1;
        else irq_code = 5;
    end

    always_comb begin
        present = 1'b1;
        case (addr)
            CSR_FFLAGS, CSR_FRM, CSR_FCSR: begin
                present = fp_enabled;
                case (addr)
                    CSR_FFLAGS: visible = xword_t'(fcsr[4:0]);
                    CSR_FRM:    visible = xword_t'(fcsr[7:5]);
                    default:    visible = xword_t'(fcsr);
                endcase
            end
            CSR_MSTATUS:  visible = status | UXL64 | SXL64 | dirty_summary;
            CSR_SSTATUS:  visible = (status & SSTATUS_MASK) | UXL64 | dirty_summary;
            CSR_MEDELEG:  visible = medeleg;
            CSR_MIDELEG:  visible = mideleg;
            CSR_MIE:      visible = mie;
            CSR_SIE:      visible = mie & mideleg;
            CSR_MIP:      visible = pending;
            CSR_SIP:      visible = pending & mideleg;
            CSR_MTVEC:    visible = mtvec;
            CSR_STVEC:    visible = stvec;
            CSR_MSCRATCH: visible = mscratch;
            CSR_SSCRATCH: visible = sscratch;
            CSR_MEPC:     visible = mepc;
            CSR_SEPC:     visible = sepc;
            CSR_MCAUSE:   visible = mcause;
            CSR_SCAUSE:   visible = scause;
            CSR_MTVAL:    visible = mtval;
            CSR_STVAL:    visible = stval;
            CSR_MHARTID:  visible = HART_ID;
            CSR_MISA, CSR_MCOUNTEREN, CSR_MENVCFG,
            CSR_SCOUNTEREN, CSR_SENVCFG: visible = '0;
            CSR_SATP: begin
                visible = '0; // Bare addressing has no writable fields.
                present = !supervisor_traps.tvm;
            end
            default: begin
                present = 1'b0;
                visible = '0;
            end
        endcase
    end

    assign illegal = !present || op == CSR_RESERVED ||
                     !(privilege inside {PRIV_M, PRIV_S, PRIV_U}) ||
                     privilege < addr[9:8] || (write_intent && addr[11:10] == 2'b11);
    assign old_value = read_intent && !illegal ? visible : '0;

    // External levels affect readback. Only stored pending bits participate in RMW.
    xword_t rmw_base;
    assign rmw_base = addr == CSR_MIP ? mip : visible;
    always_comb begin
        case (op)
            CSR_SET:   candidate = rmw_base | operand;
            CSR_CLEAR: candidate = rmw_base & ~operand;
            default:   candidate = operand;
        endcase
        next_status = candidate & MSTATUS_MASK;
        if (candidate[12:11] == 2'b10) next_status[12:11] = status[12:11];
    end

    function automatic logic legal_mcause(input xword_t value);
        if (value[63]) return value[62:0] inside {1, 3, 5, 7, 9, 11};
        return value inside {0, 2, 3, 4, 6, 8, 9, 11};
    endfunction

    // Reserved modes select Direct while preserving the supplied base.
    xword_t next_vector, trap_vector;
    assign next_vector = {candidate[63:2], 1'b0, candidate[1:0] == 2'b01};

    // A trap originating in M always stays in M, regardless of delegation.
    logic trap_to_s;
    assign trap_to_s = privilege != PRIV_M &&
                       (trap_cause[63] ? mideleg[trap_cause[5:0]] : medeleg[trap_cause[5:0]]);
    assign trap_vector = trap_to_s ? stvec : mtvec;
    always_comb begin
        target_mode = privilege;
        target_pc = '0;
        case (mode_action)
            MODE_TRAP: begin
                target_mode = trap_to_s ? PRIV_S : PRIV_M;
                // Only interrupts use the four-byte slots in a vectored table.
                target_pc = {trap_vector[63:2], 2'b00};
                if (trap_cause[63] && trap_vector[1:0] == 2'b01)
                    target_pc = target_pc + (xword_t'(trap_cause[3:0]) << 2);
            end
            MODE_MRET: begin
                target_mode = privilege_mode_t'(status[12:11]);
                target_pc = mepc;
            end
            MODE_SRET: begin
                target_mode = status[8] ? PRIV_S : PRIV_U;
                target_pc = sepc;
            end
            default: ;
        endcase
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            status <= '0;
            fcsr <= '0;
            medeleg <= '0;
            mideleg <= '0;
            mie <= '0;
            mip <= '0;
            mtvec <= '0;
            stvec <= '0;
            mscratch <= '0;
            sscratch <= '0;
            mepc <= '0;
            sepc <= '0;
            mcause <= '0;
            scause <= '0;
            mtval <= '0;
            stval <= '0;
        end else if (mode_action == MODE_TRAP) begin
            if (trap_to_s) begin
                sepc <= trap_pc & ~64'd1;
                scause <= trap_cause;
                stval <= trap_value;
                status[8] <= privilege == PRIV_S; // SPP
                status[5] <= status[1];           // SPIE <- SIE
                status[1] <= 1'b0;
            end else begin
                mepc <= trap_pc & ~64'd1;
                mcause <= trap_cause;
                mtval <= trap_value;
                status[12:11] <= privilege;       // MPP
                status[7] <= status[3];           // MPIE <- MIE
                status[3] <= 1'b0;
            end
        end else if (mode_action == MODE_MRET) begin
            status[12:11] <= PRIV_U;
            status[3] <= status[7];
            status[7] <= 1'b1;
        end else if (mode_action == MODE_SRET) begin
            status[8] <= 1'b0;
            status[1] <= status[5];
            status[5] <= 1'b1;
        end else if (fp_write) begin
            // Older arithmetic drains before any explicit CSR write reaches this point.
            fcsr[4:0] <= fcsr[4:0] | fp_flags;
            status[14:13] <= 2'b11;
        end else if (accept && write_intent && !illegal) begin
            case (addr)
                CSR_FFLAGS, CSR_FRM, CSR_FCSR: begin
                    status[14:13] <= 2'b11;
                    case (addr)
                        CSR_FFLAGS: fcsr[4:0] <= candidate[4:0];
                        CSR_FRM:    fcsr[7:5] <= candidate[2:0];
                        default:    fcsr <= candidate[7:0];
                    endcase
                end
                CSR_MSTATUS:  status <= next_status;
                CSR_SSTATUS:  status <= (status & ~SSTATUS_MASK) | (candidate & SSTATUS_MASK);
                CSR_MEDELEG:  medeleg <= candidate & DELEG_EXCEPTIONS;
                CSR_MIDELEG:  mideleg <= candidate & S_IRQS;
                CSR_MIE:      mie <= candidate & (M_IRQS | S_IRQS);
                CSR_SIE:      mie <= (mie & ~mideleg) | (candidate & mideleg);
                CSR_MIP:      mip <= candidate & S_IRQS;
                CSR_SIP:      mip <= (mip & ~(mideleg & SSIP)) | (candidate & mideleg & SSIP);
                CSR_MTVEC:    mtvec <= next_vector;
                CSR_STVEC:    stvec <= next_vector;
                CSR_MSCRATCH: mscratch <= candidate;
                CSR_SSCRATCH: sscratch <= candidate;
                CSR_MEPC:     mepc <= {candidate[63:1], 1'b0};
                CSR_SEPC:     sepc <= {candidate[63:1], 1'b0};
                CSR_MCAUSE:   if (legal_mcause(candidate)) mcause <= candidate;
                CSR_SCAUSE:   if (candidate[62:5] == 0) scause <= candidate;
                CSR_MTVAL:    mtval <= candidate;
                CSR_STVAL:    stval <= candidate;
                default: ; // Fixed-value registers have no storage.
            endcase
        end
    end
endmodule
