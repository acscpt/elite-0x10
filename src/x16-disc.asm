; ******************************************************************************
;
; COMMANDER X16 ELITE: THE OFF-AXIS RADIUS OF THE PLANET AND SUN
;
; x16-disc.asm
;
; ------------------------------------------------------------------------------
;
; The game works out the radius of the planet or the sun from the body's depth
; alone, so a body away from the centre of the view is drawn too big, as it is
; further away than it is deep. This module scales the radius by the cosine of
; the body's angle off the view axis, which it works out from the position of
; the body's centre on the screen, and it scales the planet's meridians and
; crater to match.
;
; Two of the game's labels jump here. PL82, the fork in PLANET where the radius
; is final, jumps to plcos_x16, which ends by jumping to PL82_body, the rest of
; the fork. PLS1, which works out an axis of one of the planet's ellipses, jumps
; to pls1_cos_x16, which calls PLS1_body, the rest of PLS1.
;
; The module is resident, like the rest of the planet code, as it runs on every
; frame that has the planet or the sun in it.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The off-axis radius
; ------------------------------
; PLANET projects the centre of the body onto the screen with PROJ, which
; returns the centre's screen coordinates in K3(1 0) and K4(1 0), and it then
; works out the radius as 24576 / z with DVID3B2, where z is the body's depth. A
; body with the same z but with its centre off to one side is further away than
; z, by a factor of 1 / cos, where cos is the cosine of the angle between the
; body's direction and the view axis, so its disc comes out too big by that
; factor. With a focal length of 256 pixels, a body at the side of the 320-pixel
; view, 160 pixels from the centre, is drawn 18% too big, and one in a corner is
; 23% too big. The BBC's 256-pixel view has the same flaw, but only up to 12% at
; its sides.
;
; The cosine is:
;
;   cos = 256 / SQRT(256^2 + dx^2 + dy^2)
;
; where dx and dy are the offsets of the centre from the centre of the view, in
; pixels. plcos_x16 squares the two offsets exactly with SQUA2 and adds the
; squares into a 17-bit sum, and the sum divided by 512 is the index into
; plcos_tab, a table of 255 values of cos * 256, each worked out at the midpoint
; of the sums that share its entry. The cosine then scales the radius through
; MULTU, which multiplies exactly, and the product is rounded.
;
; Neighbouring entries in the table never differ by more than 1, which is 1/256
; or 0.4%, so a looked-up cosine is within 0.2% of the true one, which is less
; than half a pixel on the largest disc. The entries also only ever fall, so the
; outline doesn't shimmer from one frame to the next, as it would if the radius
; went through the game's multiplication by logarithms.
;
; A sum under 512, which means an offset within 22 pixels of the centre, leaves
; the radius alone, and so does the game's capped radius. PLANET caps a radius
; of 256 or more by setting K to 248 and leaving K+1 non-zero, and such a disc
; is bigger than the view, with the body close and mostly off-screen.
;
; The squares and the table cover offsets up to 255, and plcos_x16 squares the
; low byte of each offset. PROJ accepts a centre up to 1023 pixels from the
; centre of the view, though, and for an offset of 256 or more, the low byte is
; not the offset, so the cosine is wrong. At an offset of exactly 256, for
; example, the low byte is 0 and the radius is left alone, while one pixel
; nearer the centre the radius is scaled by 0.71.
;
; The outline is not the whole planet. PL9 draws the meridians and the crater as
; ellipses whose axes come from PLS1, which divides a component of one of the
; planet's orientation vectors by the same depth z with DVID3B2. The orientation
; vectors are scaled so that 1.0 is 24576, the same constant as the radius, so
; each axis is the radius times the component, and PLS1 never reads K. If only
; the outline were scaled, the outline would shrink inside its own equator.
;
; So plcos_x16 keeps the cosine in plcos_c (or 0 if it left the radius alone),
; and pls1_cos_x16 runs the game's PLS1 as it is and then scales the result by
; plcos_c through MULTU, rounded as the radius is, keeping the caller's X (the
; next component) and Y (the sign). PLS4 works out where an arc starts from the
; arctan of two of these axes, and as both axes are scaled by the same cosine,
; their ratio is unchanged. The sun has no ellipses, so it needs nothing more.
;
; Measured on the machine, plcos_x16 takes 131 cycles for a body at the centre
; (the early exit), 368 for a body at the side of the view and 464 for one in a
; corner. When the radius is scaled, each call to PLS1 takes about 85 cycles
; more than the game's 675, and a planet with a meridian makes six of them.
; There are at most two bodies a frame, the planet and the sun.
;
; ******************************************************************************

