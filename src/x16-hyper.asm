; ===========================================================================
; x16-hyper.asm - THE HYPERSPACE JUMP SET PIECE.
;
; The jump has its own HiRAM bank - the music-bank pattern - because the jump
; is the one moment the whole machine is idle: LL164 runs synchronously with
; the flight loop suspended, both chips are free, and the double buffer, the
; FX line core and the VERA scalers are all ours. Low RAM keeps a stub of a
; few bytes, which takes the BBC routine's name, LL164.
;
; THE STORYBOARD, four beats:
;   1. PINPOINTS   a field of single-pixel stars
;   2. BOTH ENDS   every star stretches along its own radial line at once -
;      GROW        one end toward the centre, the other toward the edge
;   3. ZOOM AND    the streaks STREAM radially from near the centre out past
;      FLOW        the edge, continuously, for a few seconds (this sells it)
;   4. COLLAPSE,   the lines shrink back to points, the screen flashes, and
;      FLASH       the new system's view is there
;
; THE MODEL. Each star is a RAY from the view centre (128, 96) at a fixed
; angle; what animates are two distances along it, INNER and OUTER, and the
; star is drawn as the line between them through LOINQ (the FX line core). The
; ray tables (direction as signed fractions of 128, the largest radius still
; inside the view, a resting radius) come from tools/build_hyper.py. Beat 1:
; inner = outer. Beat 2: inner falls, outer rises, faster each frame
; (step_stretch). Beat 3: both travel outward at speed and respawn near the
; centre when the outer end leaves the view. Beat 4: they close on each other.
; A frame is: draw every star into the back buffer, wait for the vblank,
; frame_flip (present, swap, clear the new back buffer) - 60 fps, no tick
; governor (frame_present's governor paces the SIMULATION; this is not
; simulation).
;
; THE RATTLE: every frame of the warp the whole picture - view, border, text,
; dash, sprites - jumps DOWN by a random 0-3 rows, amplitude keyed to hyp_spd
; so it rises with the ramp and dies with the decel. Mechanism: the display
; composer's DC_VSTART (the L0 bitmap cannot scroll - VERA ignores a bitmap
; layer's scroll registers - but the composer origin moves everything). The
; dash raster split's IRQ line rides along so the palette swap stays on row
; 183. VERTICAL ONLY, and one-sided, by the hardware: the picture fills the
; output and HSTART/VSTART cannot go below 0, so a shift can only push it
; right/down from rest and clip the far edge. A sideways kick (HSTART, 2 px a
; unit) would clip the dash's right bevel while the left only gained invisible
; black border; the bottom rows clip into dark bevel and pass. See
; shake_apply.
;
; THE BACKGROUND: palette entry 0 - the composite background, the full 320
; view (the dash art has no pixel 0, the border is sprites in window 3, so
; nothing else moves) - climbs black -> blue (#25A) with the speed ramp, holds
; through the tunnel - BREATHING there through eight hues around the peak -
; dims back to black through the decel, and flashes WHITE with the arrival:
; ONCE PER THUNDER CLAP (the sound's clap plan fires hyp_flash - three or
; four, randomly spaced, from the decel into the settle) and then the EXIT
; flash, the bank's own, ending as the field settles. CONTAINED TO THE VIEW:
; the picture fills the full 320 px, so there are no margins to mask.
; DC_BORDER points at entry 59, the viewport-frame grey (x16-boot): the
; rattle's VSTART push reveals a border strip above the picture, and on the
; default index 0 it would wear this ANIMATED background - the strip reads as
; the frame's top bar thickening. A MISJUMP IS ONE INTERRUPTED JUMP: the bank
; PRE-ROLLS TT18's misjump decision at its first entry (DORND's sums on a copy
; of RAND, for either carry-in; the CTRL + PATG author-names route is checked
; at the interruption frame), and if it is a misjump, THREE QUARTERS into the
; warp two white flashes hit and the witch colours take over - the purple
; pulse, violet streaks, purple lightning and exit flash. On exit RAND is
; rigged (0, 255, 0, 0) so the seed's own roll agrees whatever its carry or
; CTRL then say, and hyp_wdone marks it: MJP's second LL164 call returns at
; once. A SHORT purple hop on that second call - a flash, a dark tunnel at
; full speed from its first frame - is the FALLBACK for a CTRL pressed only
; after the interruption frame. Nothing in the seed changes. There is no VERA
; HSCALE/VSCALE zoom: the scaler is anchored top-left (HSTART/VSTART cannot go
; negative), so a zoom would drift the view centre and push the dash off the
; bottom - the field's speed ramp carries the zoom instead.
;
; THE SOUND lives beside this in x16-hypsnd.asm: the bank enters a sound phase
; at each beat (snd_enter) and draw_frame ticks it once a frame after the flip
; (snd_frame); the countdown's part ticks from the flight loop's seam.
; shake_apply leaves this frame's jolt in hyp_jolt for the tunnel's rumble;
; the sound's claps write hyp_flash for their lightning. On arrival the
; flashes are the transition.
;
; THE THARGOIDS' VOICE: a mis-jump plays two clips from the voice bank on the
; PCM voice, through alien_say here and x16-sound's voice_play. VOICE_ALIEN1
; starts as the tunnel turns to the witch colours (witch_now, and the fallback
; hop's first frame), and VOICE_ALIEN2 starts with the exit flash of an
; arrival in witchspace and plays on into the flight that follows. An arrival
; in the system that the Thargoids have invaded plays VOICE_ALIEN2 as well, at
; ALIEN_VOL: the arrival's check in x16-missions (inv_check) starts it as this
; set piece hands back to TT18. In that system VOICE_ALIEN1 plays each time
; that a Thargoid comes out of the station or turns up as a scout
; (x16-missions' inv_launch and inv_scout).
;
; BANK CONTRACT: LL164 is called from the main thread (TT18, MJP), so it
; brackets with hyp_push / tok_pop (x16-bank's in-RAM bank stack), which nests
; inside whatever the caller had mapped; TT66 pushes the screens bank inside
; that. Nothing here runs from the IRQ. The caller's A (HFS2's ring step,
; unused) survives the bracket.
; ===========================================================================

.include "x16-defs.inc"
.include "x16-mem.inc"
.include "x16-hyper.inc"           ; the beats, shared with the sound
.include "voice.inc"               ; out/: the voice bank's phrase indices
                                   ;   (build_voice.py) - the Thargoids' clips

.import hyp_push, tok_pop          ; x16-bank - the BANK_HYPER bracket
.import ssc_mode                   ; x16-dash: the Stellar Compass's toggle -
                                   ;   a jump puts the needle back on the planet
.import TT66                       ; the seed: clear + border + view type
.import LOOK1                      ; the seed: switch to a flight view (X = view)
.import LOINQ                      ; x16-draw: the FX line core
.import frame_flip                 ; x16-draw: present + swap + clear
.import trumble_slide              ; x16-trumbles: the Trumbles' windshield slide
.importzp X1, Y1, X2, Y2           ; the line core's endpoints (BBC view)
.importzp X1_HI, X2_HI             ; the ninth bits (the 320 view)
.importzp COL                      ; the line colour (a direct-slot marker)
.importzp DL                       ; the vblank ticker (WSCAN's flag)
.importzp QQ11                     ; the view type: 0 = space, buffered
.import DASH_IRQLINE               ; x16-irq: the dash raster split's line -
                                   ;   the shake moves it with VSTART
.importzp RAND                     ; the RNG state (4 bytes): the test lever
.importzp QQ8                      ; the jump's distance, tenths of a light
.importzp QQ22                     ; the hyperspace countdown (+1 = on-screen)
                                   ;   year (zero page, 16-bit; the low byte
                                   ;   is 0-70)
.import CTRLmc                     ; the seed (the Compact head -> x16-input's
                                   ;   dks4mc shim): A negative = CTRL held
.import PATG                       ; the seed: bit 7 = the author-names
                                   ;   toggle (with CTRL: a forced misjump)
.import snd_enter, snd_frame, snd_off  ; x16-hypsnd (the bank): the sound
.import snd_clap                   ;   a clap with its lightning, now
.import voice_play                 ; x16-sound: the PCM voice (the Thargoids'
                                   ;   clips on a mis-jump)
.import wW, TT18, MESS             ; the seed: the countdown's start (from 15),
                                   ;   the jump, the in-flight message
.import TT27, TT147                ; the seed: the token printer, RANGE?
.import DLY                        ; the seed: the in-flight message delay
.import ghy_go                     ; the seed: the rest of Ghy, the galaxy
                                   ;   switch, through its screens-bank stub

.export LL164                      ; the seed's own name: the stub IS LL164
.export hyp_view_x16               ; TT18's view force: the theatre plays even
.export hyp_engage_x16             ; the H / G engage switch to the flight view
.export hyp_dash_x16               ; hyp's hyphen, and the space after it
.export hyp_range_x16              ; hyp's RANGE?, on the message timer
.export hyp_fkey_x16               ; TT102: swallow the terminal keys
                                   ;   mid-countdown from a held terminal
.export ghy_press_x16              ; Ghy: the key press starts the full countdown
.export ghy_end_x16                ; TT107: a galactic countdown's end switches
                                   ;   galaxy, then TT18
.export ghy_clear_x16              ; wW: an ordinary countdown starts unmarked
.export rnd_step, hyp_rnd          ; the LFSR: the sound shares it
.export hyp_jolt, hyp_spd          ; this frame's shake / the field speed:
                                   ;   the tunnel's rumble rides them
.export hyp_flash                  ; the flash counter: a clap sets it
.exportzp ALIEN_VOL                ; the Thargoids' clips' volume: x16-missions
                                   ;   plays one of them at the invaded system

; TEST LEVER: HYP_TEST_MISJUMP, from the build's switches (make MISJUMP=1).
; 1 = every jump MISJUMPS - the pre-roll's verdict is forced, so the
; interrupted jump plays and its exit rigs RAND = 0, 255, 0, 0 for TT18's
; roll (JSR DORND / CMP #253 / BCS MJP, the very next RNG use after LL164:
; m2 = RAND+1 + RAND+3 + the feeder carry = 255, the feeder's ROL of 0
; cannot carry whatever C came in). Nothing in the game logic changes.
.include "build_opts.inc"

CX          = 160                  ; the ray origin: the 320 view centre
CY          = 92                   ;   (and the row centre, YCENTRE)
COL_STREAK  = $81                  ; %1000ssss: slot 1 = THEME_WHITE

; THE CONTINUOUS WARP: each star is a dot near the centre that STRETCHES into
; a long streak as it moves out - length and speed grow with radius, so the
; field is dots in the middle and long fast streaks at the edge. One global
; speed hyp_spd ramps the whole field: 0 at rest (the static appearing field),
; up on entry, held in the tunnel, down on exit, back to 0 - and the beats are
; just that ramp plus a colour and a settle.
;   outer speed  so = (ro >> RO_SH) + hyp_spd        (accelerates with r)
;   inner speed  si = (ri >> RI_SH) + (hyp_spd >> 1) (LAGS the outer, so the
;                                                     streak stretches)
;   outer clamps at rmax (LOINQ has no clip - the endpoint must stay in view);
;   from then on the inner SLIDES OFF AT THE OUTER'S SPEED (not its own
;   lagging one, which would leave every edge-touching streak static while its
;   inner end crawled up) and the streak RESPAWNS when the inner is gone,
;   every star's natural lifecycle. A respawn is a SHORT STREAK (hyp_len),
;   never a two-pixel dot.
RO_SH       = 4                    ; outer accel = radius >> 4
RI_SH       = 5                    ; inner accel = radius >> 5 (half: the lag)
SPD_MAX     = 7                    ; the field's top speed
SPD_STEP    = 1                    ; ramp hyp_spd by this per frame

; (the beats B_APPEAR .. B_SETTLE and FLASH_FRAMES are in x16-hyper.inc)

ALIEN_VOL   = 13                   ; the Thargoids' clips' PCM volume, 0-15:
                                   ;   two steps under the top of VERA's
                                   ;   scale, which leaves the mixer room for
                                   ;   the tunnel's rumble and the thunder

BG_STEPS    = 6                    ; ramp indices 0-5; 5 = the pulsing peak
PULSE_N     = 8                    ; hues around the peak, cycled
PULSE_FRAMES = 5                   ; frames per hue (a 40-frame breath)
BG_TAB_LEN  = (BG_STEPS-1+PULSE_N)*2  ; bytes per hue table (ramp + pulse)
BG_UP       = 2                    ; frames per step climbing (the warp start)
BG_DOWN     = 3                    ; frames per step dimming (the decel)

; The appear/brighten beats reuse the two dust palette slots, but hyp_palette
; REPAINTS them to a neutral dull->mid WHITE for the jump (the system's own
; dust tan would read as space dust); the arrival's sys_pal_refresh restores
; the real dust. COL_STREAK ($81, THEME_WHITE #CDF) is the bright top of the
; ramp and is left as it stands in the flight table.
COL_DULL    = $8C                  ; %1000ssss: slot 12 -> #666 dull white
COL_MID     = $8B                  ; slot 11 -> #AAA mid white
R_FLOOR     = 3                    ; the stretch: no inner end nearer the
                                   ;   centre than this

; ---------------------------------------------------------------------------
; LOW RAM: the stub
; ---------------------------------------------------------------------------
.segment "CODE"

LL164:
        pha                        ; the caller's A survives the bracket
        jsr     hyp_push
        pla
        jsr     hyper_body
        jmp     tok_pop

; ---------------------------------------------------------------------------
; hyp_view_x16 - TT18's "not a space view? skip the tunnel" guard, replaced
;   (so the jump plays even when a terminal is held open through the
;   countdown, where the BBC skips it for any non-space QQ11). Force the space
;   view so TT66 + LL164 (the tunnel) always run, and return A = 0 so the
;   seed's following BNE ee5 is never taken. Space jumps are unaffected (QQ11
;   was already 0).
hyp_view_x16:
        stz     QQ11
        stz     ssc_mode           ; the Stellar Compass: every jump (H, the
                                   ;   galactic drive, a mis-jump) arrives with
                                   ;   the needle on the planet
        lda     #0
        rts

; hyp_engage_x16 - the H / G ENGAGE switch. Pressing hyperspace (or the
;   galactic hyperdrive, CTRL+H) from a TERMINAL switches to the front flight
;   view FIRST, so the whole countdown AND the jump theatre play out in flight
;   - not a jarring terminal -> tunnel snap at the last instant. Replaces
;   hyp's `LDA #CYAN` (before the CTRL / Ghy fork, so it covers both H and G);
;   returns A = CYAN for the STA COL that follows. Space jumps are a no-op
;   (QQ11 already 0). hyp_view_x16 above stays as the TT18 backstop, so the
;   theatre still plays if a terminal is somehow reached mid-countdown. CYAN =
;   the seed's %11111111 (four mode-1 pixels of colour 3).
CYAN_ENG = $FF
hyp_engage_x16:
        lda     QQ11
        beq     @done
        ldx     #0
        jsr     LOOK1              ; front space view: VIEW = 0, QQ11 = 0, TT66
@done:  lda     #CYAN_ENG
        rts

; ---------------------------------------------------------------------------
; hyp_dash_x16 - hyp's LDA #'-' before the system's name, replaced: the hyphen
;   printed here, and A = the space the seed's JSR TT27 then prints, so the
;   line reads HYPERSPACE - LAVE (the Master ran them together).
; ---------------------------------------------------------------------------
hyp_dash_x16:
        lda     #'-'
        jsr     TT27
        lda     #' '
        rts

; ---------------------------------------------------------------------------
; hyp_range_x16 - hyp's JMP TT147, replaced: RANGE? printed as the seed did,
;   after HYPERSPACE on the hyperspace line, then the in-flight message delay
;   set so me2's wipe takes it off a second on (mess_wipe_x16 blanks the
;   hyperspace line as well when no countdown is running). The Master left the
;   error up until the next screen.
; ---------------------------------------------------------------------------
MESS_DLY = 20                      ; MESS's own delay, in main-loop iterations
hyp_range_x16:
        jsr     TT147
        lda     #MESS_DLY
        sta     DLY
        rts

; ---------------------------------------------------------------------------
; hyp_fkey_x16 - TT102's first CMP #f8, replaced. (After H/G goes to the
;   flight view, an F key would pull us back to a terminal mid-countdown.)
;   During the countdown (QQ22+1 nonzero) it SWALLOWS the chart / terminal red
;   keys f4-f9 (the translated values $84-$89 TT102 dispatches on) by zeroing
;   A, so no screen change happens; f0-f3 (the flight views, still QQ11 = 0)
;   pass. Then it runs the CMP #f8 (f8 = $88) it replaced, setting the flags
;   for the seed's BNE. Off the countdown, every key passes untouched.
hyp_fkey_x16:
        pha                        ; TT102 is entered with the chart-crosshair
                                   ;   deltas live in X (left / right) and Y (up
                                   ;   / down) from TJ1 - the CMP #f8 this
                                   ;   replaced touched neither, so we must not
                                   ;   either: A and the stack only.
        lda     QQ22+1
        beq     @pass
        pla                        ; the key
        cmp     #$84
        bcc     @cmp
        cmp     #$8A
        bcs     @cmp
        lda     #$00               ; f4-f9 mid-countdown: swallow it
