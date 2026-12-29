// SPDX-License-Identifier: EUPL-1.2
// Clavier USB basse vitesse, au niveau des fils : 8 périodes de 12 MHz par bit. Contrôle les CRC et les adresses envoyés par l'hôte.
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>
struct UsbKeyboard {
    bool dp = false, dm = true, driving = false, plugged = true;     // repos : D- tiré au niveau haut
    std::string error;
    uint8_t report[8] = {};
    int proto = 1, subclass = 1;                            // 1 : clavier ; 3 : manette
    long naks = 0, sent = 0, resets = 0;
    bool configured = false;

    void press(int mods, std::initializer_list<int> keys) { for (auto &b : report) b = 0; report[0] = mods; int i = 2; for (int k : keys) report[i++] = k; dirty = true; }
    void raw(std::initializer_list<int> v) { int i = 0; for (int b : v) report[i++] = b; dirty = true; }

    // une période de 12 MHz ; en, hp, hm : ce que pilote l'hôte
    void clock(bool en, bool hp, bool hm)
    {
        if (!plugged) { dp = dm = false; driving = false; address = 0; configured = false; return; }
        if (!tx.empty()) {
            if (delay) { delay--; return; }
            if (en) error = "les deux côtés parlent en même temps";
            driving = true;
            int l = tx[pos / 8]; dp = l & 1; dm = l >> 1;
            if (++pos == (int)tx.size() * 8) { tx.clear(); driving = false; dp = false; dm = true; }
            return;
        }
        dp = false; dm = true;
        if (!en) { se0 = 0; if (receiving) receiving = false; last = false; phase = 0; return; }
        if (!hp && !hm) {
            if (++se0 == 8 && receiving) { receiving = false; packet(); }
            if (se0 == 12000) { resets++; address = pending = 0; configured = false; toggle = 0; stage.clear(); }
            return;
        }
        se0 = 0;
        if (hp == hm) { error = "D+ et D- au même niveau"; return; }
        if (hp != last) phase = 0;
        if (!receiving && hp) { receiving = true; bits.clear(); ones = 0; prev = false; phase = 0; }
        last = hp;
        if (receiving && phase++ % 8 == 4) {
            bool b = hp == prev; prev = hp;
            if (ones == 6) { if (b) error = "bit de bourrage manquant"; ones = 0; }
            else { bits.push_back(b); ones = b ? ones + 1 : 0; }
        }
    }
private:
    std::vector<int> tx;
    std::vector<bool> bits;
    std::vector<uint8_t> stage;
    int pos = 0, delay = 0, se0 = 0, ones = 0, phase = 0, address = 0, pending = 0, toggle = 0, ep1 = 0, refuse = 0, waiting = 0, setup = 0;
    bool receiving = false, last = false, prev = false, dirty = false;
    static int crc16(const uint8_t *d, int n) { int c = 0xFFFF; while (n--) { c ^= *d++; for (int i = 0; i < 8; i++) c = c & 1 ? c >> 1 ^ 0xA001 : c >> 1; } return c ^ 0xFFFF; }
    static int crc5(int v) { int c = 31; for (int i = 0; i < 11; i++) { int b = (v >> i ^ c) & 1; c >>= 1; if (b) c ^= 0x14; } return c ^ 31; }
    void send(std::vector<uint8_t> v)
    {
        v.insert(v.begin(), 0x80);
        bool level = false; int run = 0;                    // niveau de D+
        pos = 0; delay = 56;                                // réponse 6 bits après la fin du paquet
        for (uint8_t o : v) for (int i = 0; i < 8; i++) {
            bool b = o >> i & 1;
            if (!b) level = !level;
            tx.push_back(level ? 1 : 2);
            run = b ? run + 1 : 0;
            if (run == 6) { level = !level; tx.push_back(level ? 1 : 2); run = 0; }
        }
        for (int l : {0, 0, 2}) tx.push_back(l);
    }
    void data(int t, const uint8_t *d, int n) { std::vector<uint8_t> v{(uint8_t)(t ? 0x4B : 0xC3)}; v.insert(v.end(), d, d + n); int c = crc16(d, n); v.push_back(c); v.push_back(c >> 8); send(v); }
    void packet()
    {
        std::vector<uint8_t> v(bits.size() / 8);
        for (size_t i = 0; i < v.size() * 8; i++) v[i / 8] |= bits[i] << i % 8;
        if (v.size() < 2 || v[0] != 0x80) { error = "SYNC"; return; }
        int pid = v[1];
        if (getenv("TRACE")) { printf("hôte :"); for (int o : v) printf(" %02X", o); printf("\n"); }
        if (((pid >> 4 ^ pid) & 15) != 15) { error = "PID"; return; }
        if (pid == 0x2D || pid == 0x69) {
            if (v.size() != 4) { error = "longueur de jeton"; return; }
            int f = v[2] | v[3] << 8, a = f & 127, e = f >> 7 & 15;
            if (crc5(f & 0x7FF) != f >> 11) error = "CRC5";
            if (a != address) { setup = 0; return; }
            if (pid == 0x2D) { setup = 1; return; }
            if (e == 0) {
                if (refuse) { refuse--; naks++; send({0x5A}); return; }
                int n = stage.size() > 8 ? 8 : stage.size();
                data(toggle, stage.data(), n); waiting = 1;
            } else if (!configured) error = "interrogé avant SET_CONFIGURATION";
            else if (!dirty) { naks++; send({0x5A}); }
            else { data(ep1, report, 8); waiting = 2; dirty = false; sent++; }
        } else if (pid == 0xC3 || pid == 0x4B) {
            if (!setup) return;
            setup = 0;
            if (v.size() != 12 || crc16(&v[2], 8) != (v[10] | v[11] << 8)) { error = "CRC16"; return; }
            const uint8_t *r = &v[2];
            stage.clear(); toggle = 1; refuse = 2;
            if (r[0] == 0x80 && r[1] == 6 && r[3] == 2) {
                stage = {9, 2, 34, 0, 1, 1, 0, 0xA0, 50, 9, 4, 0, 0, 1, 3, (uint8_t)subclass, (uint8_t)proto, 0, 9, 0x21, 0x10, 1, 0, 1, 0x22, 63, 0, 7, 5, 0x81, 3, 8, 0, 10};
                if (stage.size() > (size_t)(r[6] | r[7] << 8)) stage.resize(r[6] | r[7] << 8);
            } else if (r[0] == 0 && r[1] == 5) pending = r[2];
            else if (r[0] == 0 && r[1] == 9) { configured = r[2] == 1; ep1 = 0; }
            else error = "demande inconnue";
            send({0xD2});
        } else if (pid == 0xD2) {
            if (waiting == 1) { stage.erase(stage.begin(), stage.begin() + (stage.size() > 8 ? 8 : stage.size())); toggle ^= 1; if (pending) { address = pending; pending = 0; } }
            if (waiting == 2) ep1 ^= 1;
            waiting = 0;
        }
    }
};
