; ===========================================================================
; x16-trumbles.asm - THE TRUMBLES ON THE CANOPY. The Master keeps the C64's
; Trumble bookkeeping - TRIBBLE, the hold, the inventory line, the breeding on
; arrival - with the C64's sprite mover cut out. This is the X16's own mover:
; up to TRUMB_MAX VERA sprites (71 up, the free block above the frame) crawl
; the space view while the hold has Trumbles, stepped from mloop_seam once an
; iteration. The frames come from TRUMBLES.BIN at VRAM_TRUMBLES
; (build_trumbles.py from assets/trumbles/trumbles16.png): 16x16 4bpp on
; palette windows 8-11, whose entries 2-15 are the fur in four colourways (the
; blip ladder uses entry 1 only) - a Trumble wears window 8 + (its index mod
; 4).
;
; Resident: trumble_seam, the bank bracket alone (the mover sits in
; SCRBANK; the flight loop maps the blueprints). The body runs on the
; main thread after frame_present, so its sprite attribute writes never
; race the FX line core, and it hides everything on any view but the
; space view and when docked.
;
; The main loop makes that call only while the hold may have Trumbles in it,
; so the screens bank is not mapped and unmapped on every pass to find an
; empty hold. The loop's call, trumb_jsr in x16-draw's mloop_seam, is a JSR or
; a BIT of the same three bytes. x16-missions' trumb_arm writes the JSR
; wherever a hold can gain Trumbles - a new game, a commander loaded from a
; file, the purchase - and the mover writes the BIT at the end of the pass on
; which it finds the hold empty and every sprite hidden (trumble_tick's
; @done). Between the two a Trumble count that is not zero keeps the call:
; they breed on every arrival, and five in the hold show none on the canopy.
;
; The hyperspace tunnel's slide follows the same switch. The tunnel calls
; trumble_slide, the slide's bracket in low RAM, on every frame of a
; jump. The bracket's first instruction, at trumb_tay, is its own TAY
; while the hold may have Trumbles, and an RTS while it has none, which
; hands the tunnel its return with the jump's bank still mapped.
; trumb_arm writes the TAY with its JSR, and the mover writes the RTS with
; its BIT.
;
; Behaviour: each Trumble carries a direction, an animation and a timer;
; when the timer runs out it picks again - half the time a walk in a new
; direction, a quarter idling, a quarter a hop or a blink - and walking
; ones bounce off their patch's edges. Two kinds: most live in the space
; view, hopping about; every seventh (one from seven aboard, four at the
; full thirty) scurries across the dash at double pace, over the dials.
; How many show follows the hold:
; one for a few, one more per 16, the full thirty from 480.
; ===========================================================================

.include "x16-defs.inc"
.include "x16-mem.inc"
.include "trumbles_gen_rt.inc"     ; out/: TRUMB_FRAMES, the animation table

.import scr_push, tok_pop          ; x16-bank: the SCRBANK bracket
.import trumb_jsr                  ; x16-draw: the main loop's call of the
                                   ;   mover, which the mover sets to OP_BIT
                                   ;   when the hold is empty
