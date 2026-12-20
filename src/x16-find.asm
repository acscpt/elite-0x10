; ******************************************************************************
;
; ELITE 0x10 - THE CHART'S SEARCH (x16-find.asm)
;
; What the search on the charts (F, "PLANET NAME?") does when the galaxy has no
; system of the name that was typed in.
;
; ------------------------------------------------------------------------------
;
; Deep dive: A name that is not on the chart
; ------------------------------------------
; HME2 compares the name with those of all 256 systems in the galaxy. When none
; of them match, it puts the crosshairs back where they were, beeps and prints
; "UNKNOWN PLANET". find_fail_x16 takes the place of the first of those steps,
; so it runs after a failed search and at no other time.
;
; There is one name that it knows, and the chart would rather it didn't. The
; terminal loses its picture to snow for three seconds, and the answer is not
; the usual one: it is one of a handful, picked at random, and never the same
; one twice running. The name and the answers are stored scrambled, so they
; can't be read in the game's files.
;
; The snow is a text layer of its own. Nothing is drawn over the chart or its
; text, so there is nothing to put back afterwards: layer 1 is pointed at
; another tile map and another set of tiles, and then back at its own. Both are
; in the gap in VRAM between screen buffer A and the first of the sprite images:
;
;   $09600-$09D7F       The tile map, 32x32 cells of two bytes, of which the 30
;                       rows on the screen are written. The screen is 40 cells
;                       wide, so the map's first eight columns show again on the
;                       right, which can't be seen in snow
;
;   $09D80-$09F7F       64 tiles of random dots. Tiles have to start on a 2 KB
;                       boundary, so layer 1 is given $09800 and these are tile
;                       numbers $B0 to $EF
;
; The snow is light: only one dot in 32 is set in the tiles, and the rest are
; transparent, so the chart shows through without its text. The rows of the
; dashboard have no tiles. The map's other 23 rows are filled with tiles picked
; at random in every frame, which takes about a third of the frame and keeps
; ahead of the beam, as it starts at the vertical blank.
;
; The crosshairs are a sprite, which shows over both layers, so they stay in
; sight, and they hop about the view until the picture is back for good.
;
; ******************************************************************************

.include "x16-defs.inc"
.include "x16-mem.inc"

.export find_fail_x16              ; HME2's JSR TT111, when nothing matched

.import TT111, TT103               ; The seed: select the nearest system to the
                                   ; crosshairs, and show the crosshairs
.import MT15                       ; The seed: switch to left-aligned text
.import CHPR                       ; The seed: print a character
.import DNOIZ                      ; The seed: non-zero if the sound is off
.import text_attr                  ; x16-text: the colour of the text
.import frtick                     ; x16-irq: a count of the vertical blanks,
                                   ; which runs on while we are docked
.importzp INWK, DL                 ; The seed: the search term is at INWK+5, and
                                   ; the vertical blank makes DL non-zero
.importzp RAND                     ; The seed: the game's random numbers

VERA_L1_CONFIG    = $9F34          ; VERA's layer 1 registers
VERA_L1_MAPBASE   = $9F35
VERA_L1_TILEBASE  = $9F36

FIND_LEN    = 6                    ; The length of the name

FIND_KEY    = $5A                  ; The name and the answers are stored with
                                   ; this EOR'd into them

FIND_COUNT  = 12                   ; The number of answers in find_text

FIND_COL    = 15                   ; The colour of the answers: the palette slot
                                   ; of the charts' other alert, for a route
                                   ; that doesn't exist

SNOW_MAP    = $9600                ; The snow's tile map in VRAM (bank 0)

SNOW_BASE   = $9800                ; The tile base that reaches the snow's tiles

SNOW_TILE   = $B0                  ; The number of the first of the 64 tiles

SNOW_TILES  = SNOW_BASE + SNOW_TILE * 8

SNOW_ROWS   = 23                   ; The rows of the map with snow in them,
                                   ; which are those of the view

PSG_HISS    = $F9C8                ; PSG voice 2 at VRAM $1F9C8, the teletype's
                                   ; own, which is silent while nothing prints

SNOW_ANDS   = 5                    ; How many random numbers are ANDed together
                                   ; for each byte of the tiles, so one dot in
                                   ; 2^SNOW_ANDS is set

