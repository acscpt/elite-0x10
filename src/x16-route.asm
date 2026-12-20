; ******************************************************************************
;
; COMMANDER X16 ELITE: THE CHART ROUTES
;
; x16-route.asm
;
; ------------------------------------------------------------------------------
;
; This module adds route planning to the charts. With the galactic chart on
; screen and the crosshairs on a system, pressing "1" plots the SAFEST route
; from the present system to that system, and pressing "2" plots the SHORTEST.
; The route is drawn over the chart as a line for every jump, with a small
; block on every system along the way, and it is summed up in the three text
; rows beneath the chart.
;
; The route is then BANKED: its destination and its kind are remembered. From
; then on the route owns the hyperspace jump: pressing "H" jumps to the next
; system on the route, wherever the crosshairs are, so a long trip is a matter
; of pressing "H", over and over, with no aiming at all, and the crosshairs are
; free to roam the charts. Every time either chart is drawn, the route is worked
; out again from wherever we are now and drawn again. See the deep dives on the
; banked route and on who owns the jump.
;
; ------------------------------------------------------------------------------
;
; Deep dive: What counts as a jump
; --------------------------------
; A route is only useful if every jump in it is one that the game will let us
; make, so the rule for a jump is taken from the game itself rather than from
; the geometry of the chart.
;
; The game measures the distance to a system in TT111. It takes the horizontal
; distance dx between the two systems, and HALF the vertical distance dy (the
; galaxy is twice as wide as it is tall, which is why the chart is 256 by 128),
; squares them both, adds them, takes the square root, and multiplies by four.
; The result is in units of 0.1 light years, and a full tank of fuel is 70 of
; those, so a jump is possible when:
;
;   4 * SQRT(dx^2 + (dy/2)^2) <= 70
;
; The square root is an integer one, so the root can be 17 at most (17 * 4 = 68,
; while 18 * 4 = 72 is too far). That means a jump is possible when:
;
;   dx^2 + (dy/2)^2 < 18^2 = 324
;
; which needs no square root at all, just two table lookups and an add. As both
; squares must be smaller than 324, dx and dy/2 must both be less than 18, and
; most pairs of systems fail that test on dx alone, which keeps the search fast.
;
; The range is always a full tank of 7.0 light years, whatever fuel we have on
; board, because a route is a plan for the whole trip and we refuel on the way.
;
; ------------------------------------------------------------------------------
;
; Deep dive: Shortest and safest
; ------------------------------
; The SHORTEST route is the one with the fewest jumps. When two routes have the
; same number of jumps, the one that covers the least distance wins.
;
; The SAFEST route is the one with the least total danger, where the danger of a
; route is the sum of the dangers of every system we arrive in (the system we
; start in does not count, as we are already there). When two routes are equally
; dangerous, the one with the fewest jumps wins.
;
; The danger of a system is, again, taken from the game itself. In part 4 of the
; main game loop, the game decides whether to spawn pirates or a bounty hunter.
; In an anarchy (government 0) it always goes ahead. For any other government it
; first needs a random number below 90 (a 90 in 256 chance), and then it needs
; (random AND 7) to be at least as big as the government number, so the safer
; the government, the less often anything turns up. Working the odds through and
; scaling them so an anarchy is 255 gives these weights:
;
;   Government          Chance of a spawn       Weight
;
;   0 Anarchy           100%                    255
;   1 Feudal            31%                     79
;   2 Multi-government  26%                     68
;   3 Dictatorship      22%                     56
;   4 Communist         18%                     45
;   5 Confederacy       13%                     34
;   6 Democracy         9%                      23
;   7 Corporate State   4%                      11
;
; ------------------------------------------------------------------------------
;
; Deep dive: The search
; ---------------------
; The search is Dijkstra's algorithm over the 256 systems of the galaxy. Every
; system is in one of three states: unseen, OPEN (we know a way to reach it and
; what that costs, but there might be a cheaper way) or CLOSED (its cost is
; final). We start with just the present system open, at a cost of zero, and
; then repeat two steps:
;
;   * Pick the open system with the lowest cost, and close it. If it is the
;     target, we are done. If there are no open systems left, we have closed
;     every system we can reach, and the target is not one of them.
;
;   * Relax every system that is one jump from the system we just closed: work
;     out the cost of reaching it by way of that system, and if that is cheaper
;     than the cost we have for it (or it is unseen), take the new cost, note
;     which system we came from, and mark it as open.
;
; There is no priority queue. With only 256 systems, a plain scan for the lowest
; cost is small and quick enough: the worst case is about 3.8 million cycles, or
; half a second, once per key press.
;
; One search serves both kinds of route, because a cost is always three bytes
; that are compared from the top byte down, and only the meaning changes:
;
;                       c2 (high)       c1              c0 (low)
;
;   Shortest            jumps           distance (hi)   distance (lo)
;   Safest              danger (hi)     danger (lo)     jumps
;
; so the cost of one jump is (1, 0, distance) for the shortest route, and it is
; (0, danger, 1) for the safest, and the same 24-bit add and the same 24-bit
; compare do the rest. The most significant part decides, and the rest breaks
; ties, which is exactly what the two rules above ask for.
;
; ------------------------------------------------------------------------------
;
; Deep dive: When there is no route
; ---------------------------------
; Four of the eight galaxies have systems that no jump can reach. Galaxy 3 and
; galaxy 6 have isolated pairs, galaxy 8 has the famous lone system of Oresrati,
; and galaxy 7 has an island of 27 systems in the bottom-left corner of its
; chart. (In this version of the game they can never be visited at all: a
; galactic hyperspace always arrives at the system nearest to (96, 96), and
; that is on the mainland in every galaxy.)
;
; If the target cannot be reached, the search ends with no open systems left
; and the target still not closed. We then draw the route to the closed system
; that is nearest to the target on the chart, so the player can see how far
; they can get, and we draw it in the alert colour and say "No route".
;
; ------------------------------------------------------------------------------
;
; Deep dive: The colours
; ----------------------
; The palette is locked, so every colour here is one that the chart screen has
; already loaded, and nothing is repainted:
;
;   Slot 3              The yellow of the numbers, for the shortest route
;
;   Slot 4              The green of the system descriptions, for the safest
;
;   Slot 15             A washed red that the screens palette had staged for
;                       alerts with nothing using it, for no route
;
;   Slot 1              The ice white of the body text, for the blocks. It is
;                       the one bright slot that nothing else draws in on the
;                       chart's bitmap (the system dots use slots 7 and 9 to
;                       14, the present system's marks use 2 and 6, and the
;                       rules use 5). The blocks are drawn after the lines, so
;                       they sit on top
;
; The line core in x16-draw draws in a palette slot of our choosing when
; col_force is non-zero, which is how the chart's range circle is drawn too.
;
; ------------------------------------------------------------------------------
;
; Deep dive: Taking a route off without redrawing the chart
; ---------------------------------------------------------
; The charts are static views, so they draw live into the view buffer that is
; on show, and nothing erases a line once it is drawn. Redrawing the whole
; chart under every route would make the screen flash. Drawing the old route
; again in black and then putting every system's dot back would leave black
; lines across the chart, as its ground is not black: it is the scan lines of
; the terminal.
;
; The answer is the view buffer that is NOT on show. A screen change clears
; BOTH view buffers (ttx66_x16), and a static view then draws into just one of
; them, so the other sits idle for as long as the chart is up. So:
;
;   * On the first route key after the chart has been drawn, we copy the 128
;     rows of the chart from the buffer on show into the idle buffer, where
;     they stay as a clean copy of the chart with no route on it.
;
;   * To take a route off, we copy those 128 rows back.
;
; The copy is a single run of 20,480 bytes from one VERA data port to the
; other, which takes about two frames. Every pixel that is not part of the old
; route is overwritten with the value it already has, so the only thing that
; changes on screen is the old route disappearing. The moving crosshairs are a
; sprite and the text is on its own layer, so neither is part of the copy.
;
; The flag rt_shown records that the idle buffer holds a clean copy of the
; chart that is on screen. It lives in main memory rather than in this module's
; bank, because it is cleared by the chart's own drawing routine, gal_frame_x16,
; which runs in the screens bank. We do not have to tidy up when the chart is
; left, because the next screen change clears both buffers again.
;
; The search always runs BEFORE the screen is touched, so the half second it
; can take is spent with the old picture intact, and the swap from one route to
; the next takes a few hundredths of a second.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The banked route
; ---------------------------
; Plotting a route on the galactic chart banks it. What is banked is not the
; list of jumps, but the destination, the kind of route, and the galaxy it is
; in, so the route is worked out afresh from the present system each time, and
; it does not matter if we stray from it on the way.
;
; When a chart is drawn afresh with a route banked:
;
;   * On the galactic chart, the whole of the rest of the route is drawn.
;
;   * On the short-range chart, the next jump is drawn: a line from the present
;     system in the middle of the chart to the next system on the route, with a
;     block on it. A jump is 7 light years at most and the chart shows rather
;     more than that in every direction, so the line always fits.
;
;   * On both, the text rows are printed.
;
; Pressing a route key always leaves the crosshairs on the terminus, the system
; at the far end of the route, because the galactic chart is where a trip is
; planned, and that is where the commander is looking. Apart from that, the
; route never moves the crosshairs. They belong to the commander, who can send
; them anywhere, look up distances with "D" and read descriptions with f6, and
; none of it changes the route or the jump. Only a route key does that.
;
; With a route banked, what the route keys do on the galactic chart depends on
; where the crosshairs are:
;
;   * On the terminus, or on the present system, which is where the crosshairs
;     are after every jump: the key for the other kind of route switches the
;     banked route to that kind, and the key for the kind that it already is
;     clears the route, taking it off the chart and forgetting it
;
;   * On any other system: that system is a new destination, so we plot and
;     bank a new route to it
;
; Arriving at the destination forgets the route too, as does finding ourselves
; in a different galaxy.
;
; So does a new game. The banked route lives in the bank's RAM, which only a
; reboot loads again, so it would otherwise outlive the commander who banked it:
; die, and the next game would open its first chart with the last game's trip
; still on it, and the same goes for loading a commander from disc. Every new
; game passes through QU5, whether it comes from the title screen after a death
; or from the disc menu, and that is where route_reset_x16 forgets the route.
;
; The banked route lives in the bank, in variables that are part of ROUTE.BIN
; so that they are zero at boot. The flag rt_banked in main memory says that
; there might be one, so that the key handler does not have to call the bank on
; every iteration of the main loop to find out. Main memory is not zeroed at
; boot, so the bank does not trust the flag, and checks its own record.
;
; ------------------------------------------------------------------------------
;
; Deep dive: Who owns the jump
; ----------------------------
; In the game, the crosshairs ARE the hyperspace target. Pressing "H" selects
; the system nearest to them (with TT111 in the space view, and with hm on a
; chart), and everything follows from that selection: the range check, the name
; in the "HYPERSPACE" message, and the seeds that are put by in safehouse for
; the arrival. TT111 also moves the crosshairs onto the system it selects. While
; the countdown runs, TT102 will not move the crosshairs. And when it ends, TT18
; takes the fuel for the jump from the distance in QQ8, and enters hyp1 three
; bytes in, past its call to TT111, so our new coordinates are simply wherever
; the crosshairs are. It all hangs together because the crosshairs were put on
; the target when "H" was pressed and have not moved since.
;
; With a route banked, the crosshairs are left on the terminus, which is usually
; far out of range, so "H" would just say "RANGE?". And if the crosshairs are
; to be the commander's to roam with, they cannot be the target. So while a
; route is banked, the route owns the jump, through three small hooks that only
; run at the moments they are needed:
;
;   * hyp_sel_x16 and hyp_selc_x16 replace the selection when "H" is pressed,
;     in the space view and on a chart. They select the next jump of the route
;     instead, and then put the crosshairs back where they were, so the range
;     check, the message and safehouse are all for the next jump. If the next
;     jump was worked out from where we are now, as it is when a chart has been
;     opened since we arrived, this is quick. If not, the route is worked out
;     again first, which is the half-second search.
;
;   * hyp_fuel_x16, at the start of TT18, puts the crosshairs on the next jump
;     and selects it again when the countdown ends, so that the fuel is taken
;     for that jump, and so that the crosshairs are where the arrival expects
;     to find them. That also leaves them on the system we arrive in, which is
;     where the game leaves them after any jump.
;
; With no route banked, all three do exactly what the game did before.
;
; The selected system is also what the Status Mode screen shows as "Hyperspace
; System", so whenever a route is plotted or drawn again, we quietly select its
; next jump, without moving the crosshairs, and that screen tells the truth
; about where "H" will take us.
;
; ------------------------------------------------------------------------------
;
; Deep dive: Where it all lives
; -----------------------------
; Only the key handler and the stub that calls the bank are in main memory (a
; little over 50 bytes). Everything else is in RAM bank BANK_ROUTE: the code,
; the cache of all 256 systems, the arrays used by the search, and the route
; that is on show. They share a bank because only one bank can be mapped at a
; time, so code and the data it works on have to be in the same one.
;
; The code is loaded from ROUTE.BIN at boot. The workspace follows it in the
; same bank but is not part of the file, so nothing in it can be assumed to be
; zero, and the cache is rebuilt from the galaxy's seeds on every request,
; which also means a galactic hyperspace needs no special handling.
;
; The key handler is called from mkt_key_x16, the hook that the market and
; equipment screens already have in TT102 (at label HME1), on every iteration
; of the main loop while either chart is up, so adding the routes put no new
; patch anywhere in the game's code, hot path or otherwise. The charts' own
; frame routines in x16-screens clear rt_shown, which is how the key handler
; knows that a chart has just been drawn.
;
; ******************************************************************************

.include "x16-defs.inc"
.include "x16-mem.inc"

; ******************************************************************************
;
; Imports
;
; ******************************************************************************

.import bank_call                  ; x16-bank: the shared bracket that maps a
                                   ; bank, calls a routine in it, and maps the
                                   ; caller's bank back in again

.import TT111                      ; The seed: select the system nearest to the
                                   ; crosshairs at (QQ9, QQ10), returning its
                                   ; number in ZZ, its seeds in QQ15 and its
                                   ; distance in QQ8, and moving (QQ9, QQ10)
                                   ; onto it

.import TT103                      ; The seed: draw the small crosshairs at
                                   ; (QQ9, QQ10), which in this port means
                                   ; moving the cursor sprite there

.import CLYNS                      ; The seed: clear the three text rows at the
                                   ; bottom of the screen

