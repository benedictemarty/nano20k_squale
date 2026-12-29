// SPDX-License-Identifier: EUPL-1.2
// Carte SD en mode SPI : échantillonne au front montant, répond au front descendant. Contrôle le CRC de CMD0 et CMD8.
#pragma once
#include <cstdint>
#include <cstdio>
#include <deque>
#include <string>
#include <vector>
struct SdCard {
    FILE *f = nullptr;
    bool v1 = false, sdhc = true, badcrc = false;           // v1 : CMD8 inconnue, adresses en octets
    int slow = 3;                                           // nombre de refus de ACMD41
    std::deque<uint8_t> out;
    uint8_t in = 0, cur = 0xFF, cmd[6];
    int nb = 0, nc = 0, idle = 0, wake = 0, refused = 0;
    bool psck = false, pcs = true, app = false, ready = false, spi = false;
    long reads = 0;
    std::string error;
    int miso = 1;
    void open(const char *p) { f = fopen(p, "rb"); }
    static uint16_t crc16(const uint8_t *d, int n)
    {
        uint16_t c = 0;
        while (n--) { c ^= *d++ << 8; for (int i = 0; i < 8; i++) c = c & 0x8000 ? c << 1 ^ 0x1021 : c << 1; }
        return c;
    }
    void run()
    {
        int c = cmd[0] & 63;
        uint32_t a = cmd[1] << 24 | cmd[2] << 16 | cmd[3] << 8 | cmd[4];
        out.push_back(0xFF);                                // délai de réponse
        bool wasapp = app;
        app = false;
        if (c == 0) {
            if (wake < 74) { error = "moins de 74 coups d'horloge avant CMD0"; return; }
            if (cmd[5] != 0x95) error = "CRC de CMD0";
            spi = true; ready = false; refused = 0; out.push_back(1);
        } else if (!spi) out.clear();
        else if (c == 8) { if (v1) out.push_back(5); else { if (cmd[5] != 0x87) error = "CRC de CMD8"; for (int v : {1, 0, 0, 1, (int)cmd[4]}) out.push_back(v); } }
        else if (c == 55) { app = true; out.push_back(!ready); }
        else if (c == 41 && wasapp) {
            if (!v1 && !(a >> 30 & 1)) error = "ACMD41 sans HCS";
            ready = refused++ >= slow; out.push_back(!ready);
        } else if (c == 58) for (int v : {(int)!ready, sdhc ? 0xC0 : 0x80, 0xFF, 0x80, 0}) out.push_back(v);
        else if (c == 16) out.push_back(a == 512 ? 0 : 0x40);
        else if (c == 17 && ready) {
            uint8_t s[512] = {};
            if (!sdhc) { if (a & 511) error = "adresse non alignée"; a >>= 9; }
            fseek(f, (long)a * 512, SEEK_SET);
            if (fread(s, 1, 512, f) != 512) error = "lecture hors de la carte";
            reads++;
            out.push_back(0);
            for (int i = 0; i < 20; i++) out.push_back(0xFF);
            out.push_back(0xFE);
            out.insert(out.end(), s, s + 512);
            uint16_t k = crc16(s, 512) ^ (badcrc && reads > 3 ? 1 : 0);
            out.push_back(k >> 8); out.push_back(k);
        } else out.push_back(4);
    }
    void pins(bool cs, bool sck, bool mosi)
    {
        if (!f) return;
        if (cs) { if (sck && !psck) wake++; nb = nc = 0; miso = 1; cur = 0xFF; out.clear(); }
        else if (sck && !psck) {
            in = in << 1 | mosi;
            if (++nb == 8) {
                nb = 0;
                if (nc || (in & 0xC0) == 0x40) { cmd[nc++] = in; if (nc == 6) { nc = 0; out.clear(); run(); } }
                cur = 0xFF;
                if (!nc && !out.empty()) { cur = out.front(); out.pop_front(); }
            }
        } else if (!sck && psck) miso = cur >> (7 - nb) & 1;
        psck = sck; pcs = cs;
    }
};
