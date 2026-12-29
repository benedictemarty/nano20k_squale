// SPDX-License-Identifier: EUPL-1.2
// Codage TMDS : chaque octet se décode, et le nombre de 1 reste équilibré.
#include "Vtmds_encoder.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <random>
int main()
{
    VerilatedContext ctx;
    Vtmds_encoder top{&ctx};
    std::mt19937 rng(1);
    int bad = 0, sum = 0, worst = 0;
    auto clock_ = [&] { top.clk = 0; top.eval(); top.clk = 1; top.eval(); };
    static const int ctl[4] = {0x354, 0x0AB, 0x154, 0x2AB};
    for (int i = 0; i < 400000; i++) {
        if (i % 1000 < 4) { top.de = 0; top.c = i & 3; clock_(); bad += top.q != ctl[i & 3]; sum = 0; continue; }
        top.de = 1;
        int d = i / 1000 % 3 ? rng() & 255 : i / 1000 & 255;     // hasard, ou longues suites du même octet
        top.d = d; clock_();
        int q = top.q, m = q & 0x200 ? ~q & 255 : q & 255, out = m & 1;
        for (int k = 1; k < 8; k++) out |= ((m >> k ^ m >> (k - 1) ^ (q & 0x100 ? 0 : 1)) & 1) << k;
        bad += out != d;
        sum += 2 * __builtin_popcount(q) - 10;
        if (abs(sum) > worst) worst = abs(sum);
    }
    static const int terc[16] = {0x29C, 0x263, 0x2E4, 0x2E2, 0x171, 0x11E, 0x18E, 0x13C, 0x2CC, 0x139, 0x19C, 0x2C6, 0x28E, 0x271, 0x163, 0x2C3};
    top.de = 0; top.kind = 1;
    for (int i = 0; i < 16; i++) { top.aux = i; clock_(); bad += top.q != terc[i]; }
    if (worst > 10) bad++;
    printf("TMDS : écart maximal entre les 1 et les 0 : %d, %d erreurs : %s\n", worst, bad, bad ? "ÉCHEC" : "OK");
    return bad != 0;
}
