module tb_smrnmi;
    task automatic run;
        tb.priv.run_case('h144, "mnret", 32'h70200073, tb.priv.MNRET,
                         64'h8, tb.priv.INITIAL_MEMORY);
    endtask
endmodule
