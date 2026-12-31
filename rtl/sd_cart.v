// SPDX-License-Identifier: EUPL-1.2
// Fichiers de la carte SD, à la racine, FAT16 ou FAT32, avec ou sans table de partitions : cartouches .ROM et .BIN de 1 octet à 64 Kio,
// ou disquettes .IMD, décodées par imd.v. Noms longs, coupés à 32 caractères ; le nom court s'il n'y en a pas ou si ses morceaux ne vont pas ensemble.
`default_nettype none
module sd_cart #(parameter SECOND = 27_000_000) (
    input  wire        clk, rst,
    input  wire        scan,            // un clk : relit la carte
    input  wire        disks,           // avec scan : liste les disquettes au lieu des cartouches
    input  wire        drive,           // avec load : lecteur
    input  wire        load,            // un clk, liste prête
    input  wire [5:0]  index,
    output reg         busy,
    output reg  [1:0]  error,           // 1 : pas de carte ou lecture impossible ; 2 : format inconnu ; 3 : fichier abîmé
    output reg  [5:0]  count,           // 63 au plus
    // noms prêts à afficher, en Latin-1, 32 places par fichier, finis par 0 s'ils sont plus courts ; un clk de retard
    input  wire [10:0] name_addr,
    output reg  [7:0]  name_q,
    // chargement
    output reg         halt,            // machine arrêtée
    output reg         loaded,          // un clk, avec loaded_ok et last
    output reg         loaded_ok,
    output reg  [15:0] last,
    output reg         we,
    output reg  [15:0] waddr,
    output reg  [7:0]  wdata,
    // disquette : la machine continue ; mémoire de wd1770.v, demande tenue jusqu'à mack
    output wire        disk_drive,      // lecteur en cours
    output reg         disk_start,      // un clk : le lecteur se vide
    output reg         disk_done,       // un clk, avec loaded_ok
    output wire        mreq,
    output wire [20:0] maddr,
    output wire [7:0]  mdin,
    input  wire        mack,
    output wire        cs_n, sck, mosi,
    input  wire        miso
);
    reg         init, read, to_disk;                             // to_disk : fichier en cours vers imd.v
    wire        ihold, ibusy, idone, iok;
    reg  [31:0] sector;
    wire        ready, sbusy, fail, valid;
    wire [7:0]  d;
    sd_reader #(.SECOND(SECOND)) sd (.clk(clk), .rst(rst), .init(init), .read(read), .sector(sector), .hold(to_disk && ibusy && ihold), .ready(ready), .busy(sbusy), .fail(fail),
                                     .data(d), .valid(valid), .cs_n(cs_n), .sck(sck), .mosi(mosi), .miso(miso));

    localparam IDLE = 4'd0, INIT = 4'd1, BOOT = 4'd2, SETUP1 = 4'd3, SETUP2 = 4'd4, SETUP3 = 4'd5, DIR = 4'd6, FILE = 4'd7, CHAIN = 4'd8,
               GOTO = 4'd9, OPEN = 4'd10, STEP = 4'd11, OPEN2 = 4'd12, FLUSH = 4'd13;
    reg [3:0]  st;
    reg        run;                                              // lecture demandée, pas encore finie
    reg [1:0]  gap;
    reg [8:0]  pos;
    wire       finished = run && gap == 2'd3 && !sbusy;

    // ---- secteur d'amorçage ----
    reg [7:0]  b0, b11, b12, spc, nfat;
    reg [15:0] reserved, rootent, fatsz16;
    reg [31:0] fatsz32, rootclus, lba;
    reg        sig, second;
    wire       bpb = sig && (b0 == 8'hEB || b0 == 8'hE9) && {b12, b11} == 16'd512 && spc != 8'd0 && (nfat == 8'd1 || nfat == 8'd2);
    wire       fat32 = rootent == 16'd0;
    reg [2:0]  shift;
    integer    k;
    always @* begin shift = 3'd0; for (k = 0; k < 8; k = k + 1) if (spc[k]) shift = k[2:0]; end
    reg [31:0] part, fat, root, area;
    wire [31:0] fatsz = fatsz16 != 16'd0 ? {16'd0, fatsz16} : fatsz32;

    // ---- chaîne de clusters ----
    reg [27:0] clus, nx;
    reg [7:0]  left;                                             // secteurs restants après celui-ci dans le cluster
    reg        fixed;                                            // racine d'une FAT16 : zone d'un seul tenant
    reg [10:0] fleft;
    reg        file;                                             // fichier ou répertoire
    reg [12:0] guard;
    reg        kind;                                             // liste de disquettes
    wire [8:0] off = fat32 ? {clus[6:0], 2'b00} : {clus[7:0], 1'b0};
    wire       eoc = nx < 28'd2 || nx >= (fat32 ? 28'hFFFFFF7 : 28'h000FFF7);

    // ---- répertoire ----
    reg [7:0]  names [0:2047];
    reg [27:0] cmem  [0:63];
    reg [20:0] lmem  [0:63];
    reg [27:0] cq;
    reg [20:0] lq, flast, fpos;                                  // dernier octet du fichier, octet attendu
    wire [4:0] e = pos[4:0];
    reg        good, rom, bin_, img, over;
    reg [27:0] ec;
    reg [23:0] es;
    wire [31:0] size  = {d, es};
    wire [31:0] sizem = size - 32'd1;
    always @(posedge clk) begin
        name_q <= names[name_addr];
        if (nwe) names[nwa] <= nwd;
        if (st == DIR && valid) entry[e] <= d;
        cq <= cmem[index];
        lq <= lmem[index];
        if (st == DIR && valid && e == 5'd31) begin cmem[count] <= ec; lmem[count] <= sizem[20:0]; end
    end

    // ---- noms : une entrée est gardée en entier, puis traitée avant que l'octet suivant n'arrive ----
    // Un nom long précède le nom court, dernier morceau d'abord : 13 lettres UTF-16 par entrée, un numéro et la somme du nom court.
    reg [7:0]  entry [0:31];
    reg        work, listed;                                     // entrée à traiter ; elle va dans la liste
    reg [4:0]  step;
    reg [4:0]  nextp;                                           // morceau attendu
    reg        chain;                                            // morceaux reçus dans l'ordre jusqu'ici
    reg [7:0]  sum, lsum, first, attr;
    reg        dot;                                              // point écrit, on est dans l'extension
    wire       piece = attr[5:0] == 6'h0F;
    wire       follows = first[6] || chain && first[4:0] == nextp && entry[13] == lsum;
    wire       longname = chain && nextp == 5'd0 && lsum == sum;
    wire [4:0] ua = step < 5'd5 ? {step[3:0], 1'b0} + 5'd1 : step < 5'd11 ? {step[3:0], 1'b0} + 5'd4 : {step[3:0], 1'b0} + 5'd6;
    wire [15:0] u = {entry[ua + 5'd1], entry[ua]};
    wire       shown = u[15:8] == 8'd0 && (u[7:0] >= 8'h20 && u[7:0] < 8'h7F || u[7:0] >= 8'hA0);
    wire [5:0] place = (first[1:0] == 2'd1 ? 6'd0 : first[1:0] == 2'd2 ? 6'd13 : 6'd26) + {1'b0, step};
    wire       near = first[4:2] == 3'd0 && first[1:0] != 2'd0 && !place[5];     // les 32 premières lettres
    // nom court : step parcourt les 11 lettres, out la place d'arrivée
    reg [3:0]  out;
    wire [7:0] sc = entry[step];
    wire       lower = (step < 5'd8 ? entry[12][3] : entry[12][4]) && sc >= "A" && sc <= "Z";    // minuscules notées à part par Windows
    reg        nwe;
    reg [10:0] nwa;
    reg [7:0]  nwd;
    always @(posedge clk) begin
        nwe <= 1'b0;
        if (st == DIR && valid && !over) begin
            if (e == 5'd0) begin first <= d; sum <= d; end
            else if (e < 5'd11) sum <= {sum[0], sum[7:1]} + d;
            if (e == 5'd11) attr <= d;
            if (e == 5'd31) begin work <= 1'b1; step <= 5'd0; out <= 4'd0; dot <= 1'b0; end
        end
        if (work) begin
            step <= step + 5'd1;
            if (piece && first != 8'hE5) begin
                if (step == 5'd0) begin
                    chain <= follows && first[4:0] != 5'd0;
                    nextp <= first[4:0] - 5'd1;
                    lsum <= entry[13];
                end
                nwa <= {count, place[4:0]};
                nwe <= near;
                nwd <= u == 16'd0 ? 8'd0 : shown ? u[7:0] : "?";
                if (step == 5'd13) begin work <= 1'b0; nwd <= 8'd0; nwe <= near && first[6]; end      // nom qui finit avec son morceau
                else if (u == 16'hFFFF) nwe <= 1'b0;
            end else begin
                if (!listed || longname) begin work <= 1'b0; chain <= 1'b0; end
                else begin
                    nwe <= 1'b1; nwa <= {count, 1'b0, out};
                    nwd <= sc < 8'h20 || sc >= 8'h7F ? "?" : lower ? sc | 8'h20 : sc;
                    out <= out + 4'd1;
                    if (step == 5'd11) begin nwd <= 8'd0; work <= 1'b0; chain <= 1'b0; end
                    else if (step == 5'd8 && !dot) begin nwd <= "."; dot <= 1'b1; step <= 5'd8; end
                    else if (sc == " ") begin nwe <= 1'b0; out <= out; end
                end
            end
        end
        if (rst || st == SETUP3) begin work <= 1'b0; chain <= 1'b0; end
    end

    // ---- disquette ----
    assign     disk_drive = idrive;
    reg        idrive, judged;                                   // judged : le décodeur a rendu son avis, iok
    always @(posedge clk) if (rst || disk_start) judged <= 1'b0; else if (idone) judged <= 1'b1;
    wire       ivalid = valid && st == FILE && to_disk && !over && ibusy;
    imd decoder (.clk(clk), .rst(rst), .start(disk_start), .drive(idrive), .d(d), .valid(ivalid), .last(ivalid && fpos == flast), .hold(ihold), .busy(ibusy),
                 .done(idone), .ok(iok), .mreq(mreq), .maddr(maddr), .mdin(mdin), .mack(mack));

    task fetch(input [31:0] s); begin sector <= s; read <= 1'b1; run <= 1'b1; gap <= 2'd0; pos <= 9'd0; end endtask
    task stop(input [1:0] why);
        begin
            st <= IDLE; busy <= 1'b0; error <= why; run <= 1'b0;
            if (halt) begin halt <= 1'b0; loaded <= 1'b1; loaded_ok <= 1'b0; end
            if (to_disk) begin to_disk <= 1'b0; disk_done <= 1'b1; loaded_ok <= 1'b0; end
        end
    endtask

    always @(posedge clk) begin
        init <= 1'b0; read <= 1'b0; loaded <= 1'b0; we <= 1'b0; disk_start <= 1'b0; disk_done <= 1'b0;
        if (run && gap != 2'd3) gap <= gap + 2'd1;
        if (valid) pos <= pos + 9'd1;
        if (finished) run <= 1'b0;
        case (st)
            IDLE: if (scan) begin
                      busy <= 1'b1; error <= 2'd0; count <= 6'd0; init <= 1'b1; gap <= 2'd0; run <= 1'b1; st <= INIT; kind <= disks;
                  end else if (load && index < count) begin busy <= 1'b1; halt <= !kind; error <= 2'd0; idrive <= drive; st <= OPEN; end
            INIT: if (finished) begin part <= 32'd0; second <= 1'b0; sig <= 1'b0; fetch(32'd0); st <= BOOT; end
            BOOT: begin
                if (valid) case (pos)
                    9'd0: b0 <= d;
                    9'd11: b11 <= d;
                    9'd12: b12 <= d;
                    9'd13: spc <= d;
                    9'd14: reserved[7:0] <= d;
                    9'd15: reserved[15:8] <= d;
                    9'd16: nfat <= d;
                    9'd17: rootent[7:0] <= d;
                    9'd18: rootent[15:8] <= d;
                    9'd22: fatsz16[7:0] <= d;
                    9'd23: fatsz16[15:8] <= d;
                    9'd36, 9'd37, 9'd38, 9'd39: fatsz32 <= {d, fatsz32[31:8]};
                    9'd44, 9'd45, 9'd46, 9'd47: rootclus <= {d, rootclus[31:8]};
                    9'd454, 9'd455, 9'd456, 9'd457: lba <= {d, lba[31:8]};
                    9'd510: sig <= d == 8'h55;
                    9'd511: sig <= sig && d == 8'hAA;
                    default: ;
                endcase
                if (finished) begin
                    if (bpb) st <= SETUP1;
                    else if (second || !sig || lba == 32'd0) stop(2'd2);
                    else begin second <= 1'b1; part <= lba; fetch(lba); end
                end
            end
            SETUP1: begin fat <= part + {16'd0, reserved}; st <= SETUP2; end
            SETUP2: begin root <= fat + (nfat[1] ? {fatsz[30:0], 1'b0} : fatsz); st <= SETUP3; end
            SETUP3: begin
                area <= root + {20'd0, rootent[15:4]};
                over <= 1'b0; file <= 1'b0; guard <= 13'd0;
                fixed <= !fat32;
                fleft <= rootent[14:4] - 11'd1;
                clus <= rootclus[27:0];
                if (fat32) st <= GOTO; else begin fetch(root); st <= DIR; end
            end
            GOTO: begin                                          // premier secteur du cluster
                left <= spc - 8'd1;
                fetch(area + ({4'd0, clus - 28'd2} << shift));
                st <= file ? FILE : DIR;
            end

            DIR: begin
                if (valid && !over) case (e)
                    5'd0: begin good <= d != 8'hE5; over <= d == 8'h00; rom <= 1'b1; bin_ <= 1'b1; img <= 1'b1; listed <= 1'b0; end
                    5'd8:  begin rom <= d == "R"; bin_ <= d == "B"; img <= d == "I"; end
                    5'd9:  begin rom <= rom && d == "O"; bin_ <= bin_ && d == "I"; img <= img && d == "M"; end
                    5'd10: begin rom <= rom && d == "M"; bin_ <= bin_ && d == "N"; img <= img && d == "D"; end
                    5'd11: good <= good && (kind ? img : rom || bin_) && (d & 8'h1A) == 8'd0;     // ni répertoire, ni nom long, ni caché
                    5'd20: ec[23:16] <= fat32 ? d : 8'd0;
                    5'd21: ec[27:24] <= fat32 ? d[3:0] : 4'd0;
                    5'd26: ec[7:0] <= d;
                    5'd27: ec[15:8] <= d;
                    5'd28, 5'd29, 5'd30: es <= {d, es[23:8]};
                    5'd31: listed <= good && size != 32'd0 && (kind ? size[31:21] == 11'd0 : size <= 32'd65536) && ec >= 28'd2 && count != 6'd63;
                    default: ;
                endcase
                if (work && listed && !piece && (longname || step == 5'd11)) begin count <= count + 6'd1; listed <= 1'b0; end      // nom rangé
                if (finished) st <= STEP;
            end
            FILE: begin
                if (valid && !over) begin
                    we <= !to_disk; wdata <= d; waddr <= fpos[15:0]; fpos <= fpos + 21'd1;
                    if (fpos == flast) over <= 1'b1;
                end
                if (to_disk && judged) over <= 1'b1;             // refusé : le secteur en cours finit, le reste n'est pas lu
                if (finished) st <= STEP;
            end
            FLUSH: if (judged) st <= STEP;                       // le décodeur finit d'écrire
            STEP: begin
                guard <= guard + 13'd1;
                if (to_disk && judged && !iok) stop(2'd3);
                else if (over && to_disk && !judged) st <= FLUSH;
                else if (over) begin
                    st <= IDLE; busy <= 1'b0;
                    if (to_disk) begin to_disk <= 1'b0; disk_done <= 1'b1; loaded_ok <= 1'b1; end
                    else if (file) begin halt <= 1'b0; loaded <= 1'b1; loaded_ok <= 1'b1; end
                end else if (guard == 13'h1FFF) stop(file ? 2'd3 : 2'd0);       // chaîne sans fin
                else if (fixed && !file) begin
                    fleft <= fleft - 11'd1;
                    if (fleft == 11'd0) begin st <= IDLE; busy <= 1'b0; end else begin fetch(sector + 32'd1); st <= DIR; end
                end else if (left != 8'd0) begin left <= left - 8'd1; fetch(sector + 32'd1); st <= file ? FILE : DIR; end
                else begin fetch(fat + (fat32 ? {11'd0, clus[27:7]} : {12'd0, clus[27:8]})); st <= CHAIN; end
            end
            CHAIN: begin
                if (valid && pos[8:1] == off[8:1] && !fat32) nx <= pos[0] ? {12'd0, d, nx[7:0]} : {20'd0, d};
                if (valid && pos[8:2] == off[8:2] && fat32) case (pos[1:0])
                    2'd0: nx[7:0] <= d;
                    2'd1: nx[15:8] <= d;
                    2'd2: nx[23:16] <= d;
                    default: nx[27:24] <= d[3:0];
                endcase
                if (finished) begin
                    if (!eoc) begin clus <= nx; st <= GOTO; end
                    else if (file) stop(2'd3);
                    else begin st <= IDLE; busy <= 1'b0; end
                end
            end

            OPEN: st <= OPEN2;                                   // lecture de cmem et lmem
            OPEN2: begin clus <= cq; last <= lq[15:0]; flast <= lq; fpos <= 21'd0; file <= 1'b1; over <= 1'b0; guard <= 13'd0; to_disk <= kind; disk_start <= kind; st <= GOTO; end
            default: st <= IDLE;
        endcase
        if (fail && run && gap == 2'd3) stop(2'd1);
        if (rst) begin
            st <= IDLE; busy <= 1'b0; error <= 2'd0; count <= 6'd0; halt <= 1'b0; loaded_ok <= 1'b0; run <= 1'b0; gap <= 2'd0; pos <= 9'd0;
            last <= 16'd0; waddr <= 16'd0; file <= 1'b0; over <= 1'b0; sector <= 32'd0; kind <= 1'b0; to_disk <= 1'b0; idrive <= 1'b0; listed <= 1'b0;
        end
    end
endmodule
`default_nettype wire
