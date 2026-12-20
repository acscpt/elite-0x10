; ******************************************************************************
;
; COMMANDER X16 ELITE: BANKED MEMORY
;
; x16-bank.asm
;
; ------------------------------------------------------------------------------
;
; The X16 has an 8K window at $A000-$BFFF onto its banked RAM, and the bank that
; appears in the window is chosen by writing its number to RAM_BANK ($00). The
; game keeps BANK_BLUEPRINTS mapped, as it holds the ship blueprints that the
; ship-drawing code reads all the time in flight. This is the resting bank.
; Everything else that lives in a bank, such as the token tables, the docked
; screens and the hyperspace jump, is mapped in only while it runs, and the bank
; that was mapped before is put back when it has finished. That pair of switches
; is a bracket.
;
; This module holds the brackets:
;
;   * The bank stack, with a push routine for each bank and the pop that closes
;     any bracket (bank_push and tok_pop)
;
;   * bank_call, a shared bracket that calls a routine in a bank from a stub of
;     six bytes
;
;   * The shims that some of the game's own routines are routed through, which
;     map a bank or set a colour around them (tok_shim for the three token
;     printers, pause_bank_shim and circle2_shim), and the reset of the banks at
;     the top of the main loop (frce_reset_shim)
;
; ------------------------------------------------------------------------------
;
; Deep dive: The bank stack
; -------------------------
; Brackets nest. A docked screen in BANK_DOCKED prints its text with the token
; printers, which open a bracket for TOKEN_BANK inside the screen's bracket. So
; each push saves the bank it replaces on a stack, and each pop maps the bank on
; the top of the stack back in. A token that prints other tokens doesn't open a
; bracket for each of them, as they find the token bank mapped already (see
; tok_shim).
;
; The stack is the eight bytes at bank_stack, not the CPU stack. That lets every
; bracket share the same push and pop routines, as a subroutine can't leave a
; byte on the CPU stack for its caller to pull later (its own return address is
; in the way). It leaves the CPU stack holding only what the original code put
; there. And a bracket that is never closed can be tidied away by setting
; bank_sp to zero (see frce_reset_shim).
;
; Nothing checks the stack for overflow, so brackets must not nest more than
; eight deep. Nothing in the interrupt handler uses the stack.
;
; ------------------------------------------------------------------------------
;
; Deep dive: Wrapping a routine
; -----------------------------
; Some of the game's routines need a bank mapped, or a colour set, every time
; they run. Rather than change every call, the routine itself is wrapped. In the
; game's source, the routine's label (DETOK, for example) is followed by a JMP
; to its shim in this module, and the original code follows under the same name
; with _body added (DETOK_body). Every way into the routine, by JSR, by a JMP
; tail call, by a branch or by falling into it from the code above, runs the
; shim, which sets things up, calls the body, and puts things back, or goes
; straight to the body when there is nothing to set up (see tok_shim).
;
; Only a true entry point can be wrapped. DTEN is a label inside DETOK, which
; DETOK falls into after pushing A, Y and V(1 0) on the CPU stack for DTEX to
; pull at the end. A shim at DTEN would put its own return address on top of
; them, and DTEX would pull the wrong bytes. DTEN is reached only by falling in
; from DETOK and by a branch from DETOK3, which pushes the same bytes first, and
; both of those are wrapped, so DTEN always runs with the token bank mapped.
;
; ******************************************************************************

.include "x16-defs.inc"
.include "x16-mem.inc"         ; the bank numbers

.import DETOK_body, DETOK3_body, ex_body
.import CIRCLE2_body
.import PAUSE_body             ; the token-22 rotating-ship display
.import FRCE_body              ; the main loop's entry for a forced key
.import col_force              ; x16-draw: the forced line colour
.importzp QQ11

.export bank_init, detok_shim, detok3_shim, ex_shim, circle2_shim
.export frce_reset_shim
.export pause_bank_shim
.export dio_push, tok_pop, scr_push, dock_push, hyp_push, hang_push, blu_push, laun_push
.export bank_call

