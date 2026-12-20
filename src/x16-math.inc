; ******************************************************************************
;
; COMMANDER X16 ELITE: THE MATHS ROUTINES
;
; x16-math.inc
;
; ------------------------------------------------------------------------------
;
; This file holds the port's own versions of the game's arithmetic routines,
; one macro for each. The game source includes this file and expands each macro
; in the place of the original routine whose work it does, under that routine's
; own label. The routine's callers, and the routines that fall through into it
; or branch to it, reach the new code exactly as they reached the old.
;
; Each routine returns the results that the original returns. See the deep dive
; on multiplying with quarter squares in x16-math.asm, which also holds the
; tables.
;
; Four of the macros are parts of routines: the products that CIRCLE2 and
; PLS22 work out for each point of a circle or an ellipse, expanded in those
; two routines where their calls to the multiplication routines were.
;
; The last macro, spin_x16, is a planet's rotation about its own axes, expanded
; at the end of MV40, the routine that moves the planet and the sun.
;
; ******************************************************************************

.ifndef X16_MATH_INC

X16_MATH_INC = 1

.import qsq_lo                     ; The table of quarter squares (low bytes),
                                   ; from x16-math.asm

.import qsq_hi                     ; The table of quarter squares (high bytes),
                                   ; from x16-math.asm

.import log_ay                     ; The logarithm of a number, with 0 for a
                                   ; number of 0, from x16-math.asm

.assert <qsq_lo = 0, lderror, "qsq_lo needs to start on a page boundary"
.assert <qsq_hi = 0, lderror, "qsq_hi needs to start on a page boundary"

; ******************************************************************************
;
;       Name: mu11_x16
;       Type: Macro
;   Category: Maths (Arithmetic)
;    Summary: Calculate (A P) = P * X
;  Deep dive: Multiplying with quarter squares
;
; ------------------------------------------------------------------------------
;
; This is the body of MU11. It does the following multiplication of two
; unsigned 8-bit numbers:
;
;   (A P) = P * X
;
; using the table of quarter squares, where f(n) = INT(n^2 / 4):
;
;   P * X = f(P + X) - f(X - P)
;
; Entry i of the tables holds f(i - 255), so f(P + X) is at entry 255 + P + X,
; and f(X - P) is at entry 255 + X - P. We reach both with one index, X - 1,
; and two addresses:
;
;   * f(P + X) is at entry (256 + P) + (X - 1)
;
;   * f(X - P) is at entry (256 - P) + (X - 1)
;
; The two addresses are made by storing a byte in the operand of the
; instruction that does the lookup. Each table starts on a page boundary, so
; the address of entry 256 has a low byte of 0, and storing P there gives the
; address of entry 256 + P. In the same way the address of entry 0 has a low
; byte of 0, and storing -P there, which as a byte is 256 - P, gives the address
; of entry 256 - P.
;
; MU11 is entered with X in the range 1 to 255. It has two ways in, which are
; MULTU and SQUA2, and both of them test for X = 0 and return a result of 0
; themselves.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   P                   The first number to multiply
;
;   X                   The second number to multiply, in the range 1 to 255
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The high byte of the result
;
;   P                   The low byte of the result
;
;   X                   X is set to 0, as in the original
;
;   T                   T is set to the second number minus 1, as in the
;                       original
;
;   C flag              The C flag is clear, as in the original
;
;   Y                   Y is preserved
;
; ******************************************************************************

.macro mu11_x16

        dex                        ; Set X = X - 1 and store it in T. This is
        stx     T                  ; the value that the original leaves in T,
                                   ; and it is also the index for our lookups,
                                   ; in the range 0 to 254

        lda     P                  ; Set A = P, and if it is 0, jump to
        beq     mu11_done          ; mu11_done to return a result of 0, with the
                                   ; high byte in A and the low byte in P, as
                                   ; both are already 0

        sta     mu11_sumlo+1       ; Store P as the low byte of the operands of
        sta     mu11_sumhi+1       ; the two instructions that look up f(P + X),
                                   ; so they point to entry 256 + P of each
                                   ; table

        eor     #$FF               ; Set A = -P, by flipping the bits of P and
        inc     a                  ; adding 1. P is in the range 1 to 255 here,
                                   ; so A is 256 - P

        sta     mu11_diflo+1       ; Store 256 - P as the low byte of the
        sta     mu11_difhi+1       ; operands of the two instructions that look
                                   ; up f(X - P), so they point to entry 256 - P
                                   ; of each table, which is in the table's
                                   ; first page

        sec                        ; Set the C flag, ready for the subtraction

mu11_sumlo:

        lda     qsq_lo+256,x       ; Set A to the low byte of f(P + X)

mu11_diflo:

        sbc     qsq_lo,x           ; Subtract the low byte of f(X - P), and
        sta     P                  ; store the result in P as the low byte of P
                                   ; * X

mu11_sumhi:

        lda     qsq_hi+256,x       ; Set A to the high byte of f(P + X)

mu11_difhi:

        sbc     qsq_hi,x           ; Subtract the high byte of f(X - P), with
                                   ; the borrow from the low bytes, which leaves
                                   ; the high byte of P * X in A. The result is
                                   ; positive, so this leaves the C flag set

mu11_done:

        ldx     #0                 ; Set X = 0, which is the value that the
                                   ; original returns in X

        clc                        ; Clear the C flag, which is how the original
                                   ; returns it, and the callers go on to add to
                                   ; the result or subtract from it with the C
                                   ; flag as it is

        rts                        ; Return from the subroutine

.endmacro

; ******************************************************************************
;
;       Name: mltu2_x16
;       Type: Macro
;   Category: Maths (Arithmetic)
;    Summary: Calculate (A P+1 P) = (A ~P) * Q
;  Deep dive: Multiplying with quarter squares
;
; ------------------------------------------------------------------------------
;
; This is the body of MLTU2. It does the following multiplication of an unsigned
; 16-bit number and an unsigned 8-bit number:
;
;   (A P+1 P) = (A ~P) * Q
;
; where ~P means P with all its bits flipped. If we call the high byte of the
; 16-bit number H, which is the value of A on entry, and the low byte L, which
; is ~P, then the product is the sum of two 8-bit multiplications:
;
;   (H L) * Q = (H * Q) * 256 + (L * Q)
;
; We do each of them with the table of quarter squares, where
; f(n) = INT(n^2 / 4):
;
;   H * Q = f(H + Q) - f(H - Q)
;
;   L * Q = f(L + Q) - f(L - Q)
;
; Both multiplications have Q in them, so we set up the lookups for Q once and
; use them for both. Entry i of the tables holds f(i - 255), so for a number n
; in the X register:
;
;   * f(n + Q) is at entry 255 + n + Q, which is (256 + Q - 1) + n
;
;   * f(n - Q) is at entry 255 + n - Q, which is (255 - Q) + n
;
; As in mu11_x16, each address is made by storing a byte in the operand of the
; instruction that does the lookup. Each table starts on a page boundary, so
; storing Q - 1 as the low byte of the address of entry 256 gives the address of
; entry 256 + Q - 1, and storing 255 - Q, which is ~Q, as the low byte of the
; address of entry 0 gives the address of entry 255 - Q.
;
; Q is in the range 1 to 255 when we do this. When Q is 0 the result is 0, and
; we return it straight away. Q is the size of our roll or pitch when MLTU2 is
; called to rotate a ship around us, so this is the route taken on every call
; while we are flying straight.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The high byte of the 16-bit number
;
;   P                   The low byte of the 16-bit number, with its bits flipped
;
;   Q                   The 8-bit number
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The high byte of the 24-bit result
;
;   P+1                 The middle byte of the result
;
;   P                   The low byte of the result
;
;   X                   X is set to 0, as in the original
;
;   C flag              The C flag is clear, as in the original
;
;   Q                   Q is preserved
;
;   Y                   Y is preserved
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   MLTU2-2             Set Q to X, so this calculates (A P+1 P) = (A ~P) * X.
;                       This is the STX Q instruction that sits in front of the
;                       MLTU2 label in the game source
;
; ******************************************************************************

