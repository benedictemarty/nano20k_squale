// SPDX-License-Identifier: EUPL-1.2
// La machine entière : commandes par le port série, SDRAM modélisée, image prise sur la sortie vidéo et comparée à Phosquale.
// Usage : tb IMAGES TOUCHES [CARTOUCHE] [CAPTURE.ppm]
// Avec SD=image dans l'environnement, la cartouche doit y être le premier fichier : elle est choisie dans le menu, par S2 ou, si SERIE=1, par le port série.
#include "Vsquale_core.h"
#include "sdmodel.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <memory>
#include <string>
#include <vector>
extern "C" {
#include "squale.h"
}
extern "C" const uint8_t open_rom[0x2000] = {};             // demandé par Phosquale, inutilisé ici
static VerilatedContext ctx;
static Vsquale_core top{&ctx};
static int errors;
static void fail(const char *what) { if (++errors <= 10) printf("ÉCHEC : %s\n", what); }

struct Sdram {                                              // échantillonne sur le front descendant de clk
    std::vector<uint8_t> mem = std::vector<uint8_t>(1 << 23, 0xA5);
    long now = 0, opened[4] = {}, closed[4] = {}, refreshed = 0, last = 0, refreshes = 0;
    int row[4] = {-1, -1, -1, -1}, mode = -1;
    bool inited = false;
    uint32_t next = 0; bool has = false;
    void edge()
    {
        now++;
        top.sd_dq_i = has ? next : 0xDEADBEEF;              // CAS 2 : donnée un front après celui qui suit la lecture
        has = false;
        if (top.sd_cs_n) return;
        int cmd = top.sd_ras_n << 2 | top.sd_cas_n << 1 | top.sd_we_n, b = top.sd_ba, a = top.sd_a;
        if (cmd != 7 && cmd != 2 && now - last < 2 && refreshes > 0) fail("SDRAM : commande pendant un rafraîchissement");
        size_t at = (size_t)b << 21 | (size_t)(row[b] < 0 ? 0 : row[b]) << 10 | (a & 255) << 2;
        switch (cmd) {
        case 7: break;
        case 0: mode = a; break;
        case 1:
            for (int i = 0; i < 4; i++) if (row[i] >= 0 || now - closed[i] < 1) fail("SDRAM : rafraîchissement, banc ouvert");
            if (mode >= 0 && now - last > 400) fail("SDRAM : rafraîchissement trop rare");
            last = now; refreshes++;
            break;
        case 2: for (int i = 0; i < 4; i++) if (a & 1024 || i == b) row[i] = -1; if (now < 5400) fail("SDRAM : attente de 200 µs"); break;
        case 3:
            if (mode != 0x20) fail("SDRAM : ouverture avant réglage du mode");
            if (row[b] >= 0) fail("SDRAM : banc déjà ouvert");
            row[b] = a; opened[b] = now;
            break;
        case 4: case 5:
            if (row[b] < 0 || now - opened[b] < 1) { fail("SDRAM : accès sans ligne ouverte"); break; }
            if (cmd == 4) {
                if (!top.sd_dq_oe) fail("SDRAM : écriture sans donnée");
                for (int i = 0; i < 4; i++) if (!(top.sd_dqm >> i & 1)) mem[at + i] = top.sd_dq_o >> 8 * i;
            } else { memcpy(&next, &mem[at], 4); has = true; }
            if (a & 1024) { row[b] = -1; closed[b] = now + 3; }
            break;
        }
    }
} sdram;

static std::deque<bool> line;                               // bits à émettre, BAUD_DIV clk chacun
static int bitpos;
static void send(uint8_t v) { line.push_back(0); for (int i = 0; i < 8; i++) line.push_back(v >> i & 1); line.push_back(1); }
static SdCard sd;
static long ticks;
static uint32_t shot[624][864];
static int sx, sy, lastw, lasth;
static bool pvs = true, pde;
static long framelen, frames, since;
static int16_t peak;
static void clock_()
{
    top.clk = 0; top.card_miso = sd.miso; top.eval();
    sdram.edge();
    sd.pins(top.card_cs_n, top.card_sck, top.card_mosi);
    if (++bitpos == BAUD) { bitpos = 0; if (!line.empty()) { top.rx = line.front(); line.pop_front(); } else top.rx = 1; }
    top.eval();
    top.clk = 1; top.eval();
    ticks++; since++;
    if (top.de) { if (sy < 624 && sx < 864) shot[sy][sx] = top.r << 16 | top.g << 8 | top.b; sx++; }
    else if (pde) { lastw = sx; sx = 0; sy++; }
    if (pvs && !top.vs) { framelen = since; since = 0; lasth = sy; sy = 0; frames++; }
    pvs = top.vs; pde = top.de;
    if (abs((int16_t)top.sample) > peak) peak = abs((int16_t)top.sample);
}
static void frame() { long f = frames; while (frames == f) clock_(); }

