// SPDX-License-Identifier: EUPL-1.2
// Ce que l'outil du PC fait d'un fichier .imd, pour juger rtl/imd.v.
#pragma once
extern "C" {
#include "disquette.h"
}
#include <cstdint>
#include <fstream>
#include <string>
#include <vector>
typedef std::vector<uint8_t> Bytes;
static std::string passing;                                 // fichier de passage

// une piste déborde de sa case ; f est déjà accepté par Phosquale. Décrite deux fois, l'outil du PC ne voit que la seconde ; la carte refuse dès la première
static bool overflows(const Bytes &f)
{
    size_t i = 0;
    while (f[i++] != 0x1A) { }
    while (i < f.size()) {
        int h = f[i + 2], count = f[i + 3], size = f[i + 4], total = PLACE;
        i += 5;
        if (!count) continue;
        i += (size_t)(count * (1 + (h >> 7) + (h >> 6 & 1)));
        const uint8_t *sizes = &f[0] + i;
        if (size == 0xFF) i += (size_t)(2 * count);
        for (int k = 0; k < count; k++) {
            int len = size == 0xFF ? sizes[2 * k] | sizes[2 * k + 1] << 8 : 128 << size, kind = f[i++];
            i += (size_t)(!kind ? 0 : kind & 1 ? len : 1);
            total += len;
        }
        if (total > CASE) return true;
    }
    return false;
}

// ce que l'outil du PC en fait ; faux : refusé
static bool reference(const Bytes &f, Bytes &m)
{
    if (f.size() < 5 || memcmp(f.data(), "IMD ", 4)) return false;      // Phosquale y verrait une .dsk
    std::ofstream(passing, std::ios::binary).write((const char *)f.data(), (long)f.size());
    disk_t *d = disk_open(passing.c_str());
    if (!d) return false;
    m.assign(CASE * CASES, 0);
    bool ok = vers_cases(d, m.data());
    disk_free(d);
    return ok && !overflows(f);
}

// seul compte ce que wd1770.v lit ; vide : pareils
static std::string differs(const Bytes &want, const Bytes &got)
{
    std::string why;
    disk_t *a = de_cases(want.data()), *b = de_cases(got.data());
    if (!a || !b || !disk_same(a, b)) why = "contenu différent";
    for (int i = 0; why.empty() && i < CASES; i++) {
        const uint8_t *p = &want[(size_t)(i * CASE)], *q = &got[(size_t)(i * CASE)];
        if ((p[1] ^ q[1]) & 0x80) why = "piste formatée à tort";
        if (p[1] & 0x80) for (int k = 0; k < p[0]; k++) if (memcmp(p + 8 * (k + 1), q + 8 * (k + 1), 6)) why = "description de secteur";
    }
    if (a) disk_free(a);
    if (b) disk_free(b);
    return why;
}