.import TRIBBLE                    ; the hold's Trumble count (2 bytes)
.import con_void                   ; x16-contracts: the contract in hand void
.import DORND                      ; the seed's random numbers (A)
.import CABTMP                     ; the cabin temperature (the hot moan, the cure)
.import BST                        ; fuel scoops (the cure's patched LDA BST)
.import noise2_x16                 ; x16-sound: a row at this call's pitch / volume
.import TP, CASH                   ; the mission byte (bit 4: the Trumble offer
                                   ;   made) and the cash pot (its test)
.import YESNO, BAY                 ; the offer's Y/N, and the docking bay
.import LCASH                      ; the price
.import ext_call                   ; x16-missions: the missions bank's stub
.import DETOK                      ; the extended token printer (bank-wrapped)
.importzp QQ11, QQ12               ; view type, docked flag

.export trumble_seam
.export trumble_hide               ; the view-change hide (ttx66's list)
.export trumb_cook_x16             ; the sun cure (the fuel-scoop path's patch)
.export trumb_pod_x16              ; the escape pod's stowaways (ESCAPE's patch)
.export trumb_offer_x16            ; the mission offer (DOENTRY's EN4 patch)
.export trumble_slide              ; the jump's windshield slide (x16-hyper)
.export trumb_tay                  ; the slide's first instruction, whose
                                   ;   opcode x16-missions' trumb_arm writes

TRUMB_MAX  = 30                    ; on the canopy at most (the C64 managed 6)
TRUMB_FLOOR = 32                   ; in the hold before the ramp starts: the
                                   ;   first shows at 48, the thirtieth at 512
TRUMB_SPR0 = 71                    ; the first sprite number (71-100)
TRUMB_B7   = %01010000             ; 16x16; the palette offset is added per
                                   ;   Trumble: window 8 + (i mod the colours)
TRUMB_Z    = %00001100             ; z = 3 everywhere: UPPERMOST - over the
                                   ;   text, the sight and the blips (moved to
                                   ;   101 / 102-112: the VERA compositor gives
                                   ;   an equal-z overlap to the lower sprite
                                   ;   number, and every dial sits at z 2)
.assert TRUMB_COLOURS = 4, error, "the colourway pick is i AND 3"
X_MIN      = 4
X_MAX      = 300
Y_MIN      = 4                     ; the view dwellers' rows
VIEW_YMAX  = 164                   ;   (a sprite's height above the dash)
DASH_Y0    = 184                   ; the dash dwellers' rows
Y_MAX      = 224                   ;   (a sprite's height above the screen's end)
ANIM_RATE  = 6                     ; frames per animation step
SFX_TRIB   = 14                    ; the C64's sfxtrib row, "Trumbles dying"
SL_CX      = 152                   ; the slide's centre: the view's middle
SL_CY      = 84                    ;   (160, 92) as a sprite's corner
OFFER_CASH = $C4                   ; the C64's test: CASH+2 at $C4 or more

; the animations, in the sheet's row order (trumb_anim_start / _len)
A_IDLE  = TRUMB_IDLE
A_WALK  = TRUMB_WALK
A_HOP   = TRUMB_HOP
A_BLINK = TRUMB_BLINK

.segment "CODE"
; trumble_seam - the resident bracket: map SCRBANK, run the mover, map
;   the caller's bank back. Clobbers A, X (scr_push's contract). The main
;   loop calls it while the hold may have Trumbles in it (trumb_jsr).
trumble_seam:
        jsr     scr_push
        jsr     trumble_tick
        jmp     tok_pop

; trumb_cook_x16 - THE SUN CURE, the C64's, restored over the block the
;   Master keeps commented out: a scaffold patch on the fuel-scoop path's
;   LDA BST (MA33, right after the 224 check). At a cabin temperature of
;   240 up the hold's Trumbles halve every pass. Ends with the LDA BST it
;   replaced, flags intact for the BEQ that follows. Resident: the flight
;   loop's own path.
trumb_cook_x16:
        lda     CABTMP
        cmp     #240
        bcc     :+
        lsr     TRIBBLE+1
        ror     TRIBBLE
:       lda     BST
        rts

; trumb_pod_x16 - THE ESCAPE POD IS NO CURE, the C64's block restored over the
;   one the Master keeps commented out in ESCAPE (a scaffold patch on the LDA
;   #70 that follows it, so this ends with that load). With Trumbles in the
;   hold, a random 1, 3, 5 or 7 of them hitch a ride in the pod - the C64's
;   AND #7 / ORA #1 - and breed again in the new ship. The sun is the only
;   cure (trumb_cook_x16). Resident: ESCAPE is flight code.
trumb_pod_x16:
        jsr     con_void           ; the contract in hand is void: the ship,
                                   ;   its cargo and its passenger are gone
                                   ;   (x16-contracts)
        lda     TRIBBLE
        ora     TRIBBLE+1
        beq     :+                 ; none aboard: nothing hitches a ride
        jsr     DORND
        and     #7
        ora     #1
        sta     TRIBBLE
        stz     TRIBBLE+1
:       lda     #70                ; the new ship's full tank, as ESCAPE had it
        rts

; trumb_offer_x16 - THE TRUMBLE MISSION OFFER, the C64's TBRIEF, restored
;   over the check the Master keeps commented out at DOENTRY's EN4 (a
;   scaffold patch on its JMP BAY, so the other missions' checks run first).
;   The C64's test as it stands: the third byte of CASH at $C4 or more - that
;   byte alone, so 5017.6 Cr opens the window and more cash can close it
;   again - and TP bit 4 clear. Bit 4 is set before the question, so the
;   offer is made once, taken or not. The brief is the C64's token 199, the
;   Merchant Prince of Thrun; Y pays 5000 Cr for one Trumble.
trumb_offer_x16:
        lda     CASH+2
        cmp     #OFFER_CASH
        bcc     @bay
        lda     TP
        and     #%00010000
        bne     @bay
        lda     TP
        ora     #%00010000
        sta     TP
        lda     #199               ; the brief: extended token 199, restored
        jsr     DETOK              ;   from the C64 into the token table
        jsr     YESNO              ; C set = Y
        bcc     @bay
        ldy     #>50000            ; 5000.0 Cr, in tenths
        ldx     #<50000
        jsr     LCASH
        inc     TRIBBLE            ; one Trumble aboard
        lda     #11                ; and the commander's file says so (the
        jsr     ext_call           ;   missions bank: TP only records that the
                                   ;   offer was MADE; a badge will want to
                                   ;   know that it was taken)
@bay:   jmp     BAY

; trumble_slide - the jump's windshield: A = the field speed (hyp_spd, 0
;   to 7). x16-hyper's draw_frame calls it after each flip, from the jump's
;   bank; the bracket maps SCRBANK and restores the caller's. Clobbers A,
;   X, Y. The bracket is entered only while the hold may have Trumbles in
;   it: its first opcode, at trumb_tay, is set with the main loop's call
;   of the mover (trumb_arm writes the pair, and so does the mover's
;   @done).
trumble_slide:
trumb_tay:
        rts                        ; The slide's first instruction, as it is
                                   ; while the hold has no Trumbles: the
                                   ; tunnel's call returns at once, with the
                                   ; jump's bank still mapped. The missions
                                   ; bank's trumb_arm writes TAY's opcode here
                                   ; (OP_TAY) at each new game, load and
                                   ; purchase, which keeps the field's speed in
                                   ; Y while scr_push uses A and X, and the
                                   ; bracket below then runs on every frame of
                                   ; the jump. The mover writes RTS's opcode
                                   ; back (OP_RTS) once the hold is empty and
                                   ; the last Trumble is hidden
        jsr     scr_push
        tya
        jsr     tb_slide
        jmp     tok_pop

; trumble_hide - every Trumble sprite off (z = 0): the screen clear's
;   view-change list, so the death and title screens - which never run
;   the mover - do not keep the last frame's Trumbles. The mover's state
;   is untouched: its next space-view pass rewrites every live record.
;   Resident (ttx66 is), one byte per record through the increment-8 port.
trumble_hide:
        stz     VERA_CTRL
        lda     #<(VRAM_SPR_ATTR + TRUMB_SPR0 * 8 + 6)
        sta     VERA_ADDR_L
        lda     #>(VRAM_SPR_ATTR + TRUMB_SPR0 * 8 + 6)
        sta     VERA_ADDR_M
        lda     #$41               ; increment 8, bank 1: byte 6 to byte 6
        sta     VERA_ADDR_H
        ldx     #TRUMB_MAX
:       stz     VERA_DATA0
        dex
        bne     :-
        rts

.segment "SCRBANK"
tb_shown:  .res 1                  ; sprites live now (0 = all hidden)
tb_want:   .res 1                  ; sprites the hold calls for this pass
tb_i:      .res 1                  ; the loop index (DORND clobbers X)
tb_hi:     .res 1                  ; a sprite record address's high byte
tb_x:      .res TRUMB_MAX          ; x low
tb_xh:     .res TRUMB_MAX          ; x bit 8
tb_y:      .res TRUMB_MAX
tb_dx:     .res TRUMB_MAX          ; -1 / 0 / 1
tb_dy:     .res TRUMB_MAX
tb_anim:   .res TRUMB_MAX
tb_frame:  .res TRUMB_MAX
tb_timer:  .res TRUMB_MAX          ; frames to the next decision
tb_step:   .res TRUMB_MAX          ; frames into the animation step
tb_dash:   .res TRUMB_MAX          ; 1 = a dash dweller, 0 = the view
tb_t:      .res 1                  ; the chatter's chance
tb_slid:   .res 1                  ; 1 = a jump slid them (crawl back in)
tb_spd:    .res 1                  ; the slide: this frame's field speed,
tb_sh:     .res 1                  ;   its shift,
tb_d:      .res 1                  ;   an offset from the centre (lo, hi)
tb_dh:     .res 1
tb_m:      .res 1                  ;   and the step it earns

; trumble_tick - once a main-loop pass: the chatter, then hide, seed,
;   cull, step.
trumble_tick:
        jsr     tb_chatter
        lda     QQ12
        bne     @hide
        lda     QQ11
        bne     @hide
        jsr     tb_count
        beq     @hide
        cmp     tb_shown
        beq     @run
        sta     tb_want
        bcc     @fewer
        lda     tb_shown           ; more: seed the newcomers
        sta     tb_i
@sl:    jsr     tb_seed
        inc     tb_i
        lda     tb_i
        cmp     tb_want
        bcc     @sl
        bra     @set
@fewer: sta     tb_i               ; fewer: hide the surplus
@fl:    jsr     tb_hide
        inc     tb_i
        lda     tb_i
        cmp     tb_shown
        bcc     @fl
@set:   lda     tb_want
        sta     tb_shown
@run:   lda     tb_slid            ; back from a jump: crawl in from the edges
        beq     :+
        jsr     tb_unpin
:       stz     tb_i
@loop:  jsr     tb_step_one
        inc     tb_i
        lda     tb_i
        cmp     tb_shown
        bcc     @loop
        rts
@hide:  lda     tb_shown
        beq     @done
        stz     tb_i
@hl:    jsr     tb_hide
        inc     tb_i
        lda     tb_i
        cmp     tb_shown
        bcc     @hl
        stz     tb_shown
@done:  lda     TRIBBLE            ; If the hold has Trumbles, jump to @keep
        ora     TRIBBLE+1          ; to return with the main loop's call of us
        bne     @keep              ; as it is

        lda     #OP_BIT            ; The hold is empty and every Trumble is
        sta     trumb_jsr          ; hidden, so our work is done: write BIT's
                                   ; opcode over the main loop's call of us,
                                   ; and the loop runs on in low RAM until
                                   ; trumb_arm (x16-missions) writes the call
                                   ; back for a hold with Trumbles in it

        lda     #OP_RTS            ; The hyperspace tunnel's slide has no
        sta     trumb_tay          ; Trumbles to move either, so write RTS's
                                   ; opcode over its first instruction, and
                                   ; the tunnel's call of it returns at once
                                   ; until trumb_arm writes the TAY back

@keep:  rts                        ; Return from the subroutine

; tb_chatter - the C64's main-game-loop block: with 256 or more aboard, a
;   14% chance a pass of one more (never past 32767), and a squeak whose
;   chance rises with the hundreds - T = the high byte * 2, or the high
;   byte alone when the cabin is hot (224 up) - at a random pitch 64-255
;   and half volume; hot, a low random pitch 0-15 at full volume: the sun
;   cooking them. Row 14, sfxtrib, through noise2_x16 - the C64's numbers.
tb_chatter:
        lda     TRIBBLE+1
        beq     @out
        jsr     DORND
        cmp     #220               ; C = a birth (14%)
        lda     TRIBBLE
        adc     #0
        sta     TRIBBLE
        bcc     @sq
        inc     TRIBBLE+1
        bpl     @sq
        dec     TRIBBLE+1          ; never past 32767
@sq:    lda     TRIBBLE+1
        sta     tb_t
        lda     CABTMP
        cmp     #224
        bcs     :+
        asl     tb_t               ; cool: twice the chance
:       jsr     DORND
        cmp     tb_t
        bcs     @out
        jsr     DORND
        ora     #64
        tax                        ; the pitch: 64-255
        lda     #$80               ; sustain 8 of 15, instant release
        ldy     CABTMP
        cpy     #224
        bcc     @say
        txa
        and     #15                ; hot: a low moan...
        tax
        lda     #$F1               ; ...at full volume
@say:   ldy     #SFX_TRIB
        jsr     noise2_x16
@out:   rts

; tb_count - A = sprites the hold calls for (0-TRUMB_MAX), Z set on 0.
tb_count:
        lda     TRIBBLE            ; (hi lo) less TRUMB_FLOOR: the ramp is one
        sec                        ;   per 16 as ever, but counted from the
        sbc     #TRUMB_FLOOR       ;   floor rather than from nothing, so a
        tay                        ;   fresh purchase and the first jump's brood
        lda     TRIBBLE+1          ;   show none and the crawlers start around
        sbc     #0                 ;   the second jump. 512 past the floor: the
        bcc     @none              ;   lot. Else (hi lo) / 16, the high byte 0
        cmp     #2                 ;   or 1 by now
        bcs     @max
        lsr     a
        tya
        ror     a
        lsr     a
        lsr     a
        lsr     a
        beq     @out               ; none yet: Z set for the caller
        cmp     #TRUMB_MAX + 1
        bcc     @out
@max:   lda     #TRUMB_MAX
        rts
@none:  lda     #0
@out:   rts

; tb_seed - Trumble tb_i starts somewhere on its patch, deciding at once.
tb_seed:
        ldx     tb_i
        txa                        ; every seventh (6, 13, 20, 27) lives on
        sec                        ;   the dash
@m7:    sbc     #7
        bcs     @m7
        adc     #7                 ; A = i mod 7
        cmp     #6
        beq     :+
        lda     #0
        bra     @kind
:       lda     #1
@kind:  sta     tb_dash,x
        jsr     DORND
        ldx     tb_i
        clc
        adc     #20                ; x 20-275
        sta     tb_x,x
        lda     #0
        adc     #0
        sta     tb_xh,x
        jsr     DORND
        ldx     tb_i
        ldy     tb_dash,x
        bne     @ondash
        and     #$7F
        clc
        adc     #12                ; the view: y 12-139
        bra     @y
@ondash:
        and     #$1F
        clc
        adc     #DASH_Y0 + 6       ; the dash: y 190-221
@y:     sta     tb_y,x
        lda     #1
        sta     tb_timer,x         ; decide on the first step
        stz     tb_anim,x
        stz     tb_frame,x
        stz     tb_step,x
        stz     tb_dx,x
        stz     tb_dy,x
        rts

; tb_decide - a fresh timer and a new animation for Trumble tb_i. The view:
;   half the time a walk in a random direction, a quarter a hop, a quarter
;   a rest (idle or blink). The dash: three quarters a walk, a quarter a
;   rest - scurrying, never hopping.
tb_decide:
        jsr     DORND
        ldx     tb_i
        pha
        and     #$3F
        clc
        adc     #30                ; 30-93 frames until the next choice
        sta     tb_timer,x
        pla
        lsr     a                  ; the top two bits: 0-3
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        ldy     tb_dash,x
        bne     @dash
        cmp     #2                 ; the view: walk, walk, hop, rest
        bcc     @walk
        bne     @rest
        lda     #A_HOP
        bra     @set
@dash:  cmp     #3                 ; the dash: walk, walk, walk, rest
        bcc     @walk
@rest:  jsr     DORND              ; a rest: idle or blink
        ldx     tb_i
        and     #1
        beq     @idle
        lda     #A_BLINK
        bra     @set
@idle:  lda     #A_IDLE
        bra     @set
@walk:  jsr     DORND
        ldx     tb_i
        pha
        and     #3
        tay
        lda     dir_tab,y
        sta     tb_dx,x
        pla
        lsr     a
        lsr     a
        and     #3
        tay
        lda     dir_tab,y
        sta     tb_dy,x
        lda     tb_dx,x            ; never still: then walk right
        ora     tb_dy,x
        bne     :+
        lda     #1
        sta     tb_dx,x
:       lda     #A_WALK
@set:   sta     tb_anim,x
        stz     tb_frame,x
        stz     tb_step,x
        rts
dir_tab: .byte $FF, 0, 1, 1
ylo_tab: .byte Y_MIN, DASH_Y0      ; the two patches' rows, by kind
yhi_tab: .byte VIEW_YMAX, Y_MAX

; tb_step_one - Trumble tb_i: the timer, the walk with its bounces, the
;   animation step, then its sprite record.
tb_step_one:
        ldx     tb_i
        dec     tb_timer,x
        bne     @move
        jsr     tb_decide
        ldx     tb_i
@move:  lda     tb_anim,x
        cmp     #A_WALK
        bne     @anim
        jsr     tb_xstep
        ldx     tb_i
        lda     tb_dash,x          ; the dash's scurry: two steps a frame
        beq     @ychk
        jsr     tb_xstep
        ldx     tb_i
@ychk:  lda     tb_step,x          ; y moves every other frame: a crawl
        and     #1
        bne     @anim
        lda     tb_dy,x
        beq     @anim
        ldy     tb_dash,x          ; the kind's rows
        lda     tb_dy,x
        bmi     @up
        inc     tb_y,x
        lda     tb_y,x
        cmp     yhi_tab,y
        bcc     @anim
        lda     #$FF               ; the patch's foot: turn back
        sta     tb_dy,x
        bra     @anim
@up:    dec     tb_y,x
        lda     tb_y,x
        cmp     ylo_tab,y
        bcs     @anim
        lda     #1                 ; the patch's top: turn back
        sta     tb_dy,x
@anim:  inc     tb_step,x
        lda     tb_step,x
        cmp     #ANIM_RATE
        bcc     @draw
        stz     tb_step,x
        inc     tb_frame,x
        ldy     tb_anim,x
        lda     tb_frame,x
        cmp     trumb_anim_len,y
        bcc     @draw
        stz     tb_frame,x
        cpy     #A_HOP             ; the one-shots end in idle
        bcc     @draw
        lda     #A_IDLE
        sta     tb_anim,x
@draw:  jmp     tb_write

; tb_xstep - one step along x for Trumble X, bouncing off the edges.
;   Preserves X.
tb_xstep:
        lda     tb_dx,x
        beq     @out
        bmi     @left
        inc     tb_x,x             ; right
        bne     :+
        inc     tb_xh,x
:       lda     tb_xh,x
        beq     @out
        lda     tb_x,x
        cmp     #<X_MAX
        bcc     @out
        lda     #$FF               ; the right edge: turn back
        sta     tb_dx,x
        rts
@left:  lda     tb_x,x
        bne     :+
        dec     tb_xh,x
:       dec     tb_x,x
        lda     tb_xh,x
        bne     @out
        lda     tb_x,x
        cmp     #X_MIN
        bcs     @out
        lda     #1                 ; the left edge
        sta     tb_dx,x
@out:   rts

; tb_write - the sprite record for Trumble tb_i: image, position, z and
;   the h-flip for walking left, size and palette.
tb_write:
        ldx     tb_i
        stz     VERA_CTRL          ; ADDR0
        jsr     tb_record          ; A = the record's low byte, tb_hi its high
        sta     VERA_ADDR_L
        lda     tb_hi
        sta     VERA_ADDR_M
        lda     #$11               ; increment 1, bank 1
        sta     VERA_ADDR_H
        ldy     tb_anim,x
        lda     trumb_anim_start,y
        clc
        adc     tb_frame,x
        asl     a                  ; frames are 128 B = 4 units of 32
        asl     a
        clc
        adc     #<(VRAM_TRUMBLES >> 5)
        sta     VERA_DATA0
        lda     #>(VRAM_TRUMBLES >> 5)
        adc     #0
        sta     VERA_DATA0         ; bit 7 clear: 4bpp
        lda     tb_x,x
        sta     VERA_DATA0
        lda     tb_xh,x
        sta     VERA_DATA0
        lda     tb_y,x
        sta     VERA_DATA0
        stz     VERA_DATA0
        lda     #TRUMB_Z           ; byte 6: z 3, uppermost
        ldy     tb_dx,x            ; the art faces left: flip for right
        beq     :+
        bmi     :+
        ora     #1
:       sta     VERA_DATA0
        txa                        ; byte 7: the size, and the colourway's
        and     #3                 ;   window - 8 + (i mod 4)
        clc
        adc     #TRUMB_PAL_OFFSET
        ora     #TRUMB_B7
        sta     VERA_DATA0
        rts

; tb_hide - Trumble tb_i's sprite off (z = 0).
tb_hide:
        ldx     tb_i
        stz     VERA_CTRL
        jsr     tb_record
        clc
        adc     #6                 ; byte 6 of the record
        sta     VERA_ADDR_L
        lda     tb_hi
        adc     #0
        sta     VERA_ADDR_M
        lda     #$01               ; no increment, bank 1
        sta     VERA_ADDR_H
        stz     VERA_DATA0
        rts

; tb_record - the sprite attribute record of Trumble tb_i: A = the low
;   byte of VRAM_SPR_ATTR + (TRUMB_SPR0 + i) * 8, tb_hi = the high byte.
;   X = tb_i on return.
tb_record:
        ldx     tb_i
        txa
        clc
        adc     #TRUMB_SPR0
        stz     tb_hi
        asl     a
        rol     tb_hi
        asl     a
        rol     tb_hi
        asl     a
        rol     tb_hi
        pha
        lda     tb_hi
        clc
        adc     #>VRAM_SPR_ATTR
        sta     tb_hi
        pla
        rts


; ---------------------------------------------------------------------------
; tb_slide - THE WINDSHIELD: they slide radially to the screen edge, as if on
;   a windshield. A = the jump's field speed. Each frame every live Trumble
;   moves away from the view's centre by (its distance >> a speed shift) + 1 -
;   the far ones fly, the near ones creep and then catch up - eyes shut, until
;   it sits at its patch's edge; the dash dwellers slide along the dash only.
;   At speed 0 (the still beats) they hold. Every record is rewritten each
;   frame: the jump's own TT66 hid them. tb_slid tells the next flight pass to
;   send them crawling back.
; ---------------------------------------------------------------------------
tb_slide:
        sta     tb_spd
        lda     tb_shown
        bne     :+
        rts
:       lda     #1
        sta     tb_slid
        stz     tb_i
@loop:  lda     tb_spd             ; speed 0 (the still beats): they hold
        beq     :+
        jsr     tb_slide_one
:       jsr     tb_write
        inc     tb_i
        lda     tb_i
        cmp     tb_shown
        bcc     @loop
        rts

; tb_slide_one - Trumble tb_i's step outward at speed tb_spd (1 up).
tb_slide_one:
        ldx     tb_i
        ldy     tb_spd
        cpy     #8                 ; (SPD_MAX is 7: the table's reach)
        bcc     :+
        ldy     #7
:       lda     slide_sh-1,y
        sta     tb_sh
        lda     #A_BLINK           ; eyes shut against the wind
        sta     tb_anim,x
        lda     #1
        sta     tb_frame,x
        lda     tb_x,x             ; x: the offset from the centre
        sec
        sbc     #<SL_CX
        sta     tb_d
        lda     tb_xh,x
        sbc     #>SL_CX
        sta     tb_dh
        jsr     tb_mag
        ldx     tb_i
        lda     tb_dh
        bmi     @xl
        lda     tb_x,x             ; right of centre: out to the right
        clc
        adc     tb_m
        sta     tb_x,x
        lda     tb_xh,x
        adc     #0
        sta     tb_xh,x
        beq     @y                 ; under 256: short of the edge
        lda     tb_x,x
        cmp     #<X_MAX
        bcc     @y
        lda     #<X_MAX
        sta     tb_x,x
        bra     @y
@xl:    lda     tb_x,x             ; left of centre: out to the left
        sec
        sbc     tb_m
        sta     tb_x,x
        lda     tb_xh,x
        sbc     #0
        sta     tb_xh,x
        bcc     @xmin              ; past zero
        bne     @y                 ; still 256 up
        lda     tb_x,x
        cmp     #X_MIN
        bcs     @y
@xmin:  lda     #X_MIN
        sta     tb_x,x
        stz     tb_xh,x
@y:     lda     tb_dash,x          ; the dash dwellers keep their row
        bne     @done
        lda     tb_y,x
        sec
        sbc     #SL_CY
        sta     tb_d
        lda     #0
        sbc     #0
        sta     tb_dh
        jsr     tb_mag
        ldx     tb_i
        lda     tb_dh
        bmi     @yu
        lda     tb_y,x             ; below centre: down to the view's foot
        clc
        adc     tb_m
        bcs     @ymax
        cmp     #VIEW_YMAX
        bcc     @yset
@ymax:  lda     #VIEW_YMAX
        bra     @yset
@yu:    lda     tb_y,x             ; above centre: up to the top
        sec
        sbc     tb_m
        bcc     @ymin
        cmp     #Y_MIN
        bcs     @yset
@ymin:  lda     #Y_MIN
@yset:  sta     tb_y,x
@done:  rts
slide_sh: .byte 6, 5, 5, 4, 4, 3, 3   ; the shift by field speed 1-7

; tb_mag - tb_m = (|offset| >> tb_sh) + 1 for the 16-bit offset (tb_dh
;   tb_d), whose size is under 256. Clobbers A, X.
tb_mag:
        lda     tb_d
        ldx     tb_dh
        bpl     :+
        eor     #$FF               ; negative: the magnitude is -offset
        inc     a
:       ldx     tb_sh
        beq     @one
@sh:    lsr     a
        dex
        bne     @sh
@one:   inc     a
        sta     tb_m
        rts

; tb_unpin - the first flight pass after a jump: every Trumble opens its
;   eyes and walks back toward the view's centre (the dash dwellers along
;   the dash) for a fresh 40-103 frames, then mingles as ever.
tb_unpin:
        stz     tb_slid
        stz     tb_i
@l:     ldx     tb_i
        lda     #A_WALK
        sta     tb_anim,x
        stz     tb_frame,x
        stz     tb_step,x
        lda     #$FF               ; x: toward the centre
        ldy     tb_xh,x
        bne     :+                 ; 256 up: walk left
        ldy     tb_x,x
        cpy     #SL_CX
        bcs     :+                 ; right of centre: walk left
        lda     #1
:       sta     tb_dx,x
        stz     tb_dy,x
        lda     tb_dash,x          ; the dash dwellers: along the dash
        bne     @t
        lda     #$FF               ; y: toward the centre
        ldy     tb_y,x
        cpy     #SL_CY
        bcs     :+
        lda     #1
:       sta     tb_dy,x
@t:     jsr     DORND
        ldx     tb_i
        and     #$3F
        clc
        adc     #40
        sta     tb_timer,x
        inc     tb_i
        lda     tb_i
        cmp     tb_shown
        bcc     @l
        rts
