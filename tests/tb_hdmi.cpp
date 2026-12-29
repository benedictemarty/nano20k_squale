// SPDX-License-Identifier: EUPL-1.2
// Émetteur HDMI relu comme par un écran : annonces, gardes, paquets, codes de contrôle, horloge du son, et chaque échantillon dans l'ordre.
#include "Vhdmi_tx.h"
#include "Vhdmi_tx___024root.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <map>
#include <string>
#include <vector>
static VerilatedContext ctx;
static Vhdmi_tx top{&ctx};
static int bad;
static void fail(const std::string &w) { if (++bad <= 10) printf("ÉCHEC : %s\n", w.c_str()); }
static int terc(int q)
{
    static const int t[16] = {0x29C, 0x263, 0x2E4, 0x2E2, 0x171, 0x11E, 0x18E, 0x13C, 0x2CC, 0x139, 0x19C, 0x2C6, 0x28E, 0x271, 0x163, 0x2C3};
    for (int i = 0; i < 16; i++) if (t[i] == q) return i;
    return -1;
}
static int ctl(int q) { return q == 0x354 ? 0 : q == 0x0AB ? 1 : q == 0x154 ? 2 : q == 0x2AB ? 3 : -1; }
static int video(int q) { int m = q & 0x200 ? ~q & 255 : q & 255, o = m & 1; for (int k = 1; k < 8; k++) o |= ((m >> k ^ m >> (k - 1) ^ (q & 0x100 ? 0 : 1)) & 1) << k; return o; }
static int ecc(const uint8_t *d, int n) { int e = 0; for (int i = 0; i < 8 * n; i++) { int f = (e ^ d[i / 8] >> i % 8) & 1; e = e >> 1 ^ (f ? 0x83 : 0); } return e; }

