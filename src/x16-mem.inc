; ===========================================================================
; x16-mem.inc - the port's memory map: VERA VRAM layout + HiRAM bank numbers.
;
; Single source of truth for the two OFF-BUS storage tiers (the CPU low-RAM
; side is the ld65 cfg). Two design rules live here:
;
; 1. CPU banking: RAM_BANK = 1 is the RESTING state, so unmodified BBC code
;    that reads the ship blueprints (LDA XX21, ...) works verbatim with bank 1
;    mapped. Every OTHER banked consumer wraps its access in bank_push /
;    bank_pop (an in-RAM save stack, NOT the CPU stack). There is NO QQ11 /
;    TT102 view dispatcher.
;
; 2. VERA drawing: 4bpp DOUBLE buffer, FX-clear + redraw + TILEBASE flip
;    (flicker-free, tear-free, no EOR), and a VRAM-to-VRAM dashboard blit.
; ===========================================================================

; ---------------------------------------------------------------------------
; HiRAM banks ($A000-$BFFF window; select via RAM_BANK at $00)
; ---------------------------------------------------------------------------
BANK_KERNAL     = 0        ; KERNAL workspace ($A800-$A8FF) - DO NOT TOUCH
BANK_BLUEPRINTS = 1        ; XX21 + ship blueprints at their relinked
                           ;   $A000-$BFFF addresses (BLUEPRT.BIN); the RESTING
                           ;   bank - unmodified BBC code (NWSHP, LL9) reads
                           ;   blueprints with bank 1 mapped. (The Saturn boot
                           ;   bank is BOOT_BANK = 5.)
BANK_TOKENS     = 2        ; QQ18 / TKN1 / RUTOK; mapped ONLY across the
                           ;   DETOK / TT27 shims (push 2, pop). Kept out of
                           ;   bank 1 so DETOK never reads blueprint bytes.
BANK_SCREENS    = 3        ; cold screen code: x16-screens.asm lives here
                           ;   (SCRBANK.BIN): the lcd fills, the screen palette,
                           ;   the banner and brief, the typewriter, and the
                           ;   seed's chart, system data and status screens
BANK_DOCKED     = 4        ; docked code (DOCKBANK.BIN): the disc menu and save
                           ;   flow, the market (F1 with F7, which share its
                           ;   data) and the equipment screen (bank 5 =
                           ;   BOOT_BANK, 6 = BANK_DISKIO)
BANK_COMMS      = 9        ; THE COMMS TERMINAL (COMMS.BIN): x16-comms.asm - the
                           ;   screen, its encoded message and the mark
BANK_DASHBASE   = 7        ; the dash-0x10 background master (DASHBASE.BIN,
                           ;   320x56 4bpp = 8960 bytes): loaded at boot, and
                           ;   base_paint blits it into the draw buffer's band
                           ;   rows at every ttx66 cold prime. SPANS INTO BANK 8
                           ;   (8960 > the 8 KB window; the KERNAL load wraps
                           ;   and the blit follows).
BANK_ZSMKIT     = 10       ; ZSMKIT (ZSMKIT.BIN): the ZSM player, the v2
                           ;   single-bank build (third_party/zsmkit) - entered
                           ;   with this bank mapped from x16-zsm's IRQ tick and
                           ;   its main-thread seam control; both restore the
                           ;   caller's bank, so blueprints (bank 1) are
                           ;   untouched by it.
BANK_MUSIC      = 11       ; THE DOCKING MUSIC (DANUBE.ZSM): the Blue Danube
                           ;   as a ZSM stream, 13 banks, 11-23; the KERNAL
                           ;   load walks them and ZSMKit reads across them.
                           ;   (A 512 KB machine has 64 banks.)
; THE SET PIECES and the title music follow the music (11-23), and the banks
; after them run on to the voice bank, which is the last and so has room to
; grow. The one-file load (tools/build_vram_table.py, ELITE-0X10.DAT loaded
; bank by bank) starts its VRAM assets at the bank after the voice bank's
; last. Banks 27 to 29 are free.
BANK_HYPER      = 24       ; THE HYPERSPACE JUMP SET PIECE (HYPER.BIN):
                           ;   x16-hyper.asm's bank body - entered from LL164
                           ;   through hyp_push/tok_pop on the main thread while
                           ;   the flight loop is suspended.
