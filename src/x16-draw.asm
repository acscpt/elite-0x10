; ===========================================================================
; x16-draw.asm - the VERA-native drawing HAL.
;
; The double-buffer frame manager and the bounding-box border:
;
;   - Two 4bpp view buffers in VRAM, A ($00000) and B ($10000). We DRAW into the
;     hidden (back) buffer, then flip L0_TILEBASE in vblank to present it. `draw_buf`
;     (0=A, 1=B) selects the back buffer; because the two bases differ only in
;     VRAM bit 16, the selector is one bit into ADDR_H.
;   - The end-of-frame latch is our IRQ's DL tick (x16-irq): frame_present does a
;     WSCAN (STZ DL; spin until non-zero), then the 1-byte TILEBASE flip - tear-free
;     because it lands in vblank.
;   - The per-frame clear is FX cache-write, scoped to the VIEW rows 0-183
;     only, so rows 184-239 (the dashboard) persist.
; ===========================================================================

.include "x16-defs.inc"
.include "x16-mem.inc"
.include "build_opts.inc"          ; DEBUG: the FPS readout and the frame-cost
                                   ;   meter are assembled only in a debug build
.pushseg                           ; scanner sprite atlas: palette, per-frame
.segment "RODATA"                  ;   image-address table, and the frame count
.include "out/scanner_gen_rt.inc"     ;   (tools/build_scanner.py) - constants first,
.include "out/dashbase_gen.inc"    ;   plus the window-15 dash-band palette
.popseg                            ;   data parked in RODATA out of the code path

.importzp DL                       ; vsync ticker our IRQ sets each VBL (BBC $5D)
.importzp TYPE                     ; the ship being drawn: excol_type_x16's
                                   ;   hull-colour roll (the exploding ship)
.import frtick                     ; vblank laps since the flip (x16-irq): the
                                   ;   tick governor's clock
.if DEBUG
.import telem_on, telem_shown      ; [debug] Ctrl-T's readout switch (x16-irq)
.import fps_accum, fps_latch       ; [debug] FPS meter state (x16-irq latches
                                   ;   fps_accum -> fps_latch once a second)
.endif
.importzp XC, YC                   ; text cursor - BBC TTX66 homes it to (1,1)
.importzp QQ17                     ; print flags - BBC TTX66 sets Sentence Case
.importzp QQ11                     ; view type - picks the draw buffer (below)
.importzp X1, Y1, X2, Y2           ; line endpoints (BBC view coords)
.importzp X1_HI, X2_HI             ; their ninth bits (+ off-screen sign):
                                   ;   set by a 9-bit producer, consumed and
                                   ;   cleared by every primitive
.importzp XX15, XX12               ; the clip's endpoints: XX15(1 0) x1,
                                   ;   XX15(3 2) y1, XX15(5 4) x2,
                                   ;   XX12(1 0) y2 (signed 16-bit)
.importzp XX13                     ; BLINE's segment-join marker (0 = the
                                   ;   (x2, y2) end needed no clipping)
.importzp INWK                     ; the ship workspace: fov_cmp_x16 reads
                                   ;   z (INWK+6/+7)
.import SWAP                       ; LL145's swap flag: clip_x16 writes 0
.importzp K4, K5, K6               ; bline_x16: the centre's y-coordinate, the
.importzp T, YSAV, LSP             ;   last point and the new one, the high
.importzp FLAG, STEPSZ             ;   byte of the new point's y offset, LOIN's
.import LSX2, LSY2                 ;   store for Y, the ball line heap with its
                                   ;   pointer, the first-point flag and the
                                   ;   caller's step
.import qsq_lo, qsq_hi             ; the table of quarter squares (x16-math),
                                   ;   for clip_m8's multiply
.import TRADEMODE2                 ; the disc menu's palette entry (the
                                   ;   sve_narrow_x16 shim tail-jumps it)
.import title_rot_x16              ; x16-title: the title's rotating credit
.import text_xcell                 ; the view classifier (at ttx66_x16's
.import text_jw, text_jw1          ;   head) keys the text layout with the
                                   ;   bitmap bias
.importzp COL                      ; BBC mode-1 colour byte (decoded via col_map)
.importzp NOSTM                    ; stardust particle cap - ws_dust_x16 raises
                                   ;   the witchspace field
