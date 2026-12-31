// SPDX-License-Identifier: EUPL-1.2
// Le Squale complet, sans rien de propre au FPGA. Une seule horloge de 27 MHz.
`default_nettype none
module squale_core #(parameter CHARSET = "build/charset.hex", ROM = "build/monitor.hex", BAUD_DIV = 234, FAST_DIV = 27, SDRAM_INIT = 5400, SECOND = 27_000_000) (
    input  wire        clk, por,
    input  wire        button,          // relance la machine
    input  wire        rx,
    output wire        tx,
    input  wire        button2,         // menu
    input  wire        usb_clk,         // 12 MHz
    inout  wire        usb_dp, usb_dm,
    output wire        usb_present,
    output wire        card_cs_n, card_sck, card_mosi,
    input  wire        card_miso,
    output wire        sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n,
    output wire [1:0]  sd_ba,
    output wire [10:0] sd_a,
    output wire [3:0]  sd_dqm,
    output wire [31:0] sd_dq_o,
    output wire        sd_dq_oe,
    input  wire [31:0] sd_dq_i,
    output wire [7:0]  r, g, b,
    output wire        de, hs, vs,
    output wire [9:0]  x, y,
    output wire signed [15:0] sample,
    output wire        i2s_bck, i2s_ws, i2s_sd,
    output wire        running, cart_present, k7_led, rx_seen, tape_on, disk_on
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
    wire start, halt, sd_ready, sd_halt;
    wire u_restart;
    reg  run, stop;
    reg  [1:0] btn;
    always @(posedge clk) begin
        btn <= {btn[0], button};
        stop <= halt || sd_halt || btn[1] || u_restart;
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
    uart_rx #(.DIV(BAUD_DIV), .FAST_DIV(FAST_DIV)) uart (.clk(clk), .rst(por), .fast(baud), .rx(rx), .data(rx_data), .valid(rx_valid));

    wire        baud, dumping, dump, printer, prn, prn_ack;
    wire [7:0]  prn_data;
    wire [15:0] dump_len;
    wire [1:0]  present, protect, modified, written, disk_req, disk_we, disk_ok;
    wire [20:0] disk_addr0, pc_waddr, pc_raddr;
    wire [7:0]  disk_din0, disk_din1;
    wire [31:0] disk_q;
    wire        pc_write, pc_read;
    // second accès à la mémoire des disquettes : le PC, ou la carte SD quand ni lui ni le contrôleur ne demandent rien
    wire        sd_mreq, sd_mack, sd_drive, sd_start, sd_done, menu_disks, menu_drive, menu_boot, disk_eject;
    wire [20:0] sd_maddr;
    wire [7:0]  sd_mdin;
    reg         sd_turn;                                         // tenu jusqu'à la réponse
    always @(posedge clk) if (por) sd_turn <= 1'b0; else if (!sd_turn) sd_turn <= sd_mreq && !pc_write && !pc_read; else if (disk_ok[1]) sd_turn <= 1'b0;
    assign sd_mack = disk_ok[1] && sd_turn;
    assign disk_req[1] = sd_turn ? sd_mreq && !disk_req[0] : pc_write || pc_read;
    assign disk_we[1]  = sd_turn || pc_write;

    wire [63:0] keys;
    wire [2:0]  mods;
    wire [7:0]  joy1, joy2;
    wire [15:0] cart_last, cart_offset;
    wire [20:0] cart_waddr, tape_size, tape_addr;
    wire        tape_we, rewind, fast, tape_rd, tape_ok, carrier, char_valid, hello, char_taken;
    wire [7:0]  tape_q, sent_data;
    wire        rxd, dcd, rts, opened, reading, sent, tape_mode, line_taken;
    wire [7:0]  cart_wdata, cart_q, ram_q;
    wire        cart_we, is_ram;
    wire        menu_open, menu_toggle, menu_ok, menu_esc, eject, scan, load, sd_busy, sd_loaded, sd_ok, sd_we;
    wire [1:0]  sd_error;
    wire [5:0]  sd_index, sd_count;
    wire [10:0] name_addr;
    wire [7:0]  name_q, sd_wdata, px, py;
    wire [15:0] sd_last, sd_waddr;
    wire        box;
    wire [3:0]  color;
    wire [9:0]  hc, vc;
    reg  [7:0]  joyd;
    always @(posedge clk) joyd <= por ? 8'd0 : joy1;
    wire [7:0]  joyp = joy1 & ~joyd;                             // manette 1, fronts
    sd_cart #(.SECOND(SECOND)) card (.clk(clk), .rst(por), .scan(scan), .load(load), .index(sd_index), .busy(sd_busy), .error(sd_error), .count(sd_count),
        .name_addr(name_addr), .name_q(name_q), .halt(sd_halt), .loaded(sd_loaded), .loaded_ok(sd_ok), .last(sd_last),
        .we(sd_we), .waddr(sd_waddr), .wdata(sd_wdata), 
        .disks(menu_disks), .drive(menu_drive), .disk_drive(sd_drive), .disk_start(sd_start), .disk_done(sd_done), .mreq(sd_mreq), .maddr(sd_maddr), .mdin(sd_mdin), .mack(sd_mack),
        .cs_n(card_cs_n), .sck(card_sck), .mosi(card_mosi), .miso(card_miso));
    wire [63:0] u_keys;
    wire [2:0]  u_mods;
    wire [7:0]  u_joy;
    wire        u_toggle, u_up, u_down, u_left, u_right, u_ok, u_esc;
    wire        other_rom, m_restart, m_rewind, m_turbo;
    wire [3:0]  volume;
    usb_input usb (.clk(clk), .rst(por), .usb_clk(usb_clk), .usb_dp(usb_dp), .usb_dm(usb_dm), .menu_open(menu_open),
        .keys(u_keys), .mods(u_mods), .joy(u_joy), .restart(u_restart),
        .menu_toggle(u_toggle), .menu_up(u_up), .menu_down(u_down), .menu_left(u_left), .menu_right(u_right), .menu_ok(u_ok), .menu_esc(u_esc), .present(usb_present));
    menu osd (.clk(clk), .rst(por), .frame(start), .button(button2), .failed((sd_loaded || sd_done) && !sd_ok), .done(sd_done && sd_ok), .disks(menu_disks), .drive(menu_drive), .boot(menu_boot), .disk_eject(disk_eject), .toggle(menu_toggle || u_toggle), .up(joyp[3] || u_up), .down(joyp[2] || u_down), .left(joyp[1] || u_left), .right(joyp[0] || u_right),
        .other_rom(other_rom), .volume(volume), .restart(m_restart), .rewind(m_rewind), .turbo(m_turbo),
        .cart(cart_present), .tape(tape_size != 21'd0), .playing(tape_on), .fast(fast), .line_taken(line_taken), .carrier(carrier),
        .present(present), .protect(protect), .modified(modified),
        .ok(menu_ok || joyp[7] || u_ok), .esc(menu_esc || u_esc), .opened(menu_open), .scan(scan), .load(load), .eject(eject), .index(sd_index),
        .busy(sd_busy), .error(sd_error), .count(sd_count), .name_addr(name_addr), .name_q(name_q), .h(hc), .v(vc), .box(box), .color(color));

    serial_link link (.clk(clk), .rst(por), .rx(rx_data), .rx_valid(rx_valid), .frame(start), .restarted(!run),
                      .menu_open(menu_open), .eject(eject), .restart(m_restart), .turbo(m_turbo), .menu_toggle(menu_toggle), .menu_ok(menu_ok), .menu_esc(menu_esc),
                      .sd_halt(sd_halt), .sd_loaded(sd_loaded), .sd_ok(sd_ok), .sd_last(sd_last),
                      .sd_drive(sd_drive), .sd_start(sd_start), .sd_done(sd_done), .boot(menu_boot), .disk_eject(disk_eject), .menu_drive(menu_drive),
                      .keys(keys), .mods(mods), .joy1(joy1), .joy2(joy2), .halt(halt),
                      .cart_present(cart_present), .cart_last(cart_last), .cart_we(cart_we), .cart_waddr(cart_waddr), .cart_wdata(cart_wdata),
                      .tape_we(tape_we), .tape_size(tape_size), .rewind(rewind), .fast(fast), .line_taken(line_taken), .carrier(carrier), .char_valid(char_valid), .hello(hello),
                      .printer(printer), .baud(baud), .dumping(dumping), .written(written), .present(present), .protect(protect), .modified(modified),
                      .disk_req(pc_write), .disk_addr(pc_waddr), .disk_din(disk_din1), .disk_ok(disk_ok[1] && !sd_turn && pc_write), .dump(dump), .dump_len(dump_len));

    line line (.clk(clk), .rst(rst), .por(por), .cycle(cycle), .size(tape_size), .rewind(rewind || m_rewind), .fast(fast), .playing(tape_on), .want(tape_rd), .addr(tape_addr),
               .got(tape_ok), .q(tape_q), .carrier(carrier), .char_valid(char_valid), .char(cart_wdata[6:0]), .taken_char(char_taken),
               .tape_mode(tape_mode), .opened(opened), .reading(reading), .rxd(rxd), .dcd(dcd));

    // enregistrement : de l'ouverture en émission, bit 4 de REG1 à 1, jusqu'au repos de RTS
    reg recording;
    always @(posedge clk) if (rst) recording <= 1'b0; else if (opened && tape_mode && !reading) recording <= 1'b1; else if (!rts && !opened) recording <= 1'b0;
    uplink #(.DIV(BAUD_DIV), .FAST_DIV(FAST_DIV)) up (.fast(baud), .disks({present, modified}), .dump(dump), .dump_addr(pc_waddr), .dump_len(dump_len), .dumping(dumping),
               .mreq(pc_read), .maddr(pc_raddr), .mack(disk_ok[1] && !sd_turn && !pc_write), .mq(disk_q),
               .clk(clk), .rst(por), .hello(hello), .taken(line_taken), .recording(recording),
               .sent(sent && (tape_mode ? recording : carrier && rts)), .tape(tape_mode), .data(sent_data), .ack(char_taken), .tx(tx),
               .run(run), .cycle(cycle), .printer(printer), .prn(prn), .prn_data(prn_data), .prn_ack(prn_ack));

    sdram32 #(.INIT(SDRAM_INIT)) sdram (.clk(clk), .rst(por), .cyc(cycle), .ready(sd_ready),
        .cpu_en(run && cvma && is_ram), .cpu_we(cwe), .cpu_addr(caddr), .cpu_din(cdout), .cpu_q(ram_q),
        .cart_we(cart_we || sd_we), .tape_we(tape_we), .cart_waddr(sd_halt ? {5'd0, sd_waddr} : cart_waddr), .cart_wdata(sd_halt ? sd_wdata : cart_wdata), .cart_addr(cart_offset), .cart_q(cart_q),
        .tape_rd(tape_rd), .tape_addr(tape_addr), .tape_ok(tape_ok), .tape_q(tape_q),
        .disk_req(disk_req), .disk_we(disk_we), .disk_addr0(disk_addr0), .disk_addr1(sd_turn ? sd_maddr : pc_write ? pc_waddr : pc_raddr), .disk_din0(disk_din0), .disk_din1(sd_turn ? sd_mdin : disk_din1),
        .disk_ok(disk_ok), .disk_q(disk_q),
        .cs_n(sd_cs_n), .ras_n(sd_ras_n), .cas_n(sd_cas_n), .we_n(sd_we_n), .ba(sd_ba), .a(sd_a), .dqm(sd_dqm),
        .dq_o(sd_dq_o), .dq_oe(sd_dq_oe), .dq_i(sd_dq_i));

    wire [3:0]  pixel;
    wire        blank;
    wire [15:0] sound;
    squale_board #(.CHARSET(CHARSET), .ROM(ROM)) board (
        .clk(clk), .rst(rst), .ce(ce), .other_rom(other_rom), .bus_en(cycle && cvma), .bus_we(cwe), .bus_addr(caddr), .bus_din(cdout), .bus_dout(cdin),
        .is_ram(is_ram), .ram_q(ram_q), .irq(irq), .keys(keys | u_keys), .ioa(~((menu_open ? 8'd0 : joy1) | u_joy)),
        .iob(~(joy2 | {1'b0, mods | u_mods, 4'd0})),
        .cart_present(cart_present), .cart_last(cart_last), .cart_offset(cart_offset), .cart_q(cart_q), .cycle(cycle), .sound(sound),
        .pclk(clk), .px(px), .py(py), .pixel(pixel), .blank(blank), .led(k7_led),
        .rxd(rxd), .dcd(dcd), .rx_fast(fast && tape_on), .rts(rts), .opened(opened), .reading(reading), .sent(sent), .sent_data(sent_data),
        .tape_mode(tape_mode), .line_taken(line_taken), .prn(prn), .prn_data(prn_data), .prn_ack(prn_ack),
        .por(por), .present(present), .protect(protect), .written(written), .disk_on(disk_on),
        .disk_req(disk_req[0]), .disk_we(disk_we[0]), .disk_addr(disk_addr0), .disk_din(disk_din0), .disk_ok(disk_ok[0]), .disk_q(disk_q));

    video_out video (.clk(clk), .rst(por), .start(start), .px(px), .py(py), .pixel(pixel), .blank(blank || !run), .hc(hc), .vc(vc), .box(box), .color(color),
                     .r(r), .g(g), .b(b), .de(de), .hs(hs), .vs(vs), .x(x), .y(y));

    // volume du menu, en dixièmes ; à 10, le son passe tel quel
    reg  [8:0]  gain;
    reg  [24:0] scaled;
    always @(posedge clk) begin
        gain <= volume == 4'd10 ? 9'd256 : {5'd0, volume} * 9'd25 + {6'd0, volume[3:1]};
        scaled <= sound * gain;
    end

    reg [1:0] quarter;
    always @(posedge clk) if (por) quarter <= 2'd0; else if (cycle) quarter <= quarter + 2'd1;
    i2s_out i2s (.clk(clk), .rst(por), .tick(cycle && quarter == 2'd0), .sound(scaled[23:8]), .sample(sample),
                 .bck(i2s_bck), .ws(i2s_ws), .sd(i2s_sd));
endmodule
`default_nettype wire