.import hm                         ; x16-equip (the seed's routine, moved):
                                   ; select the system nearest to the crosshairs
                                   ; on a chart, redrawing the crosshairs and
                                   ; clearing the text rows

.import QQ14                       ; The seed: the fuel level, in units of 0.1
                                   ; light years

.import msblob                     ; The seed: reset the dashboard's missile
                                   ; indicators, which is the call in QU5 that
                                   ; route_reset_x16 takes the place of

.import cpl                        ; The seed: print the name of the system
                                   ; whose seeds are in QQ15

.import CHPR                       ; The seed: print the character in A at the
                                   ; text cursor

.import draw_buf                   ; x16-draw: the view buffer that is being
                                   ; drawn into (0 = A, 1 = B). On a static view
                                   ; such as a chart, this is also the buffer
                                   ; that is on show

.import rowtab_lo, rowtab_hi       ; x16-draw: the offset of each pixel row from
                                   ; the start of a view buffer (y * 160, as a
                                   ; row is 320 pixels at two pixels per byte)

.import text_attr, text_reset_attr ; x16-text: the colour that text is printed
                                   ; in, and the routine that sets it back to
                                   ; the default

.import GCNT                       ; The seed: the number of the galaxy that we
                                   ; are in, 0 to 7

.import QQ0, QQ1                   ; The seed: the galactic coordinates of the
                                   ; present system

.importzp QQ9, QQ10                ; The seed: the galactic coordinates of the
                                   ; crosshairs, which TT111 moves onto the
                                   ; system it selects

.importzp QQ8                      ; The seed: the distance of the jump, which
                                   ; TT111 sets and a galactic jump keeps at
                                   ; zero

.import QQ21                       ; The seed: the three 16-bit seeds of system
                                   ; 0 in the current galaxy, from which every
                                   ; other system is generated

.import LOINQ                      ; x16-draw: the line core, which draws a line
                                   ; from (X1, Y1) to (X2, Y2)

.import col_force                  ; x16-draw: when non-zero, the palette slot
                                   ; that the line core draws in, overriding the
                                   ; colour in COL

.importzp T1                       ; The seed: temporary storage, which
                                   ; mkt_key_x16 uses for the key that is
                                   ; pressed

.importzp ZZ                       ; The seed: temporary storage, which TT111
                                   ; uses to return the number of the system it
                                   ; selected

.importzp X1, Y1, X2, Y2           ; The seed: the two ends of a line for the
                                   ; line core, in view coordinates

.importzp X1_HI, X2_HI             ; x16-draw: bit 8 of each x-coordinate, for
                                   ; lines that use the full 320 pixels. The
                                   ; line core zeroes them both on every call

.importzp XC, YC                   ; The seed: the text cursor's column and row

.importzp QQ15                     ; The seed: the three 16-bit seeds of the
                                   ; selected system (six bytes)

.importzp QQ17                     ; The seed: the text case flags, where
                                   ; %10000000 means Sentence Case with the next
                                   ; letter in capitals

.importzp QQ11                     ; The seed: the view type, which is %01000000
                                   ; for the galactic chart and %10000000 for
                                   ; the short-range chart

; ******************************************************************************
;
; Exports
;
; ******************************************************************************

.export route_key_x16              ; Called by mkt_key_x16 (x16-market) on every
                                   ; iteration of the main loop while either
                                   ; chart is on screen

.export rt_shown                   ; Cleared by gal_frame_x16 and loc_frame_x16
                                   ; (x16-screens) every time a chart is drawn

.export hyp_sel_x16                ; Called by TTX110 in place of TT111, when
                                   ; "H" is pressed in the space view

.export hyp_selc_x16               ; Called by hyp in place of hm, when "H" is
                                   ; pressed on a chart

.export hyp_fuel_x16               ; Called by TT18 in place of its first
                                   ; instruction, when the countdown ends

.import con_call                   ; x16-contracts: the contracts bank's
                                   ; requests (the contract's destination, for
                                   ; W)

.export route_call                 ; x16-contracts: the board's search (request
                                   ; 6) and its queries (7)
.export route_reset_x16            ; Called by QU5 in place of msblob, at the
                                   ; start of every new game

; ******************************************************************************
;
; Configuration variables
;
; ******************************************************************************

RT_GCYT     = 24                   ; The y-coordinate of the top of the galactic
                                   ; chart, which is the seed's GCYT. A system
                                   ; with galactic y-coordinate y is drawn on
                                   ; pixel row y / 2 + RT_GCYT

RT_REACH    = 18                   ; The smallest value of dx or dy / 2 that is
                                   ; always out of range of a jump (see the deep
                                   ; dive on what counts as a jump)

RT_RANGE2   = RT_REACH * RT_REACH  ; The smallest value of dx^2 + (dy / 2)^2
                                   ; that is out of range of a jump, which is
                                   ; 324

RT_OPEN     = 1                    ; The value in rdone for a system that has a
                                   ; cost but is not closed yet

RT_CLOSED   = 2                    ; The value in rdone for a system whose cost
                                   ; is final. An unseen system has 0

RT_COL_NUM  = 3                    ; The palette slot for numbers, which is the
                                   ; house yellow of S_NUM, and also the slot
                                   ; for the shortest route

RT_COL_NODE = 1                    ; The palette slot for the blocks on the
                                   ; systems along a route, which is the ice
                                   ; white of S_BODY

RT_COL_NONE = 15                   ; The palette slot for a route that cannot
                                   ; reach its target, which is the washed red
                                   ; that the screens palette has staged for
                                   ; alerts

RT_PATH_MAX = 64                   ; The size of the path buffer in systems. The
                                   ; longest route in any of the eight galaxies
                                   ; is 33 jumps (a safest route), so 34 systems

RT_TEXT_ROW = 20                   ; The first of the three text rows beneath
                                   ; the chart

RT_LOC_X    = 104                  ; The x-coordinate of the centre of the
                                   ; short-range chart, where the present system
                                   ; is drawn (from TT23)

RT_LOC_Y    = 90                   ; The y-coordinate of the centre of the
                                   ; short-range chart (from TT23)

RT_VIEW_ROWS = 184                 ; The number of pixel rows in the view

RT_COPY_PAGES = 80                 ; The size of the chart in a view buffer, in
                                   ; pages of 256 bytes: 128 rows of 160 bytes
                                   ; is 20,480 bytes, which is 80 pages

; ******************************************************************************
;
;       Name: Route workspace (main memory)
;       Type: Workspace
;   Category: Charts
;    Summary: The route variables that have to live outside the bank
;
; ------------------------------------------------------------------------------
;
; Main memory is not zeroed at boot, so none of these can be assumed to start at
; zero. rt_shown is cleared by the charts before it is ever read, a wrong value
; in rt_last costs nothing, the bank checks rt_banked against its own record,
; and rt_jump is set or cleared every time "H" starts a countdown.
;
; ******************************************************************************

.segment "BSS"

rt_last:    .res 1                 ; The key that route_key_x16 saw on the
                                   ; previous iteration of the main loop. A key
                                   ; is reported on every iteration for as long
                                   ; as it is held down, so we only act when it
                                   ; changes

rt_shown:   .res 1                 ; The chart flag:
                                   ;
                                   ;   * 0 = a chart has just been drawn, and we
                                   ;     have not done anything to it yet
                                   ;
                                   ;   * 1 = we have dealt with this chart. On
                                   ;     the galactic chart, this also means
                                   ;     that the idle view buffer holds a clean
                                   ;     copy of it
                                   ;
                                   ; It is here rather than in the bank because
                                   ; gal_frame_x16 and loc_frame_x16 clear it
                                   ; from the screens bank

rt_banked:  .res 1                 ; Non-zero if there might be a banked route,
                                   ; so a chart that has just been drawn, or an
                                   ; "H", needs the bank to look at it

rt_jump:    .res 1                 ; Non-zero if the countdown that is running
                                   ; is for a jump along the banked route, so
                                   ; the crosshairs are to be put on its target
                                   ; when it ends

rt_jx:      .res 1                 ; The galactic x-coordinate to put the
                                   ; crosshairs on to select the target of that
                                   ; jump. This is the position that worked when
                                   ; "H" was pressed, which may be one unit off
                                   ; the system itself (see select)

rt_jy:      .res 1                 ; The galactic y-coordinate to put the
                                   ; crosshairs on to select the target of that
                                   ; jump

.segment "CODE"

; ******************************************************************************
;
;       Name: route_key_x16
;       Type: Subroutine
;   Category: Keyboard
;    Summary: Draw the banked route on a chart that has just been drawn, and
;             check for the route keys
;
; ------------------------------------------------------------------------------
;
; This routine is called by mkt_key_x16 on every iteration of the main loop
; while either chart is showing. It does two things.
;
; If a chart has just been drawn and there is a banked route, it calls the
; route bank to draw the route and select the next jump. The chart is complete
; by the time we get here, as TT22 and TT23 draw the whole chart on the
; iteration in which their key is pressed, and we are called on the next one.
;
; If "1" or "2" has just been pressed on the galactic chart, it calls the route
; bank to plot the safest or the shortest route. TT102 passes on the key for as
; long as it is held down, so we remember the last key we saw in rt_last and
; only act when it changes.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   T1                  The key that is being pressed, as an ASCII character, or
;                       0 if no key is being pressed
;
;   X, Y                The cursor key deltas from TT17, which TT102 goes on to
;                       use after we return to move the crosshairs
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   X, Y                X and Y are preserved
;
; ******************************************************************************

route_key_x16:

        lda     rt_shown           ; If we have already dealt with this chart,
        bne     @keys              ; jump to @keys to check for the route keys

        lda     rt_banked          ; This chart has just been drawn, so if there
        beq     @keys              ; is no banked route, there is nothing to
                                   ; draw on it, so jump to @keys

        phx                        ; Store the cursor key deltas on the stack,
        phy                        ; so we can preserve them through the call to
                                   ; the bank

        lda     #0                 ; Call route_body in the route bank with A =
        jsr     route_call         ; 0, to draw the banked route on the new
                                   ; chart. This sets rt_shown, or clears
                                   ; rt_banked, so we only do this once for each
                                   ; chart

        ply                        ; Restore the cursor key deltas from the
        plx                        ; stack

@keys:

        lda     T1                 ; Fetch the key that is being pressed into A

        cmp     rt_last            ; If this is the key that we saw on the
        beq     @r                 ; previous iteration, then it is still being
                                   ; held down and we have already dealt with
                                   ; it, so jump to @r to return from the
                                   ; subroutine

        sta     rt_last            ; This is a change of key (or a key being
                                   ; released), so store it in rt_last for next
                                   ; time

        cmp     #'W'               ; If "W" was pressed, jump to @dest to put
        beq     @dest              ; the crosshairs on the contract's
                                   ; destination, on either chart

        bit     QQ11               ; The route keys belong to the galactic
        bvc     @r                 ; chart, whose view type has bit 6 set, so if
                                   ; bit 6 of QQ11 is clear, jump to @r to
                                   ; return from the subroutine (BIT copies bit
                                   ; 6 into the V flag and leaves A alone)

        cmp     #'1'               ; If "1" was pressed, jump to @go to plot a
        beq     @go                ; route

        cmp     #'2'               ; If "2" was not pressed either, jump to @r
        bne     @r                 ; to return from the subroutine

@go:

        phx                        ; Store the cursor key deltas on the stack,
        phy                        ; so we can preserve them through the call to
                                   ; the bank

        and     #$03               ; The keys "1" and "2" are ASCII $31 and $32,
                                   ; so this sets A to 1 for "1" and 2 for "2"

        eor     #$03               ; And this swaps them over, to give the route
                                   ; mode: "1" is the safest route, which is
                                   ; mode 2, and "2" is the shortest route,
                                   ; which is mode 1

        jsr     route_call         ; Call route_body in the route bank with the
                                   ; mode in A, to plot the route

        ply                        ; Restore the cursor key deltas from the
        plx                        ; stack

@r:

        rts                        ; Return from the subroutine

@dest:

        phx                        ; Store the cursor key deltas on the stack,
        phy                        ; as for the route keys

        lda     #8                 ; Ask the contracts bank for the contract in
        jsr     con_call           ; hand's destination (request 8): A = 0 if
        beq     @nod               ; there is none, else its x in X and its y in
                                   ; Y (as Elite-A's W does)

        stx     QQ9                ; Put the crosshairs there
        sty     QQ10

        jsr     TT111              ; Select the system there, which snaps the
                                   ; crosshairs onto it, just as pressing "D"
                                   ; does

        jsr     TT103              ; And move the cursor sprite onto it

@nod:

        ply                        ; Restore the cursor key deltas from the
        plx                        ; stack

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: route_call
;       Type: Subroutine
;   Category: Charts
;    Summary: Call route_body in the route bank
;
; ------------------------------------------------------------------------------
;
; This is the stub for route_body. The shared bracket bank_call reads the three
; bytes that follow the JSR (the address to call and the bank it is in), maps
; that bank in, calls the address with A, X and Y intact, and maps the caller's
; bank back in.
;
; It is important that this is a subroutine of its own, called by a JSR. The
; bracket does NOT return to the instruction after the three bytes. It throws
; that return address away and returns to the caller of the stub instead, so
; that a stub is a complete routine in six bytes. If the bracket were inline
; in route_key_x16, where X and Y are still on the stack, it would return
; through those two bytes as if they were an address, and the game would
; crash.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The request:
;
;                         * 0 = a chart has just been drawn, so draw the banked
;                               route on it
;
;                         * 1 = the key for the shortest route was pressed
;
;                         * 2 = the key for the safest route was pressed
;
;                         * 3 = "H" was pressed, so select the next jump
;
;                         * 4 = a new game is starting, so forget the banked
;                               route
;
;                         * 5 = a galactic jump was re-aimed by a stale jump
;                               along the route, so put it back on the normal
;                               arrival if it landed on a system that it could
;                               never leave (gal_trap)
;
;                         * 6 = the contracts board: search from the present
;                               system to every system (shortest routes), with
;                               no target and nothing drawn
;
;                         * 7 = the contracts board: after request 6, the
;                               route to system X (rt_query)
;
;                         * 8 = the contracts board: after request 6, the
;                               present system's number, in A (r_src, found
;                               by that search)
;
; ******************************************************************************

route_call:

        jsr     bank_call          ; Call route_body in bank BANK_ROUTE,
                                   ; returning to our caller when it is done

        .word   route_body
        .byte   BANK_ROUTE

; ******************************************************************************
;
;       Name: hyp_sel_x16
;       Type: Subroutine
;   Category: Flight
;    Summary: Select the target of a hyperspace jump in the space view
;
; ------------------------------------------------------------------------------
;
; This replaces the call to TT111 at TTX110, which is where hyp goes when "H" is
; pressed in the space view. See the deep dive on who owns the jump.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   QQ15                The seeds of the target
;
;   QQ8(1 0)            The distance to the target
;
; ******************************************************************************

hyp_sel_x16:

        lda     rt_banked          ; If there might be a banked route, skip the
        bne     :+                 ; following

        stz     rt_jump            ; There is no banked route, so this jump is
                                   ; not along one

        jmp     TT111              ; Select the system nearest to the
                                   ; crosshairs, as the game always has, and
                                   ; return from the subroutine using a tail
                                   ; call

:

        lda     #3                 ; Call route_body in the route bank with A =
        jmp     route_call         ; 3, to select the next jump of the banked
                                   ; route, and return from the subroutine using
                                   ; a tail call (the bracket returns to the
                                   ; caller of the stub, which is our caller)

