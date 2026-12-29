# SPDX-License-Identifier: EUPL-1.2
# make | make tests | make demos DEMOS="cartouche.rom ..." | make prog | make flash
PHOSQUALE ?= ../Phosquale
OSS ?= $(HOME)/oss-cad-suite
P := $(abspath $(PHOSQUALE))
# moniteur : « origine » (SQMON V2R1) ou « libre » (SQLMON, de Phosquale)
MONITEUR ?= $(if $(wildcard $(P)/roms/sqmon_2r1.bin),origine,libre)
MONITOR_ROM ?= $(P)/$(if $(filter libre,$(MONITEUR)),rom/moniteur.bin,roms/sqmon_2r1.bin)
CHARSET_ROM ?= $(P)/roms/charset_ef9365.rom

USB      := third_party/usb_hid_host/usb_hid_host.v
VLT      := third_party/usb_hid_host/verilator.vlt
CORE_RTL := $(addprefix rtl/,ef9365.v squale_video.v pia6821.v ay8910.v squale_board.v cpu6809.v sdram32.v keymap.v uart_rx.v serial_link.v \
            video_out.v i2s_out.v sd_reader.v sd_cart.v menu.v acia6850.v wd1770.v line.v uplink.v usb_input.v usb_hid_host_rom.v squale_core.v) $(USB)
TOP_RTL  := $(CORE_RTL) rtl/tmds_encoder.v rtl/hdmi_tx.v rtl/top_nano20k.v
PSRC  := machine.c bootrom.c cpu/m6809.c video/ef9365.c audio/ay8910.c io/pia6821.c io/keyboard.c io/acia6850.c io/wd1770.c \
         io/modem.c io/printer.c io/png.c storage/tape.c storage/disk.c $(notdir $(wildcard $(P)/src/systeme.c))
PCORE := $(patsubst %.c,build/core/%.o,$(PSRC))
CFLAGS := -O2 -std=c11 -D_DEFAULT_SOURCE -I$(P)/include
VERI  := verilator --cc --exe --build -j 0 -O3 -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-CASEOVERLAP -Wno-BLKSEQ
CXXF  := -std=c++17 -O2 -I$(P)/include
BAUD  := 8
FAST  := 10

DEVICE := GW2AR-LV18QN88C8/I7
FAMILY := GW2A-18C
export PATH := $(PATH):$(OSS)/bin

.PHONY: all tests lint test-cpu test-ay test-acia test-wd test-tmds test-hdmi test-sd test-usb test-outil test-machine test-disquettes demos prog flash clean FORCE
all: build/nano20k_squale.fs build/bande build/disquette