@cmp:   cmp     #$88               ; the CMP #f8 this replaced (flags for BNE)
        rts
@pass:  pla                        ; not counting down: the key, untouched
        cmp     #$88
        rts

; ******************************************************************************
;
;       Name: ghy_clear_x16
;       Type: Subroutine
;   Category: Flight
;    Summary: Start an ordinary hyperspace countdown, which is not the galactic
;             hyperdrive's
;
; ------------------------------------------------------------------------------
;
; The countdown routine wW calls this in place of its LDA #15. Every countdown
; that starts through wW starts unmarked, so a countdown that never finished (we
; docked, or died, before it ended) cannot leave the mark behind for the next
; one. The galactic hyperdrive's key press, ghy_press_x16, also starts its
; countdown through wW, and marks it afterwards.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   15, the number the countdown starts from, as the
;                       LDA #15 that this replaced set it
;
; ******************************************************************************

ghy_clear_x16:

        stz     ghy_pend           ; This countdown is not the galactic
                                   ; hyperdrive's, whatever the last one was

        lda     #15                ; Set A = 15, the number that the countdown
                                   ; starts from

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: ghy_end_x16
;       Type: Subroutine
;   Category: Flight
;    Summary: The hyperspace countdown has ended: switch galaxy first if it was
;             the galactic hyperdrive's, then jump
;
; ------------------------------------------------------------------------------
;
; TT107 jumps here in place of its JMP TT18, when the on-screen countdown
; reaches zero.
;
; The Master switches galaxy at the galactic hyperdrive's key press, before a
; countdown of two. We count from 15, as the BBC Micro disc version does, and
; switch galaxy here instead, at the end of the countdown. Docking cancels a
; countdown without undoing anything, so with the switch left at the key press,
; a commander could press the key on the way into a station's slot and dock in
; the new galaxy without making the jump. In the Supernova, a save made there
; would put the doomed system's state back in every time it was loaded.
;
; ******************************************************************************

