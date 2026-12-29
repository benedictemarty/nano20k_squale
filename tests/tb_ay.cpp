// SPDX-License-Identifier: EUPL-1.2
// Le son de l'AY-3-8910 contre celui de Phosquale : registres au hasard, niveau comparé à chaque pas.
#include "Vay8910.h"
#include "verilated.h"
#include <cmath>
#include <cstdio>
#include <cstring>
#include <random>
extern "C" {
#include "ay8910.h"
}
int main()
{
    VerilatedContext ctx;
    Vay8910 top{&ctx};
    std::mt19937 rng(1);
    ay8910_t ref{};
    ay_reset(&ref);
    auto clock_ = [&] { top.clk = 0; top.eval(); top.clk = 1; top.eval(); };
    top.rst = 1; clock_(); top.rst = 0;
    // Phosquale part avec une sortie de bruit à 0 : premier tirage passé sans comparer
    for (int i = 0; i < 4; i++) { top.tick = 1; clock_(); top.tick = 0; clock_(); ay_tick(&ref); }
    long bad = 0, steps = 0;
    for (int round = 0; round < 3000; round++) {
        for (int i = 0; i < 6; i++) {
            int r = rng() % 16, v = rng();
            if (r < 6 && r & 1) v &= rng() & 1 ? 0 : 3;         // sons assez aigus pour bouger
            if (r == 12) v &= 1;
            if (r == 7 && i) continue;
            ref.addr = r; ay_write(&ref, v);
            top.wr = 1; top.a0 = 0; top.din = r; clock_();
            top.a0 = 1; top.din = v; clock_();
            top.wr = 0;
            top.ioa = ref.in[0] = rng(); top.iob = ref.in[1] = rng(); top.eval();
            if (top.dout != ay_read(&ref) && ++bad < 10) printf("ÉCHEC registre %d : %02X, attendu %02X\n", r, top.dout, ay_read(&ref));
        }
        for (int i = 0; i < 700; i++, steps++) {
            top.tick = 1; clock_(); top.tick = 0; clock_();
            double want = ay_tick(&ref) * 32766;
            if (fabs(want - top.sound) > 4 && ++bad < 10) printf("ÉCHEC pas %ld : %d, attendu %.0f\n", steps, top.sound, want);
        }
    }
    printf("AY-3-8910 : %ld pas, %ld écarts : %s\n", steps, bad, bad ? "ÉCHEC" : "OK");
    return bad != 0;
}
