// SPDX-License-Identifier: EUPL-1.2
// Contrôleur de disquettes WD1770 et lecteurs à 300 tours par minute, mêmes temps que Phosquale.
// Disquettes en SDRAM, 1 Mio par lecteur : une case de 6144 octets par piste et par face, au rang 2 * piste + face.
//   0 : nombre de secteurs (32 au plus)    1 : bit 7 piste formatée, bit 0 double densité
//   8 * (i + 1) : secteur i : C, H, R, N (bit 4 marque d'effacement, bit 5 contrôle faux), place dans la case sur 16 bits, poids faible d'abord
//   264 : octets des secteurs
// Le formatage range les secteurs à mesure : interrompu, il laisse la piste vide, comme une vraie disquette.
`default_nettype none
module wd1770 (
    input  wire        clk, rst, por,
    input  wire        cycle,           // fin d'un cycle du 6809
    input  wire        cs, we,          // seulement avec cycle
    input  wire [1:0]  rs,
    input  wire [7:0]  din,
    output reg  [7:0]  dout,
    input  wire        selected,        // un lecteur est choisi
    input  wire [1:0]  drive,
    input  wire        side, dd,
    input  wire [1:0]  present, protect,
    output reg  [1:0]  written,         // un clk : la disquette a changé
    output reg         motor,
    // mémoire : demande tenue jusqu'à ack ; écriture d'un octet, lecture d'un mot
    output reg         mreq, mwe,
    output reg  [20:0] maddr,
    output reg  [7:0]  mdin,
    input  wire        mack,
    input  wire [31:0] mq
);
    localparam BUSY = 0, DRQ = 1, LOST = 2, RNF = 4, SPUN = 5, WP = 6;
    localparam [17:0] REV = 18'd175000;                          // un tour
    localparam signed [23:0] REVS = 24'sd175000, SETTLE = 24'sd26250;
    localparam [3:0] IDLE = 4'd0, SPIN = 4'd1, STEPPED = 4'd2, SEARCH = 4'd3, READ = 4'd4, WFIRST = 4'd5, WRITE = 4'd6, ADDRESS = 4'd7, TFIRST = 4'd8, TRACK = 4'd9;
    reg  [3:0]  state;
    reg  [6:0]  status;
    reg  [7:0]  cmd, track, sector, data;
    reg         type1, inward;                                   // inward : dernier pas vers le centre
    reg  signed [23:0] left;
    reg  [17:0] rot;
    reg  [3:0]  idle;
    reg  [6:0]  head [0:3];
    wire [6:0]  h = head[drive];
    wire        disk = selected && !drive[1] && present[drive[0]];
    wire        prot = protect[drive[0]];

    // ---------- table des secteurs de la piste choisie, relue quand le choix change ----------
    reg  [31:0] ids [0:31];                                      // N et marques, R, H, C
    reg  [12:0] places [0:31];
    reg         iwe, pwe;                                        // une seule écriture à la fois : tables en mémoire répartie
    reg  [4:0]  iwa;
    reg  [31:0] iwd;
    always @(posedge clk) begin if (iwe) ids[iwa] <= iwd; if (pwe) places[iwa] <= iwd[12:0]; end
    reg         ivalid;
    reg  [9:0]  tag;
    wire [9:0]  want = {disk, drive[0], h, side};
    wire        ready = ivalid && tag == want;
    wire [8:0]  live3 = {want[7:0], 1'b0} + {1'b0, want[7:0]};
    reg  [5:0]  count;
    reg         tdd;
    wire        lisible = disk && tdd == dd && count != 6'd0;    // autre densité : rien de lisible
    reg  [5:0]  li;                                              // chargement
    reg         lhalf;
    reg  [1:0]  mkind;
    localparam [1:0] MHEAD = 2'd0, MSECT = 2'd1, MBYTE = 2'd2, MWRITE = 2'd3;

    localparam [1:0] RUN = 2'd0, PREP = 2'd1, SCAN = 2'd2, STEPS = 2'd3;
    reg  [1:0]  op;
    reg  [4:0]  at, si, best;
    wire [4:0]  ri = op == SCAN ? si : at;
    wire [31:0] id = ids[ri];
    wire [12:0] place = places[at];
    wire [1:0]  n = id[25:24];
    wire [10:0] size = 11'd128 << n;
    wire        there = lisible && {1'b0, at} < count;
    // 175000 / nombre de secteurs
    function [17:0] share(input [5:0] c);
        case (c)
            6'd2: share = 18'd87500; 6'd3: share = 18'd58333; 6'd4: share = 18'd43750; 6'd5: share = 18'd35000; 6'd6: share = 18'd29166; 6'd7: share = 18'd25000;
            6'd8: share = 18'd21875; 6'd9: share = 18'd19444; 6'd10: share = 18'd17500; 6'd11: share = 18'd15909; 6'd12: share = 18'd14583; 6'd13: share = 18'd13461;
            6'd14: share = 18'd12500; 6'd15: share = 18'd11666; 6'd16: share = 18'd10937; 6'd17: share = 18'd10294; 6'd18: share = 18'd9722; 6'd19: share = 18'd9210;
            6'd20: share = 18'd8750; 6'd21: share = 18'd8333; 6'd22: share = 18'd7954; 6'd23: share = 18'd7608; 6'd24: share = 18'd7291; 6'd25: share = 18'd7000;
            6'd26: share = 18'd6730; 6'd27: share = 18'd6481; 6'd28: share = 18'd6250; 6'd29: share = 18'd6034; 6'd30: share = 18'd5833; 6'd31: share = 18'd5645;
            6'd32: share = 18'd5468; default: share = 18'd0;
        endcase
    endfunction

    // ---------- recherche : un secteur par clk ----------
    reg  [3:0]  goal;                                            // état visé
    reg         any, verify, found;
    reg  [17:0] rot0, angle, nearest, step;
    wire [17:0] away = angle >= rot0 ? angle - rot0 : angle + (REV - rot0);
    wire        match = lisible && (verify ? id[7:0] == track : any || (id[7:0] == track && id[23:16] == sector));
    reg  [7:0]  steps;
    reg  signed [23:0] rate;
    always @* case (cmd[1:0])
        2'd0: rate = 24'sd5250;
        2'd1: rate = 24'sd10500;
        2'd2: rate = 24'sd17500;
        default: rate = 24'sd26250;
    endcase
    wire signed [23:0] bt = dd ? 24'sd28 : 24'sd56;              // un octet
    wire signed [23:0] lead = goal == ADDRESS ? bt <<< 3 : goal == READ ? (bt <<< 6) - (bt <<< 2) : (bt <<< 3) + (bt <<< 1);

    // ---------- secteur en cours ----------
    reg  [10:0] pos;
    reg  [7:0]  nextb;
    reg         nb_ok, fetch;
    reg         wpend;
    reg  [12:0] waddr;
    reg  [7:0]  wdata;
    wire [7:0]  put = status[DRQ] ? 8'd0 : data;                 // octet non fourni à temps : 0
    // suite d'octets de description : nombre et densité de la piste, ou un secteur
    reg         seq, seq_head;
    reg  [2:0]  sj, slast;
    reg  [4:0]  sk;
    reg  [47:0] sd;

    // ---------- formatage ----------
    reg  [12:0] room;                                            // octets à passer avant l'index
    reg  [5:0]  fcount;
    reg  [12:0] fplace;
    reg  [47:0] past;                                            // six octets précédents, le dernier en bas
    reg  [2:0]  avail;
    reg  [1:0]  fst;                                             // 0 : identification, 1 : marque de données, 2 : données, 3 : contrôle
    reg  [31:0] fid;
    reg  [5:0]  gap;
    reg  [10:0] fleft;
    reg         fdel, closing;
    // case visée par les écritures, figée jusqu'à la dernière : le programme peut choisir une autre face dès la fin de la commande
    reg         kdrive, kdd;
    reg  [8:0]  k3;
    always @(posedge clk) if (!seq && !wpend && !closing) begin kdrive <= drive[0]; kdd <= dd; k3 <= live3; end
    wire        id_seen = put == 8'hF7 && past[39:32] == 8'hFE && (!dd || past[47:40] == 8'hF5) && avail >= 3'd5;
    wire        mark = (put == 8'hFB || put == 8'hF8) && (!dd || past[7:0] == 8'hF5);
    wire [10:0] fsize = 11'd128 << fid[25:24];

    // ---------- accès du programme ----------
    wire        cmd_wr = cycle && cs && we && rs == 2'd0;
    wire        force_ = cmd_wr && din[7:4] == 4'hD;
    wire        go     = cmd_wr && din[7:4] != 4'hD && !status[BUSY];
    wire        turns  = motor || go;
    wire        wrap   = rot == REV - 18'd1;
    wire        rest   = !go && (state == IDLE || force_);
    wire [3:0]  idle_n = force_ && status[BUSY] ? 4'd0 : idle;
    always @* begin
        case (rs)
            2'd0: begin
                dout = {motor, status};
                if (type1) begin
                    dout[WP]   = disk && prot;
                    dout[LOST] = selected && h == 7'd0;
                    dout[DRQ]  = disk && motor && rot < 18'd3500; // index
                end
            end
            2'd1: dout = track;
            2'd2: dout = sector;
            default: dout = data;
        endcase
    end

    wire signed [8:0] delta = {1'b0, data} - {1'b0, track};
    wire [7:0]  dist8  = data >= track ? data - track : track - data;
    wire signed [9:0] target = $signed({3'b000, h}) + {delta[8], delta};
    wire        dir_in = cmd[7:5] == 3'b011 ? 1'b0 : cmd[7:5] == 3'b010 ? 1'b1 : inward;

    task finish(input [6:0] flags); begin
        status <= (status & 7'b1111100) | flags;
        state <= IDLE; idle <= 4'd0;
    end endtask
    task search(input [3:0] s, input a); begin
        op <= PREP; goal <= s; any <= a; verify <= 1'b0; rot0 <= rot;
    end endtask
    wire [8:0]  slot3 = {tag[7:0], 1'b0} + {1'b0, tag[7:0]};     // rang de la case, fois 3
    task access(input w, input d, input [8:0] s, input [12:0] o, input [7:0] v, input [1:0] k); begin
        mreq <= 1'b1; mwe <= w; maddr <= {d, s + {7'd0, o[12:11]}, o[10:0]}; mdin <= v; mkind <= k;
    end endtask

    always @(posedge clk) begin
        written <= 2'd0; iwe <= 1'b0; pwe <= 1'b0;
        if (closing && !seq && !wpend && !mreq) begin            // fin du formatage : la piste existe
            closing <= 1'b0; seq <= 1'b1; seq_head <= 1'b1; sj <= 3'd0; slast <= 3'd1; sd <= {32'd0, 7'h40, kdd, 2'd0, fcount};
            ivalid <= 1'b0; li <= 6'd63; written[kdrive] <= 1'b1;
        end
        // mémoire : descriptions, octet écrit, table, octet lu d'avance
        if (mreq) begin
            if (mack) begin
                mreq <= 1'b0;
                case (mkind)
                    MHEAD: begin count <= mq[5:0] > 6'd32 ? 6'd32 : mq[5:0]; tdd <= mq[8]; li <= 6'd0; lhalf <= 1'b0; ivalid <= mq[5:0] == 6'd0; end
                    MSECT: begin
                        lhalf <= !lhalf;
                        iwa <= li[4:0]; iwd <= mq; iwe <= !lhalf; pwe <= lhalf;
                        if (lhalf) begin li <= li + 6'd1; ivalid <= li + 6'd1 == count; end
                    end
                    MBYTE: begin nextb <= mq[8 * maddr[1:0] +: 8]; nb_ok <= 1'b1; end
                    default: ;
                endcase
            end
        end else if (wpend) begin access(1'b1, kdrive, k3, waddr, wdata, MWRITE); wpend <= 1'b0; end
        else if (seq) begin
            access(1'b1, kdrive, k3, seq_head ? {10'd0, sj} : {5'd0, sk, 3'd0} + 13'd8 + {10'd0, sj}, sd[7:0], MWRITE);
            sd <= {8'd0, sd[47:8]}; sj <= sj + 3'd1; seq <= sj != slast;
        end else if (tag != want || !ivalid) begin
            if (tag != want || li == 6'd63) begin
                tag <= want; ivalid <= !disk; li <= 6'd0; count <= 6'd0;
                if (disk) access(1'b0, drive[0], live3, 13'd0, 8'd0, MHEAD);
            end else access(1'b0, tag[8], slot3, {4'd0, li, lhalf, 2'd0} + 13'd8, 8'd0, MSECT);
        end else if (fetch) begin fetch <= 1'b0; access(1'b0, drive[0], live3, place + {2'd0, pos}, 8'd0, MBYTE); end

        if (cycle) begin
            if (turns) begin
                rot <= wrap ? 18'd0 : rot + 18'd1;
                if (state != IDLE || go) left <= left - 24'sd1;
            end
            if (force_ && status[BUSY]) begin status[BUSY] <= 1'b0; status[DRQ] <= 1'b0; state <= IDLE; idle <= 4'd0; op <= RUN; fetch <= 1'b0; end
            else if (force_) begin type1 <= 1'b1; status <= 7'd0; end
            if (go) begin
                cmd <= din; type1 <= !din[7]; status <= 7'd1; state <= SPIN; op <= RUN; motor <= 1'b1; idle <= 4'd0;
                left <= !din[3] && !motor ? 24'sd1049999 : 24'sd31;   // bit 3 à 0 : six tours si le moteur était arrêté
            end
            if (turns && wrap && rest && disk) begin
                idle <= idle_n + 4'd1;
                if (idle_n >= 4'd9) motor <= 1'b0;
            end
            if (cs && we) case (rs)
                2'd1: if (!status[BUSY]) track <= din;
                2'd2: if (!status[BUSY]) sector <= din;
                2'd3: begin data <= din; status[DRQ] <= 1'b0; end
                default: ;
            endcase
            if (cs && !we && rs == 2'd3) status[DRQ] <= 1'b0;
        end else case (op)
            PREP: if (ready) begin op <= SCAN; si <= 5'd0; found <= 1'b0; angle <= 18'd1750; step <= share(count); end
            SCAN: begin
                if (match && (!found || away < nearest)) begin found <= 1'b1; nearest <= away; best <= si; end
                si <= si + 5'd1; angle <= angle + step;
                if (!lisible || {1'b0, si} + 6'd1 == count) op <= RUN;
                if (!lisible || {1'b0, si} + 6'd1 == count) begin
                    if (verify) begin
                        if (!found && !match) status[RNF] <= 1'b1;
                        status[BUSY] <= 1'b0; status[DRQ] <= 1'b0; state <= IDLE; idle <= 4'd0;
                    end else begin
                        pos <= 11'd0;
                        if (found || match) begin
                            state <= goal;
                            at <= match && (!found || away < nearest) ? si : best;
                            left <= left + lead + $signed({6'd0, match && (!found || away < nearest) ? away : nearest});
                            nb_ok <= 1'b0; fetch <= goal == READ;
                        end else begin state <= SEARCH; left <= left + 24'sd875000; end      // cinq tours
                    end
                end
            end
            STEPS: if (steps == 8'd0) begin op <= RUN; if (cmd[2] && !(cmd[7:4] == 4'd0 && !selected)) left <= left + SETTLE; end
                   else begin steps <= steps - 8'd1; left <= left + rate; end
            default: if (state != IDLE && left <= 24'sd0) case (state)
                SPIN: begin
                    if (type1) begin
                        status[SPUN] <= 1'b1; state <= STEPPED; op <= STEPS;
                        if (cmd[7:4] == 4'd0) begin
                            steps <= selected ? {1'b0, h} : 8'd255;
                            if (selected) begin head[drive] <= 7'd0; track <= 8'd0; end else status[RNF] <= 1'b1;
                        end else if (cmd[7:4] == 4'd1) begin
                            steps <= dist8; inward <= !delta[8]; track <= data;
                            if (selected) head[drive] <= target < 10'sd0 ? 7'd0 : target > 10'sd83 ? 7'd83 : target[6:0];
                        end else begin
                            steps <= 8'd1; inward <= dir_in;
                            if (selected) head[drive] <= dir_in ? (h == 7'd83 ? h : h + 7'd1) : (h == 7'd0 ? h : h - 7'd1);
                            if (cmd[4]) track <= dir_in ? track + 8'd1 : track - 8'd1;
                        end
                    end else begin
                        if (cmd[2]) left <= left + SETTLE;
                        if ((cmd[7:5] == 3'b101 || cmd[7:4] == 4'hF) && (!disk || prot)) finish(7'd64);
                        else if (cmd[7:5] == 3'b100) search(READ, 1'b0);
                        else if (cmd[7:5] == 3'b101) search(WFIRST, 1'b0);
                        else if (cmd[7:4] == 4'hC) search(ADDRESS, 1'b1);
                        else if (cmd[7:4] == 4'hF) begin
                            status[DRQ] <= 1'b1; state <= TFIRST;
                            left <= left + (cmd[2] ? SETTLE : 24'sd0) + REVS - $signed({6'd0, rot});
                        end else begin state <= SEARCH; left <= left + (cmd[2] ? SETTLE : 24'sd0) + REVS; end    // lecture de piste absente
                    end
                end
                STEPPED: if (cmd[2]) begin op <= PREP; verify <= 1'b1; end else finish(7'd0);
                SEARCH: if (disk) finish(7'd16); else left <= left + REVS;       // sans disquette, pas d'index : la commande ne finit pas
                READ: if (ready) begin
                    if (!there) finish(7'd16);
                    else if (pos != size) begin
                        if (nb_ok) begin
                            if (status[DRQ]) status[LOST] <= 1'b1;
                            data <= nextb; status[DRQ] <= 1'b1; pos <= pos + 11'd1; nb_ok <= 1'b0; fetch <= pos + 11'd1 != size;
                            left <= left + (pos + 11'd1 == size ? bt + (bt <<< 1) : bt);
                        end
                    end else if (id[29] || !cmd[4])
                        finish({1'b0, id[28], 1'b0, id[29], status[DRQ], 2'd0});
                    else begin
                        if (status[DRQ]) status[LOST] <= 1'b1;
                        if (id[28]) status[SPUN] <= 1'b1;
                        sector <= sector + 8'd1; status[DRQ] <= 1'b0; search(READ, 1'b0);
                    end
                end
                ADDRESS: if (ready) begin
                    if (!there) finish(7'd16);
                    else if (pos == 11'd6) begin sector <= id[7:0]; finish({4'd0, status[DRQ], 2'd0}); end
                    else begin
                        if (status[DRQ]) status[LOST] <= 1'b1;
                        data <= pos[2] ? 8'd0 : pos[1:0] == 2'd3 ? {6'd0, n} : id[8 * pos[1:0] +: 8];
                        status[DRQ] <= 1'b1; pos <= pos + 11'd1; left <= left + bt;
                    end
                end
                WFIRST: if (ready) begin
                    if (!there) finish(7'd16);
                    else if (pos == 11'd0) begin pos <= 11'd1; status[DRQ] <= 1'b1; left <= left + (bt <<< 3) + bt; end
                    else if (status[DRQ]) finish(7'd4);
                    else begin pos <= 11'd0; state <= WRITE; left <= left + (dd ? 24'sd784 : 24'sd560); end
                end
                WRITE: if (ready) begin
                    if (!there) finish(7'd16);
                    else if (pos != size) begin
                        if (status[DRQ]) begin status[LOST] <= 1'b1; data <= 8'd0; end
                        wpend <= 1'b1; waddr <= place + {2'd0, pos}; wdata <= put;
                        pos <= pos + 11'd1;
                        if (pos + 11'd1 != size) status[DRQ] <= 1'b1;
                        left <= left + (pos + 11'd1 == size ? bt <<< 2 : bt);
                    end else begin
                        iwe <= 1'b1; iwa <= at; iwd <= {3'd0, cmd[0], 2'd0, n, id[23:0]};
                        seq <= 1'b1; seq_head <= 1'b0; sk <= at; sj <= 3'd3; slast <= 3'd3; sd <= {43'd0, cmd[0], 2'd0, n};
                        written[drive[0]] <= 1'b1;
                        if (cmd[4]) begin sector <= sector + 8'd1; search(WFIRST, 1'b0); end else finish(7'd0);
                    end
                end
                TFIRST: if (!disk) left <= left + REVS;
                    else if (status[DRQ]) finish(7'd4);
                    else begin
                        state <= TRACK; room <= dd ? 13'd6250 : 13'd3125;
                        seq <= 1'b1; seq_head <= 1'b1; sj <= 3'd0; slast <= 3'd1; sd <= {39'd0, dd, 8'd0};        // piste vide d'abord
                        fcount <= 6'd0; fplace <= 13'd264; past <= 48'd0; avail <= 3'd0; fst <= 2'd0;
                    end
                TRACK: if (!disk) finish(7'd4);
                    else if (!fst[1] || (!seq && !wpend)) begin
                        if (status[DRQ]) begin status[LOST] <= 1'b1; data <= 8'd0; end
                        past <= {past[39:0], put};
                        if (avail != 3'd7) avail <= avail + 3'd1;
                        case (fst)
                            2'd0: if (id_seen && fcount != 6'd32) begin fst <= 2'd1; fid <= {6'd0, past[1:0], past[15:8], past[23:16], past[31:24]}; gap <= dd ? 6'd43 : 6'd30; end
                            2'd1: if (mark && fplace + {2'd0, fsize} <= 13'd6144) begin fst <= 2'd2; fdel <= put == 8'hF8; fleft <= fsize; end
                                  else if (gap == 6'd0) fst <= 2'd0;
                                  else gap <= gap - 6'd1;
                            2'd2: begin
                                wpend <= 1'b1; waddr <= fplace + {2'd0, fsize - fleft}; wdata <= put;
                                fleft <= fleft - 11'd1;
                                if (fleft == 11'd1) fst <= 2'd3;
                            end
                            default: begin
                                fst <= 2'd0; avail <= 3'd1;
                                seq <= 1'b1; seq_head <= 1'b0; sk <= fcount[4:0]; sj <= 3'd0; slast <= 3'd5;
                                sd <= {3'd0, fplace, 2'd0, put != 8'hF7, fdel, fid[27:0]};
                                fplace <= fplace + {2'd0, fsize}; fcount <= fcount + 6'd1;
                            end
                        endcase
                        if (room <= (put == 8'hF7 ? 13'd2 : 13'd1)) begin finish({4'd0, status[DRQ] || status[LOST], 2'd0}); closing <= 1'b1; end else begin status[DRQ] <= 1'b1; room <= room - (put == 8'hF7 ? 13'd2 : 13'd1); end
                        left <= left + (put == 8'hF7 ? bt <<< 1 : bt);
                    end
                default: state <= IDLE;
            endcase
        endcase
        if (rst) begin
            status <= 7'd0; cmd <= 8'd0; data <= 8'd0; track <= 8'd0; sector <= 8'd1; inward <= 1'b1; type1 <= 1'b1; motor <= 1'b0;
            state <= IDLE; op <= RUN; left <= 24'sd0; rot <= 18'd0; idle <= 4'd0; fetch <= 1'b0;
        end
        if (por) begin
            seq <= 1'b0; wpend <= 1'b0; closing <= 1'b0; iwe <= 1'b0; pwe <= 1'b0; written <= 2'd0;
            head[0] <= 7'd0; head[1] <= 7'd0; head[2] <= 7'd0; head[3] <= 7'd0;
            mreq <= 1'b0; ivalid <= 1'b0; tag <= 10'd0; count <= 6'd0; li <= 6'd63; tdd <= 1'b0; mkind <= MHEAD; lhalf <= 1'b0; nb_ok <= 1'b0; at <= 5'd0;
        end
    end
endmodule
`default_nettype wire