.macro mltu2_x16

        tax                        ; Set X = H, the high byte of the 16-bit
                                   ; number, which is the index for the first
                                   ; two lookups

        lda     Q                  ; Set A = Q, and if it is 0, jump to
        beq     mltu2_zero         ; mltu2_zero to return a result of 0

        eor     #$FF               ; Set A = ~Q, which is 255 - Q, and store it
        sta     mltu2_hdiflo+1     ; as the low byte of the operands of the four
        sta     mltu2_hdifhi+1     ; instructions that look up f(n - Q), so they
        sta     mltu2_ldiflo+1     ; point to entry 255 - Q of each table
        sta     mltu2_ldifhi+1

        eor     #$FF               ; Set A = Q - 1, by flipping the bits back to
        dec     a                  ; give Q and subtracting 1, and store it as
        sta     mltu2_hsumlo+1     ; the low byte of the operands of the four
        sta     mltu2_hsumhi+1     ; instructions that look up f(n + Q), so they
        sta     mltu2_lsumlo+1     ; point to entry 256 + Q - 1 of each table
        sta     mltu2_lsumhi+1

        sec                        ; Set the C flag, ready for the subtraction

mltu2_hsumlo:

        lda     qsq_lo+256,x       ; Set A to the low byte of f(H + Q)

mltu2_hdiflo:

        sbc     qsq_lo,x           ; Subtract the low byte of f(H - Q), and
        sta     P+1                ; store the result in P+1. This is the low
                                   ; byte of H * Q, which is the first of the
                                   ; two parts of the middle byte of the result

mltu2_hsumhi:

        lda     qsq_hi+256,x       ; Set A to the high byte of f(H + Q)

mltu2_hdifhi:

        sbc     qsq_hi,x           ; Subtract the high byte of f(H - Q), with
                                   ; the borrow from the low bytes, which leaves
                                   ; the high byte of H * Q in A. The result is
                                   ; positive, so this leaves the C flag set

        sta     mltu2_top+1        ; Store the high byte of H * Q as the operand
                                   ; of the LDA instruction at mltu2_top, which
                                   ; fetches it again for the high byte of the
                                   ; result

        lda     P                  ; Set X = ~P, which is L, the low byte of the
        eor     #$FF               ; 16-bit number and the index for the next
        tax                        ; two lookups

mltu2_lsumlo:

        lda     qsq_lo+256,x       ; Set A to the low byte of f(L + Q). The C
                                   ; flag is still set from the subtraction
                                   ; above, ready for this one

mltu2_ldiflo:

        sbc     qsq_lo,x           ; Subtract the low byte of f(L - Q), and
        sta     P                  ; store the result in P as the low byte of
                                   ; the result

mltu2_lsumhi:

        lda     qsq_hi+256,x       ; Set A to the high byte of f(L + Q)

mltu2_ldifhi:

        sbc     qsq_hi,x           ; Subtract the high byte of f(L - Q), with
                                   ; the borrow from the low bytes, which leaves
                                   ; the high byte of L * Q in A, and the C flag
                                   ; set

        clc                        ; Add the low byte of H * Q, which we stored
        adc     P+1                ; in P+1 above, and store the sum in P+1 as
        sta     P+1                ; the middle byte of the result

mltu2_top:

        lda     #0                 ; Set A to the high byte of H * Q, which the
        adc     #0                 ; STA mltu2_top+1 instruction above stored as
                                   ; this instruction's operand, and add the
                                   ; carry from the middle byte to give the high
                                   ; byte of the result. The whole result fits
                                   ; into 24 bits, so this leaves the C flag
                                   ; clear, which is how the original returns it

        ldx     #0                 ; Set X = 0, which is the value that the
                                   ; original returns in X

        rts                        ; Return from the subroutine

mltu2_zero:

        stz     P                  ; Q is 0, so set the low and middle bytes of
        stz     P+1                ; the result to 0. A is already 0, which is
                                   ; the high byte of the result

        tax                        ; Set X = 0, which is the value that the
                                   ; original returns in X

        clc                        ; Clear the C flag, which is how the original
                                   ; returns it

        rts                        ; Return from the subroutine

.endmacro

; ******************************************************************************
;
;       Name: mult1_x16
;       Type: Macro
;   Category: Maths (Arithmetic)
;    Summary: Calculate (A P) = Q * A
;  Deep dive: Multiplying with quarter squares
;
; ------------------------------------------------------------------------------
;
; This is the body of MULT1. It does the following multiplication of two 8-bit
; sign-magnitude numbers:
;
;   (A P) = Q * A
;
; A sign-magnitude number has its sign in bit 7 and its magnitude in bits 0 to
; 6. The sign of the result is the EOR of the two signs, and the magnitude of
; the result is the product of the two magnitudes, which we take from the table
; of quarter squares, where f(n) = INT(n^2 / 4):
;
;   |Q| * |A| = f(|A| + |Q|) - f(|A| - |Q|)
;
; Entry i of the tables holds f(i - 255), so with |A| in the X register:
;
;   * f(|A| + |Q|) is at entry 255 + |A| + |Q|, which is (256 + |Q| - 1) + X
;
;   * f(|A| - |Q|) is at entry 255 + |A| - |Q|, which is (255 - |Q|) + X
;
; As in mltu2_x16, each address is made by storing a byte in the operand of the
; instruction that does the lookup: |Q| - 1 as the low byte of the address of
; entry 256, and 255 - |Q|, which is ~|Q|, as the low byte of the address of
; entry 0.
;
; |Q| is in the range 1 to 127 when we do this. When |Q| is 0 the result is 0,
; and we return it straight away, as the original does. Q is our roll or pitch
; when MULT1 is called to move the stardust and to rotate each ship's
; orientation vectors, so this is the route taken on those calls while we are
; flying straight.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The first number to multiply, as a sign-magnitude number
;
;   Q                   The second number to multiply, as a sign-magnitude
;                       number
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The high byte of the result, with the sign in bit 7
;
;   P                   The low byte of the result
;
;   T                   The sign of the result in bit 7, as in the original
;
;   T1                  T1 is set to |Q| - 1 when |Q| is 1 or more, as in the
;                       original
;
;   X                   X is set to 0 when |Q| is 1 or more, and to the value
;                       of A on entry when |Q| is 0, as in the original
;
;   C flag              The C flag is clear when |Q| is 1 or more, and is bit 0
;                       of the value of A on entry when |Q| is 0, as in the
;                       original
;
;   Q                   Q is preserved
;
;   Y                   Y is preserved
;
; ******************************************************************************

.macro mult1_x16

        tax                        ; Store A in X, so we can fetch it again
                                   ; below

        eor     Q                  ; Set T to the sign of the result, which is
        and     #%10000000         ; bit 7 of A EOR Q: it is set if Q and A have
        sta     T                  ; different signs, and clear if they have the
                                   ; same sign

        lda     Q                  ; Set A = |Q|, and if it is 0, jump to
        and     #%01111111         ; mult1_zero to return a result of 0
        beq     mult1_zero

        eor     #$FF               ; Set A = ~|Q|, which is 255 - |Q|, and store
        sta     mult1_diflo+1      ; it as the low byte of the operands of the
        sta     mult1_difhi+1      ; two instructions that look up f(|A| - |Q|),
                                   ; so they point to entry 255 - |Q| of each
                                   ; table

        eor     #$FF               ; Set A = |Q| - 1, by flipping the bits back
        dec     a                  ; to give |Q| and subtracting 1, and store it
        sta     T1                 ; in T1, which is the value that the original
                                   ; leaves there

        sta     mult1_sumlo+1      ; Store |Q| - 1 as the low byte of the
        sta     mult1_sumhi+1      ; operands of the two instructions that look
                                   ; up f(|A| + |Q|), so they point to entry 256
                                   ; + |Q| - 1 of each table

        txa                        ; Set X = |A|, which is the index for the
        and     #%01111111         ; lookups
        tax

        sec                        ; Set the C flag, ready for the subtraction

mult1_sumlo:

        lda     qsq_lo+256,x       ; Set A to the low byte of f(|A| + |Q|)

mult1_diflo:

        sbc     qsq_lo,x           ; Subtract the low byte of f(|A| - |Q|), and
        sta     P                  ; store the result in P as the low byte of
                                   ; the result

mult1_sumhi:

        lda     qsq_hi+256,x       ; Set A to the high byte of f(|A| + |Q|)

mult1_difhi:

        sbc     qsq_hi,x           ; Subtract the high byte of f(|A| - |Q|),
                                   ; with the borrow from the low bytes, which
                                   ; leaves the high byte of |Q| * |A| in A. The
                                   ; result is positive, so this leaves the C
                                   ; flag set

        ldx     #0                 ; Set X = 0, which is the value that the
                                   ; original returns in X

        ora     T                  ; Set the sign bit of the result that we
                                   ; stored in T

        clc                        ; Clear the C flag, which is how the original
                                   ; returns it

        rts                        ; Return from the subroutine

