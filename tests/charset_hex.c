/* SPDX-License-Identifier: EUPL-1.2 */
/* Écrit les caractères de l'EF9365, un point par ligne : roms/charset_ef9365.rom, sinon les caractères de remplacement de Phosquale. */
#include "ef9365.h"
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv)
{
    ef9365_t *e = calloc(1, sizeof *e);
    FILE *f = argc > 1 ? fopen(argv[1], "rb") : NULL;
    if (!e) return 1;
    if (!f || fread(e->charset, 1, EF_CHARSET, f) != EF_CHARSET) {
        ef_builtin_charset(e);
        fputs("caractères d'origine absents : ceux de Phosquale les remplacent\n", stderr);
    }
    if (f) fclose(f);
    for (int i = 0; i < EF_CHARSET * 8; i++) puts(e->charset[i >> 3] & (0x80 >> (i & 7)) ? "1" : "0");
    free(e);
    return 0;
}
