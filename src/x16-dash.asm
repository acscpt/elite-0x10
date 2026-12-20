; ===========================================================================
; x16-dash.asm - the DYNAMIC DASHBOARD.
;
; The dashboard is drawn as VERA sprites over the dash background: the bars
; (dashbars_update), the bevel, the static labels, the mnemonic lamps, the
; missiles, the compass dot, the laser sight and the scanner's blips. Every
; value is read straight from the live game state, once a flight frame, which
; is the BBC's own cadence.
; ===========================================================================

.include "x16-defs.inc"
.include "x16-mem.inc"
.pushseg                           ; dash-0x10 segmented bar sprites: palette,
.segment "RODATA"                  ;   per-level image-address table, bar
.include "out/dashbars_gen_rt.inc"    ;   positions, value->level LUT
.include "out/bevel_gen_rt.inc"       ; dash-0x10 metal bevel: palette + the
.include "out/dashstatic_gen_rt.inc"  ;   14-sprite table; then the static label
                                   ;   layer: palette + its 2-sprite table
.include "out/mnemonics_gen_rt.inc"   ; CT/AL/E/S indicators: palette + frame table
.include "out/missiles_gen_rt.inc"    ; missile row: palette + icon/block frames
.include "out/blips_gen_rt.inc"       ; radar blips: palette + ladder frame table
.popseg

.export DIALS                      ; in place of the BBC entries
.export DOT                        ;   (DIALS = the bars; DOT = the compass
                                   ;   dot, VERA sprite 29 - under the reticle 28)
.export MSBAR                      ; missile indicators = block sprites 4-7
.export missile_show               ; mloop_seam: show the missile icon + blocks
.export missile_hide               ; ttx66: drop the missile row on a view change
.export missile_dim                ; dash_dark / the console's power-down and
                                   ;   strike: the icon over four empty slots
.export compass_hide               ; ttx66: drop the compass dot on a view change
.export comp_vec_x16               ; COMPAS's JSR SPS1 (scaffold-patched): the
                                   ;   Stellar Compass's pick of the star
.export ssc_mode                   ; its toggle (x16-input sets, ext_sync clears)
.export blip_frame                 ; mloop_seam: hide unfilled blip slots + reset
.export blip_hide                  ; ttx66: drop all radar blips on a view change
.export SPBLB, ECBLB               ; S/E status bulbs = sprites 2/3
.export away                       ; BBC shared exit tail (ACCON restore) -
                                   ;   a plain rts here; live Compact
                                   ;   callers (the hangar tail) JMP it
.export dash_init                  ; boot: the dashboard's flags, the blips
                                   ;   hidden
.export dashbars_update            ; mloop_seam: five bar sprites -> image[level]
.export dashbars_hide              ; ttx66: drop the bar sprites on a view change
.export dashbars_dim               ; dash_dark / the launch's strike: bars X..
                                   ;   on their level-0 image, shown
.export bevel_show                 ; mloop_seam: show the metal bevel sprites
.export bevel_hide                 ; ttx66: drop the bevel on a view change
.export dashstatic_show            ; mloop_seam: show the static label layer
.export dashstatic_hide            ; ttx66: drop the labels on a view change
.export mnemonic_show              ; mloop_seam: show the CT/AL/E/S indicators
.export mnemonic_hide              ; ttx66: drop the indicators on a view change
.export mnemonic_update            ; mloop_seam: lit state per temp/altitude/flags
.export mnemonic_dim               ; dash_dark / the launch's strike: lamps X..
                                   ;   on their dim frame, all shown
.export dash_pwr                   ; THE CONSOLE LATCH: nonzero = unpowered
                                   ;   (docked); dash_refresh keys on it
