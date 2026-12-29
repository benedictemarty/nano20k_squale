// SPDX-License-Identifier: EUPL-1.2
// Clavier ou manette USB (basse vitesse) vers les touches du Squale. Clavier AZERTY ; mêmes correspondances que src/frontend_sdl.c de Phosquale :
// lettres et signes par leur gravure, chiffres par leur rangée, pavé numérique pour la manette 1.
`default_nettype none
module usb_input (
    input  wire        clk, rst,
    input  wire        usb_clk,         // 12 MHz, sans rapport avec clk
    inout  wire        usb_dp, usb_dm,
    input  wire        menu_open,
    output reg  [63:0] keys,
    output reg  [2:0]  mods,            // Ctrl, Shift, Lock
    output reg  [7:0]  joy,
    output reg         restart,         // F5 tenue
    output reg         menu_toggle, menu_up, menu_down, menu_left, menu_right, menu_ok, menu_esc,       // un clk
    output reg         present
);
    // ---- domaine à 12 MHz ----
    reg  [1:0] urst;
    always @(posedge usb_clk) urst <= {urst[0], !rst};
    wire [1:0] typ;
    wire       report;
    wire [7:0] um, u1, u2, u3, u4;
    wire       gl, gr, gu, gd, ga, gb, gx, gy;
    /* verilator lint_off PINCONNECTEMPTY */
    usb_hid_host host (.usbclk(usb_clk), .usbrst_n(urst[1]), .usb_dm(usb_dm), .usb_dp(usb_dp), .typ(typ), .report(report), .conerr(),
        .key_modifiers(um), .key1(u1), .key2(u2), .key3(u3), .key4(u4), .mouse_btn(), .mouse_dx(), .mouse_dy(),
        .game_l(gl), .game_r(gr), .game_u(gu), .game_d(gd), .game_a(ga), .game_b(gb), .game_x(gx), .game_y(gy), .game_sel(), .game_sta(),
        .dbg_hid_report());
    /* verilator lint_on PINCONNECTEMPTY */
    reg        flip;
    always @(posedge usb_clk) if (!urst[1]) flip <= 1'b0; else if (report) flip <= !flip;

    // ---- domaine à 27 MHz : un rapport reste stable plusieurs millisecondes après son signal ----
    reg  [2:0] f;
    reg  [1:0] t0, t1;
    reg  [7:0] m, k [0:3];
    reg  [7:0] pad;
    integer    i;
    always @(posedge clk) begin
        f <= {f[1:0], flip};
        t0 <= typ; t1 <= t0;
        present <= t1 == 2'd1 || t1 == 2'd3;
        if (f[2] != f[1]) begin
            if (t1 == 2'd1 && u1 != 8'd1) begin m <= um; k[0] <= u1; k[1] <= u2; k[2] <= u3; k[3] <= u4; end   // 1 : trop de touches à la fois
            if (t1 == 2'd3) pad <= {ga || gb || gx || gy, 3'd0, gu, gd, gl, gr};
        end
        if (rst || t1 != 2'd1) begin m <= 8'd0; for (i = 0; i < 4; i = i + 1) k[i] <= 8'd0; end
        if (rst || t1 != 2'd3) pad <= 8'd0;
        if (rst) begin f <= {3{flip}}; t0 <= 2'd0; t1 <= 2'd0; end
    end

    // code HID vers {connue, rangée PB, place PA}
    function [6:0] place(input [7:0] c);
        case (c)
            8'h04: place = 7'b1_110_010;   // q
            8'h05: place = 7'b1_111_100;   // b
            8'h06: place = 7'b1_111_011;   // c
            8'h07: place = 7'b1_110_011;   // d
            8'h08: place = 7'b1_000_010;   // e
            8'h09: place = 7'b1_101_011;   // f
            8'h0A: place = 7'b1_110_100;   // g
            8'h0B: place = 7'b1_101_100;   // h
            8'h0C: place = 7'b1_000_101;   // i
            8'h0D: place = 7'b1_110_101;   // j
            8'h0E: place = 7'b1_101_101;   // k
            8'h0F: place = 7'b1_101_110;   // l
            8'h10: place = 7'b1_100_101;   // ,
            8'h11: place = 7'b1_111_101;   // n
            8'h12: place = 7'b1_001_101;   // o
            8'h13: place = 7'b1_000_110;   // p
            8'h14: place = 7'b1_001_001;   // a
            8'h15: place = 7'b1_001_011;   // r
            8'h16: place = 7'b1_101_010;   // s
            8'h17: place = 7'b1_000_011;   // t
            8'h18: place = 7'b1_001_100;   // u
            8'h19: place = 7'b1_100_011;   // v
            8'h1A: place = 7'b1_001_010;   // z
            8'h1B: place = 7'b1_100_010;   // x
            8'h1C: place = 7'b1_000_100;   // y
            8'h1D: place = 7'b1_111_010;   // w
            8'h1E: place = 7'b1_011_001;   // 1
            8'h1F: place = 7'b1_011_010;   // 2
            8'h20: place = 7'b1_010_010;   // 3
            8'h21: place = 7'b1_011_011;   // 4
            8'h22: place = 7'b1_010_011;   // 5
            8'h23: place = 7'b1_010_100;   // 6
            8'h24: place = 7'b1_011_100;   // 7
            8'h25: place = 7'b1_011_101;   // 8
            8'h26: place = 7'b1_010_101;   // 9
            8'h27: place = 7'b1_010_110;   // 0
            8'h28: place = 7'b1_010_111;   // Entrée
            8'h29: place = 7'b1_010_001;   // Échap
            8'h2A: place = 7'b1_001_110;   // retour arrière
            8'h2C: place = 7'b1_100_100;   // espace
            8'h2D: place = 7'b1_011_111;   // ) : signes - et =
            8'h2E: place = 7'b1_011_111;   // =
            8'h30: place = 7'b1_011_011;   // $
            8'h31: place = 7'b1_011_110;   // *
            8'h32: place = 7'b1_011_110;   // *
            8'h33: place = 7'b1_110_110;   // m
            8'h36: place = 7'b1_001_111;   // ;
            8'h37: place = 7'b1_011_110;   // :
            8'h38: place = 7'b1_111_110;   // ! : signes / et ?
            8'h4C: place = 7'b1_001_110;   // Suppr
            8'h4F: place = 7'b1_110_111;   // droite
            8'h50: place = 7'b1_101_111;   // gauche
            8'h51: place = 7'b1_111_111;   // bas
            8'h52: place = 7'b1_000_111;   // haut
            8'h54: place = 7'b1_111_110;   // / du pavé
            8'h55: place = 7'b1_011_110;   // * du pavé
            8'h56: place = 7'b1_011_111;   // - du pavé
            8'h57: place = 7'b1_001_111;   // + du pavé
            8'h58: place = 7'b1_010_111;   // Entrée du pavé
            8'h63: place = 7'b1_100_110;   // . du pavé
            8'h64: place = 7'b1_100_110;   // < : le point, absent autrement
            default: place = 7'd0;
        endcase
    endfunction
    function [7:0] stick(input [7:0] c);
        case (c)
            8'h60: stick = 8'h08;       // 8 : haut
            8'h5A: stick = 8'h04;       // 2 : bas
            8'h5C: stick = 8'h02;       // 4 : gauche
            8'h5E: stick = 8'h01;       // 6 : droite
            8'h62: stick = 8'h80;       // 0 : tir
            default: stick = 8'h00;
        endcase
    endfunction
    function has(input [7:0] c); has = k[0] == c || k[1] == c || k[2] == c || k[3] == c; endfunction

    // le menu prend le clavier ; la machine ne le retrouve qu'une fois toutes les touches relâchées
    reg        mute;
    reg  [63:0] matrix;
    reg  [7:0]  j;
    reg  [6:0]  p;
    integer     i_;
    always @* begin
        matrix = 64'd0;
        j = pad;
        for (i_ = 0; i_ < 4; i_ = i_ + 1) begin
            p = place(k[i_]);
            if (p[6]) matrix[p[5:0]] = 1'b1;
            j = j | stick(k[i_]);
        end
    end
    wire [6:0] now = {has(8'h3A), has(8'h52) || j[3], has(8'h51) || j[2], has(8'h50) || j[1], has(8'h4F) || j[0], has(8'h28) || has(8'h58) || j[7], has(8'h29)};
    reg  [6:0] was;
    always @(posedge clk) begin
        mute <= menu_open || (mute && ({k[0], k[1], k[2], k[3]} != 32'd0 || pad != 8'd0));
        keys <= menu_open || mute ? 64'd0 : matrix;
        joy  <= menu_open || mute ? 8'd0 : j;
        mods <= menu_open || mute ? 3'd0 : {m[0] || m[4], m[1] || m[5], has(8'h39)};
        restart <= has(8'h3E);
        was <= now;
        {menu_toggle, menu_up, menu_down, menu_left, menu_right, menu_ok, menu_esc} <= now & ~was & {1'b1, {6{menu_open}}};
        if (rst) begin mute <= 1'b0; was <= 7'd0; {menu_toggle, menu_up, menu_down, menu_left, menu_right, menu_ok, menu_esc} <= 7'd0; end
    end
endmodule
`default_nettype wire
