// SPDX-License-Identifier: EUPL-1.2
// Carte mère du Squale sans son processeur ni sa mémoire vive : décodage d'adresses, moniteur, vidéo, clavier, cartouche, son.
// D'après celle de ulx3s_squale ; mémoire vive et cartouche sont ici en SDRAM, hors de ce module.
// Décodage relevé sur le schéma (U4, U10) : F000 EF9365, F010 REG1, F020 et F030 points lus, F040 PIA, F050 ACIA, F060 AY.
`default_nettype none
module squale_board #(parameter CHARSET = "build/charset.hex", ROM = "build/monitor.hex") (
    input  wire        clk, rst,
    input  wire        ce,          // 1,75 MHz
    input  wire        other_rom,   // second moniteur
    // bus : adresse stable pendant tout le cycle, bus_en un clk à la fin, donnée lue valable deux clk après l'adresse
    input  wire        bus_en, bus_we,  // bus_en : jamais pendant un cycle interne du 6809
    input  wire [15:0] bus_addr,
    input  wire [7:0]  bus_din,
    output reg  [7:0]  bus_dout,
    output wire        is_ram,
    input  wire [7:0]  ram_q,
    output wire        irq,
    // clavier : 8 rangées (PB) de 8 places (PA), 1 = enfoncée ; ports A et B de l'AY, actifs à 0
    input  wire [63:0] keys,
    input  wire [7:0]  ioa, iob,
    // cartouche ; plus courte que 64 Kio, elle se répète
    input  wire        cart_present,
    input  wire [15:0] cart_last,       // taille moins un
    output reg  [15:0] cart_offset,
    input  wire [7:0]  cart_q,
    input  wire        cycle,           // fin de chaque cycle du 6809
    output wire [15:0] sound,
    // affichage
    input  wire        pclk,
    input  wire [7:0]  px, py,
    output wire [3:0]  pixel,
    output wire        blank,       // aucun affichage : écriture rapide
    output wire        led,
    // ACIA : cassette et modem
    input  wire        rxd, dcd, rx_fast,
    output wire        rts, opened, reading, sent,
    output wire [7:0]  sent_data,
    output wire        tape_mode, line_taken,
    // imprimante : octet au front descendant de CB2, acquitté par CB1
    output reg         prn,
    output wire [7:0]  prn_data,
    input  wire        prn_ack,
    // disquettes
    input  wire        por,
    input  wire [1:0]  present, protect,
    output wire [1:0]  written,
    output wire        disk_on,
    output wire        disk_req, disk_we,
    output wire [20:0] disk_addr,
    output wire [7:0]  disk_din,
    input  wire        disk_ok,
    input  wire [31:0] disk_q
);
    wire io     = bus_addr[15:8] == 8'hF0 && !bus_addr[7];
    assign is_ram = bus_addr[15:12] != 4'hF;
    wire is_rom = bus_addr[15:12] == 4'hF && bus_addr[11:8] != 4'd0;
    wire [7:0] cs = io ? 8'd1 << bus_addr[6:4] : 8'd0;
    wire wr = bus_en && bus_we;
    wire rd = bus_en && !bus_we;

    reg [7:0] reg1;                                              // U66
    assign led = reg1[6];
    always @(posedge clk) if (rst) reg1 <= 8'd0; else if (wr && cs[1]) reg1 <= bus_din;

    reg [7:0] rom [0:16383];                                     // deux moniteurs de 8 Kio
    reg [7:0] rom_q;
    initial $readmemh(ROM, rom);
    always @(posedge clk) rom_q <= rom[{other_rom, reg1[7], bus_addr[11:0]}];

    wire [7:0]  gdp_q;
    wire [15:0] latch;
    wire        white, blk, vb, all, dw, black, mfree;
    wire [13:0] maddr;
    wire [3:0]  msel;
    reg         fast;
    assign blank = fast;
    always @(posedge clk) if (rst) fast <= 1'b0; else if (wr && cs[0] && bus_addr[3:0] == 4'd1) fast <= bus_din[2];
    squale_video #(.CHARSET(CHARSET)) video (
        .clk(clk), .rst(rst), .ce(ce), .wr(wr && cs[0]), .rd(rd && cs[0]), .addr(bus_addr[3:0]), .din(bus_din), .dout(gdp_q),
        .irq(irq), .color(reg1[3:0]), .latch(latch), .lpck(1'b0), .white(white), .blk(blk), .vb(vb), .all(all),
        .pclk(pclk), .px(px), .py(py), .pixel(pixel), .dw(dw), .black(black), .mfree(mfree), .maddr(maddr), .msel(msel));

    // U75, clavier : une touche relie une ligne de PA, mise à 0, à une ligne de PB
    wire [7:0] kbd_q, lines, kpb;
    reg  [7:0] sense;
    wire       kca2, cart_rst;
    integer i;
    always @* for (i = 0; i < 8; i = i + 1) sense[i] = !(|(keys[8*i +: 8] & ~lines));
    pia6821 u75 (.clk(clk), .rst(rst), .en(cycle), .cs(bus_en && cs[4] && bus_addr[2]), .we(bus_we), .rs(bus_addr[1:0]), .din(bus_din), .dout(kbd_q),
                 .pa_in(8'hFF), .pb_in(sense), .pa(lines), .pb(kpb), .ca1(1'b0), .cb1(1'b0), .ca2(kca2), .cb2(cart_rst),
                 /* verilator lint_off PINCONNECTEMPTY */ .b_out() /* verilator lint_on PINCONNECTEMPTY */);

    // U72 et compteurs U73, U74 : cartouche sur le port A, imprimante sur le port B
    wire [7:0]  cart_pia_q, cpa, prt;
    wire        cart_ck, strobe, prt_out;
    reg         strobe_d;
    assign prn_data = prt;
    always @(posedge clk) begin strobe_d <= rst || strobe; prn <= !rst && strobe_d && !strobe && prt_out; end
    reg  [15:0] cart_addr;
    reg         cart_ck_d;
    always @(posedge clk) begin
        cart_ck_d <= cart_ck;
        if (rst || cart_rst) begin cart_addr <= 16'd0; cart_offset <= 16'd0; end
        else if (cart_ck_d && !cart_ck) begin
            cart_addr <= cart_addr + 16'd1;
            cart_offset <= cart_addr == 16'hFFFF || cart_offset == cart_last ? 16'd0 : cart_offset + 16'd1;
        end
    end
    pia6821 u72 (.clk(clk), .rst(rst), .en(cycle), .cs(bus_en && cs[4] && bus_addr[3]), .we(bus_we), .rs(bus_addr[1:0]), .din(bus_din), .dout(cart_pia_q),
                 .pa_in(cart_present ? cart_q : 8'hFF)                        /* sinon lignes au niveau haut */, .pb_in(8'hFF), .pa(cpa), .pb(prt), .ca1(1'b0), .cb1(!prn_ack), .ca2(cart_ck), .cb2(strobe), .b_out(prt_out));

    // ACIA : l'ouverture est la première écriture de réglage qui suit une réinitialisation
    wire [7:0] acia_q;
    wire       acia_held;
    assign tape_mode  = reg1[4];
    assign line_taken = reg1[5];
    assign opened  = wr && cs[5] && !bus_addr[0] && acia_held && bus_din[1:0] != 2'd3;
    assign reading = bus_din[6:5] == 2'd2;
    acia6850 acia (.clk(clk), .rst(rst), .en(cycle), .cs(bus_en && cs[5]), .we(bus_we), .rs(bus_addr[0]), .din(bus_din), .dout(acia_q),
                   .rxd(rxd), .dcd(dcd), .rx_fast(rx_fast), .tx_fast(reg1[4]), .rts(rts), .held(acia_held),
                   /* verilator lint_off PINCONNECTEMPTY */ .txd() /* verilator lint_on PINCONNECTEMPTY */, .sent(sent), .data(sent_data));

    // carte contrôleur en option, branchée à la première disquette : WD1770 en F080, son PIA en F088
    reg        fitted;
    always @(posedge clk) if (por) fitted <= 1'b0; else if (present != 2'd0) fitted <= 1'b1;
    wire       fd = bus_addr[15:4] == 12'hF08 && fitted;
    wire [7:0] fdc_q, fpia_q, fport;                             // port B : lecteurs 3 à 0, face, simple densité
    pia6821 fpia (.clk(clk), .rst(rst), .en(cycle), .cs(bus_en && fd && bus_addr[3]), .we(bus_we), .rs(bus_addr[1:0]), .din(bus_din), .dout(fpia_q),
                  /* verilator lint_off PINCONNECTEMPTY */ .pa(), .ca2(), .cb2(), .b_out(), /* verilator lint_on PINCONNECTEMPTY */
                  .pa_in(8'hFF), .pb_in(8'hFF), .pb(fport), .ca1(1'b0), .cb1(1'b0));
    wd1770 fdc (.clk(clk), .rst(rst), .por(por), .cycle(cycle), .cs(bus_en && fd && !bus_addr[3]), .we(bus_we), .rs(bus_addr[1:0]), .din(bus_din), .dout(fdc_q),
                .selected(fport[3:0] != 4'd0), .drive(fport[3] ? 2'd0 : fport[2] ? 2'd1 : fport[1] ? 2'd2 : 2'd3), .side(fport[4]), .dd(!fport[5]),
                .present(present), .protect(protect), .written(written), .motor(disk_on),
                .mreq(disk_req), .mwe(disk_we), .maddr(disk_addr), .mdin(disk_din), .mack(disk_ok), .mq(disk_q));

    wire [7:0] ay_q;
    reg [1:0] quarter;
    always @(posedge clk) if (rst) quarter <= 2'd0; else if (cycle) quarter <= quarter + 2'd1;
    ay8910 u65 (.clk(clk), .rst(rst), .wr(wr && cs[6]), .a0(bus_addr[0]), .din(bus_din), .dout(ay_q), .ioa(ioa), .iob(iob),
                .tick(cycle && quarter == 2'd3), .sound(sound));

    always @* begin
        bus_dout = 8'hFF;
        if (is_ram) bus_dout = ram_q;
        if (is_rom) bus_dout = rom_q;
        if (cs[0]) bus_dout = gdp_q;
        if (cs[2]) bus_dout = {latch[3:0], latch[7:4]};
        if (cs[3]) bus_dout = {latch[11:8], latch[15:12]};
        if (cs[4]) bus_dout = bus_addr[2] ? kbd_q : bus_addr[3] ? cart_pia_q : 8'hFF;
        if (cs[5]) bus_dout = acia_q;
        if (cs[6]) bus_dout = ay_q;
        if (fd) bus_dout = bus_addr[3] ? fpia_q : fdc_q;
    end
endmodule
`default_nettype wire
