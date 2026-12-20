# Commander X16 Elite port - build (ca65/ld65 toolchain).
#
# This tree's root is X16 truth. bbc/ is a git submodule of Mark Moxon's BBC
# Master Elite source, pinned at the commit the seed (src/seed/) was made from.
# It is here for reference, and nothing here builds it.
#
# Targets:
#   make                build the game: out/elite.prg and the disk files in out/disk
#   make run            build, then boot it in the emulator (EMU, X16_ROM below)
#   make image          the disk files on an SD card image, out/elite.img
#   make clean

CA65   ?= ca65
LD65   ?= ld65

# The emulator and its ROM, for make run: the environment variables
# X16EMU_PATH and X16ROM_PATH (the same two the x16 MCP server reads), or
# EMU= and X16_ROM= on the command line. The run targets stop with a message
# if neither is set.
EMU     ?= $(X16EMU_PATH)
X16_ROM ?= $(X16ROM_PATH)

need-emulator = $(if $(and $(EMU),$(X16_ROM)),,$(error set X16EMU_PATH and X16ROM_PATH to the emulator and its ROM, or pass EMU= and X16_ROM=))

SRCDIR := src
CFGDIR := cfg
OBJDIR := obj
OUTDIR := out
DISKDIR := out/disk
PKG_TAB := $(OUTDIR)/package_tab.inc # the generated VRAM copy table

ASFLAGS := --cpu 65c02 -g -I . -I $(SRCDIR) -I $(SRCDIR)/seed -I $(OUTDIR)

vpath %.asm $(SRCDIR) $(SRCDIR)/seed

# The release version, a build input: .env holds ELITE_VERSION, which the
# About screen stamps (tools/build_about.py). A tracked file, so an export
# builds the same bytes as the tree; a missing .env fails the build.
include .env

# Machine-specific settings, the emulator paths above all, go in .env.local,
# which git ignores and which may be absent.
-include .env.local

.PHONY: all game elite run image clean

# A bare `make` builds the game.
all: game

# ---------------------------------------------------------------------------
# FORCE: a prerequisite that is never up to date, for rules that compare
# their output and rewrite it only on change (the build switches).
# ---------------------------------------------------------------------------
.PHONY: FORCE
FORCE:

# ---------------------------------------------------------------------------
# The disk I/O bank and the Saturn plot list.
# ---------------------------------------------------------------------------
# The diskio bank: the OSCLI interpreter (x16-diskio.asm) linked at $A000,
# wrapped with a KERNAL LOAD header, loaded into BANK_DISKIO at boot.
FILEIO := $(DISKDIR)/FILEIO.BIN

# The bank calls back into main-RAM game routines (the catalogue prints via
# CHPR); their addresses come from the game link's label file, extracted into
# gameapi.inc - so diskio always builds AFTER the game image. The prerequisite
# is spelled out literally: GAME_PRG is assigned further down, and make expands
# rule prerequisites at read time, so $(GAME_PRG) here would be EMPTY - which
# left a stale FILEIO.BIN (baked-in old CHPR address) after the image shifted.
$(OUTDIR)/gameapi.inc: $(OUTDIR)/elite.prg
	grep -E '\.CHPR$$' $(OUTDIR)/elite.lbl | head -1 | awk '{print "CHPR = $$" substr($$2,3)}' > $@

$(OBJDIR)/x16-diskio.o: $(OUTDIR)/gameapi.inc src/x16-mem.inc

$(OUTDIR)/diskio.bin: $(OBJDIR)/x16-diskio.o | $(OUTDIR)
	$(LD65) -C cfg/cx16-diskio.cfg -o $@ $(OBJDIR)/x16-diskio.o

$(FILEIO): $(OUTDIR)/diskio.bin | $(DISKDIR)
	python3 -c "d=open('$(OUTDIR)/diskio.bin','rb').read(); open('$(FILEIO)','wb').write(b'\x00\xa0'+d)"

# The Saturn plot list: build_saturn.py replays the BBC loader's seeded drawing
# into a 4bpp record list that the Saturn boot bank (x16-saturn.asm) .incbins.
# A generated file, so it lives in out/.
SATPLOTS    := $(OUTDIR)/SATPLOTS.BIN

$(SATPLOTS): tools/build_saturn.py | $(OUTDIR)
	python3 tools/build_saturn.py $(SATPLOTS)

# ---------------------------------------------------------------------------
# Math lookup tables (out/data/{sne,act,alogh}.bin): SNE/ACT/alogh are
# FP-computed tables ca65 cannot evaluate (the original BBC build used BASIC
# SIN/ATN/2^x). One gen_math_tables.py run writes all three, byte-identical to
# the original; .incbin'd by the seed's elite-data.asm (SNE, ACT) and
# elite-source.asm (alogh). The same run writes the quarter squares
# (qsq_lo.bin, qsq_hi.bin) for the port's own multiplication routines,
# .incbin'd by x16-math.asm. Generated, so they live under out/.
# ---------------------------------------------------------------------------
MATH_TABLES := $(OUTDIR)/data/sne.bin $(OUTDIR)/data/act.bin $(OUTDIR)/data/alogh.bin $(OUTDIR)/data/qsq_lo.bin $(OUTDIR)/data/qsq_hi.bin

