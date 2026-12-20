; ******************************************************************************
;
; COMMANDER X16 ELITE: TEXT
;
; x16-text.asm
;
; ------------------------------------------------------------------------------
;
; The BBC Master draws its text into the screen bitmap: CHPR copies each
; character's glyph from the font into screen memory. On the X16 the text has a
; layer of its own. VERA's layer 1 is a tile map that sits over the bitmap on
; layer 0, and VERA draws each cell's glyph from the font in VRAM, so printing a
; character means writing its code and its colour into a cell. The text stays on
; the screen while the bitmap underneath is cleared and redrawn every frame, so
; it is printed once and never redrawn.
;
; The font is the X16 ROM's ISO thin character set, which the KERNAL copies to
; VRAM $1F000 at boot. Its characters are in ASCII order, so a character's code
; is its tile number.
;
; CHPR's head runs as the original has it (the control codes, the cursor and the
; checks on the character), and reaches chpr_plot_x16 here at RR1, where the
; original goes on to plot the glyph. chpr_plot_x16 writes the cell and leaves
; through RR4, the head's own exit.
;
; This module contains:
;
;   * The text layer's setup and clearing (text_init, text_clear_all,
;     clyns_rows_x16 and mess_wipe_x16)
;
;   * The plot, and the address of a cell (chpr_plot_x16 and cell_addr)
;
;   * The colours, which are chosen without changing the BBC code (see the deep
;     dive below)
;
;   * The highlight in the mission briefings (dasc_hl_x16, chpr_hl_x16 and
;     hl_toggle_x16)
;
;   * The terms of DASC's justified printing that depend on the screen's width
;     (jw_ldy_x16, jw_at_x16 and jw_rem_x16)
;
;   * The columns of in-flight messages and of DOCKED (mess_ctr_x16 and
;     dock_ctr_x16)
;
;   * The guards in main memory for the typewriter, whose code is in the screens
;     bank (tw_tick, tw_erase and tw_rdkey_x16)
;
; ------------------------------------------------------------------------------
;
; Deep dive: The text layout
; --------------------------
; The tile map is 64 cells wide and 32 rows deep, with two bytes for each cell
; (the character, then its colour), so a row is 128 bytes and the screen's 40
; columns fit in it without wrapping round.
;
; The BBC's text is 32 columns wide and the X16's screen is 40, so text_xcell,
; the text fold, gives the cell that the BBC's column 0 lands in. It is 4 on the
; space view, the charts and the screens with a rotating ship, which centres
; their 32 columns, and 0 on the terminals (the trading and data screens), which
; use all 40 columns. The view classifier in ttx66_x16 sets the fold, and the
; justify width that goes with it, for each screen.
;
; The BBC centres its titles on 32 columns, so on a terminal, the title rows 0
; and 1 keep the 4-cell shift. The market, the equipment screen, the comms
; terminal and the contracts board lay out their own headers across the full
; width, so they don't (see cell_addr).
;
; ------------------------------------------------------------------------------
;
; Deep dive: The colours of the text
; ----------------------------------
; A cell's colour byte is the palette entry of the character's foreground, and
; colour 0 is transparent. On the docked screens, entries 1 to 4 of the screens
; palette are the text colours: #DEF for body text, #7CF for headings and
; labels, #FE9 for numbers and #9D9 for the system description. text_attr holds
; the colour that the next character prints in, and these rules choose it
; without any change to the BBC code:
;
;   * The banner, text rows 0 and 1, is always in the heading colour
;
;   * Every number prints through BPRNT, so bprnt_colour_shim prints them all in
;     the number colour
;
;   * A colon ends a field label, so colon_label_sweep recolours the row up to
;     and including the colon in the label colour
;
;   * The system description prints in green (pdesc_colour_shim), and the
;     market's column header in the label colour (tt163_colour_shim)
;
; The flight palette has no room for four text colours, so while window 0 holds
; the flight palette (pal_regime is 0), txt_flight_map moves them onto the
; flight palette's text entries: white for body text and the description, the
; theme yellow for numbers, and the accent blue for labels.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The highlight in the briefings
; -----------------------------------------
; A word in a mission briefing can be highlighted, but a justified line goes
; through DASC's buffer, which holds the line's characters and prints them
; later, long after a colour set at the time would have changed. So the
; highlight is carried in the character itself.
;
; The jump token {20} (hl_toggle_x16, which takes the Master's unused jump token
; 20) opens a highlight span or closes the open one. While a span is open,
; dasc_hl_x16 sets bit 7 of each letter and digit as it enters DASC. CHPR's head
; drops any character of 128 or more, so once a span has been opened,
; chpr_hl_x16 clears the bit and sets txt_hlc, and the plot prints the character
; in the label colour, or in the number colour if it is a digit. Spaces never
; carry the bit, so the justify search for spaces works as before. Clearing the
; screen ends the span.
;
; ******************************************************************************

.include "x16-defs.inc"
.include "x16-mem.inc"

SET_CHARSET       = $FF62          ; KERNAL screen_set_charset, which copies a
                                   ; character set into VRAM
VERA_L1_CONFIG    = $9F34          ; VERA's layer 1 registers
VERA_L1_MAPBASE   = $9F35
VERA_L1_TILEBASE  = $9F36
VERA_L1_HSCROLL_L = $9F37
VERA_L1_HSCROLL_H = $9F38
VERA_L1_VSCROLL_L = $9F39
VERA_L1_VSCROLL_H = $9F3A

CHARSET_ISO_THIN  = 6              ; The number of the ISO thin character set
                                   ; for screen_set_charset

L1_CONFIG_VAL     = $10            ; Layer 1: tile mode, one bit per pixel, and
                                   ; a map 64 cells wide (bits 4 and 5 = 1) and
                                   ; 32 rows deep (bits 6 and 7 = 0)

L1_MAPBASE_VAL    = (VRAM_L1_MAP >> 9)
                                   ; The map at VRAM_L1_MAP ($0D000)

L1_TILEBASE_VAL   = (VRAM_CHARSET >> 9) & $FC
                                   ; The tiles at VRAM_CHARSET ($1F000), 8x8
                                   ; pixels (bits 0 and 1 = 0)

