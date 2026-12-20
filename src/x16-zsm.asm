; ===========================================================================
; x16-zsm.asm - THE DOCKING MUSIC ON ZSMKIT.
;
; The Blue Danube plays while the docking computer flies (the C64's cue), as a
; ZSM stream - DANUBE.ZSM, 13 banks from BANK_MUSIC, looping back to the waltz
; after its introduction - run by ZSMKit (third_party/zsmkit, the v2
; single-bank build, loaded into BANK_ZSMKIT). This file is the whole of the
; port's side: a boot init, the IRQ tick and the main-thread control.
;
; CONTRACTS:
; - We keep our own IRQ handler: zsmkit_setisr is never called. irq_x16's
;   VSYNC path calls mus_vsync_tick, which maps the library and brackets
;   VERA's FX cache mode around zsm_tick (the library saves VERA_CTRL and
;   ADDR0 itself but not FX_CTRL, and the docked screens fill with cache-write
;   on and IRQs open: a PSG write then lands cache lines in the registers,
;   heard as a hum after docking). A = 2: music only, the file has no PCM.
; - Every other ZSMKit call is main-thread only (the library's rule):
;   mus_seam, from mloop_seam once an iteration, starts and stops the music
;   on the Master's own cues - `auto` (the docking computer engaged) and
;   DNOIZ (Q) - with the library's bank mapped around the call and the
;   caller's restored. A stop rewinds, so the next approach starts at the
;   top, as the old engine did.
; - ZSMKit keeps a pointer at ZP $02-$03 (the game owns the whole zero
;   page: those are BBC variables) and saves and restores it around every
;   call, the tick included, so the main thread never sees the use. Its
;   256-byte low-RAM work area (trampolines, its optional ISR, PCM code)
;   is BSS here, not the $0700 page the debug drivers borrow.
; - VOICES: the stream uses all 16 PSG and all 8 FM channels. The effect
;   engine's PSG 3-5 and YM 1 coexist through zsm_psg_suspend /
;   zsm_opm_suspend: when NOISE claims a voice while the music plays,
;   mus_fx_claim suspends its PSG channel (a GLOBAL "hands off" the library
;   honours); mus_seam releases it once the effect engine's voice has gone
;   quiet (so_flg = 0), one iteration late at most - main thread, as the
;   library requires. snd_thump suspends YM channel 1 and the seam releases it
;   after a hold for the hardware decay. A release marks the channel unowned
;   and the tick restores it from the slot's shadow, patch included, so the
;   music comes back right (the YM sounds again at its next key-on; the PSG at
;   once). A stop releases everything. The hyperspace sound never overlaps the
;   music by rule (a jump under the docking computer: deferred to the keylock
;   tidy-up).
; - THE MASTER'S VOL (0-7, the pause menu's , and . keys) is the music's
;   volume too: zsm_setatten on the slot from vol_att (7 = full, 0 = mute,
;   the library's 0.5 dB steps), applied at every start and whenever VOL
;   changes (a shadow compared in the seam), plus MUS_TRIM - the knob for
;   the music's level against the effects, on top of each export's own
;   master level (the Danube's 60%, the title's 45%). DNOIZ (Q) stops and
;   restarts the music outright.
; - THE MUSIC STARTS FROM A NEUTRAL CHIP. The stream writes what a note needs
;   - the key code, the patch it sent at its start - and inherits the rest,
;   and the other engines leave the rest behind: the hyperspace sound glides
;   pitch through KF ($30+ch) every frame and its exit keys off without
;   clearing it, sets PMS/AMS and the global LFO; the effect engine's thump
;   repatches channel 1. chips_neutral, before every zsm_play, zeroes KF,
;   PMS/AMS and the LFO on all eight channels, keys them all off and silences
;   the PSG. Main thread, nothing ticking.
;
; THE FIRST TICK RUNS ON THE MAIN THREAD. The library's first tick after
;   zsm_play restores every voice's shadow and plays the stream's opening
;   frame - hundreds of YM writes through the ROM, measured at 380 to 600
;   scanlines. In the VSYNC handler that is 380 to 600 lines with interrupts
;   masked: whenever it covered line 366 of the next frame the raster palette
;   split would go unserved, and the dash band would flash in the view's
;   palette. mus_start therefore calls the tick once itself, interrupts open,
;   before it raises mus_on: LINE and VSYNC are served through it (no IRQ-side
;   code touches the library's ZP $02-$03, and the IRQ-side engines save and
;   restore the VERA port and the bank), the main loop hitches a frame at
;   most, and every tick the IRQ does run is a short one. zsm_tick is not
;   re-entrant (a static ZP save): the gate is what keeps the two apart.
;
; THE TITLE MUSIC: the intro theme, TITLE.ZSM, in at most two banks from
;   BANK_TITLE. ZSMKit reads the YM and PSG channels the piece plays on, and
;   its loop point, from the stream's header, so a new arrangement needs no
;   change here as long as it fits the two banks. It plays over the Cobra
;   title screen and nowhere else: BR1's first JSR TITLE is scaffold-patched
;   to mus_title_x16, which starts the piece, runs TITLE and stops the piece
;   at that screen's key - the disc menu and the Cougar screen are silent. The
;   title loop never reaches mus_seam, so nothing else touches the slot while
;   it plays; the VSYNC tick is gated on mus_on as for the Danube. Both pieces
;   share the one slot: mus_start points it at the piece's bank every time
;   (the first-play rule below), so they cannot inherit from each other. No
;   effect sounds on that screen by rule - mus_title_x16 ends any voice still
;   live from the death screen, since no seam runs there to hand a claimed
;   channel back.
; ===========================================================================

.include "x16-defs.inc"
.include "x16-mem.inc"
.include "third_party/zsmkit/src/zsmkit.inc"   ; the $A000 jump table

.import auto                       ; the docking computer's engaged flag
.import TP                         ; the mission byte (mus_docked_x16's reload)
.import DNOIZ                      ; sound disabled ("Q")
.import so_flg                     ; x16-sound: the three effect voices' live
                                   ;   flags (0 = quiet)
.import VOL                        ; the Master's 0-7 volume setting
.import bank_call                  ; x16-bank: the shared bracket (mus_fade)
.importzp DL                       ; the vblank flag WSCAN waits on (the fade)
.import TITLE                      ; the title screen (mus_title_x16 wraps
                                   ;   BR1's first call of it)

.export zsm_boot_init              ; boot, after the loads
.export mus_vsync_tick             ; per VSYNC, after snd_fx_tick (x16-irq)
.export mus_seam                   ; per main-loop iteration (mloop_seam)
.export mus_docked_x16             ; DOENTRY: the music fades out at the dock
.export mus_fade_step              ; x16-launch: a frame of that fade, under
                                   ;   the console's power-down (docked bank)
.export mus_cut_x16                ; x16-comms: the music stops at once
.export mus_title_x16              ; BR1: the Cobra title screen with its music
.export mus_fx_claim               ; x16-sound: an effect voice claimed
.export mus_ym_claim               ; x16-sound: the thump fired
.export mus_on                     ; bit 7 set while the music plays and owns
                                   ;   the YM (x16-missions' rem_tock keeps
                                   ;   off it then)

MUS_SLOT     = 0                   ; the music's priority slot: the only one
                                   ;   that honours the stream's LFO writes
FX_BASE      = 3                   ; the effect engine's PSG voices 3-5
NFX          = 3
YM_FX        = 1                   ; the thump's YM channel
YM_HOLD      = 20                  ; iterations (20 Hz) YM 1 stays suspended
                                   ;   after a thump: its hardware decay
MUS_TRIM     = 0                   ; attenuation added under the music at
                                   ;   every VOL (0.5 dB a step; THE KNOB
                                   ;   for its level against the effects)
ATT_MUTE     = $3F                 ; the library's full mute
MUS_FADE_FRAMES = 2                ; frames a step of the docking fade: 63 steps
                                   ;   from full, so 126 frames, about two
                                   ;   seconds - the fade runs UNDER the
                                   ;   console's power-down and ends with it
YM_REG       = $9F40               ; WRITE-ONLY; STATUS reads from YM_DATA
YM_DATA      = $9F41               ;   (bit 7 = busy)

.segment "BSS"
zsm_lowram:  .res 256              ; ZSMKit's work area (zsm_init_engine)
mus_on:      .res 1                ; the music is playing (mus_seam's shadow;
                                   ;   the tick's gate)
bank_save:   .res 1                ; the caller's bank across a seam call
fx_susp:     .res NFX              ; per effect voice: its channel suspended
ym_hold:     .res 1                ; iterations until YM 1 is released
vol_shadow:  .res 1                ; the VOL the slot's attenuation follows
att_now:     .res 1                ; the slot's attenuation as last set
                                   ;   (mus_atten): where a fade starts from
fade_c:      .res 1                ; the fade's frame count to its next step
                                   ;   (mus_fade_step; zero between fades)

.segment "CODE"

; ---------------------------------------------------------------------------
; zsm_boot_init - after ZSMKIT.BIN and DANUBE.ZSM are loaded: initialise the
;   engine on its work area and point the music's slot at the stream (the
;   header is parsed here). The caller's bank is restored.
; ---------------------------------------------------------------------------
zsm_boot_init:
        stz     fade_c             ; the fade's count at rest (BSS boots as
                                   ;   noise)
        lda     RAM_BANK
        pha
        lda     #BANK_ZSMKIT
        sta     RAM_BANK
        ldx     #<zsm_lowram
        ldy     #>zsm_lowram
        jsr     zsm_init_engine
        ldx     #MUS_SLOT
        lda     #BANK_MUSIC
        jsr     zsm_setbank
        ldx     #MUS_SLOT
        lda     #<$A000
        ldy     #>$A000
        jsr     zsm_setmem
        pla
        sta     RAM_BANK
        stz     mus_on
        stz     fx_susp
        stz     fx_susp+1
        stz     fx_susp+2
        stz     ym_hold
        rts

; ---------------------------------------------------------------------------
; mus_vsync_tick - the IRQ: one tick of the music inside the bracket.
;   Nothing playing = not a single touch (two loads).
; ---------------------------------------------------------------------------
mus_vsync_tick:
        lda     mus_on
        beq     tick_r
mus_tick:                          ; (mus_start's first tick enters here)
        lda     RAM_BANK
        pha
        lda     #BANK_ZSMKIT
        sta     RAM_BANK
        lda     VERA_CTRL          ; --- the bracket: cache mode off while
        pha                        ;   the library writes the PSG (it saves
        lda     #CTRL_DCSEL2       ;   VERA_CTRL and ADDR0 itself)
        sta     VERA_CTRL
        lda     VERA_FX_CTRL
        pha
        stz     VERA_FX_CTRL
        stz     VERA_CTRL
        lda     #2                 ; music only
        jsr     zsm_tick
        lda     #CTRL_DCSEL2       ; --- unwind: FX_CTRL exactly as found,
        sta     VERA_CTRL          ;   then the caller's CTRL
        pla
        sta     VERA_FX_CTRL
        pla
        sta     VERA_CTRL
        pla
        sta     RAM_BANK
tick_r: rts

; ---------------------------------------------------------------------------
; mus_seam - main thread, once an iteration: the cues -> play or stop.
;   Clobbers A, X, Y (the seam's own code reloads).
; ---------------------------------------------------------------------------
mus_seam:
        lda     DNOIZ
        bne     @off
        lda     auto
        beq     @off
        lda     mus_on             ; the cue is up: playing? the releases
        bne     releases           ;   due; else start
        lda     #BANK_MUSIC
        jsr     mus_start
        ldy     #NFX-1             ; an effect already sounding was claimed
@live:  lda     so_flg,y           ;   before the music: its channel too
        beq     :+
        jsr     mus_fx_claim
:       dey
        bpl     @live
        rts
@off:   jmp     mus_stop           ; the cue is down

; mus_stop - stop if playing, and rewind for the next approach, every
;   channel released. Main thread. Clobbers A, X, Y.
mus_stop:
        lda     mus_on
        beq     @r
        jsr     bank_in
        ldx     #MUS_SLOT
        jsr     zsm_stop
        ldx     #MUS_SLOT
        jsr     zsm_rewind
        jsr     release_all
        jsr     bank_out
        stz     mus_on
@r:     rts

; ******************************************************************************
;
;       Name: mus_docked_x16
;       Type: Subroutine
;   Category: Sound
;    Summary: End the docking music when we dock, fading it out over the hangar
;
; ------------------------------------------------------------------------------
;
; This replaces the LDA TP of DOENTRY's first mission check, which is where
; the docking music ends. mus_seam only runs from the main loop, and docking
; is not the main loop - the glide, the settle, the pause and then any mission
; screen all come first - so without this, a briefing after an approach under
; the docking computer would keep the waltz going until its key was pressed.
; Stopping the music here holds whatever it is that clears auto: the main loop
; that follows finds it clear, as every dock already did.
;
; The music fades out first. The fade runs UNDER the dials going out: the
; hangar's power-down loop (pwr_off_body, x16-launch) calls mus_fade_step a
; frame at a time and does not return until both are done, so by the time we
; get here the music is normally silent already and mus_fade returns at once.
; A dock with no hangar (the escape pod's) fades here in full. If no music is
; playing, which is every dock made by hand, there is no fade and no hold.
;
; The comms terminal, which comes up before this point on the one dock where
; it plays, does not want a fade: the transmission breaks in on the waltz. It
; calls mus_cut_x16.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The mission byte TP, as the instruction we replace would
;                       have left it. DOENTRY reads no other register after it
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   mus_cut_x16         Stop the music at once, with no fade
;
; ******************************************************************************

mus_docked_x16:

        lda     mus_on             ; If the music is not playing, there is
        beq     mus_cut_x16        ; nothing to fade, so skip the following

        jsr     mus_fade           ; Fade the music out, or finish the fade the
                                   ; console's power-down began

mus_cut_x16:

        jsr     mus_stop           ; Stop the music and rewind it, which does
                                   ; nothing if it is not playing

        lda     TP                 ; Fetch the mission byte, which is the
                                   ; instruction that we replaced

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: mus_fade
;       Type: Subroutine
;   Category: Sound
;    Summary: Call mus_fade_body in the docked bank
;
; ------------------------------------------------------------------------------
;
; This is the stub for mus_fade_body. The fade only ever runs when we dock, so
; by the rule that docked code lives in a bank, the loop is in the docked bank
; and only this stub is in main memory. It is a subroutine of its own, called by
; a JSR, because the shared bracket returns to the caller of its stub.
;
; ******************************************************************************

mus_fade:

        jsr     bank_call          ; Call mus_fade_body in bank BANK_DOCKED,
                                   ; returning to our caller when it is done

        .word   mus_fade_body
        .byte   BANK_DOCKED

; releases - the music playing: give back every effect channel whose voice
;   has gone quiet, YM 1 when the thump's hold is up, and follow VOL
releases:
        lda     VOL
        cmp     vol_shadow
        beq     :+
        jsr     vol_apply
:       ldx     #NFX-1
@v:     lda     fx_susp,x
        beq     @n
        lda     so_flg,x
        bne     @n
        stz     fx_susp,x
        phx
        jsr     bank_in
        txa
        clc
        adc     #FX_BASE
        tay
        clc
        jsr     zsm_psg_suspend    ; C clear: release
        jsr     bank_out
        plx
@n:     dex
        bpl     @v
        lda     ym_hold
        beq     @r
        dec     ym_hold
        bne     @r
        jsr     bank_in
        ldy     #YM_FX
        clc
        jsr     zsm_opm_suspend
        jsr     bank_out
@r:     rts

; mus_start - A = the piece's first bank: whatever plays is stopped, the
;   chips are made neutral (see the header) and the slot starts the piece
;   from its top at the Master's VOL. Main thread. Clobbers A, X, Y.
mus_start:
        pha
        jsr     mus_stop
        jsr     chips_neutral
        jsr     bank_in            ; (clobbers A)
        pla
        ldx     #MUS_SLOT          ; A FIRST PLAY EVERY TIME: re-init the slot
        jsr     zsm_setbank        ;   as boot did. zsm_stop silences the chips
        ldx     #MUS_SLOT          ;   and zsm_rewind resets only the delay and
        lda     #<$A000            ;   loop counters - the library's per-channel
        ldy     #>$A000            ;   SHADOWS keep the last tune's levels, and
        jsr     zsm_setmem         ;   vol_apply's setatten re-applies them to
        ldx     #MUS_SLOT          ;   the chips before the first frame: a buzz
        jsr     zsm_play           ;   at the start of the second approach. Only
                                   ;   zsm_setmem runs _zero_shadow.
        jsr     bank_out
        jsr     mus_tick           ; THE FIRST TICK, HERE (see the header): the
                                   ;   IRQ's tick is still gated off, so the
                                   ;   two cannot nest
        lda     #$FF
        sta     mus_on
        jmp     vol_apply          ; the Master's VOL on the slot

; mus_title_x16 - BR1's first JSR TITLE (scaffold-patched): the Cobra title
;   screen with the intro theme. A, X, Y are TITLE's arguments, passed on;
;   X returns TITLE's key, as BR1 tests it. DNOIZ (Q) keeps the screen
;   silent. The piece loops until the key; the stop rewinds it.
mus_title_x16:
        pha
        phx
        phy
        lda     DNOIZ
        bne     :+
        stz     so_flg             ; no effect outlives the death screen
        stz     so_flg+1           ;   (chips_neutral silences the voices)
        stz     so_flg+2
        lda     #BANK_TITLE
        jsr     mus_start
:       ply
        plx
        pla
        jsr     TITLE
        phx
        jsr     mus_stop
        plx
        rts

; vol_apply - the slot's attenuation from VOL (+ MUS_TRIM, capped at the
;   mute); the shadow follows
vol_apply:
        lda     VOL
        sta     vol_shadow
        and     #7
        tax
        lda     vol_att,x
        clc
        adc     #MUS_TRIM
        cmp     #ATT_MUTE
        bcc     :+
        lda     #ATT_MUTE
:                                  ; FALLS INTO mus_atten

; mus_atten - A = the slot's attenuation (0 full .. ATT_MUTE), set and
;   remembered in att_now, which is where a fade starts from. Resident
;   because it maps the library's bank in place of the caller's, and puts
;   the caller's back before it returns: the fade calls it from the docked
;   bank. The library masks interrupts for about 32 scanlines while it
;   rewrites every voice's level.
mus_atten:
        sta     att_now
        pha                        ; (bank_in clobbers A)
        jsr     bank_in
        pla
        ldx     #MUS_SLOT
        jsr     zsm_setatten
        jmp     bank_out

vol_att:                           ; by VOL 0-7: mute .. full, in 0.5 dB
        .byte   ATT_MUTE, 36, 26, 18, 12, 8, 4, 0

; release_all - every effect channel and YM 1 given back (a stop; the
;   library's suspends are global and would outlive the song). The
;   library's bank is mapped by the caller.
release_all:
        ldx     #NFX-1
@v:     stz     fx_susp,x
        txa
        clc
        adc     #FX_BASE
        tay
        clc
        phx
        jsr     zsm_psg_suspend
        plx
        dex
        bpl     @v
        stz     ym_hold
        ldy     #YM_FX
        clc
        jmp     zsm_opm_suspend

; ---------------------------------------------------------------------------
; mus_fx_claim - x16-sound's NOISE, main thread, Y = the effect voice (0-2)
;   it is about to use: while the music plays, suspend that voice's PSG
;   channel. A, X, Y preserved (NOISE's callers' contract and its own use).
; ---------------------------------------------------------------------------
mus_fx_claim:
        bit     mus_on
        bpl     @r
        pha
        phx
        phy
        lda     #$FF
        sta     fx_susp,y
        jsr     bank_in
        tya
        clc
        adc     #FX_BASE
        tay
        sec                        ; C set: suspend
        jsr     zsm_psg_suspend
        jsr     bank_out
        ply
        plx
        pla
@r:     rts

; mus_ym_claim - x16-sound's snd_thump, main thread: while the music plays,
;   suspend YM 1 for the thump and start its hold. A, X, Y preserved.
mus_ym_claim:
        bit     mus_on
        bpl     @r
        pha
        phx
        phy
        lda     #YM_HOLD
        sta     ym_hold
        jsr     bank_in
        ldy     #YM_FX
        sec
        jsr     zsm_opm_suspend
        jsr     bank_out
        ply
        plx
        pla
@r:     rts

; chips_neutral - the YM: every channel keyed off, KF = 0, PMS/AMS = 0,
;   the LFO at rest (rate 0, AMD 0, PMD 0, waveform 0); the PSG: every
;   voice's level 0. What the other engines leave behind and a stream
;   inherits. VERA_CTRL is left at DCSEL0/ADDRSEL0 (the drawing contract).
chips_neutral:
        ldx     #7
@ch:    txa                        ; key off, all slots
        pha
        ldx     #$08
        jsr     ym_write
        pla
        pha
        clc
        adc     #$30               ; KF = 0
        tax
        lda     #0
        jsr     ym_write
        pla
        pha
        clc
        adc     #$38               ; PMS 0, AMS 0
        tax
        lda     #0
        jsr     ym_write
        pla
        tax
        dex
        bpl     @ch
        ldx     #$18               ; LFO rate 0
        lda     #0
        jsr     ym_write
        ldx     #$19               ; AMD 0
        lda     #0
        jsr     ym_write
        ldx     #$19               ; PMD 0
        lda     #$80
        jsr     ym_write
        ldx     #$1B               ; waveform 0, CT off
        lda     #0
        jsr     ym_write
        stz     VERA_CTRL          ; the PSG: the 16 level bytes, stride 4
        lda     #$C2
        sta     VERA_ADDR_L
        lda     #$F9
        sta     VERA_ADDR_M
        lda     #$31               ; bit 16 set, +4 stride
        sta     VERA_ADDR_H
        ldx     #16
:       stz     VERA_DATA0
        dex
        bne     :-
        rts

ym_write:                          ; X = register, A = value
        pha
:       bit     YM_DATA            ; bit 7 = busy
        bmi     :-
        stx     YM_REG
        nop
        nop
        pla
        sta     YM_DATA
        rts

bank_in:                           ; the library's bank, the caller's kept
        lda     RAM_BANK
        sta     bank_save
        lda     #BANK_ZSMKIT
        sta     RAM_BANK
        rts
bank_out:
        lda     bank_save
        sta     RAM_BANK
        rts

.segment "DOCKBANK"

; ******************************************************************************
;
;       Name: mus_fade_body
;       Type: Subroutine
;   Category: Sound
;    Summary: Fade the music out
;
; ------------------------------------------------------------------------------
;
; Step the music's attenuation up from wherever it is to the library's mute,
; one step every MUS_FADE_FRAMES frames (the step itself is mus_fade_step,
; below, which the console's power-down also drives a frame at a time). A step
; is half a decibel on the PSG and three quarters on the YM2151, so equal steps
; in time are an even fade to the ear. From full volume there are 63 steps,
; which at two frames a step is 126 frames, about two seconds. At a lower
; volume setting the fade starts further along and is shorter.
;
; The music keeps playing underneath, as the library's tick is in the interrupt
; handler. The next piece to start sets the attenuation from the volume setting
; again, as every start does, so nothing here needs putting back.
;
; Each step rewrites the level of all 24 voices with interrupts masked, which
; was measured at about 32 scanlines. If that ever ran across the raster line
; where the dashboard's palette is switched, the switch would be late and the
; dashboard would flash in the view's colours for a frame. So a step is always
; made straight after a vertical blank, which leaves it some 380 lines clear.
; The wait for the blank is the game's own, WSCAN's: clear DL and wait for the
; interrupt handler to set it.
;
; mus_atten is in main memory because it has to map the library's bank in
; place of this one to make its call. It maps this bank back before it returns.
;
; ******************************************************************************

mus_fade_body:

@frame:

        stz     DL                 ; Wait for the next vertical blank, which is
                                   ; when the interrupt handler sets DL to a
                                   ; non-zero value

:

        lda     DL
        beq     :-

        jsr     mus_fade_step      ; Run a frame of the fade, straight after the
                                   ; blank, which returns A = 0 once the music
                                   ; is silent

        bne     @frame             ; Loop back until it is

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: mus_fade_step
;       Type: Subroutine
;   Category: Sound
;    Summary: A frame of the docking fade
;
; ------------------------------------------------------------------------------
;
; Called once a frame, straight after a vertical blank (see mus_fade_body for
; why the step must follow the blank): every MUS_FADE_FRAMES calls, step the
; attenuation up by one. The console's power-down (pwr_off_body in x16-launch)
; calls this a frame at a time through the shared bracket, so the fade runs
; under the dials going out and ends with them; mus_fade_body's loop is the
; same fade for a dock with no hangar, or finishes whatever is left.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   0 if the music is silent (or not playing), non-zero
;                       while the fade has further to go
;
; ******************************************************************************

mus_fade_step:

        lda     mus_on             ; If the music is not playing, jump to
        beq     @silent            ; @silent, as there is nothing to fade

        lda     att_now            ; If the attenuation has reached the
        cmp     #ATT_MUTE          ; library's mute, the fade is over, so jump
        bcs     @silent            ; to @silent

        inc     fade_c             ; Count the frame, and if this is not yet the
        lda     fade_c             ; MUS_FADE_FRAMES'th since the last step,
        cmp     #MUS_FADE_FRAMES   ; jump to @fading
        bcc     @fading

        stz     fade_c             ; Restart the count, which also leaves it at
                                   ; zero once the fade is over, ready for the
                                   ; next

        lda     att_now            ; Step the attenuation up by one (mus_atten
        inc     a                  ; stores the new value in att_now)
        jsr     mus_atten

        lda     att_now            ; If that step reached the library's mute,
        cmp     #ATT_MUTE          ; the fade is over, so jump to @silent: the
        bcs     @silent            ; caller need not wait another frame to hear
                                   ; it

@fading:

        lda     #1                 ; Return A = 1, as the fade goes on

        rts                        ; Return from the subroutine

@silent:

        stz     fade_c             ; Leave the count at zero for the next fade

        lda     #0                 ; Return A = 0, silent

        rts                        ; Return from the subroutine

.segment "CODE"
