; ===========================================================================
; x16-screens.asm - COLD screen code, resident in BANK_SCREENS (bank 3).
;
; Everything here runs only on the docked / F-screens or at screen transitions
; - never in steady-state flight - so it lives in the HiRAM window and costs
; low RAM nothing. Callers reach it through low-RAM trampolines (guard +
; scr_push / body / tok_pop) at the original names in x16-draw / x16-text;
; intra-bank calls (banner -> lcd_span_fill) are direct. The in-RAM bank stack
; makes the bracket safe inside DETOK's TOKEN_BANK bracket and vice versa
; (x16-bank.asm).
;
; Rules for code in this file:
;   - low RAM (variables, tables, helpers like pal_window15 / cell_addr)
;     is always visible - call and read it freely; a tail-jmp to low RAM
;     is fine (the rts returns to the trampoline, which pops the bank);
;   - NEVER remap RAM_BANK in here, and never call anything that does
;     without the bank stack (DETOK et al. are bank-stack-safe);
;   - additions must be COLD: if flight can reach it, it does not belong.
;
; The file emits out/screens-bank.bin (SCRHDR $00 $A0 + the bank body), staged
; as SCRBANK.BIN and KERNAL-LOADed into BANK_SCREENS at boot - the BOOTBANK
; pattern, its second tenant. It also emits the DOCKED bank's header (DOCKHDR:
; out/docked-bank.bin, BANK_DOCKED = 4) and one routine for that bank, the
; disc menu's sve_rule_x16: docked-only code lives in bank 4 beside the seed's
; save flow (the seed's [bank-move] stubs), and only code in that bank calls
; it.
; ===========================================================================

.include "x16-defs.inc"
.include "x16-mem.inc"

.export set_screen_palette_body
.export lcd_clear_band_body, brief_comms_body, lcd_view_maybe_body
.export gal_frame_x16              ; TT22's chart frame (in-bank divert)
.export loc_frame_x16              ; TT23's stretched rule (in-bank divert)
.import rt_shown                   ; x16-route: a route is on the chart
.import NLIN                       ; the title rule + cursor advance (gal_frame)
.import NLIN3                      ; the title-token print + rule (loc_frame)
.import DETOK                      ; the extended-token printer (wrapped)
.export chart_rule_x16             ; the raw rule (menubox_x16, x16-draw)
.export sve_rule_x16               ; SVE's menu divert (BANK_DOCKED, with SVE)
.export banner_black_body
.export tw_tick_body, tw_erase_body
.export title_nwshp, title_mveit, title_seam  ; TITLE's calls (in this bank)

.import pal_window15               ; x16-draw - the shared window-15 tail
.import dashbase_palette
.import fill_y0, fill_y1, fill_pat, fill_eor
.import draw_buf, dmin, dmax
.import lcd_on, banner_done
.import scanner_anim               ; x16-draw - keep the scanner sweeping
.import snd_tty_on, snd_tty_vol0   ; x16-sound - the teletype voice's flag
                                   ;   and its volume off
.import cell_addr                  ; x16-text - tilemap cell addressing
.import tcx, tcy, tw_cx, tw_cy, tw_have, tw_div
.import rowtab_lo, rowtab_hi       ; x16-draw - row VRAM bases (+VIEW_X_BYTE)
.import lcd_force                  ; x16-draw - the briefing's opt-in latch
.import bank_call                  ; x16-bank - the shared bracket
.import NWSHP, MVEIT               ; the seed - add a ship, move a ship
.import ll9_title_seam             ; x16-draw - the title's frame seam and LL9
.importzp Y1
.importzp XC
.importzp DL
.importzp QQ11

.segment "SCRHDR"
        .byte   $00, $A0           ; KERNAL LOAD header: body lands at $A000

.segment "DOCKHDR"                 ; the docked bank's header (DOCKBANK.BIN)
        .byte   $00, $A0

.segment "SCRBANK"

; set_screen_palette - WINDOW 0 for the DOCKED and F-SCREENS. Same sixteen
;   slots, a different table: these screens are static text over an LCD panel
;   and have no use for the flight palette's dust / sun shades, and flight has
;   no use for a screen's text ramp. Splitting them frees slots on BOTH sides.
;   Window 15 (the dash band) is shared, programmed by the tail below.
set_screen_palette_body:
        stz     VERA_CTRL
        lda     #<VRAM_PALETTE
        sta     VERA_ADDR_L
        lda     #>VRAM_PALETTE
        sta     VERA_ADDR_M
        lda     #ADDRH_PAL
        sta     VERA_ADDR_H
        ldx     #0
@s:     lda     screen_palette,x
        sta     VERA_DATA0
        inx
        cpx     #32
        bne     @s
        jmp     pal_window15       ; the shared window-15 tail stays in low
                                   ;   RAM (the flight path enters it too);
                                   ;   its rts returns to the trampoline,
                                   ;   which pops the bank

; ---------------------------------------------------------------------------
; lcd_clear_band - fx_clear_view's counterpart for the screens: repaint the
;   dirty band with the LCD stripe instead of clearing it to black, so an
;   animated non-space view leaves the panel intact behind it. Keyed to
;   ABSOLUTE row parity, so the band rejoins the phase the full-view fill laid
;   down rather than restarting it and shearing the lines.
; ---------------------------------------------------------------------------
lcd_clear_band_body:
        ldx     draw_buf
        lda     dmin,x
        sta     fill_y0
        lda     dmax,x
        inc     a
        sta     fill_y1
        lda     #$FF               ; reset the pair (this buffer is clean)
        sta     dmin,x
        stz     dmax,x
        lda     fill_y0
        and     #1                 ; even row lit, odd row black
        beq     @even
        stz     fill_pat
        bra     @go
@even:  lda     #$88               ; S_LCD (slot 8, the compacted table)
        sta     fill_pat
@go:    lda     #$88
        sta     fill_eor
        jmp     lcd_span_fill

; gal_frame_x16 - TT22's title `JSR NLIN` diverted here (in-bank), so the
;   whole frame is up before a dot prints: the banner and rule as before (NLIN
;   - low RAM, no bracket needed from the bank), both rules raw full width
;   (rows 23 and 153), then FRAME the chart area: two 2-px bars at x 30-31 and
;   288-289 dropping from under the title rule (row 23) to the bottom rule
;   (row 153), in the rule's own S_RULE slot. The star field lives at 32..287,
;   so the bars sit just outside it, tying the two stretched rules into a
;   frame. Straight VERA byte columns (each bar is one whole byte at 4 bpp),
;   increment +160 a row, into the live buffer.
; ---------------------------------------------------------------------------
GALF_TOP  = 24                     ; the first bar row (under the title rule)
GALF_ROWS = 129                    ; ...through row 152 (above the bottom)

gal_frame_x16:
        stz     rt_shown           ; a chart drawn afresh: x16-route has not
                                   ;   seen it yet, and no route is on it
        jsr     NLIN               ; the banner + the biased narrow top rule
                                   ;   (absorbed by the raw one below), and the
                                   ;   BBC's cursor advance. Diverted at the
                                   ;   TITLE, not the chart's end: the whole
                                   ;   frame is up before a single dot prints
                                   ;   (no popping chrome; the late JSR NLIN5
                                   ;   redraws its narrow bottom rule invisibly
                                   ;   over ours).
        lda     #23
        jsr     chart_rule_x16     ; the top rule, raw full width
        lda     #153
        jsr     chart_rule_x16     ; the bottom rule likewise
        lda     #<(GALF_TOP * 160 + 15)
        ldx     #>(GALF_TOP * 160 + 15)
        jsr     @bar               ; the left bar (x 30-31)
        lda     #<(GALF_TOP * 160 + 144)
        ldx     #>(GALF_TOP * 160 + 144)
@bar:   stz     VERA_CTRL
        sta     VERA_ADDR_L
        stx     VERA_ADDR_M
        lda     draw_buf
        ora     #FXA_ROWSTEP       ; +160 auto-increment, bit 16 = draw_buf
        sta     VERA_ADDR_H
        ldy     #GALF_ROWS
        lda     #$55               ; S_RULE in both nibbles
@col:   sta     VERA_DATA0
        dey
        bne     @col
        rts

.pushseg
.segment "DOCKBANK"                ; docked-only: SVE's bank (BANK_DOCKED)

; sve_rule_x16 - SVE's menu print diverted here. The menu token draws its own
;   full-width bar now (JMTB token 11 -> menubox_x16, x16-draw), so this
;   divert's job is the AFTER-pass: the option numbers go the number yellow -
;   token text prints in the body colour, and only BPRNT digits ride the
;   yellow bracket, so the menu's digits are swept on the L1 map once the
;   token has printed.
sve_rule_x16:
        jsr     DETOK              ; the menu, chrome and all
mnu_digits:
        ldy     #2                 ; the body rows (the title stays cyan)
@row:   stz     VERA_CTRL
        tya
        lsr     a                  ; the L1 map: row * 128; C = the odd bit
        ora     #>VRAM_L1_MAP      ; the base's low bits are clear, and ORA
        sta     VERA_ADDR_M        ;   keeps C (a CLC+ADC here would cost the
        lda     #0                 ;   odd rows their half-page)
        ror     a                  ; (row & 1) * 128
        sta     VERA_ADDR_L
        lda     #%00010000         ; +1 auto-increment, bit 16 = 0 (the
                                   ;   L1 map at $0D000)
        sta     VERA_ADDR_H
        ldx     #40
@cell:  lda     VERA_DATA0         ; the cell's character (addr -> attr)
        cmp     #'0'
        bcc     @skip
        cmp     #'9'+1
        bcs     @skip
        lda     #3                 ; TXT_YELLOW = S_NUM (x16-text)
        sta     VERA_DATA0         ; the attribute (addr -> next char)
        bra     @nx
@skip:  bit     VERA_DATA0         ; not a digit: step past the attribute
@nx:    dex
        bne     @cell
        iny
        cpy     #16
        bne     @row
        rts
.popseg

; loc_frame_x16 - TT23's `JSR NLIN3` diverted here (A = the title token,
;   which NLIN3 consumes as ever): the short-range chart's rule stretches
;   the same raw way (row 19; no side bars - there is no bottom rule to
;   close a frame).
loc_frame_x16:
        stz     rt_shown           ; a chart drawn afresh: x16-route has not
                                   ;   seen it yet (A, the token, survives)
        jsr     NLIN3
        lda     #19
                                   ; FALLS INTO chart_rule_x16