; ******************************************************************************
;
;       Name: hyp_selc_x16
;       Type: Subroutine
;   Category: Flight
;    Summary: Select the target of a hyperspace jump on a chart
;
; ------------------------------------------------------------------------------
;
; This replaces the call to hm in hyp, which is made when "H" is pressed on a
; chart. See the deep dive on who owns the jump.
;
; ******************************************************************************

hyp_selc_x16:

        lda     rt_banked          ; If there might be a banked route, skip the
        bne     :+                 ; following

        stz     rt_jump            ; There is no banked route, so this jump is
                                   ; not along one

        jmp     hm                 ; Select the system nearest to the
                                   ; crosshairs, as the game always has, and
                                   ; return from the subroutine using a tail
                                   ; call

:

        lda     #3                 ; Call route_body in the route bank with A =
        jsr     route_call         ; 3, to select the next jump of the banked
                                   ; route

        jmp     CLYNS              ; Clear the text rows, as hm does, ready for
                                   ; the "HYPERSPACE" message, and return from
                                   ; the subroutine using a tail call

; ******************************************************************************
;
;       Name: hyp_fuel_x16
;       Type: Subroutine
;   Category: Flight
;    Summary: Put the crosshairs on the target of the jump when the countdown
;             ends
;
; ------------------------------------------------------------------------------
;
; This replaces the first instruction of TT18, LDA QQ14, which is where we get
; to when the countdown ends. TT18 goes on to take the distance in QQ8 from the
; fuel, and then to enter hyp1 past its call to TT111, which takes our new
; coordinates from wherever the crosshairs are. For a jump along the banked
; route the crosshairs were put back where the commander had them when "H" was
; pressed, so this is where they have to go onto the target. See the deep dive
; on who owns the jump.
;
; The flag rt_jump can still be set when the galactic hyperdrive's countdown
; ends, if a countdown along the route was cancelled by docking before it. The
; jump is then aimed at the old route's target, so we arrive at whichever
; system of the new galaxy is nearest that point instead of the one nearest
; the middle of the chart, and that is left as it is. What is not left as it
; is, is the fuel: re-aiming measures the jump again, and a galactic jump
; takes no fuel. Its distance in QQ8 is zero, which no other jump's can be
; (hyp will not start a jump to the present system), so a zero distance is put
; back after the re-aiming. And the arrival is only left re-aimed if it is a
; system that we can leave: see gal_trap.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The fuel level in QQ14, as the instruction we replace
;                       would have left it
;
; ******************************************************************************

hyp_fuel_x16:

        lda     rt_jump            ; If this jump is not along the banked route,
        beq     :+                 ; skip the following

        stz     rt_jump            ; This is the one time that we do this for
                                   ; this jump

        lda     QQ8                ; Set A to zero if the jump's distance is
        ora     QQ8+1              ; zero, which means that it is a galactic
        pha                        ; jump, and keep it on the stack

        lda     rt_jx              ; Put the crosshairs on the position that
        sta     QQ9                ; selected the target when "H" was pressed
        lda     rt_jy
        sta     QQ10

        jsr     TT111              ; Select the target again, which moves the
                                   ; crosshairs onto it, and sets QQ8 to its
                                   ; distance

        pla                        ; If the distance was not zero, this is a
        bne     :+                 ; jump along the route, so skip the following

        lda     #5                 ; This is a galactic jump. Call route_body
        jsr     route_call         ; in the route bank with A = 5, which puts
                                   ; the arrival back on the normal one if the
                                   ; re-aiming landed it on a system that it
                                   ; could never leave (see gal_trap)

        stz     QQ8                ; Set the jump's distance back to zero, so
        stz     QQ8+1              ; that it takes no fuel

:

        lda     QQ14               ; Fetch the fuel level, which is the
                                   ; instruction that we replaced

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: route_reset_x16
;       Type: Subroutine
;   Category: Start and end
;    Summary: Forget the banked route at the start of a new game
;
; ------------------------------------------------------------------------------
;
; This replaces the call to msblob in QU5, which every new game passes through:
; after a death, by way of the title screen, and after loading a commander from
; disc. See the deep dive on the banked route.
;
; ******************************************************************************

route_reset_x16:

        lda     #4                 ; Call route_body in the route bank with A =
        jsr     route_call         ; 4, to forget the banked route

        jmp     msblob             ; Reset the dashboard's missile indicators,
                                   ; which is the call that we replaced, and
                                   ; return from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: Route bank header
;       Type: Variable
;   Category: Charts
;    Summary: The load address of the route bank
;
; ******************************************************************************

.segment "ROUTEHDR"

        .word   $A000              ; The two-byte header of ROUTE.BIN, which
                                   ; tells the KERNAL's LOAD where to put the
                                   ; rest of the file. $A000 is the start of the
                                   ; banked RAM window

; ******************************************************************************
;
;       Name: Route workspace (route bank)
;       Type: Workspace
;   Category: Charts
;    Summary: The system cache, the search arrays and the route on show
;
; ------------------------------------------------------------------------------
;
; This workspace follows the code in the route bank's RAM, but it is not part
; of ROUTE.BIN, so its contents are whatever was last left there. Everything in
; it is set before it is read.
;
; The arrays have one entry for each of the galaxy's 256 systems, indexed by
; system number.
;
; ******************************************************************************

.segment "ROUTEBSS"

rx:         .res 256               ; The galactic x-coordinate of each system (0
                                   ; to 255)

ry:         .res 256               ; The galactic y-coordinate of each system (0
                                   ; to 255). The chart shows this halved

rrisk:      .res 256               ; The danger weight of each system, from
                                   ; risk_tab, which depends on its government

c0:         .res 256               ; The low byte of each system's cost: the low
                                   ; byte of the distance for a shortest route,
                                   ; or the number of jumps for a safest route

c1:         .res 256               ; The middle byte of each system's cost: the
                                   ; high byte of the distance for a shortest
                                   ; route, or the low byte of the danger for a
                                   ; safest route

c2:         .res 256               ; The high byte of each system's cost: the
                                   ; number of jumps for a shortest route, or
                                   ; the high byte of the danger for a safest
                                   ; route

rprev:      .res 256               ; The number of the system that each system
                                   ; is reached from on the cheapest route found
                                   ; so far. Following these back from any
                                   ; closed system leads to the present system

rdone:      .res 256               ; The state of each system in the search: 0
                                   ; for unseen, RT_OPEN or RT_CLOSED

path:       .res RT_PATH_MAX       ; The route that is on show, as a list of
                                   ; system numbers that starts with the system
                                   ; the route ends at and works back to the
                                   ; present system

plast:      .res 1                 ; The index in path of the present system,
                                   ; which is the last entry. This is also the
                                   ; number of jumps in the route

r_req:      .res 1                 ; The request that route_body was called
                                   ; with: 0 for a chart that has just been
                                   ; drawn, or the mode of the route key that
                                   ; was pressed

r_lo:       .res 1                 ; The first pixel row that a block may be
                                   ; drawn on

r_hi:       .res 1                 ; The first pixel row past the last one that
                                   ; a block may be drawn on

r_sx:       .res 1                 ; The galactic x-coordinate of the system
                                   ; that select is to put the crosshairs on

r_sy:       .res 1                 ; The galactic y-coordinate of the system
                                   ; that select is to put the crosshairs on

r_lx:       .res 1                 ; The x-coordinate of the next jump on the
                                   ; short-range chart

r_ly:       .res 1                 ; The y-coordinate of the next jump on the
                                   ; short-range chart

r_p0:       .res 1                 ; The low byte of the result of sq8

r_rt:       .res 1                 ; The root being built up by isqrt16

r_r0:       .res 1                 ; The low byte of the remainder in isqrt16

r_r1:       .res 1                 ; The high byte of the remainder in isqrt16

r_col:      .res 1                 ; The palette slot of the route being
                                   ; plotted, which also says what kind of route
                                   ; it is: 3 shortest, 4 safest, 15 no route

r_pi:       .res 1                 ; Storage for an index into path while we
                                   ; call a routine that corrupts X

r_x0:       .res 1                 ; The left column of a block

r_x1:       .res 1                 ; The right column of a block

r_row:      .res 1                 ; The pixel row of a block that we are
                                   ; drawing

r_cnt:      .res 1                 ; The number of rows of a block still to draw

r_dist:     .res 2                 ; The length of the route, in units of 0.1
                                   ; light years (16-bit)

r_q15:      .res 6                 ; Storage for the target's seeds from QQ15,
                                   ; while we print the name of the next jump

r_nd:       .res 1                 ; Non-zero if num is to print its number with
                                   ; one decimal place

rw:         .res 6                 ; The three 16-bit seeds that twist works on,
                                   ; low byte first: s0 in rw+0 and rw+1, s1 in
                                   ; rw+2 and rw+3, s2 in rw+4 and rw+5

r_mode:     .res 1                 ; The route mode: 1 for shortest, 2 for
                                   ; safest

r_dst:      .res 1                 ; The number of the system that the route is
                                   ; to, which is the target

r_src:      .res 1                 ; The number of the present system

r_end:      .res 1                 ; The number of the system that the drawn
                                   ; route ends at, which is the target unless
                                   ; there is no route

r_u:        .res 1                 ; The number of the system that the search
                                   ; has just closed

r_ux:       .res 1                 ; The x-coordinate of system r_u (or of the
                                   ; target, when we are looking for the system
                                   ; nearest to it)

r_uy:       .res 1                 ; The y-coordinate of system r_u (or of the
                                   ; target)

r_dx:       .res 1                 ; The horizontal distance dx between two
                                   ; systems

r_found:    .res 1                 ; Non-zero if the pick step found an open
                                   ; system

r_s0:       .res 1                 ; The low byte of dx^2 + (dy / 2)^2

r_s1:       .res 1                 ; The high byte of dx^2 + (dy / 2)^2

r_e0:       .res 1                 ; The cost of one jump (low byte)

r_e1:       .res 1                 ; The cost of one jump (middle byte)

r_e2:       .res 1                 ; The cost of one jump (high byte)

r_n0:       .res 1                 ; The cost of a system by way of the jump
                                   ; being relaxed (low byte). Also num's number
                                   ; (low byte)

r_n1:       .res 1                 ; The cost of a system by way of the jump
                                   ; being relaxed (middle byte). Also num's
                                   ; number (high byte)

r_n2:       .res 1                 ; The cost of a system by way of the jump
                                   ; being relaxed (high byte)

r_b0:       .res 1                 ; The lowest cost found so far by the pick
                                   ; step (low byte)

r_b1:       .res 1                 ; The lowest cost found so far by the pick
                                   ; step (middle byte)

r_b2:       .res 1                 ; The lowest cost found so far by the pick
                                   ; step (high byte)

r_t0:       .res 1                 ; Temporary storage

r_t1:       .res 1                 ; Temporary storage

.segment "ROUTEBANK"

; ******************************************************************************
;
;       Name: Banked route
;       Type: Variable
;   Category: Charts
;    Summary: The banked route
;
; ------------------------------------------------------------------------------
;
; These variables are in the part of the bank that is loaded from ROUTE.BIN,
; rather than in the workspace that follows it, so that they are zero when the
; game starts and there is no banked route. See the deep dive on the banked
; route.
;
; ******************************************************************************

b_valid:    .byte 0                ; Non-zero if a route is banked

b_mode:     .byte 0                ; The mode of the banked route: 1 for
                                   ; shortest, 2 for safest

b_dst:      .byte 0                ; The number of the system that the banked
                                   ; route is to

b_gal:      .byte 0, 0             ; The first of the three seeds of the galaxy
                                   ; that the banked route is in, which is
                                   ; different in each of the eight galaxies

b_src:      .byte 0                ; The number of the present system when the
                                   ; next jump was last worked out. If we are
                                   ; still there when "H" is pressed, the next
                                   ; jump is still good

b_nx:       .byte 0                ; The galactic x-coordinate of the next jump
                                   ; on the banked route

b_ny:       .byte 0                ; The galactic y-coordinate of the next jump
                                   ; on the banked route