.importzp LSNUM                    ; ship line-heap cursor (LL9 part 11's cap)
.importzp QQ15                     ; system seed block - QQ15+5 hashes the
                                   ;   spectral star class (chart stage)
.importzp QQ19                     ; crosshair centre x / y / size (TT103 and
                                   ;   TT105 compute it, tt15_x16 consumes)

.import text_clear_all             ; x16-text: wipe the L1 tilemap (see ttx66_x16)
.import text_reset_attr            ; x16-text: colour back to white per screen
.import VIEW, LASER                ; seed exports: current view + the per-view
                                   ;   laser table - laser_pal_refresh keys
                                   ;   the LASER1/LASER2 pair from them
.import MJ                         ; seed export: the misjump flag - selects
                                   ;   the witchspace row in sys_pal_refresh
.import SSPR                       ; seed export: the safe-zone flag - keys
                                   ;   the station's government shade
.export stn_pal_refresh            ; slot 3 by government in the safe zone
                                   ;   (x16-dash's SPBLB hook jumps here)

; --- the BBC names, which the game's own calls come to ---
.export TTX66, BOX, LOINQ, LSPUT, HLOIN, HLOIN3
.export LL145, CLIP, CLIP2         ; the line clip (clip_x16)
.export BLINE                      ; the segments of a circle or an ellipse
.export sne_tab, act_tab           ; the sine and arctan tables in the low
                                   ; block, which the seed names SNE and ACT
.export trumb_jsr                  ; the main loop's call of the Trumbles'
                                   ; mover, whose opcode x16-missions and
                                   ; x16-trumbles write (OP_JSR, OP_BIT)
.export fov_cmp_x16, fovz_lo, fovz_hi   ; LL10's widened frustum (patched)
.export beam_right_x16             ; EE31's right-edge beam target (patched)
.export exs1w_x16                  ; DOEXP's 320-wide x accept (patched)
.export shppt_cull_x16, shpt_put_x16    ; SHPPT's 320-wide dot (patched)
.export chkon_lx_x16               ; CHKON's 320-wide left-edge test
.export bomb_loin_x16              ; BOMBOFF's bolt stretched to the 320 view
.export nlin_x2_x16                ; the title rule's per-view right end
.export sve_narrow_x16, cats_narrow_x16 ; the disc flow's narrow latch
.export nar_force                  ; (the catalogue pager re-raises it)
.export lcd_on                     ; the LCD-panel latch (x16-text paces to it)
.export brief_comms_x16            ; BRIEF's LDA #13 (scaffold-patched)
.export death_mpct_x16             ; DEATH's JSR M_pct sites (scaffold-patched)
.export bay_dock_x16               ; BAY's STA QQ12 (scaffold-patched): the
                                   ;   latch rises with the docked flag
.export spr_byte6                  ; z on one sprite (x16-launch's strike)
.export banner_black_x16           ; NLIN2's STA Y1 (scaffold-patched)
.export lasli_defer_x16            ; LASLI2's gate: defers the beam draw
.export las_armed, las_draw        ; zeroed at boot (uninitialised BSS)
.export ll9_title_seam, mloop_seam ; the F1 frame seams (scaffold-patched
                                   ;   into the title loop / MLOOP)
.export col_map_scr, frame_present, view_xbyte  ; x16-hangar (the bank) draws
                                   ;   the bay through these
.export PIXEL, PIXEL2, PIX1, TT15
.export sprite_init                ; boot: upload the crosshair image + attrs
.export col_force                  ; circle2_shim colours the chart circles
.export pl9_colour_shim            ; the PL9 wrap stub jumps here
.export sun_shim                   ; the SUN wrap stub jumps here
.export PLFL2                      ; SUN parts 2+3 -> sun_loop_x16
TTX66 = ttx66_x16                  ; clear the view + draw the border (both buffers)
BOX   = box_x16                    ; draw the border only
LOINQ = loinq_x16                  ; the VERA-native line core
LSPUT = lsput_x16                  ; heap writer -> draw-only
HLOIN  = hloin_x16                 ; horizontal line = degenerate loinq
HLOIN3 = hloin_x16                 ; (NLIN2's draw-in-COL entry; same shim)
LL145  = clip_x16                  ; the 9-bit Cohen-Sutherland
CLIP   = clip_x16                  ;   line clip, all three BBC entries
CLIP2  = clip_x16                  ;   (BLINE / the laser / LL79's edges)
BLINE  = bline_x16                 ; a segment from the last point to a new one
PIXEL  = pixel_x16                 ; charts: single pixel, spectral on charts
PIXEL2 = pixel2_x16                ; stardust: centre-relative decode (F6)
PIX1   = pix1_x16                  ; stardust: y-state update + decode (F6)
TT15   = tt15_x16                  ; crosshairs: sprite cursor / line marks

.import LL9                        ; the real BBC ship renderer (plain calls
                                   ;   now - the F1 seams present per FRAME)
.import LASLI2                     ; the seed's laser DRAW entry (flushed here)
.import DIALS                      ; x16-dash - mloop_seam falls into it
.import dashbars_update            ; x16-dash - mloop_seam drives the bar sprites
.import dashbars_hide              ; x16-dash - ttx66 hides them on a view change
.import dashbars_dim               ; x16-dash - dash_dark: bars X.. at level 0
.import bevel_show                 ; x16-dash - mloop_seam shows the metal bevel
.import bevel_hide                 ; x16-dash - ttx66 hides the bevel
.import dashstatic_show            ; x16-dash - mloop_seam shows the label layer
.import dashstatic_hide            ; x16-dash - ttx66 hides the label layer
.import mnemonic_show              ; x16-dash - mloop_seam shows the CT/AL/E/S
.import mnemonic_hide              ; x16-dash - ttx66 hides the CT/AL/E/S
.import mnemonic_update            ; x16-dash - lit state per temp/altitude/flags
.import mnemonic_dim               ; x16-dash - dash_dark: lamps X.. dim
.import dash_pwr                   ; x16-dash - the console latch (unpowered)
.import missile_show               ; x16-dash - mloop_seam shows the missile row
.import missile_hide               ; x16-dash - ttx66 hides the missile row
.import missile_dim                ; x16-dash - dash_dark: the icon, empty slots
.import compass_hide               ; x16-dash - ttx66 hides the compass dot
.import blip_frame                 ; x16-dash - mloop_seam: hide unfilled blips
.import blip_hide                  ; x16-dash - ttx66: drop all radar blips
.import scan_zoom                  ; x16-dash - the scanner's range: 0 = 1x,
                                   ;   1 = 2x (the R key flips it, x16-input);
                                   ;   scanner_live shows the label on it
.import sight_hide                 ; x16-dash - ttx66 hides the sight sprite
.import COMPAS                     ; elite-source - the compass math; its DOT
                                   ;   calls land on the x16 sprite positioner
.import ADDK                       ; sign-magnitude add - pix1_x16's dust
                                   ;   y-state update
.import PL9_body                   ; the planet-draw body (colour-wrapped)
.import SUN_body                   ; the sun-draw body (sun_shim wraps it)
.import FLFLLS                     ; sun heap reset (sun_shim's pre-draw zero)
.import EXS1                       ; DOEXP's spread helper (exs1w_x16)
.import DORND                      ; the BBC randomizer (the sun fringe)
.import SQUA2                      ; A*A (the sun loop's one entry square)
.import PLF8                       ; SUN's kept exit (CLC / SUNX / RTS)
.import QQ2                        ; CURRENT-system seed backup: dust class
                                   ;   (QQ2+5) + planet economy (QQ2+1) -
                                   ;   QQ15/QQ3 track the CHART selection
.import SYL                        ; the dust y-lo array pix1_x16 writes
.importzp YY                       ; dust y scratch (pix1_x16 stores YY+1)
.importzp ZZ                       ; dust particle distance (the shade pick)
.importzp Q                        ; sun clean half-width (the core span)
.importzp V                        ; sun height walker (the arc invariant)
.importzp K                        ; sun radius (the top-half bound)
.importzp K2                       ; sun radius squared (the invariant's D)
.importzp K3                       ; sun centre x (EDGES' YY per row)
.importzp CNT                      ; sun fringe mask (DORND AND CNT)
.importzp TGT                      ; sun bottom on-screen row (loop start)
.importzp P                        ; SQUA2's product low byte (loop init)
.export pal_window15               ; shared window-15 palette tail (screens
.export dashbase_palette           ;   bank tail-jmps into it)
.export fill_y0, fill_y1, fill_pat, fill_eor
.export draw_buf, dmin, dmax
.export view_init                  ; boot: the view bias, the 9-bit X pair
.import __LOWSLOPE_LOAD__, __LOWSLOPE_RUN__, __LOWSLOPE_SIZE__   ; the low block's
.import __LOWROWLO_LOAD__, __LOWROWLO_RUN__, __LOWROWLO_SIZE__   ;   tables: where each is
.import __LOWROWHI_LOAD__, __LOWROWHI_RUN__, __LOWROWHI_SIZE__   ;   held, goes, and its size
.import __LOWTRIG_LOAD__, __LOWTRIG_RUN__, __LOWTRIG_SIZE__      ; (the sine and arctan tables)
.export frame_flip                 ; the un-governed flip (x16-hyper)
.export lcd_on, banner_done, lcd_force
.export rowtab_lo, rowtab_hi
.export pal_regime                 ; which table window 0 holds: 0 = flight,
                                   ;   4 = screens (= col_map row offset; the
                                   ;   x16-text flight remap keys on it too)
.export shpcol_x16                 ; LL9's colour load (scaffold-patched): the
                                   ;   ship TYPE-to-slot map, regime-keyed
.export ws_dust_x16                ; the witchspace dust cap (scaffold-patched
                                   ;   over MJP's STA NOSTM)
.export excol_type_x16             ; explosion particle colours (scaffold-
                                   ;   patched over the coltabl read)
.export enemy_beam_x16             ; the enemy laser beam draws LASER0
                                   ;   (scaffold-patched around LL9's LSPUT)
.export lasli_blast_x16            ; LASLI's per-blast colour scheme (scaffold-
.export lasli_colr_x16             ;   patched): left/right pair + the
.export lasli_col48_x16            ;   beam/military white ring; col48 re-arms
                                   ;   the left marker for the narrow pair
.import cloak_on                   ; x16-missions: bit 7 set while the cloaking
                                   ;   device is on - space is a deep blue then
.export sys_pal_refresh            ; x16-missions calls it as the cloak goes on
                                   ;   and off, to repaint the backdrop
.import nova_here                  ; x16-missions: bit 7 set in the system whose
                                   ;   sun is going supernova (sys_pal_refresh)
.export spr_seed, spr_tint         ; The two instructions in sys_pal_refresh
                                   ; that rem_arm in x16-missions points at
                                   ; rem_row and rem_bg in the remnant of the
                                   ; Supernova, and rem_disarm puts back
.export rem_row, rem_bg            ; Where they point in the remnant
.export spr_pl, spr_pl1, planet_pal ; The two loads of the planet's colour in
                                   ; sys_pal_refresh, which rem_arm points at
                                   ; rem_pl_pal in the remnant, and the table
                                   ; that rem_disarm points them back at
.export rem_pl_pal                 ; The remnant's planet colour
.export sunr_c1, sunr_k, sunr_c2   ; The three calls of sun_span in sun_row_x16,
                                   ; which rem_arm points at the remnant's spans
                                   ; and rem_disarm puts back
.export sun_span                   ; Where they point as the game has it
.export rem_cor_span, rem_core_span ; Where they point in the remnant
.export suns_j, sunl_cnt           ; The jump to SUN_body in sun_shim, which
                                   ; rem_arm points at rem_sun, and the fringe's
                                   ; AND CNT in sun_loop_x16, which it makes an
                                   ; AND with an immediate
.export rem_sun                    ; The neutron star's size and fringe
.import con_tick                   ; x16-contracts: the game clock's vertical
                                   ;   blanks into the second, which times the
                                   ;   neutron star's beat (rem_sun)
.import ext_call                   ; x16-missions: the bank's requests (21, the
                                   ;   neutron star's tock, and 22, its beams,
                                   ;   from rem_sun)
.import inv_here                   ; x16-missions: bit 7 set in the system that
                                   ;   the Thargoids have invaded (stn_pal_refresh)
.import shpcol                     ; the BBC per-type table (seed export) -
                                   ;   served verbatim in the screens regime
.import scr_push, tok_pop ; x16-bank - the BANK_SCREENS bracket
.import bank_call                  ; x16-bank - the shared bracket
.import hyp_count_x16              ; x16-hypsnd - the countdown's sound tick
.import mus_seam                   ; x16-zsm - the docking music's control
.import trumble_seam               ; x16-trumbles - the canopy crawlers
.import trumble_hide               ;   ...and their sprites off on a view change
.import set_screen_palette_body    ; x16-screens - the banked bodies
.import lcd_clear_band_body, brief_comms_body, lcd_view_maybe_body
.import banner_black_body
.import chart_rule_x16             ; x16-screens: the raw full-width rule
.import NLIN4                      ; the seed's row-19 title rule
.export menubox_x16                ; JMTB token 11's re-pointed target
.import M_pct                      ; the main flight tick (DEATH's seam wraps it)
.import snd_init                   ; x16-sound - boot PSG silence + engine zeros
.import tw_erase                   ; x16-text - the typewriter's block cursor;
.import snd_tty_mute               ; x16-sound - end the teletype chirp
                                   ;   a main-loop tick means the screen has
                                   ;   finished printing, so take it down
.importzp QQ12                     ; docked flag ($FF docked) - the scanner
                                   ;   parks its sweep in the station

; --- flip targets: (base >> 9) & $FC. A $00000 -> $00, B $10000 -> $80 ---
TILEBASE_A = (VRAM_BUF_A >> 9) & $FC
TILEBASE_B = (VRAM_BUF_B >> 9) & $FC

; view geometry constants: in x16-defs.inc, as the screen code in BANK_SCREENS
; needs them at assembly time too
BORDER_COL   = $BB                 ; pixel value 11 in palette WINDOW 3 (the
                                   ;   border sprites' offset): entry 59 =
                                   ;   the dash bezel grey CCD, poked by
                                   ;   bevel_init, so frame + panel read as
                                   ;   one instrument housing - and the frame
                                   ;   is immune to the flight palette's
                                   ;   dynamic slots (window 0). Classic BBC
                                   ;   = entry 3 yellow via window 0

.segment "BSS"
las_armed:   .res 1                ; a laser draw is waiting for the seam
las_draw:    .res 1                ; the seam is running LASLI2 for real
             ; BOTH are zeroed at boot (x16-boot) - BSS is power-on NOISE on the
             ; X16, and a noise-nonzero las_armed would make the first space
             ; mloop_seam flush a phantom laser from the uninitialised aim point
             ; (0,0): a red beam from the top-left corner on launch from cold
             ; boot.
draw_buf: .res 1                   ; back buffer we draw into: 0 = A, 1 = B
pal_regime: .res 1                 ; 0 = flight table loaded, 4 = screens table
                                   ;   (latched by the two palette setters; raw
                                   ;   QQ11 lies on the title, which paints as
                                   ;   view 13 then sets QQ11 = 0)
d_lo:     .res 1                   ; running 16-bit intra-buffer offset (row*160+col)
d_hi:     .res 1
lcol_lo:  .res 1                   ; loinq_x16: decoded palette index (low nib)
lcol_b:   .res 1                   ; decoded solid byte (colour in both nibbles)
                                   ;   - the two are a pair, lcol_b always the
                                   ;   byte for the slot in lcol_lo
fovz_lo:  .res 1                   ; LL10's widened frustum: 5z/4
fovz_hi:  .res 1
nar_force:  .res 1                 ; one-shot: the next screen keeps the
                                   ;   256-window look (the disc flow
                                   ;   raises it; the classifier consumes)
view_xbyte: .res 1                 ; the view's X bias in BYTE columns:
                                   ;   VIEW_X_BYTE for the 256-wide screens
                                   ;   (0 for the space view once it widens);
                                   ;   ttx66_x16 sets it. Added after the
                                   ;   pixel-to-byte shift: the 32-px bias is
                                   ;   even, so a pixel's nibble parity is
                                   ;   its own bit 0
dmin:     .res 2                   ; per-buffer dirty band: lowest row drawn
dmax:     .res 2                   ;   and highest (indexed by draw_buf; the
                                   ;   clear erases only this band and resets
                                   ;   the pair to empty = $FF / $00)
col_override: .res 1               ; consume-once palette index: when nonzero,
                                   ;   loinq_x16 uses it instead of the COL
                                   ;   decode and zeroes it (the spectral
                                   ;   star path sets it per call)
col_force: .res 1                  ; PERSISTENT palette-index override (a
                                   ;   whole shape in one colour: the chart
                                   ;   range circles) - set/cleared by
                                   ;   circle2_shim, checked before all else
px_y:     .res 1                   ; pixel_x16: y coordinate
px_col:   .res 1                   ; pixel_x16: resolved palette index
px_t:     .res 1                   ; pixel_x16: nibble scratch
t15_ind:  .res 1                   ; tt15_x16: the chart y indent (GCYT / 0)
rem_last: .res 1                   ; rem_sun: the game clock's count of
                                   ;   vertical blanks into the second when
                                   ;   the neutron star was last drawn, so
                                   ;   its beat sounds once (power-on noise
                                   ;   costs at most one tock on a beat)
.if DEBUG
fc_vbl:   .res 1                   ; frame cost - whole vblank laps
fc_sl:    .res 1                   ; frame cost - scanline 7:0 at capture
fc_sl8:   .res 1                   ; frame cost - scanline bit 8 (as $40/0)
fc_lin:   .res 2                   ; frame cost - total raster lines
fc_rem:   .res 2                   ; frame cost - division remainder
.endif
gov_rem:  .res 1                   ; governor - fraction accumulator
gov_due:  .res 1                   ; governor - this frame's due vblanks

; The scratch variables of the line, clipping and sun routines live in the
; boot workspace, over the boot code in main memory, which has finished by the
; time the game starts (see boot_bank_run in x16-boot). Each one is set before
; it is used, and nothing in the boot or the interrupt handler touches them.

.segment "BOOTBSS"
ladx:     .res 1                   ; |X2 - X1|
lady:     .res 1                   ; |Y2 - Y1|
lmaj:     .res 1                   ; major-axis length (max of the two)
lmin:     .res 1                   ; minor-axis length
clip_c:   .res 8                   ; clip_x16's uniform endpoint block:
                                   ;   +0/+1 x1, +2/+3 y1, +4/+5 x2,
                                   ;   +6/+7 y2 (X = 0 / 4 indexes both)
clip_dxl: .res 1                   ; |dx| 16-bit (halved to a byte)
clip_dxh: .res 1
clip_dyl: .res 1                   ; |dy|
clip_dyh: .res 1
clip_grad: .res 1                  ; 256 * minor / major (255-saturated)
clip_steep: .res 1                 ; nonzero = |dy| > |dx|
clip_sign: .res 1                  ; bit 7 = sign(dx) XOR sign(dy)
clip_dsign: .res 1                 ; bit 7 = sign of the known delta
clip_oc1: .res 1                   ; outcodes (L=1 R=2 T=4 B=8)
clip_oc2: .res 1
clip_oc2i: .res 1                  ; the INITIAL outcode 2 (-> XX13)
clip_iter: .res 1                  ; iteration cap (defensive)
clip_t:   .res 1                   ; scratch: outcode acc / divisor copy
bl_oc:    .res 1                   ; bline_x16: the outcode of the last point,
                                   ;   which is the point in K5
clip_t2:  .res 1                   ; clip_m8: the low byte of a product
clip_dl:  .res 1                   ; |delta| of the known axis, 16-bit
clip_dh:  .res 1
clip_rl:  .res 1                   ; the move on the other axis, 16-bit
clip_rh:  .res 1
sr_fh1:   .res 1                   ; sun_row: the fringed span's ninth bits
sr_fh2:   .res 1
sr_ch1:   .res 1                   ; sun_row: the core span's ninth bits
sr_ch2:   .res 1
ed_t:     .res 1                   ; edges_x16: the half-width
shp_t:    .res 1                   ; shppt_cull_x16: the parked y_hi
lp0:      .res 1                   ; slope scratch: product / frac9 low
lp1:      .res 1                   ; slope scratch: product / frac9 bit 8
lp2:      .res 1                   ; slope scratch: product byte 2
sr_y:     .res 1                   ; sun row - the current row
sr_g1:    .res 1                   ; sun span - the first byte, within the row,
                                   ;   of the group that holds the left end
sr_fx1:   .res 1                   ; sun row - fringed span left
sr_fx2:   .res 1                   ; sun row - fringed span right
sr_cx1:   .res 1                   ; sun row - core span left
sr_cx2:   .res 1                   ; sun row - core span right
sl_w:     .res 1                   ; sun loop - current half-width W
sl_d:     .res 2                   ; sun loop - D = K^2 - V^2 - W^2
sl_t:     .res 2                   ; sun loop - 16-bit delta scratch

.segment "CODE"

; ---------------------------------------------------------------------------
; ttx66_x16 - TTX66 replacement. Prime BOTH buffers (clear the view + border) so
;   the first flip shows a complete bordered frame, then show A and set B as the
;   draw target. Called once by TT66/TTX66K before .TLL2.
; ---------------------------------------------------------------------------
ttx66_x16:
        ; THE VIEW CLASSIFIER: one place keys the per-view layout - the bitmap
        ; bias (view_xbyte), the text fold (text_xcell) and the justify width
        ; (text_jw / text_jw1). QQ11 is already set - TT66 stores the view type
        ; before falling through to us; the title paints as view 13 then sets
        ; QQ11 = 0 and frame_present zeroes the bias at the seam. Space is
        ; 0/4/30 and the 256-wide views 16/4/30. The TERMINALS - QQ11 = 1/2/4/8/
        ; 16/32, the six trading/data screens - go FULL WIDTH: bias 0, text fold
        ; 0 (40 columns), justify 38. The charts (bit 6 or 7) and the ship views
        ; (13) keep the 256 window and 32-column text, but for the Constrictor's
        ; briefing, whose ship is in the window and whose text has the full
        ; width, as its second page (view 1) does; space keeps bias 0 with
        ; the narrow text (flight messages centre on 160 through the +4). The
        ; hangar draws under QQ11 = 0 (HALL does TT66 with A = 0), so the
        ; terminal flip never touches it.
        ldx     #VIEW_X_BYTE       ; default: the 256 window
        lda     nar_force          ; a screen that asked to KEEP the
        beq     :+                 ;   256-window look regardless of QQ11
        stz     nar_force          ;   (the disc flow: sve_narrow_x16 /
        bra     @clnar             ;   cats_narrow_x16 / the catalogue
:       lda     QQ11               ;   pager) - one screen only, consumed
        beq     @clsp              ;   here, the lcd_force pattern
        and     #%11000000
        bne     @clnar             ; a chart: the window, narrow text
        lda     QQ11
        cmp     #VIEW_SHIP
        bne     @clterm
        lda     lcd_force          ; a ship view: the title and the death
        beq     @clnar             ;   screen are the same as a chart, and
        stx     view_xbyte         ;   the briefing (brief_comms_x16) has the
        bra     @clwide            ;   window for its ship, with wide text
@clterm:
        stz     view_xbyte         ; a TERMINAL: full width, 40 columns
@clwide:
        stz     text_xcell
        lda     #38
        sta     text_jw
        lda     #39
        sta     text_jw1
        bra     @cldone
@clsp:  ldx     #0
@clnar: stx     view_xbyte
        lda     #4
        sta     text_xcell
        lda     #30
        sta     text_jw
        lda     #31
        sta     text_jw1
@cldone:
        ; BBC TTX66's text-state resets (the print path depends on them: QQ17
        ; is ZP power-on noise otherwise, and $FF there DISABLES printing):
        ; home the cursor to (1,1) and set Sentence Case. The per-view QQ17
        ; variants (ALL CAPS on chart views) come with DOVDU19 / the charts.
        lda     #1
        sta     XC
        sta     YC
        lda     #%10000000
        sta     QQ17
        jsr     text_reset_attr    ; colour to white - a category colour must
                                   ;   never leak across a screen change
        ; (The sprites are hidden at the tail, next to the dash_refresh that
        ; re-shows them - see there.)
        stz     col_force          ; BSS boots as power-on noise (the random-
        stz     gov_rem            ;   colour Cobra; the governor's fraction
        stz     col_override       ;   phase resets too), and a leaked colour
                                   ;   override must never survive a screen
                                   ;   change either
        stz     lcd_on             ; the LCD latches join that list. NOT
        stz     banner_done        ;   lcd_force: BRIEF raises it at its call
                                   ;   site BEFORE TT66 reaches us, so clearing
                                   ;   it here would throw the request away
        jsr     text_clear_all     ; wipe the L1 text layer: BBC TTX66 cleared
                                   ;   text implicitly (it lived in the bitmap
                                   ;   rows it zeroes); our text persists on L1
                                   ;   across flips, so a screen change must
                                   ;   clear it here or the next view prints
                                   ;   over the old one
        ; WINDOW 0 IS PER-REGIME: the space view keeps the flight palette,
        ; every other view takes the screens' own copy, so the two sides stop
        ; competing for sixteen slots. QQ11 is already set - TT66 stores the
        ; new view type before falling through to us.
        lda     QQ11
        beq     @flightpal
        jsr     set_screen_palette ; docked / F-screens: their own window 0
        bra     @paldone
@flightpal:
        jsr     set_base_palette   ; entries 0-15: BBC mode-2 physical colours
        jsr     sys_pal_refresh    ;   then the per-system entries take the
                                   ;   local star's colour: dust far/near
                                   ;   and the sun core
        jsr     laser_pal_refresh  ;   and LASER1/LASER2 (slots 7/8) take the
                                   ;   view's fitted-laser pair (VIEW is set
                                   ;   before TT66 on both LOOK1 and LQ)
@paldone:
        stz     draw_buf           ; buffer A
        jsr     fx_clear_full      ; clear the WHOLE buffer (view + dashboard),
        jsr     base_paint         ;   then paint the dash-0x10 deep-blue LCD
        jsr     lcd_view_maybe     ;   screen base into the dashboard rows, and
        lda     #1                 ;   on a screen carry that LCD up over the
        sta     draw_buf           ;   bevel + live sprites layer over it. Both
        jsr     fx_clear_full      ;   buffers get it (the per-frame clear never
        jsr     base_paint         ;   touches rows 184+, so it persists)
        jsr     lcd_view_maybe
        stz     lcd_force          ; one screen only: the request does not
                                   ;   survive to the next view
        lda     #TILEBASE_A        ; present A
        sta     VERA_L0_TILEBASE
        ; Pick the draw buffer by view type (TT66 stores it in QQ11 just
        ; before falling through to us). QQ11 = 0 is the animated space view:
        ; the LL9 frame seam presents every frame, so draw into the back
        ; buffer B. Every OTHER view is STATIC - frame_present never runs
        ; there, so a back-buffer write would never show (the disc menu's
        ; NLIN4 title rule found this) - draw those live into the presented
        ; buffer A, the BBC single-screen semantic. The title (view 13 here,
        ; QQ11 = 0 set after) self-corrects at its first frame_present: it
        ; re-presents A, swaps, and the ship draws into B as normal.
        ldx     #1                 ; space view: B is the back buffer
        lda     QQ11
        beq     @sv
        ldx     #0                 ; static view: draw live into A
@sv:    stx     draw_buf

        ; No sprite survives a screen change: hide them all, then re-establish
        ; the dashboard at once. THE HIDES SIT HERE, ADJACENT TO THE REFRESH,
        ; not at the top of the routine: sprite attributes are live, so with the
        ; hides up there the panel would show a DEAD PLATE (no bars, bevel,
        ; scanner or labels) for the whole of the two full-buffer clears above -
        ; a visible blink on every screen change, and twice over on a hyperspace
        ; jump. Sprite attributes PERSIST (nothing clears them but our own
        ; hides), so one refresh here is all a screen needs - the looping
        ; screens go on to call dash_refresh per frame from their seam, and the
        ; BLOCKING ones keep this state for as long as they are up. That is what
        ; the disc access menu needs: SVE prints its token (whose clear-screen
        ; control code lands here) and then blocks in `t` waiting for a
        ; keypress, so no seam ever ticks and nothing else would ever show the
        ; panel. Cheap - a screen change is not a hot path.
        jsr     sight_hide         ; the laser sight never survives a screen
                                   ;   change (LQ re-shows it on space views)
        jsr     sprite_hide        ; the chart cursor sprite never survives a
                                   ;   screen change (tt15_x16 re-shows it)
        jsr     scanner_hide       ; the scanner sprites are space-view only
                                   ;   (scanner_anim re-shows them each flight frame)
        jsr     dashbars_hide      ; the bar sprites too (dashbars_update re-shows)
        jsr     bevel_hide         ; and the metal bevel frame (bevel_show re-shows)
        jsr     dashstatic_hide    ; and the static label layer
        jsr     mnemonic_hide      ; and the CT/AL/E/S indicators
        jsr     missile_hide       ; and the missile row
        jsr     compass_hide       ; and the compass dot
        jsr     blip_hide          ; and all the radar blips
        jsr     trumble_hide       ; and the Trumbles (the mover re-shows them
                                   ;   on the next space-view pass; the death
                                   ;   and title screens never run it)
        jmp     dash_refresh       ; tail call

; ---------------------------------------------------------------------------
; set_base_palette - program palette entries 0-15 to the BBC mode-2 PHYSICAL
;   colours (0 black, 1 red, 2 green, 3 yellow, 4 blue, 5 magenta, 6 cyan,
;   7 white; 8 = red, the scanner-grid remap the BBC does via VDU 19; 9-14
;   black; 15 yellow). One authoritative table: the dashboard image uses these
;   indices AS-IS (build_dials.py), the border is entry 3, text is entry 7.
;   Overwrites whatever palette the Saturn splash left. Per-view colour blocks
;   (DOVDU19 / col_palette) refine this at the charts stage.
; ---------------------------------------------------------------------------
set_base_palette:
        stz     pal_regime         ; latch: window 0 now holds the FLIGHT table
        stz     VERA_CTRL
        lda     #<VRAM_PALETTE     ; palette entry 0
        sta     VERA_ADDR_L
        lda     #>VRAM_PALETTE
        sta     VERA_ADDR_M
        lda     #ADDRH_PAL         ; +1 increment, bit 16 = 1 (palette bank)
        sta     VERA_ADDR_H
        ldx     #0
@l:     lda     base_palette,x
        sta     VERA_DATA0
        inx
        cpx     #32                ; 16 entries x 2 bytes (GB, R)
        bne     @l
        bra     pal_window15

; set_screen_palette: the body is in BANK_SCREENS - trampoline below.
set_screen_palette:
        pha                        ; universal contract: A, X, Y all survive
        lda     #4                 ; latch: window 0 now holds the SCREENS
        sta     pal_regime         ;   table (4 = the col_map_scr row offset)
        pla
        jsr     bank_call          ; the shared bracket (x16-bank)
        .word   set_screen_palette_body
        .byte   BANK_SCREENS

pal_window15:
        lda     #<(VRAM_PALETTE + 240*2)   ; WINDOW 15 (entries 240-255): the
        sta     VERA_ADDR_L                ;   dash band's own palette - the
        lda     #>(VRAM_PALETTE + 240*2)   ;   raster-split line IRQ points the
        sta     VERA_ADDR_M                ;   L0 bitmap here below the view/
        lda     #ADDRH_PAL                 ;   dash boundary
        sta     VERA_ADDR_H
        ldx     #0
@w:     lda     dashbase_palette,x
        sta     VERA_DATA0
        inx
        cpx     #32
        bne     @w
        rts

; ---------------------------------------------------------------------------
; sys_pal_refresh - point the per-system palette entries at the local star's
;   spectral colour (the dust glows in the system's own light, depth-shaded).
;   Entries 4/5 are the repurposed BBC blue/magenta - no modern-look consumer
;   draws them. The class comes from the CURRENT system's seed backup QQ2 -
;   NOT QQ15, which is the SELECTED system and follows the chart cursor
;   (targeting a red star would recolour the home dust, and QQ15 cannot be put
;   back on chart exit, as the hyperspace jump reads the selected seeds).
;   Shades: near = the class colour pulled half toward white, far = the class
;   colour at full strength (any darker and it sinks into the space black).
;   Runs after set_base_palette at every ttx66: boot, launch, and each
;   hyperspace arrival (QQ2 updates).
; ---------------------------------------------------------------------------
DUST_FAR  = 12                     ; palette entry: DUST2, dim distant dust
DUST_NEAR = 11                     ; palette entry: DUST1, bright near dust
SUN_COR   = 10                     ; palette entry: STAR2, the corona (no
                                   ;   longer shared with the far dust)

sys_pal_refresh:
        lda     MJ                 ; witchspace: a misjump recolours space -
        beq     spr_seed           ;   row 7 is MJ-SELECTED, never the seed's
        lda     #7
        bra     spr_row
spr_seed:                          ; In the remnant of the Supernova, rem_arm
                                   ; (x16-missions) points this instruction at
                                   ; rem_row, which chooses row 9
        bit     nova_here          ; the Supernova (x16-missions): the doomed
        bpl     :+                 ;   system's star is RED from the moment we
        lda     #8                 ;   arrive - row 8, which the blast that
        bra     spr_row            ;   ends it is drawn in too
:       lda     QQ2+5              ; QQ2, not QQ15: the chart cursor must not
        and     #$07               ;   recolour home dust
        cmp     #7                 ; the hash clamps to the 7 stellar rows -
        bcc     spr_row            ;   7 folds to F (witchspace is not a
        lda     #3                 ;   seed outcome)
spr_row:                           ; Paint the star's row A (rem_row returns
                                   ; here with A = 9)
        asl     a                  ; row * 8 = the class_pal row stride
        asl     a                  ;   (four slots x 2 bytes)
        asl     a
        tax
        stz     VERA_CTRL
        lda     #<(VRAM_PALETTE + 2*SUN_COL)
        sta     VERA_ADDR_L        ; entries 9-12 are consecutive in slot
        lda     #>(VRAM_PALETTE + 2*SUN_COL)
        sta     VERA_ADDR_M        ;   order - STAR1(9) STAR2(10) DUST1(11)
        lda     #ADDRH_PAL         ;   DUST2(12) - one address setup, eight
        sta     VERA_ADDR_H        ;   streamed bytes, the planet lands next
        ldy     #8
@s:     lda     class_pal,x
        sta     VERA_DATA0
        inx
        dey
        bne     @s
        ; ADDR0 now sits at entry 13 (PLANET): economy-keyed from the
        ; CURRENT system's seed backup - QQ2+1 bit 2, the same test
        ; pl9_colour_shim used to make (QQ2 not QQ3: QQ3 tracks the
        ; chart-selected system, the dust-leak lesson)
        ldx     #0                 ; industrial
        lda     QQ2+1
        and     #%00000100
        beq     :+
        ldx     #2                 ; agricultural
:
spr_pl:                            ; In the remnant of the Supernova, rem_arm
                                   ; points the operands of this instruction
                                   ; and the one at spr_pl1 at rem_pl_pal, so
                                   ; the planet is scorched, whatever the
                                   ; economy
        lda     planet_pal,x
        sta     VERA_DATA0
spr_pl1:
        lda     planet_pal+1,x
        sta     VERA_DATA0
        lda     SSPR               ; the station: slot 3 by government while
        jsr     stn_pal_refresh    ;   inside the safe zone (rock grey out) -
                                   ;   view changes in the bubble reload the
                                   ;   base table, so the tint re-applies here
        lda     MJ                 ; witchspace: enemy fire (LASER0, slot 6)
        beq     @nova              ;   goes pale Thargoid green 9F9 - the
        lda     #<(VRAM_PALETTE + 2*6)
        sta     VERA_ADDR_L        ;   base-table reload restores orange on
        lda     #>(VRAM_PALETTE + 2*6)
        sta     VERA_ADDR_M        ;   every normal arrival (explosions'
        lda     #$F9               ;   orange roll rides along: green-
        sta     VERA_DATA0         ;   flecked debris in witchspace)
        lda     #$09
        sta     VERA_DATA0
@nova:  ldx     #0                 ; entry 0, the backdrop of the whole screen
        ldy     #0                 ;   (safe for the dashboard, whose art has
                                   ;   not one black pixel to show it through):
        bit     cloak_on           ;   a deep blue while the cloaking device is
        bmi     spr_cloak          ;   on (x16-missions calls here as it goes on
spr_tint:                          ; In the remnant of the Supernova, rem_arm
                                   ; points this instruction at rem_bg, which
                                   ; tints the backdrop (the cloak, tested
                                   ; above, still comes first)
        bit     nova_here          ;   and off), a deep crimson where the sun is
        bpl     spr_bg             ;   about to go supernova, and black
        ldx     #NOVA_BG_GB        ;   otherwise - written every time, as the
        ldy     #NOVA_BG_R         ;   cloak going off has nothing else to put
        bra     spr_bg             ;   black back (the base-table reload does on
spr_cloak:                         ;   every view change and screen)
        ldx     #CLOAK_BG_GB
        ldy     #CLOAK_BG_R
spr_bg:                            ; Write the backdrop (Y X) to palette entry
                                   ; 0 (rem_bg returns here with the tint)
        lda     #<VRAM_PALETTE
        sta     VERA_ADDR_L
        lda     #>VRAM_PALETTE
        sta     VERA_ADDR_M
        stx     VERA_DATA0
        sty     VERA_DATA0
        rts

NOVA_BG_GB = $01                   ; 201: a very dark crimson
NOVA_BG_R  = $02
CLOAK_BG_GB = $13                  ; 013: the terminal's own deep blue, dark
CLOAK_BG_R  = $00                  ;   enough for stars and wireframes to read

; ******************************************************************************
;
;       Name: rem_row
;       Type: Subroutine
;   Category: Missions
;    Summary: Choose the remnant's row of colours in sys_pal_refresh
;
; ------------------------------------------------------------------------------
;
; Where the Supernova's star went, a neutron star burns in its place. When we
; arrive in that system, rem_arm in the missions bank points the instruction at
; spr_seed in sys_pal_refresh at this routine, and rem_disarm puts it back as
; we leave. Every other system runs sys_pal_refresh as it always has, and pays
; nothing for the remnant.
;
; ******************************************************************************

rem_row:

        lda     #9                 ; Set A to 9, the remnant's row in class_pal

        jmp     spr_row            ; Jump back into sys_pal_refresh to paint the
                                   ; star, the dust and the rest of the system
                                   ; from that row

; ******************************************************************************
;
;       Name: rem_bg
;       Type: Subroutine
;   Category: Missions
;    Summary: Tint the backdrop in the remnant
;
; ------------------------------------------------------------------------------
;
; rem_arm points the instruction at spr_tint in sys_pal_refresh at this
; routine, so in the remnant the backdrop of the whole screen takes a faint
; violet: what is left of the cloud that the supernova threw out.
;
; ******************************************************************************

rem_bg:

        ldx     #REM_BG_GB         ; Set (Y X) to the remnant's backdrop
        ldy     #REM_BG_R

        jmp     spr_bg             ; Jump back into sys_pal_refresh to write it
                                   ; to palette entry 0

REM_BG_GB = $02                    ; The remnant's backdrop, 102: a faint
REM_BG_R  = $01                    ; violet, as dark as the Supernova's crimson

; ******************************************************************************
;
;       Name: rem_pl_pal
;       Type: Variable
;   Category: Missions
;    Summary: The colour of the scorched planet in the remnant
;
; ------------------------------------------------------------------------------
;
; sys_pal_refresh paints palette entry 13, the planet, from planet_pal by the
; economy. In the remnant, rem_arm points its two loads (spr_pl and spr_pl1) at
; this table instead, which has the same ember orange, C40, for both economies,
; so the planet is scorched whatever it once grew or made. As the loads are
; pointed rather than the entry painted after them, the cloaking device, whose
; backdrop is chosen later and skips rem_bg, leaves the planet scorched too.
;
; ******************************************************************************

rem_pl_pal:

        .byte   $40, $0C           ; Industrial: C40, ember orange
        .byte   $40, $0C           ; Agricultural: C40, ember orange

planet_pal:                        ; GB,R pairs (paint-shop in the design doc,
        .byte   $9A, $03           ;   transcribe by hand): industrial 39A
        .byte   $D9, $09           ;   steel; agricultural 9D9 washed green

; stn_pal_refresh - slot 3 (SHIP2) wears the station's GOVERNMENT shade
; inside the safe zone (the station only exists there) and the rock
; regolith grey outside - the fourth seed-driven family: stars by class,
; planet by economy, dust by class, STATION BY GOVERNMENT. In: A = the
; in-zone flag (non-zero = inside). Two callers: sys_pal_refresh (flight
; arrivals + view changes, A = SSPR) and x16-dash's SPBLB (zone
; transitions mid-flight, A = the FRESH bulb state - SSPR lags the bulb
; on entry: NWSPS lights it before NWSHP counts the station into
; MANY+SST). Regime-guarded: SPBLB also fires on non-flight paths (the
; RES2 relight), where slot 3 is the screens' S_NUM.
stn_pal_refresh:
        ldy     pal_regime
        bne     @off               ; screens table loaded: slot 3 is not ours
        tay                        ; the in-zone flag
        stz     VERA_CTRL
        lda     #<(VRAM_PALETTE + 2*3)
        sta     VERA_ADDR_L
        lda     #>(VRAM_PALETTE + 2*3)
        sta     VERA_ADDR_M
        lda     #ADDRH_PAL
        sta     VERA_ADDR_H
        tya
        beq     @rock
        lda     QQ2+2              ; current-system seed s1_lo: government =
        lsr     a                  ;   bits 3-5 (the TT24 derivation; QQ2 not
        lsr     a                  ;   QQ15/gov - the chart cursor must not
        and     #%00001110         ;   repaint the station) - two shifts and
        tay                        ;   the mask leave gov * 2, the row index
        bit     inv_here           ; the station the Thargoids hold (the
        bpl     :+                 ;   Thargoid Invasion, x16-missions) wears
        ldy     #2*8               ;   the ladder's ninth row instead
:       lda     gov_pal,y
        sta     VERA_DATA0
        lda     gov_pal+1,y
        sta     VERA_DATA0
        rts
@rock:  lda     #$9A               ; outside the zone: the rocks' regolith
        sta     VERA_DATA0         ;   grey 99A (the base-table value)
        lda     #$09
        sta     VERA_DATA0
@off:   rts

gov_pal:                           ; the government ladder, anarchy dirty ->
                                   ; corporate pristine (GB,R; paint-shop in
                                   ; the design doc, transcribe by hand)
        .byte   $66, $07           ; 0 Anarchy      766 dirty warm grey
        .byte   $77, $08           ; 1 Feudal       877
        .byte   $88, $09           ; 2 Multi-gov    988
        .byte   $99, $0A           ; 3 Dictatorship A99 (the dirt fading)
        .byte   $BB, $0B           ; 4 Communist    BBB neutral
        .byte   $CC, $0C           ; 5 Confederacy  CCC
        .byte   $EE, $0E           ; 6 Democracy    EEE
        .byte   $FF, $0F           ; 7 Corporate    FFF pure white
        .byte   $F9, $09           ; 8 Thargoid-held 9F9 pale Thargoid green,
                                   ;   the witchspace tint

; excol_type_x16 - the explosion particle's colour, PER SHIP TYPE: the seed's
; random roll 0-3 arrives in X (scaffold-patched over DOEXP's LDA coltabl,X;
; the seed's STA COL follows). Rolls below EXCOL_HULL_ROLL take the sparkle
; table - yellow, orange, yellow, %1000ssss direct-slot markers over the
; PERMANENT slots, the BBC's yellow-heavy mix with orange as red's heir - and
; the rest the exploding ship's OWN hull colour from ship_slot_tbl: grey
; debris off a rock or the station, green off a Thargoid, cyan off a Cobra,
; yellow off a missile, so the cloud carries the ship (the flat mix's cyan row
; read the same for everything). TYPE is the exploding ship's - the main loop
; sets it per ship before LL9 reaches DOEXP. X is clobbered (EXS1 reloads it).
; EXCOL_HULL_ROLL is the tuning knob: 3 = one particle in four wears the hull,
; 2 = half the cloud.
EXCOL_HULL_ROLL = 3
excol_type_x16:
        cpx     #EXCOL_HULL_ROLL
        bcc     @spark
        ldx     TYPE
        lda     ship_slot_tbl,x
        rts
@spark: lda     excol_x16,x
        rts
excol_x16:                         ; the sparkle rolls
        .byte   $84                ; SHIP3 yellow
        .byte   $86                ; LASER0 orange (red's heir)
        .byte   $84                ; SHIP3 yellow

; enemy_beam_x16 - LL9 part 9's laser-vertex beam (scaffold-patched over its
; JSR LSPUT): the beam wears LASER0 (slot 6 - orange, or the witchspace pale
; green) instead of inheriting the ship's hull colour; the ship's COL is
; restored for the part-10 edge loop.
enemy_beam_x16:
        lda     COL
        pha
        lda     #$86               ; %1000ssss marker: slot 6 = LASER0
        sta     COL
        jsr     LSPUT
        pla
        sta     COL
        rts

; class_pal - the spectral rows x 4 slots. 8 bytes per row, GB,R pairs in slot
; order 9-12: STAR1 core, STAR2 corona, DUST1 near, DUST2 far. Row 7 =
; witchspace, MJ-selected. Row 8 = the Supernova's doomed star, row 9 = the
; neutron star that it leaves.
class_pal:
        .byte $EF,$0E,$8F,$04,$79,$07,$45,$04 ; O  blue: EEF 48F 779 445
        .byte $FF,$0E,$AF,$06,$89,$07,$55,$04 ; B  blue-white: EFF 6AF 789 455
        .byte $FF,$0F,$BE,$09,$77,$07,$44,$04 ; A  white: FFF 9BE 777 444
        .byte $FE,$0F,$B6,$0C,$87,$08,$44,$05 ; F  yellow-white: FFE CB6 887 544
        .byte $FE,$0F,$94,$0E,$87,$09,$43,$05 ; G  yellow: FFE E94 987 543
        .byte $ED,$0F,$63,$0D,$76,$08,$33,$05 ; K  orange: FED D63 876 533
        .byte $DD,$0F,$32,$0B,$66,$08,$22,$05 ; M  red: FDD B32 866 522
        .byte $DF,$0E,$4B,$07,$4F,$0C,$2D,$07 ; WS witchspace: EDF 74B C4F 72D
        .byte $42,$0F,$10,$0A,$66,$0A,$33,$05 ; SN supernova: F42 A10 A66 533 (the
                                   ;   core is what the blast's disc is mostly
                                   ;   made of)
        .byte $7F,$03,$CF,$0D,$EF,$0B,$8F,$0A ; RN remnant: 37F DCF BEF A8F, the
                                   ;   neutron star where the Supernova's sun
                                   ;   was: an electric-blue core in a
                                   ;   lavender-white corona, and the dust lit
                                   ;   pale cyan and pale violet by it (row 9,
                                   ;   chosen only by rem_row)

; ws_dust_x16 - the witchspace dust cap (scaffold-patched over MJP's STA
; NOSTM, where the BBC stores A = 2 vs 18 in normal space). Two specks would
; starve the neon warp-dust of canvas; a fuller-but-still-sparse field sells
; the wrongness. A is dead after the BBC store, so the helper owns the write
; outright.
WS_DUST = 4                        ; 10 and 6 are too busy, and the BBC's 2 too
                                   ;   sparse
ws_dust_x16:
        lda     #WS_DUST
        sta     NOSTM
        rts

; laser_pal_refresh - key palette slots 7/8 (LASER1/LASER2) from the view's
; fitted laser at every flight ttx66. The classification mirrors sight_x16
; (POW 15 pulse / 143 beam / 151 Armlas / anything else fitted = mining); no
; laser leaves the pulse pair loaded - the beams are never drawn unfitted.
; The player's own laser lines (LASLI, scaffold-patched) draw the LEFT lines
; in LASER1 and the RIGHT lines in LASER2 via %1000ssss markers, with the
; beam/military THEME_WHITE strobe on top (lasli_blast_x16 below).
laser_pal_refresh:
        ldx     VIEW
        ldy     #0                 ; pulse row (no laser lands here too)
        lda     LASER,x
        beq     @got
        cmp     #15
        beq     @got
        ldy     #4
        cmp     #143               ; beam
        beq     @got
        ldy     #8
        cmp     #151               ; military
        beq     @got
        ldy     #12                ; anything else fitted = the mining laser
@got:   stz     VERA_CTRL
        lda     #<(VRAM_PALETTE + 7*2)
        sta     VERA_ADDR_L        ; entries 7 + 8, consecutive
        lda     #>(VRAM_PALETTE + 7*2)
        sta     VERA_ADDR_M
        lda     #ADDRH_PAL
        sta     VERA_ADDR_H
        ldx     #4
@w:     lda     laser_pair_tbl,y
        sta     VERA_DATA0
        iny
        dex
        bne     @w
        rts

laser_pair_tbl:                    ; per type: LASER1 GB,R then LASER2 GB,R
        .byte   $00, $0F, $66, $0F ; pulse    F00 / F66 - classic red, hot core
        .byte   $60, $0F, $C0, $0F ; beam     F60 / FC0 - orange into amber
        .byte   $8F, $04, $EF, $0A ; military 48F / AEF - blue into ice, the
                                   ;   clean lightsaber cut
        .byte   $C0, $00, $F4, $08 ; mining   0C0 / 8F4 - industrial green

; The LASLI colour scheme. LEFT = las's endpoint-A draws (32/48), RIGHT =
; endpoint-Y (224/208). Pulse/mining: LASER1|LASER2 swapping sides each blast.
; Beam/military (continuous): the WALKING RING - left/right take adjacent
; stops on the L1 -> L2 -> W -> L1 ring, so white rotates through the pair,
; one side always coloured: (L1,L2) (L2,W) (W,L1) repeating.
;
; lasli_blast_x16 - scaffold-patched over LASLI2's LDA #RED: advance the
; strobe counter, pick this blast's pair, park the RIGHT marker for
; lasli_colr_x16 and return the LEFT marker in A (the seed's STA COL
; follows the patched call).
RING_HOLD = 1                      ; blasts per ring stop: 1 = walk every
                                   ;   blast (the shipping shimmer; 12 was
                                   ;   the hue-tryout pacing)
lasli_blast_x16:
        inc     lasli_blast
        ldx     VIEW
        lda     LASER,x
        cmp     #143               ; beam
        beq     @strobe
        cmp     #151               ; military (Armlas)
        beq     @strobe
        lda     lasli_blast        ; pulse/mining: the pair swaps sides
        lsr     a                  ;   every blast (bit 0)
        bcs     @swap
@pair:  lda     #$88               ; right lines: LASER2 marker
        sta     lasli_colr
        lda     #$87               ; left lines: LASER1 marker
        sta     lasli_coll         ;   (parked too: las runs TWICE per blast
        rts                        ;   and the second left line must re-store)
@swap:  lda     #$88               ; left lines: LASER2 marker
        sta     lasli_coll
        lda     #$87               ; right lines: LASER1 marker
        sta     lasli_colr
        lda     lasli_coll         ; return the left marker in A
        rts
@strobe:
        inc     lasli_hold         ; the walking ring: white rotates THROUGH the
        lda     lasli_hold         ;   pair - (L1,L2) (L2,W) (W,L1) - never
        cmp     #RING_HOLD         ;   all-white.
        bcc     @stop
        stz     lasli_hold
        ldx     lasli_ring
        inx
        cpx     #3
        bcc     :+
        ldx     #0
:       stx     lasli_ring
@stop:  ldx     lasli_ring
        cpx     #3                 ; boot-garbage guard: an out-of-range
        bcc     :+                 ;   stop reads as the plain pair
        ldx     #0
        stx     lasli_ring
:       lda     ring_right,x
        sta     lasli_colr
        lda     ring_left,x
        sta     lasli_coll
        rts

; lasli_col48_x16 - scaffold-patched over LASLI2's second-pair LDA #48: the
; narrow pair's LEFT line re-stores the left marker (COL still holds the
; RIGHT marker from the wide pair's second line - the "no blue" bug), then
; the displaced endpoint constant rides back in A (LDY #208 follows).
lasli_col48_x16:
        lda     lasli_coll
        sta     COL
        lda     #80                ; the narrow pair's left endpoint
        rts

ring_left:  .byte $87, $88, $81    ; L1, L2, W  (markers: slots 7 / 8 / 1)
ring_right: .byte $88, $81, $87    ; L2, W,  L1

; lasli_colr_x16 - scaffold-patched over las's STY X2 (the right-hand line's
; endpoint store): the displaced store, then this blast's right marker.
lasli_colr_x16:
        cpy     #255               ; the sentinel: the wide pair's right
        bne     :+                 ;   endpoint is 256 - one past the LDY
        stz     X2                 ;   range, so 255 stands in for it and
        lda     #1                 ;   bit 8 rides X2_HI (consumed by the
        sta     X2_HI              ;   line core)
        bra     @col
:       sty     X2
@col:   lda     lasli_colr
        sta     COL
        rts

.pushseg
.segment "BSS"
lasli_blast: .res 1                ; the strobe counter (any boot phase is
                                   ;   fine - it only feeds bit 0)
lasli_ring:  .res 1                ; beam/military ring position (garbage
                                   ;   boot value self-heals: the @stop
                                   ;   guard clamps out-of-range to 0)
lasli_hold:  .res 1                ; blasts spent at the current ring stop
lasli_colr:  .res 1                ; this blast's right-line marker (always
                                   ;   written by lasli_blast_x16 first)
lasli_coll:  .res 1                ; and the left-line marker, re-stored at
                                   ;   the narrow pair (lasli_col48_x16)
.popseg

; ---------------------------------------------------------------------------
; scanner-as-sprites: the whole scanner is drawn from a sprite atlas
; (VRAM_SCANNER, loaded by load_scanner) that stores the LEFT half only, since
; the art is EXACTLY h-symmetric about x=96, and mirrors it with the VERA
; h-flip bit - half the VRAM. Just TWO sprites:
;   sprite 26 = scanner, left half     27 = scanner, right half (h-flip)
;   (and sprite 42, SCN_ZOOM_SPR below: the 2x range label at the atlas tail)
; Each atlas frame is the FULL scanner baked (dish + that frame's ping ring),
; not a delta over a separate dish - so there is no second sprite pair to
; overlap and no transparency seam where the ping meets the dish. scanner_anim
; points both sprites at the current frame on a slow duty cycle: a dish+ping
; frame through the sweep, then the dish-only frame 0 for the pause. The two
; sprites use palette offset 1 (entries 16-31), programmed once by scanner_init;
; nothing else touches that window. mloop_seam drives scanner_anim on the space
; view; ttx66 calls scanner_hide on a view change. Atlas + palette + the image-
; address table come from build_scanner.py (out/scanner_gen.inc, included above).
; ---------------------------------------------------------------------------
; dash-0x10 geometry is direct: the scanner centre is dash-coord (159,29), the
; dashboard sits at screen row 184, so the centre is screen (159,213). (dashgeo
; is still the OLD dash-modern extraction - its DG_PANEL_X0/DG_SCAN_* are stale
; for the full-width dash-0x10; the regen is a later chunk, so pin the scanner
; here.) The 127px art is split at its spine column 63 into two 64x64 sprites.
SCN_CX = 159                        ; scanner centre / spine, screen X
SCN_LX = SCN_CX - 63                ; left sprite X: col 0 -> 96, spine -> 159
SCN_RX = SCN_CX                     ; right sprite X: h-flip about the spine (159)
SCN_Y  = 193                        ; sprite top: raised 2px off dead-centre (was
                                    ;   4px, but that ran the outer ellipse into
                                    ;   the compass; 2px clears it, keeps centring)
SCN_DIV   = 8                       ; frames per ping step (higher = slower ping)
SCN_CYCLE = SCANNER_PING_FRAMES + 8 ; sweep (6 steps) + a pause, repeat: the
                                    ;   ping....... ping....... cadence
SCN_ZOOM_SPR = 42                   ; the 2x range label: "-- ELITE --" as a
                                    ;   64x8 sprite over the band's painted
                                    ;   ELITE, in the ping's blue (the atlas
                                    ;   tail, build_scanner.py cuts it from
                                    ;   the base art; the record is baked
                                    ;   hidden). scanner_live shows it while
                                    ;   scan_zoom is up, so the painted word
                                    ;   reads "-- ELITE --" at 2x and ELITE
                                    ;   at 1x


; scanner_anim - each frame (mloop_seam): advance the ping duty cycle and point
;   BOTH sprites at the current fully-baked frame - a dish+ping frame during the
;   sweep, the dish-only frame during the pause - then show them (z=2). Two
;   sprites, no overlap, no delta.
;
;   DOCKED the sweep PARKS: the phase is held at frame 0 and only that resting
;   frame is drawn. A radar transmitting inside the station would be sweeping
;   the ground crew, and there is nothing out there to paint anyway. The dish
;   stays present and lit, it simply does not pulse. In flight (including the
;   F-screens, which is where the dashboard now stays live) it sweeps as
;   before. (The docked screens themselves never come here - dash_refresh
;   takes dash_dark and the dish is hidden, and the gate below turns the
;   typewriter's call away while the console latch is up; the parked frame is
;   what the title screens show, QQ12 being set there, and what the launch
;   tube's strike shows through scanner_live.)
.export scanner_anim               ; the typewriter pace keeps the sweep alive
.export scanner_live               ; x16-launch's strike: the dish shown
.export scanner_hide               ;   and dark
scanner_anim:
        lda     dash_pwr                   ; the console unpowered: the dish
        beq     scanner_live               ;   stays dark whoever asks - the
        rts                                ;   typewriter's call on a docked
                                           ;   screen flashed it for a frame
scanner_live:                              ; the strike's entry, the latch up
        lda     QQ12                       ; QQ12 = $FF docked, 0 in space
        beq     @live
        stz     sweep_div                  ; docked: hold the duty cycle at the
        stz     sweep_phase                ;   start so the dish rests on frame
        bra     @draw                      ;   0 and never advances
@live:  inc     sweep_div                  ; step the phase every SCN_DIV frames
        lda     sweep_div
        cmp     #SCN_DIV
        bcc     @draw
        stz     sweep_div
        inc     sweep_phase
        lda     sweep_phase                ; wrap the duty cycle (sweep + pause)
        cmp     #SCN_CYCLE
        bcc     @draw
        stz     sweep_phase
@draw:  lda     sweep_phase
        cmp     #SCANNER_PING_FRAMES       ; past the sweep -> the dish-only frame
        bcs     @dish
        tax                                ; X = ping frame index (0..N-1)
        lda     scanner_ping_img_lo,x      ; the baked dish+ping frame
        sta     sweep_t
        lda     scanner_ping_img_hi,x
        sta     scn_imghi
        bra     @put
@dish:  lda     #SCANNER_DISH_IMG_LO       ; the pause: the dish-only frame
        sta     sweep_t
        lda     #SCANNER_DISH_IMG_HI
        sta     scn_imghi
@put:   ldx     #26                        ; point sprites 26 and 27 at it
@img:   txa
        asl
        asl
        asl                                ; sprite * 8 (26/27 -> $D0/$D8)
        sta     VERA_ADDR_L
        lda     #>VRAM_SPR_ATTR
        sta     VERA_ADDR_M
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        lda     sweep_t                    ; bytes 0-1: image address >> 5
        sta     VERA_DATA0
        lda     scn_imghi
        sta     VERA_DATA0
        inx
        cpx     #28
        bne     @img
        lda     #26                        ; show the pair (z=2)
        ldx     #$08                       ;   26 = left, no flip
        jsr     spr_byte6
        lda     #27
        ldx     #$09                       ;   27 = right, h-flip
        jsr     spr_byte6
        ldx     #0                         ; and the 2x label with the dish:
        lda     scan_zoom                  ;   shown (z=2) while the range is
        beq     @lbl                       ;   2x, hidden at 1x (the R key only
        ldx     #$08                       ;   flips scan_zoom; this is the
@lbl:   lda     #SCN_ZOOM_SPR              ;   one place the sprite is shown)
        jmp     spr_byte6                  ; tail call

; scanner_hide - drop the scanner sprites and the 2x label (ttx66, on any
;   view change; dash_dark, the unpowered console)
scanner_hide:
        lda     #26
        ldx     #0
        jsr     spr_byte6
        lda     #27
        ldx     #0
        jsr     spr_byte6
        lda     #SCN_ZOOM_SPR
        ldx     #0
        ; fall through into spr_byte6 (writes the label's, then returns)

; spr_byte6 - write X to byte 6 (z-depth / flip) of sprite A's attribute
spr_byte6:
        asl                        ; sprite * 8; C = the page carry, so
        asl                        ;   sprites >= 32 (attr past $1FD00)
        asl                        ;   address correctly
        pha
        lda     #>VRAM_SPR_ATTR
        adc     #0
        sta     VERA_ADDR_M
        pla
        clc
        adc     #<(VRAM_SPR_ATTR + 6)      ; +6 never carries: sprite*8 low
        sta     VERA_ADDR_L                ;   byte is a multiple of 8
        lda     #$01               ; increment 0, VRAM bank 1
        sta     VERA_ADDR_H
        stx     VERA_DATA0
        rts


; ---------------------------------------------------------------------------
; pl9_colour_shim - the planet draws in the local economy's colour: washed
;   green for the agricultural side, steel grey-blue for the industrial.
;   Economy bit 2 splits the eight economies 0-3 Ind / 4-7 Agri and comes
;   STRAIGHT from seed byte s0_hi (TT24 only ever adjusts bit 1, the
;   anarchy/feudal fix), so it reads from the CURRENT system's seed backup
;   QQ2+1 - not QQ3, which tracks the chart-selected system (as the dust
;   does). col_force rides the whole body: the outline (CIRCLE2 - its shim
;   preserves the force), the meridians/crater (PLS22 -> BLINE -> LOIN) and
;   PL9's dot fallback.
; ---------------------------------------------------------------------------
pl9_colour_shim:
        lda     #13                ; PLANET (slot 13): the ONE dynamic planet
        sta     col_force          ;   slot - sys_pal_refresh keys its colour
        jsr     PL9_body           ;   from the economy per arrival
        stz     col_force
        rts

; ---------------------------------------------------------------------------
; THE SUN.
;
; sun_shim (the SUN label's wrap): zero the LSO heap via FLFLLS before every
; draw, so the BBC's own row merge would take its no-old-sun branch everywhere
; - and the frame clear erases last frame's disc, so nothing merges and
; nothing ghosts. The BBC row loop itself (parts 2+3) is replaced by
; sun_loop_x16 below: the BBC computed every row's half-width as SQRT(K^2 -
; V^2) through LL5 (~500+ cycles per row - a frame budget of arithmetic at
; point-blank range). The x16 loop walks the integer-arc invariant D = K^2 -
; V^2 - W^2 with 16-bit adds: one SQUA2 at entry, no sqrt ever, O(K) width
; adjustments amortised over the disc. DORND fringes and the EDGES clip are
; unchanged; widths can differ from BBC rounding by a pixel - invisible under
; a 0-7px fringe.
;
; Each row draws TWO-TONE and fast (sun_row_x16): the fringed span in the
; star's FULL colour (SUN_COR = STAR2, the corona) overlaid by the clean-width
; core in white-hot SUN_COL, both via FX cache-write fills (8 px per store,
; unrolled - the 9 cyc/px line core is far too slow for a ~40k px disc). At
; close range most rows clip BOTH spans to the full view width, and the
; identical spans collapse to ONE core fill (the same-span skip). Chart views
; hand rows back to hloin_x16: the F5 chart draws its system blobs THROUGH
; SUN, and its spectral gate (keyed on SUN's COL = RED) must own them.
; ---------------------------------------------------------------------------
SUN_COL = 9                        ; palette entry: STAR1, the sun core
                                   ;   scanner-grid remap slot - classic
                                   ;   panel only, free in the modern look;
                                   ;   retinted per system, sys_pal_refresh)

sun_shim:
        jsr     FLFLLS
suns_j:                            ; In the remnant of the Supernova, rem_arm
                                   ; points this jump at rem_sun, which makes
                                   ; the sun a small, hard neutron star
        jmp     SUN_body

; ******************************************************************************
;
;       Name: rem_sun
;       Type: Subroutine
;   Category: Drawing suns
;    Summary: Draw the sun as the neutron star: a quarter of the size, with the
;             fringe of the full-sized sun, and a flash on the beat
;
; ------------------------------------------------------------------------------
;
; In the remnant of the Supernova, rem_arm points the jump at suns_j in sun_shim
; here, so the sun is drawn with a quarter of its radius: a hard point of light
; from far off, and a small, fierce disc close to. It is never less than a
; pixel.
;
; The size of the sun's ragged fringe goes with its radius (SUN_body sets CNT
; from it, to 0, 1, 3 or 7), so a quarter of the radius would barely burn at
; all. rem_arm also makes the fringe's AND CNT at sunl_cnt in sun_loop_x16 an
; AND with an immediate, and we set its operand here from the radius before we
; cut it, the way that SUN_body would, so the small star burns with the fringe
; of the sun that it was.
;
; The star beats once a second, on the game clock's count of vertical blanks
; (con_tick in x16-contracts, which goes from 0 to CON_R - 1, so the beat is at
; 0). On the beat the core swells by a quarter and is drawn in the corona's
; lavender white, then it shrinks back over the next eight vertical blanks, in
; steps of four: an eighth larger than its size, still white, then a sixteenth
; larger, in its own faceted blue. The flash is timed by the
; clock and not by counting frames, so it lasts as long at any frame rate, and
; a step is four vertical blanks long, so each one is seen at frame rates down
; to 15 frames a second. Each frame points the core's call of sun_span in
; sun_row_x16 at the span for its step. The corona is untouched, so it burns
; through the beat as ever.
;
; The beat is heard as well as seen. On the first frame of the beat that the
; star is drawn in, we ask the missions bank to sound a low tock on the YM2151
; (rem_tock), louder the larger the star. As this routine only runs when the
; star is drawn, the tock is only heard while the star is in view. A star that
; comes into view in the middle of a second waits for the next beat.
;
; While the core is white, the missions bank also draws the star's beams
; (rem_beams), a fan of rays from each pole, before the star is drawn over
; their roots.
;
; The short-range chart draws its stars through SUN too. They are drawn at the
; size that they are given, with the fringe that SUN_body would give them, and
; they do not beat, so the chart is as it always is.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   K                   The radius of the sun
;
; ******************************************************************************

rem_sun:

        lda     #0                 ; Set A to the fringe for a radius of K, as
        ldx     K                  ; SUN_body does: a bit for each of 96, 40
        cpx     #96                ; and 16 that K reaches, so A is 7 for a
        rol     a                  ; radius of 96 or more, 3 for 40 to 95, 1
        cpx     #40                ; for 16 to 39 and 0 below that
        rol     a
        cpx     #16
        rol     a

        sta     sunl_cnt+1         ; Make it the operand of the fringe's AND in
                                   ; sun_loop_x16

        lda     QQ11               ; If this is not the space view, it is the
        bne     rems_go            ; short-range chart, so jump to rems_go to
                                   ; draw the star at its own size

        ldx     con_tick           ; Set X to the number of vertical blanks into
                                   ; this second, from the game clock

        cpx     rem_last           ; Compare it with the count when the star was
        stx     rem_last           ; last drawn, and keep it in rem_last for
        bcs     rems_cut           ; next time. If it is no less, the second has
                                   ; not turned since then, so there is no beat
                                   ; to sound, and we jump to rems_cut

        cpx     #4                 ; If the second turned four vertical blanks
        bcs     rems_cut           ; or more ago, the star has come into view
                                   ; after the beat, so jump to rems_cut to
                                   ; wait for the next one

        lda     #21                ; Have the missions bank sound the beat, a
        jsr     ext_call           ; low tock that is louder the larger the star
                                   ; is (rem_tock, which reads the radius in K)

rems_cut:

        lsr     K                  ; Set K = K / 4, the neutron star's radius
        lsr     K

        bne     :+                 ; If that leaves K at 0, set it to 1, so the
        inc     K                  ; star is always at least a point of light

:

        lda     con_tick           ; Set A to the number of vertical blanks into
                                   ; this second, from the game clock

        cmp     #REM_FLASH         ; If it is REM_FLASH or more, the flash after
        bcs     rems_core          ; the beat is over, so jump to rems_core to
                                   ; draw the faceted core at its own size

        lsr     a                  ; Set X = A / 4, the step of the flash: 0 for
        lsr     a                  ; the four vertical blanks from the beat, 1
        tax                        ; for the next four and 2 for the four after
                                   ; that

        lda     K                  ; Set A = K >> (X + 2), by shifting K right
        lsr     a                  ; twice and then X more times, so A is a
        lsr     a                  ; quarter of the radius on the first step,
                                   ; an eighth on the second and a sixteenth on
                                   ; the third

:       dex                        ; Decrement the count of shifts, and if it
        bmi     :+                 ; has gone past zero, we have finished, so
                                   ; jump to the next instruction with A shifted

        lsr     a                  ; Shift A right by one place and loop back to
        bra     :-                 ; the DEX for the next shift

:

        clc                        ; Set K = K + A, so the star swells by a
        adc     K                  ; quarter on the beat, then shrinks back
        sta     K                  ; through an eighth larger than its size and
                                   ; a sixteenth

        lda     con_tick           ; If this is the last step of the flash (the
        cmp     #REM_FLASH - 4     ; vertical blanks from REM_FLASH - 4), jump
        bcs     rems_core          ; to rems_core to draw the faceted core, so
                                   ; the star cools back to its blue

        lda     #22                ; Otherwise the core is white, so have the
        jsr     ext_call           ; missions bank draw the beams from the two
                                   ; poles (rem_beams), for the star to cover
                                   ; their roots

        ldx     #<rem_flash_span   ; Set (Y X) to rem_flash_span, which fills
        ldy     #>rem_flash_span   ; the core in the corona's lavender white

        bra     rems_k             ; Jump to rems_k to point the core's call at
                                   ; it

rems_core:

        ldx     #<rem_core_span    ; Set (Y X) to rem_core_span, which fills the
        ldy     #>rem_core_span    ; core with its faceted blue

rems_k:

        stx     sunr_k+1           ; Point the core's call of sun_span in
        sty     sunr_k+2           ; sun_row_x16 at the address in (Y X)

rems_go:

        jmp     SUN_body           ; Draw the sun, returning from the subroutine
                                   ; using a tail call

REM_FLASH = 12                     ; The length of the flash after the beat, in
                                   ; vertical blanks: three steps of four, 200
                                   ; ms

; ******************************************************************************
;
;       Name: rem_flash_span
;       Type: Subroutine
;   Category: Drawing suns
;    Summary: Fill a span of the neutron star's core with the flash of the beat
;
; ------------------------------------------------------------------------------
;
; On the first two steps of the flash after the beat, rem_sun points the core's
; call of sun_span in sun_row_x16 here, so the core is filled solid with the
; corona's lavender white.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X1                  The low byte of the x-coordinate of the left end
;
;   X1_HI               The high byte of the x-coordinate of the left end
;
;   X2                  The low byte of the x-coordinate of the right end
;
;   X2_HI               The high byte of the x-coordinate of the right end
;
;   sr_y                The row
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   As sun_span
;
; ******************************************************************************

rem_flash_span:

        lda     #(SUN_COR << 4) | SUN_COR ; Set A to the corona's colour in both
                                   ; nibbles

        jmp     sun_span           ; Fill the span with it, returning from the
                                   ; subroutine using a tail call

; sun_row_x16 - one sun row. In: X1..X2 (+ X1_HI/X2_HI) = the fringed
; span (edges_x16-clipped),
; Y = the row, Q = the clean half-width, YY(1 0) = the centre.
sun_row_x16:
        lda     QQ11
        beq     sunr_space
        jmp     hloin_x16          ; chart blobs keep their spectral gate
sunr_space:
        sty     sr_y
        ldx     draw_buf           ; dirty band: the next-frame clear must
        tya                        ;   cover every sun row
        cmp     dmin,x
        bcs     :+
        sta     dmin,x
:       cmp     dmax,x
        bcc     :+
        sta     dmax,x
:       lda     X1                 ; save the fringed 9-bit span (the
        sta     sr_fx1             ;   core edges_x16 overwrites X1..X2_HI)
        lda     X1_HI
        sta     sr_fh1
        lda     X2
        sta     sr_fx2
        lda     X2_HI
        sta     sr_fh2
        lda     Q
        jsr     edges_x16          ; core span from the clean half-width
        bcs     sunr_corona        ; core off-screen: all corona
        lda     X1                 ; SAME-SPAN SKIP: at close range most
        cmp     sr_fx1             ;   rows clamp BOTH spans to the full
        bne     sunr_two           ;   view width - one core fill, no
        lda     X1_HI              ;   corona bytes at all (the fringe is
        cmp     sr_fh1             ;   off-screen there); the compare is
        bne     sunr_two           ;   9-bit now
        lda     X2
        cmp     sr_fx2
        bne     sunr_two
        lda     X2_HI
        cmp     sr_fh2
        beq     sunr_core
sunr_two:
        lda     X1                 ; two overlapping fills: corona across
        sta     sr_cx1             ;   the whole fringed span, core over
        lda     X1_HI              ;   its middle - simpler than exact
        sta     sr_ch1             ;   stubs, and the overlap is pennies
        lda     X2                 ;   under the unrolled flush. Each
        sta     sr_cx2             ;   sun_span consumes the ninth bits
        lda     X2_HI              ;   (the leak rule), so both fills
        sta     sr_ch2             ;   restore all four bytes
        lda     sr_fx1
        sta     X1
        lda     sr_fh1
        sta     X1_HI
        lda     sr_fx2
        sta     X2
        lda     sr_fh2
        sta     X2_HI
        lda     #(SUN_COR << 4) | SUN_COR
sunr_c1:                           ; The corona, under the core (rem_arm points
                                   ; this call at rem_cor_span in the remnant)
        jsr     sun_span
        lda     sr_cx1
        sta     X1
        lda     sr_ch1
        sta     X1_HI
        lda     sr_cx2
        sta     X2
        lda     sr_ch2
        sta     X2_HI
sunr_core:
        lda     #(SUN_COL << 4) | SUN_COL
sunr_k:                            ; The core (rem_arm points this call at
                                   ; rem_core_span in the remnant)
        jsr     sun_span
        bra     sunr_done
sunr_corona:
        lda     sr_fx1
        sta     X1
        lda     sr_fh1
        sta     X1_HI
        lda     sr_fx2
        sta     X2
        lda     sr_fh2
        sta     X2_HI
        lda     #(SUN_COR << 4) | SUN_COR
sunr_c2:                           ; The corona alone, the core off-screen
                                   ; (rem_arm points this call at rem_cor_span
                                   ; in the remnant)
        jsr     sun_span
sunr_done:
        ldy     sr_y
        rts

; ******************************************************************************
;
;       Name: sun_span
;       Type: Subroutine
;   Category: Drawing suns
;    Summary: Fill a span of one row of the sun with one colour
;
; ------------------------------------------------------------------------------
;
; This routine fills the pixels from X1 to X2 on one row of the space view with
; one colour. sun_row_x16 calls it for each span of a row of the sun, which on
; most rows is the corona and then the core over the middle of it.
;
; The screen is a bitmap with four bits for each pixel, so a byte of screen
; memory holds two pixels, with the left pixel in the high nibble. The VERA
; has a cache of four bytes, and when its cache write is enabled, one write to
; the data port copies the cache into four bytes of screen memory, which is a
; group of eight pixels. A row starts on a 4-byte boundary, so the groups of a
; row are pixels 0 to 7, pixels 8 to 15, and so on.
;
; The byte that we write to the data port is a mask that chooses which of the
; group's eight nibbles are written. A clear bit writes the nibble from the
; cache, and a set bit keeps the nibble that is on the screen:
;
;   * Bit 2 * i + 1 is for the high nibble of byte i of the group, which is
;     pixel 2 * i of the group
;
;   * Bit 2 * i is for the low nibble of byte i of the group, which is pixel
;     2 * i + 1 of the group
;
; So we fill the span like this:
;
;   * Load all four bytes of the cache with the colour
;
;   * Write the group that holds the left end, with a mask that keeps the
;     pixels to the left of it
;
;   * Write each whole group between the two ends, with a mask of 0
;
;   * Write the group that holds the right end, with a mask that keeps the
;     pixels to the right of it
;
; When both ends are in the same group, we write that group once, with the two
; masks combined.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The colour, in both nibbles of the byte
;
;   X1                  The low byte of the x-coordinate of the left end
;
;   X1_HI               The high byte of the x-coordinate of the left end
;
;   X2                  The low byte of the x-coordinate of the right end
;
;   X2_HI               The high byte of the x-coordinate of the right end
;
;   sr_y                The row
;
; Both ends are on the screen, and the left end is at or to the left of the
; right end, which is how edges_x16 returns them.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   X1_HI               X1_HI is set to 0
;
;   X2_HI               X2_HI is set to 0
;
;   VERA_CTRL           VERA_CTRL is set to 0, and the cache write is disabled
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   sun_span_go         Fill the span from the cache as it stands: the neutron
;                       star's spans load the cache with a pattern of their own
;                       and join us here
;
; ******************************************************************************

sun_span:

        ldx     #CTRL_DCSEL6       ; Set DCSEL to 6, which puts the four bytes
        stx     VERA_CTRL          ; of the VERA's cache at VERA_FX_CACHE_L to
                                   ; VERA_FX_CACHE_U

        sta     VERA_FX_CACHE_L    ; Store the colour in all four bytes of the
        sta     VERA_FX_CACHE_M    ; cache, so the cache holds eight pixels of
        sta     VERA_FX_CACHE_H    ; the colour
        sta     VERA_FX_CACHE_U

sun_span_go:                       ; The remnant's spans (rem_cor_span and
                                   ; rem_core_span) load the cache with a
                                   ; pattern of their own and join us here, so
                                   ; the span is filled with the pattern

        ldx     #CTRL_DCSEL2       ; Set DCSEL to 2, which puts the FX control
        stx     VERA_CTRL          ; register at VERA_FX_CTRL

        ldx     #%01000000         ; Set bit 6 of the FX control register to
        stx     VERA_FX_CTRL       ; enable the cache write, so each write to
                                   ; VERA_DATA0 now writes a group of four bytes
                                   ; from the cache

        lda     X1_HI              ; Set A = (X1_HI X1) / 2, which is the byte
        lsr     a                  ; within the row that holds the left end. We
        lda     X1                 ; do this by shifting bit 0 of X1_HI into the
        ror     a                  ; C flag and rotating it into the top of X1

        and     #%11111100         ; Clear bits 0 and 1 to give the first byte
        sta     sr_g1              ; of the left end's group, and store it in
                                   ; sr_g1

        ldx     sr_y               ; Set X to the row

        clc                        ; Add view_xbyte, which is the byte within
        adc     view_xbyte         ; the row where the view starts. The result
                                   ; fits into one byte, so this leaves the C
                                   ; flag clear

        adc     rowtab_lo,x        ; Add the address of the start of the row,
        sta     VERA_ADDR_L        ; from the rowtab_lo and rowtab_hi tables,
        lda     rowtab_hi,x        ; and store the result in VERA_ADDR_L and
        adc     #0                 ; VERA_ADDR_M, so the VERA's address is the
        sta     VERA_ADDR_M        ; address of the left end's group

        lda     draw_buf           ; Set VERA_ADDR_H to the number of the screen
        ora     #ADDRH_INC4        ; buffer that we are drawing in, which is bit
        sta     VERA_ADDR_H        ; 16 of the address, with an increment of 4,
                                   ; so each write moves the address on to the
                                   ; next group

        lda     X1                 ; Set X to bits 0 to 2 of X1, which is the
        and     #7                 ; position of the left end within its group,
        tax                        ; in the range 0 to 7

        lda     X2_HI              ; Set A to the first byte of the right end's
        lsr     a                  ; group, in the same way as for the left end
        lda     X2
        ror     a
        and     #%11111100

        sec                        ; Subtract the first byte of the left end's
        sbc     sr_g1              ; group to give A = 4 * n, where n is the
                                   ; number of groups that the right end's group
                                   ; is after the left end's group

        beq     @one               ; If n is 0 then both ends are in the same
                                   ; group, so jump to @one to write it

        tay                        ; Store 4 * n in Y while we write the left
                                   ; end's group

        lda     sun_head,x         ; Write the left end's group with the mask
        sta     VERA_DATA0         ; from the sun_head table, which keeps the
                                   ; pixels to the left of the left end

        tya                        ; Set X = 2 * n, which is the offset of the
        lsr     a                  ; entry for n in the table of addresses at
        tax                        ; sunfl_tab

        lda     X2                 ; Set Y to bits 0 to 2 of X2, which is the
        and     #7                 ; position of the right end within its group,
        tay                        ; in the range 0 to 7

        jmp     (sunfl_tab-2,x)    ; Jump to the address in the entry for n.
                                   ; This is the point in the run of stores at
                                   ; sunfl_run that leaves n - 1 of them to do,
                                   ; which is one for each whole group between
                                   ; the two ends. X is 2 * n and the first
                                   ; entry in the table is for n = 1, so we
                                   ; subtract 2 from the table's address

@one:

        lda     X2                 ; Set Y to bits 0 to 2 of X2, which is the
        and     #7                 ; position of the right end within the group
        tay

        lda     sun_head,x         ; Set A to the mask that keeps the pixels to
        ora     sun_tail,y         ; the left of the left end and the pixels to
                                   ; the right of the right end

        jmp     sun_last           ; Jump to sun_last to write the group with
                                   ; this mask and return from the subroutine

sunfl_run:

.repeat 38

        stz     VERA_DATA0         ; Write a whole group with a mask of 0, which
                                   ; writes all eight pixels from the cache

.endrepeat

        lda     sun_tail,y         ; Set A to the mask from the sun_tail table,
                                   ; which keeps the pixels to the right of the
                                   ; right end

sun_last:

        sta     VERA_DATA0         ; Write the right end's group with the mask
                                   ; in A

        stz     VERA_FX_CTRL       ; Zero the FX control register to disable the
                                   ; cache write (DCSEL is still 2, so the
                                   ; register is at VERA_FX_CTRL)

        stz     VERA_CTRL          ; Set VERA_CTRL to 0, which is the value that
                                   ; the drawing routines leave it at

        stz     X1_HI              ; Zero the high bytes of the two ends, which
        stz     X2_HI              ; is how each drawing routine leaves them
                                   ; when it has drawn with them

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: sunfl_tab
;       Type: Variable
;   Category: Drawing suns
;    Summary: The addresses within the run of stores at sunfl_run
;
; ------------------------------------------------------------------------------
;
; The entry for n, for n = 1 to 39, is the address in the run of 38 stores at
; sunfl_run that leaves n - 1 stores to do. Each store is three bytes long, so
; this is the address of sunfl_run plus 3 * (39 - n). The entry for n = 1 is
; the address of the instruction that follows the last store.
;
; ******************************************************************************

sunfl_tab:

.repeat 39, i

        .addr   sunfl_run + 3 * (38 - i)   ; The entry for n = i + 1, which is
                                           ; the address that leaves i stores
                                           ; to do

.endrepeat

; ******************************************************************************
;
;       Name: sun_head
;       Type: Variable
;   Category: Drawing suns
;    Summary: The masks for the group that holds the left end of a span
;
; ------------------------------------------------------------------------------
;
; Entry p is the mask for a span whose left end is pixel p of its group. It has
; a set bit for each of pixels 0 to p - 1, so the write keeps them as they are
; on the screen and fills pixels p to 7.
;
; ******************************************************************************

sun_head:

        .byte   %00000000          ; Pixel 0: fill pixels 0 to 7
        .byte   %00000010          ; Pixel 1: keep pixel 0
        .byte   %00000011          ; Pixel 2: keep pixels 0 and 1
        .byte   %00001011          ; Pixel 3: keep pixels 0 to 2
        .byte   %00001111          ; Pixel 4: keep pixels 0 to 3
        .byte   %00101111          ; Pixel 5: keep pixels 0 to 4
        .byte   %00111111          ; Pixel 6: keep pixels 0 to 5
        .byte   %10111111          ; Pixel 7: keep pixels 0 to 6

; ******************************************************************************
;
;       Name: sun_tail
;       Type: Variable
;   Category: Drawing suns
;    Summary: The masks for the group that holds the right end of a span
;
; ------------------------------------------------------------------------------
;
; Entry q is the mask for a span whose right end is pixel q of its group. It
; has a set bit for each of pixels q + 1 to 7, so the write keeps them as they
; are on the screen and fills pixels 0 to q.
;
; ******************************************************************************

sun_tail:

        .byte   %11111101          ; Pixel 0: keep pixels 1 to 7
        .byte   %11111100          ; Pixel 1: keep pixels 2 to 7
        .byte   %11110100          ; Pixel 2: keep pixels 3 to 7
        .byte   %11110000          ; Pixel 3: keep pixels 4 to 7
        .byte   %11010000          ; Pixel 4: keep pixels 5 to 7
        .byte   %11000000          ; Pixel 5: keep pixels 6 and 7
        .byte   %01000000          ; Pixel 6: keep pixel 7
        .byte   %00000000          ; Pixel 7: fill pixels 0 to 7

; ******************************************************************************
;
;       Name: rem_core_span
;       Type: Subroutine
;   Category: Drawing suns
;    Summary: Fill a span of the neutron star's core with its faceted pattern
;
; ------------------------------------------------------------------------------
;
; In the remnant of the Supernova, rem_arm in the missions bank points the
; core's call of sun_span in sun_row_x16 here. The core is electric blue,
; flecked with the pale cyan and pale violet of the dust, like the facets of a
; sapphire.
;
; sun_span fills a span from the four bytes of the VERA's cache, which are a
; group of eight pixels, so the pattern of the flecks is a tile eight pixels
; wide. rem_facet holds eight rows of it, and each row of the screen takes the
; row of the tile that its number chooses, so the tile is fixed to the screen.
; On about one row in five, chosen at random each frame, the row takes another
; row of the tile instead, so its flecks jump, and the core glitters.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X1                  The low byte of the x-coordinate of the left end
;
;   X1_HI               The high byte of the x-coordinate of the left end
;
;   X2                  The low byte of the x-coordinate of the right end
;
;   X2_HI               The high byte of the x-coordinate of the right end
;
;   sr_y                The row
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   As sun_span
;
; ******************************************************************************

rem_core_span:

        jsr     DORND              ; Set A and X to random numbers

        cmp     #REM_GLINT         ; Set the C flag if A >= REM_GLINT, which it
                                   ; is on about four rows in five

        lda     sr_y               ; Set A to the row

        bcs     :+                 ; If the C flag is set, skip the next
                                   ; instruction, so the row takes its own row
                                   ; of the tile

        adc     #3                 ; This row glitters: add 3 to the row (the C
                                   ; flag is clear), so it takes the row of the
                                   ; tile three below its own

:

        and     #7                 ; Set X = 4 * (A mod 8), the offset in
        asl     a                  ; rem_tiles of the row of the tile
        asl     a
        tax

                                   ; Fall through into rem_fill to fill the
                                   ; span with that row of the tile

; ******************************************************************************
;
;       Name: rem_fill
;       Type: Subroutine
;   Category: Drawing suns
;    Summary: Fill a span of the neutron star with four bytes from rem_tiles
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The offset in rem_tiles of the four bytes
;
;   X1, X1_HI, X2, X2_HI, sr_y
;                       The span, as for sun_span
;
; ******************************************************************************

rem_fill:

        ldy     #CTRL_DCSEL6       ; Set DCSEL to 6, which puts the four bytes
        sty     VERA_CTRL          ; of the VERA's cache at VERA_FX_CACHE_L to
                                   ; VERA_FX_CACHE_U

        lda     rem_tiles,x        ; Copy the four bytes into the cache
        sta     VERA_FX_CACHE_L
        lda     rem_tiles+1,x
        sta     VERA_FX_CACHE_M
        lda     rem_tiles+2,x
        sta     VERA_FX_CACHE_H
        lda     rem_tiles+3,x
        sta     VERA_FX_CACHE_U

        jmp     sun_span_go        ; Jump into sun_span to fill the span from
                                   ; the cache, returning from the subroutine
                                   ; using a tail call

REM_GLINT = 52                     ; One row in about five (52 / 256) glitters

; ******************************************************************************
;
;       Name: rem_cor_span
;       Type: Subroutine
;   Category: Drawing suns
;    Summary: Fill a span of the neutron star's corona with random lace
;
; ------------------------------------------------------------------------------
;
; In the remnant of the Supernova, rem_arm points the corona's two calls of
; sun_span in sun_row_x16 here. Each row of the corona, on each frame, takes one
; of eight patterns of lace at random from rem_lace, four in the corona's
; lavender white and four in the far dust's pale violet, so the colour of a row
; is random too. About three pixels in four of a pattern are painted, and the
; rest show the backdrop. The ragged ends of the row, which the sun's own
; fringe makes afresh each frame, are untouched, so the corona burns as a sun's
; does.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X1                  The low byte of the x-coordinate of the left end
;
;   X1_HI               The high byte of the x-coordinate of the left end
;
;   X2                  The low byte of the x-coordinate of the right end
;
;   X2_HI               The high byte of the x-coordinate of the right end
;
;   sr_y                The row
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   As sun_span
;
; ******************************************************************************

rem_cor_span:

        jsr     DORND              ; Set A and X to random numbers

        and     #%00011100         ; Set X to the offset in rem_tiles of one of
        ora     #rem_lace-rem_tiles ; the eight patterns in rem_lace, chosen by
        tax                        ; bits 2 to 4 of A: 4 * (0 to 7), plus the
                                   ; offset of rem_lace

        bne     rem_fill           ; Jump to rem_fill to fill the span with the
                                   ; pattern, returning from the subroutine
                                   ; using a tail call (this BNE is effectively
                                   ; a JMP, as X is never zero)

; ******************************************************************************
;
;       Name: rem_facet
;       Type: Variable
;   Category: Drawing suns
;    Summary: The neutron star's core: a tile of eight rows of eight pixels
;
; ------------------------------------------------------------------------------
;
; Each row is the four bytes of the cache, with the left pixel of each pair in
; the high nibble. Nibble 9 is the core's electric blue, B the near dust's pale
; cyan and C the far dust's pale violet, all from the remnant's row of
; class_pal.
;
; ******************************************************************************

rem_tiles:

rem_facet:

        .byte   $99, $9B, $99, $99 ; Row 0: cyan at pixel 3
        .byte   $99, $99, $99, $C9 ; Row 1: violet at pixel 6
        .byte   $9C, $99, $99, $99 ; Row 2: violet at pixel 1
        .byte   $99, $99, $B9, $99 ; Row 3: cyan at pixel 4
        .byte   $99, $99, $99, $9B ; Row 4: cyan at pixel 7
        .byte   $99, $C9, $99, $99 ; Row 5: violet at pixel 2
        .byte   $B9, $99, $9C, $99 ; Row 6: cyan at pixel 0, violet at pixel 5
        .byte   $99, $99, $99, $99 ; Row 7: all blue

; ******************************************************************************
;
;       Name: rem_lace
;       Type: Variable
;   Category: Drawing suns
;    Summary: The neutron star's corona: eight patterns of lace, in two colours
;
; ------------------------------------------------------------------------------
;
; Each pattern is the four bytes of the cache. Each byte is both of its pixels
; in the colour, the left one only or the right one only, and nibble 0 is the
; backdrop. The first four patterns are the corona's lavender white (nibble A),
; the next four the far dust's pale violet (nibble C). rem_lace follows
; rem_facet, so both are in reach of one offset from rem_tiles.
;
; ******************************************************************************

rem_lace:

        .byte   $AA, $A0, $AA, $0A ; The corona's lavender white
        .byte   $0A, $AA, $A0, $AA
        .byte   $A0, $AA, $0A, $A0
        .byte   $AA, $0A, $AA, $AA

        .byte   $CC, $C0, $CC, $0C ; The far dust's pale violet
        .byte   $0C, $CC, $C0, $CC
        .byte   $C0, $CC, $0C, $C0
        .byte   $CC, $0C, $CC, $CC

; sun_loop_x16 - SUN parts 2+3 replaced (PLFL2 = this; see the banner
; comment above). Entry state from part 1: V/V+1 = height and half flag,
; K/K2/K3/CNT set, COL = RED. Exit: jmp PLF8 (the kept BBC tail).
PLFL2 = sun_loop_x16

sun_loop_x16:
        ldy     TGT                ; part 2's one live effect: start at the
                                   ;   sun's bottom on-screen row (its heap
                                   ;   walk is dead - the heap is zeroed)
        lda     V                  ; D = K^2 - V^2 (one square at entry;
        jsr     SQUA2              ;   (A P) = V * V)
        sta     sl_t+1
        lda     P
        sta     sl_t
        lda     K2
        sec
        sbc     sl_t
        sta     sl_d
        lda     K2+1
        sbc     sl_t+1
        sta     sl_d+1
        stz     sl_w               ; W = 0; the first widen burst below
        jsr     sun_widen          ;   climbs it to SQRT(K^2 - V^2)
sunl_row:
        sty     Y1                 ; the row, for the fill and chart hloin
        jsr     DORND              ; fringe: A = (rnd AND CNT) + W, clamped
sunl_cnt:                          ; In the remnant of the Supernova, rem_arm
                                   ; makes this an AND with an immediate, whose
                                   ; operand rem_sun sets to the fringe of the
                                   ; sun at its full size
        and     CNT
        clc
        adc     sl_w
        bcc     :+
        lda     #255
:       tax                       ; park the fringed half-width
        lda     sl_w               ; the clean width for the core span
        sta     Q
        lda     K3                 ; EDGES centre = the sun's centre
        sta     YY
        lda     K3+1
        sta     YY+1
        txa
        jsr     edges_x16          ; fringed span -> X1..X2 + the ninth
                                   ;   bits (C = off-screen)
        bcs     sunl_step
        jsr     sun_row_x16        ; corona + white-hot core
sunl_step:
        dey
        beq     sunl_exit          ; the top screen row is the border
        lda     V+1
        bne     sunl_top
        dec     V                  ; bottom half: V toward the centre
        bne     sunl_widen
        dec     V+1                ; V = 0: the centre row - switch halves
sunl_widen:
        lda     V                  ; D += 2V + 1 (V is the new height)
        stz     sl_t+1
        asl     a
        rol     sl_t+1
        clc
        adc     #1
        bcc     :+
        inc     sl_t+1
:       clc
        adc     sl_d
        sta     sl_d
        lda     sl_d+1
        adc     sl_t+1
        sta     sl_d+1
        jsr     sun_widen
        bra     sunl_rowj
sunl_top:
        ldx     V                  ; top half: V away from the centre
        inx
        stx     V
        cpx     K
        bcc     sunl_narrow
        beq     sunl_narrow
sunl_exit:
        jmp     PLF8               ; the kept BBC exit (CLC / SUNX / RTS)
sunl_rowj:
        jmp     sunl_row           ; near hop - the loop outgrew +/-128
sunl_narrow:
        txa                        ; D -= 2V - 1 (V is the new height)
        stz     sl_t+1
        asl     a
        rol     sl_t+1
        sec
        sbc     #1
        bcs     :+
        dec     sl_t+1
:       sta     sl_t
        lda     sl_d
        sec
        sbc     sl_t
        sta     sl_d
        lda     sl_d+1
        sbc     sl_t+1
        sta     sl_d+1
        bcs     sunl_rowj          ; no borrow: still on or inside the arc
sunl_fix:
        lda     sl_w               ; borrowed: narrow W until D >= 0 again
        beq     sunl_rowj          ;   (W floor - cannot happen before V>K)
        dec     a
        sta     sl_w
        stz     sl_t+1             ; D += 2W + 1 (W is the new width)
        asl     a
        rol     sl_t+1
        clc
        adc     #1
        bcc     :+
        inc     sl_t+1
:       clc
        adc     sl_d
        sta     sl_d
        lda     sl_d+1
        adc     sl_t+1
        sta     sl_d+1
        bcc     sunl_fix           ; no carry out: D still negative
        bra     sunl_rowj

; sun_widen - while D >= 2W + 1: D -= (2W + 1), W += 1. The widen burst
; (amortised O(K) across the disc; the entry call does the initial climb).
sun_widen:
        lda     sl_w               ; sl_t = 2W + 1
        stz     sl_t+1
        asl     a
        rol     sl_t+1
        clc
        adc     #1
        bcc     :+
        inc     sl_t+1
:       sta     sl_t
        lda     sl_d               ; trial: D - (2W + 1)
        sec
        sbc     sl_t
        tax                        ; park the low byte
        lda     sl_d+1
        sbc     sl_t+1
        bcc     @done              ; borrow: D < 2W + 1, the arc is tight
        sta     sl_d+1             ; commit
        stx     sl_d
        inc     sl_w
        bra     sun_widen
@done:  rts

; ---------------------------------------------------------------------------
; pix1_x16 / pixel2_x16 - the STARDUST entries. The chart PIXEL takes absolute
; (X = x, A = y); the dust entries do NOT: PIX1 first UPDATES the particle's y
; state - (A X) = (A P) + (S R) via the BBC's sign-magnitude ADDK, storing
; YY+1 and SYL,Y - and PIXEL2 decodes CENTRE-RELATIVE sign-magnitude offsets
; (X1 from the BBC's x=128, stretched by 5/4 to the 320 view's 160; Y1 from
; y=VIEW_YC, 92; positive = up) before plotting. The decode is the BBC
; instruction sequence, carry choreography included; the plot joins
; pixel_x16's absolute path (Y - the particle index - rides through
; preserved). One depth-shaded pixel per particle: the Master's two dust sizes
; are not used. PIX1 does NOT fall into PIXEL2 here: the BBC's fall-through
; draw is the EOR erase of the old position, a second dot in a cleared frame.
; ---------------------------------------------------------------------------
pix1_x16:
        jsr     ADDK               ; (A X) = (A P) + (S R)
        sta     YY+1
        txa
        sta     SYL,y
        rts                        ; and no draw. The BBC's PIX1 falls into
                                   ;   PIXEL2 and draws the particle at its OLD
                                   ;   (X1, Y1, ZZ), which under EOR is the
                                   ;   erase; STARS1, STARS2 and STARS6 then
                                   ;   draw the new position through PIXEL2
                                   ;   themselves. This port clears the frame,
                                   ;   so that first draw would be a second dot
                                   ;   a frame behind on the same radial
pixel2_x16:
        lda     ZZ                 ; z-depth shade: near dust in the star's
        cmp     #80                ;   colour, far dust dimmed - the Master's
        lda     #DUST_NEAR         ;   own two-size threshold (ZZ < 80 = near)
        bcc     @nr                ;   picks the shade
        lda     #DUST_FAR
@nr:    sta     col_force
        lda     X1                 ; x: sign-magnitude -> two's complement
        bpl     @px21
        eor     #%01111111
        clc
        adc     #1
@px21:  eor     #%10000000         ; + 128 = the BBC screen x
        sta     px_t
        lsr     a
        lsr     a                  ; x / 4
        clc
        adc     px_t               ; the 5/4 stretch: x * 5/4 fills the
        tax                        ;   320 view (128 -> 160, 255 -> 318;
        lda     #0                 ;   the sibling's math); bit 8 to the
        adc     #0                 ;   plotter's ninth-bit input
        sta     X1_HI
        lda     Y1
        and     #%01111111
        cmp     #VIEW_YC           ; |Y1| >= half the screen: off-screen
        bcs     @out
        lda     Y1
        bpl     @px22
        eor     #%01111111         ; negative: to two's complement (C is
        adc     #1                 ;   clear from the CMP fall-through)
@px22:  sta     px_t
        lda     #VIEW_YC+1         ; y = centre+1 - Y1' - (1 - C): up is +
        sbc     px_t               ;   (the BBC's carry choreography)
        jsr     pixel_x16          ; X = x, A = y, Y (particle) preserved
        stz     col_force          ; the dust force never outlives the call
        rts
@out:   stz     X1_HI              ; not consumed on this path (leak rule)
        stz     col_force
        rts

.segment "BSS"
sweep_phase: .res 1                ; scanner ping duty-cycle phase (step counter)
lcd_on:      .res 1                ; 1 = this screen's viewport is an LCD panel,
                                   ;   so the per-frame clear repaints the
                                   ;   stripe instead of clearing to black. A
                                   ;   LATCH set at the screen change, NOT a
                                   ;   QQ11 test: the title paints as view 13
                                   ;   then sets QQ11 = 0, and a live test
                                   ;   letterboxed the rotating ship
lcd_force:   .res 1                ; 1 = this rotating-ship screen IS a comms
                                   ;   panel (the briefing). Zeroed at BOOT,
                                   ;   not per screen - see sprite_init
banner_done: .res 1                ; 1 = this screen's banner block is blacked.
                                   ;   NLIN2 means "a full-width rule", NOT "a
                                   ;   banner": the chart draws a second at its
                                   ;   foot, and re-running the blackout there
                                   ;   wiped the chart. First rule only.
fill_y0:     .res 1                ; lcd_span_fill: first viewport row
fill_y1:     .res 1                ;   one past the last row
fill_pat:    .res 1                ;   the row's nibble pair ($88 lit, $00 black)
fill_eor:    .res 1                ;   EOR'd into fill_pat after each row
sweep_t:     .res 1                ; scanner_anim ping image-address low scratch
sweep_div:   .res 1                ; scanner_anim frame divider (slows the ping)
scn_imghi:   .res 1                ; scanner_anim ping image-address high scratch
sp_x:       .res 1
sp_y0:      .res 1
sp_y1:      .res 1
sp_col:     .res 1
sp_t:       .res 1
sp_t2:      .res 1
sp_t3:      .res 1
.segment "CODE"

; the tick governor's rate (frame_present): the one constant that was not
; debug scaffolding among the meter's
GOV_RATE = 20                      ; game ticks per second - the feel knob
                                   ;   (25 verdict: consistent, still quick)
                                   ;   (the BBC flew at ~8-12; 60 was 5-6x
                                   ;   the designed pace). 60/rate = 2 r 10:
GOV_BASE = 60 / GOV_RATE           ;   whole vblanks per tick
GOV_FRAC = 60 - (GOV_RATE * GOV_BASE) ; the fraction, spread by gov_rem

.if DEBUG
; ---------------------------------------------------------------------------
; fps_show - [debug] render fps_latch as two decimal digits in the top-left
;   L1 margin cells (columns 0-1, row 0 - OUTSIDE Elite's 256-wide text
;   window, which starts at column 4, so the game can never print here).
;   fps_latch = frames presented in the last 60-VBL wall-second (59.94 Hz
;   vsync, so the figure is true fps within 0.1%). Green (palette entry 2)
;   to mark it as diagnostic. L1 is unbuffered, so the readout persists
;   across flips and costs one 4-byte cell write per frame. Development
;   scaffolding, OFF by default: Ctrl-T toggles it (x16-input's
;   keynum_handler flips telem_on); switched off, the cells blank once.
; ---------------------------------------------------------------------------
FPS_ATTR = $02                     ; fg 2 = green (base palette), bg 0
EFF_ATTR = $03                     ; fg 3 = washed yellow: the effective-fps
                                   ;   (unquantized cost) readout, row 1

fps_show:
        bit     telem_on           ; Ctrl-T: bit 7 = the readout on
        bmi     @on
        lda     telem_shown        ; off: blank its four cells, once
        beq     @out
        stz     telem_shown
        stz     VERA_CTRL
        lda     #<VRAM_L1_MAP      ; row 0, columns 0-1
        sta     VERA_ADDR_L
        lda     #>VRAM_L1_MAP
        sta     VERA_ADDR_M
        lda     #ADDRH_INC1        ; +1 step, bit 16 = 0 (kept for row 1)
        sta     VERA_ADDR_H
        jsr     @blank2
        lda     #<(VRAM_L1_MAP + 128) ; row 1, columns 0-1
        sta     VERA_ADDR_L
        lda     #>(VRAM_L1_MAP + 128)
        sta     VERA_ADDR_M
@blank2:
        ldx     #2
@bl:    lda     #' '
        sta     VERA_DATA0
        stz     VERA_DATA0         ; attribute 0: nothing shows
        dex
        bne     @bl
@out:   rts
@on:    lda     #1
        sta     telem_shown
        stz     VERA_CTRL
        lda     #<VRAM_L1_MAP      ; cell (0,0) - the raw map origin
        sta     VERA_ADDR_L
        lda     #>VRAM_L1_MAP
        sta     VERA_ADDR_M
        lda     #ADDRH_INC1        ; +1 step, bit 16 = 0
        sta     VERA_ADDR_H
        lda     fps_latch          ; decimal split: tens by repeated subtract
        ldx     #'0'
@tens:  cmp     #10
        bcc     @ones
        sbc     #10                ; C is set: exact subtract
        inx
        bra     @tens
@ones:  pha                        ; A = ones digit value
        txa
        sta     VERA_DATA0         ; tens digit character
        lda     #FPS_ATTR
        sta     VERA_DATA0
        pla
        clc
        adc     #'0'
        sta     VERA_DATA0         ; ones digit character
        lda     #FPS_ATTR
        sta     VERA_DATA0
        ; --- [debug] effective fps: 31500 / (fc_vbl*525 + lap position) ---
        ; The lap starts at the vblank IRQ (line 480): position = SL - 480
        ; when still in the blank, else SL + 45. The division is repeated
        ; 16-bit subtraction - iterations equal the RESULT, so it costs
        ; least exactly when frames are slow.
        lda     fc_sl              ; 9-bit scanline
        sta     fc_lin
        lda     fc_sl8
        beq     :+
        lda     #1
:       sta     fc_lin+1
        lda     fc_lin+1           ; SL >= 480?
        beq     @low
        lda     fc_lin
        cmp     #<480
        bcc     @low
        sec                        ; in the flip's own blank: SL - 480
        lda     fc_lin
        sbc     #<480
        sta     fc_lin
        stz     fc_lin+1
        bra     @laps
@low:   clc                        ; scanned out of the blank: SL + 45
        lda     fc_lin
        adc     #45
        sta     fc_lin
        bcc     @laps
        inc     fc_lin+1
@laps:  ldx     fc_vbl             ; + 525 per whole vblank lap
        beq     @div
:       clc
        lda     fc_lin
        adc     #<525
        sta     fc_lin
        lda     fc_lin+1
        adc     #>525
        sta     fc_lin+1
        dex
        bne     :-
@div:   lda     fc_lin             ; guard: cost < 60 lines reads as 99
        ora     fc_lin+1
        beq     @cap
        ldx     #0                 ; eff = 31500 / cost, by subtraction
        lda     #<31500
        sta     fc_rem
        lda     #>31500
        sta     fc_rem+1
@dl:    sec
        lda     fc_rem
        sbc     fc_lin
        pha
        lda     fc_rem+1
        sbc     fc_lin+1
        bcc     @done
        sta     fc_rem+1
        pla
        sta     fc_rem
        inx
        cpx     #100
        bne     @dl
@cap:   ldx     #99
        bra     @show
@done:  pla
@show:  stz     VERA_CTRL          ; render on margin row 1, washed yellow
        lda     #<(VRAM_L1_MAP + 128)
        sta     VERA_ADDR_L
        lda     #>(VRAM_L1_MAP + 128)
        sta     VERA_ADDR_M
        lda     #ADDRH_INC1
        sta     VERA_ADDR_H
        txa
        ldx     #'0'
@etens: cmp     #10
        bcc     @eones
        sbc     #10
        inx
        bra     @etens
@eones: pha
        txa
        sta     VERA_DATA0
        lda     #EFF_ATTR
        sta     VERA_DATA0
        pla
        clc
        adc     #'0'
        sta     VERA_DATA0
        lda     #EFF_ATTR
        sta     VERA_DATA0
        rts
.endif

; ---------------------------------------------------------------------------
; box_x16 - BOX replacement (draw the border only, no clear) into the back buffer.
; ---------------------------------------------------------------------------
box_x16:
        rts                        ; the frame is sprites, always present

; ---------------------------------------------------------------------------
; frame_present - the once-per-frame manager. Present the just-drawn back
;   buffer at vblank, then prepare the next one (clear + border).
; ---------------------------------------------------------------------------
frame_present:
        stz     view_xbyte         ; only the animated space-like views run
                                   ;   the seam: the title (painted as view
                                   ;   13, QQ11 = 0 after) self-corrects its
                                   ;   bias here like the buffer pick does
.if DEBUG
        ; [debug] capture the frame's TRUE cost before the vblank wait: frtick =
        ; whole vblank laps since the last flip (the IRQ counts, the flip zeroes
        ; it - DL cannot serve: the IRQ stores it a CONSTANT 30, the faithful
        ; LINSCN behaviour, so waiting for DL to change hangs the moment a frame
        ; outlives one vblank) plus the raster position within the current lap.
        ; fps_show renders 31500/lines as the effective-fps figure on the
        ; margin's second row.
        lda     frtick
        sta     fc_vbl
        lda     VERA_SCANLINE
        sta     fc_sl
        lda     VERA_IEN
        and     #$40               ; scanline bit 8
        sta     fc_sl8
.endif
        ; THE TICK GOVERNOR: Elite has NO delta-time - every increment (roll,
        ; pitch, speed, timers) is a fixed amount PER ITERATION, tuned for the
        ; BBC's ~8-12 Hz flight loop. Presenting as fast as vsync allows would
        ; run the SIMULATION at the render rate: 5-6x the designed pace in empty
        ; space, then visibly slower at a heavy sun. So instead of waiting for
        ; the next vblank edge, wait until GOV_RATE's due share of vblanks has
        ; elapsed (frtick counts them; the fraction accumulator spreads
        ; non-divisor rates - 25 Hz = a 2,2,3 vblank cadence). Motion is then
        ; consistent by construction wherever the scene fits the budget, and
        ; degrades to the scene's honest rate where it does not (no debt is
        ; carried - a catch-up burst would be exactly the inconsistency this
        ; removes). Zero game-code change; GOV_RATE is the authenticity knob.
        lda     gov_rem            ; this frame's due vblanks: GOV_BASE,
        clc                        ;   +1 when the fraction rolls over
        adc     #GOV_FRAC
        cmp     #GOV_RATE
        bcc     :+
        sbc     #GOV_RATE          ; C set: exact
        sta     gov_rem
        lda     #GOV_BASE + 1
        bra     @due
:       sta     gov_rem
        lda     #GOV_BASE
@due:   cmp     frtick             ; already past due (a slow frame)?
        bcc     @late
        beq     @late
        sta     gov_due
@gov:   lda     frtick             ; idle until due - the wake always lands
        cmp     gov_due            ;   just after a vblank IRQ, so the flip
        bcc     @gov               ;   below stays inside the blank
        bra     frame_flip
@late:  stz     DL                 ; past due: align to the next edge (the
@lwait: lda     DL                 ;   original wait, verbatim - identical
        beq     @lwait             ;   to the pre-governor slow-frame path)
; frame_flip - the flip itself: present the buffer we drew into, swap, clear
;   the new back buffer. frame_present arrives here through the governor;
;   a set piece that wants every vblank (the hyperspace jump) waits for DL
;   itself and calls this directly - 60 fps, no governor.
frame_flip:
        lda     draw_buf           ; flip: present the buffer we drew into
        bne     @showB
        lda     #TILEBASE_A
        bra     @flip
@showB: lda     #TILEBASE_B
@flip:  sta     VERA_L0_TILEBASE
.if DEBUG
        inc     fps_accum          ; [debug] a frame just became visible
        jsr     fps_show           ; [debug] top-left margin FPS readout
.endif
        lda     draw_buf           ; swap: draw into the other buffer next
        eor     #1
        sta     draw_buf
        stz     frtick             ; restart the frame-cost clock
        jsr     fx_clear_view      ; prepare the new back buffer (the
        rts                        ;   viewport frame is sprites - nothing
                                   ;   to redraw)

; ---------------------------------------------------------------------------
; fx_clear_full / fx_clear_view - FX cache-write the back buffer to black.
;   fx_clear_full clears the WHOLE buffer (rows 0-239), used at the cold
;   prime so the dashboard band starts black; it also empties the buffer's
;   dirty pair (a fully cleared buffer has nothing to erase).
;   fx_clear_view is the per-frame clear, and clears only the DIRTY BAND:
;   the rows loinq_x16 drew into THIS buffer when it was last the draw
;   target (per-buffer min/max - double buffering means the content being
;   erased is two frames old). Full-width rows - the border columns hold
;   nothing now (the viewport frame is sprites, border_init).
;   ~170 cycles/row: the Cobra's ~100-row band costs ~17k vs the fixed 31k
;   full-view clear - the shave that fits the frame inside one vblank.
; ---------------------------------------------------------------------------
fx_clear_full:
        ldx     draw_buf
        lda     #$FF               ; empty this buffer's dirty pair
        sta     dmin,x
        stz     dmax,x
        stz     d_lo               ; start address = buffer base (row 0)
        stz     d_hi
        ldx     #240
        bra     fx_clear_band
fx_clear_view:
        ldx     draw_buf
        lda     dmax,x
        cmp     dmin,x
        bcs     @dirty
        rts                        ; empty band: nothing was drawn
@dirty: ldy     lcd_on             ; ON THE SCREENS the band is repainted as
        beq     @black             ;   LCD, not black - otherwise an animated
        jmp     lcd_clear_band     ;   non-space view punches a growing black
                                   ;   rectangle through the panel as its dirty
                                   ;   band widens. Space keeps the void.
@black: sec
        sbc     dmin,x
        inc     a
        pha                        ; row count = dmax - dmin + 1
        ldy     dmin,x
        lda     rowtab_lo,y        ; rowtab = y*160: the full-width row start
        sta     d_lo
        lda     rowtab_hi,y
        sta     d_hi
        lda     #$FF               ; reset the pair (this buffer is clean)
        sta     dmin,x
        stz     dmax,x
        plx                        ; X = row count
fx_clear_band:
        lda     #CTRL_DCSEL6
        sta     VERA_CTRL
        stz     VERA_FX_CACHE_L    ; 32-bit cache = 0 (black)
        stz     VERA_FX_CACHE_M
        stz     VERA_FX_CACHE_H
        stz     VERA_FX_CACHE_U
        lda     d_lo               ; ADDR = band start (bit16 = draw_buf)
        sta     VERA_ADDR_L
        lda     d_hi
        sta     VERA_ADDR_M
        lda     draw_buf
        ora     #ADDRH_INC4        ; +4 auto-increment
        sta     VERA_ADDR_H
        lda     #CTRL_DCSEL2
        sta     VERA_CTRL
        lda     #%01000000         ; FX_CTRL: cache-write enable
        sta     VERA_FX_CTRL
@row:   .repeat 40                 ; X rows x 40 flushes x 4 bytes (160 B/row)
        stz     VERA_DATA0
        .endrepeat
        dex
        bne     @row
        lda     #CTRL_DCSEL2       ; clear FX_CTRL, back to DCSEL0
        sta     VERA_CTRL
        stz     VERA_FX_CTRL
        stz     VERA_CTRL
        rts

; ---------------------------------------------------------------------------
; In BANK_SCREENS (src/x16-screens.asm): lcd_clear_band, brief_comms_x16,
; lcd_view_maybe / lcd_fill_view / lcd_span_fill, banner_black_x16. The names
; below are low-RAM trampolines: push the caller's bank, map BANK_SCREENS, run
; the body, pop. All are cold by call site (screen transitions, the lit-screen
; per-frame band repaint, seed seams) - flight never reaches them
; (fx_clear_view gates on lcd_on before its lcd_clear_band tail call).
; ---------------------------------------------------------------------------
lcd_clear_band:
        jsr     bank_call          ; the shared bracket (x16-bank): A, X, Y
        .word   lcd_clear_band_body;   survive, the bank stack nests
        .byte   BANK_SCREENS
brief_comms_x16:
        jsr     bank_call          ; the shared bracket (x16-bank): A, X, Y
        .word   brief_comms_body   ;   survive, the bank stack nests
        .byte   BANK_SCREENS
lcd_view_maybe:
        jsr     bank_call          ; the shared bracket (x16-bank): A, X, Y
        .word   lcd_view_maybe_body;   survive, the bank stack nests
        .byte   BANK_SCREENS
; menubox_x16 - JMTB token 11 ("draw box around title") re-pointed here (the
; seed's .word is patched): NLIN4 as ever - the banner and the view's own rule
; - then the raw full-width rule over it. The box users (the disc menu, the
; catalogue header) are narrow-latched screens whose biased view the line core
; cannot stretch, and the token draws its box BEFORE its text, so the chrome
; is up first by construction. Resident: JMTB dispatches with the TOKEN bank
; mapped, so the bracket nests scr_push inside DETOK's own.
menubox_x16:
        jsr     NLIN4
        pha
        phx
        jsr     scr_push
        plx
        pla
        lda     #19
        jsr     chart_rule_x16
        pha
        phx
        jsr     tok_pop
        plx
        pla
        rts

banner_black_x16:
        jsr     bank_call          ; the shared bracket (x16-bank): A, X, Y
        .word   banner_black_body  ;   survive, the bank stack nests
        .byte   BANK_SCREENS


; The boot's one-shot setup below (view_init, border_init and its attribute
; table) runs from x16-boot's boot_bank_run with BOOT_BANK mapped, so it lives
; in the boot bank, not low RAM.
.pushseg
.segment "BOOT"

; ---------------------------------------------------------------------------
; view_init - boot: the view bias and the 9-bit X high bytes (BSS and ZP are
;   power-on noise). The bias starts as the 256-wide window's +32. The line
;   core's palette slot and solid byte start as a pair here too, slot 0 with
;   byte 0: loinq_x16 keeps the byte for as long as the slot is the same. And
;   the low block's tables are copied to their places (see THE LOW BLOCK'S
;   TABLES): the row table and the slope tables are in this bank, which is
;   mapped while the boot runs, and the boot's copier, which runs at $0400,
;   has finished by the time the boot calls this. Each of the four is under
;   256 bytes, so one index does each copy.
; ---------------------------------------------------------------------------
view_init:
        lda     #VIEW_X_BYTE
        sta     view_xbyte
        stz     nar_force
        stz     X1_HI
        stz     X2_HI
        stz     lcol_lo            ; the line core's slot and solid byte as a
        stz     lcol_b             ;   pair: slot 0, byte 0
        ldx     #0                 ; copy slope_row and slope_tab from this
@slope: lda     __LOWSLOPE_LOAD__,x ;   bank to $0543
        sta     __LOWSLOPE_RUN__,x
        inx
        cpx     #<__LOWSLOPE_SIZE__
        bne     @slope
        ldx     #0                 ; copy rowtab_lo from this bank to $0600
@rowlo: lda     __LOWROWLO_LOAD__,x
        sta     __LOWROWLO_RUN__,x
        inx
        cpx     #<__LOWROWLO_SIZE__
        bne     @rowlo
        ldx     #0                 ; copy rowtab_hi from this bank to $0700
@rowhi: lda     __LOWROWHI_LOAD__,x
        sta     __LOWROWHI_RUN__,x
        inx
        cpx     #<__LOWROWHI_SIZE__
        bne     @rowhi

        ldx     #0                 ; Copy the sine and arctan tables from this
                                   ; bank to the low block at $06C0, starting
                                   ; with the first byte

@trig:

        lda     __LOWTRIG_LOAD__,x ; Copy byte X of the two tables from where
        sta     __LOWTRIG_RUN__,x  ; the boot bank holds it to its place in
                                   ; the low block

        inx                        ; Loop back until we have copied all 64
        cpx     #<__LOWTRIG_SIZE__ ; bytes
        bne     @trig

        rts                        ; Return from the subroutine

; ---------------------------------------------------------------------------
; border_init - THE VIEWPORT FRAME AS SPRITES (a bitmap border would have to
;   be redrawn every frame, and the sun would overdraw it, as it does on the
;   BBC). Eleven sprites (54-64) at z = 2 - above the L0 bitmap, below the L1
;   text - composite the frame for FREE at the SCREEN edges: five 64x8 across
;   the top, three 8x64 down each side (the last side pair overlaps at y = 120
;   so the run ends exactly at row 183, clear of the dashboard band). Sprites
;   16-25 and 65-70 are free. Runs once at boot, chained from sprite_init.
; ---------------------------------------------------------------------------
border_init:
        stz     pal_regime         ; boot default: flight regime until the
                                   ;   first ttx66 latches the truth (BSS is
                                   ;   not guaranteed zero)
        stz     VERA_CTRL          ; images first: ADDR0 +1 at the slot
        lda     #<VRAM_BORDER_IMG
        sta     VERA_ADDR_L
        lda     #>VRAM_BORDER_IMG
        sta     VERA_ADDR_M
        lda     #ADDRH_INC1
        sta     VERA_ADDR_H
        ldx     #64                ; horizontal 64x8: rows 0-1 = the frame
        lda     #BORDER_COL        ;   colour (64 bytes), rows 2-7 clear
:       sta     VERA_DATA0
        dex
        bne     :-
        ldx     #192
:       stz     VERA_DATA0
        dex
        bne     :-
        ldx     #64                ; vertical 8x64: each row = 2px frame +
:       lda     #BORDER_COL        ;   6px transparent
        sta     VERA_DATA0
        stz     VERA_DATA0
        stz     VERA_DATA0
        stz     VERA_DATA0
        dex
        bne     :-
        ; --- attributes: the frame family 54-64 streamed; the old 16-25
        ;     block zeroed (disabled) ---
        lda     #<(VRAM_SPR_ATTR + 54*8)
        sta     VERA_ADDR_L
        lda     #>(VRAM_SPR_ATTR + 54*8)
        sta     VERA_ADDR_M
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        ldx     #0
:       lda     border_attrs,x
        sta     VERA_DATA0
        inx
        cpx     #88
        bne     :-
        lda     #<(VRAM_SPR_ATTR + 16*8)
        sta     VERA_ADDR_L
        lda     #>(VRAM_SPR_ATTR + 16*8)
        sta     VERA_ADDR_M
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        ldx     #80
:       stz     VERA_DATA0
        dex
        bne     :-
        rts

BDR_H = VRAM_BORDER_IMG >> 5       ; horizontal image, address 12:5
BDR_V = (VRAM_BORDER_IMG + 256) >> 5

.macro BDRSPR img, px, py
        .byte   <(img), >(img)     ; 4bpp (bit 7 clear) | address 16:13
        .byte   <(px), >(px)
        .byte   <(py), >(py)
        .byte   $08                ; z = 2: over the bitmap, under the text
        .byte   ((img = BDR_H) * $30) | ((img = BDR_V) * $C0) | $03
                                   ; size bits | palette window 3 (bevel):
                                   ;   pixel 11 -> entry 59, the frame grey
                                   ;   bevel_init pokes there - immune to
                                   ;   the flight palette's dynamic slots
.endmacro

border_attrs:
        BDRSPR  BDR_H,   0, 0      ; the top edge, five 64x8 spans (54-58)
        BDRSPR  BDR_H,  64, 0
        BDRSPR  BDR_H, 128, 0
        BDRSPR  BDR_H, 192, 0
        BDRSPR  BDR_H, 256, 0
        BDRSPR  BDR_V,   0, 0      ; the left edge, px 0-1 (59-61)
        BDRSPR  BDR_V,   0, 64
        BDRSPR  BDR_V,   0, 120    ; overlaps to end exactly at row 183
        BDRSPR  BDR_V, 318, 0      ; the right edge, px 318-319 (62-64)
        BDRSPR  BDR_V, 318, 64
        BDRSPR  BDR_V, 318, 120
.popseg

; base_paint - blit the ARTIST'S dash background (DASHBASE.BIN, loaded into
; BANK_DASHBASE at boot) into the CURRENT draw_buf's dashboard rows (screen
; 184-239). The image is authored against palette WINDOW 15 - the raster-split
; band palette the line IRQ selects below the view/dash boundary - so its
; indices are meaningless under the view palette and correct under the swap.
; Called once per buffer at the cold prime (ttx66), after fx_clear_full; the
; per-frame view clear never touches rows 184+, so the band persists and
; self-heals at every transition.
DASHB_PTR = $02                    ; KERNAL ABI r0 - free scratch outside
                                   ;   KERNAL calls (the diskio precedent);
                                   ;   the blit's HiRAM source pointer
base_paint:
        lda     RAM_BANK           ; the master lives in BANK_DASHBASE (and
        pha                        ;   spills into the next bank: 8960 > 8 KB)
        lda     #BANK_DASHBASE
        sta     RAM_BANK
        lda     #<(184*BUF_STRIDE) ; dashboard row 0 = screen row 184; the
        sta     d_lo               ;   band is one contiguous $2300 run at the
        lda     #>(184*BUF_STRIDE) ;   tail of the buffer, so one address
        sta     d_hi               ;   setup covers the whole blit
        jsr     set_addr_inc1      ; ADDR0 = draw_buf : d_hi : d_lo, +1
        stz     DASHB_PTR
        lda     #$A0
        sta     DASHB_PTR+1
        ldx     #35                ; 35 pages x 256 = 8960 bytes = 56 rows
        ldy     #0
@cp:    lda     (DASHB_PTR),y
        sta     VERA_DATA0
        iny
        bne     @cp
        inc     DASHB_PTR+1
        lda     DASHB_PTR+1
        cmp     #$C0               ; off the top of the HiRAM window: the
        bne     @nw                ;   image continues in the next bank
        inc     RAM_BANK
        lda     #$A0
        sta     DASHB_PTR+1
@nw:    dex
        bne     @cp
        pla
        sta     RAM_BANK
        rts

; point ADDR0 at the back-buffer offset in d (increment +1 or 0).
set_addr_inc1:
        lda     #ADDRH_INC1
        bra     set_addr
set_addr_inc0:
        lda     #ADDRH_INC0
set_addr:
        ldy     d_lo
        sty     VERA_ADDR_L
        ldy     d_hi
        sty     VERA_ADDR_M
        ora     draw_buf           ; bit 16 = back buffer
        sta     VERA_ADDR_H
        rts

; advance the running offset (d_hi:d_lo) by one buffer row.
next_row:
        clc
        lda     d_lo
        adc     #BUF_STRIDE
        sta     d_lo
        lda     d_hi
        adc     #0
        sta     d_hi
        rts


; ---------------------------------------------------------------------------
; THE FRAME SEAM (F1, flight-recon): the present runs ONCE PER FRAME at the
; loop boundary, never inside LL9 - in flight LL9 is called once per visible
; ship (and for the planet), so the old 2.3c LL9-entry wrap would flip
; mid-frame. Two seams cover the two frame loops:
;
;   ll9_title_seam - the TITLE loop's single per-iteration LL9 call (a
;     scaffold patch rewrites that one JSR): present the previous frame,
;     then draw the ship into the cleared back buffer. Identical behaviour
;     to the old wrap, scoped to the one caller that wants it.
;
;   mloop_seam - the MAIN loop boundary (a scaffold patch rewrites MLOOP's
;     JSR DIALS): in a space view (QQ11 = 0) present the frame M% just
;     drew, then fall into DIALS as before. Non-space views take NO FLIP
;     (they draw live into the presented buffer) but DO get the dashboard
;     refresh, because the BBC keeps the panel live on every screen.
;
;     The original source proves that is deliberate. Immediately above
;     MLOOP's JSR DIALS (elite-source.asm:31196) sit two instructions that
;     Bell and Braben COMMENTED OUT:
;
;         ;LDA QQ11
;         ;BNE *+5
;
;     that is exactly the "skip DIALS unless this is a space view" gate,
;     switched off in the shipped game. So the dashboard updates on the
;     charts, the market, the status screen and while docked. MLOOP is at
;     31172 and the seam at 31199, and the docked loop rejoins at MLOOP, so
;     this path runs docked too. Gating the whole refresh on QQ11 = 0 would
;     bring back the skip that the authors removed, and the non-space screens
;     would show a dead plate: ttx66_x16 hides every dash sprite on a screen
;     change, and nothing would show them again.
; ---------------------------------------------------------------------------
ll9_title_seam:
        jsr     frame_present      ; the blips are sprites (x16-dash), so there
        jsr     dash_refresh       ;   is nothing of theirs to restore here.
                                   ;   The title screens carry the panel too -
                                   ;   the BBC title is drawn on the same screen
                                   ;   as the dashboard and shows it complete -
                                   ;   and this is the ONLY per-iteration seam
                                   ;   the title loop has, so without it
                                   ;   ttx66_x16's hides are never undone and
                                   ;   the Cobra / Cougar screens show a bare
                                   ;   plate
        jsr     title_rot_x16      ; the copyright row's rotating credit
                                   ;   (x16-title, clocked by the seed's MCNT)
        jmp     LL9

mloop_seam:
        jsr     hyp_count_x16      ; the hyperspace countdown's sound, once
                                   ;   an iteration (a cheap gate when idle)
        jsr     mus_seam           ; the docking music's cues -> ZSMKit play
                                   ;   / stop (main thread by the library's
                                   ;   rule; three loads when nothing changes)
trumb_jsr:
        bit     trumble_seam       ; The call of the Trumbles' mover, as it is
                                   ; while the hold has no Trumbles: BIT reads
                                   ; the byte at the operand and moves on in
                                   ; four cycles, with the blueprint bank
                                   ; still mapped. The mover is in the screens
                                   ; bank (trumble_seam is its bracket), so
                                   ; the call is made only while it has work:
                                   ; the missions bank's trumb_arm writes
                                   ; JSR's opcode here (OP_JSR) at each new
                                   ; game, load and purchase, and the mover
                                   ; then steps the canopy crawlers on the
                                   ; space view and hides them on any other or
                                   ; docked. The mover writes BIT's opcode back
                                   ; (OP_BIT) once the hold is empty and the
                                   ; last of them is hidden
        lda     QQ11
        bne     @dash              ; non-space views: no flip (they draw live
        jsr     lasli_flush_x16    ;   the deferred laser beams, LAST - over
        jsr     frame_present      ;   the sun
                                   ;   into the presented buffer), but the
                                   ;   dashboard still refreshes on EVERY view
@dash:  jmp     dash_refresh       ; EXPLICIT, not a fall-through: a routine
                                   ;   inserted between these two would break a
                                   ;   positional dependency with no warning

; ---------------------------------------------------------------------------
; THE LASER BEAMS DRAW LAST. The BBC drew them in main-loop part 3, before the
;   object loop, and on its EOR screen the order never mattered; under
;   clear-and-redraw the sun's fill, drawn later, would paint over them.
;   lasli_defer_x16 stands in for LASLI2's `LDA QQ11` gate: on the firing
;   frame it ARMS the draw and returns nonzero (BNE ARSR1 skips the body);
;   lasli_flush_x16, from mloop_seam just before the present, runs LASLI2 for
;   real with las_draw set, so the gate returns QQ11 and the beams land over
;   everything - as the nearest thing to the camera should. The random aim
;   point (LASX/LASY), heat and energy were already applied on the way in; the
;   per-blast colour seams still fire once per frame.
; ---------------------------------------------------------------------------
lasli_defer_x16:
        lda     las_draw
        bne     @real              ; the flush: the gate reads QQ11 as written
        inc     las_armed          ; the firing frame: arm, and skip the draw
        lda     #1
        rts
@real:  lda     QQ11
        rts

lasli_flush_x16:
        lda     las_armed
        beq     @r
        stz     las_armed
        inc     las_draw
        jsr     LASLI2
        stz     las_draw
@r:     rts

; ---------------------------------------------------------------------------
; death_mpct_x16 - the DEATH loop's frame seam. DEATH never crosses MLOOP: its
;   D1 / D2 loops call M_pct (the flight tick) DIRECTLY, so mloop_seam never
;   runs and the animated wreck + cargo spill would paint over themselves
;   every frame. Each lap here is MLOOP's own order: flight tick, then present
;   + dash refresh. Both of DEATH's JSR M_pct sites are scaffold-patched to
;   this seam.
; ---------------------------------------------------------------------------
death_mpct_x16:
        stz     scan_zoom          ; the death drops the scanner's 2x range:
                                   ;   the title after it opens at 1x, not
                                   ;   with a lit label and a doubled blip
        jsr     M_pct
        jsr     hyp_count_x16      ; (RES2 zeroed QQ22: a countdown's sound
                                   ;   is cancelled here, not droned through
                                   ;   the death)
        jsr     frame_present
        jmp     dash_refresh

; ---------------------------------------------------------------------------
; dash_refresh - one tick of the live dashboard, shared by both frame seams so
;   the panel behaves the same on the title screens, the docked screens, the
;   F-screens and in flight. Sprites only: nothing here touches either bitmap
;   buffer, so it is safe to call whether or not the caller flipped.
; ---------------------------------------------------------------------------
dash_refresh:
        jsr     snd_tty_mute       ; a loop tick ends the teletype chirp (the
                                   ;   print burst is over; terminal-sound s0)
        jsr     tw_erase           ; a loop tick = the print burst is over, so
                                   ;   no resting block on a screen we are only
                                   ;   READING (the charts never call RDKEY)
        lda     dash_pwr           ; the console unpowered (docked): the dark
        bne     dash_dark          ;   tick instead, below
        jsr     scanner_anim       ; animate the scanner dish (parked docked),
        jsr     dashbars_update    ;   refresh the segmented bar sprites from
                                   ;   the live shield / fuel / temperature
        jsr     bevel_show         ;   values, keep the metal bevel frame shown
        jsr     dashstatic_show    ;   and the static label layer
        jsr     mnemonic_show      ;   and the CT/AL/E/S indicators,
        jsr     mnemonic_update    ;   lit per the live temp / altitude / flags,
        jsr     missile_show       ;   the missile row (blocks set by MSBAR),
        jsr     COMPAS             ;   the compass dot (BBC DIALS -> COMPAS order;
                                   ;   its DOT calls reposition sprite 29),
        jmp     blip_frame         ;   and hide the radar blip slots SCAN did not
                                   ;   fill this frame (SCAN drew the live ones);
                                   ;   tail call

; ---------------------------------------------------------------------------
; THE UNPOWERED CONSOLE: the dials go down once the ship has settled in the
;   bay, right panel, left, then the scanner over two seconds, and strike back
;   on in the launch tube, left, right, then the scanner. dash_pwr (x16-dash)
;   is the latch: the console's power-down (pwr_off_body in x16-launch, run
;   from the hangar's settle and the BBC bay's present) raises it, BAY raises
;   it through bay_dock_x16 for a game that starts docked (a new or loaded
;   commander, the escape pod's arrival), and the strike drops it as the last
;   panel comes on. While it is up every dash_refresh tick takes this path:
;   the bars on their level-0 image (every segment dark), the lamps on their
;   dim frame, the missile row's icon over four empty slots, the scanner and
;   the compass hidden, the printed panel - labels, detents, the bevel - shown
;   as ever. Sprites only, as dash_refresh is; the plate underneath never
;   changes and the palette is not touched. It keys on the latch and not QQ12
;   because the title screens run with QQ12 set and stay lit, and because
;   DOENTRY's briefing screens come before BAY sets QQ12 - they would relight
;   the console between the bay and the status screen.
; ---------------------------------------------------------------------------
dash_dark:                         ; the unpowered tick (dash_refresh's)
        jsr     scanner_hide
        ldx     #0
        jsr     dashbars_dim       ; nine bars, every segment dark
        jsr     bevel_show
        jsr     dashstatic_show
        ldx     #0
        jsr     mnemonic_dim       ; six lamps on their dim frame
        jsr     missile_dim        ; the icon, four empty slots
        jsr     compass_hide
        jmp     blip_frame         ; tail call, as the lit tick's

; bay_dock_x16 - BAY's STA QQ12 (scaffold-patched): docked, and the console
;   unpowered with it. A = $FF on entry, the docked flag; A survives.
bay_dock_x16:
        sta     QQ12
        sta     dash_pwr
        stz     scan_zoom          ; and the scanner back to 1x range: the
                                   ;   zoom is a fight's aid, not a setting,
                                   ;   so a launch always opens at full range
        rts

; ---------------------------------------------------------------------------
; lsput_x16 - LSPUT replacement: the Master's draw-new-erase-old flicker-free
;   heap writer collapses to DRAW-ONLY - the back buffer is freshly cleared,
;   so there is nothing to erase and nothing to store. Draws (X1,Y1)-(X2,Y2)
;   and advances LSNUM by 4 so LL9 part 11's heap-capacity check (LSNUM >=
;   CNT) still limits the edge count. Clobbers A/X/Y like the BBC original.
; ---------------------------------------------------------------------------
lsput_x16:
        jsr     loinq_x16
        lda     LSNUM
        clc
        adc     #4
        sta     LSNUM
        rts

; ---------------------------------------------------------------------------
; hloin_x16 - HLOIN / HLOIN3 replacement: horizontal line (X1,Y1)-(X2,Y1) in
;   COL = a degenerate loinq_x16 with Y2 = Y1 (dy = 0 is the x-major run-slice
;   fast path). Y is preserved - the BBC YSAV contract (space-view callers
;   keep a counter there). The BBC HLOIN entry's orange stipple pick is
;   dropped (mode-2 sun/planet artifact); both entries draw in COL.
;   Differences from BBC: the right endpoint IS drawn (BBC stopped one pixel
;   short) - one pixel on a decorative rule.
; ---------------------------------------------------------------------------
hloin_x16:
        phy
        ; Spectral star gate (the sibling recipe): on a chart view, a RED or
        ; YELLOW horizontal line is a system marker (the F5 local chart draws
        ; its systems as tiny SUN blobs, and SUN opens with LDA #RED). Swap
        ; in the system's spectral class colour; every other chart line (the
        ; cyan range circle, rules) passes through untouched.
        lda     QQ11
        cmp     #$40               ; F4 long-range chart
        beq     @chart
        cmp     #$80               ; F5 short-range chart
        bne     @plain
@chart: lda     COL
        cmp     #%11110000         ; RED = SUN's F5 marker scanlines ONLY
        bne     @plain             ;   (the chart RULES are yellow lines and
                                   ;   must keep the frame grey - the gate
                                   ;   hijacked them into spectral colours)
        lda     QQ15+5             ; the seed hash: stable per system
        and     #$07
        tax
        lda     star_colour_tbl,x
        sta     col_override
@plain: lda     Y1
        sta     Y2
        lda     X1_HI              ; THE WIDE RULE SPLIT (the missing-rule
        bne     @one               ;   bug): a 2..317 title rule has |dx| =
        lda     X2_HI              ;   315, breaking loinq's byte-delta
        beq     @one               ;   contract ("a producer that can emit
        lda     X2                 ;   longer splits the line") - the wide
        pha                        ;   path derailed and no rule landed.
        lda     Y1                 ;   Split at 255/256: each side's delta
        pha                        ;   fits a byte and the seam is
        lda     #255               ;   invisible (loinq clobbers Y1, so the row
        sta     X2                 ;   is saved around the first half). Only an
        stz     X2_HI              ;   8-bit left end with a 9-bit right end
        jsr     loinq_x16          ;   splits.
        pla
        sta     Y1
        sta     Y2
        pla
        sta     X2
        lda     #1
        sta     X2_HI
        sta     X1_HI              ; the second half: 256..X2
        stz     X1
@one:   jsr     loinq_x16
        ply
        rts

; ---------------------------------------------------------------------------
; pixel_x16 - PIXEL / PIXEL2 / PIX1 replacement. Contract (BBC PIXEL): X =
;   x coordinate, A = y coordinate, Y preserved. Plots ONE pixel into the
;   draw_buf buffer (nibble RMW), dirty-band tracked. On the chart views
;   the colour is the system's SPECTRAL CLASS (star_colour_tbl[QQ15+5 & 7],
;   the sibling recipe - stable per system, uniform across the galaxy);
;   elsewhere the COL decode via col_map as the line core does. PIXEL2 and
;   PIX1 (the stardust dust-coordinate entries) alias here until the flight
;   stage brings their sign-magnitude semantics - unreachable until then,
;   and a visible wrong pixel beats an invisible missing one if that
;   assumption ever breaks.
; ---------------------------------------------------------------------------
pixel_x16:
        phy
        sta     px_y
        cmp     #VIEW_ROWS         ; defensive view guard (the loinq rule)
        bcc     @ok
        stz     X1_HI              ; consumed (the leak rule)
        ply
        rts
@ok:
        ; --- dirty band: a pixel widens it like a line endpoint ---
        phx
        ldx     draw_buf
        cmp     dmin,x
        bcs     @nmin
        sta     dmin,x
@nmin:  cmp     dmax,x
        bcc     @nmax
        sta     dmax,x
@nmax:  ; --- colour ---
        lda     col_force          ; dust / planet override (already a
        bne     @have              ;   palette index; 0 = no force)
        lda     QQ11
        cmp     #$40
        beq     @spec
        cmp     #$80
        beq     @spec
        ldx     #0
        lda     COL
        and     #$F0
        beq     @clo
        cmp     #$80               ; %1000ssss ship marker (shpcol_x16):
        beq     @mark              ;   the low nibble IS the palette slot
        ldx     #2
@clo:   lda     COL
        and     #$0F
        beq     @cdec
        inx
@cdec:  txa                        ; + the regime row (0 flight / 4 screens);
        ora     pal_regime         ;   X is scratch here - the caller's X is
        tax                        ;   restored by the plx below
        lda     col_map,x
        bra     @have
@mark:  lda     COL
        and     #$0F
        bra     @have
@spec:  lda     QQ15+5
        and     #$07
        tax
        lda     star_colour_tbl,x
@have:  sta     px_col
        plx                        ; X = the x coordinate again
        ; --- address: rowtab[y] + the 9-bit x / 2 + the view's byte bias,
        ;     increment 0 for the RMW ---
        stz     VERA_CTRL
        ldy     px_y
        lda     X1_HI              ; bit 8 from a 9-bit producer (0 else)
        lsr     a
        txa
        ror     a                  ; the byte column
        clc
        adc     view_xbyte         ; (under 256: C clear for the row add)
        adc     rowtab_lo,y
        sta     VERA_ADDR_L
        lda     rowtab_hi,y
        adc     #0
        sta     VERA_ADDR_M
        lda     draw_buf           ; increment 0 + the buffer's bit 16
        sta     VERA_ADDR_H
        ; --- single-nibble RMW ---
        txa
        and     #1
        bne     @lonib
        lda     VERA_DATA0         ; even x: the HIGH nibble is ours
        and     #$0F
        sta     px_t
        lda     px_col
        asl     a
        asl     a
        asl     a
        asl     a
        ora     px_t
        sta     VERA_DATA0
        bra     @skip
@lonib: lda     VERA_DATA0         ; odd x: the LOW nibble
        and     #$F0
        ora     px_col
        sta     VERA_DATA0
@skip:  stz     X1_HI              ; consumed (the leak rule)
        ply
        rts

; ---------------------------------------------------------------------------
; tt15_x16 - TT15 replacement: crosshairs at (QQ19, QQ19+1), arm QQ19+2.
;   TWO regimes by caller intent, discriminated by COL (TT103/TT105 set
;   GREEN before falling in; TT14 arrives in the chart's cyan, SIGHT at the
;   flight stage in its own colours):
;   - GREEN on a chart view = THE MOVABLE CURSOR -> VERA SPRITE 0. The
;     BBC's EOR draw/erase pairs collapse into idempotent repositioning (a
;     mover cannot un-draw itself on a frame that is cleared and redrawn).
;   - anything else = a STATIC mark -> two overwrite lines through the
;     line core (never erased, never needs to be).
; ---------------------------------------------------------------------------
CROSS_GREEN = %10101111            ; the BBC GREEN stripe byte TT103 sets

tt15_x16:
        ; the chart indent: BBC TT15 translates chart-space y to screen
        ; space (QQ19+5 = GCYT = 24 on the long-range chart, 0 elsewhere) -
        ; the circle path gets the same translation explicitly in TT14
        ldx     #0
        lda     QQ11
        cmp     #$40
        bne     @ind
        ldx     #24                ; GCYT
@ind:   stx     t15_ind
        lda     COL
        cmp     #CROSS_GREEN
        bne     @lines
        lda     QQ19+2             ; TT126's FIXED centre cross on the local
        cmp     #16                ;   chart is ALSO green but size 16 - only
        bcs     @lines             ;   the small (4 / 8) crosses are the
        lda     QQ11               ;   movable cursor
        cmp     #$40
        beq     @sprite
        cmp     #$80
        beq     @sprite
        bra     @lines
@sprite:
        ; position sprite 0 centred on the crosshair point: screen x =
        ; QQ19 + 32 (view centring) - 8 (half the 16px image), 9-bit
        stz     VERA_CTRL
        lda     #<(VRAM_SPR_ATTR + 2)
        sta     VERA_ADDR_L
        lda     #>(VRAM_SPR_ATTR + 2)
        sta     VERA_ADDR_M
        lda     #(ADDRH_INC1 | $01)  ; sprite attrs live above $10000
        sta     VERA_ADDR_H
        lda     QQ19
        clc
        adc     #25                ; +32 centring - 7 (the hotspot column)
        sta     VERA_DATA0         ; x low
        lda     #0
        adc     #0
        sta     VERA_DATA0         ; x high (the 9th bit)
        lda     QQ19+1
        clc
        adc     t15_ind            ; chart-space -> screen-space
        sec
        sbc     #7                 ; the hotspot row
        bcs     @yok
        lda     #0
@yok:   sta     VERA_DATA0         ; y low
        lda     #0
        sta     VERA_DATA0         ; y high
        lda     #$0C               ; z = 3: in front of both layers = shown
        sta     VERA_DATA0
        rts
@lines:
        ; static mark: horizontal arm then vertical arm, in the caller's COL
        lda     QQ19
        sec
        sbc     QQ19+2
        bcs     @x1ok
        lda     #0
@x1ok:  sta     X1
        lda     QQ19
        clc
        adc     QQ19+2
        bcc     @x2ok
        lda     #255
@x2ok:  sta     X2
        lda     QQ19+1
        clc
        adc     t15_ind
        sta     Y1
        sta     Y2
        jsr     loinq_x16
        lda     QQ19
        sta     X1
        sta     X2
        lda     QQ19+1
        clc
        adc     t15_ind
        sec
        sbc     QQ19+2
        bcs     @y1ok
        lda     #0
@y1ok:  sta     Y1
        lda     QQ19+1
        clc
        adc     t15_ind
        clc
        adc     QQ19+2
        cmp     #VIEW_ROWS
        bcc     @y2ok
        lda     #VIEW_ROWS-1
@y2ok:  sta     Y2
        jmp     loinq_x16

.pushseg
.segment "BOOT"                    ; boot-only, like view_init above

; ---------------------------------------------------------------------------
; sprite_init - upload the crosshair image and the static half of sprite
;   0's attributes; the sprite starts HIDDEN (z = 0) and tt15_x16 shows and
;   moves it. Global sprite enable is DC_VIDEO bit 6 (x16-text's
;   DC_VIDEO_L0L1). Call once at boot after vera_init.
; ---------------------------------------------------------------------------
sprite_init:
        jsr     snd_init           ; boot PSG silence + sound-engine zeros
        stz     lcd_force          ; BOOT-TIME zero: BSS is power-on noise here
                                   ;   and lcd_force cannot be cleared per
                                   ;   screen (BRIEF raises it before TT66
                                   ;   reaches ttx66_x16). Left to chance, the
                                   ;   noise reads as a briefing request and
                                   ;   hands the TITLE the comms panel.
        stz     VERA_CTRL          ; the cursor image is KERNAL-loaded into VRAM
                                   ;   (DASHSPR.BIN) at boot now, not uploaded
        lda     #<VRAM_SPR_ATTR    ; sprite 0 attributes
        sta     VERA_ADDR_L
        lda     #>VRAM_SPR_ATTR
        sta     VERA_ADDR_M
        lda     #(ADDRH_INC1 | $01)
        sta     VERA_ADDR_H
        lda     #<(VRAM_SPR_IMG >> 5)
        sta     VERA_DATA0         ; image address 12:5
        lda     #>(VRAM_SPR_IMG >> 5)
        sta     VERA_DATA0         ; 4bpp (bit 7 = 0) | address 16:13
        stz     VERA_DATA0         ; x low
        stz     VERA_DATA0         ; x high
        stz     VERA_DATA0         ; y low
        stz     VERA_DATA0         ; y high
        stz     VERA_DATA0         ; z = 0: HIDDEN
        lda     #$50               ; 16x16, palette offset 0
        sta     VERA_DATA0
        jmp     border_init        ; the viewport-frame sprites ride the
                                   ;   same boot bring-up
.popseg

; sprite_hide - z = 0 on sprite 0 (every screen change; tt15_x16 re-shows
; it when a chart draws its cursor).
sprite_hide:
        stz     VERA_CTRL
        lda     #<(VRAM_SPR_ATTR + 6)
        sta     VERA_ADDR_L
        lda     #>(VRAM_SPR_ATTR + 6)
        sta     VERA_ADDR_M
        lda     #$01               ; increment 0, bank 1
        sta     VERA_ADDR_H
        stz     VERA_DATA0
        rts

; ---------------------------------------------------------------------------
; loinq_x16 - the FX line core. It costs 9 cycles a pixel once its registers
;   are set. Draws (X1,Y1)-(X2,Y2), BBC view coordinates, colour COL (mode-1
;   byte -> col_map), into the draw_buf-selected buffer, +32px centring,
;   OVERWRITE.
;
;   The VERA FX line draw helper (FX_CTRL = 4-bit Mode + Addr1 Mode 1) walks
;   the Bresenham in hardware: ADDR1 carries the always-step (major axis),
;   ADDR0's increment field is borrowed as the sometimes-step (minor axis,
;   applied on slope-accumulator overflow), FX_X_INCR holds the slope as a
;   9-bit fraction. After the register program the whole line is one
;   sta VERA_DATA1 per pixel. The slope of a line whose major axis is under
;   SLOPE_MAJ pixels is read from slope_tab; a longer line's slope divide
;   runs on the FX multiplier (fx_slope below), and slope_tab holds the same
;   sum for its pairs. Exact endpoints are guaranteed (round-to-nearest
;   fraction keeps the cumulative error under half a pixel at every length).
;
;   Clip: YCENTRE 92 (one patch in the seed) makes the BBC's own clip bound
;   every producer to rows 0-183, so no clip math here. The entry guard is
;   DEFENSIVE only: a future clip regression must cost a missing line, not a
;   VRAM walk.
;
;   Clobbers A, X, Y (BBC LOINQ semantics; the kept .LOIN wrapper restores
;   Y). Leaves FX_CTRL and FX_MULT zero, VERA_CTRL at DCSEL0/ADDRSEL0.
; ---------------------------------------------------------------------------
FXC_LINE4  = %00000101             ; FX_CTRL: 4-bit Mode + Addr1 Mode 1 (line)
SLOPE_MAJ  = 20                    ; a major axis of 2 to SLOPE_MAJ - 1 has its
                                   ;   slopes in slope_tab: most lines of a
                                   ;   planet's circle and of a ship are this
                                   ;   short
FXC_MULTEN = %00010000             ; FX_MULT: Multiplier Enable

; ADDRx_H increment encodings (bit 16 = 0; the draw_buf bit is OR'd in for
; ADDR1): half-pixel nibble steps for the x direction, 160-byte row strides
; for the y direction (BBC y grows downward).
FXA_XPOS = %00000100               ; +0.5 (Nibble Increment)
FXA_XNEG = %00001100               ; -0.5 (Nibble Increment + DECR)
FXA_YPOS = %11010000               ; +160 (increment index 13)
FXA_YNEG = %11011000               ; -160 (index 13 + DECR)

loinq_x16:
        ; --- colour: forced (chart circles) / override (spectral) / decode.
        ;     Each way gives a palette slot in A. A ship's colour is a
        ;     %1000ssss marker (shpcol_x16), which is tested for first ---
        lda     col_force
        bne     @gotix
        lda     col_override
        beq     @ncov
        stz     col_override       ; consume-once
        bra     @gotix
@ncov:  lda     COL                ; A = the colour, a marker when it is
        cmp     #$80               ;   $80 to $8F
        bcc     @byte              ; under $80: a mode-1 colour byte
        cmp     #$90
        bcs     @byte              ; $90 or more: a mode-1 colour byte
        and     #$0F               ; a marker: the low nibble IS the palette
        bra     @gotix             ;   slot
@byte:  ldx     #0                 ; X = 2 when the byte's high nibble is set
        and     #$F0               ;   and 0 when it is clear
        beq     @lo
        ldx     #2
@lo:    lda     COL
        and     #$0F
        beq     @dec
        inx                        ; plus 1 when its low nibble is set
@dec:   txa                        ; + the regime row (0 flight / 4 screens)
        ora     pal_regime
        tax
        lda     col_map,x
@gotix: cmp     lcol_lo            ; the slot of the line before this one has
        beq     @colok             ;   its solid byte in lcol_b already, and
                                   ;   the lines of a ship or of the planet
                                   ;   are all of one slot
        sta     lcol_lo            ; a new slot: keep it, and make its solid
        asl     a                  ;   byte, the slot in both nibbles
        asl     a
        asl     a
        asl     a
        ora     lcol_lo
        sta     lcol_b
@colok:

        ; --- defensive view guard (see header) ---
        lda     Y1
        cmp     #VIEW_ROWS
        bcs     @bail0
        lda     Y2
        cmp     #VIEW_ROWS
        bcc     @ok
@bail0: stz     X1_HI              ; the 9-bit contract: the high bytes are
        stz     X2_HI              ;   consumed by every call (the leak rule)
        rts
@ok:
        ; --- the octant index (steep<<2 | sy<<1 | sx) is built in X, which
        ;     holds it until the address program reads the two increments
        ;     with it.
        ;
        ;     First the vertical delta, and with it the dirty-band tracking:
        ;     widen this buffer's min/max row pair so the per-frame clear
        ;     erases exactly what was drawn. The subtraction that gives the
        ;     delta also tells which end is the upper one, so the top row
        ;     is compared with the lowest row drawn so far and the bottom
        ;     row with the highest ---
        ldx     #0                 ; X = the octant index, 0 so far
        ldy     draw_buf           ; Y = the buffer, for its pair of rows
        sec
        lda     Y2
        sbc     Y1
        bcs     @down              ; Y2 >= Y1: the line runs down the screen
        eor     #$FF               ; the line runs upward: A = |dy| (C is
        adc     #1                 ;   clear on this path)
        sta     lady
        inx                        ; sy: the line runs upward, which is 2 in
        inx                        ;   the octant index
        lda     Y2                 ; Y2 is the line's top row
        cmp     dmin,y
        bcs     @upb
        sta     dmin,y             ; a new lowest row for this buffer
@upb:   lda     Y1                 ; and Y1 is its bottom row
        bra     @bot
@down:  sta     lady               ; A = |dy|
        lda     Y1                 ; Y1 is the line's top row
        cmp     dmin,y
        bcs     @dnb
        sta     dmin,y             ; a new lowest row for this buffer
@dnb:   lda     Y2                 ; and Y2 is its bottom row
@bot:   cmp     dmax,y
        bcc     @dx
        sta     dmax,y             ; a new highest row for this buffer

        ; --- the horizontal delta. X is 9-bit: X + X_HI * 256, bit 7 of X_HI =
        ;     off-screen. A line with both endpoints 8-bit (the common one)
        ;     takes the original delta; a 9-bit endpoint takes the wide one,
        ;     where |dx| must fit a byte (a producer that can emit longer splits
        ;     the line). Each way reaches @axes with |dx| in A ---
@dx:    lda     X1_HI
        ora     X2_HI
        beq     @dx8               ; both 8-bit: the fast delta
        bmi     @bail0             ; an endpoint flagged off-screen
        sec
        lda     X2
        sbc     X1
        sta     ladx
        lda     X2_HI
        sbc     X1_HI              ; 0: dx = ladx; $FF: dx = ladx - 256
        beq     @dxw
        cmp     #$FF
        bne     @bail0             ; |dx| >= 256
        lda     ladx
        beq     @bail0             ; dx = -256 exactly
        eor     #$FF
        inc     a                  ; A = |dx| = 256 - ladx
        sta     ladx
        inx                        ; sx: the line runs leftward
        bra     @axes
@dxw:   lda     ladx               ; the line runs rightward: A = |dx|
        bra     @axes
@dx8:   sec
        lda     X2
        sbc     X1
        bcs     @dxp
        eor     #$FF
        adc     #1                 ; C clear on this path: A = |dx|
        inx                        ; sx: the line runs leftward
@dxp:   sta     ladx

        ; --- the major and minor axis, from |dx| in A against |dy| ---
@axes:  cmp     lady
        bcc     @steep             ; |dx| < |dy|: y-major
        sta     lmaj               ; x-major (45 degrees too, slope 1.0): the
        lda     lady               ;   major axis is |dx| and the minor axis
        sta     lmin               ;   is |dy|, which stays in A
        bra     @slmin
@steep: sta     lmin               ; y-major: the minor axis is |dx|
        lda     lady
        sta     lmaj               ;   and the major axis is |dy|
        txa
        ora     #%00000100         ; steep: y-major
        tax

        ; --- slope -> lp1:lp0 = 9-bit fraction (before the address program:
        ;     fx_slope borrows ADDR0 for the multiplier result). A major
        ;     axis under SLOPE_MAJ reads the fraction from slope_tab; a
        ;     longer one takes the multiply ---
@slope: lda     lmin
@slmin: beq     @flat              ; axis line: fraction 0 (A = the minor
                                   ;   axis either way in)
        cmp     lmaj
        beq     @diag              ; 45 degrees: exactly 1.0 (integer bit)
        ldy     lmaj               ; Y = the major axis, 2 or more here
        cpy     #SLOPE_MAJ         ; a major axis of SLOPE_MAJ or more takes
        bcs     @long              ;   the multiply
        asl     a                  ; A = 2 * minor, under 2 * SLOPE_MAJ
        cmp     lmaj               ; C set when 2 * minor >= major, which is
                                   ;   when the fraction is 0.5 or more
        lda     #0                 ; A = bit 8 of the fraction, moved in from
        rol     a                  ;   C, which the shift leaves clear
        sta     lp1                ; lp1 = bit 8 of the fraction
        lda     slope_row-2,y      ; A = where this major axis's slopes start
                                   ;   in slope_tab
        adc     lmin               ; plus the minor axis (C is clear): Y is 1
        tay                        ;   more than the index of this pair's slope
        lda     slope_tab-1,y      ; A = bits 7:0 of the fraction
        sta     lp0                ; lp0 = bits 7:0 of the fraction
        bra     @addr              ; on to the address program
@long:  jsr     fx_slope           ; lp1:lp0 = the fraction, by the multiply
        bra     @addr
@flat:  stz     lp0
        stz     lp1
        bra     @addr
@diag:  stz     lp0
        lda     #%00000010         ; FX_X_INCR_H integer bit
        sta     lp1

        ; --- program the walk: ADDR1 = start pixel + always-step, ADDR0 =
        ;     sometimes-step, FX_X_INCR = slope, FX_CTRL = line mode ---
@addr:  lda     #$01               ; ADDRSEL=1 (DCSEL=0)
        sta     VERA_CTRL
        lda     X1_HI              ; the byte column = the 9-bit X >> 1,
        lsr     a                  ;   plus the view's byte bias (the
        lda     X1                 ;   256-wide screens' +16; the sum stays
        ror     a                  ;   under 256, so C is clear for the row)
        clc
        adc     view_xbyte
        ldy     Y1
        adc     rowtab_lo,y        ; rowtab = row * 160, no window offset
        sta     VERA_ADDR_L
        lda     rowtab_hi,y
        adc     #0
        sta     VERA_ADDR_M
        lda     X1                 ; the start nibble address (ADDR_H bit 1)
        and     #1                 ;   is bit 0 of X1
        asl     a
        ora     oct_a1,x           ; with the always-step of this octant
        ora     draw_buf           ; buffer B = VRAM bit 16
        sta     VERA_ADDR_H
        stz     VERA_CTRL          ; ADDRSEL=0
        lda     oct_a0,x           ; the sometimes-step of this octant
        sta     VERA_ADDR_H        ; ADDR0: only the increment field matters
        lda     #CTRL_DCSEL2
        sta     VERA_CTRL
        lda     #FXC_LINE4
        sta     VERA_FX_CTRL       ; line mode ON - and it MUST come before
                                   ;   the slope write: the XINC_H subpixel
                                   ;   auto-reset to 0.5 is GATED on Addr1
                                   ;   Mode already being line/polygon (the
                                   ;   docs' "as a side effect of in line
                                   ;   draw mode"; emulator video.c case
                                   ;   0x0d). Slope-then-mode never resets,
                                   ;   residue carries across lines, and a
                                   ;   near-flat line eventually takes an
                                   ;   extra minor step one row past its
                                   ;   endpoint - the stray-pixel bug
        lda     #CTRL_DCSEL3
        sta     VERA_CTRL
        lda     lp0
        sta     VERA_FX_XINC_L
        lda     lp1
        sta     VERA_FX_XINC_H     ; recentres the subpixel accumulator (the
                                   ;   mode gate above makes this true)

        ; --- the line: one write per pixel, VERA does the stepping ---
        lda     lcol_b
        ldx     lmaj
        inx                        ; count = major + 1 (255 wraps to 0 = 256)
@st:    sta     VERA_DATA1
        dex
        bne     @st

        lda     #CTRL_DCSEL2
        sta     VERA_CTRL
        stz     VERA_FX_CTRL       ; line mode OFF - normal writes restored
        stz     VERA_CTRL
@bail:  stz     X1_HI              ; consumed (the leak rule)
        stz     X2_HI
        rts

; ---------------------------------------------------------------------------
; fx_slope - frac9 = round(lmin * 512 / lmaj) via the FX hardware multiplier.
;   In: lmin (1..254) < lmaj (SLOPE_MAJ..255). Out: lp0 = fraction bits 7:0,
;   lp1 = bit 8 - the FX_X_INCR register pair values. Method: recip16[lmaj] =
;   round(65536 / lmaj) (RODATA, every entry positive), the
;   multiplier computes lmin * recip16 into 4 bytes of scratch VRAM, and
;   (product + 64) >> 7 is the rounded 9-bit fraction. Round-to-nearest
;   makes every endpoint exact: the accumulated slope error stays under
;   half a pixel for all lengths <= 256.
;   Leaves FX_MULT and FX_CTRL zero; clobbers A, Y and ADDR0 (the caller
;   programs ADDR0 after). One multiply, flat ~150 cycles - the software
;   fallback (8x16 shift-add) is one-routine surgery here if ever needed.
; ---------------------------------------------------------------------------
fx_slope:
        lda     #CTRL_DCSEL2
        sta     VERA_CTRL
        stz     VERA_FX_CTRL       ; Addr1 Mode 0 while multiplying
        lda     #FXC_MULTEN
        sta     VERA_FX_MULT
        lda     #CTRL_DCSEL6
        sta     VERA_CTRL
        lda     lmin
        sta     VERA_FX_CACHE_L    ; operand 1 = lmin (16-bit)
        stz     VERA_FX_CACHE_M
        ldy     lmaj
        lda     recip_lo-SLOPE_MAJ,y ; operand 2 = recip16[lmaj] (the tables
        sta     VERA_FX_CACHE_H      ;   start at the entry for SLOPE_MAJ)
        lda     recip_hi-SLOPE_MAJ,y
        sta     VERA_FX_CACHE_U
        lda     VERA_FX_ACCUM_RST  ; accumulator = 0
        lda     #CTRL_DCSEL2
        sta     VERA_CTRL
        lda     #%01000000         ; cache-write enable
        sta     VERA_FX_CTRL       ; product goes out via the cache-write path
        stz     VERA_CTRL          ; DCSEL0/ADDRSEL0: ADDR0 -> scratch
        lda     #<VRAM_FX_SCRATCH
        sta     VERA_ADDR_L
        lda     #>VRAM_FX_SCRATCH
        sta     VERA_ADDR_M
        stz     VERA_ADDR_H        ; increment 0 (the address must stay put)
        stz     VERA_DATA0         ; multiply + write the 32-bit product
        lda     #ADDRH_INC1
        sta     VERA_ADDR_H
        lda     VERA_DATA0         ; product byte 0
        clc
        adc     #64                ; round-to-nearest seed for the >> 7
        sta     lp0
        lda     VERA_DATA0         ; byte 1
        adc     #0
        sta     lp1
        lda     VERA_DATA0         ; byte 2 (0 or 1: the product is 17 bits)
        adc     #0
        sta     lp2
        asl     lp0                ; (product + 64) >> 7, via << 1 then >> 8
        lda     lp1
        rol     a
        sta     lp0                ; fraction bits 7:0
        lda     lp2
        rol     a
        sta     lp1                ; fraction bit 8
        lda     #CTRL_DCSEL2
        sta     VERA_CTRL
        stz     VERA_FX_MULT       ; multiplier off
        stz     VERA_FX_CTRL       ; cache-write off
        rts

.segment "RODATA"
; col_map - BBC mode-1 LOGICAL colour (0-3) -> palette index, PER REGIME:
; row 0 decodes against the FLIGHT table, row 1 (col_map_scr, +4) against the
; SCREENS table. The decode sites offset by pal_regime (0 flight / 4 screens)
; because raw QQ11 lies on the title: it paints as view 13 (screens palette)
; then sets QQ11 = 0, so only the latch knows which table is really loaded.
; The full 4-blocks-x-4 col_palette (per-view via a DOVDU19 shim) lands with
; the charts; until then these two rows cover both regimes.
col_map:
        .byte   0                  ; logical 0: black (never drawn)
        .byte   1                  ; logical 1: banner rules -> THEME_WHITE
                                   ;   (the design: one text colour in flight)
        .byte   1                  ; logical 2: white -> THEME_WHITE
        .byte   2                  ; logical 3: SHIP1 cyan (the wireframes)
col_map_scr:                       ; the screens regime: the pre-flight-palette
        .byte   0                  ;   decode (title/briefing ships)
        .byte   5                  ; logical 1: S_RULE bezel grey (NLIN banner
                                   ;   rules; classic BBC = 3)
        .byte   7                  ; logical 2: white
        .byte   6                  ; logical 3: cyan (the ship wireframes)

; shpcol_x16 - LL9's colour load (scaffold-patched: JSR here replaces LDA
; shpcol,X; the seed's STA COL stores the result). X = TYPE. Flight regime: A
; = a %1000ssss DIRECT-SLOT marker from ship_slot_tbl - the decode sites peel
; the low nibble straight to the palette index, skipping the nibble collapse
; ($8 is not a mode-2 high nibble, so no BBC colour byte can collide). Screens
; regime (title, briefing): A = the BBC shpcol byte verbatim, decoded via
; col_map_scr.
MK_SHIP1 = $82                     ; cyan - the blueprint majority
MK_SHIP2 = $83                     ; grey - rocks; the STATION shares the
                                   ;   slot, which stn_pal_refresh repaints
                                   ;   by GOVERNMENT inside the safe zone
MK_SHIP3 = $84                     ; yellow - missile
MK_SHIP4 = $85                     ; green - Thargoids

shpcol_x16:
        lda     pal_regime
        bne     @classic
        lda     ship_slot_tbl,x
        rts
@classic:
        lda     shpcol,x
        rts

ship_slot_tbl:
        .byte   0                  ;  0 unused
        .byte   MK_SHIP3           ;  1 Missile
        .byte   MK_SHIP2           ;  2 Coriolis space station - slot 3,
                                   ;    GOVERNMENT-shaded in the safe zone
                                   ;    (stn_pal_refresh; rocks own the slot
                                   ;    outside, and only there)
        .byte   MK_SHIP1           ;  3 Escape pod
        .byte   MK_SHIP1           ;  4 Alloy plate
        .byte   MK_SHIP1           ;  5 Cargo canister
        .byte   MK_SHIP2           ;  6 Boulder
        .byte   MK_SHIP2           ;  7 Asteroid
        .byte   MK_SHIP2           ;  8 Splinter
        .byte   MK_SHIP1           ;  9 Shuttle
        .byte   MK_SHIP1           ; 10 Transporter
        .byte   MK_SHIP1           ; 11 Cobra Mk III
        .byte   MK_SHIP1           ; 12 Python
        .byte   MK_SHIP1           ; 13 Boa
        .byte   MK_SHIP1           ; 14 Anaconda
        .byte   MK_SHIP2           ; 15 Rock hermit (asteroid)
        .byte   MK_SHIP1           ; 16 Viper
        .byte   MK_SHIP1           ; 17 Sidewinder
        .byte   MK_SHIP1           ; 18 Mamba
        .byte   MK_SHIP1           ; 19 Krait
        .byte   MK_SHIP1           ; 20 Adder
        .byte   MK_SHIP1           ; 21 Gecko
        .byte   MK_SHIP1           ; 22 Cobra Mk I
        .byte   MK_SHIP1           ; 23 Worm
        .byte   MK_SHIP1           ; 24 Cobra Mk III (pirate)
        .byte   MK_SHIP1           ; 25 Asp Mk II
        .byte   MK_SHIP1           ; 26 Python (pirate)
        .byte   MK_SHIP1           ; 27 Fer-de-lance
        .byte   MK_SHIP1           ; 28 Moray (its stripe folded to SHIP1)
        .byte   MK_SHIP4           ; 29 Thargoid
        .byte   MK_SHIP4           ; 30 Thargon
        .byte   MK_SHIP1           ; 31 Constrictor
        .byte   MK_SHIP1           ; 32 Cougar
        .byte   MK_SHIP1           ; 33 (unused on the BBC too)

; oct_a1 / oct_a0 - FX line helper increments per octant index (
; steep<<2 | sy<<1 | sx). oct_a1 = the always-step (major axis, ADDR1's
; increment); oct_a0 = the sometimes-step (minor axis, ADDR0's borrowed
; increment field). BBC y grows downward = +160.
oct_a1: .byte FXA_XPOS, FXA_XNEG, FXA_XPOS, FXA_XNEG
        .byte FXA_YPOS, FXA_YPOS, FXA_YNEG, FXA_YNEG
oct_a0: .byte FXA_YPOS, FXA_YPOS, FXA_YNEG, FXA_YNEG
        .byte FXA_XPOS, FXA_XNEG, FXA_XPOS, FXA_XNEG

; recip16[m] = round(65536 / m) - the slope divide's reciprocal (fx_slope:
; frac9 = (lmin * recip16[lmaj] + 64) >> 7). The tables hold the entries for
; a major axis of SLOPE_MAJ to 255, which are the ones fx_slope is called
; for, so it reads them at recip_lo - SLOPE_MAJ and recip_hi - SLOPE_MAJ.
recip_lo:
.repeat 256 - SLOPE_MAJ, i
        .byte <((65536 + (i + SLOPE_MAJ)/2) / (i + SLOPE_MAJ))