DC_VIDEO_L0L1     = $71            ; DC_VIDEO: VGA output, with layer 0, layer 1
                                   ; and the sprites shown (a sprite is hidden
                                   ; by setting its z to 0)

ADDRH_L1          = $10            ; VERA_ADDR_H for the map: an increment of 1,
                                   ; and address bit 16 = 0, as the map is below
                                   ; $10000

TEXT_X_CELL       = 4              ; The text fold that centres the BBC's 32
                                   ; columns on the 40-column screen

TXT_WHITE         = $01            ; The text colours, which are entries 1 to 4
                                   ; of the screens palette: body text, S_BODY
                                   ; #DEF
TXT_LTCYAN        = $02            ; Headings and labels, S_ACCENT #7CF
TXT_YELLOW        = $03            ; Numbers, S_NUM #FE9
TXT_GREEN         = $04            ; The system description, S_DESC #9D9

.import TT27                       ; The seed's token printer, which
                                   ; mkt_hdr7_cold calls
.import snd_tty_mute               ; x16-sound: end the typewriter's chirp
.import RR4                        ; CHPR's exit, which restores the registers
.import RRNEW                      ; CHPR's head, where the off-bottom paths
                                   ; print the character again
.import TTX66                      ; Clear the screen (ttx66_x16), when a print
                                   ; goes off the bottom
.import CATF                       ; Non-zero while the disc catalogue prints,
                                   ; which pages the catalogue
.import nar_force                  ; x16-draw: keeps the next screen in the
                                   ; 256-pixel window, which the catalogue's
                                   ; pages ask for
.import RETURN                     ; Scan the RETURN key (the N flag is set if
                                   ; it is pressed)
.import DETOK                      ; The extended-token printer, which prints
                                   ; the catalogue's heading on each page
.import lcd_on                     ; x16-draw: 1 when the screen is an LCD
                                   ; panel, the only screens with the typewriter
.importzp DL                       ; The vertical sync flag, which the interrupt
                                   ; handler sets each frame
.importzp XC, YC                   ; The text cursor
.importzp K3                       ; The character being printed, which CHPR's
                                   ; head stores
.importzp QQ17                     ; The case of the text, which
                                   ; tt163_colour_shim sets for the header

.export text_init, chpr_plot_x16
.export text_clear_all             ; ttx66_x16 clears the text layer at every
                                   ; change of screen, as the text stays on its
                                   ; own layer until it is cleared
.export text_attr                  ; x16-comms sets the colour for each span it
                                   ; prints
.export txt_nosweep                ; The About pages turn the colon sweep off
.export text_reset_attr            ; ttx66_x16 sets the colour back to white at
                                   ; every change of screen
.export tw_erase                   ; dash_refresh takes the typewriter's cursor
                                   ; down on each pass of the main loop
.importzp QQ11                     ; The view type, which decides whether a
                                   ; title row shifts
.importzp QQ22                     ; The hyperspace countdown, which keeps its
                                   ; line when a message is wiped
.import pal_regime                 ; x16-draw: the palette that window 0 holds
                                   ; (0 for flight, 4 for the screens), which
                                   ; decides the flight colours of the text. The
                                   ; title paints as view 13 in the screens
                                   ; palette and then sets QQ11 = 0, so QQ11
                                   ; can't decide it
.export jw_ldy_x16, jw_at_x16      ; The justify width's terms, which the seed's
.export jw_rem_x16                 ; DASC calls
.export dasc_hl_x16, chpr_hl_x16   ; The highlight, which the seed's DASC and
.export hl_toggle_x16              ; CHPR call, and jump token 20
.importzp SC                       ; DASC's copy of X, which dasc_hl_x16 stores
                                   ; for it
.import BUF                        ; DASC's buffer for a justified line
.importzp messXC                   ; The column of the in-flight message
.export mess_ctr_x16               ; The seed's MESS calls it to work out the
                                   ; message's column
.export dock_ctr_x16               ; The seed's dockEd calls it for the column
                                   ; of DOCKED
.export text_xcell                 ; The text fold, and the justify width and
.export text_jw, text_jw1          ; the width + 1, which ttx66_x16 sets and the
                                   ; seed's DASC reads
.export cell_addr                  ; The screens bank works out cell addresses
.export tcx, tcy, tw_cx, tw_cy, tw_have, tw_div ; too
.import dock_push, tok_pop         ; x16-bank: the market header's bracket, and
.import bank_call                  ; the shared bracket for the typewriter
.import tw_tick_body, tw_erase_body
                                   ; x16-screens: the typewriter
.export tw_rdkey_x16               ; The seed's RDKEY calls it in place of
                                   ; FILLKL
.import FILLKL                     ; The keyboard scan, which tw_rdkey_x16 hands
                                   ; on to
.export bprnt_colour_shim          ; The brackets for the numbers and the system
.export pdesc_colour_shim          ; description, which BANK_WRAPS routes BPRNT
                                   ; and PDESC to
.export clyns_rows_x16             ; The seed's CLYNS calls it to clear the rows
                                   ; it clears
.export mess_wipe_x16              ; The seed calls it in the two places where
                                   ; the original erases a message by printing
                                   ; it again

.import BPRNT_body                 ; The seed's number printer, inside its
                                   ; bracket
.import mkt_hdr7_cold              ; x16-market: the market's column header, in
                                   ; the docked bank
.import PDESC_body                 ; The seed's system description, inside its
                                   ; bracket
.import ext_call                   ; x16-missions: request 25 prints the
                                   ; description of the remnant of the Supernova

; ******************************************************************************
;
;       Name: Text workspace
;       Type: Workspace
;   Category: Text
;    Summary: The text fold and justify width, the cell address, the colours
;             and the typewriter's state
;
; ------------------------------------------------------------------------------
;
; Main memory is not zeroed at boot, so text_init sets the fold and the justify
; width, and text_reset_attr sets the colour and zeroes the typewriter's state
; and the highlight, before any text prints. The others are always written
; before they are read.
;
; ******************************************************************************

.segment "BSS"

text_xcell: .res 1                 ; The text fold: the cell of the BBC's column
                                   ; 0, so the cell of column XC is XC +
                                   ; text_xcell

text_jw:    .res 1                 ; The justify width, which the BBC has as LL:
                                   ; 30, or 38 on a terminal

