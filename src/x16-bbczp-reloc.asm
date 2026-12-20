; ******************************************************************************
;
; COMMANDER X16 ELITE: ZERO PAGE RELOCATIONS
;
; x16-bbczp-reloc.asm
;
; ------------------------------------------------------------------------------
;
; The BBC Master version's zero page workspace runs from $00 to $E4, and the
; seed keeps it at the same addresses, in its ZEROPAGE segment. The X16 KERNAL
; uses $80 to $8F for its own work (the keyboard scan, LOAD and SAVE, and the
; fonts), so the sixteen BBC variables there would be corrupted whenever a
; KERNAL routine ran.
;
; They move here instead, into the ZEROPAGE_TAIL segment, which the linker
; places at $E5, straight after the BBC's last variable, NOSTM at $E4. The seed
; reserves an unlabelled byte in each of their old places, so the BBC's other
; variables keep their addresses, and imports these sixteen. Both are marked
; [zp-reloc] in the seed.
;
; The tail holds:
;
;   * $E5 to $EB: seven spare bytes
;
;   * $EC to $FB: the sixteen BBC variables, in their BBC order ($80 to $8F)
;
;   * $FC and $FD: X1_HI and X2_HI, the ninth bit of a line's X coordinates on
;     the 320-wide view
;
;   * $FE: KY_Y, the key flag of the cloaking device
;
; That leaves $FF free.
;
; ******************************************************************************

.exportzp XX17
.exportzp W
.exportzp QQ11
.exportzp ZZ
.exportzp XX13
.exportzp MCNT
.exportzp TYPE
.exportzp ALPHA
.exportzp QQ12
.exportzp TGT
.exportzp FLAG
.exportzp CNT
.exportzp CNT2
.exportzp STEPSZ
.exportzp XX4
.exportzp XX20
.exportzp X1_HI, X2_HI
.exportzp KY_Y

; ******************************************************************************
;
;       Name: Zero page tail
;       Type: Workspace
;   Category: Workspaces
;    Summary: The BBC variables that move out of the KERNAL's part of zero
;             page, and the port's own zero page variables
;
; ******************************************************************************

.segment "ZEROPAGE_TAIL": zeropage

        .res 7                     ; $E5 to $EB, seven spare bytes, which keep
                                   ; the variables after them at their addresses

XX17:   .res 1                     ; $EC (the BBC's $80): temporary storage,
                                   ; used in BPRNT for the number of characters
                                   ; to print, and as the edge counter in the
                                   ; ship-drawing routine

W:      .res 1                     ; $ED ($81): temporary storage, used in a
                                   ; number of places

QQ11:   .res 1                     ; $EE ($82): the type of the current view

ZZ:     .res 1                     ; $EF ($83): temporary storage, typically for
                                   ; distances

XX13:   .res 1                     ; $F0 ($84): temporary storage, typically in
                                   ; the line-drawing routines

MCNT:   .res 1                     ; $F1 ($85): the main loop counter, which
                                   ; decides how often some of the main loop's
                                   ; work is done

TYPE:   .res 1                     ; $F2 ($86): the type of the ship that the
                                   ; main flight loop is working on

ALPHA:  .res 1                     ; $F3 ($87): the roll angle, a sign-magnitude
                                   ; value from -31 to +31

QQ12:   .res 1                     ; $F4 ($88): 0 when we are in space, $FF when
                                   ; we are docked

TGT:    .res 1                     ; $F5 ($89): temporary storage, typically the
                                   ; target of a count when drawing explosion
                                   ; clouds and partial circles

FLAG:   .res 1                     ; $F6 ($8A): whether this is the first call
                                   ; to the ball line routine in BLINE, which
                                   ; then waits for the second before storing a
                                   ; segment in the ball line heap

CNT:    .res 1                     ; $F7 ($8B): temporary storage, typically the
                                   ; number of times round a loop

CNT2:   .res 1                     ; $F8 ($8C): temporary storage, the segment
                                   ; where a partial circle's arc starts when
                                   ; drawing planets

STEPSZ: .res 1                     ; $F9 ($8D): the step size for drawing
                                   ; circles, which the BBC calls STP. STP is
                                   ; the mnemonic of an instruction to some
                                   ; releases of ca65, so it is renamed

XX4:    .res 1                     ; $FA ($8E): temporary storage, used in a
                                   ; number of places

XX20:   .res 1                     ; $FB ($8F): temporary storage, used in a
                                   ; number of places

X1_HI:  .res 1                     ; $FC: bit 8 of a line's first X coordinate,
                                   ; with bit 7 set if the point is off the
                                   ; screen. The drawing routines read and clear
                                   ; it, and X2_HI, on every call

X2_HI:  .res 1                     ; $FD: bit 8 of the line's second X
                                   ; coordinate, in the same form

KY_Y:   .res 1                     ; $FE: the key flag for Y, the cloaking
                                   ; device (x16-missions). It is in zero page
                                   ; because fillkl_x16 writes each flight key's
                                   ; flag through a one-byte address
