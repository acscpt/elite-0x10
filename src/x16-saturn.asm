; ===========================================================================
; x16-saturn.asm - the Saturn loading-screen splash (boot-only, BANK-RESIDENT).
;
; The splash's code AND its plot data are co-located in one boot bank: the
; BOOT segment (this file) is linked to run at $A000 and emitted to
; out/boot-bank.bin (alongside out/elite.prg). The bootstrap in x16-boot.asm
; KERNAL-LOADs that file into BOOT_BANK, maps it, and runs the boot's tail
; from it: boot_bank_run calls this splash, then the one-shot setup routines
; the other modules place in segment BOOT. When that returns, the bank is free
; to repurpose. Nothing here survives into gameplay - it is boot-only code, so
; it lives and dies with the bank rather than squatting in low RAM.
;
; Running from the bank is self-contained: the CPU fetches these instructions
; from the $A000 window and reads the plot records from the same window via
; (sp),Y, and the only calls are to VERA I/O ($9F2x, always mapped) and local
; helpers in this same segment. No KERNAL call, no cross-bank reference.
; ===========================================================================

.include "x16-defs.inc"
.include "x16-mem.inc"             ; bank + VRAM addresses (boot_load_tab)

PACE = 20                          ; plots streamed per vblank
SAT_HOLD_SECS = 3                  ; the finished picture holds this long
                                   ;   before the boot moves on (the replay
                                   ;   itself takes ~1 s)

.export saturn_splash

; --- Boot-bank load-address header. KERNAL LOAD (secondary 0) reads and strips
;     the first two bytes of the file as the load address, landing the BOOT
;     segment body at $A000. The BOOTHDR segment is placed at $9FFE in the cfg,
;     so these two bytes lead the file. ---
.segment "BOOTHDR"
        .word   $A000

.segment "BOOT"

; ---------------------------------------------------------------------------
; saturn_splash - the whole splash, run from the bank: set the palette, clear
;   to black, replay the plot list dot-by-dot, then hold the finished
;   picture for SAT_HOLD_SECS before returning.
; ---------------------------------------------------------------------------
saturn_splash:
        jsr     sat_palette
        jsr     sat_clear
        ; fall through into the replay

sat_animate:
        lda     #BOOT_BANK             ; (re)assert the bank we are running from
        sta     RAM_BANK
        lda     #$01                   ; enable the VERA VSYNC status for pacing
        sta     VERA_IEN
        lda     satplot_data+0         ; cnt = record count (16-bit)
        sta     cnt
        lda     satplot_data+1
        sta     cnt+1
        lda     #<(satplot_data+2)     ; sp -> first record
        sta     sp
        lda     #>(satplot_data+2)
        sta     sp+1
        lda     #PACE
        sta     pace
@loop:
        lda     cnt                    ; done when cnt == 0
        ora     cnt+1
        beq     @done

        stz     VERA_CTRL              ; DCSEL0, ADDR0
        ldy     #0
        lda     (sp),y                 ; offset lo
        sta     VERA_ADDR_L
        iny
        lda     (sp),y                 ; offset mid
        sta     VERA_ADDR_M
        stz     VERA_ADDR_H            ; increment 0 -> read + write the same byte
        lda     VERA_DATA0             ; old byte
        iny
        and     (sp),y                 ; & mask (keep the other pixel)
        sta     tmp
        iny
        lda     (sp),y                 ; colour in its nibble
        ora     tmp
        sta     VERA_DATA0             ; write the new byte (address unchanged)

        lda     sp                     ; sp += 4
        clc
        adc     #4
        sta     sp
        bcc     @s
        inc     sp+1
@s:
        lda     cnt                    ; cnt -= 1 (16-bit)
        bne     @nz
        dec     cnt+1
@nz:    dec     cnt

        dec     pace                   ; pace: PACE plots then wait a vblank
        bne     @loop
        lda     #PACE
        sta     pace
        jsr     sat_wait_vsync
        bra     @loop
@done:                                 ; the finished picture holds
        ldx     #SAT_HOLD_SECS
@sec:   ldy     #60                    ; a second of vblanks (59.94 Hz)
@vbl:   jsr     sat_wait_vsync         ; (touches A only)
        dey
        bne     @vbl
        dex
        bne     @sec
        rts

; ---------------------------------------------------------------------------
; sat_palette - write the 16-entry Saturn palette to VERA palette RAM ($1FA00).
;   Entry = 2 bytes: byte0 = (G<<4)|B, byte1 = R (4bpp per channel).
; ---------------------------------------------------------------------------
sat_palette:
        stz     VERA_CTRL
        stz     VERA_ADDR_L            ; $1FA00
        lda     #$FA
        sta     VERA_ADDR_M
        lda     #ADDRH_PAL             ; incr +1, bit 16 = 1
        sta     VERA_ADDR_H
        ldx     #0
