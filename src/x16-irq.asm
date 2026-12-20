; ******************************************************************************
;
; COMMANDER X16 ELITE: INTERRUPTS
;
; x16-irq.asm
;
; ------------------------------------------------------------------------------
;
; The BBC Master's interrupt handler, IRQ1, splits the screen in two. At the
; vertical sync it sets up the space view's screen mode and palette, and sets DL
; for the main loop to wait on, and a Timer 1 interrupt part-way down the screen
; switches to the dashboard's screen mode and palette.
;
; This module replaces it with a handler of our own, irq_x16, which the KERNAL's
; interrupt vector at $0314 points to. VERA raises two interrupts for it: the
; vertical blank, and a line interrupt at the top of the dashboard. The vertical
; blank sets DL, as the original does, runs the per-frame work of the other
; modules (the contracts' game clock, the sound effects, the voice and its
; alerts, the docking music and the remnant's drifting planet), and then scans
; the keyboard. The line interrupt is the raster split (see the deep dive
; below).
;
; We don't chain the KERNAL's own handler. That one also scans the mouse and the
; joysticks, ticks the jiffy clock, blinks the cursor and sets the keyboard
; LEDs, and the game uses none of them, so we call only the KERNAL's two
; keyboard routines, and no other KERNAL code runs in an interrupt.
;
; A debug build also measures when each interrupt is serviced, records where the
; late ones interrupted the program, and counts the frames for the FPS readout.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The raster split
; ---------------------------
; The original's Timer 1 interrupt switches the Video ULA to the dashboard's
; screen mode and loads the dashboard's palette. VERA has no screen modes to
; switch, but the split comes back for the palette: the space view's bitmap
; takes its colours from palette window 0, and the dashboard's from window 15,
; which holds the dashboard's own sixteen colours.
;
; In bitmap mode, VERA uses L0_HSCROLL_H as the layer's palette offset. The line
; interrupt writes $0F to it, so the rows below are drawn from window 15, and
; the vertical blank writes 0 back, so the next frame starts in window 0.
; Neither write touches VERA_CTRL, the address registers or the data ports, so
; the split keeps to the rule in the next deep dive.
;
; The interrupt fires at the start of the line it names, but the palette write
; lands part-way across that line, as it takes the interrupt's latency, the
; KERNAL's trampoline and the first few instructions of the handler to get
; there, about 50 to 70 of the line's 254 cycles. So DASH_IRQLINE names output
; line 366, the first line of the view's row 183, which is one row above the
; dashboard (each game row is two output lines). The tear lands on the view's
; last row instead of the dashboard's bright top edge, and as that row is almost
; always black, which is entry 0 in both windows, it only shows as a part-row
; dark tint under anything drawn on row 183. The line was chosen by eye against
; the dashboard art, so it depends on how long the handler takes to reach the
; write.
;
; The hyperspace jump shakes the screen, and x16-hyper moves the line down with
; the dashboard while it does.
;
; ------------------------------------------------------------------------------
;
; Deep dive: Interrupts and VERA's registers
; ------------------------------------------
; The drawing code programs VERA's registers and then streams pixels through the
; data ports (loinq_x16 in x16-draw, for example), and an interrupt can arrive
; anywhere in between. So nothing in the handler may change VERA_CTRL, ADDR0,
; ADDR1, the data ports or any register that DCSEL selects, unless it puts them
; back exactly as it found them. VERA_ISR and L0_HSCROLL_H are not selected by
; DCSEL, so the handler writes them directly.
;
; The sound effects, the voice and the music all write to VERA, and each of them
; saves and restores the registers it uses. The KERNAL's keyboard routines don't
; touch VERA at all.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The keyboard scan
; ----------------------------
; The KERNAL keeps its keyboard state in bank 0, at $A800-$A8FF, so the scan
; maps bank 0 and puts the caller's bank back afterwards. ps2data_fetch, reached
; through the KERNAL's EXTAPI dispatch, fetches the PS/2 bytes from the SMC, the
; X16's system management controller, and kbd_scan decodes them and passes each
; key through the KEYNUM vector at $032E to keynum_handler in x16-input, which
; keeps held_bitmap up to date for FILLKL and RDKEY.
;
; ps2data_fetch talks to the SMC over I2C, and with keys queued up it can take
; longer than a frame. If interrupts stayed disabled for that long, the next
; line interrupt would be late and the top rows of the dashboard would be drawn
; in the view's palette. So the handler does its time-critical work first (the
; acknowledgement, the palette and DL), and then enables interrupts for the
; scan, so the line interrupt can run in the middle of it. The line interrupt's
; fast path touches only A and L0_HSCROLL_H, and each interrupt saves the
; registers again through the KERNAL's trampoline. in_scan stops a vertical
; blank that arrives during a scan from starting another one.
;
; ******************************************************************************