mult1_zero:

        txa                        ; |Q| is 0, so the result is 0. Fetch the
        lsr     a                  ; value that A had on entry and shift bit 0
                                   ; of it into the C flag, which is where the
                                   ; original leaves it

        lda     #0                 ; Set A = 0 and P = 0, so (A P) = 0
        sta     P

        rts                        ; Return from the subroutine

.endmacro

; ******************************************************************************
;
;       Name: mults_x16
;       Type: Macro
;   Category: Maths (Arithmetic)
;    Summary: Calculate (A P) = P * A
;  Deep dive: Multiplying with quarter squares
;
; ------------------------------------------------------------------------------
;
; This is the body of MULTS. It does the following multiplication of an unsigned
; number in the range 0 to 31 and a sign-magnitude number:
;
;   (A P) = P * A
;
; The result is a sign-magnitude number with the sign of A. Its magnitude is
; the product of P and |A|, which we take from the table of quarter squares,
; where f(n) = INT(n^2 / 4):
;
;   P * |A| = f(P + |A|) - f(|A| - P)
;
; The original works through bits 0 to 4 of P, so the number that it multiplies
; by is bits 0 to 4 of P, and we take the same five bits.
;
; Entry i of the tables holds f(i - 255), so with |A| - 1 in the X register:
;
;   * f(P + |A|) is at entry 255 + P + |A|, which is (256 + P) + X
;
;   * f(|A| - P) is at entry 255 + |A| - P, which is (256 - P) + X
;
; As in mu11_x16, each address is made by storing a byte in the operand of the
; instruction that does the lookup: P as the low byte of the address of entry
; 256, and 256 - P as the low byte of the address of entry 0. |A| - 1 is also
; the value that the original leaves in X and in T1.
;
; P is in the range 1 to 31 when we do this. When P is 0 the result is 0 with
; the sign of A, and we return it straight away. P is the magnitude of our roll
; or pitch when MULTS is called to move the stardust, so this is the route
; taken on every call while we are flying straight.
;
; When |A| is 0, we jump to MU6 to return a result of 0, as the original does.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The sign-magnitude number to multiply
;
;   P                   The unsigned number to multiply, in the range 0 to 31
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The high byte of the result, with the sign in bit 7
;
;   P                   The low byte of the result
;
;   T                   The sign of A in bit 7, as in the original
;
;   T1                  T1 is set to |A| - 1 when |A| is 1 or more, as in the
;                       original
;
;   X                   X is set to |A| - 1 when |A| is 1 or more, and to the
;                       value of A on entry when |A| is 0, as in the original
;
;   C flag              The C flag is clear when |A| is 1 or more, as in the
;                       original
;
;   Y                   Y is preserved
;
; ******************************************************************************

.macro mults_x16

        tax                        ; Store A in X, so we can fetch it again
                                   ; below

        and     #%10000000         ; Set T to the sign bit of A
        sta     T

        txa                        ; Set A = |A|, and if it is 0, jump to MU6 to
        and     #%01111111         ; set P(1 0) = 0 and return from the
        beq     MU6                ; subroutine using a tail call

        tax                        ; Set X = |A| - 1 and store it in T1. This is
        dex                        ; the value that the original leaves in X and
        stx     T1                 ; in T1, and it is also the index for our
                                   ; lookups, in the range 0 to 126

        lda     P                  ; Set A to bits 0 to 4 of P, which is the
        and     #%00011111         ; number that we multiply by, and if it is 0,
        beq     mults_zero         ; jump to mults_zero to return a result of 0

        sta     mults_sumlo+1      ; Store P as the low byte of the operands of
        sta     mults_sumhi+1      ; the two instructions that look up f(P +
                                   ; |A|), so they point to entry 256 + P of
                                   ; each table

        eor     #$FF               ; Set A = -P, by flipping the bits of P and
        inc     a                  ; adding 1. P is in the range 1 to 31 here,
                                   ; so A is 256 - P

        sta     mults_diflo+1      ; Store 256 - P as the low byte of the
        sta     mults_difhi+1      ; operands of the two instructions that look
                                   ; up f(|A| - P), so they point to entry 256 -
                                   ; P of each table, which is in the table's
                                   ; first page

        sec                        ; Set the C flag, ready for the subtraction

mults_sumlo:

        lda     qsq_lo+256,x       ; Set A to the low byte of f(P + |A|)

mults_diflo:

        sbc     qsq_lo,x           ; Subtract the low byte of f(|A| - P), and
        sta     P                  ; store the result in P as the low byte of
                                   ; the result

mults_sumhi:

        lda     qsq_hi+256,x       ; Set A to the high byte of f(P + |A|)

mults_difhi:

        sbc     qsq_hi,x           ; Subtract the high byte of f(|A| - P), with
                                   ; the borrow from the low bytes, which leaves
                                   ; the high byte of P * |A| in A. The result
                                   ; is positive, so this leaves the C flag set

        ora     T                  ; Give A the sign bit of the original
                                   ; argument A that we put into T above

        clc                        ; Clear the C flag, which is how the original
                                   ; returns it

        rts                        ; Return from the subroutine

mults_zero:

        sta     P                  ; P is 0 in bits 0 to 4, so the result is 0.
                                   ; A is 0, so store it in P as the low byte of
                                   ; the result

        ora     T                  ; Set A to the sign bit of the original
                                   ; argument A, which is the high byte of the
                                   ; result

        clc                        ; Clear the C flag, which is how the original
                                   ; returns it

        rts                        ; Return from the subroutine

.endmacro

; ******************************************************************************
;
;       Name: mult3_x16
;       Type: Macro
;   Category: Maths (Arithmetic)
;    Summary: Calculate K(3 2 1 0) = (A P+1 P) * Q
;  Deep dive: Multiplying with quarter squares
;
; ------------------------------------------------------------------------------
;
; This is the body of MULT3. It does the following multiplication of a 24-bit
; sign-magnitude number and an 8-bit sign-magnitude number:
;
;   K(3 2 1 0) = (A P+1 P) * Q
;
; The result is a 32-bit sign-magnitude number. Its sign is the EOR of the two
; signs, and its magnitude is the product of the two magnitudes. If we call the
; three bytes of the magnitude of the 24-bit number B2, B1 and B0, from the
; high byte down, then the product is the sum of three 8-bit multiplications:
;
;   (B2 B1 B0) * |Q| = (B2 * |Q|) * 65536 + (B1 * |Q|) * 256 + (B0 * |Q|)
;
; We do each of them with the table of quarter squares, where
; f(n) = INT(n^2 / 4):
;
;   B * |Q| = f(B + |Q|) - f(B - |Q|)
;
; All three multiplications have |Q| in them, so we set up the lookups for |Q|
; once, in the same way as in mltu2_x16: with one of the bytes in the X
; register, f(B + |Q|) is at entry (256 + |Q| - 1) + X of the tables, and
; f(B - |Q|) is at entry (255 - |Q|) + X.
;
; Each of the three products is a 16-bit number, and they overlap in the
; result like this:
;
;   K       = the low byte of B0 * |Q|
;
;   K+1     = the high byte of B0 * |Q| + the low byte of B1 * |Q|
;
;   K+2     = the high byte of B1 * |Q| + the low byte of B2 * |Q| + the carry
;
;   K+3     = the high byte of B2 * |Q| + the carry
;
; |Q| is in the range 1 to 127 when we do this. When |Q| is 0, we jump to MU5
; to return a result of 0, as the original does. Q is our roll or pitch when
; MULT3 is called to rotate the planet and the sun around us, so this is the
; route taken on every call while we are flying straight.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The high byte of the 24-bit number, with the sign in
;                       bit 7
;
;   P+1                 The middle byte of the 24-bit number
;
;   P                   The low byte of the 24-bit number
;
;   Q                   The 8-bit number, as a sign-magnitude number
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   K(3 2 1 0)          The result, with the sign in bit 7 of K+3
;
;   A                   A is set to K+3, as in the original
;
;   R                   R is set to the value of A on entry, as in the original
;
;   T                   T is set to the high byte of the magnitude of the
;                       result when |Q| is 1 or more, as in the original
;
;   X                   X is set to 0 when |Q| is 1 or more, as in the original
;
;   C flag              The C flag is clear, as in the original
;
;   Y                   Y is preserved
;
; ******************************************************************************