BANK_LAUNCH     = 26       ; THE LAUNCH SEQUENCE (LAUNCH.BIN): x16-launch.asm's
                           ;   bank body - the launch tube (the arrival's
                           ;   corridor) with its lit hops and the accelerating
                           ;   launch; LAUN is its stub.
BANK_HANGAR     = 25       ; THE DOCKED HANGAR (HANGAR.BIN): x16-hangar.asm's
                           ;   bank body - the bay's floor + wall at the 320
                           ;   geometry, and the arrival cinematic. Entered from
                           ;   HALL's HANGER site through hang_push/tok_pop; off
                           ;   every hot path.
BANK_TITLE      = 30       ; THE TITLE MUSIC (TITLE.ZSM): the intro theme as a
                           ;   ZSM stream, two banks, 30-31 (the KERNAL load
                           ;   walks them and ZSMKit reads across them, as for
                           ;   the Danube). x16-zsm plays it over the Cobra
                           ;   title screen and stops it at that screen's key.
BANK_ROUTE      = 32       ; THE CHART ROUTES (ROUTE.BIN): x16-route.asm's bank
                           ;   body - the route search, its 256-system cache and
                           ;   its work arrays in the bank's own RAM past the
                           ;   code. Entered from the chart gate's key hook.
BANK_MISSIONS   = 33       ; THE MISSIONS BANK (MISSION.BIN): x16-missions.asm's
                           ;   bank body - the commander file's extension (both
                           ;   copies of it, and the code that keeps them in
                           ;   step with the commander), and the added missions.
BANK_CONTRACTS  = 34       ; THE CONTRACTS BOARD (CONTRACT.BIN):
                           ;   x16-contracts.asm's bank body - the board on F2,
                           ;   and the contracts' generator and screens.
BANK_CONTEXT    = 35       ; THE CONTRACTS' TEXTS (CONTEXT.BIN): the requests'
                           ;   openings, cores, closings and headlines, encoded
                           ;   by tools/contracts_text.py into
                           ;   x16-contracts.asm's CTXBANK, read a byte at a
                           ;   time by con_farb (resident). FOUR BANKS, 35 to
                           ;   38, the texts alone (the strings and the request
                           ;   buffer are in BANK_CONSTR).
BANK_CONSTR     = 39       ; THE CONTRACTS' STRINGS (CONSTR.BIN):
                           ;   x16-contracts.asm's CSTRBANK, the screens' fixed
                           ;   strings, the in-flight messages and the last
                           ;   words, read through con_farb. The top kilobyte
                           ;   ($BC00-$BFFF) is the request buffer (CON_FBUF):
                           ;   the detail screen's request is composed there
                           ;   through con_farw and paged out through con_farr.
BANK_ABOUT      = 40       ; THE ABOUT SCREEN'S TEXT (ABOUT.BIN):
                           ;   assets/about/about.txt laid out and encoded by
                           ;   tools/build_about.py, played by x16-about.asm
                           ;   (the docked bank) through the resident
                           ;   about_farb. One bank.
BANK_VOICE      = 41       ; THE VOICE BANK (VOICE.BIN): the PCM phrases
                           ;   x16-sound's voice engine streams
                           ;   (tools/build_voice.py: a directory, then the
                           ;   samples) - the launch prompt, the two cockpit
                           ;   alerts and the Thargoids' two clips. The phrases
                           ;   run on through the banks that follow - the loader
                           ;   spans banks, and the engine steps them at $C000 -
                           ;   so this is the last bank image and grows with its
                           ;   recordings.

; ---------------------------------------------------------------------------
; VERA VRAM ($00000-$1FFFF, 128 KB, off-bus via the data ports at $9F20+)
; ---------------------------------------------------------------------------
; Two 4bpp 320x240 view buffers for the double-buffer. A DATA0 write during
; the FX-clear auto-carries into bit 16, so a buffer crossing $10000 fills
; seamlessly. Bitmap TILEBASE is 2 KB-aligned; both bases satisfy it.
VRAM_BUF_A      = $00000   ; L0 bitmap, front buffer
VRAM_BUF_B      = $10000   ; L0 bitmap, back buffer (flip target)
VRAM_BUF_SIZE   = $9600    ; 38400 bytes = 320 * 240 nibbles