HOP_FRAMES  = 6                    ; How many frames the crosshairs stay in one
                                   ; place for

HISS_VOL    = %11000000 + 46       ; The hiss in both channels, under the beeps

.assert SNOW_MAP >= VRAM_BUF_SIZE, error, "snow map"
.assert SNOW_TILES >= SNOW_MAP + 30 * 64, error, "snow tiles"
.assert SNOW_TILES + 512 <= VRAM_FX_SCRATCH, error, "snow end"

; ******************************************************************************
;
;       Name: find_fail_x16
;       Type: Subroutine
;   Category: Charts
;    Summary: Select the nearest system after a failed search, as HME2 does,
;             unless the name is the one we know
;
; ------------------------------------------------------------------------------
;
; This replaces the JSR TT111 that HME2 makes when no system has matched. For
; any other name it is that JSR. For the one we know it finishes the search
; itself, and returns to HME2's caller.
;
; ******************************************************************************

.segment "SCRBANK"

find_fail_x16:

        ldx     #FIND_LEN          ; The name has to end where ours does, so if
        lda     INWK+5,x           ; the character after it is not a carriage
        cmp     #13                ; return, jump to @no
        bne     @no

@next:

        lda     INWK+5-1,x         ; Set A to the X-th character of the name, in
        ora     #%00100000         ; lower case, scrambled as ours is

        eor     #FIND_KEY          ; If it doesn't match, jump to @no
        cmp     find_name-1,x
        bne     @no

        dex                        ; Loop back for the character before it,
        bne     @next              ; until we have matched them all, and then
        bra     @found             ; jump to @found, as this is the one

@no:

        jmp     TT111              ; Do what HME2 was about to, and go back to
                                   ; it to say that the planet is unknown

@found:

        pla                        ; Drop our return address, as HME2 has
        pla                        ; nothing left to do

        lda     frtick             ; Mix the moment that RETURN was pressed into
        eor     snow_seed          ; snow_rnd, as the game's random numbers are
        ora     #1                 ; the same every time it is loaded, and so
        sta     snow_seed          ; the answers would be too

        jsr     TT111              ; Select the system that was selected before
                                   ; the search

        jsr     snow               ; Lose the picture

        jsr     TT103              ; Put the crosshairs back where they were

        jsr     MT15               ; Switch to left-aligned text, as the answer
                                   ; that we are standing in for does

        lda     text_attr          ; Print the answer in FIND_COL, keeping the
        pha                        ; colour that it was in on the stack
        lda     #FIND_COL
        sta     text_attr

        lda     RAND               ; Set A to a random number. The game's own
        eor     snow_seed          ; random numbers are only read, not moved on

:

        cmp     #FIND_COUNT        ; Reduce it to the number of an answer, which
        bcc     :+                 ; is from 0 to FIND_COUNT - 1
        sbc     #FIND_COUNT
        bra     :-

:

        cmp     find_last          ; If it is the last answer we gave, move on
        bne     :+                 ; to the next one, going back to 0 after the
        inc     a                  ; last of them
        cmp     #FIND_COUNT
        bcc     :+
        lda     #0

:

        sta     find_last
        tay

        ldx     #0                 ; Set X to the offset of the first answer,
        tya                        ; and if that is the one, jump to @print
        beq     @print

@skip:

        lda     find_text,x        ; Step past the zero at the end of an answer,
        inx                        ; Y times
        cmp     #FIND_KEY
        bne     @skip
        dey
        bne     @skip

@print:

        phx                        ; Print the space and the bracket that all of
        lda     #' '               ; the answers start with
        jsr     CHPR
        lda     #'['
        jsr     CHPR
        plx

@char:

        lda     find_text,x        ; Unscramble the X-th character, and jump to
        eor     #FIND_KEY          ; @done if it is the zero at the end
        beq     @done

        phx                        ; Print it
        jsr     CHPR
        plx

        inx                        ; Loop back for the next character
        bra     @char

@done:

        lda     #']'               ; Print the closing bracket
        jsr     CHPR

        pla                        ; Restore the colour and return from HME2
        sta     text_attr
        rts

; ******************************************************************************
;
;       Name: snow
;       Type: Subroutine
;   Category: Charts
;    Summary: Show snow over the view for three seconds, with a hiss
;
; ------------------------------------------------------------------------------
;
; The picture goes, and flickers back three times before it stays. The
; crosshairs hop about all the while, and are left wherever they got to. See the
; deep dive at the top of this file for how the snow is drawn.
;
; ******************************************************************************

