// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Stream independent vectors through the standalone pipeline. Check numerical
// results, metadata and the exact four-edge delay even across reset.
module fp_arith_checks import cpu_pkg::*; #(parameter bit DOUBLE = 0) (input bit clk, output bit done, output int count);
    localparam fp_op_t OPS[10] = '{FP_ADD, FP_SUB, FP_MUL, FP_MADD, FP_MSUB, FP_NMSUB, FP_NMADD,
                                  FP_TO_INT, FP_FROM_INT, FP_CVT};
    logic [3:0] operation;
    logic reset, issue, ready, iterative_request, iterative_ready, sqrt_op;
    fp_op_t op;
    logic dbl;
    xword_t b, c;
    xword_t a, result;
    logic [2:0] rm;
    logic [4:0] flags;
    reg_tag_t rd;
    logic [63:0] pc;
    logic unused_busy, unused_dependency;
    int issued;
    assign op = iterative_request ? (sqrt_op ? FP_SQRT : FP_DIV) : OPS[operation];
    assign dbl = op == FP_CVT ? b[0] : DOUBLE;
    fp_arith dut (.clk, .reset, .issue, .iterative_request, .iterative_ready, .op, .dbl, .a, .b, .c, .rm,
                .rd(issued[4:0]), .rs1('0), .rs2(b[4:0]), .rs3('0), .pc(64'(issued)),
                .busy(unused_busy), .dependency(unused_dependency),
                .done(ready), .result_rd(rd), .result_pc(pc), .result, .flags);

    typedef struct packed {logic fp; xword_t value; logic [4:0] flags;} answer_t;
    answer_t expected[4];
    string path;
    int file, total;
    initial begin
        xword_t value;
        logic [4:0] exceptions;
        reset = 1;
        issue = 0;
        iterative_request = 0;
        if (!$value$plusargs("vectors=%s", path) || !$value$plusargs("count=%d", total) || total <= 0)
            $fatal(1, "Use uv run sim RV64F or RV64D to supply the reference vectors");
        file = $fopen(path, "r");
        if (file == 0) $fatal(1, "Cannot open %s", path);
        @(negedge clk);
        // Cancel all four occupied stages, then start a fresh, uninterrupted stream.
        reset = 0;
        issue = 1;
        repeat (4) @(negedge clk);
        reset = 1;
        issue = 0;
        @(negedge clk);
        reset = 0;
        for (issued = 0; issued < total + 4; issued++) begin
            if (ready !== (issued >= 4)) $fatal(1, "Bad FP valid at cycle %0d", issued);
            if (ready) begin
                if ({rd.fp, result, flags} !== expected[count % 4] || pc !== 64'(count) || rd.index !== count[4:0])
                    $fatal(1, "Vector %0d: result=%h flags=%h expected=%h/%h pc=%h rd=%d",
                           count, result, flags, expected[count % 4].value, expected[count % 4].flags, pc, rd);
                count++;
            end
            issue = issued < total;
            if (issue) begin
                if ($fscanf(file, "%h %h %h %h %h %h %h", a, b, c, operation, rm, value, exceptions) != 7)
                    $fatal(1, "Truncated vector file at %0d", issued);
                if (!(OPS[operation] == FP_CVT ? b[0] : DOUBLE) && OPS[operation] != FP_TO_INT) value = box_s(value[31:0]);
                expected[issued % 4] = {OPS[operation] != FP_TO_INT, value, exceptions};
            end
            @(negedge clk);
        end
        if (ready || count != total) $fatal(1, "Incorrect result count %0d", count);
        $fclose(file);

        if (!$value$plusargs("iterative=%s", path) ||
            !$value$plusargs("iterative_count=%d", total) || total <= 0)
            $fatal(1, "Missing divide/square-root reference vectors");
        file = $fopen(path, "r");
        if (file == 0) $fatal(1, "Cannot open %s", path);
        for (issued = 0; issued < total; issued++) begin
            if ($fscanf(file, "%h %h %h %h %h %h", a, b, sqrt_op, rm, value, exceptions) != 6)
                $fatal(1, "Truncated iterative vector file at %0d", issued);
            if (!DOUBLE) value = box_s(value[31:0]);
            iterative_request = 1;
            // Capture, up to 23/52 subnormal shifts, setup, 26/55 result bits.
            repeat (DOUBLE ? 109 : 51) begin
                @(negedge clk);
                if (ready) $fatal(1, "Unexpected result before issue");
                if (iterative_ready) break;
            end
            if (!iterative_ready) $fatal(1, "Iterative timeout at %0d", issued);
            issue = 1;
            repeat (4) begin
                if (ready) $fatal(1, "Early iterative completion");
                @(negedge clk);
                issue = 0;
                iterative_request = 0;
            end
            if (!ready || !rd.fp || rd.index !== issued[4:0] || pc !== 64'(issued) ||
                {result, flags} !== {value, exceptions})
                $fatal(1, "sqrt=%b a=%h b=%h rm=%d got %h/%h expected %h/%h",
                       sqrt_op, a, b, rm, result, flags, value, exceptions);
            count++;
        end
        $fclose(file);
        @(negedge clk);
        if (ready || iterative_ready) $fatal(1, "Duplicate iterative completion");
        done = 1;
    end
endmodule
