// SPDX-License-Identifier: EUPL-1.2
// Messages vers le PC : 01, une lettre, une valeur.
//   'L' 0/1 : ligne raccrochée ou prise    'T' v : caractère émis sur la ligne    'A' 0 : un caractère reçu du PC est parti vers l'ACIA
//   'R' 0/1 : fin ou début d'une émission vers la cassette    'W' v : octet émis vers la cassette
`default_nettype none
module uplink #(parameter DIV = 234) (
    input  wire       clk, rst,
    input  wire       hello,            // le PC demande l'état
    input  wire       taken, recording,
    input  wire       sent, tape,       // sent : un clk ; tape : vers la cassette, sinon vers la ligne
    input  wire [7:0] data,
    input  wire       ack,
    output reg        tx
);
    localparam [15:0] BIT = DIV[15:0] - 16'd1;
    reg        tq, rq, pt, pr, pd;                           // états déjà connus, messages en attente
    reg [2:0]  acks;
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
            if (pd)      begin pd <= 1'b0; sh <= frame(d[15:8], d[7:0]); n <= 5'd30; end
            else if (pt) begin pt <= 1'b0; sh <= frame("L", {7'd0, taken}); n <= 5'd30; end
            else if (pr) begin pr <= 1'b0; sh <= frame("R", {7'd0, recording}); n <= 5'd30; end
            else if (acks != 3'd0) begin acks <= acks - 3'd1; sh <= frame("A", 8'd0); n <= 5'd30; end
        end
        if (hello || tq != taken) pt <= 1'b1;
        if (hello || rq != recording) pr <= 1'b1;
        if (sent) begin pd <= 1'b1; d <= {tape ? "W" : "T", data}; end
        if (ack) acks <= acks + 3'd1;
        if (rst) begin tx <= 1'b1; cnt <= 16'd0; n <= 5'd0; pt <= 1'b0; pr <= 1'b0; pd <= 1'b0; acks <= 3'd0; end
    end
endmodule
`default_nettype wire