.macro mult3_x16

        sta     R                  ; Store the high byte of the 24-bit number in
                                   ; R, where its sign bit is fetched from below

        and     #%01111111         ; Set K+2 = |A|, which is B2, the high byte
        sta     K+2                ; of the magnitude of the 24-bit number

        lda     Q                  ; Set A = |Q|, and if it is 0, jump to MU5 to
        and     #%01111111         ; set K(3 2 1 0) = 0 and return from the
        beq     MU5                ; subroutine using a tail call

        eor     #$FF               ; Set A = ~|Q|, which is 255 - |Q|, and store
        sta     mult3_dif2lo+1     ; it as the low byte of the operands of the
        sta     mult3_dif2hi+1     ; six instructions that look up f(B - |Q|),
        sta     mult3_dif1lo+1     ; so they point to entry 255 - |Q| of each
        sta     mult3_dif1hi+1     ; table
        sta     mult3_dif0lo+1
        sta     mult3_dif0hi+1

        eor     #$FF               ; Set A = |Q| - 1, by flipping the bits back
        dec     a                  ; to give |Q| and subtracting 1, and store it
        sta     mult3_sum2lo+1     ; as the low byte of the operands of the six
        sta     mult3_sum2hi+1     ; instructions that look up f(B + |Q|), so
        sta     mult3_sum1lo+1     ; they point to entry 256 + |Q| - 1 of each
        sta     mult3_sum1hi+1     ; table
        sta     mult3_sum0lo+1
        sta     mult3_sum0hi+1

        ldx     K+2                ; Set X = B2, which is the index for the
                                   ; first two lookups

        sec                        ; Set the C flag, ready for the subtraction

mult3_sum2lo:

        lda     qsq_lo+256,x       ; Set A to the low byte of f(B2 + |Q|)

mult3_dif2lo:

        sbc     qsq_lo,x           ; Subtract the low byte of f(B2 - |Q|) to
        sta     mult3_add2+1       ; give the low byte of B2 * |Q|, and store it
                                   ; as the operand of the ADC instruction at
                                   ; mult3_add2, which adds it into K+2

mult3_sum2hi:

        lda     qsq_hi+256,x       ; Set A to the high byte of f(B2 + |Q|)

mult3_dif2hi:

        sbc     qsq_hi,x           ; Subtract the high byte of f(B2 - |Q|), with
        sta     mult3_top+1        ; the borrow from the low bytes, to give the
                                   ; high byte of B2 * |Q|, and store it as the
                                   ; operand of the LDA instruction at
                                   ; mult3_top, which fetches it for K+3. The
                                   ; result of the subtraction is positive, so
                                   ; this leaves the C flag set

        ldx     P+1                ; Set X = B1, which is the index for the next
                                   ; two lookups

mult3_sum1lo:

        lda     qsq_lo+256,x       ; Set A to the low byte of f(B1 + |Q|). The C
                                   ; flag is still set from the subtraction
                                   ; above, ready for this one

mult3_dif1lo:

        sbc     qsq_lo,x           ; Subtract the low byte of f(B1 - |Q|) to
        sta     mult3_add1+1       ; give the low byte of B1 * |Q|, and store it
                                   ; as the operand of the ADC instruction at
                                   ; mult3_add1, which adds it into K+1

mult3_sum1hi:

        lda     qsq_hi+256,x       ; Set A to the high byte of f(B1 + |Q|)

mult3_dif1hi:

        sbc     qsq_hi,x           ; Subtract the high byte of f(B1 - |Q|), with
        sta     K+2                ; the borrow from the low bytes, to give the
                                   ; high byte of B1 * |Q|, and store it in K+2.
                                   ; This is the first of the two parts of K+2,
                                   ; and the C flag is set

        ldx     P                  ; Set X = B0, which is the index for the last
                                   ; two lookups

mult3_sum0lo:

        lda     qsq_lo+256,x       ; Set A to the low byte of f(B0 + |Q|)

mult3_dif0lo:

        sbc     qsq_lo,x           ; Subtract the low byte of f(B0 - |Q|) to
        sta     K                  ; give the low byte of B0 * |Q|, and store it
                                   ; in K as the low byte of the result

mult3_sum0hi:

        lda     qsq_hi+256,x       ; Set A to the high byte of f(B0 + |Q|)

mult3_dif0hi:

        sbc     qsq_hi,x           ; Subtract the high byte of f(B0 - |Q|), with
                                   ; the borrow from the low bytes, which leaves
                                   ; the high byte of B0 * |Q| in A, and the C
                                   ; flag set

        clc                        ; Clear the C flag, ready for the addition

mult3_add1:

        adc     #0                 ; Add the low byte of B1 * |Q|, which the STA
        sta     K+1                ; mult3_add1+1 instruction above stored as
                                   ; this instruction's operand, and store the
                                   ; sum in K+1

        lda     K+2                ; Set A to the high byte of B1 * |Q|, which
                                   ; we stored in K+2 above

mult3_add2:

        adc     #0                 ; Add the low byte of B2 * |Q|, which the STA
        sta     K+2                ; mult3_add2+1 instruction above stored as
                                   ; this instruction's operand, and the carry
                                   ; from K+1, and store the sum in K+2

mult3_top:

        lda     #0                 ; Set A to the high byte of B2 * |Q|, which
        adc     #0                 ; the STA mult3_top+1 instruction above
                                   ; stored as this instruction's operand, and
                                   ; add the carry from K+2 to give the high
                                   ; byte of the magnitude of the result. The
                                   ; magnitude fits into 31 bits, so this leaves
                                   ; the C flag clear, which is how the original
                                   ; returns it

        sta     T                  ; Store the high byte of the magnitude in T,
                                   ; as the original does

        ldx     #0                 ; Set X = 0, which is the value that the
                                   ; original returns in X

        lda     R                  ; Set A to the sign of the result, which is
        eor     Q                  ; bit 7 of R EOR Q: it is set if the two
        and     #%10000000         ; numbers have different signs, and clear if
                                   ; they have the same sign

        ora     T                  ; Combine the sign with the high byte of the
        sta     K+3                ; magnitude and store the result in K+3, so
                                   ; K(3 2 1 0) now contains the result

        rts                        ; Return from the subroutine

.endmacro

; ******************************************************************************
;
;       Name: ll38_core
;       Type: Macro
;   Category: Maths (Arithmetic)
;    Summary: Calculate (S A) = (S R) + (A Q), with the way out as an argument
;
; ------------------------------------------------------------------------------
;
; This is the calculation of LL38, between sign-magnitude numbers:
;
;   (S A) = (S R) + (A Q)
;
; where the sign bytes only contain the sign bits, not magnitudes.
;
; The instructions are the original's, in the original's order. The original
; returns from three places, and here each of those three is an argument of the
; macro, so that the code which uses the calculation says what happens when it
; is done:
;
;   * ll38_x16 gives RTS for all three, which makes the subroutine LL38 as the
;     original has it, byte for byte
;
;   * ll38_body gives a jump to the instruction after the macro for the first
;     two and nothing for the third, which is at the end already, so that the
;     calculation can be done in line, in the middle of another routine
;
; A change made here is a change to both.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   way_out             What to assemble at the first two ways out of the
;                       calculation: an instruction, or the name of a macro
;
;   last_way_out        What to assemble at the last way out, which is at the
;                       end of the macro: leave this out to run on into the
;                       code that follows
;
;   A                   The sign of the second number, in bit 7
;
;   Q                   The magnitude of the second number
;
;   S                   The sign of the first number, in bit 7
;
;   R                   The magnitude of the first number
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The magnitude of the result
;
;   S                   The sign of the result, in bit 7
;
;   C flag              Set if the addition overflowed, clear otherwise
;
;   X, Y                X and Y are preserved
;
; ******************************************************************************

.macro ll38_core way_out, last_way_out

        .local  ll38_diff, ll38_flip

        eor     S                  ; If the sign of A EOR S is negative, jump to
        bmi     ll38_diff          ; ll38_diff, as A and S have different signs
                                   ; so we need to subtract

        lda     Q                  ; Otherwise set A = R + Q, which is the
        clc                        ; result we need, as S already contains the
        adc     R                  ; correct sign

        way_out                    ; This is the first way out, with the result
                                   ; in (S A) and the C flag set if the addition
                                   ; overflowed

ll38_diff:

        lda     R                  ; Set A = R - Q
        sec
        sbc     Q

        bcc     ll38_flip          ; If the subtraction underflowed, jump to
                                   ; ll38_flip to negate the result

        clc                        ; Otherwise the result is correct, and S
                                   ; contains the correct sign of the result as
                                   ; R is the dominant side of the subtraction,
                                   ; so clear the C flag

        way_out                    ; This is the second way out, with the result
                                   ; in (S A)

