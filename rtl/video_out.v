// SPDX-License-Identifier: EUPL-1.2
// Balayage 720 x 576 à 27 MHz, en 864 x 624 au lieu de 625 : une image dure 539 136 clk, exactement 312 lignes de 64 µs du Squale.
// Les deux balayages, partis ensemble, restent calés ; l'image de 256 x 256 est doublée et centrée.
`default_nettype none
module video_out (
    input  wire        clk, rst,
    output wire        start,           // instant où lâcher la machine : sa ligne 38 précède d'une ligne HDMI la première affichée
    output wire [7:0]  px, py,
    input  wire [3:0]  pixel,           // deux clk après px et py
    input  wire        blank,
    input  wire        box, ink,        // menu, par-dessus ; même retard que pixel
    output reg  [7:0]  r, g, b,
    output reg         de, hs, vs,
    output reg  [9:0]  x, y             // position de ce que donnent r, g, b, de, hs et vs
);
    reg [9:0] h, v;
    assign start = h == 10'd0 && v == 10'd581;
    wire [9:0] wx = h - 10'd104;
    wire [9:0] wy = v - 10'd32;
    assign px = wx[8:1];
    assign py = wy[8:1];
    wire win = h >= 10'd104 && h < 10'd616 && v >= 10'd32 && v < 10'd544;
    wire act = h < 10'd720 && v < 10'd576;
    wire hsn = !(h >= 10'd732 && h < 10'd796);
    wire vsn = !(v >= 10'd581 && v < 10'd586);
    reg [3:0] d1, d2;
    // bits 0 à 2 : bleu, vert, rouge, actifs à 0 ; bit 3 : demi-intensité, comme dans Phosquale
    wire       lit   = d2[3] && !blank;
    wire       over = d2[3] && box;
    wire [7:0] level = pixel[3] ? 8'd150 : 8'd255;
    always @(posedge clk) begin
        h <= h == 10'd863 ? 10'd0 : h + 10'd1;
        if (h == 10'd863) v <= v == 10'd623 ? 10'd0 : v + 10'd1;
        d1 <= {win, act, hsn, vsn};
        d2 <= d1;
        x <= h < 10'd2 ? h + 10'd862 : h - 10'd2;
        if (h == 10'd2) y <= v;
        {de, hs, vs} <= d2[2:0];
        r <= over ? {8{ink}} : lit && !pixel[2] ? level : 8'd0;
        g <= over ? {8{ink}} : lit && !pixel[1] ? level : 8'd0;
        b <= over ? (ink ? 8'd255 : 8'd96) : lit && !pixel[0] ? level : 8'd0;
        if (rst) begin h <= 10'd0; v <= 10'd576; d1 <= 4'b0011; d2 <= 4'b0011; x <= 10'd861; y <= 10'd575; end
    end
endmodule
`default_nettype wire
