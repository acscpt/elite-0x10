; ===========================================================================
; x16-hangar.asm - THE DOCKED HANGAR.
;
; The bay's floor and back wall, moved out of x16-draw into their own HiRAM
; bank (BANK_HANGAR, HANGAR.BIN - the hyperspace theatre's set-piece
; pattern) and redrawn at the 320 view's geometry. The seed's HALL draws the
; parked ships first (HAS1 spins them with MVS5, LL9 draws them), then its
; JMP HANGER is scaffold-patched to JMP HANGER - the stub below - with
; Y = HANGFLAG (0 one ship, 128 several) riding the jump. Ships first, then
; the background stops at lit pixels: that ordering is what makes the
; wireframe hulls read solid, and the reason there is no painter's shortcut.
;
; THE PICTURE (the BBC's HANGER, HAS2/HAL3/HAS3, at 320 wide):
;
;   floor - 11 horizontal rows at y = VIEW_YC + 130/T, T = 2..12 (the BBC
;     divides with DVID4K at run time; the quotients are constants,
;     hang_floor_y). Each row runs in from the left edge (x = 2) and the
;     right edge (x = 317), and when HALL parked several ships (HANGFLAG
;     set) from the centre (160) outward too, filling the gap between the
;     ships. A pass whose next pixel is already lit stops at once, so the
;     passes are self-limiting and never double-paint.
;
;   wall - 19 verticals at x = 16, 32 .. 304 (the BBC's 16 px pitch carried
;     across the wider view: 15 became 19), top border (y = 1) downward,
;     each stopping at the first lit pixel: a ship, or the topmost floor
;     row - which is what welds the wall to the horizon. (The BBC runs its
;     wall loop 60 times with a page-wrap quirk; every pass after the first
;     stops on the first pass's own pixels, so drawing each line once gives
;     the identical picture.)
;
; THE 320 WALKER: the BBC's x is a byte, and the bay ran 0..255 - on the
; 320 view that filled the left 256 px and read as left-shifted (the same
; 256-origin class as bomb_loin_x16). x is 9-bit here (hang_x + hang_xh);
; hang_px folds the ninth bit into the byte column (x >> 1 is 0..159, a
; byte), so the address math is unchanged past the shift.
;
; Docked there is no frame seam - ttx66 primed QQ11 = 0 (present A, draw into
; B), and nothing docked ever presents - so the tail presents the finished
; scene itself, one shot, after widening the dirty band to the painted extent.
; The BBC paints in #RED (logical colour 2); ours paints in SLOT_STATION,
; TEXT_C (slot 15, #48F) - the station's fixed blue, shared with the launch
; tube. It is a direct slot, as #RED would decode to slot 7, which is LASER1
; in the FLIGHT table that the bay and the glide load.
;
; LOW RAM keeps the stub only. The bank owns its state (the walker, the
; colour nibbles) as .res inside HANGBANK - the hyper bank's pattern.
; ===========================================================================

.include "x16-defs.inc"
.include "x16-mem.inc"

.import hang_push, tok_pop         ; x16-bank - the BANK_HANGAR bracket
.import draw_buf, dmin, dmax       ; x16-draw: the back buffer + its dirty band
.import frame_present              ; x16-draw: the one-shot present
.import view_xbyte                 ; x16-draw: the view's byte bias (0 here)
.import rowtab_lo, rowtab_hi       ; x16-draw: the row address table
.import TT66                       ; the seed: clear + border + view type
.import NOISE                      ; x16-sound: the Master's sound engine
.import LOINQ, HLOIN               ; x16-draw: the FX line core + its
                                   ;   horizontal fast path (9-bit x)
.import frame_flip                 ; x16-draw: present + swap + clear
.import pwr_off_body               ; x16-launch: the console's power-down
                                   ;   (the settle, the BBC bay's present)
.import bank_call                  ; x16-bank: the shared bracket, to run it
                                   ;   under its own bank
.importzp X1, Y1, X2, Y2           ; the line endpoints (BBC view coords)
.importzp X1_HI, X2_HI             ; their ninth bits (consumed per call)
.importzp COL                      ; the line colour (a direct-slot marker)
.importzp DL                       ; the vblank ticker (WSCAN's flag)
.import ZINF                       ; the seed: reset INWK (nose at the camera)
.import LL9                        ; the seed: the ship renderer
.import blu_push                   ; x16-bank: map the blueprints for LL9
.import DORND                      ; the seed's RNG: the camera pick
.import HALL                       ; the seed's bay: the nose view's settle
                                   ;   (in this bank, with its table HATB)
.import HAS1                       ; the seed: place + draw one deck ship (the
                                   ;   parked ships)
.import GOIN                       ; the seed's docking entry (the pod hook)
.import MVS5                       ; the seed: HAS1's small-angle yaw step
.importzp RAT2                     ; MVS5's sense of rotation
.importzp INWK                     ; the ship workspace (the Cobra's place)
.importzp XX0                      ; the blueprint pointer LL9 draws from
.importzp TYPE                     ; the type LL9 colours by ($F2, relocated)
XX21 = $A000                       ; the blueprint address table (the seed's
                                   ;   constant: BANK_BLUEPRINTS at $A000)

.export HANGER                 ; HALL's HANGER site (the scaffold patch)
.export hang_arrive_x16            ; DOENTRY's docking JSR LAUN site
.export hang_bay_x16               ; DOENTRY's JSR HALL site
.export hang_pod_x16               ; ESCAPE's JMP GOIN site
.export hang_park_place            ; HALL's two JSR HAS1 sites

; ---------------------------------------------------------------------------
; LOW RAM: the stub
; ---------------------------------------------------------------------------
.segment "CODE"

HANGER:
        jsr     hang_push          ; Y (HANGFLAG) survives: hang_push is A, X
        jsr     hanger_body
        jmp     tok_pop            ; and on to HALL's caller (hang_bay_x16)

; hang_arrive_x16 - the arrival: DOENTRY's docking JSR LAUN, replaced. The
; BBC plays the launch tunnel a second time on docking (RES2 / LAUN / HALL /
; DELAY); the glide plays in that slot and returns into JSR HALL unchanged.
hang_arrive_x16:
        jsr     hang_push
        jsr     arrive_body
        jmp     tok_pop

; hang_ship_draw - draw the ship in INWK, type Y, from the bank. LL9 reads
; the blueprints through XX21 at $A000 - the addresses the bank's own code
; occupies - so this bracket MUST be resident: bank-33 code that mapped the
; blueprints itself would fetch its next instruction from them. The bank
; stack nests cleanly (33 under 1, then back). HAS1's tail, bracketed.
hang_ship_draw:
        jsr     blu_push
        tya
        asl     a
        tax
        lda     XX21-2,x           ; XX0(1 0) = the type's blueprint address
        sta     XX0
        lda     XX21-1,x
        sta     XX0+1
        sty     TYPE               ; LL9 colours by it (and BMI = a planet)
        jsr     LL9
        jmp     tok_pop

; hang_bay_x16 - DOENTRY's JSR HALL, hooked. After a ship camera's touchdown
; the landed frame IS the bay scene and stands; the nose view has no ship to
; land, so it takes the BBC bay. The camera and HALL both live in this bank,
; so one bracket covers them: HALL draws the bay with the hangar bank
; mapped, and its two calls to HAS1 go through hang_park_place, which maps
; the blueprints around each parked ship.
hang_bay_x16:
        jsr     hang_push
        jsr     bay_pick           ; A = the camera
        cmp     #CAM_NOSE
        bne     @stands
        jsr     HALL               ; the BBC bay, which ends in HANGER
@stands:
        jmp     tok_pop

; hang_pod_x16 - ESCAPE's JMP GOIN, hooked: the escape pod docks through the
; same entry as a station collision, so the arrival cannot tell them apart.
; Raise the flag in the bank (bank RAM loads zeroed from HANGAR.BIN, so it
; needs no boot init) and dock as before.
hang_pod_x16:
        jsr     hang_push
        jsr     pod_flag_set
        jsr     tok_pop
        jmp     GOIN

; hang_park_place - HAS1 under the blueprint bank (the parked ships, for the
; taxi-in and for HALL): HAS1 reads the type's blueprint address from XX21
; (the bank's own $A000 addresses) and ends in LL9, so like hang_ship_draw it
; has to run from low RAM with the blueprints mapped. In: XX15 = (z_lo, x,
; type), HAS1's triple. Out: INWK = the placed ship (its deck height, a
; random heading), drawn.
hang_park_place:
        jsr     blu_push
        jsr     HAS1
        jmp     tok_pop

; ---------------------------------------------------------------------------
; THE BANK
; ---------------------------------------------------------------------------
.segment "HANGHDR"
        .word   $A000              ; KERNAL LOAD header: the body lands here

.segment "HANGBANK"

hang_flag: .res 1                  ; HANGFLAG: multiple ships parked (Y at entry)
hang_x:    .res 1                  ; walker x, low byte
hang_xh:   .res 1                  ;   and its ninth bit (x = 0..319)
hang_y:    .res 1                  ; walker y (row 0-183)
hang_nib:  .res 1                  ; hang_px scratch: bit 7 = odd x (low nibble)
hang_colh: .res 1                  ; the #RED palette index, high-nibble form
hang_coll: .res 1                  ;   and low-nibble form

; hang_floor_y - the floor rows y = YCENTRE + 130/T for T = 2..12: the BBC
; computes each with DVID4K (P = 130/Q); eleven constant quotients, so
; the division is baked here, from the X16 centre 92 (YCENTRE = 92, the
; one-constant view-height adaptation - keep in step). Bottom row first,
; as the BBC draws them.
hang_floor_y:
        .byte   157, 135, 124, 118, 113, 110, 108, 106, 105, 103, 102

X_LEFT     = 2                     ; the first painted column (past the border)
X_RIGHT    = 317                   ;   and the last
X_END      = X_RIGHT + 1           ; the right-going passes stop here (318)
X_MID      = 160                   ; the 320 centre: the between-ships fill
WALL_PITCH = 16                    ; the BBC's spacing, 19 verticals across 320
WALL_END   = 320                   ; 304 + 16: past the last vertical
SLOT_STATION = 15                  ; TEXT_C #48F: the station's lines (the bay,
                                   ;   the corridor; x16-launch's COL_STATION)

; hanger_body - the scene. In: Y = HANGFLAG. Out: presented; falls back to
; the stub through frame_present's rts.
hanger_body:
        sty     hang_flag
        jsr     title_wipe         ; HALL's TT66 printed the view name
        lda     #SLOT_STATION      ; the BBC's #RED, as the station's fixed
        sta     hang_coll          ;   blue (the low-nibble form)
        asl     a
        asl     a
        asl     a
        asl     a
        sta     hang_colh
        ; ----- the floor: 11 occluded rows, bottom to top (T = 2..12) -----
        ldx     #0
@floor: lda     hang_floor_y,x
        sta     hang_y
        lda     #X_LEFT            ; left edge in: the BBC starts past the
        sta     hang_x             ;   two-pixel border
        stz     hang_xh
@fl:    jsr     hang_px
        bcs     @fldone            ; lit pixel: this pass is done
        jsr     hang_xinc
        jsr     hang_x_end         ; C set = past the right edge
        bcc     @fl
@fldone:
        lda     #<X_RIGHT          ; right edge in (bumps straight into the
        sta     hang_x             ;   left pass's paint on an empty row)
        lda     #>X_RIGHT
        sta     hang_xh
@fr:    jsr     hang_px
        bcs     @frdone
        jsr     hang_xdec
        jsr     hang_x_beg         ; C set = still inside the left border
        bcs     @fr
@frdone:
        lda     hang_flag          ; one ship only? then no gap to fill
        beq     @fnext
        lda     #X_MID             ; centre rightward: the between-ships fill
        sta     hang_x
        stz     hang_xh
@fcr:   jsr     hang_px
        bcs     @fcl0
        jsr     hang_xinc
        jsr     hang_x_end
        bcc     @fcr
@fcl0:  lda     #X_MID-1           ; centre leftward
        sta     hang_x
        stz     hang_xh
@fcl:   jsr     hang_px
        bcs     @fnext
        jsr     hang_xdec
        jsr     hang_x_beg
        bcs     @fcl
@fnext: inx
        cpx     #11
        bcc     @floor
        ; ----- the wall: 19 verticals, welded to the horizon -----
        lda     #WALL_PITCH
        sta     hang_x
        stz     hang_xh
@wall:  lda     #1                 ; below the one-pixel top border
        sta     hang_y
@wv:    jsr     hang_px
        bcs     @wnext             ; ship or floor row: the horizon
        inc     hang_y
        lda     hang_y
        cmp     #VIEW_ROWS         ; guard: never leave the view band
        bcc     @wv
@wnext: lda     hang_x             ; x += 16, 9-bit
        clc
        adc     #WALL_PITCH
        sta     hang_x
        bcc     :+
        inc     hang_xh
:       lda     hang_xh
        beq     @wall              ; x < 256: the next vertical
        lda     hang_x
        cmp     #<WALL_END         ; 256 .. 304: next; 320: all 19 done
        bcc     @wall
        ; ----- book-keeping + the one-shot present -----
        ldx     draw_buf           ; the scene spans rows 1-161: widen this
        lda     dmin,x             ;   buffer's dirty band to cover it
        cmp     #1
        bcc     :+
        lda     #1
        sta     dmin,x
:       lda     dmax,x
        cmp     #161
        bcs     :+
        lda     #161
        sta     dmax,x
:       jsr     frame_present      ; docked has no frame seam: present the
                                   ;   finished scene ourselves
        jmp     pwr_off_x16        ; landed: the console powers down (the
                                   ;   ship cameras do it at the settle)

; pwr_off_x16 - the console's power-down, two seconds of the panels going
; out over the landed frame: x16-launch's console code, run under its own
; bank through the shared bracket, which returns to OUR caller (so the two
; sites above and below reach it by jmp, as a tail).
pwr_off_x16:
        jsr     bank_call
        .word   pwr_off_body
        .byte   BANK_LAUNCH

; title_wipe - blank text row 1: TT66 prints the view name ("Front View")
; there whenever the view type is 0, and both the glide and HALL's bay set the
; view up that way, which those scenes do not want. The text layer is live,
; not double-buffered, so the wipe shows at once; the next screen's TTX66
; clears the whole layer anyway. Clobbers A and X.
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

; ----- the 9-bit walker: x lives in hang_x (low) + hang_xh (bit 8). All
; four preserve X (the floor-row index) and Y. -----
hang_xinc:
        inc     hang_x
        bne     :+
        inc     hang_xh
:       rts

hang_xdec:
        lda     hang_x
        bne     :+
        dec     hang_xh
:       dec     hang_x
        rts

hang_x_end:                        ; C set = x >= X_END (the pass is over)
        lda     hang_xh
        beq     @under             ; x < 256: keep painting
        lda     hang_x
        cmp     #<X_END            ; the low byte against 318 - 256
        rts
@under: clc
        rts

hang_x_beg:                        ; C set = x >= X_LEFT (keep painting)
        lda     hang_xh
        bne     @over              ; x >= 256: keep painting
        lda     hang_x
        cmp     #X_LEFT
        rts
@over:  sec
        rts

; hang_px - test-and-set the pixel at (hang_x:hang_xh, hang_y) in the draw
; buffer: C set = it was already lit (nothing written, the caller's line
; stops), C clear = it was blank and is now the hangar colour. The same
; address + RMW idiom as the PIXEL shim (increment 0: the read and the
; write hit one byte). Preserves X.
hang_px:
        stz     VERA_CTRL
        ldy     hang_y
        lda     hang_xh
        lsr     a                  ; C = the ninth bit
        lda     hang_x
        ror     a                  ; A = x >> 1, the byte column (0..159);
        ror     hang_nib           ;   C = odd x - park the nibble side in
                                   ;   bit 7
        clc
        adc     view_xbyte         ; + the view's byte bias (0: the hangar
        adc     rowtab_lo,y        ;   draws under QQ11 = 0, the 320 view)
        sta     VERA_ADDR_L
        lda     rowtab_hi,y
        adc     #0
        sta     VERA_ADDR_M
        lda     draw_buf           ; increment 0 + the buffer's bit 16
        sta     VERA_ADDR_H
        bit     hang_nib
        bmi     @lo
        lda     VERA_DATA0         ; even x: the HIGH nibble
        and     #$F0
        bne     @hit
        lda     VERA_DATA0         ; re-read (the address did not move)
        ora     hang_colh
        sta     VERA_DATA0
        clc
        rts
@lo:    lda     VERA_DATA0         ; odd x: the LOW nibble
        and     #$0F
        bne     @hit
        lda     VERA_DATA0
        ora     hang_coll
        sta     VERA_DATA0
        clc
        rts
@hit:   sec
        rts

; ===========================================================================
; THE ARRIVAL GLIDE, NOSE VIEW
;
; The corridor is N_RECT receding RECTANGLES - a 2:1 docking slot, not the
; launch tunnel's rings - centred on a vanishing point (VP_X, VP_Y) at the
; view centre. Each rectangle has a DEPTH d (63 far .. 0 at the camera);
; corr_w[d] is its half-width from a perspective table (1280 / (d + 4): slow
; growth far off, a rush past the edges near), and its half-height is half
; that. The camera flies forward, so every frame every depth falls by the same
; amount and the slot that passes the camera respawns at the far end, keeping
; the spacing. The speed is fixed-point (arr_v in sixteenths of a depth unit
; per frame, arr_acc the fraction) and DECELERATES: every DECEL_EVERY frames
; arr_v drops by one to V_MIN, so the rush becomes a crawl and the cut to the
; bay lands on a near-stop.
;
; Each rectangle is four axis-aligned edges, clipped per edge: an edge off the
; view is skipped, the others run to the view's border (LOINQ has no clip).
; Horizontals go through HLOIN (the 255/256 split lives there), verticals
; through LOINQ; the ninth bits are set per call (the line core consumes
; them). The frame is the hyper theatre's: draw into the back buffer, wait the
; vblank on DL, frame_flip. No ship in this view, so no occlusion - THE
; COMPOSITION RULE at its simplest. The BBC's launch sound cue (LAUN's LDY
; #solaun / JSR NOISE) is kept, so docking keeps its sound. Colour: the bay's
; own #RED decode, so the corridor is made of what it resolves into.
; ===========================================================================

VP_X         = 160                 ; the vanishing point: the 320 centre
VP_Y_NOSE    = VIEW_YC             ;   nose view: the row centre (92), CENTRED
                                   ;   on the view
VP_Y_REAR    = VIEW_YC             ;   rear view: the SAME row - LL9 projects
                                   ;   the Cobra about VIEW_YC, so corridor and
                                   ;   ship must share one vanishing point (or
                                   ;   they read as two scenes)

; ---------------------------------------------------------------------------
; THE REAR VIEW: the Cobra, tail-on, below the vanishing point, close, and
; RECEDING - it flies on into the bay while we brake, shrinking and rising
; toward the same vanishing point the corridor converges on. All four edges of
; every slot are drawn. HULL SOLIDITY without read-back everywhere: with one
; shared vanishing point a slot's ceiling and verticals can never cross the
; hull (small slots sit wholly above it, large ones flank it), so only the
; FLOOR LINES whose row lies in the hull band can - and those are painted
; AFTER the Cobra by the BBC hangar's own two-pass stop-at-lit walk (left edge
; in until lit, right edge in until lit: the hull's outline stops each side,
; or the right pass bumps into the left pass's paint on a row the hull does
; not cross). The walk sets the VERA address once per pass and bumps it by
; hand, so it fits 60 fps.
; ---------------------------------------------------------------------------
CYL          = 11                  ; Cobra Mk III (the seed's ship-type constant)
ESC          = 3                   ; the escape pod (it rides the tunnel in the
                                   ;   Cobra's place)
POD_DIV      = 4                   ; the pod is about a quarter the Cobra's
                                   ;   size, so it flies the SAME screen path
                                   ;   POD_DIV times nearer - z, the y offset
                                   ;   and the step all divided - and fills the
                                   ;   same space
POD_Y        = SHIP_Y / POD_DIV
POD_Z_REAR   = (SHIP_Z * 256) / POD_DIV
POD_Z_FRONT  = (SHIP_Z_FRONT * 256) / POD_DIV
POD_DZ       = SHIP_DZ / POD_DIV
POD_DZ_FRONT = SHIP_DZ_FRONT / POD_DIV
SHIP_Y       = 80                  ; y LOW byte, y_hi = 0, NEGATIVE: below the
                                   ;   centre row. THE SCALE: LL9 projects coord
                                   ;   / z at ~246 px per unit ratio; 80 is ~38
                                   ;   below centre. LL10's cone test compares
                                   ;   the HI bytes against z_hi, so a hi-byte y
                                   ;   is 85 degrees off axis and LL9 draws
                                   ;   nothing.
SHIP_Z       = 2                   ; z_hi at the start: HAS1's deck ships sit
                                   ;   at 1..2 (~124 px wide here)
SHIP_Z_FRONT = 5                   ; the FRONT view: the Cobra starts FAR (1280:
                                   ;   ~50 px wide, ~15 below the VP) and COMES
                                   ;   CLOSER as the tunnel slows - z -= SHIP_DZ
                                   ;   a frame, so it ends about where the rear
                                   ;   view began
SHIP_DZ_FRONT = 5                  ; the front view's closing rate: its own
                                   ;   constant - 1280 -> ~380 over the glide,
                                   ;   ~166 px wide at the end
SHIP_DZ      = 4                   ; z per frame: 512 -> 1232 over the glide,
                                   ;   the Cobra halving as it rises to the VP
BAND_TOP     = 98                  ; the hull band (rows): floor lines in it
BAND_BOT     = 175                 ;   take the walk; the Cobra spans ~112..148
                                   ;   (rear start) .. ~120..168 (front end)
                                   ;   at the start, ~100..115 at the end
; ---------------------------------------------------------------------------
; THE SETTLE: THE TAXI-IN. One script for every ship camera, a fresh shot: the
; corridor cuts to the bay's own floor and wall, repainted around the Cobra
; every frame (hang_floor_y's eleven rows through the floor walk, the nineteen
; wall verticals walked DOWN with vwalk to the first lit pixel), and your
; Cobra enters on the RIGHT, far, SIDE-ON pointing left, taxis toward the
; centre while it yaws to face us (HAS1's MVS5 yaw triple, one 3.6-degree step
; every TAXI_YAW_EVERY frames) and sinks onto the floor to rest. The landed
; frame IS the bay scene (DOENTRY's JSR HALL is hooked). The nose view has no
; ship and takes the BBC bay.
; ---------------------------------------------------------------------------
TD_FRAMES      = 120               ; 2.0 s
TAXI_X0        = 270               ; x at entry (16-bit), positive: to the
                                   ;   right. The parked ship needs the rest
                                   ;   spot this far right (the fill column,
                                   ;   below)
TAXI_XSTEP_F   = 11                ; x: one whole unit + 11/16 a frame leftward
                                   ;   (240 -> ~37 over the taxi)
TAXI_Y0        = 40                ; y magnitude at entry (below the VP)
TAXI_YSTEP_F   = 3                 ; y: 3/16 a frame down (40 -> ~62: sinks)
TAXI_Z0        = 4                 ; z_hi at entry (1024: far)
TAXI_ZSTEP     = 6                 ; z: 6 a frame nearer while taxiing, then 3
TAXI_ZSTEP_SLOW = 3                ;   over the last TD_SLOW frames (1024 ->
                                   ;   424)
TD_SLOW        = 40                ; the easing: no whole unit of x, z at half
TD_HOLD        = 20                ; at rest before the settle
                                   ; (the settle itself is settle_tab, below:
                                   ;   down, a bounce up, back down)
TAXI_YAW_EVERY = 4                 ; frames per yaw step
TAXI_YAW_STEPS = 32                ; 3.6-degree steps: ~116 degrees - 128
                                   ;   frames, so the turn finishes during the
                                   ;   hold, at rest
TAXI_YAW_DIR   = %10000000         ; RAT2: the sense of the turn (HAS1's) -
                                   ;   FLIP to 0 if it turns away from us

; THE PARKED SHIPS, already landed, as background. A ship already on the deck
; while the Cobra taxis in, placed ONCE by the BBC's own HAS1 (its deck height
; from the ship's size, its random heading, TIDY) and redrawn from a snapshot
; every frame before the Cobra, so the floor walk hides the rows behind it as
; it does behind the Cobra. ONE ship: the bay is 316 px across, a small ship
; nose-on at the slot is up to ~105 px, the Cobra at rest ~108 - a third hull
; between them would cross wireframes. The slot sits LEFT, the Cobra lands
; right of centre, and the nose view's bay (HALL) is untouched. THE GAP: the
; row passes walk in from the two edges and stop at the first outline, so with
; a ship each side the floor BETWEEN them would not be painted until the
; Cobra's hull left the row. The static bay's third pass fixes it: from a
; column that is always floor, walk out both ways - PARK_FILL_X, between the
; slot's worst right edge (~130: a Krait side-on at z 401) and the Cobra's
; left edge at rest. The taxi parks far enough right for that edge (~162, from
; TAXI_X0 270) that the fill never starts inside the hull.
PARK_SLOTS     = 1                 ; the deck slots (park_tab)
PARK_FILL_X    = 145               ; the between-ships fill's start column
PARK_TYPE0     = 17                ; SH3: the four small ships HA7 draws from
                                   ;   (Sidewinder, Mamba, Krait, Adder)
PARK_INWK      = 36                ; the bytes of INWK a snapshot keeps
PARK_SAVE      = PARK_SLOTS * PARK_INWK ; the third snapshot: the Cobra's
                                   ;   live INWK while the deck draws
; CAMERA TEST LEVER: 0 = random (DORND), 1 = nose, 2 = rear, 3 = front. SET
; TO 0 BEFORE BANKING (the hyper's HYP_TEST_MISJUMP pattern).
ARR_CAM_FORCE = 0
CAM_NOSE     = 0                   ; canopy: no ship, girders fly outward
CAM_REAR     = 1                   ; behind the Cobra: it pulls away, outward
CAM_FRONT    = 2                   ; ahead of it, looking back: the camera
                                   ;   retreats, so the girders slide INWARD and
                                   ;   the Cobra closes on us
N_RECT       = 8                   ; slots in the corridor
R_SPACING    = 8                   ; depth units between them (64 / N_RECT)
D_FAR        = 63                  ; the far end of the depth table
GLIDE_FRAMES = 180                 ; 3.0 s at 60 fps, long enough to feel the
                                   ;   slowing down
V_START      = 20                  ; 1.25 depth units / frame (sixteenths)
V_MIN        = 3                   ;   down to 3/16: the crawl
DECEL_EVERY  = 9                   ; frames per speed step: the decay spans
                                   ;   (20 - 3) * 9 = 153 frames, ~2.5 s of
                                   ;   visible slowing, then ~27 frames of
                                   ;   crawl. COUPLED to V_START: a lower start
                                   ;   with the same step would SHORTEN the
                                   ;   decay, so the step grows to keep it
                                   ;   (2 -> 3 -> 5 -> 7 -> 9 over the tune log)

; corr_w - depth -> half-width, d = 0 (the camera) .. 63 (the far end):
; 1280 / (d + 4), capped at a byte. d = 4 is the view's edge (160).
corr_w:
.repeat 64, i
        .byte   .min(1280 / (i + 4), 255)
.endrepeat

arr_d:      .res N_RECT            ; each slot's depth
arr_acc:    .res 1                 ; the speed's fractional accumulator
arr_v:      .res 1                 ; speed, sixteenths of a depth unit / frame
arr_dec:    .res 1                 ; frames until the next speed step
arr_frames: .res 1                 ; frames left in the glide
arr_col:    .res 1                 ; the corridor's COL marker (%1000ssss)
arr_i:      .res 1                 ; the drawers: the slot index
arr_w:      .res 1                 ; slot_geom: this slot's half-width
arr_h:      .res 1                 ;   and half-height
arr_xl:     .res 1                 ; the clipped left x (9-bit: arr_xlh)
arr_xlh:    .res 1
arr_xr:     .res 1                 ; the clipped right x
arr_xrh:    .res 1
arr_yt:     .res 1                 ; the clipped top y
arr_yb:     .res 1                 ;   and bottom
arr_edges:  .res 1                 ; bit 0 top, 1 bottom, 2 left, 3 right: ON
arr_cam:    .res 1                 ; this arrival's camera (CAM_*)
arr_vpy:    .res 1                 ; its vanishing point row
walk_y:     .res 1                 ; the floor walk: its row
walk_nib:   .res 1                 ;   bit 7 = the current x is odd (low nibble)
walk_cnt:   .res 1                 ;   pixels left, 16-bit
walk_cnth:  .res 1
td_xacc:    .res 1                 ; the taxi: x's sixteenths accumulator
td_yacc:    .res 1                 ;   y's
td_yawc:    .res 1                 ;   frames to the next yaw step
td_zstep:   .res 1                 ;   this frame's z step (fast / easing)
td_yawn:    .res 1                 ;   yaw steps left
arr_pod:    .res 1                 ; the arrival is the ESCAPE POD (raised by
                                   ;   hang_pod_x16, spent by bay_pick)
arr_type:   .res 1                 ; the ship drawn: CYL, or ESC for the pod
arr_dz:     .res 1                 ; this arrival's z step a frame (cobra_step)
park_n:     .res 1                 ; the parked ships this landing (1 or 2)
park_i:     .res 1                 ;   the slot being placed / drawn
park_type:  .res PARK_SLOTS        ;   each slot's ship type
park_inwk:  .res PARK_SAVE + PARK_INWK ; the snapshots: a slot each, then
                                   ;   the Cobra's (PARK_SAVE)

; arrive_body - the glide. In: nothing (RES2 has run). Out: the last frame
; presented; HALL's TT66 + the bay follow.
arrive_body:
        ldy     #8                 ; solaun: the BBC's launch sound, kept on
        jsr     NOISE              ;   docking as LAUN did
        lda     #0
        jsr     TT66               ; clear + border + view 0, as HFS2 did
        jsr     title_wipe         ;   minus the view name it printed
        lda     #SLOT_STATION      ; the bay's #RED, the station's fixed blue:
        sta     hang_coll          ;   a direct-slot marker for the line core,
        ora     #$80               ;   and the two nibble forms the floor walk
        sta     arr_col            ;   paints
        lda     hang_coll
        asl     a
        asl     a
        asl     a
        asl     a
        sta     hang_colh
        ; ----- the camera: nose, rear or front -----
        lda     #ARR_CAM_FORCE
        bne     @forced
@roll:  jsr     DORND              ; random: 0..2 (a 3 rerolls)
        and     #3
        cmp     #3
        beq     @roll
        bra     @cam
@forced:
        sec
        sbc     #1                 ; the lever is 1-based
@cam:   sta     arr_cam
        ldy     #CYL               ; the ship drawn: your Cobra, or the escape
        lda     arr_pod            ;   pod you arrived in
        beq     :+
        ldy     #ESC
:       sty     arr_type
        ldx     #VP_Y_NOSE         ; one vanishing point for every camera
        stx     arr_vpy
        lda     arr_cam            ; (A held the pod flag: the camera again)
        tax
        beq     @noship            ; nose: no ship
        jsr     cobra_place        ; rear / front: the Cobra, below the VP
@noship:
        ldx     #N_RECT-1          ; the slots, evenly spaced in depth
        lda     #D_FAR
@init:  sta     arr_d,x
        sec
        sbc     #R_SPACING
        dex
        bpl     @init
        stz     arr_acc
        lda     #V_START
        sta     arr_v
        lda     #DECEL_EVERY
        sta     arr_dec
        lda     #GLIDE_FRAMES
        sta     arr_frames
@frame: lda     arr_cam
        beq     @nocobra           ; nose: no ship
        ldy     arr_type               ; the Cobra FIRST: the floor walk reads
        jsr     hang_ship_draw     ;   its outline
@nocobra:
        jsr     floors_draw        ; pass A: the floor lines
        jsr     walls_draw         ; pass B: the ceilings and the verticals
        stz     DL                 ; the vblank, then present
@w:     lda     DL
        beq     @w
        jsr     frame_flip
        jsr     rects_step         ; the camera moves on
        lda     arr_cam
        beq     @nostep
        jsr     cobra_step         ;   and the Cobra moves on: away (rear)
                                   ;   or closer (front)
@nostep:
        dec     arr_frames
        bne     @frame
        lda     arr_cam            ; the glide is over: a ship camera lands
        beq     @out               ;   (the nose view cuts to the BBC bay)
        lda     arr_pod            ;   - and so does the escape pod: the
        bne     @out               ;   tunnel, not the hangar
        jsr     touchdown_body
@out:   rts

; rects_step - every depth falls by the frame's integer step; a slot past
; the camera respawns at the far end; the speed decays to its crawl.
rects_step:
        lda     arr_acc
        clc
        adc     arr_v              ; acc <= 15 + 48: no carry
        pha
        lsr     a
        lsr     a
        lsr     a
        lsr     a                  ; the integer step (0..3)
        tay
        pla
        and     #$0F
        sta     arr_acc
        tya
        beq     @decel             ; no whole unit this frame
        sta     arr_i              ; (scratch: the step)
        ldx     #N_RECT-1
        lda     arr_cam
        cmp     #CAM_FRONT
        beq     @in
@s:     lda     arr_d,x            ; OUTWARD (nose / rear): the depths fall
        sec
        sbc     arr_i
        bpl     :+
        clc                        ; past the camera: back to the far end,
        adc     #D_FAR+1           ;   spacing kept
:       sta     arr_d,x
        dex
        bpl     @s
        bra     @decel
@in:    lda     arr_d,x            ; INWARD (front): the camera retreats and
        clc                        ;   the corridor recedes - the depths rise
        adc     arr_i
        cmp     #D_FAR+1
        bcc     :+
        sbc     #D_FAR+1           ; past the far end: back to the camera
:       sta     arr_d,x
        dex
        bpl     @in
@decel: dec     arr_dec
        bne     @done
        lda     #DECEL_EVERY
        sta     arr_dec
        lda     arr_v
        cmp     #V_MIN+1
        bcc     @done              ; at the crawl already
        dec     arr_v
@done:  rts

; slot_geom - slot X's four edges, clipped per edge: half-width from the
; depth table, half-height half that (the 2:1 slot); an edge off the view is
; dropped from arr_edges, the others run to the border (LOINQ has no clip).
slot_geom:
        ldy     arr_d,x
        lda     corr_w,y
        sta     arr_w
        lsr     a
        sta     arr_h
        stz     arr_edges
        ; ----- x: left = VP_X - w, right = VP_X + w, clipped to 0..319 -----
        lda     arr_w
        cmp     #VP_X
        bcs     @xwide             ; w >= 160: both sides off the view
        lda     #VP_X
        sec
        sbc     arr_w
        sta     arr_xl
        stz     arr_xlh
        lda     #VP_X
        clc
        adc     arr_w              ; <= 319: the carry is the ninth bit
        sta     arr_xr
        lda     #0
        adc     #0
        sta     arr_xrh
        lda     arr_edges
        ora     #%1100             ; left + right verticals are on
        sta     arr_edges
        bra     @ydo
@xwide: stz     arr_xl             ; the horizontals span the whole view
        stz     arr_xlh
        lda     #<319
        sta     arr_xr
        lda     #>319
        sta     arr_xrh
        ; ----- y: top = vpy - h, bottom = vpy + h, clipped to 0..183 -----
@ydo:   lda     arr_vpy
        sec
        sbc     arr_h
        bcc     @ytop_off          ; h > vpy: the top edge is above the view
        sta     arr_yt
        lda     arr_edges
        ora     #%0001
        sta     arr_edges
        bra     @ybot
@ytop_off:
        stz     arr_yt
@ybot:  lda     arr_vpy
        clc
        adc     arr_h              ; <= 92 + 127
        cmp     #VIEW_ROWS
        bcs     @ybot_off
        sta     arr_yb
        lda     arr_edges
        ora     #%0010
        sta     arr_edges
        rts
@ybot_off:
        lda     #VIEW_ROWS-1
        sta     arr_yb
        rts

; floors_draw - pass A: every slot's floor line. In the rear view a floor
; whose row lies in the hull band takes the two-pass walk (the Cobra is
; already drawn); every other floor is a plain HLOIN.
floors_draw:
        lda     arr_col
        sta     COL
        lda     #N_RECT-1
        sta     arr_i
@each:  ldx     arr_i
        jsr     slot_geom
        lda     arr_edges
        and     #%0010
        beq     @next              ; the floor is below the view
        lda     arr_yb
        ldx     arr_cam
        beq     @plain             ; nose: no hull anywhere
        cmp     #BAND_TOP
        bcc     @plain
        cmp     #BAND_BOT+1
        bcs     @plain
        jsr     floor_occ          ; in the hull band: walk it
        bra     @next
@plain: jsr     edge_h
@next:  dec     arr_i
        bmi     @done
        jmp     @each              ; the loop body is past a branch's reach
@done:  rts

; walls_draw - pass B: every slot's ceiling and its two verticals. With one
; shared vanishing point these never cross the hull (see the stage header).
walls_draw:
        lda     arr_col
        sta     COL
        lda     #N_RECT-1
        sta     arr_i
@each:  ldx     arr_i
        jsr     slot_geom
        lda     arr_edges
        and     #%0001
        beq     :+
        lda     arr_yt             ; the ceiling: (xl, yt) - (xr, yt)
        jsr     edge_h
:       lda     arr_edges
        and     #%0100
        beq     :+
        lda     arr_xl             ; left: (xl, yt) - (xl, yb)
        ldx     arr_xlh
        jsr     edge_v
:       lda     arr_edges
        and     #%1000
        beq     :+
        lda     arr_xr             ; right
        ldx     arr_xrh
        jsr     edge_v
:       dec     arr_i
        bmi     @done
        jmp     @each
@done:  rts

; edge_h - a horizontal edge at y = A from arr_xl to arr_xr (9-bit).
edge_h:
        sta     Y1
        lda     arr_xl
        sta     X1
        lda     arr_xlh
        sta     X1_HI
        lda     arr_xr
        sta     X2
        lda     arr_xrh
        sta     X2_HI
        jmp     HLOIN

; edge_v - a vertical edge at x = A (ninth bit X) from arr_yt to arr_yb.
edge_v:
        sta     X1
        sta     X2
        stx     X1_HI
        stx     X2_HI
        lda     arr_yt
        sta     Y1
        lda     arr_yb
        sta     Y2
        jmp     LOINQ

; ----- the hull-band floor walk: the BBC hangar's two passes with the VERA
; address set ONCE per pass and bumped by hand (increment 0) - ~30 cycles a
; pixel against hang_px's ~100. Each pass paints until it meets a lit
; pixel: the Cobra's outline from that side, or, on a row the hull does not
; cross, the right pass bumps straight into the left pass's paint. -----

; floor_occ - the floor line at row A from arr_xl to arr_xr, walked.
floor_occ:
        sta     walk_y
        jsr     hwalk_r
        jmp     hwalk_l

; walk_set - point VERA (increment 0) at (x, walk_y), x = A:X (lo:hi);
;   walk_nib bit 7 = odd x. The same address math as hang_px.
walk_set:
        stz     VERA_CTRL
        ldy     walk_y
        pha
        txa
        lsr     a                  ; C = the ninth bit
        pla
        ror     a                  ; A = x >> 1, the byte column; C = odd x
        ror     walk_nib
        clc
        adc     view_xbyte
        adc     rowtab_lo,y
        sta     VERA_ADDR_L
        lda     rowtab_hi,y
        adc     #0
        sta     VERA_ADDR_M
        lda     draw_buf           ; increment 0 + the buffer's bit 16
        sta     VERA_ADDR_H
        rts

; walk_len - walk_cnt:walk_cnth = xr - xl + 1, the pixel count (9-bit).
walk_len:
        lda     arr_xr
        sec
        sbc     arr_xl
        sta     walk_cnt
        lda     arr_xrh
        sbc     arr_xlh
        sta     walk_cnth
        inc     walk_cnt
        bne     :+
        inc     walk_cnth
:       rts

; hwalk_r - the left pass: from arr_xl rightward until lit or arr_xr.
hwalk_r:
        jsr     walk_len
        lda     arr_xl
        ldx     arr_xlh
        jsr     walk_set
@px:    bit     walk_nib
        bmi     @odd
        lda     VERA_DATA0         ; even x: the HIGH nibble
        and     #$F0
        bne     @stop
        lda     VERA_DATA0
        ora     hang_colh
        sta     VERA_DATA0
        lda     #$80               ; next: the low nibble of this byte
        sta     walk_nib
        bra     @next
@odd:   lda     VERA_DATA0         ; odd x: the LOW nibble
        and     #$0F
        bne     @stop
        lda     VERA_DATA0
        ora     hang_coll
        sta     VERA_DATA0
        stz     walk_nib           ; next: the high nibble of the next byte -
        inc     VERA_ADDR_L        ;   bump the address by hand
        bne     @next
        inc     VERA_ADDR_M
@next:  lda     walk_cnt           ; 16-bit down-count
        bne     :+
        dec     walk_cnth
:       dec     walk_cnt
        lda     walk_cnt
        ora     walk_cnth
        bne     @px
@stop:  rts

; hwalk_l - the right pass: from arr_xr leftward until lit or arr_xl.
hwalk_l:
        jsr     walk_len
        lda     arr_xr
        ldx     arr_xrh
        jsr     walk_set
@px:    bit     walk_nib
        bmi     @odd
        lda     VERA_DATA0         ; even x: the HIGH nibble
        and     #$F0
        bne     @stop
        lda     VERA_DATA0
        ora     hang_colh
        sta     VERA_DATA0
        lda     #$80               ; leftward: next is the PREVIOUS byte's
        sta     walk_nib           ;   low nibble - step the address back
        lda     VERA_ADDR_L
        bne     :+
        dec     VERA_ADDR_M
:       dec     VERA_ADDR_L
        bra     @next
@odd:   lda     VERA_DATA0         ; odd x: the LOW nibble
        and     #$0F
        bne     @stop
        lda     VERA_DATA0
        ora     hang_coll
        sta     VERA_DATA0
        stz     walk_nib           ; next: this byte's high nibble
@next:  lda     walk_cnt
        bne     :+
        dec     walk_cnth
:       dec     walk_cnt
        lda     walk_cnt
        ora     walk_cnth
        bne     @px
@stop:  rts

; cobra_place - the rear view's Cobra: HAS1's deck setup with a FIXED tail-on
; orientation instead of the random spin. ZINF's default nose is (0, 0, -1),
; at the camera; a 180-degree yaw negates nosev_z and sidev_x - exactly what
; the docking computer's DOKEY sets. Below the vanishing point: y_LO = SHIP_Y
; with the sign bit (negative = below the centre row, HAS1's convention;
; y_hi = 0 keeps it inside LL10's cone); x = 0 (centred); z_hi = SHIP_Z. The
; line heap is HAS1's reserved page. Runs once; cobra_step moves it on.
cobra_place:
        jsr     ZINF
        lda     #%10000000
        sta     INWK+5             ; y_sign: negative, below the centre
        lda     arr_pod
        bne     @pod
        lda     #SHIP_Y            ; THE COBRA: y, then z and the step per
        sta     INWK+3             ;   camera
        lda     arr_cam
        cmp     #CAM_FRONT
        beq     @cfront
        lda     #SHIP_Z            ; rear: close
        sta     INWK+7
        lda     #SHIP_DZ           ;   and pulling away
        bra     @dz
@cfront:
        lda     #SHIP_Z_FRONT      ; front: far
        sta     INWK+7
        lda     #SHIP_DZ_FRONT     ;   and closing
        bra     @dz
@pod:   lda     #POD_Y             ; THE POD: the same path POD_DIV times
        sta     INWK+3             ;   nearer
        lda     arr_cam
        cmp     #CAM_FRONT
        beq     @pfront
        lda     #<POD_Z_REAR
        sta     INWK+6
        lda     #>POD_Z_REAR
        sta     INWK+7
        lda     #POD_DZ
        bra     @dz
@pfront:
        lda     #<POD_Z_FRONT
        sta     INWK+6
        lda     #>POD_Z_FRONT
        sta     INWK+7
        lda     #POD_DZ_FRONT
@dz:    sta     arr_dz
        lda     arr_cam            ; the orientation: rear = tail-on, a
        cmp     #CAM_FRONT         ;   180-degree yaw of ZINF's nose-at-the-
        beq     @heap              ;   camera; front = ZINF's default
        lda     #96
        sta     INWK+14            ; nosev_z = +96: the nose points away
        ora     #%10000000
        sta     INWK+22            ; sidev_x = -96
@heap:  lda     #>LOW_HANGAR_HEAP
        sta     INWK+34            ; the line heap page (HAS1's)
        rts

; cobra_step - the Cobra flies on into the bay: z += SHIP_DZ a frame, so it
; shrinks and its y offset (a fixed y over a growing z) closes on the
; vanishing point - the second motion under the corridor's deceleration.
cobra_step:
        lda     arr_cam
        cmp     #CAM_FRONT
        beq     @closer
        lda     INWK+6             ; REAR: away - z += the step
        clc
        adc     arr_dz
        sta     INWK+6
        bcc     :+
        inc     INWK+7
:       rts
@closer:
        lda     INWK+6             ; FRONT: closer - z -= the step, so it comes
        sec                        ;   closer as the tunnel slows down
        sbc     arr_dz
        sta     INWK+6
        bcs     :+
        dec     INWK+7
:       rts

; ---------------------------------------------------------------------------
; THE SETTLE (see the header above the constants)
; ---------------------------------------------------------------------------

; bay_pick - the camera, for the resident hang_bay_x16.
bay_pick:
        lda     arr_cam
        ldx     arr_pod            ; the pod: no taxi-in was played, so the
        beq     :+                 ;   BBC bay draws (as for the nose view) -
        lda     #CAM_NOSE          ;   and the flag is spent
        stz     arr_pod
:       rts

; pod_flag_set - hang_pod_x16's in-bank half: the arrival is the escape pod.
pod_flag_set:
        lda     #$FF
        sta     arr_pod
        rts

; touchdown_body - THE TAXI-IN: the corridor cuts to the bay and your Cobra
; enters on the right, far, side-on pointing left; it taxis toward the
; centre while it yaws to face us and sinks onto the floor, coming to rest.
; One script for every ship camera - a fresh shot, so the glide's INWK is
; re-placed. The bay is repainted around it every frame, the Cobra first.
touchdown_body:
        jsr     park_pick          ; the deck first: HAS1 uses INWK
        jsr     cobra_taxi
        stz     td_xacc
        stz     td_yacc
        lda     #TAXI_YAW_EVERY
        sta     td_yawc
        lda     #TAXI_YAW_STEPS
        sta     td_yawn
        lda     #TD_FRAMES         ; --- the taxi: in, turning, sinking; the
        sta     arr_frames         ;   last TD_SLOW frames ease to the stop
@taxi:  jsr     td_frame
        jsr     td_step
        dec     arr_frames
        bne     @taxi
        lda     #TD_HOLD           ; --- at rest (the turn finishing)
        sta     arr_frames
@hold:  jsr     td_frame
        jsr     td_yaw
        dec     arr_frames
        bne     @hold
        ldx     #0                 ; --- the settle: down as the gear takes the
@drop:  lda     settle_tab,x       ;   weight, a bounce up, back down as the
        cmp     #$80               ;   dampers work (the table: a frame a byte)
        beq     @done
        clc
        adc     INWK+3             ; y's magnitude: +1 = lower, $FF = -1 = up
        sta     INWK+3
        phx
        jsr     td_frame
        plx
        inx
        bra     @drop
@done:  jmp     pwr_off_x16        ; the landed frame stands (hang_bay_x16);
                                   ;   the console powers down with the
                                   ;   engines, over it (tail call)

; settle_tab - the settle, a frame a byte: y's change (+1 down, $FF up, 0
; hold); $80 ends. Down 7 (~4 px), a beat, up 2 (~1 px) spread over four
; frames, a beat, back down 2 spread over six - each phase slower: damped.
; (The drop is deep so that the bounce shows less.)
settle_tab:
        .byte   1, 1, 1, 1, 1, 1, 1
        .byte   0, 0, 0
        .byte   $FF, 0, $FF, 0
        .byte   0, 0
        .byte   1, 0, 0, 1, 0, 0
        .byte   $80

; td_frame - one frame of the bay with the Cobra in it: the SHIPS FIRST (the
; walks read their outlines) - the parked ones, then the Cobra - the eleven
; floor rows, the nineteen verticals, the vblank (a frame that runs long
; lands on the next one), the flip.
td_frame:
        jsr     park_draw
        ldy     arr_type
        jsr     hang_ship_draw
        jsr     bay_floors
        jsr     bay_walls
        stz     DL
:       lda     DL
        beq     :-
        jmp     frame_flip

; cobra_taxi - the entry: HAS1's deck setup with the ship on the right, far,
; and SIDE-ON pointing left: nosev = (-1, 0, 0), sidev = (0, 0, -1), roofv as
; ZINF left it - the default frame's handedness kept. RAT2 sets the sense of
; the yaw MVS5 applies.
cobra_taxi:
        jsr     ZINF
        lda     #<TAXI_X0
        sta     INWK               ; x, positive: to the right (16-bit: the
        lda     #>TAXI_X0          ;   entry is past 255)
        sta     INWK+1
        lda     #TAXI_Y0
        sta     INWK+3             ; y_lo
        lda     #%10000000
        sta     INWK+5             ; y_sign: below the vanishing point
        lda     #TAXI_Z0
        sta     INWK+7             ; z_hi: far
        stz     INWK+14            ; nosev_z = 0 (ZINF's -96)
        lda     #96|%10000000
        sta     INWK+10            ; nosev_x = -96: the nose points left
        stz     INWK+22            ; sidev_x = 0 (ZINF's +96)
        sta     INWK+26            ; sidev_z = -96
        lda     #TAXI_YAW_DIR
        sta     RAT2
        lda     #>LOW_HANGAR_HEAP
        sta     INWK+34            ; the line heap page (HAS1's)
        rts

; td_step - one frame of the taxi: x a whole unit plus a fraction leftward,
; y's magnitude a fraction down (the sign byte stays negative), z whole units
; nearer, and every TAXI_YAW_EVERY frames one small yaw step - HAS1's MVS5
; triple (sidev / nosev about roofv), the sense from RAT2.
td_step:
        lda     arr_frames         ; the last TD_SLOW frames: easing to the
        cmp     #TD_SLOW+1         ;   stop - no whole unit of x, z at half
        bcc     @slow
        jsr     td_xdec            ; x: the whole unit (the fast phase)
        lda     #TAXI_ZSTEP
        bra     @z
@slow:  lda     #TAXI_ZSTEP_SLOW
@z:     sta     td_zstep
        lda     INWK+6             ; z: nearer (16-bit)
        sec
        sbc     td_zstep
        sta     INWK+6
        bcs     :+
        dec     INWK+7
:       lda     td_xacc            ; x: the fraction (both phases)
        clc
        adc     #TAXI_XSTEP_F
        cmp     #16
        bcc     :+
        sbc     #16
        pha
        jsr     td_xdec
        pla
:       sta     td_xacc
        lda     td_yacc            ; y: sinking
        clc
        adc     #TAXI_YSTEP_F
        cmp     #16
        bcc     :+
        sbc     #16
        inc     INWK+3
:       sta     td_yacc
        jmp     td_yaw             ; the yaw, on its cadence

; td_xdec - x one unit leftward, 16-bit (the magnitude: x stays positive).
td_xdec:
        lda     INWK
        bne     :+
        dec     INWK+1
:       dec     INWK
        rts

; td_yaw - one small yaw step every TAXI_YAW_EVERY frames until the count is
; spent (TAXI_YAW_STEPS): HAS1's MVS5 triple (sidev / nosev about roofv), the
; sense from RAT2. Runs through the taxi and on into the hold, so the turn
; completes as the ship comes to rest.
td_yaw:
        dec     td_yawc
        bne     @done
        lda     #TAXI_YAW_EVERY
        sta     td_yawc
        lda     td_yawn
        beq     @done              ; the turn is done
        dec     td_yawn
        ldx     #21                ; (sidev_x, nosev_x)
        ldy     #9
        jsr     MVS5
        ldx     #23                ; (sidev_y, nosev_y)
        ldy     #11
        jsr     MVS5
        ldx     #25                ; (sidev_z, nosev_z)
        ldy     #13
        jsr     MVS5
@done:  rts

; park_pick - the deck: a ship a slot, each a random small type
; at its slot's spot, placed and drawn by HAS1 (the draw lands in the back
; buffer the first td_frame paints anyway) and its INWK snapshotted. HAS1's
; triple rides XX15: X1 = z_lo (bit 0 = x's sign), Y1 = x (bit 0 = z_hi - 1),
; X2 = the type.
park_pick:
        lda     #PARK_SLOTS
        sta     park_n
        stz     park_i
@each:  lda     park_i
        asl     a
        tax
        lda     park_tab,x         ; x
        sta     Y1
        lda     park_tab+1,x       ; z_lo
        sta     X1
        jsr     DORND
        and     #3
        clc
        adc     #PARK_TYPE0
        sta     X2                 ; the type
        ldx     park_i
        sta     park_type,x
        jsr     hang_park_place
        ldx     park_i
        ldy     park_base,x
        jsr     park_store
        inc     park_i
        lda     park_i
        cmp     park_n
        bne     @each
        rts

; park_draw - the deck, redrawn: the Cobra's live INWK parked in the third
; snapshot, each slot's restored and drawn, the Cobra's put back.
park_draw:
        lda     park_n
        beq     @done
        ldy     #PARK_SAVE
        jsr     park_store
        stz     park_i
@each:  ldx     park_i
        ldy     park_base,x
        jsr     park_load
        ldx     park_i
        ldy     park_type,x
        jsr     hang_ship_draw
        inc     park_i
        lda     park_i
        cmp     park_n
        bne     @each
        ldy     #PARK_SAVE
        jmp     park_load
@done:  rts

; park_load / park_store - INWK from / to the snapshot at park_inwk + Y.
park_load:
        ldx     #0
:       lda     park_inwk,y
        sta     INWK,x
        iny
        inx
        cpx     #PARK_INWK
        bne     :-
        rts
park_store:
        ldx     #0
:       lda     INWK,x
        sta     park_inwk,y
        iny
        inx
        cpx     #PARK_INWK
        bne     :-
        rts

; park_tab - the slot, HAS1's encoding: x's magnitude (bit 0 -> z_hi = 2),
; z_lo (bit 0 -> x negative). Where it PROJECTS is what matters: the screen
; offset is x * 256 / z (two slots with the same ratio would draw one inside
; the other). A side-on hull at z 401 spans up to ~58 px each way (a Krait):
; 14 .. 130.
park_tab:
        .byte   138, 145           ; x = -138, z = 401: centre ~72, left
park_base:
        .byte   0                  ; each slot's snapshot offset

; bay_floors - the floor rows, full width, each walked in from both edges: a
; hull stops the passes, and on a row none crosses the right pass bumps into
; the left pass's paint. With a parked ship a third pass paints the gap
; between the two hulls.
bay_floors:
        ldx     #10
@row:   phx
        lda     #X_LEFT            ; the edge passes: the full row
        sta     arr_xl
        stz     arr_xlh
        lda     #<X_RIGHT
        sta     arr_xr
        lda     #>X_RIGHT
        sta     arr_xrh
        lda     hang_floor_y,x
        jsr     floor_occ
        lda     park_n             ; a parked ship: the gap between it and the
        beq     @next              ;   Cobra - out both ways from a column that
        lda     #PARK_FILL_X       ;   is always floor; a row already painted
        sta     arr_xl             ;   there, or an outline, stops a walk at
        stz     arr_xlh            ;   once
        jsr     hwalk_r            ; rightward to the Cobra (arr_xr: X_RIGHT)
        lda     #X_LEFT
        sta     arr_xl
        lda     #PARK_FILL_X-1
        sta     arr_xr
        stz     arr_xrh
        jsr     hwalk_l            ; leftward to the parked ship
@next:  plx
        dex
        bpl     @row
        rts

; bay_walls - the nineteen verticals at x = 16, 32 .. 304 (byte columns 8,
; 16 .. 152; every x even, so always the HIGH nibble), each walked down.
bay_walls:
        lda     #8
@wall:  pha
        jsr     vwalk
        pla
        clc
        adc     #8
        cmp     #160               ; 152 + 8: all nineteen done
        bcc     @wall
        stz     VERA_CTRL          ; ADDRSEL 0 again (the drawing contract)
        rts

; vwalk - the vertical at byte column A, from row 1 (below the one-pixel top
; border) down to the view's last row or the first lit pixel - the topmost
; floor row (drawn already) or the hull. Two VERA ports at the same address,
; both stepping one row (ADDRH_INC160): port 0 reads and steps, port 1
; writes and steps, so port 1 always trails at the row just read.
vwalk:
        stz     VERA_CTRL
        ldy     #1
        clc
        adc     view_xbyte
        adc     rowtab_lo,y
        sta     walk_cnt           ; the address, low (scratch)
        lda     rowtab_hi,y
        adc     #0
        sta     walk_cnth          ;   mid
        lda     draw_buf
        ora     #ADDRH_INC160
        sta     walk_nib           ;   high: the buffer's bit 16 + a row step
        lda     walk_cnt           ; port 0
        sta     VERA_ADDR_L
        lda     walk_cnth
        sta     VERA_ADDR_M
        lda     walk_nib
        sta     VERA_ADDR_H
        lda     #1
        sta     VERA_CTRL          ; port 1, the same
        lda     walk_cnt
        sta     VERA_ADDR_L
        lda     walk_cnth
        sta     VERA_ADDR_M
        lda     walk_nib
        sta     VERA_ADDR_H
        ldx     #VIEW_ROWS-1       ; rows 1 .. 183
@px:    lda     VERA_DATA0         ; the byte; port 0 steps a row
        tay
        and     #$F0               ; the high nibble
        bne     @stop              ; lit: the floor's top row, or the hull
        tya
        ora     hang_colh
        sta     VERA_DATA1         ; paint; port 1 steps a row
        dex
        bne     @px
@stop:  rts
