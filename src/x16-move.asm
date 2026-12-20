; ******************************************************************************
;
; COMMANDER X16 ELITE: TURNING THE UNIVERSE
;
; x16-move.asm
;
; ------------------------------------------------------------------------------
;
; When our ship rolls and pitches, the game turns everything else around us. It
; does this to the planet and the sun in MV40, and to the ships and the station
; in part 5 of MVEIT, with the same four sums in each:
;
;   1. y = y - alpha * x
;   2. z = z + beta * y
;   3. y = y - beta * z
;   4. x = x + alpha * y
;
; where alpha is our roll and beta is our pitch.
;
; In the original, these sums make everything recede. If we hold a roll and a
; pitch together, the planet, the sun, the ships and the station all move slowly
; away from us, even when our ship is standing still. After a minute of it, a
; planet is well over twice as far away as it was.
;
; We mirror each of the two routines and do the same four sums in the opposite
; order, 4 to 1, with the same multiplications and additions. The game uses the
; mirror on every other pass of the main loop, which keeps everything at its
; true distance from us, equally applying the small error incrementally then
; negatively avoiding accumulating drift.
;
; ------------------------------------------------------------------------------
;
; Deep dive: Why the order of the sums alternates
; -----------------------------------------------
; The roll and the pitch both work through the y-coordinate. By sum 2, y already
; has the roll in it, so z is worked out as if we rolled first and pitched
; second. By sum 4, y already has the pitch in it, so x is worked out as if we
; pitched first and rolled second. In a real turn only one of those can be true,
; so the part of the turn that belongs to the roll and the pitch together is
; counted twice.
;
; The extra part does not turn anything. It is a stretch along the line that we
; are turning about, and it is always outwards, whichever way we roll and pitch.
; On each pass it makes a distance along that line longer by:
;
;   (alpha * beta)^2 / (alpha^2 + beta^2)
;
; which is 0.09% at our fastest roll and pitch. It adds up, so with both keys
; held the distance doubles every 38 seconds, and a planet that fills the view
; shrinks to a dot while our ship stands still.
;
; In the opposite order, x is worked out before the pitch has changed y, and z
; before the roll has changed it, so the shared part is not counted at all. One
; pass that counts it twice and one that leaves it out come to the right amount
; between them, and the stretch cancels.
;
; The same goes for a roll on its own. The sums carry a point around an ellipse
; and not quite a circle, and the ellipse leans one way for a roll to the left
; and the other way for a roll to the right. Rolling one way and then the other
; can move the point on to a larger ellipse each time. In the opposite order the
; ellipse leans the opposite way, so over two passes the path is round.
;
; The planet, the sun, the ships and the station all have to use the same order
; on the same pass, or the station would move away from its planet. The order
; comes from bit 0 of MCNT, the main loop counter, which is the same for all of
; them.
;
; ******************************************************************************

.include "x16-defs.inc"

.export mv40_rev_x16               ; The other_order_x16 macro calls this from
                                   ; MV40, for the planet and the sun

.export mveit5_rev_x16             ; And this from part 5 of MVEIT, for the
                                   ; ships and the station

.import MULT3                      ; The game's K(3 2 1 0) = (A P+1 P) * Q
.import MVT3                       ; The game's K(3 2 1) = coordinate + K(3 2 1)
.import MLTU2                      ; The game's (A P+1 P) = (A ~P) * Q, which is
                                   ; (A ~P) * X when entered at MLTU2-2
.import MVT6                       ; The game's (A P+2 P+1) = coordinate
                                   ; + (A P+2 P+1)

.importzp INWK                     ; The object that we are moving, which starts
                                   ; with its position:
                                   ;
                                   ;   INWK+0 = (x_sign x_hi x_lo)
                                   ;   INWK+3 = (y_sign y_hi y_lo)
                                   ;   INWK+6 = (z_sign z_hi z_lo)
.importzp ALPHA, BETA              ; Our roll and pitch, with their signs, for
                                   ; the planet and the sun
.importzp ALP1, ALP2               ; The size of our roll, and its sign, with
                                   ; the opposite sign in ALP2+1
.importzp BET1, BET2               ; The size of our pitch, and its sign, with
                                   ; the opposite sign in BET2+1
.importzp P, Q, K                  ; The arguments and results of the game's
                                   ; multiplications and additions

.segment "CODE"

; ******************************************************************************
;
;       Name: mv40_rev_x16
;       Type: Subroutine
;   Category: Moving
;    Summary: Rotate the planet or sun's location in space by the amount of
;             pitch and roll of our ship, with MV40's sums in the opposite order
;
; ------------------------------------------------------------------------------
;
; This is the mirror of MV40. It does the following:
;
;   4. x = x + alpha * y
;   3. y = y - beta * z
;   2. z = z + beta * y
;   1. y = y - alpha * x
;
; MV40 keeps the result of its first sum in K2, as its third sum needs it. Here
; each result goes straight into the coordinate.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   INWK                The location of the planet or sun
;
; Returns:
;
;   INWK                The new location
;
; ******************************************************************************

