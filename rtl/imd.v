// SPDX-License-Identifier: EUPL-1.2
// Fichier .imd (ImageDisk), octet par octet, vers les cases de wd1770.v. Mêmes refus que Phosquale ; une piste qui déborde de sa case est refusée aussi.
//   texte fini par 1A, puis par piste : mode, cylindre, face (bit 7 : table des C, bit 6 : table des H), nombre de secteurs, taille (FF : table des tailles),
//   table des R, tables annoncées, puis par secteur : sorte, et ses octets, ou un seul s'ils sont tous pareils (sorte paire), ou aucun (sorte 0, illisible)
// Les cases du lecteur sont vidées d'abord. Une piste n'est marquée formatée qu'après son dernier secteur.
`default_nettype none
module imd (
    input  wire        clk, rst,
    input  wire        start,           // un clk
    input  wire        drive,
    input  wire [7:0]  d,
    input  wire        valid,           // un clk, jamais quand hold est levé
    input  wire        last,            // un clk, après le dernier octet
    output wire        hold,            // ne pas envoyer d'octet
    output reg         busy,
    output reg         done,            // un clk, avec ok
    output reg         ok,
    // mémoire : demande tenue jusqu'à mack
    output reg         mreq,
    output reg  [20:0] maddr,
    output reg  [7:0]  mdin,
    input  wire        mack
);
    localparam CLEAR = 4'd0, MAGIC = 4'd1, TEXT = 4'd2, HEAD = 4'd3, MAPR = 4'd4, MAPC = 4'd5, MAPH = 4'd6, MAPS = 4'd7,
               KIND = 4'd8, ENTRY = 4'd9, DATA = 4'd10, CLOSE = 4'd11;
    localparam [7:0] CASES = 8'd168;
    localparam [12:0] PLACE = 13'd264, ROOM = 13'd6144;
    reg [3:0]  st;
    reg [7:0]  b;                                                // octet reçu, pas encore employé
    reg        have, ended;
    reg [7:0]  slot;                                             // 2 * cylindre + face
    reg [2:0]  n;
    reg [6:0]  cyl;
    reg        side, dd, mapc, maph, maps;
    reg [5:0]  count, k;
    reg [1:0]  code;                                             // taille commune
    reg [1:0]  codes [0:31];
    reg [7:0]  low;
    reg        high;
    reg [7:0]  kind;
    reg [12:0] at;                                               // place du prochain octet dans la case
    reg [10:0] left;

    assign hold = have || valid || !busy;
    wire [1:0]  size = maps ? codes[k[4:0]] : code;
    wire [10:0] bytes = 11'd128 << size;
    wire        final_ = k + 6'd1 == count;
    wire [19:0] base = {slot, 12'd0} + {1'b0, slot, 11'd0};
    wire [12:0] item = {4'd0, k + 6'd1, 3'd0};                   // description du secteur k
    wire        free = !mreq || mack;                            // une écriture peut partir

    task put(input [12:0] offset, input [7:0] v); begin mreq <= 1'b1; maddr <= {drive, base + {7'd0, offset}}; mdin <= v; end endtask
    task stop(input good); begin busy <= 1'b0; done <= 1'b1; ok <= good; end endtask
    task sectors(input [2:0] from);                              // table suivante, ou premier secteur
        begin
            k <= 6'd0; high <= 1'b0;
            st <= from < 3'd1 && mapc ? MAPC : from < 3'd2 && maph ? MAPH : from < 3'd3 && maps ? MAPS : KIND;
        end
    endtask

    always @(posedge clk) begin
        done <= 1'b0;
        if (mack) mreq <= 1'b0;
        if (valid) begin b <= d; have <= 1'b1; end
        if (last) ended <= 1'b1;
        if (busy) case (st)
            CLEAR: if (free) begin
                if (slot == CASES) begin st <= MAGIC; n <= 3'd0; end
                else begin put(13'd1, 8'd0); slot <= slot + 8'd1; end
            end
            MAGIC: if (have) begin
                have <= 1'b0; n <= n + 3'd1;
                if (b != (n == 3'd0 ? "I" : n == 3'd1 ? "M" : n == 3'd2 ? "D" : " ")) stop(1'b0);
                if (n == 3'd3) st <= TEXT;
            end
            TEXT: if (have) begin have <= 1'b0; if (b == 8'h1A) begin st <= HEAD; n <= 3'd0; end end
            HEAD: if (have) begin
                have <= 1'b0; n <= n + 3'd1;
                case (n)
                    3'd0: begin dd <= b > 8'd2; low[0] <= b > 8'd5; end         // low : défauts, sans effet si la piste est vide
                    3'd1: begin cyl <= b[6:0]; low[1] <= b >= 8'd84; end
                    3'd2: begin mapc <= b[7]; maph <= b[6]; side <= b[0]; low[2] <= b[5:1] != 5'd0; end
                    3'd3: begin count <= b[5:0]; low[3] <= b > 8'd32; low[4] <= b == 8'd0; end
                    default: begin
                        n <= 3'd0; k <= 6'd0; at <= PLACE; slot <= {cyl, side};
                        maps <= b == 8'hFF; code <= b[1:0];
                        if (!low[4]) begin
                            st <= MAPR;
                            if (low[3:0] != 4'd0 || (b > 8'd3 && b != 8'hFF)) stop(1'b0);
                        end
                    end
                endcase
            end
            MAPR: if (have && free) begin have <= 1'b0; put(item + 13'd2, b); k <= k + 6'd1; if (final_) sectors(3'd0); end
            MAPC: if (have && free) begin have <= 1'b0; put(item, b); k <= k + 6'd1; if (final_) sectors(3'd1); end
            MAPH: if (have && free) begin have <= 1'b0; put(item + 13'd1, b); k <= k + 6'd1; if (final_) sectors(3'd2); end
            MAPS: if (have) begin
                have <= 1'b0; high <= !high; low <= b;
                if (high) begin
                    codes[k[4:0]] <= b[2] ? 2'd3 : b[1] ? 2'd2 : b[0] ? 2'd1 : 2'd0;
                    if ({b, low} != 16'd128 && {b, low} != 16'd256 && {b, low} != 16'd512 && {b, low} != 16'd1024) stop(1'b0);
                    k <= k + 6'd1;
                    if (final_) sectors(3'd3);
                end
            end
            KIND: if (have) begin
                have <= 1'b0; kind <= b; left <= bytes; n <= 3'd0; st <= ENTRY;
                if (b > 8'd8 || at + {2'd0, bytes} > ROOM) stop(1'b0);
            end
            ENTRY: if (free) begin
                n <= n + 3'd1;
                case (n)
                    3'd0: if (!mapc) put(item, {1'b0, cyl});
                    3'd1: if (!maph) put(item + 13'd1, {7'd0, side});
                    // sortes : 1 et 2 bonnes, 3 et 4 effacées, 5 à 8 de même avec un contrôle faux, 0 illisible
                    3'd2: put(item + 13'd3, {2'd0, kind == 8'd0 || kind > 8'd4, kind == 8'd3 || kind == 8'd4 || kind > 8'd6, 2'd0, size});
                    3'd3: put(item + 13'd4, at[7:0]);
                    default: begin put(item + 13'd5, {3'd0, at[12:8]}); st <= DATA; end
                endcase
            end
            DATA: if (free && (have || kind == 8'd0)) begin
                put(at, kind == 8'd0 ? 8'd0 : b);
                at <= at + 13'd1; left <= left - 11'd1;
                if (kind[0] || left == 11'd1) have <= kind == 8'd0 && have;
                if (left == 11'd1) begin k <= k + 6'd1; st <= final_ ? CLOSE : KIND; n <= 3'd0; end
            end
            CLOSE: if (free) begin
                n <= n + 3'd1;
                if (n == 3'd0) put(13'd0, {2'd0, count}); else begin put(13'd1, {1'b1, 6'd0, dd}); st <= HEAD; n <= 3'd0; end
            end
            default: stop(1'b0);
        endcase
        // fin du fichier : bonne entre deux pistes, tout écrit ; ailleurs, le fichier est coupé
        if (busy && ended && !have && !valid && !mreq && st != CLEAR && st != ENTRY && st != CLOSE && !(st == DATA && kind == 8'd0))
            stop(st == HEAD && n == 3'd0);
        if (start) begin
            busy <= 1'b1; done <= 1'b0; st <= CLEAR; slot <= 8'd0; have <= 1'b0; ended <= 1'b0; n <= 3'd0;
        end
        if (rst) begin busy <= 1'b0; done <= 1'b0; ok <= 1'b0; mreq <= 1'b0; have <= 1'b0; ended <= 1'b0; st <= CLEAR; slot <= 8'd0; n <= 3'd0; end
    end
endmodule
`default_nettype wire