; ******************************************************************************
;
;       Name: Bank workspace
;       Type: Workspace
;   Category: Banking
;    Summary: The bank stack, and the variables of the shared bracket and the
;             circle shim
;
; ------------------------------------------------------------------------------
;
; Main memory is not zeroed at boot, so bank_init clears bank_sp before anything
; can use the stack. The other variables are always written before they are
; read.
;
; ******************************************************************************

.segment "BSS"

bank_stack: .res 8                 ; The bank stack, which holds the bank that
                                   ; was mapped when each open bracket began,
                                   ; oldest first

bank_sp:    .res 1                 ; The bank stack pointer, which is the number
                                   ; of open brackets, and so the slot that the
                                   ; next push will use

bc_a:       .res 1                 ; bank_call's copy of A, which holds the
                                   ; caller's A on the way in and the target's A
                                   ; on the way out

bc_x:       .res 1                 ; bank_call's copy of X, which holds the
                                   ; caller's X on the way in and the target's X
                                   ; on the way out

bc_y:       .res 1                 ; bank_call's copy of the caller's Y

bc_arg:     .res 3                 ; bank_call's copy of the three bytes after
                                   ; the stub's JSR: the address of the routine
                                   ; to call, then its bank

cf_save:    .res 1                 ; circle2_shim's copy of col_force, so the
                                   ; colour that was being forced can be put
                                   ; back after the circle

.segment "CODE"

; ******************************************************************************
;
;       Name: bank_init
;       Type: Subroutine
;   Category: Banking
;    Summary: Empty the bank stack at boot
;
; ------------------------------------------------------------------------------
;
; This is called once at boot, before any bracket can open, as main memory holds
; random values at power-on. It is part of the boot code, which runs once from
; BOOT_BANK.
;
; ******************************************************************************

.pushseg
.segment "BOOT"                    ; Assemble this routine into the boot code

bank_init:

        stz     bank_sp            ; Set bank_sp = 0 to empty the bank stack

        rts                        ; Return from the subroutine

.popseg

; ******************************************************************************
;
;       Name: bank_push
;       Type: Subroutine
;   Category: Banking
;    Summary: Save the bank that is mapped on the bank stack, and map another
;             one
;
; ------------------------------------------------------------------------------
;
; This opens a bracket. Each of the entry points below sets A to its bank and
; joins bank_push, which saves the bank that is mapped now on the bank stack and
; maps the new one. The bracket is closed by tok_pop, which maps the saved bank
; back in.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The bank to map (bank_push only)
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The bank that is now mapped, with the N and Z flags set
;                       from it
;
;   X                   The slot in the bank stack that holds the saved bank
;
;   Y                   Y is preserved
;
;   C flag              The C flag is preserved
;
;   V flag              The V flag is preserved
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   tok_push            Map TOKEN_BANK, the token tables
;
;   dio_push            Map BANK_DISKIO, the disc commands
;
;   hyp_push            Map BANK_HYPER, the hyperspace jump and its sound
;
;   hang_push           Map BANK_HANGAR, the hangar and the docking arrival
;
;   laun_push           Map BANK_LAUNCH, the launch sequence
;
;   scr_push            Map BANK_SCREENS, the screens that can be reached in
;                       flight
;
;   blu_push            Map BANK_BLUEPRINTS, the ship blueprints, for code that
;                       draws ships inside a bracket for another bank
;
;   dock_push           Map BANK_DOCKED, the code that only runs when we are
;                       docked
;
; ******************************************************************************

tok_push:

        lda     #TOKEN_BANK        ; Set A = TOKEN_BANK and jump to bank_push to
        bra     bank_push          ; map it

dio_push:

        lda     #BANK_DISKIO       ; Set A = BANK_DISKIO and jump to bank_push
        bra     bank_push          ; to map it

hyp_push:

        lda     #BANK_HYPER        ; Set A = BANK_HYPER and jump to bank_push to
        bra     bank_push          ; map it

