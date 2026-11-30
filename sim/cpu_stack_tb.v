`timescale 1ns / 1ps

module cpu_stack_tb;

    parameter CLK_PERIOD = 10;
    parameter N_INSTR    = 10;

    localparam IDLE = 4'b0000;      // same code as in control_unit.v

    // signals
    reg         clk;
    reg         rst_n;
    reg         cpu_en;

    wire [11:0] mem_addr;
    wire [7:0]  mem_rdata;
    wire [11:0] pc;
    wire [11:0] i_reg;
    wire [15:0] ir;
    wire [3:0]  state;

    // sprite engine outputs of the cpu (not used in this tb)
    wire        se_start_draw;
    wire        se_start_clear;
    wire [7:0]  se_x;
    wire [7:0]  se_y;
    wire [3:0]  se_n;

    integer errors = 0;
    integer checks = 0;
    integer k;
    integer wait_clocks;

    // expected values, typed by hand from mem/test_stack.hex
    reg [15:0] exp_ir [0:N_INSTR-1];        // the instructions in the order they should run
    reg [11:0] exp_pc_after [0:N_INSTR-1];  // PC once each one has finished
    reg [3:0]  exp_sp [0:N_INSTR-1];        // stack depth once each one has finished

    // dut and mem
    cpu dut (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_en(cpu_en),
        .mem_rdata(mem_rdata),
        .se_busy(1'b0),               // no sprite engine: never busy
        .se_collision(1'b0),
        .se_start_draw(se_start_draw),
        .se_start_clear(se_start_clear),
        .se_x(se_x),
        .se_y(se_y),
        .se_n(se_n),
        .mem_addr(mem_addr),
        .pc(pc),
        .i_reg(i_reg),
        .ir(ir),
        .state(state)
    );

    chip8_mem #(.INIT_FILE("testfiles/test_stack.hex")) mem (
        .clk(clk),
        .addr(mem_addr),
        .write_en(1'b0),              // no writes yet
        .data_in(8'h00),
        .data_out(mem_rdata)
    );

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    // waveform dump
    initial begin
        $dumpfile("cpu_stack_tb.vcd");
        $dumpvars(0, cpu_stack_tb);
        $timeformat(-9, 0, " ns", 0);
    end

    // expected values
    initial begin
        exp_ir[0] = 16'h2210;  exp_pc_after[0] = 12'h210;  exp_sp[0] = 4'd1;   // call 210: push 202
        exp_ir[1] = 16'h6001;  exp_pc_after[1] = 12'h212;  exp_sp[1] = 4'd1;   // V0 = 01
        exp_ir[2] = 16'h2220;  exp_pc_after[2] = 12'h220;  exp_sp[2] = 4'd2;   // call 220: push 214
        exp_ir[3] = 16'h6304;  exp_pc_after[3] = 12'h222;  exp_sp[3] = 4'd2;   // V3 = 04
        exp_ir[4] = 16'h00EE;  exp_pc_after[4] = 12'h214;  exp_sp[4] = 4'd1;   // return to 214
        exp_ir[5] = 16'h6203;  exp_pc_after[5] = 12'h216;  exp_sp[5] = 4'd1;   // V2 = 03
        exp_ir[6] = 16'h00EE;  exp_pc_after[6] = 12'h202;  exp_sp[6] = 4'd0;   // return to 202
        exp_ir[7] = 16'h6102;  exp_pc_after[7] = 12'h204;  exp_sp[7] = 4'd0;   // V1 = 02
        exp_ir[8] = 16'h1204;  exp_pc_after[8] = 12'h204;  exp_sp[8] = 4'd0;   // jump to self
        exp_ir[9] = 16'h1204;  exp_pc_after[9] = 12'h204;  exp_sp[9] = 4'd0;
    end

    // helper functions
    task step;
        begin
            @(negedge clk);
        end
    endtask

    task check_value;                // compare one 16 bit value count errors
        input [8*12:1] what;
        input [15:0]   got;
        input [15:0]   expected;
        begin
            checks = checks + 1;
            if (got !== expected) begin
                errors = errors + 1;
                $display("  FAIL @ %0t: %0s expected %h, got %h", $time, what, expected, got);
            end
        end
    endtask

    // test
    initial begin
        rst_n  = 0;
        cpu_en = 0;
        step; step;
        rst_n = 1;
        step;

        // test 1: run the program, check the order, the return addresses and the stack depth
        $display("Test 1: run the call / return program");
        for (k = 0; k < N_INSTR; k = k + 1) begin
            cpu_en = 1;
            step;
            cpu_en = 0;

            // wait until the instruction is finished: back in IDLE
            step;
            wait_clocks = 0;
            while (state !== IDLE && wait_clocks < 20) begin
                step;
                wait_clocks = wait_clocks + 1;
            end
            $display("  #%0d  IR=%h  PC now %h  SP=%0d", k + 1, ir, pc, dut.stack_sp);
            check_value("IR", ir, exp_ir[k]);
            check_value("PC after", {4'h0, pc}, {4'h0, exp_pc_after[k]});
            check_value("SP", {12'h000, dut.stack_sp}, {12'h000, exp_sp[k]});
        end

        // test 2: every instruction in the subroutines and after the returns ran
        $display("Test 2: check registers");
        check_value("V0", {8'h00, dut.rf.v[0]}, 16'h0001);
        check_value("V1", {8'h00, dut.rf.v[1]}, 16'h0002);
        check_value("V2", {8'h00, dut.rf.v[2]}, 16'h0003);
        check_value("V3", {8'h00, dut.rf.v[3]}, 16'h0004);

        $display("");
        if (errors == 0)
            $display("PASS: all %0d checks passed", checks);
        else
            $display("FAIL: %0d of %0d checks failed", errors, checks);
        $finish;
    end

endmodule