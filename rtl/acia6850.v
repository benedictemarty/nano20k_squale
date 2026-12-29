// SPDX-License-Identifier: EUPL-1.2
// ACIA 6850, au niveau du bit. Horloges du Squale : 19 200 Hz en réception, 19 200 ou 1 200 Hz en émission. Sa sortie IRQ n'est pas reliée.
`default_nettype none
module acia6850 (
    input  wire       clk, rst, en,     // en : fin d'un cycle du 6809
    input  wire       cs, we, rs,       // cs : seulement avec en
    input  wire [7:0] din,
    output wire [7:0] dout,
    input  wire       rxd, dcd,         // dcd : 1 = pas de porteuse
    input  wire       rx_fast,          // réception 16 fois plus rapide, pour les cassettes
    input  wire       tx_fast,          // 1 200 bauds au lieu de 75
    output wire       rts, held,        // émission demandée ; réinitialisation en cours
    output reg        txd,
    output reg        sent,             // un clk : data part sur la ligne
    output reg  [7:0] data
);
    reg  [7:0]  ctl, rdr, tdr;
    reg         rdrf, tdre, fe, ovrn, pe, dcd_q, dcd_seen, status_read, rx_busy, live, bad;
    reg  [8:0]  rx_shift;
    reg  [11:0] tx_shift;
    reg  [3:0]  rx_n, tx_n;
    wire [7:0]  c = cs && we && !rs ? din : ctl;                 // un réglage compte dès le cycle de son écriture
    // unité : 1/192 de cycle, pour une horloge de 19 200 Hz
    reg  signed [21:0] rx_left, tx_left;
    wire signed [21:0] bit_time = c[1:0] == 2'd1 ? 22'sd140000 : c[1:0] == 2'd2 ? 22'sd560000 : 22'sd8750;
    wire        eight = c[4];
    wire        par   = !c[4] || c[3];                       // avec parité
    wire        oddp  = c[2];
    wire        two   = c[4:2] < 3'd2 || c[4:2] == 3'd4;     // deux bits d'arrêt
    wire [3:0]  total = 4'd7 + {3'd0, eight} + {3'd0, par};
    assign held = ctl[1:0] == 2'd3;
    assign rts  = !held && ctl[6:5] != 2'd2;
    wire        full  = rdrf && !dcd_q;
    wire        ready = tdre && !held;
    wire        irq   = (ctl[7] && (full || ovrn || dcd_seen)) || (ctl[6:5] == 2'd1 && ready);
    assign dout = rs ? rdr : {irq, pe, ovrn, fe, 1'b0, dcd_q || dcd_seen, ready, full};

    reg  [7:0]  v;
    reg         p;
    // suite d'étapes dans un même cycle : accès, réception, émission
    always @(posedge clk) begin
        sent <= 1'b0;
        if (en) begin
            if (cs && we && !rs) begin
                if (din[1:0] == 2'd3) begin
                    {rdrf, fe, ovrn, pe, dcd_seen, status_read, rx_busy} = 7'd0;
                    rdr = 8'd0; tdr = 8'd0; tdre = 1'b1; txd = 1'b1; rx_n = 4'd0; tx_n = 4'd0; rx_left = 22'sd0; tx_left = 22'sd0; rx_shift = 9'd0; tx_shift = 12'd0;
                end
                ctl = din;
            end
            if (cs && we && rs && ctl[1:0] != 2'd3) begin tdr = din; tdre = 1'b0; end
            if (cs && !we && !rs) status_read = 1'b1;
            if (cs && !we && rs) begin
                rdrf = 1'b0; ovrn = 1'b0;
                if (status_read) dcd_seen = 1'b0;
                status_read = 1'b0;
            end
            live = ctl[1:0] != 2'd3;
            if (dcd && !dcd_q && live) dcd_seen = 1'b1;
            dcd_q = dcd;
            if (live) begin
                if (dcd) begin rx_busy = 1'b0; rdrf = 1'b0; end
                else if (rx_busy) begin
                    rx_left = rx_left - (rx_fast ? 22'sd3072 : 22'sd192);
                    if (rx_left <= 22'sd0) begin
                        if (rx_n == 4'd0) begin                  // milieu du bit de départ
                            if (rxd) rx_busy = 1'b0;
                            rx_shift = 9'd0;
                        end else if (rx_n <= total) rx_shift[rx_n - 4'd1] = rxd;
                        else begin                               // premier bit d'arrêt
                            rx_busy = 1'b0;
                            if (rdrf) ovrn = 1'b1;
                            else begin
                                rdr = {eight && rx_shift[7], rx_shift[6:0]};
                                bad = (^rx_shift) != oddp;
                                pe = par && bad;
                                fe = !rxd;
                                rdrf = 1'b1;
                            end
                        end
                        rx_n = rx_n + 4'd1;
                        rx_left = rx_left + bit_time;
                    end
                end else if (!rxd) begin rx_busy = 1'b1; rx_n = 4'd0; rx_left = bit_time >>> 1; end

                if (tx_n != 4'd0 || tx_left > 22'sd0) tx_left = tx_left - (tx_fast ? 22'sd192 : 22'sd12);
                if (tx_left <= 22'sd0) begin
                    if (tx_n == 4'd0) begin
                        txd = 1'b1; tx_left = 22'sd0;
                        if (!tdre) begin
                            v = {eight && tdr[7], tdr[6:0]};
                            p = (^v) != oddp;
                            tx_shift = eight ? (par ? {2'b11, p, v, 1'b0} : {3'b111, v, 1'b0}) : {3'b011, p, v[6:0], 1'b0};
                            tx_n = 4'd1 + total + (two ? 4'd2 : 4'd1);
                            tdre = 1'b1; sent <= 1'b1; data <= v;
                        end
                    end
                    if (tx_n != 4'd0) begin
                        txd = tx_shift[0];
                        tx_shift = {1'b0, tx_shift[11:1]};
                        tx_n = tx_n - 4'd1;
                        tx_left = tx_left + bit_time;
                    end
                end
                if (ctl[6:5] == 2'd3) txd = 1'b0;                // coupure
            end
        end
        if (rst) begin
            ctl = 8'd3; rdr = 8'd0; tdr = 8'd0; {rdrf, fe, ovrn, pe, dcd_seen, status_read, rx_busy} = 7'd0; dcd_q = 1'b1; tdre = 1'b1; txd = 1'b1;
            rx_n = 4'd0; tx_n = 4'd0; rx_left = 22'sd0; tx_left = 22'sd0; rx_shift = 9'd0; tx_shift = 12'd0; sent <= 1'b0; data <= 8'd0;
        end
    end
endmodule
`default_nettype wire
