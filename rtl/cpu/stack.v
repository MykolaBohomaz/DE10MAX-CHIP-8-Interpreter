module stack(
    input wire clk,
    input wire rst_n,
    input wire push,
    input wire pop,
    input wire [11:0] push_data,

    output reg [3:0] sp,
    output wire [11:0] top
);

    reg [11:0] slots [0:15];

    assign top = slots[sp - 4'b1];

    always @(posedge clk) begin
        if(!rst_n) begin
            sp <= 4'b0;
        end else begin
            if (push) begin
                slots[sp] <= push_data;
                sp <= sp + 4'b1;
            end else if (pop) begin
                sp <= sp - 4'b1;
            end
        end
    end

endmodule