ghy_end_x16:

        bit     ghy_pend           ; If bit 7 of ghy_pend is clear, this is an
        bpl     @jump              ; ordinary countdown, so jump to @jump to
                                   ; make the jump

        stz     ghy_pend           ; This was the galactic hyperdrive's
                                   ; countdown, so clear the mark, as we are
                                   ; acting on it now

        jsr     ghy_go             ; Call ghy_go, the rest of the Master's Ghy
                                   ; in the screens bank, to spend the drive,
                                   ; clear our criminal record, rotate the
                                   ; galaxy's seeds, make the system nearest the
                                   ; middle of the new chart the present one,
                                   ; and set the jump's distance to zero, so it
                                   ; takes no fuel

@jump:

        jmp     TT18               ; Jump to TT18 to make the jump, returning
                                   ; from the subroutine using a tail call

; ******************************************************************************
;
;       Name: ghy_pend
;       Type: Variable
;   Category: Flight
;    Summary: Whether the hyperspace countdown that is running is the galactic
;             hyperdrive's
;
; ------------------------------------------------------------------------------
;
; Bit 7 is set by ghy_press_x16 when the galactic hyperdrive's countdown starts,
; and cleared by ghy_clear_x16 when any countdown starts through wW, and by
; ghy_end_x16 when the countdown ends. It lives in low RAM, as it is written in
; the screens bank and read in the main loop.
;
; ******************************************************************************

.segment "BSS"

ghy_pend:   .res 1

; ******************************************************************************
;
;       Name: ghy_press_x16
;       Type: Subroutine
;   Category: Flight
;    Summary: The galactic hyperdrive's key press: start its countdown from 15,
;             and nothing else
;
; ------------------------------------------------------------------------------
;
; Ghy jumps here in place of its INX, once it has found that the drive is
; fitted. It is in the screens bank with Ghy, so the JMP needs no bracket, and
; its RTS returns through the bracket that brought us into Ghy.
;
; The rest of Ghy, from the drive being spent to the new present system, now
; runs from ghy_go when the countdown ends (see ghy_end_x16).
;
; ******************************************************************************

