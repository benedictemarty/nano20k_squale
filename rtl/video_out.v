// SPDX-License-Identifier: EUPL-1.2
// Balayage 720 x 576 à 27 MHz, en 864 x 624 au lieu de 625 : une image dure 539 136 clk, exactement 312 lignes de 64 µs du Squale.
// Les deux balayages, partis ensemble, restent calés ; l'image de 256 x 256 est doublée et centrée.
// La seconde copie d'une ligne répète la première : relue en mémoire, elle montrerait un tracé plus avancé.
`default_nettype none
module video_out (
    input  wire        clk, rst,
    output wire        start,           // instant où lâcher la machine : sa ligne 38 précède d'une ligne HDMI la première affichée
    output wire [7:0]  px, py,
    input  wire [3:0]  pixel,           // deux clk après px et py
    input  wire        blank,
    output wire [9:0]  hc, vc,          // balayage, pour le menu
    input  wire        box,             // menu, à la place de l'image ; même retard que pixel
    input  wire [3:0]  color,
    output reg  [7:0]  r, g, b,
    output reg         de, hs, vs,
    output reg  [9:0]  x, y             // position de ce que donnent r, g, b, de, hs et vs
);
    reg [9:0] h, v;
    assign start = h == 10'd0 && v == 10'd581;
    wire [9:0] wx = h - 10'd104;
    wire [9:0] wy = v - 10'd32;
    assign {hc, vc} = {h, v};
    assign px = wx[8:1];
    assign py = wy[8:1];
    wire win = h >= 10'd104 && h < 10'd616 && v >= 10'd32 && v < 10'd544;
    wire act = h < 10'd720 && v < 10'd576;
    wire hsn = !(h >= 10'd732 && h < 10'd796);
    wire vsn = !(v >= 10'd581 && v < 10'd586);
    reg [3:0] d1, d2;
    // bits 0 à 2 : bleu, vert, rouge, actifs à 0 ; bit 3 : demi-intensité, comme dans Phosquale
    // en mémoire répartie : les blocs du FPGA sont tous pris
    (* ram_style = "distributed" *) reg [3:0] keep [0:255];
    reg  [3:0] kept, kept_q;
    reg  [7:0] px1, px2;
    wire [3:0] now = blank ? 4'hF : pixel;                       // 15 : noir
    always @(posedge clk) begin
        px1 <= px; px2 <= px1;
        if (d2[3] && !v[0]) keep[px2] <= now;
        kept_q <= keep[px]; kept <= kept_q;
    end
    wire [3:0] dot   = v[0] ? kept : now;
    wire       lit   = d2[3];
    // couleurs du menu de Phosquale : rouge clair (255, 64, 64), bleu nuit (0, 0, 96)
    wire       over = d2[2] && box;
    wire [7:0] tint = color == 4'd1 ? 8'd64 : 8'd0;
    wire [7:0] level = dot[3] ? 8'd150 : 8'd255;
    always @(posedge clk) begin
        h <= h == 10'd863 ? 10'd0 : h + 10'd1;
        if (h == 10'd863) v <= v == 10'd623 ? 10'd0 : v + 10'd1;
        d1 <= {win, act, hsn, vsn};
        d2 <= d1;
        x <= h < 10'd2 ? h + 10'd862 : h - 10'd2;
        if (h == 10'd2) y <= v;
        {de, hs, vs} <= d2[2:0];
        r <= over ? {8{color[0]}} : lit && !dot[2] ? level : 8'd0;
        g <= over ? {8{color[1]}} | tint : lit && !dot[1] ? level : 8'd0;
        b <= over ? {8{color[2]}} | tint | (color[3] ? 8'd96 : 8'd0) : lit && !dot[0] ? level : 8'd0;
        if (rst) begin h <= 10'd0; v <= 10'd576; d1 <= 4'b0011; d2 <= 4'b0011; x <= 10'd861; y <= 10'd575; end
    end
endmodule
`default_nettype wire
