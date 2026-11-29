module register_file(
    input wire clk,
    input wire rst_n,
    input wire write_en,
    input wire vf_write_en,
    input wire [3:0] waddr,
    input wire [3:0] raddr_a,
    input wire [3:0] raddr_b,
    input wire [7:0] wdata,
    input wire [7:0] vf_wdata,

    output wire [7:0] rdata_a,
    output wire [7:0] rdata_b,
    output wire [7:0] v0
);

    reg [7:0] v [0:15];
    integer k;

    assign rdata_a = v[raddr_a];
    assign rdata_b = v[raddr_b];
    assign v0      = v[0];

    always @(posedge clk) begin
        if (!rst_n) begin
            for (k = 0; k < 16; k = k + 1)
                v[k] <= 8'h00;
        end else begin
            if (write_en)
                v[waddr] <= wdata;
            if (vf_write_en)
                v[15] <= vf_wdata;
        end
    end
endmodule