.segment "SCRBANK"

ghy_press_x16:

        jsr     wW                 ; Call wW to start the hyperspace countdown
                                   ; from 15, as the BBC Micro disc version's
                                   ; Ghy does. wW goes through ghy_clear_x16,
                                   ; which clears ghy_pend, so we set it after

        lda     #%10000000         ; Set bit 7 of ghy_pend, so ghy_end_x16
        sta     ghy_pend           ; switches galaxy when the countdown ends

        lda     #116               ; Print recursive token 116 ("GALACTIC
        jmp     MESS               ; HYPERSPACE ") as an in-flight message, as
                                   ; the Master's Ghy did at the key press, and
                                   ; return from the subroutine using a tail
                                   ; call

; ---------------------------------------------------------------------------
; THE BANK
; ---------------------------------------------------------------------------
.segment "HYPHDR"
        .word   $A000              ; KERNAL LOAD header: the body lands here

.segment "HYPBANK"

.include "hyper_stars.inc"         ; hyp_dx / hyp_dy / hyp_rmax / hyp_r0 /
                                   ;   hyp_spawn / hyp_len

; hyper_body - the jump sequence. The first thing in the bank.
hyper_body:
        stz     hyp_wnow           ; the interruption: off, no frame planned,
        stz     hyp_inta           ;   no second flash pending
        stz     hyp_intb
        stz     hyp_wf2
        lda     QQ11
        beq     @first
        lda     hyp_wdone          ; MJP's second call after an INTERRUPTED
        beq     @hop               ;   jump: the arrival already happened in
        stz     hyp_wdone          ;   witchspace - nothing to show (MJP goes
        rts                        ;   on to RES2, the Thargoids, LOOK1)
@first: stz     hyp_wdone          ; (a stale flag must not swallow a hop)
        jsr     preroll            ; TT18's misjump decision, known now,
        jsr     interrupt_plan     ;   and where 3/4 of the warp falls
        lda     #0
@hop:   sta     hyp_mj             ; 0 = a jump; 3 = MJP's second call, the
        pha                        ;   short WITCHSPACE hop (the fallback)
        beq     @cleared           ; a JUMP arrives already cleared: TT18 ran
        lda     #0                 ;   TT66 (A = 0) right before LL164, and a
        jsr     TT66               ;   second one here would be a visible dash
@cleared:                          ;   blink. The MISJUMP (MJP: TT66 with 3)
                                   ;   still needs the space view's buffered
                                   ;   regime, so it clears
        lda     hyp_mj             ; recolour the two dust slots to a
        jsr     hyp_palette        ;   dull->bright WHITE ramp for the field
                                   ;   (not the system's warm dust tan), or
                                   ;   the witch violet for the hop
        ldx     #HYP_NSTAR-1       ; every star at rest: a point
:       lda     hyp_r0,x
        sta     hyp_rin,x
        sta     hyp_rout,x
        dex
        bpl     :-
        lda     hyp_rnd            ; the shake's LFSR must never be 0 (the
        bne     :+                 ;   bank loads zeroed; it free-runs after)
        lda     #$B5
        sta     hyp_rnd
:       stz     hyp_spd            ; the field starts frozen, and the decel
        stz     hyp_slow           ;   latch is CLEARED - the bank persists
                                   ;   across jumps, so a latch left set by
                                   ;   the last decel would ramp the next
                                   ;   jump's speed straight back to 0
        stz     hyp_bgi            ; the background starts black, on the
        stz     hyp_bgt            ;   blue ramp, no flash pending
        stz     hyp_flash
        stz     hyp_fcol           ; flashes white until the arrival says
        stz     hyp_pi
        lda     #PULSE_FRAMES
        sta     hyp_pc
        lda     #BG_UP
        sta     hyp_bgc
        lda     hyp_mj
        bne     @witch             ; witchspace: no appear beats (below)

        lda     #SP_HOLD           ; the sound: the crescendo held under
        jsr     snd_enter          ;   the still beats
        lda     #COL_DULL          ; --- appear: dull white points, still
        sta     hyp_col
        lda     #B_APPEAR
        sta     hyp_frames
@ap:    jsr     draw_frame
        dec     hyp_frames
        bne     @ap

        lda     #COL_MID           ; --- brighten: mid white points, still
        sta     hyp_col
        lda     #B_BRIGHT
        sta     hyp_frames
@br:    jsr     draw_frame
        dec     hyp_frames
        bne     @br

        lda     #COL_STREAK        ; --- white: full bright, STILL - the
        sta     hyp_col            ;   whole field is at white before a
        lda     #B_WHITE           ;   single streak grows
        sta     hyp_frames
@wh:    jsr     draw_frame
        dec     hyp_frames
        bne     @wh

        lda     #B_STRETCH         ; --- stretch: every streak grows BOTH
        sta     hyp_frames         ;   ways from its point - the inner end
        stz     hyp_sf             ;   toward the centre, the outer toward
@st:    jsr     step_stretch       ;   the edge - faster each frame; the
        jsr     draw_frame         ;   field stays anchored (no flow, no
        dec     hyp_frames         ;   shake, black background) until the
        bne     @st                ;   warp lets it go (the storyboard's
                                   ;   beat 2)
        lda     #SP_ENTRY          ; the sound: THE LAUNCH - the boom as the
        jsr     snd_enter          ;   streaks stretch; it hands over to the
        bra     @warp              ;   rumble itself

@witch: lda     #BG_TAB_LEN        ; --- THE WITCH HOP, the fallback (MJP's
        sta     hyp_bgt            ;   second call when the first did NOT
        lda     #BG_STEPS-1        ;   foresee the misjump: CTRL pressed only
        sta     hyp_bgi            ;   after the interruption frame): FLASH,
        lda     #FLASH_FRAMES      ;   then straight into a dark PURPLE
        sta     hyp_flash          ;   tunnel at FULL SPEED from its first
        lda     #COL_MID           ;   frame, violet streaks, and SHORT: a
        sta     hyp_col            ;   stumble after the step
        lda     #SPD_MAX
        sta     hyp_spd
        lda     #SP_TUNNEL         ; the sound: straight into the rumble
        jsr     snd_enter

        lda     #VOICE_ALIEN1      ; Start the first of the Thargoids' clips, as
        jsr     alien_say          ; the hop is in the colours of witchspace
                                   ; from its first frame

        lda     #B_WITCH
        bra     @warp2

@warp:  lda     #B_WARP            ; --- warp: the ramp (hyp_spd climbs to
@warp2: sta     hyp_frames         ;   SPD_MAX over its first frames), then
        lda     hyp_inta           ;   the full-speed tunnel; the misjump's
        sta     hyp_int            ;   interruption if it falls in here
@wa:    jsr     step_warp
        jsr     bg_up              ;   (the background climbs with it)
        jsr     warp_tick
        jsr     draw_frame
        dec     hyp_frames
        bne     @wa
        lda     hyp_mj             ; the witch hop has no jump length
        bne     @wadone
        lda     QQ8                ; ...plus the jump's length: 2 frames per
        asl     a                  ;   0.1 LY (a short hop 0, a 7 LY jump 140)
        beq     @wadone
        sta     hyp_frames
        lda     hyp_intb           ;   (or the interruption falls in here)
        sta     hyp_int
