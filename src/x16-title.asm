; ******************************************************************************
;
; COMMANDER X16 ELITE: THE TITLE CREDITS
;
; x16-title.asm
;
; ------------------------------------------------------------------------------
;
; The copyright row of the title screens turns through three lines, about four
; seconds each: the Master's "(C) Acornsoft 1986", "Original by Ian Bell and
; David Braben", and the port's own credit. It does so on both title screens,
; the Cobra's and the Cougar's.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The title credits
; ----------------------------
; TITLE prints extended token 12, the copyright, on row 22 before its loop, and
; calls ll9_title_seam in x16-draw once each time round the loop, to draw the
; frame. The seam calls title_rot_x16, which is a 6-byte stub that runs
; title_rot_body in the screens bank, so the credits cost 9 bytes of main memory
; with the seam's own JSR.
;
; The clock is the game's own. TITLE sets MCNT to 5 when it starts, and its loop
; decrements it each time round, after the seam, so the seam sees 5 on the first
; frame, and the count comes round again every 256 frames, which is 12.8 seconds
; at 20 frames a second. title_rot_body prints line 0 when MCNT is 5, line 1
; when it is 176 and line 2 when it is 91, which is 85, 85 and 86 frames apart.
; So each title screen opens on the copyright, as TITLE printed it, and there is
; nothing to reset.
;
; The briefings' rotating ships use the same seam, and MCNT counts down through
; 5 there too, so title_rot_body only does anything when QQ11 is 0, which TITLE
; is the only one of the seam's callers to set. The briefings keep view 13.
;
; A line is centred as an in-flight message is (see mess_ctr_x16 in x16-text).
; The row's 40 cells are cleared by printing spaces from XC = -4, which the text
; fold of 4 puts in cell 0, and the line starts at (32 - its length) / 2, halved
; as a signed number, so a line longer than the BBC's 32 columns spreads out to
; the left. The lines print through CHPR in the current text colour, as the
; prompt and the copyright do, and none of them may contain a colon, as the
; colon sweep would recolour the start of the row.
;
; ******************************************************************************

.include "x16-defs.inc"
.include "x16-mem.inc"

.export title_rot_x16   ; ll9_title_seam calls this each time round TITLE's loop
.import bank_call       ; x16-bank: the shared bracket
.import CHPR            ; Print the character in A at the text cursor
.importzp XC, YC        ; The text cursor
.importzp MCNT          ; The main loop counter, which TITLE's loop counts down
.importzp QQ11          ; The view type, which is 0 on the title screens

TITLE_ROW     = 22      ; The copyright's row (the prompt is on row 20)
TITLE_LEFT    = $FC     ; XC = -4, which the title's text fold puts in cell 0
TITLE_CELLS   = 40      ; The width of the row
TITLE_T0      = 5       ; MCNT on TITLE's first frame, when line 0 prints
TITLE_T1      = 5 - 85  ; MCNT 85 frames on, when line 1 prints (176 in a byte)
TITLE_T2      = 5 - 170 ; MCNT 170 frames on, when line 2 prints (91 in a byte),
                        ; 86 frames before MCNT comes round to 5 again

.segment "CODE"

; ******************************************************************************
;
;       Name: title_rot_x16
;       Type: Subroutine
;   Category: Title
;    Summary: Run the title credits in the screens bank
;
; ******************************************************************************

title_rot_x16:

 JSR bank_call          ; Call title_rot_body with the screens bank mapped,
 .word title_rot_body   ; through the shared bracket, which returns to the seam
 .byte BANK_SCREENS

.segment "SCRBANK"

; ******************************************************************************
;
;       Name: title_rot_body
;       Type: Subroutine
;   Category: Title
;    Summary: On the three frames of MCNT's round that change the credit, clear
;             row 22 and print the next line, centred
;
; ******************************************************************************

title_rot_body:

 LDA QQ11               ; If QQ11 is non-zero, this isn't a title screen but a
 BNE title_rot_dn       ; briefing's rotating ship, so jump to title_rot_dn to
                        ; return from the subroutine

 LDX #0                 ; Set X = 0, the number of the first line

 LDA MCNT               ; Set A to the main loop counter

 CMP #<TITLE_T0         ; If MCNT is 5, jump to title_rot_go to print line 0,
 BEQ title_rot_go       ; the copyright

 INX                    ; If MCNT is 176, jump to title_rot_go to print line 1,
 CMP #<TITLE_T1         ; the original's authors
 BEQ title_rot_go

 INX                    ; If MCNT is 91, jump to title_rot_go to print line 2,
 CMP #<TITLE_T2         ; the port's credit
 BEQ title_rot_go

 RTS                    ; Otherwise there is nothing to do this frame, so return
                        ; from the subroutine

title_rot_go:

 LDA #TITLE_ROW         ; Move the text cursor to the row's first cell, to the
 STA YC                 ; left of the fold, at XC = -4 on row 22
 LDA #TITLE_LEFT
 STA XC

 LDY #TITLE_CELLS       ; Set a counter in Y for the 40 cells of the row

title_rot_bl:

 LDA #' '               ; Print a space, which moves the cursor on. CHPR
 JSR CHPR               ; preserves X and Y

 DEY                    ; Loop back until we have spaced out the whole row
 BNE title_rot_bl

 LDA title_rot_off,X    ; Set X to the offset of line X in title_rot_txt
 TAX

 LDY #32                ; Set Y = 32, and store the line's offset on the stack,
 PHX                    ; so we can count down the line's length from 32

title_rot_len:

 LDA title_rot_txt,X    ; Count along the line until we reach its terminating 0,
 BEQ title_rot_ctr      ; decrementing Y for each character, so Y ends up as 32
 INX                    ; minus the line's length
 DEY
 BRA title_rot_len

title_rot_ctr:

 PLX                    ; Restore the line's offset into X

 TYA                    ; Set XC = Y / 2, halving Y as a signed number (the CMP
 CMP #$80               ; copies its sign into the C flag for the ROR), so a
 ROR A                  ; line longer than 32 characters starts to the left of
 STA XC                 ; the BBC's column 0

title_rot_pr:

 LDA title_rot_txt,X    ; Print the line through CHPR, one character at a time,
 BEQ title_rot_dn       ; until we reach its terminating 0
 JSR CHPR
 INX
 BRA title_rot_pr

title_rot_dn:

 RTS                    ; Return from the subroutine

; ******************************************************************************
;
;       Name: title_rot_off
;       Type: Variable
;   Category: Title
;    Summary: The offset of each credit line in title_rot_txt
;
; ******************************************************************************

title_rot_off:

 .byte title_rot_l0 - title_rot_txt
 .byte title_rot_l1 - title_rot_txt
 .byte title_rot_l2 - title_rot_txt

; ******************************************************************************
;
;       Name: title_rot_txt
;       Type: Variable
;   Category: Title
;    Summary: The three credit lines
;
; ------------------------------------------------------------------------------
;
; Each line ends with a 0, and is at most 38 characters long. None of them may
; contain a colon (see the deep dive at the top of this module).
;
; ******************************************************************************

title_rot_txt:

title_rot_l0:

 .byte "(C) Acornsoft 1986", 0

title_rot_l1:

 .byte "Original by Ian Bell and David Braben", 0

title_rot_l2:

 .byte "Enhanced port by Heisenberg (2026)", 0
