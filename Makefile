# SPDX-License-Identifier: EUPL-1.2
# make | make tests | make demos DEMOS="cartouche.rom ..." | make prog | make flash
PHOSQUALE ?= ../Phosquale
OSS ?= $(HOME)/oss-cad-suite
P := $(abspath $(PHOSQUALE))
# moniteur : « origine » (SQMON V2R1) ou « libre » (SQLMON, de Phosquale)
MONITEUR ?= $(if $(wildcard $(P)/roms/sqmon_2r1.bin),origine,libre)
MONITOR_ROM ?= $(P)/$(if $(filter libre,$(MONITEUR)),rom/moniteur.bin,roms/sqmon_2r1.bin)
# second moniteur, à choisir dans le menu ; à défaut, le même
OTHER_ROM ?= $(if $(filter libre,$(MONITEUR)),$(or $(wildcard $(P)/roms/sqmon_2r1.bin),$(MONITOR_ROM)),$(P)/rom/moniteur.bin)
nom = $(if $(findstring sqmon_2r1,$(1)),SQMON V2R1,$(or $(shell grep -ohm1 'SQLMON [0-9.]*[0-9]' $(P)/src/config.c),SQLMON))
CHARSET_ROM ?= $(P)/roms/charset_ef9365.rom

USB      := third_party/usb_hid_host/usb_hid_host.v
VLT      := third_party/usb_hid_host/verilator.vlt
CORE_RTL := $(addprefix rtl/,ef9365.v squale_video.v pia6821.v ay8910.v squale_board.v cpu6809.v sdram32.v keymap.v uart_rx.v serial_link.v \
            video_out.v i2s_out.v sd_reader.v imd.v sd_cart.v menu.v acia6850.v wd1770.v line.v uplink.v usb_input.v usb_hid_host_rom.v squale_core.v) $(USB)
TOP_RTL  := $(CORE_RTL) rtl/tmds_encoder.v rtl/hdmi_tx.v rtl/top_nano20k.v
PSRC  := machine.c bootrom.c cpu/m6809.c video/ef9365.c audio/ay8910.c io/pia6821.c io/keyboard.c io/acia6850.c io/wd1770.c \
         io/modem.c io/printer.c io/png.c storage/tape.c storage/disk.c
# selon la version de Phosquale : fichiers ajoutés depuis, dont sa carte Wi-Fi en option, jamais branchée ici
PSRC  += $(patsubst $(P)/src/%,%,$(wildcard $(addprefix $(P)/src/,systeme.c io/net.c io/wifi.c io/picowifi/pont.c io/picowifi/at_modem.c)))
# caractères libres, depuis Phosquale 0.37.0
LIBRES := $(if $(wildcard $(P)/rom/caracteres.txt),build/core/libres.o)
PCORE := $(patsubst %.c,build/core/%.o,$(PSRC)) $(LIBRES)
CFLAGS := -O2 -std=c11 -D_DEFAULT_SOURCE -I$(P)/include
VERI  := verilator --cc --exe --build -j 0 -O3 -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-CASEOVERLAP -Wno-BLKSEQ
CXXF  := -std=c++17 -O2 -I$(P)/include
BAUD  := 8
VERSION := $(shell tail -1 VERSION_TRACKING | cut -d" " -f1)
MENU_HEX := build/font.hex build/menu.hex
FAST  := 10

DEVICE := GW2AR-LV18QN88C8/I7
FAMILY := GW2A-18C
export PATH := $(PATH):$(OSS)/bin

.PHONY: all tests lint test-cpu test-ef test-ay test-acia test-wd test-imd test-menu test-tmds test-hdmi test-sd test-usb test-outil test-machine test-animes test-disquettes demos prog flash clean FORCE
all: build/nano20k_squale.fs build/bande build/disquette build/imprimante

