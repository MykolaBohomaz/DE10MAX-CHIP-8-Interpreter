module alu(
    input wire [3:0] op,
    input wire [7:0] vx,
    input wire [7:0] vy,

    output reg flag,
    output reg [7:0] result
);

    reg [8:0] sum;

    always @(*) begin
        flag   = 1'b0;
        result = 8'd0;
        sum    = 9'd0;

        case (op)
            4'h0: result = vy;
            4'h1: result = vx | vy;
            4'h2: result = vx & vy;
            4'h3: result = vx ^ vy;
            4'h4: begin
                sum    = vx + vy;
                result = sum[7:0];
                flag   = sum[8];
            end
            4'h5: begin
                result = vx - vy;
                flag   = (vx >= vy);
            end
            4'h6: begin
                result = vx >> 1;
                flag   = vx[0];
            end
            4'h7: begin
                result = vy - vx;
                flag   = (vy >= vx);
            end
            4'hE: begin
                result = vx << 1;
                flag   = vx[7];
            end
            default: ;
        endcase
    end

endmodule