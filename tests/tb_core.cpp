// SPDX-License-Identifier: EUPL-1.2
// La machine entière : commandes par le port série, SDRAM modélisée, image prise sur la sortie vidéo et comparée à Phosquale.
// Usage : tb IMAGES TOUCHES [CARTOUCHE] [CAPTURE.ppm]
// Avec SD=image dans l'environnement, la cartouche doit y être le premier fichier : elle est choisie dans le menu, par S2 ou, si SERIE=1, par le port série.
// BANDE=x.wav : cassette, donnée aux deux ; RAPIDE=1 : 16 fois plus vite pour la carte. TARD="image:touches|image:touches" : autres frappes, / pour Ret.
// ENREGISTRE=1 : compare ce que les deux écrivent sur cassette. MODEM=texte : un serveur ouvert ici répond aux deux ; rien ne sort de l'ordinateur.
// IMPRIME=image : imprimante branchée à cette image sur la carte, dès le départ dans Phosquale ; les deux impriment le même texte. -1 : avant une relance.
// DISQUE=x.imd ou .dsk : disquette donnée aux deux, jamais réécrite ici ; son contenu est comparé à la fin. DISQUE2 : second lecteur.
// CHOIX=n, avec SD : DISQUE est le n-ième .imd de l'image, pris dans le menu, pendant que le PC écrit ailleurs dans la mémoire des disquettes.
// CHOIX2=n : DISQUE2 est prise de même pour le second lecteur, une fois la machine en train de lire la première.
// AUTRE=1 : second moniteur, pris dans le menu. MUET=1 : volume mis à 0 dans le menu, puis relance ; aucun son ne doit sortir.
// Avec USB=1, le menu et les touches passent par un clavier USB.
#include "Vsquale_core.h"
#include "sdmodel.h"
#include "usbmodel.h"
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
#include "../tools/bande.h"
#include "../tools/disquette.h"
}
#include <arpa/inet.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>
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
static int bitpos, baud = BAUD;
static void send(uint8_t v) { line.push_back(0); for (int i = 0; i < 8; i++) line.push_back(v >> i & 1); line.push_back(1); }
static SdCard sd;
static std::vector<std::pair<char, int>> mail;              // messages de la carte : lettre, valeur
static std::vector<uint8_t> raw;                             // octets relus de la mémoire des disquettes
static int raw_left, raw_want;
static void hear(bool tx)
{
    static int cnt, n, byte, part, letter;
    if (!n) { if (!tx) { n = 1; cnt = baud + baud / 2; byte = 0; } return; }
    if (--cnt > 1) return;
    cnt = baud + 1;
    if (n <= 8) { byte |= tx << (n - 1); n++; return; }
    n = 0;
    if (!tx) fail("trame vers le PC");
    if (raw_left) { raw.push_back((uint8_t)byte); raw_left--; return; }
    if (part == 0) { if (byte != 1) fail("message vers le PC"); else part = 1; }
    else if (part == 1) { letter = byte; part = 2; }
    else { mail.push_back({(char)letter, byte}); part = 0; if (letter == 'G') raw_left = raw_want; }
}
static UsbKeyboard kbd;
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
    if (++bitpos >= baud) { bitpos = 0; if (!line.empty()) { top.rx = line.front(); line.pop_front(); } else top.rx = 1; }
    top.eval();
    top.clk = 1; top.eval();
    static int usb;
    if (kbd.plugged && (usb += 12) >= 27) {
        usb -= 27;
        bool en = top.usb_dp__en;
        kbd.clock(en, top.usb_dp__out, top.usb_dm__out);
        top.usb_dp = en ? top.usb_dp__out : kbd.dp;
        top.usb_dm = en ? top.usb_dm__out : kbd.dm;
        top.usb_clk = 0; top.eval(); top.usb_clk = 1; top.eval();
    }
    hear(top.tx);
    ticks++; since++;
    if (top.de != (top.x < 720 && top.y < 576)) fail("position donnée à l'émetteur HDMI");
    if (top.de) { if (sy < 624 && sx < 864) shot[sy][sx] = top.r << 16 | top.g << 8 | top.b; sx++; }
    else if (pde) { lastw = sx; sx = 0; sy++; }
    if (pvs && !top.vs) { framelen = since; since = 0; lasth = sy; sy = 0; frames++; }
    pvs = top.vs; pde = top.de;
    if (abs((int16_t)top.sample) > peak) peak = abs((int16_t)top.sample);
}
static squale_t *twin;                                      // Phosquale avance alors avec la carte
static void frame() { if (twin) { twin->audio_len = 0; squale_frame(twin); } long f = frames; while (frames == f) clock_(); }