hang_push:

        lda     #BANK_HANGAR       ; Set A = BANK_HANGAR and jump to bank_push
        bra     bank_push          ; to map it

laun_push:

        lda     #BANK_LAUNCH       ; Set A = BANK_LAUNCH and jump to bank_push
        bra     bank_push          ; to map it

scr_push:

        lda     #BANK_SCREENS      ; Set A = BANK_SCREENS and jump to bank_push
        bra     bank_push          ; to map it

blu_push:

        lda     #BANK_BLUEPRINTS   ; Set A = BANK_BLUEPRINTS and jump to
        bra     bank_push          ; bank_push to map it

dock_push:

        lda     #BANK_DOCKED       ; Set A = BANK_DOCKED and fall through into
                                   ; bank_push to map it

bank_push:

        pha                        ; Store the bank to map on the stack, so we
                                   ; can retrieve it below

        lda     RAM_BANK           ; Store the bank that is mapped now in the
        ldx     bank_sp            ; next free slot of the bank stack, leaving
        sta     bank_stack,x       ; the slot number in X

        inc     bank_sp            ; Increment the stack pointer to point to the
                                   ; next free slot

        pla                        ; Retrieve the bank to map and map it, which
        sta     RAM_BANK           ; leaves the N and Z flags set from its
                                   ; number

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: tok_pop
;       Type: Subroutine
;   Category: Banking
;    Summary: Map back the bank that the last push saved, to close a bracket
;
; ------------------------------------------------------------------------------
;
; This closes the bracket that was opened by any of the pushes in bank_push, not
; only tok_push.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The bank that is now mapped, with the N and Z flags set
;                       from it
;
;   X                   The slot in the bank stack that held it
;
;   Y                   Y is preserved
;
;   C flag              The C flag is preserved
;
;   V flag              The V flag is preserved
;
; ******************************************************************************

tok_pop:

        dec     bank_sp            ; Decrement the stack pointer to point to the
                                   ; slot that the last push used

        ldx     bank_sp            ; Map the bank that the last push saved in
        lda     bank_stack,x       ; that slot
        sta     RAM_BANK

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: bank_call
;       Type: Subroutine
;   Category: Banking
;    Summary: Call a routine in a bank from a six-byte stub, and map the
;             caller's bank back afterwards
;
; ------------------------------------------------------------------------------
;
; A stub for a routine in a bank is a JSR to this routine, followed by three
; bytes that give the routine's address and its bank:
;
;         jsr     bank_call
;         .word   target
;         .byte   bank
;
; The stub is called with a JSR, as the routine itself would be. bank_call reads
; the three bytes, pushes the caller's bank and maps the target's, calls the
; target with the caller's A, X and Y, closes the bracket, and returns to the
; stub's caller with the target's A, X and Y. So the stub behaves like the
; routine it stands in for.
;
; The stub's JSR leaves the address of its own last byte on the stack, just
; before the three bytes. We pull that address to read the bytes, and we don't
; push it back. That leaves the return address that the stub's caller pushed on
; top of the stack, so our final RTS returns straight to the stub's caller and
; the three bytes are never run as code. A stub must therefore be called with a
; JSR, as there is no instruction after its three bytes to return to.
;
; The three bytes are read by an LDA $FFFF,Y instruction whose address we modify
; to point into the stub, which needs no pointer in zero page.
;
; Calls can nest, as a target can call another stub. That works because we are
; finished with the modified instruction and with bc_arg before the target is
; called, and we only use bc_a and bc_x again after it has returned. Nothing in
; the interrupt handler calls this routine.
;
; The bracket adds about 200 cycles to a call.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A, X, Y             Passed to the target, along with the C and V flags
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A, X, Y             As the target returned them
;
;   N, Z flags          Set from A
;
;   C, V flags          As the target returned them
;
; ******************************************************************************

