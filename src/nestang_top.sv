//
// GBTang top level — Game Boy on Tang Nano 20K / Primer 25K
// Uses MiSTer gb.v core with clock-enable architecture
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
// Clocks
///////////////////////////

wire clk_sys;   // 63 MHz system clock
wire hclk;      // 720p pixel clock: 74.25 MHz
wire hclk5;     // 5x pixel clock: 371.25 MHz
wire clk27;
wire pll_lock;

reg sys_resetn = 0;
reg [7:0] reset_cnt = 255;
always @(posedge clk_sys) begin
    reset_cnt <= reset_cnt == 0 ? 0 : reset_cnt - 1;
    if (reset_cnt == 0)
        sys_resetn <= ~(joy1_btns[5] && joy1_btns[3]);  // Select + Up = reset
end

`ifndef VERILATOR

`ifdef PRIMER
gowin_pll_27 pll_27 (.clkin(sys_clk), .clkout0(clk27));
gowin_pll_nes pll_nes (.clkin(sys_clk), .clkout(clk_sys), .clkoutp(O_sdram_clk), .lock(pll_lock));
`else
assign clk27 = sys_clk;
gowin_pll_nes pll_nes(.clkin(sys_clk), .clkout(clk_sys), .clkoutp(O_sdram_clk), .lock(pll_lock));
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
assign clk_sys = sys_clk;
`endif

///////////////////////////
// Clock Enable Generator
///////////////////////////

wire ce, ce_n, ce_2x;

gb_clkgen clkgen (
    .clk(clk_sys),
    .reset(~sys_resetn),
    .ce(ce),
    .ce_n(ce_n),
    .ce_2x(ce_2x)
);

///////////////////////////
// Controllers
///////////////////////////

wor [11:0] joy1_btns, joy2_btns;

`ifndef VERILATOR
`ifdef CONTROLLER_SNES
controller_snes #(.FREQ(63_000_000)) joy1_snes (
    .clk(clk_sys), .resetn(sys_resetn), .buttons(joy1_btns),
    .joy_strb(joy1_strb), .joy_clk(joy1_clk), .joy_data(joy1_data)
);
controller_snes #(.FREQ(63_000_000)) joy2_snes (
    .clk(clk_sys), .resetn(sys_resetn), .buttons(joy2_btns),
    .joy_strb(joy2_strb), .joy_clk(joy2_clk), .joy_data(joy2_data)
);
`endif

`ifdef CONTROLLER_DS2
controller_ds2 #(.FREQ(63_000_000)) joy1_ds2 (
    .clk(clk_sys), .snes_buttons(joy1_btns),
    .ds_clk(ds_clk), .ds_miso(ds_miso), .ds_mosi(ds_mosi), .ds_cs(ds_cs)
);
controller_ds2 #(.FREQ(63_000_000)) joy2_ds2 (
   .clk(clk_sys), .snes_buttons(joy2_btns),
   .ds_clk(ds_clk2), .ds_miso(ds_miso2), .ds_mosi(ds_mosi2), .ds_cs(ds_cs2)
);
`endif
`endif

///////////////////////////
// Game Boy Core
///////////////////////////

reg gb_reset = 1;

// GB core signals
wire [14:0] gb_ext_bus_addr;
wire        gb_ext_bus_a15;
wire        gb_cart_rd, gb_cart_wr;
wire [7:0]  gb_cart_do;
wire [7:0]  gb_cart_di;
wire        gb_cart_oe;
wire        gb_nCS;
wire [15:0] gb_audio_l, gb_audio_r;
wire        gb_lcd_clkena;
wire [14:0] gb_lcd_data;
wire [1:0]  gb_lcd_data_gb;
wire [1:0]  gb_lcd_mode;
wire        gb_lcd_on;
wire        gb_lcd_vsync;
wire [1:0]  gb_joy_p54;
wire        gb_speed;
wire        gb_DMA_on;

// GB joypad protocol: active-low button state
// joy_p54[0]=0: read buttons {Start, Select, B, A}
// joy_p54[1]=0: read directions {Down, Up, Left, Right}
// SNES joy1_btns: [11:0] = R L X A Right Left Down Up Start Select Y B
wire [3:0] gb_joy_din = ~(
    ({4{~gb_joy_p54[0]}} & {joy1_btns[3], joy1_btns[2], joy1_btns[0], joy1_btns[8]}) |
    ({4{~gb_joy_p54[1]}} & {joy1_btns[5], joy1_btns[4], joy1_btns[6], joy1_btns[7]})
);

