`timescale 1ns / 1ps

module register_file_tb;

    parameter CLK_PERIOD = 10;

    reg        clk;
    reg        rst_n;
    reg  [3:0] raddr_a, raddr_b;
    wire [7:0] rdata_a, rdata_b;
    reg        write_en;
    reg  [3:0] waddr;
    reg  [7:0] wdata;
    reg        vf_write_en;
    reg  [7:0] vf_wdata;
    wire [7:0] v0;

    integer errors = 0;
    integer checks = 0;
    integer k;

    register_file dut (
        .clk(clk),
        .rst_n(rst_n),
        .raddr_a(raddr_a),
        .rdata_a(rdata_a),
        .raddr_b(raddr_b),
        .rdata_b(rdata_b),
        .write_en(write_en),
        .waddr(waddr),
        .wdata(wdata),
        .vf_write_en(vf_write_en),
        .vf_wdata(vf_wdata),
        .v0(v0)
    );

    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    initial begin
        $dumpfile("register_file_tb.vcd");
        $dumpvars(0, register_file_tb);
        $timeformat(-9, 0, " ns", 0);
    end

    // helper functions
    task step;
        begin
            @(negedge clk);
        end
    endtask

    task check;
        input [8*24:1] what;
        input [7:0]    got;
        input [7:0]    expected;
        begin
            checks = checks + 1;
            if (got !== expected) begin
                errors = errors + 1;
                $display("  FAIL @ %0t: %0s expected %h, got %h", $time, what, expected, got);
            end
        end
    endtask

    // read register r through both ports and check its value
    task check_reg;
        input [3:0] r;
        input [7:0] expected;
        begin
            raddr_a = r;
            raddr_b = r;
            #1;
            check("port A", rdata_a, expected);
            check("port B", rdata_b, expected);
        end
    endtask

    // write one register through the normal write port. Starts on a falling edge so exactly one rising edge does the write
    task write_reg;
        input [3:0] r;
        input [7:0] value;
        begin
            step;
            write_en = 1; waddr = r; wdata = value;
            step;
            write_en = 0;
        end
    endtask

    // test sequence
    initial begin
        rst_n = 0;
        raddr_a = 0; raddr_b = 0;
        write_en = 0; waddr = 0; wdata = 0;
        vf_write_en = 0; vf_wdata = 0;

        // test 1: reset clears all registers
        $display("Test 1: reset clears V0..VF");
        step; step;
        rst_n = 1;
        for (k = 0; k < 16; k = k + 1)
            check_reg(k, 8'h00);

        // test 2: write every register read all back on both ports
        $display("Test 2: write and read back all 16 registers");
        for (k = 0; k < 16; k = k + 1)
            write_reg(k, 8'h10 + k);
        for (k = 0; k < 16; k = k + 1)
            check_reg(k, 8'h10 + k);

        // test 3: two different registers read at the same time
        $display("Test 3: ports A and B read different registers at once");
        raddr_a = 4'h3; raddr_b = 4'hC; #1;
        check("A = V3", rdata_a, 8'h13);
        check("B = VC", rdata_b, 8'h1C);

        // test 4: no write when write_en = 0
        $display("Test 4: no write without write_en");
        step;
        write_en = 0; waddr = 4'h5; wdata = 8'hEE;
        step;
        check_reg(4'h5, 8'h15);

        // test 5: read during a write shows the OLD value until the edge
        $display("Test 5: read old value during write, new value after");
        step;
        raddr_a = 4'h3; write_en = 1; waddr = 4'h3; wdata = 8'hA5; #1;
        check("V3 before edge", rdata_a, 8'h13);
        step; write_en = 0; #1;
        check("V3 after edge", rdata_a, 8'hA5);

        // test 6: VF write changes only VF
        $display("Test 6: vf_write_en writes only VF");
        step;
        vf_write_en = 1; vf_wdata = 8'h01;
        step;
        vf_write_en = 0;
        check_reg(4'hF, 8'h01);
        check_reg(4'hE, 8'h1E);
        check_reg(4'h0, 8'h10);

        // test 7: VF write wins over a normal write to VF in the same clock
        $display("Test 7: flag write wins when both target VF");
        step;
        write_en = 1; waddr = 4'hF; wdata = 8'h77;
        vf_write_en = 1; vf_wdata = 8'h00;
        step;
        write_en = 0; vf_write_en = 0;
        check_reg(4'hF, 8'h00);

        // test 8: normal write to VX and flag write in the same clock (8XY4)
        $display("Test 8: write VX and VF in the same clock");
        step;
        write_en = 1; waddr = 4'h2; wdata = 8'h42;
        vf_write_en = 1; vf_wdata = 8'h01;
        step;
        write_en = 0; vf_write_en = 0;
        check_reg(4'h2, 8'h42);
        check_reg(4'hF, 8'h01);

        // test 9: v0 output always follows V0
        $display("Test 9: v0 output");
        #1; check("v0", v0, 8'h10);
        write_reg(4'h0, 8'h99);
        #1; check("v0 after write", v0, 8'h99);

        // test 10: reset again clears everything
        $display("Test 10: reset clears again");
        step;
        rst_n = 0; step; rst_n = 1;
        for (k = 0; k < 16; k = k + 1)
            check_reg(k, 8'h00);

        $display("");
        if (errors == 0)
            $display("PASS: all %0d checks passed", checks);
        else
            $display("FAIL: %0d of %0d checks failed", errors, checks);
        $finish;
    end

endmodule
