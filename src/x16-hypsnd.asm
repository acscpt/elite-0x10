; ===========================================================================
; x16-hypsnd.asm - THE HYPERSPACE JUMP'S SOUND.
;
; The engine and its state live in BANK_HYPER beside the streak field; low RAM
; keeps a stub for the countdown's tick and one flag.
;
; THE TIMELINE, on the game's own clocks: COUNTDOWN  the engines rumble up
;   from nothing to a crescendo. TT102 runs the Master's countdown once per
;   main-loop ITERATION - 15 iterations for the first count, 5 for each of the
;   other 14, 85 in all - and the flight loop is governed to 20 Hz, so the
;   countdown is 4.25 s and this phase TICKS FROM THE LOOP'S SEAM
;   (hyp_count_x16, once per iteration) with its ramps tuned to those 85
;   ticks. Each count's events (an engine kicking in, the crescendo) key off
;   the on-screen digit QQ22+1, so the sound follows the countdown exactly.
;   Four engines spool up in stages (A/B from the start, C at count 3, D at
;   count 6, a second FM growl at count 4) over a noise bed and a low
;   SUB-RUMBLE whose level jitters more the further the count runs.
;   HOLD       the bank's appear / brighten / white / stretch beats (44
;              frames, 60 Hz): the crescendo HELD while the field is drawn
;              as points, brightens and stretches both ways - the engines
;              still climbing a little (the overspool), the sub-rumble
;              jittering on.
;   ENTRY      THE LAUNCH, on the warp's first frames (EN_FRAMES): the boom
;              held at full, the sub-rumble to full, the whoosh racing up, the
;              engines surging through it, an FM hit under it, the drone / sub
;              / growl diving an octave - as the streaks stretch. It hands
;              over to the tunnel itself after EN_FRAMES.
;   TUNNEL     the warp: the rumble ON THE JIGGLE'S OWN CADENCE - the bed
;              and the sub-rumble ride hyp_jolt, the very value shake_apply
;              moved the picture by this frame (0-3 rows, masked by the
;              field speed), so every jolt of the picture is a jolt of the
;              sound, and a big one fires a THUMP. The witch tunnel enters
;              here directly.
;   DECEL +    THUNDER for the arrival: three or four claps (a noise crack
;   SETTLE     rolling off on one of two alternating voices, a thud, an FM
;              hit), EACH WITH ITS LIGHTNING - a clap writes the bank's
;              hyp_flash. The plan runs back from the settle's end with the
;              big clap's whole roll-off inside, its window the decel and the
;              settle, so the last clap cuts the engines dead, rolls out alone
;              and ENDS ON THE SETTLE'S LAST FRAME; the bank's own EXIT flash
;              follows on those last frames, in silence. The bank returns to
;              silence (snd_off is the net).
;
; VOICES (the ownership contract): the effect engine (x16-sound) owns PSG
; 3-5 and YM channel 1 from the VSYNC IRQ and can fire through the
; countdown (a laser, a hit), so this takes PSG 0-2 and 6-14 and YM 0, 2,
; 3, 4. The docking music owns the same voices while the docking computer
; flies; a jump under the docking computer is not a case the game invites.
;
; THREADING: every tick here runs on the MAIN THREAD - the seam for the
; countdown, the bank's draw_frame for the jump - never in the IRQ, so its
; YM writes cannot interleave with snd_thump's (an IRQ landing between a
; register select and its data write would misroute the data) and its PSG
; writes through ADDR0 sit inside the IRQ's own save/restore bracket. It
; sets DCSEL0/ADDRSEL0 and leaves ADDR0 wherever it finished: both call
; sites program ADDR0 afresh before they draw.
;
; The Master's VOL (0-7) attenuates every level; DNOIZ (Q) silences the
; chips while the machine runs on, so the sound comes back at the next
; flush if Q is pressed again.
; ===========================================================================

.include "x16-defs.inc"
.include "x16-mem.inc"
.include "x16-hyper.inc"

.import hyp_push, tok_pop          ; x16-bank - the BANK_HYPER bracket
.import rnd_step                   ; x16-hyper (the bank): the shared LFSR
.import hyp_rnd                    ;   and its state (read, not stepped)
.import hyp_jolt                   ; x16-hyper: this frame's shake, 0-3 rows
.import hyp_spd                    ; x16-hyper: the field speed 0-7
.import hyp_flash                  ; x16-hyper: the flash counter - a clap
                                   ;   sets it to FLASH_FRAMES: lightning
.importzp QQ22                     ; the seed: the countdown counters (+1 is
                                   ;   the on-screen digit, 15 -> 1, 0 = none)
.import DNOIZ                      ; sound disabled ("Q")
.import VOL                        ; the Master's 0-7 volume setting

.export hyp_count_x16              ; low RAM: the flight loop's seam tick
.export hypsnd_init                ; low RAM: boot (the flag is BSS noise)
.export snd_enter                  ; the bank: A = SP_* at each beat
.export snd_frame                  ; the bank: one frame of the jump's sound
.export snd_off                    ; the bank: everything silent, idle
.export snd_clap                   ; the bank: a clap now, with its lightning
                                   ;   (the misjump's interruption)

YM_REG       = $9F40               ; WRITE-ONLY; STATUS reads from YM_DATA
YM_DATA      = $9F41               ;   (bit 7 = busy)
PSG_BASE_M   = $F9                 ; PSG voice N = VRAM $1F9C0 + N*4
PSG_BANK_INC = $11                 ; bank 1, +1 auto-increment

; waveform byte: bits 7-6 = 00 pulse / 01 saw / 10 triangle / 11 noise,
; bits 5-0 = pulse duty
W_PULSE50 = %00111111
W_PULSE25 = %00011111
W_SAW     = %01000000
W_NOISE   = %11111111

; --- the timeline --------------------------------------------------------
CD_COUNTS  = 15                    ; the Master's countdown: 15 -> 1
CD_TICKS   = 15 + (CD_COUNTS-1)*5  ; main-loop iterations in all (85)
CD_CRESC   = CD_COUNTS-3           ; the crescendo's first count (15 ticks)
EN_FRAMES  = 32                    ; the launch's boom, frames (the warp's
                                   ;   first: B_WARP is 150)
THUD_FRAMES  = 5                   ; a clap's thud
THUMP_FRAMES = 6                   ; a tunnel jolt's thump
THUN_FRAMES  = 15                  ; a clap
THUN_LAST    = 28                  ; the last clap (12 at full, 16 rolling
                                   ;   off) - its roll ends the settle
CLAP_WINDOW  = B_DECEL + B_SETTLE  ; the clap plan's window, back from the
                                   ;   settle's end (56)
SURGE        = 8                   ; the entry's engine surge, a frame

.assert THUN_LAST <= B_SETTLE, error, "the big clap starts before the settle"
.assert THUN_LAST + 2 + FLASH_FRAMES >= THUN_FRAMES, error, "the clap before the last outlives the settle"

; --- the voices (see the ownership contract above) -------------------------
V_RUMBLE   = 0                     ; noise: the engine bed
V_ENGA     = 1                     ; saw: the engine tone
V_ENGB     = 2                     ; saw, detuned: the beat against it
                                   ; (6 is free: the countdown blip, dropped)