text_jw1:   .res 1                 ; The justify width + 1, which the seed's fit
                                   ; test compares with

tcx:   .res 1                      ; The column for cell_addr, in the BBC's
                                   ; columns

tcy:   .res 1                      ; The row for cell_addr

ttl:   .res 1                      ; cell_addr's 16-bit offset of the cell in
tth:   .res 1                      ; the map

text_attr: .res 1                  ; The colour that the next character prints
                                   ; in

txt_nosweep: .res 1                ; 1 if the colon sweep is off on this screen
                                   ; (the About pages, where a white title may
                                   ; end in a colon). Every change of screen
                                   ; turns the sweep back on

tw_div:    .res 1                  ; The number of characters the typewriter has
                                   ; printed since it last waited for a frame

tw_cx:     .res 1                  ; The cell where the typewriter's cursor was
tw_cy:     .res 1                  ; left, so it can be erased when the printing
                                   ; moves on

tw_have:   .res 1                  ; 1 if the typewriter's cursor is on the
                                   ; screen

tw_sx:     .res 1                  ; Not used

bp_save:   .res 1                  ; bprnt_colour_shim's copy of the caller's
                                   ; text_attr, which tt163_colour_shim uses
                                   ; too, as the market header prints no numbers

bp_a:      .res 1                  ; bprnt_colour_shim's copy of A across the
                                   ; bracket

pd_save:   .res 1                  ; pdesc_colour_shim's copy of the caller's
                                   ; text_attr. It has its own byte, as numbers
                                   ; print inside the description

txt_hl:    .res 1                  ; The highlight: bit 7 is set while a span is
                                   ; open, and bit 6 is set once a span has
                                   ; opened, until the screen is cleared, so
                                   ; CHPR keeps reading the bit

txt_hlc:   .res 1                  ; $FF if the character being printed is
                                   ; highlighted

th_case:   .res 1                  ; tt163_colour_shim's copy of the caller's
                                   ; QQ17

; ******************************************************************************
;
;       Name: txt_flight_map
;       Type: Variable
;   Category: Text
;    Summary: The flight palette's entry for each of the text colours
;
; ------------------------------------------------------------------------------
;
; While window 0 holds the flight palette, chpr_plot_x16 looks up the colour it
; is about to write in this table. Body text stays in entry 1, which is white in
; the flight palette as well. The label colour moves to entry 15, the accent
; blue, the number colour to entry 14, the theme yellow, and the description's
; green to the white of entry 1. The other entries map to themselves. The
; hyperspace countdown prints on text row 1, the banner, so it is always in the
; label colour.
;
; ******************************************************************************

.segment "RODATA"

txt_flight_map:

        .byte 0,1,15,14,1,5,6,7    ; The flight entries for colours 0 to 7, then
        .byte 8,9,10,11,12,13,14,15 ; for 8 to 15

.segment "CODE"

; ******************************************************************************
;
;       Name: jw_ldy_x16
;       Type: Subroutine
;   Category: Text
;    Summary: Set Y to the justify width - 1, for the start of DASC's search
;             for a space
;
; ------------------------------------------------------------------------------
;
; DASC's justified printing uses the line length LL in six places, and on a
; terminal the width is 38, not 30. Three of the seed's instructions read
; text_jw or text_jw1 in place of LL: the test for whether a line fits, the
; length of the part that is printed, and the count of what is left over. These
; three routines stand in for the other three: the start of the backward search
; for a space, the width-th byte of the buffer, and the copy of what is left
; over. Each leaves the registers as the instruction it replaces would, except
; where its header says otherwise.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   Y                   The justify width - 1, as the original's LDY #(LL-1)
;
; ******************************************************************************

jw_ldy_x16:

        ldy     text_jw            ; Set Y = text_jw - 1 and return from the
        dey                        ; subroutine
        rts

; ******************************************************************************
;
;       Name: jw_at_x16
;       Type: Subroutine
;   Category: Text
;    Summary: Fetch the width-th byte of DASC's buffer
;
; ------------------------------------------------------------------------------
;
; This replaces LDA BUF+LL in DASC. It corrupts X, which DASC doesn't use at
; that point.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The byte at BUF + text_jw
;
; ******************************************************************************

jw_at_x16:

        ldx     text_jw            ; Set A to the byte at BUF + text_jw and
        lda     BUF,x              ; return from the subroutine
        rts

; ******************************************************************************
;
;       Name: jw_rem_x16
;       Type: Subroutine
;   Category: Text
;    Summary: Fetch the Y-th byte of what is left over in DASC's buffer
;
; ------------------------------------------------------------------------------
;
; This replaces LDA BUF+LL+1,Y in DASC. It preserves X, which is DASC's loop
; counter there.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   Y                   The offset into what is left over
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The byte at BUF + text_jw + 1 + Y
;
; ******************************************************************************

jw_rem_x16:

        phx                        ; Store X on the stack, so we can preserve it

        tya                        ; Set X = Y + text_jw + 1, with the C flag
        sec                        ; set to add the 1
        adc     text_jw
        tax

        lda     BUF,x              ; Fetch the byte at BUF + X

        plx                        ; Restore X and return from the subroutine
        rts

; ******************************************************************************
;
;       Name: text_init
;       Type: Subroutine
;   Category: Text
;    Summary: Set up the text layer at boot
;
; ------------------------------------------------------------------------------
;
; This runs once, from boot_bank_run in x16-boot after vera_init, so it lives in
; the boot bank. It sets the default text layout, has the KERNAL copy the font
; into VRAM, sets up layer 1 as the text's tile map, shows it over layer 0 along
; with the sprites, and clears it. The palette is set up later, by ttx66_x16,
; before any text prints.
;
; ******************************************************************************

.pushseg
.segment "BOOT"

