// SPDX-License-Identifier: EUPL-1.2
// ACIA 6850 contre celle de Phosquale : accès, réglages, trames et porteuse au hasard, comparés à chaque cycle.
#include "Vacia6850.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <random>
extern "C" {
#include "acia6850.h"
}
int main(int argc, char **argv)
{
    long cycles = argc > 1 ? atol(argv[1]) : 60000000;
    VerilatedContext ctx;
    Vacia6850 top{&ctx};
    std::mt19937 rng(7);
    acia6850_t ref = {};
    ref.dcd = true;
    acia_reset(&ref);
    top.dcd = 1; top.rxd = 1; top.rst = 1; top.clk = 0; top.eval(); top.clk = 1; top.eval(); top.rst = 0;
    long bad = 0, bytes = 0, faults = 0, over = 0, sent = 0, lines = 0;
    int frame = 0, left = 0, n = 0; double wait = 0, bit = 729.17;
    bool dcd = true, fast = true;
    for (long t = 0; t < cycles; t++) {
        // ligne de réception : trames de 10 à 12 bits, justes ou non, à la vitesse réglée à quelques pour cent près
        if (!left) { left = 10 + rng() % 3; frame = (rng() & 0x7FF) << 1 | (rng() % 8 ? 0xC00 : 0); bit = (ref.ctl & 3) == 2 ? 2916.7 : (ref.ctl & 3) == 1 ? 729.17 : 45.6; bit *= 0.97 + (rng() % 60) / 1000.0; wait = bit; if (rng() % 5 == 0) { frame = 0xFFF; } }
        bool rxd = frame & 1;
        if ((wait -= 1) <= 0) { wait += bit; frame >>= 1; left--; }
        if (rng() % 400000 == 0) dcd = !dcd;
        if (rng() % 300000 == 0) fast = !fast;
        int act = rng() % 400, v = rng() & 255;
        top.cs = 0;
        if (act < 4) {
            bool we = act < 2, rs = act & 1;
            if (we && !rs) { if (rng() % 300) we = false; else if (rng() % 3) v = (v & 0xFC) | 1; }
            top.cs = 1; top.we = we; top.rs = rs; top.din = v; top.eval();
            if (we) acia_write(&ref, rs, v);
            else {
                int a = top.dout, b = acia_read(&ref, rs);
                if (rs) bytes++; else { faults += (b & 0x50) != 0; over += (b & 0x20) != 0; lines += (b & 4) != 0; }
                if (a != b && ++bad <= 10) printf("cycle %ld, registre %d : %02X, attendu %02X (réglage %02X)\n", t, rs, a, b, ref.ctl);
            }
        }
        top.rxd = rxd; top.dcd = dcd; top.tx_fast = fast; top.en = 1;
        acia_run(&ref, 1, rxd, dcd, fast);
        top.clk = 0; top.eval(); top.clk = 1; top.eval();
        sent += top.sent;
        top.rs = 0; top.cs = 0; top.eval();
        if ((top.dout != acia_peek(&ref, 0) || top.txd != ref.txd || top.rts != acia_rts(&ref)) && ++bad <= 10)
            printf("cycle %ld : état %02X émission %d, attendu %02X %d (réglage %02X)\n", t, top.dout, top.txd, acia_peek(&ref, 0), ref.txd, ref.ctl);
    }
    printf("ACIA 6850 : %ld cycles, %ld octets lus, %ld émis, %ld trames fausses vues, %ld débordements, %ld pertes de porteuse, %ld écarts : %s\n", cycles, bytes, sent, faults, over, lines, bad, bad || !sent || !bytes ? "ÉCHEC" : "OK");
    return bad != 0;
}
