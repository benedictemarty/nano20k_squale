// SPDX-License-Identifier: EUPL-1.2
// Réception série 8N1.
`default_nettype none
module uart_rx #(parameter DIV = 234, FAST_DIV = 27) (
    input  wire       clk, rst, rx,
    input  wire       fast,             // 1 000 000 bauds au lieu de 115 200
    output reg  [7:0] data,
    output reg        valid
);
    wire [15:0] BIT = fast ? FAST_DIV[15:0] : DIV[15:0];
    reg [1:0]  sync;
    reg [15:0] cnt;
    reg [3:0]  bits;                                             // 0 : repos ; 1 : départ ; 2 à 9 : données ; 10 : arrêt
    always @(posedge clk) begin
        sync  <= {sync[0], rx};
        valid <= 1'b0;
        if (bits == 4'd0) begin
            cnt <= BIT >> 1;
            if (!sync[1]) bits <= 4'd1;
        end else if (cnt != 16'd0) cnt <= cnt - 16'd1;
        else begin
            cnt  <= BIT - 16'd1;
            bits <= bits + 4'd1;
            if (bits == 4'd1 && sync[1]) bits <= 4'd0;           // parasite
            else if (bits == 4'd10) begin bits <= 4'd0; valid <= sync[1]; end
            else if (bits != 4'd1) data <= {sync[1], data[7:1]};
        end
        if (rst) begin sync <= 2'b11; bits <= 4'd0; valid <= 1'b0; cnt <= 16'd0; data <= 8'd0; end
    end
endmodule
`default_nettype wire
