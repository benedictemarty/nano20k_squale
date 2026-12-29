// SPDX-License-Identifier: EUPL-1.2
// Son vers le MAX98357A : I2S, 16 bits, 46 875 échantillons par seconde, la même valeur à gauche et à droite.
`default_nettype none
module i2s_out (
    input  wire        clk, rst,
    input  wire        tick,            // 218 750 Hz
    input  wire [15:0] sound,           // sans signe
    output reg  signed [15:0] sample,
    output reg         bck, ws, sd
);
    // composante continue retirée, comme par le condensateur de liaison, puis lissage
    reg signed [31:0] dc;
    wire signed [31:0] in = {1'b0, sound, 15'd0};
    wire signed [31:0] ac = in - dc;
    wire signed [15:0] ac16 = ac[30:15];
    wire signed [16:0] mean = sample + ac16;
    reg [3:0]  div;
    reg [4:0]  n;
    reg [15:0] sh;
    always @(posedge clk) begin
        if (tick) begin
            dc <= dc + (ac >>> 12);
            sample <= mean[16:1];
        end
        div <= div == 4'd8 ? 4'd0 : div + 4'd1;
        if (div == 4'd8) begin
            bck <= !bck;
            if (bck) begin                                       // les données changent sur le front descendant
                n  <= n + 5'd1;
                ws <= n + 5'd1 >= 5'd16;
                sd <= sh[15];                                    // un temps après WS
                sh <= n[3:0] == 4'd15 ? sample : {sh[14:0], 1'b0};
            end
        end
        if (rst) begin dc <= 32'sd0; sample <= 16'sd0; div <= 4'd0; n <= 5'd31; sh <= 16'd0; bck <= 1'b0; ws <= 1'b0; sd <= 1'b0; end
    end
endmodule
`default_nettype wire