ll38_flip:

                                   ; If we get here we need to negate both the
                                   ; result and the sign in S, as both are the
                                   ; wrong sign

        pha                        ; Store the result of the subtraction on the
                                   ; stack

        lda     S                  ; Flip the sign of S
        eor     #%10000000
        sta     S

        pla                        ; Restore the subtraction result into A

        eor     #%11111111         ; Negate the result in A using two's
        adc     #1                 ; complement, i.e. set A = ~A + 1, which
                                   ; leaves the C flag clear

.ifnblank last_way_out

        last_way_out               ; This is the last way out, with the result
                                   ; in (S A)

.endif

.endmacro

; ******************************************************************************
;
;       Name: ll38_x16
;       Type: Macro
;   Category: Maths (Arithmetic)
;    Summary: Calculate (S A) = (S R) + (A Q) and return from the subroutine
;
; ------------------------------------------------------------------------------
;
; This is the subroutine LL38: the calculation in ll38_core, with an RTS at each
; of its three ways out, which is the original routine byte for byte. The
; arguments and the results are those of ll38_core.
;
; ******************************************************************************

.macro ll38_x16

        ll38_core rts, rts         ; Calculate (S A) = (S R) + (A Q) and return
                                   ; from the subroutine

.endmacro

; ******************************************************************************
;
;       Name: ll38_body
;       Type: Macro
;   Category: Maths (Arithmetic)
;    Summary: Calculate (S A) = (S R) + (A Q) in line
;
; ------------------------------------------------------------------------------
;
; This is the calculation of LL38 for use in the middle of another routine: the
; calculation in ll38_core, whose first two ways out jump to the instruction
; after the macro and whose last way out runs on into it. The arguments and the
; results are those of ll38_core.
;
; ******************************************************************************

.macro ll38_body

        .local  ll38_done

        ll38_core {bra ll38_done}  ; Calculate (S A) = (S R) + (A Q), and go on
                                   ; from ll38_done when it is done

ll38_done:

.endmacro
; ******************************************************************************
;
;       Name: ll51_x16
;       Type: Macro
;   Category: Maths (Geometry)
;    Summary: Calculate the dot product of XX15 and XX16
;  Deep dive: Multiplication and division using logarithms
;
; ------------------------------------------------------------------------------
;
; This is the body of LL51. It calculates the following dot products:
;
;   XX12(1 0) = XX15(5 0) . XX16(5 0)
;   XX12(3 2) = XX15(5 0) . XX16(11 6)
;   XX12(5 4) = XX15(5 0) . XX16(17 12)
;
; storing the results as sign-magnitude numbers in XX12 through XX12+5.
;
; Each dot product is the sum of three products, and each product is of two
; unsigned 8-bit numbers, of which we keep the high byte:
;
;   A = A * Q / 256
;
; The original calls FMLTU for each of the nine products. FMLTU adds the
; logarithms of the two numbers, low bytes from the logL table and high bytes
; from the log table, and looks up the antilogarithm of the sum in the alogh
; table.
;
; The number in Q is the magnitude of x, y or z from XX15, XX15+2 or XX15+4,
; and these three are the same for all three dot products. So we look up their
; logarithms once, at the start, and store them as the operands of the ADC
; instructions that add them. Each product is then worked out in line, in the
; way that FMLTU works it out:
;
;   * If the number from XX16 is 0, the product is 0
;
;   * Add the low bytes of the two logarithms, and then add the high bytes
;     with the carry
;
;   * If the sum of the high bytes fits into one byte, the product is 0,
;     otherwise it is the entry in the alogh table for the sum
;
; When the number from XX15 is 0, we store a logarithm of 0 for it. The sum of
; the high bytes then fits into one byte, so the product is 0, as it is in
; FMLTU.
;
; The three products of each dot product are added together with their signs
; as in the original, by the calculation of LL38, which is done in line here:
; ll38_body is that calculation with its ways out leading to the instruction
; after it, and it is expanded at each of the two additions.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   XX15(1 0)           The ship (or vertex)'s x-coordinate as (x_sign x_lo)
;
;   XX15(3 2)           The ship (or vertex)'s y-coordinate as (y_sign y_lo)
;
;   XX15(5 4)           The ship (or vertex)'s z-coordinate as (z_sign z_lo)
;
;   XX16 to XX16+5      The scaled sidev (or _x) vector, with the x, y and z
;                       magnitudes in XX16, XX16+2 and XX16+4, and the signs in
;                       XX16+1, XX16+3 and XX16+5
;
;   XX16+6 to XX16+11   The scaled roofv (or _y) vector, in the same way
;
;   XX16+12 to XX16+17  The scaled nosev (or _z) vector, in the same way
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   XX12(1 0)           The dot product of [x y z] vector with the sidev (or _x)
;                       vector, with the sign in XX12+1 and magnitude in XX12
;
;   XX12(3 2)           The dot product of [x y z] vector with the roofv (or _y)
;                       vector, with the sign in XX12+3 and magnitude in XX12+2
;
;   XX12(5 4)           The dot product of [x y z] vector with the nosev (or _z)
;                       vector, with the sign in XX12+5 and magnitude in XX12+4
;
;   A, X, Y             A and X are set to 18 and Y to 6, as in the original
;
;   P                   P is set to 12, as in the original
;
;   widget              widget is set to XX16+16, as in the original
;
;   T, S, R, Q          These are set as they are in the original, by the last
;                       of the three dot products
;
; ******************************************************************************

.macro ll51_x16

        lda     #12                ; Set P = 12, which is the value that the
        sta     P                  ; original leaves in P: FMLTU stores X in P,
                                   ; and the last call to it is made with X = 12

        lda     XX16+16            ; Set widget = XX16+16, which is the value
        sta     widget             ; that the original leaves in widget: FMLTU
                                   ; stores its argument A in widget, and the
                                   ; argument of the last call to it is XX16+16

        ldx     XX15               ; Set X = |x|, and if it is 0, jump to
        beq     ll51_xzero         ; ll51_xzero to store a logarithm of 0 for it

        lda     logL,x             ; Set A to the low byte of the logarithm of
        ldy     log,x              ; |x|, and Y to the high byte, and jump to
        bra     ll51_xstore        ; ll51_xstore to store them

ll51_xzero:

        txa                        ; |x| is 0, so set A = 0 and Y = 0
        tay

ll51_xstore:

        sta     ll51_xlo+1         ; Store the low byte of the logarithm of |x|
        sty     ll51_xhi+1         ; as the operand of the ADC instruction at
                                   ; ll51_xlo, and the high byte as the operand
                                   ; of the ADC instruction at ll51_xhi

        ldx     XX15+2             ; Set X = |y|, and if it is 0, jump to
        beq     ll51_yzero         ; ll51_yzero to store a logarithm of 0 for it

        lda     logL,x             ; Set A to the low byte of the logarithm of
        ldy     log,x              ; |y|, and Y to the high byte, and jump to
        bra     ll51_ystore        ; ll51_ystore to store them

ll51_yzero:

        txa                        ; |y| is 0, so set A = 0 and Y = 0
        tay

ll51_ystore:

        sta     ll51_ylo+1         ; Store the low byte of the logarithm of |y|
        sty     ll51_yhi+1         ; as the operand of the ADC instruction at
                                   ; ll51_ylo, and the high byte as the operand
                                   ; of the ADC instruction at ll51_yhi

        ldx     XX15+4             ; Set X = |z|, and if it is 0, jump to
        beq     ll51_zzero         ; ll51_zzero to store a logarithm of 0 for it

        lda     logL,x             ; Set A to the low byte of the logarithm of
        ldy     log,x              ; |z|, and Y to the high byte, and jump to
        bra     ll51_zstore        ; ll51_zstore to store them

ll51_zzero:

        txa                        ; |z| is 0, so set A = 0 and Y = 0
        tay

ll51_zstore:

        sta     ll51_zlo+1         ; Store the low byte of the logarithm of |z|
        sty     ll51_zhi+1         ; as the operand of the ADC instruction at
                                   ; ll51_zlo, and the high byte as the operand
                                   ; of the ADC instruction at ll51_zhi

        ldx     #0                 ; Set X = 0, which will contain the offset of
                                   ; the vector to use in the calculation,
                                   ; increasing by 6 for each new vector

        ldy     #0                 ; Set Y = 0, which will contain the offset of
                                   ; the result bytes in XX12, increasing by 2
                                   ; for each new result