snow:

        lda     #<SNOW_TILES       ; Fill the 64 tiles, which are 512 bytes,
        ldx     #>SNOW_TILES       ; with random dots, as two lots of 256
        jsr     snow_addr
        ldy     #0

:

        jsr     snow_dots
        sta     VERA_DATA0
        jsr     snow_dots
        sta     VERA_DATA0
        iny
        bne     :-

        lda     #<SNOW_MAP         ; Clear the map's 30 rows, which are 1,920
        ldx     #>SNOW_MAP         ; bytes, as colour 0 on colour 0 is
        jsr     snow_addr          ; transparent. This is for the rows of the
        ldx     #8                 ; dashboard: the last of the eight lots of
                                   ; 256 bytes is cut short
:

        stz     VERA_DATA0
        iny
        cpx     #1
        bne     @full
        cpy     #128
        beq     @clear

@full:

        tya
        bne     :-
        dex
        bra     :-

@clear:

        ldx     #0                 ; Set X to count through the steps in
                                   ; snow_steps

@step:

        lda     snow_steps,x       ; Set Y to the number of frames that this
        beq     @end               ; step lasts for, and jump to @end if it is
        tay                        ; the zero after the last step

        phx                        ; Store the step on the stack

@frame:

        stz     DL                 ; Wait for the vertical blank
:       lda     DL
        beq     :-

        pla                        ; If this is an odd step, jump to @picture,
        pha                        ; as the picture is back for this one
        lsr     a
        bcs     @picture

        stz     VERA_CTRL          ; Point layer 1 at the snow: a 32x32 map with
        lda     #%00001000         ; one bit per pixel, whose colours can be any
        sta     VERA_L1_CONFIG     ; of the 256 in the palette
        lda     #SNOW_MAP >> 9
        sta     VERA_L1_MAPBASE
        lda     #(SNOW_BASE >> 9) & $FC
        sta     VERA_L1_TILEBASE

        phy                        ; Fill the view with new snow
        jsr     snow_fill
        ply

        jsr     hiss               ; And make it hiss

        bra     @wait

@picture:

        jsr     snow_off           ; Show the chart, in silence

@wait:

        dec     hop_n              ; If the crosshairs have been in one place
        bne     :+                 ; for long enough, throw them somewhere else
        jsr     hop

:

        dey                        ; Loop back until the step is over
        bne     @frame

        plx                        ; Move on to the next step
        inx
        bra     @step

@end:

                                   ; Fall through into snow_off to leave layer 1
                                   ; as we found it

; ******************************************************************************
;
;       Name: snow_off
;       Type: Subroutine
;   Category: Charts
;    Summary: Point layer 1 back at the text, and stop the hiss
;
; ------------------------------------------------------------------------------
;
; The values are those that text_init sets: a 64x32 map with one bit per pixel,
; at VRAM_L1_MAP, with the font for its tiles.
;
; ******************************************************************************

snow_off:

        stz     VERA_CTRL          ; Restore layer 1's registers
        lda     #$10
        sta     VERA_L1_CONFIG
        lda     #VRAM_L1_MAP >> 9
        sta     VERA_L1_MAPBASE
        lda     #(VRAM_CHARSET >> 9) & $FC
        sta     VERA_L1_TILEBASE

        lda     #<(PSG_HISS + 2)   ; Zero the voice's volume
        ldx     #>(PSG_HISS + 2)
        jsr     snow_addr
        lda     #$11
        sta     VERA_ADDR_H
        stz     VERA_DATA0

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: snow_fill
;       Type: Subroutine
;   Category: Charts
;    Summary: Fill the view's rows of the map with random tiles
;
; ******************************************************************************

snow_fill:

        lda     #<SNOW_MAP         ; Point ADDR0 at the start of the map
        ldx     #>SNOW_MAP
        jsr     snow_addr

        ldy     #SNOW_ROWS         ; Set Y to count the rows

@row:

        ldx     #32                ; Set X to count the cells in the row