.export SCAN                       ; 3.5: scanner blips (blit-simple model)
.export scan_zoom                  ; the scanner's range: 0 = 1x, 1 = 2x. The
                                   ;   R key flips it (x16-input), SCAN reads
                                   ;   it per blip (offsets doubled, pinned at
                                   ;   the dish's edge), scanner_live (x16-draw)
                                   ;   shows the "-- ELITE --" label on it,
                                   ;   BAY drops it (bay_dock_x16)
.export SIGHT                      ; F4: the laser sight = sprite SIGHT_SPR, one
                                   ;   frame per laser type
.export sight_hide                 ; screen transitions hide it (ttx66)
.export sight_col_cycle            ; step the reticle colour (x16-input's
                                   ;   SIGHT_KEY edge hook jumps here)

; game state (values read per frame)
.importzp DELTA                    ; speed 0-40
.importzp ALP1, ALP2               ; roll magnitude 0-31 / sign byte ($80 or 0)
.importzp BETA, BET1               ; pitch (sign-magnitude) / its flag
.importzp FSH, ASH                 ; shields 0-255
.importzp ENERGY                   ; energy total 0-255
.importzp MCNT                     ; main-loop counter (flash phase bit 3)
.import QQ14                       ; fuel 0-70
.import stn_pal_refresh            ; x16-draw: slot 3 by government (the
                                   ;   SPBLB zone-transition hook)
.import CABTMP, GNTMP              ; cabin / laser temperature 0-255
.import ALTIT                      ; altitude 0-255
.import auto                       ; docking computer engaged (the D lamp)
.import JUNK, FRIN, MJ             ; the M mass-locked lamp: WARP's jump gate
.import FLH                        ; flashing-indicators option flag
.import COMPAS                     ; the verbatim BBC compass math (tail call)
.import COMX, COMY, COMC           ; the dot position/colour COMPAS computes
.import SSPR                       ; station in the safe zone - picks the
                                   ;   station frame over the planet frame
.import K_pct                      ; the ship slots: slot 1 is the sun (or
                                   ;   the station) - comp_vec_x16 reads it
.import SPS1, TAS2                 ; the planet vector / the K3 normaliser
.importzp K3                       ; the vector workspace TAS2 reads
.importzp QQ12                     ; docked flag - the dot hides docked (no
                                   ;   planet entity exists; the BBC's own
                                   ;   math yields full-scale noise there)
.importzp INWK                     ; ship workspace - scan_x16 projects the
                                   ;   blip from +1/2 (x), +4/5 (y), +7/8 (z),
                                   ;   +31 (display flags)
.importzp TYPE                     ; ship type: planet gate + scacol index
.import scacol                     ; per-type blip colours (BBC mode-2 bytes)
.import VIEW                       ; current view number (main RAM)
.import LASER                      ; per-view fitted-laser table

.segment "CODE"

; ---------------------------------------------------------------------------
; DIALS (dials_x16) - redraw all thirteen indicators. No register contract
; (the BBC preserved nothing; MLOOP just calls it).
; ---------------------------------------------------------------------------
DIALS:
dials_x16:
        rts                        ; Never called: the flight dashboard is the
                                   ;   dashbars sprites (mloop_seam ->
                                   ;   dashbars_update). This stub only
                                   ;   satisfies the seed's .import DIALS.
; ---------------------------------------------------------------------------
; DOT - the compass dot as VERA SPRITE 29. COMPAS calls this twice per frame -
; the BBC's EOR erase at the old position and draw at the new both collapse
; into idempotent sprite repositioning; the second call wins. Inputs are the
; BBC's own: COMX 186-204 / COMY 194-212 around the BBC compass centre
; (195,203), COMC = YELLOW2 (in front) or GREEN2 (behind). The position
; translates by assembly-time offsets onto the art's compass ring, and the
; frame is picked by SSPR (station tracked inside the safe zone -> the square
; outline; else the planet diamond) and COMC (front = washed green, larger;
; behind = washed yellow, smaller - the BBC's colour pairing, flipped).
; ---------------------------------------------------------------------------
SIGHT_SPR = 101                    ; the laser sight's sprite, above the
                                   ;   Trumbles (71-100) so they win the z-3 tie
DOT_IMG  = VRAM_SPR_IMG + 128      ; four 8x8 4bpp frames after the cursor
                                   ;   image: planet-front, planet-behind,
                                   ;   station-front, station-behind
; dash-0x10 compass centre is the reticle centre, screen (243,201). The BBC
; dot neutral is COMX=195 / COMY=203; the sprite is 8x8 so subtract 4 to
; centre.
DOT_XOFF = 243 - 195 - 4 + 1      ; = 45  (+1 to centre the blob on the reticle
DOT_YOFF = 201 - 203 - 4 + 1      ; = -5   crosshairs)

DOT:
        lda     QQ12               ; docked: no planet entity exists, so the
        beq     @fly               ;   verbatim math normalises a zeroed
        stz     VERA_CTRL          ;   vector into corner noise (seen at
        lda     #<(VRAM_SPR_ATTR + 29*8 + 6)
        sta     VERA_ADDR_L        ;   first light) - hide the sprite
        lda     #>(VRAM_SPR_ATTR + 29*8 + 6)
        sta     VERA_ADDR_M
        lda     #$01               ; increment 0, VRAM bank 1
        sta     VERA_ADDR_H
        stz     VERA_DATA0         ; z = 0: hidden
        rts
@fly:
        ldx     #<(DOT_IMG >> 5)   ; frame select: image address 12:5
        lda     SSPR
        beq     @planet
        inx                        ; station frames sit two slots up
        inx
@planet:
        lda     COMC
        cmp     #%00001111         ; YELLOW2 = target in front
        beq     @front
        inx                        ; the behind variant is the next slot
@front:
        stz     VERA_CTRL
        lda     #<(VRAM_SPR_ATTR + 29*8)
        sta     VERA_ADDR_L        ; sprite 29 attributes (renumbered from 1 so
        lda     #>(VRAM_SPR_ATTR + 29*8)
        sta     VERA_ADDR_M
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        stx     VERA_DATA0         ; image address 12:5
        lda     #>(DOT_IMG >> 5)   ; 4bpp (bit 7 = 0) | address 16:13
        sta     VERA_DATA0
        lda     COMX
        clc
        adc     #<DOT_XOFF
        sta     VERA_DATA0         ; x low (the compass sits below x=256)
        stz     VERA_DATA0         ; x high
        lda     COMY
        clc
        adc     #<DOT_YOFF
        sta     VERA_DATA0         ; y low
        stz     VERA_DATA0         ; y high
        lda     #$08               ; z = 2 (between L0/L1) so the reticle sprite
        sta     VERA_DATA0         ;   28 (also z=2, lower index) draws over the
        lda     #$04               ;   dot: crosshairs over the blob. 8x8,
        ldx     SSPR               ;   palette window 4: the ball's own
        bne     :+                 ;   entries 72/73 (see dot_imgs) - or
        ldx     ssc_mode           ;   window 12's 200/201, the sun's pair,
        beq     :+                 ;   when the Stellar Compass points at
        lda     #$0C               ;   the star (no station about: the frames
:       sta     VERA_DATA0         ;   are the planet's, in the sun's colours)
        rts

; compass_hide - z=0 on the compass dot (sprite 29). ttx66 drops it on a view
;   change; the flight seam's COMPAS re-shows it (via DOT) next space frame.
compass_hide:
        stz     VERA_CTRL
        lda     #<(VRAM_SPR_ATTR + 29*8 + 6)
        sta     VERA_ADDR_L
        lda     #>(VRAM_SPR_ATTR + 29*8 + 6)
        sta     VERA_ADDR_M
        lda     #$01               ; increment 0, VRAM bank 1
        sta     VERA_ADDR_H
        stz     VERA_DATA0         ; z = 0 hidden
        rts

NI = 37                            ; the seed's NI%, a ship slot's size

; comp_vec_x16 - COMPAS's JSR SPS1 (scaffold-patched): the vector the needle
;   follows when no station is about (SSPR clear; the seed's own test). The
;   planet (SPS1) as the seed did, or with the Stellar Compass's toggle
;   on (ssc_mode: the N key in x16-input; ext_sync drops it with the device)
;   THE SUN in slot 1, read the planet's way: the high byte and the sign
;   byte's magnitude bits (SPS3's split), normalised by TAS2 into XX15. Not
;   the station's way (SPS4): that copies the low 16 bits raw, right for a
;   station a few thousand units off, but the sun's sign bytes carry
;   magnitude, so the needle was steered by the low bits and bounced with
;   every roll. The dot's colours follow in DOT.
comp_vec_x16:
        lda     ssc_mode
        bne     :+
        jmp     SPS1               ; the planet, as the seed did
:       ldx     #6                 ; z, y, x: three axes of slot 1 (K% + NI)
@axis:  lda     K_pct+NI+1,x       ; the high byte -> K3+0
        sta     K3,x
        lda     K_pct+NI+2,x       ; the sign byte: bits 0-6 the magnitude
        tay                        ;   -> K3+1, bit 7 the sign -> K3+2
        and     #$7F
        sta     K3+1,x
        tya
        and     #$80
        sta     K3+2,x
        dex
        dex
        dex
        bpl     @axis
        jmp     TAS2               ; K3 -> XX15, the unit vector (as SPS1 ends)


MISS_ICON_SPR = 38                 ; the static arrow icon (free sprite)

; ---------------------------------------------------------------------------
; MSBAR - one missile indicator (dash-0x10: the v2 block art). BBC contract:
; X = missile slot 1-4 (1 = rightmost), Y = the BBC colour byte - &00 empty,
; GREEN2 loaded, YELLOW2 targetting, RED2 locked. X preserved, Y = 0 on return
; (msblob's loops rely on both). Slot X rides sprite 3+X; ALL four slots draw a
; block (msblob calls us with Y=0 for empty slots) - empty is the dark-blue
; block, not a hidden sprite. Colour -> block frame 0..3; x from miss_slot_x.
; ---------------------------------------------------------------------------
MSBAR:
        phx
        phy
        stx     mslot              ; the slot number (1-4)
        cpy     #0                 ; colour -> block frame index 0..3:
        beq     @empty
        cpy     #%00001100         ; GREEN2 -> loaded
        beq     @loaded
        cpy     #%00001111         ; YELLOW2 -> targetting
        beq     @targ
        lda     #3                 ; else RED2 -> locked
        bra     @haveframe
@empty:  lda    #0                 ; dark-blue empty block
        bra     @haveframe
@loaded: lda    #1                 ; cyan loaded block
        bra     @haveframe
@targ:   lda    #2                 ; light-blue targetting block
@haveframe:
        tax                        ; X = frame index (into miss_blk_img tables)
        lda     mslot              ; sprite 3+slot: attr offset = (3+slot)*8
        clc
        adc     #3
        asl
        asl
        asl
        stz     VERA_CTRL
        sta     VERA_ADDR_L        ; sprite attrs at $1FC00 + offset (low byte)
        lda     #>VRAM_SPR_ATTR
        sta     VERA_ADDR_M
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        lda     miss_blk_img_lo,x  ; bytes 0-1: block frame image
        sta     VERA_DATA0
        lda     miss_blk_img_hi,x
        sta     VERA_DATA0
        ldx     mslot              ; bytes 2-3: x = per-slot screen column
        lda     miss_slot_x,x
        sta     VERA_DATA0
        stz     VERA_DATA0         ; x high = 0 (missile row sits below x=256)
        lda     #MISS_BLK_Y        ; bytes 4-5: y
        sta     VERA_DATA0
        stz     VERA_DATA0
        lda     #$08               ; byte 6: z = 2 shown (the Trumbles pass over
        sta     VERA_DATA0         ;   the row at z 3)
        lda     #MISS_BLK_B7       ; byte 7: 8x8, palette offset 7
        sta     VERA_DATA0
        ply
        plx
        ldy     #0                 ; the BBC contract: Y = 0 on return
        rts


; miss_addr0 - A = sprite number: VERA ADDR0 = its attr byte 0 ($1FC00 + N*8),
;   the *8 carry folded into the mid byte. Preserves X.
miss_addr0:
        phx
        stz     VERA_CTRL
        asl
        asl
        asl                        ; A = (N*8) low; C = carry into the mid byte
        pha
        lda     #>VRAM_SPR_ATTR
        adc     #0
        sta     VERA_ADDR_M
        pla
        sta     VERA_ADDR_L
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        plx
        rts

; missile_dim - the row unpowered (dash_dark; the console's power-down and
;   strike, x16-launch): the icon shown and the four blocks on their empty
;   frame. msblob (the seed) puts the live blocks back; MSBAR: X = slot 1-4, Y
;   = 0 empty (X survives, Y = 0 back).
missile_dim:
        ldx     #4
@m:     ldy     #0
        jsr     MSBAR
        dex
        bne     @m
        bra     missile_show       ; z=2 on the icon and the blocks

; missile_show / missile_hide - z (byte 6) on the icon (38) + the four blocks
;   (4-7). mloop_seam shows them each space frame; ttx66 hides on a view change.
missile_show:
        ldy     #$08               ; z=2 shown (the Trumbles ride over the row
                                   ;   at z 3; every dash sprite it overlaps has
                                   ;   a higher number, so nothing else changes)
        bra     miss_setz
missile_hide:
        ldy     #$00
miss_setz:
        stz     VERA_CTRL
        ldx     #0
@z:     lda     miss_spr,x
        asl
        asl
        asl
        pha
        lda     #>VRAM_SPR_ATTR
        adc     #0
        sta     VERA_ADDR_M
        pla
        clc
        adc     #6                 ; byte 6 (z)
        sta     VERA_ADDR_L
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        sty     VERA_DATA0
        inx
        cpx     #MISS_SPR_N
        bne     @z
        rts

miss_spr:   .byte 4, 5, 6, 7, MISS_ICON_SPR
MISS_SPR_N = 5

; ---------------------------------------------------------------------------
; SPBLB / ECBLB - the S (station in range) and E (E.C.M. active) bulbs. The
; BBC EOR-toggled a glyph: every call flips it. The shims keep a lit flag per
; bulb, the same blind-toggle contract. ECBLB2 (sets ECMA) stays verbatim and
; falls into ECBLB by a jmp.
; ---------------------------------------------------------------------------
; S and E are boxed mnemonics (sprites 37 / 15, mnemonic_update). SPBLB/ECBLB
; keep only the blind toggle of the lit FLAG (spblb_on / ecblb_on, still 0 /
; $0C), which the mnemonic reads.
SPBLB:
        lda     spblb_on
        eor     #$0C
        sta     spblb_on
        jmp     stn_pal_refresh    ; the zone transition doubles as the
                                   ;   station-colour seam: slot 3 takes the
                                   ;   government shade going in, the rock
                                   ;   grey going out (A = the fresh bulb
                                   ;   state = the in-zone flag)
ECBLB:
        lda     ecblb_on
        eor     #$0C
        sta     ecblb_on
away:   rts                        ; the BBC cluster's shared exit tail

bulb_z: stz     VERA_CTRL
        stx     VERA_ADDR_L
        ldx     #>VRAM_SPR_ATTR
        stx     VERA_ADDR_M
        ldx     #$01               ; increment 0, VRAM bank 1
        stx     VERA_ADDR_H
        sta     VERA_DATA0         ; z = 0 or $0C
        rts

.pushseg
.segment "BOOT"                    ; boot-only: run once from boot_bank_run
                                   ;   (x16-boot) with BOOT_BANK mapped
; dash_init - the dashboard's state at boot: the bulb flags off, the console
; powered, the compass on the planet, the scanner at 1x, the reticle's
; colour at its default, and the blip sprites hidden. The sprite frames,
; their palettes and their first attributes all load from disk (below).
dash_init:
        stz     spblb_on           ; bulbs start unlit (BSS boots as noise)
        stz     ecblb_on
        stz     dash_pwr           ; the console powered: the title screens
                                   ;   are lit (BAY raises the latch)
        stz     ssc_mode           ; the compass on the planet
        stz     scan_zoom          ; the scanner at 1x range
        ; (the cursor / compass / laser-sight icon frames are KERNAL-loaded into
        ;  VRAM from DASHSPR.BIN at boot. The mnemonic E/S boxes show the
        ;  station/ECM state; SPBLB/ECBLB only keep the flags that
        ;  mnemonic_update reads)

        ; the scanner + the dash-0x10 bars are drawn as sprites. scanner_init
        ; (x16-draw) lays down the two scanner sprites; dashbars_init lays down
        ; the five bar sprites (9-13) and loads their palette. Both atlases are
        ; KERNAL-VLOADed at boot (load_scanner / load_dashbars).
        stz     sight_col_idx      ; reticle colour: default pick (was
                                   ;   bevel_init's - boot runs this before
                                   ;   any SIGHT call and BSS is not
                                   ;   guaranteed zero)
        jmp     blip_hide          ; hide the blip sprites. The family palettes
                                   ;   and the initial attribute table load from
                                   ;   disk (SPRPAL/SPRATR, load_sprvera)
.popseg

; ===========================================================================
; dash-0x10 segmented bar sprites (9 bars): LEFT column FS/AS/FU/LT (sprites
; 9-12) + RIGHT column SP/E1/E2/E3/E4 (sprites 30-34). Each bar is one 32x8
; sprite displaying a pre-baked level-image (0-10); a value change is a 2-byte
; image swap, no blit, no stretch. The 11 images are shared across the bars
; (VRAM_DASHBARS, palette offset 2 / entries 32-35). Because the sprite numbers
; are not contiguous (13-29 hold the viewport frame), the routines index per-bar
; attribute tables (dashbars_attr_lo/mid, base_x/xh/y from build_dashbars.py) -
; attr_mid carries $FD once a sprite index >= 32. dashbars_init from dash_init;
; dashbars_update each flight frame (mloop_seam); dashbars_hide on a view change
; (ttx66). Value->level via dashbars_lut (build_dashbars.py).
; ===========================================================================
DBAR_OY = 184                      ; dash top: base_y = screen row - 184


; dashbars_update - each flight frame: map each bar's game value to a level and
;   point its sprite at that level image (set_bar also shows it, z=2)
dashbars_update:
        lda     FSH                ; FS: forward shield 0-255 -> LUT[v>>3]
        lsr
        lsr
        lsr
        tax
        lda     dashbars_lut,x
        ldx     #0
        jsr     set_bar
        lda     ASH                ; AS: aft shield
        lsr
        lsr
        lsr
        tax
        lda     dashbars_lut,x
        ldx     #1
        jsr     set_bar
        lda     QQ14               ; FU: fuel 0-70 -> <<2 (clamp 255) -> >>3
        asl
        asl
        bcc     @fu
        lda     #255
@fu:    lsr
        lsr
        lsr
        tax
        lda     dashbars_lut,x
        ldx     #2
        jsr     set_bar
        lda     GNTMP              ; LT: laser temp 0-255 (cabin temp CT has a
        lsr                        ;   mnemonic box instead of a bar)
        lsr
        lsr
        tax
        lda     dashbars_lut,x
        ldx     #3
        jsr     set_bar

        lda     DELTA              ; SP: speed 0-40 -> level = DELTA/4 (clamp 10)
        lsr
        lsr
        cmp     #11
        bcc     @spok
        lda     #10
@spok:  ldx     #4
        jsr     set_bar

        ; E1-E4: ENERGY>>2 = 0-63 quarters, split into four 0-16 banks, BOTTOM
        ; (E4, bar 8) filled first; each bank 0-16 -> level = bank*5>>3 (0-10)
        lda     ENERGY
        lsr
        lsr
        sta     t0                 ; remaining quarters 0-63
        ldx     #8                 ; E4 (bottom) down to E1 (bar 5)
@ebank: lda     t0
        cmp     #17
        bcc     @ele
        lda     #16
@ele:   sta     t1                 ; this bank's value 0-16
        lda     t0
        sec
        sbc     t1
        sta     t0                 ; remaining quarters for the banks above
        lda     t1
        asl
        asl                        ; bank*4
        clc
        adc     t1                 ; bank*5
        lsr
        lsr
        lsr                        ; >>3 -> level 0-10
        jsr     set_bar            ; A = level, X = bar index (preserved)
        dex
        cpx     #4                 ; stop after bar 5 (E1)
        bne     @ebank
        rts

; set_bar - A = level (0..10), X = bar index (0..4): write the level image
;   (bytes 0-1) and show the sprite (byte 6 = z 2)
set_bar:                           ; A = level, X = bar index (preserves X)
        tay                        ; Y = level
        lda     dashbars_attr_lo,x
        sta     VERA_ADDR_L
        lda     dashbars_attr_mid,x
        sta     VERA_ADDR_M
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        lda     dashbars_img_lo,y  ; bytes 0-1: level image
        sta     VERA_DATA0
        lda     dashbars_img_hi,y
        sta     VERA_DATA0
        lda     dashbars_attr_lo,x ; byte 6 (z): attr low + 6 (no carry - our
        clc                        ;   sprites' low byte + 6 stays in the page)
        adc     #6
        sta     VERA_ADDR_L
        lda     dashbars_attr_mid,x
        sta     VERA_ADDR_M
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        lda     #$08               ; z=2, no flip
        sta     VERA_DATA0
        rts

; dashbars_hide - z=0 on the five bar sprites (ttx66, any view change)
dashbars_hide:
        ldx     #0
@h:     lda     dashbars_attr_lo,x ; byte 6 = attr low + 6
        clc
        adc     #6
        sta     VERA_ADDR_L
        lda     dashbars_attr_mid,x
        sta     VERA_ADDR_M
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        stz     VERA_DATA0         ; z=0
        inx
        cpx     #DASHBARS_COUNT
        bne     @h
        rts

; dashbars_dim - bars X.. (to the last) on the level-0 image, every segment
;   dark, and shown: the unpowered console's gauges (dash_dark, x16-draw,
;   with X = 0; the launch's strike re-darkens the right column alone,
;   X = 4). dashbars_update puts the live images back.
dashbars_dim:
@d:     lda     #0
        jsr     set_bar            ; level 0, z=2 (X survives)
        inx
        cpx     #DASHBARS_COUNT
        bne     @d
        rts


; bevel_addr - point VERA ADDR0 at byte 0 of bevel sprite index X. The attr
;   address VRAM_SPR_ATTR + (40+X)*8 crosses a page (sprite >= 32), so the *8
;   carry adds into the mid byte.
bevel_addr:
        lda     bevel_spr_num,x
        asl
        asl
        asl                        ; (sprite*8) & $FF, C = page overflow
        pha
        lda     #>VRAM_SPR_ATTR
        adc     #0                 ; + carry -> mid byte ($FC / $FD)
        sta     VERA_ADDR_M
        pla
        sta     VERA_ADDR_L
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        rts

; bevel_show / bevel_hide - write z (byte 6) for all fourteen bevel sprites
bevel_show:
        ldy     #$08               ; z=2
        bra     bevel_setz
bevel_hide:
        ldy     #$00               ; z=0
bevel_setz:
        ldx     #0
@z:     lda     bevel_spr_num,x
        asl
        asl
        asl                        ; (sprite*8) & $FF, C = page overflow
        pha
        lda     #>VRAM_SPR_ATTR
        adc     #0                 ; mid byte
        sta     VERA_ADDR_M
        pla
        clc
        adc     #6                 ; byte 6 (z / flip)
        sta     VERA_ADDR_L
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        sty     VERA_DATA0         ; z value
        inx
        cpx     #BEVEL_SPRITES
        bne     @z
        rts


; dashstatic_addr - point VERA ADDR0 at byte 0 of static sprite index X. The attr
;   address VRAM_SPR_ATTR + spr*8 crosses a page (sprite >= 32), so the *8 carry
;   adds into the mid byte.
dashstatic_addr:
        lda     dashstatic_spr_num,x
        asl
        asl
        asl                        ; (sprite*8) & $FF, C = page overflow
        pha
        lda     #>VRAM_SPR_ATTR
        adc     #0                 ; + carry -> mid byte ($FC / $FD)
        sta     VERA_ADDR_M
        pla
        sta     VERA_ADDR_L
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        rts

; dashstatic_show / dashstatic_hide - write z (byte 6) for both label sprites
dashstatic_show:
        ldy     #$08               ; z=2
        bra     dashstatic_setz
dashstatic_hide:
        ldy     #$00               ; z=0
dashstatic_setz:
        ldx     #0
@z:     lda     dashstatic_spr_num,x
        asl
        asl
        asl                        ; (sprite*8) & $FF, C = page overflow
        pha
        lda     #>VRAM_SPR_ATTR
        adc     #0                 ; mid byte
        sta     VERA_ADDR_M
        pla
        clc
        adc     #6                 ; byte 6 (z / flip)
        sta     VERA_ADDR_L
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        sty     VERA_DATA0         ; z value
        inx
        cpx     #DASHSTATIC_SPRITES
        bne     @z
        rts


; mnem_addr - point VERA ADDR0 at byte 0 of mnemonic sprite index X (handles the
;   page crossing for sprite >= 32, e.g. the S box at 37).
mnem_addr:
        lda     mnem_spr_num,x
        asl
        asl
        asl                        ; (sprite*8) & $FF, C = page overflow
        pha
        lda     #>VRAM_SPR_ATTR
        adc     #0                 ; + carry -> mid byte ($FC / $FD)
        sta     VERA_ADDR_M
        pla
        sta     VERA_ADDR_L
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        rts

; mnemonic_show / mnemonic_hide - write z (byte 6) for the four indicator sprites
mnemonic_show:
        ldy     #$08               ; z=2
        bra     mnem_setz
mnemonic_hide:
        ldy     #$00
mnem_setz:
        ldx     #0
@z:     lda     mnem_spr_num,x
        asl
        asl
        asl
        pha
        lda     #>VRAM_SPR_ATTR
        adc     #0
        sta     VERA_ADDR_M
        pla
        clc
        adc     #6                 ; byte 6
        sta     VERA_ADDR_L
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        sty     VERA_DATA0
        inx
        cpx     #MNEM_COUNT
        bne     @z
        rts

; mnemonic_dim - lamps X.. (to the last) on their dim frame, whatever the
;   live flags say, then all six shown: the unpowered console (dash_dark,
;   X = 0; the launch's strike re-dims S D M alone, X = 3)
mnemonic_dim:
@d:     lda     #0
        jsr     mnem_show_frame    ; the dim frame (X survives)
        inx
        cpx     #MNEM_COUNT
        bne     @d
        jmp     mnemonic_show      ; z=2 on all six (tail call)

; mnemonic_update - each flight frame: point each indicator at its dim or lit
;   frame. E (box 2) / S (box 3) are binary off the ECM / station flags. CT (box
;   0) / AL (box 1) run the danger value through mnem_flash: a slow blink from
;   25% of the gauge, the rate rising steadily across the band, solid past 90%.
;   CT severity is CABTMP itself (hotter = worse); AL inverts ALTIT (lower =
;   worse) with EOR #$FF, so both feed mnem_flash the same 0-255 "how bad" scale.
mnemonic_update:
        ldx     #2                 ; E: ECM active
        lda     ecblb_on
        jsr     mnem_show_frame
        ldx     #3                 ; S: station in the safe zone
        lda     spblb_on
        jsr     mnem_show_frame
        ldx     #4                 ; D: docking computer engaged - a steady
        lda     auto               ;   ~1s blink while auto is set (MCNT bit
        beq     @dq                ;   4 = 16 game ticks on / 16 off at the
        lda     MCNT               ;   20 Hz governed rate)
        and     #$10
@dq:    jsr     mnem_show_frame
        ldx     JUNK               ; M: mass locked - the BBC's jump gate,
        lda     FRIN+2,x           ;   verbatim (WARP): a real ship beyond
        ora     SSPR               ;   the junk items, a station in range,
        ora     MJ                 ;   or witchspace = no J-jump = locked
        ldx     #5
        jsr     mnem_show_frame
        lda     #0                 ; CT and AL: dim unless flying - docked
        ldx     QQ12               ;   and on the title screens the cabin
        bne     @ct                ;   and altitude values are stale or
        lda     CABTMP             ;   zeroed (RESET), and a zero ALTIT read
        jsr     mnem_flash         ;   as the altitude alarm, solid, on the
@ct:    ldx     #0                 ;   title
        jsr     mnem_show_frame    ; CT: hotter cabin = higher severity
        lda     #0
        ldx     QQ12
        bne     @al
        lda     ALTIT              ; AL: lower altitude = higher severity
        eor     #$FF
        jsr     mnem_flash
@al:    ldx     #1
        jmp     mnem_show_frame    ; tail

; mnem_flash - A = danger severity (0-255, higher = nearer critical). Returns
;   A = 0 (dim) below 25% of the gauge, a solid 1 (lit) at/above 90%, and an
;   MCNT-driven blink between - the period halving each 1/5 of the band, so the
;   flash steadily accelerates from ~64 frames (slow) to ~4 (near-strobe) before
;   it locks solid. Clobbers X.
MNEM_FLO = 64                      ; 25% of the 0-255 gauge: warning begins
MNEM_FHI = 230                     ; 90%: the last tenth is solid-lit
mnem_flash:
        cmp     #MNEM_FHI
        bcs     @solid             ; >= 90%: solid on
        cmp     #MNEM_FLO
        bcc     @off               ; < 25%: dim
        sec
        sbc     #MNEM_FLO          ; position within the band, 0-165
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        lsr     a                  ; >> 5 -> zone 0 (just in) .. 5 (hottest)
        tax
        lda     #32                ; slowest mask (bit 5): ~64-frame period
@sh:    dex
        bmi     @gotmask
        lsr     a                  ; halve the period per zone climbed
        bra     @sh
@gotmask:
        cmp     #2
        bcs     @havemask
        lda     #2                 ; floor the fastest blink at a ~4-frame period
@havemask:
        and     MCNT               ; lit while that MCNT phase bit is high
        rts
@solid: lda     #1
        rts
@off:   lda     #0
        rts

; mnem_show_frame - X = box index, A = 0 (dim) / nonzero (lit): point the sprite
;   at its dim or lit frame image (attr bytes 0-1). Re-derives its branch from A
;   (not the Z flag) so callers may set X after computing A. Preserves X.
mnem_show_frame:
        cmp     #1
        bcc     @dim               ; A == 0 -> dim
        jsr     mnem_addr
        lda     mnem_lit_lo,x
        sta     VERA_DATA0
        lda     mnem_lit_hi,x
        sta     VERA_DATA0
        rts
@dim:   jsr     mnem_addr
        lda     mnem_dim_lo,x
        sta     VERA_DATA0
        lda     mnem_dim_hi,x
        sta     VERA_DATA0
        rts

; the four 8x8 4bpp frames (4 bytes/row, high nibble = left pixel): planet =
; diamond, station = square outline; front washed GREEN (pixel 8), behind
; washed YELLOW (pixel 9) - smaller when behind (the BBC's
; yellow-front/green-behind, flipped). The sprite rides palette WINDOW 4, so
; 8/9 land on entries 72/73 - the compass ball's OWN colours, poked by
; bevel_init
.pushseg
.segment "DASHSPR"                 ; -> DASHSPR.BIN, KERNAL-loaded into VRAM (this
                                   ;    is the compass block, after the cursor)
dot_imgs:
        ; planet, in front: 5x5 diamond
        .byte $00,$00,$00,$00, $00,$08,$00,$00, $00,$88,$80,$00
        .byte $08,$88,$88,$00, $00,$88,$80,$00, $00,$08,$00,$00
        .byte $00,$00,$00,$00, $00,$00,$00,$00
        ; planet, behind: 3x3 diamond
        .byte $00,$00,$00,$00, $00,$00,$00,$00, $00,$09,$00,$00
        .byte $00,$99,$90,$00, $00,$09,$00,$00, $00,$00,$00,$00
        .byte $00,$00,$00,$00, $00,$00,$00,$00
        ; station, in front: 5x5 square outline
        .byte $00,$00,$00,$00, $08,$88,$88,$00, $08,$00,$08,$00
        .byte $08,$00,$08,$00, $08,$00,$08,$00, $08,$88,$88,$00
        .byte $00,$00,$00,$00, $00,$00,$00,$00
        ; station, behind: 3x3 square outline
        .byte $00,$00,$00,$00, $00,$00,$00,$00, $00,$99,$90,$00
        .byte $00,$90,$90,$00, $00,$99,$90,$00, $00,$00,$00,$00
        .byte $00,$00,$00,$00, $00,$00,$00,$00
.popseg

; ---------------------------------------------------------------------------
; SCAN (scan_x16) - the scanner blips. The BBC gates and projection run
; verbatim; the draw is a sprite per contact (below). Positions translate
; from the BBC scanner centre (125, 220) onto the art's dish.
; ---------------------------------------------------------------------------
SCANCX  = 159                      ; dish centre X (SCN_CX), screen coords
SCANCY  = 211                      ; dish crosshair row, MOCK-VERIFIED: the layout
                                   ;   (dash-layout.png) has its full-width axis at
                                   ;   screen 212, the art's widest row renders at
                                   ;   211 - the earlier 227 reading was the V-flip
                                   ;   attr bug shifting up-blips 31px high
SC_YMIN = 194                      ; blip dot clamp band: the dish (art rows
SC_YMAX = 228                      ;   193-229) minus a 1px margin; symmetric about
                                   ;   the crosshair, cannot reach the viewport

; SCAN (scan_x16) - one contact's radar blip as a SPRITE. The BBC gates +
;   projection run verbatim; the draw is a length-ladder sprite (BLIP_SPR0 +
;   blip_n) positioned so the plane point lands on the dish, V-flipped for up
;   vs down, z3/z2 for the front/behind depth cue. Called per ship in MVEIT part
;   9 (QQ11=0); blip_frame (mloop_seam) hides the slots we did not fill and
;   resets the per-frame counter.
SCAN:
        lda     INWK+31            ; bit 4 = show on scanner
        and     #%00010000
        beq     @out
        lda     TYPE               ; planets / suns (type < 0) have no blip
        bmi     @out
        lda     INWK+1             ; any hi byte with bit 6/7 set = out of range
        ora     INWK+4             ;   (at 2x too: what the dish shows at 1x it
        ora     INWK+7             ;   keeps at 2x, pinned at its edge; the
        and     #%11000000         ;   doubled offsets below clamp to the 1x
        bne     @out               ;   envelope)
        lda     blip_n             ; a free blip sprite left this frame?
        cmp     #BLIP_COUNT
        bcs     @out
        ldx     TYPE               ; faithful scacol: TYPE -> sprite byte 7
        lda     blip_scacol,x      ;   (palette offset 8-14 baked in); 0 =
        sta     sp_b7              ;   no blip - keeps the Cougar's scanner
        bne     @go                ;   invisibility easter egg
@out:   rts                        ; gate failed / no free slot (near the gates
                                   ;   so their short branches reach it)
@go:    ; --- x: blip centre = SCANCX +/- x_hi (x2 at 2x); sprite x = centre - 3
        lda     INWK+1
        ldy     scan_zoom
        beq     @x1
        asl                        ; 2x: double the x offset, pinned at the
        cmp     #64                ;   dish's edge (63, the 1x maximum); the
        bcc     @x1                ;   plane and dot rows below pin themselves
        lda     #63                ;   through the band clamps
@x1:    sta     t1
        lda     INWK+2
        bmi     @xn
        lda     #<SCANCX
        clc
        adc     t1
        bra     @xs
@xn:    lda     #<SCANCX
        sec
        sbc     t1
@xs:    sec
        sbc     #3
        sta     sp_x
        ; --- base (plane) row = SCANCY -/+ z_hi/4 (in front of us = higher) ---
        lda     INWK+7
        lsr
        ldy     scan_zoom          ; 1x: z_hi/4; 2x: z_hi/2
        bne     @z2
        lsr
@z2:    sta     t0
        lda     INWK+8
        bmi     @zn
        lda     #SCANCY
        sec
        sbc     t0
        bra     @zs
@zn:    lda     #SCANCY
        clc
        adc     t0
@zs:    cmp     #SC_YMIN           ; clamp the plane row into the dish band too, so
        bcs     @zc1               ;   a far-behind ship's stalk cannot fall off the
        lda     #SC_YMIN           ;   dash bottom (the dot clamp below then keeps
@zc1:   cmp     #SC_YMAX+1         ;   the whole blip inside the visible dish)
        bcc     @zc2
        lda     #SC_YMAX
@zc2:   sta     sp_y0              ; the plane row
        ; --- dot row = base -/+ y_hi/2 (above us = higher = smaller row) ---
        lda     INWK+4
        ldy     scan_zoom          ; 1x: y_hi/2; 2x: y_hi
        bne     @y2
        lsr
@y2:    sta     t0
        lda     INWK+5
        bmi     @yn
        lda     sp_y0
        sec
        sbc     t0                 ; dot above base (up)
        bra     @yc
@yn:    lda     sp_y0
        clc
        adc     t0                 ; dot below base (down)
@yc:    cmp     #SC_YMIN           ; clamp the dot inside the dish band
        bcs     @c1
        lda     #SC_YMIN
@c1:    cmp     #SC_YMAX+1
        bcc     @c2
        lda     #SC_YMAX
@c2:    sec
        sbc     sp_y0              ; A = dot - base (signed)
        bcs     @down              ; dot >= base -> down (below the plane)
        eor     #$FF               ; up: length = -(dot - base) = base - dot
        inc     a
        ldy     #1                 ; dir = up
        bra     @lenok
@down:  ldy     #0                 ; dir = down
@lenok: sty     blip_dir
        cmp     #BLIP_LADDER       ; clamp the tail length to the ladder
        bcc     @lok
        lda     #BLIP_LADDER-1
@lok:   tax                        ; X = tail length (ladder image index)
        ; --- set the blip sprite (BLIP_SPR0 + blip_n) attributes ---
        lda     blip_n
        clc
        adc     #BLIP_SPR0
        stz     blip_ah
        asl
        rol     blip_ah
        asl
        rol     blip_ah
        asl
        rol     blip_ah            ; sprite*8, 16-bit: the blips sit above
        stz     VERA_CTRL          ;   64 now (102-112, over the Trumbles)
        pha
        lda     blip_ah
        clc
        adc     #>VRAM_SPR_ATTR
        sta     VERA_ADDR_M
        pla
        sta     VERA_ADDR_L
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        lda     blip_img_lo,x      ; bytes 0-1: ladder frame for the length
        sta     VERA_DATA0
        lda     blip_img_hi,x
        sta     VERA_DATA0
        lda     sp_x               ; bytes 2-3: x (dish sits below x=256)
        sta     VERA_DATA0
        stz     VERA_DATA0
        lda     sp_y0              ; bytes 4-5: y = plane row, minus 31 for up
        ldy     blip_dir           ;   (V-flipped, plane at image row 31)
        beq     @yd
        sec
        sbc     #31
@yd:    sta     VERA_DATA0
        stz     VERA_DATA0
        ldy     blip_dir           ; byte 6 (bit 0 h-flip, BIT 1 V-FLIP, bits
        beq     @zd                ;   2-3 z, 4-7 collision mask). The depth
        lda     #$0E               ;   cue: above AND level sit ATOP the dish
        bra     @zw                ;   (z3; up = $0E with V-flip, level = $0C),
@zd:    lda     #$0C               ;   below sinks BEHIND it (z2 - the dish
        cpx     #0                 ;   sprites 26/27, lower index, win at equal
        beq     @zw                ;   z).
        lda     #$08
@zw:    sta     VERA_DATA0
                                   ;   X still holds the tail length: 0 =
                                   ;   level, so a coplanar blob never hides
                                   ;   under the crosshair ink
        lda     sp_b7              ; byte 7: 8x32 + the ship type's scacol
        sta     VERA_DATA0         ;   palette offset (looked up at the gate)
        inc     blip_n
        rts


; blip_hide - z=0 on every blip sprite (ttx66, view change). blip_frame - z=0 on
;   the blips beyond blip_n (the slots SCAN did not fill this frame), then reset
;   blip_n for the next frame (mloop_seam).
blip_hide:
        stz     blip_n
blip_frame:
        ldx     blip_n
@h:     cpx     #BLIP_COUNT
        bcs     @done
        txa
        clc
        adc     #BLIP_SPR0
        stz     blip_ah
        asl
        rol     blip_ah
        asl
        rol     blip_ah
        asl
        rol     blip_ah            ; sprite*8, 16-bit: the blips sit above
        stz     VERA_CTRL          ;   64 now (102-112, over the Trumbles)
        pha
        lda     blip_ah
        clc
        adc     #>VRAM_SPR_ATTR
        sta     VERA_ADDR_M
        pla
        clc
        adc     #6                 ; byte 6 (z)
        sta     VERA_ADDR_L
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        stz     VERA_DATA0         ; z = 0 hidden
        inx
        bra     @h
@done:  stz     blip_n             ; reset for the next frame
        rts

; ---------------------------------------------------------------------------
; SIGHT (sight_x16) - the laser crosshair as a VERA sprite (no drawing, VERA
; composites for free, and each laser TYPE gets its own sight frame - pulse /
; beam / military / mining). The BBC's laser-fitted check and type
; classification are kept verbatim; the two-TT15 EOR gap trick is replaced by
; the frames themselves. Called at every space-view init (LQ); hidden on
; screen transitions by ttx66's sprite pass and whenever the view has no
; laser.
; ---------------------------------------------------------------------------
SIGHT_IMG = VRAM_SIGHT_IMG         ; four 32x32 4bpp frames (x16-mem.inc)
SIGHT_X   = 160 - 16               ; view centre (XCENTRE = 160 since the
                                   ;   320 view; the old 128+32 derivation
                                   ;   landed on the same number),
SIGHT_Y   = 92 - 16                ;   sprite top-left for 32x32. 92 = the
                                   ;   X16 projection centre (YCENTRE = 92,
                                   ;   the one-constant view-height
                                   ;   adaptation - keep in step)

SIGHT:
        ldy     VIEW               ; the BBC check, verbatim: no laser on
        lda     LASER,y            ;   this view = no sight
        beq     sight_hide
        ldy     #0                 ; classify: 0 pulse, 1 beam, 2 military,
        cmp     #15                ;   3 mining (BBC POW = 15, beam = POW
        beq     @sig               ;   + 128 = 143, Armlas = 151; anything
        iny                        ;   else = the mining laser)
        cmp     #143
        beq     @sig
        iny
        cmp     #151
        beq     @sig
        iny
