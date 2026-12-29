// SPDX-License-Identifier: EUPL-1.2
// SDRAM de 8 Mio contenue dans le GW2AR-18 (32 bits, 4 bancs, 2048 lignes, 256 colonnes), à 27 MHz.
// Trois créneaux fixes par cycle du 6809, qui dure 30 ou 31 clk : processeur, cartouche, rafraîchissement.
// La puce reçoit l'horloge inversée : ses entrées et ses sorties ont une demi-période de marge.
`default_nettype none
module sdram32 #(parameter INIT = 5400) (   // 200 µs
    input  wire        clk, rst,
    input  wire        cyc,             // dernier clk d'un cycle du processeur
    output reg         ready,           // initialisation finie
    // processeur : adresse stable dès le premier clk du cycle, donnée prête au 6e
    input  wire        cpu_en, cpu_we,
    input  wire [15:0] cpu_addr,
    input  wire [7:0]  cpu_din,
    output reg  [7:0]  cpu_q,
    // cartouche
    input  wire        cart_we,         // un clk
    input  wire        tape_we,         // avec cart_we : vers la bande
    input  wire [20:0] cart_waddr,
    input  wire [7:0]  cart_wdata,
    input  wire [15:0] cart_addr,
    output reg  [7:0]  cart_q,
    // bande : 2 Mio
    input  wire        tape_rd,         // jusqu'à tape_ok
    input  wire [20:0] tape_addr,
    output reg         tape_ok,
    output reg  [7:0]  tape_q,
    // disquettes, banc 3, dans le créneau du rafraîchissement : contrôleur (0) et PC (1) ; demande tenue jusqu'à ok
    input  wire [1:0]  disk_req, disk_we,
    input  wire [20:0] disk_addr0, disk_addr1,
    input  wire [7:0]  disk_din0, disk_din1,
    output reg  [1:0]  disk_ok,
    output reg  [31:0] disk_q,
    // puce
    output reg         cs_n, ras_n, cas_n, we_n,
    output reg  [1:0]  ba,
    output reg  [10:0] a,
    output reg  [3:0]  dqm,
    output reg  [31:0] dq_o,
    output reg         dq_oe,
    input  wire [31:0] dq_i
);
    localparam NOP = 4'b0111, ACT = 4'b0011, RD = 4'b0101, WR = 4'b0100, PRE = 4'b0010, REF = 4'b0001, LMR = 4'b0000;
    initial {cs_n, ras_n, cas_n, we_n, dq_oe} = {NOP, 1'b0};     // rien avant le premier front
    reg [12:0] boot;
    reg [4:0]  t;
    reg        pend;                    // octet de cartouche à écrire
    reg [20:0] paddr;
    reg        ptape;
    reg [7:0]  pdata;
    reg        busy, bwe;               // créneau en cours
    reg [20:0] baddr;
    reg [7:0]  bdata;
    reg        bcart, btape;
    reg  [1:0] bdisk;
    reg  [2:0] owed;                    // rafraîchissements sautés, 7 de suite au plus
    wire       slot_disk = t == 5'd20 && disk_req != 2'd0 && owed != 3'd7;
    wire [20:0] daddr = disk_req[1] ? disk_addr1 : disk_addr0;     // le PC d'abord : il n'attend pas
    wire       tape_turn = !pend && tape_rd && !tape_ok;         // la cartouche attend un cycle
    wire [20:0] side = pend ? paddr : tape_turn ? tape_addr : {5'd0, cart_addr};
    wire       slot_cpu  = t == 5'd0;
    wire       slot_cart = t == 5'd10;

    always @(posedge clk) begin
        {cs_n, ras_n, cas_n, we_n} <= NOP;
        dq_oe <= 1'b0;
        dqm   <= 4'b0000;
        tape_ok <= 1'b0;
        disk_ok <= 2'd0;
        t <= cyc ? 5'd0 : t == 5'd31 ? 5'd31 : t + 5'd1;
        if (cart_we) begin pend <= 1'b1; paddr <= cart_waddr; ptape <= tape_we; pdata <= cart_wdata; end

        if (!ready) begin
            boot <= boot + 13'd1;
            case (boot)
                INIT:      begin {cs_n, ras_n, cas_n, we_n} <= PRE; a <= 11'h400; end
                INIT + 4:  {cs_n, ras_n, cas_n, we_n} <= REF;
                INIT + 12: {cs_n, ras_n, cas_n, we_n} <= REF;
                INIT + 20: begin {cs_n, ras_n, cas_n, we_n} <= LMR; ba <= 2'd0; a <= 11'h020; end   // CAS 2, un mot
                INIT + 24: ready <= cyc;
                default: ;
            endcase
            if (boot == INIT + 24) boot <= boot;
            busy <= 1'b0;
        end else begin
            if ((slot_cpu && cpu_en) || slot_cart) begin
                busy  <= 1'b1;
                bcart <= slot_cart;
                btape <= tape_turn;
                bdisk <= 2'd0;
                bwe   <= slot_cart ? pend : cpu_we;
                baddr <= slot_cart ? side : {5'd0, cpu_addr};
                bdata <= slot_cart ? pdata : cpu_din;
                {cs_n, ras_n, cas_n, we_n} <= ACT;
                ba <= !slot_cart ? 2'd0 : (pend ? ptape : tape_turn) ? 2'd2 : 2'd1;
                a  <= slot_cart ? side[20:10] : {5'd0, cpu_addr[15:10]};
                if (slot_cart && !cart_we) pend <= 1'b0;
            end
            if (t == 5'd20) owed <= slot_disk ? owed + 3'd1 : 3'd0;
            if (slot_disk) begin
                busy  <= 1'b1;
                bdisk <= disk_req[1] ? 2'b10 : 2'b01;
                bwe   <= disk_req[1] ? disk_we[1] : disk_we[0];
                bdata <= disk_req[1] ? disk_din1 : disk_din0;
                baddr <= daddr;
                {cs_n, ras_n, cas_n, we_n} <= ACT;
                ba <= 2'd3;
                a  <= daddr[20:10];
            end
            if (busy && (t == 5'd2 || t == 5'd12 || t == 5'd22)) begin
                {cs_n, ras_n, cas_n, we_n} <= bwe ? WR : RD;
                a <= {3'b100, baddr[9:2]};                       // A10 : précharge automatique
                if (bwe) begin dqm <= ~(4'd1 << baddr[1:0]); dq_oe <= 1'b1; dq_o <= {4{bdata}}; end
            end
            if (busy && t == 5'd24) begin busy <= 1'b0; disk_ok <= bdisk; disk_q <= dq_i; end
            if (busy && (t == 5'd4 || t == 5'd14)) begin
                busy <= 1'b0;
                if (!bwe) begin
                    if (!bcart)     cpu_q  <= dq_i[8*baddr[1:0] +: 8];
                    else if (btape) begin tape_q <= dq_i[8*baddr[1:0] +: 8]; tape_ok <= 1'b1; end
                    else            cart_q <= dq_i[8*baddr[1:0] +: 8];
                end
            end
            if (t == 5'd20 && !slot_disk) {cs_n, ras_n, cas_n, we_n} <= REF;
        end
        if (rst) begin
            boot <= 13'd0; ready <= 1'b0; busy <= 1'b0; pend <= 1'b0; t <= 5'd31; cpu_q <= 8'd0; cart_q <= 8'hFF;
            bwe <= 1'b0; bcart <= 1'b0; btape <= 1'b0; bdisk <= 2'd0; owed <= 3'd0; disk_ok <= 2'd0; disk_q <= 32'd0; tape_ok <= 1'b0; tape_q <= 8'd0; ba <= 2'd0; a <= 11'd0;
        end
    end
endmodule
`default_nettype wire