text_init:

        lda     #TEXT_X_CELL       ; Set the default text layout: the fold that
        sta     text_xcell         ; centres the BBC's 32 columns, and the BBC's
        lda     #30                ; justify width LL = 30, with 31 for the fit
        sta     text_jw            ; test. ttx66_x16 sets them again for each
        lda     #31                ; screen
        sta     text_jw1

        lda     #CHARSET_ISO_THIN  ; Have the KERNAL copy the ISO thin font into
        jsr     SET_CHARSET        ; VRAM at $1F000

        stz     VERA_CTRL          ; Select DCSEL 0, for the registers below

        lda     #L1_CONFIG_VAL     ; Set layer 1 to a 64x32 tile map with one
        sta     VERA_L1_CONFIG     ; bit per pixel, at VRAM_L1_MAP, with 8x8
        lda     #L1_MAPBASE_VAL    ; tiles from the font
        sta     VERA_L1_MAPBASE
        lda     #L1_TILEBASE_VAL
        sta     VERA_L1_TILEBASE

        stz     VERA_L1_HSCROLL_L  ; Zero layer 1's scroll registers
        stz     VERA_L1_HSCROLL_H
        stz     VERA_L1_VSCROLL_L
        stz     VERA_L1_VSCROLL_H

        lda     #DC_VIDEO_L0L1     ; Show layer 1 over layer 0, along with the
        sta     VERA_DC_VIDEO      ; sprites

        jsr     text_reset_attr    ; Set the colour to white and zero the
                                   ; typewriter's state

        jsr     text_clear_all     ; Clear the text layer

        rts                        ; Return from the subroutine
.popseg

; ******************************************************************************
;
;       Name: text_reset_attr
;       Type: Subroutine
;   Category: Text
;    Summary: Set the text colour back to white, with no highlight and a fresh
;             typewriter
;
; ------------------------------------------------------------------------------
;
; ttx66_x16 calls this at every change of screen, so no colour, highlight or
; typewriter cursor carries over from one screen to the next, and the colon
; sweep is turned back on.
;
; ******************************************************************************

text_reset_attr:

        stz     tw_div             ; Start the typewriter afresh, with no cursor
        stz     tw_have            ; on the screen

        stz     txt_nosweep        ; Turn the colon sweep on

        stz     txt_hl             ; End any highlight

        lda     #TXT_WHITE         ; Set the text colour to white and return
        sta     text_attr          ; from the subroutine
        rts

; ******************************************************************************
;
;       Name: clyns_rows_x16
;       Type: Subroutine
;   Category: Text
;    Summary: Clear text rows 20 to 22, the rows that CLYNS clears
;
; ------------------------------------------------------------------------------
;
; The original CLYNS clears these rows in screen memory, which on the X16
; doesn't hold the text, so the seed's CLYNS calls this to clear them on the
; text layer, before it returns with A, X and Y zero. The rows are the prompts
; and the input at the bottom of the screen, as in the market. We clear whole
; rows of the map, 64 cells each, so A and X are corrupted.
;
; ******************************************************************************

clyns_rows_x16:

        stz     VERA_CTRL          ; Point ADDR0 at row 20 of the map, stepping
        lda     #<(VRAM_L1_MAP + 20*128) ; by 1
        sta     VERA_ADDR_L
        lda     #>(VRAM_L1_MAP + 20*128)
        sta     VERA_ADDR_M
        lda     #ADDRH_L1
        sta     VERA_ADDR_H

        ldx     #192               ; Set a counter in X for the 192 cells of
                                   ; three rows

@l:

        lda     #' '               ; Set the cell to a space in colour 0, which
        sta     VERA_DATA0         ; is transparent
        stz     VERA_DATA0

        dex                        ; Loop back until we have cleared all three
        bne     @l                 ; rows

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: mess_wipe_x16
;       Type: Subroutine
;   Category: Text
;    Summary: Remove the in-flight message by clearing its row
;
; ------------------------------------------------------------------------------
;
; The original removes an in-flight message by printing it again in EOR ink,
; both when a new message replaces it and when its timer runs out. On the text
; layer, printing it again just puts the same characters back, so the seed calls
; this in those two places instead. MESS prints every message on text row 21, so
; we clear that row.
;
; We also clear row 22 below it, where hyperspace prints RANGE? on the same
; timer (hyp_range_x16 in x16-hyper), unless the hyperspace countdown is
; running, as the countdown keeps its line there. The two rows are next to each
; other in the map, so one loop clears both. A and X are corrupted, which
; neither of the seed's calls minds.
;
; ******************************************************************************

mess_wipe_x16:

        stz     VERA_CTRL          ; Point ADDR0 at row 21 of the map, stepping
        lda     #<(VRAM_L1_MAP + 21*128) ; by 1
        sta     VERA_ADDR_L
        lda     #>(VRAM_L1_MAP + 21*128)
        sta     VERA_ADDR_M
        lda     #ADDRH_L1
        sta     VERA_ADDR_H

        ldx     #64                ; Set a counter in X for the 64 cells of row
        lda     QQ22+1             ; 21, and if the hyperspace countdown is
        bne     @l                 ; running (QQ22+1 is non-zero), jump to @l to
                                   ; clear just that row

        ldx     #128               ; Otherwise set the counter for the 128 cells
                                   ; of rows 21 and 22

@l:

        lda     #' '               ; Set the cell to a space in colour 0, which
        sta     VERA_DATA0         ; is transparent
        stz     VERA_DATA0

        dex                        ; Loop back until we have cleared the rows
        bne     @l

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: colon_label_sweep
;       Type: Subroutine
;   Category: Text
;    Summary: Recolour the current row up to the colon just printed in the
;             label colour
;
; ------------------------------------------------------------------------------
;
; chpr_plot_x16 calls this when it prints a colon, as everything before a colon
; on a row is a field label, so the label and its colon turn to the label colour
; after they have printed, and the value after the colon prints in the normal
; colour. Spaces are recoloured too, which doesn't show, as a space has no
; foreground. It takes a few hundred cycles, a few times a screen.
;
; We write only the colour bytes, by pointing ADDR0 at the first cell's colour
; byte and stepping by 2. The sweep starts from the row's first cell in the map,
; not from the fold's column 0, so a message that starts to the left of column 0
; (with a negative XC, see mess_ctr_x16) is swept from its start.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   XC                  The column after the colon
;
;   YC                  The row
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   Y                   Y is preserved
;
; ******************************************************************************

