// SPDX-License-Identifier: EUPL-1.2
// Lecture de la carte SD : liste, noms longs et contenu des cartouches, puis des disquettes, cartes de chaque sorte, défauts.
// Usage : tb DOSSIER [NUMÉRO de l'essai, sinon tous]
#include "Vsd_cart.h"
#include "sdmodel.h"
#include "imd_ref.h"
#include "verilated.h"
#include <cstring>
#include <fstream>
#include <iterator>
static int bad;
static void test(const std::string &dir, const char *img, const char *what, int kind, int want, bool disks = false)
{
    VerilatedContext ctx;
    Vsd_cart top{&ctx};
    SdCard sd;
    std::string path = dir + "/" + img;
    if (kind >= 0) sd.open(path.c_str());
    sd.v1 = kind == 1; sd.sdhc = kind == 0 || kind == 3; sd.badcrc = kind == 3;
    std::vector<uint8_t> got, mem(2 << 20, 0xA5);
    int wait = -1, starts = 0, drive = 0, refused = 0;
    int before = bad;
    auto fail = [&](const std::string &m) { bad++; printf("ÉCHEC %s : %s\n", what, m.c_str()); };
    bool done = false, ok = false;
    auto clock_ = [&] {
        top.clk = 0; top.miso = sd.miso; top.eval();
        top.clk = 1; top.eval();
        sd.pins(top.cs_n, top.sck, top.mosi);
        if (top.we) { if (top.waddr != got.size()) fail("adresse"); got.push_back(top.wdata); }
        if (top.loaded || top.disk_done) { if (done || (disks ? top.loaded : top.disk_done)) fail("fin de lecture en trop"); done = true; ok = top.loaded_ok; }
        starts += top.disk_start;
        top.mack = 0;
        if (top.mreq && wait < 0) wait = 1 + rand() % 60;       // comme le créneau du rafraîchissement
        else if (top.mreq && --wait == 0) { wait = -1; top.mack = 1; mem[top.maddr] = top.mdin; if ((int)(top.maddr >> 20) != drive) fail("mauvais lecteur"); }
        if (disks && top.halt) fail("machine arrêtée pour une disquette");
    };
    top.disks = disks;
    top.rst = 1; clock_(); clock_(); top.rst = 0;
    auto scan = [&] { top.scan = 1; clock_(); top.scan = 0; long n = 0; do clock_(); while (top.busy && ++n < 40000000); if (top.busy) fail("jamais fini"); };
    scan();
    scan();                                                 // une seconde lecture donne la même liste
    if (top.error != want) fail("erreur " + std::to_string(top.error) + ", attendu " + std::to_string(want));
    int n = 0;
    std::ifstream list(path + (disks ? ".imd.txt" : ".txt"));
    std::string l;
    if (!want) while (std::getline(list, l)) {
        size_t bar = l.rfind('|');
        std::string name = l.substr(0, bar), file = l.substr(bar + 1), seen;
        for (int i = 0; i < 32; i++) { top.name_addr = n << 5 | i; clock_(); if (!top.name_q) break; seen += (char)top.name_q; }
        if (seen != name) fail("nom « " + seen + " », attendu « " + name + " »");
        got.clear(); done = false; starts = 0; top.drive = drive = n & 1;
        top.index = n; top.load = 1; clock_(); top.load = 0;
        for (long k = 0; !done && k < 40000000; k++) clock_();
        if (file == "-") { if (!done || ok || top.error != 3) fail(name + " : chaîne coupée non signalée"); }
        else if (disks) {
            std::ifstream s(file, std::ios::binary);
            Bytes f((std::istreambuf_iterator<char>(s)), {}), m;
            bool w = reference(f, m);
            refused += !w;
            if (!done || starts != 1 || ok != w || top.error != (w ? 0 : 3)) fail(name + (w ? " : refusée" : " : acceptée"));
            else if (w) { std::string why = differs(m, Bytes(mem.begin() + (drive << 20), mem.begin() + (drive << 20) + CASE * CASES)); if (!why.empty()) fail(name + " : " + why); }
        } else {
            std::ifstream s(file, std::ios::binary);
            std::vector<uint8_t> v((std::istreambuf_iterator<char>(s)), {});
            if (!done || !ok || got != v || top.last != ((v.size() - 1) & 0xFFFF)) fail(name + " : contenu, " + std::to_string(got.size()) + " octets");
        }
        clock_();
        if (top.halt || top.busy) fail("machine restée arrêtée");
        n++;
    }
    if (!want && top.count != n) fail("nombre de fichiers : " + std::to_string(top.count) + ", attendu " + std::to_string(n));
    if (!want && !n) fail("liste vide");
    if (!sd.error.empty()) fail(sd.error);
    printf("SD, %s : %d %s, %d refusées, %ld secteurs lus : %s\n", what, n, disks ? "disquettes" : "cartouches", refused, sd.reads, bad > before ? "ÉCHEC" : "OK");
}
int main(int argc, char **argv)
{
    std::string d = argc > 1 ? argv[1] : "build/sd";
    int only = argc > 2 ? atoi(argv[2]) : 0, k = 0;
    passing = "build/tsd/essai" + std::to_string(only) + ".imd";
    auto T = [&](const char *img, const char *what, int kind, int want, bool disks = false) { if (++k == only || !only) test(d, img, what, kind, want, disks); };
    T("fat16.img", "FAT16 sans partition, SDHC", 0, 0);
    T("fat16.img", "FAT16, carte version 1", 1, 0);
    T("fat32.img", "FAT32 avec partition, version 2 de 2 Go ou moins", 2, 0);
    T("fat32_8.img", "FAT32, clusters de 4 Kio", 0, 0);
    T("coupe.img", "chaîne de fichier coupée, noms abîmés", 0, 0);
    T("exfat.img", "exFAT", 0, 2);
    T("fat16.img", "pas de carte", -1, 1);
    T("fat32.img", "CRC faux", 3, 1);
    T("fat16.img", "FAT16", 1, 0, true);
    T("fat32.img", "FAT32", 2, 0, true);
    T("fat32_8.img", "FAT32, clusters de 4 Kio", 0, 0, true);
    T("coupe.img", "chaîne de fichier coupée", 0, 0, true);
    return bad != 0;
}