$(MATH_TABLES) &: tools/gen_math_tables.py | $(OUTDIR)
	python3 tools/gen_math_tables.py $(OUTDIR)/data

# The dash background master: the artist's bevel + LCD composite baked for
# palette WINDOW 15 (the raster-split band palette). Loaded into BANK_DASHBASE
# at boot; base_paint blits it per cold prime. The same tool emits
# out/dashbase_gen.inc (the window-15 palette, set_base_palette).
DASHBASE := $(DISKDIR)/DASHBASE.BIN
DASHBASEGEN := $(OUTDIR)/dashbase_gen.inc
$(DASHBASE) $(DASHBASEGEN) &: tools/build_dashbase.py assets/dash/Base.png | $(DISKDIR)
	python3 tools/build_dashbase.py

# Scanner sprite atlas: the static dish left-half (64x64) plus 10 ping-frame
# deltas, 4bpp, VLOADed into VRAM bank 1 at boot (load_scanner); sprites 26-29
# draw it. The same tool emits out/scanner_gen.inc (the sprite palette +
# per-frame image-address table) consumed by x16-draw.
SCANNER := $(DISKDIR)/SCANNER.BIN
SCANNER2 := $(DISKDIR)/SCANNER2.BIN
SCANGEN := $(OUTDIR)/scanner_gen.inc
$(SCANNER) $(SCANNER2) $(SCANGEN) &: tools/build_scanner.py assets/dash/new-dash-v2-scanner.png assets/dash/Base.png | $(DISKDIR)
	python3 tools/build_scanner.py

# dash-0x10 segmented bar sprites: 11 level-images (32x8 4bpp) VLOADed into
# VRAM bank 0 at boot (load_dashbars); sprites 9-13 display image[level]. Also
# emits out/dashbars_gen.inc (palette, image-address table, bar positions,
# value->level LUT) consumed by x16-dash.
DASHBARS := $(DISKDIR)/DASHBARS.BIN
DASHBARSGEN := $(OUTDIR)/dashbars_gen.inc
$(DASHBARS) $(DASHBARSGEN) &: tools/build_dashbars.py | $(DISKDIR)
	python3 tools/build_dashbars.py

# dash-0x10 metal bevel sprites: the frame sliced from assets/dash/bevel-*.png
# into 14 thin 4bpp sprites, VLOADed to VRAM bank 0 at boot (load_bevel);
# sprites 40-53 frame the screens. Also emits out/bevel_gen.inc.
BEVEL := $(DISKDIR)/BEVEL.BIN
BEVELGEN := $(OUTDIR)/bevel_gen.inc
$(BEVEL) $(BEVELGEN) &: tools/build_dashbevel.py assets/dash/Bevel\ Divider.png assets/dash/Bevel\ compass.png | $(DISKDIR)
	python3 tools/build_dashbevel.py

# dash-0x10 static label layer: the bar labels + detent ticks + group
# separators, composited from the isolated Left/Right labels + detents layers
# into two 64x64 4bpp sprites (plus the compass reticle), VLOADed to VRAM bank
# 1 at boot (load_dashstatic); sprites 35-36/28 on palette offset 4. Also
# emits out/dashstatic_gen.inc. The tool reads the isolated assets/dash/*.png
# layers; dash-layout.png is the change-trigger here (the artist updates the
# composite mock with every layer edit, and its name is space-free unlike the
# layer files).
STATIC := $(DISKDIR)/STATIC.BIN
STATICGEN := $(OUTDIR)/dashstatic_gen.inc
$(STATIC) $(STATICGEN) &: tools/build_dashstatic.py assets/dash/dash-layout.png assets/dash/Compass_Scale.png | $(DISKDIR)
	python3 tools/build_dashstatic.py

# dash-0x10 mnemonic indicators: CT/AL/E/S boxes sliced from Mnemonics.png
# into four 16x16 x 2-frame (dim/lit) sprites, VLOADed to VRAM bank 1 at boot
# (load_mnemonics); sprites 13/14/15/37 on palette offset 5. Also emits
# out/mnemonics_gen.inc. build_mnemonics.py.
MNEM := $(DISKDIR)/MNEM.BIN
MNEMGEN := $(OUTDIR)/mnemonics_gen.inc
$(MNEM) $(MNEMGEN) &: tools/build_mnemonics.py assets/dash/Mnemonics.png | $(DISKDIR)
	python3 tools/build_mnemonics.py

# dash-0x10 missile row: the static arrow icon (sprite 38) + four state blocks
# (drawn by MSBAR on sprites 4-7), VLOADed to VRAM bank 0 at boot
# (load_missiles); palette offset 7. Also emits out/missiles_gen.inc.
# build_missiles.py.
MISS := $(DISKDIR)/MISSILES.BIN
MISSGEN := $(OUTDIR)/missiles_gen.inc
$(MISS) $(MISSGEN) &: tools/build_missiles.py assets/dash/Missiles.png | $(DISKDIR)
	python3 tools/build_missiles.py