@cell:

        jsr     snow_rnd           ; Write one of the 64 tiles, picked at random
        and     #63
        clc
        adc     #SNOW_TILE
        sta     VERA_DATA0

        phx                        ; Write its colour: one of four, all of them
        lda     snow_seed+1        ; pale, with the chart between the dots
        and     #3
        tax
        lda     snow_cols,x
        sta     VERA_DATA0
        plx

        dex                        ; Loop back for the next cell in the row
        bne     @cell

        dey                        ; Loop back for the next row
        bne     @row

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: hop
;       Type: Subroutine
;   Category: Charts
;    Summary: Move the crosshairs to a random place in the view
;
; ------------------------------------------------------------------------------
;
; The crosshairs are sprite 0, which is 16 pixels square. Only its position is
; changed, so TT103 puts it back by drawing the crosshairs as it always does.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   Y                   Y is preserved
;
; ******************************************************************************

hop:

        lda     #HOP_FRAMES        ; Start counting the frames again
        sta     hop_n

        lda     #<(VRAM_SPR_ATTR + 2)
                                   ; Point ADDR0 at the sprite's x-coordinate,
        ldx     #>(VRAM_SPR_ATTR + 2) ; which is in VRAM bank 1
        jsr     snow_addr
        lda     #$11
        sta     VERA_ADDR_H

        jsr     snow_rnd           ; Set the x-coordinate to a random number
        and     #31                ; from 8 to 294, as the sum of two of them,
        clc                        ; which has a ninth bit
        adc     #8
        sta     hop_t
        jsr     snow_rnd
        clc
        adc     hop_t
        sta     VERA_DATA0
        lda     #0
        rol     a
        sta     VERA_DATA0

        jsr     snow_rnd           ; Set the y-coordinate to a random number
        and     #31                ; from 8 to 166 in the same way, which keeps
        clc                        ; the sprite above the dashboard
        adc     #8
        sta     hop_t
        jsr     snow_rnd
        and     #127
        clc
        adc     hop_t
        sta     VERA_DATA0
        stz     VERA_DATA0

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: hop_n
;       Type: Variable
;   Category: Charts
;    Summary: The number of frames until the crosshairs hop, which is in the
;             screens bank as it is RAM
;
; ******************************************************************************

hop_n:

        .byte   HOP_FRAMES

; ******************************************************************************
;
;       Name: hop_t
;       Type: Variable
;   Category: Charts
;    Summary: Scratch for hop and snow_dots, which is in the screens bank as it
;             is RAM
;
; ******************************************************************************

hop_t:

        .byte   0

; ******************************************************************************
;
;       Name: hiss
;       Type: Subroutine
;   Category: Sound
;    Summary: Set the teletype's voice to noise at a random high pitch
;
; ------------------------------------------------------------------------------
;
; This is called in every frame of the snow, so the pitch jumps about. It does
; nothing if the sound is off.
;
; ******************************************************************************

hiss:

        lda     DNOIZ              ; If the sound is off, return from the
        bne     @off               ; subroutine

        lda     #<PSG_HISS         ; Point ADDR0 at the voice's registers, which
        ldx     #>PSG_HISS         ; are in VRAM bank 1
        jsr     snow_addr
        lda     #$11
        sta     VERA_ADDR_H

        jsr     snow_rnd           ; Set the frequency to $8000 or more
        sta     VERA_DATA0
        ora     #%10000000
        sta     VERA_DATA0

        lda     #HISS_VOL          ; Set the volume, and the noise waveform
        sta     VERA_DATA0
        lda     #%11000000
        sta     VERA_DATA0

@off:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: snow_addr
;       Type: Subroutine
;   Category: VERA
;    Summary: Point ADDR0 at (X A) in VRAM bank 0, stepping by 1
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   (X A)               The address in VRAM
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   Y                   Y is preserved
;
; ******************************************************************************

snow_addr:

        stz     VERA_CTRL          ; Select ADDR0 and set it to (X A)
        sta     VERA_ADDR_L
        stx     VERA_ADDR_M

        lda     #$10               ; Step by 1
        sta     VERA_ADDR_H

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: snow_dots
;       Type: Subroutine
;   Category: Charts
;    Summary: Return a byte of random dots with only a few of them set
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The byte, in which each bit is set one time in 32
;
;   Y                   Y is preserved
;
; ******************************************************************************

