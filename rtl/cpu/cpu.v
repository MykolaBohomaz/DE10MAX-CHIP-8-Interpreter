module cpu(
    input wire clk,
    input wire rst_n,
    input wire cpu_en,
    input wire se_busy,
    input wire se_collision,
    input wire timer_tick,
    input wire [7:0] mem_rdata,                 // the byte coming back from memory to be loaded into the IR
    input wire [7:0] rnd,
    input wire [15:0] keys,

    output wire sound_on,
    output wire se_start_draw,
    output wire se_start_clear,
    output wire [7:0]  se_x,
    output wire [7:0]  se_y,
    output wire [3:0]  se_n,
    output wire [11:0] mem_addr,
    output reg  [11:0] pc,
    output reg  [11:0] i_reg,
    output reg  [15:0] ir,
    output wire [3:0]  state                     // for debugging purposes only
);

    `include "cpu_defs.vh"

    wire mem_addr_sel;
    wire ir_hi_ld;
    wire ir_lo_ld;
    wire reg_write_en;
    wire vf_write_en;
    wire vx_eq_nn;
    wire vx_eq_vy;
    wire stack_push;
    wire stack_pop;
    wire alu_flag;
    wire vf_sel;
    wire dt_write_en;
    wire st_write_en;
    wire key_pressed;
    wire [7:0] dt;
    wire [7:0] vf_wdata;
    wire [7:0] alu_result;
    wire [3:0] stack_sp;
    wire [1:0]  i_sel;
    wire [2:0]  reg_wsel;
    wire [2:0]  pc_sel;
    wire [7:0]  vx;
    wire [7:0]  vy;
    wire [7:0]  v0;
    wire [3:0]  x = ir[11:8];
    wire [3:0]  y  = ir[7:4];
    wire [7:0]  nn = ir[7:0];
    wire [11:0] stack_top;
    reg  [7:0]  reg_wdata;
    reg  [11:0] pc_next;
    reg  [11:0] i_next;

    control_unit cu (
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
        .stack_push(stack_push),
        .stack_pop(stack_pop),
        .vf_sel(vf_sel),
        .dt_write_en(dt_write_en),
        .st_write_en(st_write_en)
    );

    register_file rf (
        .clk(clk),
        .rst_n(rst_n),
        .raddr_a(x),
        .raddr_b(y),
        .waddr(x),
        .write_en(reg_write_en),
        .wdata(reg_wdata),
        .vf_write_en(vf_write_en),
        .vf_wdata(vf_wdata),
        .rdata_a(vx),
        .rdata_b(vy),
        .v0(v0)
    );

    stack stk (
        .clk(clk),
        .rst_n(rst_n),
        .push(stack_push),
        .pop(stack_pop),
        .push_data(pc),
        .top(stack_top),
        .sp(stack_sp)
    );

    alu alu_u (
        .op(ir[3:0]),
        .vx(vx),
        .vy(vy),
        .flag(alu_flag),
        .result(alu_result)
    );

    timers timer_u (
        .clk(clk),
        .rst_n(rst_n),
        .dt_write_en(dt_write_en),
        .st_write_en(st_write_en),
        .timer_tick(timer_tick),
        .vx(vx),
        .sound_on(sound_on),
        .dt(dt)
    );

    assign se_x = vx;          // sprite x position = value of VX
    assign se_y = vy;          // sprite y position = value of VY
    assign se_n = ir[3:0];     // sprite height = the N in DXYN

    assign vx_eq_nn = (vx == nn);
    assign vx_eq_vy = (vx == vy);
    assign key_pressed = keys[vx[3:0]];

    assign mem_addr = (mem_addr_sel) ? pc + 12'd1 : pc;
    assign vf_wdata = (vf_sel) ? {7'b0 , alu_flag} : {7'b0 , se_collision};

    always @(*) begin
        case (pc_sel)
            PC_HOLD:  pc_next = pc;
            PC_PLUS2: pc_next = pc + 12'd2;
            PC_NNN:   pc_next = ir[11:0];
            PC_NNNV:  pc_next = ir[11:0] + v0;
            PC_STACK: pc_next = stack_top;
            default:  pc_next = pc;
        endcase
    end

    always @(*) begin
        case (reg_wsel)
            REG_SRC_NN:   reg_wdata = nn;
            REG_SRC_ADD:  reg_wdata = vx + nn;
            REG_SRC_RAND: reg_wdata = rnd & nn;
            REG_SRC_ALU:  reg_wdata = alu_result;
            REG_SRC_DT:   reg_wdata = dt;
            default:      reg_wdata = nn;
        endcase
    end

    always @(*) begin
        case (i_sel)
            I_HOLD:      i_next = i_reg;
            I_NNN:       i_next = ir[11:0];
            I_VX_PLUS_I: i_next = i_reg + vx;
            I_FONT:      i_next = 12'h050 + vx[3:0] * 5;
            default:     i_next = i_reg;
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            pc     <= 12'h200;                       // start of program memory NOT 0!
            ir     <= 16'h0000;
            i_reg  <= 12'h000;
        end else begin
            pc     <= pc_next;
            i_reg  <= i_next;
            if (ir_hi_ld) begin
                ir[15:8] <= mem_rdata;
            end
            if (ir_lo_ld) begin
                ir[7:0] <= mem_rdata;
            end
        end
    end

endmodule