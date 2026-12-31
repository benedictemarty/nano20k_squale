// SPDX-License-Identifier: EUPL-1.2
// Décodeur .imd contre le lecteur de Phosquale et tools/disquette.h : même contenu, mêmes refus.
// Usage : tb CAS GRAINE [IMAGE.imd ...]     images données, puis CAS fichiers au hasard, sains, coupés ou abîmés
#include "Vimd.h"
#include "verilated.h"
extern "C" {
#include "disquette.h"
}
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <memory>
#include <random>
#include <string>
#include <vector>
typedef std::vector<uint8_t> Bytes;
static std::mt19937 rnd(7);
static int R(int n) { return (int)(rnd() % (unsigned)n); }
static VerilatedContext ctx;
static Vimd top{&ctx};
static long clocks;
static std::string name;                                    // fichier de passage

// une piste déborde de sa case ; f est déjà accepté par Phosquale. Décrite deux fois, l'outil du PC ne voit que la seconde ; la carte refuse dès la première
static bool overflows(const Bytes &f)
{
    size_t i = 0;
    while (f[i++] != 0x1A) { }
    while (i < f.size()) {
        int h = f[i + 2], count = f[i + 3], size = f[i + 4], total = PLACE;
        i += 5;
        if (!count) continue;
        i += (size_t)(count * (1 + (h >> 7) + (h >> 6 & 1)));
        const uint8_t *sizes = &f[0] + i;
        if (size == 0xFF) i += (size_t)(2 * count);
        for (int k = 0; k < count; k++) {
            int len = size == 0xFF ? sizes[2 * k] | sizes[2 * k + 1] << 8 : 128 << size, kind = f[i++];
            i += (size_t)(!kind ? 0 : kind & 1 ? len : 1);
            total += len;
        }
        if (total > CASE) return true;
    }
    return false;
}

// ce que l'outil du PC en fait ; faux : refusé
static bool reference(const Bytes &f, Bytes &m)
{
    if (f.size() < 5 || memcmp(f.data(), "IMD ", 4)) return false;      // Phosquale y verrait une .dsk
    std::ofstream(name, std::ios::binary).write((const char *)f.data(), (long)f.size());
    disk_t *d = disk_open(name.c_str());
    if (!d) return false;
    m.assign(CASE * CASES, 0);
    bool ok = vers_cases(d, m.data());
    disk_free(d);
    return ok && !overflows(f);
}

static bool run(const Bytes &f, Bytes &m, int drive, int gap, int wait, std::string &why)
{
    static Bytes before;                                    // restes d'une autre disquette
    if (before.empty()) { before.resize(2 << 20); for (auto &x : before) x = (uint8_t)rnd(); }
    m = before;
    size_t i = 0;
    int pause = 0, ack = -1;
    bool sent = false, done = false, ok = false;
    long idle = 0;
    auto tick = [&] {
        top.clk = 0; top.eval();
        if (top.valid && top.hold == 0) why = "hold baissé pendant valid";
        top.clk = 1; top.eval(); clocks++;
        if (top.done) { if (done) why = "done deux fois"; done = true; ok = top.ok; }
    };
    top.valid = top.last = top.mack = 0; top.drive = drive;
    top.start = 1; tick(); top.start = 0;
    while (!done && why.empty()) {
        size_t at = i;
        top.valid = top.last = top.mack = 0; top.clk = 0; top.eval();
        if (top.mreq) {
            if (ack < 0) ack = R(wait + 1);
            if (ack-- == 0) {
                top.mack = 1; m[top.maddr] = top.mdin;
                if ((int)(top.maddr >> 20) != drive || (top.maddr & 0xFFFFF) >= CASE * CASES) why = "écriture hors du lecteur";
            }
        }
        if (pause) pause--;
        else if (!top.hold) {
            if (i < f.size()) { top.valid = 1; top.d = f[i++]; pause = gap < 0 ? -gap : R(gap + 1); }
            else if (!sent) { top.last = 1; sent = true; }
        }
        tick();
        idle = at == i && !top.mreq && !top.mack ? idle + 1 : 0;
        if (idle > 5000) why = "bloqué";
    }
    top.valid = top.last = top.mack = 0;
    for (int k = 0; k < 3; k++) { top.mack = top.mreq; if (top.mack) m[top.maddr] = top.mdin; tick(); }
    top.mack = 0;
    if (memcmp(&m[(size_t)(!drive) << 20], &before[(size_t)(!drive) << 20], 1 << 20)) why = "autre lecteur touché";
    m.erase(m.begin(), m.begin() + (drive << 20));
    m.resize(CASE * CASES);
    return ok;
}

