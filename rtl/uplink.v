// SPDX-License-Identifier: EUPL-1.2
// Messages vers le PC : 01, une lettre, une valeur.
//   'L' 0/1 : ligne raccrochée ou prise    'T' v : caractère émis sur la ligne    'A' 0 : un caractère reçu du PC est parti vers l'ACIA
//   'R' 0/1 : fin ou début d'une émission vers la cassette    'W' v : octet émis vers la cassette
//   'M' v : disquettes ; bits 0 et 1 modifiées, bits 2 et 3 présentes
//   'O' v : octet imprimé
//   'G' 0, puis les octets demandés
`default_nettype none
module uplink #(parameter DIV = 234, FAST_DIV = 27) (
    input  wire       clk, rst,
    input  wire       hello,            // le PC demande l'état
    input  wire       taken, recording,
    input  wire       sent, tape,       // sent : un clk ; tape : vers la cassette, sinon vers la ligne
    input  wire [7:0] data,
    input  wire       ack,
    // imprimante : un octet à la fois, gardé tant que le PC n'écoute pas
    input  wire       run, cycle, printer, prn,
    input  wire [7:0] prn_data,
    output reg        prn_ack,          // un clk : octet parti, et 100 µs au moins écoulées
    input  wire       fast,
    input  wire [3:0] disks,
    // lecture de la mémoire des disquettes
    input  wire        dump,            // un clk
    input  wire [20:0] dump_addr,
    input  wire [15:0] dump_len,
    output wire        dumping,
    output reg         mreq,
    output reg  [20:0] maddr,
    input  wire        mack,
    input  wire [31:0] mq,
    output reg        tx
);
    wire [15:0] BIT = (fast ? FAST_DIV[15:0] : DIV[15:0]) - 16'd1;
    reg  [3:0]  dq;
    reg         pm, pg, have;
    reg  [16:0] todo;                                            // octets à envoyer
    reg  [7:0]  q;
    assign dumping = pg || todo != 17'd0 || n != 5'd0;
    reg        tq, rq, pt, pr, pd;                           // états déjà connus, messages en attente
    reg [2:0]  acks;
    reg        pp, po, pw;                                       // octet à envoyer, en route, à acquitter
    reg [7:0]  p;
    reg [6:0]  pt100;
    reg        linked;
    wire       link = run && printer;
    reg [15:0] d;                                                // lettre, valeur
    reg [15:0] cnt;
    reg [4:0]  n;                                                // bits restants : 3 octets de 10 bits
    reg [29:0] sh;
    function [29:0] frame(input [7:0] c, input [7:0] v); frame = {1'b1, v, 1'b0, 1'b1, c, 1'b0, 1'b1, 8'h01, 1'b0}; endfunction
    always @(posedge clk) begin
        tq <= taken; rq <= recording;
        if (cnt != 16'd0) cnt <= cnt - 16'd1;
        else if (n != 5'd0) begin tx <= sh[0]; sh <= {1'b1, sh[29:1]}; n <= n - 5'd1; cnt <= BIT; end
        else begin
            tx <= 1'b1;
            po <= 1'b0;
            if (todo != 17'd0 && !pg) begin
                if (have) begin have <= 1'b0; todo <= todo - 17'd1; sh <= {20'hFFFFF, 1'b1, q, 1'b0}; n <= 5'd10; end
            end else if (pd) begin pd <= 1'b0; sh <= frame(d[15:8], d[7:0]); n <= 5'd30; end
            else if (pt) begin pt <= 1'b0; sh <= frame("L", {7'd0, taken}); n <= 5'd30; end
            else if (pr) begin pr <= 1'b0; sh <= frame("R", {7'd0, recording}); n <= 5'd30; end
            else if (acks != 3'd0) begin acks <= acks - 3'd1; sh <= frame("A", 8'd0); n <= 5'd30; end
            else if (pp && printer) begin pp <= 1'b0; po <= 1'b1; sh <= frame("O", p); n <= 5'd30; end
            else if (pm) begin pm <= 1'b0; sh <= frame("M", {4'd0, disks}); n <= 5'd30; end
            else if (pg) begin pg <= 1'b0; sh <= frame("G", 8'd0); n <= 5'd30; end
        end
        // octet d'avance
        if (mreq) begin if (mack) begin mreq <= 1'b0; have <= 1'b1; q <= mq[8 * maddr[1:0] +: 8]; maddr <= maddr + 21'd1; end end
        else if (todo != 17'd0 && !have) mreq <= 1'b1;
        if (dump) begin pg <= 1'b1; todo <= {1'b0, dump_len}; maddr <= dump_addr; have <= 1'b0; end
        dq <= disks;
        if (hello || dq != disks) pm <= 1'b1;
        if (hello || tq != taken) pt <= 1'b1;
        if (hello || rq != recording) pr <= 1'b1;
        if (sent) begin pd <= 1'b1; d <= {tape ? "W" : "T", data}; end
        if (ack) acks <= acks + 3'd1;
        prn_ack <= 1'b0;
        if (cycle && pt100 != 7'd0) pt100 <= pt100 - 7'd1;
        if (pw && !pp && !po && pt100 == 7'd0) begin pw <= 1'b0; prn_ack <= 1'b1; end
        // allumée, elle acquitte une fois : le moniteur d'origine attend ce signal avant son premier caractère
        linked <= link;
        if (link && !linked && !pw) begin pw <= 1'b1; pt100 <= 7'd83; end
        if (prn) begin pp <= 1'b1; pw <= 1'b1; p <= prn_data; pt100 <= 7'd83; end
        if (!run) begin pp <= 1'b0; pw <= 1'b0; prn_ack <= 1'b0; end
        if (rst) begin tx <= 1'b1; cnt <= 16'd0; n <= 5'd0; pt <= 1'b0; pr <= 1'b0; pd <= 1'b0; acks <= 3'd0; pm <= 1'b0; pg <= 1'b0; todo <= 17'd0; have <= 1'b0; mreq <= 1'b0; po <= 1'b0; pt100 <= 7'd0; linked <= 1'b0; end
    end
endmodule
`default_nettype wire