; chart_rule_x16 - one full-width rule on pixel row A, drawn RAW (bytes 1..158
;   = x 2..317, the wide terminals' 2px insets) so it shares the side bars'
;   coordinate space: the chart views are biased +32 and a wide rule through
;   the line core would land shifted. Absorbs the biased 256-window rule NLIN2
;   drew on the same row.
chart_rule_x16:
        tay
        stz     VERA_CTRL
        lda     rowtab_lo,y
        clc
        adc     #1                 ; byte 1 = x 2..3
        sta     VERA_ADDR_L
        lda     rowtab_hi,y
        adc     #0
        sta     VERA_ADDR_M
        lda     draw_buf
        ora     #%00010000         ; +1 auto-increment, bit 16 = draw_buf
        sta     VERA_ADDR_H
        ldx     #158               ; ...through byte 158 = x 316..317
        lda     #$55               ; S_RULE in both nibbles
@rr:    sta     VERA_DATA0
        dex
        bne     @rr
        rts

; ---------------------------------------------------------------------------
; brief_comms_x16 - BRIEF's replaced `LDA #13`. View type 13 means "a rotating
;   ship fills the window" and three routines use it: TITLE, DEATH and BRIEF.
;   The first two are a ship in the void and stay black; the briefing is an
;   incoming GalCop transmission, so it takes the lit panel and the typewriter.
;   Raises the request, then supplies the view number the LDA was there to load.
;   Kept clear of any fall-through path - it is reached only by its own JSR.
; ---------------------------------------------------------------------------
brief_comms_body:
        lda     #1
        sta     lcd_force
        lda     #VIEW_SHIP         ; the value the patched LDA supplied
        rts

; ---------------------------------------------------------------------------
; lcd_view_maybe - does THIS screen get the lit panel? Space view no; the
;   rotating-ship views no, unless the ship is a transmission.
; ---------------------------------------------------------------------------
lcd_view_maybe_body:
        lda     QQ11               ; the space view keeps its black void...
        beq     @novoid
        cmp     #VIEW_SHIP         ; ...and so do the rotating-ship screens,
        bne     @panel             ;   unless the ship is a TRANSMISSION
        lda     lcd_force
        beq     @novoid
@panel: lda     #1                 ; latch it for the per-frame clear, which
        sta     lcd_on             ;   runs after the title clears QQ11
        stz     banner_done        ; a fresh screen has its banner to come
        bra     lcd_fill_view
@novoid:
        stz     lcd_on
        rts

; ---------------------------------------------------------------------------
; lcd_fill_view / lcd_span_fill - paint the VIEWPORT rows of the current draw
;   buffer as the dashboard's own screen: entry 8 (S_LCD) with black on every
;   other row, so the panel and the area above it read as one continuous LCD.
;
;   Same engine as fx_clear_band - FX cache-write, flushes of 4 bytes per row -
;   with the cache RELOADED each row. That is what buys the scanlines. The
;   cache registers live under DCSEL6 and neither ADDR nor DATA0 does, so the
;   loop rewrites pattern AND address without leaving cache-write mode.
;
;   FULL WIDTH, always: the LCD is the screen's surface (only the TEXT moves
;   when a screen keeps the narrow layout via the latch).
; ---------------------------------------------------------------------------
lcd_fill_view:
        lda     #0                 ; the whole viewport, lit/black striped
        sta     fill_y0
        lda     #VIEW_ROWS
        sta     fill_y1
        lda     #$88               ; row 0 is lit (S_LCD, colour 8)
        sta     fill_pat
        lda     #$88               ; ...and every row flips it to black
        sta     fill_eor
                                   ; FALLS THROUGH into lcd_span_fill. KEEP
                                   ; THESE ADJACENT - nothing may be inserted
                                   ; between them.
