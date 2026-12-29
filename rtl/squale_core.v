// SPDX-License-Identifier: EUPL-1.2
// Le Squale complet, sans rien de propre au FPGA. Une seule horloge de 27 MHz.
`default_nettype none
module squale_core #(parameter CHARSET = "build/charset.hex", ROM = "build/monitor.hex", BAUD_DIV = 234, SDRAM_INIT = 5400) (
    input  wire        clk, por,
    input  wire        button,          // relance la machine
    input  wire        rx,
    output wire        sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n,
    output wire [1:0]  sd_ba,
    output wire [10:0] sd_a,
    output wire [3:0]  sd_dqm,
    output wire [31:0] sd_dq_o,
    output wire        sd_dq_oe,
    input  wire [31:0] sd_dq_i,
    output wire [7:0]  r, g, b,
    output wire        de, hs, vs,
    output wire signed [15:0] sample,
    output wire        i2s_bck, i2s_ws, i2s_sd,
    output wire        running, cart_present, k7_led, rx_seen
);
    // 7 impulsions pour 108 clk : 1,75 MHz. Une image en contient un nombre entier : la phase est la même à chaque départ.
    reg  [6:0] acc;
    reg        half, ce;
    wire [7:0] sum = {1'b0, acc} + 8'd7;
    always @(posedge clk)
        if (por) begin acc <= 7'd0; ce <= 1'b0; half <= 1'b0; end
        else begin
            ce  <= sum >= 8'd108;
            acc <= sum >= 8'd108 ? sum[6:0] - 7'd108 : sum[6:0];
            if (ce) half <= !half;
        end
    wire cycle = ce && half;                                     // 875 kHz : fin d'un cycle du 6809

    // la machine part toujours au même point du balayage
    wire start, halt, sd_ready;
    reg  run, stop;
    reg  [1:0] btn;
    always @(posedge clk) begin
        btn <= {btn[0], button};
        stop <= halt || btn[1];
        if (por || stop) run <= 1'b0; else if (start && sd_ready) run <= 1'b1;
    end
    wire rst = !run;
    assign running = run;

    wire        irq, cvma, cwe;
    wire [15:0] caddr;
    wire [7:0]  cdin, cdout;
    cpu6809 cpu (.clk(clk), .rst(rst), .cen(cycle), .irq(irq), .firq(1'b0), .nmi(1'b0),
                 .din(cdin), .addr(caddr), .we(cwe), .dout(cdout), .vma(cvma),
                 /* verilator lint_off PINCONNECTEMPTY */ .first() /* verilator lint_on PINCONNECTEMPTY */);

    wire [7:0]  rx_data;
    wire        rx_valid;
    assign rx_seen = rx_valid;
    uart_rx #(.DIV(BAUD_DIV)) uart (.clk(clk), .rst(por), .rx(rx), .data(rx_data), .valid(rx_valid));

    wire [63:0] keys;
    wire [2:0]  mods;
    wire [7:0]  joy1, joy2;
    wire [15:0] cart_last, cart_waddr, cart_offset;
    wire [7:0]  cart_wdata, cart_q, ram_q;
    wire        cart_we, is_ram;
    serial_link link (.clk(clk), .rst(por), .rx(rx_data), .rx_valid(rx_valid), .frame(start), .restarted(!run),
                      .keys(keys), .mods(mods), .joy1(joy1), .joy2(joy2), .halt(halt),
                      .cart_present(cart_present), .cart_last(cart_last), .cart_we(cart_we), .cart_waddr(cart_waddr), .cart_wdata(cart_wdata));

    sdram32 #(.INIT(SDRAM_INIT)) sdram (.clk(clk), .rst(por), .cyc(cycle), .ready(sd_ready),
        .cpu_en(run && cvma && is_ram), .cpu_we(cwe), .cpu_addr(caddr), .cpu_din(cdout), .cpu_q(ram_q),
        .cart_we(cart_we), .cart_waddr(cart_waddr), .cart_wdata(cart_wdata), .cart_addr(cart_offset), .cart_q(cart_q),
        .cs_n(sd_cs_n), .ras_n(sd_ras_n), .cas_n(sd_cas_n), .we_n(sd_we_n), .ba(sd_ba), .a(sd_a), .dqm(sd_dqm),
        .dq_o(sd_dq_o), .dq_oe(sd_dq_oe), .dq_i(sd_dq_i));

    wire [7:0]  px, py;
    wire [3:0]  pixel;
    wire        blank;
    wire [15:0] sound;
    squale_board #(.CHARSET(CHARSET), .ROM(ROM)) board (
        .clk(clk), .rst(rst), .ce(ce), .bus_en(cycle && cvma), .bus_we(cwe), .bus_addr(caddr), .bus_din(cdout), .bus_dout(cdin),
        .is_ram(is_ram), .ram_q(ram_q), .irq(irq), .keys(keys), .ioa(~joy1), .iob(~(joy2 | {1'b0, mods, 4'd0})),
        .cart_present(cart_present), .cart_last(cart_last), .cart_offset(cart_offset), .cart_q(cart_q), .cycle(cycle), .sound(sound),
        .pclk(clk), .px(px), .py(py), .pixel(pixel), .blank(blank), .led(k7_led));

    video_out video (.clk(clk), .rst(por), .start(start), .px(px), .py(py), .pixel(pixel), .blank(blank || !run),
                     .r(r), .g(g), .b(b), .de(de), .hs(hs), .vs(vs));

    reg [1:0] quarter;
    always @(posedge clk) if (por) quarter <= 2'd0; else if (cycle) quarter <= quarter + 2'd1;
    i2s_out i2s (.clk(clk), .rst(por), .tick(cycle && quarter == 2'd0), .sound(sound), .sample(sample),
                 .bck(i2s_bck), .ws(i2s_ws), .sd(i2s_sd));
endmodule
`default_nettype wire
