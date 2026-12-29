/* SPDX-License-Identifier: EUPL-1.2 */
/* Disquette de Phosquale vers les cases lues par rtl/wd1770.v, et retour. */
#pragma once
#include "disk.h"
#include <string.h>
enum { CASE = 6144, CASES = DISK_TRACKS * 2, PLACE = 264 };

static bool vers_cases(const disk_t *d, uint8_t *m)        /* faux : une piste a trop d'octets */
{
    memset(m, 0, (size_t)CASE * CASES);
    for (int i = 0; i < CASES; i++, m += CASE) {
        const track_t *t = d->t[i / 2][i % 2];
        int at = PLACE;
        if (!t) continue;
        m[0] = t->count;
        m[1] = (uint8_t)(0x80 | t->dd);
        for (int k = 0; k < t->count; k++) {
            const sector_t *s = &t->s[k];
            int n = 128 << s->n;
            if (at + n > CASE) return false;
            uint8_t id[6] = {s->c, s->h, s->r, (uint8_t)(s->n | s->deleted << 4 | s->bad << 5), (uint8_t)at, (uint8_t)(at >> 8)};
            memcpy(m + 8 * (k + 1), id, 6);
            memcpy(m + at, s->data, (size_t)n);
            at += n;
        }
    }
    return true;
}

static disk_t *de_cases(const uint8_t *m)                  /* NULL : contenu incohérent */
{
    disk_t *d = disk_blank();
    for (int i = 0; d && i < CASES; i++, m += CASE) {
        if (!(m[1] & 0x80)) continue;
        track_t *t = disk_track(d, i / 2, i % 2, m[1] & 1);
        if (!t || m[0] > TRACK_SECTORS) { disk_free(d); return NULL; }
        t->count = m[0];
        for (int k = 0; k < t->count; k++) {
            const uint8_t *p = m + 8 * (k + 1);
            int at = p[4] | p[5] << 8, n = 128 << (p[3] & 3);
            if (at < PLACE || at + n > CASE) { disk_free(d); return NULL; }
            t->s[k] = (sector_t){.c = p[0], .h = p[1], .r = p[2], .n = p[3] & 3, .deleted = p[3] >> 4 & 1, .bad = p[3] >> 5 & 1};
            memcpy(t->s[k].data, m + at, (size_t)n);
        }
    }
    return d;
}
