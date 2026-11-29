`timescale 1ns / 1ps

module control_unit_tb;

    `include "cpu_defs.vh"

    parameter CLK_PERIOD = 10;

    localparam IDLE    = 4'b0000;
    localparam FETCH1  = 4'b0001;
    localparam FETCH2  = 4'b0010;
    localparam FETCH3  = 4'b0011;
    localparam EXECUTE   = 4'b0100;
    localparam DRAW_WAIT = 4'b0110;

    reg clk;
    reg rst_n;
    reg cpu_en;
    reg [15:0] ir;
    reg se_busy;                                // driven by the tb, pretends to be the sprite engine
    reg vx_eq_nn;                               // driven by the tb, pretends to be the comparators in cpu.v
    reg vx_eq_vy;

    wire [3:0] state;
    wire mem_addr_sel;
    wire ir_hi_ld;
    wire ir_lo_ld;
    wire [2:0] pc_sel;
    wire reg_write_en;
    wire [2:0] reg_wsel;
    wire [1:0] i_sel;
    wire se_start_draw;
    wire se_start_clear;
    wire vf_write_en;

    control_unit dut (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_en(cpu_en),
        .state(state),
        .mem_addr_sel(mem_addr_sel),
        .ir_hi_ld(ir_hi_ld),
        .ir_lo_ld(ir_lo_ld),
        .pc_sel(pc_sel),
        .ir(ir),
        .reg_write_en(reg_write_en),
        .reg_wsel(reg_wsel),
        .i_sel(i_sel),
        .se_busy(se_busy),
        .se_start_draw(se_start_draw),
        .se_start_clear(se_start_clear),
        .vf_write_en(vf_write_en),
        .vx_eq_nn(vx_eq_nn),
        .vx_eq_vy(vx_eq_vy)
    );

    integer errors = 0;
    integer checks = 0;

    // Clock generation
    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    // waveform dump
    initial begin
        $dumpfile("control_unit_tb.vcd");
        $dumpvars(0, control_unit_tb);
        $timeformat(-9, 0, " ns", 0);
    end

    // helper functions

    task step;
        begin
            @(negedge clk);
        end
    endtask

    function [8*7:1] name;                      // turn a state code into a readable name for messages.
        input [3:0] s;
        begin
            case (s)
                IDLE:    name = "IDLE";
                FETCH1:  name = "FETCH1";
                FETCH2:  name = "FETCH2";
                FETCH3:  name = "FETCH3";
                EXECUTE: name = "EXECUTE";
                DRAW_WAIT: name = "DRAW_W";
                default: name = "???";
            endcase
        end
    endfunction

    task check;                                 // compare the state and all control signals with expected values.
        input [3:0] exp_state;
        input       exp_sel;
        input       exp_hi;
        input       exp_lo;
        input [2:0] exp_pc;
        input       exp_rwe;                    // expected reg_write_en
        input [2:0] exp_rwsel;                  // expected reg_wsel
        input [1:0] exp_isel;                   // expected i_sel
        input       exp_sd;                     // expected se_start_draw
        input       exp_sc;                     // expected se_start_clear
        input       exp_vfwe;                   // expected vf_write_en
        begin
            checks = checks + 1;
            if (state        !== exp_state ||
                mem_addr_sel !== exp_sel   ||
                ir_hi_ld     !== exp_hi    ||
                ir_lo_ld     !== exp_lo    ||
                pc_sel       !== exp_pc    ||
                reg_write_en !== exp_rwe   ||
                reg_wsel     !== exp_rwsel ||
                i_sel        !== exp_isel  ||
                se_start_draw  !== exp_sd  ||
                se_start_clear !== exp_sc  ||
                vf_write_en    !== exp_vfwe) begin
                errors = errors + 1;
                $display("  FAIL @ %0t: expected %-7s sel=%b hi=%b lo=%b pc_sel=%0d rwe=%b rwsel=%0d isel=%0d sd=%b sc=%b vfwe=%b",
                         $time, name(exp_state), exp_sel, exp_hi, exp_lo, exp_pc, exp_rwe, exp_rwsel, exp_isel, exp_sd, exp_sc, exp_vfwe);
                $display("                       got %-7s sel=%b hi=%b lo=%b pc_sel=%0d rwe=%b rwsel=%0d isel=%0d sd=%b sc=%b vfwe=%b",
                         name(state), mem_addr_sel, ir_hi_ld, ir_lo_ld, pc_sel, reg_write_en, reg_wsel, i_sel, se_start_draw, se_start_clear, vf_write_en);
            end
        end
    endtask

    // Pulse cpu_en for exactly one clock, then check a whole fetch.
    // the exp_exec_ inputs are what EXECUTE should output for the current ir.
    // only for instructions that go straight back to IDLE (not 00E0 / DXYN).
    task run_one_instruction;
        input [2:0] exp_exec_pc;
        input       exp_exec_rwe;
        input [2:0] exp_exec_rwsel;
        input [1:0] exp_exec_isel;
        begin
            cpu_en = 1;
            step;  cpu_en = 0;
            check(FETCH1,  0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
            step;  check(FETCH2,  1, 1, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
            step;  check(FETCH3,  0, 0, 1, PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
            step;  check(EXECUTE, 0, 0, 0, exp_exec_pc, exp_exec_rwe, exp_exec_rwsel, exp_exec_isel, 0, 0, 0);
            step;  check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        end
    endtask

    // run a draw (DXYN) or clear (00E0): EXECUTE sends the start pulse, then the
    // tb holds se_busy high for busy_clocks clocks, like the sprite engine does.
    // when busy drops, a draw writes VF (collision) and a clear does not.
    task run_draw_instruction;
        input       is_clear;                   // 1 = 00E0, 0 = DXYN
        input integer busy_clocks;
        integer b;
        begin
            cpu_en = 1;
            step;  cpu_en = 0;
                   check(FETCH1,    0, 0, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0, 0);
            step;  check(FETCH2,    1, 1, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0, 0);
            step;  check(FETCH3,    0, 0, 1, PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
            step;  check(EXECUTE,   0, 0, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, !is_clear, is_clear, 0);
            se_busy = 1;                        // the engine is busy from the next clock
            for (b = 0; b < busy_clocks; b = b + 1) begin
                step;  check(DRAW_WAIT, 0, 0, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0, 0);
            end
            se_busy = 0;                        // engine done: still in DRAW_WAIT for one clock
            #1;    check(DRAW_WAIT, 0, 0, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0, !is_clear);
            step;  check(IDLE,      0, 0, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        end
    endtask

    // test sequence
    initial begin
        rst_n  = 0;
        cpu_en = 0;
        ir     = 16'h0000;
        se_busy = 0;
        vx_eq_nn = 0;
        vx_eq_vy = 0;

        // test 1: reset puts the FSM in IDLE with all outputs off
        $display("Test 1: reset");
        step; step;
        check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        rst_n = 1;

        // test 2: with cpu_en low, the FSM stays in IDLE
        $display("Test 2: stay in IDLE while cpu_en = 0");
        step; check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        step; check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        step; check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);

        // test 3: one cpu_en pulse runs exactly one fetch
        $display("Test 3: one instruction");
        run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD);

        // test 4: afterwards it stays in IDLE
        $display("Test 4: stay in IDLE after EXECUTE");
        step; check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        step; check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);

        // test 5: a second pulse repeats the same sequence
        $display("Test 5: second instruction");
        run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD);

        // test 6: cpu_en arriving in the middle of a fetch is ignored
        $display("Test 6: cpu_en during FETCH2 is ignored");
        cpu_en = 1;
        step;  cpu_en = 0;           check(FETCH1,  0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        step;  cpu_en = 1;           check(FETCH2,  1, 1, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        step;  cpu_en = 0;           check(FETCH3,  0, 0, 1, PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        step;                        check(EXECUTE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        step;                        check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        step;                        check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);

        // test 7: reset in the middle of a fetch returns to IDLE at once
        $display("Test 7: reset during FETCH2");
        cpu_en = 1;
        step;  cpu_en = 0;           check(FETCH1,  0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        step;                        check(FETCH2,  1, 1, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        rst_n = 0;
        step;                        check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);
        rst_n = 1;
        step;                        check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0);

        // test 8: and it still works normally after that reset
        $display("Test 8: instruction after mid-fetch reset");
        run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD);

        // test 9: a jump (1NNN) selects NNN in EXECUTE
        $display("Test 9: 1NNN jump selects PC_NNN");
        ir = 16'h1234;  run_one_instruction(PC_NNN, 0, REG_SRC_NN, I_HOLD);
        ir = 16'h1FFF;  run_one_instruction(PC_NNN, 0, REG_SRC_NN, I_HOLD);    // highest jump address
        ir = 16'h1000;  run_one_instruction(PC_NNN, 0, REG_SRC_NN, I_HOLD);    // lowest jump address

        // test 10: other opcodes do NOT jump
        $display("Test 10: non-jump opcodes hold PC");
        ir = 16'h6123;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD);    // 6XNN: writes VX
        ir = 16'h7001;  run_one_instruction(PC_HOLD, 1, REG_SRC_ADD, I_HOLD);   // ends in 1, but is not a jump (7XNN: writes VX)
        ir = 16'h2345;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD);   // call: not implemented yet
        ir = 16'h00E0;  run_draw_instruction(1, 3);                       // 00E0: clear, no jump
        ir = 16'hF155;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD);

        // test 11: 6XNN and 7XNN write VX, other opcodes do not write a register
        $display("Test 11: register writes (6XNN, 7XNN)");
        ir = 16'h6000;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD);    // V0 = 00
        ir = 16'h6FFF;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD);    // VF = FF
        ir = 16'h7A05;  run_one_instruction(PC_HOLD, 1, REG_SRC_ADD, I_HOLD);   // VA = VA + 05
        ir = 16'h7FFF;  run_one_instruction(PC_HOLD, 1, REG_SRC_ADD, I_HOLD);   // VF = VF + FF
        ir = 16'h1600;  run_one_instruction(PC_NNN,  0, REG_SRC_NN, I_HOLD);    // jump: 6 is not the first digit
        ir = 16'h8124;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD);    // 8XY4: not implemented yet
        ir = 16'hA123;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_NNN);     // ANNN: sets I, no register write

        // test 12: ANNN loads I with NNN, other opcodes leave I alone
        $display("Test 12: ANNN selects I_NNN");
        ir = 16'hA050;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_NNN);     // I = font "0"
        ir = 16'hAFFF;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_NNN);     // highest address
        ir = 16'hA000;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_NNN);     // lowest address
        ir = 16'h1A00;  run_one_instruction(PC_NNN,  0, REG_SRC_NN, I_HOLD);    // jump: A is not the first digit
        ir = 16'h6A00;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD);    // 6XNN: writes VA, not I
        ir = 16'hD015;  run_draw_instruction(0, 3);                       // DXYN: draws, does not change I

        // test 13: drawing and clearing with the sprite engine handshake
        $display("Test 13: 00E0 and DXYN wait for the sprite engine");
        ir = 16'hD015;  run_draw_instruction(0, 1);       // short draw
        ir = 16'hD123;  run_draw_instruction(0, 10);      // longer draw: VF written only at the end
        ir = 16'h00E0;  run_draw_instruction(1, 5);       // clear: no VF write
        ir = 16'h00EE;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD);  // 00EE: not a clear
        ir = 16'h00E1;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD);  // only exactly 00E0 clears

        // test 14: skips - 3XNN / 4XNN look at vx_eq_nn, 5XY0 / 9XY0 look at vx_eq_vy
        //          a skip is PC_PLUS2 in EXECUTE, no skip is PC_HOLD
        $display("Test 14: skips 3XNN, 4XNN, 5XY0, 9XY0");
        vx_eq_nn = 1; vx_eq_vy = 0;                     // VX == NN, VX != VY
        ir = 16'h3123;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD);   // equal: skip
        ir = 16'h4123;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD);   // equal: no skip
        ir = 16'h5120;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD);   // not equal: no skip
        ir = 16'h9120;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD);   // not equal: skip

        vx_eq_nn = 0; vx_eq_vy = 1;                     // VX != NN, VX == VY
        ir = 16'h3123;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD);   // must ignore vx_eq_vy
        ir = 16'h4123;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD);
        ir = 16'h5120;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD);
        ir = 16'h9120;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD);   // must ignore vx_eq_nn

        vx_eq_nn = 0; vx_eq_vy = 0;                     // nothing equal
        ir = 16'h3123;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD);
        ir = 16'h4123;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD);
        ir = 16'h5120;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD);
        ir = 16'h9120;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD);

        vx_eq_nn = 1; vx_eq_vy = 1;                     // everything equal
        ir = 16'h3123;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD);
        ir = 16'h4123;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD);
        ir = 16'h5120;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD);
        ir = 16'h9120;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD);
        ir = 16'h6123;  run_one_instruction(PC_HOLD,  1, REG_SRC_NN, I_HOLD);   // flags set, but not a skip opcode
        ir = 16'h1234;  run_one_instruction(PC_NNN,   0, REG_SRC_NN, I_HOLD);   // jump is not affected by the flags
        vx_eq_nn = 0; vx_eq_vy = 0;

        $display("");
        if (errors == 0)
            $display("PASS: all %0d checks passed", checks);
        else
            $display("FAIL: %0d of %0d checks failed", errors, checks);
        $finish;
    end

endmodule