; ******************************************************************************
;
;       Name: rt_query
;       Type: Subroutine
;   Category: Charts
;    Summary: The contracts board: the route from the present system to system
;             X, from the last search
;
; ------------------------------------------------------------------------------
;
; Request 7, after request 6 has searched from the present system to every
; system. The shortest route's cost is its jumps in the high byte and its
; distance in the two below, in the chart's units, which are about 0.4 light
; years each (TT111's QQ8 is four times as many tenths of a light year).
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The number of the system
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The number of jumps, 0 for the present system, or $FF
;                       if no route reaches it
;
;   (Y X)               The route's distance, in chart units
;
; ******************************************************************************

rt_query:

        lda     rdone,x            ; If the search did not close this system,
        cmp     #RT_CLOSED         ; no route reaches it, so return from the
        beq     :+                 ; subroutine with A = $FF
        lda     #$FF
        rts

:

        lda     c1,x               ; Set Y to the high byte of the distance
        tay

        lda     c0,x               ; Stack the low byte of the distance
        pha

        lda     c2,x               ; Set A to the number of jumps

        plx                        ; Set X to the low byte of the distance

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: gal_trap
;       Type: Subroutine
;   Category: Charts
;    Summary: Put a re-aimed galactic arrival back on the normal one if it
;             landed on a system that it could never leave
;
; ------------------------------------------------------------------------------
;
; A galactic jump arrives at the system nearest the middle of the new chart.
; When a jump along the banked route was cancelled by docking, hyp_fuel_x16
; re-aims the next galactic jump at the old route's target instead, and that
; arrival is left as it is. But four galaxies have systems that no jump can
; reach, and three of them sell no galactic hyperdrive, which needs a tech
; level of 10: a commander who arrived there could never leave, and a save
; made there would be a dead end. So if the re-aimed arrival is one of those
; three, we put it back on the normal arrival.
;
; The others that no jump can reach are left alone, as each can be left: Ditere
; in galaxy 3 (tech level 10) is paired with Atlaar, Estebiin in galaxy 6 (12)
; with Tetier, and the island of 27 systems in galaxy 7 has several of 10 and
; more, reached with trade on the island to raise the money.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   (QQ9, QQ10)         The re-aimed arrival, as TT111 selected it
;
;   (QQ0, QQ1)          The normal arrival, which the galactic jump has
;                       already made the present system
;
; ******************************************************************************

gal_trap:

        ldx     #TRAP_N*3-3        ; Set X to the offset of the last entry in
                                   ; trap_tab

@t:

        lda     GCNT               ; If this entry is not in the galaxy that
        and     #7                 ; we are arriving in, jump to @next
        cmp     trap_tab,x
        bne     @next

        lda     trap_tab+1,x       ; If its x-coordinate is not the arrival's,
        cmp     QQ9                ; jump to @next
        bne     @next

        lda     trap_tab+2,x       ; If its y-coordinate is the arrival's, jump
        cmp     QQ10               ; to @trap
        beq     @trap

@next:

        dex                        ; Move X on to the entry before, and loop
        dex                        ; back until we have checked them all
        dex
        bpl     @t

        rts                        ; The arrival is not one of them, so return
                                   ; from the subroutine

@trap:

        lda     QQ0                ; Put the crosshairs back on the present
        sta     QQ9                ; system, which is the normal arrival
        lda     QQ1
        sta     QQ10

        jmp     TT111              ; Select it again, which puts its seeds back
                                   ; in QQ15, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: trap_tab
;       Type: Variable
;   Category: Charts
;    Summary: The systems that no jump can reach and that sell no galactic
;             hyperdrive, as galaxy number (0 to 7) and chart coordinates
;
; ******************************************************************************

trap_tab:

        .byte   7, 16, 255         ; Oresrati, galaxy 8, alone, tech level 5

        .byte   5, 211, 180        ; Beanxeat, galaxy 6, tech level 9, paired
                                   ; with Qutius

        .byte   5, 213, 199        ; Qutius, galaxy 6, tech level 3

TRAP_N = 3                         ; The number of entries in trap_tab

; ******************************************************************************
;
;       Name: route_body (Part 1 of 7)
;       Type: Subroutine
;   Category: Charts
;    Summary: Plot a route: build the system cache
;
; ------------------------------------------------------------------------------
;
; This is the main routine of the route bank. It is called through route_call
; when a chart has just been drawn and there is a banked route, and when a
; route key is pressed on the galactic chart, and it does the following:
;
;   * Part 1 builds the cache of every system's coordinates and danger
;
;   * Part 2 finds the present system, and works out from the request which
;     system the route is to and what kind of route it is
;
;   * Part 3 is the pick step of the search
;
;   * Part 4 is the relax step of the search
;
;   * Part 5 works out where the route ends and what colour it is
;
;   * Part 6 draws the route, banks it and places the crosshairs, or, for an
;     "H", selects the next jump
;
;   * Part 7 (which is the summary routine) prints the text rows
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The request:
;
;                         * 0 = a chart has just been drawn, so draw the banked
;                               route on it
;
;                         * 1 = the key for the shortest route was pressed
;
;                         * 2 = the key for the safest route was pressed
;
;                         * 3 = "H" was pressed, so select the next jump of the
;                               banked route, or the system nearest to the
;                               crosshairs if there is no banked route after all
;
;                         * 4 = a new game is starting, so forget the banked
;                               route
;
;                         * 5 = a galactic jump was re-aimed by a stale jump
;                               along the route, so put it back on the normal
;                               arrival if it landed on a system that it could
;                               never leave (gal_trap)
;
;                         * 6 = the contracts board: search from the present
;                               system to every system (shortest routes), with
;                               no target and nothing drawn
;
;                         * 7 = the contracts board: after request 6, the
;                               route to system X (rt_query)
;
;                         * 8 = the contracts board: after request 6, the
;                               present system's number, in A (r_src)
;
;   (QQ9, QQ10)         The galactic coordinates of the crosshairs
;
; ******************************************************************************

route_body:

        sta     r_req              ; Store the request in r_req

        cmp     #7                 ; If this is the contracts board asking
        bne     :+                 ; about one system, jump to rt_query to
        jmp     rt_query           ; answer from the last search, returning
                                   ; from the subroutine using a tail call (the
                                   ; cache must not be rebuilt: it holds the
                                   ; search)
:

        cmp     #8                 ; If this is the contracts board asking for
        bne     :+                 ; the present system's number, return it
        lda     r_src              ; from the last search (the cache must not
        rts                        ; be rebuilt, as above)

:

        cmp     #5                 ; If this is the galactic arrival's check,
        bne     :+                 ; jump to gal_trap to make it, returning
        jmp     gal_trap           ; from the subroutine using a tail call, as
                                   ; it needs no cache either
:

        cmp     #4                 ; If this is not the start of a new game,
        bne     :+                 ; skip the following jump

        jmp     forget             ; A new game is starting, so forget the
                                   ; banked route, and return from the
                                   ; subroutine using a tail call. We do this
                                   ; before anything else, as there is no need
                                   ; for the cache

:

                                   ; We start by building the cache. The 256
                                   ; systems of a galaxy are generated from the
                                   ; three 16-bit seeds of system 0 in QQ21, by
                                   ; twisting the seeds four times to get from
                                   ; each system to the next, so we copy the
                                   ; seeds into rw and twist our own copy, which
                                   ; leaves the game's seeds alone

        ldx     #5                 ; Copy the six bytes of the galaxy's seeds
                                   ; from QQ21 to rw

:

        lda     QQ21,x
        sta     rw,x

        dex
        bpl     :-

        ldx     #0                 ; Set X to the number of the system whose
                                   ; seeds are in rw, starting with system 0

@sys:

        lda     rw+3               ; The system's galactic x-coordinate is
        sta     rx,x               ; s1_hi, so store it in rx

        lda     rw+1               ; The system's galactic y-coordinate is
        sta     ry,x               ; s0_hi, so store it in ry

        lda     rw+2               ; The system's government is bits 3 to 5 of
        lsr     a                  ; s1_lo, so shift them down into bits 0 to 2
        lsr     a                  ; and clear the rest to get a government of 0
        lsr     a                  ; to 7 in A
        and     #7

        tay                        ; Look up the danger weight for this
        lda     risk_tab,y         ; government and store it in rrisk
        sta     rrisk,x

        stz     rdone,x            ; Mark the system as unseen, ready for the
                                   ; search

        ldy     #4                 ; Twist the seeds four times, to get the
                                   ; seeds of the next system

@tw:

        jsr     twist

        dey
        bne     @tw

        inx                        ; Move on to the next system, looping back
        bne     @sys               ; until X wraps round to 0, by which time we
                                   ; have done all 256

; ******************************************************************************
;
;       Name: route_body (Part 2 of 7)
;       Type: Subroutine
;   Category: Charts
;    Summary: Plot a route: find the present system, and work out which route
;             is wanted
;
; ------------------------------------------------------------------------------
;
; The game does not keep the number of the present system, only its coordinates
; in (QQ0, QQ1), so we look the coordinates up in the cache.
;
; A few systems share their coordinates with another system. TT111 works
; through the systems in order and only changes its mind for a system that is
; strictly nearer, so where two systems share their coordinates it always picks
; the one with the lower number, and that is the only one of the two that the
; game can ever put us in. So we take the first match.
;
; We then work out the destination and the mode of the route that is wanted.
; For a chart that has just been drawn, they are those of the banked route. For
; a route key, they depend on where the crosshairs are, as set out in the deep
; dive on the banked route.
;
; ******************************************************************************

        ldx     #0                 ; Set X to the number of the system to check,
                                   ; starting with system 0

@fs:

        lda     rx,x               ; If this system's x-coordinate is not ours,
        cmp     QQ0                ; jump to @fn to move on to the next system
        bne     @fn

        lda     ry,x               ; If this system's y-coordinate is ours too,
        cmp     QQ1                ; then this is the present system, so jump to
        beq     @fgot              ; @fgot

@fn:

        inx                        ; Move on to the next system, looping back
        bne     @fs                ; until we have checked all 256

        jmp     jump_plain         ; No system has our coordinates, which should
                                   ; never happen, so forget any banked route,
                                   ; so that we are not called again, and return
                                   ; from the subroutine using a tail call (for
                                   ; an "H", this also selects the system
                                   ; nearest to the crosshairs)

@fgot:

        stx     r_src              ; Store the present system's number in r_src

        lda     r_req              ; If this is the contracts board's search,
        cmp     #6                 ; jump to @all to start it, as there is no
        bne     :+                 ; banked route or key to think about
        jmp     @all

:

        lda     r_req              ; If this is a chart that has just been
        beq     @chart             ; drawn, jump to @chart

        cmp     #3                 ; If this is a request from a route key, jump
        bne     @key               ; to @key

                                   ; "H" was pressed, so we select the next jump
                                   ; of the banked route

        jsr     banked_ok          ; If there is no banked route in this galaxy,
        bcs     :+                 ; jump to jump_plain to forget it and select
                                   ; the system nearest to the crosshairs

        jmp     jump_plain

:

        lda     b_dst              ; If we are at the destination, which can
        cmp     r_src              ; happen if no chart has been opened since we
        bne     :+                 ; arrived, the route is complete, so jump to
                                   ; jump_plain

        jmp     jump_plain

:

        sta     r_dst              ; The route is to the banked destination and
        lda     b_mode             ; of the banked kind
        sta     r_mode

        lda     b_src              ; If the next jump was worked out from the
        cmp     r_src              ; system we are in now, it is still good, so
        beq     :+                 ; skip the following jump

        jmp     @new               ; We have moved since the next jump was
                                   ; worked out, so jump to @new to work the
                                   ; route out again (it is too far for a
                                   ; branch)

:

        jmp     jump_have          ; Jump to jump_have to select the next jump,
                                   ; and return from the subroutine using a tail
                                   ; call

@chart:

                                   ; This is a chart that has just been drawn,
                                   ; so the route that is wanted is the banked
                                   ; one

        jsr     banked_ok          ; If there is a banked route in this galaxy,
        bcs     :+                 ; skip the following jump

        jmp     unbank             ; There is no banked route here (rt_banked
                                   ; was wrong, or we have changed galaxy), so
                                   ; forget it and return from the subroutine
                                   ; using a tail call

:

        lda     b_mode             ; The route is of the banked kind
        sta     r_mode

        lda     b_dst              ; The route is to the banked destination
        sta     r_dst

        cmp     r_src              ; If we are not at the destination, jump to
        bne     @new               ; @new to plot the route

        jmp     arrived            ; We have arrived, so say so, forget the
                                   ; route, and return from the subroutine using
                                   ; a tail call

@key:

        sta     r_mode             ; A route key was pressed, and the request is
                                   ; the mode of the route, so store it in
                                   ; r_mode

        jsr     TT111              ; Select the system nearest to the
                                   ; crosshairs, just as pressing "D" does. This
                                   ; sets ZZ to the system's number, and it
                                   ; moves the crosshairs' coordinates in (QQ9,
                                   ; QQ10) onto the system

        lda     ZZ                 ; Store the system's number in r_dst for now.
        sta     r_dst              ; We do this straight away, as ZZ is used for
                                   ; other things by the routines we call

        jsr     TT103              ; Move the cursor sprite to the new
                                   ; crosshairs' coordinates, so it snaps onto
                                   ; the system

        jsr     banked_ok          ; If there is no banked route in this galaxy,
        bcc     @fresh             ; then the crosshairs are on the destination
                                   ; of a new route, so jump to @fresh

                                   ; There is a banked route, so we check
                                   ; whether the crosshairs are on the present
                                   ; system, which is where they are after a
                                   ; jump, or on the terminus, which is where a
                                   ; route key leaves them. If they are, the key
                                   ; is about the banked route. We compare
                                   ; coordinates rather than system numbers, as
                                   ; that is what the crosshairs have

        ldx     r_dst              ; If the crosshairs are on the present
        lda     rx,x               ; system, jump to @parked
        cmp     QQ0
        bne     @tm

        lda     ry,x
        cmp     QQ1
        beq     @parked

@tm:

        ldy     b_dst              ; If the crosshairs are not on the terminus
        lda     rx,x               ; of the banked route either, then the
        cmp     rx,y               ; commander has aimed them at a new
        bne     @fresh             ; destination, so jump to @fresh

        lda     ry,x
        cmp     ry,y
        bne     @fresh

@parked:

        lda     r_mode             ; If the key is for the other kind of route,
        cmp     b_mode             ; jump to @resume to switch the banked route
        bne     @resume            ; to that kind

        jmp     cancel             ; The key is for the kind of route that is
                                   ; banked, so clear the route and return from
                                   ; the subroutine using a tail call

@resume:

        lda     b_dst              ; The route is to the banked destination, in
        sta     r_dst              ; the mode that the key asks for

@fresh:

        lda     r_dst              ; If the route is to somewhere other than the
        cmp     r_src              ; present system, jump to @new to plot it
        bne     @new

        rts                        ; The crosshairs are on the present system
                                   ; and there is nowhere to go, so return from
                                   ; the subroutine

        ; (the contracts board's search starts here: request 6)

@all:

        lda     #1                 ; The board wants the shortest routes, which
        sta     r_mode             ; cost jumps first and then distance

@new:

        ldx     r_src              ; Start the search by giving the present
        stz     c0,x               ; system a cost of zero and marking it as
        stz     c1,x               ; open. It is the only open system, so the
        stz     c2,x               ; pick step will close it first

        lda     #RT_OPEN
        sta     rdone,x

; ******************************************************************************
;
;       Name: route_body (Part 3 of 7)
;       Type: Subroutine
;   Category: Charts
;    Summary: Plot a route: the pick step of the search
;
; ------------------------------------------------------------------------------
;
; Find the open system with the lowest cost and close it. Its cost is now final,
; because every other open system already costs at least as much, and any route
; to it that we have yet to find would have to pass through one of them.
;
; The search ends when the system we close is the target, or when there are no
; open systems left.
;
; ******************************************************************************

@pick:

        lda     #$FF               ; Set the lowest cost so far in (r_b2 r_b1
        sta     r_b0               ; r_b0) to the largest possible cost, so the
        sta     r_b1               ; first open system we find is bound to beat
        sta     r_b2               ; it

        stz     r_found            ; Clear r_found, as we have not found an open
                                   ; system yet

        ldx     #0                 ; Set X to the number of the system to check,
                                   ; starting with system 0

@pk:

        lda     rdone,x            ; If this system is not open, jump to @pkn to
        cmp     #RT_OPEN           ; move on to the next system
        bne     @pkn

                                   ; We now compare this system's cost with the
                                   ; lowest so far, from the high byte down, and
                                   ; jump to @take if it is lower, or to @pkn if
                                   ; it is not

        lda     c2,x               ; If the high byte of the cost is lower, this
        cmp     r_b2               ; system is cheaper, so jump to @take
        bcc     @take

        bne     @pkn               ; If the high byte is higher, this system is
                                   ; dearer, so jump to @pkn

        lda     c1,x               ; The high bytes match, so do the same with
        cmp     r_b1               ; the middle bytes
        bcc     @take

        bne     @pkn

        lda     c0,x               ; The middle bytes match too, so compare the
        cmp     r_b0               ; low bytes. If this system's is the same or
        bcs     @pkn               ; higher, it is no cheaper, so jump to @pkn.
                                   ; That way the system with the lowest number
                                   ; wins a tie

@take:

        lda     c0,x               ; This is the cheapest open system so far, so
        sta     r_b0               ; copy its cost into (r_b2 r_b1 r_b0)
        lda     c1,x
        sta     r_b1
        lda     c2,x
        sta     r_b2

        stx     r_u                ; Store its number in r_u

        lda     #1                 ; Set r_found, as we have found an open
        sta     r_found            ; system

@pkn:

        inx                        ; Move on to the next system, looping back
        bne     @pk                ; until we have checked all 256

        lda     r_found            ; If we found an open system, skip the
        bne     :+                 ; following jump

        jmp     @done              ; There are no open systems left, so we have
                                   ; closed every system that can be reached
                                   ; from here. Jump to @done in part 5 (it is
                                   ; too far for a branch)