@sig:   tya                        ; frame -> image address 12:5 (+16 per
        clc                        ;   32x32 frame = 512 bytes; SIGHT_IMG is
        asl                        ;   placed so no carry into the high byte)
        asl
        asl
        asl
        adc     #<(SIGHT_IMG >> 5)
        tax
        stz     VERA_CTRL
        lda     #<(VRAM_SPR_ATTR + SIGHT_SPR*8)
        sta     VERA_ADDR_L        ; the sight's attributes
        lda     #>(VRAM_SPR_ATTR + SIGHT_SPR*8)
        sta     VERA_ADDR_M
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        stx     VERA_DATA0         ; image address 12:5
        lda     #>(SIGHT_IMG >> 5) ; 4bpp | address 16:13
        sta     VERA_DATA0
        lda     #<SIGHT_X
        sta     VERA_DATA0
        stz     VERA_DATA0         ; x high (152 < 256)
        lda     #SIGHT_Y
        sta     VERA_DATA0
        stz     VERA_DATA0
        lda     #$0C               ; z = 3: shown
        sta     VERA_DATA0
        lda     #$A4               ; 32x32, palette window 4: the reticle's
        sta     VERA_DATA0         ;   OWN entry 71 (static icons end at 70)
        jmp     sight_col_apply    ; refresh entry 71 from the player's pick
                                   ;   (self-heals on every view init)