static void picture(const std::string &path)
{
    if (FILE *f = fopen(path.c_str(), "wb")) {
        fprintf(f, "P6\n720 576\n255\n");
        for (int y = 0; y < 576; y++) for (int x = 0; x < 720; x++) { uint8_t c[3] = {(uint8_t)(shot[y][x] >> 16), (uint8_t)(shot[y][x] >> 8), (uint8_t)shot[y][x]}; fwrite(c, 1, 3, f); }
        fclose(f);
    }
}
static void press(int n) { top.button2 = 1; for (int i = 0; i < n; i++) frame(); top.button2 = 0; frame(); frame(); }
static void key(int code) { kbd.press(0, {code}); for (int i = 0; i < 4; i++) frame(); kbd.press(0, {}); for (int i = 0; i < 4; i++) frame(); }
static int hid(char c)                                      // clavier AZERTY
{
    static const char *const at = "qbcdefghijkl,noparstuvzxyw1234567890";
    const char *p = c == 'm' ? nullptr : strchr(at, c);
    return c == 'm' ? 0x33 : p ? 4 + (int)(p - at) : 0;
}
static void order(std::initializer_list<int> l) { for (int v : l) send(v); frame(); frame(); }

static void drain() { while (!line.empty()) clock_(); for (int i = 0; i < 40; i++) clock_(); }
static void speed(bool fast) { send(1); send('U'); send(fast); drain(); baud = fast ? FAST : BAUD; bitpos = 0; }
static uint8_t cases[CASE * CASES];
static bool insert(squale_t *ref, int drive, const char *path)
{
    if (!squale_load_disk(ref, drive, path) || !vers_cases(ref->fdc.disk[drive], cases)) return false;
    speed(true);
    for (int i = 0; i < CASES; i++) {
        const uint8_t *m = cases + i * CASE;
        int n = 2, at = drive << 20 | i * CASE;
        for (int k = 0; k < m[0]; k++) { const uint8_t *p = m + 8 * (k + 1); n = (p[4] | p[5] << 8) + (128 << (p[3] & 3)); }
        for (int v : {1, (int)'F', at, at >> 8, at >> 16, n, n >> 8}) send(v);
        for (int k = 0; k < n; k++) send(m[k]);
        drain();
    }
    raw_want = CASE; raw.clear();                           // une case relue, comme le fait l'outil
    int at = drive << 20 | 2 * CASE;
    for (int v : {1, (int)'G', at, at >> 8, at >> 16, (int)CASE, (int)CASE >> 8}) send(v);
    for (long i = 0; raw.size() < CASE && i < 4000000; i++) clock_();
    const uint8_t *m = cases + 2 * CASE;
    if (raw.size() != CASE || (m[0] && memcmp(raw.data(), m, 8 * (m[0] + 1)))) fail("mémoire des disquettes relue");
    disk_t *copy = de_cases(&sdram.mem[(size_t)3 << 21 | (size_t)drive << 20]);
    if (!copy || !disk_same(copy, ref->fdc.disk[drive])) fail("disquette mal reçue");
    if (copy) disk_free(copy);
    speed(false);
    for (int v : {1, (int)'N', drive | 2 | (ref->fdc.disk[drive]->protect ? 4 : 0)}) send(v);
    drain();
    return true;
}
/* disquette n de la liste, pour ce lecteur, par le port série ; vrai : le menu s'est refermé */
static bool choose(int drive, int n, int marked)
{
    auto tap = [](int m) { order({1, 'J', m, 0}); order({1, 'J', 0, 0}); };
    order({1, 'Z', drive | marked << 1});
    order({1, 'M'});
    for (int i = 0; i < 3 + drive; i++) tap(4);
    order({13});
    for (int i = 0; i < 8; i++) frame();
    for (int i = 0; i < n; i++) tap(4);
    if (marked) {                                           // prévient d'abord
        order({13}); frame();
        picture("build/modifiee.ppm");
        bool red = false;
        for (int x = 40; x < 680; x++) for (int y = 0; y < 16; y++) red |= shot[48 + 16 * 27 + y][x] == 0xFF4040;
        if (!red) fail("disquette modifiée : pas d'avertissement");
        for (int i = 0; i < CASE * CASES; i++) if (sdram.mem[(size_t)3 << 21 | (size_t)drive << 20 | (size_t)i] != 0xA5) { fail("disquette modifiée remplacée sans accord"); break; }
    }
    send(13);
    return true;
}
static void same_disk(squale_t *ref, int drive)
{
    disk_t *copy = de_cases(&sdram.mem[(size_t)3 << 21 | (size_t)drive << 20]);
    if (!copy || !disk_same(copy, ref->fdc.disk[drive])) fail("disquette mal lue sur la carte SD");
    if (copy) disk_free(copy);
}
static bool inside(int drive) { int m = 0; for (auto [k, v] : mail) if (k == 'M') m = v; return m >> (2 + drive) & 1; }
static void check_disk(squale_t *ref, int drive)
{
    disk_t *d = de_cases(&sdram.mem[(size_t)3 << 21 | (size_t)drive << 20]);
    bool same = d && disk_same(d, ref->fdc.disk[drive]);
    int m = 0;
    for (auto [k, v] : mail) if (k == 'M') m = v;
    if (!same) fail("contenu de la disquette différent");
    if ((m >> drive & 1) != ref->fdc.disk[drive]->dirty) fail("disquette modifiée, mal annoncée");
    printf("   disquette %d : %s, %s\n", drive, same ? "identique" : "différente", ref->fdc.disk[drive]->dirty ? "modifiée" : "non modifiée");
}