lcd_span_fill:
        ldy     fill_y0
        cpy     fill_y1
        bcc     @sgo               ; non-empty span
        rts
@sgo:   lda     #CTRL_DCSEL2
        sta     VERA_CTRL
        lda     #%01000000         ; FX_CTRL: cache-write enable
        sta     VERA_FX_CTRL
        lda     #CTRL_DCSEL6
        sta     VERA_CTRL
@lrow:  lda     rowtab_lo,y        ; rowtab is the row start: the LCD is the
        sta     VERA_ADDR_L        ;   SCREEN's surface and always runs edge to
                                   ;   edge; only the TEXT keeps a narrow
                                   ;   screen's indent
        lda     rowtab_hi,y
        adc     #0
        sta     VERA_ADDR_M
        lda     draw_buf
        ora     #ADDRH_INC4        ; +4 auto-increment
        sta     VERA_ADDR_H
        lda     fill_pat
        sta     VERA_FX_CACHE_L    ; four bytes = eight pixels of one colour
        sta     VERA_FX_CACHE_M
        sta     VERA_FX_CACHE_H
        sta     VERA_FX_CACHE_U
        .repeat BUF_STRIDE / 4     ; 40 flushes x 4 bytes = the full 320
        stz     VERA_DATA0
        .endrepeat
        lda     fill_pat
        eor     fill_eor
        sta     fill_pat
        iny
        cpy     fill_y1
        beq     @sfin
        jmp     @lrow              ; the flush body puts this out of
