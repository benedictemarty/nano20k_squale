// SPDX-License-Identifier: EUPL-1.2
// Menu à l'écran, comparé point par point à un dessin fait comme dans src/ui/menu.c de Phosquale. Usage : tb VERSION MONITEUR1 MONITEUR2 [DOSSIER des captures]
#include "Vmenu.h"
#include "verilated.h"
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
extern "C" {
#include "font.h"
}
enum { BLACK, RED, GREEN, YELLOW, BLUE, MAGENTA, CYAN, WHITE, NAVY };
static const uint8_t pal[9][3] = {{0, 0, 0}, {255, 64, 64}, {0, 255, 0}, {255, 255, 0}, {0, 0, 255}, {255, 0, 255}, {0, 255, 255}, {255, 255, 255}, {0, 0, 96}};
static VerilatedContext ctx;
static Vmenu top{&ctx};
static uint8_t names[2048], seen[576][720];
static std::vector<std::string> shown;                       // noms attendus
static int bad;
static bool boxed, unboxed;
static int disk_ejects, boots;
static int scans, loads, ejects, picked, restarts, rewinds, turbos;
static void frame()
{
    static int h, v;
    static int ph, pv;
    boxed = unboxed = false;
    for (int n = 0; n < 864 * 624; n++) {
        top.h = h; top.v = v; top.frame = !h && v == 581;
        top.clk = 0; top.eval();
        uint8_t q = names[top.name_addr];
        top.clk = 1; top.eval();
        top.name_q = q; top.eval();
        scans += top.scan; loads += top.load; ejects += top.eject; disk_ejects += top.disk_eject; boots += top.load && top.boot; restarts += top.restart; rewinds += top.rewind; turbos += top.turbo; if (top.load) picked = top.index;
        top.up = top.down = top.left = top.right = top.ok = top.esc = top.toggle = top.failed = top.done = 0;
        if (ph < 720 && pv < 576) { seen[pv][ph] = top.color; (top.box ? boxed : unboxed) = true; }
        ph = h; pv = v;                                // la sortie suit de deux clk
        if (++h == 864) { h = 0; if (++v == 624) v = 0; }
    }
}
static uint8_t ch[30][80], fg[30][80], bg[30][80];
static void fill(int y, int x, int w, int f, int b) { for (; w--; x++) { ch[y][x] = ' '; fg[y][x] = f; bg[y][x] = b; } }
static void put(int y, int x, int f, int b, const std::string &s)
{
    for (size_t i = 0; i < s.size(); x++) {
        uint8_t c = s[i++];
        if (c >= 0xC0) c = (uint8_t)((c & 3) << 6 | (s[i++] & 0x3F));
        ch[y][x] = c; fg[y][x] = f; bg[y][x] = b;
    }
}
static void header(const std::string &version)
{
    for (int y = 0; y < 30; y++) fill(y, 0, 80, WHITE, y < 2 ? BLUE : BLACK);
    put(0, 3, WHITE, BLUE, "S Q U A L E");
    put(1, 3, YELLOW, BLUE, "Squale, Apollo 7");
    std::string r = "Tang Nano 20K   v" + version;
    put(1, 77 - (int)r.size(), CYAN, BLUE, r);
    for (int x = 0; x < 80; x++) { ch[2][x] = FONT_HLINE; fg[2][x] = CYAN; }
    fill(29, 0, 80, CYAN, NAVY);
}
static void frame_box(int y, int n, const std::string &title)
{
    for (int r = y; r < y + n; r++) { fill(r, 2, 76, CYAN, NAVY); ch[r][2] = ch[r][77] = FONT_VLINE; }
    for (int x = 3; x < 77; x++) ch[y][x] = ch[y + n - 1][x] = FONT_HLINE;
    ch[y][2] = FONT_TL; ch[y][77] = FONT_TR; ch[y + n - 1][2] = FONT_BL; ch[y + n - 1][77] = FONT_BR;
    put(y, 4, WHITE, NAVY, " " + title + " ");
}
static void compare(const char *what, const char *path);
static void look(const char *what, const std::string &version, int sel, const char *msg, bool wait, const char *path, int disk = 0)
{
    header(version);
    frame_box(4, 18, (disk ? "Choisir la disquette " + std::to_string(disk) + " (" : std::string("Choisir une cartouche (")) + std::to_string(shown.size()) + ")");
    for (int i = sel < 0 ? 0 : sel / 16 * 16, y = 5; y < 21; i++, y++) {
        if (i > (sel < 0 ? 0 : (int)shown.size())) break;
        int f = i == sel ? BLACK : i ? WHITE : YELLOW, b = i == sel ? CYAN : NAVY;
        fill(y, 3, 74, f, b);
        if (i == sel) ch[y][4] = FONT_TRI_R;
        put(y, 6, f, b, i ? shown[i - 1] : "Retirer");
        if (i) put(y, 58, f, b, "micro-SD");
    }
    if (shown.empty() && !msg) put(7, 6, CYAN, NAVY, disk ? "Aucun fichier .IMD sur la carte micro-SD." : "Aucun fichier .ROM ou .BIN sur la carte micro-SD.");
    if (msg) { int f = wait ? YELLOW : RED; put(27, 5, f, BLACK, msg); ch[27][3] = wait ? FONT_ELLIPSIS : FONT_CROSS; fg[27][3] = f; }
    put(29, 2, CYAN, NAVY, disk ? "Haut/Bas choisir   Entrée prendre   Droite sans relancer   Échap retour" : "Haut/Bas choisir   Entrée prendre   Échap retour   S2 suivant, tenu : prendre");
    compare(what, path);
}
static std::string rom[2];
static int glyphs(const std::string &s) { int n = 0; for (char c : s) n += (c & 0xC0) != 0x80; return n; }
static void row(int y, bool sel, const char *label, int color, const std::string &value, const std::string &note)
{
    int b = sel ? CYAN : NAVY;
    fill(y, 3, 74, BLACK, b);
    if (sel) ch[y][4] = FONT_TRI_R;
    put(y, 6, sel ? BLACK : YELLOW, b, label);
    put(y, 30, sel ? BLACK : color, b, value);
    put(y, 32 + glyphs(value), sel ? BLACK : CYAN, b, note);
}
/* écran principal, d'après l'état donné au module ; cur : 0 ROM, 1 cartouche, 2 magnétophone, 3 accéléré, 4 volume, 5 et 6 boutons, 7 et 8 disquettes */
static void home(const char *what, const std::string &version, int cur, int other, int volume, const char *path)
{
    header(version);
    frame_box(3, 4, "Machine");
    row(4, cur == 0, "ROM", GREEN, rom[other], "relance la machine");
    row(5, cur == 1, "Cartouche", top.cart ? GREEN : CYAN, top.cart ? "en place" : "- vide -", "relance la machine");
    frame_box(8, 7, "Cassette et disquettes");
    row(9, false, "Cassette", top.tape ? GREEN : CYAN, top.tape ? "en place" : "- vide -", "");
    row(10, cur == 2, "Magnétophone", top.playing ? GREEN : CYAN, top.playing ? "lecture" : "arrêt", "Entrée rembobine");
    row(11, cur == 3, "Lecture accélérée", top.fast ? GREEN : RED, top.fast ? "oui" : "non", "pendant un chargement");
    for (int d = 0; d < 2; d++) {
        bool in = top.present >> d & 1;
        row(12 + d, cur == 7 + d, d ? "Disquette 2" : "Disquette 1", in ? GREEN : CYAN, in ? "en place" : "- vide -",
            !in ? (d ? "" : "relance la machine") : top.modified >> d & 1 ? "modifiée, à sauver par le PC" : top.protect >> d & 1 ? "protégée" : d ? "" : "relance la machine");
    }
    frame_box(16, 4, "Son et modem");
    row(17, cur == 4, "Volume", volume ? GREEN : RED, std::to_string(volume * 10) + " %", "");
    row(18, false, "Modem", top.line_taken ? GREEN : CYAN, !top.line_taken ? "raccroché" : top.carrier ? "en ligne" : "en attente", top.line_taken && !top.carrier ? "squale.py clavier --modem" : "");
    fill(25, 2, 22, cur == 5 ? BLACK : WHITE, cur == 5 ? CYAN : NAVY); put(25, 4, cur == 5 ? BLACK : WHITE, cur == 5 ? CYAN : NAVY, "Réinitialiser");
    fill(25, 60, 18, cur == 6 ? BLACK : WHITE, cur == 6 ? CYAN : NAVY); put(25, 62, cur == 6 ? BLACK : WHITE, cur == 6 ? CYAN : NAVY, "Reprendre");
    put(29, 2, CYAN, NAVY, "Haut/Bas, S2 ligne   Gauche/Droite changer   Entrée, S2 tenu activer   Échap");
    compare(what, path);
}
static void compare(const char *what, const char *path)
{
    frame(); frame();
    long wrong = 0;
    FILE *f = path ? fopen((std::string(path) + "/menu-" + what + ".ppm").c_str(), "wb") : nullptr;
    if (f) fprintf(f, "P6\n720 576\n255\n");
    for (int y = 0; y < 576; y++) for (int x = 0; x < 720; x++) {
        int c = BLACK, a = x - 40, b = y - 48;
        if (a >= 0 && a < 640 && b >= 0 && b < 480) c = font8[ch[b / 16][a / 8]][(b & 15) >> 1] >> (a & 7) & 1 ? fg[b / 16][a / 8] : bg[b / 16][a / 8];
        wrong += seen[y][x] != c;
        if (f) fwrite(pal[seen[y][x] < 9 ? seen[y][x] : 0], 1, 3, f);
    }
    if (f) fclose(f);
    if (wrong || !boxed || unboxed) { bad++; printf("ÉCHEC, %s : %ld points d'écart\n", what, wrong); }
}
static void check(bool ok, const char *what) { if (!ok) { bad++; printf("ÉCHEC : %s\n", what); } }
static void files(int n)
{
    shown.clear(); memset(names, 0xEE, sizeof names);
    static const char *const ext[] = {"ROM", "BIN"};
    for (int i = 0; i < n; i++) {
        std::string b = std::string("INVASION").substr(0, 1 + i % 8);
        if (i > 9) b[b.size() - 1] = (char)('0' + i % 10);
        b += std::string(".") + ext[i & 1];
        if (i % 5 == 1) b = std::string("Un nom long, sur 32 caractères.ROM.xx").substr(0, 15 + (size_t)i * 18 / 61);     // jusqu'à 32 lettres
        if ((uint8_t)b.back() == 0xC3) b.pop_back();
        shown.push_back(b);
        int n8 = 0;
        for (size_t k = 0; k < b.size(); n8++) { uint8_t c = b[k++]; if (c >= 0xC0) c = (uint8_t)((c & 3) << 6 | (b[k++] & 0x3F)); names[i * 32 + n8] = c; }
        if (n8 > 32) { bad++; printf("nom d'essai trop long\n"); }
        if (n8 < 32) names[i * 32 + n8] = 0;                 // la suite garde des restes
    }
    top.count = n;
}
int main(int argc, char **argv)
{
    std::string ver = argc > 1 ? argv[1] : "";
    if (argc < 4) return 1;
    rom[0] = argv[2]; rom[1] = argv[3];
    const char *dir = argc > 4 ? argv[4] : nullptr;
    top.rst = 1; frame(); top.rst = 0; frame();
    check(!boxed && top.volume == 10 && !top.other_rom, "fermé au départ, son entier, premier moniteur");
    #define TAP(k) (top.k = 1, frame())
    TAP(toggle);
    check(!scans && top.opened, "ouverture");
    home("accueil", ver, 1, 0, 10, dir);
    top.cart = top.tape = top.playing = top.fast = 1; top.present = 3; top.modified = 1; top.protect = 2; top.line_taken = top.carrier = 1;
    TAP(down); home("rempli", ver, 2, 0, 10, dir);
    TAP(left); TAP(right); check(rewinds == 1, "gauche rembobine"); TAP(ok); check(rewinds == 2, "Entrée rembobine");
    top.carrier = 0; top.present = 2; top.protect = 0; top.modified = 0;
    TAP(down); home("ligne", ver, 3, 0, 10, dir); TAP(ok); TAP(right); check(turbos == 2, "lecture accélérée");
    top.cart = top.tape = top.playing = top.fast = 0; top.present = 0; top.line_taken = 0;
    TAP(down); home("disquette1", ver, 7, 0, 10, nullptr); TAP(down); home("disquette2", ver, 8, 0, 10, dir);
    TAP(down); home("volume", ver, 4, 0, 10, dir);
    for (int v = 9; v >= 0; v--) { TAP(left); check(top.volume == v, "volume baissé"); home("volume", ver, 4, 0, v, nullptr); }
    TAP(left); check(top.volume == 10, "0 puis 100 %"); TAP(right); check(top.volume == 0, "100 puis 0 %"); TAP(ok); check(top.volume == 1, "Entrée monte");
    TAP(down); home("boutons", ver, 5, 0, 1, nullptr); TAP(right); home("boutons", ver, 6, 0, 1, nullptr); TAP(left);
    TAP(down); home("ROM", ver, 0, 0, 1, nullptr); TAP(up); home("boutons", ver, 6, 0, 1, nullptr); TAP(up); home("volume", ver, 4, 0, 1, nullptr); TAP(up); home("disquette2", ver, 8, 0, 1, nullptr); TAP(down);
    TAP(down); TAP(ok); frame(); check(restarts == 1 && !top.opened && !boxed, "Réinitialiser relance et ferme");
    TAP(toggle); TAP(up); TAP(ok); frame(); check(restarts == 2 && top.other_rom && !top.opened, "second moniteur, machine relancée");
    TAP(toggle); home("moniteur", ver, 1, 1, 1, dir);
    top.error = 1; TAP(ok); frame(); check(scans == 1, "lecture de la carte à l'ouverture de la liste");
    look("sans-carte", ver, 0, "Pas de carte micro-SD", false, dir);
    top.error = 2; look("format", ver, 0, "Format inconnu : la carte doit être en FAT16 ou en FAT32", false, dir);
    top.error = 3; look("abime", ver, 0, "Fichier illisible ou abîmé", false, dir);
    top.error = 0; top.busy = 1; look("lecture", ver, -1, "Lecture de la carte micro-SD", true, dir);
    top.busy = 0; look("vide", ver, 0, nullptr, false, dir);
    files(9); look("neuf", ver, 0, nullptr, false, dir);
    top.down = 1; frame(); look("choix", ver, 1, nullptr, false, dir);
    for (int n : {10, 25, 39, 40, 59, 63}) { files(n); look("nombre", ver, 1, nullptr, false, nullptr); }
    for (int i = 2; i <= 63; i++) { top.down = 1; frame(); if (i == 15 || i == 16 || i == 40 || i == 63) look("page", ver, i, nullptr, false, dir); }
    top.down = 1; frame(); look("retour", ver, 0, nullptr, false, nullptr);
    top.up = 1; frame(); look("dernier", ver, 63, nullptr, false, nullptr);
    top.ok = 1; frame(); frame();
    check(loads == 1 && picked == 62 && !top.opened && !boxed, "cartouche choisie, menu fermé");
    top.failed = 1; frame();
    check(top.opened, "le menu revient avec l'erreur");
    TAP(esc); check(top.opened, "Échap revient à l'écran principal"); home("retour", ver, 1, 1, 1, nullptr);
    TAP(esc); check(!top.opened && !ejects, "Échap ferme sans rien changer");
    top.button = 1; for (int i = 0; i < 5; i++) frame();
    top.button = 0; frame(); frame(); check(top.opened, "S2 ouvre");
    top.button = 1; for (int i = 0; i < 40; i++) frame();
    top.button = 0; frame(); frame(); check(top.opened && scans == 2, "S2 tenu ouvre la liste"); look("S2", ver, 0, nullptr, false, nullptr);
    top.button = 1; for (int i = 0; i < 40; i++) frame();
    top.button = 0; frame(); check(ejects == 1 && !top.opened, "S2 tenu choisit : cartouche retirée");
    TAP(toggle);
    for (int i = 2; i <= 10; i++) { top.button = 1; for (int k = 0; k < 4; k++) frame(); top.button = 0; frame(); frame(); }
    home("S2", ver, 1, 1, 1, nullptr);                        // neuf lignes : le tour complet
    // disquettes : menu ouvert pendant la lecture, démarrage pour la première seulement
    TAP(esc); check(!top.opened, "Échap ferme");
    scans = loads = ejects = restarts = boots = 0;
    auto list = [&](int d) { TAP(toggle); for (int i = 0; i < 3 + d; i++) TAP(down); TAP(ok); frame(); };
    top.busy = 1; list(0); check(!scans && top.disks && !top.drive, "attend la fin d'une lecture"); look("attente", ver, -1, "Lecture de la carte micro-SD", true, nullptr, 1);
    top.busy = 0; frame(); check(scans == 1, "liste des disquettes demandée");
    files(0); look("sans-disquette", ver, 0, nullptr, false, dir, 1);
    files(12); TAP(down); look("disquette", ver, 1, nullptr, false, dir, 1);
    TAP(ok); check(loads == 1 && boots == 1 && picked == 0 && top.opened, "disquette 1 : chargée pour démarrer, menu ouvert");
    top.busy = 1; look("charge", ver, -1, "Lecture de la carte micro-SD", true, nullptr, 1);
    TAP(ok); TAP(down); check(loads == 1, "rien pendant la lecture");
    top.busy = 0; TAP(done); frame(); check(!top.opened, "disquette en place, menu fermé");
    list(0); TAP(down); TAP(right); check(loads == 2 && boots == 1, "Droite : sans relancer");
    top.error = 3; TAP(failed); look("disquette-abimee", ver, 1, "Fichier illisible ou abîmé", false, nullptr, 1);
    top.error = 0; TAP(esc); TAP(esc); TAP(failed); check(top.opened, "erreur montrée, menu fermé entre-temps"); TAP(esc); TAP(done); check(top.opened, "écran principal laissé ouvert"); TAP(esc);
    list(1); check(top.drive, "second lecteur"); files(7); TAP(down); look("disquette2", ver, 1, nullptr, false, dir, 2);
    TAP(ok); check(loads == 3 && boots == 1, "disquette 2 : ne démarre pas"); TAP(done);
    // ce que le Squale a écrit n'est pas perdu sans prévenir
    static const char lost[] = "Disquette modifiée, pas sauvée : recommencer pour perdre les changements";
    top.present = 3; top.modified = 2; list(0); TAP(down); TAP(ok); check(loads == 4, "l'autre lecteur est modifié : rien à demander"); TAP(done);
    top.modified = 1; list(0); TAP(down); TAP(ok); check(loads == 4 && top.opened, "disquette modifiée : prévient"); look("modifiee", ver, 1, lost, false, dir, 1);
    TAP(down); look("modifiee", ver, 2, nullptr, false, nullptr, 1); TAP(right); check(loads == 4, "prévient encore après un autre choix"); TAP(right); check(loads == 5 && boots == 2, "puis obéit"); TAP(done);
    list(0); TAP(ok); check(!disk_ejects, "retirer prévient aussi"); TAP(esc); TAP(ok); frame(); TAP(ok); check(!disk_ejects, "oublié en sortant de la liste"); TAP(ok);
    check(disk_ejects == 1 && !ejects && !restarts && !top.opened, "disquette retirée");
    top.present = top.modified = 0; files(3); TAP(toggle); TAP(ok); frame(); check(!top.disks, "retour aux cartouches"); look("cartouches", ver, 0, nullptr, false, nullptr); TAP(esc);
    for (int i = 0; i < 1010; i++) { top.h = 700; top.v = 0; top.frame = 1; top.clk = 0; top.eval(); top.clk = 1; top.eval(); }
    check(!top.opened, "fermé seul après 20 s");
    printf("menu à l'écran : %s\n", bad ? "ÉCHEC" : "OK, 0 point d'écart");
    return bad != 0;
}
