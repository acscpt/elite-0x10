; ===========================================================================
; x16-launch.asm - THE LAUNCH SEQUENCE.
;
; The BBC's launch is LAUN: the launch sound, then HFS2 / HFS1 - eight sets of
; expanding rings, one circle a frame. TT110 calls LAUN before it resets the
; flight state, and HFS1 again afterwards as an EOR erase of the rings. Both
; names live here: LAUN is the resident stub into this bank; HFS1 (and HFS2,
; the name LL164's raw call site carries before its hyperspace patch) a bare
; rts - under clear-and-redraw there is nothing to erase.
;
; THE SEQUENCE: the launch tube IS the arrival's corridor - N_RECT receding
; 2:1 rectangles on the view centre, half-width 1280 / (depth + 4) - drawn
; STATIC for a beat; then ONE slot at a time lights, the farthest first,
; hopping toward us: white, then a second colour, quicker; then the launch:
; the sound, and the slots come at us ACCELERATING (the arrival's deceleration
; mirrored), a slot past the camera respawning at the far end - the STREAK;
; then the EXIT: the recycling stops, one last rectangle - the exit slot, lit -
; spawns deeper than the tube (D_EXIT, a longer table), the slots ahead of it
; stream out and vanish, and the exit slot alone grows past the camera.
; Then TT110 takes us to space.
;
; THE PALETTE: HFS2's TT66 with A = 0 loads the FLIGHT table (ttx66 keys
; window 0 on QQ11), and the palette is locked. The tube's base colour is the
; station's fixed blue, TEXT_C (slot 15), shared with the docking corridor and
; the bay (the BBC's red would decode to slot 7, which the flight table keys
; to the fitted laser); the lit colours are THEME_WHITE (1) and ORANGE (6) -
; the flight palette has no pure red.
;
; The frame is the hyper / hangar theatre's: draw into the back buffer,
; wait the vblank on DL, frame_flip. LOW RAM keeps the stub and the rts;
; the bank owns its state as .res (HiRAM loads zeroed).
; ===========================================================================

.include "x16-defs.inc"
.include "x16-mem.inc"
.include "voice.inc"               ; out/: the voice bank's phrase indices +
                                   ;   lengths in vblanks (build_voice.py)

.import laun_push, tok_pop         ; x16-bank - the BANK_LAUNCH bracket
.import TT66                       ; the seed: clear + border + view type
.import NOISE                      ; x16-sound: the Master's sound engine
.import LOINQ, HLOIN               ; x16-draw: the FX line core + its
                                   ;   horizontal fast path (9-bit x)
.import frame_flip                 ; x16-draw: present + swap + clear
.import nova_here                  ; x16-missions: bit 7 set in the system whose
                                   ;   sun is going supernova (no voice cue)