; Reserved (provisional addresses in the A/B gap; pinned when their stage lands):
LOW_DIO_NAME  = $0400      ; the diskio filename buffer (KERNAL-read: must
                           ;   be low RAM, and OUTSIDE $0200-$03FF - that
                           ;   block is KERNAL variables + the banked-IRQ
                           ;   trampoline at $038B. $0400-$07FF is the
                           ;   documented free block; the game starts $0801)
;
; THE LOW BLOCK, $0400-$07FF. The game's file starts at $0801, so this
; kilobyte is outside it: what lives here costs the main memory nothing.
;
;   $0400-$0413  the diskio filename, 20 bytes at most (LOW_DIO_NAME)
;   $0414-$0513  commbuf, the commander file buffer, 256 bytes (a seed
;                patch): in use during a save or a load. The hangar
;                ships' line heap pointer points into it (LOW_HANGAR_HEAP)
;   $0514-$0542  free, 47 bytes: a commander file is the 256 bytes of the
;                buffer, and one that is a little longer ends here
;   $0543-$0554  slope_row  )  the line core's slopes for short lines
;   $0555-$05FF  slope_tab  )  (x16-draw, the segment LOWSLOPE)
;   $0600-$06BF  rowtab_lo  (x16-draw, the segment LOWROWLO)
;   $06C0-$06DF  sne_tab    )  the sine and arctan tables, which the seed
;   $06E0-$06FF  act_tab    )  names SNE and ACT (x16-draw, LOWTRIG)
;   $0700-$07BF  rowtab_hi  (x16-draw, the segment LOWROWHI)
;   $07C0-$07FF  free (the debug injector borrows it, dev-only)
;
; The tables are fixed here so that each lies within one page of memory,
; where a read of them by an index takes the same time for every entry, and
; stays there whatever the size of the code. They are held in the boot bank
; and copied in once at boot (view_init), after the boot's copier, which
; runs at $0400, has finished. The sine and arctan tables are copies of the
; two in the token bank: the flight loop reads them every frame that a
; planet is in the sky, and what it reads every frame is in low RAM.
LOW_SLOPE     = $0543      ; slope_row, then slope_tab to the page's end
LOW_ROWTAB_LO = $0600      ; rowtab_lo
LOW_ROWTAB_HI = $0700      ; rowtab_hi
LOW_HANGAR_HEAP = $0500    ; the hangar ships' LL9 line heap pointer: HAS1
                           ;   parks each parked ship's heap at $0B00 on
                           ;   the BBC - game code here - so a scaffold
                           ;   patch repoints the high byte ($05 literal
                           ;   in the seed) into commbuf. A ship in
                           ;   the hangar is drawn and never stored or
                           ;   exploded: the pointer is read through once
                           ;   a draw, for a value that is set aside, and
                           ;   written through by nothing.
