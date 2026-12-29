// SPDX-License-Identifier: EUPL-1.2
// Menu des cartouches, par-dessus l'image. Bouton S2 : court, ouvre puis passe à la suivante ; long, valide. Ou par le port série.
`default_nettype none
module menu #(parameter CHARSET = "build/charset.hex", LONG = 35, IDLE = 1000) (   // en images : 0,7 s et 20 s
    input  wire        clk, rst, frame,
    input  wire        button,
    input  wire        failed,          // un clk : fichier illisible, le menu se rouvre avec l'erreur
    input  wire        toggle, up, down, ok, esc,                // un clk
    output reg         opened,
    // carte SD
    output reg         scan, load, eject,
    output wire [5:0]  index,
    input  wire        busy,
    input  wire [1:0]  error,
    input  wire [5:0]  count,
    output wire [9:0]  name_addr,
    input  wire [7:0]  name_q,
    // affichage, dans le repère de l'image de 256 x 256 ; deux clk de retard
    input  wire [7:0]  px, py,
    output reg         box, ink
);
    reg [5:0] sel;                                               // 0 : sans cartouche
    assign index = sel - 6'd1;
    reg [1:0] btn;
    reg [6:0] held;
    reg [9:0] quiet;
    reg       b_next, b_ok;
    always @(posedge clk) begin
        {scan, load, eject, b_next, b_ok} <= 5'd0;
        btn <= {btn[0], button};
        if (frame) begin                                         // une lecture par image : pas de rebond
            if (btn[1]) begin
                if (held != 7'd127) held <= held + 7'd1;
                if (held == LONG[6:0]) b_ok <= 1'b1;
            end else begin
                if (held != 7'd0 && held <= LONG[6:0]) b_next <= 1'b1;
                held <= 7'd0;
            end
            if (opened) quiet <= quiet + 10'd1;
        end
        if (!opened) begin
            quiet <= 10'd0;
            if (failed) opened <= 1'b1;
            else if (toggle || b_next) begin opened <= 1'b1; scan <= !busy; sel <= 6'd0; end
        end else begin
            if (up || down || b_next || held != 7'd0) quiet <= 10'd0;
            if (toggle || esc || quiet == IDLE[9:0]) opened <= 1'b0;
            else if (!busy) begin
                if (down || b_next) sel <= sel == count ? 6'd0 : sel + 6'd1;
                if (up) sel <= sel == 6'd0 ? count : sel - 6'd1;
                if (ok || b_ok) begin
                    opened <= 1'b0;
                    if (sel == 6'd0) eject <= 1'b1; else load <= 1'b1;
                end
            end
        end
        if (rst) begin opened <= 1'b0; sel <= 6'd0; held <= 7'd0; quiet <= 10'd0; btn <= 2'd0; end
    end

    // ---- 20 colonnes de 22 lignes, à partir du point (48, 40) ----
    wire [7:0] x = px - 8'd48;
    wire [7:0] y = py - 8'd40;
    wire       in = opened && x < 8'd160 && y < 8'd176;
    wire [4:0] col = x[7:3];
    wire [4:0] row = y[7:3];
    wire       list = row >= 5'd3 && row < 5'd19;
    wire [3:0] line = row[3:0] - 4'd3;
    wire [5:0] item = {sel[5:4], line};                          // pages de 16
    wire [5:0] entry = item - 6'd1;
    wire [4:0] c2 = col - 5'd3;                                  // le nom commence en colonne 3
    assign name_addr = {entry, c2 < 5'd8 ? c2[3:0] : c2[3:0] - 4'd1};
    reg [159:0] text;
    always @* begin
        text = "                    ";
        case (row)
            5'd1:  text = " SQUALE - CARTOUCHES";
            5'd3:  if (sel[5:4] == 2'd0) text = "   SANS CARTOUCHE   ";
            5'd2:  if (busy)               text = "  LECTURE...        ";
                   else if (error == 2'd1) text = "  PAS DE CARTE SD   ";
                   else if (error == 2'd2) text = "  FORMAT INCONNU    ";
                   else if (error == 2'd3) text = "  FICHIER ABIME     ";
                   else if (count == 6'd0) text = "  AUCUN FICHIER ROM ";
            5'd20: text = " S2 : SUIVANTE      ";
            5'd21: text = " S2 LONG : CHOISIR  ";
            default: ;
        endcase
    end
    wire       named = list && item != 6'd0 && item <= count && !busy;
    reg  [7:0] fixed;
    reg        use_name, i1, i2, inv1, inv2;
    reg  [2:0] sx1, sx2, sy1;
    reg        rom [0:3839];
    initial $readmemh(CHARSET, rom);
    wire [7:0]  ch = use_name ? name_q : fixed;
    wire [6:0]  code = ch[7] || ch[6:0] < 7'd32 ? 7'd31 : ch[6:0] - 7'd32;                       // « ? »
    wire [11:0] glyph = {code, 5'd0} + {2'd0, code, 3'd0} + {7'd0, sy1, 2'b00} + {9'd0, sy1} + {9'd0, sx1};
    reg         dot;
    wire [7:0]  letter = text[8 * (5'd19 - col) +: 8];
    always @(posedge clk) begin
        use_name <= named && c2 < 5'd12 && c2 != 5'd8;
        fixed <= list && col == 5'd1 && item == sel && !busy ? ">" : named ? (c2 == 5'd8 ? "." : " ") : letter;
        i1 <= in; inv1 <= list && item == sel && !busy;
        sx1 <= x[2:0]; sy1 <= y[2:0];
        dot <= rom[glyph];
        i2 <= i1; inv2 <= inv1; sx2 <= sx1;
    end
    always @* begin
        box = i2;
        ink = (dot && sx2 < 3'd5) ^ inv2;
    end
endmodule
`default_nettype wire
