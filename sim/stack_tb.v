`timescale 1ns / 1ps

// this tb tests the stack on its own: push and pop, last in first out,
// top shows the most recently pushed address straight away (combinational)

module stack_tb;

    parameter CLK_PERIOD = 10;

    // signals
    reg         clk;
    reg         rst_n;
    reg         push;
    reg         pop;
    reg  [11:0] push_data;

    wire [3:0]  sp;
    wire [11:0] top;

    integer errors = 0;
    integer checks = 0;
    integer k;

    // dut
    stack dut (
        .clk(clk),
        .rst_n(rst_n),
        .push(push),
        .pop(pop),
        .push_data(push_data),
        .sp(sp),
        .top(top)
    );

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    // waveform dump
    initial begin
        $dumpfile("stack_tb.vcd");
        $dumpvars(0, stack_tb);
        $timeformat(-9, 0, " ns", 0);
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

    task do_push;                    // push one address (one clock)
        input [11:0] value;
        begin
            push = 1; push_data = value;
            step;
            push = 0;
        end
    endtask

    task do_pop;                     // pop one address (one clock)
        begin
            pop = 1;
            step;
            pop = 0;
        end
    endtask

    // test
    initial begin
        rst_n     = 0;
        push      = 0;
        pop       = 0;
        push_data = 12'h000;

        // test 1: reset empties the stack
        $display("Test 1: reset");
        step; step;
        rst_n = 1;
        step;
        check_value("SP", {12'h000, sp}, 16'h0000);

        // test 2: push three addresses, top always shows the last one
        $display("Test 2: push 111, 222, 333");
        do_push(12'h111);
        check_value("SP", {12'h000, sp}, 16'h0001);
        check_value("top", {4'h0, top}, 16'h0111);
        do_push(12'h222);
        check_value("SP", {12'h000, sp}, 16'h0002);
        check_value("top", {4'h0, top}, 16'h0222);
        do_push(12'h333);
        check_value("SP", {12'h000, sp}, 16'h0003);
        check_value("top", {4'h0, top}, 16'h0333);

        // test 3: pop - last in, first out
        $display("Test 3: pop in reverse order");
        do_pop;
        check_value("SP", {12'h000, sp}, 16'h0002);
        check_value("top", {4'h0, top}, 16'h0222);
        do_pop;
        check_value("SP", {12'h000, sp}, 16'h0001);
        check_value("top", {4'h0, top}, 16'h0111);

        // test 4: a push after a pop overwrites the freed slot
        $display("Test 4: push after pop");
        do_push(12'h444);
        check_value("SP", {12'h000, sp}, 16'h0002);
        check_value("top", {4'h0, top}, 16'h0444);
        do_pop;
        do_pop;
        check_value("SP", {12'h000, sp}, 16'h0000);

        // test 5: no push and no pop - nothing changes
        $display("Test 5: idle clocks change nothing");
        do_push(12'h555);
        step; step; step;
        check_value("SP", {12'h000, sp}, 16'h0001);
        check_value("top", {4'h0, top}, 16'h0555);
        do_pop;

        // test 6: 15 nested calls, then 15 returns in reverse order
        // (16 would make SP wrap back to 0 - a full stack looks empty)
        $display("Test 6: 15 pushes, 15 pops");
        for (k = 0; k < 15; k = k + 1)
            do_push(12'h200 + 2 * k);
        check_value("SP", {12'h000, sp}, 16'h000F);
        for (k = 14; k >= 0; k = k - 1) begin
            check_value("top", {4'h0, top}, 16'h0200 + 2 * k);
            do_pop;
        end
        check_value("SP", {12'h000, sp}, 16'h0000);

        $display("");
        if (errors == 0)
            $display("PASS: all %0d checks passed", checks);
        else
            $display("FAIL: %0d of %0d checks failed", errors, checks);
        $finish;
    end

endmodule