gb gameboy (
    .reset(gb_reset),
    .clk_sys(clk_sys),
    .ce(ce), .ce_n(ce_n), .ce_2x(ce_2x),
    .isGBC(1'b0), .isSGB(1'b0), .megaduck(1'b0),
    // Cartridge interface
    .ext_bus_addr(gb_ext_bus_addr), .ext_bus_a15(gb_ext_bus_a15),
    .cart_rd(gb_cart_rd), .cart_wr(gb_cart_wr),
    .cart_do(gb_cart_do), .cart_di(gb_cart_di), .cart_oe(gb_cart_oe),
    .nCS(gb_nCS),
    // Audio
    .audio_l(gb_audio_l), .audio_r(gb_audio_r),
    // Video
    .lcd_clkena(gb_lcd_clkena), .lcd_data(gb_lcd_data),
    .lcd_data_gb(gb_lcd_data_gb), .lcd_mode(gb_lcd_mode),
    .lcd_on(gb_lcd_on), .lcd_vsync(gb_lcd_vsync),
    // Joypad
    .joy_p54(gb_joy_p54), .joy_din(gb_joy_din),
    .speed(gb_speed), .DMA_on(gb_DMA_on),
    // Serial — stub
    .sc_int_clock2(), .serial_clk_in(1'b1),
    .serial_clk_out(), .serial_data_in(1'b1), .serial_data_out()
);

///////////////////////////
// Cartridge / MBC
///////////////////////////

wire ce_cpu = gb_speed ? ce_2x : ce;

wire [22:0] mbc_addr;
wire        cart_ready;
wire        cart_cram_rd, cart_cram_wr;
wire [7:0]  cart_ram_size;
wire        cart_has_save;
wire        cart_isGBC_game, cart_isSGB_game;
wire        cart_ioctl_wait;
wire        cart_dn_write;
wire [16:0] cart_cram_addr;
wire [7:0]  cart_cram_wdata;
wire [7:0]  sdram_dout_b;

reg  [15:0] cart_ioctl_dout;
reg  [24:0] cart_ioctl_addr;
reg         cart_ioctl_wr;

cart_top cart (
    .reset(gb_reset),
    .clk_sys(clk_sys),
    .ce_cpu(ce_cpu), .ce_cpu2x(ce_2x), .speed(gb_speed),
    .megaduck(1'b0), .mapper_sel(3'd0),
    // GB core interface
    .cart_addr(gb_ext_bus_addr), .cart_a15(gb_ext_bus_a15),
    .cart_rd(gb_cart_rd), .cart_wr(gb_cart_wr),
    .cart_do(gb_cart_do), .cart_di(gb_cart_di), .cart_oe(gb_cart_oe),
    .nCS(gb_nCS),
    // ROM address output
    .mbc_addr(mbc_addr),
    .dn_write(cart_dn_write), .cart_ready(cart_ready),
    .cram_rd(cart_cram_rd), .cram_wr(cart_cram_wr),
    // ROM loading
    .cart_download(loading),
    .ram_mask_file(), .ram_size(cart_ram_size),
    .has_save(cart_has_save),
    .isGBC_game(cart_isGBC_game), .isSGB_game(cart_isSGB_game),
    .ioctl_download(loading),
    .ioctl_wr(cart_ioctl_wr), .ioctl_addr(cart_ioctl_addr),
    .ioctl_dout(cart_ioctl_dout), .ioctl_wait(cart_ioctl_wait),
    .img_size({39'd0, loader_byte_cnt}),
    .rom_di(sdram_dout_b),
    // Analog / RTC — stubbed
    .joystick_analog_0(16'd0),
    .ce_32k(1'b0), .RTC_time(33'd0),
    .RTC_timestampOut(), .RTC_savedtimeOut(), .RTC_inuse(),
    // External CRAM (via SDRAM)
    .cram_addr(cart_cram_addr), .cram_wdata(cart_cram_wdata),
    .cram_rdata(sdram_dout_b),
    .rumbling()
);

///////////////////////////
// ROM Loader
///////////////////////////

wire        loading;
wire [7:0]  loader_do;
wire        loader_do_valid;

reg  [24:0] loader_byte_cnt;
reg  [7:0]  loader_byte_buf;
reg         loader_byte_toggle;
reg         loading_r;

// Loader FIFO: bridges iosys byte rate (every 4 clks) to SDRAM rate (every 6 clks).
// With sdram_nes loading=1, weB is level-sensitive (no edge detection needed),
// so we just hold weB high while FIFO has data, and SDRAM writes at each cycle[0].
reg  [7:0]  ldr_fifo_data [0:7];
reg  [21:0] ldr_fifo_addr [0:7];
reg  [2:0]  ldr_fifo_wptr;
reg  [2:0]  ldr_fifo_rptr;
wire        ldr_fifo_empty = (ldr_fifo_wptr == ldr_fifo_rptr);

// SDRAM write output from FIFO drain
reg  [7:0]  loader_data_buf;
reg  [21:0] loader_addr_buf;
wire        loader_wr_active = ~ldr_fifo_empty;

always @(posedge clk_sys) loading_r <= loading;

// FIFO input: accept every byte from iosys immediately
always @(posedge clk_sys) begin
    cart_ioctl_wr <= 0;

    if (~sys_resetn | (~loading & ~loading_r)) begin
        loader_byte_cnt <= 0;
        loader_byte_toggle <= 0;
        ldr_fifo_wptr <= 0;
    end else if (loading & loader_do_valid) begin
        ldr_fifo_data[ldr_fifo_wptr] <= loader_do;
        ldr_fifo_addr[ldr_fifo_wptr] <= loader_byte_cnt[21:0];
        ldr_fifo_wptr <= ldr_fifo_wptr + 1;

        // Buffer pairs for cart_top ioctl (16-bit header parsing)
        if (!loader_byte_toggle) begin
            loader_byte_buf <= loader_do;
            loader_byte_toggle <= 1;
        end else begin
            cart_ioctl_dout <= {loader_do, loader_byte_buf};
            cart_ioctl_addr <= {loader_byte_cnt[24:1], 1'b0};
            cart_ioctl_wr <= 1;
            loader_byte_toggle <= 0;
        end

        loader_byte_cnt <= loader_byte_cnt + 1;
    end
end

// FIFO output: hold each byte for 7 cycles (>= 6-cycle SDRAM period) to guarantee
// at least one cycle[0] captures it. With loading=1 in sdram_nes, weB_d is forced
// to 0 so every cycle[0] with weB high writes (duplicate writes are harmless).
reg [2:0] ldr_drain_cnt;
always @(posedge clk_sys) begin
    if (~sys_resetn | (~loading & ~loading_r)) begin
        ldr_fifo_rptr <= 0;
        ldr_drain_cnt <= 0;
    end else if (!ldr_fifo_empty) begin
        loader_data_buf <= ldr_fifo_data[ldr_fifo_rptr];
        loader_addr_buf <= ldr_fifo_addr[ldr_fifo_rptr];
        if (ldr_drain_cnt == 3'd6) begin
            // Held for 7 cycles (0..6), advance to next byte
            ldr_fifo_rptr <= ldr_fifo_rptr + 1;
            ldr_drain_cnt <= 0;
        end else begin
            ldr_drain_cnt <= ldr_drain_cnt + 1;
        end
    end else begin
        ldr_drain_cnt <= 0;
    end
end

///////////////////////////
// SDRAM
///////////////////////////

wire sdram_busy;
reg  clkref;

always @(posedge clk_sys) begin
    if (ce) clkref <= ~clkref;
end

// CRAM vs ROM address mux (mutually exclusive from CPU)
wire cram_active = cart_cram_rd | cart_cram_wr;
wire [21:0] gb_sdram_addr = cram_active ? {5'b10000, cart_cram_addr} : mbc_addr[21:0];

// IOSys RISC-V softcore
wire        rv_valid;
reg         rv_ready;
wire [22:0] rv_addr;
wire [31:0] rv_wdata;
wire [3:0]  rv_wstrb;
reg  [15:0] rv_dout0;
wire [15:0] rv_dout;
wire [31:0] rv_rdata = {rv_dout, rv_dout0};
reg         rv_valid_r;
reg         rv_word;
reg         rv_req;
wire        rv_req_ack;
reg  [1:0]  rv_ds;
reg         rv_new_req;

sdram_nes sdram_arbiter (
    .clk(clk_sys), .clkref(clkref), .resetn(sys_resetn), .loading(loading), .busy(sdram_busy),

    .SDRAM_DQ(IO_sdram_dq), .SDRAM_A(O_sdram_addr), .SDRAM_BA(O_sdram_ba),
    .SDRAM_nCS(O_sdram_cs_n), .SDRAM_nWE(O_sdram_wen_n), .SDRAM_nRAS(O_sdram_ras_n),
    .SDRAM_nCAS(O_sdram_cas_n), .SDRAM_CKE(O_sdram_cke), .SDRAM_DQM(O_sdram_dqm),

    // Port A — unused
    .addrA(22'd0), .weA(1'b0), .dinA(8'd0),
    .oeA(1'b0), .doutA(dbg_sdram_dout),

    // Port B — ROM/CRAM (gameplay) or loader writes
    .addrB(loading ? loader_addr_buf : gb_sdram_addr),
    .weB(loading ? loader_wr_active : cart_cram_wr),
    .dinB(loading ? loader_data_buf : cart_cram_wdata),
    .oeB(~loading & gb_cart_rd),
    .doutB(sdram_dout_b),

    // RISC-V softcore
    .rv_addr({rv_addr[20:2], rv_word}),
    .rv_din(rv_word ? rv_wdata[31:16] : rv_wdata[15:0]),
    .rv_ds(rv_ds), .rv_dout(rv_dout),
    .rv_req(rv_req), .rv_req_ack(rv_req_ack),
    .rv_we(rv_wstrb != 0)
);

///////////////////////////
// GB Reset
///////////////////////////

always @(posedge clk_sys) begin
    if (~loading && loading_r)
        gb_reset <= 0;
    else if (loading && ~loading_r)
        gb_reset <= 1;
    if (~sys_resetn)
        gb_reset <= 1;
end

///////////////////////////
// Peripherals
///////////////////////////

`ifdef VERILATOR

GameData game_data(
    .clk(clk_sys), .reset(~sys_resetn), .downloading(loading),
    .odata(loader_do), .odata_clk(loader_do_valid));

`else

wire overlay;
wire [10:0] overlay_x;
wire [9:0]  overlay_y;
wire [15:0] overlay_color;

// HDMI output
gameboy2hdmi u_hdmi(
    .clk(clk_sys),
    .resetn(sys_resetn),
    // MiSTer LCD interface (gate during reset so overlay menu works)
    .lcd_clkena(gb_lcd_clkena & ~gb_reset),
    .lcd_data(gb_lcd_data_gb),
    .lcd_vsync(gb_lcd_vsync & ~gb_reset),
    // Audio (MiSTer: signed 16-bit)
    .audio_l(gb_reset ? 16'd0 : gb_audio_l),
    .audio_r(gb_reset ? 16'd0 : gb_audio_r),
    // Config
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
// At 1:1 clock ratio (clk_sys for both iosys and SDRAM), we need wait states
// after SDRAM ack before rv_dout is valid. SDRAM pipeline:
//   cycle[2]=RAS, cycle[4]=CAS+ack(visible cycle[5]), cycle[1]=DATA capture
// rv_dout updated at cycle[1] (non-blocking), valid from cycle[2].
// So after ack at cycle[5], we wait 2 extra cycles (DATA_W1, DATA_W2)
// before capturing rv_dout at cycle[2].
localparam RV_IDLE_REQ0   = 4'd0;
localparam RV_WAIT0_REQ1  = 4'd1;
localparam RV_DATA0_W1    = 4'd2;  // wait: rv_dout not yet valid
localparam RV_DATA0_W2    = 4'd3;  // wait: rv_dout being updated this cycle
localparam RV_DATA0       = 4'd4;  // capture rv_dout -> rv_dout0
localparam RV_WAIT1       = 4'd5;
localparam RV_DATA1_W1    = 4'd6;  // wait: rv_dout not yet valid
localparam RV_DATA1_W2    = 4'd7;  // wait: rv_dout being updated this cycle
localparam RV_DATA1       = 4'd8;  // assert rv_ready
reg [3:0]   rvst;

always @(posedge clk_sys) begin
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
                    rvst <= RV_DATA0_W1;
                end
            end
        end

        RV_DATA0_W1: rvst <= RV_DATA0_W2;
        RV_DATA0_W2: rvst <= RV_DATA0;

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
                    rvst <= RV_DATA1_W1;
            end

        RV_DATA1_W1: rvst <= RV_DATA1_W2;
        RV_DATA1_W2: rvst <= RV_DATA1;

        RV_DATA1: begin
            rv_ready <= 1;
            rvst <= RV_IDLE_REQ0;
        end

        default:;
        endcase
    end
end

// IOSys menu and ROM loading
iosys #(.COLOR_LOGO(15'b01100_00000_01000), .CORE_ID(1), .FREQ(63_000_000))
    iosys (
    .clk(clk_sys), .hclk(hclk), .resetn(sys_resetn),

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

    .flash_loaded_out(flash_loaded_dbg),
    .rv_active_out(rv_active_dbg)
);

`endif

// Port A — unused (was debug, now freed)
wire [7:0] dbg_sdram_dout; // keep wire for port A doutA connection

// First-address diagnostic LEDs
// Capture mbc_addr at the first cart_rd after reset
// LED0 (pin 15): mbc_addr[8] — should be 1 for PC=0x0100
// LED1 (pin 16): |mbc_addr[22:9] — should be 0 for PC=0x0100
reg [22:0] dbg_first_mbc_addr;
reg dbg_first_addr_captured;

always @(posedge clk_sys) begin
    if (gb_reset) begin
        dbg_first_addr_captured <= 0;
    end else if (!dbg_first_addr_captured & gb_cart_rd) begin
        dbg_first_mbc_addr <= mbc_addr;
        dbg_first_addr_captured <= 1;
    end
end

// LED active-low: ON when pin=0
assign led = ~{|dbg_first_mbc_addr[22:9], dbg_first_mbc_addr[8]};

endmodule
