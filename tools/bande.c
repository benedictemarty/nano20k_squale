/* SPDX-License-Identifier: EUPL-1.2 */
/* Cassette WAV vers les blocs lus par rtl/line.v : bande ENTREE.wav SORTIE.sqb. Démodulation de Phosquale (tape.c). */
#include "bande.h"
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv)
{
    static bande_t b;
    tape_t t = {0};
    if (argc != 3) { fprintf(stderr, "bande ENTREE.wav SORTIE.sqb\n"); return 1; }
    if (!tape_load(&t, argv[1])) { fprintf(stderr, "%s : WAV PCM de 8 ou 16 bits attendu\n", argv[1]); return 1; }
    if (!bande_lit(&b, &t)) { fprintf(stderr, "%s : aucun octet de cassette trouvé, ou bande trop longue\n", argv[1]); return 1; }
    FILE *f = fopen(argv[2], "wb");
    if (!f || fwrite(b.d, 1, b.n, f) != b.n || fclose(f)) { fprintf(stderr, "%s : écriture impossible\n", argv[2]); return 1; }
    printf("%zu octets, %.0f s", b.octets, (double)t.len / t.rate);
    if (b.fautes) printf(", %zu octets mal terminés", b.fautes);
    putchar('\n');
    return 0;
}
