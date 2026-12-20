; ******************************************************************************
;
; ELITE 0x10 - THE ABOUT SCREEN (x16-about.asm)
;
; "5. About" on the disc access menu: the port's credits and thank-yous, typed
; a page at a time on the LCD terminal in the terminal chirp style, from a
; text file on the disk.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The About screen
; ---------------------------
;
; The text is assets/about/about.txt, which tools/build_about.py lays out and
; encodes into ABOUT.BIN; the boot loads that into BANK_ABOUT, and this module
; plays it from the docked bank through a resident far read (about_farb: a bank
; cannot map another bank in over itself, so the read sits in main memory, as
; the contracts' con_farb does).
;
; The stream: a byte with bit 7 set is a column (XC = its low six bits); $10
; to $1F set the colour (the low nibble is the cell attribute, a slot of the
; screens palette: the tool's marker table says which); 10 is the next row; 12
; is the next page, which prints ...more on row 21 and waits for a key; 0 is
; the end, which waits for a key and returns to the menu. Everything else is a
; printed character, through the seed's CHPR, so the LCD typewriter paces and
; chirps it as it does every other docked screen. Rows 0 and 1 are the banner
; band (always cyan), so a page's text starts on row 2.
;
; The label rule (x16-text's colon sweep: everything before a colon on a row
; turns cyan) would recolour a white title that ends in a colon, so each page
; raises txt_nosweep after its clear, and the next screen clear drops it.
;
; ******************************************************************************

.include "x16-defs.inc"
.include "x16-mem.inc"

.export about_x16                  ; SVE_cold's key hook (scaffold-patched in
                                   ;   beside its CMP #'4')
.import SVE_cold                   ; the seed's disc menu, in this bank
.import TRADEMODE                  ; the seed: clear, border, QQ11 = A, FLKB
.import CHPR                       ; the seed: print A at (XC, YC) - the LCD
                                   ;   typewriter and its chirp ride it
.import RDKEY, DELAY               ; the seed: the key scan, the frame wait
.import text_attr                  ; x16-text: the cell colour the plot writes
.import txt_nosweep                ; x16-text: 1 = no colon label sweep
.importzp XC, YC                   ; the text cursor

ABOUT_QQ11    = 36                 ; the view type: a terminal (bits 6-7 clear,
                                   ;   not 13), and no other screen's number
ABOUT_ROW0    = 2                  ; the first text row (0-1 are the banner band)
ABOUT_MORE_ROW = 21                ; "...more" goes here, under the page's rows
ABOUT_MORE_COL = 1                 ; at the text column (cells 1 to 38, the
                                   ;   wide terminals' one-cell margin)
TXT_LTCYAN    = $02                ; the accent cyan (x16-text's value): the
                                   ;   page prompt, and each page opens in it

; ******************************************************************************
;
;       Name: about_farb
;       Type: Subroutine
;   Category: About
;    Summary: Read the next byte of the About stream from BANK_ABOUT
;
; ------------------------------------------------------------------------------
;
; Resident: the docked bank cannot map the About bank in over itself. The
; stream pointer is the operand of the load, as con_farb's is; about_rewind
; puts it back to the bank's start.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The byte (the flags reflect it)
;
;   X                   X is clobbered
;
; ******************************************************************************

.segment "CODE"

about_farb:

 LDX RAM_BANK           ; The caller's bank, and the About bank in
 LDA #BANK_ABOUT
 STA RAM_BANK

about_ld:

 LDA $A000              ; The byte (the address is the pointer, patched below)

 STX RAM_BANK           ; The caller's bank back

 INC about_ld+1         ; The pointer on (the INCs set the flags from the
 BNE about_rts          ; pointer, so the compare below puts them back on
 INC about_ld+2         ; the byte for the caller's BEQ and BMI)

about_rts:

 CMP #0                 ; The flags from the byte

 RTS                    ; Return from the subroutine

; ******************************************************************************
;
;       Name: about_rewind
;       Type: Subroutine
;   Category: About
;    Summary: Point the About stream at its start
;
; ******************************************************************************

about_rewind:

 LDA #<$A000            ; The pointer to the bank's start
 STA about_ld+1
 LDA #>$A000
 STA about_ld+2

 RTS                    ; Return from the subroutine

; ******************************************************************************
;
;       Name: about_x16
;       Type: Subroutine
;   Category: About
;    Summary: The disc menu's key hook: 5 is the About screen
;
; ------------------------------------------------------------------------------
;
; SVE_cold's dispatch has the key in A and tests it against '4' (the default
; commander) last, with BNE feb13 - the menu's exit - after the test. The JSR
; here sits before that BNE: a 5 runs the screen and re-enters the menu at its
; own stack depth (the JSR's return dropped), as the catalogue's return does;
; any other key is tested against '4' again for the seed's branch.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The key pressed
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   Z flag              Set if the key was '4' (for the seed's BNE feb13)
;
; ******************************************************************************

.segment "DOCKBANK"

about_x16:

 CMP #'5'               ; Not 5: hand the seed its own test back
 BNE about_not

 JSR about_cold         ; The About screen, to its last key

 PLA                    ; Drop the JSR's return: the menu re-enters at
 PLA                    ; SVE_cold's own depth

 JMP SVE_cold           ; The disc menu again

about_not:

 CMP #'4'               ; The flags the seed's BNE feb13 expects
 RTS

; ******************************************************************************
;
;       Name: about_cold
;       Type: Subroutine
;   Category: About
;    Summary: Type the About pages from the stream, a key between them
;
; ******************************************************************************

about_cold:

 JSR about_rewind       ; The stream from its start

 JSR about_page         ; The first page's terminal

about_loop:

 JSR about_farb         ; The next byte

 BEQ about_end          ; 0: the end

 BMI about_col          ; Bit 7 set: a column

 CMP #10                ; 10: the next row
 BEQ about_row

 CMP #12                ; 12: the next page
 BEQ about_more

 CMP #$20               ; Under $20: a colour, its low nibble the attribute
 BCC about_attr

 JSR CHPR               ; A character, through the typewriter (CHPR keeps X
                        ; and Y)

 BRA about_loop         ; The next byte

about_col:

 AND #%00111111         ; The column
 STA XC

 BRA about_loop         ; The next byte

about_row:

 INC YC                 ; The next row

 BRA about_loop         ; The next byte

about_attr:

 AND #%00001111         ; The colour: a slot of the screens palette, as the
 STA text_attr          ; cell attribute

 BRA about_loop         ; The next byte

about_more:

 LDA #ABOUT_MORE_ROW    ; "...more" on its row, in the accent colour
 STA YC
 LDA #ABOUT_MORE_COL
 STA XC
 LDA #TXT_LTCYAN
 STA text_attr

 LDX #0

about_mloop:

 LDA about_str,X        ; The next character of "...more", to its 0
 BEQ about_mkey
 JSR CHPR
 INX
 BNE about_mloop

about_mkey:

 JSR about_key          ; A key, then a fresh terminal for the next page
 JSR about_page

 BRA about_loop         ; The next byte

about_end:

 JMP about_key          ; The last page stays until a key, returning from
                        ; the subroutine using a tail call

; ******************************************************************************
;
;       Name: about_page
;       Type: Subroutine
;   Category: About
;    Summary: A fresh terminal for a page: cleared, the cursor on row 2 in the
;             accent colour, the colon label rule off
;
; ******************************************************************************

about_page:

 LDA #ABOUT_QQ11        ; Clear the terminal and draw its border, QQ11 = 36,
 JSR TRADEMODE          ; the keyboard flushed (the clear drops txt_nosweep)

 LDA #1                 ; No colon sweep on this page: a title's colon keeps
 STA txt_nosweep        ; its white

 LDA #ABOUT_ROW0        ; The cursor on the first text row
 STA YC

 LDA #TXT_LTCYAN        ; The body colour until the stream says otherwise
 STA text_attr

 RTS                    ; Return from the subroutine

; ******************************************************************************
;
;       Name: about_key
;       Type: Subroutine
;   Category: About
;    Summary: Wait for a key: none held, a press, then none again (the
;             contracts' con_anykey)
;
; ******************************************************************************

about_key:

 JSR about_up           ; No key held first (about_up, fallen into, returns)

about_dn:

 JSR RDKEY              ; Then a key (RDKEY is the typewriter's end: the block
 BEQ about_dn           ; cursor goes and the chirp stops)

about_up:

 LDY #2                 ; Then none again, two frames on
 JSR DELAY
 JSR RDKEY
 BNE about_up

 RTS                    ; Return from the subroutine

; ******************************************************************************
;
;       Name: about_str
;       Type: Variable
;   Category: About
;    Summary: The page prompt
;
; ******************************************************************************

about_str:

 .byte "...more", 0
