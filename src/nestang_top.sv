//
// GBTang top level — Game Boy on Tang Nano 20K / Primer 25K
// Based on NESTang by nand2mario, converted to Game Boy using VerilogBoy
//

import configPackage::*;

module nestang_top (
    input sys_clk,

    // UART
    input UART_RXD,
    output UART_TXD,

    // LEDs
    output [1:0] led,

    // SDRAM
    output O_sdram_clk,
    output O_sdram_cke,
    output O_sdram_cs_n,
    output O_sdram_cas_n,
    output O_sdram_ras_n,
    output O_sdram_wen_n,
    inout [SDRAM_DATA_WIDTH-1:0] IO_sdram_dq,
    output [SDRAM_ROW_WIDTH-1:0] O_sdram_addr,
    output [1:0] O_sdram_ba,
    output [SDRAM_DATA_WIDTH/8-1:0] O_sdram_dqm,

    // MicroSD
    output sd_clk,
    inout  sd_cmd,
    input  sd_dat0,
    output sd_dat1,
    output sd_dat2,
    output sd_dat3,

    // SPI flash
    output flash_spi_cs_n,
    input flash_spi_miso,
    output flash_spi_mosi,
    output flash_spi_clk,
    output flash_spi_wp_n,
    output flash_spi_hold_n,

`ifdef CONTROLLER_SNES
    output joy1_strb,
    output joy1_clk,
    input joy1_data,
    output joy2_strb,
    output joy2_clk,
    input joy2_data,
`endif

`ifdef CONTROLLER_DS2
    output ds_clk,
    input ds_miso,
    output ds_mosi,
    output ds_cs,
    output ds_clk2,
    input ds_miso2,
    output ds_mosi2,
    output ds_cs2,
`endif

    // HDMI TX
    output       tmds_clk_n,
    output       tmds_clk_p,
    output [2:0] tmds_d_n,
    output [2:0] tmds_d_p
);

///////////////////////////
// Game Boy signals
///////////////////////////

reg gb_reset = 1;
reg clkref;

// Game Boy external bus (cartridge interface from boy.v)
wire [15:0] gb_a;
wire [7:0] gb_dout;
wire [7:0] gb_din;
wire gb_wr, gb_rd;

// Game Boy video
wire gameboy_hs;
wire gameboy_vs;
wire gameboy_cpl;
wire [1:0] gameboy_pixel;
wire gameboy_valid;

// Game Boy audio
wire [15:0] gameboy_left;
wire [15:0] gameboy_right;

// SDRAM
wire sdram_busy;

// Loader
wire loading;
wire [7:0] loader_do;
wire loader_do_valid;
wire [21:0] loader_addr;
wire [7:0] loader_write_data;
reg loading_r;
always @(posedge clk) loading_r <= loading;
wire loader_reset = loading & ~loading_r;
wire loader_write;
wire [63:0] loader_flags;
wire loader_done, loader_fail;
wire loader_busy;

// IOSys RISC-V softcore
wire        rv_valid;
reg         rv_ready;
wire [22:0] rv_addr;
wire [31:0] rv_wdata;
wire [3:0]  rv_wstrb;
reg  [15:0] rv_dout0;
wire [31:0] rv_rdata = {rv_dout, rv_dout0};
reg         rv_valid_r;
reg         rv_word;
reg         rv_req;
wire        rv_req_ack;
wire [15:0] rv_dout;
reg [1:0]   rv_ds;
reg         rv_new_req;

// Controllers — SNES layout [11:0] = R L X A Right Left Down Up Start Select Y B
wor [11:0] joy1_btns, joy2_btns;

// Game Boy button mapping from SNES controller layout
// gb_key[7:0] active-high: Down Up Left Right Start Select B A
wire [7:0] gb_key = {joy1_btns[5], joy1_btns[4], joy1_btns[6], joy1_btns[7],
                     joy1_btns[3], joy1_btns[2], joy1_btns[0], joy1_btns[8]};

///////////////////////////
// Clocks
///////////////////////////

wire clk;       // ~4.219 MHz Game Boy clock
wire fclk;      // 3x clk = ~12.656 MHz SDRAM clock
wire hclk;      // 720p pixel clock: 74.25 MHz
wire hclk5;     // 5x pixel clock: 371.25 MHz
wire clk27;

reg sys_resetn = 0;
reg [7:0] reset_cnt = 255;
always @(posedge clk) begin
    reset_cnt <= reset_cnt == 0 ? 0 : reset_cnt - 1;
    if (reset_cnt == 0)
        sys_resetn <= ~(joy1_btns[5] && joy1_btns[3]);  // Select + Up = reset
