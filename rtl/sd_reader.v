// SPDX-License-Identifier: EUPL-1.2
// Carte SD en mode SPI : mise en route et lecture de secteurs de 512 octets, CRC contrôlé. SD version 1, version 2 et SDHC.
`default_nettype none
module sd_reader #(parameter SECOND = 27_000_000, SLOW = 40, FAST = 3) (   // demi-périodes : 337 kHz, puis 4,5 MHz
    input  wire        clk, rst,
    input  wire        init,            // un clk : (re)mise en route
    input  wire        read,            // un clk, quand ready et !busy
    input  wire [31:0] sector,
    input  wire        hold,            // levé : l'octet suivant attend, l'horloge de la carte aussi
    output reg         ready, busy,
    output reg         fail,            // pas de carte, délai dépassé ou CRC faux ; il faut un nouvel init
    output reg  [7:0]  data,
    output reg         valid,           // 512 fois par secteur
    output reg         cs_n, sck, mosi,
    input  wire        miso
);
    // ---- un octet ----
    reg        go, act, done;
    reg [7:0]  tx, sh, rx;
    reg [2:0]  bitn;
    reg [5:0]  div;
    wire [5:0] half = ready ? FAST[5:0] - 6'd1 : SLOW[5:0] - 6'd1;
    always @(posedge clk) begin
        done <= 1'b0;
        if (go) begin act <= 1'b1; sh <= tx; mosi <= tx[7]; bitn <= 3'd7; div <= half; end
        else if (act) begin
            if (div != 6'd0) div <= div - 6'd1;
            else begin
                div <= half;
                sck <= !sck;
                if (!sck) rx <= {rx[6:0], miso};
                else if (bitn == 3'd0) begin act <= 1'b0; done <= 1'b1; mosi <= 1'b1; end
                else begin bitn <= bitn - 3'd1; sh <= {sh[6:0], 1'b1}; mosi <= sh[6]; end
            end
        end
        if (rst) begin act <= 1'b0; sck <= 1'b0; mosi <= 1'b1; rx <= 8'hFF; end
    end

    localparam IDLE = 5'd0, WAIT = 5'd1, POWER = 5'd2, CMD = 5'd3, CMDB = 5'd4, R1 = 5'd5, A0 = 5'd6, A8 = 5'd7, A8D = 5'd8, A55 = 5'd9,
               A41 = 5'd10, A58 = 5'd11, A58D = 5'd12, A16 = 5'd13, A17 = 5'd14, TOKEN = 5'd15, BODY = 5'd16, CRC = 5'd17, END = 5'd18, BAD = 5'd19;
    reg [4:0]  st, ret, after;
    reg [9:0]  n;
    reg [5:0]  c;
    reg [31:0] arg;
    reg [7:0]  r1;
    reg        v2, block;
    reg [24:0] timer;
    reg [15:0] crc;
    integer    i;
    reg [15:0] cn;
    always @* begin                                              // CRC-16 CCITT, un octet
        cn = crc;
        for (i = 7; i >= 0; i = i - 1) cn = {cn[14:0], 1'b0} ^ (cn[15] ^ rx[i] ? 16'h1021 : 16'd0);
    end
    wire late = timer == SECOND[24:0];

    task byte_(input [7:0] v, input [4:0] next); begin tx <= v; go <= 1'b1; st <= WAIT; ret <= next; end endtask
    task command(input [5:0] number, input [31:0] a, input [4:0] next); begin c <= number; arg <= a; after <= next; st <= CMD; end endtask

    always @(posedge clk) begin
        go <= 1'b0;
        valid <= 1'b0;
        if (!late) timer <= timer + 25'd1;
        case (st)
            IDLE: begin
                busy <= 1'b0;
                if (read && ready) begin busy <= 1'b1; timer <= 25'd0; command(6'd17, block ? sector : sector << 9, A17); end
            end
            WAIT: if (done) st <= ret;
            POWER: if (n == 10'd10) command(6'd0, 32'd0, A0); else begin n <= n + 10'd1; byte_(8'hFF, POWER); end

            CMD: begin cs_n <= 1'b0; n <= 10'd0; byte_(8'hFF, CMDB); end
            CMDB: begin
                n <= n + 10'd1;
                case (n[2:0])
                    3'd0: byte_({2'b01, c}, CMDB);
                    3'd1: byte_(arg[31:24], CMDB);
                    3'd2: byte_(arg[23:16], CMDB);
                    3'd3: byte_(arg[15:8], CMDB);
                    3'd4: byte_(arg[7:0], CMDB);
                    3'd5: byte_(c == 6'd0 ? 8'h95 : c == 6'd8 ? 8'h87 : 8'hFF, CMDB);
                    default: begin n <= 10'd0; byte_(8'hFF, R1); end
                endcase
            end
            R1: if (!rx[7] || n == 10'd15) begin r1 <= rx; n <= 10'd0; st <= after; end
                else begin n <= n + 10'd1; byte_(8'hFF, R1); end

            A0: if (r1 == 8'h01) command(6'd8, 32'h000001AA, A8);
                else if (late) st <= BAD;
                else begin cs_n <= 1'b1; n <= 10'd0; st <= POWER; end
            A8: if (r1[7]) st <= BAD;
                else if (r1[2]) begin v2 <= 1'b0; command(6'd55, 32'd0, A55); end    // commande inconnue : version 1
                else begin v2 <= 1'b1; byte_(8'hFF, A8D); end
            A8D: if (n == 10'd3) begin if (rx == 8'hAA) command(6'd55, 32'd0, A55); else st <= BAD; end
                 else begin n <= n + 10'd1; byte_(8'hFF, A8D); end
            A55: command(6'd41, v2 ? 32'h40000000 : 32'd0, A41);
            A41: if (r1 == 8'h00) begin
                     if (v2) command(6'd58, 32'd0, A58); else begin block <= 1'b0; command(6'd16, 32'd512, A16); end
                 end else if (late) st <= BAD;
                 else command(6'd55, 32'd0, A55);
            A58: byte_(8'hFF, A58D);
            A58D: begin
                if (n == 10'd0) block <= rx[6];
                if (n == 10'd3) begin if (block) begin r1 <= 8'd0; st <= A16; end else command(6'd16, 32'd512, A16); end
                else begin n <= n + 10'd1; byte_(8'hFF, A58D); end
            end
            A16: if (r1 != 8'h00) st <= BAD; else begin ready <= 1'b1; cs_n <= 1'b1; byte_(8'hFF, IDLE); end

            A17: if (r1 != 8'h00) st <= BAD; else byte_(8'hFF, TOKEN);
            TOKEN: if (rx == 8'hFE) begin n <= 10'd0; crc <= 16'd0; byte_(8'hFF, BODY); end
                   else if (late || rx != 8'hFF) st <= BAD;
                   else byte_(8'hFF, TOKEN);
            BODY: if (!hold) begin
                data <= rx; valid <= 1'b1; crc <= cn;
                n <= n + 10'd1;
                byte_(8'hFF, n == 10'd511 ? CRC : BODY);
            end
            CRC: begin                                           // le reste est nul après les deux octets de contrôle
                crc <= cn;
                n <= n + 10'd1;
                if (n[0]) st <= END; else byte_(8'hFF, CRC);
            end
            END: if (crc != 16'd0) st <= BAD; else begin cs_n <= 1'b1; byte_(8'hFF, IDLE); end
            default: begin fail <= 1'b1; ready <= 1'b0; busy <= 1'b0; cs_n <= 1'b1; end
        endcase
        if (init && !act && !go) begin
            st <= POWER; n <= 10'd0; timer <= 25'd0; ready <= 1'b0; busy <= 1'b1; fail <= 1'b0; cs_n <= 1'b1; block <= 1'b0;
        end
        if (rst) begin
            st <= IDLE; ret <= IDLE; after <= IDLE; ready <= 1'b0; busy <= 1'b0; fail <= 1'b0; cs_n <= 1'b1; v2 <= 1'b0; block <= 1'b0;
            n <= 10'd0; timer <= 25'd0; crc <= 16'd0; r1 <= 8'hFF; c <= 6'd0; arg <= 32'd0; tx <= 8'hFF; data <= 8'd0;
        end
    end
endmodule
`default_nettype wire