colon_label_sweep:

        phy                        ; Store Y on the stack, as it holds the
                                   ; caller's character

        lda     text_xcell         ; Set tcx = -text_xcell, so tcx + text_xcell
        eor     #$FF               ; is 0, the first cell of the row
        inc     a
        sta     tcx

        lda     YC                 ; Point ADDR0 at the first cell of row YC
        sta     tcy
        jsr     cell_addr

        lda     VERA_ADDR_L        ; Add 1 to the address, to point at the
        inc     a                  ; cell's colour byte. The first cell of a row
        sta     VERA_ADDR_L        ; is at an address ending in $00 or $80, or a
                                   ; few cells on for a title row, so this never
                                   ; carries

        lda     #$20               ; Set ADDR0 to step by 2, so we only write
        sta     VERA_ADDR_H        ; colour bytes

        lda     XC                 ; Set X to the number of cells to sweep,
        clc                        ; which is XC + text_xcell, the cells up to
        adc     text_xcell         ; and including the colon. XC wraps round
        beq     @done              ; when it is negative, but the sum doesn't.
        tax                        ; If it is zero, jump to @done

        lda     #TXT_LTCYAN        ; Write the label colour into X colour bytes
@s:     sta     VERA_DATA0
        dex
        bne     @s

@done:

        ply                        ; Restore Y and return from the subroutine
        rts

; ******************************************************************************
;
;       Name: mess_ctr_x16
;       Type: Subroutine
;   Category: Text
;    Summary: Work out the column of an in-flight message, as a signed number
;
; ------------------------------------------------------------------------------
;
; This replaces LSR A / STA messXC / STA XC in MESS, which halves 32 minus the
; message's length to centre it on the BBC's 32 columns. The space view is 40
; cells wide, with the BBC's 32 columns centred in it by the fold of 4, so a
; message longer than 32 characters can start to the left of column 0. That is a
; negative XC, which cell_addr's 8-bit sum with the fold puts in cells 0 to 3,
; and the plot's INC XC walks on from there.
;
; The original's LSR A would turn -2 into 127, so we halve A as a signed number
; instead. Messages up to 40 characters long are centred, and the Master's own
; messages, which are all shorter than 32, land where the BBC puts them.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   32 minus the message's length, which MESS has just
;                       worked out
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The message's column, which is also in messXC and XC
;
; ******************************************************************************

mess_ctr_x16:

        cmp     #$80               ; Shift A right, copying its sign into bit 7:
        ror     a                  ; the CMP sets the C flag to the sign, and
                                   ; the ROR shifts it in

        sta     messXC             ; Store the column in messXC and XC, as
        sta     XC                 ; MESS's two STA instructions would, and
        rts                        ; return from the subroutine

; ******************************************************************************
;
;       Name: dock_ctr_x16
;       Type: Subroutine
;   Category: Text
;    Summary: Work out the column of DOCKED, centred on the 40-cell row
;
; ------------------------------------------------------------------------------
;
; This replaces LDA #15 in dockEd, which prints DOCKED when H is pressed while
; docked, and the seed's STA XC follows it. The BBC puts it at column 15 of its
; 32. Here it goes in cell 17 of the 40-cell row on every screen, whatever the
; fold, so the column is 17 - text_xcell.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The column of DOCKED
;
; ******************************************************************************

dock_ctr_x16:

        lda     #17                ; Set A = 17 - text_xcell and return from the
        sec                        ; subroutine
        sbc     text_xcell
        rts

; ******************************************************************************
;
;       Name: dasc_hl_x16
;       Type: Subroutine
;   Category: Text
;    Summary: Mark a character as highlighted as it enters DASC, if a highlight
;             span is open
;
; ------------------------------------------------------------------------------
;
; This replaces STX SC in DASC, so it stores X in SC as that did (see the deep
; dive on the highlight at the top of this module).
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The character
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The character, with bit 7 set if it is a letter or a
;                       digit in a highlight span
;
; ******************************************************************************

dasc_hl_x16:

        stx     SC                 ; Store X in SC, as DASC's STX SC did

        bit     txt_hl             ; If bit 7 of txt_hl is clear, no span is
        bpl     @out               ; open, so jump to @out to return the
                                   ; character as it is

        cmp     #'0'               ; If the character is outside the range from
        bcc     @out               ; "0" to "z", which holds the letters and
        cmp     #'z'+1             ; digits, jump to @out to return it as it is
        bcs     @out

        ora     #$80               ; Set bit 7 of the character, to carry the
                                   ; highlight

@out:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: chpr_hl_x16
;       Type: Subroutine
;   Category: Text
;    Summary: Take a highlighted character's bit 7 off as it enters CHPR, and
;             note the highlight for the plot
;
; ------------------------------------------------------------------------------
;
; This replaces CHPR's first TAY, so it leaves the character in Y and the flags
; set from it, as that did. A character with bit 7 set is a highlighted one only
; once a span has opened (bit 6 of txt_hl), and otherwise it is left as it is,
; for CHPR's head to drop.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The character
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The character, with bit 7 clear if it was highlighted
;
;   Y                   The same as A, with the N and Z flags set from it
;
; ******************************************************************************

chpr_hl_x16:

        stz     txt_hlc            ; Clear the plot's highlight flag

        tay                        ; Copy the character into Y, and if it is
        bpl     @out               ; less than 128, return from the subroutine
                                   ; with the flags from the TAY, as the
                                   ; original's TAY would

        bit     txt_hl             ; If bit 6 of txt_hl is clear, no span has
        bvc     @keep              ; opened since the screen was cleared, so
                                   ; jump to @keep to leave the character for
                                   ; CHPR's head to drop

        and     #$7F               ; This is a highlighted character, so clear
        dec     txt_hlc            ; bit 7, and set txt_hlc to $FF for the plot

@keep:

        tay                        ; Copy the character into Y, which sets the
                                   ; flags that the head's BEQ and BMI read

@out:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: hl_toggle_x16
;       Type: Subroutine
;   Category: Text
;    Summary: Open a highlight span, or close the open one (jump token 20)
;
; ------------------------------------------------------------------------------
;
; This is jump token 20, {20} in token text, which the Master doesn't use.
; Opening a span also sets bit 6 of txt_hl, which stays set until the screen is
; cleared, as a justified line's highlighted characters can still be in DASC's
; buffer when the span closes, and CHPR has to keep reading their bit 7. DT3
; calls it with A = 20, and it corrupts A.
;
; ******************************************************************************