.import voice_play                 ; x16-sound: the PCM voice ("launch when
                                   ;   ready", timed to the hops)
.import dash_pwr                   ; x16-dash: the console latch (the strike
                                   ;   drops it)
.import dashbars_update            ; x16-dash: the bars at their live levels
.import dashbars_dim               ;   bars X.. dark (level 0)
.import mnemonic_update            ;   the lamps' live frames
.import mnemonic_dim               ;   lamps X.. dim
.import missile_show, missile_dim  ;   the missile row: its icon's z, and
                                   ;   the icon over empty slots
.import compass_hide               ;   the compass dot
.import scanner_live, scanner_hide ; x16-draw: the dish (parked, docked),
                                   ;   past the latch's gate
.import msblob                     ; the seed: the missile blocks from the
                                   ;   count (the live row)
.import mus_fade_step              ; x16-zsm: a frame of the docking fade
                                   ;   (the docked bank)
.import bank_call                  ; x16-bank: the shared bracket, to reach it
.importzp X1, Y1, X2, Y2           ; the line endpoints (BBC view coords)
.importzp X1_HI, X2_HI             ; their ninth bits (consumed per call)
.importzp COL                      ; the line colour (a direct-slot marker)
.importzp DL                       ; the vblank ticker (WSCAN's flag)
.importzp QQ11                     ; the view type (HFS2's save / restore)
.import VOL                        ; the Master's 0-7 volume (the spool)
.import DNOIZ                      ; sound disabled ("Q")

.export LAUN                       ; TT110's JSR LAUN: the seed's name, ours
.export HFS1, HFS2                 ; the rings' names the seed still calls

; ---------------------------------------------------------------------------
; LOW RAM: the stub
; ---------------------------------------------------------------------------
.segment "CODE"

LAUN:
        jsr     laun_push
        jsr     launch_body
        jmp     tok_pop

; HFS1 - TT110's second call, the BBC's erase of the rings: nothing to
; erase. HFS2 - LL164's name for the tunnel before its scaffold patch sends
; the jump to the hyper bank; the reclaim imports it, so it resolves here.
HFS1:
HFS2:   rts

; ---------------------------------------------------------------------------
; THE BANK
; ---------------------------------------------------------------------------
.segment "LAUNHDR"
        .word   $A000              ; KERNAL LOAD header: the body lands here

.segment "LAUNBANK"

VP_X          = 160                ; the vanishing point: the view centre,
VP_Y          = VIEW_YC            ;   as the arrival's (92)
N_RECT        = 8                  ; the slots (the arrival's corridor)
R_SPACING     = 8                  ;   their spacing in depth
D_FAR         = 63                 ;   the far end
HOLD_FRAMES   = 150                ; the static beat (2.5 s: the spool, and
                                   ;   the console striking on, before the
                                   ;   voice comes in; 60 before the console)
HOP_FRAMES    = 5                  ; each slot lit, the white walk (8 x 5)
HOP2_FRAMES   = 3                  ;   the second colour, quicker (8 x 3)
STREAK_FRAMES = 120                ; the accelerating streak (2 s), then
D_EXIT        = 127                ;   the exit slot spawns here (corr_w's end)
D_OFF         = $FF                ; a slot's depth once past the camera in
                                   ;   the exit phase: not drawn, not stepped
V0            = 2                  ; sixteenths of a depth unit a frame at
V_MAX         = 40                 ;   the launch, and the ceiling
ACCEL_EVERY   = 4                  ; frames per speed step
COL_STATION   = $80 | 15           ; TEXT_C #48F: the tube's base colour, the
                                   ;   station's fixed blue (x16-hangar's
                                   ;   SLOT_STATION, the corridor and bay)
COL_WHITE     = $80 | 1            ; THEME_WHITE, a direct-slot marker
COL_LIT2      = $80 | 6            ; ORANGE (LASER0)
COL_EXIT      = COL_WHITE          ; the exit slot (green would be
                                   ;   $80 | 5, SHIP4)
NO_LIT        = $FF                ; lau_lit: no slot lit
; THE VOICE CUE: "launch when ready" starts so that it ENDS with the second
; hop - the frame before the acceleration and the launch sound. The pre-launch
; phase is the beat plus the two walks; the cue fires VOICE_LWR_FRAMES before
; its end (one frame earlier still: the IRQ starts it on the next tick). A
; longer phrase needs a longer beat - the assert says so.
PRE_FRAMES    = HOLD_FRAMES + N_RECT * (HOP_FRAMES + HOP2_FRAMES)
VOICE_AT      = PRE_FRAMES - VOICE_LWR_FRAMES - 1
.assert VOICE_AT >= 0, error, "the voice phrase outlasts the pre-launch phase: raise HOLD_FRAMES"
VOICE_VOL     = 9                  ; the prompt's PCM volume, 0-15. VERA's curve
                                   ;   is near-log, about three steps a halving

; THE CONSOLE: the dials go down once the ship has settled in the bay, right,
; left, centre, over two seconds, and strike back on in the tube, left, right
; and the centre radar, flickering, before the voice. Both ends of the
; console's life are scripts of (frame, action) pairs here, one interpreter,
; pwr_tick, and seven actions: a panel's dark look or its live one - the left
; (its bars, lamps, the missile row), the right (bars, lamps, the compass),
; the scanner - and the latch down. THE POWER-DOWN, pwr_off_body, is its own
; frame loop over the landed frame (the hangar calls it through the shared
; bracket): the latch up, then each panel in turn stutters and goes out. THE
; STRIKE runs off the tube's frame loop (vsync_flip) through the static beat:
; the dash has been dark since the settle (dash_dark in x16-draw: bars at
; level 0, lamps dim, the missile row's icon over empty slots, scanner and
; compass hidden), the tube's own TT66 leaves it so, and each panel in turn
; flickers like a tube striking - on 2, off 3, on 2, a long off, on 2, off 5,
; then on. An OFF is the dark look again, not a blank, so the dim tracks,
; boxes and slots hold under it. The last ON drops the latch, and the cut to
; space lights the dash as it always did. No palette; the printed panel never
; moves. The panels end at 36, 88 and 140: the voice comes at VOICE_AT (146).
PWR_LEFT_AT   = 4                  ; the strike: the left panel's first flash
PWR_RIGHT_AT  = 56                 ;   the right's
PWR_SCAN_AT   = 108                ;   the scanner's
PWR_STRIKE    = 32                 ;   a strike's length: its last ON
PWR_OFF_R     = 10                 ; the power-down: the right goes first
PWR_OFF_L     = 50                 ;   then the left
PWR_OFF_S     = 95                 ;   then the scanner
PWR_OFF_LEN   = 120                ;   over two seconds
PWR_L0        = 0                  ; the actions: group * 2 + on
PWR_L1        = 1
PWR_R0        = 2
PWR_R1        = 3
PWR_S0        = 4
PWR_S1        = 5
PWR_LIVE      = 6                  ; the latch down: the console is powered
PWR_END       = $FF                ; a script's end, in the frame column
PWR_RBAR      = 4                  ; the right column's first bar: SP (the
                                   ;   bars run FS AS FU LT SP E1-E4,
                                   ;   build_dashbars.py's order)
PWR_RLAMP     = 3                  ; the right's first lamp: S (C A E S D M,
                                   ;   build_mnemonics.py's BOXES)
.assert PWR_SCAN_AT + PWR_STRIKE < VOICE_AT, error, "the console strikes on after the voice: raise HOLD_FRAMES"
.assert PWR_OFF_S + 6 < PWR_OFF_LEN, error, "the console's power-down outruns its loop"

.macro  PWRSTRIKE at, on, off      ; a panel striking on, from frame at:
        .byte   at,      on        ;   flicker, flicker, ....., flicker, on
        .byte   at + 2,  off
        .byte   at + 5,  on
        .byte   at + 7,  off
        .byte   at + 25, on
        .byte   at + 27, off
        .byte   at + PWR_STRIKE, on
.endmacro
.macro  PWRDIE at, off, on         ; a panel going out, from frame at: a
        .byte   at,      off       ;   stutter, then out
        .byte   at + 3,  on
        .byte   at + 6,  off
.endmacro

; THE SOUND OF THE STRIKE, a console powering up: four relay clicks over a
; steady 425 Hz standby tone (0 to 0.3 s); a saw-like buzz whose fundamental
; climbs from 135 to 290 Hz over 1.2 s, its second harmonic level with the
; first, under a broadband hiss that swells to a peak and is cut; then the
; buzz fading out while it still rises. Three PSG voices from the free block
; do the gesture - 6 to 8: the effects own 3 to 5, the spool 0 to 2, and no
; music plays in the tube - timed to the panels: the clicks on the left
; panel's four flashes with the standby tone under them (voice 7, a triangle);
; the buzz (voice 6 a saw, voice 7 its octave 3 dB under) from the right
; panel's first flash, rising through the scanner's; the hiss (voice 8, the
; clicks' noise) swelling from the buzz's start, cut at SND_CUT_AT; the buzz
; fading from SND_DECAY_AT, silent before the voice. pwr_snd_tick runs the
; glides and ramps a frame at a time and writes the three voices (the level
; less the VOL attenuation, silent under Q: the spool's rule and its sp_att,
; set a moment before); the script's sound actions set them going. Every
; number here is a lever.
SV_BUZZ       = 6                  ; PSG 6: the buzz, a saw
SV_OCT        = 7                  ; PSG 7: its octave (the standby tone first)
SV_HISS       = 8                  ; PSG 8: noise - the clicks, then the hiss
W_TRI         = %10000000          ; PSG triangle
F_BUZZ0       = 362                ; 135 Hz (0.3725 Hz a unit)...
F_BUZZ_STEP   = 5                  ;   +5 a frame: 290 Hz by the end
F_TONE        = 1141               ; the standby tone, 425 Hz
F_NOISE       = $F000              ; the noise's clock, high: white (the
                                   ;   PSG holds a random sample a period,
                                   ;   so a low clock is a buzz, not a hiss)
L_CLICK       = 50                 ; a click's level, of 63...
L_CLICK_FALL  = 18                 ;   falling this much a frame: three frames
L_TONE        = 20                 ; the standby tone's level
L_BUZZ_MAX    = 36                 ; the buzz's level...
L_BUZZ_RISE   = 4                  ;   reached at this a frame
L_BUZZ_FALL   = 3                  ;   and left at this a frame
L_OCT_UNDER   = 6                  ; the octave 3 dB under (half a dB a step)
L_HISS_MAX    = 32                 ; the hiss's peak, at a step a frame
SND_CUT_AT    = 120                ; the hiss cut (frame)
SND_DECAY_AT  = 125                ; the buzz fades from here
PS_TONE       = %00000001          ; ps_mode: the standby tone on voice 7
PS_BUZZ       = %00000010          ;   the buzz rising (voice 7 its octave)
PS_HISS       = %00000100          ;   the hiss swelling
PS_DECAY      = %00001000          ;   the buzz fading
PS_CLICK      = %00010000          ;   a click falling
PS_END        = %00100000          ;   the silence to write, then rest
.assert SND_DECAY_AT + L_BUZZ_MAX / L_BUZZ_FALL < VOICE_AT, error, "the console's sound runs into the voice"

; THE SPOOL: the hyperspace engine's vocabulary at a third of its size - a
; noise bed and two detuned saws, the engines - on the PSG voices the jump
; uses (0-2; the effect engine owns 3-5, and the docking music is silent at
; launch). Through the beat and the hops the bed's clock and the engines'
; pitch climb and the levels swell (PRE: a frame a step); at the launch the
; levels surge and the climb goes on, slower (STREAK); in the exit the levels
; fade out (EXIT) and everything is written silent at the end. The Master's
; VOL attenuates every level (the effect engine's own table); Q silences.
; Every write is main-thread, inside the frame loop, through ADDR0 - which the
; drawers program afresh (the hyper's contract).
SV_BED        = 0                  ; PSG 0: noise, the engine bed
SV_ENGA       = 1                  ; PSG 1: saw, the engine tone
SV_ENGB       = 2                  ; PSG 2: saw, detuned - the beat against it
N_LO          = 300                ; the bed's clock at the start...
N_STEP        = 4                  ;   +4 a frame through PRE (736 by launch)
N_STEP_STREAK = 2                  ;   +2 a frame through the streak
F_LO          = 148                ; the engines: 55 Hz at the start...
F_DETUNE      = 5                  ;   B sits ~2 Hz above A
L_BED_MAX     = 18                 ; the bed's level, of 63 (before VOL)
L_ENG_MAX     = 27                 ; the engines'
LBED_EVERY    = 6                  ; frames a level step, the bed (18 by 108)
LENG_EVERY    = 4                  ;   the engines (27 by 108)
FADE_EVERY    = 2                  ; the exit: a level step down every 2
SURGE         = 4                  ; the launch: both levels jump by this
W_SAW         = %01000000          ; PSG waveforms
W_NOISE       = %11111111
PSG_BASE_M    = $F9                ; PSG voice N = VRAM $1F9C0 + N*4
PSG_BANK_INC  = $11                ;   bank 1, +1 auto-increment

; corr_w - half-width by depth: 1280 / (d + 4) (the arrival's table, twice
; as deep: the exit slot starts at D_EXIT, 9 px across).
corr_w:
.repeat 128, i
        .byte   .min(1280 / (i + 4), 255)
.endrepeat

lau_d:      .res N_RECT+1          ; each slot's depth, the exit slot last
lau_n:      .res 1                 ; the slots in play (N_RECT, +1 at the exit)
lau_exit:   .res 1                 ; the exit phase: no respawn, D_OFF instead
lau_t:      .res 1                 ; the sequence clock in frames (saturates)
sp_phase:   .res 1                 ; the spool: 0 PRE, 1 STREAK, 2 EXIT
sp_bed:     .res 2                 ;   the bed's clock
sp_eng:     .res 2                 ;   the engines' frequency (B = +F_DETUNE)
sp_lbed:    .res 1                 ;   the bed's level
sp_leng:    .res 1                 ;   the engines' level
sp_c1:      .res 1                 ;   the bed's cadence counter (the fade's)
sp_c2:      .res 1                 ;   the engines' (the streak's parity)
sp_att:     .res 1                 ;   this frame's attenuation (VOL, Q)
lau_acc:    .res 1                 ; the speed's fractional accumulator
lau_v:      .res 1                 ; speed, sixteenths of a depth unit / frame
lau_accel:  .res 1                 ; frames until the next speed step
lau_frames: .res 1                 ; frames left in the glide
lau_cnt:    .res 1                 ; tube_frames: frames left
lau_hop:    .res 1                 ; hop: frames a slot stays lit
lau_lit:    .res 1                 ; the lit slot (NO_LIT: none)
lau_litcol: .res 1                 ;   and its COL marker
lau_col:    .res 1                 ; the tube's base COL marker
lau_i:      .res 1                 ; tube_draw: the slot index
lau_step:   .res 1                 ; tube_step: this frame's integer step
lau_w:      .res 1                 ; slot_geom: this slot's half-width
lau_h:      .res 1                 ;   and half-height
lau_xl:     .res 1                 ; the clipped left x (9-bit: lau_xlh)
lau_xlh:    .res 1
lau_xr:     .res 1                 ; the clipped right x
lau_xrh:    .res 1
lau_yt:     .res 1                 ; the clipped top y
lau_yb:     .res 1                 ;   and bottom
lau_edges:  .res 1                 ; bit 0 top, 1 bottom, 2 left, 3 right: ON
pwr_ix:     .res 1                 ; the console script: the next entry
pwr_t:      .res 1                 ;   and its clock, in frames
pwr_fade:   .res 1                 ; the power-down: the music still fading
ps_mode:    .res 1                 ; the strike's sound: its state bits (PS_*),
                                   ;   0 silent
ps_f6:      .res 2                 ;   the buzz's frequency (voice 7 doubles it)
ps_l6:      .res 1                 ;   the buzz's level
ps_l7:      .res 1                 ;   voice 7's level (the tone, the octave)
ps_l8:      .res 1                 ;   the noise voice's level

; launch_body - the sequence. In: docked, TT110 about to reset the flight
; state. Out: the last frame presented; TT110 and LOOK1's TT66 follow.
launch_body:
        lda     QQ11               ; HFS2's dance: the space view's clear and
        pha                        ;   border (the flight palette loads), the
        lda     #0                 ;   docked view type back for RES2 and co
        jsr     TT66
        pla
        sta     QQ11
        jsr     title_wipe         ;   minus the view name TT66 printed
        lda     #COL_STATION       ; the base colour: the station's fixed blue,
        sta     lau_col            ;   the arrival's own
        ldx     #N_RECT-1          ; the slots, evenly spaced in depth: slot
        lda     #D_FAR             ;   N_RECT-1 the farthest, 0 the nearest
@init:  sta     lau_d,x
        sec
        sbc     #R_SPACING
        dex
        bpl     @init
        lda     #N_RECT
        sta     lau_n
        stz     lau_exit
        stz     lau_t
        stz     pwr_t              ; the console's strike from its top
        lda     #PWR_ON_IX
        sta     pwr_ix
        stz     ps_mode            ;   its sound at rest
        jsr     spool_init         ; the engines start to spool
        lda     #NO_LIT            ; --- the tube, static, a beat
        sta     lau_lit
        ldx     #HOLD_FRAMES
        jsr     tube_frames
        lda     #COL_WHITE         ; --- the white walk toward us
        sta     lau_litcol
        lda     #HOP_FRAMES
        sta     lau_hop
        jsr     hop
        lda     #COL_LIT2          ; --- the second colour, quicker
        sta     lau_litcol
        lda     #HOP2_FRAMES
        sta     lau_hop
        jsr     hop
        ldy     #8                 ; --- the launch: solaun (the BBC's cue,
        jsr     NOISE              ;   at the launch moment), and the
        lda     #1                 ;   engines surge and climb on
        sta     sp_phase
        lda     sp_lbed
        clc
        adc     #SURGE
        sta     sp_lbed
        lda     sp_leng
        clc
        adc     #SURGE
        sta     sp_leng
        stz     lau_acc            ;   the slots come at us, faster and faster
        lda     #V0
        sta     lau_v
        lda     #ACCEL_EVERY
        sta     lau_accel
        lda     #STREAK_FRAMES     ; --- the streak: the tube recycling
        sta     lau_frames
@glide: jsr     tube_draw
        jsr     vsync_flip
        jsr     tube_step
        dec     lau_frames
        bne     @glide
        lda     #D_EXIT            ; --- the exit slot spawns deep, lit;
        sta     lau_d+N_RECT       ;   nothing respawns; the slots ahead
        lda     #N_RECT+1          ;   stream out; the exit slot alone
        sta     lau_n              ;   comes close and passes
        sta     lau_exit
        lda     #N_RECT
        sta     lau_lit
        lda     #COL_EXIT
        sta     lau_litcol
        lda     #2                 ;   the engines fade as we leave
        sta     sp_phase
        lda     #FADE_EVERY
        sta     sp_c1
@exit:  jsr     tube_draw
        jsr     vsync_flip
        jsr     tube_step
        lda     lau_d+N_RECT
        cmp     #D_OFF
        bne     @exit              ; until the exit slot has passed us
        jmp     spool_off          ; silence: space has no engine note

; tube_frames - X frames of the tube as it stands (lau_lit picks the lit
; slot, if any).
tube_frames:
        stx     lau_cnt
@f:     jsr     tube_draw
        jsr     vsync_flip
        dec     lau_cnt
        bne     @f
        rts

; hop - the lit slot walks from the farthest to the nearest, each held
; lau_hop frames in lau_litcol; then none is lit.
hop:
        lda     #N_RECT-1
        sta     lau_lit
@s:     ldx     lau_hop
        jsr     tube_frames
        dec     lau_lit
        bpl     @s
        lda     #NO_LIT
        sta     lau_lit
        rts

; vsync_flip - the vblank, then present (a frame that runs long lands on
; the next one).
vsync_flip:
        stz     DL
:       lda     DL
        beq     :-
        jsr     frame_flip
        jsr     spool_tick         ; the engines, a frame on
        jsr     pwr_tick           ; the console script (this frame's entries)
        lda     lau_t              ; the sequence clock: the voice cue fires
        cmp     #$FF               ;   on its frame (the clock saturates -
        beq     @done              ;   the sequence outruns a byte)
        inc     lau_t
        cmp     #VOICE_AT
        bne     @done
        bit     nova_here          ; not where the sun is going supernova
        bmi     @done              ;   (x16-missions): there is nothing
                                   ;   leisurely about that launch
        lda     #VOICE_LWR
        ldx     #VOICE_VOL
        jsr     voice_play
@done:  rts

; ---------------------------------------------------------------------------
; THE CONSOLE: the power-down and the strike
; ---------------------------------------------------------------------------

; pwr_off_body - the console's power-down, over the landed frame: the latch
; up, then frames (the vblank on DL, as the hangar's own loops) running the
; power-down script, and under it the docking music's fade, a frame of each
; per blank, until the script's two seconds are up AND the music is silent
; (the fade is two seconds, x16-zsm, and runs here). In: the hangar's settle
; or its BBC bay, through the shared bracket (bank_call: A, X, Y free). Out:
; the dash dark, as dash_refresh will keep it from BAY on, and the music
; silent, so DOENTRY's own fade call returns at once.
.export pwr_off_body
pwr_off_body:
        lda     #$FF
        sta     dash_pwr
        stz     pwr_t
        lda     #PWR_OFF_IX
        sta     pwr_ix
@f:     stz     DL                 ; the vblank
:       lda     DL
        beq     :-
        jsr     pwr_tick           ; the panels, a frame of the script
        jsr     mus_fade_x16       ; the music, a frame of its fade (A = 0
        sta     pwr_fade           ;   once silent, or never playing)
        lda     pwr_t
        cmp     #PWR_OFF_LEN
        bcc     @f                 ; the script's two seconds...
        lda     pwr_fade
        bne     @f                 ;   ...and the fade, to silence
        rts

; mus_fade_x16 - a frame of the docking fade: x16-zsm's step, in the docked
; bank, through the shared bracket, which returns to OUR caller with the
; step's A. The step follows the blank, as it must (its level rewrite masks
; interrupts for some 32 lines).
mus_fade_x16:
        jsr     bank_call
        .word   mus_fade_step
        .byte   BANK_DOCKED

; pwr_tick - a frame of the console script: every entry of the script
; (from its base, pwr_ix, to its PWR_END) whose frame is this one (pwr_t)
; acts, in table order - the table need not be sorted, so the sound's
; entries can sit together after the panels' - then the sound's frame,
; then the clock steps.
pwr_tick:
        ldx     pwr_ix
@e:     lda     pwr_script,x       ; the entry's frame
        cmp     #PWR_END
        beq     @done              ; the script's end
        cmp     pwr_t
        bne     @next
        lda     pwr_script+1,x     ; due: the action
        phx
        jsr     pwr_act
        plx
@next:  inx
        inx
        bra     @e
@done:  jsr     pwr_snd_tick       ; the sound, a frame on
        lda     pwr_t              ; the clock steps, and SATURATES: the
        cmp     #$FF               ;   tube runs it past a byte (the beat,
        beq     :+                 ;   the hops, the streak, the exit), and
        inc     pwr_t              ;   a wrap replayed the strike's script
:       rts                        ;   from frame 0 under the streak

; pwr_act - one action, A: a panel's dark look or its live one, or the
; latch down. The resident dash routines do the work (they are what
; dash_refresh calls); the launch bank only sequences them.
pwr_act:
        asl     a
        tax
        jmp     (pwr_acts,x)
pwr_acts:
        .word   pwr_l0, pwr_l1, pwr_r0, pwr_r1, pwr_s0, pwr_s1, pwr_live
        .word   pwr_snd_click, pwr_snd_tone, pwr_snd_buzz, pwr_snd_cut
        .word   pwr_snd_decay
PWR_SND_CLICK = 7                  ; the sound's actions (the table's order)
PWR_SND_TONE  = 8
PWR_SND_BUZZ  = 9
PWR_SND_CUT   = 10
PWR_SND_DECAY = 11

pwr_l0: ldx     #0                 ; the left dark - every bar and lamp: the
        jsr     dashbars_dim       ;   right is dark whenever the left is -
        ldx     #0                 ;   and the missile row's icon over
        jsr     mnemonic_dim       ;   empty slots
        jmp     missile_dim
pwr_l1: jsr     pwr_r1             ; the left live: everything live, then the
                                   ;   right dark again (its own off, below)
pwr_r0: ldx     #PWR_RBAR          ; the right dark: SP E1-E4, S D M, the
        jsr     dashbars_dim       ;   compass dot
        ldx     #PWR_RLAMP
        jsr     mnemonic_dim
        jmp     compass_hide
pwr_r1: jsr     dashbars_update    ; live: the bars at their levels, the lamps
        jsr     mnemonic_update    ;   per the flags, the missile row from
        jsr     msblob             ;   the count (the seed's), its icon
        jmp     missile_show
pwr_s0: jmp     scanner_hide       ; the scanner dark
pwr_s1: jmp     scanner_live       ;   and live: the dish, parked (docked)
pwr_live:
        stz     dash_pwr           ; powered: dash_refresh lights the dash
        rts                        ;   from the cut to space on

; --- the sound's actions: they set the state, pwr_snd_tick plays it ----
pwr_snd_click:
        lda     #L_CLICK           ; a click: the noise voice up, to fall
        sta     ps_l8
        lda     ps_mode
        ora     #PS_CLICK
        sta     ps_mode
        rts
pwr_snd_tone:
        lda     #L_TONE            ; the standby tone on voice 7
        sta     ps_l7
        lda     ps_mode
        ora     #PS_TONE
        sta     ps_mode
        rts
pwr_snd_buzz:
        lda     #<F_BUZZ0          ; the buzz from its low, rising; voice 7
        sta     ps_f6              ;   gives up the tone for the octave; the
        lda     #>F_BUZZ0          ;   hiss from nothing
        sta     ps_f6+1
        stz     ps_l6
        stz     ps_l7
        stz     ps_l8
        lda     ps_mode
        and     #<~(PS_TONE | PS_CLICK)
        ora     #PS_BUZZ | PS_HISS
        sta     ps_mode
        rts
pwr_snd_cut:
        stz     ps_l8              ; the hiss cut
        lda     ps_mode
        and     #<~PS_HISS
        sta     ps_mode
        rts
pwr_snd_decay:
        lda     ps_mode            ; the buzz fades from here
        ora     #PS_DECAY
        sta     ps_mode
        rts

; pwr_snd_tick - a frame of the sound: the three voices written as the
; state stands (so an action's level is heard the frame it is set), then
; the state moves on: a click falls, the hiss swells, the buzz glides and
; rises or fades - its end leaves silence to write the next frame, after
; which the sound rests. Nothing while silent.
pwr_snd_tick:
        lda     ps_mode
        bne     :+
        rts                        ; silent: nothing to play or write
:       jsr     pwr_snd_flush      ; this frame's state to the chip, then
                                   ;   the state moves on for the next
        lda     ps_mode
        bit     #PS_END
        beq     :+
        stz     ps_mode            ; the silence written: at rest
        rts
:       bit     #PS_CLICK          ; --- a click falling
        beq     @nclick
        lda     ps_l8
        sec
        sbc     #L_CLICK_FALL
        bcs     :+
        lda     #0
:       sta     ps_l8
        bne     @nclick            ; still falling
        lda     ps_mode            ; fallen: the click is over
        and     #<~PS_CLICK
        sta     ps_mode
@nclick:
        lda     ps_mode            ; --- the hiss swelling, a step a frame
        bit     #PS_HISS
        beq     @nhiss
        lda     ps_l8
        cmp     #L_HISS_MAX
        bcs     @nhiss
        inc     ps_l8
@nhiss: lda     ps_mode            ; --- the buzz
        bit     #PS_BUZZ
        beq     @out
        lda     ps_f6              ; the glide, up
        clc
        adc     #F_BUZZ_STEP
        sta     ps_f6
        bcc     :+
        inc     ps_f6+1
:       lda     ps_mode
        bit     #PS_DECAY
        bne     @fall
        lda     ps_l6              ; rising to its level
        cmp     #L_BUZZ_MAX
        bcs     @oct
        clc
        adc     #L_BUZZ_RISE
        sta     ps_l6
        bra     @oct
@fall:  lda     ps_l6              ; fading...
        sec
        sbc     #L_BUZZ_FALL
        bcs     :+
        lda     #0
:       sta     ps_l6
        bne     @oct
        stz     ps_l7              ; ...gone: the next frame writes the
        stz     ps_l8              ;   silence and rests
        lda     #PS_END
        sta     ps_mode
        rts
@oct:   lda     ps_l6              ; the octave 3 dB under the buzz
        sec
        sbc     #L_OCT_UNDER
        bcs     :+
        lda     #0
:       sta     ps_l7
@out:   rts

; pwr_snd_flush - the three voices written from the state: frequency, the
; level less the attenuation (sp_level: the spool's rule and its sp_att,
; set a moment before), both speakers, waveform.
pwr_snd_flush:
        ldx     #SV_BUZZ           ; 6 the buzz
        jsr     psg_point
        lda     ps_f6
        sta     VERA_DATA0
        lda     ps_f6+1
        sta     VERA_DATA0
        lda     ps_l6
        jsr     sp_level           ; (the spool's attenuation, this frame's)
        sta     VERA_DATA0
        lda     #W_SAW
        sta     VERA_DATA0
        ldx     #SV_OCT            ; 7 the octave, or the standby tone
        jsr     psg_point
        lda     ps_mode
        bit     #PS_BUZZ
        beq     @tone
        lda     ps_f6              ; the buzz doubled
        asl     a
        sta     VERA_DATA0
        lda     ps_f6+1
        rol     a
        sta     VERA_DATA0
        lda     ps_l7
        jsr     sp_level
        sta     VERA_DATA0
        lda     #W_SAW
        sta     VERA_DATA0
        bra     @hiss
@tone:  lda     #<F_TONE
        sta     VERA_DATA0
        lda     #>F_TONE
        sta     VERA_DATA0
        lda     ps_l7
        jsr     sp_level
        sta     VERA_DATA0
        lda     #W_TRI
        sta     VERA_DATA0
@hiss:  ldx     #SV_HISS           ; 8 the noise: the clicks, the hiss
        jsr     psg_point
        lda     #<F_NOISE
        sta     VERA_DATA0
        lda     #>F_NOISE
        sta     VERA_DATA0
        lda     ps_l8
        jsr     sp_level
        sta     VERA_DATA0
        lda     #W_NOISE
        sta     VERA_DATA0
        rts

; pwr_script - the two scripts, (frame, action) pairs, PWR_END last; a
; script's entries act in table order on their frame and need not be
; sorted. pwr_ix indexes the one table, so both must fit a byte.
pwr_script:
pwr_off:                           ; the power-down: right, left, scanner
        PWRDIE  PWR_OFF_R, PWR_R0, PWR_R1
        PWRDIE  PWR_OFF_L, PWR_L0, PWR_L1
        PWRDIE  PWR_OFF_S, PWR_S0, PWR_S1
        .byte   PWR_END
pwr_on:                            ; the strike: left, right, scanner
        PWRSTRIKE PWR_LEFT_AT,  PWR_L1, PWR_L0
        PWRSTRIKE PWR_RIGHT_AT, PWR_R1, PWR_R0
        PWRSTRIKE PWR_SCAN_AT,  PWR_S1, PWR_S0
        .byte   PWR_SCAN_AT + PWR_STRIKE, PWR_LIVE
        ; its sound: the standby tone under four clicks, one a flash of
        ; the left panel; the buzz and the hiss from the right's first;
        ; the hiss cut; the buzz away
        .byte   PWR_LEFT_AT,              PWR_SND_TONE
        .byte   PWR_LEFT_AT,              PWR_SND_CLICK
        .byte   PWR_LEFT_AT + 5,          PWR_SND_CLICK
        .byte   PWR_LEFT_AT + 25,         PWR_SND_CLICK
        .byte   PWR_LEFT_AT + PWR_STRIKE, PWR_SND_CLICK
        .byte   PWR_RIGHT_AT,             PWR_SND_BUZZ
        .byte   SND_CUT_AT,               PWR_SND_CUT
        .byte   SND_DECAY_AT,             PWR_SND_DECAY
        .byte   PWR_END
pwr_end:
PWR_OFF_IX    = pwr_off - pwr_script
PWR_ON_IX     = pwr_on - pwr_script
.assert pwr_end - pwr_script < 256, error, "the console scripts outgrow a byte index"

; ---------------------------------------------------------------------------
; THE SPOOL
; ---------------------------------------------------------------------------

; spool_init - the engines at their lows, silent, PRE.
spool_init:
        stz     sp_phase
        lda     #<N_LO
        sta     sp_bed
        lda     #>N_LO
        sta     sp_bed+1
        lda     #<F_LO
        sta     sp_eng
        lda     #>F_LO
        sta     sp_eng+1
        stz     sp_lbed
        stz     sp_leng
        lda     #LBED_EVERY
        sta     sp_c1
        lda     #LENG_EVERY
        sta     sp_c2
        rts

; spool_tick - one frame of the spool by phase, then the voices written.
spool_tick:
        lda     sp_phase
        cmp     #2
        beq     @fade
        cmp     #1
        beq     @streak
        lda     sp_bed             ; --- PRE: the bed's clock +N_STEP
        clc
        adc     #N_STEP
        sta     sp_bed
        bcc     :+
        inc     sp_bed+1
:       inc     sp_eng             ; the engines +1 a frame
        bne     :+
        inc     sp_eng+1
:       dec     sp_c1              ; the bed's level, on its cadence
        bne     :+
        lda     #LBED_EVERY
        sta     sp_c1
        lda     sp_lbed
        cmp     #L_BED_MAX
        bcs     :+
        inc     sp_lbed
:       dec     sp_c2              ; the engines' level, on theirs
        bne     @flush
        lda     #LENG_EVERY
        sta     sp_c2
        lda     sp_leng
        cmp     #L_ENG_MAX
        bcs     @flush
        inc     sp_leng
        bra     @flush
@streak:
        lda     sp_bed             ; --- STREAK: the climb goes on, slower
        clc
        adc     #N_STEP_STREAK
        sta     sp_bed
        bcc     :+
        inc     sp_bed+1
:       inc     sp_c2              ; the engines +1 every other frame
        lda     sp_c2
        and     #1
        bne     @flush
        inc     sp_eng
        bne     @flush
        inc     sp_eng+1
        bra     @flush
@fade:  dec     sp_c1              ; --- EXIT: the levels down, on a cadence
        bne     @flush
        lda     #FADE_EVERY
        sta     sp_c1
        lda     sp_lbed
        beq     :+
        dec     sp_lbed
:       lda     sp_leng
        beq     @flush
        dec     sp_leng
@flush: jmp     spool_flush

; spool_off - everything silent (the levels zero, written).
spool_off:
        stz     sp_lbed
        stz     sp_leng
        ; fall through

; spool_flush - the three voices written: frequency, level less the VOL
; attenuation (silent under Q), both speakers, waveform.
spool_flush:
        ldx     VOL
        lda     snd_att,x
        sta     sp_att
        lda     DNOIZ
        beq     :+
        lda     #63                ; Q: silent
        sta     sp_att
:       ldx     #SV_BED
        jsr     psg_point
        lda     sp_bed
        sta     VERA_DATA0
        lda     sp_bed+1
        sta     VERA_DATA0
        lda     sp_lbed
        jsr     sp_level
        sta     VERA_DATA0
        lda     #W_NOISE
        sta     VERA_DATA0
        ldx     #SV_ENGA
        jsr     psg_point
        lda     sp_eng
        sta     VERA_DATA0
        lda     sp_eng+1
        sta     VERA_DATA0
        lda     sp_leng
        jsr     sp_level
        sta     VERA_DATA0
        lda     #W_SAW
        sta     VERA_DATA0
        ldx     #SV_ENGB
        jsr     psg_point
        lda     sp_eng
        clc
        adc     #F_DETUNE
        sta     VERA_DATA0
        lda     sp_eng+1
        adc     #0
        sta     VERA_DATA0
        lda     sp_leng
        jsr     sp_level
        sta     VERA_DATA0
        lda     #W_SAW
        sta     VERA_DATA0
        rts

; sp_level - A = level less the attenuation, floor 0, both speakers set.
sp_level:
        sec
        sbc     sp_att
        bcs     :+
        lda     #0
:       ora     #%11000000
        rts

; psg_point - ADDR0 -> PSG voice X, +1 increment (the hyper's).
psg_point:
        stz     VERA_CTRL
        txa
        asl     a
        asl     a
        clc
        adc     #$C0
        sta     VERA_ADDR_L
        lda     #PSG_BASE_M
        sta     VERA_ADDR_M
        lda     #PSG_BANK_INC
        sta     VERA_ADDR_H
        rts

; snd_att - PSG attenuation by VOL 0-7 (the effect engine's own table).
snd_att:
        .byte   63, 48, 40, 32, 24, 16, 8, 0

; tube_draw - every slot in play's four edges, far to near, in the base
; colour, the lit slot in its own; a slot that has passed (D_OFF) is skipped.
tube_draw:
        ldx     lau_n
        dex
        stx     lau_i
@each:  ldx     lau_i
        lda     lau_d,x
        cmp     #D_OFF
        beq     @skip
        jsr     slot_geom
        lda     lau_col
        ldx     lau_i
        cpx     lau_lit
        bne     :+
        lda     lau_litcol
:       sta     COL
        lda     lau_edges
        and     #%0001
        beq     :+
        lda     lau_yt             ; the ceiling
        jsr     edge_h
:       lda     lau_edges
        and     #%0010
        beq     :+
        lda     lau_yb             ; the floor
        jsr     edge_h
:       lda     lau_edges
        and     #%0100
        beq     :+
        lda     lau_xl             ; left
        ldx     lau_xlh
        jsr     edge_v
:       lda     lau_edges
        and     #%1000
        beq     :+
        lda     lau_xr             ; right
        ldx     lau_xrh
        jsr     edge_v
:
@skip:  dec     lau_i
        bmi     @done
        jmp     @each              ; the loop body is past a branch's reach
@done:  rts

; tube_step - the launch: every depth falls by the frame's integer step (the
; slots come at us); a slot past the camera respawns at the far end in the
; streak, or goes D_OFF in the exit phase; every ACCEL_EVERY frames the
; speed rises by one to V_MAX.
tube_step:
        lda     lau_acc
        clc
        adc     lau_v              ; acc <= 15 + 40: no carry
        pha
        lsr     a
        lsr     a
        lsr     a
        lsr     a                  ; the integer step (0..3)
        tay
        pla
        and     #$0F
        sta     lau_acc
        tya
        beq     @accel             ; no whole unit this frame
        sta     lau_step
        ldx     lau_n
        dex
@s:     lda     lau_d,x
        cmp     #D_OFF
        beq     @next              ; gone already
        sec
        sbc     lau_step
        bpl     :+
        lda     #D_OFF             ; past the camera: gone (the exit)...
        ldy     lau_exit
        bne     :+
        lda     lau_d,x            ;   ...or back to the far end, spacing
        sec                        ;   kept (the streak)
        sbc     lau_step
        clc
        adc     #D_FAR+1
:       sta     lau_d,x
@next:  dex
        bpl     @s
@accel: dec     lau_accel
        bne     @done
        lda     #ACCEL_EVERY
        sta     lau_accel
        lda     lau_v
        cmp     #V_MAX
        bcs     @done              ; at the ceiling
        inc     lau_v
@done:  rts

; slot_geom - slot X's four edges, clipped per edge (the arrival's): the
; half-width from the depth table, the half-height half that (the 2:1
; slot); an edge off the view is dropped from lau_edges, the others run to
; the border (LOINQ has no clip).
slot_geom:
        ldy     lau_d,x
        lda     corr_w,y
        sta     lau_w
        lsr     a
        sta     lau_h
        stz     lau_edges
        lda     lau_w              ; x: VP_X -/+ w, clipped to 0..319
        cmp     #VP_X
        bcs     @xwide             ; w >= 160: both sides off the view
        lda     #VP_X
        sec
        sbc     lau_w
        sta     lau_xl
        stz     lau_xlh
        lda     #VP_X
        clc
        adc     lau_w              ; <= 319: the carry is the ninth bit
        sta     lau_xr
        lda     #0
        adc     #0
        sta     lau_xrh
        lda     lau_edges
        ora     #%1100             ; both verticals on
        sta     lau_edges
        bra     @ydo
@xwide: stz     lau_xl             ; the horizontals span the whole view
        stz     lau_xlh
        lda     #<319
        sta     lau_xr
        lda     #>319
        sta     lau_xrh
@ydo:   lda     #VP_Y              ; y: VP_Y -/+ h, clipped to 0..183
        sec
        sbc     lau_h
        bcc     @ytop_off          ; h > VP_Y: the top edge is above the view
        sta     lau_yt
        lda     lau_edges
        ora     #%0001
        sta     lau_edges
        bra     @ybot
@ytop_off:
        stz     lau_yt
@ybot:  lda     #VP_Y
        clc
        adc     lau_h              ; <= 92 + 127
        cmp     #VIEW_ROWS
        bcs     @ybot_off
        sta     lau_yb
        lda     lau_edges
        ora     #%0010
        sta     lau_edges
        rts
@ybot_off:
        lda     #VIEW_ROWS-1
        sta     lau_yb
        rts

; edge_h - a horizontal edge at y = A from lau_xl to lau_xr (9-bit).
edge_h:
        sta     Y1
        lda     lau_xl
        sta     X1
        lda     lau_xlh
        sta     X1_HI
        lda     lau_xr
        sta     X2
        lda     lau_xrh
        sta     X2_HI
        jmp     HLOIN

; edge_v - a vertical edge at x = A (ninth bit X) from lau_yt to lau_yb.
edge_v:
        sta     X1
        sta     X2
        stx     X1_HI
        stx     X2_HI
        lda     lau_yt
        sta     Y1
        lda     lau_yb
        sta     Y2
        jmp     LOINQ

; title_wipe - blank text row 1: TT66 prints the view name there for view
; type 0 (the docking arrival drops it the same way). The text layer is
; live, so the wipe shows at once; LOOK1's TTX66 clears the whole layer
; after. Clobbers A and X.
title_wipe:
        stz     VERA_CTRL
        lda     #<(VRAM_L1_MAP + 1*128)
        sta     VERA_ADDR_L        ; row 1: 64 cells of 2 bytes a row
        lda     #>(VRAM_L1_MAP + 1*128)
        sta     VERA_ADDR_M
        lda     #$10               ; increment +1, bit 16 = 0 (x16-text's
        sta     VERA_ADDR_H        ;   ADDRH_L1)
        ldx     #64                ; the full map row
:       lda     #' '
        sta     VERA_DATA0         ; char = space
        stz     VERA_DATA0         ; colour 0 = transparent
        dex
        bne     :-
        rts