build/core/%.o: $(P)/src/%.c $(wildcard $(P)/include/*.h)
	@mkdir -p $(@D)
	$(CC) $(CFLAGS) -c -o $@ $<
$(P)/rom/charset_libre.rom: $(P)/rom/caracteres.txt
	$(MAKE) -C $(P) rom/charset_libre.rom
build/core/libres.o: $(P)/rom/charset_libre.rom $(P)/include/ef9365.h
	@mkdir -p $(@D)
	{ echo '#include "ef9365.h"'; echo 'const uint8_t open_charset[EF_CHARSET] = {'; xxd -i < $<; echo '};'; } > build/libres.c
	$(CC) $(CFLAGS) -c -o $@ build/libres.c
# le moniteur libre n'est pas dans le dépôt de Phosquale : assemblé s'il manque ou s'il est plus vieux que ses sources
$(P)/rom/moniteur.bin: $(wildcard $(P)/rom/*.asm $(P)/rom/*.inc)
	$(MAKE) -C $(P) rom/moniteur.bin
build/moniteur.choix: FORCE
	@mkdir -p build
	@echo '$(MONITOR_ROM) $(OTHER_ROM) $(wildcard $(CHARSET_ROM))' | cmp -s - $@ || echo '$(MONITOR_ROM) $(OTHER_ROM) $(wildcard $(CHARSET_ROM))' > $@
build/monitor.hex: $(MONITOR_ROM) $(OTHER_ROM) build/moniteur.choix
	@for f in $(MONITOR_ROM) $(OTHER_ROM); do test $$(stat -c %s $$f) = 8192 || { echo "$$f : 8192 octets attendus"; exit 1; }; done
	cat $(MONITOR_ROM) $(OTHER_ROM) | xxd -c1 -p > $@
build/charset.hex: tests/charset_hex.c build/core/video/ef9365.o $(LIBRES) $(wildcard $(CHARSET_ROM)) build/moniteur.choix
	@mkdir -p build
	$(CC) $(CFLAGS) -o build/charset_hex tests/charset_hex.c build/core/video/ef9365.o $(LIBRES)
	build/charset_hex $(CHARSET_ROM) > $@

build/font.hex: tests/menu_hex.c $(P)/include/font.h VERSION_TRACKING $(MONITOR_ROM) $(OTHER_ROM) build/moniteur.choix
	@mkdir -p build
	$(CC) $(CFLAGS) -o build/menu_hex tests/menu_hex.c
	build/menu_hex $(VERSION) '$(call nom,$(MONITOR_ROM))' '$(call nom,$(OTHER_ROM))' build/font.hex build/menu.hex
build/menu.hex: build/font.hex

lint: build/charset.hex build/monitor.hex $(MENU_HEX)
	verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-CASEOVERLAP -Wno-BLKSEQ --top-module squale_core $(VLT) $(CORE_RTL)
	verilator --lint-only -Wall -Wno-UNUSEDSIGNAL --top-module hdmi_tx rtl/hdmi_tx.v rtl/tmds_encoder.v

build/cpu/tb: tests/tb_cpu.cpp rtl/cpu6809.v build/core/cpu/m6809.o
	@rm -f $@
	$(VERI) --top-module cpu6809 --Mdir build/cpu -CFLAGS "$(CXXF)" -o tb rtl/cpu6809.v $(CURDIR)/tests/tb_cpu.cpp $(CURDIR)/build/core/cpu/m6809.o
build/ef/tb: tests/tb_ef9365.cpp rtl/ef9365.v rtl/squale_video.v build/core/video/ef9365.o $(LIBRES) build/charset.hex
	@rm -f $@
	$(VERI) --top-module squale_video --Mdir build/ef -CFLAGS '$(CXXF) -DCHARSET_ROM=\"$(CHARSET_ROM)\"' -o tb rtl/ef9365.v rtl/squale_video.v $(CURDIR)/tests/tb_ef9365.cpp $(abspath $(filter %.o,$^))
build/ay/tb: tests/tb_ay.cpp rtl/ay8910.v build/core/audio/ay8910.o
	@rm -f $@
	$(VERI) --top-module ay8910 --Mdir build/ay -CFLAGS "$(CXXF)" -o tb rtl/ay8910.v $(CURDIR)/tests/tb_ay.cpp $(CURDIR)/build/core/audio/ay8910.o
build/acia/tb: tests/tb_acia.cpp rtl/acia6850.v build/core/io/acia6850.o
	@rm -f $@
	$(VERI) --top-module acia6850 --Mdir build/acia -CFLAGS "$(CXXF)" -o tb rtl/acia6850.v $(CURDIR)/tests/tb_acia.cpp $(CURDIR)/build/core/io/acia6850.o
build/wd/tb: tests/tb_wd1770.cpp tools/disquette.h rtl/wd1770.v build/core/io/wd1770.o build/core/storage/disk.o $(filter %/systeme.o,$(PCORE))
	@rm -f $@
	$(VERI) --public-flat-rw --top-module wd1770 --Mdir build/wd -CFLAGS "$(CXXF) -I$(CURDIR)/tools" -o tb rtl/wd1770.v $(CURDIR)/tests/tb_wd1770.cpp $(abspath $(filter %.o,$^))
build/imd/tb: tests/tb_imd.cpp tests/imd_ref.h tools/disquette.h rtl/imd.v build/core/storage/disk.o $(filter %/systeme.o,$(PCORE))
	@rm -f $@
	$(VERI) --top-module imd --Mdir build/imd -CFLAGS "$(CXXF) -I$(CURDIR)/tools" -o tb rtl/imd.v $(CURDIR)/tests/tb_imd.cpp $(abspath $(filter %.o,$^))
build/menu/tb: tests/tb_menu.cpp rtl/menu.v $(MENU_HEX)
	@rm -f $@
	$(VERI) --top-module menu --Mdir build/menu -CFLAGS "$(CXXF)" -o tb rtl/menu.v $(CURDIR)/tests/tb_menu.cpp
build/tmds/tb: tests/tb_tmds.cpp rtl/tmds_encoder.v
	@rm -f $@
	$(VERI) --top-module tmds_encoder --Mdir build/tmds -CFLAGS "$(CXXF)" -o tb rtl/tmds_encoder.v $(CURDIR)/tests/tb_tmds.cpp
build/hdmi/tb: tests/tb_hdmi.cpp rtl/hdmi_tx.v rtl/tmds_encoder.v
	@rm -f $@
	$(VERI) --public-flat-rw --top-module hdmi_tx --Mdir build/hdmi -CFLAGS "$(CXXF)" -o tb rtl/hdmi_tx.v rtl/tmds_encoder.v $(CURDIR)/tests/tb_hdmi.cpp
IMD := $(wildcard $(addprefix $(P)/,disquettes/invasion.imd build/dos/systeme.imd ../sqbagman/build/sqbagman.imd ../TheHead/build/hivernage-fr-squale.imd))
build/sd/fait: tests/images_sd.py $(wildcard $(P)/cartouches/invasion.rom)
	@rm -rf build/sd && mkdir -p build/sd
	python3 tests/images_sd.py build/sd $(wildcard $(P)/cartouches/invasion.rom) $(IMD)
	@touch $@
build/tsd/tb: tests/tb_sd.cpp tests/sdmodel.h tests/imd_ref.h tools/disquette.h rtl/sd_reader.v rtl/imd.v rtl/sd_cart.v build/core/storage/disk.o $(filter %/systeme.o,$(PCORE))
	@rm -f $@
	$(VERI) --top-module sd_cart -GSECOND=2700000 --Mdir build/tsd -CFLAGS "$(CXXF) -I$(CURDIR)/tests -I$(CURDIR)/tools" -o tb rtl/sd_reader.v rtl/imd.v rtl/sd_cart.v $(CURDIR)/tests/tb_sd.cpp $(abspath $(filter %.o,$^))
build/bande: tools/bande.c tools/bande.h build/core/storage/tape.o
	$(CC) $(CFLAGS) -Itools -o $@ tools/bande.c build/core/storage/tape.o -lm
build/disquette: tools/disquette.c tools/disquette.h build/core/storage/disk.o $(filter %/systeme.o,$(PCORE))
	$(CC) $(CFLAGS) -Itools -o $@ $(filter %.c %.o,$^)
build/imprimante: tools/imprimante.c $(PCORE)
	$(CC) $(CFLAGS) -o $@ $(filter %.c %.o,$^) -lm -lpthread
$(P)/build/dos/asmram:
	$(MAKE) -C $(P) build/dos/asmram
build/imprime.rom: tests/imprime.asm $(P)/build/dos/asmram
	$(P)/build/dos/asmram $< $@ -r C100 C1FF -z imprime C100 C1FF
build/bref.wav: $(P)/tools/cassette.c build/core/storage/tape.o
	$(CC) $(CFLAGS) -o build/cassette $(P)/tools/cassette.c build/core/storage/tape.o -lm
	python3 -c "open('build/bref.bin','wb').write(bytes(i*7&255 for i in range(128)))"
	build/cassette creer $@ -l 2000 build/bref.bin@2000 build/bref.bin@3000
build/usb/tb: tests/tb_usb.cpp tests/usbmodel.h rtl/usb_input.v rtl/usb_hid_host_rom.v $(USB) $(PCORE)
	@rm -f $@
	$(VERI) --top-module usb_input --pins-inout-enables --Mdir build/usb -CFLAGS "$(CXXF) -I$(CURDIR)/tests" -LDFLAGS "-lm" \
	  -o tb $(VLT) rtl/usb_input.v rtl/usb_hid_host_rom.v $(USB) $(CURDIR)/tests/tb_usb.cpp $(abspath $(PCORE))
build/machine/tb: tools/bande.h tools/disquette.h tests/usbmodel.h tests/sdmodel.h tests/tb_core.cpp $(CORE_RTL) $(PCORE) build/charset.hex build/monitor.hex $(MENU_HEX)
	@rm -f $@
	$(VERI) --top-module squale_core -GBAUD_DIV=$(BAUD) -GFAST_DIV=$(FAST) --pins-inout-enables --Mdir build/machine \
	  -CFLAGS '$(CXXF) -I$(CURDIR)/tests -DBAUD=$(BAUD) -DFAST=$(FAST) -DMONITOR=\"$(MONITOR_ROM)\" -DOTHER_ROM=\"$(OTHER_ROM)\" -DCHARSET_ROM=\"$(CHARSET_ROM)\"' -LDFLAGS "-lm" \
	  -o tb $(VLT) $(CORE_RTL) $(CURDIR)/tests/tb_core.cpp $(abspath $(PCORE))

test-cpu: build/cpu/tb
	build/cpu/tb 3000000
test-ef: build/ef/tb
	build/ef/tb
test-ay: build/ay/tb
	build/ay/tb
test-acia: build/acia/tb
	build/acia/tb
test-wd: build/wd/tb
	build/wd/tb
# quatre parts à la fois ; la première a aussi les vraies images
test-imd: build/imd/tb
	@printf '%s\n' '1 $(IMD)' 2 3 4 | xargs -P 4 -L 1 build/imd/tb 1500
test-menu: build/menu/tb
	build/menu/tb $(VERSION) '$(call nom,$(MONITOR_ROM))' '$(call nom,$(OTHER_ROM))' build/menu
	@mkdir -p build/menu/inverse/build
	build/menu_hex $(VERSION) 'SQLMON 2026.6' 'SQMON V2R1' build/menu/inverse/build/font.hex build/menu/inverse/build/menu.hex
	cd build/menu/inverse && ../tb $(VERSION) 'SQLMON 2026.6' 'SQMON V2R1'
test-tmds: build/tmds/tb
	build/tmds/tb
test-hdmi: build/hdmi/tb
	build/hdmi/tb
test-sd: build/tsd/tb build/sd/fait
	@seq 12 | xargs -P 5 -I{} build/tsd/tb build/sd {}
test-usb: build/usb/tb
	build/usb/tb
test-outil: build/bande build/disquette build/imprimante
	python3 tests/test_outil.py
test-machine: build/bref.wav build/imprime.rom build/machine/tb build/sd/fait
	build/machine/tb 200 ""
	SD=build/sd/coupe.img ABIME=1 build/machine/tb 1 ""
	build/machine/tb 500 mf100
	USB=1 build/machine/tb 500 mf100
	BANDE=build/bref.wav TARD=600:m2000 build/machine/tb 780 c
	BANDE=build/bref.wav RAPIDE=1 TARD=600:m3000 build/machine/tb 780 c
	AUTRE=1 build/machine/tb 400 ""
	@if [ -f $(P)/cartouches/invasion.rom ]; then MUET=1 build/machine/tb 400 1 $(P)/cartouches/invasion.rom; fi
	IMPRIME=0 build/machine/tb 450 "" build/imprime.rom
	IMPRIME=300 build/machine/tb 450 "" build/imprime.rom
	IMPRIME=-1 build/machine/tb 450 "" build/imprime.rom
	IMPRIME=0 AUTRE=1 build/machine/tb 450 "" build/imprime.rom
	ENREGISTRE=1 build/machine/tb 700 sf100f130f100
	@if [ -f $(P)/cartouches/terminal.rom ]; then MODEM="BONJOUR LE SQUALE" TARD=400:salut build/machine/tb 700 n $(P)/cartouches/terminal.rom; else echo "terminal.rom absente, essai du modem sauté"; fi
	@f=$(abspath $(P)/../sqminitel/build/sqminitel.rom); if [ -f $$f ]; then MODEM="BONJOUR LE SQUALE" TARD=450:salut build/machine/tb 800 1 $$f; else echo "$$f absente, essai sauté"; fi
	@if [ -f $(P)/cartouches/invasion.rom ]; then for v in build/machine/tb 'env SD=build/sd/fat32.img build/machine/tb' 'env SD=build/sd/fat16.img SERIE=1 build/machine/tb' 'env SD=build/sd/fat32.img USB=1 build/machine/tb'; do \
	  $$v 400 1 $(P)/cartouches/invasion.rom || exit 1; done; else echo "invasion.rom absente, essai de cartouche sauté"; fi
# programmes animés, image prise en plein mouvement ; les deux exemples se font par « make exemples » dans Phosquale
ANIMES := $(abspath $(P)/../SqPoker/poker.rom) $(P)/build/exemples/flotte.rom $(P)/build/exemples/vitrine.rom $(addprefix $(P)/roms/,squale_intro.rom squale_technical_demo.rom vccc2025.rom)
test-animes: build/machine/tb
	@for f in $(filter-out $(wildcard $(ANIMES)),$(ANIMES)); do echo "$$f absente, essai sauté"; done
	@printf '%s\n' $(wildcard $(ANIMES)) | xargs -r -P 5 -I{} build/machine/tb 600 "" {}
# copies : les images de Phosquale ne sont jamais ouvertes en écriture
test-disquettes: build/machine/tb build/sd/fait
	@for f in disquettes/invasion.imd build/dos/systeme.imd; do if [ -f $(P)/$$f ]; then cp -f $(P)/$$f build/essai-$$(basename $$f) && chmod u+w build/essai-$$(basename $$f); fi; done
	@if [ -f build/essai-invasion.imd ]; then DISQUE=build/essai-invasion.imd build/machine/tb 750 ""; else echo "invasion.imd absente, essai sauté"; fi
	@if [ -f build/essai-systeme.imd ]; then DISQUE=build/essai-systeme.imd DISQUE2=build/essai-systeme.imd TARD="440:/|560:build 1.essai/|900:abc/|1020:#/" \
	  build/machine/tb 1350 ""; else echo "SQDOS absent, essai sauté"; fi
	@set -- $$(iconv -f latin1 -t utf8 build/sd/fat32_8.img.imd.txt | awk -F'|' '$$1 == "invasion.imd" || $$1 == "systeme.imd" { print NR, $$2 }'); \
	  if [ $$# = 4 ]; then cp -f $$2 build/essai-sd1.imd; cp -f $$4 build/essai-sd2.imd; chmod u+w build/essai-sd?.imd; export SD=build/sd/fat32_8.img; \
	  CHOIX=$$1 DISQUE=build/essai-sd1.imd CHOIX2=$$3 DISQUE2=build/essai-sd2.imd build/machine/tb 750 "" && \
	  CHOIX=$$3 DISQUE=build/essai-sd2.imd CHOIX2=$$3 DISQUE2=build/essai-sd2.imd TARD="440:/|560:build 1.essai/|900:abc/|1020:#/" build/machine/tb 1350 ""; \
	  else echo "disquettes absentes, essai sur micro-SD sauté"; fi
tests: lint test-cpu test-ef test-ay test-acia test-wd test-imd test-menu test-tmds test-hdmi test-sd test-usb test-outil test-machine test-animes test-disquettes
# programmes animés : l'écart avec Phosquale est affiché, sans verdict
demos: build/machine/tb
	@for d in $(DEMOS); do LARGE=1 build/machine/tb $(or $(FRAMES),600) "$(KEYS)" "$$d" build/$$(basename "$$d").ppm || exit 1; done

build/nano20k_squale.json: $(TOP_RTL) build/charset.hex build/monitor.hex $(MENU_HEX)
	$(OSS)/bin/yosys -q -l build/yosys.log -p "read_verilog -sv $(TOP_RTL); synth_gowin -top top_nano20k -json $@; tee -o build/stat.txt stat"
build/pnr.json: build/nano20k_squale.json constraints/nano20k.cst
	$(OSS)/bin/nextpnr-himbaechel --device $(DEVICE) --vopt family=$(FAMILY) --vopt cst=constraints/nano20k.cst --freq 27 \
	  --json $< --write $@ -q -l build/pnr.log || { tail -30 build/pnr.log; exit 1; }
	@grep -E 'Max frequency' build/pnr.log | tail -3
	@! grep 'Failed to route net' build/pnr.log || { echo "horloge par des fils ordinaires : voir docs/ESSAIS.md, 0.3.1"; rm -f $@; exit 1; }
build/nano20k_squale.fs: build/pnr.json
	$(OSS)/bin/gowin_pack -d $(FAMILY) -o $@ $<
prog: build/nano20k_squale.fs
	openFPGALoader -b tangnano20k $<
flash: build/nano20k_squale.fs
	openFPGALoader -b tangnano20k -f $<
clean:
	rm -rf build