V_HISS     = 7                     ; noise, high clock: the tunnel's air
V_THUD     = 8                     ; pulse: the thumps and the claps' thuds
V_WHOOSH   = 9                     ; saw: the entry's rising whoosh
V_ENGC     = 10                    ; pulse: the third engine (count 3)
V_ENGD     = 11                    ; pulse: the fourth (count 6)
V_SUBRUM   = 12                    ; noise, low clock: the sub-rumble
V_THUNA    = 13                    ; noise: thunder, alternating with
V_THUNB    = 14                    ;   (claps overlap; adjacent: hit_tick)
NPSG       = 16                    ; the shadow is indexed by PSG voice
NOWN       = 11                    ; the voices flushed (own_tab)
S_DRONE    = 0                     ; YM slots (ym_ch maps them to channels)
S_SUB      = 1
S_GROWL2   = 2
S_HIT      = 3
NYM        = 4

; frequency words: Hz * 2.684 (word * 48828.125 / 131072 = Hz)
F_ENG_LO   = 148                   ; 55 Hz -> 110 Hz: engines A and B
F_ENG_HI   = 295
F_DETUNE   = 5                     ; ~2 Hz: the beat
F_ENGC_LO  = 220                   ; 82 Hz -> 165 Hz: engine C
F_ENGC_HI  = 443
F_ENGD_LO  = 295                   ; 110 Hz -> 220 Hz: engine D
F_ENGD_HI  = 590
F_THUD     = 150                   ; ~56 Hz: a clap's thud
F_THUMP    = 120                   ; ~45 Hz: a tunnel thump
F_WHOOSH0  = 540                   ; 200 Hz -> 1.27 kHz
F_WHOOSH1  = 3400
N_RUM_LO   = 300                   ; noise clocks: low = rumble
N_RUM_HI   = 1000
N_BOOM     = 2600                  ; the entry boom's start, falling to
N_BOOM_END = 500
N_TUNNEL   = 750
N_HISS     = 6000
N_SUB      = 200                   ; the sub-rumble: a low buzzing clock
N_THUN0    = 2600                  ; a clap's crack, falling to a roll
N_THUN_LAST = 3200                 ; the last clap's

; the glides, 8.8 signed fixed point (psg_delta): the whole change over the
; phase's length, so a count of ticks or frames retunes them
D_BED      = ((N_RUM_HI-N_RUM_LO)*256)/CD_TICKS
D_ENG      = ((F_ENG_HI-F_ENG_LO)*256)/CD_TICKS
D_ENGC     = ((F_ENGC_HI-F_ENGC_LO)*256)/(CD_TICKS-(10+5*3))
D_ENGD     = ((F_ENGD_HI-F_ENGD_LO)*256)/(CD_TICKS-(10+5*6))
D_BOOM     = -(((N_BOOM-N_BOOM_END)*256)/EN_FRAMES)
D_WHOOSH   = ((F_WHOOSH1-F_WHOOSH0)*256)/EN_FRAMES
D_HOLD_AB  = 2*256                 ; the hold's overspool, a frame: the
D_HOLD_C   = 3*256                 ;   engines climb ~30% more over the 44
D_HOLD_D   = 4*256                 ;   frames, the bed's clock brightens
D_HOLD_BED = 4*256
.assert D_WHOOSH < 127*256, error, "the whoosh glide overflows a signed byte"

; YM: semitone indices into kc_tab (index 0 = C#0; 8 = A0, 20 = A1, 27 = E2)
K_DRONE0   = 20                    ; A1 -> E2 over the countdown
K_DRONE1   = 27
K_DIVE     = 15                    ; E1: the entry's octave dive
K_SUB0     = 8                     ; A0 -> E1
K_SUB1     = 15
K_SUBDIVE  = 3                     ; E0: the sub's dive
K_G2_0     = 22                    ; B1 -> B2: the second growl
K_G2_1     = 34
K_G2_DIVE  = 22                    ; B1: its dive
K_HIT      = 8                     ; A0: the entry's hit and the thunder's
K_THUMP    = 15                    ; E1: a tunnel thump
TL_OFF     = 127

; --- the call-site macros: voice, value, rate ---------------------------------
.macro  PSGSET voice, freq, wave   ; freq + wave, glide cleared
        ldx     #voice
        lda     #<(freq)
        sta     hs_flo
        lda     #>(freq)
        sta     hs_fhi
        lda     #wave
        jsr     psg_set
.endmacro
.macro  PSGRAMP voice, level, rate ; level toward, a step every rate (0: now)
        ldx     #voice
        lda     #level
        ldy     #rate
        jsr     psg_ramp
.endmacro
.macro  PSGDELTA voice, d88        ; the glide, 8.8 signed
        ldx     #voice
        lda     #>(d88)
        ldy     #<(d88)
        jsr     psg_delta
.endmacro
.macro  YMLEVEL slot, tl, rate     ; TL toward, a step every rate (0: now)
        ldx     #slot
        lda     #tl
        ldy     #rate
        jsr     ym_level
.endmacro
.macro  YMNOTE slot, note
        ldx     #slot
        lda     #note
        jsr     ym_note
.endmacro

; ---------------------------------------------------------------------------
; LOW RAM: the seam stub and the flag
; ---------------------------------------------------------------------------
.segment "BSS"
hcs_on:     .res 1                 ; the countdown's sound is live (the gate
                                   ;   that lets the seam see a CANCELLED
                                   ;   countdown - RES2 zeroes QQ22 on death
                                   ;   and docking - without a bank switch
                                   ;   on every idle iteration)

.segment "CODE"

.pushseg
.segment "BOOT"                    ; boot-only: run once from boot_bank_run
                                   ;   (x16-boot) with BOOT_BANK mapped
hypsnd_init:                       ; boot: BSS is power-on noise
        stz     hcs_on
        rts
.popseg

; hyp_count_x16 - the flight loop's seam, once per iteration (mloop_seam and
;   the death loop's seam): the countdown's sound. Nothing counting and
;   nothing live = no bank switch. Clobbers A and X (the seams' own code
;   follows with fresh loads).
hyp_count_x16:
        lda     QQ22+1
        ora     hcs_on
        beq     @r
        jsr     hyp_push
        jsr     snd_count_tick
        jmp     tok_pop
@r:     rts

; ---------------------------------------------------------------------------
; THE BANK
; ---------------------------------------------------------------------------
.segment "HYPBANK"

own_tab:                           ; the PSG voices flushed and silenced
        .byte   V_RUMBLE, V_ENGA, V_ENGB, V_HISS, V_THUD, V_WHOOSH
        .byte   V_ENGC, V_ENGD, V_SUBRUM, V_THUNA, V_THUNB