@l:     lda     saturn_pal,x
        sta     VERA_DATA0
        inx
        cpx     #32
        bne     @l
        rts

; ---------------------------------------------------------------------------
; sat_clear - zero the 38400 bytes of the 4bpp bitmap (black background).
; ---------------------------------------------------------------------------
sat_clear:
        stz     VERA_CTRL
        stz     VERA_ADDR_L
        stz     VERA_ADDR_M
        lda     #ADDRH_INC1            ; $00000, increment +1
        sta     VERA_ADDR_H
        ldx     #150                   ; 150 * 256 = 38400
        ldy     #0
@l:     stz     VERA_DATA0
        iny
        bne     @l
        dex
        bne     @l
        rts

; ---------------------------------------------------------------------------
; sat_wait_vsync - poll the VERA VSYNC status (works under SEI).
; ---------------------------------------------------------------------------
sat_wait_vsync:
        lda     #$01
        sta     VERA_ISR               ; write-1-to-clear
@w:     lda     VERA_ISR
        and     #$01
        beq     @w
        rts

; 16-entry Saturn palette (byte0 = (G<<4)|B, byte1 = R): 0 black, 1 red,
; 2 yellow, 3..10 dim-grey -> white, 11..15 black. Mirrors build_saturn.py.
saturn_pal:
        .byte   $00,$00, $00,$0F, $F0,$0F, $44,$04
        .byte   $66,$06, $88,$08, $AA,$0A, $BB,$0B
        .byte   $CC,$0C, $DD,$0D, $FF,$0F, $00,$00
        .byte   $00,$00, $00,$00, $00,$00, $00,$00

; --- Plot list, co-located in the bank right after the code. build_saturn.py
;     emits SATPLOTS.BIN as [2-byte PRG header][2-byte count][N x 4-byte record];
;     ",2" skips the PRG header, so satplot_data+0 = count, +2 = first record. ---
satplot_data:
        .incbin "out/SATPLOTS.BIN", 2

; ---------------------------------------------------------------------------
; boot_load_tab - THE LOAD CHAIN AS DATA: one row per KERNAL-LOAD, walked by
; the resident boot_loads driver (x16-boot). Row: namelen, target RAM bank
; ($FF = VRAM/leave), LOAD A-mode (0 = CPU, 2/3 = VRAM bank 0/1), the 16-bit
; address, then the filename bytes. Terminated by a zero length. In the boot
; bank, it costs the resident binary nothing.
; ---------------------------------------------------------------------------
.export boot_load_tab
boot_load_tab:
        .byte   10, TOKEN_BANK, 0
        .word   $A000
        .byte   "TOKENS.BIN"
        .byte   10, BANK_DISKIO, 0
        .word   $A000
        .byte   "FILEIO.BIN"
        .byte   11, BANK_SCREENS, 0
        .word   $A000
        .byte   "SCRBANK.BIN"
        .byte   12, BANK_DOCKED, 0
        .word   $A000
        .byte   "DOCKBANK.BIN"
        .byte   11, $FF, 3
        .word   VRAM_SCANNER & $FFFF
        .byte   "SCANNER.BIN"
        .byte   12, $FF, 2
        .word   VRAM_SCANNER2 & $FFFF
        .byte   "SCANNER2.BIN"
        .byte   12, $FF, 2
        .word   VRAM_DASHBARS & $FFFF
        .byte   "DASHBARS.BIN"
        .byte   12, $FF, 2
        .word   VRAM_MISSILES & $FFFF
        .byte   "MISSILES.BIN"
        .byte   11, $FF, 2
        .word   VRAM_DASHSPR & $FFFF
        .byte   "DASHSPR.BIN"
        .byte   9, $FF, 2
        .word   VRAM_BLIPS & $FFFF
        .byte   "BLIPS.BIN"
        .byte   12, $FF, 2
        .word   VRAM_TRUMBLES & $FFFF
        .byte   "TRUMBLES.BIN"
        .byte   9, $FF, 2
        .word   VRAM_BEVEL & $FFFF
        .byte   "BEVEL.BIN"
        .byte   10, $FF, 3
        .word   VRAM_DASHSTATIC & $FFFF
        .byte   "STATIC.BIN"
        .byte   10, $FF, 3
        .word   $FA20
        .byte   "SPRPAL.BIN"
        .byte   10, $FF, 3
        .word   $FC00
        .byte   "SPRATR.BIN"
        .byte   8, $FF, 3
        .word   VRAM_MNEM & $FFFF
        .byte   "MNEM.BIN"
        .byte   12, BANK_DASHBASE, 0
        .word   $A000
        .byte   "DASHBASE.BIN"
        .byte   9, BANK_HYPER, 0
        .word   $A000
        .byte   "HYPER.BIN"
        .byte   10, BANK_HANGAR, 0
        .word   $A000
        .byte   "HANGAR.BIN"
        .byte   10, BANK_LAUNCH, 0
        .word   $A000
        .byte   "LAUNCH.BIN"
        .byte   9, BANK_COMMS, 0
        .word   $A000
        .byte   "COMMS.BIN"
        .byte   9, BANK_ROUTE, 0
        .word   $A000
        .byte   "ROUTE.BIN"
        .byte   11, BANK_MISSIONS, 0
        .word   $A000
        .byte   "MISSION.BIN"
        .byte   12, BANK_CONTRACTS, 0
        .word   $A000
        .byte   "CONTRACT.BIN"
        .byte   11, BANK_CONTEXT, 0
        .word   $A000
        .byte   "CONTEXT.BIN"
        .byte   10, BANK_CONSTR, 0
        .word   $A000
        .byte   "CONSTR.BIN"
        .byte   9, BANK_VOICE, 0
        .word   $A000
        .byte   "VOICE.BIN"
        .byte   10, BANK_ZSMKIT, 0
        .word   $A000
        .byte   "ZSMKIT.BIN"
        .byte   10, BANK_MUSIC, 0
        .word   $A000
        .byte   "DANUBE.ZSM"
        .byte   9, BANK_TITLE, 0
        .word   $A000
        .byte   "TITLE.ZSM"
        .byte   9, BANK_ABOUT, 0
        .word   $A000
        .byte   "ABOUT.BIN"
        .byte   11, BANK_BLUEPRINTS, 0
        .word   $A000
        .byte   "BLUEPRT.BIN"
        .byte   0