sight_hide:
        stz     VERA_CTRL
        lda     #<(VRAM_SPR_ATTR + SIGHT_SPR*8 + 6)
        sta     VERA_ADDR_L
        lda     #>(VRAM_SPR_ATTR + SIGHT_SPR*8 + 6)
        sta     VERA_ADDR_M
        lda     #$01
        sta     VERA_ADDR_H
        stz     VERA_DATA0         ; z = 0: hidden
        rts

; ---------------------------------------------------------------------------
; The reticle's own colour: all four sight frames draw in pixel value 7
; through palette WINDOW 4 -> entry 71, which belongs to the reticle alone.
; The player cycles it with SIGHT_KEY (x16-input hooks fillkl_x16, so the key
; only lives in the flight scan). The table carries the four laser identities
; plus neutrals; the frame SHAPES still follow the fitted laser type (SIGHT
; above).
; ---------------------------------------------------------------------------
SIGHT_PAL_ENTRY = 4*16 + 7         ; window 4, pixel 7

sight_col_cycle:
        ldx     sight_col_idx      ; step to the next colour, wrap, fall
        inx                        ;   through to the palette write
        cpx     #SIGHT_NCOL
        bcc     :+
        ldx     #0
:       stx     sight_col_idx
sight_col_apply:
        stz     VERA_CTRL
        lda     #<(VRAM_PALETTE + SIGHT_PAL_ENTRY*2)
        sta     VERA_ADDR_L
        lda     #>(VRAM_PALETTE + SIGHT_PAL_ENTRY*2)
        sta     VERA_ADDR_M
        lda     #ADDRH_PAL
        sta     VERA_ADDR_H
        ldx     sight_col_idx
        lda     sight_col_gb,x
        sta     VERA_DATA0
        lda     sight_col_r,x
        sta     VERA_DATA0
        rts

