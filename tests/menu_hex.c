/* SPDX-License-Identifier: EUPL-1.2 */
/* menu_hex VERSION MONITEUR1 MONITEUR2 POLICE TEXTES : la police du menu de Phosquale et les lignes fixes de celui de la carte, un octet par ligne. */
#include "font.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
enum { COLS = 40, PIECES = 51 };
static uint8_t t[2048];
/* morceau n, ou deux qui se suivent à l'écran ; x : colonne de l'écran ; 0 dans la table : rien d'écrit */
static void put(int left, int right, int x, const char *s)   /* UTF-8, caractères de Latin-1 */
{
    for (const uint8_t *p = (const uint8_t *)s; *p; x++) {
        uint8_t c = *p++;
        if (c >= 0xC0) c = (uint8_t)((c & 3) << 6 | (*p++ & 0x3F));
        int n = x < COLS ? left : right;
        if (!n || x >= 2 * COLS || n >= PIECES) { fprintf(stderr, "texte trop long : %s\n", s); exit(1); }
        t[n * COLS + x % COLS] = c;
    }
}
static void line(int left, int right, const char *label, const char *value, int at, const char *note)
{
    put(left, right, 6, label); put(left, right, 30, value); put(left, right, at, note);
}
static int save(const char *path, const uint8_t *d)
{
    FILE *f = fopen(path, "w");
    if (!f) return 0;
    for (int i = 0; i < 2048; i++) fprintf(f, "%02x\n", d[i]);
    return !fclose(f);
}
int main(int argc, char **argv)
{
    char s[80];
    if (argc != 6) return 1;
    snprintf(s, sizeof s, "Tang Nano 20K   v%s", argv[1]);
    put(1, 0, 3, "S Q U A L E");
    put(2, 3, 3, "Squale, Apollo 7");
    put(2, 3, 2 * COLS - 3 - (int)strlen(s), s);
    put(4, 0, 4, " Machine ");
    put(5, 0, 4, " Cassette et disquettes ");
    put(6, 0, 4, " Son et modem ");
    put(7, 0, 4, " Choisir une cartouche (0) ");      /* chiffres posés par rtl/menu.v */
    put(8, 0, 4, " Choisir une cartouche (00) ");
    line(9, 11, "ROM", argv[2], 32 + (int)strlen(argv[2]), "relance la machine");
    line(10, 12, "ROM", argv[3], 32 + (int)strlen(argv[3]), "relance la machine");
    line(13, 15, "Cartouche", "- vide -", 40, "relance la machine");
    line(16, 0, "Cassette", "en place", 40, "");         /* valeur prise aussi par les autres lignes, comme « - vide - » */
    line(18, 20, "Magnétophone", "arrêt", 37, "Entrée rembobine");
    line(22, 24, "Lecture accélérée", "non", 35, "pendant un chargement");
    line(25, 21, "Disquette", "lecture", 39, "Entrée rembobine");        /* suite de la ligne du magnétophone */
    put(0, 27, 40, "protégée");
    put(0, 28, 40, "modifiée, à sauver par le PC");
    line(29, 24, "Volume", "oui", 35, "pendant un chargement");          /* suite de la lecture accélérée */
    line(30, 0, "Modem", "raccroché", 42, "");
    line(31, 33, "Modem", "en attente", 42, "squale.py clavier --modem");
    put(34, 0, 4, "Réinitialiser");
    put(34, 0, 30, "en ligne");                          /* celle du modem */
    put(0, 35, 62, "Reprendre");
    put(36, 37, 2, "Haut/Bas choisir   Entrée prendre   Échap retour   S2 suivant, tenu : prendre");
    put(14, 0, 4, " Choisir la disquette 1 (0) ");
    put(17, 0, 4, " Choisir la disquette 1 (00) ");
    put(19, 23, 2, "Haut/Bas choisir   Entrée prendre   Droite sans relancer   Échap retour");
    put(26, 32, 6, "Aucun fichier .IMD sur la carte micro-SD.");
    t[49 * COLS + 3] = FONT_CROSS;
    put(49, 50, 5, "Disquette modifiée, pas sauvée : recommencer pour perdre les changements");
    put(38, 0, 6, "Retirer");
    put(0, 39, 58, "micro-SD");
    put(40, 46, 6, "Aucun fichier .ROM ou .BIN sur la carte micro-SD.");
    t[41 * COLS + 3] = FONT_ELLIPSIS; put(41, 0, 5, "Lecture de la carte micro-SD");
    t[42 * COLS + 3] = t[43 * COLS + 3] = t[45 * COLS + 3] = FONT_CROSS;
    put(42, 0, 5, "Pas de carte micro-SD");
    put(43, 44, 5, "Format inconnu : la carte doit être en FAT16 ou en FAT32");
    put(45, 0, 5, "Fichier illisible ou abîmé");
    put(47, 48, 2, "Haut/Bas, S2 ligne   Gauche/Droite changer   Entrée, S2 tenu activer   Échap");
    return !(save(argv[4], &font8[0][0]) && save(argv[5], t));
}
