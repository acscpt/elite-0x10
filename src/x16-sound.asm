; ===========================================================================
; x16-sound.asm - the sound HAL: the table-driven effect engine.
;
; DESIGN: x16-sound owns the Master's NOISE symbol outright; the ENGINE runs 3
; virtual voices with priority steal and age decay, per-frame frequency sweeps
; and volume fades; the DATA is the effect tables (sfx_tables.inc). The engine
; keeps each voice's 8-BIT FREQUENCY DOMAIN and converts to a PSG word only at
; the register write (tones fq * 10, the reference pitch; noise fq * 40 - see
; the @write comment), so the 8-bit WRAP tricks survive: the ECM warble
; (+85/frame) and bomb rumble (+119) are built on that wrap.
;
; EXTRAS, live via STATE DISPATCH (zero Master seed changes): per-laser-
; type sounds read LAS at the fire call (pulse / beam bit7 / military
; 151 / mining 50) in one central switch; the energy bomb shares Master
; ID 6 with "hit" and is split by the BOMB flag. Two extra effect rows
; (14, 15) ride along dormant until their features exist.
;
; VOICES: virtual 0-2 -> PSG voices 3-5 (the voice-map contract: 0-2 reserved
; for hum/teletype, 3-7 events). The per-frame tick runs in the VSYNC IRQ and
; touches VERA ADDR0/DATA0, so it SAVES AND RESTORES VERA_CTRL + the full
; ADDR0 - the x16-irq banner's standing requirement for exactly this.
; ===========================================================================