sight_col_gb:                      ; GB bytes (G<<4 | B)
        .byte   $DF                ; 0 CDF theme white (default)
        .byte   $00                ; 1 F00 pulse red
        .byte   $60                ; 2 F60 beam orange
        .byte   $8F                ; 3 48F military blue
        .byte   $C0                ; 4 0C0 mining green
        .byte   $E0                ; 5 FE0 yellow
        .byte   $FF                ; 6 0FF cyan
        .byte   $FF                ; 7 FFF pure white (the classic)
sight_col_r:                       ; R bytes
        .byte   $0C, $0F, $0F, $04, $00, $0F, $00, $0F
SIGHT_NCOL = 8

; the four sight frames, uploaded by dash_init - 32x32 4bpp (longer, thinner
; arms and a wider open centre than 16x16 allows). 16 bytes per row, 512 bytes
; per frame, centre pixel = (16,16).
.pushseg
.segment "DASHSPR"                 ; -> DASHSPR.BIN (the sight block, after the
                                   ;    cursor + compass); KERNAL-loaded to VRAM
sight_imgs:
        ; All four frames draw in pixel value 7, which the sight's palette
        ; window 4 turns into entry 71, the reticle's own colour: the
        ; player's pick (sight_col_cycle and sight_col_apply, above).
        ; The per-TYPE identity lives in the SHAPES below.
        ; pulse - thin long cross, gap 4
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$07,$77,$77,$77,$77,$70,$00,$00,$00,$77,$77,$77,$77,$77,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        ; beam - fine full-length cross, gap 3
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $07,$77,$77,$77,$77,$77,$77,$00,$00,$07,$77,$77,$77,$77,$77,$77
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        ; military - cross with corner brackets
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$77,$77,$00,$00,$00,$70,$00,$00,$07,$77,$70,$00,$00
        .byte $00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00
        .byte $00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00
        .byte $00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$77,$77,$77,$77,$70,$00,$00,$00,$77,$77,$77,$77,$70,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00
        .byte $00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00
        .byte $00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00,$00,$00,$70,$00,$00
        .byte $00,$00,$00,$77,$77,$00,$00,$00,$70,$00,$00,$07,$77,$70,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        ; mining - chunky short cross, gap 5
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$77,$77,$77,$77,$00,$00,$00,$00,$07,$77,$77,$77,$70,$00
        .byte $00,$00,$77,$77,$77,$77,$00,$00,$00,$00,$07,$77,$77,$77,$70,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$07,$70,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .byte $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