hl_toggle_x16:

        lda     txt_hl             ; If bit 7 of txt_hl is set, a span is open,
        bmi     @close             ; so jump to @close to close it

        lda     #%11000000         ; Open a span by setting bits 7 and 6, and
        sta     txt_hl             ; return from the subroutine
        rts

@close:

        and     #%01111111         ; Close the span by clearing bit 7, leaving
        sta     txt_hl             ; bit 6 set, and return from the subroutine
        rts

; ******************************************************************************
;
;       Name: bprnt_colour_shim
;       Type: Subroutine
;   Category: Text
;    Summary: Print a number in the number colour (BPRNT)
;
; ------------------------------------------------------------------------------
;
; The game's BPRNT label jumps here, and the original routine follows as
; BPRNT_body. Every number in the game prints through BPRNT (pr2, TT11, pr5 and
; pr6 all call it), so this one bracket prints them all in the number colour,
; and puts the caller's colour back afterwards.
;
; BPRNT takes the number of digits in A and the decimal point in the C flag. The
; bracket uses only LDA and STA, so it never changes the C flag, and it keeps A
; in bp_a while it changes the colour. BPRNT never calls itself, and the
; interrupt handler never prints, so one byte is enough to save the colour in.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   Passed on to BPRNT_body
;
;   C flag              Passed on to BPRNT_body
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   As BPRNT_body returns it
;
; ******************************************************************************

bprnt_colour_shim:

        sta     bp_a               ; Store A in bp_a, so we can pass it to
                                   ; BPRNT_body

        lda     text_attr          ; Save the caller's colour in bp_save, and
        sta     bp_save            ; set the colour to yellow, the number colour
        lda     #TXT_YELLOW
        sta     text_attr

        lda     bp_a               ; Restore A and call BPRNT_body to print the
        jsr     BPRNT_body         ; number

        sta     bp_a               ; Store BPRNT_body's A in bp_a, so we can
                                   ; return it

        lda     bp_save            ; Put the caller's colour back
        sta     text_attr

        lda     bp_a               ; Restore BPRNT_body's A and return from the
        rts                        ; subroutine

; ******************************************************************************
;
;       Name: tt163_colour_shim
;       Type: Subroutine
;   Category: Market
;    Summary: Print the market's column header in the label colour and in
;             capitals (TT163)
;
; ------------------------------------------------------------------------------
;
; The seed's TT163 is retired, and the name is given to this routine. Its one
; caller is TT167, the market prices on F7. The header is printed by
; mkt_hdr7_cold, which is in the docked bank with the rest of the market, so we
; map that bank around it. The colour and QQ17 are put back afterwards, so the
; rows of goods after the header print in the screen's own colour and case.
;
; TT163 takes nothing in registers and its caller uses nothing it returns.
; bp_save is shared with bprnt_colour_shim, which is safe as the header prints
; no numbers.
;
; ******************************************************************************

.export TT163                      ; The seed's name for this routine
TT163 = tt163_colour_shim

tt163_colour_shim:

        lda     text_attr          ; Save the caller's colour in bp_save, and
        sta     bp_save            ; set the colour to light cyan, the label
        lda     #TXT_LTCYAN        ; colour
        sta     text_attr

        lda     QQ17               ; Save the caller's case in th_case, and set
        sta     th_case            ; QQ17 = 0 to print in capitals
        stz     QQ17

        pha                        ; Push the caller's bank and map the docked
        phx                        ; bank, preserving A and X
        jsr     dock_push
        plx
        pla

        jsr     mkt_hdr7_cold      ; Print the header

        pha                        ; Map the caller's bank back, preserving A
        phx                        ; and X
        jsr     tok_pop
        plx
        pla

        lda     th_case            ; Put the caller's case and colour back, and
        sta     QQ17               ; return from the subroutine
        lda     bp_save
        sta     text_attr
        rts

; ******************************************************************************
;
;       Name: pdesc_colour_shim
;       Type: Subroutine
;   Category: Text
;    Summary: Print the system description in green (PDESC)
;
; ------------------------------------------------------------------------------
;
; The game's PDESC label jumps here, and the original routine follows as
; PDESC_body. Its one caller is the tail of TT25, the Data on System screen, and
; PDESC takes nothing in registers (it reads ZZ). The description's numbers
; still print in the number colour, as BPRNT's bracket puts this green back when
; it has printed them, which is why the green is saved in its own byte, pd_save.
;
; The original routine starts by looking for the system in RUPLA and RUGAL, the
; tables of the systems that have a description of their own. They are in the
; token bank, and the Data on System screen runs in the screens bank, so we call
; the routine with the token bank mapped.
;
; First we ask the missions bank to print the description of the remnant of the
; Supernova (request 25), which it does only if that is the selected system, and
; then the original's description is skipped.
;
; ******************************************************************************

pdesc_colour_shim:

        lda     text_attr          ; Save the caller's colour in pd_save, and
        sta     pd_save            ; set the colour to green, the description
        lda     #TXT_GREEN         ; colour
        sta     text_attr

        lda     #25                ; Ask the missions bank to print the
        jsr     ext_call           ; remnant's description (request 25), and if
        bcs     :+                 ; it has (the C flag is set), skip the
                                   ; original's description

        jsr     bank_call          ; Print the original's description, with the
        .word   PDESC_body         ; token bank mapped
        .byte   BANK_TOKENS

:

        lda     pd_save            ; Put the caller's colour back and return
        sta     text_attr          ; from the subroutine
        rts

; ******************************************************************************
;
;       Name: tw_tick
;       Type: Subroutine
;   Category: Text
;    Summary: Run the typewriter after a character has printed, on an LCD
;             screen
;
; ------------------------------------------------------------------------------
;
; The typewriter prints the LCD screens a few characters a frame, with a block
; cursor after the last one. Its code is in the screens bank (tw_tick_body and
; tw_erase_body in x16-screens), and these two guards stay in main memory, so
; the paths that call them often don't map a bank for nothing. tw_tick only does
; anything on an LCD screen, and tw_erase only when the cursor is on the screen.
; dash_refresh calls tw_erase on every pass of the main loop, flight included.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The colour just written
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   tw_erase            Take the typewriter's cursor down, if it is on the
;                       screen
;
; ******************************************************************************