@sfin:                             ;   relative-branch range
        lda     #CTRL_DCSEL2       ; clear FX_CTRL, back to DCSEL0
        sta     VERA_CTRL
        stz     VERA_FX_CTRL
        stz     VERA_CTRL
        rts

; ---------------------------------------------------------------------------
; banner_black_x16 - NLIN2's replaced `STA Y1`, and the screens' title block.
;   A carries the pixel row the rule is about to be drawn on. Blacks the
;   viewport from the top down to the rule so the title sits on black, framed
;   by the rule, instead of floating on the lit panel. Screens with no banner
;   never reach NLIN2 and keep an unbroken panel - which is why this hangs off
;   NLIN2 rather than a view-type table. FIRST rule only: the chart draws a
;   second at its foot, and blacking to THAT row wiped the chart.
;   Both buffers: static screens never flip, but the title does.
; ---------------------------------------------------------------------------
banner_black_body:
        sta     Y1                 ; the store this shim replaced
        ldx     lcd_on             ; the space view has no panel to punch
        beq     @bdone
        ldx     banner_done        ; and only the FIRST rule is the banner
        bne     @bdone
        inc     banner_done
        inc     a                  ; include the rule's own row
        sta     fill_y1
        stz     fill_y0
        stz     fill_pat           ; solid black
        stz     fill_eor
        lda     draw_buf
        pha
        stz     draw_buf           ; buffer A
        jsr     lcd_span_fill
        lda     #1                 ; buffer B
        sta     draw_buf
        stz     fill_y0
        lda     Y1
        inc     a
        sta     fill_y1
        stz     fill_pat
        stz     fill_eor
        jsr     lcd_span_fill
        pla
        sta     draw_buf
