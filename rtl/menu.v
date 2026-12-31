// SPDX-License-Identifier: EUPL-1.2
// Menu, à la place de l'image, avec la présentation du menu F1 de Phosquale : 80 x 30 caractères de 8 x 16 points, même police,
// mêmes couleurs, mêmes cadres. Écran principal, puis choix d'une cartouche ou d'une disquette de la carte micro-SD.
// Bouton S2 : court, ouvre puis passe à la ligne suivante ; long, valide. Ou clavier USB, ou port série.
`default_nettype none
module menu #(parameter FONT = "build/font.hex", TEXT = "build/menu.hex", LONG = 35, IDLE = 1000) (   // en images : 0,7 s et 20 s
    input  wire        clk, rst, frame,
    input  wire        button,
    input  wire        failed,          // un clk : fichier illisible, le menu se rouvre avec l'erreur
    input  wire        done,            // un clk : disquette en place, le menu se ferme
    input  wire        toggle, up, down, left, right, ok, esc,   // un clk
    output reg         opened,
    // réglages et état de la machine
    output reg         other_rom,       // second moniteur
    output reg  [3:0]  volume,          // 0 à 10
    output reg         restart, rewind, turbo,                   // un clk
    input  wire        cart, tape, playing, fast, line_taken, carrier,
    input  wire [1:0]  present, protect, modified,
    // carte SD
    output reg         scan, load, eject, disk_eject,
    output wire        disks, drive,    // liste demandée : disquettes ; lecteur visé
    output reg         boot,            // la machine démarrera sur la disquette chargée
    output wire [5:0]  index,
    input  wire        busy,
    input  wire [1:0]  error,
    input  wire [5:0]  count,
    output wire [10:0] name_addr,       // 32 places par fichier ; 0 : fin du nom
    input  wire [7:0]  name_q,
    // balayage de l'écran entier ; deux clk de retard
    input  wire [9:0]  h, v,
    output reg         box,
    output reg  [3:0]  color            // bit 0 rouge, 1 vert, 2 bleu ; 8 : bleu nuit
);
    localparam [3:0] I_ROM = 4'd0, I_CART = 4'd1, I_PLAY = 4'd2, I_TURBO = 4'd3, I_DISK1 = 4'd4, I_DISK2 = 4'd5, I_VOLUME = 4'd6, I_RESET = 4'd7, I_RESUME = 4'd8;
    reg       browsing;                                          // choix d'un fichier
    reg [1:0] target;                                            // bit 1 : disquette, bit 0 : lecteur
    assign {disks, drive} = target;
    reg       ask;                                               // liste à lire dès que la carte SD est libre
    reg       warned;                                            // choisir encore perdra ce que le Squale a écrit
    wire      waiting = busy || ask;
    reg [3:0] cur;                                               // ligne de l'écran principal
    reg [5:0] sel;                                               // 0 : retirer
    assign index = sel - 6'd1;
    reg [1:0] btn;
    reg [6:0] held;
    reg [9:0] quiet;
    reg       b_next, b_ok;
    always @(posedge clk) begin
        {scan, load, eject, disk_eject, restart, rewind, turbo, b_next, b_ok} <= 9'd0;
        if (scan) ask <= 1'b0; else if (ask && !busy) scan <= 1'b1;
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
        if (!opened || !browsing) warned <= 1'b0;
        if (failed) begin opened <= 1'b1; browsing <= 1'b1; quiet <= 10'd0; end
        else if (!opened) begin
            quiet <= 10'd0;
            if (toggle || b_next) begin opened <= 1'b1; browsing <= 1'b0; cur <= I_CART; end
        end else begin
            if (up || down || left || right || ok || esc || b_next || held != 7'd0) quiet <= 10'd0;
            if (toggle || quiet == IDLE[9:0] || done && browsing && !ask) opened <= 1'b0;
            else if (browsing) begin
                if (esc || left) browsing <= 1'b0;
                else if (!waiting) begin
                    if (down || b_next) sel <= sel == count ? 6'd0 : sel + 6'd1;
                    if (up) sel <= sel == 6'd0 ? count : sel - 6'd1;
                    if (up || down || b_next) warned <= 1'b0;
                    if (ok || b_ok || right && disks) begin
                        if (disks && modified[drive] && !warned) warned <= 1'b1;
                        else begin
                            warned <= 1'b0;
                            boot <= !right && !drive;            // seul le lecteur 1 démarre
                            opened <= disks && sel != 6'd0;      // une disquette se charge menu ouvert
                            if (sel != 6'd0) load <= 1'b1; else if (disks) disk_eject <= 1'b1; else eject <= 1'b1;
                        end
                    end
                end
            end else if (esc) opened <= 1'b0;
            else if (down) cur <= cur >= I_RESET ? I_ROM : cur + 4'd1;
            else if (b_next) cur <= cur == I_RESUME ? I_ROM : cur + 4'd1;
            else if (up) cur <= cur >= I_RESET ? I_VOLUME : cur == I_ROM ? I_RESUME : cur - 4'd1;
            else if (left || right) case (cur)
                I_PLAY:   rewind <= left;
                I_TURBO:  turbo <= 1'b1;
                I_VOLUME: volume <= right ? (volume == 4'd10 ? 4'd0 : volume + 4'd1) : volume == 4'd0 ? 4'd10 : volume - 4'd1;
                I_RESET:  cur <= I_RESUME;
                I_RESUME: cur <= I_RESET;
                default: ;
            endcase
            else if (ok || b_ok) case (cur)
                I_ROM:    begin other_rom <= !other_rom; restart <= 1'b1; opened <= 1'b0; end
                I_CART, I_DISK1, I_DISK2: begin browsing <= 1'b1; ask <= 1'b1; sel <= 6'd0; target <= {cur != I_CART, cur == I_DISK2}; end
                I_PLAY:   rewind <= 1'b1;
                I_TURBO:  turbo <= 1'b1;
                I_VOLUME: volume <= volume == 4'd10 ? 4'd0 : volume + 4'd1;
                I_RESET:  begin restart <= 1'b1; opened <= 1'b0; end
                default:  opened <= 1'b0;
            endcase
        end
        if (rst) begin
            opened <= 1'b0; browsing <= 1'b0; cur <= I_CART; sel <= 6'd0; held <= 7'd0; quiet <= 10'd0; btn <= 2'd0;
            target <= 2'd0; ask <= 1'b0; warned <= 1'b0; boot <= 1'b0; scan <= 1'b0; load <= 1'b0;
            other_rom <= 1'b0; volume <= 4'd10;
        end
    end

    localparam [3:0] BLACK = 4'd0, RED = 4'd1, GREEN = 4'd2, YELLOW = 4'd3, BLUE = 4'd4, CYAN = 4'd6, WHITE = 4'd7, NAVY = 4'd8;
    // ---- 640 x 480 points au milieu de 720 x 576 ----
    wire [9:0] x = h - 10'd40;
    wire [9:0] y = v - 10'd48;
    wire       in = x < 10'd640 && y < 10'd480;
    wire [6:0] col = x[9:3];
    wire [4:0] row = y[8:4];
    wire       half = col >= 7'd40;
    wire [5:0] hcol = half ? col[5:0] - 6'd40 : col[5:0];
    // cadres
    wire       top_ = browsing ? row == 5'd4 : row == 5'd3 || row == 5'd8 || row == 5'd16;
    wire       bottom = browsing ? row == 5'd21 : row == 5'd6 || row == 5'd14 || row == 5'd19;
    wire       body = browsing ? row > 5'd4 && row < 5'd21 : row == 5'd4 || row == 5'd5 || row > 5'd8 && row < 5'd14 || row == 5'd17 || row == 5'd18;
    wire       inner = col > 7'd2 && col < 7'd77;
    wire       edge_ = col == 7'd2 || col == 7'd77;
    // liste des fichiers
    wire       list = browsing && body;
    wire [3:0] line = row[3:0] - 4'd5;
    wire [5:0] item = {sel[5:4], line};                          // pages de 16
    wire [5:0] entry = item - 6'd1;
    wire       named = list && item != 6'd0 && item <= count && !waiting;
    wire [6:0] c = col - 7'd6;                                   // le nom commence en colonne 6
    assign name_addr = {entry, c[4:0]};
    wire       d = row[0];                                       // lignes 12 et 13 : disquettes 1 et 2

    // ---- morceaux de texte de 40 colonnes, numérotés comme dans tests/menu_hex.c ; couleur de la valeur ----
    // une valeur, colonnes 30 à 39, peut venir d'un autre morceau que son nom : fv
    reg  [5:0] fl, fv, fr;
    reg  [3:0] vcolor;
    reg        here;
    always @* begin
        {fl, fr} = 12'd0; fv = 6'd63;
        vcolor = CYAN; here = 1'b0;
        if (row == 5'd0) fl = 6'd1;
        else if (row == 5'd1) begin fl = 6'd2; fr = 6'd3; end
        else if (browsing) case (row)
            5'd4:  fl = disks ? (count < 6'd10 ? 6'd14 : 6'd17) : count < 6'd10 ? 6'd7 : 6'd8;
            5'd27: if (waiting) fl = 6'd41; else if (warned) begin fl = 6'd49; fr = 6'd50; end else case (error)
                2'd1: fl = 6'd42;
                2'd2: begin fl = 6'd43; fr = 6'd44; end
                2'd3: fl = 6'd45;
                default: ;
            endcase
            5'd29: begin fl = disks ? 6'd19 : 6'd36; fr = disks ? 6'd23 : 6'd37; end
            default: if (list) begin
                here = item == sel && !waiting;
                if (item == 6'd0) fl = 6'd38;
                else if (named) fr = 6'd39;
                else if (item == 6'd2 && count == 6'd0 && !waiting && error == 2'd0) begin fl = disks ? 6'd26 : 6'd40; fr = disks ? 6'd32 : 6'd46; end
            end
        endcase
        else case (row)
            5'd3:  fl = 6'd4;
            5'd4:  begin fl = other_rom ? 6'd10 : 6'd9; fr = other_rom ? 6'd12 : 6'd11; vcolor = GREEN; here = cur == I_ROM; end
            5'd5:  begin fl = 6'd13; fr = 6'd15; if (cart) begin fv = 6'd16; vcolor = GREEN; end here = cur == I_CART; end
            5'd8:  fl = 6'd5;
            5'd9:  begin fl = 6'd16; if (tape) vcolor = GREEN; else fv = 6'd13; end
            5'd10: begin fl = 6'd18; fr = playing ? 6'd21 : 6'd20; if (playing) begin fv = 6'd25; vcolor = GREEN; end here = cur == I_PLAY; end
            5'd11: begin fl = 6'd22; if (fast) fv = 6'd29; fr = 6'd24; vcolor = fast ? GREEN : RED; here = cur == I_TURBO; end
            5'd12, 5'd13: begin
                fl = 6'd25; fv = present[d] ? 6'd16 : 6'd13;
                if (present[d]) vcolor = GREEN;
                fr = present[d] && modified[d] ? 6'd28 : present[d] && protect[d] ? 6'd27 : d ? 6'd0 : 6'd15;
                here = cur == (d ? I_DISK2 : I_DISK1);
            end
            5'd16: fl = 6'd6;
            5'd17: begin fl = 6'd29; fv = 6'd0; vcolor = volume != 4'd0 ? GREEN : RED; here = cur == I_VOLUME; end
            5'd18: begin fl = 6'd30; if (line_taken) fv = carrier ? 6'd34 : 6'd31; if (line_taken) vcolor = GREEN; if (line_taken && !carrier) fr = 6'd33; end
            5'd25: begin fl = 6'd34; fv = 6'd0; fr = 6'd35; end
            5'd29: begin fl = 6'd47; fr = 6'd48; end
            default: ;
        endcase
        if (fv == 6'd63) fv = fl;
    end
    wire [2:0]  tens = count < 6'd10 ? 3'd0 : count < 6'd20 ? 3'd1 : count < 6'd30 ? 3'd2 : count < 6'd40 ? 3'd3 : count < 6'd50 ? 3'd4 : count < 6'd60 ? 3'd5 : 3'd6;
    wire [5:0]  units = count - {tens, 3'd0} - {2'd0, tens, 1'b0};
    // volume : « 0 % », « 70 % » ou « 100 % », cinq places à partir de la colonne 30
    reg  [39:0] level;
    always @* case (volume)
        4'd0:    level = "0 %  ";
        4'd10:   level = "100 %";
        default: level = {4'h3, volume, "0 % "};
    endcase
    wire [6:0]  lc = col - 7'd30;
    reg  [7:0]  texts [0:2047];
    reg  [7:0]  font  [0:2047];
    initial $readmemh(TEXT, texts);
    initial $readmemh(FONT, font);
    wire [5:0]  f = half ? fr : col < 7'd30 ? fl : fv;
    wire [6:0]  tc = col - {6'd0, disks};                        // le titre des disquettes a une lettre de plus
    reg  [7:0]  fixed, dots, put, blank;
    reg         use_put, use_name, cut, in1, in2, title1, value1, label1, opened1;
    reg         note;                                            // passé la valeur : elle finit à la première case où rien n'est écrit
    reg  [2:0]  x1, x2, y1;
    reg  [3:0]  fg1, bg1, fg2, bg2;
    wire        lettered = fixed != 8'd0;                        // 0 : rien d'écrit ici, le cadre ou un espace
    wire [7:0]  ch = use_put ? put : use_name ? (cut || name_q == 8'd0 ? " " : name_q) : lettered ? fixed : blank;
    wire        first = !browsing && row == 5'd25 && col > 7'd1 && col < 7'd24;
    wire        second = !browsing && row == 5'd25 && col > 7'd59 && col < 7'd78;
    always @(posedge clk) begin
        cut <= use_name && (cut || name_q == 8'd0);              // après la fin du nom, des restes d'un autre
        // premier clk : le caractère et ses couleurs
        fixed <= texts[{f, 5'd0} + {2'd0, f, 3'd0} + {5'd0, hcol}];
        use_name <= named && c < 7'd32;
        blank <= " ";
        if (row == 5'd2) blank <= 8'h80;
        else if (top_ || bottom) begin
            if (inner) blank <= 8'h80;
            else if (edge_) blank <= {6'b100000, 2'b10} + {6'd0, bottom, col[0]};
        end else if (body && edge_) blank <= 8'h81;
        use_put <= 1'b1;
        put <= 8'h8A;                                            // triangle
        if (here && col == 7'd4) ;
        else if (browsing && row == 5'd4 && tc == 7'd28) put <= {4'h3, count < 6'd10 ? count[3:0] : {1'b0, tens}};
        else if (browsing && row == 5'd4 && tc == 7'd29 && count >= 6'd10) put <= {4'h3, units[3:0]};
        else if (disks && browsing && row == 5'd4 && col == 7'd26) put <= drive ? "2" : "1";
        else if (!browsing && (row == 5'd12 || row == 5'd13) && col == 7'd16) put <= d ? "2" : "1";
        else if (!browsing && row == 5'd17 && lc < 7'd5) put <= level[8 * (3'd4 - lc[2:0]) +: 8];
        else use_put <= 1'b0;
        title1 <= top_;
        value1 <= !browsing && body && inner && !here && col > 7'd29; label1 <= col < 7'd30;
        fg1 <= WHITE; bg1 <= BLACK;
        if (row < 5'd2) begin bg1 <= BLUE; if (row[0]) fg1 <= half ? CYAN : YELLOW; end
        else if (row == 5'd2) fg1 <= CYAN;
        else if (here && inner || first && cur == I_RESET || second && cur == I_RESUME) begin fg1 <= BLACK; bg1 <= CYAN; end
        else if (first || second) bg1 <= NAVY;
        else if ((top_ || bottom || body) && (inner || edge_)) begin
            bg1 <= NAVY;
            fg1 <= !body || edge_ ? CYAN
                 : browsing ? (item == 6'd0 ? YELLOW : named ? WHITE : CYAN)
                 : col < 7'd29 ? YELLOW : vcolor;
        end
        else if (row == 5'd27) fg1 <= waiting ? YELLOW : RED;
        else if (row == 5'd29) begin fg1 <= CYAN; bg1 <= NAVY; end
        x1 <= x[2:0]; y1 <= y[3:1]; in1 <= in; opened1 <= opened;
        // second clk : ses points
        dots <= font[{ch, y1}];
        note <= !label1 && (note || !use_put && !lettered);
        fg2 <= title1 && !ch[7] ? WHITE : value1 && note ? CYAN : fg1; bg2 <= bg1;
        x2 <= x1; in2 <= in1; box <= opened1;
    end
    always @* color = !in2 ? BLACK : dots[x2] ? fg2 : bg2;       // bit 0 : point de gauche
endmodule
`default_nettype wire