mv40_rev_x16:

        lda     ALPHA              ; Set Q = alpha, the roll angle of our ship
        sta     Q

        lda     INWK+3             ; Set P(1 0) = (y_hi y_lo)
        sta     P
        lda     INWK+4
        sta     P+1

        lda     INWK+5             ; Set A = y_sign

        jsr     MULT3              ; Set K(3 2 1 0) = (A P+1 P) * Q
                                   ;                = y * alpha

        ldx     #0                 ; Set K(3 2 1) = (x_sign x_hi x_lo)
        jsr     MVT3               ;                + K(3 2 1)
                                   ;              = x + y * alpha / 256

        lda     K+1                ; Set (x_sign x_hi x_lo) = K(3 2 1)
        sta     INWK
        lda     K+2
        sta     INWK+1
        lda     K+3
        sta     INWK+2

                                   ; So we now have result 4 above:
                                   ;
                                   ;   x = x + alpha * y

        lda     BETA               ; Set Q = beta, the pitch angle of our ship
        sta     Q

        lda     INWK+6             ; Set P(1 0) = (z_hi z_lo)
        sta     P
        lda     INWK+7
        sta     P+1

        lda     INWK+8             ; Set A = -z_sign, by flipping the sign bit
        eor     #%10000000

        jsr     MULT3              ; Set K(3 2 1 0) = (A P+1 P) * Q
                                   ;                = -z * beta

        ldx     #3                 ; Set K(3 2 1) = (y_sign y_hi y_lo)
        jsr     MVT3               ;                + K(3 2 1)
                                   ;              = y - z * beta / 256

        lda     K+1                ; Set y_lo = P = K+1
        sta     INWK+3
        sta     P

        lda     K+2                ; Set y_hi = P+1 = K+2
        sta     INWK+4
        sta     P+1

        lda     K+3                ; Set y_sign = A = K+3
        sta     INWK+5

                                   ; So we now have result 3 above:
                                   ;
                                   ;   y = y - beta * z
                                   ;
                                   ; and (A P+1 P) is the new y, ready for the
                                   ; next multiplication

        jsr     MULT3              ; MULT3 doesn't change Q, so it is still beta
                                   ; and this sets:
                                   ;
                                   ;   K(3 2 1 0) = (A P+1 P) * Q
                                   ;              = y * beta

        ldx     #6                 ; Set K(3 2 1) = (z_sign z_hi z_lo)
        jsr     MVT3               ;                + K(3 2 1)
                                   ;              = z + y * beta / 256

        lda     K+1                ; Set (z_sign z_hi z_lo) = K(3 2 1)
        sta     INWK+6
        lda     K+2
        sta     INWK+7
        lda     K+3
        sta     INWK+8

                                   ; So we now have result 2 above:
                                   ;
                                   ;   z = z + beta * y

        lda     ALPHA              ; Set Q = -alpha, so Q contains the angle we
        eor     #%10000000         ; want to roll the planet through (i.e. in
        sta     Q                  ; the opposite direction to our ship's roll)

        lda     INWK               ; Set P(1 0) = (x_hi x_lo)
        sta     P
        lda     INWK+1
        sta     P+1

        lda     INWK+2             ; Set A = x_sign

        jsr     MULT3              ; Set K(3 2 1 0) = (A P+1 P) * Q
                                   ;                = x * -alpha

        ldx     #3                 ; Set K(3 2 1) = (y_sign y_hi y_lo)
        jsr     MVT3               ;                + K(3 2 1)
                                   ;              = y - x * alpha / 256

        lda     K+1                ; Set (y_sign y_hi y_lo) = K(3 2 1)
        sta     INWK+3
        lda     K+2
        sta     INWK+4
        lda     K+3
        sta     INWK+5

                                   ; So we now have result 1 above:
                                   ;
                                   ;   y = y - alpha * x
                                   ;
                                   ; and the rotation of (x, y, z) is done

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: mveit5_rev_x16
;       Type: Subroutine
;   Category: Moving
;    Summary: Rotate a ship's location by our pitch and roll, with the sums of
;             part 5 of MVEIT in the opposite order
;
; ------------------------------------------------------------------------------
;
; This is the mirror of part 5 of MVEIT. It does the following:
;
;   4. x = x + alpha * y
;   3. y = y - beta * z
;   2. z = z + beta * y
;   1. y = y - alpha * x
;
; Part 5 keeps the result of its first sum in K2, as its third sum needs it.
; Here each result goes straight into the coordinate.
;
; A ship's coordinates are smaller than a planet's, with 16 bits and a sign, so
; this goes through MLTU2 and MVT6, which are faster than MULT3 and MVT3.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   INWK                The location of the ship or station
;
; Returns:
;
;   INWK                The new location
;
; ******************************************************************************