.popseg

; ---------------------------------------------------------------------------
.segment "BSS"
spblb_on:   .res 1                 ; bulb lit state = the sprite z value (0
ecblb_on:   .res 1                 ;   hidden / $0C shown); zeroed in dash_init
ssc_mode:   .res 1                 ; THE STELLAR COMPASS's toggle: nonzero
                                   ;   = the needle on the sun (comp_vec_x16,
                                   ;   DOT). The N key flips it while the
                                   ;   device is aboard (x16-input); ext_sync
                                   ;   zeroes it whenever the device is not
                                   ;   (a load, a new game, OUCH). Zeroed in
                                   ;   dash_init
dash_pwr:   .res 1                 ; THE CONSOLE LATCH: $FF = unpowered, from
                                   ;   the bay's power-down (pwr_off_body,
                                   ;   x16-launch) or BAY (bay_dock_x16) to the
                                   ;   launch tube's last strike (x16-launch);
                                   ;   dash_refresh takes dash_dark while it is
                                   ;   up. Zeroed in dash_init
scan_zoom:  .res 1                 ; the scanner's range: 0 = 1x, 1 = 2x (the
                                   ;   R key, x16-input; back to 1x at BAY,
                                   ;   bay_dock_x16; zeroed in dash_init)
t0:         .res 1                 ; dashbars_update scratch (the energy split)
t1:         .res 1
mslot:      .res 1
blip_n:     .res 1                 ; SCAN: blips drawn so far this frame (0..COUNT)
blip_dir:   .res 1                 ; SCAN: 0 = dot below plane (down), 1 = above (up)
blip_ah:    .res 1                 ; SCAN: a blip record address's high byte
sp_x:       .res 1                 ; SCAN scratch: blip sprite screen x
sp_y0:      .res 1                 ; SCAN scratch: the plane (dish base) row
sp_b7:      .res 1                 ; SCAN scratch: the blip's sprite byte 7
sight_col_idx: .res 1              ; the player's reticle colour pick (index
                                   ;   into sight_col_gb/r; zeroed in
                                   ;   bevel_init - the col_force BSS lesson)
                                   ;   (size + scacol palette offset, from
                                   ;   blip_scacol[TYPE])
