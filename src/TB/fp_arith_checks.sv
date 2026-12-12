`timescale 1ns/1ns
// Stream independent vectors through the standalone pipeline. Check numerical
// results, metadata and the exact four-edge delay even across reset.
module fp_arith_checks import cpu_pkg::*; (input bit clk, output bit done, output int count);
    localparam fp_op_t OPS[9] = '{FP_ADD, FP_SUB, FP_MUL, FP_MADD, FP_MSUB, FP_NMSUB, FP_NMADD,
                                  FP_TO_INT, FP_FROM_INT};
    logic [3:0] operation;
    logic reset, issue, ready;
    logic [31:0] b, c;
    xword_t a, result;
    logic [2:0] rm;
    logic [4:0] flags;
    reg_tag_t rd;
    logic [63:0] pc;
    logic unused_busy, unused_dependency;
    int issued;
    fp_arith dut (.clk, .reset, .issue, .op(OPS[operation]), .a, .b, .c, .rm,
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
        if (!$value$plusargs("vectors=%s", path) || !$value$plusargs("count=%d", total) || total <= 0)
            $fatal(1, "Use uv run sim RV64F to supply the reference vectors");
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
                expected[issued % 4] = {OPS[operation] != FP_TO_INT, value, exceptions};
            end
            @(negedge clk);
        end
        if (ready || count != total) $fatal(1, "Incorrect result count %0d", count);
        $fclose(file);
        done = 1;
    end
endmodule