:

        ldx     r_u                ; Close the cheapest open system, whose
        lda     #RT_CLOSED         ; number is in r_u
        sta     rdone,x

        lda     r_req              ; The contracts board's search has no
        cmp     #6                 ; target: it goes on until it has closed
        beq     :+                 ; every system it can reach

        cpx     r_dst              ; If this is not the target, skip the
        bne     :+                 ; following jump

        jmp     @done              ; We have closed the target, so we have the
                                   ; best route to it and the search is over.
                                   ; Jump to @done in part 5

:

        lda     rx,x               ; Store the coordinates of the system we have
        sta     r_ux               ; just closed in (r_ux, r_uy), ready for the
        lda     ry,x               ; relax step
        sta     r_uy

; ******************************************************************************
;
;       Name: route_body (Part 4 of 7)
;       Type: Subroutine
;   Category: Charts
;    Summary: Plot a route: the relax step of the search
;
; ------------------------------------------------------------------------------
;
; For every system that is one jump from the system we have just closed (whose
; number is in r_u), work out the cost of reaching it by way of that system,
; and if this is cheaper than the cost we have for it, take the new cost.
;
; This is the inner loop of the search, so the tests are in the order that
; throws out the most systems soonest. Closed systems go first, then systems
; that are too far away horizontally, which is most of them, and only the few
; that are left get as far as the squares.
;
; ******************************************************************************

        ldy     #0                 ; Set Y to the number of the system to check,
                                   ; starting with system 0

@rl:

        lda     rdone,y            ; If this system is closed then its cost is
        cmp     #RT_CLOSED         ; final (and this also rules out the system
        beq     @rnj               ; we have just closed), so jump to @rn, by
                                   ; way of @rnj, to move on to the next system

        lda     rx,y               ; Set A = this system's x-coordinate - r_ux
        sec
        sbc     r_ux

        bcs     :+                 ; If the subtraction did not underflow then A
                                   ; is positive, so skip the following

        eor     #$FF               ; Negate A using two's complement, so A =
        adc     #1                 ; |dx|. The C flag is clear at this point, so
                                   ; we add 1 rather than 0

:

        cmp     #RT_REACH          ; If dx >= 18 then this system is out of
        bcs     @rnj               ; range, so jump to @rn, by way of @rnj, to
                                   ; move on to the next system

        sta     r_dx               ; Store dx in r_dx

        lda     ry,y               ; Set A = |this system's y-coordinate - r_uy|
        sec                        ; in the same way
        sbc     r_uy

        bcs     :+

        eor     #$FF
        adc     #1

:

        lsr     a                  ; Halve it, as the game does, to give dy / 2
                                   ; (the galaxy is twice as wide as it is tall)

        cmp     #RT_REACH          ; If dy / 2 < 18 then the system might be in
        bcc     :+                 ; range, so skip the following jump

@rnj:

        jmp     @rn                ; This system is closed or out of range, so
                                   ; jump to @rn to move on to the next system
                                   ; (@rn is too far for the branches above to
                                   ; reach)

:

        tax                        ; Set (r_s1 r_s0) = (dy / 2)^2, from the
        lda     sq_lo,x            ; table of squares
        sta     r_s0
        lda     sq_hi,x
        sta     r_s1

        ldx     r_dx               ; Set (r_s1 r_s0) = (r_s1 r_s0) + dx^2, which
        clc                        ; is dx^2 + (dy / 2)^2
        lda     sq_lo,x
        adc     r_s0
        sta     r_s0
        lda     sq_hi,x
        adc     r_s1
        sta     r_s1

        lda     r_s0               ; If (r_s1 r_s0) >= 324 then the system is
        cmp     #<RT_RANGE2        ; out of range, so jump to @rn, by way of
        lda     r_s1               ; @rnj, to move on to the next system. We do
        sbc     #>RT_RANGE2        ; the 16-bit comparison by subtracting and
        bcs     @rnj               ; throwing the result away, keeping only the
                                   ; C flag

                                   ; This system is one jump away, so we now
                                   ; work out the cost of that jump in (r_e2
                                   ; r_e1 r_e0), which depends on the route mode

        lda     r_mode             ; If this is a safest route, jump to @safe
        cmp     #2
        beq     @safe

                                   ; For a shortest route, a jump costs one jump
                                   ; in the high byte, and its distance in the
                                   ; low bytes. The distance is the integer
                                   ; square root of (r_s1 r_s0), as in TT111,
                                   ; which we find by working down the table of
                                   ; squares to the largest one that fits

        ldx     #RT_REACH-1        ; Start with the largest root that is in
                                   ; range, which is 17

@sqr:

        lda     r_s1               ; If X^2 > (r_s1 r_s0) then X is too big to
        cmp     sq_hi,x            ; be the root, so jump to @sqd to try the
        bcc     @sqd               ; next one down. If X^2 <= (r_s1 r_s0) then X
                                   ; is the root, so jump to @sqk

        bne     @sqk

        lda     r_s0
        cmp     sq_lo,x
        bcs     @sqk

@sqd:

        dex                        ; Try the next root down. This always ends,
        bpl     @sqr               ; as 0^2 fits in anything

@sqk:

        stx     r_e0               ; Set (r_e2 r_e1 r_e0) = (1, 0, root)
        stz     r_e1
        lda     #1
        sta     r_e2

        bra     @add               ; Jump to @add to add this to the cost

@safe:

        lda     #1                 ; For a safest route, a jump costs the danger
        sta     r_e0               ; of the system we arrive in, in the high
        lda     rrisk,y            ; bytes, and one jump in the low byte, so set
        sta     r_e1               ; (r_e2 r_e1 r_e0) = (0, danger, 1)
        stz     r_e2

@add:

        ldx     r_u                ; Set (r_n2 r_n1 r_n0) = the cost of the
        clc                        ; system we have just closed + (r_e2 r_e1
        lda     c0,x               ; r_e0), which is the cost of reaching this
        adc     r_e0               ; system by way of that one. The two kinds of
        sta     r_n0               ; cost are laid out so that the carries work
        lda     c1,x               ; for both (see the deep dive on the search)
        adc     r_e1
        sta     r_n1
        lda     c2,x
        adc     r_e2
        sta     r_n2

        lda     rdone,y            ; If this system is unseen then it has no
        beq     @set               ; cost yet, so jump to @set to give it this
                                   ; one

                                   ; Otherwise the system is open, so we compare
                                   ; the new cost with the one it has, from the
                                   ; high byte down, and jump to @set if the new
                                   ; one is lower, or to @rn if it is not

        lda     r_n2
        cmp     c2,y
        bcc     @set

        bne     @rn

        lda     r_n1
        cmp     c1,y
        bcc     @set

        bne     @rn

        lda     r_n0
        cmp     c0,y
        bcs     @rn

@set:

        lda     r_n0               ; Give this system the new cost
        sta     c0,y
        lda     r_n1
        sta     c1,y
        lda     r_n2
        sta     c2,y

        lda     r_u                ; Record that the way to this system is from
        sta     rprev,y            ; the system we have just closed

        lda     #RT_OPEN           ; Mark this system as open (it may be
        sta     rdone,y            ; already)

@rn:

        iny                        ; Move on to the next system, and if Y has
        beq     :+                 ; wrapped round to 0 then we have checked all
                                   ; 256, so skip the following jump

        jmp     @rl                ; Loop back to @rl to check the next system
                                   ; (it is too far for a branch)

:

        jmp     @pick              ; We have relaxed every system that is one
                                   ; jump away, so loop back to @pick in part 3
                                   ; for the next step of the search

; ******************************************************************************
;
;       Name: route_body (Part 5 of 7)
;       Type: Subroutine
;   Category: Charts
;    Summary: Plot a route: work out where the route ends and what colour it is
;
; ------------------------------------------------------------------------------
;
; If the target has been closed, the route ends there and its colour is the one
; for its mode.
;
; If it has not, then it cannot be reached, and we end the route at the closed
; system that is nearest to the target instead. "Nearest" here is measured as
; |dx| + |dy| / 2, which is the distance on the chart if we could only move
; along its rows and columns. It is not quite the game's distance, but we only
; want to show which way the target lies and how far we can get towards it.
; The total can be as much as 255 + 127, so it needs nine bits.
;
; ******************************************************************************

@done:

        lda     r_req              ; If this is the contracts board's search,
        cmp     #6                 ; the search is all it wanted: return from
        bne     :+                 ; the subroutine, leaving every system's
        rts                        ; jumps and distance in c2 and (c1 c0), and
                                   ; rdone saying which were reached
:

        ldx     r_dst              ; If the target has not been closed, jump to
        lda     rdone,x            ; @none as there is no route to it
        cmp     #RT_CLOSED
        bne     @none

        stx     r_end              ; The route ends at the target

        lda     r_mode             ; Set A to the palette slot for this mode,
        clc                        ; which is slot 3 (yellow) for mode 1, the
        adc     #2                 ; shortest route, and slot 4 (green) for mode
                                   ; 2, the safest route

        bra     @col               ; Jump to @col to store the slot

@none:

        lda     rx,x               ; Store the target's coordinates in (r_ux,
        sta     r_ux               ; r_uy) (X still holds its number)
        lda     ry,x
        sta     r_uy

        lda     #$FF               ; Set the smallest distance so far in (r_b1
        sta     r_b0               ; r_b0) to a value bigger than any distance
        sta     r_b1               ; can be

        ldx     #0                 ; Set X to the number of the system to check,
                                   ; starting with system 0

@nr:

        lda     rdone,x            ; If this system is not closed then we cannot
        cmp     #RT_CLOSED         ; reach it, so jump to @nrn to move on to the
        bne     @nrn               ; next system

        lda     rx,x               ; Set r_t0 = |this system's x-coordinate -
        sec                        ; r_ux|
        sbc     r_ux

        bcs     :+

        eor     #$FF
        adc     #1

:

        sta     r_t0

        lda     ry,x               ; Set A = |this system's y-coordinate - r_uy|
        sec                        ; / 2
        sbc     r_uy

        bcs     :+

        eor     #$FF
        adc     #1

:

        lsr     a

        clc                        ; Set (r_t1 r_t0) = |dx| + |dy| / 2, with the
        adc     r_t0               ; carry from the addition rotated into bit 0
        sta     r_t0               ; of r_t1 to give the ninth bit
        lda     #0
        rol     a
        sta     r_t1

        cmp     r_b1               ; If (r_t1 r_t0) < (r_b1 r_b0) then this
        bcc     @nrt               ; system is nearer to the target than any so
                                   ; far, so jump to @nrt (A still holds r_t1).
                                   ; If it is not, jump to @nrn

        bne     @nrn

        lda     r_t0
        cmp     r_b0
        bcs     @nrn

@nrt:

        lda     r_t0               ; This is the nearest system so far, so store
        sta     r_b0               ; its distance in (r_b1 r_b0) and its number
        lda     r_t1               ; in r_end
        sta     r_b1

        stx     r_end

@nrn:

        inx                        ; Move on to the next system, looping back
        bne     @nr                ; until we have checked all 256. The present
                                   ; system is always closed, so r_end is always
                                   ; set by the time we finish

        lda     #RT_COL_NONE       ; Set A to the palette slot for no route

@col:

        sta     r_col              ; Store the route's palette slot in r_col

; ******************************************************************************
;
;       Name: route_body (Part 6 of 7)
;       Type: Subroutine
;   Category: Charts
;    Summary: Plot a route: draw the route, bank it and place the crosshairs
;
; ------------------------------------------------------------------------------
;
; The search is over, so only now do we touch the screen.
;
; On the galactic chart, if the idle buffer already holds a clean copy of this
; chart, we copy it back to take off any route that is on show. If it does not,
; the chart on show must be clean, so we copy it the other way to make the clean
; copy. Then we draw the new route.
;
; On the short-range chart we only ever draw on a chart that has just been
; drawn, so there is never anything to take off, and we just draw the next jump.
;
; We then bank the route, and if a route key was pressed, make sure that the
; crosshairs are on the terminus (see the deep dive on the banked route), and
; quietly select the next jump (see the deep dive on who owns the jump).
;
; For an "H", none of this happens: once the path is built we leave for
; jump_sel, which selects the next jump and does not touch the screen.
;
; ******************************************************************************

                                   ; We start by building the path, by starting
                                   ; at the system where the route ends and
                                   ; following rprev back to the present system

        ldx     r_end              ; Set X to the number of the system where the
                                   ; route ends

        ldy     #0                 ; Set Y to the index into path

@bp:

        txa                        ; Store this system in the path
        sta     path,y

        cpx     r_src              ; If this is the present system then the path
        beq     @bpd               ; is complete, so jump to @bpd

        lda     rprev,x            ; Set X to the system that this one is
        tax                        ; reached from

        iny                        ; Move on to the next entry in the path,
        cpy     #RT_PATH_MAX-1     ; looping back unless the path buffer is
        bcc     @bp                ; full, which cannot happen as the longest
                                   ; route is 33 jumps

@bpd:

        sty     plast              ; Store the index of the present system in
                                   ; plast, which is also the number of jumps

        lda     r_req              ; If this is not an "H", skip the following
        cmp     #3                 ; jump
        bne     :+

        jmp     jump_sel           ; We have the route, so jump to jump_sel to
                                   ; select its next jump, without touching the
                                   ; screen, and return from the subroutine
                                   ; using a tail call

:

        bit     QQ11               ; If this is the short-range chart, whose
        bvc     @local             ; view type has bit 6 clear, jump to @local

        lda     rt_shown           ; Set the C flag if rt_shown is 1, so the
        cmp     #1                 ; idle buffer holds a clean copy of the
                                   ; chart, and clear it if rt_shown is 0

        jsr     chart_copy         ; Copy the clean chart back if the C flag is
                                   ; set, or make the clean copy if it is clear

        lda     r_col              ; Draw the route in its palette slot
        jsr     draw_path

        bra     @bank              ; Jump to @bank to bank the route

@local:

        lda     plast              ; If the route has no jumps, there is nothing
        beq     @bank              ; to draw, so jump to @bank

        jsr     draw_local         ; Draw the next jump on the short-range chart

@bank:

        lda     #1                 ; Set rt_shown, as we have dealt with this
        sta     rt_shown           ; chart, and set rt_banked and b_valid, as
        sta     rt_banked          ; there is now a banked route
        sta     b_valid

        lda     r_mode             ; Bank the mode and the destination
        sta     b_mode
        lda     r_dst
        sta     b_dst

        lda     QQ21               ; Bank the galaxy, as the first of its seeds
        sta     b_gal
        lda     QQ21+1
        sta     b_gal+1

        jsr     bank_next          ; Bank the next jump

        lda     plast              ; If the route has no jumps, there is nowhere
        beq     @sum               ; for the crosshairs to go and no next jump
                                   ; to select, so jump to @sum

        lda     r_req              ; If this is a chart that has just been
        beq     @quiet             ; drawn, the crosshairs are the commander's
                                   ; and we leave them alone, so jump to @quiet

                                   ; A route key was pressed, and that always
                                   ; leaves the crosshairs on the terminus. For
                                   ; a new route they are there already, as that
                                   ; is how the terminus was chosen, but if the
                                   ; key has switched the kind of the banked
                                   ; route from the present system, we have to
                                   ; put them there

        ldx     r_dst              ; Set (r_sx, r_sy) to the terminus
        lda     rx,x
        sta     r_sx
        lda     ry,x
        sta     r_sy

        cmp     QQ10               ; If the crosshairs are on the terminus
        bne     @sel               ; already, jump to @quiet (A still holds
                                   ; r_sy)

        lda     r_sx
        cmp     QQ9
        beq     @quiet