@wax:   jsr     step_warp
        jsr     warp_tick
        jsr     draw_frame
        dec     hyp_frames
        bne     @wax
@wadone:

        lda     hyp_mj             ; (witchspace flashes light purple, not
        ora     hyp_wnow           ;   white - and the claps' flashes can
        sta     hyp_fcol           ;   start in the decel)
        lda     #SP_DECEL          ; the sound: the wind-down, the thunder's
        jsr     snd_enter          ;   window opens - each clap a flash
        lda     #$FF               ; --- decelerate: hyp_spd ramps to 0,
        sta     hyp_slow           ;   the streaks keep flowing but slow,
        lda     #BG_DOWN           ;   and the background dims to black
        sta     hyp_bgc
        lda     #B_DECEL
        sta     hyp_frames
@de:    jsr     step_warp
        jsr     bg_down
        jsr     draw_frame
        dec     hyp_frames
        bne     @de

        lda     #SP_SETTLE         ; the sound: the claps roll on, the last
        jsr     snd_enter          ;   ending with the settle
        lda     #B_SETTLE          ; --- settle: pure gather to an even field
        sta     hyp_frames         ;   (no step_warp - it fought the pull-in)
@se:    jsr     step_gather
        lda     hyp_frames         ; the EXIT flash: the settle's last
        cmp     #FLASH_FRAMES      ;   FLASH_FRAMES frames, the arrival
        bne     @sd                ;   itself, after the thunder has died
        sta     hyp_flash

        lda     hyp_fcol           ; If hyp_fcol is non-zero then the flash is
        beq     @sd                ; the purple of an arrival in witchspace, so
        lda     #VOICE_ALIEN2      ; start the second of the Thargoids' clips
        jsr     alien_say          ; with it

@sd:    jsr     draw_frame
        dec     hyp_frames
        bne     @se
        stz     hyp_flash          ; the background straight back to black
        stz     hyp_bgi            ;   (not in a blank: the arrival's own
        jsr     bg_apply           ;   clear follows within the frame)
        jsr     shake_apply        ; hyp_spd is 0: the picture and the split
                                   ;   line are explicitly at rest on exit
        jsr     snd_off            ; the sound: silent by design already
                                   ;   (the last clap ends with the settle);
                                   ;   this is the safety net
        lda     hyp_wnow           ; an INTERRUPTED jump: the seed must
        beq     @nx                ;   agree - TT18's roll rigged certain
        lda     #$FF               ;   (RAND = 0, 255, 0, 0: m2 = 255
        sta     hyp_wdone          ;   whatever the carry, or CTRL released
        stz     RAND               ;   since) and MJP's second call marked a
        lda     #255               ;   no-op
        sta     RAND+1
        stz     RAND+2
        stz     RAND+3
@nx:
        pla
        sta     QQ11
        rts

; ---------------------------------------------------------------------------
; THE FORESEEN MISJUMP
; ---------------------------------------------------------------------------
; preroll - TT18's misjump roll, known now: DORND's sums on a copy of RAND
;   (result = RAND+1 + RAND+3 + the carry out of ROL(RAND)+RAND+2) for
;   either carry-in, since nothing between here and the roll touches the
;   RNG. hyp_pre nonzero = a misjump under some carry-in; the exit rigs
;   RAND so the seed's roll agrees, so the 1-in-256 carry ambiguity never
;   shows. The test lever forces it.
preroll:
        stz     hyp_pre
.if HYP_TEST_MISJUMP
        inc     hyp_pre
.endif
        ldy     #0
@c:     cpy     #1                 ; C = the carry-in under test (Y)
        lda     RAND
        rol     a
        adc     RAND+2
        lda     RAND+1
        adc     RAND+3
        cmp     #253
        bcc     :+
        inc     hyp_pre
:       iny
        cpy     #2
        bne     @c
        rts

; interrupt_plan - the interruption frame, THREE QUARTERS into the warp: the
;   warp is B_WARP frames then 2 x QQ8 more, so a quarter remains = B_WARP/4 +
;   QQ8/2 frames. hyp_inta / hyp_intb = the hyp_frames count at which it falls
;   inside the first loop / the extension (0 = not in that loop: hyp_frames
;   never reads 0 in a loop)
interrupt_plan:
        lda     QQ8
        lsr     a
        clc
        adc     #B_WARP/4
        sta     hyp_t              ; the quarter that remains
        lda     QQ8
        asl     a                  ; the extension's frames
        cmp     hyp_t
        bcc     @first             ; shorter than the quarter: the frame is
        lda     hyp_t              ;   in the first loop; else in the
        sta     hyp_intb           ;   extension
        rts
@first: sta     hyp_ln
        lda     hyp_t
        sec
        sbc     hyp_ln
        sta     hyp_inta
        rts

; warp_tick - every warp frame: the interruption at its frame (the
;   pre-rolled verdict, or CTRL held with PATG on - the author-names
;   route, checked here as TT18 will), then the second flash a few frames
;   after the first
warp_tick:
        lda     hyp_wf2
        beq     @chk
        dec     hyp_wf2
        bne     @r
        jmp     snd_clap           ; the second flash: a clap's lightning
@chk:   lda     hyp_int
        beq     @r
        cmp     hyp_frames
        bne     @r
        stz     hyp_int            ; once
        lda     hyp_pre
        bne     witch_now
        jsr     CTRLmc
        and     PATG
        bmi     witch_now
@r:     rts

; witch_now - the interruption: the first flash - a CLAP's lightning, the
;   audio and visual cue - the second planned 4-7 frames on, and the witch
;   colours from here - the purple pulse table (the ramp index is at its peak,
;   so the hue swaps under the flash), violet streaks, and purple lightning
;   and exit flash (hyp_fcol, set at the decel). The field keeps flowing: the
;   jump goes on, wrong
witch_now:
        lda     #$FF
        sta     hyp_wnow
        jsr     snd_clap           ; the first flash, with its thunder

        lda     #VOICE_ALIEN1      ; Start the first of the Thargoids' clips,
        jsr     alien_say          ; which is heard as the tunnel turns to the
                                   ; colours of witchspace

        jsr     rnd_step
        and     #3
        clc
        adc     #4
        sta     hyp_wf2
        lda     #BG_TAB_LEN
        sta     hyp_bgt
        lda     #COL_MID
        sta     hyp_col
        lda     #1
        jmp     hyp_palette

; ******************************************************************************
;
;       Name: alien_say
;       Type: Subroutine
;   Category: Sound
;    Summary: Start one of the Thargoids' clips on the PCM voice
;
; ------------------------------------------------------------------------------
;
; A mis-jump has two clips of the Thargoids from the voice bank. The first
; starts as the tunnel turns to the colours of witchspace, and the second starts
; with the flash of the arrival there and plays on into the flight that follows.
;
; The vertical blank interrupt tops up the voice's FIFO from the state that
; voice_play sets, so we hold interrupts off for the call, and the interrupt
; meets the new phrase's state complete.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The phrase to start: VOICE_ALIEN1 or VOICE_ALIEN2
;
; ******************************************************************************