.include "x16-defs.inc"
.include "build_opts.inc"          ; DEBUG, which is non-zero in a debug build,
                                   ; and so includes the telemetry

KERNAL_IRQ_VEC_LO = $0314          ; CINV, the KERNAL's interrupt vector, which
KERNAL_IRQ_VEC_HI = $0315          ; the KERNAL's trampoline jumps through with
                                   ; A, X and Y on the stack

VIA1_IER = $9F6E                   ; The interrupt-enable registers of the two
VIA2_IER = $9F7E                   ; 65C22 VIAs

EXTAPI               = $FEAB       ; The KERNAL's extended API dispatch, which
                                   ; runs the function whose number is in A
EXTAPI_PS2DATA_FETCH = $08         ; The number of ps2data_fetch in the extended
                                   ; API, which fetches the PS/2 bytes from the
                                   ; SMC
KBD_SCAN             = $FF9F       ; The KERNAL's keyboard scan, SCNKEY, which
                                   ; decodes the PS/2 bytes and passes each key
                                   ; through the KEYNUM vector

.importzp DL                       ; The vertical sync flag, which WSCAN zeroes
                                   ; and then waits for the vertical blank to
                                   ; set
.import snd_fx_tick                ; x16-sound: the sound effects, a frame at a
                                   ; time
.import voice_tick                 ; x16-sound: the voice, which tops up the PCM
                                   ; FIFO
.import voice_frame                ; x16-sound: the voice alerts, which watch
                                   ; the flight and start the phrases
.import con_vbl                    ; x16-contracts: the tick of the game clock
.import rem_vbl                    ; x16-missions: the remnant's drifting
                                   ; planet, called through rem_vbl_j
.export rem_vbl_j                  ; x16-missions: rem_arm turns the BIT at
                                   ; rem_vbl_j into a JSR
.import mus_vsync_tick             ; x16-zsm: a tick of the docking music, while
                                   ; the docking computer flies

DASH_IRQLINE = 366                 ; The output line of the line interrupt: the
                                   ; first line of the view's row 183, one row
                                   ; above the dashboard (see the deep dive on
                                   ; the raster split)

.export DASH_IRQLINE               ; x16-hyper moves the line down while the
.export irq_install                ; hyperspace jump shakes the screen
.export irq_single_source
.export frtick                     ; x16-draw: the frame governor's count of
.if DEBUG                          ; vertical blanks
.export vbl_count                  ; The telemetry that x16-draw shows
.export fps_accum, fps_latch

.endif

; ******************************************************************************
;
;       Name: Interrupt workspace
;       Type: Workspace
;   Category: Workspaces
;    Summary: The frame governor's count, the keyboard scan's guard, and the
;             telemetry of a debug build
;
; ------------------------------------------------------------------------------
;
; Main memory is not zeroed at boot, so irq_install zeroes these variables
; before the first interrupt. The ones inside the .if DEBUG blocks are only
; assembled in a debug build.
;
; ******************************************************************************

.segment "BSS"
.if DEBUG

vbl_count:  .res 2                 ; The number of vertical blanks since boot, a
                                   ; 16-bit count

vbl_sec:    .res 1                 ; The number of vertical blanks left before
                                   ; the next second of the FPS readout

fps_accum:  .res 1                 ; The number of frames presented so far in
                                   ; this second, which frame_flip in x16-draw
                                   ; counts

.endif

frtick:     .res 1                 ; The number of vertical blanks since the
                                   ; last frame was presented. The handler
                                   ; increments it, frame_flip in x16-draw
                                   ; zeroes it, and frame_present paces the
                                   ; frames on it. INC and STZ are single
                                   ; instructions, so neither can be caught half
                                   ; done by an interrupt