@bdone: rts

screen_palette:                    ; text 1-5, the col_map_scr decode pair keeps
                                   ; 6/7, LCD 8, TRUE spectral chart classes
                                   ; 9-14 (the class_pal STAR2 corona values,
                                   ; hand-aligned), spare 15
        .byte   $00, $00           ; 0  S_BLACK (also sprite-transparent)
        .byte   $EF, $0D           ; 1  S_BODY #DEF - body text, the one that
                                   ;    must read best on the LCD fill
        .byte   $CF, $07           ; 2  S_ACCENT #7CF - headers, labels, the
                                   ;    colon sweep, the chart range circle
        .byte   $E9, $0F           ; 3  S_NUM #FE9 - numbers (also flight
                                   ;    TEXT_Y: one number colour everywhere)
        .byte   $D9, $09           ; 4  S_DESC #9D9 - system description green
        .byte   $CD, $0C           ; 5  S_RULE #CCD - the NLIN banner rules
                                   ;    (col_map_scr logical 1)
        .byte   $FF, $00           ; 6  S_WIRE cyan - title/briefing ships +
                                   ;    chart crosses (col_map_scr logical 3)
        .byte   $FF, $0F           ; 7  S_WHITE - col_map_scr logical 2 (the
                                   ;    hangar) + the A-class chart dots
        .byte   $13, $00           ; 8  S_LCD screen base #001133: the blue lit
                                   ;    terminal. VERA is 12-bit (GGGGBBBB,
                                   ;    0000RRRR); one byte swaps the mood - $01
                                   ;    deep blue, $10 phosphor green, $11 teal
        .byte   $8F, $04           ; 9  S_STAR_O #48F - chart dots, true hue
        .byte   $AF, $06           ; 10 S_STAR_B #6AF
        .byte   $B6, $0C           ; 11 S_STAR_F #CB6 (the hash-7 fold too)
        .byte   $94, $0E           ; 12 S_STAR_G #E94
        .byte   $63, $0D           ; 13 S_STAR_K #D63 (the grey-K bug fixed)
        .byte   $32, $0B           ; 14 S_STAR_M #B32
        .byte   $99, $0E           ; 15 RT_COL_NONE #E99 - the route planner's
                                   ;    "No route" (x16-route)

