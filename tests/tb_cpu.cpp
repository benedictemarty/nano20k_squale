// SPDX-License-Identifier: EUPL-1.2
// Le 6809 en Verilog contre celui de Phosquale, instruction par instruction : registres, écritures et durée.
// Usage : tb [NOMBRE] [GRAINE]
#include "Vcpu6809.h"
#include "Vcpu6809___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <random>
extern "C" {
#include "m6809.h"
}
static VerilatedContext ctx;
static Vcpu6809 top{&ctx};
#define R(n) top.rootp->cpu6809__DOT__##n
static uint8_t mem[65536];
static std::map<int, uint8_t> wc, wv;                        // écritures en attente de chaque côté
static uint8_t crd(void *, uint16_t a) { auto i = wc.find(a); return i == wc.end() ? mem[a] : i->second; }
static void cwr(void *, uint16_t a, uint8_t v) { wc[a] = v; }
static void clock_()
{
    top.clk = 0; top.eval();
    auto i = wv.find(top.addr);
    top.din = i == wv.end() ? mem[top.addr] : i->second;
    top.eval();
    if (top.we) wv[top.addr] = top.dout;
    top.clk = 1; top.eval();
}

int main(int argc, char **argv)
{
    long count = argc > 1 ? atol(argv[1]) : 2000000, bad = 0, done = 0, skipped = 0;
    std::mt19937 rng(argc > 2 ? atoi(argv[2]) : 1);
    std::map<int, long> seen;
    for (auto &m : mem) m = rng();
    top.cen = 1; top.rst = 1; clock_(); top.rst = 0;
    // réinitialisation : vecteur lu en FFFE
    int n = 0;
    while (!top.first && n < 10) { clock_(); n++; }
    if (R(pc) != (mem[0xFFFE] << 8 | mem[0xFFFF]) || R(cc) != 0x50) { puts("ÉCHEC : réinitialisation"); return 1; }

    while (done < count) {
        m6809_t c{};
        c.rd = crd; c.wr = cwr;
        uint32_t q = rng();
        c.x = rng(); c.y = rng(); c.u = rng(); c.s = rng(); c.pc = rng();
        c.a = rng(); c.b = rng(); c.dp = rng(); c.cc = rng();
        if (q & 1) c.a = (const uint8_t[]){0, 1, 0x7F, 0x80, 0xFF, 0x99, 0x9A, 0x0F}[q >> 1 & 7];
        c.nmi_armed = true;
        bool ints = (q >> 8 & 15) == 0;
        c.irq = ints && (q >> 12 & 1); c.firq = ints && (q >> 13 & 1); c.nmi = ints && (q >> 14 & 1);
        for (int i = 0; i < 5; i++) mem[(uint16_t)(c.pc + i)] = rng();
        if ((q >> 16 & 3) == 0) mem[c.pc] = q >> 18 & 1 ? 0x10 : 0x11;
        const m6809_t before = c;
        wc.clear(); wv.clear();
        int op = mem[c.pc], op2 = mem[(uint16_t)(c.pc + 1)];
        int cycles = m6809_step(&c);
        // SYNC et CWAI attendent : essayés à part. Une instruction qui se réécrit est écartée.
        bool skip = c.illegal || c.wait;
        // indexé avec incrément et indirection interdit par la fiche, ou CWAI avec NMI
        if (skip) { skipped++; continue; }
        R(x) = before.x; R(y) = before.y; R(u) = before.u; R(s) = before.s; R(pc) = before.pc;
        R(a) = before.a; R(b) = before.b; R(dp) = before.dp; R(cc) = before.cc;
        R(armed) = 1; R(nmi_l) = before.nmi; R(irq_q) = before.irq; R(firq_q) = before.firq;
        R(state) = 0; R(page) = 0;
        top.irq = top.firq = top.nmi = 0;
        top.eval();
        n = 0;
        do { clock_(); n++; top.eval(); } while (!top.first && n < 60);
        bool ok = n == cycles && R(x) == c.x && R(y) == c.y && R(u) == c.u && R(s) == c.s && R(pc) == c.pc
            && R(a) == c.a && R(b) == c.b && R(dp) == c.dp && R(cc) == c.cc && wv == wc;
        int key = op == 0x10 || op == 0x11 ? op << 8 | op2 : op;
        seen[ints ? -1 : key]++;
        done++;
        if (!ok && ++bad <= 12) {
            printf("ÉCHEC code %02X %02X %02X %02X int %d%d%d : durée %d, attendu %d\n", op, op2, mem[(uint16_t)(before.pc + 2)],
                   mem[(uint16_t)(before.pc + 3)], before.nmi, before.firq, before.irq, n, cycles);
            printf("   avant   A%02X B%02X X%04X Y%04X U%04X S%04X PC%04X DP%02X CC%02X\n", before.a, before.b, before.x, before.y, before.u, before.s, before.pc, before.dp, before.cc);
            printf("   Verilog A%02X B%02X X%04X Y%04X U%04X S%04X PC%04X DP%02X CC%02X %zu écritures\n", R(a), R(b), R(x), R(y), R(u), R(s), R(pc), R(dp), R(cc), wv.size());
            printf("   attendu A%02X B%02X X%04X Y%04X U%04X S%04X PC%04X DP%02X CC%02X %zu écritures\n", c.a, c.b, c.x, c.y, c.u, c.s, c.pc, c.dp, c.cc, wc.size());
        }
    }

    // SYNC puis CWAI : attente, puis reprise
    auto prog = [&](std::initializer_list<int> p) { int a = 0x1000; for (int v : p) mem[a++] = v; R(pc) = 0x1000; R(s) = 0x8000; R(state) = 0; R(page) = 0; R(nmi_l) = R(irq_q) = R(firq_q) = 0; wv.clear(); top.irq = 0; top.eval(); };
    auto expect = [&](bool ok, const char *what) { if (!ok) { bad++; printf("ÉCHEC : %s\n", what); } };
    prog({0x13, 0x12});
    R(cc) = 0x50;
    for (int i = 0; i < 100; i++) clock_();
    expect(!top.first && R(pc) == 0x1001, "SYNC attend");
    top.irq = 1; for (int i = 0; i < 2; i++) clock_();
    expect(top.first && R(pc) == 0x1001, "SYNC reprend, interruption masquée");
    prog({0x3C, 0xEF});
    R(cc) = 0x50;
    for (int i = 0; i < 100; i++) clock_();
    expect(!top.first && wv.size() == 12 && R(s) == 0x8000 - 12, "CWAI empile et attend");
    top.irq = 1; for (int i = 0; i < 6; i++) clock_();
    expect(top.first && R(pc) == (mem[0xFFF8] << 8 | mem[0xFFF9]) && R(s) == 0x8000 - 12, "CWAI suit le vecteur sans empiler encore");
    // front de NMI, retenu tant que S n'a pas été chargé
    prog({0x12, 0x12, 0x12, 0x10, 0xCE, 0x40, 0x00, 0x12});
    top.irq = 0; R(armed) = 0; R(cc) = 0x50; top.nmi = 1;
    for (int i = 0; i < 6; i++) clock_();
    expect(R(pc) == 0x1003 && top.first, "NMI ignorée avant LDS");
    for (int i = 0; i < 4 + 19; i++) clock_();
    expect(top.first && R(pc) == (mem[0xFFFC] << 8 | mem[0xFFFD]), "NMI prise après LDS");

    printf("6809 : %ld instructions, %zu codes différents, %ld écartées, %ld écarts : %s\n", done, seen.size(), skipped, bad, bad ? "ÉCHEC" : "OK");
    return bad != 0;
}
