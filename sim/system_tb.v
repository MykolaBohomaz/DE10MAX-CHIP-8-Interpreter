`timescale 1ns / 1ps

// this tb tests the cpu together with the memory, the sprite engine and a
// framebuffer: it runs the 0123 program from mem/rom.hex and checks the screen
//
// the framebuffer is a simple model here (2048 x 1 bit, 1 clock read latency,
// same as the real one). the screen starts completely full, so 00E0 must clear
// it before the digits are drawn.
//
// the ram address comes from the sprite engine while it is busy, otherwise
// from the cpu - the top level needs the same mux.

module system_tb;

    parameter CLK_PERIOD = 10;
    parameter N_INSTR    = 16;

    localparam IDLE = 4'b0000;

    // signals
    reg         clk;
    reg         rst_n;
    reg         cpu_en;

    wire [11:0] cpu_mem_addr;
    wire [7:0]  mem_rdata;
    wire [11:0] pc;
    wire [11:0] i_reg;
    wire [15:0] ir;
    wire [3:0]  state;

    // cpu <-> sprite engine
    wire        se_start_draw;
    wire        se_start_clear;
    wire [7:0]  se_x;
    wire [7:0]  se_y;
    wire [3:0]  se_n;
    wire        se_busy;
    wire        se_collision;
    wire [11:0] se_ram_addr;

    // sprite engine <-> framebuffer
    wire [10:0] fb_addr;
    wire        fb_we;
    wire        fb_wdata;
    reg         fb_rdata;

    integer errors = 0;
    integer checks = 0;
    integer k, xx, yy;
    integer wait_clocks;
    integer pixel_fails = 0;

    // expected screen rows 12..16, columns 10..28 (typed by hand from the font)
    reg [8*19-1:0] exp_row [0:4];

    // dut and the rest of the system
    cpu dut (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_en(cpu_en),
        .mem_rdata(mem_rdata),
        .se_busy(se_busy),
        .se_collision(se_collision),
        .se_start_draw(se_start_draw),
        .se_start_clear(se_start_clear),
        .se_x(se_x),
        .se_y(se_y),
        .se_n(se_n),
        .mem_addr(cpu_mem_addr),
        .pc(pc),
        .i_reg(i_reg),
        .ir(ir),
        .state(state)
    );

    sprite_engine se (
        .clk(clk),
        .rst_n(rst_n),
        .start_draw(se_start_draw),
        .start_clear(se_start_clear),
        .x(se_x),
        .y(se_y),
        .n(se_n),
        .sprite_addr(i_reg),
        .busy(se_busy),
        .collision(se_collision),
        .ram_addr(se_ram_addr),
        .ram_rdata(mem_rdata),
        .fb_addr(fb_addr),
        .fb_we(fb_we),
        .fb_wdata(fb_wdata),
        .fb_rdata(fb_rdata)
    );

    // ram - the sprite engine uses it while busy, otherwise the cpu
    chip8_mem mem (
        .clk(clk),
        .addr(se_busy ? se_ram_addr : cpu_mem_addr),
        .write_en(1'b0),              // no writes yet
        .data_in(8'h00),
        .data_out(mem_rdata)
    );

    // framebuffer model - 64 x 32 pixels, 1 clock read latency
    reg fb [0:2047];
    always @(posedge clk) begin
        fb_rdata <= fb[fb_addr];
        if (fb_we)
            fb[fb_addr] <= fb_wdata;
    end

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    // waveform dump
    initial begin
        $dumpfile("system_tb.vcd");
        $dumpvars(0, system_tb);
        $timeformat(-9, 0, " ns", 0);
    end

    // expected values
    initial begin
        //               "0"  "1"  "2"  "3"   (x = 10, 15, 20, 25)
        exp_row[0] = "####...#..####.####";
        exp_row[1] = "#..#..##.....#....#";
        exp_row[2] = "#..#...#..####.####";
        exp_row[3] = "#..#...#..#.......#";
        exp_row[4] = "####..###.####.####";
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

    function pixel;                  // read one pixel of the framebuffer model
        input integer px;
        input integer py;
        begin
            pixel = fb[py * 64 + px];
        end
    endfunction

    // test
    initial begin
        rst_n  = 0;
        cpu_en = 0;

        // the screen starts full, so 00E0 has something to clear
        for (k = 0; k < 2048; k = k + 1)
            fb[k] = 1'b1;

        step; step;
        rst_n = 1;
        step;

        // Test 1: run the program, one instruction per cpu_en pulse
        $display("Test 1: run %0d instructions", N_INSTR);
        for (k = 0; k < N_INSTR; k = k + 1) begin
            cpu_en = 1;
            step;
            cpu_en = 0;

            // wait until the instruction is finished: back in IDLE
            // (a draw takes much longer than other instructions)
            step;
            wait_clocks = 0;
            while (state !== IDLE && wait_clocks < 5000) begin
                step;
                wait_clocks = wait_clocks + 1;
            end
            if (state !== IDLE) begin
                errors = errors + 1;
                $display("  FAIL @ %0t: instruction %0d never finished (state = %b)", $time, k + 1, state);
            end else
                $display("  #%0d  IR=%h  took %0d clocks", k + 1, ir, wait_clocks + 2);
        end

        // Test 2: print the screen
        $display("Test 2: screen");
        for (yy = 0; yy < 32; yy = yy + 1) begin
            $write("  ");
            for (xx = 0; xx < 64; xx = xx + 1)
                $write("%s", pixel(xx, yy) ? "#" : ".");
            $write("\n");
        end

        // Test 3: check every pixel - the digits where expected, everything else off
        $display("Test 3: check pixels");
        for (yy = 0; yy < 32; yy = yy + 1)
            for (xx = 0; xx < 64; xx = xx + 1) begin
                checks = checks + 1;
                if (yy >= 12 && yy <= 16 && xx >= 10 && xx <= 28) begin
                    // character (xx - 10) of the expected row; strings are stored last character first
                    if (pixel(xx, yy) !== (exp_row[yy - 12][(18 - (xx - 10)) * 8 +: 8] == "#")) begin
                        errors = errors + 1;
                        pixel_fails = pixel_fails + 1;
                        if (pixel_fails <= 10) $display("  FAIL: pixel (%0d,%0d) wrong", xx, yy);
                    end
                end else if (pixel(xx, yy) !== 1'b0) begin
                    errors = errors + 1;
                    pixel_fails = pixel_fails + 1;
                    if (pixel_fails <= 10) $display("  FAIL: pixel (%0d,%0d) should be off", xx, yy);
                end
            end

        if (pixel_fails > 10)
            $display("  ... and %0d more wrong pixels", pixel_fails - 10);

        // Test 4: registers
        $display("Test 4: registers");
        check_value("V0", {8'h00, dut.rf.v[0]},  16'h0019);
        check_value("VF", {8'h00, dut.rf.v[15]}, 16'h0000);   // no sprite overlapped another
        check_value("I",  {4'h0, i_reg},         16'h005F);

        $display("");
        if (errors == 0)
            $display("PASS: all %0d checks passed", checks);
        else
            $display("FAIL: %0d of %0d checks failed", errors, checks);
        $finish;
    end

endmodule