build/core/%.o: $(P)/src/%.c $(wildcard $(P)/include/*.h)
	@mkdir -p $(@D)
	$(CC) $(CFLAGS) -c -o $@ $<
build/moniteur.choix: FORCE
	@mkdir -p build
	@echo '$(MONITOR_ROM)' | cmp -s - $@ || echo '$(MONITOR_ROM)' > $@
build/monitor.hex: $(MONITOR_ROM) build/moniteur.choix
	@test $$(stat -c %s $<) = 8192 || { echo "$< : 8192 octets attendus"; exit 1; }
	xxd -c1 -p $< > $@
build/charset.hex: tests/charset_hex.c $(P)/src/video/ef9365.c $(wildcard $(CHARSET_ROM))
	@mkdir -p build
	$(CC) $(CFLAGS) -o build/charset_hex tests/charset_hex.c $(P)/src/video/ef9365.c
	build/charset_hex $(CHARSET_ROM) > $@

lint: build/charset.hex build/monitor.hex
	verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-CASEOVERLAP -Wno-BLKSEQ --top-module squale_core $(VLT) $(CORE_RTL)
	verilator --lint-only -Wall -Wno-UNUSEDSIGNAL --top-module hdmi_tx rtl/hdmi_tx.v rtl/tmds_encoder.v

build/cpu/tb: tests/tb_cpu.cpp rtl/cpu6809.v build/core/cpu/m6809.o
	@rm -f $@
	$(VERI) --top-module cpu6809 --Mdir build/cpu -CFLAGS "$(CXXF)" -o tb rtl/cpu6809.v $(CURDIR)/tests/tb_cpu.cpp $(CURDIR)/build/core/cpu/m6809.o
build/ay/tb: tests/tb_ay.cpp rtl/ay8910.v build/core/audio/ay8910.o
	@rm -f $@
	$(VERI) --top-module ay8910 --Mdir build/ay -CFLAGS "$(CXXF)" -o tb rtl/ay8910.v $(CURDIR)/tests/tb_ay.cpp $(CURDIR)/build/core/audio/ay8910.o
build/acia/tb: tests/tb_acia.cpp rtl/acia6850.v build/core/io/acia6850.o
	@rm -f $@
	$(VERI) --top-module acia6850 --Mdir build/acia -CFLAGS "$(CXXF)" -o tb rtl/acia6850.v $(CURDIR)/tests/tb_acia.cpp $(CURDIR)/build/core/io/acia6850.o
build/wd/tb: tests/tb_wd1770.cpp tools/disquette.h rtl/wd1770.v build/core/io/wd1770.o build/core/storage/disk.o $(filter %/systeme.o,$(PCORE))
	@rm -f $@
	$(VERI) --public-flat-rw --top-module wd1770 --Mdir build/wd -CFLAGS "$(CXXF) -I$(CURDIR)/tools" -o tb rtl/wd1770.v $(CURDIR)/tests/tb_wd1770.cpp $(abspath $(filter %.o,$^))
build/tmds/tb: tests/tb_tmds.cpp rtl/tmds_encoder.v
	@rm -f $@
	$(VERI) --top-module tmds_encoder --Mdir build/tmds -CFLAGS "$(CXXF)" -o tb rtl/tmds_encoder.v $(CURDIR)/tests/tb_tmds.cpp
build/hdmi/tb: tests/tb_hdmi.cpp rtl/hdmi_tx.v rtl/tmds_encoder.v
	@rm -f $@
	$(VERI) --public-flat-rw --top-module hdmi_tx --Mdir build/hdmi -CFLAGS "$(CXXF)" -o tb rtl/hdmi_tx.v rtl/tmds_encoder.v $(CURDIR)/tests/tb_hdmi.cpp
build/sd/fait: tests/images_sd.py $(wildcard $(P)/cartouches/invasion.rom)
	@rm -rf build/sd && mkdir -p build/sd
	python3 tests/images_sd.py build/sd $(wildcard $(P)/cartouches/invasion.rom)
	@touch $@
build/tsd/tb: tests/tb_sd.cpp tests/sdmodel.h rtl/sd_reader.v rtl/sd_cart.v
	@rm -f $@
	$(VERI) --top-module sd_cart -GSECOND=2700000 --Mdir build/tsd -CFLAGS "$(CXXF) -I$(CURDIR)/tests" -o tb rtl/sd_reader.v rtl/sd_cart.v $(CURDIR)/tests/tb_sd.cpp
build/bande: tools/bande.c tools/bande.h build/core/storage/tape.o
	$(CC) $(CFLAGS) -Itools -o $@ tools/bande.c build/core/storage/tape.o -lm
build/disquette: tools/disquette.c tools/disquette.h build/core/storage/disk.o $(filter %/systeme.o,$(PCORE))
	$(CC) $(CFLAGS) -Itools -o $@ $(filter %.c %.o,$^)
build/bref.wav: $(P)/tools/cassette.c build/core/storage/tape.o
	$(CC) $(CFLAGS) -o build/cassette $(P)/tools/cassette.c build/core/storage/tape.o -lm
	python3 -c "open('build/bref.bin','wb').write(bytes(i*7&255 for i in range(128)))"
	build/cassette creer $@ -l 2000 build/bref.bin@2000 build/bref.bin@3000
build/usb/tb: tests/tb_usb.cpp tests/usbmodel.h rtl/usb_input.v rtl/usb_hid_host_rom.v $(USB) $(PCORE)
	@rm -f $@
	$(VERI) --top-module usb_input --pins-inout-enables --Mdir build/usb -CFLAGS "$(CXXF) -I$(CURDIR)/tests" -LDFLAGS "-lm" \
	  -o tb $(VLT) rtl/usb_input.v rtl/usb_hid_host_rom.v $(USB) $(CURDIR)/tests/tb_usb.cpp $(abspath $(PCORE))
build/machine/tb: tools/bande.h tools/disquette.h tests/usbmodel.h tests/sdmodel.h tests/tb_core.cpp $(CORE_RTL) $(PCORE) build/charset.hex build/monitor.hex
	@rm -f $@
	$(VERI) --top-module squale_core -GBAUD_DIV=$(BAUD) -GFAST_DIV=$(FAST) --pins-inout-enables --Mdir build/machine \
	  -CFLAGS '$(CXXF) -I$(CURDIR)/tests -DBAUD=$(BAUD) -DFAST=$(FAST) -DMONITOR=\"$(MONITOR_ROM)\" -DCHARSET_ROM=\"$(CHARSET_ROM)\"' -LDFLAGS "-lm" \
	  -o tb $(VLT) $(CORE_RTL) $(CURDIR)/tests/tb_core.cpp $(abspath $(PCORE))

test-cpu: build/cpu/tb
	build/cpu/tb 3000000
test-ay: build/ay/tb
	build/ay/tb
test-acia: build/acia/tb
	build/acia/tb
test-wd: build/wd/tb
	build/wd/tb
test-tmds: build/tmds/tb
	build/tmds/tb
test-hdmi: build/hdmi/tb
	build/hdmi/tb
test-sd: build/tsd/tb build/sd/fait
	build/tsd/tb build/sd
test-usb: build/usb/tb
	build/usb/tb
test-outil: build/bande build/disquette
	python3 tests/test_outil.py
test-machine: build/bref.wav build/machine/tb build/sd/fait
	build/machine/tb 200 ""
	SD=build/sd/coupe.img ABIME=1 build/machine/tb 1 ""
	build/machine/tb 500 mf100
	USB=1 build/machine/tb 500 mf100
	BANDE=build/bref.wav TARD=600:m2000 build/machine/tb 780 c
	BANDE=build/bref.wav RAPIDE=1 TARD=600:m3000 build/machine/tb 780 c
	ENREGISTRE=1 build/machine/tb 700 sf100f130f100
	@if [ -f $(P)/cartouches/terminal.rom ]; then MODEM="BONJOUR LE SQUALE" TARD=400:salut build/machine/tb 700 n $(P)/cartouches/terminal.rom; else echo "terminal.rom absente, essai du modem sauté"; fi
	@if [ -f $(P)/cartouches/invasion.rom ]; then for v in build/machine/tb 'env SD=build/sd/fat32.img build/machine/tb' 'env SD=build/sd/fat16.img SERIE=1 build/machine/tb' 'env SD=build/sd/fat32.img USB=1 build/machine/tb'; do \
	  $$v 400 1 $(P)/cartouches/invasion.rom || exit 1; done; else echo "invasion.rom absente, essai de cartouche sauté"; fi
# copies : les images de Phosquale ne sont jamais ouvertes en écriture
test-disquettes: build/machine/tb
	@for f in disquettes/invasion.imd build/dos/systeme.imd; do if [ -f $(P)/$$f ]; then cp -f $(P)/$$f build/essai-$$(basename $$f) && chmod u+w build/essai-$$(basename $$f); fi; done
	@if [ -f build/essai-invasion.imd ]; then DISQUE=build/essai-invasion.imd build/machine/tb 750 ""; else echo "invasion.imd absente, essai sauté"; fi
	@if [ -f build/essai-systeme.imd ]; then DISQUE=build/essai-systeme.imd DISQUE2=build/essai-systeme.imd TARD="440:/|560:build 1.essai/|900:abc/|1020:#/" \
	  build/machine/tb 1350 ""; else echo "SQDOS absent, essai sauté"; fi
tests: lint test-cpu test-ay test-acia test-wd test-tmds test-hdmi test-sd test-usb test-outil test-machine test-disquettes
# programmes animés : l'écart avec Phosquale est affiché, sans verdict
demos: build/machine/tb
	@for d in $(DEMOS); do LARGE=1 build/machine/tb $(or $(FRAMES),600) "$(KEYS)" "$$d" build/$$(basename "$$d").ppm || exit 1; done

build/nano20k_squale.json: $(TOP_RTL) build/charset.hex build/monitor.hex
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
