module cpu(
    input wire clk,
    input wire rst_n,
    input wire cpu_en,                    // one clock pulse that starts the next instruction
    input wire se_busy,                   // from the sprite engine, CPU waits in DRAW_WAIT until it drops
    input wire se_collision,              // from the sprite engine, used to set VF when drawing sprites
    input wire timer_tick,                // one clock pulse at 60Hz, counts DT and ST down by 1
    input wire [7:0] mem_rdata,           // the byte coming back from memory to be loaded into the IR
    input wire [7:0] rnd,                 // random byte from LFSR used by CXNN instruction
    input wire [15:0] keys,               // keypade state from keyboard scanner, one bit per key

    output wire sound_on,                 // 1 while sounds timer is 0, drives buzzer
    output wire se_start_draw,            // to sprite engine, starts DXYN draw
    output wire se_start_clear,           // to sprite engine, starts 00E0 screen clear
    output wire mem_write_en,             // to memory, 1 = write mem_wdata to mem_addr
    output wire [7:0]  mem_wdata,         // to memory, the byte to write to memory
    output wire [7:0]  se_x,              // to sprite engine, x position of sprite
    output wire [7:0]  se_y,              // to sprite engine, y position of sprite
    output wire [3:0]  se_n,              // to sprite engine, sprite height in rows
    output reg  [11:0] mem_addr,          // to memory, the address to read or write
    output reg  [11:0] pc,                // program counter, address of the next instruction
    output reg  [11:0] i_reg,             // index reguster, points at sprite data/memory
    output reg  [15:0] ir,                // instruction register, the 2 byte instruction being exec
    output wire [3:0]  state              // for debugging purposes only
);

    `include "cpu_defs.vh"

    integer k;                            // for the for loop

    wire ir_hi_ld;                        //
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
    wire cnt_clr;
    wire cnt_inc;
    wire reg_idx_cnt;
    wire mem_wsel;
    wire any_key;
    wire [1:0]  mem_addr_sel;
    wire [3:0]  reg_raddr_a;
    wire [3:0]  reg_waddr;
    wire [7:0]  dt;
    wire [7:0]  vf_wdata;
    wire [7:0]  alu_result;
    wire [3:0]  stack_sp;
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
    reg  [3:0]  key_num;
    reg  [7:0]  bcd_digit;
    reg  [7:0]  reg_wdata;
    reg  [11:0] pc_next;
    reg  [11:0] i_next;
    reg  [3:0]  mem_cnt;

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
        .st_write_en(st_write_en),
        .mem_write_en(mem_write_en),
        .reg_idx_cnt(reg_idx_cnt),
        .cnt_clr(cnt_clr),
        .cnt_inc(cnt_inc),
        .mem_wsel(mem_wsel),
        .mem_cnt(mem_cnt),
        .any_key(any_key)
    );

    register_file rf (
        .clk(clk),
        .rst_n(rst_n),
        .raddr_a(reg_raddr_a),
        .raddr_b(y),
        .waddr(reg_waddr),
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
    assign any_key = |keys;                 // apparently we need "reduction or" its a weird thing used in logic design

    assign vf_wdata = (vf_sel) ? {7'b0 , alu_flag} : {7'b0 , se_collision};
    assign reg_raddr_a = (reg_idx_cnt) ? mem_cnt : x;
    assign reg_waddr  = (reg_idx_cnt) ? mem_cnt : x;

    assign mem_wdata = (mem_wsel) ? bcd_digit : vx;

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
            REG_SRC_MEM:  reg_wdata = mem_rdata;
            REG_SRC_KEY:  reg_wdata = {4'b0, key_num};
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

    always @(*) begin
        case (mem_addr_sel)
            MA_PC:    mem_addr = pc;
            MA_PC1:   mem_addr = pc + 12'd1;
            MA_I_CNT: mem_addr = i_reg + mem_cnt;
            default:  mem_addr = pc;
        endcase
    end

    always @(*) begin
        case (mem_cnt)
            4'd0:    bcd_digit = vx / 100;                           // the hunderds
            4'd1:    bcd_digit = (vx / 10) % 10;                     // the tens
            4'd2:    bcd_digit = vx % 10;                            // the ones
            default: bcd_digit = 8'd0;                               // defualt case
        endcase
    end

    always @(*) begin
        key_num = 4'd0;
        for (k = 15; k >= 0; k = k - 1) begin
            if (keys[k]) begin
                key_num = k[3:0];
            end
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            pc      <= 12'h200;                       // start of program memory NOT 0!
            ir      <= 16'h0000;
            i_reg   <= 12'h000;
            mem_cnt <= 4'h0;
        end else begin
            pc     <= pc_next;
            i_reg  <= i_next;
            if (ir_hi_ld) begin
                ir[15:8] <= mem_rdata;
            end
            if (ir_lo_ld) begin
                ir[7:0] <= mem_rdata;
            end
            if (cnt_clr) begin
                mem_cnt <= 4'h0;
            end else if (cnt_inc) begin
                mem_cnt <= mem_cnt + 4'h1;
            end
        end
    end

endmodule