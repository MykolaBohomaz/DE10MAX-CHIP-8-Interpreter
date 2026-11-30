`default_nettype none

module chip8_top (
    input  wire       MAX10_CLK1_50,   // 50 MHz board clock
    input  wire [1:0] KEY,             // push buttons, active low
    input  wire [9:0] SW,                 // game selection switches
    inout  wire [35:0] GPIO,              // keyboard + buzzer
    output wire [3:0] VGA_R, VGA_G, VGA_B,
    output wire       VGA_HS, VGA_VS
);
    // common
    wire         clk = MAX10_CLK1_50;
    wire         rst = ~KEY[0];
    wire         rst_n = ~rst;
    //vga_tim
    wire        [9:0] hcount;
    wire        [9:0] vcount;
    wire        hsync;
    wire        vsync;
    wire        active;
    wire        tick60;
     //display_log wire
    wire [10:0] fb_b_addr;
     //fb
    wire       b_rdata;
    wire [10:0] fb_a_addr;
    wire        fb_a_we;
    wire        fb_a_wdata;
    wire        fb_a_rdata;
     //keyboard
    wire [15:0] keys;
     //sound
     //lfsr
    wire  [7:0] rnd;
    //tick gen
    wire        tick;
    //ram
    wire [11:0] ram_addr;
    wire        ram_we;
    wire [7:0]  ram_wdata;
    wire [7:0]  ram_data_out;
    //loader
    wire   [14:0] load_rom_addr;
    wire   [11:0] load_ram_addr;
    wire   load_ram_we;
    wire   [7:0] load_ram_wdata;
    wire   [10:0] load_fb_addr;
    wire   load_fb_we;
    wire   load_fb_wdata;
    wire   loading;
    //rom_bank
    wire   [7:0] rom_bank_data_out;
    //sprite_engine
    wire        se_busy;
    wire        se_collision;
    wire [11:0] se_ram_addr;
    wire [10:0] se_fb_addr;
    wire        se_fb_we;
    wire        se_fb_wdata;
    //cpu
    wire        cpu_rst_n = ~(rst | loading);
    wire        sound_on;
    wire        se_start_draw;
    wire        se_start_clear;
    wire [7:0]  se_x;
    wire [7:0]  se_y;
    wire [3:0]  se_n;
    wire [11:0] cpu_mem_addr;
    wire [11:0] pc;
    wire [11:0] i_reg;
    wire [15:0] ir;
    wire [3:0]  state;
    wire        cpu_mem_we;
    wire [7:0]  cpu_mem_wdata;


//==========================================================================================
//PERIPHERALS
//==========================================================================================

    vga_timing vga_tim(
              .clk(clk),
              .rst(rst),
              .hcount(hcount),
              .vcount(vcount),
              .hsync(hsync),
              .vsync(vsync),
              .active(active),
              .tick60(tick60)
    );


    display_logic display_log(
              .hcount(hcount),
              .vcount(vcount),
              .hsync(hsync),
              .vsync(vsync),
              .active(active),
              .fb_b_addr(fb_b_addr),
              .fb_b_data(b_rdata),
              .vga_r(VGA_R),
              .vga_b(VGA_B),
              .vga_g(VGA_G),
              .vga_hs(VGA_HS),
              .vga_vs(VGA_VS)
    );

    assign fb_a_addr  = loading ? load_fb_addr  : se_fb_addr;
    assign fb_a_we    = loading ? load_fb_we    : se_fb_we;
    assign fb_a_wdata = loading ? load_fb_wdata : se_fb_wdata;

    fb_mem fb(
              .clk(clk),
              .a_addr(fb_a_addr),
              .a_we(fb_a_we),
              .a_wdata(fb_a_wdata),
              .a_rdata(fb_a_rdata),
              .b_addr(fb_b_addr),
              .b_rdata(b_rdata)
    );

    keyboard_scanner ks(
            .clk(clk),
            .rst_n(rst_n),
            .btn_n(GPIO[15:0]),
            .keys(keys)
    );

    sound u_sound(
            .clk(clk),
            .rst_n(rst_n),
            .sound_on(sound_on),
            .tone(GPIO[16])
    );

    lfsr u_lfsr(
        .clk(clk),
        .rst(rst),
        .rnd(rnd)
    );

    tick_gen u_tick_gen(
         .clk(clk),
         .rst_n(rst_n),
         .tick(tick)
    );

//==========================================================================================
//MEMORY
//==========================================================================================

    assign ram_addr  = loading ? load_ram_addr  : (se_busy ? se_ram_addr : cpu_mem_addr);
    assign ram_we    = loading ? load_ram_we    : (se_busy ? 1'b0 : cpu_mem_we);
    assign ram_wdata = loading ? load_ram_wdata : cpu_mem_wdata;

    chip8_mem ram(
                .clk(clk),
                .rst_n(rst_n),
                .addr(ram_addr),
                .data_in(ram_wdata),
                .write_en(ram_we),
                .data_out(ram_data_out)
    );

    loader u_loader (
                .clk(clk),
                .rst(rst),
                .bank_sel(SW[2:0]),
                .rom_addr(load_rom_addr),
                .rom_rdata(rom_bank_data_out),
                .ram_addr(load_ram_addr), .ram_we(load_ram_we),
                .ram_wdata(load_ram_wdata),
                .fb_addr(load_fb_addr),
                .fb_we(load_fb_we),
                .fb_wdata(load_fb_wdata),
                .loading(loading)
    );

    rom_bank u_rom_bank(
                .clk(clk),
                .addr(load_rom_addr),
                .data_out(rom_bank_data_out)
    );

//==========================================================================================
//CPU
//==========================================================================================

sprite_engine se(
            .clk(clk),
            .rst_n(cpu_rst_n),

    // from the CPU
            .start_draw(se_start_draw),
            .start_clear(se_start_clear),
            .x(se_x),
            .y(se_y),
            .n(se_n),
            .sprite_addr(i_reg),

            .busy(se_busy),
            .collision(se_collision),

    // program RAM
            .ram_addr(se_ram_addr),
            .ram_rdata(ram_data_out),

    // framebuffer port A
            .fb_addr(se_fb_addr),
            .fb_we(se_fb_we),
            .fb_wdata(se_fb_wdata),
            .fb_rdata(fb_a_rdata)
);

cpu u_cpu(
     .clk(clk),
     .rst_n(cpu_rst_n),
     .cpu_en(tick),
     .se_busy(se_busy),
     .se_collision(se_collision),
     .timer_tick(tick60),
     .mem_rdata(ram_data_out),
     .rnd(rnd),
     .keys(keys),

     .sound_on(sound_on),
     .se_start_draw(se_start_draw),
     .se_start_clear(se_start_clear),
     .se_x(se_x),
     .se_y(se_y),
     .se_n(se_n),
     .mem_write_en(cpu_mem_we),
     .mem_wdata(cpu_mem_wdata),
     .mem_addr(cpu_mem_addr),
     .pc(pc),
     .i_reg(i_reg),
     .ir(ir),
     .state(state)
);

endmodule

`default_nettype wire