alien_say:

        ldx     #ALIEN_VOL         ; Set X to the volume of the Thargoids' clips
                                   ; on the PCM voice

        php                        ; Store the processor flags on the stack and
        sei                        ; disable interrupts, so that the whole of
                                   ; the phrase's state is in place when the
                                   ; next vertical blank interrupt reads it

        jsr     voice_play         ; Start phrase A at volume X

        plp                        ; Retrieve the flags from the stack, which
                                   ; enables interrupts again

        rts                        ; Return from the subroutine

; ---------------------------------------------------------------------------
; the beats' per-frame steps (each walks every star)
; ---------------------------------------------------------------------------
; step_warp - the tunnel. Ramp the global speed (up until hyp_slow is set,
;   then down), and move every star: outer fast (accelerates with radius),
;   inner slower (the lag that stretches the streak). Outer clamps at rmax;
;   when the inner reaches rmax the streak has slid off and respawns.
step_warp:
        lda     hyp_slow           ; ramp hyp_spd toward SPD_MAX, or to 0
        bne     @down              ;   once the settle set hyp_slow
        lda     hyp_spd
        cmp     #SPD_MAX
        bcs     @sset
        adc     #SPD_STEP
        bra     @sset
@down:  lda     hyp_spd
        beq     @sset
        sec
        sbc     #SPD_STEP
@sset:  sta     hyp_spd
        lsr     a                  ; the inner speed's share of hyp_spd
        sta     hyp_v2             ;   (half - the outer keeps the whole)
        ldx     #HYP_NSTAR-1
@s:     lda     hyp_rout,x         ; --- outer: so = (ro >> RO_SH) + hyp_spd
        lsr     a
        .repeat RO_SH-1
        lsr     a
        .endrepeat
        clc
        adc     hyp_spd
        sta     hyp_so             ;   (kept: the slide-off speed below)
        adc     hyp_rout,x
        bcs     @clamp
        cmp     hyp_rmax,x
        bcc     @free
@clamp: lda     hyp_rmax,x         ; --- at the edge: the outer holds at rmax
        sta     hyp_rout,x         ;   and the inner slides off at the OUTER's
        lda     hyp_rin,x          ;   speed - no lag, no lingering line
        clc
        adc     hyp_so
        bcs     @respawn
        cmp     hyp_rmax,x
        bcs     @respawn
        sta     hyp_rin,x
        bra     @nx
@free:  sta     hyp_rout,x         ; --- in view: the inner lags, (ri >> RI_SH)
        lda     hyp_rin,x          ;   + hyp_v2, so the streak stretches
        lsr     a
        .repeat RI_SH-1
        lsr     a
        .endrepeat
        clc
        adc     hyp_v2
        adc     hyp_rin,x
        cmp     hyp_rmax,x         ; (cannot happen while the outer is free,
        bcs     @respawn           ;   but the guard is cheap)
        sta     hyp_rin,x
        bra     @nx
@respawn:
        lda     hyp_spawn,x        ; the streak is gone: a fresh SHORT one
        sta     hyp_rin,x          ;   near the centre - never a dot
        clc
        adc     hyp_len,x
        sta     hyp_rout,x
@nx:    dex
        bpl     @s
        rts

; step_stretch - the storyboard's beat 2, BOTH ENDS GROW: each streak
;   lengthens from its resting point, the outer end outward and the inner
;   end inward, by grow = 1 + (frame >> 4) (1 for the first 16 frames, 2
;   after) plus a share of its own radius (r >> 6: a far star stretches
;   more - perspective), the outer held inside rmax, the inner above
;   R_FLOOR. hyp_spd stays 0: no flow, no shake. THE KNOBS: the two shifts
;   and B_STRETCH. Over 26 frames a star at r 100 becomes a streak of
;   ~50..150; one at r 30 ~3..65.
step_stretch:
        lda     hyp_sf
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        inc     a
        sta     hyp_t              ; grow
        inc     hyp_sf
        ldx     #HYP_NSTAR-1
@s:     lda     hyp_rout,x         ; --- outer: += grow + (ro >> 6)
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        clc
        adc     hyp_t
        adc     hyp_rout,x
        bcs     @oclamp
        cmp     hyp_rmax,x
        bcc     @oset
@oclamp:
        lda     hyp_rmax,x
@oset:  sta     hyp_rout,x
        lda     hyp_rin,x          ; --- inner: -= grow + (ri >> 6), not
        lsr     a                  ;     below R_FLOOR
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        clc
        adc     hyp_t
        sta     hyp_ln
        lda     hyp_rin,x
        sec
        sbc     hyp_ln
        bcc     @ifloor
        cmp     #R_FLOOR
        bcs     @iset
@ifloor:
        lda     #R_FLOOR
@iset:  sta     hyp_rin,x
        dex
        bpl     @s
        rts

; step_gather - the settle: ease each star's inner and outer toward its
;   resting radius r0, so the warp resolves into an EVEN star field (the
;   arrival) rather than freezing wherever the streaks happened to
;   be. A point when both meet r0. THE EASE IS PROPORTIONAL - an eighth of the
;   gap per frame, at least 1 - because r0 now runs to the view's corners (160
;   px) and the tunnel leaves stars anywhere: a fixed 1 px/frame would not
;   arrive in the settle's 40 frames, and the field would freeze near where
;   the streaks had been, a blob with black corners. A star 150 px off its
;   rest is within 3 px of it after 30 frames; the min-1 step closes the rest.
;   THE STREAK SHRINKS PROPORTIONALLY too - a quarter of its length per frame,
;   at least 1 - and is reattached to the moved point. A fixed 3 px/frame
;   would make two kinds of star: a point travelling OUTWARD would outrun its
;   outer end and snap to a dot at once, and one travelling INWARD would drag
;   its whole line behind it. This way every streak collapses at the same
;   rate, in about a dozen frames, whichever way its point is going.
step_gather:
        ldx     #HYP_NSTAR-1
@s:     lda     hyp_rout,x         ; --- length: ln = ro - ri, then
        sec                        ;     ln -= max(1, ln >> 2)
        sbc     hyp_rin,x
        sta     hyp_ln
        beq     @pos               ; a point already
        lsr     a
        lsr     a
        bne     :+
        lda     #1
:       sta     hyp_t
        lda     hyp_ln
        sec
        sbc     hyp_t
        sta     hyp_ln
@pos:   lda     hyp_rin,x          ; --- position: the point eases toward r0
        cmp     hyp_r0,x
        beq     @att
        bcs     @idn
        lda     hyp_r0,x           ; below r0: up by (r0 - ri) >> 3
        sec
        sbc     hyp_rin,x
        jsr     eighth
        clc
        adc     hyp_rin,x
        sta     hyp_rin,x
        bra     @att
@idn:   sec                        ; above r0: down by (ri - r0) >> 3
        sbc     hyp_r0,x
        jsr     eighth
        sta     hyp_t
        lda     hyp_rin,x
        sec
        sbc     hyp_t
        sta     hyp_rin,x
