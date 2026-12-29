// SPDX-License-Identifier: EUPL-1.2
// Vidéo du Squale : EF9365, quatre plans de 256 x 256 et relecture de quatre points.
`default_nettype none
module squale_video #(parameter CHARSET = "build/charset.hex") (
    input  wire        clk, rst, ce,
    input  wire        wr, rd,
    input  wire [3:0]  addr,
    input  wire [7:0]  din,
    output wire [7:0]  dout,
    output wire        irq,
    input  wire [3:0]  color,       // bits 0 à 3 de REG1
    output reg  [15:0] latch,       // points lus par la commande $0F, le plus à gauche dans les bits 0 à 3
    input  wire        lpck,
    output wire        white, blk, vb, all,
    // second port, pour l'affichage : ligne 0 en haut
    input  wire        pclk,
    input  wire [7:0]  px, py,
    output wire [3:0]  pixel,       // deux pclk après px et py
    // accès à la mémoire, pour les essais
    output wire        dw, black, mfree,
    output wire [13:0] maddr,
    output wire [3:0]  msel
);
    ef9365 #(.CHARSET(CHARSET)) gdp (
        .clk(clk), .rst(rst), .ce(ce), .wr(wr), .rd(rd), .addr(addr), .din(din), .dout(dout), .irq(irq),
        .maddr(maddr), .msel(msel), .dw(dw), .black(black), .mfree(mfree),
        .blk(blk), .vb(vb), .all(all), .lpck(lpck), .white(white));

    wire [3:0]  d = black ? 4'hF : color;                        // la gomme met les quatre plans à 1
    wire [15:0] qa, qb;
    genvar i;
    generate for (i = 0; i < 4; i = i + 1) begin : column
        vram_column ram (.clk(clk), .we(dw && msel[i]), .a(maddr), .d(d), .qa(qa[4*i +: 4]),
                         .pclk(pclk), .b({~py, px[7:2]}), .qb(qb[4*i +: 4]));
    end endgenerate

    always @(posedge clk) if (rst) latch <= 16'd0; else if (mfree) latch <= qa;

    reg [1:0] sub;
    reg [3:0] p;
    always @(posedge pclk) begin
        sub <= px[1:0];
        p <= qb[4*sub +: 4];
    end
    assign pixel = p;
endmodule

module vram_column (
    input  wire clk, we, input wire [13:0] a, input wire [3:0] d, output reg [3:0] qa,
    input  wire pclk, input wire [13:0] b, output reg [3:0] qb
);
    reg [3:0] mem [0:16383];
    integer k;
    initial for (k = 0; k < 16384; k = k + 1) mem[k] = 4'hF;
    always @(posedge clk) begin
        if (we) mem[a] <= d;
        else qa <= mem[a];
    end
    always @(posedge pclk) qb <= mem[b];
endmodule
`default_nettype wire
