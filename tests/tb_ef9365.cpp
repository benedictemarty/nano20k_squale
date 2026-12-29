// SPDX-License-Identifier: EUPL-1.2
// EF9365 contre celui de Phosquale, à la période près : mémoire, registres et durées, avec des arrêts au hasard en plein tracé.
// D'après le banc de ulx3s_squale. Usage : tb [COMMANDES]
#include "Vsquale_video.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
extern "C" {
#include "ef9365.h"
}
static VerilatedContext ctx;
static Vsquale_video top{&ctx};
static ef9365_t e;
static uint8_t vram[65536];                                 // reconstituée depuis les écritures, ligne 0 en haut
static int errors, phase, last;
static long commands, stops;
static void check(const char *what, long a, long b)
{
    if (a != b && ++errors <= 20) printf("ÉCHEC, %s : %ld, Phosquale %ld ; commande %02X (n° %ld), CTRL1=%02X CTRL2=%X CSIZE=%02X\n", what, a, b, last, commands, e.reg[1], e.reg[2], e.reg[3]);
}
static void clock_()
{
    top.ce = !top.rst && phase == 3;
    top.clk = top.pclk = 0; top.eval();
    if (top.dw) for (int i = 0; i < 4; i++) if (top.msel >> i & 1) vram[(255 - (top.maddr >> 6)) << 8 | (top.maddr & 63) << 2 | i] = top.black ? 15 : top.color;
    if (top.ce) ef_run(&e, 1);
    top.clk = top.pclk = 1; top.eval();
    phase = (phase + 1) & 3;
}
static void tick(int n) { while (n--) do clock_(); while (phase != 1); }      // un clk de plus : les interruptions suivent d'un clk la fin de période
static int peek(int r) { top.addr = r; top.eval(); return top.dout; }
static void put(int r, int v)
{
    top.addr = r; top.din = v; top.wr = 1; clock_(); top.wr = 0;
    ef_write(&e, r, (uint8_t)v);
    tick(2);                                                // le 6809 n'écrit qu'une fois par cycle, deux périodes
}
static void color(int c) { top.color = e.color = (uint8_t)c; }
static void registers() { for (int r = 0; r < 12; r++) check("registre", peek(r) | (r ? 0 : 1), ef_peek(&e, r) | (r ? 0 : 1)); }    // pas de crayon ici
static void memory() { check("mémoire", memcmp(vram, e.vram, sizeof vram), 0); }

int main(int argc, char **argv)
{
    int count = argc > 1 ? atoi(argv[1]) : 20000;
    memset(vram, 15, sizeof vram);
    top.rst = 1; clock_(); clock_(); top.rst = 0; phase = 0; clock_();
    ef_reset(&e);
    ef_builtin_charset(&e);
    if (FILE *f = fopen(CHARSET_ROM, "rb")) { if (fread(e.charset, 1, sizeof e.charset, f) != sizeof e.charset) return 1; fclose(f); }
    std::mt19937 rnd(9365);
    auto r = [&](int n) { return (int)(rnd() % (unsigned)n); };
    for (int i = 0; i < count && errors < 20; i++) {
        color(r(16));
        if (!r(4)) put(1, (r(10) ? 3 : r(4)) | r(2) << 3 | (r(3) ? 4 : 0) | r(8) << 4);
        if (!r(4)) put(2, r(256));
        if (!r(4)) put(3, r(20) ? (1 + r(3)) << 4 | (1 + r(3)) : r(256));
        if (!r(2)) put(5, r(r(2) ? 256 : 12));
        if (!r(2)) put(7, r(r(2) ? 256 : 12));
        if (!r(3)) { put(8, r(8) ? 0 : r(256)); put(9, r(256)); put(10, r(8) ? 0 : r(256)); put(11, r(256)); }
        int k = r(100), c = k < 30 ? 0x20 + r(96) : k < 65 ? 0x10 + r(16) : k < 85 ? 0x80 + r(128) : r(16);
        bool wipe = c == 4 || c == 6 || c == 7 || c == 12;
        if (wipe && r(30)) { c = 10 + r(2); wipe = false; }
        if (c == 8 || c == 9) c = 15;                       // crayon lumineux : absent de la carte
        if (wipe && r(2)) while (e.tick != EF_LINE * EF_FIRST - 1u - (unsigned)r(1)) tick(1);       // juste avant l'affichage
        last = c; commands++;
        put(0, c);
        for (int n = r(4); n-- && !ef_ready(&e); stops++) { // arrêts en plein tracé : état comparé, puis réglages changés
            tick(1 + r(wipe ? 30000 : r(2) ? 40 : 600));
            registers(); memory();
            if (ef_ready(&e)) break;
            switch (r(6)) {
            case 0: case 1: color(r(16)); break;
            case 2: put(1, e.reg[1] ^ 1 << r(4)); break;
            case 3: put(3, r(256)); break;
            case 4: if (!wipe) put(9 + 2 * r(2), r(256)); break;
            default: put(2, r(4) << 2 | (e.reg[2] & 3)); break;     // pas le pointillé : la notice ne dit rien d'un changement en plein trait
            }
        }
        for (long n = 0; !ef_ready(&e) || !(peek(0) & 4); n++) {
            check("fin de commande", !!(peek(0) & 4), ef_ready(&e));
            if (n > 300000 || errors > 20) { errors++; break; }
            tick(1);
        }
        registers(); memory();
        if (c == 15) for (int j = 0; j < 4; j++) check("point lu", top.latch >> 4 * j & 15, e.latch[j]);
        if (!r(3)) { ef_read(&e, 0); top.addr = 0; top.rd = 1; clock_(); top.rd = 0; tick(1); }
    }
    for (int i = 0; i < 65536; i++) { top.px = i & 255; top.py = i >> 8; clock_(); clock_(); check("affichage", top.pixel, e.vram[i]); }
    printf("EF9365 : %ld commandes, %ld arrêts en plein tracé : %s\n", commands, stops, errors ? "ÉCHEC" : "0 écart : OK");
    return errors != 0;
}
