// SPDX-License-Identifier: EUPL-1.2
// WD1770 contre celui de Phosquale : disquettes, commandes, retards du programme et formatages au hasard ; registres comparés à chaque cycle.
#include "Vwd1770.h"
#include "Vwd1770___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <vector>
extern "C" {
#include "wd1770.h"
#include "../tools/disquette.h"
}
static VerilatedContext ctx;
static Vwd1770 top{&ctx};
static std::mt19937 rng(11);
static int rnd(int n) { return (int)(rng() % (unsigned)n); }
static std::vector<uint8_t> mem(1 << 21, 0xA5);
static wd1770_t ref;
static long t, bad, acks;
static int slot, granted, skip;
static void edge()
{
    top.clk = 0; top.eval();
    top.mack = 0;
    if (++slot == 31) slot = 0;
    if (slot == 0 && top.mreq && !granted && !(skip = rnd(4) == 0)) granted = 1;
    if (slot == 5 && granted) {
        granted = 0; acks++; top.mack = 1;
        if (top.mwe) { mem[top.maddr] = top.mdin; top.mq = 0xDEADBEEF; } else memcpy(&top.mq, &mem[top.maddr & ~3u], 4);
    }
    top.eval(); top.clk = 1; top.eval();
}
static bool quiet()
{
    auto &r = *top.rootp;
    return r.wd1770__DOT__op == 0 && !top.mreq && !r.wd1770__DOT__fetch && !r.wd1770__DOT__seq && !r.wd1770__DOT__wpend && !r.wd1770__DOT__closing && r.wd1770__DOT__ready &&
           !(r.wd1770__DOT__state && !(r.wd1770__DOT__left >> 23 & 1) && !r.wd1770__DOT__left) && !(r.wd1770__DOT__left >> 23 & 1);
}
static void compare(const char *what)
{
    for (int r = 0; r < 4; r++) {
        top.rs = r; top.eval();
        if (top.dout != fdc_peek(&ref, r) && ++bad <= 12)
            printf("%s, cycle %ld, commande %02X, registre %d : %02X, attendu %02X (état %d, attendu %d)\n", what, t, ref.cmd, r, top.dout, fdc_peek(&ref, r), top.rootp->wd1770__DOT__state, ref.state);
    }
}
static int port = -1, value;                              // accès du cycle à venir : -1 aucun, 0 à 3 lecture, 4 à 7 écriture
static void cycle()
{
    top.cycle = 1; top.cs = port >= 0; top.we = port >= 4; top.rs = port & 3; top.din = value;
    if (port >= 4) fdc_write(&ref, port & 3, (uint8_t)value); else if (port >= 0) { top.eval(); int a = top.dout, b = fdc_read(&ref, port); if (a != b && ++bad <= 12) printf("lecture %d, cycle %ld : %02X, attendu %02X\n", port, t, a, b); }
    fdc_run(&ref, 1);
    edge();
    top.cycle = 0; top.cs = 0; port = -1;
    for (int i = 0; i < 30 && (i < 2 || !quiet()); i++) edge();
    slot = rnd(31);
    if (granted) slot = 0;
    t++;
    top.rs = 0; top.eval();
    if (top.dout != fdc_peek(&ref, 0) || t % 64 == 0) compare("registres");
}
static void choose(int drive, bool side, bool dd)
{
    ref.drive = drive; ref.side = side; ref.dd = dd;
    top.selected = drive >= 0; top.drive = drive < 0 ? 0 : drive; top.side = side; top.dd = dd;
}
static void put(int d)
{
    static uint8_t m[CASE * CASES];
    if (!vers_cases(ref.disk[d], m)) { puts("disquette d'essai trop grande"); exit(1); }
    memcpy(&mem[(size_t)d << 20], m, sizeof m);
}
static disk_t *make(bool flex)
{
    disk_t *d = disk_blank();
    for (int c = 0; c < 12; c++) for (int h = 0; h < 2; h++) {
        if (!flex && rnd(8) == 0) continue;
        track_t *k = disk_track(d, c, h, flex ? c > 0 : rnd(3) > 0);
        int n = flex ? c ? 18 : 10 : rnd(25), room = CASE - PLACE;
        for (int i = 0; i < n; i++) {
            sector_t s = {};
            s.c = (uint8_t)(flex || rnd(12) ? c : rnd(12)); s.h = (uint8_t)h; s.r = (uint8_t)(flex || rnd(12) ? i + 1 : rnd(12)); s.n = (uint8_t)(flex ? 1 : rnd(4));
            s.deleted = !flex && !rnd(6); s.bad = !flex && !rnd(6);
            for (auto &b : s.data) b = (uint8_t)rng();
            if ((room -= 128 << s.n) < 0) break;
            k->s[k->count++] = s;
        }
    }
    return d;
}
static std::vector<uint8_t> format(int c, int h, bool dd)  // piste telle qu'un programme l'écrit, parfois fautive
{
    std::vector<uint8_t> v;
    auto add = [&](int n, int b) { while (n-- > 0) v.push_back((uint8_t)b); };
    int n = rnd(20) ? 1 : rnd(4), count = 1 + rnd(dd ? 18 : 10);
    add(dd ? 32 : 20, dd ? 0x4E : 0xFF);
    for (int i = 0; i < count; i++) {
        add(dd ? 12 : 6, 0); if (dd) add(3, 0xF5);
        add(1, 0xFE); add(1, c); add(1, h); add(1, i + 1); add(1, n); add(1, rnd(30) ? 0xF7 : 0);
        add(dd ? 22 : 11, dd ? 0x4E : 0xFF); add(rnd(30) ? dd ? 12 : 6 : 40, 0); if (dd) add(3, 0xF5);
        add(1, rnd(10) ? 0xFB : 0xF8);
        int fill = rnd(3) ? 0xE5 : -1;
        for (int k = 0; k < 128 << n; k++) add(1, fill < 0 ? rnd(0xF5) : fill);
        add(1, rnd(30) ? 0xF7 : 0); add(dd ? 24 : 10, dd ? 0x4E : 0xFF);
    }
    return v;
}
int main(int argc, char **argv)
{
    int count = argc > 1 ? atoi(argv[1]) : 1500, done[16] = {}, lost = 0;
    long bytes = 0;
    fdc_reset(&ref);
    ref.disk[0] = make(true); ref.disk[1] = make(false);
    put(0); put(1);
    top.por = 1; top.rst = 1; for (int i = 0; i < 4; i++) edge();
    top.por = 0; top.rst = 0; top.present = 3; choose(0, false, true);
    for (int k = 0; k < count && bad < 100; k++) {
        if (rnd(3) == 0) choose(rnd(30) ? rnd(2) : rnd(5) - 1, rnd(2), rnd(6) > 0);
        if (ref.drive >= 0 && ref.drive < 2) choose(ref.drive, ref.side, ref.disk[ref.drive]->t[ref.head[ref.drive]][ref.side] && rnd(10) ? ref.disk[ref.drive]->t[ref.head[ref.drive]][ref.side]->dd : ref.dd);
        for (int i = rnd(300); i >= 0; i--) cycle();
        if (rnd(60) == 0) { bool p = !ref.disk[0]->protect; ref.disk[0]->protect = p; top.protect = p; }
        if (rnd(150) == 0) { fdc_reset(&ref); top.rst = 1; edge(); top.rst = 0; }
        if (rnd(150) == 0) for (int i = 0; i < 2200000; i++) cycle();            // le moteur s'arrête
        int c = ref.drive >= 0 ? ref.head[ref.drive] : 0;
        port = 5; value = rnd(15) ? c : rnd(12); cycle();
        port = 6; value = 1 + rnd(20); cycle();
        int op = rnd(10) < 3 ? rnd(8) : 8 + rnd(8), v = op << 4 | (rnd(12) ? 8 : 0) | (rnd(8) ? 0 : 4) | (op < 8 ? rnd(5) ? 0 : rnd(4) : op == 10 || op == 11 ? rnd(8) == 0 : 0);
        if (op == 13) continue;
        if (op == 1) { port = 7; value = rnd(12); cycle(); }
        if (op == 15 && rnd(3)) continue;
        auto track = format(c, ref.side, ref.dd);
        size_t at = 0;
        port = 4; value = v; cycle(); done[op]++;
        int serve = rnd(4) ? 8 : 30 + rnd(30), age = 0, stop = op != 15 && rnd(12) == 0 ? rnd(60000) : -1;
        for (long i = 0; ref.status & FDC_BUSY && i < 3000000; i++) {
            if (stop >= 0 && i == stop) { port = 4; value = 0xD0; }
            else if (ref.status & FDC_DRQ && ++age >= serve) {
                age = 0; bytes++;
                bool w = op == 10 || op == 11 || op == 15;
                port = w ? 7 : 3; value = op == 15 ? at < track.size() ? track[at++] : ref.dd ? 0x4E : 0xFF : rnd(256);
            }
            cycle();
            if ((op == 9 || op == 11) && i > 400000) { port = 4; value = 0xD0; cycle(); }
            if (i > 1200000 && (ref.drive < 0 || ref.drive > 1)) { port = 4; value = 0xD0; cycle(); }
        }
        lost += (ref.status & FDC_LOST) != 0;
        compare("fin");
    }
    for (int i = 0; i < 2000; i++) cycle();
    int same = 0, tracks = 0;
    for (int d = 0; d < 2; d++) {
        disk_t *got = de_cases(&mem[(size_t)d << 20]);
        if (!got) { bad++; continue; }
        for (int i = 0; i < CASES; i++) tracks += got->t[i / 2][i % 2] != nullptr;
        if (disk_same(got, ref.disk[d])) same++; else { bad++; printf("disquette %d différente\n", d);
            for (int i = 0, seen = 0; i < CASES && seen < 6; i++) {
                const track_t *a = got->t[i / 2][i % 2], *b = ref.disk[d]->t[i / 2][i % 2];
                int na = a ? a->count : 0, nb = b ? b->count : 0;
                if (na != nb || (na && a->dd != b->dd)) { seen++; printf("  piste %d face %d : %d secteurs, attendu %d\n", i / 2, i % 2, na, nb); continue; }
                for (int k = 0; k < na && seen < 6; k++) {
                    const sector_t *s = &a->s[k], *u = &b->s[k]; int x = 0;
                    while (x < 128 << u->n && s->data[x] == u->data[x]) x++;
                    if (s->c != u->c || s->h != u->h || s->r != u->r || s->n != u->n || s->deleted != u->deleted || s->bad != u->bad || x < 128 << u->n)
                        seen++, printf("  piste %d face %d rang %d : %02X %02X %02X %d %d%d, attendu %02X %02X %02X %d %d%d, octet %d\n", i / 2, i % 2, k, s->c, s->h, s->r, s->n, s->deleted, s->bad, u->c, u->h, u->r, u->n, u->deleted, u->bad, x);
                }
            } }
    }
    printf("WD1770 : %d commandes (%d pas, %d lectures, %d écritures, %d identifications, %d formatages), %ld octets, %d avec perte, %ld cycles, %d pistes relues, %ld écarts : %s\n",
           count, done[0] + done[1] + done[2] + done[3] + done[4] + done[5] + done[6] + done[7], done[8] + done[9], done[10] + done[11], done[12], done[15], bytes, lost, t, tracks, bad, bad || same != 2 ? "ÉCHEC" : "OK");
    return bad != 0;
}
