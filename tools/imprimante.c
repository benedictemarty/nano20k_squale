/* SPDX-License-Identifier: EUPL-1.2 */
/* Octets imprimés par le Squale, lus sur l'entrée, vers les pages de l'Epson de Phosquale : imprimante SORTIE.png donne SORTIE-001.png... */
#include "printer.h"
#include <poll.h>
#include <stdio.h>
#include <unistd.h>

const uint8_t open_rom[0x2000];             /* demandé par Phosquale, inutilisé ici */

int main(int argc, char **argv)
{
    if (argc != 2) { fprintf(stderr, "imprimante SORTIE.png < octets\n"); return 1; }
    printer_t *p = printer_open(PRN_EPSON, argv[1]);
    if (!p) return 1;
    for (;;) {
        struct pollfd e = {0, POLLIN, 0};
        if (!poll(&e, 1, 20)) { printer_frame(p); continue; }       /* une seconde sans rien : la page en cours est écrite */
        unsigned char b[256];
        ssize_t n = read(0, b, sizeof b);
        if (n <= 0) break;
        for (ssize_t i = 0; i < n; i++) printer_byte(p, b[i]);
    }
    printer_close(p);
    return 0;
}
