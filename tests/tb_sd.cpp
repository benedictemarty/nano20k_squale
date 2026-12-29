// SPDX-License-Identifier: EUPL-1.2
// Lecture des cartouches sur carte SD : liste et contenu des fichiers, cartes de chaque sorte, défauts.
// Usage : tb DOSSIER
#include "Vsd_cart.h"
#include "sdmodel.h"
#include "verilated.h"
#include <cstring>
#include <fstream>
#include <iterator>
static int bad;
static void test(const std::string &dir, const char *img, const char *what, int kind, int want)
{
    VerilatedContext ctx;
    Vsd_cart top{&ctx};
    SdCard sd;
    std::string path = dir + "/" + img;
    if (kind >= 0) sd.open(path.c_str());
    sd.v1 = kind == 1; sd.sdhc = kind == 0 || kind == 3; sd.badcrc = kind == 3;
    std::vector<uint8_t> got;
    int before = bad;
    auto fail = [&](const std::string &m) { bad++; printf("ÉCHEC %s : %s\n", what, m.c_str()); };
    bool done = false, ok = false;
    auto clock_ = [&] {
        top.clk = 0; top.miso = sd.miso; top.eval();
        top.clk = 1; top.eval();
        sd.pins(top.cs_n, top.sck, top.mosi);
        if (top.we) { if (top.waddr != got.size()) fail("adresse"); got.push_back(top.wdata); }
        if (top.loaded) { done = true; ok = top.loaded_ok; }
    };
    top.rst = 1; clock_(); clock_(); top.rst = 0;
    auto scan = [&] { top.scan = 1; clock_(); top.scan = 0; long n = 0; do clock_(); while (top.busy && ++n < 40000000); if (top.busy) fail("jamais fini"); };
    scan();
    scan();                                                 // une seconde lecture donne la même liste
    if (top.error != want) fail("erreur " + std::to_string(top.error) + ", attendu " + std::to_string(want));
    int n = 0;
    std::ifstream list(path + ".txt");
    std::string l;
    if (!want) while (std::getline(list, l)) {
        std::string name = l.substr(0, 11), file = l.substr(12), seen;
        for (int i = 0; i < 11; i++) { top.name_addr = n << 4 | i; clock_(); seen += (char)top.name_q; }
        if (seen != name) fail("nom « " + seen + " », attendu « " + name + " »");
        got.clear(); done = false;
        top.index = n; top.load = 1; clock_(); top.load = 0;
        for (long k = 0; !done && k < 40000000; k++) clock_();
        if (file == "-") { if (!done || ok || top.error != 3) fail(name + " : chaîne coupée non signalée"); }
        else {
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
    printf("SD, %s : %d fichiers, %ld secteurs lus : %s\n", what, n, sd.reads, bad > before ? "ÉCHEC" : "OK");
}
int main(int argc, char **argv)
{
    std::string d = argc > 1 ? argv[1] : "build/sd";
    test(d, "fat16.img", "FAT16 sans partition, SDHC", 0, 0);
    test(d, "fat16.img", "FAT16, carte version 1", 1, 0);
    test(d, "fat32.img", "FAT32 avec partition, version 2 de 2 Go ou moins", 2, 0);
    test(d, "fat32_8.img", "FAT32, clusters de 4 Kio", 0, 0);
    test(d, "coupe.img", "chaîne de fichier coupée", 0, 0);
    test(d, "exfat.img", "exFAT", 0, 2);
    test(d, "fat16.img", "pas de carte", -1, 1);
    test(d, "fat32.img", "CRC faux", 3, 1);
    return bad != 0;
}