ll51_row:

                                   ; We now calculate the dot product of [x y z]
                                   ; with the vector at XX16+X. The comments
                                   ; below are for the first vector, sidev, as
                                   ; they are in the original; the second and
                                   ; third times round the loop, the vector is
                                   ; roofv and then nosev

        phy                        ; Store the offset of the result bytes on the
                                   ; stack, so we can use Y for the lookups in
                                   ; the log tables

        ldy     XX16,x             ; Set Y = |sidev_x|, and if it is 0, jump to
        beq     ll51_x0            ; ll51_x0 as the product is 0

        lda     logL,y             ; Set A to the low byte of the logarithm of
        clc                        ; |sidev_x|, and clear the C flag for the
                                   ; addition

ll51_xlo:

        adc     #0                 ; Add the low byte of the logarithm of |x|,
                                   ; which we stored as this instruction's
                                   ; operand above. We only need the carry from
                                   ; this addition

        lda     log,y              ; Set A to the high byte of the logarithm of
                                   ; |sidev_x|

ll51_xhi:

        adc     #0                 ; Add the high byte of the logarithm of |x|,
                                   ; which we stored as this instruction's
                                   ; operand above, and the carry from the low
                                   ; bytes

        bcs     ll51_xa            ; If the addition carried, jump to ll51_xa to
                                   ; look up the product in the antilog table

ll51_x0:

        lda     #0                 ; Set A = 0, as the product is 0, and jump to
        beq     ll51_xp            ; ll51_xp (this BEQ is effectively a JMP as A
                                   ; is always zero)

ll51_xa:

        tay                        ; Set A to the entry in the antilog table for
        lda     alogh,y            ; the sum, so A = |x| * |sidev_x| / 256

ll51_xp:

        sta     T                  ; Set T = |x| * |sidev_x|

        lda     XX15+1             ; Set S to the sign of x * sidev_x, which is
        eor     XX16+1,x           ; x_sign EOR sidev_x_sign
        sta     S

        ldy     XX16+2,x           ; Set Y = |sidev_y|, and if it is 0, jump to
        beq     ll51_y0            ; ll51_y0 as the product is 0

        lda     logL,y             ; Set A to the low byte of the logarithm of
        clc                        ; |sidev_y|, and clear the C flag for the
                                   ; addition

ll51_ylo:

        adc     #0                 ; Add the low byte of the logarithm of |y|,
                                   ; which we stored as this instruction's
                                   ; operand above

        lda     log,y              ; Set A to the high byte of the logarithm of
                                   ; |sidev_y|

ll51_yhi:

        adc     #0                 ; Add the high byte of the logarithm of |y|,
                                   ; which we stored as this instruction's
                                   ; operand above, and the carry from the low
                                   ; bytes

        bcs     ll51_ya            ; If the addition carried, jump to ll51_ya to
                                   ; look up the product in the antilog table

ll51_y0:

        lda     #0                 ; Set A = 0, as the product is 0, and jump to
        beq     ll51_yp            ; ll51_yp (this BEQ is effectively a JMP as A
                                   ; is always zero)

ll51_ya:

        tay                        ; Set A to the entry in the antilog table for
        lda     alogh,y            ; the sum, so A = |y| * |sidev_y| / 256

ll51_yp:

        sta     Q                  ; Set Q = |y| * |sidev_y|

        lda     T                  ; Set R = T = |x| * |sidev_x|
        sta     R

        lda     XX15+3             ; Set A to the sign of y * sidev_y, which is
        eor     XX16+3,x           ; y_sign EOR sidev_y_sign

        ll38_body                  ; Set (S T) = (S R) + (A Q) = x * sidev_x + y
        sta     T                  ; * sidev_y

        ldy     XX16+4,x           ; Set Y = |sidev_z|, and if it is 0, jump to
        beq     ll51_z0            ; ll51_z0 as the product is 0

        lda     logL,y             ; Set A to the low byte of the logarithm of
        clc                        ; |sidev_z|, and clear the C flag for the
                                   ; addition

ll51_zlo:

        adc     #0                 ; Add the low byte of the logarithm of |z|,
                                   ; which we stored as this instruction's
                                   ; operand above

        lda     log,y              ; Set A to the high byte of the logarithm of
                                   ; |sidev_z|

ll51_zhi:

        adc     #0                 ; Add the high byte of the logarithm of |z|,
                                   ; which we stored as this instruction's
                                   ; operand above, and the carry from the low
                                   ; bytes

        bcs     ll51_za            ; If the addition carried, jump to ll51_za to
                                   ; look up the product in the antilog table

ll51_z0:

        lda     #0                 ; Set A = 0, as the product is 0, and jump to
        beq     ll51_zp            ; ll51_zp (this BEQ is effectively a JMP as A
                                   ; is always zero)

ll51_za:

        tay                        ; Set A to the entry in the antilog table for
        lda     alogh,y            ; the sum, so A = |z| * |sidev_z| / 256

ll51_zp:

        sta     Q                  ; Set Q = |z| * |sidev_z|

        lda     T                  ; Set R = T = |x * sidev_x + y * sidev_y|
        sta     R

        lda     XX15+5             ; Set A to the sign of z * sidev_z, which is
        eor     XX16+5,x           ; z_sign EOR sidev_z_sign

        ll38_body                  ; Set (S A) = (S R) + (A Q) = x * sidev_x + y
                                   ; * sidev_y + z * sidev_z

        ply                        ; Fetch the offset of the result bytes from
                                   ; the stack into Y

        sta     XX12,y             ; Store the result (S A) in XX12+Y(1 0),
        lda     S                  ; starting with the low byte and then the
        sta     XX12+1,y           ; high byte

        iny                        ; Set Y = Y + 2 to point to the next result
        iny

        txa                        ; Set X = X + 6 to point to the next vector,
        clc                        ; leaving the new value in A as well
        adc     #6
        tax

        cmp     #17                ; If X >= 17, we have done all three vectors,
        bcs     ll51_done          ; so jump to ll51_done to return from the
                                   ; subroutine

        jmp     ll51_row           ; Loop back to ll51_row to calculate the dot
                                   ; product with the next vector

ll51_done:

        rts                        ; Return from the subroutine

.endmacro

; ******************************************************************************
;
;       Name: circ_logs_x16
;       Type: Macro
;   Category: Drawing circles
;    Summary: Fetch the logarithm of a circle's radius, for the two products
;             that give each point of the circle
;
; ------------------------------------------------------------------------------
;
; CIRCLE2 works out each point of a circle from two products: the radius in K
; times a sine, and the radius times a cosine. The original calls FMLTU2 for
; each of them, which multiplies by adding logarithms, and looks up the
; logarithm of the radius every time.
;
; The radius is the same for every point of a circle, so this macro, at the
; start of CIRCLE2, looks its logarithm up once. It stores the two bytes as the
; operands of the instructions that add them: the ADC instructions at
; circ_sin_lo and circ_sin_hi in the product with the sine, and at circ_cos_lo
; and circ_cos_hi in the product with the cosine (see circ_prod_x16).
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   K                   The radius of the circle
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   widget              The radius, which is where the original leaves it
;
; ******************************************************************************

.macro circ_logs_x16

        ldx     K                  ; Set X to the radius, and store it in
        stx     widget             ; widget, which is where the original leaves
                                   ; it: FMLTU stores its argument A in widget,
                                   ; and that is the radius for every product of
                                   ; a circle

        jsr     log_ay             ; Set (Y A) to the logarithm of the radius,
                                   ; or to 0 when the radius is 0

        sta     circ_sin_lo+1      ; Store the low byte of the logarithm as the
        sta     circ_cos_lo+1      ; operand of the ADC instruction at
                                   ; circ_sin_lo, and of the one at circ_cos_lo

        sty     circ_sin_hi+1      ; Store the high byte of the logarithm as the
        sty     circ_cos_hi+1      ; operand of the ADC instruction at
                                   ; circ_sin_hi, and of the one at circ_cos_hi

.endmacro

; ******************************************************************************
;
;       Name: circ_prod_x16
;       Type: Macro
;   Category: Drawing circles
;    Summary: Calculate A = K * sin(A)
;
; ------------------------------------------------------------------------------
;
; This is the work of FMLTU2, in line in CIRCLE2 at each of the two places that
; called it. It calculates the following:
;
;   A = K * sin(A)
;
; by adding the logarithm of the sine to the logarithm of the radius, as FMLTU
; does. The logarithm of the radius is the operand of the two ADC instructions,
; where circ_logs_x16 stored it at the start of the circle.
;
; The result, the values left in P and Q, and the C flag are those of FMLTU2.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The angle, in the range 0 to 63 for a whole circle
;
;   log_lo              The label to give the ADC instruction that adds the low
;                       byte of the logarithm of the radius
;
;   log_hi              The label to give the ADC instruction that adds the
;                       high byte
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The result
;
;   C flag              The C flag is set when the result comes from the
;                       antilog table, and clear when the sum of the logarithms
;                       is too small for it; for a sine of 0, it is as it was
;
;   P                   The angle reduced to the range 0 to 31
;
;   Q                   The sine of the angle, times 256
;
; ******************************************************************************