.include "x16-defs.inc"
.include "x16-mem.inc"             ; BANK_VOICE (the voice bank)
.include "sfx_tables.inc"
.include "voice.inc"               ; out/: the voice bank's phrase indices +
                                   ;   lengths in frames (the alerts' cadence)

.import VIEW                       ; current view + its RAW laser power: the
.import LASER                      ;   fire path ANDs #%01111111 into LAS, so
                                   ;   military reads 23 there and beam (143)
                                   ;   collides with pulse (15) - dispatch on
                                   ;   LASER,VIEW instead
.importzp INWK                     ; ship workspace: at EXNO time it holds the
                                   ;   EXPLODING ship - x_hi/x_sign drive the
                                   ;   stereo pan (a first for any Elite)
.import BOMB                       ; energy bomb live flag (ID-6 split)
.import VOL                        ; the Master's 0-7 volume setting: the
                                   ;   pause menu's , / . keys maintain it
                                   ;   (with a working feedback beep) - the
                                   ;   engine honours it as MASTER VOLUME,
                                   ;   restoring a shipped feature the swept
                                   ;   SN76489 driver used to consume
.import DNOIZ                      ; sound disabled ("Q")
.import ALTIT                      ; altitude above the planet (0 = the crash)
.import CABTMP                     ; cabin temperature (the sun kills at 224)
.importzp QQ12                     ; docked flag: the alerts fall silent
.importzp MCNT                     ; the main loop counter: the flight
                                   ;   loop's pulse (frozen = not flying)
.importzp QQ22                     ; +1 = the hyperspace countdown

.export snd_init                   ; boot: silence PSG + zero engine state
.export snd_tty_chirp              ; the teletype chirp (tw_tick's pace
                                   ;   boundary, once per frame)
.export snd_tty_mute               ; the print-over seam (a loop tick)
.export SOINT                      ; dead reference from the parked IRQ1 block
                                   ;   (j2vec's JSR assembles; never runs) - an
                                   ;   rts
.export NOISE                      ; the Master symbol, owned outright: every
                                   ;   JSR/JMP NOISE lands here
.export snd_fx_tick                ; per VSYNC: envelopes, sweeps, PSG writes
.export ym_write                   ; one YM2151 register write, X = the
                                   ;   register, A = the value (x16-missions'
                                   ;   rem_tock, the neutron star's beat)
.export noise2_x16                 ; the C64's NOISE2: a row with its own
                                   ;   pitch and volume (the Trumble chatter)
.export voice_play, voice_tick     ; THE VOICE: PCM phrases from BANK_VOICE
.export voice_frame                ; the voice alerts (Betty): per VSYNC
.export so_flg                     ; the voices' live flags: x16-zsm releases
                                   ;   a suspended music channel when its
                                   ;   effect voice has gone quiet
.import mus_fx_claim               ; x16-zsm: an effect voice claimed while
.import mus_ym_claim               ;   the music plays - suspend its channel

PAN_BOTH = %11000000               ; VERA PSG volume bits 7-6: LEFT is bit 6,
PAN_L    = %01000000               ;   RIGHT is bit 7
PAN_R    = %10000000

YM_REG   = $9F40                   ; WRITE-ONLY (reading it is open bus, and it
YM_DATA  = $9F41                   ;   hangs); STATUS reads from $9F41, bit 7 =
                                   ;   busy

snd_att:                           ; master-volume attenuation, VOL 0-7
        .byte   63, 48, 40, 32, 24, 16, 8, 0

.segment "BSS"

so_flg:  .res 3                    ; playing effect row + 1 (0 = idle)
so_pr:   .res 3                    ; live priority (decays as sounds age)
so_cnt:  .res 3                    ; frames left at sustain
so_fq:   .res 3                    ; 8-bit frequency (wraps by design)
so_frch: .res 3                    ; per-frame freq delta
so_vch:  .res 3                    ; fade mask
so_vol:  .res 3                    ; current volume 0-60
so_rel:  .res 3                    ; release step (after cnt runs out)
so_wave: .res 3                    ; PSG waveform byte
so_gate: .res 3                    ; 1 = sustaining, 0 = releasing
so_pan:  .res 3                    ; PSG L/R bits (PAN_L bit 6, PAN_R bit 7)
snd_sph:   .res 1                  ; teletype chirp: frame parity (chirp/gap)
snd_tty_on:.res 1                  ;   and 'voice 2 is sounding' - gates the
                                   ;   mute so an idle loop tick costs no
                                   ;   VERA traffic (BSS garbage self-heals:
                                   ;   a stray nonzero buys one extra mute)
snd_seed:  .res 1                  ; the chirp's pitch LFSR (reseeds on 0)
th_cool: .res 1                    ; YM thump cooldown (frames)
fx_t:    .res 2                    ; fq * 10 (a tone) or * 40 (noise) scratch
fx_t2:   .res 2
n2_on:   .res 1                    ; noise2_x16: an override is pending
n2_sr:   .res 1                    ;   its sustain (bits 7-4) / release
n2_fq:   .res 1                    ;   and its frequency

.segment "CODE"

; ---------------------------------------------------------------------------
; snd_init - boot: silence all 16 PSG voices (power-on registers are not
;   guaranteed zero on real hardware) and zero the engine state (BSS is
;   power-on noise; a noise byte here is a phantom playing voice).
; ---------------------------------------------------------------------------
SOINT:
        rts

.pushseg
.segment "BOOT"                    ; boot-only: run once (via sprite_init)
                                   ;   with BOOT_BANK mapped
snd_init:
        stz     VERA_CTRL
        lda     #$C2
        sta     VERA_ADDR_L
        lda     #$F9
        sta     VERA_ADDR_M
        lda     #$31               ; bit 16 set, +4 stride: the volume bytes
        sta     VERA_ADDR_H
        ldx     #16
:       stz     VERA_DATA0
        dex
        bne     :-
        ldx     #7                 ; YM: key off channels 0-7 (power-on
:       txa                        ;   state is not guaranteed silent on
        phx                        ;   real hardware)
        ldx     #$08
        jsr     ym_write
        plx
        dex
        bpl     :-
        stz     th_cool
        ldx     #2
:       stz     so_flg,x
        stz     so_pr,x
        stz     so_gate,x
        stz     so_vol,x
        dex
        bpl     :-
        rts
.popseg

; ---------------------------------------------------------------------------
; NOISE - the Master's NOISE, reimplemented. Y = the Master sound ID (0-11).
;   Maps to a specific effect row, refines by state (laser type, bomb), then
;   claims a voice by the priority rules. No PSG writes here - the voice
;   starts on the next tick, keeping VERA ownership entirely inside the IRQ.
; ---------------------------------------------------------------------------
NOISE:
        pha                        ; callers' A/X survive (Y is the argument)
        phx
        stz     n2_on              ; a plain call carries no override
        lda     DNOIZ              ; "Q" = sound off
        beq     :+
        jmp     noise_out               ; (the claim logic outgrew a bne's reach)
:       ldx     mst2sfx,y          ; the base effect-row mapping (Master 10 /
                                   ;   11, the hyperspace drive, never arrive:
                                   ;   the jump has its own sound)
        cpy     #3                 ; Master 3 / 5 = lasers fired by us:
        beq     @las               ;   dispatch on the CURRENT LASER's power
        cpy     #5                 ;   at one central switch
        beq     @las
        cpy     #6                 ; Master 6 = hit/kill AND energy bomb:
        bne     noise_go                ;   the BOMB flag separates them
        lda     BOMB               ; BOMB: $7F = merely FITTED (positive),
        bpl     noise_go                ;   bit 7 = DETONATING (the trigger key
        ldx     #13                ;   ASLs it). The first test was beq -
                                   ;   every hit scored by a bomb-equipped
                                   ;   commander played the BOMB sound (the
                                   ;   military splash.splash.splash hunt,
                                   ;   nailed by the on-screen trigger log
                                   ;   reading "D")
        bra     noise_go
@las:   ldx     VIEW
        lda     LASER,x            ; the RAW power byte for this view
        cmp     #50                ; Mlas: mining laser
        bne     :+
        ldx     #12
        bra     noise_go
:       cmp     #151               ; Armlas: military laser
        bne     :+
        ldx     #11
        bra     noise_go
:       ldx     #0                 ; pulse...
        ora     #0
        bpl     noise_go
        ldx     #10                ; ...or beam (bit 7 = beam family)
noise_go:
        ; --- voice claim, the reference engine's way. First: already playing? (re-use
        ;     that voice unless bit 0 of the priority says skip the check)
        lda     sfx_pr,x
        lsr     a
        bcs     @steal
        txa
        inc     a                  ; effect + 1, the so_flg form
        ldy     #2
:       cmp     so_flg,y
        beq     @claim             ; re-trigger on the same voice
        dey
        bpl     :-
@steal: ; --- lowest live priority loses its voice
        ldy     #0                 ; candidate = voice 0
        lda     so_pr+1
        cmp     so_pr
        bcs     :+
        ldy     #1
:       lda     so_pr+2
        cmp     so_pr,y
        bcs     :+
        ldy     #2
:       lda     sfx_pr,x           ; the newcomer must match or beat it
        cmp     so_pr,y
        bcs     @claim
        jmp     noise_out               ; (the claim block outgrew a bcc's reach)
@claim: jsr     mus_fx_claim       ; the music, if playing, lets go of this
                                   ;   voice's PSG channel (Y = the voice;
                                   ;   A/X/Y preserved)
        lda     #PAN_BOTH          ; default pan: both channels
        sta     so_pan,y
        cpx     #2                 ; row 2 = another ship exploding: EXNO
        bne     @lpan              ;   runs with that ship in INWK - pan the
        lda     INWK+1             ;   blast toward its bearing. |x_hi| < 16
        cmp     #16                ;   reads as ahead: stay centred
        bcc     @npan
        lda     #PAN_R             ; positive x = starboard = RIGHT
        bit     INWK+2             ; x_sign bit 7 = port side
        bpl     :+
        lda     #PAN_L             ; LEFT
:       sta     so_pan,y
        bra     @npan
@lpan:  cpx     #13                ; laser-fire rows (0/10/11/12 all sit below
        bcs     @npan              ;   13 bar the hit/expl rows already
        cpx     #4                 ;   filtered): the firing VIEW pans the shot
        bcs     @chk1012           ;   - a wing-mounted laser sounds from its
        cpx     #0                 ;   wing (the PSG pan is binary, so it is the
        beq     @vpan              ;   hard side)
        bra     @npan
@chk1012:
        cpx     #10
        bcc     @npan
        cpx     #13
        bcs     @npan
@vpan:  lda     VIEW
        cmp     #2                 ; view 2 = left laser
        bne     :+
        lda     #PAN_L
        bra     @setp
:       cmp     #3                 ; view 3 = right laser
        bne     @npan
        lda     #PAN_R
@setp:  sta     so_pan,y
@npan:  cpx     #3                 ; rows 3 / 13 (we-died / bomb) carry the
        beq     @thump             ;   FM body - NOT every hit (a dogfight
        cpx     #13                ;   became a drumroll; punctuation, not
        bne     @nthmp             ;   percussion)
@thump: jsr     snd_thump
@nthmp: txa                        ; KEEP-ALIVE rows: a same-effect re-
        inc     a                  ;   trigger refreshes the clock and
        cmp     so_flg,y           ;   restores sustain but does NOT restart
        bne     @fresh             ;   the envelope. The ECM (9) because the
        cpx     #9                 ;   Master re-fires it every iteration
        beq     @keep              ;   (MA69); the hit (2) because a held
        cpx     #2                 ;   beam connects every iteration; the
        beq     @keep              ;   explosion (3) because a close kill's
        cpx     #3                 ;   DEBRIS CASCADE re-fires EXNO3 per
        beq     @keep              ;   collision/canister and restarts; the
        cpx     #10                ;   BEAM (10) because it is the always-on
        bne     @fresh             ;   laser - full restarts per iteration
                                   ;   were a 30 Hz attack-train buzz heard
                                   ;   as "clipping" (never audible before
                                   ;   today: the dispatch bug had beam
                                   ;   playing the pulse row)
@keep:  lda     sfx_cnt,x          ; refresh the clock and restore sustain
        sta     so_cnt,y
        lda     sfx_sus,x
        sta     so_vol,y
        cpx     #9                 ; the ECM keeps its RUNNING sweep (the
        beq     noise_out               ;   continuous warble IS the effect)...
        lda     sfx_fq,x           ; ...but the sweep-to-silence rows (hit,
        sta     so_fq,y            ;   explosion) restart theirs: keep-alive
        bra     noise_out               ;   left the -13/frame sweep running
                                   ;   through the 8-bit wrap, and a noise voice
                                   ;   near clock zero is a LOUD CLICK-TRAIN at
                                   ;   sustain volume - heard as bad clipping
@fresh: txa
        inc     a
        sta     so_flg,y
        lda     sfx_pr,x
        sta     so_pr,y
        lda     sfx_cnt,x
        sta     so_cnt,y
        lda     sfx_fq,x
        sta     so_fq,y
        lda     sfx_frch,x
        sta     so_frch,y
        lda     sfx_vch,x
        sta     so_vch,y
        lda     sfx_sus,x
        sta     so_vol,y
        lda     sfx_rel,x
        sta     so_rel,y
        lda     sfx_wave,x
        sta     so_wave,y
        lda     #1
        sta     so_gate,y
        lda     n2_on              ; noise2_x16's overrides: this call's own
        beq     noise_out          ;   frequency, sustain and release
        stz     n2_on
        lda     n2_fq
        sta     so_fq,y
        lda     n2_sr              ; bits 7-4 sustain 0-15 -> PSG 0-60 (the
        lsr     a                  ;   extractor's nibble * 4)
        lsr     a
        and     #%00111100
        sta     so_vol,y
        lda     #60                ; release 0 / 1 = instant (the extractor's
        sta     so_rel,y           ;   REL_MS table gives 60 for both)
noise_out:   plx
        pla
        rts

; ---------------------------------------------------------------------------
; noise2_x16 - the C64's NOISE2: play effect row Y with THIS call's
;   frequency (X, the 8-bit C64 domain) and sustain / release (A: bits 7-4
;   the sustain 0-15, bits 3-0 the release nibble), in place of the row's
;   table values. The Trumble chatter is its one caller: row 14 (sfxtrib,
;   "Trumbles dying") at a random pitch. Rides NOISE's claim logic from
;   noise_go with X = the row; the override lands after the fresh copy and
;   is cleared by any plain NOISE, so a refused claim never leaks it.
;   Preserves A and X like NOISE.
; ---------------------------------------------------------------------------
noise2_x16:
        sta     n2_sr
        stx     n2_fq
        pha
        phx
        lda     DNOIZ              ; "Q" = sound off
        beq     :+
        jmp     noise_out
:       lda     #1
        sta     n2_on
        tya
        tax                        ; X = the row
        jmp     noise_go

; ---------------------------------------------------------------------------
; snd_thump - the FM body under an explosion: one deep feedback-rich note,
;   instant attack, hardware decay to silence - fire and forget, no tick cost.
;   Runs at trigger time on the main thread (the YM is not VERA, so the IRQ
;   contract is untouched). ym_write's busy-wait reads STATUS from YM_DATA -
;   reading YM_REG is open bus and hangs.
; ---------------------------------------------------------------------------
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

snd_thump:
        pha
        lda     th_cool            ; a debris cascade re-triggers per event:
        beq     :+                 ;   without a cooldown the FM boom
        pla                        ;   restarts into a stutter
        rts
:       lda     #15
        sta     th_cool
        jsr     mus_ym_claim       ; the music, if playing, lets go of YM
                                   ;   channel 1 for the thump's decay
        pla
        pha
        phx
        phy
        ldx     #$21               ; ch1: RL on, feedback 7, algorithm 7 -
        lda     #%11111111         ;   feedback is what makes a sine GROWL
        jsr     ym_write
        ldx     #$29               ; KC: octave 0, low A - the floor
        lda     #$0A
        jsr     ym_write
        ldx     #$41               ; M1 MUL = 1
        lda     #$01
        jsr     ym_write
        ldx     #$61               ; M1 a few dB down (full level crowded
        lda     #$0E               ;   the PSG mix), the other slots silent
        jsr     ym_write
        ldx     #$69
        lda     #$7F
        jsr     ym_write
        ldx     #$71
        lda     #$7F
        jsr     ym_write
        ldx     #$79
        lda     #$7F
        jsr     ym_write
        ldx     #$81               ; attack instant
        lda     #$1F
        jsr     ym_write
        ldx     #$A1               ; first decay: the audible rumble-down;
        lda     #$07               ;   D1L max = it decays to silence, so
        jsr     ym_write           ;   no key-off is ever needed
        ldx     #$C1               ; sustain rate NONZERO: with D2R = 0 the
        lda     #$0A               ;   note held at the D1L floor keyed-on
        jsr     ym_write           ;   forever - a faint perpetual growl
        ldx     #$E1
        lda     #$F6
        jsr     ym_write
        ldx     #$08               ; key on, channel 1, all slots
        lda     #%01111001
        jsr     ym_write
        ply
        plx
        pla
        rts

; ---------------------------------------------------------------------------
; snd_fx_tick - one frame of the engine, called from the VSYNC IRQ. Touches
;   VERA ADDR0/DATA0, so the FULL save/restore bracket per the x16-irq
;   banner. Per voice: age the priority, run the sustain counter, fade on
;   the VCH mask, sweep the frequency (8-bit wrap intact), release after
;   the counter dies, and write freq/vol/wave to PSG voice 3 + X.
; ---------------------------------------------------------------------------
snd_fx_tick:
        lda     th_cool            ; thump cooldown runs even when the PSG
        beq     :+                 ;   voices are idle
        dec     th_cool
:       lda     so_flg             ; all idle = not a single VERA touch (the
        ora     so_flg+1           ;   engine ticks at the game's own 60 Hz)
        ora     so_flg+2
        bne     :+
        rts
:       lda     VERA_CTRL          ; --- save VERA state (IRQ contract)
        pha
        lda     #4                 ; DCSEL=2: the FX_CTRL bank. If the tick
        sta     VERA_CTRL          ;   interrupts a cache-write fill (band clear
        lda     VERA_FX_CTRL       ;   / LCD fill run with cache mode ON for
        pha                        ;   thousands of cycles, IRQs open), PSG
        stz     VERA_FX_CTRL       ;   writes would flush 4-byte cache lines
        stz     VERA_CTRL          ;   into the PSG registers - garbage volumes
        lda     VERA_ADDR_L        ;   for a frame. Save it, zero it, restore
        pha                        ;   it.
        lda     VERA_ADDR_M
        pha
        lda     VERA_ADDR_H
        pha
        ldx     #2
@voice: lda     so_flg,x
        bne     :+
        jmp     @next              ; (the voice body outgrew a beq's reach)
:
        lda     so_gate,x
        beq     @rel
        lda     so_pr,x            ; priorities decay as sounds age (the
        cmp     #2                 ;   reference engine's age trick), floored at 1
        bcc     :+
        dec     so_pr,x
:       dec     so_cnt,x
        bne     @fade
        stz     so_gate,x          ; counter done: into release
        bra     @sweep
@fade:  lda     so_cnt,x           ; cnt a multiple of the mask = fade a step
        and     so_vch,x
        bne     @sweep
        lda     so_vol,x
        sec
        sbc     #4
        bcs     :+
        lda     #0
:       sta     so_vol,x
        cmp     #16                ; faded low: END it NOW, muted - at whisper
        bcs     @sweep             ;   volumes the warble's BRIGHT pitch step
        stz     so_vol,x           ;   still cuts through and the sweep cycle
        stz     so_gate,x          ;   reads as a volume bump
        bra     @sweep
@rel:   lda     so_vol,x           ; release: step down to silence, then free
        sec
        sbc     so_rel,x
        bcs     :+
        lda     #0
:       sta     so_vol,x
        bne     @sweep
        stz     so_flg,x           ; silent: voice free
        stz     so_pr,x
        bra     @write
@sweep: lda     so_fq,x            ; the sweep, in the effect's own 8-bit
        clc                        ;   domain - wrap-around is the point
        adc     so_frch,x
        sta     so_fq,x
@write: lda     so_fq,x            ; PSG word, keyed by WAVEFORM:
        stz     fx_t+1             ;   TONES use the
        sta     fx_t               ;   reference pitch fq * 10 (freq << 6
        stz     fx_t2+1            ;   so Hz = fq * 3.76 -> word = fq * 10;
        sta     fx_t2              ;   * 40 played lasers two octaves sharp).
        asl     fx_t               ;   NOISE keeps fq * 40: the PSG's S+H
        rol     fx_t+1             ;   clock does not map like pitch, and the
        asl     fx_t               ;   brighter clock is what made the missile
        rol     fx_t+1             ;   whoosh read right (the growl lesson:
        asl     fx_t               ;   low PSG noise clocks turn into clicks)
        rol     fx_t+1             ; fx_t = fq * 8
        asl     fx_t2
        rol     fx_t2+1            ; fx_t2 = fq * 2 (the tonal second term)
        lda     so_wave,x
        cmp     #$C0               ; noise?
        bne     @sum
        asl     fx_t2
        rol     fx_t2+1
        asl     fx_t2
        rol     fx_t2+1
        asl     fx_t2
        rol     fx_t2+1
        asl     fx_t2
        rol     fx_t2+1            ; fx_t2 = fq * 32 (the noise second term)
@sum:   lda     fx_t
        clc
        adc     fx_t2
        sta     fx_t
        lda     fx_t+1
        adc     fx_t2+1
        sta     fx_t+1
        txa                        ; point ADDR0 at PSG voice 3 + X:
        asl     a                  ;   $1F9CC + X*4, stride 1
        asl     a
        clc
        adc     #$CC
        sta     VERA_ADDR_L
        lda     #$F9
        sta     VERA_ADDR_M
        lda     #$11
        sta     VERA_ADDR_H
        lda     fx_t
        sta     VERA_DATA0
        lda     fx_t+1
        sta     VERA_DATA0
        lda     so_flg,x           ; the ECM (row 9 + 1) sweeps its pan
        cmp     #10                ;   L / R every 8 frames - the jammer
        bne     @stpan             ;   swirls around the cockpit
        lda     so_cnt,x
        and     #8
        beq     :+
        lda     #PAN_L
        bra     @wpan
:       lda     #PAN_R
@wpan:  sta     so_pan,x
@stpan: ldy     VOL                ; master volume: subtractive attenuation
        lda     so_vol,x           ;   per step (the PSG scale is near
        sec                        ;   linear); VOL 7 = full, 0 = silent
        sbc     snd_att,y
        bcs     :+
        lda     #0
:       ora     so_pan,x
        sta     VERA_DATA0
        lda     so_wave,x
        sta     VERA_DATA0
@next:  dex
        bmi     :+
        jmp     @voice             ; (the voice body outgrew a bpl's reach)
:
        pla                        ; --- restore VERA state
        sta     VERA_ADDR_H
        pla
        sta     VERA_ADDR_M
        pla
        sta     VERA_ADDR_L
        lda     #4                 ; FX_CTRL back exactly as found (the
        sta     VERA_CTRL          ;   interrupted fill's cache mode must
        pla                        ;   resume), THEN the caller's CTRL
        sta     VERA_FX_CTRL       ;   (DCSEL + port select)
        pla
        sta     VERA_CTRL
        rts

; ---------------------------------------------------------------------------
; snd_tty_chirp - THE TELETYPE: a quiet 25% pulse at F_TTY + rnd*4 on PSG
;   voice 2, alternating with a silent gap every frame - the ~30 Hz electronic
;   warble. Called from tw_tick_body's pace boundary, so it runs once per
;   frame while text flows, and only on the LCD screens (tw_tick's lcd_on gate
;   is upstream). Voice 2 is the reserved teletype slot; the event engine owns
;   3-5 and the music its own, so no clash. Touches only VERA - callable from
;   the banked tw_tick_body (VERA is bank-neutral).
; ---------------------------------------------------------------------------
F_TTY      = 5376                  ; chirp base ~2 kHz
W_PULSE25  = %00011111
TTY_VOL    = %11001100             ; quiet - texture, not melody
PSG_V2     = $F9C8                 ; PSG voice 2 at VRAM $1F9C8 (the teletype's
PSG_TTY_AH = $11                   ;   own): low 16 bits here, bit 16 + stride 1

snd_tty_chirp:
        lda     snd_sph            ; frame parity: chirp, gap, chirp, gap...
        inc     a
        sta     snd_sph
        and     #1
        beq     @gap
        stz     VERA_CTRL
        lda     #<PSG_V2
        sta     VERA_ADDR_L
        lda     #>PSG_V2
        sta     VERA_ADDR_M
        lda     #PSG_TTY_AH
        sta     VERA_ADDR_H
        jsr     snd_tty_rnd        ; pitch = F_TTY + (rnd & $3F) * 4
        and     #$3F
        asl     a
        asl     a
        clc
        adc     #<F_TTY
        sta     VERA_DATA0
        lda     #>F_TTY
        adc     #0
        sta     VERA_DATA0
        lda     #TTY_VOL
        sta     VERA_DATA0
        lda     #W_PULSE25
        sta     VERA_DATA0
        lda     #1
        sta     snd_tty_on
        rts
@gap:                              ; the gap half: volume to zero, otherwise
        lda     snd_tty_on         ;   leave the registers alone
        beq     @grts
        jsr     snd_tty_vol0
@grts:  rts

snd_tty_mute:
        lda     snd_tty_on         ; gate: idle loop ticks stay VERA-free
        beq     @mrts
        stz     snd_tty_on
        jsr     snd_tty_vol0
@mrts:  rts

snd_tty_vol0:
        stz     VERA_CTRL          ; the volume byte only (PSG_V2 + 2)
        lda     #<(PSG_V2+2)
        sta     VERA_ADDR_L
        lda     #>PSG_V2
        sta     VERA_ADDR_M
        lda     #PSG_TTY_AH
        sta     VERA_ADDR_H
        stz     VERA_DATA0
        rts

snd_tty_rnd:
        lda     snd_seed           ; 8-bit LFSR, taps $1D; never sits at zero
        beq     @rs
        asl     a
        bcc     :+
        eor     #$1D
:       sta     snd_seed
        rts
@rs:    lda     #$A5
        sta     snd_seed
        rts

; ===========================================================================
; THE VOICE - PCM phrases streamed through VERA's FIFO: "launch when ready"
; over the launch tube, and the voice alerts.
;
; The phrases live in BANK_VOICE (VOICE.BIN, tools/build_voice.py): a
; directory at $A000 - 6 bytes a phrase: bank offset, address, length,
; VERA rate - then the samples, signed 8-bit mono. voice_play reads the
; entry under the bank, resets the FIFO and sets the rate; voice_tick (the
; IRQ, every vblank) adds VOICE_CHUNK samples whenever the FIFO holds under
; a quarter of its 4 KB, which VERA reports as AFLOW. 8 kHz drains ~134 a
; frame, so a chunk is nearly two frames of sound: the FIFO climbs to its
; quarter over the first eight frames and is topped up every other frame
; from then on, and the phrase's tail plays out of the FIFO on its own. The
; pointer is the load's own operand, with the offset into its page in
; vo_off (self-modifying: no zero page spent); at $C000 it steps to the
; next bank, so a phrase may span banks. Nothing else uses the PCM path
; (the docking music's ZSM carries no PCM).
; ===========================================================================

VOICE_CHUNK = 255                  ; samples in a top-up (~4,400 cycles)

vo_len:    .res 2                  ; samples left (0 = idle)
vo_bank:   .res 1                  ; the bank the pointer is in
vo_off:    .res 1                  ; the next sample's offset in its page
vo_vol:    .res 1                  ; this phrase's PCM volume (0-15)

; voice_play - start phrase A (VOICE_* in out/voice.inc) at volume X (0-15
; on VERA's PCM scale, less the Master's VOL attenuation - vo_att, on the
; effect engine's curve). Honours "Q". Clobbers A, X, Y.
voice_play:
        ldy     DNOIZ              ; sound off
        bne     @off
        pha
        txa
        ldx     VOL
        sec
        sbc     vo_att,x
        bcs     :+
        lda     #0
:       and     #$0F
        sta     vo_vol
        pla
        sta     vo_len             ; (scratch) entry = A * 6
        asl     a
        adc     vo_len
        asl     a
        tax
        lda     RAM_BANK
        pha
        lda     #BANK_VOICE
        sta     RAM_BANK
        lda     $A000,x            ; the directory entry: bank offset,
        clc
        adc     #BANK_VOICE
        sta     vo_bank
        lda     $A001,x            ;   address (the offset in its page,
        sta     vo_off             ;   then the page into the operand),
        lda     $A002,x
        sta     vo_ld+2
        lda     $A003,x            ;   length,
        sta     vo_len
        lda     $A004,x
        sta     vo_len+1
        ldy     $A005,x            ;   rate
        pla
        sta     RAM_BANK
        lda     #%10000000         ; the FIFO reset (cuts a phrase playing)
        sta     VERA_AUDIO_CTRL
        lda     vo_vol             ; 8-bit mono (bits 4-5 clear), the volume
        sta     VERA_AUDIO_CTRL
        sty     VERA_AUDIO_RATE
@off:   rts
vo_att: .byte   15, 12, 10, 8, 6, 4, 2, 0   ; PCM steps off by VOL 0-7

; ******************************************************************************
;
;       Name: voice_tick
;       Type: Subroutine
;   Category: Sound
;    Summary: Top up the PCM FIFO with the next samples of the phrase that is
;             playing
;
; ------------------------------------------------------------------------------
;
; The vertical blank interrupt calls this once a frame. While a phrase is
; playing, and VERA reports that its FIFO holds under a quarter of its 4 KB
; (AFLOW, bit 3 of the interrupt status), we add the phrase's next VOICE_CHUNK
; samples, or all that are left when that is fewer.
;
; The FIFO plays about 134 samples a frame at 8 kHz, so a chunk of 255 is nearly
; two frames of sound. From an empty FIFO we add a chunk in each of the first
; eight frames, which takes it to a quarter, and from then on a chunk in every
; other frame keeps it there, with over six frames of sound in hand. The tail of
; a phrase plays out of the FIFO on its own.
;
; The samples are read through the operand of the instruction at vo_ld, which
; holds the page that we are in, with the offset into the page in Y. At the end
; of a page we move the operand on, and at $C000, the end of the bank's window,
; we go back to $A000 in the next bank, so a phrase can span banks.
;
; The count of samples left comes down by the whole chunk before the loop, so
; the loop is the read, the write and the two counters, at 17 cycles a sample.
; A chunk is about 4,400 cycles, which leaves the frame's flip well inside the
; vertical blank.
;
; ******************************************************************************

voice_tick:

        lda     vo_len             ; If the count of samples left is zero then
        ora     vo_len+1           ; no phrase is playing, so jump to vt_done to
        beq     vt_done            ; return from the subroutine

        lda     VERA_ISR           ; If bit 3 of VERA's interrupt status (AFLOW)
        and     #%00001000         ; is clear then the FIFO holds a quarter or
        beq     vt_done            ; more of its 4 KB, which is plenty for this
                                   ; frame, so jump to vt_done to return from
                                   ; the subroutine

        lda     RAM_BANK           ; Store the bank that is mapped at $A000 on
        pha                        ; the stack, and map the bank that holds the
        lda     vo_bank            ; phrase's next sample
        sta     RAM_BANK

        ldx     #VOICE_CHUNK       ; Set X to the number of samples in a chunk

        lda     vo_len+1           ; If the high byte of the count is zero then
        beq     vt_last            ; fewer than 256 samples are left, so jump to
                                   ; vt_last to add all of them

        lda     vo_len             ; Take the chunk from the count of samples
        sec                        ; left, with a borrow from the high byte when
        sbc     #VOICE_CHUNK       ; the low byte needs one, and jump to vt_go
        sta     vo_len             ; to add the X samples
        bcs     vt_go
        dec     vo_len+1
        bra     vt_go

vt_last:

        ldx     vo_len             ; Set X to the number of samples left, and
        stz     vo_len             ; set the count to zero as these are the last
                                   ; of the phrase

vt_go:

        ldy     vo_off             ; Set Y to the offset of the next sample in
                                   ; its page

vt_fill:

vo_ld:

        lda     $A000,y            ; Fetch the next sample (the high byte of
        sta     VERA_AUDIO_DATA    ; this operand is modified to the page that
                                   ; we are in) and write it to the FIFO

        iny                        ; Move on to the next sample, and jump to
        beq     vt_page            ; vt_page if that takes us into the next page

vt_next:

        dex                        ; Loop back until we have added X samples
        bne     vt_fill

        sty     vo_off             ; Store the offset of the next sample for the
                                   ; next call

        pla                        ; Map the bank that was mapped when we were
        sta     RAM_BANK           ; called

vt_done:

        rts                        ; Return from the subroutine

vt_page:

        inc     vo_ld+2            ; Move the operand on to the next page, and
        lda     vo_ld+2            ; if that is in the bank's window, which ends
        cmp     #$C0               ; at $C000, jump to vt_next to carry on
        bne     vt_next

        lda     #$A0               ; We are at the end of the window, so move
        sta     vo_ld+2            ; the operand back to its start at $A000 and
        inc     vo_bank            ; map the next bank, where the phrase goes on
        inc     RAM_BANK

        bra     vt_next            ; Jump to vt_next to carry on

; ===========================================================================
; THE VOICE ALERTS - Betty: a watcher and a cadence on the voice engine above.
; Two phrases, "altitude" (VOICE_ALT) and "pull up" (VOICE_PULLUP), spoken as
; a cockpit speaks them: phrase, a 14-frame gap (the measured 232 ms), phrase,
; then ~2 s before the pattern repeats while the condition holds. Pull-up's
; pair sits a little tighter (12 frames) for urgency. (A recording's lead-in
; silence adds to the gap as heard: both phrases are trimmed to ~10 ms.)
; voice_frame runs from the vsync IRQ after voice_tick:
;
;   - the WATCHER arms an alert from the flight state with hysteresis:
;     pull-up (CABTMP 160 and up, held until 144) outranks altitude (ALTIT
;     below 64, held until 96) - the sun kills faster. Docked is silence,
;     and so are the two terminal values, frozen through the death screen:
;     ALTIT 0 is the crash, and the sun death stores a wrapped (small)
;     CABTMP, which releases the hot alert on its own.
;   - the CADENCE machine: a condition must hold VW_DEBOUNCE frames before
;     the first utterance (real annunciators debounce, and the launch edge
;     shows stale flight values until the main loop recomputes them); the
;     phrase is latched for the pair; the second utterance speaks only
;     while the alert still stands, so pulling out cuts the pair short.
;
; voice_play saves and restores RAM_BANK and touches only the audio
; registers, so the IRQ contract holds (see voice_tick). The launch prompt
; shares the engine but plays docked, where the alerts are mute. The
; Thargoids' clips share it in flight, and they outrank the alerts: a clip
; takes the voice from an alert, and an alert whose turn comes while a clip
; is being fed leaves it playing (vw_say), which is two utterances at most
; for a clip.
; ===========================================================================

VW_GAP_ALT   = 14                  ; frames between a pair's two utterances:
VW_GAP_PUL   = 12                  ;   altitude as measured, pull-up tighter
VW_GAP_CYCLE = 120                 ; ~2 s between pairs while the alarm holds
VW_ALT_ARM   = 64                  ; altitude: arm below, release above
VW_ALT_REL   = 96
VW_TMP_ARM   = 160                 ; cabin temperature: arm at/above,
VW_TMP_REL   = 144                 ;   release below
VW_DEBOUNCE  = 30                  ; frames a condition holds before a pair
VW_STALL     = 16                  ; frames MCNT may stand still before the
                                   ;   flight loop counts as stopped
VW_VOL       = 9                   ; PCM volume: the launch prompt's level

vw_alert:  .res 1                  ; watcher: 0 none / 1 altitude / 2 pull-up
vw_state:  .res 1                  ; cadence: 0 idle / 1 first said / 2 pair said
vw_arm:    .res 1                  ; debounce: frames the condition has held
vw_phrase: .res 1                  ; the pair's phrase, latched at its start
vw_timer:  .res 1                  ; frames to the cadence's next step
vw_mcnt:   .res 1                  ; MCNT as last seen
vw_still:  .res 1                  ; frames it has stood still (held at STALL)

; voice_frame - per vblank, from the IRQ: the watcher, then the cadence.
;   Clobbers A, X, Y.
voice_frame:
        jsr     vw_watch
        lda     vw_state
        bne     @run
        lda     vw_alert           ; idle: a live alert starts a pair...
        bne     @arm
        stz     vw_arm             ; condition gone: the debounce starts over
        rts
@arm:   inc     vw_arm             ; ...once it has held
        lda     vw_arm
        cmp     #VW_DEBOUNCE
        bcc     @done
        stz     vw_arm
        lda     vw_alert
        sta     vw_phrase          ; latched: the pair keeps its phrase
        jsr     vw_say
        clc                        ; A = the utterance's frames, X = the
        adc     vp_gap-1,x         ;   phrase: its own intra-pair gap
        sta     vw_timer
        lda     #1
        sta     vw_state
@done:  rts
@run:   dec     vw_timer
        bne     @done
        lda     vw_state
        cmp     #1
        bne     @cyc
        lda     vw_alert           ; the second utterance, while the alert
        beq     @cyc               ;   still stands (pulling out cuts the pair)
        jsr     vw_say
        clc
        adc     #VW_GAP_CYCLE
        sta     vw_timer
        lda     #2
        sta     vw_state
        rts
@cyc:   stz     vw_state           ; the pair and its gap are over: the
        rts                        ;   watcher decides next frame

; vw_watch - arm vw_alert from the flight state. Mute outright - and drop
;   any pair in progress, cutting the phrase in the FIFO - when docked, at
;   the crash's ALTIT 0, through the hyperspace countdown (the controls are
;   locked and the jump follows), and whenever the flight loop's own pulse,
;   MCNT (stepped once per main-loop pass), has stood still for VW_STALL
;   frames: the pause menu, the jump animation, the escape pod, the death
;   screen. Whatever is not flying goes quiet without a hook apiece.
vw_watch:
        lda     QQ12
        bne     @mute
        lda     ALTIT
        beq     @mute
        lda     QQ22+1
        bne     @mute
        lda     MCNT
        cmp     vw_mcnt
        beq     @still
        sta     vw_mcnt
        stz     vw_still
        bra     @fly
@still: lda     vw_still
        cmp     #VW_STALL
        bcs     @mute              ; frozen: muted until it moves again
        inc     vw_still
        bra     @fly
@mute:  lda     vw_state           ; a pair in progress: cut the phrase in
        beq     @quiet             ;   the FIFO (the launch prompt plays
        lda     #%10000000         ;   docked with no pair, so it is safe)
        sta     VERA_AUDIO_CTRL
        stz     vo_len
        stz     vo_len+1
@quiet: stz     vw_alert
        stz     vw_state
        stz     vw_arm
        rts
@fly:   lda     CABTMP
        cmp     #VW_TMP_ARM
        bcs     @tmp
        lda     vw_alert           ; hot holds until REL (hysteresis)
        cmp     #2
        bne     @alt
        lda     CABTMP
        cmp     #VW_TMP_REL
        bcs     @tmp
@alt:   lda     ALTIT
        cmp     #VW_ALT_ARM
        bcc     @low
        lda     vw_alert           ; low holds until REL
        cmp     #1
        bne     @none
        lda     ALTIT
        cmp     #VW_ALT_REL
        bcc     @low
@none:  stz     vw_alert
        rts
@low:   lda     #1
        sta     vw_alert
        rts
@tmp:   lda     #2
        sta     vw_alert
        rts

; vw_say - speak the latched phrase; returns its length in frames in A and
;   the phrase (1/2) in X. A phrase that another caller has started keeps
;   the voice for as long as the engine is feeding it (the Thargoids' clips
;   in flight, x16-missions): the alert's utterance is counted as said, and
;   the cadence goes on from it, so the alert speaks again at its next turn.
vw_say:
        ldx     vw_phrase          ; Set X to the pair's phrase, 1 or 2

        lda     vo_len             ; If the engine has samples of a phrase
        ora     vo_len+1           ; still to feed, that phrase keeps the
        bne     @held              ; voice, so jump to @held with this
                                   ; utterance counted as said

        lda     vp_index-1,x
        ldx     #VW_VOL
        jsr     voice_play
        ldx     vw_phrase
@held:  lda     vp_frames-1,x
        rts
vp_index:  .byte VOICE_ALT, VOICE_PULLUP
vp_frames: .byte VOICE_ALT_FRAMES, VOICE_PULLUP_FRAMES
vp_gap:    .byte VW_GAP_ALT, VW_GAP_PUL
