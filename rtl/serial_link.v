// SPDX-License-Identifier: EUPL-1.2
// Commandes venues du port série : texte frappé au clavier, touches, manettes, cartouche.
//   octet seul        caractère ASCII, tapé comme par un utilisateur (4 images enfoncé, 4 images relâché)
//   01 'C' bas haut   cartouche, taille sur 16 bits (0 = 65536), puis les données ; la machine est arrêtée puis relancée
//   01 'E'            retire la cartouche et relance      01 'R'  relance
//   01 'K' code       touche : bit 7 enfoncée, bits 5 à 3 rangée, bits 2 à 0 place ; places 0 des rangées 0 à 2 : Shift, Ctrl, Lock
//   01 'M'            ouvre ou ferme le menu ; menu ouvert, manette 1, Ret et Échap y vont au lieu d'aller à la machine
//   01 'B' taille (3 octets, bas d'abord), données : bande, voir line.v ; la machine continue ; taille 0 : retire la bande
//   01 'V' rembobine    01 'S' 0/1 : bande à vitesse réelle ou 16 fois plus rapide
//   01 'P' 0/1 : porteuse du modem    01 'D' v : caractère reçu par le modem    01 'I' : demande l'état, voir uplink.v
//   01 'J' m1 m2      manettes : bits 0 à 3 droite, gauche, bas, haut ; bit 7 tir
`default_nettype none
module serial_link #(parameter SECOND = 27_000_000) (
    input  wire        clk, rst,
    input  wire [7:0]  rx,
    input  wire        rx_valid,
    input  wire        frame,           // une fois par image
    input  wire        restarted,       // machine relancée
    // menu et carte SD
    input  wire        menu_open, eject,
    output reg         menu_toggle, menu_ok, menu_esc,
    input  wire        sd_halt, sd_loaded, sd_ok,
    input  wire [15:0] sd_last,
    output wire [63:0] keys,
    output wire [2:0]  mods,            // Lock, Shift, Ctrl : bits 4, 5 et 6 du port B
    output reg  [7:0]  joy1, joy2,
    output reg         halt,
    output reg         cart_present,
    output reg  [15:0] cart_last,
    output reg         cart_we,
    output reg  [20:0] cart_waddr,
    output reg         tape_we,         // avec cart_we
    output reg  [20:0] tape_size,
    output reg         rewind, fast,
    input  wire        line_taken,
    output reg         carrier, char_valid, hello,
    output reg  [7:0]  cart_wdata
);
    localparam TEXT = 4'd0, CMD = 4'd1, KEY = 4'd2, JOY1 = 4'd3, JOY2 = 4'd4, SIZE1 = 4'd5, SIZE2 = 4'd6, LOAD = 4'd7,
               TAPE1 = 4'd8, TAPE2 = 4'd9, TAPE3 = 4'd10, TAPE = 4'd11, SPEED = 4'd12, CARRIER = 4'd13, CHAR = 4'd14;
    reg [3:0]  st;
    reg [24:0] idle;
    reg [20:0] waddr, tsize;
    reg [63:0] held;
    reg [2:0]  hmods;

    // file d'attente du texte
    reg [6:0]  fifo [0:63];
    reg [5:0]  wp, rp;
    reg [6:0]  ch;
    wire [7:0] k;
    keymap map (.ascii(ch), .key(k));
    wire       ctl = !k[7] && ch >= 7'd1 && ch <= 7'd26;         // Ctrl + lettre
    wire [7:0] kl;
    keymap map2 (.ascii({2'b11, ch[4:0]}), .key(kl));
    wire [5:0] pos = ctl ? kl[5:0] : k[5:0];

    // frappe ; le Squale démarre verrouillé, un appui sur Shift le déverrouille avant le premier caractère
    localparam WAIT = 3'd0, UNLOCK = 3'd1, UNLOCKED = 3'd2, READ = 3'd3, DOWN = 3'd4, UP = 3'd5;
    reg [2:0]  ts;
    reg [2:0]  cnt;
    reg        unlocked;
    reg  [6:0] settle;                                           // le moniteur met du temps à écouter le clavier : 100 images
    wire       down = ts == DOWN && (k[7] || ctl);
    wire [63:0] raw = held | (down ? 64'd1 << pos : 64'd0);
    assign keys = raw & 64'hFEFEFEFEFEFEFEFE;                    // les places 0 ne sont pas câblées
    assign mods = hmods | {down && ctl, (down && k[7] && k[6]) || ts == UNLOCK, 1'b0};

    always @(posedge clk) begin
        cart_we <= 1'b0; tape_we <= 1'b0;
        {rewind, char_valid, hello} <= 3'd0;
        if (!line_taken) carrier <= 1'b0;
        {menu_toggle, menu_ok, menu_esc} <= 3'd0;
        idle <= rx_valid || st == TEXT ? 25'd0 : idle + 25'd1;
        if (halt && st == TEXT && restarted) halt <= 1'b0;
        if (rx_valid) case (st)
            TEXT: if (rx == 8'h01) st <= CMD;
                  else if (menu_open) begin menu_ok <= rx == 8'h0D; menu_esc <= rx == 8'h1B; end
                  else if (!rx[7] && wp + 6'd1 != rp) begin fifo[wp] <= rx[6:0]; wp <= wp + 6'd1; end
            CMD: begin
                st <= TEXT;
                case (rx)
                    "C": begin st <= SIZE1; halt <= 1'b1; cart_present <= 1'b0; end
                    "E": begin halt <= 1'b1; cart_present <= 1'b0; end
                    "R": halt <= 1'b1;
                    "M": menu_toggle <= 1'b1;
                    "K": st <= KEY;
                    "J": st <= JOY1;
                    "B": begin st <= TAPE1; tape_size <= 21'd0; end
                    "V": rewind <= 1'b1;
                    "S": st <= SPEED;
                    "P": st <= CARRIER;
                    "D": st <= CHAR;
                    "I": hello <= 1'b1;
                    default: ;
                endcase
            end
            KEY: begin
                st <= TEXT;
                if (rx[2:0] == 3'd0) case (rx[5:3])
                    3'd0: hmods[1] <= rx[7];
                    3'd1: hmods[2] <= rx[7];
                    3'd2: hmods[0] <= rx[7];
                    default: ;
                endcase else held[rx[5:0]] <= rx[7];
            end
            SPEED: begin fast <= rx[0]; st <= TEXT; end
            CARRIER: begin carrier <= rx[0] && line_taken; st <= TEXT; end
            CHAR: begin cart_wdata <= rx; char_valid <= 1'b1; st <= TEXT; end
            TAPE1: begin tsize[7:0] <= rx; st <= TAPE2; end
            TAPE2: begin tsize[15:8] <= rx; st <= TAPE3; end
            TAPE3: begin tsize[20:16] <= rx[4:0]; waddr <= 21'd0; st <= {rx[4:0], tsize[15:0]} == 21'd0 ? TEXT : TAPE; end
            JOY1: begin joy1 <= rx & 8'h8F; st <= JOY2; end
            JOY2: begin joy2 <= rx & 8'h8F; st <= TEXT; end
            SIZE1: begin cart_last[7:0] <= rx; st <= SIZE2; end
            SIZE2: begin cart_last <= {rx, cart_last[7:0]} - 16'd1; waddr <= 21'd0; st <= LOAD; end
            default: begin
                cart_we <= 1'b1; tape_we <= st == TAPE;
                cart_waddr <= waddr;
                cart_wdata <= rx;
                waddr <= waddr + 21'd1;
                if (st == TAPE) begin if (waddr + 21'd1 == tsize) begin st <= TEXT; tape_size <= tsize; end end
                else if (waddr[15:0] == cart_last) begin st <= TEXT; cart_present <= 1'b1; end
            end
        endcase else if (idle == SECOND) st <= TEXT;             // commande abandonnée ; la machine repart

        if (eject) begin halt <= 1'b1; cart_present <= 1'b0; end
        if (sd_loaded && st == TEXT) begin cart_present <= sd_ok; cart_last <= sd_last; end

        if (hmods[1]) unlocked <= 1'b1;
        if (ts == READ) begin
            ch <= fifo[rp];
            rp <= rp + 6'd1;
            ts <= DOWN;
            cnt <= 3'd0;
        end else if (frame) begin
            cnt <= cnt + 3'd1;
            case (ts)
                WAIT: begin cnt <= 3'd0; if (wp != rp && settle == 7'd100) ts <= unlocked ? READ : UNLOCK; end
                UNLOCK: if (cnt == 3'd3) begin cnt <= 3'd0; ts <= UNLOCKED; unlocked <= 1'b1; end
                UNLOCKED, UP: if (cnt == 3'd3) begin cnt <= 3'd0; ts <= wp != rp ? READ : WAIT; end
                default: if (cnt == 3'd3) begin cnt <= 3'd0; ts <= UP; end
            endcase
        end
        if (frame && settle != 7'd100) settle <= settle + 7'd1;
        if (halt || sd_halt) begin settle <= 7'd0; ts <= WAIT; unlocked <= 1'b0; if (st == TEXT) begin rp <= wp; end held <= 64'd0; hmods <= 3'd0; end
        if (rst) begin
            settle <= 7'd0;
            st <= TEXT; ts <= WAIT; cnt <= 3'd0; unlocked <= 1'b0; wp <= 6'd0; rp <= 6'd0; held <= 64'd0; hmods <= 3'd0; joy1 <= 8'd0; joy2 <= 8'd0;
            halt <= 1'b0; cart_present <= 1'b0; cart_last <= 16'd0; idle <= 25'd0; ch <= 7'd0; waddr <= 21'd0; tsize <= 21'd0; tape_size <= 21'd0; fast <= 1'b0; carrier <= 1'b0; cart_we <= 1'b0; tape_we <= 1'b0; {rewind, char_valid, hello} <= 3'd0;
        end
    end
endmodule
`default_nettype wire
