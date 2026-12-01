module control_unit(
    input wire clk,
    input wire rst_n,
    input wire cpu_en,                    // one clock pulse that starts the next instruction
    input wire se_busy,                   // from the sprite engine, CPU waits in DRAW_WAIT until it drops
    input wire vx_eq_nn,                  // 1 if VX == NN, decides the 3XNN and 4XNN instructions
    input wire vx_eq_vy,                  // 1 if VX == VY, decides the 5XY0 and 9XY0 instructions
    input wire key_pressed,               // if key numbered by VX is held, decides EX9E and EXAI
    input wire any_key,                   // if any key is held, used by KEY_WAIT and KEY_RELEASE
    input wire [3:0]  mem_cnt,            // memory loop counter, compared to find last 2 bytes of FX33/FX55/FX65
    input wire [15:0] ir,                 // instruction register, the 2 byte instruction being exec

    output reg mem_write_en,              // write a byte to memory this clock FX33/FX55
    output reg mem_wsel,                  // memory wite data mux
    output reg cnt_clr,                   // reset the counter loop to 0, FX33/FX55/FX65
    output reg cnt_inc,                   // increment the counter loop by 1, FX33/FX55/FX65
    output reg reg_idx_cnt,               // use mem_cnt as register number intead of X FX55/FX65
    output reg vf_sel,                    // VF mux, sprite collision bit or ALU flag (carry/borrow)
    output reg [3:0] state,               // current FSM state
    output reg [1:0] mem_addr_sel,        // memory address mux
    output reg ir_hi_ld,                  // load first instruction byte into high byte of IR (FETCH2)
    output reg ir_lo_ld,                  // load second instruction byte into high byte of IR (FETCH3)
    output reg [2:0] pc_sel,              // program counter mux
    output reg reg_write_en,              // write a value into V register at this clock
    output reg [2:0] reg_wsel,            // register write data mux basically which value is written
    output reg [1:0] i_sel,               // I mux, NNN (ANNN), I + VX (FX1E), or the font address (FX29)
    output reg se_start_draw,             // start drawing a sprite (DXYN)
    output reg se_start_clear,            // start clearing a sprite (00E0)
    output reg vf_write_en,               // write VF register this clock
    output reg stack_push,                // push the PC onto stack
    output reg stack_pop,                 // pop the stack
    output reg dt_write_en,               // load the delay timer with VX (FX15)
    output reg st_write_en                // load the sound timer with VX (FX18)
);

    `include "cpu_defs.vh"

    localparam IDLE =        4'b0000;
    localparam FETCH1 =      4'b0001;
    localparam FETCH2 =      4'b0010;
    localparam FETCH3 =      4'b0011;
    localparam EXECUTE =     4'b0100;
    localparam MEM =         4'b0101;
    localparam DRAW_WAIT =   4'b0110;
    localparam VBLANK_WAIT = 4'b0111;
    localparam KEY_WAIT    = 4'b1000;
    localparam KEY_RELEASE = 4'b1001;
    localparam MEM_LOAD    = 4'b1010;

    wire [3:0] op = ir[15:12];              // first hex digit, which instruction group (0-F)
    wire [7:0] nn = ir[7:0];                // last 2 digits, the number NN or which E/F instruction
    wire [3:0] n  = ir[3:0];                // last digit, sprite height for DXYN, ALU operation for 8XYN
    wire [3:0] x  = ir[11:8];               // second digit, register number X
    wire       mem_last = (nn == 8'h33) ? (mem_cnt == 4'd2) : (mem_cnt == x);       // 1 on the last byte of the memory loop

    always @(*) begin
        mem_addr_sel   = MA_PC;
        ir_hi_ld       = 1'b0;
        ir_lo_ld       = 1'b0;
        pc_sel         = PC_HOLD;
        reg_write_en   = 1'b0;
        reg_wsel       = REG_SRC_NN;
        i_sel          = I_HOLD;
        se_start_draw  = 1'b0;
        se_start_clear = 1'b0;
        vf_write_en    = 1'b0;
        stack_push     = 1'b0;
        stack_pop      = 1'b0;
        vf_sel         = 1'b0;
        dt_write_en    = 1'b0;
        st_write_en    = 1'b0;
        mem_write_en   = 1'b0;
        mem_wsel       = 1'b0;
        cnt_clr        = 1'b0;
        cnt_inc        = 1'b0;
        reg_idx_cnt    = 1'b0;

        case (state)
            IDLE: ;                          // no control signals asserted, default values are already set
            FETCH1: ;                        // no control signals asserted, default values are already set
            FETCH2: begin
                mem_addr_sel = MA_PC1;
                ir_hi_ld =     1'b1;
            end
            FETCH3: begin
                ir_lo_ld =     1'b1;
                pc_sel =       PC_PLUS2;
            end
            EXECUTE: begin
                case (op)
                    4'h0: begin
                        if (ir == 16'h00E0) begin
                            se_start_clear = 1'b1;
                        end else if (ir == 16'h00EE) begin
                            stack_pop = 1'b1;
                            pc_sel = PC_STACK;
                        end
                    end
                    4'h1: pc_sel = PC_NNN;        // set to NNN code
                    4'h2: begin
                        stack_push = 1'b1;
                        pc_sel = PC_NNN;
                    end
                    4'h6: begin
                        reg_write_en = 1'b1;
                        reg_wsel =     REG_SRC_NN;
                    end
                    4'h7: begin
                        reg_write_en = 1'b1;
                        reg_wsel =     REG_SRC_ADD;
                    end
                    4'hA: i_sel = I_NNN;
                    4'hB: pc_sel = PC_NNNV;
                    4'hC: begin
                        reg_write_en = 1'b1;
                        reg_wsel = REG_SRC_RAND;
                    end
                    4'hD: se_start_draw = 1'b1;
                    4'h3: begin
                        if (vx_eq_nn) pc_sel = PC_PLUS2;
                    end
                    4'h4: begin
                        if (!vx_eq_nn) pc_sel = PC_PLUS2;
                    end
                    4'h5: begin
                        if (vx_eq_vy) pc_sel = PC_PLUS2;
                    end
                    4'h9: begin
                        if (!vx_eq_vy) pc_sel = PC_PLUS2;
                    end
                    4'h8: begin
                        case (n)
                            4'h0, 4'h1, 4'h2, 4'h3: begin
                                reg_write_en = 1'b1;
                                reg_wsel =     REG_SRC_ALU;
                            end
                            4'h4, 4'h5, 4'h6, 4'h7, 4'hE: begin
                                reg_write_en = 1'b1;
                                reg_wsel =     REG_SRC_ALU;
                                vf_write_en =  1'b1;
                                vf_sel =       1'b1;
                            end
                            default: ;
                        endcase
                    end
                    4'hE: begin
                        case (nn)
                            8'h9E: begin
                                if(key_pressed) pc_sel = PC_PLUS2;
                            end
                            8'hA1: begin
                                if(!key_pressed) pc_sel = PC_PLUS2;
                            end
                            default: ;
                        endcase
                    end
                    4'hF: begin
                        case (nn)
                            8'h1E: i_sel = I_VX_PLUS_I;
                            8'h29: i_sel = I_FONT;
                            8'h07: begin
                                reg_write_en = 1'b1;
                                reg_wsel =     REG_SRC_DT;
                            end
                            8'h15: dt_write_en = 1'b1;
                            8'h18: st_write_en = 1'b1;
                            8'h33, 8'h55, 8'h65: cnt_clr = 1'b1;
                            default: ;
                        endcase
                    end
                    default: ;
                endcase
            end
            MEM: begin
                mem_addr_sel = MA_I_CNT;
                case (nn)
                    8'h33: begin
                        mem_write_en = 1'b1;
                        mem_wsel     = 1'b1;
                        if (!mem_last) cnt_inc = 1'b1;
                    end
                    8'h55: begin
                        mem_write_en = 1'b1;
                        reg_idx_cnt  = 1'b1;
                        if (!mem_last) cnt_inc = 1'b1;
                    end
                    default: ;
                endcase
            end
            DRAW_WAIT: begin
                if (!se_busy && op == 4'hD) begin
                    vf_write_en = 1'b1;
                end
            end
            KEY_WAIT: begin
                if (any_key) begin
                    reg_write_en = 1'b1;
                    reg_wsel     = REG_SRC_KEY;
                end
            end
            KEY_RELEASE: ;
            MEM_LOAD: begin
                mem_addr_sel = MA_I_CNT;
                reg_write_en = 1'b1;
                reg_wsel     = REG_SRC_MEM;
                reg_idx_cnt  = 1'b1;
                if (!mem_last) cnt_inc = 1'b1;
            end
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
        end else begin
            case (state)
                IDLE: begin
                    if (cpu_en) begin
                        state <= FETCH1;
                    end else begin
                        state <= IDLE;
                    end
                end
                FETCH1: begin
                    state <= FETCH2;
                end
                FETCH2: begin
                    state <= FETCH3;
                end
                FETCH3: begin
                    state <= EXECUTE;
                end
                EXECUTE: begin
                    if (se_start_draw || se_start_clear) begin
                        state <= DRAW_WAIT;
                    end else if (cnt_clr) begin
                        state <= MEM;
                    end else if (op == 4'hF && nn == 8'h0A) begin
                        state <= KEY_WAIT;
                    end else begin
                        state <= IDLE;
                    end
                end
                MEM: begin
                    if (nn == 8'h65) begin
                        state <= MEM_LOAD;
                    end else if (mem_last) begin
                        state <= IDLE;
                    end else begin
                        state <= MEM;
                    end
                end
                DRAW_WAIT: begin
                    if (se_busy) begin
                        state <= DRAW_WAIT;
                    end else begin
                        state <= IDLE;
                    end
                end
                KEY_WAIT: begin
                    if (any_key) begin
                        state <= KEY_RELEASE;
                    end else begin
                        state <= KEY_WAIT;
                    end
                end
                KEY_RELEASE: begin
                    if (any_key) begin
                        state <= KEY_RELEASE;
                    end else begin
                        state <= IDLE;
                    end
                end
                MEM_LOAD: begin
                    if (mem_last) begin
                        state <= IDLE;
                    end else begin
                        state <= MEM;
                    end
                end
                default: begin
                    state <= IDLE;
                end
            endcase
        end
    end
endmodule
