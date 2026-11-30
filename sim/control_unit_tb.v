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
    localparam MEM       = 4'b0101;
    localparam MEM_LOAD  = 4'b1010;
    localparam KEY_WAIT    = 4'b1000;
    localparam KEY_RELEASE = 4'b1001;

    reg clk;
    reg rst_n;
    reg cpu_en;
    reg [15:0] ir;
    reg se_busy;                                // driven by the tb, pretends to be the sprite engine
    reg vx_eq_nn;                               // driven by the tb, pretends to be the comparators in cpu.v
    reg vx_eq_vy;
    reg key_pressed;                            // driven by the tb, pretends to be keys[vx[3:0]] in cpu.v
    reg any_key;                                // driven by the tb, pretends to be |keys in cpu.v
    reg [3:0] mem_cnt;                          // the tb's copy of the counter in cpu.v (see below)

    wire [3:0] state;
    wire [1:0] mem_addr_sel;                    // 2 bits now: MA_PC, MA_PC1, MA_I_CNT
    wire mem_write_en;
    wire mem_wsel;
    wire cnt_clr;
    wire cnt_inc;
    wire reg_idx_cnt;
    wire ir_hi_ld;
    wire ir_lo_ld;
    wire [2:0] pc_sel;
    wire reg_write_en;
    wire [2:0] reg_wsel;
    wire [1:0] i_sel;
    wire se_start_draw;
    wire se_start_clear;
    wire vf_write_en;
    wire stack_push;
    wire stack_pop;
    wire vf_sel;
    wire dt_write_en;
    wire st_write_en;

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
        .vx_eq_vy(vx_eq_vy),
        .key_pressed(key_pressed),
        .any_key(any_key),
        .stack_push(stack_push),
        .stack_pop(stack_pop),
        .vf_sel(vf_sel),
        .dt_write_en(dt_write_en),
        .st_write_en(st_write_en),
        .mem_write_en(mem_write_en),
        .mem_wsel(mem_wsel),
        .cnt_clr(cnt_clr),
        .cnt_inc(cnt_inc),
        .reg_idx_cnt(reg_idx_cnt),
        .mem_cnt(mem_cnt)
    );

    // the counter, copied from cpu.v: the control unit clears it and counts it up,
    // and reads it back through mem_cnt to know when the MEM loop is done
    always @(posedge clk) begin
        if (!rst_n)       mem_cnt <= 4'd0;
        else if (cnt_clr) mem_cnt <= 4'd0;
        else if (cnt_inc) mem_cnt <= mem_cnt + 4'd1;
    end

    reg exp_vf_sel = 0;                         // expected vf_sel, only 1 in EXECUTE of an ALU op that writes VF
    reg exp_dt_we  = 0;                         // expected dt_write_en, only 1 in EXECUTE of FX15
    reg exp_st_we  = 0;                         // expected st_write_en, only 1 in EXECUTE of FX18
    reg exp_mem_we  = 0;                        // expected mem_write_en, only 1 in MEM of FX33 / FX55
    reg exp_mem_wsel = 0;                       // expected mem_wsel, 1 = BCD digit (FX33)
    reg exp_cnt_clr = 0;                        // expected cnt_clr, only 1 in EXECUTE of FX33 / FX55 / FX65
    reg exp_cnt_inc = 0;                        // expected cnt_inc, 1 in the MEM states except on the last byte
    reg exp_reg_idx = 0;                        // expected reg_idx_cnt, 1 = use V[cnt] instead of VX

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
                MEM:     name = "MEM";
                MEM_LOAD: name = "MEM_LD";
                KEY_WAIT: name = "KEY_W";
                KEY_RELEASE: name = "KEY_R";
                default: name = "???";
            endcase
        end
    endfunction

    task check;                                 // compare the state and all control signals with expected values.
        input [3:0] exp_state;
        input [1:0] exp_sel;                    // expected mem_addr_sel
        input       exp_hi;
        input       exp_lo;
        input [2:0] exp_pc;
        input       exp_rwe;                    // expected reg_write_en
        input [2:0] exp_rwsel;                  // expected reg_wsel
        input [1:0] exp_isel;                   // expected i_sel
        input       exp_sd;                     // expected se_start_draw
        input       exp_sc;                     // expected se_start_clear
        input       exp_vfwe;                   // expected vf_write_en
        input       exp_push;                   // expected stack_push
        input       exp_pop;                    // expected stack_pop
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
                vf_write_en    !== exp_vfwe ||
                stack_push     !== exp_push ||
                stack_pop      !== exp_pop  ||
                vf_sel         !== exp_vf_sel ||
                dt_write_en    !== exp_dt_we  ||
                st_write_en    !== exp_st_we  ||
                mem_write_en   !== exp_mem_we ||
                mem_wsel       !== exp_mem_wsel ||
                cnt_clr        !== exp_cnt_clr ||
                cnt_inc        !== exp_cnt_inc ||
                reg_idx_cnt    !== exp_reg_idx) begin
                errors = errors + 1;
                $display("  FAIL @ %0t: expected %-7s sel=%b hi=%b lo=%b pc_sel=%0d rwe=%b rwsel=%0d isel=%0d sd=%b sc=%b vfwe=%b push=%b pop=%b vfsel=%b",
                         $time, name(exp_state), exp_sel, exp_hi, exp_lo, exp_pc, exp_rwe, exp_rwsel, exp_isel, exp_sd, exp_sc, exp_vfwe, exp_push, exp_pop, exp_vf_sel);
                $display("                           dt_we=%b st_we=%b mem_we=%b mem_wsel=%b cnt_clr=%b cnt_inc=%b reg_idx=%b",
                         exp_dt_we, exp_st_we, exp_mem_we, exp_mem_wsel, exp_cnt_clr, exp_cnt_inc, exp_reg_idx);
                $display("                       got %-7s sel=%b hi=%b lo=%b pc_sel=%0d rwe=%b rwsel=%0d isel=%0d sd=%b sc=%b vfwe=%b push=%b pop=%b vfsel=%b",
                         name(state), mem_addr_sel, ir_hi_ld, ir_lo_ld, pc_sel, reg_write_en, reg_wsel, i_sel, se_start_draw, se_start_clear, vf_write_en, stack_push, stack_pop, vf_sel);
                $display("                           dt_we=%b st_we=%b mem_we=%b mem_wsel=%b cnt_clr=%b cnt_inc=%b reg_idx=%b",
                         dt_write_en, st_write_en, mem_write_en, mem_wsel, cnt_clr, cnt_inc, reg_idx_cnt);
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
        input       exp_exec_push;
        input       exp_exec_pop;
        begin
            cpu_en = 1;
            step;  cpu_en = 0;
            check(FETCH1,  0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH2,  1, 1, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH3,  0, 0, 1, PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(EXECUTE, 0, 0, 0, exp_exec_pc, exp_exec_rwe, exp_exec_rwsel, exp_exec_isel, 0, 0, 0, exp_exec_push, exp_exec_pop);
            step;  check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        end
    endtask

    // run an 8XYN instruction: EXECUTE writes VX from the ALU.
    // exp_vf = 1 for the ops that also write the ALU flag into VF (4, 5, 6, 7, E)
    task run_alu_instruction;
        input exp_vf;
        begin
            cpu_en = 1;
            step;  cpu_en = 0;
            check(FETCH1,  0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH2,  1, 1, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH3,  0, 0, 1, PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  exp_vf_sel = exp_vf;                 // vf_sel only goes high in EXECUTE
                   check(EXECUTE, 0, 0, 0, PC_HOLD, 1, REG_SRC_ALU, I_HOLD, 0, 0, exp_vf, 0, 0);
                   exp_vf_sel = 0;
            step;  check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        end
    endtask

    // run FX15 or FX18: EXECUTE only turns on the timer write, nothing else
    task run_timer_instruction;
        input exp_dt;                           // 1 = FX15 (DT = VX)
        input exp_st;                           // 1 = FX18 (ST = VX)
        begin
            cpu_en = 1;
            step;  cpu_en = 0;
            check(FETCH1,  0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH2,  1, 1, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH3,  0, 0, 1, PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  exp_dt_we = exp_dt;  exp_st_we = exp_st;     // only high in EXECUTE
                   check(EXECUTE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
                   exp_dt_we = 0;  exp_st_we = 0;
            step;  check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        end
    endtask

    // run FX33, FX55 or FX65 and check every clock of the MEM loop.
    // FX33 always writes 3 bytes; FX55 / FX65 handle X + 1 registers (X = ir[11:8]).
    // FX33 / FX55: one MEM clock per byte. FX65: MEM then MEM_LOAD for each byte
    task run_mem_instruction;
        integer nbytes;
        integer b;
        begin
            nbytes = (ir[7:0] == 8'h33) ? 3 : ir[11:8] + 1;

            cpu_en = 1;
            step;  cpu_en = 0;
            check(FETCH1,  0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH2,  1, 1, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH3,  0, 0, 1, PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  exp_cnt_clr = 1;                     // EXECUTE only clears the counter
                   check(EXECUTE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
                   exp_cnt_clr = 0;

            for (b = 0; b < nbytes; b = b + 1) begin
                exp_cnt_inc = (b != nbytes - 1);        // count up, except on the last byte
                step;
                if (mem_cnt !== b) begin
                    errors = errors + 1;
                    $display("  FAIL @ %0t: byte %0d but mem_cnt = %0d", $time, b, mem_cnt);
                end
                if (ir[7:0] == 8'h33) begin             // write a BCD digit to I + cnt
                    exp_mem_we = 1;  exp_mem_wsel = 1;
                    check(MEM,      MA_I_CNT, 0, 0, PC_HOLD, 0, REG_SRC_NN,  I_HOLD, 0, 0, 0, 0, 0);
                end else if (ir[7:0] == 8'h55) begin    // write V[cnt] to I + cnt
                    exp_mem_we = 1;  exp_reg_idx = 1;
                    check(MEM,      MA_I_CNT, 0, 0, PC_HOLD, 0, REG_SRC_NN,  I_HOLD, 0, 0, 0, 0, 0);
                end else begin                          // FX65: put I + cnt out, then write V[cnt]
                    exp_cnt_inc = 0;                    // MEM does not count, MEM_LOAD does
                    check(MEM,      MA_I_CNT, 0, 0, PC_HOLD, 0, REG_SRC_NN,  I_HOLD, 0, 0, 0, 0, 0);
                    exp_cnt_inc = (b != nbytes - 1);
                    step;
                    exp_reg_idx = 1;
                    check(MEM_LOAD, MA_I_CNT, 0, 0, PC_HOLD, 1, REG_SRC_MEM, I_HOLD, 0, 0, 0, 0, 0);
                end
                exp_mem_we = 0;  exp_mem_wsel = 0;  exp_reg_idx = 0;  exp_cnt_inc = 0;
            end

            step;  check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        end
    endtask

    // run FX0A: wait in KEY_WAIT for wait_clocks clocks with no key, then a key is
    // pressed (VX is written that same clock), then it is held for hold_clocks more
    // clocks in KEY_RELEASE, then released -> IDLE
    task run_key_wait_instruction;
        input integer wait_clocks;
        input integer hold_clocks;
        integer c;
        begin
            cpu_en = 1;
            step;  cpu_en = 0;
            check(FETCH1,  0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH2,  1, 1, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH3,  0, 0, 1, PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(EXECUTE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);   // FX0A does nothing in EXECUTE
            for (c = 0; c < wait_clocks; c = c + 1) begin
                step;  check(KEY_WAIT, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);   // no key: just wait
            end
            if (wait_clocks == 0) step;                 // key already held: the first KEY_WAIT clock takes it
            any_key = 1;                                // a key is pressed
            #1;    check(KEY_WAIT, 0, 0, 0, PC_HOLD, 1, REG_SRC_KEY, I_HOLD, 0, 0, 0, 0, 0);  // write VX = key number
            step;  check(KEY_RELEASE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);  // the press moves it on
            for (c = 0; c < hold_clocks; c = c + 1) begin
                step;  check(KEY_RELEASE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);  // still held: wait, no more writes
            end
            any_key = 0;                                // released
            #1;    check(KEY_RELEASE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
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
                   check(FETCH1,    0, 0, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH2,    1, 1, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(FETCH3,    0, 0, 1, PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            step;  check(EXECUTE,   0, 0, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, !is_clear, is_clear, 0, 0, 0);
            se_busy = 1;                        // the engine is busy from the next clock
            for (b = 0; b < busy_clocks; b = b + 1) begin
                step;  check(DRAW_WAIT, 0, 0, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
            end
            se_busy = 0;                        // engine done: still in DRAW_WAIT for one clock
            #1;    check(DRAW_WAIT, 0, 0, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0, !is_clear, 0, 0);
            step;  check(IDLE,      0, 0, 0, PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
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
        key_pressed = 0;
        any_key = 0;

        // test 1: reset puts the FSM in IDLE with all outputs off
        $display("Test 1: reset");
        step; step;
        check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        rst_n = 1;

        // test 2: with cpu_en low, the FSM stays in IDLE
        $display("Test 2: stay in IDLE while cpu_en = 0");
        step; check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        step; check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        step; check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);

        // test 3: one cpu_en pulse runs exactly one fetch
        $display("Test 3: one instruction");
        run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);

        // test 4: afterwards it stays in IDLE
        $display("Test 4: stay in IDLE after EXECUTE");
        step; check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        step; check(IDLE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);

        // test 5: a second pulse repeats the same sequence
        $display("Test 5: second instruction");
        run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);

        // test 6: cpu_en arriving in the middle of a fetch is ignored
        $display("Test 6: cpu_en during FETCH2 is ignored");
        cpu_en = 1;
        step;  cpu_en = 0;           check(FETCH1,  0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        step;  cpu_en = 1;           check(FETCH2,  1, 1, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        step;  cpu_en = 0;           check(FETCH3,  0, 0, 1, PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        step;                        check(EXECUTE, 0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        step;                        check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        step;                        check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);

        // test 7: reset in the middle of a fetch returns to IDLE at once
        $display("Test 7: reset during FETCH2");
        cpu_en = 1;
        step;  cpu_en = 0;           check(FETCH1,  0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        step;                        check(FETCH2,  1, 1, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        rst_n = 0;
        step;                        check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);
        rst_n = 1;
        step;                        check(IDLE,    0, 0, 0, PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0, 0, 0, 0);

        // test 8: and it still works normally after that reset
        $display("Test 8: instruction after mid-fetch reset");
        run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);

        // test 9: a jump (1NNN) selects NNN in EXECUTE
        $display("Test 9: 1NNN jump selects PC_NNN");
        ir = 16'h1234;  run_one_instruction(PC_NNN, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h1FFF;  run_one_instruction(PC_NNN, 0, REG_SRC_NN, I_HOLD, 0, 0);    // highest jump address
        ir = 16'h1000;  run_one_instruction(PC_NNN, 0, REG_SRC_NN, I_HOLD, 0, 0);    // lowest jump address

        // test 10: other opcodes do NOT jump
        $display("Test 10: non-jump opcodes hold PC");
        ir = 16'h6123;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD, 0, 0);    // 6XNN: writes VX
        ir = 16'h7001;  run_one_instruction(PC_HOLD, 1, REG_SRC_ADD, I_HOLD, 0, 0);   // ends in 1, but is not a jump (7XNN: writes VX)
        ir = 16'h2345;  run_one_instruction(PC_NNN, 0, REG_SRC_NN, I_HOLD, 1, 0);    // 2NNN: call (push + jump), not a plain jump
        ir = 16'h00E0;  run_draw_instruction(1, 3);                       // 00E0: clear, no jump
        ir = 16'hF155;  run_mem_instruction;                              // FX55: memory loop, no jump

        // test 11: 6XNN and 7XNN write VX, other opcodes do not write a register
        $display("Test 11: register writes (6XNN, 7XNN)");
        ir = 16'h6000;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD, 0, 0);    // V0 = 00
        ir = 16'h6FFF;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD, 0, 0);    // VF = FF
        ir = 16'h7A05;  run_one_instruction(PC_HOLD, 1, REG_SRC_ADD, I_HOLD, 0, 0);   // VA = VA + 05
        ir = 16'h7FFF;  run_one_instruction(PC_HOLD, 1, REG_SRC_ADD, I_HOLD, 0, 0);   // VF = VF + FF
        ir = 16'h1600;  run_one_instruction(PC_NNN,  0, REG_SRC_NN, I_HOLD, 0, 0);    // jump: 6 is not the first digit
        ir = 16'h8124;  run_alu_instruction(1);                                       // 8XY4: ALU write, not REG_SRC_NN
        ir = 16'hA123;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_NNN, 0, 0);     // ANNN: sets I, no register write

        // test 12: ANNN loads I with NNN, other opcodes leave I alone
        $display("Test 12: ANNN selects I_NNN");
        ir = 16'hA050;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_NNN, 0, 0);     // I = font "0"
        ir = 16'hAFFF;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_NNN, 0, 0);     // highest address
        ir = 16'hA000;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_NNN, 0, 0);     // lowest address
        ir = 16'h1A00;  run_one_instruction(PC_NNN,  0, REG_SRC_NN, I_HOLD, 0, 0);    // jump: A is not the first digit
        ir = 16'h6A00;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD, 0, 0);    // 6XNN: writes VA, not I
        ir = 16'hD015;  run_draw_instruction(0, 3);                       // DXYN: draws, does not change I

        // test 13: drawing and clearing with the sprite engine handshake
        $display("Test 13: 00E0 and DXYN wait for the sprite engine");
        ir = 16'hD015;  run_draw_instruction(0, 1);       // short draw
        ir = 16'hD123;  run_draw_instruction(0, 10);      // longer draw: VF written only at the end
        ir = 16'h00E0;  run_draw_instruction(1, 5);       // clear: no VF write
        ir = 16'h00EE;  run_one_instruction(PC_STACK, 0, REG_SRC_NN, I_HOLD, 0, 1); // 00EE: return, not a clear
        ir = 16'h00E1;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);  // only exactly 00E0 clears

        // test 14: skips - 3XNN / 4XNN look at vx_eq_nn, 5XY0 / 9XY0 look at vx_eq_vy
        //          a skip is PC_PLUS2 in EXECUTE, no skip is PC_HOLD
        $display("Test 14: skips 3XNN, 4XNN, 5XY0, 9XY0");
        vx_eq_nn = 1; vx_eq_vy = 0;                     // VX == NN, VX != VY
        ir = 16'h3123;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);   // equal: skip
        ir = 16'h4123;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);   // equal: no skip
        ir = 16'h5120;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);   // not equal: no skip
        ir = 16'h9120;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);   // not equal: skip

        vx_eq_nn = 0; vx_eq_vy = 1;                     // VX != NN, VX == VY
        ir = 16'h3123;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);   // must ignore vx_eq_vy
        ir = 16'h4123;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h5120;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h9120;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);   // must ignore vx_eq_nn

        vx_eq_nn = 0; vx_eq_vy = 0;                     // nothing equal
        ir = 16'h3123;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h4123;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h5120;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h9120;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);

        vx_eq_nn = 1; vx_eq_vy = 1;                     // everything equal
        ir = 16'h3123;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h4123;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h5120;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h9120;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h6123;  run_one_instruction(PC_HOLD,  1, REG_SRC_NN, I_HOLD, 0, 0);   // flags set, but not a skip opcode
        ir = 16'h1234;  run_one_instruction(PC_NNN,   0, REG_SRC_NN, I_HOLD, 0, 0);   // jump is not affected by the flags
        vx_eq_nn = 0; vx_eq_vy = 0;

        // test 15: the stack - 2NNN pushes and jumps to NNN, 00EE pops and jumps to the stack top
        $display("Test 15: 2NNN call and 00EE return");
        ir = 16'h2210;  run_one_instruction(PC_NNN,   0, REG_SRC_NN, I_HOLD, 1, 0);  // call 210
        ir = 16'h2FFF;  run_one_instruction(PC_NNN,   0, REG_SRC_NN, I_HOLD, 1, 0);  // call FFF
        ir = 16'h00EE;  run_one_instruction(PC_STACK, 0, REG_SRC_NN, I_HOLD, 0, 1);  // return
        ir = 16'h1210;  run_one_instruction(PC_NNN,   0, REG_SRC_NN, I_HOLD, 0, 0);  // plain jump: no push
        ir = 16'h00E0;  run_draw_instruction(1, 2);                                  // clear: no stack signals
        ir = 16'h00ED;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);  // only exactly 00EE returns
        ir = 16'h02EE;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);  // only exactly 00EE returns

        // test 16: BNNN jumps to NNN + V0, CXNN writes VX with rnd & NN,
        //          FX1E adds VX to I, FX29 points I at the font sprite of VX
        $display("Test 16: BNNN, CXNN, FX1E, FX29");
        ir = 16'hB206;  run_one_instruction(PC_NNNV,  0, REG_SRC_NN,   I_HOLD,      0, 0);  // jump to 206 + V0
        ir = 16'hBFFF;  run_one_instruction(PC_NNNV,  0, REG_SRC_NN,   I_HOLD,      0, 0);  // highest address
        ir = 16'hC30F;  run_one_instruction(PC_HOLD,  1, REG_SRC_RAND, I_HOLD,      0, 0);  // V3 = rnd & 0F
        ir = 16'hCFFF;  run_one_instruction(PC_HOLD,  1, REG_SRC_RAND, I_HOLD,      0, 0);  // VF = rnd & FF
        ir = 16'hF21E;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN,   I_VX_PLUS_I, 0, 0);  // I = I + V2
        ir = 16'hFF1E;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN,   I_VX_PLUS_I, 0, 0);  // I = I + VF
        ir = 16'hF229;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN,   I_FONT,      0, 0);  // I = font sprite of V2
        ir = 16'hF029;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN,   I_FONT,      0, 0);  // I = font sprite of V0
        ir = 16'hF11F;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN,   I_HOLD,      0, 0);  // only exactly NN = 1E adds to I
        ir = 16'hF128;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN,   I_HOLD,      0, 0);  // only exactly NN = 29 is the font
        ir = 16'hF155;  run_mem_instruction;                                                 // FX55: memory loop, not an I change
        ir = 16'hE21E;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN,   I_HOLD,      0, 0);  // 1E but not an F opcode
        ir = 16'h1B00;  run_one_instruction(PC_NNN,   0, REG_SRC_NN,   I_HOLD,      0, 0);  // plain jump: no V0 added
        vx_eq_nn = 1; vx_eq_vy = 1;                     // flags set: BNNN must still always jump
        ir = 16'hB300;  run_one_instruction(PC_NNNV,  0, REG_SRC_NN,   I_HOLD,      0, 0);
        vx_eq_nn = 0; vx_eq_vy = 0;

        // test 17: 8XYN - every op writes VX from the ALU, only 4/5/6/7/E also write the
        //          ALU flag into VF (vf_sel = 1). invalid N values (8-D, F) do nothing
        $display("Test 17: 8XYN ALU instructions");
        ir = 16'h8120;  run_alu_instruction(0);         // VX = VY
        ir = 16'h8121;  run_alu_instruction(0);         // OR
        ir = 16'h8122;  run_alu_instruction(0);         // AND
        ir = 16'h8123;  run_alu_instruction(0);         // XOR
        ir = 16'h8124;  run_alu_instruction(1);         // add, VF = carry
        ir = 16'h8125;  run_alu_instruction(1);         // VX - VY, VF = no borrow
        ir = 16'h8126;  run_alu_instruction(1);         // shift right, VF = old bit 0
        ir = 16'h8127;  run_alu_instruction(1);         // VY - VX, VF = no borrow
        ir = 16'h812E;  run_alu_instruction(1);         // shift left, VF = old bit 7
        ir = 16'h8F14;  run_alu_instruction(1);         // X = F: both writes go to VF (the flag wins in the register file)
        ir = 16'h8128;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);   // invalid N: no write
        ir = 16'h8129;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h812A;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h812B;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h812C;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h812D;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'h812F;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'hD124;  run_draw_instruction(0, 2);     // ends in 4 but is a draw: VF from collision (vf_sel = 0)
        ir = 16'h1124;  run_one_instruction(PC_NNN,  0, REG_SRC_NN, I_HOLD, 0, 0);   // 8 is not the first digit

        // test 18: timers - FX07 writes VX from DT, FX15 writes DT, FX18 writes ST
        $display("Test 18: FX07, FX15, FX18 timers");
        ir = 16'hF307;  run_one_instruction(PC_HOLD, 1, REG_SRC_DT, I_HOLD, 0, 0);   // V3 = DT
        ir = 16'hFF07;  run_one_instruction(PC_HOLD, 1, REG_SRC_DT, I_HOLD, 0, 0);   // VF = DT
        ir = 16'hF315;  run_timer_instruction(1, 0);                                 // DT = V3
        ir = 16'hF015;  run_timer_instruction(1, 0);                                 // DT = V0
        ir = 16'hF318;  run_timer_instruction(0, 1);                                 // ST = V3
        ir = 16'hFE18;  run_timer_instruction(0, 1);                                 // ST = VE
        ir = 16'hF306;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);   // only exactly NN = 07 reads DT
        ir = 16'hF314;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);   // only exactly NN = 15 writes DT
        ir = 16'hF319;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);   // only exactly NN = 18 writes ST
        ir = 16'hE315;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);   // 15 but not an F opcode
        ir = 16'h6307;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD, 0, 0);   // 6XNN: 07 is just a number here
        ir = 16'hF31E;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_VX_PLUS_I, 0, 0);  // FX1E still works next to the new rows

        // test 19: keys - EX9E skips if key VX is pressed, EXA1 skips if it is not
        $display("Test 19: EX9E, EXA1 keys");
        key_pressed = 0;                                // key not pressed
        ir = 16'hE19E;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);   // not pressed: no skip
        ir = 16'hE1A1;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);   // not pressed: skip
        ir = 16'hEF9E;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'hEFA1;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);

        key_pressed = 1;                                // key pressed
        ir = 16'hE19E;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);   // pressed: skip
        ir = 16'hE1A1;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);   // pressed: no skip
        ir = 16'hE09E;  run_one_instruction(PC_PLUS2, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'hE0A1;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'hE19F;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);   // only exactly NN = 9E
        ir = 16'hE1A0;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);   // only exactly NN = A1
        ir = 16'hF19E;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);   // 9E but not an E opcode
        ir = 16'h3123;  run_one_instruction(PC_HOLD,  0, REG_SRC_NN, I_HOLD, 0, 0);   // 3XNN must ignore key_pressed
        ir = 16'h6123;  run_one_instruction(PC_HOLD,  1, REG_SRC_NN, I_HOLD, 0, 0);   // 6XNN must ignore key_pressed
        key_pressed = 0;

        // test 20: MEM states - FX33 (BCD), FX55 (store V0..VX), FX65 (load V0..VX)
        $display("Test 20: FX33, FX55, FX65 memory loops");
        ir = 16'hF333;  run_mem_instruction;            // always 3 bytes
        ir = 16'hF033;  run_mem_instruction;            // X = 0: still 3 bytes for FX33
        ir = 16'hF255;  run_mem_instruction;            // V0, V1, V2
        ir = 16'hF055;  run_mem_instruction;            // X = 0: only V0, the first byte is the last
        ir = 16'hFF55;  run_mem_instruction;            // all 16 registers: the counter goes all the way to F
        ir = 16'hF165;  run_mem_instruction;            // V0, V1
        ir = 16'hF065;  run_mem_instruction;            // only V0
        ir = 16'hFF65;  run_mem_instruction;            // all 16 registers
        ir = 16'hF334;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);   // only exactly NN = 33
        ir = 16'hF356;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);   // only exactly NN = 55
        ir = 16'hF364;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);   // only exactly NN = 65
        ir = 16'hE355;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);   // 55 but not an F opcode
        ir = 16'h6365;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD, 0, 0);   // 6XNN: 65 is just a number
        ir = 16'hD015;  run_draw_instruction(0, 2);                                  // a draw still goes to DRAW_WAIT, not MEM
        ir = 16'h00E0;  run_draw_instruction(1, 2);                                  // and so does a clear

        // test 21: FX0A - wait for a key press, write VX, then wait for the release
        $display("Test 21: FX0A key wait");
        ir = 16'hF30A;  run_key_wait_instruction(3, 2);     // wait 3 clocks, hold 2
        ir = 16'hF00A;  run_key_wait_instruction(10, 5);    // a long wait and a long hold
        ir = 16'hFF0A;  run_key_wait_instruction(1, 0);     // released after one clock
        ir = 16'hF50A;  run_key_wait_instruction(0, 1);     // key already held when FX0A starts
        ir = 16'hF30B;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);   // only exactly NN = 0A waits
        ir = 16'hF31A;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'hE30A;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_HOLD, 0, 0);   // 0A but not an F opcode
        ir = 16'h600A;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD, 0, 0);   // 6XNN: 0A is just a number, no wait
        ir = 16'hA20A;  run_one_instruction(PC_HOLD, 0, REG_SRC_NN, I_NNN,  0, 0);   // ANNN: no wait
        any_key = 1;                                    // a key held during other instructions changes nothing
        ir = 16'h6123;  run_one_instruction(PC_HOLD, 1, REG_SRC_NN, I_HOLD, 0, 0);
        ir = 16'hF315;  run_timer_instruction(1, 0);
        any_key = 0;

        $display("");
        if (errors == 0)
            $display("PASS: all %0d checks passed", checks);
        else
            $display("FAIL: %0d of %0d checks failed", errors, checks);
        $finish;
    end

endmodule