@sel:

        jsr     select             ; Move the crosshairs onto the terminus and
                                   ; select it

@quiet:

        jsr     quiet_next         ; Select the next jump without moving the
                                   ; crosshairs, so that the Status Mode screen
                                   ; shows it as the hyperspace system

@sum:

                                   ; Fall through into summary to print the text
                                   ; rows

; ******************************************************************************
;
;       Name: summary
;       Type: Subroutine
;   Category: Charts
;    Summary: Print the three text rows that sum up a route (route_body, part 7
;             of 7)
;
; ------------------------------------------------------------------------------
;
; Print the three rows beneath the chart, like this:
;
;   Target: Inus, 68.8 LY
;   Safest: 18 jumps, 102.8 LY
;   Next jump: Isinor
;
; The first row has the target and its distance in a straight line. We work
; both out for ourselves rather than taking them from TT111, as the system that
; is selected is the next jump, not the target. The second row has the number
; of jumps in the route and its length. The third has the name of the first
; system on the route, which is the hyperspace target.
;
; If the target cannot be reached, the second row starts "No route: as far as"
; and gives the jumps and length of the route that gets as near as it can.
;
; If the route has no jumps at all, there is no second or third row, unless the
; reason is that there is no route and we are already as near as we can get, in
; which case the second row says just "No route".
;
; The rows are printed in the route's colour, with the numbers in the yellow
; that the game uses for numbers on every screen.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   r_src, r_dst        The present system and the target
;
;   r_col               The route's palette slot
;
;   path, plast         The route
;
; ******************************************************************************

summary:

        jsr     CLYNS              ; Clear the three text rows beneath the
                                   ; chart. This also sets the text to Sentence
                                   ; Case

        lda     #RT_TEXT_ROW       ; Move the text cursor to the start of the
        jsr     row                ; first row

        ldy     #s_target-strs     ; Print "Target: "
        jsr     puts

        lda     r_dst              ; Print the name of the target
        jsr     name

        ldy     #s_comma-strs      ; Print ", "
        jsr     puts

        jsr     far                ; Set (Y X) to the distance to the target in
        lda     #1                 ; a straight line, and print it with one
        jsr     num                ; decimal place

        ldy     #s_ly-strs         ; Print " LY"
        jsr     puts

        lda     plast              ; If the route has at least one jump, jump to
        bne     @sum               ; @sum to print the other two rows

                                   ; The route has no jumps. Either the
                                   ; crosshairs are on the present system, in
                                   ; which case the first row says all there is
                                   ; to say, or there is no route and no system
                                   ; we can reach is any nearer to the target
                                   ; than we are, and we have to say so

        lda     r_col              ; If this is a route with no route, skip the
        cmp     #RT_COL_NONE       ; following jump
        beq     :+

        jmp     @fin               ; Jump to @fin to finish, as the first row is
                                   ; enough

:

        lda     #RT_TEXT_ROW+1     ; Move the text cursor to the start of the
        jsr     row                ; second row

        ldy     #s_none-strs       ; Print "No route"
        jsr     puts

        jmp     @fin               ; Jump to @fin to finish

@sum:

        lda     #RT_TEXT_ROW+1     ; Move the text cursor to the start of the
        jsr     row                ; second row

        ldy     #s_short-strs      ; Set Y to the label for this kind of route,
        lda     r_col              ; which we can tell from its palette slot:
        cmp     #4                 ; "Shortest: " for slot 3, "Safest: " for
        bcc     @lab               ; slot 4, and "No route" for slot 15

        beq     @safe

        ldy     #s_none-strs
        bra     @lab

@safe:

        ldy     #s_safe-strs

@lab:

        jsr     puts               ; Print the label

        lda     r_col              ; If there is no route, print ": as far as "
        cmp     #RT_COL_NONE       ; after the label
        bne     :+

        ldy     #s_asfar-strs
        jsr     puts

:

        stz     r_dist             ; We now add up the length of the route in
        stz     r_dist+1           ; r_dist(1 0), so start by setting it to zero

        ldx     #0                 ; Set X to the index into path of the jump to
                                   ; measure, starting with the last jump of the
                                   ; route

@len:

        cpx     plast              ; If we have reached the present system then
        beq     @lend              ; we have measured every jump, so jump to
                                   ; @lend

        stx     r_pi               ; Store the index in r_pi, as hop_k corrupts
                                   ; X

        lda     path,x             ; Set Y and X to the systems at the two ends
        tay                        ; of this jump
        lda     path+1,x
        tax

        jsr     hop_k              ; Set A to the integer square root for this
                                   ; jump, which is 17 at most

        asl     a                  ; Multiply it by four to get the distance in
        asl     a                  ; units of 0.1 light years, as TT111 does.
                                   ; The most it can be is 68, so it fits in A

        clc                        ; Add it to r_dist(1 0)
        adc     r_dist
        sta     r_dist

        bcc     :+

        inc     r_dist+1

:

        ldx     r_pi               ; Move on to the next jump
        inx
        bra     @len

@lend:

        ldx     plast              ; Print the number of jumps, which is plast,
        ldy     #0                 ; as a whole number
        tya
        jsr     num

        ldy     #s_jump-strs       ; Print " jump"
        jsr     puts

        lda     plast              ; If there is more than one jump, print "s"
        cmp     #1
        beq     :+

        ldy     #s_plural-strs
        jsr     puts

:

        ldy     #s_comma-strs      ; Print ", "
        jsr     puts

        ldx     r_dist             ; Print the length of the route with one
        ldy     r_dist+1           ; decimal place
        lda     #1
        jsr     num

        ldy     #s_ly-strs         ; Print " LY"
        jsr     puts

        lda     #RT_TEXT_ROW+2     ; Move the text cursor to the start of the
        jsr     row                ; third row

        ldy     #s_next-strs       ; Print "Next jump: "
        jsr     puts

        ldx     plast              ; The path ends with the present system, so
        dex                        ; the entry before it is the first system on
        lda     path,x             ; the route. Print its name
        jsr     name

@fin:

        jmp     text_reset_attr    ; Set the text colour back to the default and
                                   ; return from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: name
;       Type: Subroutine
;   Category: Text
;    Summary: Print the name of a system
;
; ------------------------------------------------------------------------------
;
; The game prints the name of the system whose seeds are in QQ15, with cpl. The
; cache does not keep every system's seeds, so we make them again by twisting
; the seeds of system 0 four times for every system before the one we want.
;
; QQ15 holds the seeds of the system that is selected, and the game uses those
; if we go on to make a hyperspace jump, so we save them and put them back.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The number of the system
;
; ******************************************************************************

name:

        pha                        ; Store the system number on the stack

        ldx     #5                 ; Copy the galaxy's seeds from QQ21 to rw,
                                   ; and the selected system's seeds from QQ15
                                   ; to r_q15

:

        lda     QQ21,x
        sta     rw,x

        lda     QQ15,x
        sta     r_q15,x

        dex
        bpl     :-

        pla                        ; Set X to the system number, which is the
        tax                        ; number of systems to move on by, and if it
        beq     @name              ; is system 0 then rw already holds its
                                   ; seeds, so jump to @name

@t4:

        ldy     #4                 ; Twist the seeds four times to move on by
                                   ; one system

@t:

        jsr     twist

        dey
        bne     @t

        dex                        ; Loop back until we have moved on by X
        bne     @t4                ; systems

@name:

        ldx     #5                 ; Copy the system's seeds from rw to QQ15

:

        lda     rw,x
        sta     QQ15,x

        dex
        bpl     :-

        lda     #%10000000         ; Set Sentence Case with the next letter in
        sta     QQ17               ; capitals. Printing a name uses up the
                                   ; capital, so without this a second name
                                   ; would be printed all in lower case

        lda     r_col              ; Set the text colour to the route's, as
        sta     text_attr          ; printing a number sets it to the colour for
                                   ; numbers

        jsr     cpl                ; Print the name of the system

        ldx     #5                 ; Copy the selected system's seeds back from
                                   ; r_q15 to QQ15

:

        lda     r_q15,x
        sta     QQ15,x

        dex
        bpl     :-

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: far
;       Type: Subroutine
;   Category: Maths (Arithmetic)
;    Summary: Calculate the distance from the present system to the target
;
; ------------------------------------------------------------------------------
;
; Calculate the distance in a straight line between systems r_src and r_dst, in
; units of 0.1 light years, in exactly the way that TT111 does:
;
;   (Y X) = 4 * SQRT(dx^2 + (dy / 2)^2)
;
; The sum of the squares can be as much as 255^2 + 127^2, which does not fit in
; 16 bits. When it overflows, TT111 sets the high byte of the sum to 255 and
; carries on, which caps the distance at 102.0 light years, and we do the same.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   (Y X)               The distance
;
; ******************************************************************************

far:

        ldx     r_src              ; Set A = |x-coordinate of the target -
        ldy     r_dst              ; x-coordinate of the present system|
        lda     rx,y
        sec
        sbc     rx,x

        bcs     :+

        eor     #$FF
        adc     #1

:

        jsr     sq8                ; Set (r_s1 r_s0) = dx^2
        sta     r_s1
        lda     r_p0
        sta     r_s0

        ldx     r_src              ; Set A = |y-coordinate of the target -
        ldy     r_dst              ; y-coordinate of the present system| / 2
        lda     ry,y
        sec
        sbc     ry,x

        bcs     :+

        eor     #$FF
        adc     #1

:

        lsr     a

        jsr     sq8                ; Set (A r_p0) = (dy / 2)^2

        tay                        ; Set (r_s1 r_s0) = (r_s1 r_s0) + (A r_p0),
        lda     r_p0               ; keeping the high byte of the square in Y
        clc                        ; while we add the low bytes
        adc     r_s0
        sta     r_s0
        tya
        adc     r_s1

        bcc     :+                 ; If the addition overflowed, set the high
                                   ; byte to 255, as TT111 does

        lda     #255

:

        sta     r_s1

        jsr     isqrt16            ; Set A = SQRT(r_s1 r_s0)

        ldy     #0                 ; Set (Y X) = A * 4, by shifting A left twice
        asl     a                  ; and catching the bits that fall out of it
        bcc     :+                 ; in Y

        iny

:

        asl     a
        tax
        tya
        rol     a
        tay

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: sq8
;       Type: Subroutine
;   Category: Maths (Arithmetic)
;    Summary: Calculate the square of an 8-bit number
;
; ------------------------------------------------------------------------------
;
; Calculate (A r_p0) = A * A, using shift-and-add multiplication. This is the
; same sum as the seed's SQUA2, but it does not use the game's variables. The
; table of squares cannot be used here, as it only goes up to 17.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The number to square
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   (A r_p0)            The square
;
; ******************************************************************************

sq8:

        sta     r_t0               ; Store the number in r_t0 as the multiplier,
        sta     r_t1               ; whose bits we shift out one at a time, and
                                   ; in r_t1 as the multiplicand

        lda     #0                 ; Set the high byte of the result to zero

        ldx     #8                 ; Set a counter in X for the 8 bits of the
                                   ; multiplier

@m:

        lsr     r_t0               ; Shift the next bit of the multiplier into
        bcc     :+                 ; the C flag, and if it is clear, skip the
                                   ; following addition

        clc                        ; Add the multiplicand to the high byte of
        adc     r_t1               ; the result

:

        ror     a                  ; Shift the result right by one place, with
        ror     r_p0               ; the carry from the addition going in at the
                                   ; top and the bit that falls out of the high
                                   ; byte going into the low byte

        dex                        ; Loop back until we have done all 8 bits
        bne     @m

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: isqrt16
;       Type: Subroutine
;   Category: Maths (Arithmetic)
;    Summary: Calculate the integer square root of a 16-bit number
;
; ------------------------------------------------------------------------------
;
; Calculate A = SQRT(r_s1 r_s0), rounded down, which is what the seed's LL5
; does. This is the schoolbook method in binary. The number is taken two bits
; at a time from the top, into a remainder. At each step the root so far is
; doubled, and we try to take (2 * root + 1) from the remainder: if it goes, the
; next bit of the root is 1, and if it does not, it is 0.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   (r_s1 r_s0)         The number, which is corrupted
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The square root
;
; ******************************************************************************

isqrt16:

        stz     r_rt               ; Set the root and the remainder to zero
        stz     r_r0
        stz     r_r1

        ldx     #8                 ; Set a counter in X for the 8 bits of the
                                   ; root

@l:

        asl     r_s0               ; Shift the top two bits of the number into
        rol     r_s1               ; the bottom of the remainder
        rol     r_r0
        rol     r_r1
        asl     r_s0
        rol     r_s1
        rol     r_r0
        rol     r_r1

        asl     r_rt               ; Double the root, which leaves its new
                                   ; bottom bit clear

        lda     r_rt               ; Set (r_t1 r_t0) = 2 * root + 1, which is
        asl     a                  ; the amount to try. The root can be 254
        ora     #1                 ; here, so this needs nine bits, and the
        sta     r_t0               ; ninth comes out of the shift in the C flag
        lda     #0
        rol     a
        sta     r_t1

        sec                        ; Set (A Y) = the remainder - the amount
        lda     r_r0
        sbc     r_t0
        tay
        lda     r_r1
        sbc     r_t1

        bcc     :+                 ; If the subtraction underflowed, the amount
                                   ; does not go, so the next bit of the root is
                                   ; 0 and the remainder is unchanged, so skip
                                   ; the following

        sta     r_r1               ; The amount goes, so keep the new remainder
        sty     r_r0               ; and set the bottom bit of the root
        inc     r_rt

:

        dex                        ; Loop back until we have done all 8 bits
        bne     @l

        lda     r_rt               ; Return the root in A

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: select
;       Type: Subroutine
;   Category: Charts
;    Summary: Move the crosshairs onto a system and select it
;
; ------------------------------------------------------------------------------
;
; The hyperspace target is whichever system TT111 finds nearest to the
; crosshairs, so to select a system we put the crosshairs on it and call TT111.
;
; That is not quite enough, because of the way TT111 measures "nearest". It
; halves the horizontal and the vertical distances before it adds them, so any
; system within one unit of the crosshairs in both directions scores zero, the
; same as a system that is right under them, and of those TT111 takes the one
; with the lowest number. So if the system we want has a neighbour that close
; with a lower number, the neighbour is selected instead, and as it is a
; different system, it might not even be in range.
;
; The way round this is the one a commander would find by hand, which is to put
; the crosshairs a little to the far side of the system we want. We try the
; system's own position first, which nearly always works, and then the eight
; positions around it, until TT111 selects a system with the coordinates that we
; want. Each of those positions still scores zero for the system we want, and
; one of them will score more than zero for the neighbour. TT111 moves the
; crosshairs onto the system it selects, so they end up on the right system
; whichever position worked.
;
; If none of them works, we settle for the system's own position.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   (r_sx, r_sy)        The galactic coordinates of the system
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   (rt_jx, rt_jy)      The position of the crosshairs that selected the system,
;                       before TT111 moved them onto it. hyp_fuel_x16 uses this
;                       when the countdown ends
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   select_q            Select the system, but do not move the cursor sprite
;
; ******************************************************************************