tw_tick:

        ldx     lcd_on             ; If this is not an LCD screen, return from
        bne     :+                 ; the subroutine
        rts

:

        jsr     bank_call          ; Call tw_tick_body in the screens bank,
        .word   tw_tick_body       ; through the shared bracket, which passes A,
        .byte   BANK_SCREENS       ; X and Y on and returns them

tw_erase:

        lda     tw_have            ; If the cursor isn't on the screen, return
        bne     :+                 ; from the subroutine
        rts

:

        jsr     bank_call          ; Call tw_erase_body in the screens bank,
        .word   tw_erase_body      ; through the shared bracket
        .byte   BANK_SCREENS

; ******************************************************************************
;
;       Name: tw_rdkey_x16
;       Type: Subroutine
;   Category: Text
;    Summary: End the typewriter's chirp and cursor before the keyboard scan
;
; ------------------------------------------------------------------------------
;
; This replaces JSR FILLKL in RDKEY. Every wait for a key goes through RDKEY, so
; reaching it means the screen has finished printing and the game is waiting for
; the player. A resting block cursor would say "type here" on a screen that is
; there to be read, so we take it down. While something is being typed, each
; character goes through the plot and leaves a new cursor. We also end the
; typewriter's chirp, so its last note doesn't hold: the disc menu waits here
; without passing through the main loop, which ends it everywhere else.
;
; ******************************************************************************

tw_rdkey_x16:

        jsr     snd_tty_mute       ; End the typewriter's chirp

        jsr     tw_erase           ; Take the typewriter's cursor down

        jmp     FILLKL             ; Scan the keyboard and return from the
                                   ; subroutine using a tail call, so RDKEY goes
                                   ; on as written

; ******************************************************************************
;
;       Name: text_clear_all
;       Type: Subroutine
;   Category: Text
;    Summary: Clear the whole text layer
;
; ------------------------------------------------------------------------------
;
; This sets all 2048 cells of the map to a space in colour 0, which is
; transparent, so the layer is blank and the bitmap shows through it.
;
; ******************************************************************************

text_clear_all:

        stz     VERA_CTRL          ; Point ADDR0 at the start of the map,
        lda     #<VRAM_L1_MAP      ; stepping by 1
        sta     VERA_ADDR_L
        lda     #>VRAM_L1_MAP
        sta     VERA_ADDR_M
        lda     #ADDRH_L1
        sta     VERA_ADDR_H

        ldx     #8                 ; Set counters in X and Y for 8 x 256 = 2048
        ldy     #0                 ; cells

@l:

        lda     #$20               ; Set the cell to a space in colour 0
        sta     VERA_DATA0
        stz     VERA_DATA0

        iny                        ; Loop back until we have cleared all 2048
        bne     @l                 ; cells
        dex
        bne     @l

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: cell_addr
;       Type: Subroutine
;   Category: Text
;    Summary: Point ADDR0 at a cell of the text layer
;
; ------------------------------------------------------------------------------
;
; The cell's address is VRAM_L1_MAP + tcy * 128 + (tcx + text_xcell) * 2, and
; ADDR0 steps by 1, so the character and then its colour can be written through
; DATA0.
;
; On a terminal (with a fold of 0), the title rows 0 and 1 move 4 cells to the
; right, so the titles stay centred as the BBC centres them, on 32 columns. The
; shift is made here, the one place that works out a cell's address, so the
; plot, the typewriter's cursor and its erase all agree on where a character is,
; and a title split into two prints moves as one piece. The market (view 2), the
; comms terminal (3), the contracts board (4) and the equipment screen (32) lay
; out their own headers across the full width, so their title rows don't move.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   tcx                 The column, in the BBC's columns
;
;   tcy                 The row
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   Y                   Y is preserved, as chpr_plot_x16 keeps the character in
;                       it
;
; ******************************************************************************

cell_addr:

        stz     VERA_CTRL          ; Select ADDR0

        stz     tth                ; Set tth(1 0) = tcy * 128, by shifting tcy
        lda     tcy                ; left seven times, as each row is 64 cells
        sta     ttl                ; of two bytes
        ldx     #7
@sh:    asl     ttl
        rol     tth
        dex
        bne     @sh

        lda     tcx                ; Set A = tcx + text_xcell, the cell's column
        clc
        adc     text_xcell

        ldx     tcy                ; If this is not a title row (row 2 or more),
        cpx     #2                 ; or the fold is not 0, jump to @nosh, as the
        bcs     @nosh              ; row doesn't shift
        ldx     text_xcell
        bne     @nosh

        ldx     QQ11               ; If this is the market (2), the equipment
        cpx     #2                 ; screen (32), the comms terminal (3) or the
        beq     @nosh              ; contracts board (4), jump to @nosh, as they
        cpx     #32                ; lay out their own headers
        beq     @nosh
        cpx     #3
        beq     @nosh
        cpx     #4
        beq     @nosh

        clc                        ; Move the title row 4 cells to the right
        adc     #4

@nosh:

        asl     a                  ; Add the column * 2 to tth(1 0)
        clc
        adc     ttl
        sta     ttl
        bcc     @nc
        inc     tth

@nc:

        lda     tth                ; Add the map's base address, which is a
        clc                        ; whole number of pages, to the high byte
        adc     #>VRAM_L1_MAP
        sta     tth

        lda     ttl                ; Point ADDR0 at the cell, stepping by 1, and
        sta     VERA_ADDR_L        ; return from the subroutine
        lda     tth
        sta     VERA_ADDR_M
        lda     #ADDRH_L1
        sta     VERA_ADDR_H
        rts

; ******************************************************************************
;
;       Name: chpr_plot_x16 (Part 1 of 2)
;       Type: Subroutine
;   Category: Text
;    Summary: Print a character in the text layer: the cell and its colour
;
; ------------------------------------------------------------------------------
;
; CHPR's head reaches this at RR1, in place of the original's plot. The head has
; dealt with the control codes and the cursor, and the CPU stack holds the
; caller's X and Y, which RR4 restores on the way out, along with A from K3, and
; it clears the C flag, as CHPR returns.
;
; The page is 24 rows deep, as the BBC's is, except while the disc catalogue
; prints, when it is 22, so the listing stays clear of the dashboard. A
; character that would print below the page goes to part 2.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The character (32 to 126, or 127 to delete the character
;                       to the left)
;
;   Y                   The same as A
;
;   XC                  The text column
;
;   YC                  The text row
;
;   K3                  The caller's A
;
; ******************************************************************************

