; ===========================================================================
; x16-comms.asm - THE COMMS TERMINAL: a once-per-commander transmission
; screen. On docking, after the bay, a commander past a rank gate whose flag
; (TP bit 5) is clear gets a comms terminal: a flashing INCOMING TRANSMISSION
; on the banner row with RECEIVING nnn% on its right, then a message typed
; slowly on the scanline panel - the body in the light blue and the dim lines
; in the dark blue of the screens palette's idle chart-star slots, spans in
; white - and a key returns to the bay. The flag is set as it plays (TP saves
; with the commander), so it shows once.
;
; THE BANK: BANK_COMMS (9), COMMS.BIN, the hyper bank's pattern - the
; resident hook comms_check_x16 (DOENTRY's LDY #44, scaffold-patched)
; brackets in through bank_call. The payload - the message and a mark,
; assets/comms - is built by tools/build_comms.py: the message
; is stored ENCODED (a rolling XOR against an 8-bit Galois LFSR, taps
; $B8), and cx_next steps the same LFSR to decode a byte at a time as it
; prints; the mark is a 1-bit mask that the receiving phase reveals row
; by row into the panel (the count tracks the rows landed), and the text
; then types over it. The mark's colour is BORROWED: an idle chart-star
; slot repainted to a deep blue for this screen (the market's bar does the
; same); the next screen's palette load puts it back.
; ===========================================================================
.include "x16-defs.inc"
.include "x16-mem.inc"

.import bank_call                  ; x16-bank - the shared bracket
.import TRADEMODE                  ; the seed: clear + view type + key flush
.import CHPR                       ; the seed: print a character at XC / YC
.import TT27                       ; the seed: token 4 = the commander's name
.import pr2                        ; the seed: X to three digits, right-aligned
.import t                          ; the seed: wait for a key
.import TP                         ; the mission byte (bit 5: played)
.import TALLY                      ; the kill count (+1 = the high byte)
.importzp XC, YC                   ; the text cursor
.importzp QQ17                     ; the case flags (0 = caps, for the name)
.importzp DL                       ; the vblank ticker (the frame wait)
.import lcd_force                  ; x16-draw: the panel request (one screen)
.import mus_cut_x16                ; x16-zsm: stop the docking music (it is
                                   ;   still playing under the bay here)
.import text_attr, text_reset_attr ; x16-text: the cell colour
.import cell_addr, tcx, tcy        ; x16-text: an L1 cell's address
.import rowtab_lo, rowtab_hi       ; x16-draw: the bitmap's row bases
.import draw_buf                   ;   and the buffer on show

.export comms_check_x16

CX_BIT       = %00100000          ; TP bit 5
CX_QQ11      = 3                  ; the view type: a terminal (full width)
CX_HDR_ROW   = 1                  ; INCOMING TRANSMISSION - the banner row
                                   ;   (positional accent; cell_addr exempts
                                   ;   view 3 from the title shift)
CX_COL0      = 1                  ; a one-cell margin each side (the wrap
                                   ;   is 38 wide: build_comms.py COLS)
CX_SRC_COL   = 24                 ; SRC: CLASSIFIED, ending at column 38
CX_RX_COL    = 24                 ; RECEIVING nnn%, ending at column 37 so
                                   ;   the typewriter's block parks inside
                                   ;   the margin
CX_PCT_COL   = 34                 ;   the digits (three, right-aligned)
CX_ROW0      = 3                  ; the message's first row (row 2 is the
                                   ;   gap under the header)
CX_PACE      = 1                  ; frames a printed character holds
CX_BEAT      = 30                 ; frames an escape-5 pause holds
CX_FLASH     = 8                  ; frames per header flash phase
CX_RX_HOLD   = 30                 ; frames the count rests at 100%
CX_MARK_COL  = 11                 ; the mark's colour: S_STAR_F's slot, idle
                                   ;   here, repainted to CX_MARK_RGB