@att:   lda     hyp_rin,x          ; --- reattach: outer = inner + ln, held
        clc                        ;     inside the view (r0 < rmax, so the
        adc     hyp_ln             ;     point itself always is)
        bcs     @cl
        cmp     hyp_rmax,x
        bcc     @os
@cl:    lda     hyp_rmax,x
@os:    sta     hyp_rout,x
        dex
        bmi     @done
        jmp     @s                 ; (the body outgrew a branch)
@done:  rts

; eighth - A = a gap -> A = max(1, gap >> 3)
eighth: lsr     a
        lsr     a
        lsr     a
        bne     :+
        lda     #1
:       rts

; ---------------------------------------------------------------------------
; draw_frame - every star as the line inner..outer along its ray, then the
;   vblank and the flip. The back buffer is cleared each frame by frame_flip,
;   so this is the clear-and-redraw model.
; ---------------------------------------------------------------------------
draw_frame:
        lda     hyp_col
        sta     COL
        ldx     #HYP_NSTAR-1
@star:  stx     hyp_i
        lda     hyp_rin,x
        jsr     endpoint
        lda     hyp_x
        sta     X1
        lda     hyp_xh
        sta     X1_HI
        lda     hyp_y
        sta     Y1
        ldx     hyp_i
        lda     hyp_rout,x         ; a point (rout = rin) is a zero-length line,
        jsr     endpoint           ;   and LOINQ writes major+1 = ONE pixel for
        lda     hyp_x              ;   it
        sta     X2
        lda     hyp_xh
        sta     X2_HI
        lda     hyp_y
        sta     Y2
        jsr     LOINQ
        ldx     hyp_i
        dex
        bpl     @star
        stz     DL                 ; the vblank, then present
@w:     lda     DL
        beq     @w
        jsr     shake_apply        ; inside the blank, BEFORE the flip: the
                                   ;   composer regs latch per line, so a
                                   ;   mid-frame write would tear the shift
        jsr     bg_apply           ;   (and a palette write mid-frame tears
                                   ;   a colour line)
        jsr     frame_flip
        lda     hyp_spd            ; the Trumbles slide to the screen's edges
        jsr     trumble_slide      ;   with the field's speed (their mover in
                                   ;   SCRBANK, through a resident bracket,
                                   ;   which is entered only while the hold
                                   ;   may have Trumbles: with none aboard
                                   ;   the call returns from its first
                                   ;   instruction, this bank still mapped)
        jmp     snd_frame          ; the sound's frame, AFTER the flip (a
                                   ;   few thousand cycles: not in the
                                   ;   blank), reading hyp_jolt

; endpoint - A = radius, X = star -> hyp_x (9-bit: hyp_xh carries bit 8),
;   hyp_y = centre + radius along the ray. Preserves X. The tables bound
;   each magnitude to its own side of the centre (left <= 160, right <=
;   159, up <= 92, down <= 91), so nothing under- or overflows.
endpoint:
        sta     hyp_r
        lda     hyp_dx,x
        jsr     scale              ; A = the x offset magnitude
        bit     hyp_d
        bmi     @xn
        clc                        ; rightward: 160..319, bit 8 carries
        adc     #CX
        sta     hyp_x
        lda     #0
        adc     #0
        sta     hyp_xh
        bra     @yy
@xn:    sta     hyp_m              ; leftward: CX - magnitude (>= 0)
        lda     #CX
        sec
        sbc     hyp_m
        sta     hyp_x
        stz     hyp_xh
@yy:    lda     hyp_dy,x
        jsr     scale
        bit     hyp_d
        bmi     @yn
        clc
        adc     #CY
        sta     hyp_y
        rts
@yn:    sta     hyp_m
        lda     #CY
        sec
        sbc     hyp_m
        sta     hyp_y
        rts