; ---------------------------------------------------------------------------
; tw_tick - THE TERMINAL TYPEWRITER (screens-poc). Called from the plot path
;   with A = the attribute byte just written for this character.
;
;   Two things, both only on the LCD screens (lcd_on): leave a BLOCK CURSOR
;   sitting on the next cell, and pace the print so the page fills in like a
;   terminal rather than appearing whole.
;
;   The cursor costs nothing new. A cell's attribute is (bg << 4) | fg and our
;   text runs with bg = 0, so shifting the attribute left four turns the
;   foreground colour into the background: a solid block in the text's own
;   colour, no glyph and no charset work. It is written to the cell the cursor
;   has just advanced onto, and the NEXT character overwrites it for free - so
;   the block appears to run left to right ahead of the text.
;
;   Pacing waits on DL, the vsync ticker, so it is frame-locked and will not
;   drift with CPU speed. One wait every TW_CHARS_PER_FRAME characters; at 6
;   that is ~360 chars/sec, a quick terminal that fills a status page in about
;   a second.
;
;   There is deliberately NO key-to-skip: a held or bouncing key silently
;   cancelled the effect, so a screen would sometimes just appear whole.
;
;   Deliberately NOT on the space view: the wait is a spin, and a spin on the
;   flight path would stall the game. lcd_on is zero there, so this is a load
;   and a branch. Preserves X and Y - the caller still needs Y for its colon
;   test, and the head's registers are restored by RR4 later.
; ---------------------------------------------------------------------------
TW_CHARS_PER_FRAME = 6             ; characters printed per frame wait; raise
                                   ;   to speed the terminal up, 1 = one char
                                   ;   per frame (60/sec, the slow dramatic
                                   ;   version)

tw_tick_body:
        ldx     lcd_on             ; off the LCD screens this is all a no-op
        beq     @twout
        bra     @twgo
@twout: rts
@twgo:  phy
        pha                        ; A = this character's attribute
        lda     XC                 ; the cell the cursor has advanced onto
        sta     tcx
        sta     tw_cx              ; remember it, so tw_erase can find it
        lda     tcy
        sta     tw_cy
        lda     #1
        sta     tw_have            ; a block is now on screen
        jsr     cell_addr
        lda     #' '               ; a space...
        sta     VERA_DATA0
        pla                        ; ...wearing the swapped attribute: fg
        asl     a                  ;   becomes bg, giving a solid block in the
        asl     a                  ;   text's own colour
        asl     a
        asl     a
        sta     VERA_DATA0
        inc     tw_div             ; pace: one frame wait every N characters
        lda     tw_div
        cmp     #TW_CHARS_PER_FRAME
        bcc     @twpop
        stz     tw_div
        jsr     snd_tty_chirp      ; the teletype chirp: once per frame while
                                   ;   text flows
        jsr     scanner_anim       ; ...and keep the scanner dish SWEEPING so a
                                   ;   terminal printing IN FLIGHT does not
                                   ;   freeze it. Only the sweep animates
                                   ;   independent of the sim - the bars / blips
                                   ;   / compass are static during the print
                                   ;   (the sim is frozen) and their sprites
                                   ;   persist, so they need no redraw; the FULL
                                   ;   dash update here clobbered the token
                                   ;   printer's zp (a truncated print) for no
                                   ;   visual gain. scanner_anim uses only BSS
                                   ;   scratch.
        stz     DL                 ; wait one frame (the WSCAN idiom)
@twwait:
        lda     DL
        beq     @twwait
@twpop: ply
@twdone:
        rts

; ---------------------------------------------------------------------------
; tw_erase - take down the block cursor if one is on screen. Called from THREE
;   places, which between them cover every way a print can end:
;     - the plot path, BEFORE each character, so a run leaves nothing behind
;       wherever the cursor jumps to (a newline, a DOXC column hop, a chart
;       label at its own coordinates);
;     - the main loop seam, which is the "printing has stopped" signal for a
;       screen that draws and returns to the game - the charts never call
;       RDKEY, so without it their last block would sit there for good;
;     - RDKEY, for the screens that block for a key without a loop tick.
;   Preserves X and Y, and leaves tcx / tcy as it found them.
; ---------------------------------------------------------------------------
tw_erase_body:
        lda     tw_have
        beq     @terts             ; nothing on screen to take down
        stz     tw_have
        phy
        lda     tcx                ; the plot path's cell scratch is ours to
        pha                        ;   borrow, but not to corrupt
        lda     tcy
        pha
        lda     tw_cx
        sta     tcx
        lda     tw_cy
        sta     tcy
        jsr     cell_addr
        lda     #' '
        sta     VERA_DATA0
        stz     VERA_DATA0         ; colour 0 = transparent
        pla
        sta     tcy
        pla
        sta     tcx
        ply
