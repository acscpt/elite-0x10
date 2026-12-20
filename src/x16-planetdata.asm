; ---------------------------------------------------------------------------
; x16-planetdata.asm - THE DATA SCREEN'S GLOBE. On F6, Data on System, a
; slowly turning wireframe globe sits top right on the LCD panel BEHIND the
; text: the outline circle, four meridians, the equator and two parallels each
; side of it - the BBC's own planet drawer (CIRCLE, then PLS22 half-ellipses,
; the front half of each ring chosen the way PL9 chooses the equator's) called
; with our vectors rather than a planet's. A polar axis tilted a little toward
; the viewer, and one small-angle yaw step (MVS5, the hangar's) every
; PDT_EVERY dock-loop passes - slow on purpose, so a frame costs nothing that
; matters.
;
; THE FRAME LIVES IN THE BANK (pdt_frame), not in INWK: the data screen
; is reachable in FLIGHT too, and there the main loop copies every ship
; in and out of INWK each iteration - a globe kept in INWK showed the
; last-moved object's axes, untilted and still (hologram-flight-1). Each
; spin-and-draw borrows INWK's three vectors and RAT2 (pdt_enter), and
; puts them back (pdt_leave).
;
; THE BANK RULE: everything lives in BANK_SCREENS, entered by a direct
; in-bank JMP from TT25_cold (its tail call to PDESC, the description, is
; scaffold-patched to pdt_screen_x16, which does the PDESC call itself)
; and ticked from the market's HME1 hook on QQ11 = 1. No resident code.
;
; DOUBLE-BUFFERED (the third cut; the first two raced the beam on the
; shown buffer): the screen build paints the panel into BOTH buffers but
; the banner black and the title rule only into the shown one, so at the
; globe's start the banner rows are cloned across; then every frame draws
; into the BACK buffer - the box restriped with the panel's own lit/dark
; rows (pdt_erase, its own copy of the market's fill engine: it holds the
; globe from two frames back), the rings - and swaps the layer's tile
; base at the vblank. No
; race, any draw time, no partial frame ever shown; the terminal lines
; stay because the back buffer carries the same panel. The flight loop's
; own flip is NOT used: it clears the new back buffer's dirty band, which
; would black the panel rows. Nothing else draws on the bitmap while the
; data screen is up, so draw_buf is put back to the shown buffer (the
; docked convention) after each swap.
; ---------------------------------------------------------------------------

.include "x16-defs.inc"
.include "x16-mem.inc"

.importzp K, K2, K3, K4            ; the circle / ellipse inputs (seed ZP)
.importzp XX16                     ; the ellipse vectors' sign bits
.importzp CNT2, TGT, STEPSZ        ; the arc start, length and step (STEPSZ
                                   ;   is the BBC's STP)
.importzp COL                      ; the line colour (a direct-slot marker)
.importzp INWK                     ; the ship workspace: the globe's frame
.importzp RAT2                     ; MVS5's sense of rotation
.importzp P, Q                     ; ARCTAN's inputs
.import WPLS2                      ; the seed: the ball line heap reset
.import CIRCLE                     ; the seed: the outline
.import PLS22                      ; the seed: the ellipse rasteriser
.import FMLTU                      ; the seed: A * Q / 256
.import ARCTAN                     ; the seed: arctan(P / Q) -> A, 0-255
.import MVS5                       ; the seed: the small-angle rotation step
.import TIDY                       ; the seed: re-orthonormalise the frame
.import PDESC                      ; the seed: the system description
.import rowtab_lo, rowtab_hi       ; x16-draw: the bitmap's row VRAM bases
                                   ;   (pdt_erase's restripe)
.import draw_buf                   ; x16-draw: the buffer drawn into
.importzp DL                       ; the vblank ticker (WSCAN's flag)

.export pdt_screen_x16             ; TT25_cold's tail (in-bank)
.export pdt_tick                   ; the HME1 hook's QQ11 = 1 branch (in-bank)

PDT_CX        = 250                ; the globe's centre (16-bit x, top right,
PDT_CY        = 96                 ;   over the text)
PDT_R         = 60
PDT_Q         = PDT_R * 8 / 3      ; FMLTU(component, PDT_Q) = component *
                                   ;   R / 96 (96 = 1.0 in the seed's frames)
PDT_COL       = $80 | 9            ; S_STAR_O #48F, the chart-star blue, as a
                                   ;   direct slot: the table's one dim blue
PDT_EVERY     = 4                  ; dock-loop passes a step (~25 a second: 3.6
                                   ;   degrees every 160 ms, a turn in 16 s)
PDT_BOX_Y0    = PDT_CY - PDT_R - 2 ; the restripe box: rows 34..159 (even
PDT_BOX_ROWS  = PDT_R * 2 + 6      ;   start: the panel's lit rows are even)
PDT_BOX_COL   = (PDT_CX - PDT_R - 4) / 8 * 4 ; byte column 92 (x 184)
PDT_BOX_COLS  = 16                 ; sixteen text columns: x 184..311
PDT_CLONE_ROWS = 32                ; the banner rows cloned to the back
                                   ;   buffer at the start (the rule sits
                                   ;   at row 23; the panel below is in
                                   ;   both already): 32 * 160 = 20 pages
TILEBASE_A    = (VRAM_BUF_A >> 9) & $FC   ; the layer's tile base per
TILEBASE_B    = (VRAM_BUF_B >> 9) & $FC   ;   buffer (x16-draw's formula)
PDT_TILT_C    = 90                 ; the polar axis, tilted 20 degrees toward
PDT_TILT_S    = 33                 ;   the viewer: cos / sin of 20 in 96ths
SIN45         = 181                ; the meridians at 45 and 135 (0.707 * 256)
COS30         = 222                ; the parallels at +-30 and +-60
SIN30         = 128
COS60         = 128
SIN60         = 222
RING_STP      = 2                  ; 16 segments a half-ring (CIRCLE's own
                                   ;   step for the outline is 4 at this R)
; THE ARCS (hologram-1: "the lines don't connect to the rim and there's an
; occasional stray line"). PLS22 draws while CNT <= TGT with CNT stepping
; by STP after each point, so an arc of L steps (L + 1 points) wants TGT =
; L: the BBC's 31 drew 15 segments of the 16 a half needs, and every ring
; stopped 11 degrees short of the rim. The start angle rounds to the
; NEAREST 64th (the BBC truncates). And a PARALLEL is not a great circle:
; with the axis leaning toward the viewer the north one shows more than
; half and the south one less - the visible arc is 360 - 2 * delta about
; the far point, delta = acos(-tan(lat) * roofv_z / h), h = sqrt(96^2 -
; roofv_z^2), a CONSTANT here because the axis is the spin axis: 68.5 /
; 111.5 degrees for +-45 at 20 degrees of tilt = 12 / 20 steps of 64 -
; so the north arc runs 40 steps from the great-circle start less 4, the
; south 24 steps from it plus 4. The fixed half overshot the south one
; onto the back of the globe: those were the strays.
ARC_GREAT     = 32                 ; a great circle's front half, steps.
                                   ;   The parallels' arcs and starts are in
                                   ;   pdt_par_tab, from the same formula:
                                   ;   +-30: delta 77.8 / 102.2 degrees,
                                   ;   +-60: 50.7 / 129.3 (the axis at 20)

.segment "SCRBANK"

; pdt_screen_x16 - TT25_cold's tail: the globe's frame set up and drawn,
; then the description types over it (PDESC, the call the patch replaced).
; The rts returns to TT25's trampoline as PDESC's would have.
pdt_screen_x16:
        ldx     #17                ; the three orientation vectors: zero
@z:     stz     pdt_frame,x        ;   (the frame's image of INWK+9..26)
        dex
        bpl     @z
        lda     #PDT_TILT_C        ; roofv, the polar axis: (0, cos, -sin)
        sta     pdt_frame+9        ;   - up, leaning toward us (INWK+18)
        lda     #$80 | PDT_TILT_S
        sta     pdt_frame+11       ;   (INWK+20)
        sta     pdt_frame+3        ; nosev: (0, -sin, -cos) - toward us,
        lda     #$80 | PDT_TILT_C  ;   dipped to stay square to roofv
        sta     pdt_frame+5        ;   (INWK+12, INWK+14)
        lda     #96                ; sidev: (1, 0, 0) (INWK+22)
        sta     pdt_frame+13
        lda     #PDT_EVERY
        sta     pdt_cnt
        stz     pdt_steps
        stz     pdt_shown          ; the build presents A (the docked way)
        jsr     pdt_clone          ; the banner rows into B as well
        jsr     pdt_enter
        jsr     pdt_draw           ; the globe, under the text to come
        jsr     pdt_leave
        jmp     PDESC              ; the description (the tail call kept)

; pdt_enter / pdt_leave - the globe's frame into INWK's three vectors and
; its spin sense into RAT2, the owner's saved; and back, the frame kept
; (the spin advanced it).
pdt_enter:
        ldx     #17
:       lda     INWK+9,x
        sta     pdt_save,x
        lda     pdt_frame,x
        sta     INWK+9,x
        dex
        bpl     :-
        lda     RAT2
        sta     pdt_rat
        lda     #%10000000         ; the spin's sense
        sta     RAT2
        rts
pdt_leave:
        ldx     #17
:       lda     INWK+9,x
        sta     pdt_frame,x
        lda     pdt_save,x
        sta     INWK+9,x
        dex
        bpl     :-
        lda     pdt_rat
        sta     RAT2
        rts

; pdt_tick - every dock-loop pass on the data screen: on its cadence, one
; yaw step about the polar axis (MVS5 on the sidev / nosev pairs, the
; taxi-in's triple), a TIDY every 64 steps against the drift, a redraw.
pdt_tick:
        dec     pdt_cnt
        beq     @step
        rts
@step:  lda     #PDT_EVERY
        sta     pdt_cnt
        jsr     pdt_enter          ; INWK is ours until pdt_leave
        ldx     #21                ; (sidev_x, nosev_x)
        ldy     #9
        jsr     MVS5
        ldx     #23                ; (sidev_y, nosev_y)
        ldy     #11
        jsr     MVS5
        ldx     #25                ; (sidev_z, nosev_z)
        ldy     #13
        jsr     MVS5
        inc     pdt_steps
        lda     pdt_steps
        and     #63
        bne     :+
        jsr     TIDY
:       jsr     pdt_draw
        jmp     pdt_leave

; pdt_draw - into the back buffer: the box restriped, the line heap reset,
; the outline and the rings drawn; then the swap.
pdt_draw:
        lda     pdt_shown
        eor     #1
        sta     draw_buf           ; the back buffer takes the frame
        jsr     pdt_erase
        jsr     WPLS2              ; the ball line heap back to its start
                                   ;   (LSP = 1) - as PL9 does every frame.
                                   ;   Without it LSP climbs ~140 a frame,
                                   ;   wraps, and BLINE's break markers go
                                   ;   stale: an occasional straight line
                                   ;   from one ring's end to the next's
                                   ;   start (hologram-line-1)
        lda     #PDT_COL
        sta     COL
        jsr     pdt_centre         ; K3 / K4 = the centre
        lda     #PDT_R
        sta     K
        stz     K+1
        jsr     CIRCLE             ; the outline (STP by R; the heap reset)
        ; --- the meridians: roofv with the horizontal at 0, 45, 90, 135
        lda     #$FF
        sta     pdt_scale          ; whole radius
        stz     pdt_shift          ; a great circle: the half from its
        lda     #ARC_GREAT         ;   silhouette crossing
        sta     pdt_len
        ldx     #0
@mer:   stx     pdt_k
        jsr     pdt_horiz          ; pdt_v = the horizontal for meridian X
        ldx     #15                ; u = roofv
        jsr     pdt_setu
        jsr     pdt_centre
        jsr     pdt_ring
        ldx     pdt_k
        inx
        cpx     #4
        bne     @mer
        ; --- the parallels and the equator: nosev with sidev at cos lat,
        ;     the centre along the axis by sin lat; TOP TO BOTTOM, so the
        ;     last ring drawn is the lowest, where the beam is not
        ldx     #9
        jsr     pdt_setu           ; u = nosev
        ldx     #21
        jsr     pdt_setv           ; v = sidev
        stz     pdt_k
@par:   ldx     pdt_k
        lda     pdt_par_tab,x      ; cos lat: the ring's radius factor
        sta     pdt_scale
        lda     pdt_par_tab+1,x    ; sin lat: the move along the axis
        sta     pdt_ofs
        lda     pdt_par_tab+3,x    ; the arc's start, from the half's
        sta     pdt_shift
        lda     pdt_par_tab+4,x    ;   and its steps
        sta     pdt_len
        jsr     pdt_centre
        lda     pdt_par_tab+2,x    ; the sense: north or south
        jsr     pdt_offset
        jsr     pdt_ring
        lda     pdt_k
        clc
        adc     #5
        sta     pdt_k
        cmp     #25
        bne     @par
        ; falls into pdt_flip

; pdt_flip - the buffers swapped at the vblank: the layer's tile base to
; the buffer just drawn, draw_buf back to the shown one (the docked
; convention, for anything that might draw live).
pdt_flip:
        stz     DL
:       lda     DL
        beq     :-
        lda     pdt_shown
        eor     #1
        sta     pdt_shown
        beq     @a
        lda     #TILEBASE_B
        bra     @set
@a:     lda     #TILEBASE_A
@set:   sta     VERA_L0_TILEBASE
        lda     pdt_shown
        sta     draw_buf
        rts

; pdt_clone - the banner rows of buffer A copied to buffer B (port 0 reads
; A, port 1 writes B, both stepping by one): 20 pages.
pdt_clone:
        lda     #1
        sta     VERA_CTRL          ; port 1: B
        lda     #<VRAM_BUF_B
        sta     VERA_ADDR_L
        lda     #>VRAM_BUF_B
        sta     VERA_ADDR_M
        lda     #ADDRH_INC1 | (VRAM_BUF_B >> 16)
        sta     VERA_ADDR_H
        stz     VERA_CTRL          ; port 0: A
        lda     #<VRAM_BUF_A
        sta     VERA_ADDR_L
        lda     #>VRAM_BUF_A
        sta     VERA_ADDR_M
        lda     #ADDRH_INC1 | (VRAM_BUF_A >> 16)
        sta     VERA_ADDR_H
        ldx     #>(PDT_CLONE_ROWS * 160)
        ldy     #0
@c:     lda     VERA_DATA0
        sta     VERA_DATA1
        iny
        bne     @c
        dex
        bne     @c
        rts

; pdt_erase - the box back to the panel's stripes, lit / dark alternating
; from an even row: the market's fill engine (mkt_fill), copied here with
; the box's fixed settings as constants. The market lives in BANK_DOCKED
; now, and this bank can neither run its code without a bracket nor read
; its settings, so the globe keeps its own - bank bytes, not low RAM.
pdt_erase:
        lda     #$88               ; slot 8 (S_LCD) in both nibbles: lit
        sta     pdt_fpat
        lda     #PDT_BOX_ROWS
        sta     pdt_rows
        ldy     #PDT_BOX_Y0
        lda     #CTRL_DCSEL2
        sta     VERA_CTRL
        lda     #%01000000         ; FX_CTRL: cache-write enable
        sta     VERA_FX_CTRL
        lda     #CTRL_DCSEL6
        sta     VERA_CTRL
@row:   clc
        lda     rowtab_lo,y
        adc     #PDT_BOX_COL
        sta     VERA_ADDR_L
        lda     rowtab_hi,y
        adc     #0
        sta     VERA_ADDR_M
        lda     draw_buf
        ora     #ADDRH_INC4        ; +4 auto-increment
        sta     VERA_ADDR_H
        lda     pdt_fpat
        sta     VERA_FX_CACHE_L    ; four bytes = eight pixels of one colour
        sta     VERA_FX_CACHE_M
        sta     VERA_FX_CACHE_H
        sta     VERA_FX_CACHE_U
        ldx     #PDT_BOX_COLS
@flush: stz     VERA_DATA0
        dex
        bne     @flush
        lda     pdt_fpat
        eor     #$88               ; lit, dark ($00), lit, ...
        sta     pdt_fpat
        iny
        dec     pdt_rows
        bne     @row
        lda     #CTRL_DCSEL2       ; clear FX_CTRL, back to DCSEL0
        sta     VERA_CTRL
        stz     VERA_FX_CTRL
        stz     VERA_CTRL
        rts

; pdt_centre - K3 / K4 = the globe's centre (PLS22 draws about them).
pdt_centre:
        lda     #<PDT_CX
        sta     K3
        lda     #>PDT_CX
        sta     K3+1
        lda     #PDT_CY
        sta     K4
        stz     K4+1
        rts

; pdt_offset - the centre moved along the polar axis by pdt_ofs * R (the
; latitude's sine): A = the sense ($80 = the south, the axis negated).
; Screen y runs DOWN, the frame's y UP, so the y move is subtracted.
pdt_offset:
        sta     pdt_sense
        lda     INWK+16            ; roofv_x -> the x move
        eor     pdt_sense
        jsr     pdt_axis           ; A = |move|, X = the sign
        cpx     #0
        bne     @xneg
        clc
        adc     K3
        sta     K3
        bcc     @y
        inc     K3+1
        bra     @y
@xneg:  sta     pdt_t
        lda     K3
        sec
        sbc     pdt_t
        sta     K3
        bcs     @y
        dec     K3+1
@y:     lda     INWK+18            ; roofv_y -> the y move (subtracted)
        eor     pdt_sense
        jsr     pdt_axis
        cpx     #0
        bne     @ypos
        sta     pdt_t
        lda     K4
        sec
        sbc     pdt_t
        sta     K4
        rts
@ypos:  clc
        adc     K4
        sta     K4
        rts

; pdt_axis - A (a signed-magnitude component) * pdt_ofs * R / 96: A = the
; magnitude in pixels, X = $80 if negative else 0.
pdt_axis:
        tax
        and     #$7F
        ldy     pdt_ofs
        sty     Q
        jsr     FMLTU
        ldy     #PDT_Q
        sty     Q
        jsr     FMLTU
        pha
        txa
        and     #$80
        tax
        pla
        rts

; pdt_setu / pdt_setv - the ring's u or v vector from the frame vector at
; INWK + X (the high bytes: signed magnitudes, 96 = 1.0).
pdt_setu:
        lda     INWK+1,x
        sta     pdt_u
        lda     INWK+3,x
        sta     pdt_u+1
        lda     INWK+5,x
        sta     pdt_u+2
        rts
pdt_setv:
        lda     INWK+1,x
        sta     pdt_v
        lda     INWK+3,x
        sta     pdt_v+1
        lda     INWK+5,x
        sta     pdt_v+2
        rts

; pdt_horiz - pdt_v = the horizontal unit vector at meridian X's angle
; (pdt_mer_kind): nosev itself, sidev itself, or +-nosev cos 45 + sidev
; sin 45 component by component in signed magnitudes.
pdt_horiz:
        lda     pdt_mer_kind,x
        beq     @nose
        cmp     #1
        beq     @side
        stx     pdt_k
        ldy     #0                 ; the component: x, y, z
@c:     sty     pdt_i
        tya
        asl     a
        tax                        ; the high byte's offset: 0, 2, 4
        lda     INWK+10,x          ; nosev's component * cos 45
        ldy     #SIN45
        jsr     pdt_smul
        ldx     pdt_k
        ldy     pdt_mer_kind,x
        cpy     #3
        bne     :+
        eor     #$80               ; 135 degrees: -cos 45
:       sta     pdt_t
        lda     pdt_i
        asl     a
        tax
        lda     INWK+22,x          ; sidev's component * sin 45
        ldy     #SIN45
        jsr     pdt_smul
        jsr     pdt_sadd           ; A = A + pdt_t, signed magnitudes
        ldy     pdt_i
        sta     pdt_v,y
        iny
        cpy     #3
        bne     @c
        rts
@nose:  ldx     #9
        jmp     pdt_setv
@side:  ldx     #21
        jmp     pdt_setv

pdt_mer_kind:                      ; the four meridians: 0 nosev, 1 sidev,
        .byte   0, 2, 1, 3         ;   2 the 45-degree mix, 3 the 135 (-cos)

; pdt_par_tab - the parallels and the equator, top to bottom: cos lat, sin
; lat, the sense, the arc's start from the half's, its steps (the visible arc
; is 360 - 2 delta about the far point, delta = acos(-tan lat * roofv_z / h);
; h = sqrt(96^2 - roofv_z^2) = 90 here).
pdt_par_tab:
        .byte   COS60, SIN60, $00, <-7, 46    ; +60: 258.6 degrees
        .byte   COS30, SIN30, $00, <-2, 36    ; +30: 204.4
        .byte   $FF,   0,     $00, 0,   32    ; the equator: the half
        .byte   COS30, SIN30, $80, 2,   28    ; -30: 155.6
        .byte   COS60, SIN60, $80, 7,   18    ; -60: 101.4

; pdt_smul - A (signed magnitude) * Y / 256, the sign kept. Preserves X.
pdt_smul:
        sty     Q
        pha
        and     #$7F
        jsr     FMLTU
        sta     pdt_t2
        pla
        and     #$80
        ora     pdt_t2
        rts

; pdt_sadd - A + pdt_t as signed magnitudes -> A. Preserves X.
pdt_sadd:
        sta     pdt_t2
        eor     pdt_t
        bmi     @diff              ; opposite signs: the difference
        lda     pdt_t2             ; the same sign: the sum, that sign
        and     #$7F
        sta     pdt_t3
        lda     pdt_t
        and     #$7F
        clc
        adc     pdt_t3
        cmp     #$80
        bcc     :+
        lda     #$7F               ; saturate
:       sta     pdt_t3
        lda     pdt_t2
        and     #$80
        ora     pdt_t3
        rts
@diff:  lda     pdt_t2
        and     #$7F
        sta     pdt_t3
        lda     pdt_t
        and     #$7F
        cmp     pdt_t3
        bcc     @keep2             ; |t| < |A|: A's sign, |A| - |t|
        sbc     pdt_t3             ; |t| >= |A|: t's sign, |t| - |A|
        sta     pdt_t3
        lda     pdt_t
        and     #$80
        ora     pdt_t3
        rts
@keep2: sta     pdt_t
        lda     pdt_t3
        sec
        sbc     pdt_t
        sta     pdt_t3
        lda     pdt_t2
        and     #$80
        ora     pdt_t3
        rts

; pdt_ring - one half-ring about K3 / K4 from pdt_u (the cos vector) and
; pdt_v (the sin vector), scaled by pdt_scale: K2.. = the projected x / y
; of each in pixels, XX16.. their signs, CNT2 = the front half's start
; (PLS4's rule: arctan(-u_z / v_z), the quadrant from u_z's sign), TGT
; the half, STP the ring's own step, then PLS22.
pdt_ring:
        ldx     #0                 ; u_x, u_y, v_x, v_y -> K2 + 0..3
@p:     lda     pdt_u,x
        jsr     pdt_proj
        sta     K2,x
        tya
        sta     XX16,x
        inx
        cpx     #2
        bne     @p
        lda     pdt_v
        jsr     pdt_proj
        sta     K2+2
        sty     XX16+2
        lda     pdt_v+1
        jsr     pdt_proj
        sta     K2+3
        sty     XX16+3
        ; THE START: the ring's z runs as h cos(a - beta), beta the far point's
        ; angle, atan2(v_z, u_z); the front half (z < 0, toward the camera)
        ; begins 90 degrees past it. PLS4's rule would draw the meridians' BACK
        ; halves: it resolves the quadrant from nosev's sign for the planet's
        ; own two rings, not for any (u, v). So: ARCTAN on the magnitudes (0-16
        ; sixty-fourths for 0-90 degrees, to the nearest), the quadrant from the
        ; signs.
        lda     pdt_v+2
        and     #$7F
        sta     P
        lda     pdt_u+2
        and     #$7F
        sta     Q
        jsr     ARCTAN             ; 0-64 = 0-90 degrees (0-128 = 180)
        clc
        adc     #2
        lsr     a
        lsr     a
        sta     pdt_t              ; a, in 64ths
        ldx     pdt_u+2
        bmi     @uneg
        ldx     pdt_v+2
        bmi     @q4
        lda     pdt_t              ; u_z >= 0, v_z >= 0: a
        bra     @beta
@q4:    lda     #64                ; u_z >= 0, v_z < 0: 64 - a
        sec
        sbc     pdt_t
        bra     @beta
@uneg:  ldx     pdt_v+2
        bmi     @q3
        lda     #32                ; u_z < 0, v_z >= 0: 32 - a
        sec
        sbc     pdt_t
        bra     @beta
@q3:    lda     #32                ; u_z < 0, v_z < 0: 32 + a
        clc
        adc     pdt_t
@beta:  clc
        adc     #16                ; + 90 degrees: the front half's start
        clc
        adc     pdt_shift          ; a parallel starts earlier / later
        and     #63
        sta     CNT2
        lda     pdt_len            ; the arc's steps: TGT = L (PLS22 draws
        sta     TGT                ;   while CNT <= TGT)
        lda     #RING_STP
        sta     STEPSZ
        jmp     PLS22

; pdt_proj - A (a signed-magnitude component) scaled by pdt_scale and
; projected to pixels: A = |pixels|, Y = the sign byte ($80 / 0). Keeps X.
pdt_proj:
        pha
        and     #$7F
        ldy     pdt_scale
        cpy     #$FF
        beq     :+                 ; whole: no scale pass (FMLTU by $FF
        sty     Q                  ;   loses a unit, and the rim with it)
        jsr     FMLTU
:       ldy     #PDT_Q
        sty     Q
        jsr     FMLTU
        sta     pdt_t2
        pla
        and     #$80
        tay
        lda     pdt_t2
        rts

pdt_cnt:    .res 1                 ; passes to the next step
pdt_frame:  .res 18                ; the globe's frame: INWK+9..26's image
pdt_save:   .res 18                ; the owner's INWK+9..26 while we borrow
pdt_rat:    .res 1                 ;   and its RAT2
pdt_shown:  .res 1                 ; the buffer on show (0 = A)
pdt_steps:  .res 1                 ; steps since the last TIDY
pdt_k:      .res 1                 ; the meridian being drawn
pdt_i:      .res 1                 ; pdt_horiz: the component
pdt_u:      .res 3                 ; the ring's cos vector (x, y, z)
pdt_v:      .res 3                 ;   and its sin vector
pdt_scale:  .res 1                 ; the ring's radius factor ($FF = whole)
pdt_ofs:    .res 1                 ; the centre's move along the axis (x256)
pdt_shift:  .res 1                 ; the arc's start, from the half's (signed)
pdt_len:    .res 1                 ;   and its length in steps (TGT)
pdt_sense:  .res 1                 ; pdt_offset: the axis sense
pdt_t:      .res 1                 ; scratch
pdt_t2:     .res 1
pdt_t3:     .res 1
pdt_fpat:   .res 1                 ; pdt_erase: the row's nibble pair
pdt_rows:   .res 1                 ;   and the rows left