.endrepeat
recip_hi:
.repeat 256 - SLOPE_MAJ, i
        .byte >((65536 + (i + SLOPE_MAJ)/2) / (i + SLOPE_MAJ))
.endrepeat

; ---------------------------------------------------------------------------
; clip_x16 - LL145 / CLIP / CLIP2 replacement: clip the line (x1, y1)-(x2, y2)
;   to the 320 x 184 view. The BBC contract, widened:
;
;   In:  XX15(1 0) = x1 (signed 16-bit), XX15(3 2) = y1,
;        XX15(5 4) = x2, XX12(1 0) = y2.
;   Out: C clear = draw. X1 / Y1 / X2 / Y2 hold the low bytes (the XX15 slots
;        the BBC packed, same order as LL146) and X1_HI / X2_HI the ninth bits
;        (0 or 1) for the line core. XX13 = 0 if the (x2, y2) end needed no
;        clipping (BLINE's segment-join marker), else $FF. SWAP = 0 always:
;        this clip moves endpoints in place, so the two ends come back in the
;        order they arrived, which bline_x16 relies on. Y preserved (the BBC
;        contract); A, X clobbered. C set = the line misses the view (X1_HI /
;        X2_HI zeroed - the leak rule; XX13 = $FF).
;
;   Cohen-Sutherland against x in [0, 319], y in [0, 183] (the sibling's
;   V4b design; our frame is sprites over the bitmap, so no 1-px inset).
;   The endpoints are copied into a uniform block (x at clip_c,X, y at
;   clip_c+2,X for X = 0 / 4) so both index identically. The gradient is
;   the BBC's own 8-bit fixed-point idea: halve |dx|, |dy| until both fit
;   a byte, grad = 256 * minor / major (saturated at 255 on the exact
;   diagonal), then one multiply or divide per clipped endpoint.
;
;   Most lines arrive with both ends inside the view. The routine starts by
;   testing for that with the four coordinates where they are in XX15 and
;   XX12, and such a line is returned at once, packed as above. A line with
;   an end outside the view goes on to @full, which is the full clip.
; ---------------------------------------------------------------------------
clip_x16:

        lda     XX15+1             ; Set A to the high byte of x1, and if it is
        beq     @y1                ; 0, then x1 is in the range 0 to 255, which
                                   ; is inside the view, so jump to @y1 to check
                                   ; y1

        cmp     #1                 ; The view is 320 pixels wide, so x1 is also
        bne     @full              ; inside the view when its high byte is 1 and
                                   ; its low byte is less than 64. If the high
                                   ; byte is anything else, jump to @full for
                                   ; the full clip

        lda     XX15               ; If the low byte of x1 is 64 or more, then
        cmp     #64                ; x1 is 320 or more, which is past the right
        bcs     @full              ; edge, so jump to @full for the full clip

@y1:

        lda     XX15+3             ; If the high byte of y1 is non-zero, then y1
        bne     @full              ; is above or below the view, so jump to
                                   ; @full for the full clip

        lda     XX15+2             ; If the low byte of y1 is VIEW_ROWS or more,
        cmp     #VIEW_ROWS         ; then y1 is below the bottom row of the
        bcs     @full              ; view, so jump to @full for the full clip

        lda     XX15+5             ; The first end is inside the view, so now we
        beq     @y2                ; check the second end in the same way,
                                   ; starting with the high byte of x2: if it is
                                   ; 0, jump to @y2 to check y2

        cmp     #1                 ; If the high byte of x2 is anything other
        bne     @full              ; than 1, jump to @full for the full clip

        lda     XX15+4             ; If the low byte of x2 is 64 or more, then
        cmp     #64                ; x2 is 320 or more, so jump to @full for the
        bcs     @full              ; full clip

@y2:

        lda     XX12+1             ; If the high byte of y2 is non-zero, jump to
        bne     @full              ; @full for the full clip

        lda     XX12               ; If the low byte of y2 is VIEW_ROWS or more,
        cmp     #VIEW_ROWS         ; jump to @full for the full clip
        bcs     @full

        sta     XX15+3             ; Both ends are inside the view, so the whole
                                   ; line is, and we can return it as it is. A
                                   ; is the low byte of y2, so store it in
                                   ; XX15+3 as Y2. This is where the high byte
                                   ; of y1 was, which we have finished with

        lda     XX15+1             ; Set X1_HI to the high byte of x1, which is
        sta     X1_HI              ; 0 or 1, for the ninth bit of X1

        lda     XX15+2             ; Set Y1 to the low byte of y1, by copying it
        sta     XX15+1             ; from XX15+2 to XX15+1

        lda     XX15+4             ; Set X2 to the low byte of x2, by copying it
        sta     XX15+2             ; from XX15+4 to XX15+2

        lda     XX15+5             ; Set X2_HI to the high byte of x2, which is
        sta     X2_HI              ; 0 or 1, for the ninth bit of X2

        stz     XX13               ; Set XX13 = 0 to say that the second end of
                                   ; the line is where the caller put it, which
                                   ; is how BLINE knows that it can join the
                                   ; next segment to this one

        stz     SWAP               ; Set SWAP = 0, as the two ends are in the
                                   ; order in which they arrived

        clc                        ; Clear the C flag to say that the line is to
                                   ; be drawn

        rts                        ; Return from the subroutine, with X1 still
                                   ; in XX15 and Y as it was on entry

@full:
        phy
        stz     SWAP
        lda     #8                 ; the iteration cap (4 is the textbook
        sta     clip_iter          ;   bound; 8 is the defensive margin)
        lda     XX15               ; the uniform endpoint block
        sta     clip_c
        lda     XX15+1
        sta     clip_c+1
        lda     XX15+2
        sta     clip_c+2
        lda     XX15+3
        sta     clip_c+3
        lda     XX15+4
        sta     clip_c+4
        lda     XX15+5
        sta     clip_c+5
        lda     XX12
        sta     clip_c+6
        lda     XX12+1
        sta     clip_c+7
        ldx     #0
        jsr     clip_oc
        sta     clip_oc1
        ldx     #4
        jsr     clip_oc
        sta     clip_oc2
        sta     clip_oc2i          ; the initial state feeds XX13 at the end
        ; the trivial outcomes need no gradient (the BBC computed its
        ; gradient only when clipping was needed; so do we)
        lda     clip_oc1
        ora     clip_oc2
        beq     @accept
        lda     clip_oc1
        and     clip_oc2
        bne     @reject
        jsr     clip_grad_set