CX_MARK_GB   = $35                ; #235 - GGGGBBBB, then 0000RRRR
CX_MARK_R    = $02
TXT_WHITE     = 1                  ; x16-text's attributes: S_BODY, the spans
TXT_LTCYAN    = 2                  ;   the banner's own accent
CX_BLUE_LT    = 10                 ; S_STAR_B #6AF: the body (a chart-star
                                   ;   slot, idle on a screen with no chart)
CX_BLUE_DK    = 9                  ; S_STAR_O #48F: the dim lines

.segment "CODE"

; comms_check_x16 - DOENTRY's hook (its LDY #44 before the bay's beat,
; patched): the transmission plays once, for a commander past the rank
; gate whose flag is clear; then the instruction the patch replaced.
comms_check_x16:
        lda     TP
        and     #CX_BIT
        bne     @no
        lda     TALLY+1            ; the rank gate: the kill count's high byte
        cmp     #2                 ;   at 2 or more (the status ladder's st4:
        bcc     @no                ;   one high byte is a rank short)
        jsr     bank_call
        .word   comms_body
        .byte   BANK_COMMS
@no:    ldy     #12                ; the patched instruction: the bay's beat - a
        rts                        ;   breath (0.2 s), as the console's
                                   ;   power-down holds the bay first; the BBC's
                                   ;   44 (0.88 s) would read as a pause after
                                   ;   the dials go out

.segment "COMMSHDR"
        .word   $A000              ; KERNAL LOAD header: the body lands here

.segment "COMMSBANK"

comms_body:
        jsr     mus_cut_x16        ; the waltz ends before the terminal, dead:
                                   ;   the transmission breaks in on it (the
                                   ;   docking fade is for every other dock)
        lda     TP                 ; once per commander
        ora     #CX_BIT
        sta     TP
        lda     #1
        sta     lcd_force          ; the scanline panel for this screen
        lda     #CX_QQ11
        jsr     TRADEMODE          ; clear, the view type, the key flush
        stz     VERA_CTRL          ; the borrowed slot: the mark's deep blue
        lda     #<(VRAM_PALETTE + CX_MARK_COL * 2)
        sta     VERA_ADDR_L
        lda     #>(VRAM_PALETTE + CX_MARK_COL * 2)
        sta     VERA_ADDR_M
        lda     #ADDRH_PAL
        sta     VERA_ADDR_H
        lda     #CX_MARK_GB
        sta     VERA_DATA0
        lda     #CX_MARK_R
        sta     VERA_DATA0
        lda     #<cx_text         ; the decoder to the text's start (the
        sta     cx_ld+1           ;   bank stays loaded: a second commander
        lda     #>cx_text         ;   in one session starts over)
        sta     cx_ld+2
        lda     #CX_SEED
        sta     cx_key
        ; --- the header: INCOMING TRANSMISSION, RECEIVING on its right ---
        lda     #CX_HDR_ROW
        sta     YC
        lda     #CX_COL0
        sta     XC
        ldx     #<cx_hdr
        ldy     #>cx_hdr
        jsr     cx_puts
        lda     #CX_RX_COL
        sta     XC
        ldx     #<cx_rx
        ldy     #>cx_rx
        jsr     cx_puts
        ; --- receiving: the mark lands row by row while the header flashes
        ;     and the count tracks the rows ---
        lda     #<cx_mark          ; the mask pointer to the first row
        sta     cx_mk+1
        lda     #>cx_mark
        sta     cx_mk+2
        stz     cx_row
        stz     cx_acc
        stz     cx_acc+1
        stz     cx_pct
        stz     cx_frame
@rx:    jsr     cx_wait
        inc     cx_frame
        lda     cx_frame
        and     #CX_FLASH-1
        bne     @nofl
        lda     cx_frame
        and     #CX_FLASH
        beq     @lit
        lda     #0                 ; the dark phase: attribute 0, nothing
        bra     @fl