chpr_plot_x16:

        cld                        ; Clear the decimal flag, in case the caller
                                   ; left it set

        cpy     #127               ; If the character is 127, jump to @del to
        beq     @del               ; delete the character to the left

        lda     YC                 ; Set A to the row, and compare it with the
        ldx     CATF               ; depth of the page: 22 if the catalogue is
        beq     @full              ; printing (CATF is non-zero), or 24
        cmp     #22                ; otherwise
        bra     @chk

@full:

        cmp     #24

@chk:

        bcs     @offbot            ; If the row is below the page, jump to
                                   ; @offbot in part 2

        sta     tcy                ; Set tcy and tcx to the cursor, before it
        lda     XC                 ; moves on, as the BBC plots at the column
        sta     tcx                ; before CHPR's INC XC

        jsr     tw_erase           ; Take the typewriter's cursor down first, so
                                   ; this character can't be taken for the one
                                   ; that covered it

        inc     XC                 ; Move the cursor on to the next column

        jsr     cell_addr          ; Point ADDR0 at the cell

        tya                        ; Write the character into the cell, as its
        sta     VERA_DATA0         ; code is its tile number

        lda     tcy                ; If this is row 2 or below, jump to @cat to
        cmp     #2                 ; choose the colour
        bcs     @cat

        stz     txt_hlc            ; Rows 0 and 1 are the banner, which is
        lda     #TXT_LTCYAN        ; always in the heading colour, so drop any
        bra     @wat               ; highlight, set A to light cyan and jump to
                                   ; @wat to write it

@cat:

        lda     txt_hlc            ; If the character isn't highlighted, jump to
        beq     @attr              ; @attr to use the current colour

        stz     txt_hlc            ; The character is highlighted, so clear the
        lda     #TXT_LTCYAN        ; flag and set A to light cyan, the label
        cpy     #'0'               ; colour, and if the character isn't a digit,
        bcc     @wat               ; jump to @wat to write it
        cpy     #'9'+1
        bcs     @wat

        lda     #TXT_YELLOW        ; The character is a highlighted digit, so
        bra     @wat               ; set A to yellow, the number colour, and
                                   ; jump to @wat to write it

@attr:

        lda     text_attr          ; Set A to the current colour

@wat:

        ldx     pal_regime         ; If the screens palette is in window 0
        bne     @keep              ; (pal_regime is non-zero), jump to @keep to
                                   ; write the colour as it is

        tax                        ; This is the flight palette, so look up the
        lda     txt_flight_map,x   ; colour's flight entry in txt_flight_map

@keep:

        sta     VERA_DATA0         ; Write the colour into the cell

        jsr     tw_tick            ; Run the typewriter, which leaves its cursor
                                   ; on the next cell and paces the printing, on
                                   ; an LCD screen

        cpy     #':'               ; If the character is a colon, and the colon
        bne     @nocol             ; sweep is on, call colon_label_sweep to
        ldx     txt_nosweep        ; recolour the label before it in the label
        bne     @nocol             ; colour
        jsr     colon_label_sweep

@nocol:

        jmp     RR4                ; Jump to RR4 to restore the registers and
                                   ; return from CHPR

@del:

        dec     XC                 ; Move the cursor back onto the character to
                                   ; delete

        lda     YC                 ; Point ADDR0 at its cell
        sta     tcy
        lda     XC
        sta     tcx
        jsr     cell_addr

        lda     #' '               ; Set the cell to a space in colour 0, which
        sta     VERA_DATA0         ; is transparent
        stz     VERA_DATA0

        jmp     RR4                ; Jump to RR4 to restore the registers and
                                   ; return from CHPR

; ******************************************************************************
;
;       Name: chpr_plot_x16 (Part 2 of 2)
;       Type: Subroutine
;   Category: Text
;    Summary: Print a character in the text layer: a print below the page
;
; ------------------------------------------------------------------------------
;
; While the disc catalogue prints, a print below the page waits for RETURN and
; starts a new page, as the Master Compact's CHPR does. The page starts with
; extended token 3, the catalogue's heading, which is what CATS prints on the
; first page, so every page has the heading and the listing goes on below it, at
; column 1 as CATS starts it.
;
; Otherwise, a print below the page clears the screen and prints the character
; at the top left, at column 1 and row 1, as the original does. Both paths print
; the character by going back into CHPR's head at RRNEW with A set to it.
;
; ******************************************************************************

@offbot:

        lda     CATF               ; If the catalogue isn't printing, jump to
        beq     @clr               ; @clr to clear the screen

@rel:

        jsr     RETURN             ; Wait until RETURN is not being pressed. The
        bmi     @rel               ; press that entered the directory command is
                                   ; often still held, as the X16's disc is
                                   ; quick to answer, and it would turn the
                                   ; first page unseen

@wait:

        jsr     RETURN             ; Wait until RETURN is pressed, as the
        bpl     @wait              ; original CHPR does

        lda     K3                 ; Store the character on the stack, as the
        pha                        ; heading's own prints change K3

        stz     CATF               ; Set CATF = 0 while the heading prints, as
                                   ; CATF stops CHPR's head clearing the screen
                                   ; for character 11

        lda     #1                 ; Set nar_force, so the screen clear keeps
        sta     nar_force          ; the 256-pixel window, as the rest of the
                                   ; disc screens do

        lda     #3                 ; Print extended token 3, which clears the
        jsr     DETOK              ; screen and prints the catalogue's heading

        lda     #1                 ; Set CATF back to 1, and move the cursor to
        sta     CATF               ; column 1, where CATS starts the listing
        sta     XC

        pla                        ; Restore the character into K3 and A, and
        sta     K3                 ; jump to RRNEW in CHPR's head to print it
        jmp     RRNEW

@clr:

        jsr     TTX66              ; Clear the screen

        lda     #1                 ; Move the cursor to column 1, row 1
        sta     XC
        sta     YC

        lda     K3                 ; Set A to the character we are printing, and
        jmp     RRNEW              ; jump to RRNEW in CHPR's head to print it