.macro circ_prod_x16 log_lo, log_hi

        .local  circ_log, circ_done

        and     #%00011111         ; Restrict A to bits 0-4, so it is in the
        tax                        ; range 0 to 31, and copy it to X as the
                                   ; index into the sine table

        stx     P                  ; Store the index in P, which is where the
                                   ; original leaves it: FMLTU stores X in P

        lda     SNE,x              ; Set Q = sin(X) * 256, and if it is 0, jump
        sta     Q                  ; to circ_done with a result of 0 in A and
        beq     circ_done          ; the C flag as it is, which is what FMLTU
                                   ; returns when Q is 0

        tax                        ; Copy the sine to X, as the index into the
                                   ; logarithm tables

        clc                        ; Set A to the low byte of the logarithm of
        lda     logL,x             ; the sine, ready to add to the low byte of
                                   ; the logarithm of the radius

log_lo:

        adc     #0                 ; Add the low byte of the logarithm of the
                                   ; radius, which is this instruction's
                                   ; operand. It is the carry from this addition
                                   ; that we need

        lda     log,x              ; Set A to the high byte of the logarithm of
                                   ; the sine

log_hi:

        adc     #0                 ; Add the high byte of the logarithm of the
                                   ; radius, which is this instruction's
                                   ; operand, and the carry from the low bytes

        bcs     circ_log           ; If the addition carried, the sum of the
                                   ; logarithms is 256 or more, so jump to
                                   ; circ_log to look up the result

        lda     #0                 ; The sum of the logarithms is under 256,
        beq     circ_done          ; which is a product of less than 1, so jump
                                   ; to circ_done with a result of 0 and the C
                                   ; flag clear, as from FMLTU

circ_log:

        tay                        ; Set A to the result from the antilog table,
        lda     alogh,y            ; where the entry to look up is the sum of
                                   ; the high bytes. The C flag is set, as it is
                                   ; when FMLTU returns a result from the table

circ_done:

.endmacro

; ******************************************************************************
;
;       Name: pls_logs_x16
;       Type: Macro
;   Category: Drawing planets
;    Summary: Fetch the logarithms of an ellipse's two axes, for the four
;             products that give each point of the ellipse
;
; ------------------------------------------------------------------------------
;
; PLS22 works out each point of an ellipse from four products: the x and y
; parts of one axis, |v_x| and |v_y|, times a sine, and the x and y parts of
; the other, |u_x| and |u_y|, times a cosine. The original calls FMLTU for each
; of them, which multiplies by adding logarithms, and looks up the logarithm of
; the axis's part every time.
;
; The four parts are the same for every point of an ellipse, so this macro, at
; the start of PLS22, looks up the logarithm of each once. It stores the two
; bytes of each as the operands of the instructions that add them, which are
; the ADC instructions in the two expansions of pls_pair_x16:
;
;   * pls_vx_lo and pls_vx_hi for |v_x|, in K2+2
;
;   * pls_vy_lo and pls_vy_hi for |v_y|, in K2+3
;
;   * pls_uy_lo and pls_uy_hi for |u_y|, in K2+1
;
;   * pls_ux_lo and pls_ux_hi for |u_x|, in K2
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   K2(3 2 1 0)         The four parts of the two axes, as above
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   widget              |u_x|, which is where the original leaves it
;
; ******************************************************************************

.macro pls_logs_x16

        ldx     K2+2               ; Fetch the logarithm of |v_x| into (Y A), or
        jsr     log_ay             ; 0 when |v_x| is 0, and store its low and
        sta     pls_vx_lo+1        ; high bytes as the operands of the ADC
        sty     pls_vx_hi+1        ; instructions at pls_vx_lo and pls_vx_hi

        ldx     K2+3               ; Fetch the logarithm of |v_y| in the same
        jsr     log_ay             ; way, and store it as the operands of the
        sta     pls_vy_lo+1        ; ADC instructions at pls_vy_lo and pls_vy_hi
        sty     pls_vy_hi+1

        ldx     K2+1               ; Fetch the logarithm of |u_y| in the same
        jsr     log_ay             ; way, and store it as the operands of the
        sta     pls_uy_lo+1        ; ADC instructions at pls_uy_lo and pls_uy_hi
        sty     pls_uy_hi+1

        ldx     K2                 ; Fetch the logarithm of |u_x| in the same
        jsr     log_ay             ; way, and store it as the operands of the
        sta     pls_ux_lo+1        ; ADC instructions at pls_ux_lo and pls_ux_hi
        sty     pls_ux_hi+1

        stx     widget             ; Store |u_x| in widget, which is where the
                                   ; original leaves it: FMLTU stores its
                                   ; argument A in widget, and |u_x| is the
                                   ; argument of the last of the four calls for
                                   ; each point

.endmacro

; ******************************************************************************
;
;       Name: pls_pair_x16
;       Type: Macro
;   Category: Drawing planets
;    Summary: Calculate two products of a sine or a cosine, for a point of an
;             ellipse
;
; ------------------------------------------------------------------------------
;
; This is the work of two calls of FMLTU in PLS22, in line where they were. With
; the sine or cosine in Q, it calculates the following:
;
;   dest1 = first number * Q / 256
;
;   dest2 = second number * Q / 256
;
; by adding the logarithm of Q to the logarithm of each number, as FMLTU does.
; The logarithms of the two numbers are the operands of the ADC instructions,
; where pls_logs_x16 stored them at the start of the ellipse.
;
; The two results and the C flag are those of the two calls of FMLTU. PLS22
; adds the C flag from the pair of products with the cosine into the sum that
; gives the sign of the cosine, so the flag is kept exact for every case,
; including the cases where FMLTU returns without changing it.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The sine or cosine, which the caller has just stored in
;                       Q
;
;   dest1               Where to store the first product
;
;   lo1, hi1            The labels to give the two ADC instructions that add
;                       the logarithm of the first number
;
;   dest2               Where to store the second product
;
;   lo2, hi2            The labels to give the two ADC instructions that add
;                       the logarithm of the second number
;
;   guard2              For the pair with the cosine, the second number, which
;                       is tested for 0 so that the C flag stays as the first
;                       product left it, as FMLTU leaves it for a number of 0.
;                       Blank for the pair with the sine, whose C flag PLS22
;                       sets afresh
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The second product
;
;   C flag              As FMLTU returns it from the second of the two calls
;
; ******************************************************************************

.macro pls_pair_x16 dest1, lo1, hi1, dest2, lo2, hi2, guard2

        .local  pls_go, pls_log1, pls_put1, pls_log2, pls_put2

        tax                        ; Copy the sine or cosine to X, as the index
        bne     pls_go             ; into the logarithm tables. If it is non-
                                   ; zero, jump to pls_go to work out the two
                                   ; products

        sta     dest1              ; The sine or cosine is 0, so both products
        beq     pls_put2           ; are 0, and FMLTU returns them with the C
                                   ; flag as it is. Store 0 as the first
                                   ; product, and jump to pls_put2 to store it
                                   ; as the second

pls_go:

        clc                        ; Set A to the low byte of the logarithm of
        lda     logL,x             ; the sine or cosine, ready to add to the low
                                   ; byte of the logarithm of the first number

lo1:

        adc     #0                 ; Add the low byte of the logarithm of the
                                   ; first number, which is this instruction's
                                   ; operand. It is the carry from this addition
                                   ; that we need

        lda     log,x              ; Set A to the high byte of the logarithm of
                                   ; the sine or cosine

hi1:

        adc     #0                 ; Add the high byte of the logarithm of the
                                   ; first number, which is this instruction's
                                   ; operand, and the carry from the low bytes

        bcs     pls_log1           ; If the addition carried, the sum of the
                                   ; logarithms is 256 or more, so jump to
                                   ; pls_log1 to look up the product

        lda     #0                 ; The sum of the logarithms is under 256,
        beq     pls_put1           ; which is a product of less than 1, so jump
                                   ; to pls_put1 with a product of 0 and the C
                                   ; flag clear, as from FMLTU

pls_log1:

        tay                        ; Set A to the product from the antilog
        lda     alogh,y            ; table, where the entry to look up is the
                                   ; sum of the high bytes. The C flag is set,
                                   ; as it is when FMLTU returns a product from
                                   ; the table