bank_call:

        sta     bc_a               ; Store the caller's A, X and Y in bc_a, bc_x
        stx     bc_x               ; and bc_y, so we can pass them to the target
        sty     bc_y

        pla                        ; Pull the stub's return address off the
        sta     bc_ld+1            ; stack and store it as the address in the
        pla                        ; LDA at bc_ld. This is the address of the
        sta     bc_ld+2            ; last byte of the stub's JSR, so the three
                                   ; bytes after the JSR are at offsets 1 to 3
                                   ; from it. We don't push it back, so our
                                   ; final RTS returns to the stub's caller

        ldy     #3                 ; We now copy the three bytes into bc_arg,
                                   ; last first, so set a counter in Y to count
                                   ; them

bc_ld:

        lda     $FFFF,y            ; Copy the byte at offset Y from the JSR's
        sta     bc_arg-1,y         ; last byte into bc_arg+Y-1, so bc_arg(1 0)
                                   ; ends up with the target's address and
                                   ; bc_arg+2 with its bank (the $FFFF is
                                   ; modified above to the address of the JSR's
                                   ; last byte)

        dey                        ; Decrement the counter and loop back until
        bne     bc_ld              ; we have copied all three bytes

        lda     bc_arg+2           ; Push the caller's bank and map the target's
        jsr     bank_push          ; bank

        lda     #>(bc_ret-1)       ; Push the address of bc_ret, less one, on
        pha                        ; the stack, so when the target returns with
        lda     #<(bc_ret-1)       ; an RTS, it returns to bc_ret
        pha

        ldy     bc_y               ; Restore the caller's A, X and Y
        ldx     bc_x
        lda     bc_a

        jmp     (bc_arg)           ; Jump to the target, which returns to bc_ret

bc_ret:

        sta     bc_a               ; Store the target's A and X, as tok_pop
        stx     bc_x               ; corrupts them (it leaves Y alone)

        jsr     tok_pop            ; Map the caller's bank back

        ldx     bc_x               ; Restore the target's X and A, which sets
        lda     bc_a               ; the N and Z flags from A

        rts                        ; Return from the subroutine, which returns
                                   ; to the stub's caller

; ******************************************************************************
;
;       Name: bank_reset
;       Type: Subroutine
;   Category: Banking
;    Summary: Empty the bank stack and map the resting bank
;
; ******************************************************************************

bank_reset:

        stz     bank_sp            ; Set bank_sp = 0 to empty the bank stack

        lda     #BANK_BLUEPRINTS   ; Map the resting bank, BANK_BLUEPRINTS
        sta     RAM_BANK

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: frce_reset_shim
;       Type: Subroutine
;   Category: Main loop
;    Summary: Empty the bank stack and map the resting bank, then enter the
;             main loop at FRCE
;
; ------------------------------------------------------------------------------
;
; The game's FRCE label, the entry into the main loop that takes a key in A as
; if it had just been pressed, jumps here, and the original code follows as
; FRCE_body.
;
; Code that has finished with a docked screen, such as a mission briefing or the
; market, leaves by jumping to FRCE, often through BAY. When that code is in a
; bank, that jump is made from inside the bracket that mapped the bank, so the
; bracket is never closed: its saved bank stays on the bank stack and the
; screen's bank stays mapped. Nothing that is bracketed can still be running
; when the main loop starts again, so we empty the bank stack and map the
; resting bank here, which tidies up after every screen that leaves this way.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The key to process, which is passed on to FRCE_body
;
; ******************************************************************************

frce_reset_shim:

        pha                        ; Store the key on the stack, as bank_reset
                                   ; corrupts A

        jsr     bank_reset         ; Empty the bank stack and map the resting
                                   ; bank

        pla                        ; Retrieve the key and jump to FRCE_body to
        jmp     FRCE_body          ; process it in the main loop