# dash-0x10 radar blips: a 32-frame length ladder (8x32 blob+tail), VLOADed to
# VRAM bank 0 at boot (load_blips); sprites 42-52 on palette offset 8.
# Procedural (no art input). Also emits out/blips_gen.inc. build_blips.py.
BLIP := $(DISKDIR)/BLIPS.BIN
BLIPGEN := $(OUTDIR)/blips_gen.inc
$(BLIP) $(BLIPGEN) &: tools/build_blips.py | $(DISKDIR)
	python3 tools/build_blips.py

# THE TRUMBLES: the canopy crawlers' sprite frames.
# assets/trumbles/trumbles16.png is the 16-colour sheet; build_trumbles.py
# packs it as 16x16 4bpp frames (TRUMBLES.BIN, VLOADed to VRAM_TRUMBLES) and
# writes out/trumbles_gen.inc: the palette for the sprvera bake (window 8's
# entries 2-15) and the animation table x16-trumbles.asm steps through.
TRUMB := $(DISKDIR)/TRUMBLES.BIN
TRUMBGEN := $(OUTDIR)/trumbles_gen.inc
$(TRUMB) $(TRUMBGEN) &: assets/trumbles/trumbles16.png assets/trumbles/trumbles16.txt tools/build_trumbles.py src/x16-mem.inc | $(DISKDIR)
	python3 tools/build_trumbles.py

# ---------------------------------------------------------------------------
# Disk image: the dev build's loose files on an SD card. One staging dir
# ($(DISKDIR)) is the single source of truth for the disk contents; `make
# image` packs it into an X16 SD card image (MBR + FAT32) via mtools, no
# root. The same staging dir is served over hostfs by `make run` for the
# fast dev loop; the release package is `make package`.
# ---------------------------------------------------------------------------
DISKIMG    := $(OUTDIR)/elite.img
BLANKIMG   := $(OUTDIR)/blank-sdcard.img
# The blank card is generated (tools/mk_blank_sd.py, the emulator's sdcard.img
# layout: 100 MiB, one FAT32 partition at sector 2048), so the image needs
# nothing from outside the tree; mtools does the formatting and the copying.

# Loadable files that live on the disk (add more as the boot loads them).
# BOOTBANK.BIN is the boot bank the bootstrap KERNAL-LOADs; its staging rule
# is in the game build below (it depends on the linker's second output file).
# THE DOCKING MUSIC is a ZSM stream played by ZSMKit (ZSMKIT.BIN + DANUBE.ZSM,
# below).

# The one-shot sprite VERA data: the family palettes (windows 1-14 -> $1FA20)
# and the initial sprite attribute table ($1FC00), baked from the *_gen.inc
# tables + the layout constants so the boot loader places them, with no copy
# loops at run time.
SPRPAL := $(DISKDIR)/SPRPAL.BIN
SPRATR := $(DISKDIR)/SPRATR.BIN
SPRVERA_RT := $(OUTDIR)/scanner_gen_rt.inc $(OUTDIR)/dashbars_gen_rt.inc $(OUTDIR)/bevel_gen_rt.inc $(OUTDIR)/dashstatic_gen_rt.inc $(OUTDIR)/mnemonics_gen_rt.inc $(OUTDIR)/missiles_gen_rt.inc $(OUTDIR)/blips_gen_rt.inc $(OUTDIR)/trumbles_gen_rt.inc
$(SPRPAL) $(SPRATR) $(SPRVERA_RT) &: tools/build_sprvera.py $(SCANGEN) $(DASHBARSGEN) $(BEVELGEN) $(STATICGEN) $(MNEMGEN) $(MISSGEN) $(BLIPGEN) $(TRUMBGEN) src/x16-dash.asm src/x16-draw.asm | $(DISKDIR)
	python3 tools/build_sprvera.py

