// SPDX-License-Identifier: EUPL-1.2
// PIA 6821. C2 en entrée : lu comme inactif, le Squale n'en a pas l'usage.
`default_nettype none
module pia6821 (
    input  wire       clk, rst,
    input  wire       en,           // fin d'un cycle du processeur, qu'il s'adresse ou non à ce boîtier
    input  wire       cs, we,
    input  wire [1:0] rs,
    input  wire [7:0] din,
    output reg  [7:0] dout,
    input  wire [7:0] pa_in, pb_in,
    output wire [7:0] pa, pb,       // état des broches
    input  wire       ca1, cb1,
    output wire       ca2, cb2,
    output wire       b_out         // tout le port B en sortie
);
    reg [7:0] ora, ddra, orb, ddrb;
    reg [5:0] cra, crb;
    reg       fa, fb, ca1_d, cb1_d, lowa, lowb;
    assign pa = (ora & ddra) | (pa_in & ~ddra);
    assign b_out = &ddrb;
    assign pb = (orb & ddrb) | (pb_in & ~ddrb);
    // bits 5 à 3 de la commande : 11x niveau, 10x descente après un accès, 0xx entrée
    assign ca2 = !cra[5] || (cra[4] ? cra[3] : !lowa);
    assign cb2 = !crb[5] || (crb[4] ? crb[3] : !lowb);
    wire edge_a = cra[1] ? ca1 && !ca1_d : !ca1 && ca1_d;
    wire edge_b = crb[1] ? cb1 && !cb1_d : !cb1 && cb1_d;
    always @* case (rs)
        2'd0: dout = cra[2] ? pa : ddra;
        2'd1: dout = {fa, 1'b0, cra};
        2'd2: dout = crb[2] ? pb : ddrb;
        default: dout = {fb, 1'b0, crb};
    endcase
    always @(posedge clk) begin
        ca1_d <= ca1;
        cb1_d <= cb1;
        if (en) begin
            // impulsion d'un cycle en mode 101 ; en mode 100, C2 attend le front de C1
            if (cra[3]) lowa <= 1'b0;
            if (crb[3]) lowb <= 1'b0;
            if (cs && we) case (rs)
                2'd0: if (cra[2]) ora <= din; else ddra <= din;
                2'd1: cra <= din[5:0];
                2'd2: if (crb[2]) begin orb <= din; lowb <= 1'b1; end else ddrb <= din;
                default: crb <= din[5:0];
            endcase
            if (cs && !we && rs == 2'd0 && cra[2]) begin lowa <= 1'b1; fa <= 1'b0; end
            if (cs && !we && rs == 2'd2 && crb[2]) fb <= 1'b0;
        end
        if (edge_a) begin fa <= 1'b1; if (!cra[3]) lowa <= 1'b0; end
        if (edge_b) begin fb <= 1'b1; if (!crb[3]) lowb <= 1'b0; end
        if (rst) begin
            {ora, ddra, orb, ddrb} <= 32'd0;
            {cra, crb} <= 12'd0;
            {fa, fb, lowa, lowb} <= 4'd0;
            ca1_d <= ca1;
            cb1_d <= cb1;
        end
    end
endmodule
`default_nettype wire
