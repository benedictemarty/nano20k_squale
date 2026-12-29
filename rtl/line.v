// SPDX-License-Identifier: EUPL-1.2
// Cassette et modem, branchés sur l'ACIA. La bande est en SDRAM, en blocs : genre, longueur sur 16 bits (poids fort d'abord).
//   0 : silence, en bits de 1 200 bauds    1 : porteuse seule, de même    2 : octets, suivis des octets ; 8 bits, 2 arrêts
// Le Squale ne commande pas le moteur : la lecture part quand un programme ouvre l'ACIA en réception, bit 4 de REG1 à 1, comme dans Phosquale.
`default_nettype none
module line (
    input  wire        clk, rst, por, cycle,
    // bande
    input  wire [20:0] size,            // 0 : pas de bande
    input  wire        rewind, fast,
    output reg         playing,
    output reg         want,            // demande d'un octet
    output wire [20:0] addr,
    input  wire        got,
    input  wire [7:0]  q,
    // modem : caractères venus du PC, 7 bits et parité paire
    input  wire        carrier,
    input  wire        char_valid,
    input  wire [6:0]  char,
    output reg         taken_char,      // un clk : un caractère part vers l'ACIA
    // ACIA
    input  wire        tape_mode,       // bit 4 de REG1
    input  wire        opened, reading, // un clk : l'ACIA sort de sa réinitialisation ; sans émission
    output wire        rxd, dcd
);
    reg [20:0] pos;
    assign addr = pos;
    // 1 200 bauds : 24 / 17500 de cycle ; 16 fois plus en rapide
    reg  [14:0] acc;
    wire [14:0] step = fast && playing ? 15'd384 : 15'd24;
    wire        bit_ = cycle && acc + step >= 15'd17500;

    reg  [1:0]  st;                                              // 0 : genre ; 1, 2 : longueur ; 3 : contenu
    reg  [7:0]  kind;
    reg  [15:0] len;
    reg  [7:0]  next;                                            // octet lu d'avance
    reg         full;
    reg  [10:0] sh;
    reg  [3:0]  n;
    reg         on, level;                                       // ce que donne la bande
    reg         stop;

    // modem
    reg  [6:0]  fifo [0:63];
    reg  [5:0]  wp, rp;
    reg  [9:0]  msh;
    reg  [3:0]  mn;
    reg  [14:0] macc;
    wire        mbit = cycle && macc + 15'd24 >= 15'd17500;
    wire [6:0]  mc = fifo[rp];

    assign rxd = playing ? level : carrier ? msh[0] : 1'b1;
    assign dcd = playing ? !on : !carrier;

    always @(posedge clk) begin
        taken_char <= 1'b0;
        if (cycle) acc <= !playing ? 15'd0 : bit_ ? acc + step - 15'd17500 : acc + step;
        if (opened && tape_mode && reading && pos < size) playing <= 1'b1;
        // lecture d'avance
        if (got && want) begin want <= 1'b0; full <= 1'b1; next <= q; pos <= pos + 21'd1; end
        else if (playing && !full && !want && pos < size) want <= 1'b1;
        if (playing) begin
            if (st != 2'd3) begin
                if (full) begin
                    full <= 1'b0;
                    st <= st + 2'd1;
                    if (st == 2'd0) kind <= next; else len <= {len[7:0], next};
                end else if (pos >= size && !want && bit_) begin playing <= 1'b0; st <= 2'd0; end        // fin de la bande
            end else if (kind == 8'd2) begin
                if (n == 4'd0 && len == 16'd0) st <= 2'd0;
                else if (bit_) begin
                    on <= 1'b1;
                    if (n == 4'd0) begin
                        if (full) begin
                            full <= 1'b0; len <= len - 16'd1; n <= 4'd10;
                            level <= 1'b0; sh <= {3'b111, next};
                        end else if (pos >= size && !want) playing <= 1'b0;                       // bande coupée
                    end else begin level <= sh[0]; sh <= {1'b1, sh[10:1]}; n <= n - 4'd1; end
                end
            end else if (len == 16'd0) st <= 2'd0;
            else if (bit_) begin len <= len - 16'd1; on <= kind[0]; level <= 1'b1; end
        end
        // les bits d'un octet se suivent sans trou : le bloc suivant est lu pendant le dernier bit d'arrêt
        if (cycle) macc <= mbit ? macc + 15'd24 - 15'd17500 : macc + 15'd24;
        if (char_valid && wp + 6'd1 != rp) begin fifo[wp] <= char; wp <= wp + 6'd1; end
        if (mbit) begin
            if (mn != 4'd0) begin msh <= {1'b1, msh[9:1]}; mn <= mn - 4'd1; end
            else if (wp != rp) begin msh <= {1'b1, ^mc, mc, 1'b0}; mn <= 4'd9; rp <= rp + 6'd1; taken_char <= 1'b1; end
            else msh <= 10'h3FF;
        end
        if (!carrier) begin wp <= 6'd0; rp <= 6'd0; mn <= 4'd0; msh <= 10'h3FF; end
        stop <= rst || rewind || size == 21'd0;                  // une relance rembobine
        if (stop || por) begin pos <= 21'd0; playing <= 1'b0; want <= 1'b0; full <= 1'b0; st <= 2'd0; n <= 4'd0; on <= 1'b0; level <= 1'b1; len <= 16'd0; kind <= 8'd0; end
        if (por) begin macc <= 15'd0; acc <= 15'd0; end
    end
endmodule
`default_nettype wire