mveit5_rev_x16:

        ldx     ALP1               ; Fetch the size of our roll into X, so if
                                   ; the roll angle is alpha, X contains |alpha|

        lda     INWK+3             ; Set P = ~y_lo (i.e. with all its bits
        eor     #%11111111         ; flipped) so that we can pass y_lo to MLTU2
        sta     P

        lda     INWK+4             ; Set A = y_hi

        jsr     MLTU2-2            ; Set (A P+1 P) = (A ~P) * X
                                   ;               = (y_hi y_lo) * alpha

        sta     P+2                ; Store the high byte of the result in P+2,
                                   ; so P(2 1) is the result divided by 256

        lda     ALP2               ; Set the sign bit of A to the sign of
        eor     INWK+5             ; alpha * y, so we now have:
                                   ;
                                   ;   (A P+2 P+1) = y * alpha / 256

        ldx     #0                 ; Set (A P+2 P+1) = (x_sign x_hi x_lo)
        jsr     MVT6               ;                   + (A P+2 P+1)
                                   ;                 = x + y * alpha / 256

        sta     INWK+2             ; Set (x_sign x_hi x_lo) = (A P+2 P+1)
        lda     P+2
        sta     INWK+1
        lda     P+1
        sta     INWK

                                   ; So we now have result 4 above:
                                   ;
                                   ;   x = x + alpha * y

        ldx     BET1               ; Fetch the size of our pitch into X, so if
                                   ; the pitch angle is beta, X contains |beta|

        lda     INWK+6             ; Set P = ~z_lo
        eor     #%11111111
        sta     P

        lda     INWK+7             ; Set A = z_hi

        jsr     MLTU2-2            ; Set (A P+1 P) = (A ~P) * X
                                   ;               = (z_hi z_lo) * beta

        sta     P+2                ; Store the high byte of the result in P+2,
                                   ; so P(2 1) is the result divided by 256

        lda     BET2+1             ; Set the sign bit of A to the opposite of
        eor     INWK+8             ; the sign of beta * z, as BET2+1 is the
                                   ; flipped sign of beta, so we now have:
                                   ;
                                   ;   (A P+2 P+1) = -z * beta / 256

        ldx     #3                 ; Set (A P+2 P+1) = (y_sign y_hi y_lo)
        jsr     MVT6               ;                   + (A P+2 P+1)
                                   ;                 = y - z * beta / 256

        sta     INWK+5             ; Set y_sign = A = the sign of the result

        lda     P+1                ; Set y_lo = P+1, the low byte of the result
        sta     INWK+3

        eor     #%11111111         ; Set P = ~y_lo, ready for the next
        sta     P                  ; multiplication

        lda     P+2                ; Set y_hi = A = P+2
        sta     INWK+4

                                   ; So we now have result 3 above:
                                   ;
                                   ;   y = y - beta * z
                                   ;
                                   ; and (A ~P) is the new (y_hi y_lo)

        jsr     MLTU2              ; MLTU2 doesn't change Q, and Q was set to
                                   ; |beta| by the previous call, so this sets:
                                   ;
                                   ;   (A P+1 P) = (A ~P) * Q
                                   ;             = (y_hi y_lo) * beta

        sta     P+2                ; Store the high byte of the result in P+2,
                                   ; so P(2 1) is the result divided by 256

        lda     BET2               ; Set the sign bit of A to the sign of
        eor     INWK+5             ; beta * y, so we now have:
                                   ;
                                   ;   (A P+2 P+1) = y * beta / 256

        ldx     #6                 ; Set (A P+2 P+1) = (z_sign z_hi z_lo)
        jsr     MVT6               ;                   + (A P+2 P+1)
                                   ;                 = z + y * beta / 256

        sta     INWK+8             ; Set (z_sign z_hi z_lo) = (A P+2 P+1)
        lda     P+2
        sta     INWK+7
        lda     P+1
        sta     INWK+6

                                   ; So we now have result 2 above:
                                   ;
                                   ;   z = z + beta * y

        ldx     ALP1               ; Set X = |alpha|

        lda     INWK               ; Set P = ~x_lo
        eor     #%11111111
        sta     P

        lda     INWK+1             ; Set A = x_hi

        jsr     MLTU2-2            ; Set (A P+1 P) = (A ~P) * X
                                   ;               = (x_hi x_lo) * alpha

        sta     P+2                ; Store the high byte of the result in P+2,
                                   ; so P(2 1) is the result divided by 256

        lda     ALP2+1             ; Set the sign bit of A to the opposite of
        eor     INWK+2             ; the sign of alpha * x, as ALP2+1 is the
                                   ; flipped sign of alpha, so we now have:
                                   ;
                                   ;   (A P+2 P+1) = -x * alpha / 256

        ldx     #3                 ; Set (A P+2 P+1) = (y_sign y_hi y_lo)
        jsr     MVT6               ;                   + (A P+2 P+1)
                                   ;                 = y - x * alpha / 256

        sta     INWK+5             ; Set (y_sign y_hi y_lo) = (A P+2 P+1)
        lda     P+2
        sta     INWK+4
        lda     P+1
        sta     INWK+3

                                   ; So we now have result 1 above:
                                   ;
                                   ;   y = y - alpha * x
                                   ;
                                   ; and the rotation of (x, y, z) is done

        rts                        ; Return from the subroutine