.include "x16-defs.inc"

.export plcos_x16       ; PL82 in the seed jumps here
.export pls1_cos_x16    ; PLS1 in the seed jumps here
.import PL82_body       ; The game's planet or sun fork, after the jump to
                        ; plcos_x16
.import PLS1_body       ; The game's PLS1, after the jump to pls1_cos_x16
.import SQUA2           ; The game's (A P) = A * A
.import MULTU           ; The game's (A P) = P * Q
.importzp K             ; The radius (K+1 is non-zero when the game has capped
                        ; it)
.importzp K3, K4        ; The centre's screen coordinates, 16 bits each
.importzp P, Q          ; The multiplications' arguments and results

DISC_XC = 160           ; The x-coordinate of the centre of the view, the seed's
                        ; XCENTRE
DISC_YC = VIEW_YC       ; The y-coordinate of the centre of the view, the seed's
                        ; YCENTRE (92)

; ******************************************************************************
;
;       Name: plcos_x16
;       Type: Subroutine
;   Category: Drawing planets
;    Summary: Scale the radius of the planet or sun by the cosine of its angle
;             off the view axis, and jump to the game's planet or sun fork
;
; ------------------------------------------------------------------------------
;
; The game's PL82 jumps here with the radius in K. We look up the cosine from
; the offsets of the centre (see the deep dive at the top of this module), keep
; it in plcos_c for pls1_cos_x16, and scale the radius by it, unless the centre
; is within 22 pixels of the centre of the view or the game has capped the
; radius. Then we jump to PL82_body to draw the body.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   K(1 0)              The radius from DVID3B2, with K+1 non-zero when the game
;                       has capped K at 248
;
;   K3(1 0)             The x-coordinate of the centre on the screen, from PROJ
;
;   K4(1 0)             The y-coordinate of the centre on the screen, from PROJ
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   K                   The radius, scaled by the cosine and rounded
;
;   plcos_c             The cosine * 256, or 0 if the radius was left alone
;
; ******************************************************************************

.segment "CODE"

plcos_x16:

 STZ plcos_c            ; Set plcos_c = 0, to tell pls1_cos_x16 that the radius
                        ; is left alone, until we know otherwise

 LDA K+1                ; If K+1 is non-zero then the game has capped the radius
 BNE plcos_dn           ; at 248, as the disc is bigger than the view, so jump
                        ; to plcos_dn to leave it alone

 LDA K3                 ; Set (A X) = K3(1 0) - DISC_XC, the offset dx of the
 SEC                    ; centre from the centre of the view, as a signed 16-bit
 SBC #<DISC_XC          ; number
 TAX
 LDA K3+1
 SBC #>DISC_XC
 BPL plcos_dxp          ; If dx is positive, jump to plcos_dxp with its low byte
                        ; in X, which is |dx| when dx is under 256

 TXA                    ; Otherwise dx is negative, so negate the low byte in X,
 EOR #$FF               ; which gives |dx| when dx is above -256
 INC A
 TAX