select:

        jsr     select_q           ; Select the system

        jmp     TT103              ; Move the cursor sprite onto the crosshairs,
                                   ; and return from the subroutine using a tail
                                   ; call

select_q:

        ldx     #0                 ; Set X to the index of the position to try,
                                   ; starting with the system's own position

@try:

        stx     r_pi               ; Store the index in r_pi, as TT111 corrupts
                                   ; X

        lda     r_sx               ; Put the crosshairs on this position, which
        clc                        ; is the system's coordinates plus an offset
        adc     sel_x,x            ; of -1, 0 or 1 in each direction, and note
        sta     QQ9                ; it in (rt_jx, rt_jy). If this wraps round
        sta     rt_jx              ; the edge of the galaxy then TT111 selects
        lda     r_sy               ; some other system, and we move on to the
        clc                        ; next position
        adc     sel_y,x
        sta     QQ10
        sta     rt_jy

        jsr     TT111              ; Select the system nearest to the
                                   ; crosshairs, which moves the crosshairs onto
                                   ; it

        lda     QQ9                ; If the crosshairs are now on the system we
        cmp     r_sx               ; want, we have selected it, so jump to @got
        bne     @next

        lda     QQ10
        cmp     r_sy
        beq     @got

@next:

        ldx     r_pi               ; Move on to the next position, looping back
        inx                        ; until we have tried all nine
        cpx     #9
        bne     @try

        lda     r_sx               ; None of them worked, so settle for whatever
        sta     QQ9                ; TT111 selects from the system's own
        sta     rt_jx              ; position
        lda     r_sy
        sta     QQ10
        sta     rt_jy
        jsr     TT111

@got:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: sel_x
;       Type: Variable
;   Category: Charts
;    Summary: The horizontal offsets of the nine positions that select tries
;
; ******************************************************************************

sel_x:

        .byte   0, 1, $FF, 0, 0, 1, $FF, 1, $FF

; ******************************************************************************
;
;       Name: sel_y
;       Type: Variable
;   Category: Charts
;    Summary: The vertical offsets of the nine positions that select tries
;
; ******************************************************************************

sel_y:

        .byte   0, 0, 0, 1, $FF, 1, $FF, $FF, 1

; ******************************************************************************
;
;       Name: jump_sel
;       Type: Subroutine
;   Category: Flight
;    Summary: Select the next jump of the banked route for a hyperspace jump
;
; ------------------------------------------------------------------------------
;
; See the deep dive on who owns the jump. This is where route_body ends up for
; an "H". The crosshairs have to be put on the next jump for TT111 to select it,
; but they are the commander's, so we put them back where they were afterwards.
; That leaves the game with one system selected and the crosshairs on another,
; which is nothing new: it is what happens whenever the crosshairs are moved.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   path, plast         The route
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   QQ15                The seeds of the next jump
;
;   QQ8(1 0)            The distance to the next jump
;
;   rt_jump             Non-zero
;
;   (rt_jx, rt_jy)      The position that selects the next jump
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   jump_have           The next jump in (b_nx, b_ny) is still good, so select
;                       that
;
;   jump_plain          There is no route to follow, so forget any banked route
;                       and select the system nearest to the crosshairs
;
;   quiet_next          Select the next jump in (b_nx, b_ny) and put the
;                       crosshairs back where they were
;
; ******************************************************************************

jump_sel:

        lda     plast              ; If the route has no jumps, which is when
        beq     jump_plain         ; nothing nearer to an unreachable
                                   ; destination can be reached, there is no
                                   ; next jump, so jump to jump_plain

        jsr     bank_next          ; Bank the next jump

jump_have:

        jsr     quiet_next         ; Select the next jump without moving the
                                   ; crosshairs

        lda     #1                 ; Set rt_jump, so that the crosshairs are put
        sta     rt_jump            ; on the next jump when the countdown ends

        rts                        ; Return from the subroutine

quiet_next:

        lda     QQ9                ; Store the crosshairs on the stack
        pha
        lda     QQ10
        pha

        lda     b_nx               ; Select the next jump, which moves the
        sta     r_sx               ; crosshairs onto it, but leave the cursor
        lda     b_ny               ; sprite where it is
        sta     r_sy
        jsr     select_q

        pla                        ; Put the crosshairs back where they were
        sta     QQ10
        pla
        sta     QQ9

        rts                        ; Return from the subroutine

jump_plain:

        jsr     unbank             ; Forget any banked route

        lda     r_req              ; If this is not an "H", there is nothing to
        cmp     #3                 ; select, so return from the subroutine
        bne     @r

        stz     rt_jump            ; This jump is not along a route

        jmp     TT111              ; Select the system nearest to the
                                   ; crosshairs, as the game always has, and
                                   ; return from the subroutine using a tail
                                   ; call

@r:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: bank_next
;       Type: Subroutine
;   Category: Charts
;    Summary: Bank the next jump of the route in path
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   path, plast         The route
;
; ******************************************************************************

bank_next:

        ldx     plast              ; Set X to the index in path of the next
        beq     :+                 ; jump, which is the entry before the present
                                   ; system, or the present system itself if the
                                   ; route has no jumps

        dex

:

        lda     path,x             ; Bank the coordinates of the next jump
        tax
        lda     rx,x
        sta     b_nx
        lda     ry,x
        sta     b_ny

        lda     r_src              ; Bank the system that it was worked out from
        sta     b_src

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: banked_ok
;       Type: Subroutine
;   Category: Charts
;    Summary: Check whether there is a banked route in this galaxy
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Set if there is a banked route and it is in the current
;                       galaxy, clear otherwise
;
; ******************************************************************************

banked_ok:

        lda     b_valid            ; If no route is banked, jump to @no
        beq     @no

        lda     QQ21               ; If the first seed of this galaxy is not the
        cmp     b_gal              ; one that we banked, the route is in another
        bne     @no                ; galaxy, so jump to @no

        lda     QQ21+1
        cmp     b_gal+1
        bne     @no

        sec                        ; Set the C flag and return from the
        rts                        ; subroutine

@no:

        clc                        ; Clear the C flag and return from the
        rts                        ; subroutine

; ******************************************************************************
;
;       Name: forget
;       Type: Subroutine
;   Category: Charts
;    Summary: Forget the banked route, and any jump that was under way along it
;
; ------------------------------------------------------------------------------
;
; This is for the start of a new game. As well as the banked route, it clears
; rt_jump, which is still set if the last game ended during the countdown to a
; jump along the route. The next "H" would set it afresh in any case, but there
; is no sense in leaving it set.
;
; ******************************************************************************

forget:

        stz     rt_jump            ; No jump is under way

                                   ; Fall through into unbank to forget the
                                   ; banked route

; ******************************************************************************
;
;       Name: unbank
;       Type: Subroutine
;   Category: Charts
;    Summary: Forget the banked route
;
; ******************************************************************************

unbank:

        stz     b_valid            ; Clear the record of the banked route, and
        stz     rt_banked          ; the flag in main memory that says there
                                   ; might be one

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: cancel
;       Type: Subroutine
;   Category: Charts
;    Summary: Cancel the banked route and take it off the galactic chart
;
; ******************************************************************************

cancel:

        jsr     unbank             ; Forget the banked route

                                   ; Fall through into take_off to take the
                                   ; route off the chart

; ******************************************************************************
;
;       Name: take_off
;       Type: Subroutine
;   Category: Charts
;    Summary: Take the route and its text off the galactic chart
;
; ******************************************************************************

take_off:

        bit     QQ11               ; If this is not the galactic chart, there is
        bvc     @text              ; no clean copy to put back, so jump to @text

        lda     rt_shown           ; If the idle buffer does not hold a clean
        beq     @text              ; copy of this chart, then there is no route
                                   ; on it, so jump to @text

        sec                        ; Copy the clean chart back from the idle
        jsr     chart_copy         ; buffer, which takes the route off

@text:

        jmp     CLYNS              ; Clear the text rows beneath the chart, and
                                   ; return from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: arrived
;       Type: Subroutine
;   Category: Charts
;    Summary: We are at the destination of the banked route
;
; ------------------------------------------------------------------------------
;
; Forget the banked route, take it off the chart if it is on it, and say that
; the route is complete, in the colour of the kind of route that it was.
;
; ******************************************************************************

arrived:

        jsr     unbank             ; Forget the banked route

        jsr     take_off           ; Take the route off the chart, which also
                                   ; clears the text rows

        lda     r_mode             ; Set the route's palette slot from its mode,
        clc                        ; for the text
        adc     #2
        sta     r_col

        lda     #RT_TEXT_ROW       ; Move the text cursor to the start of the
        jsr     row                ; first row

        ldy     #s_done-strs       ; Print "Route complete"
        jsr     puts

        jmp     text_reset_attr    ; Set the text colour back to the default and
                                   ; return from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: row
;       Type: Subroutine
;   Category: Text
;    Summary: Move the text cursor to the start of a row
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The text row
;
; ******************************************************************************

row:

        sta     YC                 ; Move the text cursor to row A

        lda     #1                 ; Move the text cursor to column 1, where the
        sta     XC                 ; game starts its own lines beneath the chart

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: num
;       Type: Subroutine
;   Category: Text
;    Summary: Print a 16-bit number with no padding, with or without a decimal
;             place
;
; ------------------------------------------------------------------------------
;
; The game's own number routines (pr2, pr5 and BPRNT behind them) print a number
; right-aligned in a field of a fixed width, which is what a table wants, but in
; a sentence it left a gap after one comma and none after another. This routine
; prints just the digits.
;
; The digits are found by dividing by ten over and over, which gives them last
; digit first, so they are pushed onto the stack and then pulled off again in
; the right order for printing.
;
; The number is printed in the colour for numbers.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   (Y X)               The number to print
;
;   A                   The format:
;
;                         * 0 = print the number as it is
;
;                         * 1 = print the number with a decimal point before the
;                               last digit, so 688 is printed as 68.8
;
; ******************************************************************************

num:

        sta     r_nd               ; Store the format in r_nd

        stx     r_n0               ; Store the number in (r_n1 r_n0)
        sty     r_n1

        ldy     #0                 ; Set Y to the number of digits on the stack

@div:

                                   ; We now divide (r_n1 r_n0) by ten using
                                   ; shift-and-subtract long division, which
                                   ; leaves the quotient in (r_n1 r_n0) and the
                                   ; remainder in A

        lda     #0                 ; Set the remainder to zero

        ldx     #16                ; Set a counter in X for the 16 bits of the
                                   ; number

@bit:

        asl     r_n0               ; Shift the number left, moving its top bit
        rol     r_n1               ; into the bottom of the remainder. This also
        rol     a                  ; leaves bit 0 of the number clear, ready for
                                   ; the next bit of the quotient

        cmp     #10                ; If the remainder is less than 10, the next
        bcc     :+                 ; bit of the quotient is 0, so skip the
                                   ; following

        sbc     #10                ; Subtract 10 from the remainder (the C flag
        inc     r_n0               ; is set) and set the next bit of the
                                   ; quotient to 1

:

        dex                        ; Loop back until we have done all 16 bits
        bne     @bit

        pha                        ; The remainder is the next digit, working
        iny                        ; from the right, so push it onto the stack
                                   ; and count it

        lda     r_n0               ; If the quotient is not zero then there are
        ora     r_n1               ; more digits to come, so loop back to divide
        bne     @div               ; it by ten

        lda     r_nd               ; If we are not printing a decimal place,
        beq     @out               ; jump to @out

        cpy     #2                 ; A number with a decimal place needs a digit
        bcs     @out               ; before the point, so if there is only one
                                   ; digit, push a leading zero, so that 4 is
                                   ; printed as 0.4 rather than .4

        lda     #0
        pha
        iny

@out:

        lda     #RT_COL_NUM        ; Set the text colour to the colour for
        sta     text_attr          ; numbers

@pr:

        pla                        ; Pull the next digit off the stack, convert
        ora     #'0'               ; it to ASCII and print it, preserving the
        phy                        ; digit count in Y
        jsr     CHPR
        ply

        dey                        ; If that was the last digit, jump to @e to
        beq     @e                 ; return from the subroutine

        cpy     #1                 ; If there is more than one digit to go, loop
        bne     @pr                ; back to print the next one

        lda     r_nd               ; There is one digit to go, so if we are not
        beq     @pr                ; printing a decimal place, loop back to
                                   ; print it

        lda     #'.'               ; Print the decimal point before the last
        phy                        ; digit, then loop back to print it
        jsr     CHPR
        ply

        bra     @pr

@e:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: puts
;       Type: Subroutine
;   Category: Text
;    Summary: Print a string from the string table in the route's colour
;
; ------------------------------------------------------------------------------
;
; The strings are printed with CHPR, one character at a time, rather than as
; tokens, so they are printed exactly as they are written in the table, in
; upper and lower case.
;
; The colour is set on every call, because printing a number in between sets
; the colour to the one for numbers.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   Y                   The offset of the string from strs. The string ends
;                       with a zero byte
;
; ******************************************************************************

puts:

        lda     r_col              ; Set the text colour to the route's
        sta     text_attr

@c:

        lda     strs,y             ; Fetch the next character, and if it is the
        beq     @e                 ; zero at the end of the string, jump to @e
                                   ; to return from the subroutine

        phy                        ; Print the character, preserving Y
        jsr     CHPR
        ply

        iny                        ; Move on to the next character (the branch
        bne     @c                 ; is always taken, as the table is shorter
                                   ; than 256 bytes)

@e:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: strs
;       Type: Variable
;   Category: Text
;    Summary: The strings for the text rows
;
; ******************************************************************************

strs:

s_target:       .byte "Target: ", 0

s_comma:        .byte ", ", 0

s_short:        .byte "Shortest: ", 0

s_safe:         .byte "Safest: ", 0

s_none:         .byte "No route", 0

s_asfar:        .byte ": as far as ", 0

s_jump:         .byte " jump", 0

s_plural:       .byte "s", 0

s_ly:           .byte " LY", 0

s_next:         .byte "Next jump: ", 0

s_done:         .byte "Route complete", 0

