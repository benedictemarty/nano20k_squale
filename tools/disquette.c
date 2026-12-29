/* SPDX-License-Identifier: EUPL-1.2 */
/* Images .imd et .dsk vers les cases de la carte, et retour, avec le code de Phosquale (disk.c). */
#include "disquette.h"
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv)
{
    static uint8_t m[CASE * CASES];
    bool lire = argc == 4 && !strcmp(argv[1], "lire");
    if (argc != 4 || (!lire && strcmp(argv[1], "ecrire"))) { fprintf(stderr, "disquette lire IMAGE CASES | disquette ecrire CASES IMAGE\n"); return 1; }
    if (lire) {
        disk_t *d = disk_open(argv[2]);
        if (!d) { fprintf(stderr, "%s : image .imd ou .dsk attendue\n", argv[2]); return 1; }
        if (!vers_cases(d, m)) { fprintf(stderr, "%s : piste trop longue pour la carte\n", argv[2]); return 1; }
        FILE *f = fopen(argv[3], "wb");
        if (!f || fwrite(m, 1, sizeof m, f) != sizeof m || fclose(f)) { fprintf(stderr, "%s : écriture impossible\n", argv[3]); return 1; }
        int pistes = 0, secteurs = 0;
        for (int i = 0; i < CASES; i++) if (d->t[i / 2][i % 2]) { pistes++; secteurs += d->t[i / 2][i % 2]->count; }
        printf("%d pistes, %d secteurs\n", pistes, secteurs);
        disk_free(d);
        return 0;
    }
    FILE *f = fopen(argv[2], "rb");
    if (!f || fread(m, 1, sizeof m, f) != sizeof m) { fprintf(stderr, "%s : lecture impossible\n", argv[2]); return 1; }
    fclose(f);
    disk_t *d = de_cases(m);
    if (!d) { fprintf(stderr, "contenu incohérent\n"); return 1; }
    if (!disk_save(d, argv[3])) { fprintf(stderr, "%s : écriture impossible, ou disquette hors du format .dsk ; essayer .imd\n", argv[3]); return 1; }
    disk_free(d);
    return 0;
}
