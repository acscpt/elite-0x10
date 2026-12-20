; ******************************************************************************
;
; COMMANDER X16 ELITE: OPERATING SYSTEM CALLS
;
; x16-osstubs.asm
;
; ------------------------------------------------------------------------------
;
; The BBC Master version calls the MOS through its entry points, and two of them
; are still named in the seed: OSBYTE, for the MOS's settings, and OSCLI, for
; star commands. The seed points them at the two routines here.
;
; Nothing in the seed calls OSBYTE, so osbyte_stub is never called. OSCLI is
; called three times, for the disc: CATS asks for the catalogue (*CAT), wfile
; saves a commander (*SAVE) and rfile loads one (*LOAD), and oscli_stub hands
; each command to the disk bank.
;
; ******************************************************************************

.import dio_push, tok_pop          ; x16-bank: the disk bank's bracket

.export osbyte_stub
.export oscli_stub

.segment "CODE"

; ******************************************************************************
;
;       Name: osbyte_stub
;       Type: Subroutine
;   Category: Utility routines
;    Summary: The seed's OSBYTE, which does nothing
;
; ******************************************************************************

osbyte_stub:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: oscli_stub
;       Type: Subroutine
;   Category: Save and load
;    Summary: Run a star command in the disk bank (OSCLI)
;
; ------------------------------------------------------------------------------
;
; The command goes to dio_oscli, the first routine in the disk bank, at $A000,
; which looks at the command's first letter: L to load, S to save and C for the
; catalogue. It ignores anything else.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   (Y X)               The address of the command string, as OSCLI takes it
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A, X                Corrupted, as tok_pop maps the caller's bank back
;
; ******************************************************************************

oscli_stub:

        stx     $1E                ; Store the address of the command string in
        sty     $1F                ; r14, the KERNAL's register at $1E, where
                                   ; dio_oscli reads it

        jsr     dio_push           ; Push the caller's bank and map the disk
                                   ; bank

        jsr     $A000              ; Call dio_oscli, at the start of the disk
                                   ; bank, to run the command

        jmp     tok_pop            ; Map the caller's bank back and return from
                                   ; the subroutine using a tail call