; The migrated inline sprite icons (cursor + compass + laser sight): KERNAL-
; loaded from DASHSPR.BIN into one contiguous VRAM block instead of uploaded
; from .byte tables in resident RAM (reclaimed ~2.3 KB of code space). Layout in
; the file (after the 2-byte VLOAD header): cursor 128 B, compass 128 B, sight
; 2048 B. The old $09E00 / $0C000 homes are now free.
VRAM_DASHSPR    = $0EB00   ; base (above the bars $0E000, below buffer B $10000)
VRAM_SPR_IMG    = VRAM_DASHSPR      ; the 16x16 chart cursor (128 B); at +128 the
                           ;   four 8x8 compass frames (DOT_IMG). Loaded from
                           ;   DASHSPR.BIN.
                           ;
                           ; THE SPRITE ALLOCATION:
                           ;   0 = chart cursor        (tt15_x16)
                           ;   29 = compass dot        (DOT, x16-dash)
                           ;   4-7 = missile blocks    (MSBAR, slot 1-4)
                           ;   38 = missile icon       (missile_init)
                           ;   101 = laser sight       (SIGHT, per-laser
                           ;       frames at VRAM_SIGHT_IMG)
                           ;   54-64 = the viewport frame (border_init: 5 top
                           ;       64x8 + 3 per side 8x64 at the SCREEN edges, z
                           ;       = 2 - over the bitmap, under the text. 16-25
                           ;       and 65-70 are free)
                           ;   26-27 = scanner as sprites (scanner_init):
                           ;       26 = left half, 27 = right half (h-flip). Each
                           ;       atlas frame is the FULL scanner baked (dish +
                           ;       that frame's ping ring); scanner_anim points
                           ;       both at the current frame (VRAM_SCANNER atlas,
                           ;       palette offset 1 / entries 16-31), scanner_hide
                           ;       drops both on a view change
                           ;   42 = the scanner's 2x range label, "-- ELITE --"
                           ;       over the band's painted word (scanner_live
                           ;       shows it on scan_zoom; the atlas tail)
                           ;   9-12 = bars FS/AS/FU/LT (left column) and
                           ;   30-34 = bars SP/E1-E4 (right column) - the
                           ;       dashbars (build_dashbars.py BARS table)
                           ;   13-15/37/39/53 = mnemonic lamps C/A/E + S +
                           ;       D + M (mnemonic_update; VRAM_MNEM frames)
                           ;   35-36 = dashstatic labels, 28 = reticle
                           ;   40-41 = bevel divider + compass box
                           ;   102-112 = radar blips (SCAN; VRAM_BLIPS ladder)
                           ;   71-100 = the Trumbles (x16-trumbles, up to
                           ;       30 on the canopy; VRAM_TRUMBLES frames).
                           ;       The sight and the blips sit ABOVE them
                           ;       (101, 102-112) so the Trumbles win the
                           ;       z-3 tie - the VERA compositor gives an
                           ;       overlap to the lower number at equal z
                           ;   FREE: 2-3, 8, 16-25, 43-52, 65-70, 113-127
                           ;       (53 is the M lamp; 54-64 the 320 frame)