plcos_dxp:

 TXA                    ; Set (A P) = |dx|^2
 JSR SQUA2

 STA plcos_hi           ; Store |dx|^2 in (plcos_hi plcos_lo) while we square dy
 LDA P
 STA plcos_lo

 LDA K4                 ; Set (A X) = K4(1 0) - DISC_YC, the offset dy of the
 SEC                    ; centre from the centre of the view, as a signed 16-bit
 SBC #<DISC_YC          ; number
 TAX
 LDA K4+1
 SBC #>DISC_YC
 BPL plcos_dyp          ; If dy is positive, jump to plcos_dyp with its low byte
                        ; in X, which is |dy| when dy is under 256

 TXA                    ; Otherwise dy is negative, so negate the low byte in X,
 EOR #$FF               ; which gives |dy| when dy is above -256
 INC A
 TAX

plcos_dyp:

 TXA                    ; Set (A P) = |dy|^2
 JSR SQUA2

 TAX                    ; Set A to the 17-bit sum dx^2 + dy^2, divided by 512.
 LDA P                  ; We add the low bytes only for their carry, and then
 CLC                    ; add the high bytes, and the ROR halves the result,
 ADC plcos_lo           ; shifting the carry from the high bytes into bit 7, so
 TXA                    ; A ends up with bits 9 to 16 of the sum, from 0 to 254
 ADC plcos_hi
 ROR A

 BEQ plcos_dn           ; If A = 0, the sum is under 512, so the centre is
                        ; within 22 pixels of the centre of the view, and we
                        ; jump to plcos_dn to leave the radius alone

 TAX                    ; Set Q to the A-th entry of plcos_tab, which is cos *
 LDA plcos_tab,X        ; 256 for the centre's offset, and keep it in plcos_c
 STA Q                  ; for the ellipse axes
 STA plcos_c

 LDA K                  ; Set (A P) = K * Q, which is the radius * cos * 256
 STA P
 JSR MULTU

 TAX                    ; Set K to the high byte in A, which is the radius *
 LDA P                  ; cos, rounding it up if the low byte in P is 128 or
 CMP #$80               ; more (the CMP sets the C flag if it is, and the ADC
 TXA                    ; adds it)
 ADC #0
 STA K

plcos_dn:

 JMP PL82_body          ; Jump to the rest of the game's planet or sun fork to
                        ; draw the body with radius K, returning from the
                        ; subroutine using a tail call

; ******************************************************************************
;
;       Name: pls1_cos_x16
;       Type: Subroutine
;   Category: Drawing planets
;    Summary: Work out an ellipse axis with the game's PLS1, and scale it by the
;             cosine of the planet's angle off the view axis
;
; ------------------------------------------------------------------------------
;
; The game's PLS1 jumps here, so every call to PLS1 comes here instead. We call
; PLS1_body, the game's PLS1, to work out the axis as a component of one of the
; planet's orientation vectors divided by the planet's depth, and then scale it
; by plcos_c, the cosine that plcos_x16 scaled the radius by, so the meridians
; and the crater stay inside the outline.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The offset of the vector component in INWK, as for PLS1
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The axis, |component / z| scaled by plcos_c and rounded,
;                       or PLS1's own result if plcos_c is 0
;
;   Y                   The sign of the axis in bit 7, as PLS1 returns it
;
;   X                   X + 2, the offset of the next component, as PLS1 returns
;                       it
;
; ******************************************************************************

pls1_cos_x16:

 JSR PLS1_body          ; Call the game's PLS1 to set A = |component / z| (254
                        ; at most), with the sign in Y, and X pointing to the
                        ; next component

 PHX                    ; Store X and Y on the stack, so we can return them to
 PHY                    ; the caller as PLS1 does (MULTU sets X to 0)

 LDX plcos_c            ; Set X to the cosine * 256 that plcos_x16 used, and if
 BEQ pls1_cos_dn        ; it is 0, the radius was left alone, so jump to
                        ; pls1_cos_dn to leave the axis alone too

 STX Q                  ; Set (A P) = A * Q, which is the axis * cos * 256
 STA P
 JSR MULTU

 TAX                    ; Set A to the high byte, which is the axis * cos,
 LDA P                  ; rounding it up if the low byte in P is 128 or more, as
 CMP #$80               ; for the radius
 TXA
 ADC #0

pls1_cos_dn:

 PLY                    ; Restore Y and X from the stack
 PLX

 RTS                    ; Return from the subroutine