.if DEBUG

fps_latch:  .res 1                 ; The number of frames presented in the last
                                   ; full second, which the FPS readout shows

lat_max:    .res 1                 ; The latest scanline (its low byte) at which
                                   ; the line interrupt has been serviced

lat_pc:     .res 2                 ; The address at which the line interrupt in
                                   ; lat_max interrupted the program

.endif

in_scan:    .res 1                 ; Non-zero while the keyboard scan is
                                   ; running. The scan runs with interrupts
                                   ; enabled, and this stops another scan
                                   ; starting inside it

.if DEBUG

scan_t0:    .res 1                 ; The scanline (its low byte) at which the
                                   ; current keyboard scan started

scan_max:   .res 1                 ; The longest keyboard scan so far, in
                                   ; scanlines (modulo 256)

lat_last:   .res 1                 ; The scanline (its low byte) at which the
                                   ; last line interrupt was serviced

lat_cnt:    .res 1                 ; The number of late line-interrupt services,
                                   ; at scanline $70 or later (low byte)

lat_ix:     .res 1                 ; The offset in lat_ring of the next entry,
                                   ; which runs 0, 3, 6 and so on up to 21

lat_ring:   .res 24                ; The last eight late line-interrupt
                                   ; services, three bytes each: the scanline
                                   ; (low byte) and the address it interrupted
                                   ; (low byte first)

vsy_last:   .res 1                 ; The scanline (its low byte) at which the
                                   ; last vertical blank was serviced

vsy_cnt:    .res 1                 ; The number of late vertical-blank services,
                                   ; outside lines $1E0 to $1EF

vsy_line:   .res 1                 ; The scanline (its low byte) of the last
                                   ; late vertical-blank service

vsy_pc:     .res 2                 ; The address that the last late vertical
                                   ; blank interrupted. A vertical blank is late
                                   ; when something has had interrupts disabled,
                                   ; and the first interrupt to get through
                                   ; lands just after they are enabled again, so
                                   ; this is where that code is

telem_on:   .res 1                 ; Bit 7 is set when the FPS readout is on.
                                   ; Ctrl-T toggles it, in keynum_handler in
                                   ; x16-input, and it starts off

telem_shown: .res 1                ; Non-zero while the FPS readout is on the
                                   ; screen, so fps_show in x16-draw can blank
                                   ; it once when it is turned off

.export telem_on, telem_shown

.endif

.segment "CODE"

.pushseg
.segment "BOOT"

; ******************************************************************************
;
;       Name: irq_install
;       Type: Subroutine
;   Category: Drawing the screen
;    Summary: Point the KERNAL's interrupt vector at our handler and enable
;             VERA's two interrupts
;
; ------------------------------------------------------------------------------
;
; This takes the place of the original's SETINTS. It runs once, from
; boot_bank_run in x16-boot, after every KERNAL call that sets things up and
; after irq_single_source has disabled the VIAs' interrupts, so it lives in the
; boot bank.
;
; The store to VERA_IEN replaces the value the KERNAL leaves there rather than
; adding to it, so the vertical blank and the line interrupt are the only VERA
; interrupts enabled, and they are the two that irq_x16 acknowledges.
;
; ******************************************************************************

irq_install:

        sei                        ; Disable interrupts while we change the
                                   ; vector

.if DEBUG

        stz     vbl_count          ; Zero the telemetry, as main memory is not
        stz     vbl_count+1        ; zeroed at boot
        stz     fps_accum

.endif

        stz     frtick             ; Zero the frame governor's count of vertical
                                   ; blanks

.if DEBUG

        stz     fps_latch          ; Zero more of the telemetry
        stz     lat_max
        stz     lat_pc
        stz     lat_pc+1

.endif

        stz     in_scan            ; Zero the keyboard scan's guard, as no scan
                                   ; is running

.if DEBUG

        stz     scan_t0            ; Zero the rest of the telemetry, with the
        stz     scan_max           ; FPS readout off
        stz     lat_last
        stz     lat_cnt
        stz     lat_ix
        stz     vsy_last
        stz     vsy_cnt
        stz     vsy_line
        stz     vsy_pc
        stz     vsy_pc+1
        stz     telem_on
        stz     telem_shown

        lda     #60                ; Set vbl_sec to 60, the number of vertical
        sta     vbl_sec            ; blanks in the FPS readout's first second

