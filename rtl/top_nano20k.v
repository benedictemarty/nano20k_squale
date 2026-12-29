// SPDX-License-Identifier: EUPL-1.2
// Tang Nano 20K (Gowin GW2AR-LV18QN88C8/I7) : horloges, HDMI, SDRAM interne, haut-parleur, voyants.
`default_nettype none
module top_nano20k (
    input  wire        clk27,
    input  wire        btn_s1, btn_s2,
    output wire        sd_cs_n, sd_clk, sd_cmd,
    input  wire        sd_dat0,
    input  wire        uart_rx,
    output wire        uart_tx,
    inout  wire        usb_dp, usb_dm,
    output wire        tmds_clk_p, tmds_clk_n,
    output wire [2:0]  tmds_d_p, tmds_d_n,
    output wire        i2s_bck, i2s_ws, i2s_sd, amp_en,
    output wire [5:0]  leds_n,
    // noms imposés par les outils pour la SDRAM du boîtier
    output wire        O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n,
    output wire [10:0] O_sdram_addr,
    output wire [1:0]  O_sdram_ba,
    output wire [3:0]  O_sdram_dqm,
    inout  wire [31:0] IO_sdram_dq
);
    // 135 MHz pour le HDMI, puis 27 MHz par division : les deux horloges des OSER10 ont la même origine
    wire fast, clk, lock;
    rPLL #(.FCLKIN("27"), .IDIV_SEL(0), .FBDIV_SEL(4), .ODIV_SEL(4), .DEVICE("GW2AR-18C")) pll (
        .CLKOUT(fast), .LOCK(lock), .CLKOUTP(), .CLKOUTD(), .CLKOUTD3(), .RESET(1'b0), .RESET_P(1'b0), .CLKIN(clk27), .CLKFB(1'b0),
        .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0), .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0));
    CLKDIV #(.DIV_MODE("5"), .GSREN("false")) div (.CLKOUT(clk), .HCLKIN(fast), .RESETN(lock), .CALIB(1'b0));

    // 12 MHz pour l'USB
    wire usb_clk;
    rPLL #(.FCLKIN("27"), .IDIV_SEL(8), .FBDIV_SEL(3), .ODIV_SEL(64), .DEVICE("GW2AR-18C")) pll_usb (
        .CLKOUT(usb_clk), .LOCK(), .CLKOUTP(), .CLKOUTD(), .CLKOUTD3(), .RESET(1'b0), .RESET_P(1'b0), .CLKIN(clk27), .CLKFB(1'b0),
        .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0), .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0));

    reg [15:0] wait_ = 16'hFFFF;                                 // 2,4 ms
    reg        por = 1'b1;
    reg [1:0]  locked = 2'b00;
    always @(posedge clk) begin
        locked <= {locked[0], lock};
        if (!locked[1]) wait_ <= 16'hFFFF; else if (wait_ != 16'd0) wait_ <= wait_ - 16'd1;
        por <= wait_ != 16'd0;
    end

    wire [31:0] dq_o;
    wire        dq_oe;
    assign IO_sdram_dq = dq_oe ? dq_o : 32'hZZZZZZZZ;
    // horloge inversée, produite dans la broche : par des fils ordinaires, son retard rendait les lectures fausses sur la vraie carte
    ODDR #(.TXCLK_POL(1'b0), .INIT(1'b0)) sdram_clock (.Q0(O_sdram_clk), .Q1(), .D0(1'b0), .D1(1'b1), .TX(1'b0), .CLK(clk));
    assign O_sdram_cke = 1'b1;

    wire [7:0] r, g, b;
    wire [9:0] x, y;
    wire signed [15:0] sample;
    wire       de, hs, vs, running, cart, k7, rx_seen, usb_present, tape_on, disk_on;
    squale_core #(.CHARSET("build/charset.hex"), .ROM("build/monitor.hex")) core (
        .clk(clk), .por(por), .button(btn_s1), .rx(uart_rx), .tx(uart_tx),
        .usb_clk(usb_clk), .usb_dp(usb_dp), .usb_dm(usb_dm), .usb_present(usb_present),
        .button2(btn_s2), .card_cs_n(sd_cs_n), .card_sck(sd_clk), .card_mosi(sd_cmd), .card_miso(sd_dat0),
        .sd_cs_n(O_sdram_cs_n), .sd_ras_n(O_sdram_ras_n), .sd_cas_n(O_sdram_cas_n), .sd_we_n(O_sdram_wen_n),
        .sd_ba(O_sdram_ba), .sd_a(O_sdram_addr), .sd_dqm(O_sdram_dqm), .sd_dq_o(dq_o), .sd_dq_oe(dq_oe), .sd_dq_i(IO_sdram_dq),
        .r(r), .g(g), .b(b), .de(de), .hs(hs), .vs(vs), .x(x), .y(y), .sample(sample), .i2s_bck(i2s_bck), .i2s_ws(i2s_ws), .i2s_sd(i2s_sd),
        .running(running), .cart_present(cart), .k7_led(k7), .rx_seen(rx_seen), .tape_on(tape_on), .disk_on(disk_on));
    assign amp_en = !por;

    wire [9:0] qr, qg, qb;
    hdmi_tx hdmi (.clk(clk), .rst(por), .x(x), .y(y), .r(r), .g(g), .b(b), .de(de), .hs(hs), .vs(vs), .sample(sample), .qr(qr), .qg(qg), .qb(qb));
    serdes s0 (.clk(clk), .fast(fast), .rst(por), .d(qb), .p(tmds_d_p[0]), .n(tmds_d_n[0]));
    serdes s1 (.clk(clk), .fast(fast), .rst(por), .d(qg), .p(tmds_d_p[1]), .n(tmds_d_n[1]));
    serdes s2 (.clk(clk), .fast(fast), .rst(por), .d(qr), .p(tmds_d_p[2]), .n(tmds_d_n[2]));
    serdes sc (.clk(clk), .fast(fast), .rst(por), .d(10'b0000011111), .p(tmds_clk_p), .n(tmds_clk_n));

    reg [24:0] beat;
    reg [21:0] rxt;
    always @(posedge clk) begin
        beat <= por ? 25'd0 : beat + 25'd1;
        rxt  <= por ? 22'd0 : rx_seen ? 22'h3FFFFF : rxt == 22'd0 ? 22'd0 : rxt - 22'd1;
    end
    assign leds_n = ~{usb_present, k7 || tape_on || disk_on, rxt != 22'd0, cart, running, beat[24]};
endmodule

module serdes (input wire clk, fast, rst, input wire [9:0] d, output wire p, n);
    wire q;
    OSER10 #(.GSREN("false"), .LSREN("true")) ser (.Q(q), .D0(d[0]), .D1(d[1]), .D2(d[2]), .D3(d[3]), .D4(d[4]), .D5(d[5]), .D6(d[6]), .D7(d[7]),
        .D8(d[8]), .D9(d[9]), .PCLK(clk), .FCLK(fast), .RESET(rst));
    TLVDS_OBUF buf_ (.I(q), .O(p), .OB(n));
endmodule
`default_nettype wire