; THE VRAM copy table (tools/build_vram_table.py): when the disk holds
; ELITE-0X10.DAT - every bank image in one file plus the VRAM assets in its
; tail banks - the resident boot loads it with one KERNAL LOAD into bank 1 and
; then walks this table (boot_copies, resident: a source bank mapped would
; unmap code here), copying each asset from its bank into VRAM. Eight bytes a
; row: source bank, source address, VRAM address (three bytes), length; a zero
; bank ends it.
.export pkg_copy_tab
.include "package_tab.inc"

; The copier itself: assembled here (the boot bank) into the BOOTCOPY
; segment, whose RUN address is $0400 - x16-boot bounces it there and
; calls it. Walks pkg_copy_tab a row at a time with BOOT_BANK mapped,
; then maps the row's source bank and streams its bytes into VRAM through
; ADDR0 with increment 1, stepping to the next bank at $C000. All state in
; the KERNAL's boot-time zero page scratch ($22 on), no BSS.
.segment "BOOTCOPY"
bc_row  = $22                      ; the table cursor (2)
bc_src  = $24                      ; the source pointer (2)
bc_bank = $26                      ; the source bank
bc_vram = $27                      ; the VRAM address (3)
bc_len  = $2A                      ; the length (2)
boot_copies_body:
        lda     #<pkg_copy_tab
        sta     bc_row
        lda     #>pkg_copy_tab
        sta     bc_row+1
@next:  lda     #BOOT_BANK
        sta     RAM_BANK
        ldy     #0
        lda     (bc_row),y         ; the source bank; 0 ends
        bne     @row
        rts
@row:   sta     bc_bank
        iny
        lda     (bc_row),y         ; the source address
        sta     bc_src
        iny
        lda     (bc_row),y
        sta     bc_src+1
        iny
        lda     (bc_row),y         ; the VRAM address
        sta     bc_vram
        iny
        lda     (bc_row),y
        sta     bc_vram+1
        iny
        lda     (bc_row),y
        sta     bc_vram+2
        iny
        lda     (bc_row),y         ; the length
        sta     bc_len
        iny
        lda     (bc_row),y
        sta     bc_len+1
        lda     bc_row             ; the next row
        clc
        adc     #8
        sta     bc_row
        bcc     :+
        inc     bc_row+1
:       stz     VERA_CTRL
        lda     bc_vram
        sta     VERA_ADDR_L
        lda     bc_vram+1
        sta     VERA_ADDR_M
        lda     bc_vram+2
        ora     #ADDRH_INC1
        sta     VERA_ADDR_H
        lda     bc_bank
        sta     RAM_BANK
        ldy     #0
@cp:    lda     (bc_src),y
        sta     VERA_DATA0
        inc     bc_src
        bne     :+
        inc     bc_src+1
        lda     bc_src+1
        cmp     #$C0               ; the window's end: the next bank
        bne     :+
        lda     #$A0
        sta     bc_src+1
        inc     RAM_BANK
:       lda     bc_len             ; 16-bit down-count
        bne     :+
        dec     bc_len+1
:       dec     bc_len
        lda     bc_len
        ora     bc_len+1
        bne     @cp
        jmp     @next