@loop:  lda     clip_oc1
        ora     clip_oc2
        beq     @accept
        lda     clip_oc1
        and     clip_oc2
        bne     @reject
        dec     clip_iter
        beq     @reject            ; defensive: force-reject, never hang
        bra     @disp              ; (accept / reject live here for branch
                                   ;   reach; the handlers JMP back)
@accept:
        lda     clip_oc2i          ; XX13: 0 = the (x2, y2) end untouched
        beq     :+                 ;   (BLINE joins segments on it)
        lda     #$FF
:       sta     XX13
        lda     clip_c+1           ; the ninth bits for the primitives
        sta     X1_HI
        lda     clip_c+5
        sta     X2_HI
        lda     clip_c             ; the LL146 repack: X1, Y1, X2, Y2
        sta     XX15
        lda     clip_c+2
        sta     XX15+1
        lda     clip_c+4
        sta     XX15+2
        lda     clip_c+6
        sta     XX15+3
        ply
        clc
        rts
@reject:
        lda     #$FF
        sta     XX13
        stz     X1_HI              ; nothing will consume them (leak rule)
        stz     X2_HI
        ply
        sec
        rts
@disp:  ldx     #0                 ; pick the off-screen endpoint
        lda     clip_oc1
        bne     @edge
        ldx     #4
        lda     clip_oc2
