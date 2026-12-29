// SPDX-License-Identifier: EUPL-1.2
// Processeur graphique EF9365, format 256 x 256 (FMAT à 0), d'après la notice Thomson NT8132R2.
// Les numéros de page entre parenthèses renvoient à cette notice.
`default_nettype none
module ef9365 #(parameter CHARSET = "build/charset.hex") (
    input  wire        clk,
    input  wire        rst,
    input  wire        ce,          // une période de CK (1,75 MHz) ; au moins 4 clk entre deux impulsions
    // bus du processeur : wr et rd durent un clk, en fin d'accès
    input  wire        wr,
    input  wire        rd,
    input  wire [3:0]  addr,
    input  wire [7:0]  din,
    output reg  [7:0]  dout,
    output wire        irq,         // actif à 1
    // mémoire d'image : mots de 4 points, ligne 0 en bas
    output wire [13:0] maddr,       // {Y[7:0], X[7:2]}
    output wire [3:0]  msel,        // points concernés
    output wire        dw,          // écriture, un clk avec ce
    output wire        black,       // DIN : 1 = éteint
    output wire        mfree,       // un clk avec ce : cycle accordé à la commande $0F
    // affichage
    output wire        blk,
    output wire        vb,
    output wire        all,         // actif à 1 : affichage, rafraîchissement ou effacement
    // crayon lumineux
    input  wire        lpck,
    output wire        white        // actif à 1
);
    // ---- balayage : 312 lignes de 112 périodes (p. 14 et 15) ----
    reg [6:0] t;
    reg [8:0] line;                                              // 1 à 312, comme sur la notice
    wire last_t  = t == 7'd111;
    wire visible = line >= 9'd38 && line <= 9'd293;
    wire window  = t >= 7'd32 && t < 7'd96;
    wire vb_fall = ce && last_t && line == 9'd37;
    wire vb_rise = ce && last_t && line == 9'd293;
    wire [5:0] h = t[5:0] - 6'd32;
    wire [8:0] fromtop = 9'd293 - line;                          // la première ligne affichée est Y = 255
    wire [8:0] rline = line - 9'd10;
    wire rlines  = line >= 9'd10 && line <= 9'd301 && rline[3:2] == 2'd0;

    // ---- registres ----
    reg [6:0]  ctrl1;
    reg [3:0]  ctrl2;
    reg [7:0]  csize, deltax, deltay;
    reg [11:0] x, y;
    reg [5:0]  xlp;
    reg        lphit;
    reg [7:0]  ylp;
    reg [7:0]  cmd;

    localparam IDLE = 3'd0, SYNC = 3'd1, INIT = 3'd2, VEC = 3'd3, CHR = 3'd4, WAITF = 3'd5, SCAN = 3'd6, FREE = 3'd7;
    reg [2:0]  state;
    wire       ready = state == IDLE;
    wire       fast  = ctrl1[2] && state != SCAN;                // écriture rapide : seul le rafraîchissement reste (p. 13)
    wire       disp  = window && visible && !fast;
    wire       rfsh  = window && rlines && (!visible || fast);
    wire       avail = !disp && !rfsh;                           // cycle laissé aux processeurs d'écriture

    // ---- vecteurs : Bresenham (p. 16 et 17) ----
    wire       small_v = cmd[7];
    wire       special = !cmd[7] && cmd[3];
    wire       odd     = cmd[0];
    wire       xonly   = cmd[2] == cmd[1];
    wire [7:0] vx = small_v ? {6'd0, cmd[6:5]} : deltax;
    wire [7:0] vy = small_v ? {6'd0, cmd[4:3]} : deltay;
    wire [7:0] vm = vx > vy ? vx : vy;
    reg  [7:0] ax, ay;
    reg        init2;
    wire       xmajor = ax > ay;
    wire [7:0] major  = xmajor ? ax : ay;
    wire [7:0] minor  = xmajor ? ay : ax;
    reg  signed [9:0] err;
    reg  [7:0] left;                                             // points restants après celui-ci
    reg  [3:0] pat;
    wire       both = err > 0;
    wire signed [9:0] inc_minor = $signed({1'b0, minor, 1'b0});
    wire signed [9:0] inc_both  = $signed({1'b0, minor, 1'b0}) - $signed({1'b0, major, 1'b0});
    reg        lit;                                              // type de trait (p. 21)
    always @* case (ctrl2[1:0])
        2'd0: lit = 1'b1;
        2'd1: lit = !pat[1];
        2'd2: lit = !pat[2];
        default: lit = pat < 4'd10 || pat[3:1] == 3'd6;
    endcase

    // ---- caractères : 6P x 8Q périodes, pavé 4 x 4 : 4P x 4Q (p. 18) ----
    // Par colonnes, l'une en montant, la suivante en descendant : supposé, comme Phosquale 0.30, d'après la fin du tracé sur les dessins de la notice.
    reg  [11:0] bx, by;                                          // point de départ ; X et Y suivent le tracé
    reg  [7:0] size;                                             // CSIZE au départ
    wire       block4 = cmd == 8'h0B;
    wire       block  = cmd[7:4] == 4'd0;
    reg  [3:0] ci, cj;                                           // position dans un point agrandi
    reg  [2:0] col, row;                                         // row compte depuis le bas
    reg  [6:0] along, up;                                        // position dans le caractère agrandi, 95 et 127 au plus
    wire       ci_end = ci == size[7:4] - 4'd1;                 // 0 vaut 16
    wire       cj_end = cj == size[3:0] - 4'd1;
    wire       col_end = col == (block4 ? 3'd3 : 3'd5);
    wire       row_end = row == (block4 ? 3'd3 : 3'd7);
    wire       down = along[0];
    wire       turn = down ? row == 3'd0 && cj == 4'd0 : row_end && cj_end;       // bout de la colonne
    wire [6:0] code = cmd[6:0] - 7'd32;
    wire [5:0] spot = {1'b0, ~row, 2'b00} + {3'd0, ~row} + {3'd0, col};   // (7 - row) * 5 + col
    wire [11:0] glyph = {code, 5'd0} + {2'd0, code, 3'd0} + {6'd0, spot};
    reg        rom [0:3839];
    reg        rombit;
    initial $readmemh(CHARSET, rom);
    always @(posedge clk) rombit <= rom[glyph];
    wire [11:0] shift = {5'd0, along} + (ctrl2[2] ? {5'd0, up} : 12'd0);
    wire [11:0] cx = ctrl2[3] ? bx - {5'd0, up} : bx + shift;
    wire [11:0] cy = ctrl2[3] ? by + shift : by + {5'd0, up};
    wire       cdot = col != 3'd5 && (block || rombit);

    // ---- accès à la mémoire ----
    wire [11:0] wx = state == CHR ? cx : x;
    wire [11:0] wy = state == CHR ? cy : y;
    wire       onscreen = ctrl1[3] || (wx[11:8] == 4'd0 && wy[11:8] == 4'd0);
    wire       dot  = (state == VEC && lit) || (state == CHR && cdot);
    wire       fill = state == SCAN && window && visible;
    assign maddr = state == SCAN ? {fromtop[7:0], h} : {wy[7:0], wx[7:2]};
    assign msel  = state == SCAN ? 4'b1111 : 4'b0001 << wx[1:0];
    assign dw    = ce && (fill || (dot && avail && ctrl1[0] && onscreen));
    assign black = state == SCAN && cmd != 8'h0C ? 1'b1 : !ctrl1[1];
    assign mfree = ce && state == FREE && avail;
    assign blk   = !(window && visible) || ctrl1[2];
    assign vb    = !visible;
    assign all   = disp || rfsh;

    // ---- crayon lumineux (p. 18 et 19) ----
    reg        lp_wait, lp_run, lp_white;
    reg  [2:0] lp_in;
    wire       lp_edge = lp_in[1] && !lp_in[2];
    wire       lp_idle = !lp_wait && !lp_run;
    assign white = lp_run && lp_white && !blk;

    // ---- état et interruptions (p. 19 et 21) ----
    reg        f_ready, f_vb, f_lp, was_ready, was_vb, was_lp;
    assign irq = f_ready || f_vb || f_lp;
    wire [7:0] status = {irq, f_ready, f_vb, f_lp, |x[11:8] || |y[11:8], ready, vb, lp_idle};
    always @* case (addr)
        4'h0: dout = status;
        4'h1: dout = {1'b0, ctrl1};
        4'h2: dout = {4'd0, ctrl2};
        4'h3: dout = csize;
        4'h5: dout = deltax;
        4'h7: dout = deltay;
        4'h8: dout = {4'd0, x[11:8]};
        4'h9: dout = x[7:0];
        4'hA: dout = {4'd0, y[11:8]};
        4'hB: dout = y[7:0];
        4'hC: dout = {xlp, 1'b0, lphit};
        4'hD: dout = ylp;
        default: dout = 8'hFF;
    endcase

    always @(posedge clk) begin
        if (ce) begin
            t <= last_t ? 7'd0 : t + 7'd1;
            if (last_t) line <= line == 9'd312 ? 9'd1 : line + 9'd1;
        end

        // écritures du processeur ; une commande reçue pendant une autre est perdue
        if (wr) case (addr)
            4'h0: if (ready) begin cmd <= din; state <= SYNC; end
            4'h1: ctrl1 <= din[6:0];
            4'h2: ctrl2 <= din[3:0];
            4'h3: csize <= din;
            4'h5: deltax <= din;
            4'h7: deltay <= din;
            4'h8: x[11:8] <= din[3:0];
            4'h9: x[7:0]  <= din;
            4'hA: y[11:8] <= din[3:0];
            4'hB: y[7:0]  <= din;
            default: ;
        endcase

        if (ce) case (state)
            SYNC: begin
                init2 <= 1'b0;
                state <= IDLE;
                casez (cmd)
                    8'h00: ctrl1[1] <= 1'b1;
                    8'h01: ctrl1[1] <= 1'b0;
                    8'h02: ctrl1[0] <= 1'b1;
                    8'h03: ctrl1[0] <= 1'b0;
                    8'h04, 8'h0C: state <= vb_fall ? SCAN : WAITF;
                    8'h05: begin x <= 12'd0; y <= 12'd0; end
                    8'h06: begin x <= 12'd0; y <= 12'd0; state <= vb_fall ? SCAN : WAITF; end
                    8'h07: begin
                        x <= 12'd0; y <= 12'd0; ctrl1 <= 7'd0; ctrl2 <= 4'd0; deltax <= 8'd0; deltay <= 8'd0; csize <= 8'h11;
                        state <= vb_fall ? SCAN : WAITF;
                    end
                    8'h08, 8'h09: begin lp_wait <= 1'b1; lp_run <= 1'b0; lp_white <= !cmd[0]; end
                    8'h0D: x <= 12'd0;
                    8'h0E: y <= 12'd0;
                    8'h0F: state <= FREE;
                    default: state <= INIT;
                endcase
            end
            INIT: begin
                init2 <= 1'b1;
                if (!init2) begin
                    ax <= special ? (odd || xonly ? vm : 8'd0) : (odd || xonly ? vx : 8'd0);
                    ay <= special ? (odd || !xonly ? vm : 8'd0) : (odd || !xonly ? vy : 8'd0);
                    {ci, cj, col, row, along, up} <= 28'd0;
                    pat <= 4'd0;
                    {bx, by, size} <= {x, y, csize};
                end else begin
                    err   <= inc_minor - $signed({2'b00, major});
                    left  <= major;
                    state <= cmd[7] || cmd[7:4] == 4'd1 ? VEC : CHR;
                end
            end
            VEC: if (avail) begin
                pat  <= pat + 4'd1;
                left <= left - 8'd1;
                if (left == 8'd0) state <= IDLE;
                else begin
                    err <= err + (both ? inc_both : inc_minor);
                    if (xmajor || both)  x <= cmd[1] ? x - 12'd1 : x + 12'd1;
                    if (!xmajor || both) y <= cmd[2] ? y - 12'd1 : y + 12'd1;
                end
            end
            CHR: if (avail) begin
                x <= cx;
                y <= cy;
                if (turn) begin
                    ci <= ci_end ? 4'd0 : ci + 4'd1;
                    along <= along + 7'd1;
                    if (ci_end) col <= col + 3'd1;
                    if (ci_end && col_end) begin
                        x <= ctrl2[3] ? bx : bx + {5'd0, along} + 12'd1;
                        y <= ctrl2[3] ? by + {5'd0, along} + 12'd1 : by;
                        state <= IDLE;
                    end
                end else if (down) begin
                    up <= up - 7'd1;
                    cj <= cj == 4'd0 ? size[3:0] - 4'd1 : cj - 4'd1;
                    if (cj == 4'd0) row <= row - 3'd1;
                end else begin
                    up <= up + 7'd1;
                    cj <= cj_end ? 4'd0 : cj + 4'd1;
                    if (cj_end) row <= row + 3'd1;
                end
            end
            WAITF: if (vb_fall) state <= SCAN;
            SCAN:  if (vb_fall) state <= IDLE;
            FREE:  if (avail) state <= IDLE;
            default: ;
        endcase

        // crayon : la séquence commence à la prochaine descente de VB et finit au premier front, LPCK ou VB
        lp_in <= {lp_in[1:0], lpck};
        if (lp_wait && vb_fall) begin lp_wait <= 1'b0; lp_run <= 1'b1; end
        if (rd && (addr == 4'hC || addr == 4'hD)) lphit <= 1'b0;
        if (lp_run) begin
            if (lp_edge) begin xlp <= h; ylp <= fromtop[7:0]; lphit <= 1'b1; lp_run <= 1'b0; end
            else if (vb_rise) lp_run <= 1'b0;
        end

        // un front pendant une lecture de l'état n'est pas perdu
        was_ready <= ready;
        was_vb <= vb;
        was_lp <= lp_idle;
        if (rd && addr == 4'h0) begin f_ready <= 1'b0; f_vb <= 1'b0; f_lp <= 1'b0; end
        if (ready && !was_ready && ctrl1[6]) f_ready <= 1'b1;
        if (vb && !was_vb && ctrl1[5])       f_vb <= 1'b1;
        if (lp_idle && !was_lp && ctrl1[4])  f_lp <= 1'b1;

        if (rst) begin
            t <= 7'd0; line <= 9'd1; state <= IDLE; cmd <= 8'd0; init2 <= 1'b0;
            ctrl1 <= 7'd0; ctrl2 <= 4'd0; csize <= 8'd0; deltax <= 8'd0; deltay <= 8'd0; x <= 12'd0; y <= 12'd0;
            xlp <= 6'd0; ylp <= 8'd0; lphit <= 1'b0; lp_wait <= 1'b0; lp_run <= 1'b0; lp_white <= 1'b0; lp_in <= 3'd0;
            f_ready <= 1'b0; f_vb <= 1'b0; f_lp <= 1'b0; was_ready <= 1'b1; was_vb <= 1'b1; was_lp <= 1'b1;
        end
    end
endmodule
`default_nettype wire