; ******************************************************************************
;
;       Name: plcos_tab
;       Type: Variable
;   Category: Drawing planets
;    Summary: The cosine * 256 of the angle off the view axis, by the sum of the
;             squared offsets divided by 512
;
; ------------------------------------------------------------------------------
;
; Entry i holds:
;
;   ROUND(65536 / SQRT(65536 + 512 * i + 256))
;
; which is the cosine * 256 for a sum of 512 * i + 256, the midpoint of the sums
; that share entry i. Entry 0 rounds to 256, so it is stored as 255, but
; plcos_x16 never reads it, as a sum under 512 leaves the radius alone.
;
; ******************************************************************************

plcos_tab:

        .byte   255, 255, 254, 253, 252, 251, 250, 249
        .byte   248, 247, 246, 245, 244, 243, 243, 242
        .byte   241, 240, 239, 238, 238, 237, 236, 235
        .byte   235, 234, 233, 232, 232, 231, 230, 229
        .byte   229, 228, 227, 227, 226, 225, 224, 224
        .byte   223, 222, 222, 221, 221, 220, 219, 219
        .byte   218, 217, 217, 216, 216, 215, 214, 214
        .byte   213, 213, 212, 212, 211, 210, 210, 209
        .byte   209, 208, 208, 207, 207, 206, 206, 205
        .byte   205, 204, 204, 203, 203, 202, 202, 201
        .byte   201, 200, 200, 199, 199, 198, 198, 197
        .byte   197, 196, 196, 195, 195, 195, 194, 194
        .byte   193, 193, 192, 192, 192, 191, 191, 190
        .byte   190, 190, 189, 189, 188, 188, 188, 187
        .byte   187, 186, 186, 186, 185, 185, 184, 184
        .byte   184, 183, 183, 183, 182, 182, 182, 181
        .byte   181, 180, 180, 180, 179, 179, 179, 178
        .byte   178, 178, 177, 177, 177, 176, 176, 176
        .byte   175, 175, 175, 174, 174, 174, 174, 173
        .byte   173, 173, 172, 172, 172, 171, 171, 171
        .byte   171, 170, 170, 170, 169, 169, 169, 168
        .byte   168, 168, 168, 167, 167, 167, 167, 166
        .byte   166, 166, 165, 165, 165, 165, 164, 164
        .byte   164, 164, 163, 163, 163, 163, 162, 162
        .byte   162, 162, 161, 161, 161, 161, 160, 160
        .byte   160, 160, 159, 159, 159, 159, 158, 158
        .byte   158, 158, 157, 157, 157, 157, 157, 156
        .byte   156, 156, 156, 155, 155, 155, 155, 154
        .byte   154, 154, 154, 154, 153, 153, 153, 153
        .byte   153, 152, 152, 152, 152, 151, 151, 151
        .byte   151, 151, 150, 150, 150, 150, 150, 149
        .byte   149, 149, 149, 149, 148, 148, 148

; ******************************************************************************
;
;       Name: plcos_lo
;       Type: Variable
;   Category: Drawing planets
;    Summary: The low byte of dx^2, kept while plcos_x16 squares dy
;
; ******************************************************************************

.segment "BSS"

plcos_lo:

 .res 1

; ******************************************************************************
;
;       Name: plcos_hi
;       Type: Variable
;   Category: Drawing planets
;    Summary: The high byte of dx^2, kept while plcos_x16 squares dy
;
; ******************************************************************************

plcos_hi:

 .res 1

; ******************************************************************************
;
;       Name: plcos_c
;       Type: Variable
;   Category: Drawing planets
;    Summary: The cosine * 256 that plcos_x16 scaled the radius by, or 0 if it
;             left the radius alone
;
; ------------------------------------------------------------------------------
;
; plcos_x16 sets it every time it runs, for the planet or the sun, and
; pls1_cos_x16 scales the planet's ellipse axes by it.
;
; ******************************************************************************

plcos_c:

 .res 1
