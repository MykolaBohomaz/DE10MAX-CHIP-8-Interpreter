`timescale 1ns / 1ps

// this tb tests the fetch part of the cpu and the 1NNN jump:
// the last instruction (121C at 0x21C) jumps to itself, so after #15 the
// cpu keeps fetching 121C forever instead of running off the program

module cpu_tb;

    parameter CLK_PERIOD = 10;
    parameter N_INSTR    = 20;      // 15 instructions of the 0123 program + 5 repeats of the jump

    localparam EXECUTE = 4'b0100;   // same code as in control_unit.v
    localparam IDLE    = 4'b0000;
    localparam KEY_WAIT    = 4'b1000;
    localparam KEY_RELEASE = 4'b1001;

    // signals
    reg         clk;
    reg         rst_n;
    reg         cpu_en;
    reg         timer_tick;          // the 60 Hz pulse, driven by the tb (0 for tests 1-5)
    reg  [15:0] keys;                // one bit per key, 1 = held, driven by the tb (0 for tests 1-6)

    wire [11:0] mem_addr;
    wire [7:0]  mem_rdata;
    wire        mem_write_en;        // the cpu writes memory now (FX33, FX55)
    wire [7:0]  mem_wdata;
    wire [11:0] pc;
    wire [11:0] i_reg;
    wire [15:0] ir;
    wire [3:0]  state;
    wire        sound_on;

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

    // expected values, typed by hand from mem/rom.hex
    reg [15:0] exp_ir [0:N_INSTR-1];
    reg [11:0] exp_pc [0:N_INSTR-1];
    reg [11:0] exp_pc_after [0:N_INSTR-1];   // PC once the instruction has finished (back in IDLE)
    reg [7:0]  exp_v0 [0:N_INSTR-1];         // V0 once the instruction has finished
    reg [7:0]  exp_v1 [0:N_INSTR-1];         // V1 once the instruction has finished
    reg [11:0] exp_i  [0:N_INSTR-1];         // I once the instruction has finished

    // expected values for the second program (test 4)
    parameter N_INSTR2   = 10;                     // 9 instructions + 1 repeat of the final jump
    reg [15:0] exp2_ir [0:N_INSTR2-1];            // the instructions in the order they should run
    reg [11:0] exp2_pc_after [0:N_INSTR2-1];      // PC once each one has finished
    reg [11:0] exp2_i  [0:N_INSTR2-1];            // I once each one has finished

    // expected values for the ALU program (test 5)
    parameter N_INSTR3   = 27;                     // 25 instructions + 2 repeats of the final jump
    reg [15:0] exp3_ir [0:N_INSTR3-1];            // the instructions in the order they should run
    reg [11:0] exp3_pc_after [0:N_INSTR3-1];      // PC once each one has finished
    reg [7:0]  exp3_vf [0:N_INSTR3-1];            // VF once each one has finished

    // dut and mem
    cpu dut (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_en(cpu_en),
        .mem_rdata(mem_rdata),
        .se_busy(1'b0),               // no sprite engine: never busy
        .se_collision(1'b0),
        .timer_tick(timer_tick),
        .keys(keys),
        .sound_on(sound_on),
        .rnd(8'hA5),                  // fixed "random" number, no LFSR in this tb
        .se_start_draw(se_start_draw),
        .se_start_clear(se_start_clear),
        .se_x(se_x),
        .se_y(se_y),
        .se_n(se_n),
        .mem_addr(mem_addr),
        .mem_write_en(mem_write_en),
        .mem_wdata(mem_wdata),
        .pc(pc),
        .i_reg(i_reg),
        .ir(ir),
        .state(state)
    );

    chip8_mem mem (
        .clk(clk),
        .addr(mem_addr),
        .write_en(mem_write_en),      // writes come from the cpu (FX33, FX55)
        .data_in(mem_wdata),
        .data_out(mem_rdata)
    );

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    // waveform dump
    initial begin
        $dumpfile("cpu_tb.vcd");
        $dumpvars(0, cpu_tb);
        $timeformat(-9, 0, " ns", 0);
    end

    // expected values
    // After each fetch, IR holds the instruction and PC is already +2.
    initial begin
        exp_ir[0]  = 16'h00E0;  exp_pc[0]  = 12'h202;  // clear screen
        exp_ir[1]  = 16'h600A;  exp_pc[1]  = 12'h204;  // V0 = 10
        exp_ir[2]  = 16'h610C;  exp_pc[2]  = 12'h206;  // V1 = 12
        exp_ir[3]  = 16'hA050;  exp_pc[3]  = 12'h208;  // I = font "0"
        exp_ir[4]  = 16'hD015;  exp_pc[4]  = 12'h20A;  // draw
        exp_ir[5]  = 16'h7005;  exp_pc[5]  = 12'h20C;  // V0 += 5
        exp_ir[6]  = 16'hA055;  exp_pc[6]  = 12'h20E;  // I = font "1"
        exp_ir[7]  = 16'hD015;  exp_pc[7]  = 12'h210;  // draw
        exp_ir[8]  = 16'h7005;  exp_pc[8]  = 12'h212;  // V0 += 5
        exp_ir[9]  = 16'hA05A;  exp_pc[9]  = 12'h214;  // I = font "2"
        exp_ir[10] = 16'hD015;  exp_pc[10] = 12'h216;  // draw
        exp_ir[11] = 16'h7005;  exp_pc[11] = 12'h218;  // V0 += 5
        exp_ir[12] = 16'hA05F;  exp_pc[12] = 12'h21A;  // I = font "3"
        exp_ir[13] = 16'hD015;  exp_pc[13] = 12'h21C;  // draw
        exp_ir[14] = 16'h121C;  exp_pc[14] = 12'h21E;  // jump to self

        // the jump loops - the same instruction is fetched again and again
        exp_ir[15] = 16'h121C;  exp_pc[15] = 12'h21E;
        exp_ir[16] = 16'h121C;  exp_pc[16] = 12'h21E;
        exp_ir[17] = 16'h121C;  exp_pc[17] = 12'h21E;
        exp_ir[18] = 16'h121C;  exp_pc[18] = 12'h21E;
        exp_ir[19] = 16'h121C;  exp_pc[19] = 12'h21E;

        // PC after EXECUTE - unchanged for normal instructions...
        for (k = 0; k < N_INSTR; k = k + 1)
            exp_pc_after[k] = exp_pc[k];
        // ...but the jump (121C) loads PC with NNN = 21C in EXECUTE
        exp_pc_after[14] = 12'h21C;
        exp_pc_after[15] = 12'h21C;
        exp_pc_after[16] = 12'h21C;
        exp_pc_after[17] = 12'h21C;
        exp_pc_after[18] = 12'h21C;
        exp_pc_after[19] = 12'h21C;

        // V0 and V1 after each instruction - only 600A, 610C and the 7005s change them
        exp_v0[0]  = 8'h00;  exp_v1[0]  = 8'h00;   // 00E0
        exp_v0[1]  = 8'h0A;  exp_v1[1]  = 8'h00;   // 600A: V0 = 0A
        exp_v0[2]  = 8'h0A;  exp_v1[2]  = 8'h0C;   // 610C: V1 = 0C
        exp_v0[3]  = 8'h0A;  exp_v1[3]  = 8'h0C;   // A050
        exp_v0[4]  = 8'h0A;  exp_v1[4]  = 8'h0C;   // D015
        exp_v0[5]  = 8'h0F;  exp_v1[5]  = 8'h0C;   // 7005: V0 = 0A + 05
        exp_v0[6]  = 8'h0F;  exp_v1[6]  = 8'h0C;   // A055
        exp_v0[7]  = 8'h0F;  exp_v1[7]  = 8'h0C;   // D015
        exp_v0[8]  = 8'h14;  exp_v1[8]  = 8'h0C;   // 7005: V0 = 0F + 05
        exp_v0[9]  = 8'h14;  exp_v1[9]  = 8'h0C;   // A05A
        exp_v0[10] = 8'h14;  exp_v1[10] = 8'h0C;   // D015
        exp_v0[11] = 8'h19;  exp_v1[11] = 8'h0C;   // 7005: V0 = 14 + 05
        // from here on (A05F, D015, the jumps) nothing changes the registers
        for (k = 12; k < N_INSTR; k = k + 1) begin
            exp_v0[k] = 8'h19;
            exp_v1[k] = 8'h0C;
        end

        // I after each instruction - only the ANNN instructions change it
        exp_i[0]  = 12'h000;   // 00E0
        exp_i[1]  = 12'h000;   // 600A
        exp_i[2]  = 12'h000;   // 610C
        exp_i[3]  = 12'h050;   // A050: I = font "0"
        exp_i[4]  = 12'h050;   // D015
        exp_i[5]  = 12'h050;   // 7005
        exp_i[6]  = 12'h055;   // A055: I = font "1"
        exp_i[7]  = 12'h055;   // D015
        exp_i[8]  = 12'h055;   // 7005
        exp_i[9]  = 12'h05A;   // A05A: I = font "2"
        exp_i[10] = 12'h05A;   // D015
        exp_i[11] = 12'h05A;   // 7005
        exp_i[12] = 12'h05F;   // A05F: I = font "3"
        // from here on (D015, the jumps) I does not change
        for (k = 13; k < N_INSTR; k = k + 1)
            exp_i[k] = 12'h05F;

        // second program (test 4) - BNNN must jump over 204-208
        exp2_ir[0] = 16'h6004;  exp2_pc_after[0] = 12'h202;  exp2_i[0] = 12'h000;   // V0 = 04
        exp2_ir[1] = 16'hB206;  exp2_pc_after[1] = 12'h20A;  exp2_i[1] = 12'h000;   // jump to 206 + V0
        exp2_ir[2] = 16'hA300;  exp2_pc_after[2] = 12'h20C;  exp2_i[2] = 12'h300;   // I = 300
        exp2_ir[3] = 16'h6205;  exp2_pc_after[3] = 12'h20E;  exp2_i[3] = 12'h300;   // V2 = 05
        exp2_ir[4] = 16'hF21E;  exp2_pc_after[4] = 12'h210;  exp2_i[4] = 12'h305;   // I = 300 + V2
        exp2_ir[5] = 16'hF229;  exp2_pc_after[5] = 12'h212;  exp2_i[5] = 12'h069;   // I = font "5" = 050 + 5*5
        exp2_ir[6] = 16'hC30F;  exp2_pc_after[6] = 12'h214;  exp2_i[6] = 12'h069;   // V3 = A5 & 0F = 05
        exp2_ir[7] = 16'hC4F0;  exp2_pc_after[7] = 12'h216;  exp2_i[7] = 12'h069;   // V4 = A5 & F0 = A0
        exp2_ir[8] = 16'h1216;  exp2_pc_after[8] = 12'h216;  exp2_i[8] = 12'h069;   // jump to self
        exp2_ir[9] = 16'h1216;  exp2_pc_after[9] = 12'h216;  exp2_i[9] = 12'h069;

        // ALU program (test 5) - every instruction is one step, no jumps until the end
        exp3_ir[0] = 16'h60C8;  exp3_pc_after[0] = 12'h202;  exp3_vf[0] = 8'h00;
        exp3_ir[1] = 16'h6164;  exp3_pc_after[1] = 12'h204;  exp3_vf[1] = 8'h00;
        exp3_ir[2] = 16'h8014;  exp3_pc_after[2] = 12'h206;  exp3_vf[2] = 8'h01;
        exp3_ir[3] = 16'h6205;  exp3_pc_after[3] = 12'h208;  exp3_vf[3] = 8'h01;
        exp3_ir[4] = 16'h6303;  exp3_pc_after[4] = 12'h20A;  exp3_vf[4] = 8'h01;
        exp3_ir[5] = 16'h8235;  exp3_pc_after[5] = 12'h20C;  exp3_vf[5] = 8'h01;
        exp3_ir[6] = 16'h6403;  exp3_pc_after[6] = 12'h20E;  exp3_vf[6] = 8'h01;
        exp3_ir[7] = 16'h6505;  exp3_pc_after[7] = 12'h210;  exp3_vf[7] = 8'h01;
        exp3_ir[8] = 16'h8455;  exp3_pc_after[8] = 12'h212;  exp3_vf[8] = 8'h00;
        exp3_ir[9] = 16'h6681;  exp3_pc_after[9] = 12'h214;  exp3_vf[9] = 8'h00;
        exp3_ir[10] = 16'h8606;  exp3_pc_after[10] = 12'h216;  exp3_vf[10] = 8'h01;
        exp3_ir[11] = 16'h6781;  exp3_pc_after[11] = 12'h218;  exp3_vf[11] = 8'h01;
        exp3_ir[12] = 16'h870E;  exp3_pc_after[12] = 12'h21A;  exp3_vf[12] = 8'h01;
        exp3_ir[13] = 16'h6A0F;  exp3_pc_after[13] = 12'h21C;  exp3_vf[13] = 8'h01;
        exp3_ir[14] = 16'h6BF0;  exp3_pc_after[14] = 12'h21E;  exp3_vf[14] = 8'h01;
        exp3_ir[15] = 16'h8AB1;  exp3_pc_after[15] = 12'h220;  exp3_vf[15] = 8'h01;
        exp3_ir[16] = 16'h8CA0;  exp3_pc_after[16] = 12'h222;  exp3_vf[16] = 8'h01;
        exp3_ir[17] = 16'h8CB2;  exp3_pc_after[17] = 12'h224;  exp3_vf[17] = 8'h01;
        exp3_ir[18] = 16'h8CA3;  exp3_pc_after[18] = 12'h226;  exp3_vf[18] = 8'h01;
        exp3_ir[19] = 16'h6810;  exp3_pc_after[19] = 12'h228;  exp3_vf[19] = 8'h01;
        exp3_ir[20] = 16'h6903;  exp3_pc_after[20] = 12'h22A;  exp3_vf[20] = 8'h01;
        exp3_ir[21] = 16'h8897;  exp3_pc_after[21] = 12'h22C;  exp3_vf[21] = 8'h00;
        exp3_ir[22] = 16'h6DFF;  exp3_pc_after[22] = 12'h22E;  exp3_vf[22] = 8'h00;
        exp3_ir[23] = 16'h6F01;  exp3_pc_after[23] = 12'h230;  exp3_vf[23] = 8'h01;
        exp3_ir[24] = 16'h8FD4;  exp3_pc_after[24] = 12'h232;  exp3_vf[24] = 8'h01;
        exp3_ir[25] = 16'h1232;  exp3_pc_after[25] = 12'h232;  exp3_vf[25] = 8'h01;
        exp3_ir[26] = 16'h1232;  exp3_pc_after[26] = 12'h232;  exp3_vf[26] = 8'h01;
    end

    // helper functions
    task step;                       // wait one clock return after the falling edge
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

    task load_word;                  // write one 2 byte instruction straight into the memory array
        input [11:0] addr;
        input [15:0] word;
        begin
            mem.mem[addr]         = word[15:8];
            mem.mem[addr + 12'd1] = word[7:0];
        end
    endtask

    task run_instruction;            // run one instruction from memory and check its IR
        input [15:0] expected_ir;
        input        tick_in_execute;   // 1 = also send a timer tick on the same clock as EXECUTE
        begin
            cpu_en = 1;
            step;
            cpu_en = 0;

            // wait until the FSM reaches EXECUTE (with a timeout)
            wait_clocks = 0;
            while (state !== EXECUTE && wait_clocks < 20) begin
                step;
                wait_clocks = wait_clocks + 1;
            end

            if (state !== EXECUTE) begin
                errors = errors + 1;
                $display("  FAIL @ %0t: %h never reached EXECUTE (state = %b)", $time, expected_ir, state);
            end else begin
                check_value("IR", ir, expected_ir);
            end

            timer_tick = tick_in_execute;
            step;
            timer_tick = 0;

            // wait until the instruction is finished: back in IDLE
            // (one clock for most instructions, more for the MEM loops)
            wait_clocks = 0;
            while (state !== IDLE && wait_clocks < 40) begin
                step;
                wait_clocks = wait_clocks + 1;
            end
            step;
        end
    endtask

    task wait_clocks_check_state;    // run n clocks and check the state stays the same the whole time
        input integer n;
        input [3:0]   exp_state;
        integer t;
        begin
            for (t = 0; t < n; t = t + 1) begin
                step;
                check_value("state", {12'h000, state}, {12'h000, exp_state});
            end
        end
    endtask

    task send_ticks;                 // send n timer ticks, one clock each, with a gap between them
        input integer n;
        integer t;
        begin
            for (t = 0; t < n; t = t + 1) begin
                timer_tick = 1;
                step;
                timer_tick = 0;
                step;
            end
        end
    endtask

    task check_timers;               // check DT, ST and sound_on at the same time
        input [7:0] exp_dt;
        input [7:0] exp_st;
        begin
            $display("  DT=%h  ST=%h  sound_on=%b", dut.dt, dut.timer_u.st, sound_on);
            check_value("DT", {8'h00, dut.dt}, {8'h00, exp_dt});
            check_value("ST", {8'h00, dut.timer_u.st}, {8'h00, exp_st});
            check_value("sound_on", {15'h0000, sound_on}, {15'h0000, (exp_st != 8'h00)});
        end
    endtask

    // test
    initial begin
        rst_n  = 0;
        cpu_en = 0;
        timer_tick = 0;
        keys   = 16'h0000;

        // test 1: reset values
        $display("Test 1: reset");
        step; step;
        rst_n = 1;
        step;
        check_value("PC", {4'h0, pc}, 16'h0200);
        check_value("IR", ir, 16'h0000);

        // test 2: fetch the whole program, one instruction per cpu_en pulse
        $display("Test 2: fetch %0d instructions", N_INSTR);
        for (k = 0; k < N_INSTR; k = k + 1) begin
            // one clock cpu_en pulse
            cpu_en = 1;
            step;
            cpu_en = 0;

            // wait until the FSM reaches EXECUTE (with a timeout)
            wait_clocks = 0;
            while (state !== EXECUTE && wait_clocks < 20) begin
                step;
                wait_clocks = wait_clocks + 1;
            end

            if (state !== EXECUTE) begin
                errors = errors + 1;
                $display("  FAIL @ %0t: instruction %0d never reached EXECUTE (state = %b)",
                         $time, k + 1, state);
            end else begin
                $display("  #%0d  PC=%h  IR=%h", k + 1, pc, ir);
                check_value("IR", ir, exp_ir[k]);
                check_value("PC", {4'h0, pc}, {4'h0, exp_pc[k]});
            end

            step;                                                           // instruction finished (IDLE, or DRAW_WAIT for one clock after a draw)
            check_value("PC after", {4'h0, pc}, {4'h0, exp_pc_after[k]});
            check_value("V0", {8'h00, dut.rf.v[0]}, {8'h00, exp_v0[k]});
            check_value("V1", {8'h00, dut.rf.v[1]}, {8'h00, exp_v1[k]});
            check_value("I", {4'h0, i_reg}, {4'h0, exp_i[k]});
            step;
        end

        // test 3: final register values - only V0 and V1 were written
        $display("Test 3: final register values");
        $display("  V0=%h  V1=%h  I=%h", dut.rf.v[0], dut.rf.v[1], i_reg);
        check_value("V0 final", {8'h00, dut.rf.v[0]}, 16'h0019);
        check_value("V1 final", {8'h00, dut.rf.v[1]}, 16'h000C);
        check_value("I final", {4'h0, i_reg}, 16'h005F);
        check_value("SP final", {12'h000, dut.stack_sp}, 16'h0000);    // nothing was pushed
        for (k = 2; k < 16; k = k + 1)
            check_value("other reg", {8'h00, dut.rf.v[k]}, 16'h0000);

        // test 4: second program - BNNN, CXNN, FX1E, FX29
        $display("Test 4: BNNN / CXNN / FX1E / FX29 program");
        load_word(12'h200, 16'h6004);   // V0 = 04
        load_word(12'h202, 16'hB206);   // jump to 206 + V0 = 20A
        load_word(12'h204, 16'h6101);   // V1 = 01  (skipped)
        load_word(12'h206, 16'h6101);   // V1 = 01  (skipped, B206 lands here if V0 is not added)
        load_word(12'h208, 16'h6101);   // V1 = 01  (skipped)
        load_word(12'h20A, 16'hA300);   // I = 300
        load_word(12'h20C, 16'h6205);   // V2 = 05
        load_word(12'h20E, 16'hF21E);   // I = I + V2
        load_word(12'h210, 16'hF229);   // I = font sprite of V2
        load_word(12'h212, 16'hC30F);   // V3 = rnd & 0F
        load_word(12'h214, 16'hC4F0);   // V4 = rnd & F0
        load_word(12'h216, 16'h1216);   // jump to self (stop here)

        rst_n = 0;                      // reset: PC back to 200, registers and I back to 0
        step; step;
        rst_n = 1;
        step;

        for (k = 0; k < N_INSTR2; k = k + 1) begin
            // one clock cpu_en pulse
            cpu_en = 1;
            step;
            cpu_en = 0;

            // wait until the FSM reaches EXECUTE (with a timeout)
            wait_clocks = 0;
            while (state !== EXECUTE && wait_clocks < 20) begin
                step;
                wait_clocks = wait_clocks + 1;
            end

            if (state !== EXECUTE) begin
                errors = errors + 1;
                $display("  FAIL @ %0t: instruction %0d never reached EXECUTE (state = %b)",
                         $time, k + 1, state);
            end else begin
                check_value("IR", ir, exp2_ir[k]);
            end

            step;                                                           // instruction finished (IDLE)
            $display("  #%0d  IR=%h  PC now %h  I=%h", k + 1, ir, pc, i_reg);
            check_value("PC after", {4'h0, pc}, {4'h0, exp2_pc_after[k]});
            check_value("I", {4'h0, i_reg}, {4'h0, exp2_i[k]});
            step;
        end

        $display("  V0=%h  V1=%h  V2=%h  V3=%h  V4=%h", dut.rf.v[0], dut.rf.v[1], dut.rf.v[2], dut.rf.v[3], dut.rf.v[4]);
        check_value("V0", {8'h00, dut.rf.v[0]}, 16'h0004);
        check_value("V1", {8'h00, dut.rf.v[1]}, 16'h0000);    // 0 = the skipped 6101s never ran
        check_value("V2", {8'h00, dut.rf.v[2]}, 16'h0005);
        check_value("V3", {8'h00, dut.rf.v[3]}, 16'h0005);    // rnd & 0F
        check_value("V4", {8'h00, dut.rf.v[4]}, 16'h00A0);    // rnd & F0
        check_value("SP", {12'h000, dut.stack_sp}, 16'h0000); // nothing was pushed

        // test 5: ALU program - 8XY0 to 8XYE
        $display("Test 5: 8XYN ALU program");
        load_word(12'h200, 16'h60C8);   // V0 = C8
        load_word(12'h202, 16'h6164);   // V1 = 64
        load_word(12'h204, 16'h8014);   // V0 = C8 + 64 = 2C, carry: VF = 1
        load_word(12'h206, 16'h6205);   // V2 = 05
        load_word(12'h208, 16'h6303);   // V3 = 03
        load_word(12'h20A, 16'h8235);   // V2 = 05 - 03 = 02, no borrow: VF = 1
        load_word(12'h20C, 16'h6403);   // V4 = 03
        load_word(12'h20E, 16'h6505);   // V5 = 05
        load_word(12'h210, 16'h8455);   // V4 = 03 - 05 = FE, borrow: VF = 0
        load_word(12'h212, 16'h6681);   // V6 = 81
        load_word(12'h214, 16'h8606);   // V6 = 81 >> 1 = 40, VF = old bit 0 = 1
        load_word(12'h216, 16'h6781);   // V7 = 81
        load_word(12'h218, 16'h870E);   // V7 = 81 << 1 = 02, VF = old bit 7 = 1
        load_word(12'h21A, 16'h6A0F);   // VA = 0F
        load_word(12'h21C, 16'h6BF0);   // VB = F0
        load_word(12'h21E, 16'h8AB1);   // VA = 0F | F0 = FF, VF untouched
        load_word(12'h220, 16'h8CA0);   // VC = VA = FF
        load_word(12'h222, 16'h8CB2);   // VC = FF & F0 = F0
        load_word(12'h224, 16'h8CA3);   // VC = F0 ^ FF = 0F
        load_word(12'h226, 16'h6810);   // V8 = 10
        load_word(12'h228, 16'h6903);   // V9 = 03
        load_word(12'h22A, 16'h8897);   // V8 = 03 - 10 = F3, borrow: VF = 0
        load_word(12'h22C, 16'h6DFF);   // VD = FF
        load_word(12'h22E, 16'h6F01);   // VF = 01
        load_word(12'h230, 16'h8FD4);   // VF = 01 + FF: sum 00, carry 1 - the flag wins: VF = 01
        load_word(12'h232, 16'h1232);   // jump to self (stop here)

        rst_n = 0;                      // reset: PC back to 200, registers back to 0
        step; step;
        rst_n = 1;
        step;

        for (k = 0; k < N_INSTR3; k = k + 1) begin
            // one clock cpu_en pulse
            cpu_en = 1;
            step;
            cpu_en = 0;

            // wait until the FSM reaches EXECUTE (with a timeout)
            wait_clocks = 0;
            while (state !== EXECUTE && wait_clocks < 20) begin
                step;
                wait_clocks = wait_clocks + 1;
            end

            if (state !== EXECUTE) begin
                errors = errors + 1;
                $display("  FAIL @ %0t: instruction %0d never reached EXECUTE (state = %b)",
                         $time, k + 1, state);
            end else begin
                check_value("IR", ir, exp3_ir[k]);
            end

            step;                                                           // instruction finished (IDLE)
            $display("  #%0d  IR=%h  PC now %h  VF=%h", k + 1, ir, pc, dut.rf.v[15]);
            check_value("PC after", {4'h0, pc}, {4'h0, exp3_pc_after[k]});
            check_value("VF", {8'h00, dut.rf.v[15]}, {8'h00, exp3_vf[k]});
            step;
        end

        // final register values - one per ALU result
        $display("  V0=%h V2=%h V4=%h V6=%h V7=%h V8=%h VA=%h VC=%h VF=%h",
                 dut.rf.v[0], dut.rf.v[2], dut.rf.v[4], dut.rf.v[6], dut.rf.v[7], dut.rf.v[8], dut.rf.v[10], dut.rf.v[12], dut.rf.v[15]);
        check_value("V0", {8'h00, dut.rf.v[0]},  16'h002C);    // add
        check_value("V1", {8'h00, dut.rf.v[1]},  16'h0064);    // VY is not changed
        check_value("V2", {8'h00, dut.rf.v[2]},  16'h0002);    // VX - VY
        check_value("V3", {8'h00, dut.rf.v[3]},  16'h0003);
        check_value("V4", {8'h00, dut.rf.v[4]},  16'h00FE);    // VX - VY wraps around
        check_value("V5", {8'h00, dut.rf.v[5]},  16'h0005);
        check_value("V6", {8'h00, dut.rf.v[6]},  16'h0040);    // shift right
        check_value("V7", {8'h00, dut.rf.v[7]},  16'h0002);    // shift left
        check_value("V8", {8'h00, dut.rf.v[8]},  16'h00F3);    // VY - VX
        check_value("V9", {8'h00, dut.rf.v[9]},  16'h0003);
        check_value("VA", {8'h00, dut.rf.v[10]}, 16'h00FF);    // OR
        check_value("VB", {8'h00, dut.rf.v[11]}, 16'h00F0);
        check_value("VC", {8'h00, dut.rf.v[12]}, 16'h000F);    // copy, AND, then XOR
        check_value("VD", {8'h00, dut.rf.v[13]}, 16'h00FF);
        check_value("VE", {8'h00, dut.rf.v[14]}, 16'h0000);    // never written
        check_value("VF", {8'h00, dut.rf.v[15]}, 16'h0001);    // the flag won, not the sum (00)

        // test 6: timers - FX07, FX15, FX18
        $display("Test 6: timer program");
        load_word(12'h200, 16'h6005);   // V0 = 05
        load_word(12'h202, 16'hF015);   // DT = V0 = 05
        load_word(12'h204, 16'hF107);   // V1 = DT
        load_word(12'h206, 16'h6203);   // V2 = 03
        load_word(12'h208, 16'hF218);   // ST = V2 = 03, sound on
        load_word(12'h20A, 16'hF307);   // V3 = DT
        load_word(12'h20C, 16'hF407);   // V4 = DT
        load_word(12'h20E, 16'h6A3C);   // VA = 3C
        load_word(12'h210, 16'hFA15);   // DT = VA = 3C (the tb sends a tick on the same clock)
        load_word(12'h212, 16'hFB07);   // VB = DT
        load_word(12'h214, 16'h1214);   // jump to self (stop here)

        rst_n = 0;                      // reset: PC back to 200, registers and timers back to 0
        step; step;
        rst_n = 1;
        step;
        check_timers(8'h00, 8'h00);     // timers start at 0, no sound

        run_instruction(16'h6005, 0);
        run_instruction(16'hF015, 0);
        check_timers(8'h05, 8'h00);     // DT loaded from V0
        run_instruction(16'hF107, 0);
        check_value("V1", {8'h00, dut.rf.v[1]}, 16'h0005);     // no ticks yet: still 05

        run_instruction(16'h6203, 0);
        run_instruction(16'hF218, 0);
        check_timers(8'h05, 8'h03);     // ST loaded, sound on

        send_ticks(2);                  // both timers count down together
        check_timers(8'h03, 8'h01);     // 05 - 2, 03 - 2: sound still on

        run_instruction(16'hF307, 0);
        check_value("V3", {8'h00, dut.rf.v[3]}, 16'h0003);     // V3 = DT after 2 ticks

        send_ticks(1);
        check_timers(8'h02, 8'h00);     // ST reached 0: sound off

        send_ticks(5);                  // more ticks than DT has left
        check_timers(8'h00, 8'h00);     // both stop at 0, they do not wrap to FF

        run_instruction(16'hF407, 0);
        check_value("V4", {8'h00, dut.rf.v[4]}, 16'h0000);     // V4 = DT = 0

        run_instruction(16'h6A3C, 0);
        run_instruction(16'hFA15, 1);   // tick on the same clock as the write
        check_timers(8'h3C, 8'h00);     // the write wins: 3C, not 3B

        send_ticks(1);
        check_timers(8'h3B, 8'h00);     // and counts down from 3C after that
        run_instruction(16'hFB07, 0);
        check_value("VB", {8'h00, dut.rf.v[11]}, 16'h003B);    // VB = DT

        run_instruction(16'h1214, 0);
        check_value("PC final", {4'h0, pc}, 16'h0214);

        // test 7: keys - EX9E, EXA1
        $display("Test 7: key program");
        load_word(12'h200, 16'h6006);   // V0 = 06
        load_word(12'h202, 16'hE09E);   // skip if key V0 (6) is pressed
        load_word(12'h204, 16'hE0A1);   // skip if key V0 (6) is not pressed
        load_word(12'h206, 16'h6101);   // V1 = 01  (skipped)
        load_word(12'h208, 16'hE09E);   // skip if key 6 is pressed
        load_word(12'h20A, 16'h6201);   // V2 = 01  (skipped)
        load_word(12'h20C, 16'hE0A1);   // skip if key 6 is not pressed
        load_word(12'h20E, 16'h6316);   // V3 = 16
        load_word(12'h210, 16'hE39E);   // skip if key V3 is pressed: 16 -> key 6 (low 4 bits only)
        load_word(12'h212, 16'h6401);   // V4 = 01  (skipped)
        load_word(12'h214, 16'hE1A1);   // skip if key V1 (0) is not pressed
        load_word(12'h216, 16'h6501);   // V5 = 01  (skipped)
        load_word(12'h218, 16'h6A0F);   // VA = 0F
        load_word(12'h21A, 16'hEA9E);   // skip if key F is pressed
        load_word(12'h21C, 16'h6B01);   // VB = 01  (runs: key F is not pressed)
        load_word(12'h21E, 16'h121E);   // jump to self (stop here)

        rst_n = 0;                      // reset: PC back to 200, registers back to 0
        step; step;
        rst_n = 1;
        step;

        keys = 16'h0000;                // nothing held
        run_instruction(16'h6006, 0);
        run_instruction(16'hE09E, 0);
        check_value("PC after", {4'h0, pc}, 16'h0204);                      // not pressed: no skip
        run_instruction(16'hE0A1, 0);
        check_value("PC after", {4'h0, pc}, 16'h0208);                      // not pressed: skip 206

        keys = 16'h0040;                // key 6 held (bit 6)
        run_instruction(16'hE09E, 0);
        check_value("PC after", {4'h0, pc}, 16'h020C);                      // pressed: skip 20A
        run_instruction(16'hE0A1, 0);
        check_value("PC after", {4'h0, pc}, 16'h020E);                      // pressed: no skip
        run_instruction(16'h6316, 0);
        run_instruction(16'hE39E, 0);
        check_value("PC after", {4'h0, pc}, 16'h0214);                      // V3 = 16 still means key 6: skip 212

        keys = 16'h4040;                // keys 6 and E held, but not 0 or F
        run_instruction(16'hE1A1, 0);
        check_value("PC after", {4'h0, pc}, 16'h0218);                      // key 0 not pressed: skip 216
        run_instruction(16'h6A0F, 0);
        run_instruction(16'hEA9E, 0);
        check_value("PC after", {4'h0, pc}, 16'h021C);                      // key F not pressed: no skip
        run_instruction(16'h6B01, 0);
        run_instruction(16'h121E, 0);
        check_value("PC final", {4'h0, pc}, 16'h021E);

        // the skipped instructions never ran, the others did
        $display("  V0=%h V1=%h V2=%h V3=%h V4=%h V5=%h VB=%h",
                 dut.rf.v[0], dut.rf.v[1], dut.rf.v[2], dut.rf.v[3], dut.rf.v[4], dut.rf.v[5], dut.rf.v[11]);
        check_value("V0", {8'h00, dut.rf.v[0]},  16'h0006);
        check_value("V1", {8'h00, dut.rf.v[1]},  16'h0000);    // skipped
        check_value("V2", {8'h00, dut.rf.v[2]},  16'h0000);    // skipped
        check_value("V3", {8'h00, dut.rf.v[3]},  16'h0016);
        check_value("V4", {8'h00, dut.rf.v[4]},  16'h0000);    // skipped
        check_value("V5", {8'h00, dut.rf.v[5]},  16'h0000);    // skipped
        check_value("VB", {8'h00, dut.rf.v[11]}, 16'h0001);    // ran
        keys = 16'h0000;

        // test 8: memory - FX55, FX33, FX65
        $display("Test 8: memory program");
        load_word(12'h200, 16'h6012);   // V0 = 12
        load_word(12'h202, 16'h619C);   // V1 = 9C
        load_word(12'h204, 16'h6207);   // V2 = 07
        load_word(12'h206, 16'hA300);   // I = 300
        load_word(12'h208, 16'hF255);   // mem[300..302] = V0..V2
        load_word(12'h20A, 16'h639C);   // V3 = 9C (156)
        load_word(12'h20C, 16'hA310);   // I = 310
        load_word(12'h20E, 16'hF333);   // mem[310..312] = 1, 5, 6
        load_word(12'h210, 16'h6407);   // V4 = 07
        load_word(12'h212, 16'hA320);   // I = 320
        load_word(12'h214, 16'hF433);   // mem[320..322] = 0, 0, 7
        load_word(12'h216, 16'h6000);   // V0 = 00
        load_word(12'h218, 16'h6100);   // V1 = 00
        load_word(12'h21A, 16'h6200);   // V2 = 00
        load_word(12'h21C, 16'hA300);   // I = 300
        load_word(12'h21E, 16'hF165);   // V0..V1 = mem[300..301] (V2 must stay 00)
        load_word(12'h220, 16'hA310);   // I = 310
        load_word(12'h222, 16'hF265);   // V0..V2 = mem[310..312]
        load_word(12'h224, 16'h1224);   // jump to self (stop here)

        // fill the areas around the writes with AA, so a missing or extra write shows up
        for (k = 12'h300; k < 12'h330; k = k + 1)
            mem.mem[k] = 8'hAA;

        rst_n = 0;                      // reset: PC back to 200, registers back to 0
        step; step;
        rst_n = 1;
        step;

        run_instruction(16'h6012, 0);
        run_instruction(16'h619C, 0);
        run_instruction(16'h6207, 0);
        run_instruction(16'hA300, 0);
        run_instruction(16'hF255, 0);
        $display("  F255: mem[300..303] = %h %h %h %h", mem.mem[12'h300], mem.mem[12'h301], mem.mem[12'h302], mem.mem[12'h303]);
        check_value("mem 300", {8'h00, mem.mem[12'h300]}, 16'h0012);
        check_value("mem 301", {8'h00, mem.mem[12'h301]}, 16'h009C);
        check_value("mem 302", {8'h00, mem.mem[12'h302]}, 16'h0007);
        check_value("mem 303", {8'h00, mem.mem[12'h303]}, 16'h00AA);   // only X + 1 bytes written
        check_value("I after", {4'h0, i_reg}, 16'h0300);                // I is not changed (modern behaviour)
        check_value("PC after", {4'h0, pc}, 16'h020A);

        run_instruction(16'h639C, 0);
        run_instruction(16'hA310, 0);
        run_instruction(16'hF333, 0);
        $display("  F333: mem[310..313] = %h %h %h %h", mem.mem[12'h310], mem.mem[12'h311], mem.mem[12'h312], mem.mem[12'h313]);
        check_value("mem 310", {8'h00, mem.mem[12'h310]}, 16'h0001);   // 156: hundreds
        check_value("mem 311", {8'h00, mem.mem[12'h311]}, 16'h0005);   // tens
        check_value("mem 312", {8'h00, mem.mem[12'h312]}, 16'h0006);   // ones
        check_value("mem 313", {8'h00, mem.mem[12'h313]}, 16'h00AA);   // always exactly 3 bytes
        check_value("I after", {4'h0, i_reg}, 16'h0310);

        run_instruction(16'h6407, 0);
        run_instruction(16'hA320, 0);
        run_instruction(16'hF433, 0);
        $display("  F433: mem[320..322] = %h %h %h", mem.mem[12'h320], mem.mem[12'h321], mem.mem[12'h322]);
        check_value("mem 320", {8'h00, mem.mem[12'h320]}, 16'h0000);   // 7: the leading zeros are written too
        check_value("mem 321", {8'h00, mem.mem[12'h321]}, 16'h0000);
        check_value("mem 322", {8'h00, mem.mem[12'h322]}, 16'h0007);

        run_instruction(16'h6000, 0);
        run_instruction(16'h6100, 0);
        run_instruction(16'h6200, 0);
        run_instruction(16'hA300, 0);
        run_instruction(16'hF165, 0);
        $display("  F165: V0=%h V1=%h V2=%h", dut.rf.v[0], dut.rf.v[1], dut.rf.v[2]);
        check_value("V0", {8'h00, dut.rf.v[0]}, 16'h0012);
        check_value("V1", {8'h00, dut.rf.v[1]}, 16'h009C);
        check_value("V2", {8'h00, dut.rf.v[2]}, 16'h0000);    // only V0..V1 loaded
        check_value("I after", {4'h0, i_reg}, 16'h0300);

        run_instruction(16'hA310, 0);
        run_instruction(16'hF265, 0);
        $display("  F265: V0=%h V1=%h V2=%h", dut.rf.v[0], dut.rf.v[1], dut.rf.v[2]);
        check_value("V0", {8'h00, dut.rf.v[0]}, 16'h0001);    // the BCD digits of 156
        check_value("V1", {8'h00, dut.rf.v[1]}, 16'h0005);
        check_value("V2", {8'h00, dut.rf.v[2]}, 16'h0006);
        check_value("V3", {8'h00, dut.rf.v[3]}, 16'h009C);    // not touched
        check_value("V4", {8'h00, dut.rf.v[4]}, 16'h0007);    // not touched

        run_instruction(16'h1224, 0);
        check_value("PC final", {4'h0, pc}, 16'h0224);
        check_value("mem 208", {8'h00, mem.mem[12'h208]}, 16'h00F2);   // the program itself was not overwritten

        // test 9: FX0A - wait for a key
        $display("Test 9: key wait program");
        load_word(12'h200, 16'hF30A);   // V3 = next key pressed
        load_word(12'h202, 16'hF40A);   // V4 = next key pressed
        load_word(12'h204, 16'h6501);   // V5 = 01 (only runs after both key waits)
        load_word(12'h206, 16'h1206);   // jump to self (stop here)

        rst_n = 0;                      // reset: PC back to 200, registers back to 0
        step; step;
        rst_n = 1;
        step;
        keys = 16'h0000;

        // F30A: no key yet, so the cpu must sit in KEY_WAIT
        cpu_en = 1;
        step;
        cpu_en = 0;
        wait_clocks = 0;
        while (state !== KEY_WAIT && wait_clocks < 20) begin
            step;
            wait_clocks = wait_clocks + 1;
        end
        check_value("IR", ir, 16'hF30A);
        wait_clocks_check_state(20, KEY_WAIT);                         // nothing pressed: still waiting
        cpu_en = 1;                                                     // more cpu_en pulses must not start a new fetch
        step;
        cpu_en = 0;
        wait_clocks_check_state(5, KEY_WAIT);
        check_value("V3 waiting", {8'h00, dut.rf.v[3]}, 16'h0000);
        check_value("PC waiting", {4'h0, pc}, 16'h0202);

        keys = 16'h0020;                // key 5 pressed
        step;                           // VX written on this clock
        step;
        $display("  F30A: key 5 pressed -> V3=%h  state=%b", dut.rf.v[3], state);
        check_value("V3", {8'h00, dut.rf.v[3]}, 16'h0005);
        check_value("state", {12'h000, state}, {12'h000, KEY_RELEASE});
        wait_clocks_check_state(20, KEY_RELEASE);                      // still held: wait for the release

        keys = 16'h0000;                // released
        step;
        step;
        check_value("state", {12'h000, state}, {12'h000, IDLE});
        check_value("V3", {8'h00, dut.rf.v[3]}, 16'h0005);              // not changed by the release

        // F40A: two keys already held when it starts - the lowest one wins
        keys = 16'h4100;                // keys 8 and E
        cpu_en = 1;
        step;
        cpu_en = 0;
        wait_clocks = 0;
        while (state !== KEY_RELEASE && wait_clocks < 20) begin
            step;
            wait_clocks = wait_clocks + 1;
        end
        $display("  F40A: keys 8 and E held -> V4=%h  state=%b", dut.rf.v[4], state);
        check_value("IR", ir, 16'hF40A);
        check_value("V4", {8'h00, dut.rf.v[4]}, 16'h0008);
        keys = 16'h4000;                // let go of key 8, still holding E
        wait_clocks_check_state(10, KEY_RELEASE);                      // every key must be released
        check_value("V4", {8'h00, dut.rf.v[4]}, 16'h0008);              // not changed to E
        keys = 16'h0000;
        step;
        step;
        check_value("state", {12'h000, state}, {12'h000, IDLE});

        run_instruction(16'h6501, 0);
        run_instruction(16'h1206, 0);
        check_value("V5", {8'h00, dut.rf.v[5]}, 16'h0001);
        check_value("PC final", {4'h0, pc}, 16'h0206);

        $display("");
        if (errors == 0)
            $display("PASS: all %0d checks passed", checks);
        else
            $display("FAIL: %0d of %0d checks failed", errors, checks);
        $finish;
    end

endmodule