# Any commander saves in assets/commander are staged onto the dev disk too, so
# that the disk menu can load them in a dev run. The folder need not be there.
CMDR_ASSETS := $(wildcard assets/commander/*)
CMDR_DISK := $(patsubst assets/commander/%,$(DISKDIR)/%,$(CMDR_ASSETS))
$(DISKDIR)/%: assets/commander/% | $(DISKDIR)
	cp $< $@

DISK_FILES := $(SPRPAL) $(SPRATR) $(DISKDIR)/BOOTBANK.BIN $(DISKDIR)/TOKENS.BIN $(DISKDIR)/BLUEPRT.BIN $(DISKDIR)/FILEIO.BIN $(DISKDIR)/SCRBANK.BIN $(DISKDIR)/DOCKBANK.BIN $(SCANNER) $(DASHBARS) $(BEVEL) $(STATIC) $(MNEM) $(MISS) $(BLIP) $(TRUMB) $(DISKDIR)/DASHSPR.BIN $(DISKDIR)/HYPER.BIN $(DISKDIR)/HANGAR.BIN $(DISKDIR)/LAUNCH.BIN $(DISKDIR)/COMMS.BIN $(DISKDIR)/ROUTE.BIN $(DISKDIR)/MISSION.BIN $(DISKDIR)/CONTRACT.BIN $(DISKDIR)/CONTEXT.BIN $(DISKDIR)/CONSTR.BIN $(DISKDIR)/ABOUT.BIN $(CMDR_DISK) $(DISKDIR)/VOICE.BIN $(DISKDIR)/ZSMKIT.BIN $(DISKDIR)/DANUBE.ZSM $(DISKDIR)/TITLE.ZSM

$(DISKDIR):
	mkdir -p $@

$(BLANKIMG): tools/mk_blank_sd.py | $(OUTDIR)
	python3 tools/mk_blank_sd.py $@

$(DISKIMG): $(BLANKIMG) $(DISK_FILES)
	cp $(BLANKIMG) $@
	tools/build_image.sh $@ $(DISKDIR)

image: $(DISKIMG)

# ---------------------------------------------------------------------------
# Game build: the resident bootstrap + Saturn boot bank + translated game
# code. One ld65 link emits TWO files: out/elite.prg (low RAM: bootstrap +
# game) and out/boot-bank.bin (the BOOT/BOOTHDR segments = the Saturn splash
# code + plot data and the one-shot setup routines). The bootstrap
# KERNAL-LOADs the boot bank (staged as BOOTBANK.BIN) and runs the boot's tail
# from it, then hands off to BEGIN. elite-source .incbin's the math tables;
# x16-saturn .incbin's the plot list.
# ---------------------------------------------------------------------------
GAME_CFG  := $(CFGDIR)/cx16-game.cfg
GAME_OBJS := $(OBJDIR)/x16-boot.o $(OBJDIR)/x16-saturn.o $(OBJDIR)/x16-irq.o \
             $(OBJDIR)/x16-input.o $(OBJDIR)/x16-draw.o $(OBJDIR)/x16-text.o \
             $(OBJDIR)/x16-sound.o $(OBJDIR)/x16-hyper.o \
             $(OBJDIR)/x16-hypsnd.o $(OBJDIR)/x16-zsm.o $(OBJDIR)/x16-hangar.o $(OBJDIR)/x16-launch.o $(OBJDIR)/x16-comms.o $(OBJDIR)/x16-route.o $(OBJDIR)/x16-missions.o $(OBJDIR)/x16-contracts.o \
             $(OBJDIR)/x16-screens.o $(OBJDIR)/x16-market.o $(OBJDIR)/x16-equip.o $(OBJDIR)/x16-about.o $(OBJDIR)/x16-diskmenu.o $(OBJDIR)/x16-title.o $(OBJDIR)/x16-disc.o $(OBJDIR)/x16-planetdata.o $(OBJDIR)/x16-find.o \
             $(OBJDIR)/x16-trumbles.o \
             $(OBJDIR)/x16-bank.o $(OBJDIR)/x16-dash.o $(OBJDIR)/x16-math.o \
             $(OBJDIR)/elite-source.o $(OBJDIR)/x16-move.o $(OBJDIR)/x16-bbczp-reloc.o $(OBJDIR)/x16-osstubs.o

# x16-dash assembles against the generated art geometry (literal paths - the
# gameapi.inc expansion-order lesson). x16-draw additionally pulls the scanner
# atlas include (palette + image-address table) generated by build_scanner.py.
$(OBJDIR)/x16-dash.o: src/x16-mem.inc $(SPRVERA_RT)
# The hyperspace streak field's star tables (tools/build_hyper.py).
HYPERGEN := $(OUTDIR)/hyper_stars.inc
$(HYPERGEN): tools/build_hyper.py | $(OUTDIR)
	python3 tools/build_hyper.py $@
$(OBJDIR)/x16-hyper.o: $(HYPERGEN) src/x16-hyper.inc
$(OBJDIR)/x16-hypsnd.o: src/x16-hyper.inc
$(OBJDIR)/x16-zsm.o: third_party/zsmkit/src/zsmkit.inc
$(OBJDIR)/x16-draw.o: $(OUTDIR)/scanner_gen_rt.inc $(DASHBASEGEN)
GAME_PRG  := $(OUTDIR)/elite.prg
GAME_BANK := $(OUTDIR)/boot-bank.bin
GAME_SCR  := $(OUTDIR)/screens-bank.bin
GAME_DOCK := $(OUTDIR)/docked-bank.bin
# Third link output (cfg file=): the DASHSPR icon block (cursor/compass/sight).
GAME_DASHSPR := $(OUTDIR)/dashspr.bin
# Fourth link output: the hyperspace jump set piece's bank (x16-hyper.asm).
GAME_HYPER := $(OUTDIR)/hyper-bank.bin
# Fifth link output: the docked hangar's bank (x16-hangar.asm).
GAME_HANGAR := $(OUTDIR)/hangar-bank.bin
# Sixth link output: the launch sequence's bank (x16-launch.asm).
GAME_LAUNCH := $(OUTDIR)/launch-bank.bin
GAME_COMMS := $(OUTDIR)/comms-bank.bin
GAME_ROUTE := $(OUTDIR)/route-bank.bin
GAME_MISS := $(OUTDIR)/missions-bank.bin
GAME_CON  := $(OUTDIR)/contracts-bank.bin
GAME_CTX  := $(OUTDIR)/context-bank.bin
GAME_CSTR := $(OUTDIR)/constr-bank.bin
# ZSMKit (third_party/zsmkit, the vendored v2 single-bank line): the ZSM
# player the docking music runs on, assembled with our own toolchain and
# linked with its own cfg to a raw $A000 bank image.
ZSMKIT_SRC := third_party/zsmkit/src
ZSMKIT_BIN := $(OUTDIR)/zsmkit-a000.bin
# ZSMKit uses `.macpack longbranch`; a ca65 built from git and installed
# under a prefix does not always find its own asminc directory, so point it
# there explicitly (next to the binary: <prefix>/share/cc65/asminc).
CC65_ASMINC ?= $(dir $(shell which $(CA65)))../share/cc65/asminc
# The docking music as a ZSM stream (assets/sound/danube.zsm): 13 banks.
DANUBE_ZSM := assets/sound/danube.zsm
# The title music as a ZSM stream (assets/sound/title.zsm): two banks.
TITLE_ZSM := assets/sound/title.zsm

# BDATA: the translated elite-data assembled at its natural Master addresses
# ($7000 up, cfg/cx16-bdata.cfg). TOKENS.BIN is the token bank: QQ18 at $A000
# to the end of the data, with a 2-byte $00 $A0 KERNAL LOAD header, staged for
# the boot stub to LOAD into TOKEN_BANK. tools/bdata_tokens.py cuts it and
# writes bdata_addr.inc - the tables' addresses from the link, which the
# seed's QQ18 ... RUTOK constants name, so the token tables may grow. The
# blueprint region of bdata.bin is unused here.
BDATA_CFG := $(CFGDIR)/cx16-bdata.cfg
BDATA_BIN := $(OUTDIR)/bdata.bin
TOKENS    := $(DISKDIR)/TOKENS.BIN
BDATA_ADDR := $(OUTDIR)/bdata_addr.inc

# .incbin dependencies + the shared hardware-defs include.
$(OBJDIR)/elite-source.o: $(MATH_TABLES) $(BDATA_ADDR) src/x16-math.inc
$(OBJDIR)/x16-math.o: $(MATH_TABLES)
$(OBJDIR)/x16-saturn.o: $(SATPLOTS) src/x16-defs.inc $(PKG_TAB)
$(OBJDIR)/x16-boot.o: src/x16-defs.inc src/x16-mem.inc
$(OBJDIR)/x16-irq.o: src/x16-defs.inc
$(OBJDIR)/x16-draw.o: src/x16-defs.inc src/x16-mem.inc $(MATH_TABLES)
$(OBJDIR)/x16-text.o: src/x16-defs.inc src/x16-mem.inc
# sfx_tables.inc, the sound-effect tables, is committed in src/, so the build
# needs nothing from outside the repository.
$(OBJDIR)/x16-sound.o: src/x16-defs.inc src/sfx_tables.inc
$(OBJDIR)/x16-screens.o: src/x16-defs.inc src/x16-mem.inc
$(OBJDIR)/x16-trumbles.o: src/x16-defs.inc src/x16-mem.inc $(OUTDIR)/trumbles_gen_rt.inc
# Every other module that includes the hardware defs or the memory map: with
# these missing, a bank renumbering would leave objects mapping the old banks.
$(OBJDIR)/x16-diskio.o $(OBJDIR)/x16-bank.o $(OBJDIR)/x16-dash.o $(OBJDIR)/x16-hangar.o $(OBJDIR)/x16-equip.o $(OBJDIR)/x16-about.o $(OBJDIR)/x16-title.o $(OBJDIR)/x16-disc.o $(OBJDIR)/x16-move.o $(OBJDIR)/x16-hyper.o $(OBJDIR)/x16-hypsnd.o $(OBJDIR)/x16-market.o $(OBJDIR)/x16-zsm.o $(OBJDIR)/x16-planetdata.o $(OBJDIR)/x16-input.o $(OBJDIR)/x16-irq.o $(OBJDIR)/x16-contracts.o $(OBJDIR)/x16-find.o: src/x16-defs.inc src/x16-mem.inc

# THE VRAM COPY TABLE (tools/build_vram_table.py): the game can load from one
# file, ELITE-0X10.DAT - every bank image bank by bank plus the VRAM assets in
# the tail banks - and the resident boot copies the assets into VRAM from this
# table, which is in the boot bank. Every build has it: the disk decides which
# way the game loads, and out/disk keeps the separate files.
# The table depends on the bank images whose SIZE sets their slot span
# (DASHBASE two banks, the Danube thirteen, the voice bank several), as the
# assets' first bank follows the last slot. The code banks are one bank each by
# construction and are link outputs (LINK_BANK_PARTS in the tool): the boot bank
# that holds this table is one of them, and FILEIO.BIN is linked against the
# game's labels after it. Each of the others is a prerequisite, so that a clean
# tree builds them before the table. (BLUEPRT.BIN is spelt out: BLUPRT is
# defined with := below this rule, so the variable would expand empty here.)
$(PKG_TAB): $(DISKDIR)/BLUEPRT.BIN $(TOKENS) $(DISKDIR)/ZSMKIT.BIN $(SCANNER) $(SCANNER2) $(DASHBARS) $(MISS) $(BLIP) $(TRUMB) $(BEVEL) $(STATIC) $(SPRPAL) $(SPRATR) $(MNEM) $(DASHBASE) $(DISKDIR)/DANUBE.ZSM $(DISKDIR)/TITLE.ZSM $(DISKDIR)/VOICE.BIN $(DISKDIR)/ABOUT.BIN tools/build_vram_table.py src/x16-mem.inc src/x16-defs.inc | $(OUTDIR)
	python3 tools/build_vram_table.py $(DISKDIR) $(PKG_TAB)

# One link, three outputs (the PRG via -o, the boot bank + the DASHSPR icon
# blob via the cfg's file=), plus the label file (-Ln) so out/elite.lbl always
# matches the binary.
$(GAME_PRG) $(GAME_BANK) $(GAME_SCR) $(GAME_DOCK) $(GAME_DASHSPR) $(GAME_HYPER) $(GAME_HANGAR) $(GAME_LAUNCH) $(GAME_COMMS) $(GAME_ROUTE) $(GAME_MISS) $(GAME_CON) $(GAME_CTX) $(GAME_CSTR) &: $(GAME_OBJS) $(GAME_CFG) | $(OUTDIR)
	$(LD65) -C $(GAME_CFG) -m $(OUTDIR)/elite.map -Ln $(OUTDIR)/elite.lbl -o $(GAME_PRG) $(GAME_OBJS)

# Stage the boot bank onto the disk the bootstrap LOADs from.
$(DISKDIR)/BOOTBANK.BIN: $(GAME_BANK) | $(DISKDIR)
	cp $< $@

# Stage the hyperspace jump bank (x16-hyper.asm) as HYPER.BIN.
$(DISKDIR)/HYPER.BIN: $(GAME_HYPER) | $(DISKDIR)
	cp $< $@

# Stage the docked hangar's bank (x16-hangar.asm) as HANGAR.BIN.
$(DISKDIR)/HANGAR.BIN: $(GAME_HANGAR) | $(DISKDIR)
	cp $< $@

# Stage the launch sequence's bank (x16-launch.asm) as LAUNCH.BIN.
$(DISKDIR)/LAUNCH.BIN: $(GAME_LAUNCH) | $(DISKDIR)
	cp $< $@

# Stage the comms terminal's bank (x16-comms.asm) as COMMS.BIN. Its payload
# (the message and the mark, assets/comms) is built by tools/build_comms.py
# from the text and the pre-rendered mark.png (no rasteriser at build time).
$(DISKDIR)/COMMS.BIN: $(GAME_COMMS) | $(DISKDIR)
	cp $< $@
# Stage the chart routes' bank (x16-route.asm) as ROUTE.BIN.
$(DISKDIR)/ROUTE.BIN: $(GAME_ROUTE) | $(DISKDIR)
	cp $< $@
# Stage the missions bank (x16-missions.asm) as MISSION.BIN.
$(DISKDIR)/MISSION.BIN: $(GAME_MISS) | $(DISKDIR)
	cp $< $@
# Stage the contracts bank (x16-contracts.asm) as CONTRACT.BIN.
$(DISKDIR)/CONTRACT.BIN: $(GAME_CON) | $(DISKDIR)
	cp $< $@
# Stage the contracts' texts (x16-contracts.asm's CTXBANK) as CONTEXT.BIN.
$(DISKDIR)/CONTEXT.BIN: $(GAME_CTX) | $(DISKDIR)
	cp $< $@
# Stage the contracts' strings (x16-contracts.asm's CSTRBANK) as CONSTR.BIN.
$(DISKDIR)/CONSTR.BIN: $(GAME_CSTR) | $(DISKDIR)
	cp $< $@

# The build switches, one generated include (out/build_opts.inc), rewritten
# only when a value changes so nothing rebuilds for nothing:
#   DEBUG=1    the debug code assembled in (default 0: the release)
#   REROLL=1   the contracts board's testing re-roll on Ctrl-F2
#   MISJUMP=1  every hyperspace jump misjumps, the interruption's test lever
#              (it rigs the seed's roll)
# REROLL and MISJUMP are off unless asked for, and are debug-only: a release
# build ignores them.
DEBUG   ?= 0
REROLL  ?= 0
MISJUMP ?= 0
ifeq ($(DEBUG),1)
OPT_REROLL  := $(REROLL)
OPT_MISJUMP := $(MISJUMP)
else
OPT_REROLL  := 0
OPT_MISJUMP := 0
endif
BUILD_OPTS := $(OUTDIR)/build_opts.inc
$(BUILD_OPTS): FORCE | $(OUTDIR)
	@printf 'DEBUG = %s\nBBS_REROLL = %s\nHYP_TEST_MISJUMP = %s\n' "$(DEBUG)" "$(OPT_REROLL)" "$(OPT_MISJUMP)" > $@.tmp; if cmp -s $@.tmp $@; then rm -f $@.tmp; else mv $@.tmp $@; fi
$(OBJDIR)/x16-contracts.o $(OBJDIR)/x16-hyper.o $(OBJDIR)/x16-irq.o $(OBJDIR)/x16-draw.o $(OBJDIR)/x16-input.o: $(BUILD_OPTS)

# The contracts' texts (assets/contracts/texts.txt, made to be edited),
# encoded for their banks by tools/contracts_text.py: the includes that
# x16-contracts' CTXBANK (the first three banks) and CTX4BANK (the fourth)
# assemble, and the in-flight messages for its CSTRBANK.
CTX_INC := $(OUTDIR)/context_text.inc
CTX_FLT := $(OUTDIR)/context_flight.inc
CTX_T4  := $(OUTDIR)/context_text4.inc
$(CTX_INC) $(CTX_FLT) $(CTX_T4) &: tools/contracts_text.py tools/contracts_soup.py assets/contracts/texts.txt src/x16-contracts.asm | $(OUTDIR)
	python3 tools/contracts_text.py $(CTX_INC)
$(OBJDIR)/x16-contracts.o: $(CTX_INC) $(CTX_FLT) $(CTX_T4)
COMMS_INC := $(OUTDIR)/comms_text.inc $(OUTDIR)/comms_mark.inc
$(COMMS_INC) &: tools/build_comms.py assets/comms/message.txt assets/comms/mark.png | $(OUTDIR)
	python3 tools/build_comms.py assets/comms/message.txt assets/comms/mark.png $(COMMS_INC)
$(OBJDIR)/x16-comms.o: src/x16-defs.inc src/x16-mem.inc $(COMMS_INC)

# The voice bank (tools/build_voice.py): the PCM phrases x16-sound's voice
# engine streams, and voice.inc - each phrase's index and its length in
# vblanks, for timing a cue to a scene (the launch tube includes it), for
# the voice alerts' cadence (x16-sound includes it) and for the Thargoids'
# clips on a mis-jump (the hyperspace bank includes it) and at the invaded
# system (the missions bank includes it).
VOICE_BIN := $(OUTDIR)/voice-bank.bin
VOICE_INC := $(OUTDIR)/voice.inc
VOICE_WAVS := assets/sound/launchwhenready.wav assets/sound/british-altitude.wav assets/sound/british-pull-up.wav assets/sound/1-alien.wav assets/sound/4-alien.wav
# (Makefile is a dependency: a phrase's speed factor lives in the recipe.)
$(VOICE_BIN) $(VOICE_INC) &: $(VOICE_WAVS) tools/build_voice.py tools/build_speech.py Makefile | $(OUTDIR)
	python3 tools/build_voice.py $(VOICE_BIN) $(VOICE_INC) LWR=assets/sound/launchwhenready.wav ALT=assets/sound/british-altitude.wav PULLUP=assets/sound/british-pull-up.wav ALIEN1=assets/sound/1-alien.wav ALIEN2=assets/sound/4-alien.wav

$(DISKDIR)/VOICE.BIN: $(VOICE_BIN) | $(DISKDIR)
	cp $< $@

# The About screen's text (tools/build_about.py): assets/about/about.txt laid
# out and encoded for x16-about.asm, loaded at boot into BANK_ABOUT.
$(DISKDIR)/ABOUT.BIN: assets/about/about.txt tools/build_about.py .env | $(DISKDIR)
	python3 tools/build_about.py $< $@ --version=$(ELITE_VERSION)

$(OBJDIR)/x16-launch.o: src/x16-defs.inc src/x16-mem.inc $(VOICE_INC)
$(OBJDIR)/x16-sound.o: src/x16-mem.inc $(VOICE_INC)
$(OBJDIR)/x16-hyper.o: $(VOICE_INC)
$(OBJDIR)/x16-missions.o: $(VOICE_INC)

# Build ZSMKit from the vendored source and stage it, and the docking music's
# ZSM, behind the $00 $A0 LOAD header every bank file on the disc carries
# (the boot stub's loader eats the header and lands the body at $A000 in
# its bank, walking on into the next banks for the 100 KB stream).
$(OBJDIR)/zsmkit.o: $(ZSMKIT_SRC)/zsmkit.s $(wildcard $(ZSMKIT_SRC)/*.inc) | $(OBJDIR)
	$(CA65) --cpu 65C02 -g -I $(ZSMKIT_SRC) -I $(CC65_ASMINC) -o $@ $<
$(ZSMKIT_BIN): $(OBJDIR)/zsmkit.o third_party/zsmkit/zsmkit.cfg | $(OUTDIR)
	$(LD65) -C third_party/zsmkit/zsmkit.cfg -m $(OUTDIR)/zsmkit.map -o $@ $(OBJDIR)/zsmkit.o
$(DISKDIR)/ZSMKIT.BIN: $(ZSMKIT_BIN) | $(DISKDIR)
	printf '\000\240' | cat - $< > $@
$(DISKDIR)/DANUBE.ZSM: $(DANUBE_ZSM) | $(DISKDIR)
	printf '\000\240' | cat - $< > $@
$(DISKDIR)/TITLE.ZSM: $(TITLE_ZSM) | $(DISKDIR)
	printf '\000\240' | cat - $< > $@

# Stage the cold screens bank (x16-screens.asm) alongside it.
$(DISKDIR)/SCRBANK.BIN: $(GAME_SCR) | $(DISKDIR)
	cp $< $@

# Stage the docked bank (the disc menu and save flow) the same way.
$(DISKDIR)/DOCKBANK.BIN: $(GAME_DOCK) | $(DISKDIR)
	cp $< $@

# Stage the DASHSPR icon blob (cursor/compass/sight) onto the disk.
$(DISKDIR)/DASHSPR.BIN: $(GAME_DASHSPR) | $(DISKDIR)
	cp $< $@

# Assemble + link the translated BDATA at its natural addresses, then slice
# out the token region and prepend the $00 $A0 LOAD header.
$(OBJDIR)/elite-data.o: $(MATH_TABLES)
$(BDATA_BIN): $(OBJDIR)/elite-data.o $(BDATA_CFG) | $(OUTDIR)
	$(LD65) -C $(BDATA_CFG) -Ln $(OUTDIR)/bdata.lbl -o /dev/null $(OBJDIR)/elite-data.o

$(TOKENS) $(BDATA_ADDR) &: $(BDATA_BIN) tools/bdata_tokens.py | $(DISKDIR)
	python3 tools/bdata_tokens.py $(BDATA_BIN) $(OUTDIR)/bdata.lbl $(TOKENS) $(BDATA_ADDR)

# The blueprint bank: the same elite-data object relinked at $9000 (see
# cfg/cx16-bdata-bank.cfg) and sliced at $A000-$BFFF into BLUEPRT.BIN for
# the boot stub to LOAD into BANK_BLUEPRINTS.
BDATA_BANK_CFG := $(CFGDIR)/cx16-bdata-bank.cfg
BDATA_BANK_BIN := $(OUTDIR)/bdata-bank.bin
BLUPRT := $(DISKDIR)/BLUEPRT.BIN
$(BDATA_BANK_BIN): $(OBJDIR)/elite-data.o $(BDATA_BANK_CFG) | $(OUTDIR)
	$(LD65) -C $(BDATA_BANK_CFG) -Ln $(OUTDIR)/bdata-bank.lbl -o /dev/null $(OBJDIR)/elite-data.o

$(BLUPRT): $(BDATA_BANK_BIN) | $(DISKDIR)
	python3 -c "d=open('$(BDATA_BANK_BIN)','rb').read(); open('$(BLUPRT)','wb').write(b'\x00\xa0'+d[0x1000:0x3000])"

# Build only (no emulator).
game: $(GAME_PRG) $(DISKDIR)/BOOTBANK.BIN $(TOKENS) $(SCANNER) $(SCANNER2) $(DASHBASE) $(DASHBARS) $(BEVEL) $(STATIC) $(MNEM) $(MISS) $(BLIP) $(TRUMB) $(DISKDIR)/DASHSPR.BIN $(BLUPRT) $(FILEIO) $(DISKDIR)/SCRBANK.BIN $(DISKDIR)/DOCKBANK.BIN $(DISKDIR)/HYPER.BIN $(DISKDIR)/HANGAR.BIN $(DISKDIR)/LAUNCH.BIN $(DISKDIR)/COMMS.BIN $(DISKDIR)/ROUTE.BIN $(DISKDIR)/MISSION.BIN $(DISKDIR)/CONTRACT.BIN $(DISKDIR)/CONTEXT.BIN $(DISKDIR)/CONSTR.BIN $(DISKDIR)/ABOUT.BIN $(CMDR_DISK) $(DISKDIR)/VOICE.BIN $(DISKDIR)/ZSMKIT.BIN $(DISKDIR)/DANUBE.ZSM $(DISKDIR)/TITLE.ZSM

# Build + run: the game (one prerequisite list, game's), then the emulator
# boots it to the Saturn splash and on to BEGIN.
elite: game
	$(need-emulator)
	$(EMU) -rom $(X16_ROM) -scale 2 -fsroot $(DISKDIR) -run -prg $(GAME_PRG)

# `make run` - alias for `make elite`: build the current game + launch it, so
# after a session you can see the latest progress. The translated
# source in src/seed/ is committed, and no target regenerates it.
run: elite


# ---------------------------------------------------------------------------
# Generic assembly rule (vpath finds sources under src/).
# ---------------------------------------------------------------------------
$(OBJDIR)/%.o: %.asm | $(OBJDIR)
	$(CA65) $(ASFLAGS) -o $@ $<

$(OBJDIR) $(OUTDIR):
	mkdir -p $@

clean:
	rm -rf $(OBJDIR) $(OUTDIR)