; scale - A = a signed direction fraction d (-127..127), hyp_r = the radius
;   -> A = |hyp_r * d| / 128, the offset MAGNITUDE (the caller applies the
;   sign from hyp_d: the 320 view's left reach is 160, past signed 8-bit).
;   The tables bound the magnitude so it fits a byte.
scale:
        sta     hyp_d
        bpl     :+
        eor     #$FF
        inc     a                  ; |d|
:       sta     hyp_m
        lda     #0
        sta     hyp_plo
        ldy     #8
@mul:   lsr     hyp_m              ; the classic shift-add: hyp_r * hyp_m
        bcc     :+
        clc
        adc     hyp_r
:       ror     a
        ror     hyp_plo
        dey
        bne     @mul
        asl     hyp_plo            ; product >> 7 = (hi << 1) | (lo >> 7)
        rol     a
        rts

; shake_apply - the rattle. Step the LFSR, mask a vertical offset (0..vmask
;   rows: a VSTART unit is 2 output lines = 1 row) by hyp_spd, write it to
;   the composer, and move the dash split's IRQ line by 2 lines per row so the
;   palette swap keeps landing on row 183 (366 + 0..6 stays under 512, so
;   the low byte alone changes - bit 8 is in IEN and untouched). VERA_CTRL
;   is restored to DCSEL0 (the line core's contract). Note: x16-irq's
;   [debug] split-latency meter reads the service scanline against a fixed
;   threshold, so it logs the shaken frames as "late" - telemetry only.
;   KNOB: shk_vmask by speed (below).
shake_apply:
        jsr     rnd_step           ; A = a fresh LFSR value
        ldx     hyp_spd
        and     shk_vmask,x        ; rows down
        sta     hyp_t
        sta     hyp_jolt           ; (the sound's tunnel reads it)
        ldy     #CTRL_DCSEL1
        sty     VERA_CTRL
        sta     VERA_DC_VSTART
        stz     VERA_CTRL          ; DCSEL0 / ADDRSEL0
        lda     hyp_t              ; the split follows: +2 lines per row
        asl     a
        clc
        adc     #<DASH_IRQLINE
        sta     VERA_IRQLINE_L
        rts

shk_vmask:  .byte 0, 1, 1, 1, 3, 3, 3, 3   ; by hyp_spd 0..SPD_MAX: max rows

; (the arrival flashes: the sound's clap plan - x16-hypsnd's clap_plan has
;  the shape the bank's flash_plan had, three or four, 4-11 frames apart,
;  counted back from the settle's end - writes hyp_flash at each clap; the
;  settle loop adds the exit flash on its last frames)

; rnd_step - the 8-bit Galois LFSR (x^8+x^4+x^3+x^2+1, period 255) the
;   shake and the sound's clap plan share; A = the new value
rnd_step:
        lda     hyp_rnd
        asl     a
        bcc     :+
        eor     #$1D
:       sta     hyp_rnd
        rts

; bg_apply - the background: palette entry 0 from the ramp table at hyp_bgi
;   (+ hyp_bgt selects blue / purple), or WHITE while a flash counts down
;   (in any beat: a clap's flash can land in the decel). In the blank, with
;   the shake, before the flip.
bg_apply:
        lda     hyp_flash
        beq     @ramp
        dec     hyp_flash
        ldx     #$FF               ; #FFF: GB = $FF, R = $0F
        ldy     #$0F
        lda     hyp_fcol
        beq     @write
        ldx     #$7E               ; the witchspace ARRIVAL: #B7E, a light
        ldy     #$0B               ;   purple rather than white; its opening
        bra     @write             ;   flash stays white
@ramp:  lda     hyp_bgi
        cmp     #BG_STEPS-1
        bcc     :+
        clc                        ; at the peak: entry 5 + the pulse index
        adc     hyp_pi
:       asl     a
        clc
        adc     hyp_bgt            ; + the table: 0 blue, BG_TAB_LEN purple
        tax
        ldy     bg_tab+1,x
        lda     bg_tab,x
        tax
@write: stz     VERA_CTRL
        lda     #<VRAM_PALETTE     ; entry 0
        sta     VERA_ADDR_L
        lda     #>VRAM_PALETTE
        sta     VERA_ADDR_M
        lda     #ADDRH_PAL
        sta     VERA_ADDR_H
        stx     VERA_DATA0         ; GB
        sty     VERA_DATA0         ; 0R
        rts

; bg_up / bg_down - one ramp step every BG_UP / BG_DOWN frames, clamped at
;   the table's ends; at the peak bg_up cycles the pulse instead
bg_up:  lda     hyp_bgi
        cmp     #BG_STEPS-1
        bcc     @climb
        dec     hyp_pc             ; the peak breathes: next hue every
        bne     @d                 ;   PULSE_FRAMES, wrapping
        lda     #PULSE_FRAMES
        sta     hyp_pc
        inc     hyp_pi
        lda     hyp_pi
        cmp     #PULSE_N
        bcc     @d
        stz     hyp_pi
        rts
@climb: dec     hyp_bgc
        bne     @d
        lda     #BG_UP
        sta     hyp_bgc
        inc     hyp_bgi
@d:     rts
bg_down:
        lda     hyp_bgi
        beq     @d
        dec     hyp_bgc
        bne     @d
        lda     #BG_DOWN
        sta     hyp_bgc
        dec     hyp_bgi
@d:     rts

; the tables, as VERA colour bytes (GB, 0R): five ramp entries black -> near
; peak, then the eight pulse hues the peak cycles through (the first is the
; peak itself: #25A)
bg_tab: .byte   $00,$00, $11,$00, $23,$01, $35,$02, $47,$02
                                   ; blue ramp: #000 #011 #123 #235 #247
        .byte   $5A,$02, $6B,$02, $7C,$02, $6C,$03, $5C,$04, $4B,$03, $39,$02, $4A,$02
                                   ; blue pulse: #25A #26B #27C #36C #45C
                                   ;   #34B #239 #24A - lighter, violet,
                                   ;   deep, home
        .byte   $00,$00, $01,$01, $02,$01, $03,$02, $14,$02
                                   ; purple ramp: #000 #101 #102 #203 #214
                                   ;   (the decel dims down through these)
        .byte   $16,$03, $17,$04, $27,$04, $27,$03, $26,$02, $15,$02, $04,$02, $15,$02
                                   ; purple pulse: #316 #417 #427 #327 #226
                                   ;   #215 #204 #215 - dark, a breath
                                   ;   lighter, darker, home

; hyp_palette - borrow the two dust slots for the field's dull-white ramp.
;   Entries 11 (DUST1) and 12 (DUST2) are consecutive in palette RAM, so one
;   address setup streams both: 11 = #AAA mid white (the brighten beat), 12 =
;   #666 dull white (the appear beat). VERA colour bytes are GB then 0R.
;   sys_pal_refresh repaints these on arrival, so nothing to restore here.
hyp_palette:                       ; A = 0 the white ramp, else the witch
        tax                        ;   violet
        stz     VERA_CTRL
        lda     #<(VRAM_PALETTE + 2*11)
        sta     VERA_ADDR_L
        lda     #>(VRAM_PALETTE + 2*11)
        sta     VERA_ADDR_M
        lda     #ADDRH_PAL         ; +1 increment, bit 16 = 1 (palette bank)
        sta     VERA_ADDR_H
        txa
        bne     @witch
        lda     #$AA               ; 11 DUST1 -> #AAA mid white  (GB = $AA,
        sta     VERA_DATA0
        lda     #$0A               ;                              0R = $0A)
        sta     VERA_DATA0
        lda     #$66               ; 12 DUST2 -> #666 dull white (GB = $66,
        sta     VERA_DATA0
        lda     #$06               ;                              0R = $06)
        sta     VERA_DATA0
        rts
@witch: lda     #$7F               ; witchspace: 11 -> #B7F violet, the
        sta     VERA_DATA0         ;   streak colour (COL_MID) on the dark
        lda     #$0B               ;   purple; 12 unused there
        sta     VERA_DATA0
        lda     #$2B
        sta     VERA_DATA0
        lda     #$06
        sta     VERA_DATA0
        rts

; --- state, in the bank (the bank file carries it zeroed)
hyp_rin:    .res HYP_NSTAR
hyp_rout:   .res HYP_NSTAR
hyp_frames: .res 1
hyp_sf:     .res 1                 ; step_stretch: frames into the stretch
hyp_spd:    .res 1                 ; the global field speed (0..SPD_MAX)
hyp_slow:   .res 1                 ; nonzero once the settle ramps it down
hyp_v2:     .res 1                 ; the inner speed's share of hyp_spd
hyp_so:     .res 1                 ; step_warp: this star's outer speed
hyp_t:      .res 1                 ; step_gather: the ease / shrink step
hyp_ln:     .res 1                 ; step_gather: the streak's length
hyp_rnd:    .res 1                 ; the shake's LFSR state (never 0)
hyp_jolt:   .res 1                 ; this frame's shake, rows (the sound)
hyp_mj:     .res 1                 ; QQ11 at entry: 0 a jump, 3 witchspace
hyp_pre:    .res 1                 ; the pre-rolled verdict: nonzero misjump
hyp_wnow:   .res 1                 ; the jump was interrupted (witch colours)
hyp_wdone:  .res 1                 ; ...and told TT18: the second call is a
                                   ;   no-op
hyp_inta:   .res 1                 ; the interruption frame in the first
hyp_intb:   .res 1                 ;   warp loop / the extension (0 = none)
hyp_int:    .res 1                 ; the one the running loop watches
hyp_wf2:    .res 1                 ; frames to the second flash (0 = none)
hyp_bgi:    .res 1                 ; the background ramp index (0 = black)
hyp_bgt:    .res 1                 ; the ramp table offset: 0 blue, 12 purple
hyp_bgc:    .res 1                 ; frames until the next ramp step
hyp_flash:  .res 1                 ; flash frames remaining
hyp_fcol:   .res 1                 ; flash colour: 0 white, else light purple
hyp_pi:     .res 1                 ; the pulse hue index
hyp_pc:     .res 1                 ; frames until the next hue
hyp_col:    .res 1                 ; the current streak colour
hyp_i:      .res 1
hyp_r:      .res 1
hyp_d:      .res 1
hyp_m:      .res 1
hyp_plo:    .res 1
hyp_x:      .res 1
hyp_xh:     .res 1                 ; bit 8 of hyp_x (the 320 view)
hyp_y:      .res 1