@edge:  lsr     a                  ; priority LEFT, RIGHT, TOP, BOTTOM
        bcs     @left
        lsr     a
        bcs     @right
        lsr     a
        bcs     @top
        jmp     @bottom            ; (the farthest handler)
@left:  ; --- LEFT: x' = 0; y moves by (0 - x) * dy/dx ---
        sec
        lda     #0
        sbc     clip_c,x           ; |delta_x| = -x (x < 0 here)
        sta     clip_dl
        lda     #0
        sbc     clip_c+1,x
        sta     clip_dh
        stz     clip_dsign         ; delta_x is positive
        jsr     clip_move_y
        stz     clip_c,x
        stz     clip_c+1,x
        jsr     clip_reoc
        jmp     @loop
@right: ; --- RIGHT: x' = 319; y moves by (319 - x) * dy/dx ---
        sec
        lda     clip_c,x
        sbc     #63                ; |delta_x| = x - 319 (x > 319 here)
        sta     clip_dl
        lda     clip_c+1,x
        sbc     #1
        sta     clip_dh
        lda     #$80
        sta     clip_dsign         ; delta_x is negative
        jsr     clip_move_y
        lda     #63                ; x' = 319
        sta     clip_c,x
        lda     #1
        sta     clip_c+1,x
        jsr     clip_reoc
        jmp     @loop