@lit:   lda     #TXT_LTCYAN
@fl:    jsr     cx_flash
@nofl:  lda     cx_frame          ; a row most frames, a hold every
        and     #%00000111         ;   eighth (the jitter)
        beq     @rx
        lda     cx_row
        cmp     #CX_MARK_H
        bcs     @rxdone            ; every row landed
        jsr     cx_mark_row        ; the next row into the panel
        clc                        ; the count: rows * 100 / H, kept as
        lda     cx_acc             ;   an accumulator of 100 a row that
        adc     #100               ;   sheds H per percent (100 < H, so
        sta     cx_acc             ;   at most one percent a row; exactly
        lda     cx_acc+1           ;   100 at the last row)
        adc     #0
        sta     cx_acc+1
        sec
        lda     cx_acc
        sbc     #CX_MARK_H
        tax
        lda     cx_acc+1
        sbc     #0
        bcc     @rx                ; under H: no percent yet
        sta     cx_acc+1
        stx     cx_acc
        inc     cx_pct
        jsr     cx_show_pct
        bra     @rx
@rxdone:
        ldx     #CX_RX_HOLD        ; the count rests at 100%
        jsr     cx_waitx
        lda     #TXT_LTCYAN        ; the header stays lit
        jsr     cx_flash
        lda     #CX_HDR_ROW       ; RECEIVING -> SRC: CLASSIFIED
        sta     YC
        lda     #CX_SRC_COL
        sta     XC
        ldx     #<cx_src
        ldy     #>cx_src
        jsr     cx_puts
        ; --- the message, decoded and typed ---
        lda     #CX_ROW0
        sta     YC
        lda     #CX_COL0
        sta     XC
        lda     #CX_BLUE_LT
        sta     text_attr
@msg:   jsr     cx_next
        beq     @done              ; 0: the end
        cmp     #13
        beq     @nl
        cmp     #8
        bcs     @chr
        cmp     #1
        beq     @name
        cmp     #5
        beq     @beat
        tax                        ; 2, 3, 4: the attributes
        lda     cx_attr-2,x
        sta     text_attr
        bra     @msg
@chr:   jsr     CHPR
        ldx     #CX_PACE
        jsr     cx_waitx
        bra     @msg
@nl:    inc     YC
        lda     #CX_COL0
        sta     XC
        bra     @msg
@name:  stz     QQ17               ; the commander's name, in caps
        lda     #4                 ; TT27's token 4
        jsr     TT27
        bra     @msg
@beat:  ldx     #CX_BEAT
        jsr     cx_waitx
        bra     @msg
@done:  jsr     t                  ; a key returns to the bay
        jmp     text_reset_attr

cx_attr:
        .byte   TXT_WHITE, CX_BLUE_LT, CX_BLUE_DK  ; escapes 2, 3, 4: the
                                   ;   spans, the body, dim

; cx_next - A = the next decoded byte of the message (Z set at the end)
cx_next:
        lda     cx_key            ; the LFSR: Galois right, taps $B8
        lsr     a
        bcc     :+
        eor     #$B8
:       sta     cx_key
cx_ld: lda     cx_text           ; (the operand advances per byte)
        eor     cx_key
        inc     cx_ld+1
        bne     :+
        inc     cx_ld+2
:       cmp     #0
        rts

; cx_puts - print the 0-terminated string at Y:X at XC / YC, via CHPR
cx_puts:
        stx     cx_ps+1
        sty     cx_ps+2
cx_ps: lda     cx_hdr            ; (the operand is set per call)
        beq     @out
        jsr     CHPR
        inc     cx_ps+1
        bne     cx_ps
        inc     cx_ps+2
        bra     cx_ps
@out:   rts