@terts: rts

; ---------------------------------------------------------------------------
; snd_tty_chirp - THE TELETYPE: a quiet 25% pulse at F_TTY + rnd*4 on PSG
;   voice 2, alternating with a silent gap every frame - the ~30 Hz electronic
;   warble. Called from tw_tick_body's pace boundary, so it runs once per
;   frame while text flows, and only on the LCD screens (tw_tick's lcd_on gate
;   is upstream). The voice, its flag and its volume off are x16-sound's,
;   where the main loop's mute uses them too. Touches only VERA.
; ---------------------------------------------------------------------------
F_TTY      = 5376                  ; chirp base ~2 kHz
W_PULSE25  = %00011111
TTY_VOL    = %11001100             ; quiet - texture, not melody

snd_tty_chirp:
        lda     snd_sph            ; frame parity: chirp, gap, chirp, gap...
        inc     a
        sta     snd_sph
        and     #1
        beq     @gap
        stz     VERA_CTRL
        lda     #<VRAM_PSG_TTY
        sta     VERA_ADDR_L
        lda     #>VRAM_PSG_TTY
        sta     VERA_ADDR_M
        lda     #(^VRAM_PSG_TTY | ADDRH_INC1)
        sta     VERA_ADDR_H
        jsr     snd_tty_rnd        ; pitch = F_TTY + (rnd & $3F) * 4
        and     #$3F
        asl     a
        asl     a
        clc
        adc     #<F_TTY
        sta     VERA_DATA0
        lda     #>F_TTY
        adc     #0
        sta     VERA_DATA0
        lda     #TTY_VOL
        sta     VERA_DATA0
        lda     #W_PULSE25
        sta     VERA_DATA0
        lda     #1
        sta     snd_tty_on
        rts
@gap:                              ; the gap half: volume to zero, otherwise
        lda     snd_tty_on         ;   leave the registers alone
        beq     @grts
        jsr     snd_tty_vol0
@grts:  rts

snd_tty_rnd:
        lda     snd_seed           ; 8-bit LFSR, taps $1D; never sits at zero
        beq     @rs
        asl     a
        bcc     :+
        eor     #$1D
:       sta     snd_seed
        rts
@rs:    lda     #$A5
        sta     snd_seed
        rts

snd_sph:   .res 1                  ; frame parity (chirp/gap)
snd_seed:  .res 1                  ; the pitch LFSR (reseeds on 0)

; ---------------------------------------------------------------------------
; title_nwshp, title_mveit, title_seam - TITLE's three calls that read the
;   ship blueprints. TITLE runs in this bank, but the blueprints are in
;   BANK_BLUEPRINTS at $A000, the same window, so each call goes through the
;   shared bracket with the blueprints bank mapped. The bracket returns to
;   TITLE, in this bank, with A, X, Y and the C flag as the routine leaves
;   them.
; ---------------------------------------------------------------------------
title_nwshp:
        jsr     bank_call          ; NWSHP: add the title's ship to the bubble
        .word   NWSHP
        .byte   BANK_BLUEPRINTS

title_mveit:
        jsr     bank_call          ; MVEIT: move and rotate the ship
        .word   MVEIT
        .byte   BANK_BLUEPRINTS

title_seam:
        jsr     bank_call          ; the frame seam: present the last frame,
        .word   ll9_title_seam     ;   then draw the ship with LL9
        .byte   BANK_BLUEPRINTS