snow_dots:

        ldx     #SNOW_ANDS         ; AND together SNOW_ANDS random numbers,
        lda     #$FF               ; starting from all the bits set

:

        sta     hop_t
        jsr     snow_rnd
        and     hop_t
        dex
        bne     :-

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: snow_rnd
;       Type: Subroutine
;   Category: Maths (Arithmetic)
;    Summary: Return the next number from a 16-bit shift register
;
; ------------------------------------------------------------------------------
;
; The game's own random numbers are left alone, as DORND would be slower and the
; snow would disturb what they decide next.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The next random number
;
;   X, Y                X and Y are preserved
;
; ******************************************************************************

snow_rnd:

        lda     snow_seed+1        ; Shift the register right by one, and if a 1
        lsr     a                  ; comes out, flip the bits that make it run
        ror     snow_seed          ; through all 65,535 values. It starts from a
        bcc     :+                 ; value other than zero, so it is never zero
        eor     #$B4

:

        sta     snow_seed+1

        eor     snow_seed          ; Mix the two bytes, as the low one on its
                                   ; own is mostly the last number shifted along

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: snow_seed
;       Type: Variable
;   Category: Charts
;    Summary: The shift register of snow_rnd, which is in the screens bank as it
;             is RAM
;
; ******************************************************************************

snow_seed:

        .word   $ACE1

; ******************************************************************************
;
;       Name: snow_cols
;       Type: Variable
;   Category: Charts
;    Summary: The colours of the snow, as entries in the whole palette
;
; ------------------------------------------------------------------------------
;
; These are four of the greys of the dashboard's metal, which are in the palette
; on every screen.
;
; ******************************************************************************

snow_cols:

        .byte   52, 50, 51, 54     ; #99A, #889, #778 and #667

; ******************************************************************************
;
;       Name: snow_steps
;       Type: Variable
;   Category: Charts
;    Summary: How long the picture goes and comes back for, in frames, starting
;             with the first time it goes: 180 frames in all, which is 3 seconds
;
; ******************************************************************************

snow_steps:

        .byte   10, 5, 90, 4, 45, 6, 20, 0

; ******************************************************************************
;
;       Name: find_name
;       Type: Variable
;   Category: Charts
;    Summary: The name we know, in lower case and scrambled
;
; ******************************************************************************

find_name:

        .byte   'r' ^ FIND_KEY, 'a' ^ FIND_KEY, 'x' ^ FIND_KEY
        .byte   'x' ^ FIND_KEY, 'l' ^ FIND_KEY, 'a' ^ FIND_KEY

; ******************************************************************************
;
;       Name: find_last
;       Type: Variable
;   Category: Charts
;    Summary: The number of the last answer we gave, or $FF for none yet, which
;             is in the screens bank as it is RAM
;
; ******************************************************************************

find_last:

        .byte   $FF

; ******************************************************************************
;
;       Name: find_text
;       Type: Variable
;   Category: Charts
;    Summary: The answers, scrambled, each ending in a zero and without the
;             brackets that go round them
;
; ------------------------------------------------------------------------------
;
; An answer goes on one row, so it can be 35 characters long, and X counts
; through all of them, so together they have to fit in a page. FIND_COUNT is how
; many there are.
;
; ******************************************************************************

.macro answer text

        .assert .strlen(text) <= 35, error, "answer too long"
        .repeat .strlen(text), i
        .byte   .strat(text, i) ^ FIND_KEY
        .endrepeat
        .byte   FIND_KEY

        .ifndef answers
        answers .set 0
        .endif
        answers .set answers + 1

.endmacro

find_text:

        answer  "CLASSIFIED"
        answer  "ACCESS DENIED"
        answer  "REFER TO ADMIRAL HOLDSTOCK"
        answer  "THERE IS NO SUCH PLACE"
        answer  "THIS SEARCH HAS BEEN LOGGED"
        answer  "RECORD REMOVED BY ORDER"
        answer  "NAVAL INTELLIGENCE ALERTED"
        answer  "NOT AUTHORISED"
        answer  "DATA ERASED"
        answer  "CHECKSUM ERROR"
        answer  "QUERY TERMINATED"
        answer  "HOW ABOUT A NICE GAME OF CHESS?"

.assert * - find_text <= 256, error, "answers over a page"
.assert answers = FIND_COUNT, error, "FIND_COUNT is wrong"
