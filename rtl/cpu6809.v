// SPDX-License-Identifier: EUPL-1.2
// Processeur 6809 : un état par cycle de bus, durées de la fiche technique Motorola.
// Les codes non documentés ne sont pas reproduits.
`default_nettype none
module cpu6809 (
    input  wire        clk, rst,
    input  wire        cen,             // fin d'un cycle E ; din est lu à ce moment
    input  wire        irq, firq, nmi,  // actifs à 1 ; nmi sur front
    input  wire [7:0]  din,
    output reg  [15:0] addr,            // stables pendant tout le cycle
    output reg         we,
    output reg  [7:0]  dout,
    output reg         vma,             // 0 : cycle interne, sans accès
    output wire        first            // premier cycle d'une instruction ou d'une interruption
);
    localparam FETCH = 5'd0, POST = 5'd1, OFF8 = 5'd2, HI = 5'd3, LO = 5'd4, DEAD = 5'd5, INDH = 5'd6, INDL = 5'd7,
               RD8 = 5'd8, RDH = 5'd9, RDL = 5'd10, RMW = 5'd11, WR8 = 5'd12, WRH = 5'd13, WRL = 5'd14,
               PUSH = 5'd15, PULL = 5'd16, HOLD = 5'd17, VECH = 5'd18, VECL = 5'd19, INH = 5'd20;
    // suite d'un temps mort
    localparam N_FETCH = 3'd0, N_EA = 3'd1, N_PUSH = 3'd2, N_PULL = 3'd3, N_VEC = 3'd4, N_IND = 3'd5;
    // suite d'un empilement ou d'un dépilement
    localparam A_FETCH = 3'd0, A_JSR = 3'd1, A_VEC = 3'd2, A_WAIT = 3'd3, A_RET = 3'd4, A_RTI = 3'd5;
    localparam E = 7, F = 6, H = 5, I = 4;                       // CC : E F H I N Z V C

    reg [15:0] x /*verilator public_flat_rw*/, y /*verilator public_flat_rw*/, u /*verilator public_flat_rw*/;
    reg [15:0] s /*verilator public_flat_rw*/, pc /*verilator public_flat_rw*/;
    reg [7:0]  a /*verilator public_flat_rw*/, b /*verilator public_flat_rw*/, dp /*verilator public_flat_rw*/, cc /*verilator public_flat_rw*/;
    reg        irq_q /*verilator public_flat_rw*/, firq_q /*verilator public_flat_rw*/, nmi_l /*verilator public_flat_rw*/;
    reg        armed /*verilator public_flat_rw*/;
    reg [4:0]  state /*verilator public_flat_rw*/;
    reg [1:0]  page  /*verilator public_flat_rw*/;               // 1 : $10, 2 : $11
    reg        nmi_d, imf, useu, half, cwai;
    reg [7:0]  op, pb, tmp, pm;
    reg [3:0]  n;
    reg [2:0]  nxt, after, vec;
    reg [15:0] ea;

    assign first = state == FETCH && page == 2'd0;
    wire [15:0] pc1 = pc + 16'd1;
    wire [15:0] d   = {a, b};
    wire [15:0] w   = {tmp, din};
    wire [15:0] sx  = {{8{din[7]}}, din};
    wire [7:0]  acc = op[6] ? b : a;

    // ---- interruptions ----
    wire int_nmi  = nmi_l && armed;
    wire int_firq = firq_q && !cc[F];
    wire int_irq  = irq_q && !cc[I];
    wire int_any  = int_nmi || int_firq || int_irq;
    wire int_fast = int_firq && !int_nmi;
    wire [2:0] int_vec = int_nmi ? 3'd6 : int_firq ? 3'd3 : 3'd4;

    // ---- décodage ----
    // opérations sur 16 bits de la moitié haute ; BSR et JSR ($8D à $BD) à part
    function is16(input [7:0] o);
        is16 = o[7] && (o[3:0] == 4'h3 || o[3:0] == 4'hC || o[3:0] == 4'hE || o[3:0] == 4'hF || (o[3:0] == 4'hD && o[6]));
    endfunction
    function store(input [7:0] o);
        store = o[7] && (o[3:0] == 4'h7 || o[3:0] == 4'hF || (o[3:0] == 4'hD && o[6]));
    endfunction
    wire longbr = page == 2'd1 && op[7:4] == 4'h2;

    reg taken;
    always @* begin
        case (op[3:1])
            3'd0: taken = 1'b1;
            3'd1: taken = !(cc[0] || cc[2]);
            3'd2: taken = !cc[0];
            3'd3: taken = !cc[2];
            3'd4: taken = !cc[1];
            3'd5: taken = !cc[3];
            3'd6: taken = cc[3] == cc[1];
            default: taken = !cc[2] && cc[3] == cc[1];
        endcase
        taken = taken ^ op[0];
    end

    // ---- opérations sur 8 bits à deux opérandes ----
    reg  [7:0] r8;
    reg  [4:0] f8;                                               // H N Z V C
    reg        wb8;
    wire       sub8 = op[3:2] == 2'b00;                          // SUB, CMP, SBC
    wire       cin8 = (op[3:0] == 4'h2 || op[3:0] == 4'h9) && cc[0];
    wire [8:0] sum8 = sub8 ? {1'b0, acc} - {1'b0, din} - {8'd0, cin8} : {1'b0, acc} + {1'b0, din} + {8'd0, cin8};
    always @* begin
        wb8 = op[3:0] != 4'h1 && op[3:0] != 4'h5;
        f8  = {cc[H], 2'b00, 1'b0, cc[0]};
        case (op[3:0])
            4'h4, 4'h5: r8 = acc & din;
            4'h6:       r8 = din;
            4'h8:       r8 = acc ^ din;
            4'hA:       r8 = acc | din;
            default: begin
                r8 = sum8[7:0];
                f8[0] = sum8[8];
                f8[1] = (acc[7] ^ sum8[7]) && (acc[7] ^ din[7] ^ !sub8);
                if (!sub8) f8[4] = acc[4] ^ din[4] ^ sum8[4];
            end
        endcase
        f8[3] = r8[7];
        f8[2] = r8 == 8'd0;
    end

    // ---- opérations à un opérande : mémoire (tmp) ou accumulateur ----
    wire [7:0] m1 = state == INH ? (op[4] ? b : a) : tmp;
    reg  [7:0] r1;
    reg  [3:0] f1;                                               // N Z V C
    always @* begin
        f1 = {2'b00, cc[1:0]};
        r1 = m1;
        case (op[3:0])
            4'h0: begin r1 = 8'd0 - m1; f1[1] = m1 == 8'h80; f1[0] = m1 != 8'd0; end
            4'h3: begin r1 = ~m1; f1[1:0] = 2'b01; end
            4'h4: begin r1 = {1'b0, m1[7:1]}; f1[0] = m1[0]; end
            4'h6: begin r1 = {cc[0], m1[7:1]}; f1[0] = m1[0]; end
            4'h7: begin r1 = {m1[7], m1[7:1]}; f1[0] = m1[0]; end
            4'h8: begin r1 = {m1[6:0], 1'b0}; f1[1:0] = {m1[7] ^ m1[6], m1[7]}; end
            4'h9: begin r1 = {m1[6:0], cc[0]}; f1[1:0] = {m1[7] ^ m1[6], m1[7]}; end
            4'hA: begin r1 = m1 - 8'd1; f1[1] = m1 == 8'h80; end
            4'hC: begin r1 = m1 + 8'd1; f1[1] = m1 == 8'h7F; end
            4'hD: f1[1] = 1'b0;
            4'hF: begin r1 = 8'd0; f1[1:0] = 2'b00; end
            default: ;
        endcase
        f1[3] = r1[7];
        f1[2] = r1 == 8'd0;
    end

    // ---- opérations sur 16 bits ----
    wire        add16 = op[3:0] == 4'h3 && op[6];
    wire        ld16  = op[3:0] == 4'hE || (op[3:0] == 4'hC && op[6]);
    reg  [15:0] acc16;
    always @* case ({op[3:0] == 4'hC, page})
        3'b0_10: acc16 = u;
        3'b1_00: acc16 = x;
        3'b1_01: acc16 = y;
        3'b1_10: acc16 = s;
        default: acc16 = d;
    endcase
    wire [16:0] sum16 = add16 ? {1'b0, acc16} + {1'b0, w} : {1'b0, acc16} - {1'b0, w};
    wire [15:0] r16 = ld16 ? w : sum16[15:0];
    wire        v16 = !ld16 && (acc16[15] ^ sum16[15]) && (acc16[15] ^ w[15] ^ add16);
    wire [15:0] st16 = op[3:0] == 4'hD ? d : op[6] ? (page == 2'd1 ? s : u) : (page == 2'd1 ? y : x);

    // ---- DAA, MUL ----
    wire [7:0] fix = {1'b0, {2{cc[0] || a > 8'h99}}, 2'b00, {2{cc[H] || a[3:0] > 4'd9}}, 1'b0};
    wire [8:0] daa = {1'b0, a} + {1'b0, fix};
    wire [15:0] mul = a * b;

    // ---- adressage indexé ----
    wire [7:0] ib = state == POST ? din : pb;
    reg [15:0] ir;
    always @* case (ib[6:5]) 2'd0: ir = x; 2'd1: ir = y; 2'd2: ir = u; default: ir = s; endcase
    reg [15:0] iadd;                                             // valeur ajoutée au registre
    always @* begin
        iadd = 16'd0;
        if (!din[7]) iadd = {{11{din[4]}}, din[4:0]};
        else case (din[3:0])
            4'h2: iadd = 16'hFFFF;
            4'h3: iadd = 16'hFFFE;
            4'h5: iadd = {{8{b[7]}}, b};
            4'h6: iadd = {{8{a[7]}}, a};
            4'hB: iadd = d;
            default: ;
        endcase
    end
    wire [15:0] isum = ir + iadd;
    wire [15:0] iupd = din[1] ? isum : ir + (din[0] ? 16'd2 : 16'd1);

    // ---- EXG et TFR ----
    function [15:0] pick(input [3:0] c);
        case (c)
            4'd0: pick = d;
            4'd1: pick = x;
            4'd2: pick = y;
            4'd3: pick = u;
            4'd4: pick = s;
            4'd5: pick = pc1;
            4'd8: pick = {8'hFF, a};
            4'd9: pick = {8'hFF, b};
            4'd10: pick = {cc, cc};
            4'd11: pick = {dp, dp};
            default: pick = 16'hFFFF;
        endcase
    endfunction
    task put(input [3:0] c, input [15:0] v);
        case (c)
            4'd0: {a, b} <= v;
            4'd1: x <= v;
            4'd2: y <= v;
            4'd3: u <= v;
            4'd4: begin s <= v; armed <= 1'b1; end
            4'd5: pc <= v;
            4'd8: a <= v[7:0];
            4'd9: b <= v[7:0];
            4'd10: cc <= v[7:0];
            4'd11: dp <= v[7:0];
            default: ;
        endcase
    endtask

    // ---- pile : bit traité, du plus haut pour empiler, du plus bas pour dépiler ----
    wire [15:0] sp  = useu ? u : s;
    wire [15:0] spm = sp - 16'd1;
    wire [15:0] spp = sp + 16'd1;
    reg  [2:0]  hib, lob;
    integer k;
    always @* begin
        hib = 3'd0;
        lob = 3'd7;
        for (k = 0; k < 8; k = k + 1) if (pm[k]) hib = k[2:0];
        for (k = 7; k >= 0; k = k - 1) if (pm[k]) lob = k[2:0];
    end
    wire [2:0] cur  = state == PUSH ? hib : lob;
    wire [7:0] rest = pm & ~(8'd1 << cur);
    wire       last = !cur[2] || half;                           // dernier octet de ce registre
    reg [15:0] pv;
    always @* case (hib)
        3'd0: pv = {8'd0, cc};
        3'd1: pv = {8'd0, a};
        3'd2: pv = {8'd0, b};
        3'd3: pv = {8'd0, dp};
        3'd4: pv = x;
        3'd5: pv = y;
        3'd6: pv = useu ? s : u;
        default: pv = pc;
    endcase

    // ---- bus ----
    always @* begin
        addr = 16'hFFFF;
        we   = 1'b0;
        dout = 8'hFF;
        vma  = 1'b1;
        case (state)
            FETCH, POST, OFF8, HI, LO: addr = pc;
            RD8, RDH: addr = imf ? pc : ea;
            RDL:      addr = imf ? pc : ea + 16'd1;
            INDH:     addr = ea;
            INDL:     addr = ea + 16'd1;
            WR8:      begin addr = ea; we = 1'b1; dout = op[7] ? acc : tmp; end
            WRH:      begin addr = ea; we = 1'b1; dout = st16[15:8]; end
            WRL:      begin addr = ea + 16'd1; we = 1'b1; dout = st16[7:0]; end
            PUSH:     begin addr = spm; we = 1'b1; dout = half ? pv[15:8] : pv[7:0]; end
            PULL:     addr = sp;
            VECH:     addr = {12'hFFF, vec, 1'b0};
            VECL:     addr = {12'hFFF, vec, 1'b1};
            default:  vma = 1'b0;
        endcase
    end

    task done; begin state <= FETCH; page <= 2'd0; end endtask
    task dead(input [3:0] count, input [2:0] then_); begin state <= DEAD; n <= count; nxt <= then_; end endtask
    task stack(input [7:0] mask, input u_, input [2:0] then_); begin pm <= mask; useu <= u_; after <= then_; half <= 1'b0; end endtask

    // l'adresse effective est prête
    task effective;
        if (op[7:4] == 4'h3) begin                               // LEA
            case (op[1:0])
                2'd0: begin x <= ea; cc[2] <= ea == 16'd0; end
                2'd1: begin y <= ea; cc[2] <= ea == 16'd0; end
                2'd2: begin s <= ea; armed <= 1'b1; end
                default: u <= ea;
            endcase
            dead(4'd1, N_FETCH);
        end else if (!op[7]) begin
            if (op[3:0] == 4'hE) begin pc <= ea; done; end       // JMP
            else state <= RD8;
        end else if (op[3:0] == 4'hD && !op[6]) begin            // JSR
            stack(8'h80, 1'b0, A_JSR);
            dead(4'd2, N_PUSH);
        end else if (store(op)) state <= is16(op) ? WRH : WR8;
        else state <= is16(op) ? RDH : RD8;
    endtask

    always @(posedge clk) begin
        if (cen) begin
            irq_q  <= irq;
            firq_q <= firq;
            nmi_d  <= nmi;
            case (state)
                FETCH: if (int_any && page == 2'd0) begin
                    cc[E] <= !int_fast;
                    stack(int_fast ? 8'h81 : 8'hFF, 1'b0, A_VEC);
                    vec <= int_vec;
                    if (int_nmi) nmi_l <= 1'b0;
                    dead(4'd2, N_PUSH);
                end else begin
                    pc  <= pc1;
                    op  <= din;
                    imf <= 1'b0;
                    if (din[7:1] == 7'b0001000) begin if (page == 2'd0) page <= din[0] ? 2'd2 : 2'd1; end
                    else casez (din)
                        8'b0000_????, 8'b0110_????, 8'h30, 8'h31, 8'h32, 8'h33, 8'h34, 8'h35, 8'h36, 8'h37, 8'h3C,
                        8'h1A, 8'h1C, 8'h1E, 8'h1F, 8'h8D, 8'b1?01_????, 8'b1?10_????: state <= POST;
                        8'b0010_????: state <= page == 2'd1 ? HI : POST;
                        8'h16, 8'h17, 8'b0111_????, 8'b1?11_????: state <= HI;
                        8'h39: begin stack(8'h80, 1'b0, A_RET); dead(4'd1, N_PULL); end
                        8'h3B: begin stack(8'h01, 1'b0, A_RTI); dead(4'd1, N_PULL); end
                        8'h3F: begin
                            cc[E] <= 1'b1;
                            stack(8'hFF, 1'b0, A_VEC);
                            vec <= page == 2'd0 ? 3'd5 : page == 2'd1 ? 3'd2 : 3'd1;
                            dead(4'd2, N_PUSH);
                        end
                        8'b1?00_????: if (store(din)) dead(4'd1, N_FETCH);
                                      else begin imf <= 1'b1; state <= is16(din) ? RDH : RD8; end
                        default: state <= INH;
                    endcase
                end

                INH: begin
                    done;
                    casez (op)
                        8'h13: begin state <= HOLD; cwai <= 1'b0; end
                        8'h19: begin a <= daa[7:0]; cc[3:0] <= {daa[7], daa[7:0] == 8'd0, 1'b0, cc[0] || daa[8]}; end
                        8'h1D: begin a <= {8{b[7]}}; cc[3:2] <= {b[7], b == 8'd0}; end
                        8'h3A: begin x <= x + {8'd0, b}; dead(4'd1, N_FETCH); end
                        8'h3D: begin {a, b} <= mul; cc[2] <= mul == 16'd0; cc[0] <= mul[7]; dead(4'd9, N_FETCH); end
                        8'b010?_????: begin
                            if (op[4]) b <= r1; else a <= r1;
                            cc[3:0] <= f1;
                        end
                        default: ;
                    endcase
                end

                POST: begin
                    pc <= pc1;
                    pb <= din;
                    casez (op)
                        8'h1A: begin cc <= cc | din; dead(4'd1, N_FETCH); end
                        8'h1C: begin cc <= cc & din; dead(4'd1, N_FETCH); end
                        8'h1E: begin put(din[7:4], pick(din[3:0])); put(din[3:0], pick(din[7:4])); dead(4'd6, N_FETCH); end
                        8'h1F: begin put(din[3:0], pick(din[7:4])); dead(4'd4, N_FETCH); end
                        8'h34, 8'h36: begin stack(din, op[1], A_FETCH); dead(4'd3, din == 8'd0 ? N_FETCH : N_PUSH); end
                        8'h35, 8'h37: begin stack(din, op[1], A_RET); if (din == 8'd0) dead(4'd3, N_FETCH); else dead(4'd2, N_PULL); end
                        8'h3C: begin cc <= (cc & din) | 8'h80; stack(8'hFF, 1'b0, A_WAIT); dead(4'd2, N_PUSH); end
                        8'h8D: begin ea <= pc1 + sx; stack(8'h80, 1'b0, A_JSR); dead(4'd3, N_PUSH); end
                        8'b0010_????: begin if (taken) pc <= pc1 + sx; dead(4'd1, N_FETCH); end
                        8'b0000_????, 8'b1?01_????: begin ea <= {dp, din}; dead(4'd1, N_EA); end
                        default: begin                           // octet d'indexation
                            ea <= isum;
                            if (!din[7]) dead(4'd2, N_EA);
                            else begin
                                case (din[3:0])
                                    4'h0, 4'h2, 4'h5, 4'h6: dead(din[2] ? 4'd2 : 4'd3, din[4] ? N_IND : N_EA);
                                    4'h1, 4'h3: dead(4'd4, din[4] ? N_IND : N_EA);
                                    4'hB: dead(4'd5, din[4] ? N_IND : N_EA);
                                    4'h8, 4'hC: state <= OFF8;
                                    4'h9, 4'hD, 4'hF: state <= HI;
                                    default: dead(4'd1, din[4] ? N_IND : N_EA);
                                endcase
                                if (din[3:2] == 2'b00) case (din[6:5])
                                    2'd0: x <= iupd;
                                    2'd1: y <= iupd;
                                    2'd2: u <= iupd;
                                    default: s <= iupd;
                                endcase
                            end
                        end
                    endcase
                end

                OFF8: begin
                    pc <= pc1;
                    ea <= (pb[2] ? pc1 : ir) + sx;
                    dead(4'd1, pb[4] ? N_IND : N_EA);
                end
                HI: begin pc <= pc1; tmp <= din; state <= LO; end
                LO: begin
                    pc <= pc1;
                    if (op == 8'h16) begin pc <= pc1 + w; dead(4'd2, N_FETCH); end
                    else if (op == 8'h17) begin ea <= pc1 + w; stack(8'h80, 1'b0, A_JSR); dead(4'd4, N_PUSH); end
                    else if (longbr) begin if (taken) pc <= pc1 + w; dead(taken ? 4'd2 : 4'd1, N_FETCH); end
                    else if (op[5:4] == 2'b11 && op[7:4] != 4'h3) begin ea <= w; dead(4'd1, N_EA); end
                    else begin
                        ea <= pb[1] ? w : (pb[2] ? pc1 : ir) + w;
                        dead(pb[1] ? 4'd1 : pb[2] ? 4'd4 : 4'd3, pb[4] ? N_IND : N_EA);
                    end
                end
                INDH: begin tmp <= din; state <= INDL; end
                INDL: begin ea <= w; dead(4'd1, N_EA); end

                DEAD: if (n > 4'd1) n <= n - 4'd1;
                else case (nxt)
                    N_EA:    effective;
                    N_PUSH:  state <= PUSH;
                    N_PULL:  state <= PULL;
                    N_VEC:   state <= VECH;
                    N_IND:   state <= INDH;
                    default: done;
                endcase

                RD8: begin
                    if (imf) pc <= pc1;
                    if (!op[7]) begin tmp <= din; state <= RMW; end
                    else begin
                        if (wb8) begin if (op[6]) b <= r8; else a <= r8; end
                        cc[H] <= f8[4];
                        cc[3:0] <= f8[3:0];
                        done;
                    end
                end
                RMW: begin
                    tmp <= r1;
                    cc[3:0] <= f1;
                    if (op[3:0] == 4'hD) dead(4'd1, N_FETCH); else state <= WR8;
                end
                WR8: begin
                    if (op[7]) cc[3:1] <= {acc[7], acc == 8'd0, 1'b0};
                    done;
                end
                RDH: begin if (imf) pc <= pc1; tmp <= din; state <= RDL; end
                RDL: begin
                    if (imf) pc <= pc1;
                    cc[3:1] <= {r16[15], r16 == 16'd0, v16};
                    if (!ld16) cc[0] <= sum16[16];
                    if (op[3:0] == 4'hC && op[6]) {a, b} <= w;
                    if (op[3:0] == 4'h3 && page == 2'd0) {a, b} <= r16;
                    if (op[3:0] == 4'hE) case ({op[6], page == 2'd1})
                        2'b00: x <= w;
                        2'b01: y <= w;
                        2'b10: u <= w;
                        default: begin s <= w; armed <= 1'b1; end
                    endcase
                    if (ld16) done; else dead(4'd1, N_FETCH);
                end
                WRH: state <= WRL;
                WRL: begin cc[3:1] <= {st16[15], st16 == 16'd0, 1'b0}; done; end

                PUSH: begin
                    if (useu) u <= spm; else s <= spm;
                    half <= !last;
                    if (last) begin
                        pm <= rest;
                        if (rest == 8'd0) case (after)
                            A_JSR:   begin pc <= ea; done; end
                            A_VEC:   dead(4'd1, N_VEC);
                            A_WAIT:  begin state <= HOLD; cwai <= 1'b1; end
                            default: done;
                        endcase
                    end
                end
                PULL: begin
                    if (useu) u <= spp; else s <= spp;
                    half <= !last;
                    case (cur)
                        3'd0: cc <= din;
                        3'd1: a <= din;
                        3'd2: b <= din;
                        3'd3: dp <= din;
                        3'd4: if (half) x[7:0] <= din; else x[15:8] <= din;
                        3'd5: if (half) y[7:0] <= din; else y[15:8] <= din;
                        3'd6: if (useu) begin if (half) s[7:0] <= din; else s[15:8] <= din; end
                              else begin if (half) u[7:0] <= din; else u[15:8] <= din; end
                        default: if (half) pc[7:0] <= din; else pc[15:8] <= din;
                    endcase
                    if (last) begin
                        pm <= rest;
                        if (after == A_RTI) begin pm <= din[7] ? 8'hFE : 8'h80; after <= A_RET; end
                        else if (rest == 8'd0) dead(4'd1, N_FETCH);
                    end
                end

                HOLD: if (cwai) begin
                    if (int_any) begin
                        vec <= int_vec;
                        if (int_nmi) nmi_l <= 1'b0;
                        dead(4'd1, N_VEC);
                    end
                end else if (nmi_l || firq_q || irq_q) done;     // SYNC : même masquées

                VECH: begin
                    tmp <= din;
                    if (vec >= 3'd3) cc[I] <= 1'b1;
                    if (vec >= 3'd3 && vec != 3'd4) cc[F] <= 1'b1;
                    state <= VECL;
                end
                VECL: begin pc <= w; dead(4'd1, N_FETCH); end
                default: done;
            endcase
            if (nmi && !nmi_d) nmi_l <= 1'b1;
        end
        if (rst) begin
            state <= VECH; vec <= 3'd7; page <= 2'd0; dp <= 8'd0; cc <= 8'h50;
            {a, b} <= 16'd0; x <= 16'd0; y <= 16'd0; u <= 16'd0; s <= 16'd0; pc <= 16'd0;
            {irq_q, firq_q, nmi_l, nmi_d, armed, imf, useu, half, cwai} <= 9'd0;
            op <= 8'd0; pb <= 8'd0; tmp <= 8'd0; pm <= 8'd0; ea <= 16'd0; n <= 4'd0; nxt <= 3'd0; after <= 3'd0;
        end
    end
endmodule
`default_nettype wire