static void picture(const std::string &path)
{
    if (FILE *f = fopen(path.c_str(), "wb")) {
        fprintf(f, "P6\n720 576\n255\n");
        for (int y = 0; y < 576; y++) for (int x = 0; x < 720; x++) { uint8_t c[3] = {(uint8_t)(shot[y][x] >> 16), (uint8_t)(shot[y][x] >> 8), (uint8_t)shot[y][x]}; fwrite(c, 1, 3, f); }
        fclose(f);
    }
}
static void press(int n) { top.button2 = 1; for (int i = 0; i < n; i++) frame(); top.button2 = 0; frame(); frame(); }
static void order(std::initializer_list<int> l) { for (int v : l) send(v); frame(); frame(); }

int main(int argc, char **argv)
{
    if (argc < 3) return 1;
    int count = atoi(argv[1]);
    auto ref = std::make_unique<squale_t>();
    memset(ref.get(), 0, sizeof *ref);
    squale_init(ref.get());
    if (!squale_load_rom(ref.get(), MONITOR)) { printf("moniteur %s absent, essai sauté\n", MONITOR); return 0; }
    squale_load_charset(ref.get(), CHARSET_ROM);
    const char *cart = argc > 3 && *argv[3] ? argv[3] : nullptr;
    if (cart && !squale_load_cart(ref.get(), cart)) { printf("cartouche %s illisible\n", cart); return 1; }
    squale_reset(ref.get());

    top.rx = 1; top.por = 1;
    for (int i = 0; i < 100; i++) clock_();
    top.por = 0;
    while (!top.running) clock_();
    if (const char *img = getenv("SD")) {
        sd.open(img);
        if (!sd.f) { printf("image %s absente\n", img); return 1; }
        bool serial = getenv("SERIE") != nullptr;
        for (int i = 0; i < 20; i++) frame();
        if (serial) order({1, 'M'}); else press(5);
        for (int i = 0; i < 5; i++) frame();
        if (serial) { order({1, 'J', 4, 0}); order({1, 'J', 0, 0}); } else press(5);
        frame();
        picture("build/menu.ppm");
        if (shot[32 + 2 * 45][104 + 2 * 50] != 0x000060) fail("menu absent de l'image");
        if (serial) send(13); else top.button2 = 1;
        for (long i = 0; top.running && i < 40000000; i++) clock_();
        top.button2 = 0;
        while (!top.running) clock_();
        if (getenv("ABIME")) {                              // fichier illisible : pas de cartouche, et le menu revient avec l'erreur
            if (top.cart_present) fail("cartouche incomplète acceptée");
            frame(); frame(); frame();
            picture("build/abime.ppm");
            if (shot[32 + 2 * 45][104 + 2 * 50] != 0x000060) fail("menu fermé malgré l'erreur");
            printf("machine, fichier abîmé sur la carte SD : %s\n", errors ? "ÉCHEC" : "OK");
            return errors != 0;
        }
        if (!top.cart_present) fail("cartouche non lue sur la carte SD");
        if (!sd.error.empty()) fail(sd.error.c_str());
    } else if (cart) {
        send(1); send('C'); send(ref->cart_size & 255); send(ref->cart_size >> 8);
        for (uint32_t i = 0; i < ref->cart_size; i++) send(ref->cart[i]);
        while (!line.empty()) clock_();
        for (int i = 0; i < 100; i++) clock_();
        while (!top.running) clock_();
        if (!top.cart_present) fail("cartouche non reçue");
    }
    for (int f = 0; f < count; f++) {
        if (f == 95 && *argv[2]) for (const char *p = argv[2]; *p; p++) send(*p);
        if (f == 100 && *argv[2]) squale_type(ref.get(), argv[2]);
        ref->audio_len = 0;
        squale_frame(ref.get());
        frame();
    }
    frame();
    if (framelen != 539136 || lastw != 720 || lasth != 576) { fail("balayage"); printf("   image de %ld clk, %d x %d\n", framelen, lastw, lasth); }
    int diff = 0, border = 0;
    static uint8_t rgb[65536][3];
    for (int y = 0; y < 576; y++) for (int x = 0; x < 720; x++) {
        uint32_t v = shot[y][x];
        if (x < 104 || x >= 616 || y < 32 || y >= 544) { border += v != 0; continue; }
        int i = (y - 32) / 2 << 8 | (x - 104) / 2;
        const uint8_t *p = palette[ref->gdp.seen[i] & 15];
        if (y & 1 || x & 1) { border += v != shot[y & ~1][x & ~1]; continue; }
        rgb[i][0] = v >> 16; rgb[i][1] = v >> 8; rgb[i][2] = v;
        diff += v != (uint32_t)(p[0] << 16 | p[1] << 8 | p[2]);
    }
    if (border) fail("bordure ou doublement des points");
    if (argc > 4) if (FILE *f = fopen(argv[4], "wb")) { fprintf(f, "P6\n256 256\n255\n"); fwrite(rgb, 3, 65536, f); fclose(f); squale_screenshot(ref.get(), (std::string(argv[4]) + ".ref.ppm").c_str()); }
    bool lax = getenv("LARGE") != nullptr;                  // programmes animés : l'écart est donné, pas jugé
    printf("machine, %d images, touches « %s », cartouche %s : %d points différents, son %d, %ld rafraîchissements : %s\n", count, argv[2],
           cart ? cart : "aucune", diff, peak, sdram.refreshes, errors || (diff && !lax) ? "ÉCHEC" : diff ? "écart" : "OK");
    return errors || (diff && !lax);
}