static std::vector<int> heard;                              // échantillons reçus
static std::map<int, int> types;
static int place = -1;                                      // dans le bloc de 192
static void packet(const uint8_t *h, uint8_t s[4][8])
{
    if (ecc(h, 3) != h[3]) fail("contrôle de l'en-tête");
    for (int i = 0; i < 4; i++) if (ecc(s[i], 7) != s[i][7]) fail("contrôle des données");
    types[h[0]]++;
    if (h[0] == 1) {
        for (int i = 0; i < 4; i++) {
            int cts = (s[i][1] & 15) << 16 | s[i][2] << 8 | s[i][3], n = (s[i][4] & 15) << 16 | s[i][5] << 8 | s[i][6];
            if (27000000LL * n / 128 / cts != 48000) fail("horloge du son");
        }
    } else if (h[0] == 0x84 || h[0] == 0x82) {
        int sum = h[0] + h[1] + h[2];
        for (int i = 0; i < 4; i++) for (int k = 0; k < 7; k++) sum += s[i][k];
        if (sum & 255) fail("somme d'une description");
        if (h[2] != (h[0] == 0x84 ? 10 : 13)) fail("longueur d'une description");
        if (h[0] == 0x84 && (s[0][1] & 7) != 1) fail("nombre de voies");
    } else if (h[0] == 2) {
        for (int i = 0; i < 4; i++) {
            bool here = h[1] >> i & 1, begin = h[2] >> (4 + i) & 1;
            if (!here) { if (begin) fail("début de bloc sans échantillon"); continue; }
            int l = s[i][1] | s[i][2] << 8, r = s[i][4] | s[i][5] << 8, f = s[i][6];
            if (l != r || s[i][0] || s[i][3]) fail("gauche et droite");
            if (begin) { if (place >= 0 && place != 192) fail("longueur de bloc"); place = 0; }
            if (place >= 0) { bool c = place == 2 || place == 25 || place == 33; if ((f >> 2 & 1) != c || (f >> 6 & 1) != c) fail("état de voie"); place++; }
            if ((__builtin_popcount(l) + __builtin_popcount(f & 15)) & 1) fail("parité");
            if ((f & 15) != f >> 4 || (f & 3)) fail("bits de voie");
            heard.push_back(l);
        }
    } else fail("type de paquet");
}
int main()
{
    const int FRAMES = 12;
    top.rst = 1; top.clk = 0; top.eval(); top.clk = 1; top.eval(); top.rst = 0;
    long t = 0; int islands = 0;
    std::vector<int> fed;
    for (int f = 0; f < FRAMES; f++) for (int y = 0; y < 624; y++) {
        int q[864][3];
        for (int x = 0; x < 864; x++, t++) {
            top.x = x; top.y = y;
            top.de = x < 720 && y < 576; top.hs = !(x >= 732 && x < 796); top.vs = !(y >= 581 && y < 586);
            top.r = x ^ y; top.g = x * 3; top.b = y + 7 * x;
            top.sample = (int16_t)(t / 100 * 7919);         // change bien plus vite que 48 kHz
            top.clk = 0; top.eval();
            if (top.rootp->hdmi_tx__DOT__tick) fed.push_back((uint16_t)top.sample);
            top.clk = 1; top.eval();
            q[x][0] = top.qb; q[x][1] = top.qg; q[x][2] = top.qr;
        }
        bool act = y < 576, next = y < 575 || y == 623;
        int sync = (y >= 581 && y < 586 ? 0 : 2);
        if (act) for (int x = 0; x < 720; x++)
            if (video(q[x][2]) != ((x ^ y) & 255) || video(q[x][1]) != (x * 3 & 255) || video(q[x][0]) != ((y + 7 * x) & 255)) { fail("image"); break; }
        for (int x = act ? 720 : 0; x < 864; x++) {
            int c[3] = {ctl(q[x][0]), ctl(q[x][1]), ctl(q[x][2])}, s = sync | !(x >= 732 && x < 796);
            if (x >= 862 && next) { if (q[x][0] != 0x2CC || q[x][1] != 0x133 || q[x][2] != 0x2CC) fail("garde de l'image"); continue; }
            if (c[0] == s && c[1] == 1 && c[2] == 1) {      // annonce de données : 8 fois, garde, 32, garde
                int n = 0;
                while (n < 8 && ctl(q[x + n][1]) == 1 && ctl(q[x + n][2]) == 1) n++;
                if (n != 8) { fail("annonce de données"); break; }
                x += 8;
                uint8_t h[4] = {}, d[4][8] = {};
                for (int k = 0; k < 36; k++) {
                    int a = terc(q[x + k][0]); s = sync | !(x + k >= 732 && x + k < 796);
                    if (a < 0 || (a & 3) != s) { fail("synchronisation dans les données"); break; }
                    if (k < 2 || k >= 34) { if (q[x + k][1] != 0x133 || q[x + k][2] != 0x133 || a >> 2 != 3) fail("garde des données"); continue; }
                    int j = k - 2, lo = terc(q[x + k][1]), hi = terc(q[x + k][2]);
                    if (lo < 0 || hi < 0 || (a >> 3) != (j != 0)) fail("données");
                    h[j / 8] |= (a >> 2 & 1) << j % 8;
                    for (int i = 0; i < 4; i++) d[i][j / 4] |= ((lo >> i & 1) | (hi >> i & 1) << 1) << j % 4 * 2;
                }
                packet(h, d); islands++;
                x += 35;
                continue;
            }
            bool pre = next && x >= 854;
            if (c[0] != s || c[1] != (pre ? 1 : 0) || c[2] != 0) { fail("période de contrôle, x = " + std::to_string(x)); break; }
        }
    }
    if (fed.size() < heard.size() || fed.size() - heard.size() > 4) fail("échantillons perdus : " + std::to_string(fed.size()) + " donnés, " + std::to_string(heard.size()) + " reçus");
    for (size_t i = 0; i < heard.size() && i < fed.size(); i++) if (heard[i] != fed[i]) { fail("échantillon faux ou déplacé"); break; }
    double rate = fed.size() * 27e6 / t;
    if (rate < 47990 || rate > 48010) fail("cadence");
    if (types[0x82] != FRAMES || types[0x84] != FRAMES) fail("descriptions par image");
    printf("HDMI : %d paquets, %zu échantillons, %.0f par seconde, %d horloges : %s\n", islands, heard.size(), rate, types[1], bad ? "ÉCHEC" : "OK");
    return bad != 0;
}