end

`ifndef VERILATOR

`ifdef PRIMER
gowin_pll_27 pll_27 (.clkin(sys_clk), .clkout0(clk27));
gowin_pll_nes pll_nes (.clkin(sys_clk), .clkout0(clk), .clkout1(fclk), .clkout2(O_sdram_clk));
`else
assign clk27 = sys_clk;
gowin_pll_nes pll_nes(.clkin(sys_clk), .clkoutd3(clk), .clkout(fclk), .clkoutp(O_sdram_clk));
`endif

gowin_pll_hdmi pll_hdmi (
    .clkin(clk27),
    .clkout(hclk5)
);

CLKDIV #(.DIV_MODE(5)) div5 (
    .CLKOUT(hclk),
    .HCLKIN(hclk5),
    .RESETN(sys_resetn),
    .CALIB(1'b0)
);

`else
assign clk = sys_clk;
assign fclk = sys_clk;
`endif

///////////////////////////
// MBC5 bank controller
///////////////////////////

wire [22:14] mbc_rom_a;
wire [16:13] mbc_ram_a;
wire mbc_rom_cs_n;
wire mbc_ram_cs_n;

mbc5 mbc(
    .vb_clk(clk),
    .vb_a(gb_a[15:12]),
    .vb_d(gb_dout),
    .vb_wr(gb_wr),
    .vb_rd(gb_rd),
    .vb_rst(gb_reset),
    .rom_a(mbc_rom_a),
    .ram_a(mbc_ram_a),
    .rom_cs_n(mbc_rom_cs_n),
    .ram_cs_n(mbc_ram_cs_n)
);