; cx_show_pct - the count at CX_PCT_COL on the header row, three digits
cx_show_pct:
        lda     #CX_HDR_ROW
        sta     YC
        lda     #CX_PCT_COL
        sta     XC
        ldx     cx_pct
        clc                        ; C set would print a decimal point
        jsr     pr2
        lda     #'%'               ; reprinted after the digits: the typewriter's
        jmp     CHPR               ;   block parks on the next cell and erases it

; cx_mark_row - the mask's row cx_row into bitmap row CX_MARK_Y + cx_row,
; CX_MARK_COL over the panel: each mask byte is eight pixels, four VRAM
; bytes, read through DATA0 and written back through DATA1 (both at the
; same address, +1) so the panel's stripes stay around the lines. The mask
; pointer is the load's operand, advanced a row at a time.
cx_mark_row:
        lda     #CX_MARK_Y
        clc
        adc     cx_row
        tay
        lda     rowtab_lo,y
        clc
        adc     #CX_MARK_X_BYTE
        sta     cx_tmp
        lda     rowtab_hi,y
        adc     #0
        sta     cx_tmp2
        lda     draw_buf
        ora     #ADDRH_INC1
        ldx     #1                 ; ADDR1 first, then ADDR0 (CTRL ends 0)
@addr:  stx     VERA_CTRL
        sta     VERA_ADDR_H
        pha
        lda     cx_tmp
        sta     VERA_ADDR_L
        lda     cx_tmp2
        sta     VERA_ADDR_M
        pla
        dex
        bpl     @addr
        ldy     #0
cx_mkb:                            ; (a global: cx_mk below ends the local
                                   ;   scope, and the loop branches back)
cx_mk:  lda     cx_mark,y          ; (the operand advances a row at a time)
        sta     cx_bits
        ldx     #4
@pair:  lda     VERA_DATA0         ; the panel's two pixels
        asl     cx_bits
        bcc     :+
        and     #$0F
        ora     #CX_MARK_COL << 4  ; the left pixel
:       asl     cx_bits
        bcc     :+
        and     #$F0
        ora     #CX_MARK_COL       ; the right pixel
:       sta     VERA_DATA1
        dex
        bne     @pair
        iny
        cpy     #CX_MARK_W_BYTES
        bne     cx_mkb
        clc                        ; the next row's mask
        lda     cx_mk+1
        adc     #CX_MARK_W_BYTES
        sta     cx_mk+1
        bcc     :+
        inc     cx_mk+2
:       inc     cx_row
        rts

; cx_flash - the header's 21 cells take attribute A (0 = dark)
cx_flash:
        sta     cx_tmp
        lda     #CX_COL0
        sta     tcx
        lda     #CX_HDR_ROW
        sta     tcy
        jsr     cell_addr          ; ADDR0 at the cell, +1 auto-increment
        ldx     #21
@c:     bit     VERA_DATA0         ; past the character
        lda     cx_tmp
        sta     VERA_DATA0         ; the attribute
        dex
        bne     @c
        rts

; cx_waitx - X frames; cx_wait - one (the WSCAN idiom on DL)
cx_waitx:
        jsr     cx_wait
        dex
        bne     cx_waitx
        rts
cx_wait:
        stz     DL
@w:     lda     DL
        beq     @w
        rts

cx_hdr: .byte "INCOMING TRANSMISSION", 0
cx_rx:  .byte "RECEIVING   0%", 0
cx_src: .byte "SRC: CLASSIFIED", 0

cx_key:   .res 1                  ; the LFSR state
cx_pct:   .res 1                  ; the receiving count
cx_frame: .res 1                  ; frames into the receiving phase
cx_tmp:   .res 1
cx_tmp2:  .res 1
cx_row:   .res 1                  ; mark rows landed
cx_acc:   .res 2                  ; the count's accumulator
cx_bits:  .res 1                  ; the mask byte being shifted out

.include "comms_text.inc"            ; out/: CX_SEED, cx_text (encoded)
.include "comms_mark.inc"          ; out/: the mark, a 1-bit mask (the reveal)
