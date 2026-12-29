// SPDX-License-Identifier: EUPL-1.2
// Codage TMDS d'une voie (DVI 1.0).
`default_nettype none
module tmds_encoder (
    input  wire       clk,
    input  wire [7:0] d,
    input  wire [1:0] c,                // vsync, hsync sur la voie bleue
    input  wire       de,
    output reg  [9:0] q
);
    integer i;
    reg [3:0] ones, onesq;
    reg [8:0] m;
    reg       xn;
    always @* begin
        ones = 4'd0;
        for (i = 0; i < 8; i = i + 1) ones = ones + {3'd0, d[i]};
        xn = ones > 4'd4 || (ones == 4'd4 && !d[0]);
        m[0] = d[0];
        for (i = 1; i < 8; i = i + 1) m[i] = m[i-1] ^ d[i] ^ xn;
        m[8] = !xn;
        onesq = 4'd0;
        for (i = 0; i < 8; i = i + 1) onesq = onesq + {3'd0, m[i]};
    end
    wire signed [5:0] diff = $signed({1'b0, onesq, 1'b0}) - 6'sd8;   // uns moins zéros
    reg  signed [5:0] cnt;
    always @(posedge clk)
        if (!de) begin
            cnt <= 6'sd0;
            case (c)
                2'b00: q <= 10'b1101010100;
                2'b01: q <= 10'b0010101011;
                2'b10: q <= 10'b0101010100;
                default: q <= 10'b1010101011;
            endcase
        end else if (cnt == 6'sd0 || diff == 6'sd0) begin
            q   <= {!m[8], m[8], m[8] ? m[7:0] : ~m[7:0]};
            cnt <= m[8] ? cnt + diff : cnt - diff;
        end else if ((cnt > 6'sd0) == (diff > 6'sd0)) begin
            q   <= {1'b1, m[8], ~m[7:0]};
            cnt <= cnt - diff + (m[8] ? 6'sd2 : 6'sd0);
        end else begin
            q   <= {1'b0, m[8], m[7:0]};
            cnt <= cnt + diff - (m[8] ? 6'sd0 : 6'sd2);
        end
    initial cnt = 6'sd0;
endmodule
`default_nettype wire