// Translate Game Boy 16-bit address to 22-bit SDRAM address
// ROM: 0x000000+ (bank bits [22:14] from MBC5, lower [13:0] from gb_a)
// RAM: 0x200000+ (bank bits [16:13] from MBC5, lower [12:0] from gb_a)
wire [21:0] gb_sdram_addr = ~mbc_rom_cs_n ? {mbc_rom_a, gb_a[13:0]} :
                            ~mbc_ram_cs_n ? {5'b10000, mbc_ram_a, gb_a[12:0]} :
                            22'd0;

wire gb_sdram_rd = (~mbc_rom_cs_n | ~mbc_ram_cs_n) & gb_rd;
wire gb_sdram_wr = ~mbc_ram_cs_n & gb_wr;  // only cartridge RAM is writable

///////////////////////////
// VerilogBoy Game Boy core
///////////////////////////

boy VerilogBoy(
    .clk(clk),
    .rst(gb_reset),
    .phi(),
    // Cartridge interface
    .a(gb_a),
    .dout(gb_dout),
    .din(gb_din),
    .wr(gb_wr),
    .rd(gb_rd),
    // Keyboard input
    .key(gb_key),
    // LCD output
    .hs(gameboy_hs),
    .vs(gameboy_vs),
    .cpl(gameboy_cpl),
    .pixel(gameboy_pixel),
    .valid(gameboy_valid),
    // Sound output
    .left(gameboy_left),
    .right(gameboy_right),
    // Debug
    .done(),
    .fault()
);

///////////////////////////
// Loader buffering
///////////////////////////

reg loader_write_mem;
reg [7:0] loader_write_data_mem;
reg [21:0] loader_addr_mem;
reg loader_write_r;

always @(posedge clk) begin
    loader_write_mem <= 0;
    loader_write_r <= loader_write;

    loader_write_mem <= loader_write || loader_write_r;   // width 2
    if (loader_write) begin
        loader_addr_mem <= loader_addr;
        loader_write_data_mem <= loader_write_data;
    end
end

///////////////////////////
// SDRAM arbiter
///////////////////////////

sdram_nes sdram_arbiter (
    .clk(fclk), .clkref(clkref), .resetn(sys_resetn), .busy(sdram_busy),

    .SDRAM_DQ(IO_sdram_dq), .SDRAM_A(O_sdram_addr), .SDRAM_BA(O_sdram_ba),
    .SDRAM_nCS(O_sdram_cs_n), .SDRAM_nWE(O_sdram_wen_n), .SDRAM_nRAS(O_sdram_ras_n),
    .SDRAM_nCAS(O_sdram_cas_n), .SDRAM_CKE(O_sdram_cke), .SDRAM_DQM(O_sdram_dqm),

    // Port A — unused (VerilogBoy handles VRAM internally)
    .addrA(22'd0), .weA(1'b0), .dinA(8'd0),
    .oeA(1'b0), .doutA(),

    // Port B — Game Boy external bus + ROM loader
    .addrB(loading ? loader_addr_mem : gb_sdram_addr),
    .weB(loader_write_mem || gb_sdram_wr),
    .dinB(loading ? loader_write_data_mem : gb_dout),
    .oeB(~loading & gb_sdram_rd),
    .doutB(gb_din),

    // IOSys RISC-V softcore
    .rv_addr({rv_addr[20:2], rv_word}),
    .rv_din(rv_word ? rv_wdata[31:16] : rv_wdata[15:0]),
    .rv_ds(rv_ds), .rv_dout(rv_dout),
    .rv_req(rv_req), .rv_req_ack(rv_req_ack),
    .rv_we(rv_wstrb != 0)
);

///////////////////////////
// ROM loader
///////////////////////////

GameLoader loader(
    .clk(clk), .reset(~sys_resetn | loader_reset), .downloading(loading),
    .filetype(8'd0), .is_bios(1'b0), .invert_mirroring(1'b0),
    .indata(loader_do), .indata_clk(loader_do_valid),

    .mem_addr(loader_addr), .mem_data(loader_write_data), .mem_write(loader_write),
    .bios_download(),
    .mapper_flags(loader_flags), .busy(loader_busy), .done(loader_done),
    .error(loader_fail), .rom_loaded(),
    .o_mapper()
);

///////////////////////////
// Clock ref and reset
///////////////////////////

always @(posedge clk) begin
    clkref <= ~clkref;
    if (~loading && loading_r) begin
        gb_reset <= 0;
        clkref <= 1;
    end else if (loading && ~loading_r)
        gb_reset <= 1;
    if (~sys_resetn)
        gb_reset <= 1;
end

///////////////////////////
// Peripherals
///////////////////////////

`ifdef VERILATOR

GameData game_data(
    .clk(clk), .reset(~sys_resetn), .downloading(loading),
    .odata(loader_do), .odata_clk(loader_do_valid));

`else

wire overlay;
wire [10:0] overlay_x;
wire [9:0]  overlay_y;
wire [15:0] overlay_color;

// HDMI output
gameboy2hdmi u_hdmi(
    .clk(clk),
    .resetn(sys_resetn),
    .gameboy_hs(gameboy_hs),
    .gameboy_vs(gameboy_vs),
    .gameboy_cpl(gameboy_cpl),
    .gameboy_pixel(gameboy_pixel),
    .gameboy_valid(gameboy_valid),
    .gameboy_left(gameboy_left),
    .gameboy_right(gameboy_right),
    .i_reg_aspect_ratio(1'b0),
    .overlay(overlay),
    .overlay_x(overlay_x),
    .overlay_y(overlay_y),
    .overlay_color(overlay_color),
    .clk_pixel(hclk),
    .clk_5x_pixel(hclk5),
    .tmds_clk_n(tmds_clk_n),
    .tmds_clk_p(tmds_clk_p),
    .tmds_d_n(tmds_d_n),
    .tmds_d_p(tmds_d_p)
);

// IOSys RISC-V state machine
localparam RV_IDLE_REQ0 = 3'd0;
localparam RV_WAIT0_REQ1 = 3'd1;
localparam RV_DATA0 = 3'd2;
localparam RV_WAIT1 = 3'd3;
localparam RV_DATA1 = 3'd4;
reg [2:0]   rvst;

always @(posedge clk) begin
    if (~sys_resetn) begin
        rvst <= RV_IDLE_REQ0;
        rv_ready <= 0;
    end else begin
        reg write = rv_wstrb != 0;
        reg rv_new_req_t = rv_valid & ~rv_valid_r;
        if (rv_new_req_t) rv_new_req <= 1;

        rv_ready <= 0;
        rv_valid_r <= rv_valid;

        case (rvst)
        RV_IDLE_REQ0: if (rv_new_req || rv_new_req_t) begin
            rv_new_req <= 0;
            rv_req <= ~rv_req;
            if (write && rv_wstrb[1:0] == 2'b0) begin
                rv_word <= 1;
                rv_ds <= rv_wstrb[3:2];
                rvst <= RV_WAIT1;
            end else begin
                rv_word <= 0;
                if (write)
                    rv_ds <= rv_wstrb[1:0];
                else
                    rv_ds <= 2'b11;
                rvst <= RV_WAIT0_REQ1;
            end
        end

        RV_WAIT0_REQ1: begin
            if (rv_req == rv_req_ack) begin
                rv_req <= ~rv_req;
                rv_word <= 1;
                if (write) begin
                    rvst <= RV_WAIT1;
                    if (rv_wstrb[3:2] == 2'b0) begin
                        rv_req <= rv_req;
                        rv_ready <= 1;
                        rvst <= RV_IDLE_REQ0;
                    end
                    rv_ds <= rv_wstrb[3:2];
                end else begin
                    rv_ds <= 2'b11;
                    rvst <= RV_DATA0;
                end
            end
        end

        RV_DATA0: begin
            rv_dout0 <= rv_dout;
            rvst <= RV_WAIT1;
        end

        RV_WAIT1:
            if (rv_req == rv_req_ack) begin
                if (write) begin
                    rv_ready <= 1;
                    rvst <= RV_IDLE_REQ0;
                end else
                    rvst <= RV_DATA1;
            end

        RV_DATA1: begin
            rv_ready <= 1;
            rvst <= RV_IDLE_REQ0;
        end

        default:;
        endcase
    end
end

// IOSys menu and ROM loading
iosys #(.COLOR_LOGO(15'b01100_00000_01000), .CORE_ID(3), .FREQ(4_000_000))
    iosys (
    .clk(clk), .hclk(hclk), .resetn(sys_resetn),

    .overlay(overlay), .overlay_x(overlay_x), .overlay_y(overlay_y),
    .overlay_color(overlay_color),
    .joy1(joy1_btns), .joy2(joy2_btns),

    .rom_loading(loading), .rom_do(loader_do), .rom_do_valid(loader_do_valid),
    .ram_busy(sdram_busy),

    .rv_valid(rv_valid), .rv_ready(rv_ready), .rv_addr(rv_addr),
    .rv_wdata(rv_wdata), .rv_wstrb(rv_wstrb), .rv_rdata(rv_rdata),

    .flash_spi_cs_n(flash_spi_cs_n), .flash_spi_miso(flash_spi_miso),
    .flash_spi_mosi(flash_spi_mosi), .flash_spi_clk(flash_spi_clk),
    .flash_spi_wp_n(flash_spi_wp_n), .flash_spi_hold_n(flash_spi_hold_n),

    .uart_tx(UART_TXD), .uart_rx(UART_RXD),

    .sd_clk(sd_clk), .sd_cmd(sd_cmd), .sd_dat0(sd_dat0), .sd_dat1(sd_dat1),
    .sd_dat2(sd_dat2), .sd_dat3(sd_dat3),

    .o_reg_enhanced_apu(),

    // Wishbone — unused (no cheat wizard)
    .i_wb_ack(1'b0),
    .i_wb_stall(1'b0),
    .i_wb_idata(32'd0),
    .i_wb_err(1'b0),
    .o_wb_cyc(),
    .o_wb_stb(),
    .o_wb_we(),
    .o_wb_err(1'b0),
    .o_wb_addr(),
    .o_wb_odata(),
    .o_wb_sel(),

    .o_cheats_enabled(),
    .o_cheats_loaded(),
    .o_dbg_led(),
    .o_sys_type(),
    .o_reg_aspect_ratio(),
    .o_reg_load_bsram()
);

// Controller input
`ifdef CONTROLLER_SNES
controller_snes joy1_snes (
    .clk(clk), .resetn(sys_resetn), .buttons(joy1_btns),
    .joy_strb(joy1_strb), .joy_clk(joy1_clk), .joy_data(joy1_data)
);
controller_snes joy2_snes (
    .clk(clk), .resetn(sys_resetn), .buttons(joy2_btns),
    .joy_strb(joy2_strb), .joy_clk(joy2_clk), .joy_data(joy2_data)
);
`endif

`ifdef CONTROLLER_DS2
controller_ds2 joy1_ds2 (
    .clk(clk), .snes_buttons(joy1_btns),
    .ds_clk(ds_clk), .ds_miso(ds_miso), .ds_mosi(ds_mosi), .ds_cs(ds_cs)
);
controller_ds2 joy2_ds2 (
   .clk(clk), .snes_buttons(joy2_btns),
   .ds_clk(ds_clk2), .ds_miso(ds_miso2), .ds_mosi(ds_mosi2), .ds_cs(ds_cs2)
);
`endif

`endif

// LED: heartbeat + ROM loaded indicator
reg [23:0] led_cnt;
always @(posedge clk) led_cnt <= led_cnt + 1;
assign led = {~loader_done, led_cnt[23]};

endmodule
