// SPDX-License-Identifier: EUPL-1.2
// AY-3-8910A : registres, ports et son. Un pas de calcul toutes les 8 périodes de 1,75 MHz.
`default_nettype none
module ay8910 (
    input  wire        clk, rst, wr, a0,
    input  wire [7:0]  din,
    output reg  [7:0]  dout,
    input  wire [7:0]  ioa, iob,
    input  wire        tick,
    output reg  [15:0] sound            // somme des trois voies, 0 à 32766
);
    reg [7:0]  sel, r[0:15];
    reg [7:0]  mask;
    wire [7:0] mixer = r[7];
    integer i, j;
    always @* case (sel[3:0])
        4'd1, 4'd3, 4'd5, 4'd13: mask = 8'h0F;
        4'd6, 4'd8, 4'd9, 4'd10: mask = 8'h1F;
        default: mask = 8'hFF;
    endcase
    always @* begin
        dout = r[sel[3:0]];
        if (sel[3:0] == 4'd14 && !mixer[6]) dout = ioa;
        if (sel[3:0] == 4'd15 && !mixer[7]) dout = iob;
        if (sel[7:4] != 4'd0) dout = 8'hFF;
    end

    reg [11:0] cnt [0:2];
    reg [2:0]  out;
    reg [5:0]  ncnt;
    reg [16:0] lfsr;
    reg [16:0] ecnt;
    reg [3:0]  step;
    reg        up, held, off;           // enveloppe : montée, arrêtée, éteinte
    wire [5:0]  nper = r[6][4:0] == 5'd0 ? 6'd1 : {r[6][4:0], 1'b0} - 6'd1;
    wire [15:0] ep   = {r[12], r[11]};
    wire [16:0] eper = ep == 16'd0 ? 17'd1 : {ep, 1'b0} - 17'd1;
    wire [3:0]  env  = off ? 4'd0 : up ? step : ~step;
    wire [3:0]  shape = r[13][3:0];

    function [13:0] volume(input [3:0] v);
        case (v)
            4'd0: volume = 14'd0;      4'd1: volume = 14'd86;     4'd2: volume = 14'd154;    4'd3: volume = 14'd221;
            4'd4: volume = 14'd327;    4'd5: volume = 14'd441;    4'd6: volume = 14'd633;    4'd7: volume = 14'd844;
            4'd8: volume = 14'd1209;   4'd9: volume = 14'd1622;   4'd10: volume = 14'd2303;  4'd11: volume = 14'd3070;
            4'd12: volume = 14'd4376;  4'd13: volume = 14'd5844;  4'd14: volume = 14'd8282;  default: volume = 14'd10922;
        endcase
    endfunction
    wire [2:0]  on = (out | mixer[2:0]) & ({3{lfsr[0]}} | mixer[5:3]);
    wire [13:0] va = on[0] ? volume(r[8][4]  ? env : r[8][3:0])  : 14'd0;
    wire [13:0] vb = on[1] ? volume(r[9][4]  ? env : r[9][3:0])  : 14'd0;
    wire [13:0] vc = on[2] ? volume(r[10][4] ? env : r[10][3:0]) : 14'd0;

    reg [11:0] per [0:2];
    always @* for (j = 0; j < 3; j = j + 1) per[j] = {r[2*j+1][3:0], r[2*j]};

    always @(posedge clk) begin
        sound <= {2'd0, va} + {2'd0, vb} + {2'd0, vc};
        if (tick) begin
            if (ncnt >= nper) begin ncnt <= 6'd0; lfsr <= {lfsr[0] ^ lfsr[3], lfsr[16:1]}; end
            else ncnt <= ncnt + 6'd1;
            if (ecnt >= eper) begin
                ecnt <= 17'd0;
                if (!held) begin
                    if (step != 4'd15) step <= step + 4'd1;
                    else begin
                        step <= 4'd0;
                        if (!shape[3]) begin held <= 1'b1; off <= 1'b1; end
                        else begin
                            if (shape[1]) up <= !up;
                            if (shape[0]) begin held <= 1'b1; step <= 4'd15; end
                        end
                    end
                end
            end else ecnt <= ecnt + 17'd1;
            for (i = 0; i < 3; i = i + 1)
                if (cnt[i] + 12'd1 >= per[i] || cnt[i] == 12'hFFF) begin cnt[i] <= 12'd0; out[i] <= !out[i]; end
                else cnt[i] <= cnt[i] + 12'd1;
        end
        if (wr) begin
            if (!a0) sel <= din;
            else if (sel[7:4] == 4'd0) begin
                r[sel[3:0]] <= din & mask;
                if (sel[3:0] == 4'd13) begin ecnt <= 17'd0; step <= 4'd0; held <= 1'b0; off <= 1'b0; up <= din[2]; end
            end
        end
        if (rst) begin
            sel <= 8'd0;
            for (i = 0; i < 16; i = i + 1) r[i] <= 8'd0;
            for (i = 0; i < 3; i = i + 1) cnt[i] <= 12'd0;
            out <= 3'd0; ncnt <= 6'd0; lfsr <= 17'd1; ecnt <= 17'd0; step <= 4'd0; up <= 1'b0; held <= 1'b0; off <= 1'b0;
        end
    end
endmodule
`default_nettype wire