; ******************************************************************************
;
;       Name: chart_copy
;       Type: Subroutine
;   Category: Charts
;    Summary: Copy the chart between the view buffer on show and the idle one
;
; ------------------------------------------------------------------------------
;
; Copy the 128 pixel rows of the galactic chart from one view buffer to the
; other. See the deep dive on taking a route off without redrawing the chart.
;
; The two view buffers are at VRAM addresses $00000 and $10000, so they differ
; only in bit 16 of the address, which is bit 0 of VERA's ADDRx_H register, and
; the offset of a row is the same in both. We point VERA's data port 0 at the
; first row in the source buffer and data port 1 at the same row in the
; destination, both set to step on by one byte on every access, and then every
; read of DATA0 followed by a write to DATA1 copies a byte and moves both ports
; on. Whole rows are copied, so the rows follow on from each other in memory and
; the ports never have to be set again. (The chart only fills the middle 256
; pixels of each row, but what is either side of it is the same in both
; buffers, so copying that too does no harm.)
;
; This is safe with interrupts on. The routines that run in the interrupt
; handler save and restore VERA's address port and control register if they use
; them, and the line core always leaves VERA's FX features switched off.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   C flag              The direction of the copy:
;
;                         * Clear = make the clean copy: copy from the buffer on
;                                   show to the idle buffer
;
;                         * Set = put the clean copy back: copy from the idle
;                                 buffer to the buffer on show
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   VERA_CTRL           Zero, as the drawing routines expect to find it
;
; ******************************************************************************

chart_copy:

        lda     draw_buf           ; Set A to the number of the buffer on show
                                   ; (0 or 1), which is bit 16 of its address

        bcc     :+                 ; If we are making the clean copy then this
                                   ; is the source buffer, so skip the following

        eor     #1                 ; We are putting the clean copy back, so the
                                   ; source is the other buffer, and we flip bit
                                   ; 0 to get it

:

        ora     #%00010000         ; Set bits 4 to 7 to %0001, which sets the
        sta     r_t0               ; port to step on by one byte on every
                                   ; access, and store the result in r_t0 as the
                                   ; source port's ADDRx_H

        eor     #1                 ; Flip bit 0 to get the other buffer, and
        sta     r_t1               ; store the result in r_t1 as the destination
                                   ; port's ADDRx_H

        ldy     #RT_GCYT           ; Set Y to the first pixel row of the chart

        stz     VERA_CTRL          ; Select data port 0 and point it at row Y of
        lda     rowtab_lo,y        ; the source buffer
        sta     VERA_ADDR_L
        lda     rowtab_hi,y
        sta     VERA_ADDR_M
        lda     r_t0
        sta     VERA_ADDR_H

        lda     #1                 ; Select data port 1 and point it at row Y of
        sta     VERA_CTRL          ; the destination buffer
        lda     rowtab_lo,y
        sta     VERA_ADDR_L
        lda     rowtab_hi,y
        sta     VERA_ADDR_M
        lda     r_t1
        sta     VERA_ADDR_H

        stz     VERA_CTRL          ; Set VERA_CTRL back to zero, as the drawing
                                   ; routines expect

        ldx     #RT_COPY_PAGES     ; Set X to the number of pages to copy

        ldy     #0                 ; Set Y to count the 256 bytes of a page

@cp:

        lda     VERA_DATA0         ; Copy a byte from the source to the
        sta     VERA_DATA1         ; destination, which moves both ports on by
                                   ; one byte

        iny                        ; Loop back until we have copied a whole page
        bne     @cp

        dex                        ; Loop back until we have copied all the
        bne     @cp                ; pages

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: draw_path
;       Type: Subroutine
;   Category: Charts
;    Summary: Draw the route in path onto the chart
;
; ------------------------------------------------------------------------------
;
; Draw a line for every jump of the route, and then a block on every system of
; the route apart from the present system, which already has the game's own
; crosshairs and range circle on it. The blocks are drawn after the lines, so
; that they sit on top of them.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The palette slot for the lines
;
;   path, plast         The route
;
; ******************************************************************************

draw_path:

        sta     col_force          ; Tell the line core to draw in palette slot
                                   ; A

        ldx     #0                 ; Set X to the index into path of the jump to
                                   ; draw, starting with the last jump of the
                                   ; route

@seg:

        cpx     plast              ; If we have reached the present system then
        beq     @blks              ; we have drawn every jump, so jump to @blks
                                   ; to draw the blocks

        stx     r_pi               ; Store the index in r_pi, as the line core
                                   ; corrupts X

        lda     path,x             ; Set (X1, Y1) to the chart coordinates of
        tay                        ; the system at this end of the jump, which
        lda     rx,y               ; are its x-coordinate, and its y-coordinate
        sta     X1                 ; halved and moved down by the top of the
        lda     ry,y               ; chart
        lsr     a
        clc
        adc     #RT_GCYT
        sta     Y1

        lda     path+1,x           ; Set (X2, Y2) to the chart coordinates of
        tay                        ; the system at the other end of the jump
        lda     rx,y
        sta     X2
        lda     ry,y
        lsr     a
        clc
        adc     #RT_GCYT
        sta     Y2

        stz     X1_HI              ; Chart coordinates fit in eight bits, so
        stz     X2_HI              ; clear bit 8 of both x-coordinates

        jsr     LOINQ              ; Draw the line from (X1, Y1) to (X2, Y2)

        ldx     r_pi               ; Move on to the next jump
        inx
        bra     @seg

@blks:

        lda     #RT_COL_NODE       ; Tell the line core to draw in the palette
        sta     col_force          ; slot for the blocks

        ldx     #0                 ; Set X to the index into path of the system
                                   ; to draw a block on, starting with the
                                   ; system the route ends at

@blk:

        cpx     plast              ; If we have reached the present system then
        beq     @end               ; we have drawn every block, so jump to @end

        stx     r_pi               ; Store the index in r_pi, as block corrupts
                                   ; X

        lda     path,x             ; Draw a block on this system
        tay
        jsr     block

        ldx     r_pi               ; Move on to the next system
        inx
        bra     @blk

@end:

        stz     col_force          ; Tell the line core to go back to drawing in
                                   ; the colour in COL

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: draw_local
;       Type: Subroutine
;   Category: Charts
;    Summary: Draw the next jump on the short-range chart
;
; ------------------------------------------------------------------------------
;
; Draw a line from the present system, which is at the centre of the short-range
; chart, to the next system on the route, and a block on that system.
;
; The position of a system on this chart is worked out with exactly the
; instructions that TT23 uses to draw its dot, so that the line ends on it:
;
;   x = RT_LOC_X + dx * 4
;
;   y = RT_LOC_Y + dy * 2
;
; where dx and dy are signed. When dx or dy is negative, the shifts set the C
; flag, and the ADC that follows adds it in, so those systems are drawn one
; pixel further right, or down, than the sum says. We do the same.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   path, plast         The route, which must have at least one jump
;
; ******************************************************************************

draw_local:

        ldx     plast              ; Set X to the number of the next jump, which
        dex                        ; is the entry in path before the present
        lda     path,x             ; system
        tax

        lda     rx,x               ; Set r_lx to the x-coordinate of the next
        sec                        ; jump on the chart, as TT23 does
        sbc     QQ0
        asl     a
        asl     a
        adc     #RT_LOC_X
        sta     r_lx

        lda     ry,x               ; Set r_ly to the y-coordinate of the next
        sec                        ; jump on the chart, as TT23 does
        sbc     QQ1
        asl     a
        adc     #RT_LOC_Y
        sta     r_ly

        lda     r_col              ; Tell the line core to draw in the route's
        sta     col_force          ; palette slot

        lda     #RT_LOC_X          ; Draw a line from the centre of the chart to
        sta     X1                 ; the next jump
        lda     #RT_LOC_Y
        sta     Y1
        lda     r_lx
        sta     X2
        lda     r_ly
        sta     Y2
        stz     X1_HI
        stz     X2_HI
        jsr     LOINQ

        lda     #RT_COL_NODE       ; Tell the line core to draw in the palette
        sta     col_force          ; slot for the blocks

        lda     r_lx               ; Set r_x0 and r_x1 to the columns either
        dec     a                  ; side of the next jump. It is never at the
        sta     r_x0               ; edge of the chart, as a jump is too short
        inc     a                  ; to reach it
        inc     a
        sta     r_x1

        lda     r_ly               ; Set r_row to the pixel row above the next
        dec     a                  ; jump
        sta     r_row

        stz     r_lo               ; A block on this chart can be on any row of
        lda     #RT_VIEW_ROWS      ; the view
        sta     r_hi

        jsr     blk_rows           ; Draw the block

        stz     col_force          ; Tell the line core to go back to drawing in
                                   ; the colour in COL

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: block
;       Type: Subroutine
;   Category: Charts
;    Summary: Draw a 3 x 3 block on a system on the galactic chart
;
; ------------------------------------------------------------------------------
;
; The block is drawn in the palette slot that is in col_force. It is clipped to
; the chart, which is 256 pixels wide and runs from pixel row RT_GCYT to pixel
; row RT_GCYT + 127, so that a block on a system at the edge of the galaxy does
; not draw over the chart's frame, and so that the copy of the chart in
; chart_copy covers everything that a route can touch.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   Y                   The number of the system
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   blk_rows            Draw the three rows of a block, from column r_x0 to
;                       column r_x1, starting at pixel row r_row, leaving out
;                       any rows that are not from r_lo to r_hi - 1
;
; ******************************************************************************

block:

        lda     rx,y               ; Set r_x0 and r_x1 to the system's
        sta     r_x0               ; x-coordinate
        sta     r_x1

        beq     :+                 ; Set r_x0 to the column on the left, unless
                                   ; the system is in column 0

        dec     r_x0

:

        cmp     #255               ; Set r_x1 to the column on the right, unless
        beq     :+                 ; the system is in column 255

        inc     r_x1

:

        lda     ry,y               ; Set r_row to the pixel row above the system
        lsr     a
        clc
        adc     #RT_GCYT-1
        sta     r_row

        lda     #RT_GCYT           ; A block on this chart must be on the
        sta     r_lo               ; chart's own rows
        lda     #RT_GCYT+128
        sta     r_hi

blk_rows:

        lda     #3                 ; Set r_cnt to the number of rows to draw
        sta     r_cnt

@row:

        lda     r_row              ; If this row is above the first row we may
        cmp     r_lo               ; draw on, or below the last, jump to @skip
        bcc     @skip              ; to move on to the next row

        cmp     r_hi
        bcs     @skip

        sta     Y1                 ; Draw a horizontal line along this row from
        sta     Y2                 ; column r_x0 to column r_x1
        lda     r_x0
        sta     X1
        lda     r_x1
        sta     X2
        stz     X1_HI
        stz     X2_HI
        jsr     LOINQ

@skip:

        inc     r_row              ; Move on to the next row, looping back until
        dec     r_cnt              ; we have drawn all three
        bne     @row

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: hop_k
;       Type: Subroutine
;   Category: Maths (Arithmetic)
;    Summary: Calculate the integer square root for a jump between two systems
;
; ------------------------------------------------------------------------------
;
; Calculate:
;
;   A = SQRT(dx^2 + (dy / 2)^2)
;
; for two systems that are one jump apart, which is the distance that TT111
; calculates before it multiplies it by four. This is the same sum as in part 4
; of route_body, without the tests for range that it does along the way.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X, Y                The numbers of the two systems, which must be within a
;                       jump of each other
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The integer square root, 0 to 17
;
; ******************************************************************************

hop_k:

        lda     rx,y               ; Set r_dx = |x-coordinate of system Y -
        sec                        ; x-coordinate of system X|
        sbc     rx,x

        bcs     :+

        eor     #$FF
        adc     #1

:

        sta     r_dx

        lda     ry,y               ; Set A = |y-coordinate of system Y -
        sec                        ; y-coordinate of system X| / 2
        sbc     ry,x

        bcs     :+

        eor     #$FF
        adc     #1

:

        lsr     a

        tax                        ; Set (r_s1 r_s0) = (dy / 2)^2
        lda     sq_lo,x
        sta     r_s0
        lda     sq_hi,x
        sta     r_s1

        ldx     r_dx               ; Set (r_s1 r_s0) = dx^2 + (dy / 2)^2
        clc
        lda     sq_lo,x
        adc     r_s0
        sta     r_s0
        lda     sq_hi,x
        adc     r_s1
        sta     r_s1

        ldx     #RT_REACH-1        ; Work down the table of squares from 17 to
                                   ; find the largest root whose square fits in
                                   ; (r_s1 r_s0)

@sqr:

        lda     r_s1
        cmp     sq_hi,x
        bcc     @sqd

        bne     @sqk

        lda     r_s0
        cmp     sq_lo,x
        bcs     @sqk

@sqd:

        dex
        bpl     @sqr

@sqk:

        txa                        ; Return the root in A

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: twist
;       Type: Subroutine
;   Category: Universe
;    Summary: Twist the seeds in rw to the next set in the sequence
;
; ------------------------------------------------------------------------------
;
; This does the same as the seed's TT54, but on our own copy of the seeds in rw
; rather than on the selected system's seeds in QQ15. Given the three 16-bit
; seeds (s0, s1, s2), the twist is:
;
;   (s0, s1, s2)  ->  (s1, s2, s0 + s1 + s2)
;
; with the addition wrapping round at 16 bits. Four twists move on from one
; system to the next.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   X, Y                X and Y are preserved
;
; ******************************************************************************

twist:

        clc                        ; Set (r_t1 r_t0) = s0 + s1
        lda     rw+0
        adc     rw+2
        sta     r_t0
        lda     rw+1
        adc     rw+3
        sta     r_t1

        lda     rw+2               ; Set s0 = s1
        sta     rw+0
        lda     rw+3
        sta     rw+1

        lda     rw+4               ; Set s1 = s2
        sta     rw+2
        lda     rw+5
        sta     rw+3

        clc                        ; Set s2 = (r_t1 r_t0) + s1, which is the
        lda     r_t0               ; original s0 + s1 + s2, as s1 now holds the
        adc     rw+2               ; original s2
        sta     rw+4
        lda     r_t1
        adc     rw+3
        sta     rw+5

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: risk_tab
;       Type: Variable
;   Category: Charts
;    Summary: The danger weight of a system for each type of government
;
; ------------------------------------------------------------------------------
;
; See the deep dive on shortest and safest for where these come from.
;
; ******************************************************************************

risk_tab:

        .byte   255, 79, 68, 56, 45, 34, 23, 11

; ******************************************************************************
;
;       Name: sq_lo
;       Type: Variable
;   Category: Maths (Arithmetic)
;    Summary: The low bytes of the squares of 0 to 17
;
; ------------------------------------------------------------------------------
;
; The game has a routine for squaring a number, SQUA2, but it uses the game's
; temporary variables. Only the numbers 0 to 17 are ever squared here, as
; anything larger is out of range of a jump, so a table is smaller and quicker.
;
; ******************************************************************************

sq_lo:  .repeat RT_REACH, i
        .byte   <(i * i)
        .endrepeat

; ******************************************************************************
;
;       Name: sq_hi
;       Type: Variable
;   Category: Maths (Arithmetic)
;    Summary: The high bytes of the squares of 0 to 17
;
; ******************************************************************************

sq_hi:  .repeat RT_REACH, i
        .byte   >(i * i)
        .endrepeat
