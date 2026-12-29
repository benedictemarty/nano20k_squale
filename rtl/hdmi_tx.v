// SPDX-License-Identifier: EUPL-1.2
// Émetteur HDMI : image et son 48 kHz, 16 bits, la même valeur à gauche et à droite. Un îlot de données d'un paquet par ligne, juste après l'image.
// Ligne : image 0-719 ; annonce 724, garde 732, paquet 734-765, garde 766 ; annonce de l'image 854, garde 862.
`default_nettype none
module hdmi_tx (
    input  wire        clk, rst,
    input  wire [9:0]  x, y,            // position de r, g, b, de, hs, vs dans 864 x 624
    input  wire [7:0]  r, g, b,
    input  wire        de, hs, vs,
    input  wire signed [15:0] sample,
    output wire [9:0]  qr, qg, qb
);
    // 48 000 échantillons pour 27 millions de clk : 2 pour 1125
    reg  [10:0] acc;
    wire        tick = acc >= 11'd1123;
    reg  [7:0]  idx;                                             // place dans le bloc de 192
    wire        chan = idx == 8'd2 || idx == 8'd25 || idx == 8'd33;      // copie permise, 48 kHz, 16 bits
    wire        par  = ^sample ^ chan;
    wire [56:0] fresh = {idx == 8'd0, {2{par, chan, 2'b00}}, sample, 8'd0, sample, 8'd0};
    reg  [56:0] held [0:3];                                      // échantillons en attente ; bit 56 : début de bloc
    reg  [2:0]  n;

    // paquet en cours d'envoi
    localparam [19:0] N = 20'd6144, CTS = 20'd27000;
    localparam [55:0] ACR = {N[7:0], N[15:8], 4'd0, N[19:16], CTS[7:0], CTS[15:8], 4'd0, CTS[19:16], 8'd0};
    localparam [7:0]  AUDIO_SUM = 8'd0 - (8'h84 + 8'h01 + 8'h0A + 8'h01);        // deux voies
    localparam [7:0]  AVI_SUM   = 8'd0 - (8'h82 + 8'h02 + 8'h0D + 8'h10 + 8'h18);        // RVB, 4:3, mode sans numéro
    reg         active;
    reg  [23:0] head;
    reg  [55:0] sub [0:3];
    reg  [7:0]  hecc;
    reg  [7:0]  secc [0:3];
    function [7:0] bch(input [7:0] e, input d); bch = {1'b0, e[7:1]} ^ (e[0] ^ d ? 8'h83 : 8'h00); endfunction

    wire        load   = x == 10'd700;
    wire        island = active && x >= 10'd734 && x < 10'd766;
    wire [4:0]  at     = x[4:0] - 5'd30;                         // 734 = 30 modulo 32
    wire        clock_line = y[4:0] == 5'd0;                     // environ 1 000 fois par seconde
    wire        service = clock_line || y == 10'd580 || y == 10'd583;
    integer i;
    always @(posedge clk) begin
        acc <= tick ? acc - 11'd1123 : acc + 11'd2;
        if (tick) begin
            idx <= idx == 8'd191 ? 8'd0 : idx + 8'd1;
            if (load && !service) held[0] <= fresh; else if (n != 3'd4) held[n[1:0]] <= fresh;
        end
        n <= load && !service ? {2'd0, tick} : tick && n != 3'd4 ? n + 3'd1 : n;
        if (load) begin
            active <= service || n != 3'd0;
            hecc <= 8'd0;
            for (i = 0; i < 4; i = i + 1) begin sub[i] <= 56'd0; secc[i] <= 8'd0; end
            if (clock_line) begin
                head <= 24'h000001;
                for (i = 0; i < 4; i = i + 1) sub[i] <= ACR;
            end else if (y == 10'd580) begin
                head <= 24'h0A0184;
                sub[0] <= {40'd0, 8'h01, AUDIO_SUM};
            end else if (y == 10'd583) begin
                head <= 24'h0D0282;
                sub[0] <= {32'd0, 8'h18, 8'h10, AVI_SUM};
            end else begin
                head <= {held[3][56] && n > 3'd3, held[2][56] && n > 3'd2, held[1][56] && n > 3'd1, held[0][56] && n > 3'd0,
                         8'd0, n > 3'd3, n > 3'd2, n > 3'd1, n > 3'd0, 8'h02};
                for (i = 0; i < 4; i = i + 1) if (n > i[2:0]) sub[i] <= held[i][55:0];
            end
        end else if (island) begin
            head <= {1'b0, head[23:1]};
            hecc <= at < 5'd24 ? bch(hecc, head[0]) : {1'b0, hecc[7:1]};
            for (i = 0; i < 4; i = i + 1) begin
                sub[i]  <= {2'b00, sub[i][55:2]};
                secc[i] <= at < 5'd28 ? bch(bch(secc[i], sub[i][0]), sub[i][1]) : {2'b00, secc[i][7:2]};
            end
        end
        if (rst) begin acc <= 11'd0; idx <= 8'd0; n <= 3'd0; active <= 1'b0; end
    end

    reg  [3:0] lo, hi;
    integer    k;
    always @* for (k = 0; k < 4; k = k + 1) begin
        lo[k] = at < 5'd28 ? sub[k][0] : secc[k][0];
        hi[k] = at < 5'd28 ? sub[k][1] : secc[k][1];
    end
    wire       hbit  = at < 5'd24 ? head[0] : hecc[0];
    wire       guard = active && (x == 10'd732 || x == 10'd733 || x == 10'd766 || x == 10'd767);
    wire       pre   = active && x >= 10'd724 && x < 10'd732;
    wire       next  = y < 10'd575 || y == 10'd623;              // la ligne suivante porte de l'image
    wire       vpre  = next && x >= 10'd854 && x < 10'd862;
    wire       vguard = next && x >= 10'd862;
    // 0 : contrôle ; 1 : quatre bits ; 2 et 3 : gardes
    wire [1:0] kb = island || guard ? 2'd1 : vguard ? 2'd3 : 2'd0;
    wire [1:0] kg = island ? 2'd1 : guard || vguard ? 2'd2 : 2'd0;
    wire [1:0] kr = island ? 2'd1 : guard ? 2'd2 : vguard ? 2'd3 : 2'd0;
    tmds_encoder eb (.clk(clk), .d(b), .c({vs, hs}), .de(de), .kind(kb), .aux({guard || at != 5'd0, guard || hbit, vs, hs}), .q(qb));
    tmds_encoder eg (.clk(clk), .d(g), .c({1'b0, pre || vpre}), .de(de), .kind(kg), .aux(lo), .q(qg));
    tmds_encoder er (.clk(clk), .d(r), .c({1'b0, pre}), .de(de), .kind(kr), .aux(hi), .q(qr));
endmodule
`default_nettype wire