struct Made { Bytes f; std::vector<size_t> marks; };        // marks : octets qui commandent, à abîmer de préférence
static Made make()
{
    Made r;
    auto put = [&](int v, bool mark = true) { if (mark) r.marks.push_back(r.f.size()); r.f.push_back((uint8_t)v); };
    for (char c : std::string("IMD 1.18: 01/01/1985 00:00:00\r\nessai\r\n")) put(c, R(20) == 0);
    put(0x1A);
    int tracks = R(12);
    for (int t = 0; t < tracks; t++) {
        int count = R(8) ? 1 + R(R(4) ? 12 : 32) : 0, size = R(4) ? R(4) : 0xFF, flags = R(4) << 6;
        while (size < 3 && (count << (7 + size)) < 600 && R(2)) size++;
        int limit = count && !R(12) ? 45 + R(2) : 0;            // en unités de 128 octets : 45 tiennent juste, 46 débordent
        if (limit) { count = 23; size = 0xFF; }
        if (size != 0xFF && R(10)) while (size && count << (7 + size) > CASE - PLACE) size--;
        put(count ? R(6) : R(256)); put(count || R(2) ? R(4) ? R(84) : R(2) * 83 : R(256)); put(count ? flags | R(2) : R(256)); put(count); put(count ? size : R(256));
        std::vector<int> sizes((size_t)count, size);
        for (int i = 0; i < count; i++) put(R(40), false);
        if (flags & 0x80) for (int i = 0; i < count; i++) put(R(256), false);
        if (flags & 0x40) for (int i = 0; i < count; i++) put(R(256), false);
        if (size == 0xFF) for (int i = 0; i < count; i++) { sizes[(size_t)i] = limit ? i || limit == 46 : R(count > 10 ? 2 : 4); int l = 128 << sizes[(size_t)i]; put(l & 255); put(l >> 8); }
        for (int s : sizes) {
            int kind = R(9);
            put(kind);
            for (int n = !kind ? 0 : kind & 1 ? 128 << s : 1; n; n--) put(R(256), false);
        }
    }
    return r;
}

int main(int argc, char **argv)
{
    int bad = 0, good = 0, refused = 0, wrong = 0;
    rnd.seed((unsigned)atoi(argv[2]));
    name = "build/imd/essai" + std::string(argv[2]) + ".imd";
    top.rst = 1; for (int i = 0; i < 4; i++) { top.clk = 0; top.eval(); top.clk = 1; top.eval(); } top.rst = 0;
    auto test = [&](const Bytes &f, const std::string &what, int gap, int wait) {
        Bytes want, got;
        std::string why;
        int drive = R(2);
        bool w = reference(f, want), g = run(f, got, drive, gap, wait, why);
        if (why.empty() && w != g) why = w ? "refusé à tort" : "accepté à tort";
        if (why.empty() && w) {                             // seul compte ce que wd1770.v lit
            disk_t *a = de_cases(want.data()), *b = de_cases(got.data());
            if (!a || !b || !disk_same(a, b)) why = "contenu différent";
            for (int i = 0; why.empty() && i < CASES; i++) if ((want[(size_t)(i * CASE + 1)] & 0x80) != (got[(size_t)(i * CASE + 1)] & 0x80)) why = "piste formatée à tort";
            for (int i = 0; why.empty() && i < CASES; i++) {
                const uint8_t *p = &want[(size_t)(i * CASE)], *q = &got[(size_t)(i * CASE)];
                if (p[1] & 0x80) for (int k = 0; k < p[0]; k++) if (memcmp(p + 8 * (k + 1), q + 8 * (k + 1), 6)) why = "description de secteur";
            }
            if (a) disk_free(a);
            if (b) disk_free(b);
        }
        (w ? good : refused)++;
        if (!why.empty() && wrong++ < 10) {
            printf("ÉCHEC %s : %s\n", what.c_str(), why.c_str());
            std::ofstream("build/imd/echec" + std::string(argv[2]) + "-" + std::to_string(wrong) + ".imd", std::ios::binary).write((const char *)f.data(), (long)f.size());
        }
        return w;
    };
    for (int i = 3; i < argc; i++) {
        std::ifstream s(argv[i], std::ios::binary);
        Bytes f((std::istreambuf_iterator<char>(s)), {});
        long t = clocks; int w = wrong;
        bool ok = test(f, argv[i], -47, 40);                // un octet tous les 48 clk, comme la carte SD à 4,5 MHz
        if (!ok) { printf("ÉCHEC %s : refusé par l'outil du PC\n", argv[i]); bad++; }
        printf("imd, %s : %zu octets, %.1f s à 27 MHz : %s\n", argv[i], f.size(), (double)(clocks - t) / 27e6, w == wrong && ok ? "OK" : "ÉCHEC");
    }
    good = refused = 0;
    int cases = atoi(argv[1]);
    for (int i = 0; i < cases; i++) {
        Made m = make();
        int how = R(5);
        if (how == 1) m.f.resize((size_t)R((int)m.f.size() + 1));
        if (how == 2) for (int k = 1 + R(2); k; k--) m.f[m.marks[(size_t)R((int)m.marks.size())]] = (uint8_t)(R(2) ? R(256) : R(12));
        if (how == 3) m.f.push_back((uint8_t)R(256));
        test(m.f, "cas " + std::to_string(i), R(3) ? R(4) : 60, R(3) ? R(4) : 40);
    }
    bad += wrong;
    if (cases >= 100 && (good < cases / 5 || refused < cases / 5)) { printf("ÉCHEC : tirage déséquilibré\n"); bad++; }
    printf("imd : %d fichiers au hasard, %d acceptés, %d refusés comme Phosquale, %d écarts : %s\n", cases, good, refused, wrong, bad ? "ÉCHEC" : "OK");
    return bad != 0;
}