VRAM_SPR_ATTR   = $1FC00   ; VERA sprite attribute table (sprite 0 = first 8)
VRAM_FX_SCRATCH = $09FF0   ; 4-byte-aligned FX multiplier result scratch (the
                           ;   line core's slope divide); dead zone between
                           ;   buffer A's end ($09600) and the bevel images
                           ;   ($0A000). $09600-$09F7F below it is the snow of
                           ;   the charts' search, while that is on the screen
                           ;   (x16-find.asm); $09F80-$09FEF is free
; (From $0A000 come the bevel ($0A000), the border images ($0A900) and the
; missiles ($0AB00).)
VRAM_SIGHT_IMG  = VRAM_DASHSPR + 256   ; the four 32x32 laser-sight frames
                           ;   (sprite 101; 2 KB), the third icon block in
                           ;   DASHSPR.BIN, right after the cursor (128) +
                           ;   compass (128). Was $0C000 (now free).
VRAM_BORDER_IMG = $0A900   ; the viewport-frame sprite images (border_init:
                           ;   64x8 horizontal + 8x64 vertical, 512 bytes).
                           ;   Moved from $0C800 into the slack after the bevel
                           ;   ($0A000+$900) to open $0C000-$0CFFF for the
                           ;   scanner atlas overflow (VRAM_SCANNER2).
VRAM_MISSILES   = $0AB00   ; dash-0x10 missile row: the static arrow icon (16x8,
                           ;   sprite 38) + four 8x8 state blocks (drawn by MSBAR
                           ;   on sprites 4-7), 194 bytes, palette offset 7 (entries
                           ;   112+). VLOAD A=2 (MISSILES.BIN). Moved from $0CA00
                           ;   (with the border images) for VRAM_SCANNER2;
                           ;   build_missiles.py VRAM_BASE must match.
VRAM_SCANNER2   = $0C000   ; scanner atlas OVERFLOW: ping frames 8-9 of the
                           ;   10-frame sheet (2 x 64x64 = $1000). The bank-1
                           ;   atlas region tops out at 8 frames (dashstatic
                           ;   starts $1D800), and VERA addresses each frame
                           ;   independently - only the VLOAD needs contiguity,
                           ;   so the last two frames live here in bank 0
                           ;   (SCANNER2.BIN, A=2). build_scanner.py emits both
                           ;   files + the per-frame address table.
VRAM_L1_MAP     = $0D000   ; L1 text tilemap
VRAM_TRUMBLES   = $0F400   ; THE TRUMBLE FRAMES (TRUMBLES.BIN): 16x16 4bpp, 128
                           ;   B each, back to back - up to 24 in the 3 KB gap
                           ;   below buffer B (DASHSPR ends $0F400). Sprites
                           ;   71-100 on palette window 8's entries 2-15
                           ;   (x16-trumbles.asm; build_trumbles.py reads this
                           ;   constant).
VRAM_BEVEL      = $0A000   ; dash-0x10 metal bevel: divider + compass ring, thin
                           ;   4bpp sprites (40-41, ~2.3 KB) framing the screens,
                           ;   on palette offset 3 (entries 48-63). VLOAD A=2
                           ;   (BEVEL.BIN). build_dashbevel.py.
VRAM_BLIPS      = $0B000   ; dash-0x10 radar blips: 32-frame length ladder (8x32
                           ;   4bpp blob+tail, 4 KB) in the free block above the
                           ;   bevel, below the old sight region ($0C000). VLOAD
                           ;   A=2 (BLIPS.BIN); sprites 102-112 (one per contact) on
                           ;   palette offset 8. SCAN picks the frame by tail
                           ;   length + V-flip for up/down. build_blips.py.
VRAM_DASHBARS   = $0E000   ; dash-0x10 segmented bar sprites: 11 level-images
                           ;   (64x8 4bpp, ~2.8 KB) in the free block above the
                           ;   64x32 L1 tilemap ($0D000-$0DFFF) and below buffer
                           ;   B ($10000). VLOAD A=2 (DASHBARS.BIN); nine
                           ;   sprites - FS/AS/FU/LT + SP (offset 2, cyan) and
                           ;   E1-E4 (offset 6, paler) - display image[level].
                           ;   tools/build_dashbars.py.
VRAM_DASHSTATIC = $1D800   ; dash-0x10 static label layer: two 64x64 + one 32x32
                           ;   4bpp sprites (35-36 labels/detents, 28 reticle) on
                           ;   palette offset 4 (entries 64-79), $1200. VLOAD A=3
                           ;   (bank 1). Bumped from $1D000 to clear the 8-frame
                           ;   scanner atlas (now ends $1D800 with the 2x label).
                           ;   build_dashstatic.py.
VRAM_MNEM       = $1EA00   ; dash-0x10 mnemonic indicators (C/A/E/S/D): five
                           ;   16x16 boxes x 2 frames (dim/lit), $500, on
                           ;   palette offset 5 (entries 80-95). VLOAD A=3 (bank
                           ;   1), above the dashstatic layer ($1EA00) and below
                           ;   the charset ($1F000). D = the docking-computer
                           ;   lamp (sprite 39). build_mnemonics.py.
VRAM_SCANNER    = $19700   ; scanner sprite atlas: static dish left-half (64x64)
                           ;   then ping frames 1-7 = 8 x 64x64 = $4000, ending
                           ;   $1D700, then the 2x range label (64x8, 256 B) to
                           ;   $1D800. In the bank-1 gap above buffer B
                           ;   ($196FF). KERNAL-VLOADed with A=3 (SCANNER.BIN);
                           ;   the low 16 bits ($9700) go in X/Y. Ping frames
                           ;   8-9 overflow to VRAM_SCANNER2 in bank 0.
                           ;   tools/build_scanner.py emits both files, the
                           ;   image-address table and the palette from these
                           ;   bases - keep them in step

; Fixed VERA regions (hardware / KERNAL conventions):
VRAM_CHARSET    = $1F000   ; ISO charset (KERNAL screen_set_charset $FF62)
VRAM_PSG        = $1F9C0   ; PSG registers
VRAM_PSG_TTY    = VRAM_PSG + 8 ; PSG voice 2, the teletype's own
VRAM_PALETTE    = $1FA00   ; palette RAM (256 x 16-bit)
VRAM_SPRITES    = $1FC00   ; sprite attributes