.endif

        lda     #<irq_x16          ; Point the KERNAL's interrupt vector at
        sta     KERNAL_IRQ_VEC_LO  ; irq_x16
        lda     #>irq_x16
        sta     KERNAL_IRQ_VEC_HI

        lda     #<DASH_IRQLINE     ; Set the line interrupt's line to
        sta     VERA_IRQLINE_L     ; DASH_IRQLINE, starting with bits 0 to 7

        lda     #($01 | $02 | (>DASH_IRQLINE << 7))
                                   ; Enable the vertical blank (bit 0) and the
        sta     VERA_IEN           ; line interrupt (bit 1), and set bit 7,
                                   ; which is bit 8 of the line, all in one
                                   ; store that replaces the KERNAL's value

        cli                        ; Enable interrupts and return from the
        rts                        ; subroutine

; ******************************************************************************
;
;       Name: irq_single_source
;       Type: Subroutine
;   Category: Drawing the screen
;    Summary: Disable the interrupts of both VIAs, so VERA is the only source
;
; ------------------------------------------------------------------------------
;
; The KERNAL starts the two 65C22 VIAs with interrupts enabled, for the keyboard
; and the SD card. Our handler only acknowledges VERA's interrupts, so an
; enabled VIA would hold the IRQ line down, and the CPU would enter the handler
; over and over instead of once a frame. So we disable every VIA interrupt,
; which leaves VERA as the only source.
;
; This runs once, from boot_bank_run in x16-boot, after every KERNAL call that
; can enable the VIAs' interrupts again (screen_set_charset and mouse_config)
; and before irq_install enables ours, so a VIA interrupt can never be pending
; when the first keyboard scan enables interrupts. The KERNAL's keyboard
; routines never touch the VIAs, so the interrupts stay disabled.
;
; ******************************************************************************

irq_single_source:

        lda     #$7F               ; Write %01111111 to both interrupt-enable
        sta     VIA1_IER           ; registers. With bit 7 clear, a write
        sta     VIA2_IER           ; disables the interrupts whose bits are set,
                                   ; so this disables all seven

        rts                        ; Return from the subroutine
.popseg

; ******************************************************************************
;
;       Name: irq_x16 (Part 1 of 3)
;       Type: Subroutine
;   Category: Drawing the screen
;    Summary: The interrupt handler: the line interrupt at the top of the
;             dashboard
;
; ------------------------------------------------------------------------------
;
; The KERNAL's trampoline at $038B pushes A, X and Y and jumps here through the
; vector at $0314, so the handler can use all three, and it pulls them at
; irq_out. The RTI there returns to the trampoline at $03C3, which restores the
; ROM bank and returns to the interrupted program.
;
; The line interrupt is checked first, as it has to switch the palette as
; quickly as it can (see the deep dive on the raster split at the top of this
; module).
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   rem_vbl_j           The BIT in part 2 that rem_arm in x16-missions turns
;                       into a JSR to rem_vbl
;
; ******************************************************************************

irq_x16:

        lda     VERA_ISR           ; If bit 1 of VERA_ISR is clear, this is not
        and     #$02               ; the line interrupt, so jump to @vsync to
        beq     @vsync             ; check for the vertical blank

        lda     #$0F               ; Write $0F to L0_HSCROLL_H, so the
        sta     VERA_L0_HSCROLL_H  ; dashboard's rows are drawn from palette
                                   ; window 15

        lda     #$02               ; Acknowledge the line interrupt by writing a
        sta     VERA_ISR           ; 1 to its bit in VERA_ISR