int main(int argc, char **argv)
{
    if (argc < 3) return 1;
    int count = atoi(argv[1]);
    auto ref = std::make_unique<squale_t>();
    memset(ref.get(), 0, sizeof *ref);
    squale_init(ref.get());
    if (!squale_load_rom(ref.get(), getenv("AUTRE") ? OTHER_ROM : MONITOR)) { printf("moniteur absent, essai sauté\n"); return 0; }
    squale_load_charset(ref.get(), CHARSET_ROM);
    const char *cart = argc > 3 && *argv[3] ? argv[3] : nullptr;
    if (cart && !squale_load_cart(ref.get(), cart)) { printf("cartouche %s illisible\n", cart); return 1; }
    squale_reset(ref.get());

    bool usb = getenv("USB") != nullptr;
    kbd.plugged = usb;
    top.rx = 1; top.por = 1;
    for (int i = 0; i < 100; i++) clock_();
    top.por = 0;
    while (!top.running) clock_();
    if (getenv("CHOIX")) {
        sd.open(getenv("SD"));
        if (!sd.f) { printf("image %s absente\n", getenv("SD")); return 1; }
        for (int i = 0; i < 20; i++) frame();
    } else if (const char *img = getenv("SD")) {
        sd.open(img);
        if (!sd.f) { printf("image %s absente\n", img); return 1; }
        bool serial = getenv("SERIE") != nullptr;
        for (int i = 0; i < (usb ? 60 : 20); i++) frame();
        if (usb) key(0x3A); else if (serial) order({1, 'M'}); else press(5);
        if (usb) key(0x28); else if (serial) order({13}); else press(40);       // « Cartouche » est la ligne de départ
        for (int i = 0; i < 5; i++) frame();
        if (usb) key(0x51); else if (serial) { order({1, 'J', 4, 0}); order({1, 'J', 0, 0}); } else press(5);
        frame();
        picture("build/menu.ppm");
        if (shot[48 + 16 * 8][444] != 0x000060 || shot[48 + 16 * 6][444] != 0x00FFFF || shot[48][444] != 0x0000FF) fail("menu absent de l'image");
        if (usb) kbd.press(0, {0x28}); else if (serial) send(13); else top.button2 = 1;
        for (long i = 0; top.running && i < 40000000; i++) clock_();
        top.button2 = 0; kbd.press(0, {});
        while (!top.running) clock_();
        if (getenv("ABIME")) {                              // fichier illisible : pas de cartouche, et le menu revient avec l'erreur
            if (top.cart_present) fail("cartouche incomplète acceptée");
            frame(); frame(); frame();
            picture("build/abime.ppm");
            bool red = false;
            for (int x = 40; x < 680; x++) for (int y = 0; y < 16; y++) red |= shot[48 + 16 * 27 + y][x] == 0xFF4040;
            if (shot[48 + 16 * 10][444] != 0x000060 || !red) fail("menu fermé malgré l'erreur");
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
    static bande_t band, saved;
    if (const char *w = getenv("BANDE")) {
        if (!squale_load_tape(ref.get(), w) || !bande_lit(&band, &ref->tape)) { printf("bande %s illisible\n", w); return 1; }
        if (getenv("RAPIDE")) { send(1); send('S'); send(1); }
        send(1); send('B'); send(band.n); send(band.n >> 8); send(band.n >> 16);
        for (size_t i = 0; i < band.n; i++) send(band.d[i]);
        while (!line.empty()) clock_();
        order({1, 'R'}); squale_reset(ref.get());           // les deux repartent ensemble
        while (!top.running) clock_();
    }
    if (const char *c = getenv("CHOIX")) {
        const char *d = getenv("DISQUE"), *e = getenv("DISQUE2"), *c2 = getenv("CHOIX2");
        if (!squale_load_disk(ref.get(), 0, d)) { printf("disquette %s illisible\n", d); return 1; }
        choose(0, atoi(c), 1);
        // le PC écrit au-delà des cases du second lecteur, puis relit, pendant que la carte SD remplit le premier
        drain(); speed(true);
        const int at = 1 << 20 | CASE * CASES, n = 4000;
        std::vector<uint8_t> sent;
        for (int v : {1, (int)'F', at, at >> 8, at >> 16, n, n >> 8}) send(v);
        for (int i = 0; i < n; i++) { sent.push_back((uint8_t)rand()); send(sent.back()); }
        drain();
        raw_want = n; raw.clear();
        for (int v : {1, (int)'G', at, at >> 8, at >> 16, n, n >> 8}) send(v);
        drain();
        if (!top.running || inside(0)) fail("lecture finie trop tôt pour juger du partage de la mémoire");
        for (long i = 0; (int)raw.size() < n && i < 4000000; i++) clock_();
        if (raw != sent) fail("mémoire partagée avec le PC");
        speed(false);
        for (long i = 0; top.running && i < 200000000; i++) clock_();
        if (top.running) fail("machine non relancée sur la disquette");
        while (!top.running) clock_();
        squale_reset(ref.get());
        same_disk(ref.get(), 0);
        if (!inside(0) || top.cart_present || !sd.error.empty()) fail("disquette non annoncée");
        // la phase des deux machines : la relance est refaite, comme par les autres essais
        order({1, 'R'}); squale_reset(ref.get());
        while (!top.running) clock_();
        if (c2) {                                           // la première continue d'être lue pendant ce temps
            if (!squale_load_disk(ref.get(), 1, e)) return 1;
            twin = ref.get();
            choose(1, atoi(c2), 0);
            for (int i = 0; i < 200 && !inside(1); i++) frame();
            twin = nullptr;
            if (!inside(1) || !top.running) fail("second lecteur");
            same_disk(ref.get(), 1);
        }
        if (!sd.error.empty()) fail(sd.error.c_str());
    } else if (const char *d = getenv("DISQUE")) {
        const char *e = getenv("DISQUE2");
        if (!insert(ref.get(), 0, d) || (e && !insert(ref.get(), 1, e))) { printf("disquette %s illisible\n", d); return 1; }
        order({1, 'R'}); squale_reset(ref.get());
        while (!top.running) clock_();
    }
    if (getenv("AUTRE") || getenv("MUET")) {
        auto tap = [](int m) { order({1, 'J', m, 0}); order({1, 'J', 0, 0}); };
        order({1, 'M'});
        if (getenv("AUTRE")) tap(8);                        // ROM, au-dessus de « Cartouche »
        else { for (int i = 0; i < 5; i++) tap(4); for (int i = 0; i < 10; i++) tap(2); tap(4); }     // volume, puis « Réinitialiser »
        drain(); send(13);
        for (long i = 0; top.running && i < 4000000; i++) clock_();
        if (top.running) fail("machine non relancée par le menu");
        while (!top.running) clock_();
        squale_reset(ref.get());
        peak = 0;
    }
    ref->recording = getenv("ENREGISTRE") != nullptr;
    const char *late = getenv("TARD"), *text = getenv("MODEM");
    int server = -1, peer = -1, credit = 32; size_t told = 0, seen = 0; int call = -1;
    std::string typed, typed_ref;                           // ce que chaque machine émet
    if (text) {
        sockaddr_in a{}; a.sin_family = AF_INET; a.sin_addr.s_addr = htonl(INADDR_LOOPBACK); socklen_t l = sizeof a;
        server = socket(AF_INET, SOCK_STREAM, 0);
        if (bind(server, (sockaddr *)&a, l) || listen(server, 1) || getsockname(server, (sockaddr *)&a, &l)) return 1;
        squale_plug_modem(ref.get(), modem_open(("127.0.0.1:" + std::to_string(ntohs(a.sin_port))).c_str()));
    }
    const char *paper = getenv("IMPRIME");
    if (paper && atoi(paper) < 0) {                          // déjà branchée quand la machine repart
        order({1, 'O'}); order({1, 'R'}); squale_reset(ref.get());
        while (!top.running) clock_();
    }
    if (paper) { remove("build/imprime.txt"); squale_plug_printer(ref.get(), printer_open(PRN_TEXT, "build/imprime.txt")); }
    for (int f = 0; f < count; f++) {
        if (paper && f == atoi(paper)) {
            for (auto [k, v] : mail) if (k == 'O') fail("imprimé sans que le PC écoute");
            send(1); send('O');
        }
        if (late && f == atoi(late)) {
            const char *a = strchr(late, ':') + 1, *z = strchr(a, '|');
            std::string s(a, z ? (size_t)(z - a) : strlen(a));
            for (char &c : s) { if (c == '/') c = '\r'; send((uint8_t)c); }
            squale_type(ref.get(), s.c_str());
            late = z ? z + 1 : nullptr;
        }
        if (text) {
            pollfd p{server, POLLIN, 0};
            if (peer < 0 && poll(&p, 1, 0) > 0) { peer = accept(server, nullptr, nullptr); if (write(peer, text, strlen(text)) < 0) return 1; }
            char b;
            while (peer >= 0 && recv(peer, &b, 1, MSG_DONTWAIT) == 1) typed_ref += b;
            for (; seen < mail.size(); seen++) {
                auto [k, v] = mail[seen];
                if (k == 'L' && v) { call = f; send(1); send('P'); send(1); }
                if (k == 'L' && !v) call = -1;
                if (k == 'A') credit++;
                if (k == 'T') typed += (char)(v & 127);
            }
            for (; call >= 0 && f > call + 25 && credit && told < strlen(text); told++, credit--) { send(1); send('D'); send(text[told]); }
        }
        if (f == 95 && !usb) for (const char *p = argv[2]; *p; p++) send(*p);
        if (f == 100 && *argv[2] && !usb) squale_type(ref.get(), argv[2]);
        if (usb && *argv[2]) {                              // mêmes touches aux mêmes images des deux côtés
            static const int late = getenv("DECALAGE") ? atoi(getenv("DECALAGE")) : -1;     // la carte en est à l'image f - 1 quand la touche part
            size_t n = strlen(argv[2]);
            auto at = [&](int g, bool &shift) -> char {     // Shift d'abord : le Squale démarre verrouillé ; puis une touche toutes les 8 images
                shift = g >= 80 && g < 85;
                return g >= 95 && (size_t)(g - 95) / 8 < n && (g - 95) % 8 < 4 ? argv[2][(g - 95) / 8] : 0;
            };
            bool s, z; char c = at(f, s), o = at(f - 1, z);
            if (c != o || s != z) { if (c) kbd.press(0, {hid(c)}); else kbd.press(s ? 2 : 0, {}); }
            c = at(f - late, s); o = at(f - late - 1, z);
            int r, b; bool x;
            if (o && o != c && key_lookup(o, &r, &b, &x)) key_set(ref.get(), r, b, false);
            if (c && o != c && key_lookup(c, &r, &b, &x)) key_set(ref.get(), r, b, true);
            if (s != z) { ref->mods = s ? K_SHIFT : 0; squale_inputs(ref.get()); }
        }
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
    if (!kbd.error.empty()) fail(kbd.error.c_str());
    if (usb && !top.usb_present) fail("clavier USB non reconnu");
    if (getenv("ENREGISTRE")) {
        tape_t t = {};
        std::vector<float> s(ref->rec.len);
        for (size_t i = 0; i < s.size(); i++) s[i] = ref->rec.data[i] / 32768.f;
        if (s.empty() || !tape_demod(&t, s.data(), s.size(), REC_RATE) || !bande_lit(&saved, &t)) fail("Phosquale n'a rien enregistré");
        std::vector<int> a, b; int open = 0, closed = 0;
        for (size_t i = 0; i < saved.n; ) { int k = saved.d[i], l = saved.d[i + 1] << 8 | saved.d[i + 2]; i += 3; if (k == 2) while (l--) a.push_back(saved.d[i++]); }
        for (auto [k, v] : mail) { if (k == 'W') b.push_back(v); if (k == 'R') (v ? open : closed)++; }
        printf("   enregistrés : %zu octets, Phosquale %zu\n", b.size(), a.size());
        if (a != b || open != 1 || closed != 1) fail("enregistrement différent");
    }
    if (paper) {
        squale_plug_printer(ref.get(), nullptr);
        std::string a, b; char last = 0;
        for (auto [k, v] : mail) if (k == 'O' && v) { if (v != 10 || last != 13) a += v == 13 ? '\n' : (char)v; last = (char)v; }
        if (FILE *g = fopen("build/imprime.txt", "rb")) { for (int c; (c = fgetc(g)) != EOF; ) b += (char)c; fclose(g); }
        printf("   imprimé : %zu caractères, Phosquale %zu\n", a.size(), b.size());
        if (a != b || a.empty()) fail("impression différente");
    }
    if (text) { printf("   émis par modem : « %s », Phosquale « %s »\n", typed.c_str(), typed_ref.c_str()); if (typed != typed_ref || typed.empty()) fail("émission du modem différente"); if (told != strlen(text)) fail("texte du modem incomplet"); }
    for (int d = 0; d < 2; d++) if (ref->fdc.disk[d]) check_disk(ref.get(), d);
    if (getenv("MUET") && peak > 1) fail("du son malgré un volume nul");
    if (border) fail("bordure ou doublement des points");
    if (argc > 4) if (FILE *f = fopen(argv[4], "wb")) { fprintf(f, "P6\n256 256\n255\n"); fwrite(rgb, 3, 65536, f); fclose(f); squale_screenshot(ref.get(), (std::string(argv[4]) + ".ref.ppm").c_str()); }
    bool lax = getenv("LARGE") != nullptr;                  // programmes animés : l'écart est donné, pas jugé
    printf("machine, %d images, touches « %s », cartouche %s : %d points différents, son %d, %ld rafraîchissements : %s\n", count, argv[2],
           cart ? cart : "aucune", diff, peak, sdram.refreshes, errors || (diff && !lax) ? "ÉCHEC" : diff ? "écart" : "OK");
    return errors || (diff && !lax);
}
