; ===========================================================================
; x16-hyper.inc - the hyperspace jump's beats, shared by the streak field
; (x16-hyper.asm) and its sound (x16-hypsnd.asm). Both live in BANK_HYPER.
; ===========================================================================

; --- the beats (frames at 60 Hz: the bank's own frame loop, no governor)
B_APPEAR    = 6                    ; dull points, still            0.10 s
B_BRIGHT    = 6                    ; mid white points, still       0.10 s
B_WHITE     = 6                    ; full white points, STILL      0.10 s
                                   ;   (the field is at full white before
                                   ;   any streak grows)
B_STRETCH   = 26                   ; BOTH ENDS GROW: every streak stretches
                                   ;   from its point, inner end toward the
                                   ;   centre, outer toward the edge, the
                                   ;   field still anchored     0.43 s
                                   ;   (the storyboard's beat 2)
B_WARP      = 150                  ; the ramp, then the full-speed tunnel,
                                   ;   PLUS 2/0.1 LY (QQ8)
B_WITCH     = 30                   ; the witch tunnel: a stumble     0.50 s
B_DECEL     = 16                   ; the field slows to a stop       0.27 s
B_SETTLE    = 40                   ; gather to an even field         0.67 s
FLASH_FRAMES = 2                   ; one white-out, in frames

; --- the sound's phases (snd_enter's argument). The COUNTDOWN is not one of
;     these: it ticks from the flight loop's seam, not the bank's frame loop
SP_IDLE     = 0
SP_COUNT    = 1
SP_HOLD     = 2                    ; the appear / brighten / white / stretch
                                   ;   beats: the crescendo held
SP_ENTRY    = 3                    ; THE LAUNCH: the boom as the streaks
                                   ;   stretch (the warp's first frames; it
                                   ;   hands over to the tunnel itself)
SP_TUNNEL   = 4                    ; the warp (and the witch tunnel)
SP_DECEL    = 5
SP_SETTLE   = 6
