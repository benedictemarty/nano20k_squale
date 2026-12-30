; SPDX-License-Identifier: EUPL-1.2
; Cartouche d'essai : imprime trois lignes par le service 02 du moniteur, puis le dit à l'écran. Moins de 256 octets : le moniteur la charge seul.
        ORG $C100
        CLRA
        TFR A,DP
        LDS #$BF00
        LDX #papier
suite   LDA ,X+
        BEQ fini
        PSHS X
        SWI
        FCB $02                 ; imprime A
        PULS X
        BRA suite
fini    LDX #ecran
        SWI
        FCB $40
ici     BRA ici
papier  FCC "SQUALE D'APOLLO 7"
        FCB 13,10
        FCC "0123456789 abcdefghijklmnopqrstuvwxyz"
        FCB 13,10
        FCC "Fin de page."
        FCB 13,10,0
ecran   FCB $0C
        FCC "IMPRIME."
        FCB 4
fin
