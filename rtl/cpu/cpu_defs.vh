// PC mux select codes (pc_sel)
localparam PC_HOLD  = 3'd0;
localparam PC_PLUS2 = 3'd1;
localparam PC_NNN   = 3'd2;
localparam PC_NNNV  = 3'd3;
localparam PC_STACK = 3'd4;

// Register write source select (reg_sel)
localparam REG_SRC_NN   = 3'd0;
localparam REG_SRC_ADD  = 3'd1;
localparam REG_SRC_RAND = 3'd2;
localparam REG_SRC_ALU  = 3'd3;
localparam REG_SRC_DT   = 3'd4;
localparam REG_SRC_MEM  = 3'd5;
localparam REG_SRC_KEY  = 3'd6;

// I mux select (i_sel)
localparam I_HOLD      = 2'd0;
localparam I_NNN       = 2'd1;
localparam I_VX_PLUS_I = 2'd2;
localparam I_FONT      = 2'd3;

// Memory mux select
localparam MA_PC    = 2'd0;
localparam MA_PC1   = 2'd1;
localparam MA_I_CNT = 2'd2;