; ******************************************************************************
;
;       Name: tok_shim
;       Type: Subroutine
;   Category: Text
;    Summary: Print a token with the token bank mapped, unless it is mapped
;             already (DETOK, DETOK3 and ex)
;
; ------------------------------------------------------------------------------
;
; The game's DETOK, DETOK3 and ex labels jump to detok_shim, detok3_shim and
; ex_shim, and the original routines follow as DETOK_body, DETOK3_body and
; ex_body. All three print from token tables in TOKEN_BANK: DETOK from TKN1,
; DETOK3 from RUTOK and ex from QQ18. Each entry puts the offset of its body in
; tok_bodies into X and runs tok_shim, which runs the body with the token bank
; mapped.
;
; If the token bank is already mapped, tok_shim jumps straight into the body and
; opens no bracket. That is the case whenever a token prints another token, as
; the outer token has the bank mapped. Tokens nest deeply: the descriptions of
; some systems nest at least eight tokens deep, so a bracket for each would
; overflow the bank stack. With the check, a token opens one bracket however
; deep it nests, and no caller needs to know which bank is mapped.
;
; X carries the choice of body. All three bodies start by copying the token from
; A into X, so none of them takes an argument in X. DETOK and DETOK3 return with
; A, Y and V(1 0) preserved, and their callers rely on that, so the bracket
; keeps A on the stack while it is opened and closed, and it doesn't touch Y or
; V(1 0).
;
; The 65C02 has no indirect JSR, so to call the body and come back for the pop,
; the bracket calls tok_go, which is a JMP through tok_bodies, and the body's
; RTS returns to the bracket. When there is no bracket, the same JMP goes
; straight to the body, and its RTS returns to our caller.
;
; The bracket is on ex rather than on TT27, the routine that calls it, as TT27
; also prints characters and two-letter tokens, and they don't need the bank.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The token to print
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   As the body returns it: preserved by DETOK and DETOK3,
;                       and zero from ex
;
;   Y                   Preserved by DETOK and DETOK3
;
;   V(1 0)              Preserved by DETOK and DETOK3
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   detok_shim          DETOK's entry: print the extended token in A from TKN1
;
;   detok3_shim         DETOK3's entry: print the extended token in A from RUTOK
;
;   ex_shim             ex's entry: print the recursive token in A from QQ18
;
; ******************************************************************************

detok_shim:

        ldx     #0                 ; Set X = 0 to select DETOK_body in
        bra     tok_shim           ; tok_bodies, and jump to tok_shim to print
                                   ; the token

detok3_shim:

        ldx     #2                 ; Set X = 2 to select DETOK3_body in
        bra     tok_shim           ; tok_bodies, and jump to tok_shim to print
                                   ; the token

ex_shim:

        ldx     #4                 ; Set X = 4 to select ex_body in tok_bodies,
                                   ; and fall through into tok_shim to print the
                                   ; token

tok_shim:

        pha                        ; Store the token number on the stack, so we
                                   ; can retrieve it below

        lda     RAM_BANK           ; If the token bank is not mapped, jump to
        cmp     #TOKEN_BANK        ; @bracket to map it around the body
        bne     @bracket

        pla                        ; The token bank is already mapped, so
        jmp     (tok_bodies,x)     ; retrieve the token number and jump straight
                                   ; to the body, which returns to our caller

@bracket:

        phx                        ; Store X on the stack, as tok_push corrupts
                                   ; it

        jsr     tok_push           ; Push the caller's bank and map the token
                                   ; bank

        plx                        ; Retrieve X, the offset of the body in
                                   ; tok_bodies

        pla                        ; Retrieve the token number and call the body
        jsr     tok_go             ; through tok_go to print it

        pha                        ; Store A on the stack, as tok_pop corrupts
                                   ; it

        jsr     tok_pop            ; Map the caller's bank back

        pla                        ; Retrieve A, so we return it as the body
                                   ; returned it

        rts                        ; Return from the subroutine

tok_go:

        jmp     (tok_bodies,x)     ; Jump to the body that X selects, which
                                   ; returns to the JSR above

; ******************************************************************************
;
;       Name: tok_bodies
;       Type: Variable
;   Category: Text
;    Summary: The addresses of the three token printers' bodies, for tok_shim
;
; ------------------------------------------------------------------------------
;
; tok_shim jumps through this table with JMP (tok_bodies,X), where X is 0, 2 or
; 4 as detok_shim, detok3_shim and ex_shim set it.
;
; ******************************************************************************