.if DEBUG

                                   ; In a debug build, record when the line
                                   ; interrupt is serviced. Its line is $16E, so
                                   ; the low byte of the scanline is normally
                                   ; about $6E by the time we get here

        lda     VERA_SCANLINE      ; Store the scanline (its low byte) in
        sta     lat_last           ; lat_last

        cmp     lat_max            ; If it is not later than lat_max, jump to
        bcc     :+                 ; the next anonymous label to check whether
                                   ; it is late

        sta     lat_max            ; This is the latest service so far, so store
                                   ; it in lat_max

        tsx                        ; Store the address of the interrupted
        lda     $010A,x            ; instruction in lat_pc. The trampoline
        sta     lat_pc             ; pushed four bytes of its own and a return
        lda     $010B,x            ; frame on top of the interrupt's frame, so
        sta     lat_pc+1           ; the address is at offsets 10 and 11 from
                                   ; the stack pointer

        lda     lat_max            ; Set A to the scanline again

:

        cmp     #$70               ; If the scanline is $70 or later, the
        bcs     :+                 ; service is late, so jump to the next
                                   ; anonymous label to log it

        jmp     irq_out            ; Otherwise jump to irq_out to return from
                                   ; the interrupt

:

        inc     lat_cnt            ; Count the late service

        ldx     lat_ix             ; Store the scanline in the next entry in
        sta     lat_ring,x         ; lat_ring

        tsx                        ; Fetch the address of the interrupted
        lda     $010A,x            ; instruction from the stack, as above, with
        pha                        ; its low byte on the stack and its high byte
        lda     $010B,x            ; in A

        ldx     lat_ix             ; Store the address in the entry, after the
        sta     lat_ring+2,x       ; scanline, low byte first
        pla
        sta     lat_ring+1,x

        txa                        ; Move lat_ix on to the next entry, wrapping
        clc                        ; round from the eighth entry (offset 21) to
        adc     #3                 ; the first
        cmp     #24
        bcc     :+
        lda     #0

:

        sta     lat_ix

.endif

        jmp     irq_out            ; Jump to irq_out to return from the
                                   ; interrupt

; ******************************************************************************
;
;       Name: irq_x16 (Part 2 of 3)
;       Type: Subroutine
;   Category: Drawing the screen
;    Summary: The interrupt handler: the vertical blank and the per-frame work
;
; ------------------------------------------------------------------------------
;
; The vertical blank does what the original's vertical sync does: it sets DL,
; which WSCAN waits on, and switches the palette back to the view's. Then it
; counts the vertical blank for the frame governor in x16-draw and runs the per-
; frame work of the other modules. Each of those that writes to VERA or maps a
; bank saves and restores what it changes.
;
; ******************************************************************************

@vsync:

        lda     VERA_ISR           ; If bit 0 of VERA_ISR is clear, this is not
        and     #$01               ; the vertical blank either, so jump to
        bne     :+                 ; irq_out to return from the interrupt
        jmp     irq_out            ; (irq_out is out of a branch's reach)

:

        sta     VERA_ISR           ; Acknowledge the vertical blank by writing a
                                   ; 1 to its bit in VERA_ISR (A is $01)

        stz     VERA_L0_HSCROLL_H  ; Write 0 to L0_HSCROLL_H, so the new frame
                                   ; starts in palette window 0, the view's

.if DEBUG

                                   ; In a debug build, record when the vertical
                                   ; blank is serviced. It is normally serviced
                                   ; on lines $1E0 to $1EF, and if it is any
                                   ; later, something had interrupts disabled,
                                   ; and the interrupted address is just after
                                   ; the code that enabled them again

        lda     VERA_SCANLINE      ; Store the scanline (its low byte) in
        sta     vsy_last           ; vsy_last, and if it is in $E0 to $EF, jump
        and     #$F0               ; to the next anonymous label as the service
        cmp     #$E0               ; is on time
        beq     :+

        inc     vsy_cnt            ; Count the late service

        lda     VERA_SCANLINE      ; Store its scanline in vsy_line
        sta     vsy_line

        tsx                        ; Store the address of the interrupted
        lda     $010A,x            ; instruction in vsy_pc, from offsets 10 and
        sta     vsy_pc             ; 11 from the stack pointer, as in part 1
        lda     $010B,x
        sta     vsy_pc+1

:

.endif

        lda     #30                ; Set DL to 30, as the original's LINSCN
        sta     DL                 ; does, which tells WSCAN that the vertical
                                   ; blank has arrived. DL is always set to the
                                   ; same value, so anything that needs to count
                                   ; vertical blanks uses frtick

        inc     frtick             ; Count the vertical blank in frtick, which
                                   ; frame_present in x16-draw paces the frames
                                   ; on, and frame_flip zeroes

.if DEBUG

        inc     vbl_count          ; Increment the 16-bit count of vertical
        bne     @nc                ; blanks in vbl_count
        inc     vbl_count+1

@nc:

        dec     vbl_sec            ; Count down the vertical blanks to the next
        bne     @ns                ; second, and if it hasn't arrived, jump to
                                   ; @ns

        lda     #60                ; A second has gone by (60 vertical blanks,
        sta     vbl_sec            ; at 59.94 a second), so start counting the
                                   ; next one

        lda     fps_accum          ; Copy the number of frames presented in that
        sta     fps_latch          ; second to fps_latch for the FPS readout,
        stz     fps_accum          ; and start counting again