ym_ch:  .byte   0, 2, 3, 4         ; YM slot -> channel (1 is snd_thump's)
snd_att:                           ; PSG attenuation by VOL 0-7 (the effect
        .byte   63, 48, 40, 32, 24, 16, 8, 0       ;   engine's own table)
ym_att: .byte   127, 48, 40, 32, 24, 16, 8, 0    ; TL added, by VOL

; ===========================================================================
; chip primitives
; ===========================================================================
ym_write:                          ; X = register, A = value. PRESERVES Y
        sta     hs_ymv             ;   (ym_patch's slot loop counts in Y)
        phy
        ldy     #0
@busy:  lda     YM_DATA            ; bit 7 = busy; bounded wait
        bpl     @go
        dey
        bne     @busy
@go:    stx     YM_REG
        nop
        nop
        lda     hs_ymv
        sta     YM_DATA
        ply
        rts

psg_point:                         ; ADDR0 -> PSG voice X, +1 increment.
        stz     VERA_CTRL          ;   Preserves X and Y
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

; att_update - the attenuations from VOL and DNOIZ, once per tick
att_update:
        ldx     VOL
        lda     snd_att,x
        ldy     ym_att,x
        ldx     DNOIZ
        beq     :+
        lda     #63                ; Q: silent
        ldy     #TL_OFF
:       sta     hs_att
        sty     hs_ymatt
        rts

; snd_off - every owned PSG voice silent (shadow and chip), every owned YM
;   slot keyed off, every plan and hit cleared, the machine idle, the
;   seam's flag down. The safety net at the jump's exit and the cancel
;   path for a countdown that never jumps.
snd_off:
        ldy     #NOWN-1
:       ldx     own_tab,y
        stz     psg_vol,x
        stz     psg_vtgt,x
        stz     psg_vrate,x
        stz     psg_dlo,x
        stz     psg_dhi,x
        stz     hitctr,x
        dey
        bpl     :-
        stz     hit_dec
        stz     clap_on
        stz     clap_rem
        jsr     att_update
        jsr     psg_flush
        ldx     #NYM-1
@ym:    stz     ym_trate,x
        stz     ym_pd,x
        lda     #TL_OFF
        sta     ym_tl,x
        sta     ym_tlt,x
        phx
        lda     #0
        jsr     ym_key             ; (clobbers X)
        plx
        dex
        bpl     @ym
        stz     phase
        stz     hcs_on
        rts

; ===========================================================================
; the PSG shadow: 16 voices of (freq 16.8, delta 8.8 signed, vol, wave),
; glided and flushed to the chip once a tick
; ===========================================================================
; psg_flush - write every OWNED voice: level less the VOL attenuation (or
;   silent under Q), both speakers.
psg_flush:
        ldy     #NOWN-1
@v:     ldx     own_tab,y
        jsr     psg_point
        lda     psg_flo,x
        sta     VERA_DATA0
        lda     psg_fhi,x
        sta     VERA_DATA0
        lda     psg_vol,x
        and     #$3F
        sec
        sbc     hs_att
        bcs     :+
        lda     #0
:       ora     #%11000000         ; both speakers
        sta     VERA_DATA0
        lda     psg_wave,x
        sta     VERA_DATA0
        dey
        bpl     @v
        rts

; psg_glide - every voice: freq (16.8) += delta (8.8, signed), then the
;   level ramps one step toward its target every psg_vrate ticks. The
;   unowned voices' shadows are zero and stay zero.
psg_glide:
        ldx     #NPSG-1
@v:     lda     psg_dlo,x          ; the fraction
        clc
        adc     psg_ffr,x
        sta     psg_ffr,x
        lda     psg_dhi,x          ; the integer part, sign-extended
        adc     psg_flo,x
        sta     psg_flo,x
        lda     psg_dhi,x
        bmi     @neg
        lda     #0
        bra     @hi
@neg:   lda     #$FF
@hi:    adc     psg_fhi,x
        sta     psg_fhi,x
        lda     psg_vrate,x        ; the level toward its target
        beq     @next
        dec     psg_vctr,x
        bne     @next
        sta     psg_vctr,x         ; reload (A = the rate)
        lda     psg_vol,x
        cmp     psg_vtgt,x
        beq     @next
        bcc     @up
        dec     psg_vol,x
        bra     @next
@up:    inc     psg_vol,x
@next:  dex
        bpl     @v
        rts

; psg_set - X = voice: freq = hs_flo/hi, wave = A, glide cleared
psg_set:
        sta     psg_wave,x
        lda     hs_flo
        sta     psg_flo,x
        lda     hs_fhi
        sta     psg_fhi,x
        stz     psg_ffr,x
        stz     psg_dlo,x
        stz     psg_dhi,x
        rts

; psg_ramp - X = voice: level toward A, one step every Y ticks (Y = 0: now)
psg_ramp:
        sta     psg_vtgt,x
        tya
        sta     psg_vrate,x
        sta     psg_vctr,x
        bne     :+
        lda     psg_vtgt,x
        sta     psg_vol,x
:       rts

; psg_delta - X = voice: freq delta = A (integer, signed) . Y (fraction)
psg_delta:
        sta     psg_dhi,x
        tya
        sta     psg_dlo,x
        rts

; ===========================================================================
; the YM shadow: four slots of (semitone index, key fraction, pitch delta in
; kf steps a tick, TL and its target/rate), each on its own channel
; ===========================================================================
; ym_patch - slot X: the growl - ALG 7, feedback A (<< 3) on M1 the only
;   live carrier, instant attack, held until key off. The other operators
;   silent. AMS 3: the LFO's tremolo reaches it.
ym_patch:
        pha
        lda     ym_ch,x
        sta     hs_ch
        pla
        ora     #%11000111         ; RL both + FB + ALG 7
        pha
        lda     hs_ch
        clc
        adc     #$20
        tax
        pla
        jsr     ym_write
        lda     hs_ch              ; $38+ch: PMS 0, AMS 3
        clc
        adc     #$38
        tax
        lda     #%00000011
        jsr     ym_write
        ldy     #0                 ; the four operator slots
@slot:  tya
        asl     a
        asl     a
        asl     a
        clc
        adc     hs_ch
        sta     hs_t               ; slot*8 + ch
        clc
        adc     #$40               ; DT1 0, MUL 1
        tax
        lda     #$01
        jsr     ym_write
        lda     hs_t
        clc
        adc     #$60               ; TL silent (set per tick)
        tax
        lda     #TL_OFF
        jsr     ym_write
        lda     hs_t
        clc
        adc     #$80               ; KS 0, AR 31
        tax
        lda     #$1F
        jsr     ym_write
        lda     hs_t
        clc
        adc     #$A0               ; AMS-enable, D1R 0 (hold)
        tax
        lda     #$80
        jsr     ym_write
        lda     hs_t
        clc
        adc     #$C0               ; DT2 0, D2R 0
        tax
        lda     #$00
        jsr     ym_write
        lda     hs_t
        clc
        adc     #$E0               ; D1L 0, RR 7
        tax
        lda     #$07
        jsr     ym_write
        iny
        cpy     #4
        bne     @slot
        rts

; ym_setup - the four slots' patches: growls on the drone and the second
;   growl (feedback 6 and 5), a sine on the sub, feedback 7 on the hit -
;   which gets AMS 0: the LFO rattle is the engines', not the hit's. Run at
;   every countdown start (the docking music repatches these channels).
ym_setup:
        ldx     #S_DRONE
        lda     #6<<3
        jsr     ym_patch
        ldx     #S_SUB
        lda     #0
        jsr     ym_patch
        ldx     #S_GROWL2
        lda     #5<<3
        jsr     ym_patch
        ldx     #S_HIT
        lda     #7<<3
        jsr     ym_patch
        lda     ym_ch+S_HIT
        clc
        adc     #$38
        tax
        lda     #0
        jmp     ym_write

; ym_ensure - slot X: if it is not keyed, note A and key it
ym_ensure:
        ldy     ym_on,x
        bne     :+
        jsr     ym_note
        phx
        lda     #1
        jsr     ym_key
        plx
:       rts

; ym_lfo - A = LFO frequency, X = AMD depth (0-127), Y = waveform (0 saw,
;   1 square, 2 triangle, 3 NOISE)
ym_lfo:
        pha
        phx
        tya
        ldx     #$1B
        jsr     ym_write
        pla
        and     #$7F               ; bit 7 clear = AMD
        ldx     #$19
        jsr     ym_write
        pla
        ldx     #$18
        jmp     ym_write

; ym_key - slot X: key on (A nonzero) or off (A = 0), all operators.
;   Clobbers X.
ym_key:
        sta     ym_on,x
        lda     ym_ch,x
        ldy     ym_on,x
        beq     :+
        ora     #%01111000
:       ldx     #$08
        jmp     ym_write

; ym_note - slot X: semitone index A, fraction 0, no glide
ym_note:
        sta     ym_idx,x
        stz     ym_kf,x
        stz     ym_pd,x
        rts

; ym_level - slot X: TL toward A, a step every Y ticks (0 = now)
ym_level:
        sta     ym_tlt,x
        tya
        sta     ym_trate,x
        sta     ym_tctr,x
        bne     :+
        lda     ym_tlt,x
        sta     ym_tl,x
:       rts

; ym_tick - every slot: glide the pitch (kf += pd, carrying into the
;   semitone index; |pd| <= 63 - one wrap a tick), ramp TL, write KC / KF /
;   TL (plus the VOL attenuation) to the slot's channel.
ym_tick:
        ldx     #NYM-1
@ch:    lda     ym_pd,x            ; --- pitch
        beq     @tl
        clc
        adc     ym_kf,x
        bmi     @down
        cmp     #64
        bcc     @kf
        sec
        sbc     #64
        inc     ym_idx,x
        bra     @kf
@down:  clc
        adc     #64
        dec     ym_idx,x
@kf:    sta     ym_kf,x
        lda     ym_idx,x           ; clamp to the table
        cmp     #48
        bcc     @tl
        lda     #47
        bit     ym_pd,x
        bpl     :+
        lda     #0
:       sta     ym_idx,x
        stz     ym_pd,x
@tl:    lda     ym_trate,x         ; --- level
        beq     @write
        dec     ym_tctr,x
        bne     @write
        sta     ym_tctr,x
        lda     ym_tl,x
        cmp     ym_tlt,x
        beq     @write
        bcc     @tup
        dec     ym_tl,x
        bra     @write
@tup:   inc     ym_tl,x
@write: lda     ym_ch,x
        sta     hs_ch
        phx
        ldy     ym_idx,x           ; KC
        lda     kc_tab,y
        pha
        lda     hs_ch
        clc
        adc     #$28
        tax
        pla
        jsr     ym_write
        plx
        phx
        lda     ym_kf,x            ; KF: bits 7-2
        asl     a
        asl     a
        pha
        lda     hs_ch
        clc
        adc     #$30
        tax
        pla
        jsr     ym_write
        plx
        phx
        lda     ym_tl,x            ; TL on M1 (operator 0): $60 + ch, plus
        clc                        ;   the attenuation, capped silent
        adc     hs_ymatt
        bcs     @off
        cmp     #TL_OFF
        bcc     :+
@off:   lda     #TL_OFF
:       pha
        lda     hs_ch
        clc
        adc     #$60
        tax
        pla
        jsr     ym_write
        plx
        dex
        bmi     @done
        jmp     @ch                ; (the body outgrew a branch)
@done:  rts

; kc_tab - key codes for semitone indices 0-47: octaves 0-3 of C# D D# E F
;   F# G G# A A# B C (the chip's note codes 0 1 2 4 5 6 8 9 10 12 13 14)
kc_tab:
        .byte $00,$01,$02,$04,$05,$06,$08,$09,$0A,$0C,$0D,$0E
        .byte $10,$11,$12,$14,$15,$16,$18,$19,$1A,$1C,$1D,$1E
        .byte $20,$21,$22,$24,$25,$26,$28,$29,$2A,$2C,$2D,$2E
        .byte $30,$31,$32,$34,$35,$36,$38,$39,$3A,$3C,$3D,$3E

; ===========================================================================
; THE PHASE MACHINE. The countdown ticks from the seam (snd_count_tick);
; the jump's phases are entered by the bank at each beat (snd_enter) and
; ticked by its frame loop (snd_frame). No phase counts its own length:
; the game's countdown and the bank's beats are the clocks.
; ===========================================================================
; snd_enter - A = SP_*: the phase, its frame count zeroed, its entry code
snd_enter:
        ldx     phase
        stx     ph_prev
        sta     phase
        stz     ph_frame
        asl     a
        tax
        jmp     (enter_tab,x)

enter_tab:
        .word   tk_idle, tk_idle, en_hold, en_entry, en_tunnel, en_decel
        .word   en_settle
tick_tab:
        .word   tk_idle, tk_idle, tk_hold, tk_entry, tk_tunnel, tk_decel
        .word   tk_settle

; snd_frame - one frame of the jump's sound: the phase's tick, the hits'
;   decays, the glides, the chips
snd_frame:
        jsr     att_update
        lda     phase
        asl     a
        tax
        jsr     @go
        jsr     hit_tick
        jsr     psg_glide
        jsr     ym_tick
        jsr     psg_flush
        inc     ph_frame
        rts
@go:    jmp     (tick_tab,x)

tk_idle:
        rts

; --- COUNTDOWN: the build (the seam's tick, 20 Hz) ---------------------------
; snd_count_tick - QQ22+1 is the on-screen digit (15 -> 1) or 0. The count
;   index c = 15 - QQ22+1 runs 0 -> 14; a change is a count's start (the
;   first count takes 15 iterations, the others 5). A digit while the
;   machine is idle starts the countdown; no digit while it is counting
;   is a cancel (death, docking).
snd_count_tick:
        lda     QQ22+1
        beq     @gone
        eor     #$FF               ; c = 15 - QQ22+1
        clc
        adc     #CD_COUNTS+1
        ldx     phase
        cpx     #SP_COUNT
        beq     @live
        pha                        ; the countdown starts
        jsr     snd_off
        jsr     ym_setup
        jsr     en_count
        lda     #SP_COUNT
        sta     phase
        lda     #1
        sta     hcs_on
        lda     #$FF               ; so the first count is a boundary
        sta     cd_count
        pla
@live:  cmp     cd_count
        beq     @tick
        sta     cd_count           ; a new count begins
        jsr     cd_boundary
@tick:  jsr     att_update
        jsr     cd_tick
        jsr     psg_glide
        jsr     ym_tick
        jmp     psg_flush
@gone:  lda     phase              ; no countdown: one was live? cancelled
        cmp     #SP_COUNT
        bne     @r
        jmp     snd_off
@r:     rts

; en_count - the countdown's voices: the noise bed climbing in clock and
;   level, the sub-rumble (its level per tick from rum_base + a jitter),
;   engines A and B spooling 55 -> 110 Hz over the whole countdown, the
;   drone A1 -> E2 and the sub an octave under it (no tremolo: see below).
;   Engines C and D and the second growl wait for their counts
;   (cd_boundary).
en_count:
        PSGSET  V_RUMBLE, N_RUM_LO, W_NOISE
        PSGDELTA V_RUMBLE, D_BED
        PSGRAMP V_RUMBLE, 4, 0
        PSGRAMP V_RUMBLE, 44, 2
        PSGSET  V_SUBRUM, N_SUB, W_NOISE
        PSGRAMP V_SUBRUM, 8, 0
        lda     #8
        sta     rum_base
        stz     rum_mask
        PSGSET  V_ENGA, F_ENG_LO, W_SAW
        PSGDELTA V_ENGA, D_ENG
        PSGRAMP V_ENGA, 28, 3
        PSGSET  V_ENGB, F_ENG_LO+F_DETUNE, W_SAW
        PSGDELTA V_ENGB, D_ENG
        PSGRAMP V_ENGB, 22, 3
        YMNOTE  S_DRONE, K_DRONE0
        lda     #6                 ; 7 semitones x 64 / 6 = 75 ticks
        sta     ym_pd+S_DRONE
        YMLEVEL S_DRONE, 96, 0
        YMLEVEL S_DRONE, 16, 1
        YMNOTE  S_SUB, K_SUB0
        lda     #6
        sta     ym_pd+S_SUB
        YMLEVEL S_SUB, 70, 0
        YMLEVEL S_SUB, 24, 2
        lda     #40                ; NO TREMOLO on the countdown (AMD 0; a
        ldx     #0                 ;   previous tunnel's rattle must not carry
        ldy     #2                 ;   over). A deep throb, quickening to 2 Hz
        jsr     ym_lfo             ;   by the last counts, would swing the
                                   ;   feedback growls between near-sine and
                                   ;   full chaotic drive twice a second - a
                                   ;   burst of sharp edges at each swing, heard
                                   ;   as "faint click click click" under the
                                   ;   hold. The tunnel's random noise-LFO
                                   ;   rattle has nothing periodic in it and
                                   ;   stays.
        ldx     #S_DRONE
        lda     #1
        jsr     ym_key
        ldx     #S_SUB
        lda     #1
        jmp     ym_key

; cd_boundary - count cd_count begins: the engines kicking in at their
;   counts, the sub-rumble's base and jitter widening, the crescendo's
;   ramps
cd_boundary:
        lda     cd_count
        cmp     #3                 ; count 3: engine C kicks in, 82 -> 165 Hz
        bne     @c4
        PSGSET  V_ENGC, F_ENGC_LO, W_PULSE25
        PSGDELTA V_ENGC, D_ENGC
        PSGRAMP V_ENGC, 10, 0      ; a kick, then the climb
        PSGRAMP V_ENGC, 24, 4
@c4:    lda     cd_count
        cmp     #4                 ; count 4: the second growl, B1 -> B2
        bne     @c6
        YMNOTE  S_GROWL2, K_G2_0
        lda     #14                ; 12 semitones x 64 / 14 = 55 ticks
        sta     ym_pd+S_GROWL2
        YMLEVEL S_GROWL2, 60, 0
        YMLEVEL S_GROWL2, 20, 1
        ldx     #S_GROWL2
        lda     #1
        jsr     ym_key
@c6:    lda     cd_count
        cmp     #6                 ; count 6: engine D, 110 -> 220 Hz
        bne     @base
        PSGSET  V_ENGD, F_ENGD_LO, W_PULSE50
        PSGDELTA V_ENGD, D_ENGD
        PSGRAMP V_ENGD, 8, 0
        PSGRAMP V_ENGD, 18, 4
@base:  lda     cd_count           ; the sub-rumble's base climbs 2 a count,
        asl     a                  ;   its jitter widens every fourth
        clc                        ;   count: 0, 1, 3, 7
        adc     #8
        sta     rum_base
        lda     cd_count
        lsr     a
        lsr     a
        tax
        lda     mask_tab,x
        sta     rum_mask
        lda     cd_count
        cmp     #CD_CRESC          ; the last three counts: the crescendo
        bcc     @noc
        PSGRAMP V_RUMBLE, 63, 1
        lda     #44
        sta     rum_base
        lda     #15
        sta     rum_mask
        PSGRAMP V_ENGA, 44, 1
        PSGRAMP V_ENGB, 38, 1
        PSGRAMP V_ENGC, 34, 1
        PSGRAMP V_ENGD, 26, 1
        YMLEVEL S_DRONE, 8, 1      ; the growls to the tunnel's drive, no
        YMLEVEL S_GROWL2, 12, 1    ;   hotter (TL 4 was a constant crackle)
@noc:   rts

mask_tab:
        .byte   0, 1, 3, 7

; cd_tick - every iteration of the countdown (and every frame of the
;   hold): the sub-rumble's jitter, the drone / sub / growl landing on
;   their targets
cd_tick:
        jsr     rnd_step           ; the sub-rumble: base + jitter
        and     rum_mask
        clc
        adc     rum_base
        sta     psg_vol+V_SUBRUM
        lda     ym_idx+S_DRONE     ; the drone stops rising at its target
        cmp     #K_DRONE1
        bcc     :+
        stz     ym_pd+S_DRONE
        lda     #K_DRONE1
        sta     ym_idx+S_DRONE
:       lda     ym_idx+S_SUB
        cmp     #K_SUB1
        bcc     :+
        stz     ym_pd+S_SUB
        lda     #K_SUB1
        sta     ym_idx+S_SUB
:       lda     ym_idx+S_GROWL2
        cmp     #K_G2_1
        bcc     :+
        stz     ym_pd+S_GROWL2
        lda     #K_G2_1
        sta     ym_idx+S_GROWL2
:       rts

; --- HOLD: the crescendo held under the still beats (appear / brighten /
;     white) ------------------------------------------------------------------
; The countdown's voices carry on at 60 Hz: the sub-rumble jitters, the
; ramps finish, and the engines' glides are swapped for a gentle OVERSPOOL
; (a fixed rise a frame) so the pitch is still climbing when the boom hits.
; No countdown ran (the sound was off): the patches and the crescendo now.
en_hold:
        lda     ph_prev
        cmp     #SP_COUNT
        beq     @spool
        jsr     ym_setup
        jsr     en_count
        lda     #CD_COUNTS-1
        sta     cd_count
        jsr     cd_boundary
@spool: PSGDELTA V_ENGA, D_HOLD_AB
        PSGDELTA V_ENGB, D_HOLD_AB
        PSGDELTA V_ENGC, D_HOLD_C
        PSGDELTA V_ENGD, D_HOLD_D
        PSGDELTA V_RUMBLE, D_HOLD_BED
        rts

tk_hold:
        jmp     cd_tick

; --- ENTRY: THE LAUNCH - the boom and the punch-through, on the warp's
;     first EN_FRAMES frames as the streaks stretch --------------------------
; The boom: noise at full for the whole entry, its clock falling from a
; crack to a roar; the sub-rumble to full; the whoosh races up over them
; and runs on into the tunnel; the engines SURGE - pitch up for the first
; half, back for the second - at their crescendo levels; an FM hit at A0
; dies away under it all; the drone, the sub and the growl dive an octave
; (64 kf steps a semitone, -60 a frame, landing on their floors in
; tk_entry). After EN_FRAMES tk_entry enters the tunnel itself.
en_entry:
        PSGSET  V_RUMBLE, N_BOOM, W_NOISE
        PSGDELTA V_RUMBLE, D_BOOM
        PSGRAMP V_RUMBLE, 63, 0
        PSGSET  V_SUBRUM, N_SUB, W_NOISE
        PSGRAMP V_SUBRUM, 63, 0
        PSGSET  V_WHOOSH, F_WHOOSH0, W_SAW
        PSGDELTA V_WHOOSH, D_WHOOSH
        PSGRAMP V_WHOOSH, 52, 0
        PSGRAMP V_WHOOSH, 0, 1
        PSGSET  V_ENGA, F_ENG_HI, W_SAW
        PSGRAMP V_ENGA, 44, 0
        PSGSET  V_ENGB, F_ENG_HI+F_DETUNE, W_SAW
        PSGRAMP V_ENGB, 38, 0
        PSGSET  V_ENGC, F_ENGC_HI, W_PULSE25
        PSGRAMP V_ENGC, 34, 0
        PSGSET  V_ENGD, F_ENGD_HI, W_PULSE50
        PSGRAMP V_ENGD, 26, 0
        lda     #SURGE
        jsr     surge_set
        lda     #K_HIT             ; the hit: A0, TL 0 dying 2 a frame (the
        sta     hs_note            ;   tunnel silences it)
        lda     #0
        ldy     #2
        jsr     hit_fire
        ldx     #S_DRONE           ; the drone, the sub and the growl (keyed
        lda     #K_DRONE1          ;   at the countdown's end notes if they
        jsr     ym_ensure          ;   are not) dive an octave, loud
        ldx     #S_SUB
        lda     #K_SUB1
        jsr     ym_ensure
        ldx     #S_GROWL2
        lda     #K_G2_1
        jsr     ym_ensure
        lda     #<(-60)
        sta     ym_pd+S_DRONE
        sta     ym_pd+S_SUB
        sta     ym_pd+S_GROWL2
        YMLEVEL S_DRONE, 4, 0
        YMLEVEL S_SUB, 12, 0
        YMLEVEL S_GROWL2, 8, 0
        rts

; surge_set - the four engines' pitch delta = A (integer, signed)
surge_set:
        sta     hs_t
        ldx     #V_ENGA
        jsr     @one
        ldx     #V_ENGB
        jsr     @one
        ldx     #V_ENGC
        jsr     @one
        ldx     #V_ENGD
@one:   lda     hs_t
        ldy     #0
        jmp     psg_delta

tk_entry:
        lda     ph_frame
        cmp     #EN_FRAMES
        bne     :+
        lda     #SP_TUNNEL         ; the boom is over: the rumble
        jmp     snd_enter
:       cmp     #EN_FRAMES/2
        bne     :+
        lda     #<(-SURGE)         ; half way: the surge falls back
        jsr     surge_set
:       ldx     #S_GROWL2          ; the dives land on their floors
@dv:    lda     ym_pd,x
        beq     @dn
        lda     ym_idx,x
        cmp     dive_floor,x
        beq     @land
        bcs     @dn
@land:  lda     dive_floor,x
        sta     ym_idx,x
        stz     ym_kf,x
        stz     ym_pd,x
@dn:    dex
        bpl     @dv
        rts

dive_floor:
        .byte   K_DIVE, K_SUBDIVE, K_G2_DIVE

; --- TUNNEL: the rumble on the jiggle's cadence -----------------------------
; The bed and the sub-rumble take their level from hyp_jolt every frame - the
; rows shake_apply just moved the picture by (0-3, masked by the field speed,
; so the rumble rises with the ramp and dies with the decel) - and a big jolt
; (3, once the last thump has died) fires a THUMP: a low pulse and an FM hit.
; The engines hold steady beating tones, a hiss of air over them; the drone
; and the growls rattle on the LFO's noise. The WITCH tunnel enters here cold
; (no entry beat): its levels land at once. FROM THE BOOM NOTHING STEPS: the
; bed's and the sub-rumble's level is the larger of the jolt formula and a
; TAIL that starts at the boom's 63 and sinks a step a frame, the bed's noise
; clock glides from the boom's end (500) to the tunnel's, and the entry's FM
; hit is left to die on its own.
en_tunnel:
        ldy     #2                 ; the ramps' rate: 2 from the entry, at
        lda     ph_prev            ;   once from cold (the witch tunnel)
        cmp     #SP_ENTRY
        beq     :+
        ldy     #0
:       sty     hs_rate
        lda     psg_vol+V_RUMBLE   ; the boom's level is the tail's start;
        sta     boom_tail          ;   from cold (the witch tunnel) it is 0
        bne     @warm              ;   and the voices start at the tunnel's
        PSGSET  V_RUMBLE, N_TUNNEL-32, W_NOISE
        PSGSET  V_SUBRUM, N_SUB, W_NOISE
        bra     @bed
@warm:  stz     psg_dlo+V_RUMBLE   ; the boom's clock glide stops: bed_clk
        stz     psg_dhi+V_RUMBLE   ;   takes the clock from here
@bed:   lda     psg_flo+V_RUMBLE
        sta     bed_clk
        lda     psg_fhi+V_RUMBLE
        sta     bed_clk+1
        PSGSET  V_HISS, N_HISS, W_NOISE
        PSGRAMP V_HISS, 14, 4
        PSGSET  V_ENGA, F_ENG_HI, W_SAW
        lda     #30
        ldy     hs_rate
        jsr     psg_ramp
        PSGSET  V_ENGB, F_ENG_HI+F_DETUNE, W_SAW
        lda     #24
        ldy     hs_rate
        jsr     psg_ramp
        PSGSET  V_ENGC, F_ENGC_HI, W_PULSE25
        lda     #22
        ldy     hs_rate
        jsr     psg_ramp
        PSGSET  V_ENGD, F_ENGD_HI, W_PULSE50
        lda     #16
        ldy     hs_rate
        jsr     psg_ramp
        PSGRAMP V_WHOOSH, 0, 1
        PSGSET  V_THUD, F_THUMP, W_PULSE50
        PSGRAMP V_THUD, 0, 0
        lda     #V_THUNA           ; (a clap before any plan: snd_clap)
        sta     thun_v
        ldx     #S_DRONE           ; the drone and the growls (keyed at
        lda     #K_DIVE            ;   their floors if they are not): held
        jsr     ym_ensure          ;   low, the LFO on NOISE - a random
        ldx     #S_SUB             ;   rattle on their amplitude, fast:
        lda     #K_SUBDIVE         ;   the jitter's own character
        jsr     ym_ensure
        ldx     #S_GROWL2
        lda     #K_G2_DIVE
        jsr     ym_ensure
        ldx     #S_DRONE
        lda     #8
        ldy     hs_rate
        jsr     ym_level
        ldx     #S_SUB
        lda     #16
        ldy     hs_rate
        jsr     ym_level
        ldx     #S_GROWL2
        lda     #14
        ldy     hs_rate
        jsr     ym_level
        lda     #200
        ldx     #90
        ldy     #3
        jsr     ym_lfo
        rts                        ; (the entry's hit dies on its own; the
                                   ;   thumps retrigger the slot)

tk_tunnel:
        lda     hyp_jolt           ; this frame's shake: 0-3 rows
        sta     hs_t
        asl     a                  ; the bed: 24 + jolt x 8 + speed x 2
        asl     a                  ;   (24-62)
        asl     a
        clc
        adc     #24
        sta     hs_lvl
        lda     hyp_spd
        asl     a
        clc
        adc     hs_lvl
        jsr     tail_max           ;   (or the boom's tail while it is louder)
        sta     psg_vol+V_RUMBLE
        lda     hs_t               ; the sub-rumble: 28 + jolt x 10 (28-58)
        asl     a
        asl     a
        asl     a
        clc
        adc     hs_t
        adc     hs_t
        adc     #28
        jsr     tail_max
        sta     psg_vol+V_SUBRUM
        lda     boom_tail          ; the tail sinks a step a frame
        beq     :+
        dec     boom_tail
:       jsr     bed_glide          ; the bed's clock: bed_clk toward the
        lda     hyp_rnd            ;   tunnel's, plus the wobble (the LFSR
        and     #$3F               ;   the shake stepped this frame)
        clc
        adc     bed_clk
        sta     psg_flo+V_RUMBLE
        lda     bed_clk+1
        adc     #0
        sta     psg_fhi+V_RUMBLE
        lda     hs_t               ; a big jolt: the thump
        cmp     #3
        bne     @nt
        lda     hitctr+V_THUD
        bne     @nt
        lda     #THUMP_FRAMES
        sta     hitctr+V_THUD
        ldx     #V_THUD
        lda     #<F_THUMP
        sta     psg_flo,x
        lda     #>F_THUMP
        sta     psg_fhi,x
        lda     #K_THUMP
        sta     hs_note
        lda     #12
        ldy     #14
        jsr     hit_fire
        lda     #<(-30)
        sta     ym_pd+S_HIT
@nt:    rts

; tail_max - A = max(A, boom_tail): the boom's tail while it is louder
tail_max:
        cmp     boom_tail
        bcs     :+
        lda     boom_tail
:       rts

; bed_glide - bed_clk 8 a frame toward N_TUNNEL-32 (a boom ends at 500, the
;   tunnel's base is 718: ~27 frames); it then hovers within 8, under the
;   0-63 wobble
bed_glide:
        lda     bed_clk
        cmp     #<(N_TUNNEL-32)
        lda     bed_clk+1
        sbc     #>(N_TUNNEL-32)
        bcc     @up
        lda     bed_clk            ; at or above: down
        sec
        sbc     #8
        sta     bed_clk
        bcs     :+
        dec     bed_clk+1
:       rts
@up:    lda     bed_clk            ; below: up
        clc
        adc     #8
        sta     bed_clk
        bcc     :+
        inc     bed_clk+1
:       rts

; --- DECEL: the wind-down, and the thunder's window opens -------------------
en_decel:
        PSGRAMP V_RUMBLE, 12, 1
        PSGDELTA V_RUMBLE, -20*256 ; the bed's clock falls away
        PSGRAMP V_SUBRUM, 16, 1
        PSGRAMP V_HISS, 0, 1
        PSGDELTA V_ENGA, -3*256    ; the engines sag: pitch and level down
        PSGRAMP V_ENGA, 10, 1
        PSGDELTA V_ENGB, -3*256
        PSGRAMP V_ENGB, 8, 1
        PSGDELTA V_ENGC, -4*256
        PSGRAMP V_ENGC, 8, 1
        PSGDELTA V_ENGD, -5*256
        PSGRAMP V_ENGD, 6, 1
        lda     #<(-3)             ; the drone and the growls sink
        sta     ym_pd+S_DRONE
        sta     ym_pd+S_SUB
        sta     ym_pd+S_GROWL2
        YMLEVEL S_DRONE, 40, 1
        YMLEVEL S_SUB, 50, 1
        YMLEVEL S_GROWL2, 44, 1
        lda     #60                ; the rattle slows
        ldx     #60
        ldy     #2
        jsr     ym_lfo
        lda     #CLAP_WINDOW       ; the thunder's window: the decel and
        jmp     clap_plan          ;   the settle, back from the end

tk_decel:
        jmp     clap_tick

; --- SETTLE: the gather, the thunder rolling on ------------------------------
en_settle:
        PSGRAMP V_RUMBLE, 0, 3     ; everything keeps sinking
        PSGRAMP V_SUBRUM, 0, 2
        PSGRAMP V_ENGA, 0, 3
        PSGRAMP V_ENGB, 0, 3
        PSGRAMP V_ENGC, 0, 3
        PSGRAMP V_ENGD, 0, 3
        PSGRAMP V_HISS, 0, 1
        YMLEVEL S_DRONE, 90, 1
        YMLEVEL S_SUB, 96, 1
        YMLEVEL S_GROWL2, 96, 1
        bit     clap_on            ; (a settle without its decel: a plan on
        bmi     :+                 ;   the settle alone)
        lda     #B_SETTLE
        jsr     clap_plan
:       rts

tk_settle:
        jmp     clap_tick

; clap_plan - A = the window (frames to the settle's end): 3 or 4 claps, ft[0]
;   = THUN_LAST (the big one, its roll ending ON the last frame), the others
;   FLASH_FRAMES + 2 + (rnd & 7) = 4-11 apart before it (this is the flash
;   plan too), each clamped to the window - and the thud and the thunder
;   voices readied, silent until a clap.
clap_plan:
        sta     clap_rem
        lda     #$80
        sta     clap_on
        jsr     rnd_step
        and     #1
        clc
        adc     #3
        sta     nfl
        lda     #THUN_LAST
        sta     ft
        ldx     #1
@n:     cpx     nfl
        bcs     @done
        jsr     rnd_step
        and     #7
        clc
        adc     #2+FLASH_FRAMES
        clc
        adc     ft-1,x
        cmp     clap_rem
        bcc     :+
        lda     clap_rem           ; (clamped: fires on the window's first
:       sta     ft,x               ;   frame)
        inx
        bra     @n
@done:  ldx     nfl
        dex
        stx     fi
        PSGSET  V_THUD, F_THUD, W_PULSE50
        PSGRAMP V_THUD, 0, 0
        PSGSET  V_THUNA, N_THUN0, W_NOISE
        PSGRAMP V_THUNA, 0, 0
        PSGSET  V_THUNB, N_THUN0, W_NOISE
        PSGRAMP V_THUNB, 0, 0
        lda     #V_THUNA
        sta     thun_v
        rts

; clap_tick - every frame of the window: the next clap when it is due (or
;   overdue - a clamped plan can stack two on the window's first frame;
;   one fires a frame). clap_rem counts the window down to 0.
clap_tick:
        lda     clap_rem
        beq     @done
        ldx     fi
        bmi     @dec
        lda     ft,x
        cmp     clap_rem
        bcc     @dec
        dec     fi
        jsr     clap
@dec:   dec     clap_rem
@done:  rts

; snd_clap - a clap outside the plan, for the bank: the misjump's two
;   interruption flashes are the lightning of two claps. The thunder voices
;   readied (no plan has), and never "the last" - the engines play on.
snd_clap:
        lda     #W_NOISE
        sta     psg_wave+V_THUNA
        sta     psg_wave+V_THUNB
        lda     #W_PULSE50
        sta     psg_wave+V_THUD
        stz     fi
        ; falls into clap

; clap - thunder: the flash, the thud, a noise clap on the next of the two
;   thunder voices, the FM hit. fi is already decremented: negative = the
;   LAST clap, the big one, which cuts every engine dead.
clap:
        lda     #FLASH_FRAMES      ; the lightning
        sta     hyp_flash
        ldx     #V_THUD
        lda     #<F_THUD
        sta     psg_flo,x
        lda     #>F_THUD
        sta     psg_fhi,x
        lda     #THUD_FRAMES
        sta     hitctr,x
        ldx     thun_v             ; the clap: a crack falling to a roll
        stx     hs_t
        txa
        eor     #(V_THUNA ^ V_THUNB)
        sta     thun_v
        lda     #<N_THUN0
        sta     psg_flo,x
        lda     #>N_THUN0
        sta     psg_fhi,x
        stz     psg_ffr,x
        stz     psg_dlo,x
        lda     #<(-120)
        sta     psg_dhi,x
        lda     #THUN_FRAMES
        sta     hitctr,x
        lda     #K_HIT             ; the hit: A0 diving, TL 0 dying 5 a frame
        sta     hs_note
        lda     #0
        ldy     #5
        jsr     hit_fire
        lda     #<(-40)
        sta     ym_pd+S_HIT
        lda     fi
        bpl     @rts
        ldx     hs_t               ; THE LAST: from a higher crack, longer,
        lda     #<N_THUN_LAST      ;   held at full for its first 12 frames,
        sta     psg_flo,x          ;   the thud longer too
        lda     #>N_THUN_LAST
        sta     psg_fhi,x
        lda     #<(-100)
        sta     psg_dhi,x
        lda     #THUN_LAST
        sta     hitctr,x
        lda     #8
        sta     hitctr+V_THUD
        stz     psg_vol+V_RUMBLE   ; and the engines cut dead
        stz     psg_vol+V_SUBRUM
        stz     psg_vol+V_ENGA
        stz     psg_vol+V_ENGB
        stz     psg_vol+V_ENGC
        stz     psg_vol+V_ENGD
        stz     psg_vol+V_HISS
        stz     psg_vol+V_WHOOSH
        ldx     #S_DRONE
        lda     #0
        jsr     ym_key
        ldx     #S_SUB
        lda     #0
        jsr     ym_key
        ldx     #S_GROWL2
        lda     #0
        jsr     ym_key
@rts:   rts

; --- the hits: counter-driven decays, every frame ---------------------------
; hit_fire - the FM hit: note hs_note, TL A, dying Y a frame (hit_tick).
;   The slot stays KEYED throughout - the patch holds (D1R 0), so TL alone
;   shapes each hit and there is no retrigger to time (a key off then on
;   inside one busy-wait is too close for the chip to see).
hit_fire:
        sta     ym_tl+S_HIT
        sty     hit_dec
        ldx     #S_HIT
        lda     hs_note
        jsr     ym_note
        lda     ym_on+S_HIT
        bne     :+
        ldx     #S_HIT
        lda     #1
        jmp     ym_key
:       rts

; hit_tick - the thud (V_THUD): level = ctr x 12 (capped at 63), its pitch
;   dropping 12 a frame - a HARD decay. The thunder voices: 63 while
;   ctr >= 16, then ctr x 4. The FM hit: TL climbs hit_dec a frame; at 100
;   it is silenced.
hit_tick:
        lda     hitctr+V_THUD
        beq     @thun
        asl     a
        asl     a
        sta     hs_t
        asl     a
        clc
        adc     hs_t
        cmp     #64
        bcc     :+
        lda     #63
:       sta     psg_vol+V_THUD
        dec     hitctr+V_THUD
        bne     :+
        stz     psg_vol+V_THUD
:       lda     psg_flo+V_THUD
        sec
        sbc     #12
        sta     psg_flo+V_THUD
        bcs     @thun
        dec     psg_fhi+V_THUD
@thun:  ldx     #V_THUNB
@tv:    lda     hitctr,x
        beq     @tn
        cmp     #16
        bcc     :+
        lda     #63
        bra     @tset
:       asl     a
        asl     a
@tset:  sta     psg_vol,x
        dec     hitctr,x
        bne     @tn
        stz     psg_vol,x
        stz     psg_dhi,x          ; and its clock stops falling
@tn:    dex
        cpx     #V_THUNA
        bcs     @tv
        lda     hit_dec            ; the hit
        beq     @done
        clc
        adc     ym_tl+S_HIT
        cmp     #100
        bcc     :+
        lda     #TL_OFF
        stz     hit_dec
:       sta     ym_tl+S_HIT
@done:  rts

; --- state, in the bank (the bank file carries it zeroed)
psg_flo:    .res NPSG              ; the PSG shadow, by PSG voice
psg_fhi:    .res NPSG
psg_ffr:    .res NPSG              ; the frequency's fraction
psg_dlo:    .res NPSG              ; the glide, 8.8 signed
psg_dhi:    .res NPSG
psg_vol:    .res NPSG
psg_vtgt:   .res NPSG
psg_vrate:  .res NPSG
psg_vctr:   .res NPSG
psg_wave:   .res NPSG
hitctr:     .res NPSG              ; per voice: a hit's frames left
ym_idx:     .res NYM               ; the YM shadow, by slot
ym_kf:      .res NYM
ym_pd:      .res NYM
ym_tl:      .res NYM
ym_tlt:     .res NYM
ym_trate:   .res NYM
ym_tctr:    .res NYM
ym_on:      .res NYM
phase:      .res 1                 ; SP_*
ph_prev:    .res 1                 ; the phase before snd_enter's
ph_frame:   .res 1                 ; frames into the jump's phase
cd_count:   .res 1                 ; the countdown's count index, 0-14
rum_base:   .res 1                 ; the countdown sub-rumble's base level
rum_mask:   .res 1                 ;   and its jitter mask
hit_dec:    .res 1                 ; the FM hit's TL step a frame (0: none)
boom_tail:  .res 1                 ; the boom's level, sinking under the rumble
bed_clk:    .res 2                 ; the bed's noise clock base (the wobble
                                   ;   rides on it)
thun_v:     .res 1                 ; the next thunder voice
clap_on:    .res 1                 ; bit 7: a clap plan is open
clap_rem:   .res 1                 ; the window's frames left
nfl:        .res 1                 ; claps planned
ft:         .res 4                 ; their counts (frames to the end), [0] last
fi:         .res 1                 ; the next to fire, -1 = none left
hs_flo:     .res 1                 ; psg_set's frequency
hs_fhi:     .res 1
hs_att:     .res 1                 ; this tick's PSG attenuation (VOL / Q)
hs_ymatt:   .res 1                 ;   and the TL added
hs_ymv:     .res 1                 ; ym_write's value
hs_ch:      .res 1                 ; a slot's channel
hs_t:       .res 1                 ; scratch
hs_lvl:     .res 1
hs_rate:    .res 1                 ; en_tunnel's ramp rate
hs_note:    .res 1                 ; hit_fire's note
