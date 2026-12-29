/* SPDX-License-Identifier: EUPL-1.2 */
/* Signal démodulé vers blocs : 0 silence, 1 porteuse, 2 octets ; longueur sur 16 bits, poids fort d'abord ; durées en bits de 1 200 bauds. */
#pragma once
#include "tape.h"
enum { BANDE_MAX = (1 << 21) - 1 };
typedef struct { uint8_t d[BANDE_MAX]; size_t n, bloc, octets, fautes; bool plein; } bande_t;     /* bloc : début du bloc d'octets ouvert, 0 : aucun */

static void bande_met(bande_t *b, int v) { if (b->n < sizeof b->d) b->d[b->n++] = (uint8_t)v; else b->plein = true; }
static void bande_duree(bande_t *b, int genre, double bits)
{
    long n = (long)(bits + 0.5);
    b->bloc = 0;
    while (n > 0) { int k = n > 0xFFFF ? 0xFFFF : (int)n; bande_met(b, genre); bande_met(b, k >> 8); bande_met(b, k); n -= k; }
}
static void bande_octet(bande_t *b, int v)
{
    if (!b->bloc || (b->d[b->bloc] == 0xFF && b->d[b->bloc + 1] == 0xFF)) { bande_met(b, 2); b->bloc = b->n; bande_met(b, 0); bande_met(b, 0); }
    bande_met(b, v);
    if (!b->plein && ++b->d[b->bloc + 1] == 0) b->d[b->bloc]++;
    b->octets++;
}
static bool bande_lit(bande_t *b, const tape_t *t)
{
    const double bit = t->rate / 1200.0;
    double i = 0, fin = 0;                                  /* fin : de ce qui est déjà écrit */
    bool porteuse = false;
    b->n = b->bloc = b->octets = b->fautes = 0; b->plein = false;
#define ETAT(x) ((x) < t->len ? t->state[(uint32_t)(x)] : 0)
    for (; i < t->len; i++) {
        uint8_t s = ETAT(i);
        if (!(s & TAPE_CARRIER)) {
            if (porteuse) { if (i - fin > bit) bande_duree(b, 1, (i - fin) / bit); fin = i; porteuse = false; }
            continue;
        }
        if (!porteuse) { bande_duree(b, 0, b->n ? (i - fin) / bit : 0); fin = i; porteuse = true; }       /* le silence du début est retiré */
        if (s & TAPE_ONE || ETAT(i + bit / 2) & TAPE_ONE) continue;
        int v = 0;
        for (int k = 0; k < 8; k++) v |= (ETAT(i + bit * (1.5 + k)) & TAPE_ONE) << k;
        if (!(ETAT(i + bit * 9.5) & TAPE_ONE)) b->fautes++;
        if (i - fin > bit) bande_duree(b, 1, (i - fin) / bit);
        bande_octet(b, v);
        fin = i + 11 * bit;
        i += 9.5 * bit;
    }
    if (porteuse && i - fin > bit) bande_duree(b, 1, (i - fin) / bit);
#undef ETAT
    return b->octets && !b->plein;
}
