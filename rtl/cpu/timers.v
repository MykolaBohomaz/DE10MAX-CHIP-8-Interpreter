module timers (
    input wire clk,
    input wire rst_n,
    input wire timer_tick,
    input wire dt_write_en,
    input wire st_write_en,
    input wire [7:0] vx,

    output wire sound_on,
    output reg [7:0] dt
);

    reg [7:0] st;

    assign sound_on = (st != 8'd0);

    always @(posedge clk) begin
        if (!rst_n) begin
            dt <= 8'd0;
            st <= 8'd0;
        end else begin
            if (dt_write_en) begin
                dt <= vx;
            end else if (timer_tick && (dt != 8'd0)) begin
                dt <= dt - 8'b1;
            end

            if (st_write_en) begin
                st <= vx;
            end else if (timer_tick && (st != 8'd0)) begin
                st <= st - 8'b1;
            end
        end
    end

endmodule