@top:   ; --- TOP: y' = 0; x moves by (0 - y) * dx/dy ---
        sec
        lda     #0
        sbc     clip_c+2,x         ; |delta_y| = -y (y < 0 here)
        sta     clip_dl
        lda     #0
        sbc     clip_c+3,x
        sta     clip_dh
        stz     clip_dsign         ; delta_y is positive
        jsr     clip_move_x
        stz     clip_c+2,x
        stz     clip_c+3,x
        jsr     clip_reoc
        jmp     @loop
@bottom:
        ; --- BOTTOM: y' = 183; x moves by (183 - y) * dx/dy ---
        sec
        lda     clip_c+2,x
        sbc     #VIEW_ROWS-1       ; |delta_y| = y - 183 (y > 183 here)
        sta     clip_dl
        lda     clip_c+3,x
        sbc     #0
        sta     clip_dh
        lda     #$80
        sta     clip_dsign         ; delta_y is negative
        jsr     clip_move_x
        lda     #VIEW_ROWS-1
        sta     clip_c+2,x
        stz     clip_c+3,x
        jsr     clip_reoc
        jmp     @loop

; clip_oc - the outcode of endpoint X (0 / 4) from clip_c: LEFT = 1
;   (x_hi bit 7: the BBC's off-left sign), RIGHT = 2 (x > 319), TOP = 4
;   (y_hi bit 7), BOTTOM = 8 (y > 183). A = outcode; X preserved.
clip_oc:
        stz     clip_t
        lda     clip_c+1,x         ; x_hi
        bmi     @lft
        beq     @ychk              ; 0..255: on-screen in x
        cmp     #2
        bcs     @rgt               ; >= 512: off-right
        lda     clip_c,x
        cmp     #64                ; x_hi = 1: on-screen up to 319
        bcc     @ychk
@rgt:   lda     #2
        bra     @xset
@lft:   lda     #1
@xset:  sta     clip_t
@ychk:  lda     clip_c+3,x         ; y_hi
        bmi     @top
        bne     @bot               ; positive nonzero: off the bottom
        lda     clip_c+2,x
        cmp     #VIEW_ROWS         ; y 0..183: on-screen
        bcc     @done
@bot:   lda     clip_t
        ora     #8
        bra     @set
@top:   lda     clip_t
        ora     #4
@set:   sta     clip_t
@done:  lda     clip_t
        rts

; clip_grad_set - the cached gradient (BBC LL115/LL116's idea): signed
;   dx / dy, the combined sign, magnitudes halved until both fit a byte,
;   grad = 256 * minor / major (255-saturated), steep = |dy| > |dx|.
clip_grad_set:
        sec
        lda     clip_c+4
        sbc     clip_c
        sta     clip_dxl
        lda     clip_c+5
        sbc     clip_c+1
        sta     clip_dxh
        sec
        lda     clip_c+6
        sbc     clip_c+2
        sta     clip_dyl
        lda     clip_c+7
        sbc     clip_c+3
        sta     clip_dyh
        eor     clip_dxh
        sta     clip_sign          ; bit 7 = sign(dx) XOR sign(dy)
        lda     clip_dxh           ; |dx|
        bpl     :+
        sec
        lda     #0
        sbc     clip_dxl
        sta     clip_dxl
        lda     #0
        sbc     clip_dxh
        sta     clip_dxh
:       lda     clip_dyh           ; |dy|
        bpl     :+
        sec
        lda     #0
        sbc     clip_dyl
        sta     clip_dyl
        lda     #0
        sbc     clip_dyh
        sta     clip_dyh
:       ; halve both until both magnitudes fit a byte (BBC-style: the
        ; precision loss is proportional, the ratio survives)
@hlv:   lda     clip_dxh
        ora     clip_dyh
        beq     @fit
        lsr     clip_dxh
        ror     clip_dxl
        lsr     clip_dyh
        ror     clip_dyl
        bra     @hlv
@fit:   stz     clip_steep
        lda     clip_dyl
        cmp     clip_dxl
        bcc     @sh                ; |dy| < |dx|: shallow
        beq     @sat               ; the exact diagonal: grad saturates
        lda     #$FF
        sta     clip_steep
        lda     clip_dxl           ; steep: minor = |dx|, major = |dy|
        ldy     clip_dyl
        bra     @dv
@sh:    lda     clip_dyl           ; shallow: minor = |dy|, major = |dx|
        ldy     clip_dxl
@dv:    sty     clip_t
        beq     @sat               ; degenerate (both zero): unreachable -
                                   ;   equal outcodes resolve trivially -
                                   ;   but saturate rather than divide by 0
        ; grad = 256 * minor / major, minor < major (8-bit restoring
        ; division, quotient bit per shift)
        ldy     #8
        stz     clip_grad
@dl:    asl     a
        bcs     @s1
        cmp     clip_t
        bcc     @s0
@s1:    sbc     clip_t             ; C = 1 on both entry paths
        sec
        bra     @rl
@s0:    clc
@rl:    rol     clip_grad
        dey
        bne     @dl
        rts
@sat:   lda     #$FF               ; the 45-degree line: 256 -> 255 (the
        sta     clip_grad          ;   sibling's option (a), sub-pixel)
        rts

; ******************************************************************************
;
;       Name: clip_m8
;       Type: Subroutine
;   Category: Drawing lines
;    Summary: Calculate (A clip_t2) = A * clip_grad
;
; ------------------------------------------------------------------------------
;
; This routine multiplies two unsigned 8-bit numbers with the table of quarter
; squares, in the way that mu11_x16 does (which has the full description of how
; the two lookups are addressed):
;
;   A * clip_grad = f(A + clip_grad) - f(clip_grad - A)
;
; where f(n) = INT(n^2 / 4). The index for the lookups is clip_grad - 1, which
; the caller passes in Y.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The number to multiply by the gradient, with the Z flag
;                       set according to it
;
;   Y                   clip_grad - 1, in the range 0 to 254
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The high byte of the result
;
;   clip_t2             The low byte of the result
;
;   X                   X is preserved
;
;   Y                   Y is preserved
;
; ******************************************************************************

clip_m8:

        beq     m8_zero            ; If A = 0 then the result is 0, so jump to
                                   ; m8_zero to return it

        sta     m8_sumlo+1         ; Store A as the low byte of the operands of
        sta     m8_sumhi+1         ; the two instructions that look up f(A +
                                   ; clip_grad), so they point to entry 256 + A
                                   ; of each table

        eor     #$FF               ; Set A = -A, by flipping its bits and adding
        inc     a                  ; 1. A is in the range 1 to 255 here, so the
                                   ; result is 256 - A

        sta     m8_diflo+1         ; Store 256 - A as the low byte of the
        sta     m8_difhi+1         ; operands of the two instructions that look
                                   ; up f(clip_grad - A), so they point to entry
                                   ; 256 - A of each table

        sec                        ; Set the C flag, ready for the subtraction

m8_sumlo:

        lda     qsq_lo+256,y       ; Set A to the low byte of f(A + clip_grad)

m8_diflo:

        sbc     qsq_lo,y           ; Subtract the low byte of f(clip_grad - A),
        sta     clip_t2            ; and store the result in clip_t2 as the low
                                   ; byte of the product

m8_sumhi:

        lda     qsq_hi+256,y       ; Set A to the high byte of f(A + clip_grad)

m8_difhi:

        sbc     qsq_hi,y           ; Subtract the high byte of f(clip_grad - A),
                                   ; with the borrow from the low bytes, which
                                   ; leaves the high byte of the product in A

        rts                        ; Return from the subroutine

m8_zero:

        stz     clip_t2            ; Set the low byte of the result to 0, to go
                                   ; with the high byte of 0 in A

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: clip_mul
;       Type: Subroutine
;   Category: Drawing lines
;    Summary: Calculate (clip_rh clip_rl) = (clip_dh clip_dl) * clip_grad / 256
;
; ------------------------------------------------------------------------------
;
; This routine scales a 16-bit distance by the line's gradient, which is a
; fraction of 256. The distance times the gradient is a 24-bit number, and the
; result is its top two bytes. We make it from two 8-bit products:
;
;   * clip_dl * clip_grad, whose high byte is the low byte of the result. Its
;     low byte is the part that the division by 256 drops.
;
;   * clip_dh * clip_grad, which is added one byte up, so its low byte is added
;     to the low byte of the result and its high byte is the high byte.
;
; The distance is under 256 for most lines, so clip_dh is 0 and the first
; product is the whole result.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   (clip_dh clip_dl)   The distance to scale
;
;   clip_grad           The gradient, as a fraction of 256
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   (clip_rh clip_rl)   The scaled distance
;
;   X                   X is preserved
;
; ******************************************************************************

clip_mul:

        ldy     clip_grad          ; Set Y to the gradient. If it is 0 then the
        beq     @zero              ; result is 0, so jump to @zero to return it

        dey                        ; Set Y = clip_grad - 1, which is the index
                                   ; that clip_m8 takes

        lda     clip_dl            ; Set (A clip_t2) = clip_dl * clip_grad
        jsr     clip_m8

        sta     clip_rl            ; Store the high byte of this product in
        stz     clip_rh            ; clip_rl as the low byte of the result, and
                                   ; set clip_rh = 0

        lda     clip_dh            ; If the high byte of the distance is 0 then
        beq     @done              ; the result is complete, so jump to @done to
                                   ; return it

        jsr     clip_m8            ; Set (A clip_t2) = clip_dh * clip_grad

        sta     clip_rh            ; Store the high byte of this product in
                                   ; clip_rh as the high byte of the result

        clc                        ; Add the low byte of this product to clip_rl
        lda     clip_rl
        adc     clip_t2
        sta     clip_rl

        bcc     @done              ; If the addition carried, increment clip_rh
        inc     clip_rh

@done:

        rts                        ; Return from the subroutine

@zero:

        stz     clip_rl            ; The gradient is 0, so set (clip_rh clip_rl)
        stz     clip_rh            ; = 0

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: clip_div
;       Type: Subroutine
;   Category: Drawing lines
;    Summary: Calculate (clip_rh clip_rl) = (clip_dh clip_dl) * 256 / clip_grad
;
; ------------------------------------------------------------------------------
;
; This routine divides a 16-bit distance by the line's gradient, which is a
; fraction of 256, so the number that we divide is the distance with a byte of
; 0 below it:
;
;   (clip_dh clip_dl 0) / clip_grad
;
; We do it as a long division, a byte of the number at a time:
;
;   * clip_dh / clip_grad would be a third byte on top of the result. The
;     result has two bytes, so when clip_dh is clip_grad or more, we return
;     $FFFF. Otherwise that byte is 0 and clip_dh is the remainder.
;
;   * (remainder clip_dl) / clip_grad is the high byte of the result. When
;     clip_dh is 0 and clip_dl is less than clip_grad, this byte is 0 as well
;     and clip_dl is the remainder.
;
;   * (remainder 0) / clip_grad is the low byte of the result.
;
; Each of these is an 8-bit division that takes the next byte a bit at a time:
; it shifts the bit into the remainder, and where the gradient then fits into
; the remainder, it subtracts the gradient and the bit of the result is 1.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   (clip_dh clip_dl)   The distance to divide
;
;   clip_grad           The gradient, as a fraction of 256
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   (clip_rh clip_rl)   The result, or $FFFF when the gradient is 0 or the
;                       result is 65536 or more
;
;   X                   X is preserved
;
; ******************************************************************************

clip_div:

        lda     clip_grad          ; If the gradient is 0, jump to @clamp to
        beq     @clamp             ; return $FFFF

        lda     clip_dh            ; Set A to the high byte of the distance. If
        cmp     clip_grad          ; it is clip_grad or more then the result is
        bcs     @clamp             ; 65536 or more, so jump to @clamp to return
                                   ; $FFFF

        tay                        ; Copy A to Y. If clip_dh is non-zero, jump
        bne     @high              ; to @high with it in A as the remainder so
                                   ; far

        lda     clip_dl            ; clip_dh is 0, so Y is 0. Set A = clip_dl,
        cmp     clip_grad          ; and if it is less than clip_grad then the
        bcc     @low               ; high byte of the result is 0 and clip_dl is
                                   ; the remainder, so jump to @low with that
                                   ; byte in Y and the remainder in A

        tya                        ; Set A = 0, which is the remainder so far

@high:

        ldy     #8                 ; Set a counter in Y for the eight bits of
                                   ; clip_dl

@hloop:

        asl     clip_dl            ; Shift the next bit of clip_dl into the
        rol     a                  ; remainder in A, which leaves bit 0 of
                                   ; clip_dl clear for a bit of the result. The
                                   ; C flag is now the ninth bit of the
                                   ; remainder

        bcs     @hsub              ; If the ninth bit is set then the remainder
                                   ; is 256 or more and the gradient fits into
                                   ; it, so jump to @hsub

        cmp     clip_grad          ; If the remainder is less than the gradient
        bcc     @hnext             ; then this bit of the result is 0, so jump
                                   ; to @hnext

@hsub:

        sbc     clip_grad          ; Subtract the gradient from the remainder.
                                   ; The C flag is set on both ways into this
                                   ; instruction

        inc     clip_dl            ; Set bit 0 of clip_dl, as this bit of the
                                   ; result is 1

@hnext:

        dey                        ; Loop back for the next bit until all eight
        bne     @hloop             ; are done

        ldy     clip_dl            ; clip_dl now holds the high byte of the
                                   ; result, so set Y to it

@low:

        sty     clip_rh            ; Store the high byte of the result in
                                   ; clip_rh

        ldy     #1                 ; Set clip_rl = 1. The bits of the low byte
        sty     clip_rl            ; are rotated into clip_rl from the right,
                                   ; and this 1 comes out at the left after the
                                   ; eighth of them

@lloop:

        asl     a                  ; The last byte of the number is 0, so shift
                                   ; a 0 into the remainder in A. The C flag is
                                   ; now the ninth bit of the remainder

        bcs     @lsub              ; If the ninth bit is set then the gradient
                                   ; fits into the remainder, so jump to @lsub

        cmp     clip_grad          ; If the remainder is less than the gradient
        bcc     @lnext             ; then this bit of the result is 0, so jump
                                   ; to @lnext with the C flag clear

@lsub:

        sbc     clip_grad          ; Subtract the gradient from the remainder,
        sec                        ; and set the C flag, as this bit of the
                                   ; result is 1

@lnext:

        rol     clip_rl            ; Rotate the bit of the result into clip_rl.
        bcc     @lloop             ; The bit that comes out is 0 until the 1
                                   ; that we started with reaches the left, so
                                   ; loop back for the next bit until it does

        rts                        ; Return from the subroutine

@clamp:

        lda     #$FF               ; Set (clip_rh clip_rl) = $FFFF
        sta     clip_rl
        sta     clip_rh

        rts                        ; Return from the subroutine

; clip_move_y / clip_move_x - move the OTHER axis of endpoint X by the
;   known delta (|delta| in clip_dl/dh, its sign in clip_dsign): the move
;   is |delta| scaled by the cached ratio, signed by dsign XOR clip_sign.
clip_move_y:
        lda     clip_steep
        bne     @dv
        jsr     clip_mul           ; shallow: |dy'| = |dx'| * grad / 256
        bra     @ap
@dv:    jsr     clip_div           ; steep: |dy'| = |dx'| * 256 / grad
@ap:    lda     clip_dsign
        eor     clip_sign
        bmi     @sub
        clc
        lda     clip_c+2,x
        adc     clip_rl
        sta     clip_c+2,x
        lda     clip_c+3,x
        adc     clip_rh
        sta     clip_c+3,x
        rts
@sub:   sec
        lda     clip_c+2,x
        sbc     clip_rl
        sta     clip_c+2,x
        lda     clip_c+3,x
        sbc     clip_rh
        sta     clip_c+3,x
        rts
clip_move_x:
        lda     clip_steep
        bne     @ml
        jsr     clip_div           ; shallow: |dx'| = |dy'| * 256 / grad
        bra     @ap
@ml:    jsr     clip_mul           ; steep: |dx'| = |dy'| * grad / 256
@ap:    lda     clip_dsign
        eor     clip_sign
        bmi     @sub
        clc
        lda     clip_c,x
        adc     clip_rl
        sta     clip_c,x
        lda     clip_c+1,x
        adc     clip_rh
        sta     clip_c+1,x
        rts
@sub:   sec
        lda     clip_c,x
        sbc     clip_rl
        sta     clip_c,x
        lda     clip_c+1,x
        sbc     clip_rh
        sta     clip_c+1,x
        rts

; clip_reoc - refresh the outcode of the endpoint just moved (X = 0 / 4).
clip_reoc:
        jsr     clip_oc
        cpx     #0
        bne     :+
        sta     clip_oc1
        rts
:       sta     clip_oc2
        rts

; ---------------------------------------------------------------------------
; edges_x16 - EDGES widened: the sun row span, centre YY(1 0) +/- A, clamped
;   to the 320 view. C clear = X1 / X1_HI / X2 / X2_HI set (sun_span consumes
;   them); C set = the whole span is off-screen (the ninth bits zeroed - the
;   leak rule). The BBC's LSO,Y bookkeeping is dropped: the sun's erase heap
;   is dead under clear-and-redraw. The seed's EDGES (and its only other
;   caller, HLOIN2) is not called.
;
;   The routine sits here, ahead of bline_x16, so that the whole of it is
;   in one page of memory: the sun calls it for every row that it fills.
; ---------------------------------------------------------------------------
edges_x16:
        sta     ed_t
        clc                        ; X2 = YY + A, the right end
        adc     YY
        sta     X2
        lda     YY+1
        adc     #0
        sta     X2_HI
        bmi     @off               ; negative: the whole span is off-left
        beq     @x2ok              ; 0..255
        cmp     #1
        bne     @cap2              ; >= 512: cap to the right edge
        lda     X2
        cmp     #64
        bcc     @x2ok              ; 256..319
@cap2:  lda     #63                ; x = 319
        sta     X2
        lda     #1
        sta     X2_HI
@x2ok:  sec                        ; X1 = YY - A, the left end
        lda     YY
        sbc     ed_t
        sta     X1
        lda     YY+1
        sbc     #0
        sta     X1_HI
        bmi     @cap1              ; negative: clamp to 0
        beq     @x1ok              ; 0..255
        cmp     #1
        bne     @off               ; >= 512: off-right entirely
        lda     X1
        cmp     #64
        bcc     @x1ok              ; 256..319
        bra     @off               ; the left end is past 319
@cap1:  stz     X1
        stz     X1_HI
@x1ok:  clc
        rts
@off:   stz     X1_HI              ; the leak rule
        stz     X2_HI
        sec
        rts

; ******************************************************************************
;
;       Name: bline_x16
;       Type: Subroutine
;   Category: Drawing circles
;    Summary: Draw a segment of a circle or an ellipse, from the last point to
;             a new one, and add it to the ball line heap
;
; ------------------------------------------------------------------------------
;
; This is the game's BLINE routine with a test against the view at its front. A
; circle or an ellipse is drawn as a run of straight segments. Its caller
; (CIRCLE2 for a circle, PLS22 for an ellipse) works out one point at a time
; and calls this routine with it. We draw the segment from the point of the
; last call to the new point, and the new point becomes the last one.
;
; The original passes every segment to the clipper. Here we first sort the new
; point by where it is against the 320 by 184 view, into an outcode with a bit
; for each side of the view that the point is beyond:
;
;   * Bit 0 is set when the point is to the left of the view
;
;   * Bit 1 is set when the point is to the right of the view
;
;   * Bit 2 is set when the point is above the view
;
;   * Bit 3 is set when the point is below the view
;
; These are the clipper's own outcodes, so a point in the view has an outcode
; of 0. We keep the outcode of the last point in bl_oc, so each point is sorted
; once, and the two outcodes give us three kinds of segment:
;
;   * Both outcodes are 0, so the whole segment is in the view. We set up the
;     line's coordinates from the two points and draw it, which is what the
;     clipper returns for such a segment.
;
;   * The two outcodes have a set bit in common, so both ends are beyond the
;     same side of the view and the segment is outside it. We set what the
;     clipper sets when it turns such a segment away, and draw nothing.
;
;   * Any other segment crosses an edge of the view or passes a corner of it,
;     and it goes to the clipper as it does in the original.
;
; The ball line heap at LSX2 and LSY2 is kept as the original keeps it, entry
; for entry.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   K6(1 0)             The x-coordinate of the new point on the screen
;
;   (T X)               The y-coordinate of the new point, relative to the
;                       centre
;
;   K4(1 0)             The y-coordinate of the centre on the screen
;
;   K5(3 2 1 0)         The last point, with its x-coordinate in K5(1 0) and
;                       its y-coordinate in K5(3 2)
;
;   bl_oc               The outcode of the last point
;
;   FLAG                $FF for the first point of a circle or an ellipse,
;                       which is stored as the last point with nothing drawn,
;                       and 0 for every point after it
;
;   CNT                 The caller's count of how far round the curve it is
;
;   STEPSZ              The step that the caller counts in
;
;   C flag              The carry into the sum that makes the y-coordinate, as
;                       the caller left it
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   CNT                 CNT is increased by STEPSZ
;
;   A                   The new value of CNT
;
;   K5(3 2 1 0)         The new point, which is the last point for the next
;                       call
;
;   bl_oc               The outcode of the new point
;
;   FLAG                FLAG is 0
;
; ******************************************************************************

bline_x16:

        txa                        ; Set K6(3 2) = (T X) + K4(1 0) + C, which is
        adc     K4                 ; the y-coordinate of the new point on the
        sta     K6+2               ; screen. Its x-coordinate is already in K6(1
        lda     K4+1               ; 0), so K6(3 2 1 0) now holds the new point
        adc     T
        sta     K6+3

        bne     @yout              ; A is the high byte of the y-coordinate. If
                                   ; it is non-zero then the point is above or
                                   ; below the view, so jump to @yout to see
                                   ; which

        lda     K6+2               ; The high byte is 0, so if the low byte is
        cmp     #VIEW_ROWS         ; VIEW_ROWS or more, the point is below the
        bcs     @ybot              ; bottom row of the view, so jump to @ybot

        ldy     #0                 ; The y-coordinate is inside the view, so set
                                   ; Y = 0 as the outcode so far

        lda     K6+1               ; Set A to the high byte of the x-coordinate.
        beq     @got               ; If it is 0 then the x-coordinate is in the
                                   ; range 0 to 255, which is inside the view,
                                   ; so jump to @got with an outcode of 0

@xout:

        bmi     @left              ; A is the non-zero high byte of the
                                   ; x-coordinate. If it is negative then the
                                   ; point is to the left of the view, so jump
                                   ; to @left

        cmp     #1                 ; The view is 320 pixels wide, so the
        bne     @right             ; x-coordinate is also inside it when the
                                   ; high byte is 1 and the low byte is less
                                   ; than 64. If the high byte is 2 or more,
                                   ; jump to @right

        lda     K6                 ; If the low byte is less than 64, the
        cmp     #64                ; x-coordinate is inside the view, so jump to
        bcc     @got               ; @got with the outcode as it stands

@right:

        iny                        ; The point is to the right of the view, so
        iny                        ; set bit 1 of the outcode in Y. Bits 0 and 1
                                   ; of Y are clear here, so we do this by
                                   ; adding 2

        bra     @got               ; Jump to @got with the outcode in Y

@left:

        iny                        ; The point is to the left of the view, so
                                   ; set bit 0 of the outcode in Y, which we do
                                   ; by adding 1

        bra     @got               ; Jump to @got with the outcode in Y

@yout:

        bmi     @ytop              ; A is the non-zero high byte of the
                                   ; y-coordinate. If it is negative then the
                                   ; point is above the view, so jump to @ytop

@ybot:

        ldy     #%00001000         ; The point is below the view, so set Y to an
                                   ; outcode with bit 3 set

        bra     @yx                ; Jump to @yx to sort the x-coordinate

@ytop:

        ldy     #%00000100         ; The point is above the view, so set Y to an
                                   ; outcode with bit 2 set

@yx:

        lda     K6+1               ; Set A to the high byte of the x-coordinate.
        bne     @xout              ; If it is non-zero, jump to @xout to see
                                   ; whether the point is also to the left or
                                   ; the right of the view

@got:

        lda     FLAG               ; Y is the outcode of the new point. If FLAG
        bne     @first             ; is non-zero then this is the first point of
                                   ; a circle or an ellipse, so jump to @first
                                   ; to store it

        tya                        ; Set A to the new point's outcode combined
        ora     bl_oc              ; with the last point's. If the result is 0
        beq     @both              ; then both points are in the view, so jump
                                   ; to @both to draw the segment

        tya                        ; Set A to the bits that are set in both
        and     bl_oc              ; outcodes. If there are any, then both
        bne     @outside           ; points are beyond the same side of the
                                   ; view, so jump to @outside

        sty     bl_oc              ; The segment crosses an edge of the view or
        jmp     @clip              ; passes a corner of it. Store the new
                                   ; point's outcode in bl_oc for the next call,
                                   ; and jump to @clip to pass the segment to
                                   ; the clipper

@both:

        ldy     LSP                ; Both points are in the view. Set Y to the
                                   ; pointer of the ball line heap, which is the
                                   ; number of its next free entry

        lda     LSY2-1,y           ; If the entry before the pointer holds a
        cmp     #$FF               ; point, then it is the end of the last
        bne     @join              ; segment, which is the start of this one, so
                                   ; jump to @join. The entry is $FF when it is
                                   ; a marker, and then this segment starts a
                                   ; new run

        lda     K5                 ; Store the last point in the heap as the
        sta     LSX2,y             ; start of the new run, with the low byte of
        lda     K5+2               ; its x-coordinate in LSX2 and its
        sta     LSY2,y             ; y-coordinate in LSY2

        iny                        ; Increment Y to the next entry of the heap

@join:

        lda     K5                 ; Set (X1_HI X1) to the x-coordinate of the
        sta     X1                 ; last point and Y1 to its y-coordinate, as
        lda     K5+1               ; the start of the line
        sta     X1_HI
        lda     K5+2
        sta     Y1

        lda     K6                 ; Set X2 to the low byte of the new point's
        sta     X2                 ; x-coordinate, as the end of the line. We
        sta     XX15+4             ; also store it in XX15+4, where the original
        sta     LSX2,y             ; leaves a copy, in the heap at LSX2, and in
        sta     K5                 ; K5, as the new point is the last point for
                                   ; the next call

        lda     K6+1               ; Set X2_HI to the high byte of the new
        sta     X2_HI              ; point's x-coordinate, and store it in
        sta     XX15+5             ; XX15+5 and K5+1 in the same way
        sta     K5+1

        lda     K6+2               ; Set Y2 to the new point's y-coordinate, and
        sta     Y2                 ; store it in XX12, in the heap at LSY2 and
        sta     XX12               ; in K5+2 in the same way
        sta     LSY2,y
        sta     K5+2

        stz     XX12+1             ; The high byte of the y-coordinate of a
        stz     K5+3               ; point in the view is 0, so set XX12+1 and
                                   ; K5+3 to 0

        stz     XX13               ; Set XX13 = 0, as the clipper does for a
                                   ; line whose second end is where the caller
                                   ; put it, so the next segment joins on to
                                   ; this one

        stz     SWAP               ; Set SWAP = 0, as the clipper does, as the
                                   ; two ends are in the order in which they
                                   ; arrived

        iny                        ; Increment Y past the entry that we filled,
        sty     LSP                ; and store it in LSP as the heap's new
                                   ; pointer

        sty     YSAV               ; Draw the line from (X1, Y1) to (X2, Y2),
        jsr     loinq_x16          ; keeping Y in YSAV across the call as the
        ldy     YSAV               ; LOIN routine does. The outcode in bl_oc is
                                   ; 0, which is the new point's

        lda     CNT                ; Set CNT = CNT + STEPSZ, and return it in A
        clc
        adc     STEPSZ
        sta     CNT

        rts                        ; Return from the subroutine

@first:

        sty     bl_oc              ; This is the first point of a circle or an
                                   ; ellipse. Store its outcode in bl_oc for the
                                   ; next call

        inc     FLAG               ; FLAG is $FF, so increment it to 0, and the
                                   ; points that follow are joined to this one

        bra     @bl5               ; Jump to @bl5 to see that the heap has a
                                   ; marker at this point, and to store the
                                   ; point as the last one

@outside:

        sty     bl_oc              ; Both ends of the segment are beyond the
                                   ; same side of the view. Store the new
                                   ; point's outcode in bl_oc for the next call

        lda     #$FF               ; Set XX13 = $FF, X1_HI = 0, X2_HI = 0, SWAP
        sta     XX13               ; = 0 and X = 4, which is what the clipper
        stz     X1_HI              ; returns for a segment that it turns away at
        stz     X2_HI              ; its first test
        stz     SWAP
        ldx     #4

@bl5:

        ldy     LSP                ; Set Y to the heap's pointer. If the entry
        lda     #$FF               ; before it is $FF then the heap has a marker
        cmp     LSY2-1,y           ; here already, so jump to @bl7 to store the
        beq     @bl7               ; new point as the last one

        sta     LSY2,y             ; Store $FF in the heap as a marker, so the
                                   ; next segment to go into the heap starts a
                                   ; new run

        inc     LSP                ; Increment the heap's pointer past the
                                   ; marker

        bne     @bl7               ; Jump to @bl7 to store the new point as the
                                   ; last one (this BNE is effectively a JMP, as
                                   ; LSP is non-zero after the increment)

@clip:

        lda     K5                 ; Copy the last point into XX15(1 0) and
        sta     XX15               ; XX15(3 2), as the first end of the line for
        lda     K5+1               ; the clipper
        sta     XX15+1
        lda     K5+2
        sta     XX15+2
        lda     K5+3
        sta     XX15+3

        lda     K6                 ; Copy the new point into XX15(5 4) and
        sta     XX15+4             ; XX12(1 0), as the second end of the line
        lda     K6+1
        sta     XX15+5
        lda     K6+2
        sta     XX12
        lda     K6+3
        sta     XX12+1

        jsr     clip_x16           ; Call the clipper. It returns the part of
                                   ; the line that is in the view in (X1, Y1)
                                   ; and (X2, Y2) with the C flag clear, or it
                                   ; sets the C flag when the line is outside
                                   ; the view

        bcs     @bl5               ; If the C flag is set then there is nothing
                                   ; to draw, so jump to @bl5 to mark the heap
                                   ; and store the new point as the last one

        ldy     LSP                ; Set Y to the heap's pointer. The clipper
                                   ; returns the two ends in the order in which
                                   ; they arrived, so they go into the heap as
                                   ; they are

        lda     LSY2-1,y           ; If the entry before the pointer holds a
        cmp     #$FF               ; point, then the start of this segment is in
        bne     @bl8               ; the heap already, so jump to @bl8. The
                                   ; entry is $FF when it is a marker

        lda     X1                 ; Store (X1, Y1) in the heap as the start of
        sta     LSX2,y             ; a new run
        lda     Y1
        sta     LSY2,y

        iny                        ; Increment Y to the next entry of the heap

@bl8:

        lda     X2                 ; Store (X2, Y2) in the heap
        sta     LSX2,y
        lda     Y2
        sta     LSY2,y

        iny                        ; Increment Y past the entry that we filled,
        sty     LSP                ; and store it in LSP as the heap's new
                                   ; pointer

        sty     YSAV               ; Draw the line from (X1, Y1) to (X2, Y2),
        jsr     loinq_x16          ; keeping Y in YSAV across the call as the
        ldy     YSAV               ; LOIN routine does

        lda     XX13               ; If XX13 is non-zero then the clipper moved
        bne     @bl5               ; the second end of the line, and the next
                                   ; segment starts a new run, so jump to @bl5
                                   ; to mark the heap

@bl7:

        lda     K6                 ; Copy the new point from K6(3 2 1 0) into
        sta     K5                 ; K5(3 2 1 0), so it is the last point for
        lda     K6+1               ; the next call
        sta     K5+1
        lda     K6+2
        sta     K5+2
        lda     K6+3
        sta     K5+3

        lda     CNT                ; Set CNT = CNT + STEPSZ, and return it in A
        clc
        adc     STEPSZ
        sta     CNT

        rts                        ; Return from the subroutine

; ---------------------------------------------------------------------------
; fov_cmp_x16 - LL10's widened frustum (scaffold-patched over the x test's
;   CMP XX1+6): fovz = z + z/4, then the compare the seed expects (A =
;   x_lo in, C = x_lo >= fovz_lo out, feeding the seed's SBC fovz_hi).
;   z_hi < 192 (LL10 checked two lines up), so 5z/4 fits 16 bits. The y
;   test reuses the pair. X, Y preserved.
; ---------------------------------------------------------------------------
fov_cmp_x16:
        pha                        ; A = x_lo (the seed's LDA XX1)
        lda     INWK+7
        lsr     a
        sta     fovz_hi
        lda     INWK+6
        ror     a
        lsr     fovz_hi
        ror     a                  ; A = z >> 2, low byte
        clc
        adc     INWK+6
        sta     fovz_lo
        lda     fovz_hi            ; z_hi >> 2
        adc     INWK+7
        sta     fovz_hi            ; fovz = z + z/4
        pla
        cmp     fovz_lo
        rts

; ---------------------------------------------------------------------------
; sve_narrow_x16 / cats_narrow_x16 - the disc flow keeps the 256-window look
;   (the menu has no wide text, so it stays indented). Scaffold-patched over
;   SVE_cold's JSR TRADEMODE2 and CATS' JSR GTDIR: raise the one-shot narrow
;   latch, then the displaced call - for CATS nothing more: its directory
;   prompt, GTDIR, is not used (the X16 keeps commander files in the SD root).
;   The catalogue pager (x16-text's @offbot) re-raises it per page flip.
; ---------------------------------------------------------------------------
sve_narrow_x16:
        lda     #1
        sta     nar_force
        jmp     TRADEMODE2
cats_narrow_x16:
        lda     #1
        sta     nar_force
        rts

; ---------------------------------------------------------------------------
; nlin_x2_x16 - the title rule's right end (scaffold-patched over NLIN2's
;   LDX #254): X = the rule's X2 and X2_HI set per view - 317 on a wide
;   terminal (text_xcell = 0), the BBC's 254 inside the 256 window
;   otherwise. X1 = 2 either way (the same 2 px inset both sides).
; ---------------------------------------------------------------------------
nlin_x2_x16:
        ldx     #254
        stz     X2_HI
        lda     text_xcell         ; 0 = a wide terminal
        bne     :+
        ldx     #61                ; 317: the full-width rule end
        lda     #1
        sta     X2_HI
:       rts                        ; (the CHARTS keep this narrow rule: their
                                   ;   view is biased +32, so a wide rule
                                   ;   through the line core would land shifted.
                                   ;   Their full-width rules are drawn RAW by
                                   ;   the frame routines in x16-screens, in the
                                   ;   same coordinate space as the side bars,
                                   ;   absorbing this one.)

; ---------------------------------------------------------------------------
; beam_right_x16 - the enemy beam's right-edge target (scaffold-patched
;   over EE31's DEC XX15+4): XX15(5 4) = 319, the 320 view's right edge
;   (the BBC's 255 is now an interior column).
; ---------------------------------------------------------------------------
beam_right_x16:
        lda     #63
        sta     XX15+4
        lda     #1
        sta     XX15+5
        rts

; ---------------------------------------------------------------------------
; exs1w_x16 - DOEXP's x-axis EXS1 call, widened (scaffold-patched): the
;   BBC accepts a particle only when the spread coordinate's high byte is
;   zero (x 0-255). The wrapper accepts 256..319 too, handing bit 8 to
;   the plotter; the seed's BNE still reads A (0 = on-screen). X = x_lo
;   rides through to PIXEL untouched.
; ---------------------------------------------------------------------------
exs1w_x16:
        jsr     EXS1               ; (A X) = coordinate +/- random * size
        beq     @on                ; A = 0: x 0..255 (X1_HI stays 0)
        cmp     #1
        bne     @off               ; negative or >= 512: off-screen
        cpx     #64
        bcs     @off               ; 320..511: off-screen
        sta     X1_HI              ; 256..319: the ninth bit
        lda     #0
@on:    rts
@off:   rts                        ; A nonzero: the seed skips the plot

; ---------------------------------------------------------------------------
; shppt_cull_x16 - SHPPT's off-screen test, widened (scaffold-patched
;   over ORA K3+1): A = K4+1 (y_hi) on entry; the result must be zero
;   exactly when the dot is drawable - y_hi = 0 AND K3 in 0..319.
; ---------------------------------------------------------------------------
shppt_cull_x16:
        sta     shp_t              ; park y_hi
        lda     K3+1
        beq     @x0                ; x 0..255
        cmp     #1
        bne     @off               ; negative or >= 512
        lda     K3
        cmp     #64
        bcs     @off               ; 320..511
@x0:    lda     shp_t              ; back to y_hi: Z drives the caller's
        rts                        ;   BNE nono
@off:   lda     #1                 ; nonzero: off-screen
        rts

; ---------------------------------------------------------------------------
; chkon_lx_x16 - CHKON's left-edge test, widened (scaffold-patched over
;   the x side's SBC #0): the circle's left edge K3(1 0) - K recomputed
;   16-bit. Returns A with the flags the seed's two branches expect:
;   N set = off-left (BMI PL31: at least partly on-screen in x), Z set =
;   the left edge is on the 320 screen (fall through to PL31), N and Z
;   clear = the left edge is past 319 (BNE PL21: the circle is wholly
;   off-right). X is clobbered (the seed reloads it after PL31).
; ---------------------------------------------------------------------------
chkon_lx_x16:
        lda     K3
        sec
        sbc     K
        tax                        ; the left edge, low byte
        lda     K3+1
        sbc     #0
        bmi     @neg               ; negative: off-left (partly on-screen)
        beq     @on                ; 0..255: on-screen
        cmp     #1
        bne     @off               ; >= 512: off-right
        cpx     #64
        bcc     @on                ; 256..319: on-screen
@off:   lda     #1                 ; Z clear, N clear -> the BNE
        rts
@on:    lda     #0                 ; Z set -> fall through
        rts
@neg:   lda     #$FF               ; N set -> the BMI
        rts

; ---------------------------------------------------------------------------
; bomb_loin_x16 - BOMBOFF's segment draw, stretched (scaffold-patched over its
;   JSR LOIN). The energy bomb's lightning bolt is ten points with 8-bit x
;   pinned at 0 (left) and 255 (right) - the full width of the BBC's 256
;   screen. On the 320 view that would cover only the left 256 px. Each
;   endpoint is scaled x * 5/4 (x + x/4: 0..255 -> 0..318) into the 9-bit
;   X1/X1_HI and X2/X2_HI the line core takes, so the bolt spans the whole
;   view. X1 and X2 are the seed's per-segment WORKING copies, reloaded from
;   the unscaled BOMBTBX / XX12 each pass, so the scale never accumulates and
;   consecutive segments share exact endpoints; the draw and its EOR erase
;   both come through here, so they land on the same pixels. Y is BOMBOFF's
;   point index - preserved the way LOIN's YSAV shell did. The ninth bits are
;   consumed by loinq_x16 (the leak rule), so nothing leaks to the next
;   caller.
; ---------------------------------------------------------------------------
bomb_loin_x16:
        phy
        lda     X1
        lsr     a
        lsr     a                  ; A = x / 4
        clc
        adc     X1                 ; A = x * 5/4; C = the ninth bit
        sta     X1
        lda     #0
        adc     #0
        sta     X1_HI
        lda     X2
        lsr     a
        lsr     a
        clc
        adc     X2
        sta     X2
        lda     #0
        adc     #0
        sta     X2_HI
        jsr     loinq_x16
        ply
        rts

; ---------------------------------------------------------------------------
; shpt_put_x16 - Shpt's dash draw, widened (scaffold-patched over its
;   JMP LSPUT): rebuild the 4px dash from K3 with the ninth bits (the
;   seed's 8-bit stores just above become dead), cap the right end at
;   319, and draw. K3+1 is 0 or 1 here (shppt_cull_x16 passed it).
; ---------------------------------------------------------------------------
shpt_put_x16:
        lda     K3+1
        sta     X1_HI
        sta     X2_HI
        lda     K3
        sta     X1
        clc
        adc     #3
        sta     X2
        bcc     :+
        inc     X2_HI              ; the dash crossed 255
:       lda     X2_HI
        beq     @go
        lda     X2                 ; cap the right end at 319
        cmp     #64
        bcc     @go
        lda     #63
        sta     X2
@go:    jmp     lsput_x16


; ---------------------------------------------------------------------------
; THE LOW BLOCK'S TABLES - rowtab_lo, rowtab_hi, slope_row and slope_tab are
;   assembled into the boot bank and copied once at boot (view_init) to fixed
;   addresses in the low block, $0400-$07FF (x16-mem.inc has the block's map).
;   Each lies within one page of memory there, so a read of one by an index
;   takes the same time for every entry, and they keep their places whatever
;   the size of the code. The block is outside the game's file, so the tables
;   take none of the main memory. sne_tab and act_tab, the sine and arctan
;   tables, are there on the same terms: they are what the seed's SNE and ACT
;   name.
; ---------------------------------------------------------------------------
.pushseg

.segment "LOWSLOPE"
; slope_row - where each major axis's slopes start in slope_tab: entry m - 2
; is (m - 2) * (m - 1) / 2, for a major axis m of 2 to SLOPE_MAJ - 1.
slope_row:
.repeat SLOPE_MAJ - 2, i
        .byte (i * (i + 1)) / 2
.endrepeat

; slope_tab - the slope of a short line: bits 7:0 of fx_slope's sum,
; (minor * recip16[major] + 64) >> 7, for every major axis of 2 to
; SLOPE_MAJ - 1 with every minor axis of 1 to major - 1. The slopes of a
; major axis follow those of the one before, so major axis m starts at entry
; (m - 2) * (m - 1) / 2, which slope_row holds for m = 2 upwards, and the
; slope of minor axis n is n - 1 entries on from there. Bit 8 of the sum is
; set for exactly the pairs where 2 * minor >= major, which loinq_x16 tests
; for itself. The pair of major 2 and minor 1 is in the table as well: its
; sum is 256, exactly 0.5.
slope_tab:
.repeat SLOPE_MAJ - 2, i
    .repeat i + 1, j
        .byte <(((j + 1) * ((65536 + (i + 2)/2) / (i + 2)) + 64) >> 7)
    .endrepeat
.endrepeat

; rowtab - row y (0-191) -> buffer byte offset y*160: the ROW START, no window
; offset (the 256-wide screens' +16 bytes is view_xbyte, added at each
; primitive's fold point after the ninth bit). Since YCENTRE 92 (the
; one-constant view height) every clip producer bounds y to 0-183, and the v4
; entry guard bails above VIEW_ROWS - but the table keeps the FULL BBC domain
; as the last line of defence: a lookup table must cover its input DOMAIN (a
; 184-entry table would send a line that starts in the band to garbage
; addresses).
.segment "LOWROWLO"
rowtab_lo:
.repeat 192, i
        .byte   <(i * 160)
.endrepeat

.segment "LOWROWHI"
rowtab_hi:
.repeat 192, i
        .byte   >(i * 160)
.endrepeat

; sne_tab and act_tab - the sine and arctan tables that the planet's circle,
; its meridians and its crater are drawn from: sne_tab is 256 * sin of 0 to
; 31 sixty-fourths of a turn, and act_tab is the arctan of 0 to 31
; thirty-seconds, in the units of the seed's ARCTAN. They are the two files
; that elite-data builds its own copies from, so the game reads the values
; that it always has. The seed's names for the tables, SNE and ACT, are
; these addresses (a scaffold patch on each), so CIRCLE2, PLS22 and ARCTAN
; read them with whichever bank is mapped, which in flight is the blueprint
; bank: a planet in the sky maps no bank of its own.
.segment "LOWTRIG"
sne_tab:
        .incbin "out/data/sne.bin"
act_tab:
        .incbin "out/data/act.bin"

.popseg

.assert slope_row = LOW_SLOPE, lderror, "slope_row is not at LOW_SLOPE"
.assert rowtab_lo = LOW_ROWTAB_LO, lderror, "rowtab_lo is not at LOW_ROWTAB_LO"
.assert rowtab_hi = LOW_ROWTAB_HI, lderror, "rowtab_hi is not at LOW_ROWTAB_HI"
.assert >(slope_tab - 1) = >(slope_tab + ((SLOPE_MAJ - 2) * (SLOPE_MAJ - 1)) / 2 - 1), lderror, "slope_tab is read across a page"

; star_colour_tbl - the chart's spectral-class star colours (QQ15+5 low 3 bits
; select a class, O B A F G K M). TRUE HUES: slots 9-14 hold the class_pal
; STAR2 corona values, so a chart dot is EXACTLY the corona the player arrives
; under (A-class shares S_WHITE). Row 7 FOLDS TO F like sys_pal_refresh's seed
; clamp: class row 7 is witchspace, MJ-selected, never a seed outcome.
star_colour_tbl:
        .byte   9                  ; O  48F
        .byte   10                 ; B  6AF
        .byte   7                  ; A  FFF (S_WHITE)
        .byte   11                 ; F  CB6
        .byte   12                 ; G  E94
        .byte   13                 ; K  D63 (the grey-K bug fixed)
        .byte   14                 ; M  B32
        .byte   11                 ; hash 7 folds to F


; cross_img - the 16x16 4bpp crosshair cursor: THIN 1px arms, open centre,
; hotspot at (7,7), the site accent (palette entry 9). 8 bytes per row. The
; chart cursor, compass and laser-sight bitmap icons live in the DASHSPR
; segment (out/dashspr.bin), KERNAL-loaded into VRAM at boot instead of
; uploaded from resident RAM. DASHSPRHDR is the 2-byte VLOAD header (boot
; skips it); the three icon blocks concatenate in link order (this file before
; x16-dash), so the file is [header][cursor 128][compass 128][sight 2048] -
; matching the VRAM layout at VRAM_DASHSPR. Nothing reads the label cross_img:
; sprite_init points sprite 0 at VRAM_SPR_IMG.
.pushseg
.segment "DASHSPRHDR"
        .byte   <VRAM_DASHSPR, >VRAM_DASHSPR   ; DASHSPR.BIN load-address header
.segment "DASHSPR"
cross_img:
.repeat 6                          ; rows 0-5: the top arm (col 7)
        .byte   $00,$00,$00,$02,$00,$00,$00,$00
.endrepeat
        .byte   $00,$00,$00,$00,$00,$00,$00,$00   ; row 6: the open centre
        .byte   $22,$22,$22,$00,$00,$22,$22,$22   ; row 7: left + right arms
        .byte   $00,$00,$00,$00,$00,$00,$00,$00   ; row 8
        .byte   $00,$00,$00,$00,$00,$00,$00,$00   ; row 9
.repeat 6                          ; rows 10-15: the bottom arm (col 7)
        .byte   $00,$00,$00,$02,$00,$00,$00,$00
.endrepeat
.popseg

; BBC mode-2 physical colours as VERA palette words (GB byte, R byte).
base_palette:                      ; THE FLIGHT TABLE - the design's slot
                                   ; allocation:
                                   ; committed roles 0-8, the SYSTEM-DERIVED
                                   ; block 9-13 repainted by sys_pal_refresh
                                   ; on every arrival (values below = the
                                   ; G-class defaults); 14/15 = the flight
                                   ; text pair (washed yellow, label blue)
        .byte   $00, $00           ; 0  BLACK - space, sprite-transparent
        .byte   $DF, $0C           ; 1  THEME_WHITE #CDF - ALL flight text
                                   ;    (site body colour; the one text slot)
        .byte   $FF, $00           ; 2  SHIP1 cyan - most hulls (wireframes)
        .byte   $9A, $09           ; 3  SHIP2 grey #99A - station + asteroids
        .byte   $E0, $0F           ; 4  SHIP3 yellow - missiles
        .byte   $E3, $03           ; 5  SHIP4 green - Thargoids/Thargons
        .byte   $80, $0F           ; 6  LASER0 orange - enemy beams, explosion
                                   ;    flecks, the launch tube's second walk
        .byte   $00, $0F           ; 7  LASER1 - view-keyed (pulse default)
        .byte   $66, $0F           ; 8  LASER2 - view-keyed pair
        .byte   $FE, $0F           ; 9  STAR1 core - hued white per class
        .byte   $94, $0E           ; 10 STAR2 corona
        .byte   $87, $09           ; 11 DUST1 near - mid grey, class cast
        .byte   $43, $05           ; 12 DUST2 far - dark grey, class cast
        .byte   $9A, $03           ; 13 PLANET - economy-keyed per arrival
        .byte   $E9, $0F           ; 14 TEXT_Y theme yellow #FE9 - flight
                                   ;    numbers, THE SAME value the F-screens
                                   ;    use for theirs ("brightened for the
                                   ;    panel"; txt_flight_map attr 3)
        .byte   $8F, $04           ; 15 TEXT_C accent #48F - the view labels
                                   ;    (Front View etc.) and the station's
                                   ;    lines (the launch tube, the docking
                                   ;    corridor, the bay), in the military
                                   ;    laser's blue, and the F-screens' label
                                   ;    blue (txt_flight_map attr 9)

; WINDOW 0 for the DOCKED and F-SCREENS. A near-copy of base_palette: the only
; divergences are three text entries lifted a notch, because text tuned for
; black loses weight over a lit panel. The POINT of the table is the slots it
; frees - L1 is 1bpp, so its fg / bg are indices into entries 0-15, the same
; sixteen the space view draws from, which is why text costs flight colours.
; The screen_palette table is in BANK_SCREENS (src/x16-screens.asm)