.endif

@ns:

        jsr     con_vbl            ; Tick the contracts' game clock, which
                                   ; counts a game minute every 60 vertical
                                   ; blanks while we are in flight

        jsr     snd_fx_tick        ; Run a frame of the sound effects

        jsr     voice_tick         ; Top up the voice's PCM FIFO

        jsr     voice_frame        ; Run the voice alerts, which watch the
                                   ; flight and start the phrases

        jsr     mus_vsync_tick     ; Run a tick of the docking music, if it is
                                   ; playing

rem_vbl_j:

        bit     rem_vbl            ; In the remnant of the Supernova, rem_arm
                                   ; turns this BIT into a JSR, so rem_vbl
                                   ; drifts the scorched planet's hue. Elsewhere
                                   ; the BIT reads a byte of rem_vbl and moves
                                   ; on, in four cycles

; ******************************************************************************
;
;       Name: irq_x16 (Part 3 of 3)
;       Type: Subroutine
;   Category: Drawing the screen
;    Summary: The interrupt handler: scan the keyboard with interrupts enabled
;
; ------------------------------------------------------------------------------
;
; The scan runs with interrupts enabled, as it can take longer than a frame, and
; in_scan stops a vertical blank that arrives during it from starting another
; (see the deep dive on the keyboard scan at the top of this module).
;
; ******************************************************************************

        lda     in_scan            ; If a scan is already running, this vertical
        bne     irq_out            ; blank arrived during it, so jump to irq_out
                                   ; to return from the interrupt

        inc     in_scan            ; Set in_scan to show that a scan is running

        cli                        ; Enable interrupts, so the line interrupt
                                   ; can run during the scan

.if DEBUG

        lda     VERA_SCANLINE      ; In a debug build, store the scanline (its
        sta     scan_t0            ; low byte) at which the scan starts in
                                   ; scan_t0

.endif

        lda     RAM_BANK           ; Store the bank that is mapped on the stack,
        pha                        ; and map bank 0, where the KERNAL keeps its
        stz     RAM_BANK           ; keyboard state

        lda     #EXTAPI_PS2DATA_FETCH
                                   ; Call ps2data_fetch through the extended API
        jsr     EXTAPI             ; to fetch the PS/2 bytes from the SMC

        jsr     KBD_SCAN           ; Call the KERNAL's keyboard scan, which
                                   ; decodes the bytes and passes each key to
                                   ; keynum_handler in x16-input

        pla                        ; Map the bank that was mapped before the
        sta     RAM_BANK           ; scan

.if DEBUG

        lda     VERA_SCANLINE      ; In a debug build, work out how many
        sec                        ; scanlines the scan took (modulo 256), and
        sbc     scan_t0            ; if it is the longest so far, store it in
        cmp     scan_max           ; scan_max
        bcc     :+
        sta     scan_max

:

.endif

        sei                        ; Disable interrupts again, so none can
        stz     in_scan            ; arrive between clearing in_scan and the
                                   ; RTI, and clear in_scan, as the scan has
                                   ; finished

irq_out:

        ply                        ; Restore Y, X and A from the stack, where
        plx                        ; the KERNAL's trampoline put them
        pla

        rti                        ; Return from the interrupt, to the KERNAL's
                                   ; trampoline, which returns to the
                                   ; interrupted program. The RTI restores the
                                   ; interrupted program's flags, so interrupts
                                   ; are enabled again