tok_bodies:

        .word   DETOK_body         ; X = 0, DETOK's body
        .word   DETOK3_body        ; X = 2, DETOK3's body
        .word   ex_body            ; X = 4, ex's body

; ******************************************************************************
;
;       Name: pause_bank_shim
;       Type: Subroutine
;   Category: Missions
;    Summary: Show the rotating ship of extended token 22 with the blueprints
;             bank mapped (PAUSE)
;
; ------------------------------------------------------------------------------
;
; The game's PAUSE label jumps here, and the original routine follows as
; PAUSE_body. PAUSE shows a ship turning on the screen until a key is pressed,
; and it is the routine for extended token 22 in the mission briefings. It runs
; from inside DETOK, which has the token bank mapped, but it draws a ship, which
; needs the blueprints, so we map BANK_BLUEPRINTS around it and then map the
; token bank back.
;
; PAUSE takes nothing in registers and returns nothing, and it is only reached
; by the JSR at DTM that calls the routine for an extended token, so we don't
; need to preserve anything here.
;
; PAUSE's key-release loop branches back to PAUSE_body, not to this shim, so a
; key that is held down opens one bracket, not one on each pass of the loop.
;
; ******************************************************************************

pause_bank_shim:

        jsr     blu_push           ; Push the caller's bank, which is the token
                                   ; bank, and map the blueprints bank

        jsr     PAUSE_body         ; Show the rotating ship until a key is
                                   ; pressed

        jmp     tok_pop            ; Map the token bank back, returning from the
                                   ; subroutine using a tail call

; ******************************************************************************
;
;       Name: circle2_shim
;       Type: Subroutine
;   Category: Drawing circles
;    Summary: Draw a circle, in the accent colour on the charts (CIRCLE2)
;
; ------------------------------------------------------------------------------
;
; The game's CIRCLE2 label jumps here, and the original routine follows as
; CIRCLE2_body. CIRCLE2 draws the planet's outline in flight, and the circle
; around the current system on both charts.
;
; The line drawing takes its colour from col_force when col_force is non-zero.
; On the charts we set it to palette entry 2, S_ACCENT, the light blue of the
; screens' headings, so the circle is drawn in that colour, where the Master
; draws it in red. In flight we leave col_force alone, as pl9_colour_shim sets
; it to the planet's colour for the whole of the planet, outline included.
;
; Either way, the caller's col_force is put back afterwards. One byte is enough
; to save it in, as CIRCLE2 never calls itself.
;
; Unlike the other shims, this one maps no bank. The sine table that CIRCLE2
; reads, SNE, is a copy in main memory.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   Passed on to CIRCLE2_body
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   As CIRCLE2_body returned it
;
;   C flag              As CIRCLE2_body returned it
;
; ******************************************************************************

circle2_shim:

        pha                        ; Store A on the stack, so we can pass it to
                                   ; CIRCLE2_body below

        lda     col_force          ; Save the caller's col_force in cf_save, so
        sta     cf_save            ; we can put it back afterwards

        lda     QQ11               ; If QQ11 = $40, this is the galactic chart,
        cmp     #$40               ; so jump to @acc to draw the circle in the
        beq     @acc               ; accent colour

        cmp     #$80               ; If QQ11 is not $80 either, this is not the
        bne     @noacc             ; short-range chart, so jump to @noacc to
                                   ; leave col_force alone

@acc:

        lda     #2                 ; This is a chart, so set col_force = 2 to
        sta     col_force          ; draw the circle in palette entry 2,
                                   ; S_ACCENT

@noacc:

        pla                        ; Retrieve A and call CIRCLE2_body to draw
        jsr     CIRCLE2_body       ; the circle

        pha                        ; Store CIRCLE2_body's A on the stack, so we
                                   ; can return it

        lda     cf_save            ; Put the caller's col_force back
        sta     col_force

        pla                        ; Retrieve CIRCLE2_body's A

        rts                        ; Return from the subroutine
