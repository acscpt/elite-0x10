; ******************************************************************************
;
; ELITE 0x10 - THE DISK MENU'S HIGHLIGHT BAR (x16-diskmenu.asm)
;
; The disk access menu is worked with the highlight bar, as the market, the
; equipment screen and the contracts board are. The up and down arrows move the
; bar, and the right arrow or RETURN chooses the option under it. The number
; keys still choose an option directly.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The disk menu's bar
; ------------------------------
;
; The original menu prints its options, waits for a key with a JSR t, and then
; compares the key with each option's number in turn. The call to t is a call to
; disk_menu_x16 here, which runs the bar until an option is chosen and returns
; that option's number as the key, so everything after the call is the
; original's: loading, saving and the rest don't know that there is a bar.
;
; The bar itself is the market's (mkt_pal_set, mkt_bar_on and mkt_bar_off in
; x16-market.asm), which is in this bank too. It is painted into the bitmap
; behind the text, so the menu's text and its yellow numbers are not touched,
; and it stays on the option that was chosen while the name is typed below.
;
; The original left the menu on any key that was not an option. An arrow key is
; one of those, and so is a near miss, so here only Exit and ESCAPE leave it,
; and we ignore the other keys.
;
; Each time the menu is drawn, the bar starts on the first option. The catalogue
; and the About screen both draw it again when they end, so the bar is on Load
; New Commander when we come back from looking for a commander's name.
;
; ******************************************************************************

.export disk_menu_x16   ; SVE_cold's wait for a key calls this
.import t               ; The game's wait for a key: none held, then a press
.import mkt_pal_set     ; x16-market: set the bar's two blues in the palette
.import mkt_bar_on      ; x16-market: paint the bar on a row
.import mkt_bar_off     ; x16-market: paint the panel back over a row

DM_OPTIONS   = 6        ; The number of options in the menu: Load, Save,
                        ; Catalogue, Default, About and Exit

DM_ROW0      = 4 - 3    ; The text row of the first option, 4, as the bar's
                        ; routines count the rows, from text row 3. The options
                        ; are two rows apart

DM_KEY_RET   = 13       ; The keys as t returns them, from TRTB%: RETURN, ESCAPE
DM_KEY_ESC   = 27       ; and the arrows
DM_KEY_RIGHT = $8D
DM_KEY_DOWN  = $8E
DM_KEY_UP    = $8F

; ******************************************************************************
;
;       Name: disk_menu_x16
;       Type: Subroutine
;   Category: Save and load
;    Summary: Run the highlight bar on the disk access menu until an option is
;             chosen
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The number of the chosen option as a character, '1' to
;                       '6', which is the key that the original's menu expects
;
; ******************************************************************************

.segment "DOCKBANK"     ; The docked bank, with the menu and the bar

disk_menu_x16:

 JSR mkt_pal_set        ; Set the bar's two blues, as drawing the menu's screen
                        ; has just set the whole palette

 STZ dm_cur             ; Put the bar on the first option
 JSR dm_row
 JSR mkt_bar_on

dm_key:

 JSR t                  ; Wait for a key to be pressed, and set A to its code

 CMP #DM_KEY_UP         ; If it is the up arrow, jump to dm_up
 BEQ dm_up

 CMP #DM_KEY_DOWN       ; If it is the down arrow, jump to dm_down
 BEQ dm_down

 CMP #DM_KEY_RIGHT      ; If it is the right arrow or RETURN, jump to dm_pick to
 BEQ dm_pick            ; choose the option under the bar
 CMP #DM_KEY_RET
 BEQ dm_pick

 CMP #DM_KEY_ESC        ; If it is ESCAPE, set A to the number of the last
 BNE dm_number          ; option, Exit
 LDA #'0' + DM_OPTIONS

dm_number:

 SEC                    ; Set A to the option that the key is the number of,
 SBC #'1'               ; counting from 0

 CMP #DM_OPTIONS        ; If there is no such option, the key is not one of the
 BCS dm_key             ; menu's, so jump back to dm_key to wait for another

 JSR dm_move            ; Move the bar to the option, and fall through into
                        ; dm_pick to choose it

dm_pick:

 LDA dm_cur             ; Return the number of the option under the bar, as the
 CLC                    ; key that was pressed
 ADC #'1'

 RTS                    ; Return from the subroutine

dm_up:

 LDA dm_cur             ; Set A to the option above the bar, jumping to dm_step
 DEC A                  ; to move there if there is one
 BPL dm_step

 LDA #DM_OPTIONS - 1    ; The bar is at the top, so wrap round to the last
 BRA dm_step            ; option

dm_down:

 LDA dm_cur             ; Set A to the option below the bar, jumping to dm_step
 INC A                  ; to move there if there is one
 CMP #DM_OPTIONS
 BCC dm_step

 LDA #0                 ; The bar is at the bottom, so wrap round to the first
                        ; option

dm_step:

 JSR dm_move            ; Move the bar to option A

 BRA dm_key             ; Jump back to dm_key to wait for the next key

; ******************************************************************************
;
;       Name: dm_move
;       Type: Subroutine
;   Category: Save and load
;    Summary: Move the highlight bar to another option on the disk access menu
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The option to move to, counting from 0
;
; ******************************************************************************

dm_move:

 PHA                    ; Store the new option on the stack

 JSR dm_row             ; Paint the panel back over the option that the bar is
 JSR mkt_bar_off        ; on

 PLA                    ; Make the new option the one under the bar
 STA dm_cur

 JSR dm_row             ; Paint the bar there, returning from the subroutine
 JMP mkt_bar_on         ; using a tail call

; ******************************************************************************
;
;       Name: dm_row
;       Type: Subroutine
;   Category: Save and load
;    Summary: Work out the row of the option under the bar
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The option's row, as mkt_bar_on and mkt_bar_off take it
;
; ******************************************************************************

dm_row:

 LDA dm_cur             ; Set A = dm_cur * 2 + DM_ROW0, as the options are two
 ASL A                  ; rows apart (the ASL clears the C flag, as dm_cur is
 ADC #DM_ROW0           ; less than 128)

 RTS                    ; Return from the subroutine

; ******************************************************************************
;
;       Name: dm_cur
;       Type: Variable
;   Category: Save and load
;    Summary: The option under the bar on the disk access menu, counting from 0
;
; ******************************************************************************

dm_cur:

 .res 1