pls_put1:

        sta     dest1              ; Store the first product

.ifnblank guard2

        lda     guard2             ; If the second number is 0, the product is 0
        beq     pls_put2           ; and the C flag stays as the first product
                                   ; left it, so jump to pls_put2 to store a
                                   ; product of 0

.endif

        clc                        ; Set A to the low byte of the logarithm of
        lda     logL,x             ; the sine or cosine, ready to add to the low
                                   ; byte of the logarithm of the second number

lo2:

        adc     #0                 ; Add the low byte of the logarithm of the
                                   ; second number, which is this instruction's
                                   ; operand

        lda     log,x              ; Set A to the high byte of the logarithm of
                                   ; the sine or cosine

hi2:

        adc     #0                 ; Add the high byte of the logarithm of the
                                   ; second number, which is this instruction's
                                   ; operand, and the carry from the low bytes

        bcs     pls_log2           ; If the addition carried, jump to pls_log2
                                   ; to look up the product

        lda     #0                 ; The sum of the logarithms is under 256, so
        beq     pls_put2           ; jump to pls_put2 with a product of 0 and
                                   ; the C flag clear

pls_log2:

        tay                        ; Set A to the product from the antilog
        lda     alogh,y            ; table, with the C flag set

pls_put2:

        sta     dest2              ; Store the second product

.endmacro

; ******************************************************************************
;
;       Name: other_order_x16
;       Type: Macro
;   Category: Moving
;    Summary: On every other pass of the main loop, turn an object's position
;             with the sums in the opposite order
;
; ------------------------------------------------------------------------------
;
; This stands in front of the four sums that turn an object around us, in MV40
; for the planet and the sun, and in part 5 of MVEIT for the ships and the
; station. The original does the sums in the same order on every pass, which
; moves everything away from us when we roll and pitch together. Each of the two
; has a mirror in x16-move.asm, which does its sums in the opposite order. See
; the deep dive there for the reason.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   mirror              The routine that does the sums in the opposite order
;
;   done                The label after the sums, where the original carries on
;
; ******************************************************************************

.macro other_order_x16 mirror, done

.local same

        lda     MCNT               ; If bit 0 of the main loop counter is clear,
        lsr     a                  ; jump to same to do the sums as the original
        bcc     same               ; does

        jsr     mirror             ; Otherwise do them in the opposite order and
        jmp     done               ; jump past the original's

same:

.endmacro

; ******************************************************************************
;
;       Name: spin_x16
;       Type: Macro
;   Category: Moving
;    Summary: Turn a planet about its own axes by a small angle
;
; ------------------------------------------------------------------------------
;
; This stands at the end of MV40, which moves the planet and the sun, in the
; place of its jump back into MVEIT at MV45, and it ends with that jump.
;
; A planet turns on every pass of the main loop. The original does this in part
; 8 of MVEIT, through the pitch and roll counters that SOS1 sets to 127: MVS5
; turns the planet by 1/16 of a radian in pitch and by the same in roll, which
; is the angle that turns every ship.
;
; Here the planet has an angle of its own, 1/64 of a radian in pitch and the
; same in roll, so it turns at a quarter of that rate. We set the planet's two
; counters to 0, so that part 8 passes over it, and do the two rotations
; ourselves.
;
; A pitch rotates the roof and nose vectors, and a roll rotates the roof and
; side vectors. Each is done on the x, y and z components of the two vectors in
; turn, so there are six rotations of a pair of numbers, and each of these is
; two half steps. For a component of the roof and nose vectors they are:
;
;   nose = nose - roof / 64
;
;   roof = roof + nose / 64
;
; where the second half step uses the nose that the first has just changed, and
; for the roof and side vectors they are the same with side for nose. That
; makes 12 half steps, and spin_tab lists them.
;
; The numbers are sign-magnitude, with a magnitude of 15 bits, so a 64th of one
; is its magnitude shifted right by 6 places, which is 9 bits. We shift the two
; bytes left by 2 places to get it: the sign leaves the high byte on the first
; shift and bit 8 of the result on the second, and bits 0 to 7 of the result
; are then in the high byte.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   INWK                The data block of the planet or the sun
;
;   TYPE                The type: 128 or 130 for a planet, 129 for the sun
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   INWK+9 to INWK+26   A planet's three orientation vectors, turned
;
;   INWK+29, INWK+30    A planet's roll and pitch counters, set to 0
;
; ******************************************************************************

.macro spin_x16

spin0:

        lda     TYPE               ; If this is the sun, jump to spin3 to go
        lsr     a                  ; back to MVEIT, as the sun has no rotation
        bcs     spin3              ; of its own. The sun is type 129, and the
                                   ; two types of planet are 128 and 130, so
                                   ; bit 0 of the type tells them apart

        stz     INWK+29            ; Set the planet's roll and pitch counters
        stz     INWK+30            ; to 0, so that part 8 of MVEIT, which turns
                                   ; a ship by its counters, leaves the planet
                                   ; to us

        ldx     #11                ; There are 12 half steps, so set a counter
                                   ; in X to count them down from 11

spin1:

        stx     Q                  ; Store the counter in Q, as we need X below

        txa                        ; Set RAT2 to bit 0 of the counter, moved
        lsr     a                  ; into bit 7. This is the sign of the half
        lda     #0                 ; step: an odd half step subtracts, and an
        ror     a                  ; even one adds
        sta     RAT2

        txa                        ; The two half steps of a rotation are next
        eor     #1                 ; to each other in spin_tab, and each one
        tax                        ; changes the number that the other takes
        ldy     spin_tab,x         ; its 64th from. So flip bit 0 of the
                                   ; counter to get the other half step's
                                   ; entry, and set Y to it: the offset in INWK
                                   ; of the number that we change

        ldx     Q                  ; Set X to this half step's own entry: the
        lda     spin_tab,x         ; offset in INWK of the number that we take
        tax                        ; a 64th of

        lda     INWK,y             ; Set (S R) to the number that we change
        sta     R
        lda     INWK+1,y
        sta     S

        lda     INWK,x             ; Set (A P) to the number that we take a
        sta     P                  ; 64th of
        lda     INWK+1,x

        asl     P                  ; Shift (A P) left by one place, which moves
        rol     a                  ; the sign of the number into the C flag

        php                        ; Store the flags on the stack, to keep the
                                   ; sign

        asl     P                  ; Shift (A P) left by one more place. The
        rol     a                  ; magnitude has now moved left by 2 places,
                                   ; so A has bits 0 to 7 of the magnitude
                                   ; divided by 64, and the C flag has bit 8

        sta     P                  ; Set (A P) to the magnitude divided by 64:
        lda     #0                 ; P gets bits 0 to 7, and A gets bit 8 from
        rol     a                  ; the C flag

        plp                        ; Fetch the sign of the number from the
        bcc     spin2              ; stack into the C flag, and if it is
        ora     #%10000000         ; negative, set bit 7 of A, so (A P) is the
                                   ; number divided by 64, with its sign

spin2:

        eor     RAT2               ; Flip the sign of (A P) if this is an odd
                                   ; half step, which subtracts

        jsr     ADD                ; Set (A X) = (A P) + (S R)
                                   ;
                                   ; which is the number that we change, plus
                                   ; or minus a 64th of the other one

        sta     INWK+1,y           ; Store the result in the number that we
        stx     INWK,y             ; change

        ldx     Q                  ; Fetch the counter, and loop back for the
        dex                        ; next half step until we have done all 12
        bpl     spin1

spin3:

        jmp     MV45               ; Jump back into MVEIT at MV45, which is the
                                   ; jump that MV40 ends with, to apply the
                                   ; other movements

spin_tab:

        .byte   25                 ; Roll, z-axis:  roofv_z += sidev_z / 64
        .byte   19                 ;                sidev_z -= roofv_z / 64
        .byte   23                 ; Roll, y-axis:  roofv_y += sidev_y / 64
        .byte   17                 ;                sidev_y -= roofv_y / 64
        .byte   21                 ; Roll, x-axis:  roofv_x += sidev_x / 64
        .byte   15                 ;                sidev_x -= roofv_x / 64
        .byte   13                 ; Pitch, z-axis: roofv_z += nosev_z / 64
        .byte   19                 ;                nosev_z -= roofv_z / 64
        .byte   11                 ; Pitch, y-axis: roofv_y += nosev_y / 64
        .byte   17                 ;                nosev_y -= roofv_y / 64
        .byte   9                  ; Pitch, x-axis: roofv_x += nosev_x / 64
        .byte   15                 ;                nosev_x -= roofv_x / 64

.endmacro

.endif
