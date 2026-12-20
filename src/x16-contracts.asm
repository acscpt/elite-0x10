; ******************************************************************************
;
; x16-contracts.asm - THE CONTRACTS BOARD
;
; ******************************************************************************
;
; Deep dive: The contracts board
; ------------------------------
; F2, while docked, opens the contracts board: courier, bounty and covert work
; on offer at this station. Its design follows Elite-A's special cargo missions
; (Angus Duggan), with the gameplay of Elite Legend (the ZX Spectrum, 2021).
;
; F2 dials the board and shows the offers of all three categories, a row each
; under column headers, with the stardate (the game clock, which runs) and the
; three standings at the foot; an offer's detail screen tells the rest, in the
; issuing government's voice (the texts are in their own banks); a contract is
; accepted, carried, completed and expired at the dockings; and the flight
; contracts, the survey, the patrol, the bounty, the recovery, the removal and
; the interception, make their progress in the destination's space; the
; hunted contracts, the VIP, the extraction, the covert delivery and the
; fugitive, meet their pursuers at every jump's exit; and the extraction is a
; pickup, the mark collected at the destination (the hold sold to make room)
; and taken to any other system.
;
; ------------------------------------------------------------------------------
;
; Deep dive: Dialling up
; ----------------------
; The board is a bulletin board on the station's network, and we reach it the
; way a terminal of the time reached one, as a Prestel session. The terminal
; typewriter types it a line at a time, block cursor and all: "Connecting to
; GAL-TEL...", the line speed (by the system's tech level) and "CARRIER
; DETECTED", "GAL-TEL Contracts Exchange", the system's node, and the station
; government's connect line (con_dial composes the last two; x16-market's
; mkt_dial types them all), then the GAL-TEL logo; a key skips the waits. Then
; the column headers type in and the board fills in beneath them. The screen
; has no title, as the market and the equipment screens have none: the headers
; name it. The board is generated, with its route search of up to half a
; second, after the dial, while its last screen stands.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The game clock
; -------------------------
; Contracts run to deadlines, and deadlines need a clock. Elite has none of its
; own, and Elite-A's special cargo used the number of dockings instead; ours is
; a clock of game minutes, as Elite Legend has, saved with the commander.
;
; It moves in two ways:
;
;   * In flight, with real time: every vertical blank, the interrupt calls
;     con_vbl, and every CON_R of them (60, a second) is a game minute. Not
;     main-loop passes, which speed up and slow down with what is on the
;     screen: the vertical blank is the X16's jiffy. The clock stops while we
;     are docked (QQ12 is non-zero) and while the game is paused: the pause
;     loop, FREEZE, waits a vertical blank each lap, and our hook on that wait
;     holds the clock for the next two frames. The wait in the lap uses one of
;     them, so the hold is always there while we are paused, and it lapses by
;     itself on the frame after the pause ends: the clock counts again from the
;     one after that.
;
;   * With each jump, all at once, when we come out of hyperspace: 2 hours, and
;     a quarter of an hour for every tenth of a light year (so 19 and a half
;     hours for the longest jump, seven light years). A galactic jump, whose
;     distance is zero and no other jump's can be, takes a week instead, and a
;     mis-jump into witchspace two days (and the jump out of witchspace its own
;     time after that).
;
; ------------------------------------------------------------------------------
;
; Deep dive: Generating the board
; -------------------------------
; The board is made the way Elite-A makes its special cargo menu (Angus
; Duggan), once for each category of contract (Courier, then Bounty Hunter,
; then Covert, which is the order the board lists them in):
;
;   i = QQ26 EOR QQ0 EOR QQ1 EOR FIST EOR TALLY EOR the category's salt
;   j = 1 + FIST + GCNT + the category's standing / 16
;   n = (j + i + C - the last destination's x - its y) AND 15
;
; where the subtractions borrow on the carries that the additions leave, as in
; Elite-A. Elite-A has the ship type in j, 0 to 14, and we have no change of
; ship, so the standing takes its place, divided by 16 to keep j in the same
; range: the whole standing would make j so large that the walk crossed the
; galaxy in two steps, and a good standing would all but empty the board. It is
; steady while we are docked, and moves as the standing rises. None of the
; inputs change while we are docked, so the board is the same every time F2
; dials it, until we launch.
;
; The walk starts at system 0 and moves i systems on for the first candidate,
; then j systems for each one after, and stops at system 255 or when it has n
; contracts (at most CON_MAX, a page; a candidate con_make refuses is passed
; over). A candidate is dropped if no route
; reaches it (four galaxies have such systems), if it is the present system,
; or if it is further than the category's tier can see (con_range). The route
; is the route bank's: one search from here to every system (its request 6,
; run while "Connecting..." holds), then one question per candidate (request
; 7), which gives the jumps and the route's length.
;
; Before the walks, the board's seed deals the rows (con_gen): 0 to 4 trivial
; jobs, every category at tier 0 and the rows shared round in turn, then 0 to
; 3 for each category with a standing tier, at its tier; nothing at all below
; a combat rating of Poor. A walk fills at most the rows it is given, up to
; CON_MAX on the board, and the rows it leaves stay empty.
;
; Each contract is then made from a private generator, a 16-bit xorshift seeded
; from the destination's seeds, the walk's i and j, and the contract's slot. It
; is not DORND, which is the flight's random number generator: using it would
; make the board different each time, and would move the flight's random
; numbers on. From its bytes come the type, from the category's pool of the
; types that its tier has reached (con_pool, the table of tiers), then the name
; seed, the cargo and its tonnage or the job's count, the pay and the time
; allowed.
;
; Two types are illegal, contraband and the fugitive, and they need a
; legality, which is Elite-A's rule: the destination's s1_hi EOR s2_hi EOR j,
; if that is less than FIST, else nothing. So a clean commander is never
; offered dirty work, and the dirtier the record, the more there is; with no
; legality to be had, the contract is its category's plain type instead (a
; covert package, for Covert, so a clean commander can still start there).
; A classified contract's subtype (covert, recovery, extraction, removal or
; interception) is chosen with it, but the board says only CLASSIFD: the job
; is told on the detail screen, its name in the title with a veiled headline
; (the subtype's own, or for a removal the station government's euphemism).
; And its client decides (con_vet): the board lists every classified job, but
; until our standing in the track its work draws on (a courier's for a covert
; delivery, a recovery or an extraction, a bounty hunter's for a removal or an
; interception) is at tier CON_VTIER, its pay is N/A and its detail screen
; shows the client's terms and not the job (con_terms).
;
; The pay, in whole credits, is 2 for every tenth of a light year of the route
; (about 20 a light year) and 12 a jump, scaled by the type (con_scale, in
; quarters: a package three, a passenger five, express and the pouch six, a VIP
; or a fugitive eight, classified work five and a classified killing six); then
; the type's pay for each tonne, kill or hour (con_per: a freight tonne 5, a
; patrol's kill 45, a survey's hour 24; a supply run's tonne is the goods'
; price at the station and a quarter again, as we buy them), its fixed sum
; (con_fix: a bounty's 150, a classified job's 60), 10 for each point of
; legality, and up to a quarter more from the generator, with a tenth more for
; an anarchy's danger (CON_ANARCHY, added to the generator's share). The time
; allowed is the journey's estimate - 2 hours and 3 more in the system for
; every jump, a quarter of an hour for every tenth of a light year, as the
; clock counts them, and the job's own hours (an extraction's twice, there and
; away) - and an eighth to a fifth again (express work gets a sixteenth to a
; tenth). The jumps' own hours are on the clock the moment we arrive, so what
; the player has to fly in is the rest: about 5 to 7 hours for each system on
; the way, 4 to 5 for express work. The rates are low on purpose: a military
; laser, at 6,000 Cr, is many jobs' work.
;
; ------------------------------------------------------------------------------
;
; Deep dive: Where the state lives
; --------------------------------
; The board's state is saved in the commander file, in the 162 bytes that the
; extension keeps for it (X_BBS). The extension itself lives in the missions
; bank (x16-missions), both copies of it, and only one bank can be mapped at a
; time. The clock has to be moved on by the flight code, and the board's code
; is in this bank, so the state lives in main memory, in con_state, where
; everything can reach it.
;
; The missions bank keeps it in step with the extension: its save puts
; con_state into the live extension before it copies that to the saved one,
; and its new game (which every load and every death goes through) takes
; con_state back out of the live extension. Nothing else writes the board's
; part of the extension, so between saves con_state is the truth.
;
;   Offset in X_BBS     Size    What
;
;   0                   4       The game clock, in game minutes, little-endian
;
;   4                   3       The standings: Courier, Bounty Hunter, Covert,
;                               each 0 to 255
;
;   7                   2       The destination of the last contract accepted
;                               (x, y), which seeds the board's count
;
;   9                   16      The contract in hand, all zero when there is
;                               none
;
;   25                  12      The contract in hand's text record: the
;                               variants dealt to its seven parts, its
;                               generator's four bytes, and the issuing
;                               station's system number (con_textrec)
;
;   37                  125     Unused
;
; ******************************************************************************

.include "x16-defs.inc"
.include "x16-mem.inc"
.include "build_opts.inc"          ; the build's switches (the Makefile writes
                                   ; it): BBS_REROLL, the testing re-roll

.import bank_call                  ; x16-bank: the shared bank bracket

.import TRADEMODE                  ; The seed: clear the terminal, draw its
                                   ; border, set the view type and flush the
                                   ; keyboard

.import CHPR                       ; The seed: print the character in A at the
                                   ; text cursor, as it is

.import BPRNT                      ; The seed: print the 32-bit number in
                                   ; K(0 1 2 3), U digits, with a decimal point
                                   ; if the C flag is set (the port prints its
                                   ; digits in the number yellow)

.import DELAY                      ; The seed: wait for Y vertical blanks

.import RDKEY                      ; The seed: scan the keyboard for a key
                                   ;   held (con_anykey)

.import text_attr                  ; x16-text: the colour of the text to come

.import WSCAN                      ; The seed: wait for the next vertical blank

.import route_call                 ; x16-route: the board's search (6) and its
                                   ; queries (7)

.import mkt_board_empty            ; x16-market: the empty board's bar, on its
                                   ;   Return

.import mkt_board_on               ; x16-market: the highlight bar, set up for
                                   ; the board's rows (in the docked bank)

.import mkt_price                  ; x16-market: the station's price of an
                                   ; item, unprinted (the pickup's sale)

.import QQ24                       ; The seed: the price it leaves, in tenths
                                   ; of a credit

.import mkt_dial                   ; x16-market: the dial-up's typer (con_dial)

.import mkt_board_back             ; x16-market: back from View Route to the
                                   ; detail screen, the bar on View Route

.import cpl                        ; The seed: print the name of the system
                                   ; whose seeds are in QQ15

.import TT27                       ; The seed: print a character or a token

.import TT26                       ; The seed: print a character through DASC,
                                   ; which buffers it instead while DTW4 has
                                   ; bit 7 set

.import DTW4, DTW5, BUF            ; The seed: DASC's justify flag, and its
                                   ; buffer and the buffer's length, which
                                   ; capture a field's text for a request

.import QQ2, QQ16                  ; The seed: the current system's seeds (for
                                   ;   <here>), and the system names' letter
                                   ;   pairs (for <coined>)

.import QQ21                       ; The seed: the seeds of system 0 in this
                                   ; galaxy

.import CTRLmc                     ; The seed: is the Ctrl key held? (the
                                   ; testing re-roll, BBS_REROLL)

.import QQ26, QQ0, QQ1             ; The seed: the market's random byte for
                                   ; this visit, and our coordinates

.import FIST, TALLY, GCNT          ; The seed: our legal status, our combat
                                   ; rank's low byte and the galaxy, which with
                                   ; the others seed Elite-A's walk

.import RES2                       ; The seed: reset the flight variables, which
                                   ; a mis-jump and the launch call

.import ext_call                   ; x16-missions: make a request of the
                                   ; missions bank, which a mis-jump does to
                                   ; put the remnant of the Supernova away

.import EXNO2                      ; The seed: process a kill, which the kill
                                   ; hooks tail-call

.importzp NEWB                     ; The seed: the NEWB flags of the ship the
                                   ; flight loop is working on

.importzp V                        ; The seed: TACTICS' pointer to a missile's
                                   ; target

.import MESS, DLY                  ; The seed: show an in-flight message, and
                                   ; how long it stays up

.import FRIN, Ze, NWSHP            ; The seed: the slots' ship types, a new
                                   ; ship's place a fair distance off, and the
                                   ; new ship itself

.importzp XX4, XSAV                ; The seed: KILLSHP's slot, and the flight
                                   ; loop's

.importzp INWK                     ; The seed: the ship being set up or worked
                                   ; on

.import MA65                       ; The seed: the flight loop past the
                                   ; collision checks, where a scooped
                                   ; canister's taking rejoins it

.import CASH, QQ20, QQ29, TRIBBLE  ; The seed: the cash (tenths of a credit,
                                   ; big-endian), the hold, the market item
                                   ; that tnpr checks, and the Trumbles

.import tnpr                       ; The seed: is there room in the hold for A
                                   ; more of the item in QQ29? (C set: no)

.import BAY                        ; The seed: the docked status screen, where
                                   ; a docking screen ends

.import t                          ; The seed: wait for a key

.import TT69                       ; The seed: Sentence Case and a new line


.import gov                        ; The seed: the present system's government,
                                   ; which issues the board's contracts

.importzp XC, YC                   ; The seed: the text cursor

.importzp K, U                     ; The seed: BPRNT's number and its digits

.importzp QQ12                     ; The seed: non-zero while we are docked

.importzp QQ15                     ; The seed: the seeds that cpl names

.importzp QQ17                     ; The seed: the case of the letters to come

.importzp QQ8                      ; The seed: the jump's distance, in tenths of
                                   ; a light year (0 for a galactic jump)

.export TT208                      ; F2's screen while docked: the board. The
                                   ; seed's TT208, the Master's Sell Cargo
                                   ; screen, is not used

.export con_farr                   ; The far read of the request buffer, for
                                   ; the docked bank's dial-up typer (mkt_dial)

.export CON_ALL                    ; The end of the run-time bytes after it,
                                   ; which the new game zeroes (imported as
                                   ; zero page there, as CON_LEN is)

.export con_state, CON_LEN         ; The board's state in main memory, which
                                   ; the missions bank keeps in step with the
                                   ; extension

.export con_vbl                    ; x16-irq: the clock's tick, every vertical
                                   ; blank

.export con_pause_x16              ; FREEZE: the pause holds the clock

.export con_tick                   ; The vertical blanks into the game minute,
                                   ; which is a second in flight: x16-draw's
                                   ; rem_sun beats the neutron star on it

.export con_mj_x16                 ; MJP: a mis-jump's time

.export con_void                   ; The contract in hand is void (the escape
                                   ; pod: x16-trumbles' trumb_pod_x16)

.export con_rsv                    ; The tonnes the contract in hand has booked
                                   ; in the hold (x16-missions' nova_crgo_x16)

.export con_view                   ; Bit 7 set while the galactic chart is the
                                   ; detail screen's View Route (x16-market)

.export con_call                   ; The bank's requests (the arrival's time,
                                   ; from x16-missions' inv_arrive_x16)

.export con_launch_x16             ; TT110: the launch derives con_here

.export con_kill_x16               ; The flight loop's laser and energy bomb
                                   ; kills, and a missile's (con_mkill_x16): a
                                   ; patrol's kills

.export con_mkill_x16

.export con_mess_x16, con_msg      ; x16-missions' mess_tok_x16: a message of
                                   ; the contracts' (con_mshow) is printed by
                                   ; the contracts bank

.export con_frame_x16              ; x16-missions' nova_tick_x16: the flight
                                   ; loop shows the message the interrupt left

.export con_rm_x16                 ; KILLSHP: the target's slot kept in step

.export con_here, con_tgt, con_slot, con_pend ; x16-missions' con_spawn,
                                   ; the contracts' spawning (in the missions
                                   ; bank for the room): the flags, the
                                   ; target's slot, the contract in hand, and
                                   ; the announcement it leaves for the flight
                                   ; loop

.exportzp CH_SPAWN, CH_HUNT, CH_RECOV, CH_INTCPT, SL_TYPE, SL_NAME, SL_GOV
.exportzp SL_PROG, CT_REMOVAL, CT_FUGITIVE, CON_OIL, CON_PACK, CON_COPS
.exportzp CON_NOSH, CM_PEND, CM_SEEN, CM_SCOURIER, CM_SCAN, CM_SPIRATE
.exportzp CM_SPOLICE                ; And its constants

.export con_scoop_x16              ; x16-missions' cou_scoop_x16: the
                                   ; recovery's canister scooped

.exportzp REC_MARK                 ; What the recovery's canister carries in
                                   ; its AI byte, which cou_scoop_x16 tests

; ******************************************************************************
;
;       Name: Contracts constants
;       Type: Workspace
;   Category: Contracts
;    Summary: The constants of the contracts board
;
; ******************************************************************************

CON_QQ11    = 4                    ; The board's view type. It is the Master's
                                   ; Sell Cargo screen's, which is free, as the
                                   ; market screen does the selling here, and
                                   ; nothing tests for it. Any view type but
                                   ; space and the ship views gets the lit
                                   ; terminal and its typewriter

CON_HDR_ROW = 1                    ; The column headers' row, the lower row of
                                   ; the band at the top that the text layer
                                   ; always colours light cyan, as the market's
                                   ; and the equipment screen's headers are (the
                                   ; screen has no title): "Connecting..." types
                                   ; there first, and the headers type over it

CON_TIME_ROW = 20                  ; The clock's row, and the standings' on the
                                   ; next, at the foot of the terminal, where
                                   ; the market has the cash

CON_R       = 60                   ; Vertical blanks to the game minute in
                                   ; flight: a real second is a game minute

CON_PHOLD   = 2                    ; Frames the pause's hook holds the clock
                                   ; for: the lap's own wait uses one, and the
                                   ; hold lapses on the frame after the pause
                                   ; ends

CON_JMP_MIN = 2 * 60               ; A jump's time: 2 hours, and CON_LY_MIN more
                                   ; for every tenth of a light year it covers

CON_LY_MIN  = 15                   ; A quarter of an hour for every tenth of a
                                   ; light year, so 19 and a half hours for a
                                   ; jump of seven light years

CON_GAL_MIN = 7 * 24 * 60          ; A galactic jump: a week

CON_MJ_MIN  = 2 * 24 * 60          ; A mis-jump into witchspace: two days (the
                                   ; jump out takes its own time after that)

CON_ANARCHY = 26                   ; An anarchy's danger money, in 256ths of the
                                   ; pay: a tenth (26/256 is 0.102), added to
                                   ; the generator's 0 to 63

CR_JUMP     = 1                    ; The bank's requests (con_call): we have
                                   ; come out of hyperspace, a jump or a
                                   ; galactic jump

CR_MJ       = 2                    ; We have mis-jumped into witchspace

CR_DETAIL   = 3                    ; An offer's detail screen, X = its row
                                   ; (x16-market's F2 keys: RIGHT or RETURN on
                                   ; the board)

CR_BOARD    = 4                    ; The board again, without the dial (LEFT or
                                   ; RETURN on the detail screen)

CR_CONFIRM  = 5                    ; "Confirm?" beneath the detail screen's menu

CR_ACT      = 6                    ; Accept the offer on the board's row X, or
                                   ; abandon the contract in hand if that is the
                                   ; row, then the board again

CR_DOCK     = 7                    ; We have docked: the contract in hand is
                                   ; done here, or has run out of time
                                   ; (x16-missions' docking link)

CR_DEST     = 8                    ; The contract in hand's destination, for W
                                   ; on the charts (x16-route's route_key_x16)

CR_INV      = 9                    ; The contract in hand's line on the
                                   ; inventory screen (x16-missions'
                                   ; nova_cargo_x16)

CR_VDEST    = 10                   ; The destination of the board's row X, for
                                   ; View Route (x16-market's mkt_board_key)

CR_WHERE    = 11                   ; Are we in the contract in hand's
                                   ; destination system, on a survey or a
                                   ; patrol? (con_launch_x16, at every launch)

CR_MESS     = 12                   ; Print the in-flight message X
                                   ; (con_mess_x16, from MESS through
                                   ; x16-missions' mess_tok_x16)

CR_LAST     = CR_MESS

CM_KILL     = 1                    ; The in-flight messages (con_mshow): a
                                   ; patrol's kill, with the kills to go

CM_PATROL   = 2                    ; The patrol's kills are done

CM_SURVEY   = 3                    ; The survey's hours are done

CM_TARGET   = 4                    ; The bounty's target is destroyed: its name,
                                   ; and its last words

CM_RECOV    = 5                    ; The recovery's canister is aboard

CM_LOST     = 6                    ; The recovery's, or the interception's,
                                   ; canister is destroyed

CM_COURIER  = 7                    ; The interception's courier is destroyed,
                                   ; and its canister adrift

CM_SEEN     = 8                    ; The spawn announcements (x16-missions'
                                   ; con_spawn), four lines an event
                                   ; (texts.txt's In flight::,
                                   ; context_flight.inc), one picked at random:
                                   ; the target in range, with its name

CM_SCOURIER = CM_SEEN + 4          ; The interception's courier in range

CM_SCAN     = CM_SEEN + 8          ; The recovery's canister in range

CM_SPIRATE  = CM_SEEN + 12         ; Pirates at the jump's exit, after a VIP, an
                                   ; extraction or a covert delivery

CM_SPOLICE  = CM_SEEN + 16         ; Vipers at the jump's exit, after a fugitive

CM_PEND     = %10000000            ; Set in con_pend with the message the
                                   ; interrupt leaves for the flight loop
                                   ; (con_frame_x16)

MSG_EXT     = 11                   ; What x16-missions gives MESS for a message
                                   ; that is not a standard token: its
                                   ; mess_tok_x16 sends the contracts' to
                                   ; con_mess_x16 while con_msg is set

CON_MDLY    = 60                   ; How long a message stays up, in iterations
                                   ; of the main loop (three seconds, as the
                                   ; Supernova's; MESS gives a second)

SL_TYPE     = 0                    ; The contract in hand, con_slot's 16 bytes
                                   ; (X_BBS + 9 in the commander file): the type
                                   ; in bits 0 to 3 and a classified contract's
                                   ; subtype in bits 4 to 6, 0 for no contract

SL_SYS      = 1                    ; The destination's system number in this
                                   ; galaxy (a galactic jump voids the contract)

SL_DUE      = 2                    ; The deadline, in game minutes on the clock
                                   ; (4 bytes, little-endian)

SL_PAY      = 6                    ; The pay on completion, in whole credits (2
                                   ; bytes): the offer (there is no advance)

SL_COM      = 8                    ; The goods (freight, express, supply,
                                   ; salvage, contraband)

SL_TON      = 9                    ; The tonnage, or the count (kills, or a
                                   ; survey's hours)

SL_NAME     = 10                   ; The name seed (2 bytes), which makes the
                                   ; names and will pick the text's variants

SL_HOLD     = 12                   ; The tonnes booked in the hold, which tnpr
                                   ; counts as full (x16-missions'
                                   ; nova_crgo_x16): the cargo's, or 255 for a
                                   ; passenger, who has the whole hold

SL_GOV      = 13                   ; The issuing station's government, whose
                                   ; voice the request is in wherever we read it

SL_PROG     = 14                   ; The progress: a patrol's kills, or a
                                   ; survey's hours done (con_pirate, con_vbl),
                                   ; held at SL_TON

SL_MIN      = 15                   ; A survey's minutes into the hour being done
                                   ; (con_vbl)

R_OK        = 0                    ; The reasons an offer cannot be taken
                                   ; (con_elig): none

R_INHAND    = 1                    ; A contract is in hand, and we take one at a
                                   ; time

R_STAND     = 2                    ; Classified work whose client wants a
                                   ; standing we do not have (con_vet)

R_DIRTY     = 3                    ; A diplomatic pouch wants a clean record

R_HOLD      = 4                    ; A passenger wants an empty hold

R_ROOM      = 5                    ; The cargo wants room in the hold

OF_ARRAYS   = 17                   ; The offers' byte arrays, of_cat to of_sys,
                                   ; one after another (con_drop)

CL_CLEAN    = %0001                ; The types' classes (con_cls): wants a clean
                                   ; record

CL_PASS     = %0010                ; A passenger, who takes the whole hold

CL_CARGO    = %0100                ; Cargo that the client loads, booked in the
                                   ; hold

CL_FLY      = %1000                ; Completed in the destination's space
                                   ; (survey, patrol), its progress in SL_PROG

CL_PICK     = %10000               ; A passenger collected at the destination
                                   ; (the extraction): the hold is theirs from
                                   ; the pickup, not from the acceptance

CON_TONNE   = 13                   ; The market's items by the tonne are 0 to 12
                                   ; (gold, platinum, gem-stones and alien items
                                   ; are by weight, and ride with a passenger)

CH_SURVEY   = %10000000            ; con_here (con_where): we are in a survey
                                   ; contract's destination system, and con_vbl
                                   ; counts its hours

CH_PATROL   = %01000000            ; We are in a patrol contract's destination
                                   ; system, and con_pirate counts its kills

CH_BOUNTY   = %00100000            ; We are in a bounty contract's destination
                                   ; system: con_spawn puts the target in the
                                   ; sky, con_hit sees it destroyed

CH_RECOV    = %00010000            ; We are in a recovery contract's destination
                                   ; system: con_spawn puts the canister in the
                                   ; sky, con_scoop_x16 takes it aboard, con_hit
                                   ; sees it destroyed

CH_INTCPT   = %00001000            ; We are in an interception contract's
                                   ; destination system: con_spawn puts the
                                   ; courier in the sky, then, once con_hit has
                                   ; seen it destroyed, its canister, which
                                   ; con_scoop_x16 takes aboard

CH_HUNT     = %00000100            ; We have just arrived with a hunted contract
                                   ; in hand (a VIP, an extraction, a covert
                                   ; delivery: pursuers and hunters; a fugitive:
                                   ; the police), and its pursuers are owed at
                                   ; the jump's exit (con_hunted, con_spawn)

CH_SPAWN    = CH_BOUNTY | CH_RECOV | CH_INTCPT | CH_HUNT
                                   ; The jobs with something to put in the sky
                                   ; (con_spawn_x16)

CON_PACK    = 2                    ; The pursuers in a pack

CON_COPS    = 16                   ; The seed's COPS, the ship type of a Viper

REC_MARK    = %00100000            ; What the recovery's canister carries in its
                                   ; AI byte: not the Cougar's canister's
                                   ; COU_MARK (x16-missions), bit 7 clear so it
                                   ; has no AI and never runs TACTICS, bit 0
                                   ; clear so nothing takes it for a ship with
                                   ; an E.C.M.

REC_LOST    = 2                    ; SL_PROG for a recovery whose canister is
                                   ; destroyed: nothing can pay it now

INT_LOST    = 3                    ; SL_PROG for an interception whose canister
                                   ; is destroyed (0 the courier at large, 1
                                   ; destroyed and its canister adrift, 2 the
                                   ; canister aboard)

CON_OIL     = 5                    ; The seed's OIL, the ship type of a cargo
                                   ; canister

CON_NOSH    = 12                   ; The seed's NOSH, the slots in the local
                                   ; bubble of universe

REP_WIN     = 4                    ; The standing's swings: up for a contract
                                   ; done, down for one that runs out of time,
                                   ; and down for one abandoned. An expiry
                                   ; undoes four jobs, and an abandonment three

REP_LOSE    = 16

REP_QUIT    = 12

CON_T1      = 32                   ; The standings at which the tiers start
                                   ; (con_tier): 8 jobs to tier 1, 24 to tier 2
                                   ; and 56 to tier 3, each tier twice the work
                                   ; of the one before, as the combat ranks are

CON_T2      = 96

CON_T3      = 224

MENU_ROW    = 20                   ; The detail screen's menu, three rows
                                   ; (Accept or Abandon, View Route, Return):
                                   ; its first row, the last three of the screen
                                   ; (x16-market's bar has it as MENU_ROW - 3)

CONF_COL    = 20                   ; "Confirm?", on the first item's row, beside
                                   ; it, which leaves the rows to the request

EXP_VAL     = 10                   ; The paired fact rows: the hours after
PAYL_COL    = 20                   ; "Expires:"; the pay's label and its credits
PAYV_COL    = 27

CON_POOR    = 16                   ; The combat tallies the board turns on: Poor
                                   ; to see any work, Average for classified
                                   ; work

CON_AVERAGE = 32

CON_VTIER   = 1                    ; The tier a classified job's client wants in
                                   ; the track it looks at (con_vet, con_vtrk):
                                   ; 1, eight jobs done there, so classified
                                   ; work waits for a record in the plainer
                                   ; kinds; con_vet has CON_T1 for it

CON_MAX     = 8                    ; The contracts on a page of the board, a row
                                   ; each

CON_ROW_OFF = 3                    ; The first contract's row, beneath the
                                   ; column headers, as the market's first
                                   ; item's

SALT_COUR   = $C5                  ; The categories' salts (con_salt), which
                                   ; keep each category's walk its own: Courier

SALT_BOUN   = $3A                  ; Bounty Hunter

SALT_COV    = $9E                  ; Covert

CT_FREIGHT  = 1                    ; The contract types: a tonnage of goods to
                                   ; deliver

CT_COURIER  = 2                    ; A package to deliver, which takes no room

CT_PASSNGR  = 3                    ; A passenger, who takes the whole hold

CT_EXPRESS  = 4                    ; A small tonnage of goods, against a tight
                                   ; clock

CT_DIPLOMAT = 5                    ; A diplomatic pouch

CT_VIP      = 6                    ; A passenger who pays better, and is
                                   ; followed

CT_SUPPLY   = 7                    ; A tonnage of goods to buy ourselves and
                                   ; bring

CT_SALVAGE  = 8                    ; A tonnage of minerals or alloys, mined or
                                   ; scooped

CT_SURVEY   = 9                    ; Hours to spend in the destination's space

CT_PATROL   = 10                   ; Pirates to kill in the destination's space

CT_BOUNTY   = 11                   ; A named pirate to kill

CT_CONTRBND = 12                   ; Illegal goods to deliver

CT_FUGITIVE = 13                   ; A passenger fleeing the law

CT_CLASSIFD = 14                   ; Classified: one of the subtypes below, told
                                   ; only on the detail screen

SUB_COVERT  = 0                    ; The classified subtypes (of_sub): a
                                   ; package, with hunters on the way

SUB_RECOVER = 1                    ; A canister to find and scoop

SUB_EXTRACT = 2                    ; A passenger who is pursued

SUB_REMOVAL = 3                    ; A named target to kill

SUB_INTCPT  = 4                    ; A courier ship to kill, and what it drops
                                   ; to scoop

CT_RECOV    = CT_CLASSIFD + SUB_RECOVER * 16
                                   ; The slot's type byte for a classified
                                   ; recovery, type and subtype together

CT_REMOVAL  = CT_CLASSIFD + SUB_REMOVAL * 16
                                   ; The same for a removal

CT_INTCPT   = CT_CLASSIFD + SUB_INTCPT * 16
                                   ; And for an interception

CT_COVERT   = CT_CLASSIFD + SUB_COVERT * 16
                                   ; And for a covert delivery

CT_EXTRACT  = CT_CLASSIFD + SUB_EXTRACT * 16
                                   ; And for an extraction

DET_GOODS   = 1                    ; The details a type has (con_det): legal
                                   ; goods and a tonnage

DET_SALV    = 2                    ; Minerals or alloys, and a tonnage

DET_ILLEG   = 3                    ; Illegal goods, and a tonnage

DET_COUNT   = 4                    ; A count: kills, or hours

F_TON       = 1                    ; The fields of a description (con_puts): the
                                   ; tonnage, count or hours

F_GOODS     = 2                    ; The goods

F_NAME      = 3                    ; A person's name, from the slot's name seed

F_DEST      = 5                    ; The destination's name (there is no field
                                   ; 4)

F_HRS       = 6                    ; The time allowed, in whole hours

F_ORG       = 7                    ; An organisation: a feudal issuer's house (a
                                   ; name), or a company (a name and a kind)

F_EST       = 8                    ; The journey's estimate, in whole hours: 5 a
                                   ; jump and a quarter a tenth of a light year

F_A         = 9                    ; The goat soup's words, which the text
                                   ; engine fills like fields: <a>, an article
                                   ; settled by the word after it (con_article)

F_HERE      = 10                   ; <here>, the station's system's name

F_HEREIAN   = 11                   ; <hereian>, its adjective: without a final E
                                   ; or I, and "ian" (the planet descriptions'
                                   ; rule)

F_COINED    = 12                   ; <coined>, an invented word from the system
                                   ; names' letter pairs (con_coin)

F_LAST      = F_COINED

CON_AMARK   = F_A                  ; An article's marker in the request: the
                                   ; byte after its "a", which becomes "n" if
                                   ; the word wants "an" (con_asettle), and else
                                   ; prints as nothing

CON_COLMAX  = 8                    ; The bytes below this in the request are
                                   ; colours (x16-text's attributes); from here
                                   ; to the space, nothing

CON_PARA    = 13                   ; A paragraph's end in the request
                                   ; (con_compose, between the opening, the core
                                   ; and the closing): con_just ends the line
                                   ; there, as it is, and leaves a row

F_ESC       = 30                   ; The text engine's escape: {30} n is phrase
                                   ; 128 + n, and each further {30} before n
                                   ; moves on a page of 256. Bytes 128 to 255
                                   ; are phrases 0 to 127

JUST_W      = 38                   ; The width a request is justified to: the
                                   ; terminal's columns 1 to 38, as the system
                                   ; description's

CON_LAST_ROW = MENU_ROW - 1        ; The request's last row, above the menu: a
                                   ; page of it ends there (con_just), and
                                   ; "...more" goes on the menu's first row

CON_FBUF    = $BC00                ; The request buffer: the top kilobyte of the
                                   ; strings bank, composed into through
                                   ; con_farw and read back through con_farr
                                   ; (the request can run to the texts' 640
                                   ; characters and its fields; the string
                                   ; tables are asserted to end before it)

CON_FBUF_END = CON_FBUF + $400

CON_SYS_MIN = 3 * 60               ; The estimate's allowance for each system on
                                   ; the way: 3 hours to get in and out of it

TYPE_COL    = 1                    ; The columns of an offer's row, which uses
                                   ; the terminal's columns 1 to 38 (a column's
                                   ; margin inside the border on each side): the
                                   ; type's label, 8 characters

DEST_COL    = 10                   ; The destination's name, 8 characters at
                                   ; most

DUE_COL     = 21                   ; The time allowed, 6 characters with the
                                   ; decimal point, then "h"

PAY_COL     = 32                   ; The pay, 5 characters, then "Cr", which
                                   ; ends in column 38

CON_LEN     = 37                   ; The size of con_state, which is the size of
                                   ; the board's part of the extension in use
                                   ; (see the deep dive above)

TP_HEAD     = 0                    ; The parts of a request, in the text record
                                   ; (txt_l, txt_v, con_rec): the headline (or
                                   ; euphemism), the opening and its turn, the
                                   ; core and its twist, the closing (or sign-
                                   ; off) and its tag

TP_OPEN     = 1

TP_TURN     = 2

TP_CORE     = 3

TP_TWIST    = 4

TP_CLOSE    = 5

TP_TAG      = 6

TXT_LEN     = 12                   ; The text record's size: the seven parts'
                                   ; variants, the generator's four bytes, the
                                   ; issuing system

CS_CLOCK    = 0                    ; The offsets of the fields in con_state,
                                   ; which are the same as their offsets in
                                   ; X_BBS

CS_REP      = 4

CS_LAST     = 7

CS_SLOT     = 9

LABEL_COL   = 1                    ; The column of the header's labels


TXT_WHITE   = $01                  ; The text colours (x16-text): body text

TXT_LTCYAN  = $02                  ; Titles, banners and labels

TXT_YELLOW  = $03                  ; Numbers

TXT_GREEN   = $04                  ; The contract types (the system
                                   ; description's green)

; ******************************************************************************
;
;       Name: TT208
;       Type: Subroutine
;   Category: Contracts
;    Summary: Show the contracts board (F2, docked)
;
; ------------------------------------------------------------------------------
;
; TT102 jumps here when F2 is pressed while we are docked. This is the stub for
; con_board in the contracts bank: the shared bracket bank_call maps the bank
; in, calls con_board, and returns to TT102's caller, as the jump to here was a
; tail call.
;
; ******************************************************************************

.segment "CODE"

TT208:

        jsr     bank_call          ; Call con_board in bank BANK_CONTRACTS,
                                   ; returning to our caller when it is done

        .word   con_board
        .byte   BANK_CONTRACTS

; ******************************************************************************
;
;       Name: con_call
;       Type: Subroutine
;   Category: Contracts
;    Summary: Call con_body in the contracts bank with a request in A
;
; ------------------------------------------------------------------------------
;
; A subroutine of its own, reached by a JSR: the shared bracket bank_call
; returns to the caller of the stub, not to the byte after its three bytes.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The request: CR_JUMP or CR_MJ (see con_body)
;
; ******************************************************************************

con_call:

        jsr     bank_call          ; Call con_body in bank BANK_CONTRACTS with A
                                   ; intact, returning to our caller when it is
                                   ; done

        .word   con_body
        .byte   BANK_CONTRACTS

; ******************************************************************************
;
;       Name: con_mj_x16
;       Type: Subroutine
;   Category: Contracts
;    Summary: A mis-jump's time on the clock, then RES2
;
; ------------------------------------------------------------------------------
;
; MJP calls this in place of its JSR RES2, as we arrive in witchspace. A
; mis-jump never reaches the arrival hook that the other jumps take, so we also
; ask the missions bank to put the remnant of the Supernova away, in case the
; jump that went wrong started there.
;
; ******************************************************************************

con_mj_x16:

        lda     #CR_MJ             ; Put a mis-jump's time on the clock
        jsr     con_call

        lda     #20                ; Have the missions bank put every system's
        jsr     ext_call           ; drawing back as the game has it, as the
                                   ; arrival request does for the other jumps

        jmp     RES2               ; Reset the flight variables, as MJP was
                                   ; about to, returning from the subroutine
                                   ; using a tail call (MJP uses the Y that RES2
                                   ; leaves)

; ******************************************************************************
;
;       Name: con_pause_x16
;       Type: Subroutine
;   Category: Contracts
;    Summary: Hold the clock while the game is paused
;
; ------------------------------------------------------------------------------
;
; FREEZE, the pause loop, calls this in place of its JSR WSCAN, once a lap, and
; a lap is a vertical blank. Each call holds the clock for the next CON_PHOLD
; frames, and the wait in the lap uses one of them, so the hold is always there
; while we are paused, lapses on the frame after the pause ends, and the clock
; counts again from the one after that.
;
; ******************************************************************************

con_pause_x16:

        lda     #CON_PHOLD         ; Hold the clock for the next two frames
        sta     con_hold

        jmp     WSCAN              ; Wait for the vertical blank, as FREEZE was
                                   ; about to, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: con_vbl
;       Type: Subroutine
;   Category: Contracts
;    Summary: The game clock's tick, called from the interrupt every vertical
;             blank
;
; ------------------------------------------------------------------------------
;
; Uses A only; the interrupt handler has saved the registers.
;
; ******************************************************************************

con_vbl:

        lda     con_hold           ; If the pause is holding the clock, count
        beq     :+                 ; the hold down and return from the
        dec     con_hold           ; subroutine
        rts

:

        lda     QQ12               ; If we are docked, the clock is stopped, so
        bne     @done              ; return from the subroutine

        inc     con_tick           ; Count this vertical blank, and if a game
        lda     con_tick           ; minute's worth have not gone by yet, return
        cmp     #CON_R             ; from the subroutine
        bcc     @done

        stz     con_tick           ; A game minute has gone by: start counting
                                   ; the next

        bit     con_here           ; If we are surveying this system (bit 7 of
        bpl     @clk               ; con_here, con_where), the minute goes
        inc     con_slot+SL_MIN    ; towards the hour, and the hour towards the
        lda     con_slot+SL_MIN    ; survey's hours, held there
        cmp     #60
        bcc     @clk
        stz     con_slot+SL_MIN
        lda     con_slot+SL_PROG
        cmp     con_slot+SL_TON
        bcs     @clk
        inc     con_slot+SL_PROG

        inc     a                  ; If that was the last of the survey's hours,
        cmp     con_slot+SL_TON    ; leave "SURVEY COMPLETE" for the flight loop
        bne     @clk               ; to show (con_frame_x16)
        lda     #CM_SURVEY | CM_PEND
        sta     con_pend

@clk:

        inc     con_clock          ; And add the minute to the clock
        bne     @done
        inc     con_clock+1
        bne     @done
        inc     con_clock+2
        bne     @done
        inc     con_clock+3

@done:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_void
;       Type: Subroutine
;   Category: Contracts
;    Summary: The contract in hand is void: clear it, and the hold it booked
;
; ------------------------------------------------------------------------------
;
; The escape pod calls this (the ship is gone, and the cargo and the passenger
; with it), and so does a galactic jump (the destination is in the old
; galaxy). A death needs nothing: the commander is loaded again as saved.
;
; ******************************************************************************

con_void:

        stz     con_slot+SL_TYPE   ; No contract, nothing booked in the hold,
        stz     con_rsv            ; and nowhere to survey or patrol
        stz     con_here
        rts

; ******************************************************************************
;
;       Name: con_launch_x16
;       Type: Subroutine
;   Category: Contracts
;    Summary: We are launching: are we in the contract in hand's destination
;             system, on a survey or a patrol?
;
; ------------------------------------------------------------------------------
;
; TT110 calls this in place of its JSR RES2, after the launch tunnel. Every
; launch comes this way, the first after a commander is loaded included, which
; is why the arrival's con_where is not enough: a commander saved at a survey's
; or a patrol's destination launches straight into the work.
;
; ******************************************************************************

con_launch_x16:

        lda     #CR_WHERE          ; Ask the contracts bank to set con_here for
        jsr     con_call           ; this system (con_where)

        jmp     RES2               ; Reset the flight variables, as TT110 was
                                   ; about to, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: con_kill_x16
;       Type: Subroutine
;   Category: Contracts
;    Summary: We have killed the ship the flight loop is working on: a
;             patrol's kill, if it is a pirate
;
; ------------------------------------------------------------------------------
;
; The main flight loop calls this in place of its JSR EXNO2 where our laser
; (BURN) or our energy bomb (part 5, after MAL2) has killed the ship it is
; working on, whose NEWB flags are in NEWB. X is the ship's type, which EXNO2
; takes, and is kept. A missile's kill comes through con_mkill_x16.
;
; ******************************************************************************

con_kill_x16:

        lda     NEWB               ; The ship's NEWB flags: a kill for the
        jsr     con_pirate         ; patrol if it is a pirate's and we are on
                                   ; patrol here

        lda     XSAV               ; The ship's slot: the bounty's target, if it
        jsr     con_hit            ; is the one

        jmp     EXNO2              ; Process the kill, as the flight loop was
                                   ; about to, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: con_mkill_x16
;       Type: Subroutine
;   Category: Contracts
;    Summary: Our missile has reached its target: a patrol's kill, if it has
;             killed a pirate
;
; ------------------------------------------------------------------------------
;
; TACTICS calls this at TA353 in place of its JSR EXNO2, where (V) points at
; the target's data block. The target has just been killed (bit 7 of its byte
; #31, set at TA87) unless it was exploding already (bit 5), in which case the
; missile is counting the kill again, as the original does, and the patrol
; does not.
;
; ******************************************************************************

con_mkill_x16:

        ldy     #31                ; If the target was exploding already, jump
        lda     (V),y              ; to @done
        and     #%00100000
        bne     @done

        ldy     #36                ; The target's NEWB flags: a kill for the
        lda     (V),y              ; patrol if it is a pirate's and we are on
        jsr     con_pirate         ; patrol here

        txa                        ; The target's slot, which TA87 left in X:
        jsr     con_hit            ; the bounty's target, if it is the one

@done:

        jmp     EXNO2              ; Process the kill, as TACTICS was about to,
                                   ; returning from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: con_pirate
;       Type: Subroutine
;   Category: Contracts
;    Summary: A ship with the NEWB flags in A has been killed: if it is a
;             pirate and we are on patrol in this system, one more kill
;             towards the patrol's count, held there
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The killed ship's NEWB flags
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   X                   X is preserved
;
; ******************************************************************************

con_pirate:

        and     #%00001000         ; If the ship is not a pirate (bit 3 of its
        beq     @done              ; NEWB flags), return from the subroutine

        bit     con_here           ; If we are not on patrol in this system (bit
        bvc     @done              ; 6 of con_here, con_where), return from the
                                   ; subroutine

        lda     con_slot+SL_PROG   ; One more kill towards the patrol's count,
        cmp     con_slot+SL_TON    ; held there
        bcs     @done
        inc     con_slot+SL_PROG

        lda     #CM_KILL           ; And say so: "ONE LESS PIRATE" and the kills
        ldy     con_slot+SL_PROG   ; to go, or with the count reached, "PATROL
        cpy     con_slot+SL_TON    ; COMPLETE", returning from the subroutine
        beq     :+                 ; using a tail call
        jmp     con_mshow

:

        lda     #CM_PATROL
        jmp     con_mshow

@done:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_hit
;       Type: Subroutine
;   Category: Contracts
;    Summary: The ship in slot A has been killed: a bounty's or a removal's
;             target, and the job is done; an interception's courier, and its
;             canister is adrift; a recovery's or an interception's canister,
;             and the job is lost; and says so
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The killed ship's slot
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   X                   X is preserved
;
; ******************************************************************************

con_hit:

        cmp     con_tgt            ; If this is not the target's slot, or there
        bne     @done              ; is no target (slot 0 is the planet's, and
        lda     con_tgt            ; is never killed), return from the
        bne     @hit               ; subroutine

@done:

        rts                        ; Return from the subroutine

@hit:

        stz     con_tgt            ; It is destroyed. For an interception, jump
        lda     con_here           ; to @int
        and     #CH_INTCPT
        bne     @int

        lda     con_here           ; For a recovery, that is the canister, and
        and     #CH_RECOV          ; the job is lost (REC_LOST): jump to @lost
        beq     @target
        lda     #REC_LOST
        bra     @lost

@target:

        stz     con_here           ; For a bounty or a removal, the target: the
        inc     con_slot+SL_PROG   ; job is done, nothing more comes here, and
        lda     #CM_TARGET         ; the target's last words ("CEGELAON SOMAAGE:
        jmp     con_mshow          ; NOOOOOOOO!"), returning from the subroutine
                                   ; using a tail call

@int:

        lda     con_slot+SL_PROG   ; An interception with the courier at large:
        bne     @intlost           ; it is the courier, and its canister is
        inc     con_slot+SL_PROG   ; adrift now (con_spawn puts it in the sky,
        lda     #CM_COURIER        ; so the flag stays), returning from the
        jmp     con_mshow          ; subroutine using a tail call

@intlost:

        lda     #INT_LOST          ; Otherwise it is the canister, and the job
                                   ; is lost (INT_LOST)

@lost:

        sta     con_slot+SL_PROG   ; The canister is destroyed: nothing can pay
        stz     con_here           ; the job now, nothing more comes here, and
        lda     #CM_LOST           ; "CANISTER DESTROYED", returning from the
        jmp     con_mshow          ; subroutine using a tail call

; ******************************************************************************
;
;       Name: con_scoop_x16
;       Type: Subroutine
;   Category: Contracts
;    Summary: The recovery's canister is scooped: it is aboard, and the job is
;             done
;
; ------------------------------------------------------------------------------
;
; x16-missions' cou_scoop_x16, which the flight loop calls where a scooped
; canister gets its contents, sends the canister marked REC_MARK here. The
; canister takes nothing from the hold (a black box is no cargo), so this
; rejoins the flight loop past the hold, as the Cougar's canister does: MLOOP
; sets the stack pointer back on every pass, which is how the seed's own jumps
; out of the loop work.
;
; ******************************************************************************

con_scoop_x16:

        inc     con_slot+SL_PROG   ; The canister is aboard (a recovery's
        stz     con_here           ; SL_PROG 1, an interception's 2), nothing
        lda     #CM_RECOV          ; more comes here, and say so
        jsr     con_mshow

        asl     NEWB               ; Set bit 7 of the canister's flags, which is
        sec                        ; what the flight loop does to an item it has
        ror     NEWB               ; taken

        jmp     MA65               ; Rejoin the flight loop past the collision
                                   ; checks and the hold

; ******************************************************************************
;
;       Name: con_rm_x16
;       Type: Subroutine
;   Category: Contracts
;    Summary: A ship is leaving the bubble: the bounty's target's slot kept in
;             step
;
; ------------------------------------------------------------------------------
;
; KILLSHP calls this in place of its first instruction, STX XX4, with the slot
; being removed in X. KILLSHP closes the slots above it up by one, so a target
; above the slot moves down one; the target itself leaving means it is
; destroyed (con_hit has counted it) or has flown out of range (con_spawn
; puts another in the sky).
;
; ******************************************************************************

con_rm_x16:

        stx     XX4                ; Keep the slot, as KILLSHP was about to

        cpx     con_tgt            ; If it is the target's, the target is gone:
        bne     :+                 ; return from the subroutine
        stz     con_tgt
        rts

:

        bcs     :+                 ; If it is below the target's, the target
        dec     con_tgt            ; moves down one

:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_mshow
;       Type: Subroutine
;   Category: Contracts
;    Summary: Show the contracts' in-flight message A
;
; ------------------------------------------------------------------------------
;
; The words are in the contracts bank (con_mess). MESS prints its token through
; x16-missions' mess_tok_x16, which sends it to con_mess_x16 while con_msg is
; set; MESS prints it twice, once to measure it, so con_msg stays set across
; the call. The message stays up CON_MDLY iterations, as the Supernova's do.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The message, CM_KILL, CM_PATROL or CM_SURVEY
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   X                   X is preserved
;
; ******************************************************************************

con_mshow:

        sta     con_msg            ; The message, for con_mess_x16

        phx                        ; Show it, keeping X for the kill hooks'
        lda     #MSG_EXT           ; EXNO2
        jsr     MESS
        lda     #CON_MDLY
        sta     DLY
        plx

        stz     con_msg            ; Shown

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_mess_x16
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print the contracts' in-flight message (from MESS, through
;             x16-missions' mess_tok_x16)
;
; ******************************************************************************

con_mess_x16:

        ldx     con_msg            ; Have the contracts bank print message X,
        lda     #CR_MESS           ; returning from the subroutine using a tail
        jmp     con_call           ; call

; ******************************************************************************
;
;       Name: con_frame_x16
;       Type: Subroutine
;   Category: Contracts
;    Summary: Show the message the interrupt left, if any (from the flight
;             loop, through x16-missions' nova_tick_x16)
;
; ------------------------------------------------------------------------------
;
; The clock's tick runs from the interrupt, where nothing can be printed, so
; the survey's completion is left in con_pend with CM_PEND set, and shown
; here, within a couple of seconds (the hook runs every 32 iterations of the
; main loop).
;
; ******************************************************************************

con_frame_x16:

        lda     con_pend           ; If no message is pending, return from the
        bpl     @done              ; subroutine

        and     #%01111111         ; Take it, and show it, returning from the
        stz     con_pend           ; subroutine using a tail call
        jmp     con_mshow

@done:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_farb
;       Type: Subroutine
;   Category: Contracts
;    Summary: Read a byte of the contracts' texts, in their own bank
;
; ------------------------------------------------------------------------------
;
; The contracts bank's code cannot map a text bank in, as it would map itself
; out, so it reads the texts through this, in main memory: map the text bank
; in, read the byte, and map the caller's bank back. The bank and the address
; are patched in by the caller (con_fset, con_putq).
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The offset from the patched address
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The byte
;
;   X, Y                X and Y are preserved
;
; ******************************************************************************

con_farb:

        phy                        ; The caller's bank, and the text bank in
        ldy     RAM_BANK           ; (the bank is patched in too, by con_fset:
                                   ; the texts span BANK_CONTEXT and the three
                                   ; banks after it, the strings are in
                                   ; BANK_CONSTR)

con_farb_bk:

        lda     #BANK_CONTEXT
        sta     RAM_BANK

con_farb_ld:

        lda     $FFFF,x            ; The byte (the address is patched in)

        sty     RAM_BANK           ; The caller's bank back
        ply
        rts

; ******************************************************************************
;
;       Name: con_farw
;       Type: Subroutine
;   Category: Contracts
;    Summary: Add the byte in A to the request, in the strings bank
;
; ------------------------------------------------------------------------------
;
; The request is composed into the top of the strings bank (CON_FBUF),
; so it may run to the texts' 640 characters and its fields (the contracts
; bank has no room for such a buffer, and DASC's BUF is 90 bytes). As with
; con_farb, the bank cannot map the text bank in itself, so the store is
; here, in main memory. The address is where the next byte goes: con_compose
; sets it to CON_FBUF, and each byte stored moves it on.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The byte
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A, Y                A and Y are preserved
;
; ******************************************************************************

con_farw:

        ldx     RAM_BANK           ; The caller's bank, and the strings bank in
        phx
        ldx     #BANK_CONSTR
        stx     RAM_BANK

con_farw_st:

        sta     $FFFF              ; The byte, at the request's end (the address
                                   ; is patched in: con_compose sets it)

        plx                        ; The caller's bank back
        stx     RAM_BANK

        inc     con_farw_st+1      ; The end moves on
        bne     :+
        inc     con_farw_st+2

:

        rts

; ******************************************************************************
;
;       Name: con_farr
;       Type: Subroutine
;   Category: Contracts
;    Summary: Read a byte of the request, in the strings bank
;
; ------------------------------------------------------------------------------
;
; con_farb's twin for the request: the address is patched in by con_compose
; (the request's start, CON_FBUF) and moved on by con_just, a line at a time.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The offset from the patched address
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The byte
;
;   X, Y                X and Y are preserved
;
; ******************************************************************************

con_farr:

        phy                        ; The caller's bank, and the strings bank in
        ldy     RAM_BANK
        lda     #BANK_CONSTR
        sta     RAM_BANK

con_farr_ld:

        lda     $FFFF,x            ; The byte (the address is patched in)

        sty     RAM_BANK           ; The caller's bank back
        ply
        rts

; ******************************************************************************
;
;       Name: con_state
;       Type: Workspace
;   Category: Contracts
;    Summary: The contracts board's state, in main memory
;
; ******************************************************************************

.segment "BSS"

con_state:

con_clock:  .res 4                 ; The game clock, in game minutes, little-
                                   ; endian (X_BBS + 0)

con_rep:    .res 3                 ; The standings: Courier, Bounty Hunter,
                                   ; Covert, each 0 to 255 (X_BBS + 4)

con_last:   .res 2                 ; The destination of the last contract
                                   ; accepted, as (x, y) (X_BBS + 7)

con_slot:   .res 16                ; The contract in hand, all zero when there
                                   ; is none (X_BBS + 9)

con_rec:    .res TXT_LEN           ; Its text record (con_textrec): the variants
                                   ; dealt to its seven parts, the four bytes
                                   ; its generator was seeded with, and the
                                   ; issuing station's system number, so its
                                   ; request reads the same anywhere (X_BBS +
                                   ; 25)

con_tick:   .res 1                 ; con_vbl: vertical blanks into the current
                                   ; game minute

con_hold:   .res 1                 ; con_vbl: frames that the pause is holding
                                   ; the clock for

con_view:   .res 1                 ; Bit 7 set while the galactic chart is
                                   ; showing a contract's route (View Route): F2
                                   ; goes back to the contract's detail screen
                                   ; instead of dialling the board. The dock
                                   ; hook clears it on any screen that is not a
                                   ; chart (x16-market's mkt_key_x16)

con_here:   .res 1                 ; CH_SURVEY while we are in a survey
                                   ; contract's destination system, CH_PATROL a
                                   ; patrol's, otherwise 0 (con_where, at the
                                   ; arrival and the launch; cleared with the
                                   ; contract): con_vbl counts the survey's
                                   ; hours by it, con_pirate the patrol's kills

con_msg:    .res 1                 ; The in-flight message being shown
                                   ; (con_mshow), for x16-missions' mess_tok_x16
                                   ; to send to con_mess_x16; 0 otherwise

con_pend:   .res 1                 ; A message the interrupt has left for the
                                   ; flight loop, with CM_PEND set (con_vbl,
                                   ; con_frame_x16)

con_tgt:    .res 1                 ; The slot of the bounty's target while it is
                                   ; in the sky, otherwise 0 (con_spawn puts it
                                   ; there; con_rm_x16 keeps it in step as
                                   ; KILLSHP closes the slots up; con_hit clears
                                   ; it at the kill, con_where at an arrival or
                                   ; a launch)

.assert con_rec + TXT_LEN - con_state = CON_LEN, error, "con_state size"

.assert * - con_state = CON_ALL, error, "the run-time bytes"

CON_ALL     = 7 + CON_LEN          ; con_state and the run-time bytes after it
                                   ; (con_tick to con_tgt), which the new game
                                   ; zeroes (x16-missions): BSS is power-on
                                   ; noise, and a pending message there would
                                   ; show a garbled one on the first launch
                                   ; after a boot

con_rsv     = con_slot + SL_HOLD   ; The tonnes booked in the hold, which the
                                   ; resident tnpr hook reads

; ******************************************************************************
;
;       Name: CONHDR
;       Type: Variable
;   Category: Contracts
;    Summary: The load header of CONTRACT.BIN
;
; ******************************************************************************

.segment "CONHDR"

        .word   $A000              ; The KERNAL loads the bank's body here

; ******************************************************************************
;
;       Name: con_body
;       Type: Subroutine
;   Category: Contracts
;    Summary: The contracts bank's requests
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The request:
;
;                         * CR_JUMP = we have come out of hyperspace (QQ8 is
;                           the jump's distance, 0 for a galactic jump)
;
;                         * CR_MJ = we have mis-jumped into witchspace
;
; ******************************************************************************

.segment "CONBANK"

con_body:

        stz     con_cap            ; Printing goes to the screen, and names are
        ldy     #%10000000         ; in Sentence Case (the bank's workspace is
        sty     con_case           ; not cleared when it loads); A is the
                                   ; request

        cmp     #CR_LAST+1         ; A request we do not know: return from the
        bcs     @none              ; subroutine
        asl     a                  ; Jump to the request's routine from con_req,
        phx                        ; keeping X, which some of them take
        tax
        lda     con_req-2,x
        sta     con_jv
        lda     con_req-1,x
        sta     con_jv+1
        plx
        jmp     (con_jv)

@none:

        rts

con_req:                           ; The requests' routines, from CR_JUMP on

        .word   con_jump, con_mjump, con_detail, con_reboard
        .word   con_confirm, con_act, con_dock, con_dest
        .word   con_inv, con_vdest, con_where, con_mess

con_mjump:

        stz     con_here           ; A mis-jump: witchspace is nobody's
        stz     con_tgt            ; destination, and there is no target in it

        lda     #<CON_MJ_MIN       ; Put two days on the clock, returning from
        ldx     #>CON_MJ_MIN       ; the subroutine using a tail call
        ldy     #0
        jmp     con_add

; ******************************************************************************
;
;       Name: con_jump
;       Type: Subroutine
;   Category: Contracts
;    Summary: Put a jump's time on the clock
;
; ------------------------------------------------------------------------------
;
; First the arrival sets con_here (con_where) for the job's progress to come,
; and the pursuers owed to a hunted contract (con_hunted). Then the time: a
; jump takes CON_JMP_MIN minutes and CON_LY_MIN more for every tenth of a
; light year in QQ8. A galactic jump's distance is zero, which no other jump's
; can be (hyp will not start a jump to the present system), and it takes
; CON_GAL_MIN.
;
; The distance's minutes are QQ8 * CON_LY_MIN by con_mul, in 24 bits (a first
; cut shifted and subtracted for the 60 of the time).
;
; ******************************************************************************

con_jump:

        jsr     con_where          ; We have arrived: are we in the contract in
                                   ; hand's destination system, on a survey or a
                                   ; patrol? (con_here; a galactic jump voids
                                   ; the contract below, which clears it again)
        jsr     con_hunted         ; And with a hunted contract in hand, its
                                   ; pursuers are owed at this jump's exit

        lda     QQ8                ; If the distance is not zero, jump to @far
        ora     QQ8+1
        bne     @far

        jsr     con_void           ; A galactic jump: the contract in hand is
                                   ; void, as its destination is in the old
                                   ; galaxy

        lda     #<CON_GAL_MIN      ; And a week on the clock, returning from the
        ldx     #>CON_GAL_MIN      ; subroutine using a tail call
        ldy     #0
        jmp     con_add

@far:

        lda     QQ8                ; Set (Y X A) = QQ8 * CON_LY_MIN +
        sta     m_b                ; CON_JMP_MIN, the jump's minutes (con_mul:
        lda     QQ8+1              ; m_b(1 0) times A into m_r(2 1 0))
        sta     m_b+1
        lda     #CON_LY_MIN
        jsr     con_mul
        clc
        lda     m_r
        adc     #<CON_JMP_MIN
        pha
        lda     m_r+1
        adc     #>CON_JMP_MIN
        tax
        lda     m_r+2
        adc     #0
        tay
        pla

                                   ; Fall through into con_add to put it on the
                                   ; clock

; ******************************************************************************
;
;       Name: con_add
;       Type: Subroutine
;   Category: Contracts
;    Summary: Add a number of minutes to the game clock
;
; ------------------------------------------------------------------------------
;
; The interrupt adds to the clock too, so the addition is made with interrupts
; masked, or a tick in the middle of it could be lost, or carried twice.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   (Y X A)             The minutes, a 24-bit number
;
; ******************************************************************************

con_add:

        php                        ; Mask the interrupt, remembering whether it
        sei                        ; was masked already

        clc                        ; con_clock(3 2 1 0) = con_clock + (Y X A)
        adc     con_clock
        sta     con_clock
        txa
        adc     con_clock+1
        sta     con_clock+1
        tya
        adc     con_clock+2
        sta     con_clock+2
        lda     #0
        adc     con_clock+3
        sta     con_clock+3

        plp                        ; Let the interrupt back in, if it was

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_board
;       Type: Subroutine
;   Category: Contracts
;    Summary: Dial the board, then show it (or, from a contract's View Route,
;             go back to the contract)
;
; ******************************************************************************

con_board:

        stz     con_cap            ; Printing goes to the screen, and names are
        ldy     #%10000000         ; in Sentence Case (the bank's workspace is
        sty     con_case           ; not cleared when it loads: the board's
                                   ; names were in whatever case it held)

        bit     con_view           ; If the galactic chart is a contract's View
        bpl     :+                 ; Route, F2 goes back to the contract: the
        stz     con_view           ; docked bank draws its detail screen again,
        jsr     bank_call          ; with the bar on View Route, returning from
        .word   mkt_board_back     ; the subroutine using the bracket's tail
        .byte   BANK_DOCKED        ; call

:

.if BBS_REROLL

        jsr     CTRLmc             ; TESTING ONLY (DEBUG=1 REROLL=1): with Ctrl
        bpl     :+                 ; held, F2 rolls the board again, as a
        inc     QQ26               ; hyperspace out and back would: the market's
                                   ; random byte, QQ26, is the roll

:

.endif

        lda     #CON_QQ11          ; Clear the terminal and draw its border,
        jsr     TRADEMODE          ; with the board's view type

        jsr     con_dial           ; The dial-up, typed at the line speed, the
                                   ; government's connect line last

        jsr     con_gen            ; Make the board while it stands: the route
                                   ; search takes up to half a second

        jsr     con_reboard        ; The terminal cleared, and the board shown

        lda     con_rows           ; Last, the highlight bar on the first row,
        beq     @empty             ; the market's and the equipment screen's
                                   ; bar: mkt_board_on in the docked bank sets
                                   ; it up for the board's rows, and the arrow
                                   ; keys move it from the dock loop's hook, as
                                   ; they do on those screens; with no rows, the
                                   ; bar goes on the empty board's Return
                                   ; (mkt_board_empty). The bracket returns from
                                   ; the subroutine using a tail call

        jsr     bank_call
        .word   mkt_board_on
        .byte   BANK_DOCKED

@empty:

        jsr     bank_call
        .word   mkt_board_empty
        .byte   BANK_DOCKED

; ******************************************************************************
;
;       Name: con_dial
;       Type: Subroutine
;   Category: Contracts
;    Summary: The dial-up before the board: the node line and the
;             government's connect line composed, and the docked bank's
;             typer called
;
; ------------------------------------------------------------------------------
;
; The dial-up, laid out as a Prestel session: "Connecting to GAL-TEL...", the
; line speed and "CARRIER DETECTED", "GAL-TEL Contracts Exchange", "<system>
; node" and the government's connect line, typed a line at a time by the
; terminal typewriter, a key skipping the waits between them. The fixed lines
; and the typing are the docked bank's (x16-market's mkt_dial, which has the
; room); this composes the two lines that need the texts into the request
; buffer, a 13 between them, the green before the second and a 0 after, and
; leaves con_farr pointed at them. The connect line is the first deal of the
; government's list on this board, its Words drawn from the deck's generator,
; so the same board dials the same.
;
; ******************************************************************************

con_dial:

        lda     #<CON_FBUF         ; An empty request buffer, with con_farr at
        sta     con_farw_st+1      ; its start for the typer, and everything
        sta     con_farr_ld+1      ; printed from here on going into it
        lda     #>CON_FBUF
        sta     con_farw_st+2
        sta     con_farr_ld+2
        lda     #%10000000
        sta     con_cap
        sta     con_sent
        stz     con_apos+1

        lda     #$FF               ; The node: this system's name, as <here>
        sta     txt_sys            ; gives it, and " node", then the line's end
        lda     #F_HERE
        jsr     con_fld
        ldx     #d_node - con_dstr
        jsr     con_putd
        lda     #13
        jsr     con_app

        lda     #TXT_GREEN         ; The government's connect line, in the
        jsr     con_app            ; description's green: the first deal of its
        jsr     con_bseed          ; list on this board (its Words from the
        lda     gov                ; deck's generator, where con_deal leaves it)
        and     #7
        clc
        adc     #CTX_L_CONNECT
        pha
        ldy     #0
        jsr     con_deal
        tay
        pla
        jsr     con_sayv

        jsr     con_asettle        ; An article in it settled, the text's end
        lda     #0                 ; marked, and printing to the screen again
        jsr     con_app
        stz     con_cap

        jsr     bank_call          ; Typed by the docked bank at the line speed,
        .word   mkt_dial           ; which returns to our caller when it is done
        .byte   BANK_DOCKED

; ******************************************************************************
;
;       Name: con_reboard
;       Type: Subroutine
;   Category: Contracts
;    Summary: Show the board again, without the dial (back from an offer's
;             detail screen)
;
; ------------------------------------------------------------------------------
;
; The board is still in the bank from the dial, so this only draws it; the
; docked bank's key code puts the bar back on the offer we left.
;
; ******************************************************************************

con_reboard:

        lda     #CON_QQ11          ; Clear the terminal and draw its border,
        jsr     TRADEMODE          ; with the board's view type

                                   ; Fall through into con_show to show the
                                   ; board

; ******************************************************************************
;
;       Name: con_show
;       Type: Subroutine
;   Category: Contracts
;    Summary: Show the board: the column headers, the offers, and the clock
;             and the standings at the foot
;
; ******************************************************************************

con_show:

                                   ; We are through: the column headers type
                                   ; over "Connecting..." (they are the longer,
                                   ; spaces and all), in the band's light cyan,
                                   ; as the market's and the equipment screen's
                                   ; are

        stz     XC
        ldx     #con_s_hdr - con_strs
        jsr     con_puts

        jsr     con_list           ; List the offers beneath them

        lda     con_rows           ; No rows at all: why ("Insufficient
        bne     @foot              ; reputation." below Poor, else "Nothing on
        lda     #CON_ROW_OFF       ; offer today."), and Return, which the
        sta     con_frow           ; docked bank puts the bar on
        jsr     con_newrow         ; (mkt_board_empty), on the rows con_newrow
        ldx     #k_norep - con_kstr ; gives
        lda     TALLY+1
        bne     :+
        lda     TALLY
        cmp     #CON_POOR
        bcc     :++

:

        ldx     #k_none - con_kstr

:

        jsr     con_putk
        jsr     con_newrow
        ldx     #k_thanks - con_kstr
        jsr     con_putk
        inc     con_frow
        jsr     con_newrow
        ldx     #x_back - con_xstr
        jsr     con_putx

@foot:

        lda     #CON_TIME_ROW      ; The clock, at the foot of the terminal, as
        sta     YC                 ; a stardate: 3120 for the universe's year,
                                   ; roughly, 1984 for the game's release, and
                                   ; the game clock in whole hours, five digits
                                   ; with a point before the last, as Star
                                   ; Trek's stardates have one
        lda     #TXT_LTCYAN        ; "Stardate" in the label colour, as the
        sta     text_attr          ; standings' names are
        lda     #LABEL_COL
        sta     XC
        ldx     #con_s_time - con_strs
        jsr     con_puts

        lda     #TXT_YELLOW        ; Then the number, in the number yellow: the
        sta     text_attr          ; year and the release
        ldx     #con_s_sd - con_strs
        jsr     con_puts

        jsr     con_hours          ; And the hours, K(0 1 2 3), five digits with
        jsr     con_digits         ; leading zeroes and a point before the last
        lda     U                  ; (so 0000.0 to 9999.9 is 11 years of game
        cmp     #2                 ; time; a longer clock grows a digit). Set U
        bcs     :+                 ; to the digits, at least two, the one before
        lda     #2                 ; the point included
        sta     U

:

        lda     #5                 ; The leading zeroes, to five digits
        sec
        sbc     U
        bcc     @hrs
        beq     @hrs
        tax

:

        lda     #'0'
        phx
        jsr     CHPR
        plx
        dex
        bne     :-

@hrs:

        inc     U                  ; Then the number, with its point before the
        sec                        ; last digit (BPRNT's width counts the point)
        jsr     BPRNT

        inc     YC                 ; The standings, on the next row, each
        lda     #LABEL_COL         ; track's name as a label and its tier as a
        sta     XC                 ; number
        ldy     #0                 ; Y counts the three tracks

@track:

        lda     #TXT_LTCYAN        ; The track's name, in the label colour
        sta     text_attr
        ldx     con_track,y
        phy
        jsr     con_puts
        ply

        lda     #TXT_YELLOW        ; Then its tier, in the number yellow, 0 to 3
        sta     text_attr          ; (con_tier), as one digit
        lda     con_rep,y
        jsr     con_tier
        ora     #'0'
        phy
        jsr     CHPR
        ply

        iny                        ; Loop back for the next track, until we have
        cpy     #3                 ; printed all three
        bne     @track

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_puts
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print one of the board's strings, filling in its fields
;
; ------------------------------------------------------------------------------
;
; The strings are in three tables, each under 256 bytes so that a byte offset
; reaches all of it: con_strs (the screen's words and the types' labels),
; con_tstr (the inventory's words), con_dstr (the detail screen's words),
; con_nstr (the classified jobs' names), con_kstr (the pickup's words) and
; con_xstr (the menu's and the docking screen's). con_puts, con_putt,
; con_putd, con_putn, con_putk and con_putx print from each, through con_putf,
; as the six tables live in the strings bank; con_putp prints from any
; address in this bank.
; con_putq prints from the text banks (con_far set, con_fset having pointed
; con_farb at the string), which is how the requests' texts are printed:
; bytes 128 to 255, and 30 followed by a number, are phrases (con_phrase).
;
; A byte from 1 to F_LAST in a string is a field, which con_field fills in from
; the contract being listed: the tonnage or count, the goods, a name, the
; destination, the time allowed, an organisation or the journey's estimate.
; Where we are (the offset, the string's address, which is the operand of the
; load, and its bank) is kept on the stack round a field and a phrase, as they
; print strings of their own.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The string's offset from the table. A string ends with
;                       a zero byte
;
; ******************************************************************************

con_putx:

        lda     #>con_xstr         ; Print from the menu's and the docking
        ldy     #<con_xstr         ; screen's words, in the strings bank
        bra     con_putf

con_putn:

        lda     #>con_nstr         ; Print from the classified jobs' names, in
        ldy     #<con_nstr         ; the strings bank
        bra     con_putf

con_putk:

        lda     #>con_kstr         ; Print from the pickup's words, in the
        ldy     #<con_kstr         ; strings bank
        bra     con_putf

con_putd:

        lda     #>con_dstr         ; Print from the detail screen's words, in
        ldy     #<con_dstr         ; the strings bank
        bra     con_putf

con_putt:

        lda     #>con_tstr         ; Print from the descriptions, in the strings
        ldy     #<con_tstr         ; bank
        bra     con_putf

con_puts:

        lda     #>con_strs         ; Print from the screen's words and the
        ldy     #<con_strs         ; labels, in the strings bank
        bra     con_putf

con_putf:

        pha                        ; From the strings bank: its bank into
        lda     #BANK_CONSTR       ; con_farb, and con_far set
        sta     con_farb_bk+1
        lda     #%10000000
        sta     con_far
        pla
        bra     con_putq

con_putp:

        stz     con_far            ; From this bank

con_putq:

        sty     @ld+1              ; Point the load at the table (A Y), and
        sta     @ld+2              ; con_farb's too, for the text bank
        sty     con_farb_ld+1
        sta     con_farb_ld+2

@get:

        jsr     @byte              ; Fetch the next character, from a text bank
        cmp     #0                 ; if con_far has bit 7 set, and if it is the
                                   ; zero at the end, return from the subroutine

@got:

        beq     @done

        cmp     #F_LAST+1          ; If it is a field, jump to @fld
        bcc     @fld

        cmp     #F_ESC             ; If it is the escape, jump to @esc for an
        beq     @esc               ; extended phrase

        cmp     #128               ; If it is a phrase, 0 to 127, jump to @phr
        bcs     @phr

        cmp     #CTX_TK_PHRX       ; If it is a Words table, 13 to 29, jump to
        bcc     @word              ; @word

        phx                        ; Print it as it is (or add it to the
        jsr     con_chr            ; request, while con_cap is set), keeping X,
        plx                        ; the offset

@next:

        inx                        ; Loop back for the next character
        bne     @get

@done:

        rts

@word:

        sec                        ; The Words table: the code less 13, or for
        sbc     #CTX_TK_WORD       ; code 29 the byte after it, which X steps
        cmp     #CTX_TK_WORDX - CTX_TK_WORD ; over, plus 16
        bne     :+
        inx
        jsr     @byte
        clc
        adc     #16

:

        clc                        ; Its list; keep where we are, say one of its
        adc     #CTX_L_WORD        ; options (con_wsay), and carry on from where
        jsr     @keep              ; we were
        jsr     con_wsay
        jmp     @back

@esc:

        lda     #%10000000         ; The escape: con_pn(1 0) = 128 + 256 * (the
        sta     con_pn             ; {30}s - 1) + n, from the bytes after it,
                                   ; which X steps over

        stz     con_pn+1

@e30:

        inx                        ; The next byte: another {30} is another page
        jsr     @byte
        cmp     #F_ESC
        bne     @en
        inc     con_pn+1
        bra     @e30

@en:

        clc                        ; Add n
        adc     con_pn
        sta     con_pn
        bcc     @say
        inc     con_pn+1
        bra     @say

@phr:

        and     #%01111111         ; A phrase 0 to 127
        sta     con_pn
        stz     con_pn+1

@say:

        jsr     @keep              ; Keep where we are, print the phrase con_pn,
        jsr     con_phrase         ; and carry on from where we were
        bra     @back

@fld:

        jsr     @keep              ; Keep where we are, which a field's own
                                   ; string moves

        jsr     con_fld            ; Fill in the field (or add it to the
                                   ; request, while con_cap is set)

        lda     #TXT_WHITE         ; Back to the body colour, as a number leaves
        sta     text_attr          ; the number yellow

@back:

        pla                        ; Put back the bank, the table and the
        sta     con_farb_bk+1      ; offset, and carry on
        pla
        sta     con_far
        pla
        sta     @ld+2
        sta     con_farb_ld+2
        pla
        sta     @ld+1
        sta     con_farb_ld+1
        plx
        jmp     @next

@keep:

        ply                        ; Push the offset, the table's address, where
        sty     con_ret            ; it is, and the bank beneath our own return
        ply                        ; address
        sty     con_ret+1
        phx
        ldy     @ld+1
        phy
        ldy     @ld+2
        phy
        ldy     con_far
        phy
        ldy     con_farb_bk+1
        phy
        ldy     con_ret+1
        phy
        ldy     con_ret
        phy
        rts

@byte:

        bit     con_far            ; The byte at X, from wherever the string is:
        bmi     :+                 ; in a text bank, through con_farb, or here
                                   ; (the load is patched)

@ld:

        lda     con_strs,x
        rts

:

        jmp     con_farb

; ******************************************************************************
;
;       Name: con_field
;       Type: Subroutine
;   Category: Contracts
;    Summary: Fill in a field of a description, from the contract being listed
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The field: F_TON, F_GOODS, F_NAME, F_DEST, F_HRS,
;                       F_ORG or F_EST
;
;   g_slot              The contract
;
; ******************************************************************************

con_field:

        ldx     g_slot

        cmp     #F_TON             ; The tonnage, count or hours, in as few
        bne     @goods             ; digits as it needs
        lda     of_ton,x
        jmp     con_num

@goods:

        cmp     #F_GOODS           ; The goods: the market's name for them,
        bne     @name              ; recursive token 48 + the item, in Sentence
        lda     #%10000000         ; Case
        sta     QQ17
        lda     of_com,x
        clc
        adc     #208
        jmp     TT27

@name:

        cmp     #F_NAME            ; A name and a family name, each a system's
        bne     @gov               ; name made from the slot's name seed
        lda     of_n0,x
        sta     con_r
        lda     of_n1,x
        ora     #1
        sta     con_r+1
        jsr     con_person
        lda     #' '               ; (through DASC, which a request captures)
        jsr     TT26
        jmp     con_person

@gov:

        cmp     #F_DEST            ; The destination's name
        bne     @hrs
        jmp     con_dname

@hrs:

        cmp     #F_HRS             ; The time allowed, in whole hours: K(0 1 2
        bne     @org               ; 3) = the minutes / 60
        stz     K
        lda     of_t2,x
        sta     K+1
        lda     of_t1,x
        sta     K+2
        lda     of_t0,x
        sta     K+3
        lda     #60
        jsr     con_divk
        jmp     con_numk

@org:

        cmp     #F_ORG             ; An organisation: a name from the name seed
        bne     @word              ; turned round (so not the name's), alone for
        lda     of_n1,x            ; a feudal issuer's house, or with a kind of
        sta     con_r              ; company
        lda     of_n0,x
        eor     #$C3
        ora     #1
        sta     con_r+1
        jsr     con_person
        lda     con_igov
        cmp     #1
        beq     @odone
        lda     #' '               ; (through DASC, as a request captures it)
        jsr     TT26
        jsr     con_rnd            ; The kind, from the strings bank (con_farb
        ldx     #CON_NKIND         ; at it), printed through DASC a character at
        jsr     con_mod            ; a time
        tax
        lda     con_kinds,x
        tax
        lda     #<con_kind
        sta     con_farb_ld+1
        lda     #>con_kind
        sta     con_farb_ld+2
        lda     #BANK_CONSTR
        sta     con_farb_bk+1

:

        jsr     con_farb
        cmp     #0
        beq     @odone
        phx
        jsr     TT26
        plx
        inx
        bra     :-

@odone:

        rts

@word:

        cmp     #F_EST             ; The estimate: jump to @est
        beq     @est

        cmp     #F_A               ; <a>: an article, which the word after it
        bne     :+                 ; settles (con_article)
        jmp     con_article

:

        cmp     #F_COINED          ; <coined>: an invented word (con_coin)
        bne     :+
        jmp     con_coin

:

        lda     txt_sys            ; <here> and <hereian>: the issuing station's
        cmp     #$FF               ; system's name, in Sentence Case (the "ian"
        beq     @cur               ; is con_fld's): this system's for an offer,
        jsr     con_sysseed        ; or the record's for the contract in hand
        ldx     #5                 ; (con_sysseed)

:

        lda     con_w,x
        sta     con_nm,x
        dex
        bpl     :-
        jmp     con_name

@cur:

        ldx     #5

:

        lda     QQ2,x
        sta     con_nm,x
        dex
        bpl     :-
        jmp     con_name

@est:

        lda     of_jmp,x           ; The journey's estimate in whole hours, as
                                   ; con_make has it before the slack: 5 a jump
                                   ; (2 for the jump and 3 in the system,
                                   ; CON_JMP_MIN and CON_SYS_MIN) and a quarter
                                   ; of an hour for each of the route's tenths
                                   ; of a light year, of which there are four to
                                   ; its chart unit, so an hour a unit: K(2 3) =
                                   ; the jumps * 5 + the length
        asl     a                  ; A = the jumps * 5, which is at most 60 (a
        asl     a                  ; dozen jumps), so the shifts and the
        adc     of_jmp,x           ; addition leave the C flag clear
        adc     of_dlo,x           ; K(2 3) = A + the length
        sta     K+3
        lda     of_dhi,x
        adc     #0
        sta     K+2
        stz     K
        stz     K+1
        jmp     con_numk

.assert CON_JMP_MIN + CON_SYS_MIN = 300, error, "@est: 5 hours a jump"
.assert CON_LY_MIN = 15, error, "@est: an hour a chart unit"

@done:

        rts

; ******************************************************************************
;
;       Name: con_elig
;       Type: Subroutine
;   Category: Contracts
;    Summary: Can the offer in X be taken? Set A to 0 if it can, else the
;             reason it cannot
;
; ------------------------------------------------------------------------------
;
; The rules: one contract at a time; a passenger (a passenger, a VIP, a
; fugitive, an extraction) takes the whole hold, so wants it empty of cargo by
; the tonne (gold, platinum, gem-stones and alien items, by the kilogram and
; the gram, do not count); cargo that the client loads (freight, express,
; contraband) wants room in the hold; a diplomatic pouch wants a clean record.
; And before all that, classified work wants the standing its client asks for
; (con_vet): GAL-TEL lists the job for anyone, but the client takes only a
; commander whose record it trusts.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The offer
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   R_OK, or R_STAND, R_INHAND, R_DIRTY, R_HOLD or R_ROOM,
;                       with the Z flag set for R_OK
;
;   X                   X is preserved
;
; ******************************************************************************

con_elig:

        jsr     con_vet            ; Classified work whose client wants a
        bcc     :+                 ; standing we do not have: no
        lda     #R_STAND
        rts

:

        lda     con_slot+SL_TYPE   ; A contract in hand: no
        beq     :+
        lda     #R_INHAND
        rts

:

        jsr     con_class          ; The offer's class

        lsr     a                  ; CL_CLEAN: only with a clean record
        bcc     :+
        ldy     FIST
        beq     :+
        lda     #R_DIRTY
        rts

:

        lsr     a                  ; CL_PASS: only with an empty hold
        bcc     :+
        jsr     con_empty
        bcc     @ok
        lda     #R_HOLD
        rts

:

        lsr     a                  ; CL_CARGO: only with room for it
        bcc     @ok
        lda     of_ton,x
        jsr     con_room
        bcc     @ok
        lda     #R_ROOM
        rts

@ok:

        lda     #R_OK
        rts

; ******************************************************************************
;
;       Name: con_vet
;       Type: Subroutine
;   Category: Contracts
;    Summary: Is the offer in X classified work whose client wants a standing
;             we do not have? C set if it is
;
; ------------------------------------------------------------------------------
;
; GAL-TEL does not judge, it is only a market place: the board lists every job,
; and the client decides who may take it. Each subtype's client wants tier
; CON_VTIER in the track whose work it draws on (con_vtrk): a courier's record
; for a covert delivery, a recovery or an extraction, a bounty hunter's for a
; removal or an interception. Until then the offer's pay is N/A, and its detail
; screen shows the client's terms and not the job (con_terms). The Covert tiers
; and the combat rating of Average still decide whether a classified job is
; offered at all (con_ok).
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Set if the client will not take us, clear if it will
;                       (and for any work that is not classified)
;
;   X                   X is preserved
;
; ******************************************************************************

con_vet:

        lda     of_type,x          ; Work that is not classified: open to all
        cmp     #CT_CLASSIFD       ; (the C flag is clear, the type being below
        bne     @done              ; CT_CLASSIFD)

        ldy     of_sub,x           ; The track the client looks at, and C set if
        lda     con_vtrk,y         ; our standing there is below the tier it
        tay                        ; wants
        lda     #CON_T1 - 1        ; (the standing where tier CON_VTIER starts)
        cmp     con_rep,y

@done:

        rts

.assert CON_VTIER = 1, error, "con_vet compares with CON_T1"

; ******************************************************************************
;
;       Name: con_class
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set A to the class of the offer (or contract) in X: con_cls, or
;             for classified work con_scls by its subtype
;
; ******************************************************************************

con_class:

        lda     of_type,x
        cmp     #CT_CLASSIFD
        beq     @sub
        tay
        lda     con_cls-1,y
        rts

@sub:

        ldy     of_sub,x
        lda     con_scls,y
        rts

; ******************************************************************************
;
;       Name: con_empty
;       Type: Subroutine
;   Category: Contracts
;    Summary: Is the hold empty of cargo by the tonne? C clear if it is
;
; ------------------------------------------------------------------------------
;
; The market's items 0 to 12 are by the tonne, and so are the Trumbles when
; there are enough of them to count (the hold counts TRIBBLE+1). And tnpr must
; find room for a tonne, which it does not while the Supernova's refugees have
; the hold.
;
; ******************************************************************************

con_empty:

        lda     TRIBBLE+1          ; OR together the tonnes of everything by the
        ldy     #12                ; tonne

:

        ora     QQ20,y
        dey
        bpl     :-

        cmp     #1                 ; Anything at all: C set, not empty
        bcs     @r

        lda     #1                 ; And room for a tonne, returning from the
                                   ; subroutine using a tail call

        jmp     con_room

@r:

        rts

; ******************************************************************************
;
;       Name: con_room
;       Type: Subroutine
;   Category: Contracts
;    Summary: Is there room in the hold for A tonnes? C clear if there is
;
; ------------------------------------------------------------------------------
;
; The market's own test, tnpr, for food (a cargo by the tonne), so the hold is
; counted exactly as the market counts it. QQ29 and X are kept.
;
; ******************************************************************************

con_room:

        ldy     QQ29               ; Keep QQ29, which tnpr uses for the item
        phy
        stz     QQ29
        phx
        jsr     tnpr
        plx
        ply                        ; (PLY and STY leave the C flag alone)
        sty     QQ29
        rts

; ******************************************************************************
;
;       Name: con_accept
;       Type: Subroutine
;   Category: Contracts
;    Summary: Accept the offer in X: it becomes the contract in hand
;
; ------------------------------------------------------------------------------
;
; The pay comes on completion, all of it, with no advance. The record takes the
; offer's legality, as Elite-A has it (held at 255, where Elite-A's wraps). The
; destination becomes the last one accepted, which seeds the next board's
; count, so accepting reshuffles the board, as it does in Elite-A.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The offer
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   R_OK if it was accepted, else the reason it was not
;
; ******************************************************************************

con_accept:

        stx     g_slot             ; Can it be taken? If not, return the reason
        jsr     con_elig
        beq     :+
        rts

:

        ldx     g_slot

        lda     of_sub,x           ; The type and the subtype
        asl     a
        asl     a
        asl     a
        asl     a
        ora     of_type,x
        sta     con_slot+SL_TYPE

        lda     of_sys,x           ; The destination, the goods, the tonnage and
        sta     con_slot+SL_SYS    ; the name seed
        lda     of_com,x
        sta     con_slot+SL_COM
        lda     of_ton,x
        sta     con_slot+SL_TON
        lda     of_n0,x
        sta     con_slot+SL_NAME
        lda     of_n1,x
        sta     con_slot+SL_NAME+1

        clc                        ; The deadline: the clock (which stands still
        lda     con_clock          ; while we are docked) and the time allowed
        adc     of_t0,x
        sta     con_slot+SL_DUE
        lda     con_clock+1
        adc     of_t1,x
        sta     con_slot+SL_DUE+1
        lda     con_clock+2
        adc     of_t2,x
        sta     con_slot+SL_DUE+2
        lda     con_clock+3
        adc     #0
        sta     con_slot+SL_DUE+3

        lda     of_plo,x           ; The pay, all of it on completion: no
        sta     con_slot+SL_PAY    ; advance
        lda     of_phi,x
        sta     con_slot+SL_PAY+1

        jsr     con_class          ; The hold: the cargo's tonnes booked, or all
        ldy     #0                 ; of it for a passenger, or nothing
        bit     #CL_CARGO
        beq     :+
        ldy     of_ton,x

:

        bit     #CL_PASS
        beq     :+
        ldy     #255

:

        sty     con_rsv

        lda     gov                ; The issuer, and nothing done yet (and this
        and     #7                 ; station is never the destination, so there
        sta     con_slot+SL_GOV    ; is no survey or patrol here)
        stz     con_slot+SL_PROG
        stz     con_slot+SL_MIN
        stz     con_here

        jsr     con_textrec        ; The text record: the variants dealt, the
        jsr     con_homen          ; generator's seed and this system's number,
        sta     txt_sys            ; into the slot, so the request reads the
        ldx     #TXT_LEN - 1       ; same anywhere

:

        lda     txt_v,x
        sta     con_rec,x
        dex
        bpl     :-

        ldx     g_slot

        clc                        ; The record takes the offer's legality, held
        lda     FIST               ; at 255
        adc     of_leg,x
        bcc     :+
        lda     #255

:

        sta     FIST

        lda     of_sys,x           ; The last destination accepted: its x and y,
        jsr     con_sysseed        ; its seeds' s1_hi and s0_hi (con_sysseed,
        lda     con_w+3            ; from its number)
        sta     con_last
        lda     con_w+1
        sta     con_last+1

        jsr     con_drop           ; The offer leaves the board: it is the
                                   ; contract in hand now

        lda     #R_OK              ; Accepted
        rts

; ******************************************************************************
;
;       Name: con_drop
;       Type: Subroutine
;   Category: Contracts
;    Summary: Take the offer in g_slot off the board, moving the ones after it
;             up
;
; ------------------------------------------------------------------------------
;
; The offers' seventeen byte arrays (of_cat to of_sys) lie one after another,
; each CON_MAX + 1 long, so one loop moves them all: for each array, each
; entry from the offer's on takes the next one's. The destinations' seeds,
; six bytes an offer, move up six.
;
; ******************************************************************************

con_drop:

        lda     #OF_ARRAYS         ; For each array
        sta     con_k
        ldy     g_slot             ; Y = the offer's entry in the first array

@array:

        phy                        ; Keep this array's entry for the offer
        tya                        ; The last entry to move into: the offer
        clc                        ; after it is the last one (of_n - 1), less
        adc     of_n               ; one
        sec
        sbc     g_slot
        sta     con_end
        dec     con_end

@entry:

        cpy     con_end            ; Move the next entry into this one, up to
        bcs     @next              ; the last
        lda     of_cat+1,y
        sta     of_cat,y
        iny
        bra     @entry

@next:

        pla                        ; On to the next array
        clc
        adc     #CON_MAX + 1
        tay
        dec     con_k
        bne     @array

        dec     of_n               ; One offer fewer
        rts

; ******************************************************************************
;
;       Name: con_abandon
;       Type: Subroutine
;   Category: Contracts
;    Summary: Abandon the contract in hand: the standing falls
;
; ******************************************************************************

con_abandon:

        lda     #REP_QUIT          ; The standing falls in the contract's track
        jsr     con_repdn

        jmp     con_void           ; And the contract is gone, returning from
                                   ; the subroutine using a tail call

; ******************************************************************************
;
;       Name: con_settle
;       Type: Subroutine
;   Category: Contracts
;    Summary: We have docked: settle the contract in hand, if it is done here
;             or has run out of time
;
; ------------------------------------------------------------------------------
;
; A contract whose deadline has passed expires at any docking, and the standing
; falls, and nothing is paid. One whose destination this is, in time, is
; complete: the pay is paid, and the standing rises. A supply or salvage run
; is complete only with the goods in the hold, which are handed over; without
; them it stays in hand.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   0 if nothing happened, 1 if the contract is complete
;                       (con_paid is what was paid), 2 if it has expired;
;                       con_cat is its track
;
; ******************************************************************************

con_settle:

        lda     con_slot+SL_TYPE   ; No contract: nothing
        bne     :+
        jmp     @none

:

        lda     con_slot+SL_DUE    ; If the deadline is before the clock, it has
        cmp     con_clock          ; expired
        lda     con_slot+SL_DUE+1
        sbc     con_clock+1
        lda     con_slot+SL_DUE+2
        sbc     con_clock+2
        lda     con_slot+SL_DUE+3
        sbc     con_clock+3
        bcs     @time

        lda     #REP_LOSE          ; Expired: the standing falls, the contract
        jsr     con_repdn          ; is gone
        jsr     con_void
        lda     #2
        rts

@time:

        lda     con_slot+SL_TYPE   ; An extraction is a pickup, in two legs:
        cmp     #CT_EXTRACT        ; jump to @extr
        beq     @extr

        lda     con_slot+SL_TYPE   ; A bounty or a removal is paid at any
        ldy     #1                 ; station once the target is destroyed, a
        cmp     #CT_RECOV          ; recovery once the canister is aboard, an
        beq     @any               ; interception once the courier's is (SL_PROG
        cmp     #CT_REMOVAL        ; 2); each waits until then, and a canister
        beq     @any               ; destroyed (REC_LOST, INT_LOST) never pays
        cmp     #CT_INTCPT
        bne     :+
        iny
        bra     @any

:

        and     #%00001111
        cmp     #CT_BOUNTY
        bne     @dest

@any:

        tya
        cmp     con_slot+SL_PROG
        beq     @done
        jmp     @none

@extr:

        lda     con_slot+SL_PROG   ; With the mark aboard (SL_PROG 1), any other
        bne     @away              ; system's station pays, and the pickup
        jsr     con_athome         ; system's does nothing; before that, the
        bcs     :+                 ; pickup, at the destination only: the hold
        jmp     @none              ; sold to make room, the mark aboard
                                   ; (con_pickup), and the docking screen says
                                   ; so (3)

:

        jsr     con_pickup
        lda     #3
        rts

@away:

        jsr     con_athome
        bcc     @done
        jmp     @none

@dest:

        jsr     con_athome         ; In time: if this is not the destination,
        bcs     :+                 ; nothing
        jmp     @none

:

        lda     con_slot+SL_TYPE   ; A survey or a patrol is done when its
        and     #%00001111         ; progress (con_vbl, con_pirate) has reached
        cmp     #CT_SURVEY         ; its hours or kills, and not before
        beq     @prog
        cmp     #CT_PATROL
        bne     @hand

@prog:

        lda     con_slot+SL_PROG
        cmp     con_slot+SL_TON
        bcs     @done
        jmp     @none

@hand:

        cmp     #CT_SUPPLY         ; A supply or salvage run needs the goods in
        beq     @goods             ; the hold, and hands them over
        cmp     #CT_SALVAGE
        bne     @done

@goods:

        ldy     con_slot+SL_COM
        lda     QQ20,y
        cmp     con_slot+SL_TON
        bcc     @none
        sbc     con_slot+SL_TON
        sta     QQ20,y

@done:

        lda     con_slot+SL_PAY    ; Complete: the pay to come is paid
        sta     con_paid
        ldy     con_slot+SL_PAY+1
        sty     con_paid+1
        jsr     con_credit

        lda     #REP_WIN           ; The standing rises, and the contract is
        jsr     con_repup          ; done
        jsr     con_void
        lda     #1
        rts

@none:

        lda     #0
        rts

; ******************************************************************************
;
;       Name: con_where
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set con_here: are we in the contract in hand's destination
;             system, on a survey or a patrol? (request CR_WHERE)
;
; ------------------------------------------------------------------------------
;
; The arrival (con_jump) and the launch (con_launch_x16) call this, so the flag
; is right wherever we fly from, a loaded commander's station included; a
; mis-jump clears it (con_mjump).
; Accepting a contract and voiding one clear it instead: the issuing station
; is never the destination. The flag is in main memory, as the clock's tick
; reads it from the interrupt and the kill hooks from the flight loop.
;
; ******************************************************************************

con_where:

        stz     con_here           ; Nowhere, until we know, and no target in
        stz     con_tgt            ; the sky (the bubble is empty at an arrival
                                   ; and at a launch)

        lda     con_slot+SL_TYPE   ; The type, with a classified job's subtype:
        cmp     #CT_RECOV          ; for anything but a recovery, a removal, an
        beq     :+                 ; interception, a survey, a patrol or a
        cmp     #CT_REMOVAL        ; bounty, return from the subroutine
        beq     :+
        cmp     #CT_INTCPT
        beq     :+
        and     #%00001111
        cmp     #CT_SURVEY
        beq     :+
        cmp     #CT_PATROL
        beq     :+
        cmp     #CT_BOUNTY
        beq     :+
        rts

:

        pha                        ; The destination's seeds, whose s1_hi and
        lda     con_slot+SL_SYS    ; s0_hi are its x and y (the type on the
        jsr     con_sysseed        ; stack: con_sysseed's twists use the bank's
        pla                        ; temporaries)

        ldy     con_w+3            ; If they are not the present system's,
        cpy     QQ0                ; return from the subroutine
        bne     :+
        ldy     con_w+1
        cpy     QQ1
        bne     :+

        ldy     #CH_SURVEY         ; We are here, on the job: CH_SURVEY for a
        cmp     #CT_SURVEY         ; survey, CH_PATROL for a patrol, CH_BOUNTY
        beq     @set               ; for a bounty or a removal (a target),
        ldy     #CH_PATROL         ; CH_RECOV for a recovery, CH_INTCPT for an
        cmp     #CT_PATROL         ; interception
        beq     @set
        ldy     #CH_BOUNTY
        cmp     #CT_BOUNTY
        beq     @set
        cmp     #CT_REMOVAL
        beq     @set
        ldy     #CH_RECOV
        cmp     #CT_RECOV
        beq     @set
        ldy     #CH_INTCPT

@set:

        sty     con_here

:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_mess
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print in-flight message X (request CR_MESS)
;
; ------------------------------------------------------------------------------
;
; The words are in the strings bank, in capitals as the space view's messages
; are, each message found through con_mtab (a word a message, so there is no
; limit to them), and are printed through DASC (TT26), as MESS measures its
; message in DASC's buffer before printing it. A byte of 1 in a message is the
; patrol's kills still to go, a byte of 2 the bounty's target's name, and a
; byte of 3 the target's last words, one of sixteen by the name seed
; (con_lastw, in con_wstr), which end their message. From CM_SEEN on are the
; spawn announcements, texts.txt's In flight:: lines.
; MESS centres a message on the 40-column space view (x16-text's
; mess_ctr_x16), so a message may run to 40: a name is up to 17 characters,
; the colon and its space 2, the words 17.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The message, CM_KILL on
;
; ******************************************************************************

con_mess:

        dex                        ; X = the message's entry in con_mtab, a word
        txa                        ; a message from CM_KILL on
        asl     a
        tax

        lda     #<con_mtab         ; con_farb at con_mtab, in the strings bank
        ldy     #>con_mtab
        jsr     con_fay

        jsr     con_farb           ; The message's address, and con_farb at it,
        pha                        ; from its start
        inx
        jsr     con_farb
        tay
        pla
        jsr     con_fay
        ldx     #0

@next:

        jsr     con_farb           ; The next byte; if it is the zero at the
        cmp     #0                 ; end, return from the subroutine
        beq     @done

        cmp     #1                 ; The kills to go, the target's name, the
        beq     @togo              ; target's last words, or a character to
        cmp     #2                 ; print
        beq     @who
        cmp     #3
        beq     @last
        jsr     TT26
        bra     @on

@last:

        lda     con_slot+SL_NAME+1 ; The target's last words, one of sixteen by
        and     #15                ; the name seed (con_putw reads the table),
        tax                        ; which end the message, returning from the
        jmp     con_putw           ; subroutine using a tail call

@who:

        phx                        ; The target's name: the contract in hand's,
        jsr     con_unpack         ; as the detail screen prints it (F_NAME of
        lda     #CON_MAX           ; the spare entry), in capitals
        sta     g_slot
        stz     con_case
        lda     #F_NAME
        jsr     con_field
        plx
        bra     @on

@togo:

        phx                        ; The kills to go: the count less the kills,
        lda     con_slot+SL_TON    ; as a number
        sec
        sbc     con_slot+SL_PROG
        jsr     con_mnum
        plx

@on:

        inx                        ; On to the next byte
        bra     @next

@done:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_fay
;       Type: Subroutine
;   Category: Contracts
;    Summary: Point con_farb at address (Y A) in the strings bank
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   X                   X is preserved
;
; ******************************************************************************

con_fay:

        sta     con_farb_ld+1      ; The address, and the strings bank
        sty     con_farb_ld+2
        lda     #BANK_CONSTR
        sta     con_farb_bk+1
        rts

; ******************************************************************************
;
;       Name: con_putw
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print last words X of the sixteen in con_wstr, in the third text
;             bank, through DASC
;
; ******************************************************************************

con_putw:

        lda     #<con_wstr         ; con_farb at the last words, in the strings
        ldy     #>con_wstr         ; bank
        jsr     con_fay

        jsr     con_farb           ; Their offset, from the table at con_wstr's
        tax                        ; start (con_lastw)

@next:

        jsr     con_farb           ; The next character; if it is the zero at
        cmp     #0                 ; the end, return from the subroutine
        beq     :+
        jsr     TT26
        inx
        bne     @next

:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_mnum
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print A, up to 99, through DASC, without a leading zero
;
; ******************************************************************************

con_mnum:

        ldx     #0                 ; X = the tens, A = the units

:

        cmp     #10
        bcc     :+
        sbc     #10
        inx
        bra     :-

:

        pha                        ; The tens, if any
        txa
        beq     :+
        ora     #'0'
        jsr     TT26

:

        pla                        ; The units, returning from the subroutine
        ora     #'0'               ; using a tail call
        jmp     TT26

; ******************************************************************************
;
;       Name: con_hunted
;       Type: Subroutine
;   Category: Contracts
;    Summary: With a hunted contract in hand, its pursuers are owed at this
;             jump's exit: set CH_HUNT
;
; ------------------------------------------------------------------------------
;
; The arrival calls this (con_jump), and nothing else: a launch meets no
; pursuers, and a mis-jump clears con_here. The hunted contracts are the VIP
; (followed), the extraction (its passenger pursued), the covert delivery
; (hunters on the way), and the fugitive, whose pursuers are the police (the
; contract's legality has made us wanted, so Vipers attack by the game's own
; rule). An extraction's come once its mark is aboard. con_spawn puts the pack
; in the sky and clears the bit, so one pack comes to each arrival.
;
; ******************************************************************************

con_hunted:

        lda     con_slot+SL_TYPE   ; An extraction's pursuers come once the mark
        cmp     #CT_EXTRACT        ; is aboard (SL_PROG 1): nobody chases an
        bne     :+                 ; empty ship
        lda     con_slot+SL_PROG
        beq     @no
        bra     @owed

:

        cmp     #CT_COVERT         ; For anything but a covert delivery, a VIP
        beq     @owed              ; or a fugitive, return from the subroutine
        cmp     #CT_VIP
        beq     @owed
        cmp     #CT_FUGITIVE
        beq     @owed

@no:

        rts

@owed:

        lda     con_here           ; The pursuers are owed
        ora     #CH_HUNT
        sta     con_here
        rts

; ******************************************************************************
;
;       Name: con_athome
;       Type: Subroutine
;   Category: Contracts
;    Summary: Is the present system the contract in hand's destination?
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Set if it is: the destination's seeds' s1_hi and s0_hi
;                       are its x and y
;
; ******************************************************************************

con_athome:

        lda     con_slot+SL_SYS
        jsr     con_sysseed
        lda     con_w+3
        cmp     QQ0
        bne     @no
        lda     con_w+1
        cmp     QQ1
        bne     @no
        sec
        rts

@no:

        clc
        rts

; ******************************************************************************
;
;       Name: con_pickup
;       Type: Subroutine
;   Category: Contracts
;    Summary: The extraction's pickup: the hold sold to make room, and the
;             mark aboard
;
; ------------------------------------------------------------------------------
;
; Every item by the tonne in the hold is sold to the station at its own price
; (x16-market's mkt_price, the market screen's arithmetic), the cash goes in,
; and what was sold is kept in con_sold for the docking screen to list. Gold,
; platinum, gem-stones and alien items ride with a passenger, as they always
; have. Then the mark is aboard: SL_PROG 1, and the hold theirs (con_rsv).
;
; ******************************************************************************

con_pickup:

        ldx     #0                 ; For each item by the tonne

@item:

        stz     con_sold,x         ; Nothing sold of it, unless it is in the
        lda     QQ20,x             ; hold
        beq     @next

        sta     con_sold,x         ; Sold, every tonne of it
        stz     QQ20,x

        phx                        ; QQ24 = the station's price, in tenths of a
        txa                        ; credit, divided by 4 (the market's own
        jsr     con_price          ; trades are GCASH's QQ24 * the tonnes * 4)
        plx

        phx                        ; CASH = CASH + QQ24 * 4 * the tonnes, the
        stz     m_b+1              ; price in tenths, as QQ24 is a quarter of it
        lda     QQ24
        asl     a
        rol     m_b+1
        asl     a
        rol     m_b+1
        sta     m_b
        lda     con_sold,x
        jsr     con_mul
        jsr     con_cashm
        plx

@next:

        inx
        cpx     #CON_TONNE
        bcc     @item

        lda     #1                 ; The mark is aboard, and the hold is theirs
        sta     con_slot+SL_PROG
        lda     #255
        sta     con_rsv
        rts

; ******************************************************************************
;
;       Name: con_price
;       Type: Subroutine
;   Category: Contracts
;    Summary: QQ24 = the station's price of market item A, through the docked
;             bank
;
; ******************************************************************************

con_price:

        jsr     bank_call
        .word   mkt_price
        .byte   BANK_DOCKED
        rts

; ******************************************************************************
;
;       Name: con_credit
;       Type: Subroutine
;   Category: Contracts
;    Summary: Pay (Y A) whole credits: CASH, in tenths, goes up by ten times it
;
; ******************************************************************************

con_credit:

        sta     m_b                ; m_r(2 1 0) = (Y A) * 10
        sty     m_b+1
        lda     #10
        jsr     con_mul

                                   ; Fall through into con_cashm to add it to
                                   ; CASH

; ******************************************************************************
;
;       Name: con_cashm
;       Type: Subroutine
;   Category: Contracts
;    Summary: Add m_r(2 1 0), tenths of a credit, to CASH
;
; ******************************************************************************

con_cashm:

        clc                        ; Add it to CASH, which is big-endian
        lda     CASH+3
        adc     m_r
        sta     CASH+3
        lda     CASH+2
        adc     m_r+1
        sta     CASH+2
        lda     CASH+1
        adc     m_r+2
        sta     CASH+1
        lda     CASH
        adc     #0
        sta     CASH
        rts

; ******************************************************************************
;
;       Name: con_tier
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set A to the tier of the standing in A, 0 to 3
;
; ------------------------------------------------------------------------------
;
; The tiers start at CON_T1, CON_T2 and CON_T3, which are 8, 24 and 56 jobs
; done in a track, so each tier is twice the work of the one before it. X and Y
; are kept.
;
; ******************************************************************************

con_tier:

        cmp     #CON_T2            ; If the standing is CON_T2 or more, jump to
        bcs     @hi                ; @hi for tier 2 or 3

        cmp     #CON_T1            ; Set A to 0 below CON_T1, else 1: the C flag
        lda     #0                 ; from the comparison, rotated in
        rol     a
        rts

@hi:

        cmp     #CON_T3            ; Set A to 2 below CON_T3, else 3
        lda     #1
        rol     a
        rts

; ******************************************************************************
;
;       Name: con_repup
;       Type: Subroutine
;   Category: Contracts
;    Summary: The contract in hand's track: its standing up by A (held at 255),
;             or down by A (con_repdn, held at 0)
;
; ------------------------------------------------------------------------------
;
; The track follows the type: the Courier types, then patrol and bounty for the
; Bounty Hunter, then contraband, the fugitive and classified work for Covert.
; con_cat is set to it.
;
; ******************************************************************************

con_repup:

        pha                        ; X = the track
        jsr     con_track_of
        pla
        clc                        ; Up, held at 255
        adc     con_rep,x
        bcc     :+
        lda     #255

:

        sta     con_rep,x
        rts

con_repdn:

        sta     g_t                ; Down, held at 0
        jsr     con_track_of
        lda     con_rep,x
        sec
        sbc     g_t
        bcs     :+
        lda     #0

:

        sta     con_rep,x
        rts

con_track_of:

        lda     con_slot+SL_TYPE   ; X = the track of the contract in hand's
        and     #%00001111         ; type, in con_cat too
        ldx     #0
        cmp     #CT_PATROL
        bcc     :+
        inx
        cmp     #CT_CONTRBND
        bcc     :+
        inx

:

        stx     con_cat
        rts

; ******************************************************************************
;
;       Name: con_sysseed
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set con_w to the seeds of system A in this galaxy
;
; ******************************************************************************

con_sysseed:

        sta     con_sn             ; The count of systems to move on by

        ldx     #5                 ; From system 0, whose seeds are in QQ21

:

        lda     QQ21,x
        sta     con_w,x
        dex
        bpl     :-

@sys:

        lda     con_sn             ; Four twists for each system
        beq     @done
        ldy     #4

:

        jsr     con_twist
        dey
        bne     :-

        dec     con_sn
        bra     @sys

@done:

        rts

; ******************************************************************************
;
;       Name: con_unpack
;       Type: Subroutine
;   Category: Contracts
;    Summary: Unpack the contract in hand into the offers' spare entry,
;             CON_MAX, so the board and the detail screen show it as they
;             show an offer
;
; ------------------------------------------------------------------------------
;
; Its time is the time it has left (none, if the deadline has passed), its pay
; the pay to come, its route the route bank's from here (the board's search
; is from here), and it shows as illegal if its type is (the legality went on
; the record when it was accepted). The completion screen's last word wants
; no route, and comes in at con_unpk, past it.
;
; ******************************************************************************

con_unpack:

        ldx     con_slot+SL_SYS    ; Its route from here: the jumps and the
        lda     #7                 ; length ($FF jumps, shown as none, if no
        jsr     route_call         ; route reaches it)
        cmp     #$FF
        bne     :+
        lda     #0

:

        stx     of_dlo + CON_MAX
        sty     of_dhi + CON_MAX
        sta     of_jmp + CON_MAX

con_unpk:

        ldx     #CON_MAX

        lda     con_slot+SL_TYPE   ; The type and the subtype
        and     #%00001111
        sta     of_type,x
        lda     con_slot+SL_TYPE
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     of_sub,x

        lda     con_slot+SL_SYS    ; The destination, the goods, the tonnage,
        sta     of_sys,x           ; the name seed and the pay to come
        lda     con_slot+SL_COM
        sta     of_com,x
        lda     con_slot+SL_TON
        sta     of_ton,x
        lda     con_slot+SL_NAME
        sta     of_n0,x
        lda     con_slot+SL_NAME+1
        sta     of_n1,x
        lda     con_slot+SL_PAY
        sta     of_plo,x
        lda     con_slot+SL_PAY+1
        sta     of_phi,x

        stz     of_leg,x           ; Illegal if the type is
        lda     of_type,x
        cmp     #CT_CONTRBND
        beq     :+
        cmp     #CT_FUGITIVE
        bne     @left

:

        inc     of_leg,x

@left:

        sec                        ; The time left: the deadline less the clock,
        lda     con_slot+SL_DUE    ; in 24 bits
        sbc     con_clock
        sta     of_t0,x
        lda     con_slot+SL_DUE+1
        sbc     con_clock+1
        sta     of_t1,x
        lda     con_slot+SL_DUE+2
        sbc     con_clock+2
        sta     of_t2,x
        lda     con_slot+SL_DUE+3
        sbc     con_clock+3
        bcs     :+

        stz     of_t0,x            ; Past the deadline: none
        stz     of_t1,x
        stz     of_t2,x

:

        rts

; ******************************************************************************
;
;       Name: con_dest
;       Type: Subroutine
;   Category: Contracts
;    Summary: The destination for W on the charts: the viewed contract's on a
;             View Route's chart, else the contract in hand's (con_hdest)
;
; ------------------------------------------------------------------------------
;
; W on either chart puts the crosshairs on the contract in hand's destination,
; as it does in Elite-A (x16-route's route_key_x16); 1 or 2 then plots the
; route to it, as for any system.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   0 if there is no contract in hand, 1 if there is
;
;   X, Y                The destination's galactic x and y (the seeds' s1_hi
;                       and s0_hi)
;
; ******************************************************************************

con_dest:

        bit     con_view           ; On a View Route's chart, W goes to the
        bpl     con_hdest          ; destination of the contract being viewed,
        ldx     con_vrow           ; an offer or the contract in hand, which is
        bra     con_vdest          ; request 10's with the row it was given,
                                   ; falling through into con_vdest

con_hdest:

        lda     con_slot+SL_TYPE   ; Otherwise the contract in hand's; no
        beq     @none              ; contract: return 0

        lda     con_slot+SL_SYS    ; The destination's seeds, and from them its
        jsr     con_sysseed        ; x and y
        ldx     con_w+3
        ldy     con_w+1
        lda     #1
        rts

@none:

        lda     #0
        rts

; ******************************************************************************
;
;       Name: con_vdest
;       Type: Subroutine
;   Category: Contracts
;    Summary: The destination of the board's row X, for View Route
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   1
;
;   X, Y                The destination's galactic x and y
;
; ******************************************************************************

con_vdest:

        stx     con_vrow           ; Keep the row, for W on the chart that View
                                   ; Route shows

        jsr     con_rowslot        ; The offer on the row, or the contract in
        cpx     #CON_MAX           ; hand, whose destination is con_hdest's,
        bne     :+                 ; returning from the subroutine using a tail
        jmp     con_hdest          ; call

:

        lda     of_sys,x           ; An offer: the x and y are its destination's
        jsr     con_sysseed        ; seeds' s1_hi and s0_hi (con_sysseed, from
        ldx     con_w+3            ; its number)
        ldy     con_w+1
        lda     #1
        rts

; ******************************************************************************
;
;       Name: con_inv
;       Type: Subroutine
;   Category: Contracts
;    Summary: The contract in hand's line on the inventory screen
;
; ------------------------------------------------------------------------------
;
; The inventory lists what is aboard, a line each, set out as the cargo's are:
; the name, the amount at column 14, the unit. The contract's line comes after
; the cargo's, as the Supernova's refugees' does: the client's cargo, which is
; booked in the hold and cannot be sold ("Machinery 18t contract"); a
; passenger, who has the whole hold ("Hold used by" and their name, with no
; tonnage); a package, which takes no room ("Sealed package", "Diplomatic
; pouch"); or a recovery's or an interception's canister, once scooped
; ("Recovered canister"), which takes no room either. A supply or salvage run's
; goods are the market's, and are listed with the cargo. The other flight
; contracts carry nothing.
;
; TT210 has started a new line for us (nova_cargo_x16's TT69), and we leave it
; on a new one after our line, as it goes on to count the Trumbles there.
;
; ******************************************************************************

con_inv:

        lda     con_slot+SL_TYPE   ; No contract: nothing to list
        bne     :+
        rts

:

        and     #%00001111         ; The contract's type and subtype into the
        sta     of_type + CON_MAX  ; offers' spare entry, for its class
        lda     con_slot+SL_TYPE
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     of_sub + CON_MAX
        ldx     #CON_MAX
        jsr     con_class
        sta     con_k

        lda     #TXT_WHITE         ; The body colour
        sta     text_attr

        lda     con_k              ; Cargo: the goods, the tonnes and "contract"
        and     #CL_CARGO
        beq     @pass
        lda     #%10000000
        sta     QQ17
        lda     con_slot+SL_COM
        clc
        adc     #208
        jsr     TT27
        lda     con_slot+SL_TON
        jsr     @amount
        ldx     #t_inv_c - con_tstr
        jsr     con_putt
        bra     @nl

@pass:

        lda     con_k              ; A passenger: the hold is theirs, and no
        and     #CL_PASS | CL_PICK ; tonnage, but their name ("Hold used by" and
        beq     @pkg               ; who): the name seed into the spare entry,
        and     #CL_PICK           ; which the name field reads. An extraction's
        beq     :+                 ; mark, once aboard (SL_PROG 1), the same
        lda     con_slot+SL_PROG
        beq     @none

:

        lda     con_slot+SL_NAME
        sta     of_n0 + CON_MAX
        lda     con_slot+SL_NAME+1
        sta     of_n1 + CON_MAX
        lda     #CON_MAX
        sta     g_slot
        ldx     #t_inv_p - con_tstr
        jsr     con_putt
        bra     @nl

@pkg:

        lda     con_slot+SL_TYPE   ; A package: a courier's, a diplomat's, or
        and     #%00001111         ; the covert delivery's
        cmp     #CT_DIPLOMAT
        beq     @pouch
        cmp     #CT_COURIER
        beq     @sealed
        cmp     #CT_CLASSIFD
        bne     @none
        lda     con_slot+SL_TYPE
        and     #%01110000
        beq     @sealed            ; (the covert delivery is subtype 0)

        ldy     #1                 ; A recovery's or an interception's canister,
        cmp     #SUB_RECOVER << 4  ; once aboard: a recovery's SL_PROG 1, an
        beq     :+                 ; interception's 2 ("Recovered canister"),
        iny                        ; until the job is paid
        cmp     #SUB_INTCPT << 4
        bne     @none

:

        cpy     con_slot+SL_PROG
        bne     @none
        ldx     #d_can - con_dstr
        bra     :+

@sealed:

        ldx     #d_pkg - con_dstr
        bra     :+

@pouch:

        ldx     #d_pouch - con_dstr

:

        jsr     con_putd

@nl:

        jmp     TT69               ; A new line, returning from the subroutine
                                   ; using a tail call

@none:

        rts                        ; Nothing aboard for this contract

@amount:

        pha                        ; The amount at column 14, three characters,
        lda     #14                ; then "t"
        sta     XC
        pla
        sta     K+3
        stz     K
        stz     K+1
        stz     K+2
        lda     #3
        sta     U
        clc
        jsr     BPRNT
        lda     #TXT_WHITE
        sta     text_attr
        lda     #'t'
        jmp     CHPR

; ******************************************************************************
;
;       Name: con_dock
;       Type: Subroutine
;   Category: Contracts
;    Summary: We have docked: settle the contract in hand, and if it is done
;             or has expired, say so, and end in the docking bay
;
; ------------------------------------------------------------------------------
;
; The missions bank's docking link calls this first, so a contract is settled
; at the docking it is due at; a mission's news waits for the next docking. If
; there is nothing to say, this returns, and the link goes on.
;
; ******************************************************************************

con_dock:

        lda     con_slot+SL_TYPE   ; The type, which settling clears, for the
        sta     con_dtype          ; client's last word (con_final)

        jsr     con_settle         ; Settle it, and if nothing happened, return
        bne     :+                 ; from the subroutine
        rts

:

        sta     con_res

        lda     #CON_QQ11          ; The terminal, with the board's view type
        jsr     TRADEMODE

        lda     #CON_HDR_ROW       ; The heading, in the band: done, expired, or
        sta     YC                 ; the mark aboard (the pickup, which has a
        lda     #LABEL_COL         ; screen of its own)
        sta     XC
        lda     con_res
        cmp     #3
        beq     @pick
        ldx     #x_done - con_xstr
        cmp     #1
        beq     :+
        ldx     #x_late - con_xstr

:

        jsr     con_putx

        lda     #CON_ROW_OFF       ; The pay, or the client's displeasure
        sta     con_frow
        lda     con_res
        cmp     #1
        bne     @late
        ldx     #x_paid - con_xstr
        jsr     con_factx
        stz     K
        stz     K+1
        lda     con_paid+1
        sta     K+2
        lda     con_paid
        sta     K+3
        jsr     con_numk
        ldx     #d_cr - con_dstr
        jsr     con_putd
        bra     @stand

@late:

        jsr     con_newrow
        ldx     #x_client - con_xstr
        jsr     con_putx

@stand:

        ldx     #x_stand - con_xstr
                                   ; The track's standing now, its tier as the
        jsr     con_factx          ; board's foot has it
        ldx     con_cat
        lda     con_xtrk,x
        tax
        jsr     con_putx
        ldx     con_cat
        lda     con_rep,x
        jsr     con_tier
        jsr     con_num

        lda     con_res            ; Done (1): the client's last word, beneath
        dec     a
        bne     @key
        jsr     con_final

@key:

        jsr     t                  ; Wait for a key

        jmp     BAY                ; And the docking bay, as the Master's own
                                   ; mission screens end

@pick:

        ldx     #k_head - con_kstr ; PASSENGER ABOARD; "Aboard:" and the name,
        jsr     con_putk           ; as the detail screen has it (the spare
        lda     #CON_ROW_OFF       ; entry)
        sta     con_frow
        ldx     #d_aboard - con_dstr
        jsr     con_fact
        jsr     con_unpack
        lda     #CON_MAX
        sta     g_slot
        lda     #F_NAME
        jsr     con_field

        jsr     con_newrow         ; Where to take them
        ldx     #k_next - con_kstr
        jsr     con_putk

        ldx     #CON_TONNE - 1     ; If nothing was sold to make room, jump to
                                   ; @key

@any:

        lda     con_sold,x
        bne     @list
        dex
        bpl     @any
        jmp     @key

@list:

        inc     con_frow           ; A row's gap, the heading, and a row an
        jsr     con_newrow         ; item: the goods, in Sentence Case, and the
        ldx     #k_sold - con_kstr ; tonnes
        jsr     con_putk
        stz     con_k

@sold:

        ldx     con_k
        lda     con_sold,x
        beq     @more
        jsr     con_newrow
        lda     #%10000000
        sta     QQ17
        lda     con_k
        clc
        adc     #208
        jsr     TT27
        lda     #' '
        jsr     CHPR
        ldx     con_k
        lda     con_sold,x
        jsr     con_num
        lda     #'t'
        jsr     CHPR

@more:

        inc     con_k
        lda     con_k
        cmp     #CON_TONNE
        bcc     @sold
        jmp     @key

; ******************************************************************************
;
;       Name: con_final
;       Type: Subroutine
;   Category: Contracts
;    Summary: The client's last word on a job complete, beneath the pay and
;             the standing on the docking screen
;
; ------------------------------------------------------------------------------
;
; The job's closing words: the texts' done:: line of the job's type or
; classified subtype, or for a removal its government's wetwork done::,
; composed as the request is (its Words from the contract's own generator,
; which picks the line as its one-in-twos leave it, so a job always ends the
; same way; its fields from the job) and justified a row beneath the facts in
; the request's green. Settling has voided the contract, which clears only its
; type: con_dock kept that in con_dtype, and the rest of the slot and its text
; record are as they were.
;
; ******************************************************************************

con_final:

        lda     con_dtype          ; The job back in the slot while it is
        sta     con_slot+SL_TYPE   ; unpacked into the spare entry (no route:
        jsr     con_unpk           ; con_unpk), then the slot empty again
        stz     con_slot+SL_TYPE

        lda     con_slot+SL_GOV    ; In the voice of the government we took it
        sta     con_igov           ; from, as the detail screen has it
        lda     #CON_MAX           ; (con_rowslot)
        sta     g_slot

        jsr     con_cstart         ; Composing, from the text record, the
                                   ; generator as the one-in-twos left it

        ldx     #CON_MAX           ; The list: the type's (CTX_L_DONE on, from
        lda     of_type,x          ; type 1), a classified subtype's
        cmp     #CT_CLASSIFD       ; (CTX_L_CDONE on), or for a removal its
        beq     @cls               ; government's (CTX_L_GDONE on)
        adc     #CTX_L_DONE - 1    ; (the C flag is clear, the type being below
        bra     @say               ; CT_CLASSIFD)

@cls:

        lda     of_sub,x
        clc
        adc     #CTX_L_CDONE
        cmp     #CTX_L_CDONE + SUB_REMOVAL
        bne     @say
        lda     con_igov           ; (the C flag is set, by the CMP)
        adc     #CTX_L_GDONE - 1

@say:

        pha                        ; A line of it from the generator, (rnd * n)
        jsr     con_lset           ; >> 8, said into the request buffer
        lda     con_cnt
        jsr     con_gp
        tay
        pla
        jsr     con_sayv

        jsr     con_cend           ; The composing ended, and the pager at its
                                   ; start

        lda     con_frow           ; Justified a row beneath the facts, in the
        inc     a                  ; request's green (the docking bay's screen
        sta     YC                 ; change sets the colour back to white),
        lda     j_attr             ; returning from the subroutine using a tail
        sta     text_attr          ; call
        jmp     con_just

; ******************************************************************************
;
;       Name: con_newrow
;       Type: Subroutine
;   Category: Contracts
;    Summary: Start the next row of a screen from the left, in the body colour
;
; ******************************************************************************

con_newrow:

        lda     con_frow
        sta     YC
        inc     con_frow
        lda     #LABEL_COL
        sta     XC
        lda     #TXT_WHITE
        sta     text_attr
        rts

; ******************************************************************************
;
;       Name: con_chr
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print the character in A, or add it to the request being
;             composed (while con_cap has bit 7 set)
;
; ******************************************************************************

con_chr:

        bit     con_cap            ; Composing a request? Then jump to con_app
        bmi     con_app            ; to add it

        jmp     CHPR               ; Print it, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: con_app
;       Type: Subroutine
;   Category: Contracts
;    Summary: Add the character in A to the request, in the strings bank
;
; ------------------------------------------------------------------------------
;
; Two things are watched on the way (for <a>, con_article): a full stop,
; a question mark or an exclamation mark ends a sentence (con_sent), and a
; letter begins the next one; and while an article waits on its word, the
; word's first six letters are kept (con_aw), and the first character after
; them settles it (con_asettle).
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A, Y                A and Y are preserved
;
; ******************************************************************************

con_app:

        ldx     con_farw_st+2      ; Store it at the end of the request
        cpx     #>CON_FBUF_END     ; (con_farw), unless the buffer is full, when
        bcs     @done              ; it is dropped (the longest request, with
        jsr     con_farw           ; its fields at their longest, is inside 700
                                   ; of its kilobyte)

        cmp     #'.'               ; A sentence ends here: jump to @end
        beq     @end
        cmp     #'!'
        beq     @end
        cmp     #'?'
        beq     @end

        pha                        ; A letter (in either case)? If not, jump to
        ora     #%00100000         ; @notl
        cmp     #'a'
        bcc     @notl
        cmp     #'z'+1
        bcs     @notl

        stz     con_sent           ; A letter: the sentence is under way, and if
        ldx     con_apos+1         ; an article waits on its word, it is one of
        beq     @pop               ; the word's first six
        ldx     con_awn
        cpx     #6
        bcs     @pop
        sta     con_aw,x
        inc     con_awn

@pop:

        pla

@done:

        rts

@notl:

        ldx     con_apos+1         ; Not a letter: if an article's word has
        beq     @pop               ; begun, this ends it, so settle the article
        ldx     con_awn
        beq     @pop
        phy
        jsr     con_asettle
        ply
        bra     @pop

@end:

        pha                        ; The sentence's end: the next letter starts
        lda     #%10000000         ; one
        sta     con_sent
        pla
        rts

; ******************************************************************************
;
;       Name: con_article
;       Type: Subroutine
;   Category: Contracts
;    Summary: Add <a> to the request: "a" and a marker, which its word settles
;
; ------------------------------------------------------------------------------
;
; The article's word is not known yet (it may be a Words table's option, or a
; field), so "a" goes in with a marker after it (CON_AMARK), and con_app
; keeps the next word's first letters; when the word ends, con_asettle
; makes the marker "n" if the word wants "an", else leaves it, and a marker
; prints as nothing (con_jline). At the start of a sentence, "A".
;
; ******************************************************************************

con_article:

        bit     con_cap            ; Only while a request is being composed (the
        bpl     @done              ; texts that print straight to the screen
                                   ; have none)

        jsr     con_asettle        ; An article still waiting is settled first
                                   ; (there is never one)

        lda     #'a'               ; "a", or "A" at the start of a sentence
        bit     con_sent
        bpl     :+
        lda     #'A'

:

        jsr     con_app

        lda     con_farw_st+1      ; The marker goes next: keep where, and start
        sta     con_apos           ; its word
        lda     con_farw_st+2
        sta     con_apos+1
        stz     con_awn
        lda     #CON_AMARK
        jmp     con_app            ; Returning from the subroutine using a tail
                                   ; call

@done:

        rts

; ******************************************************************************
;
;       Name: con_asettle
;       Type: Subroutine
;   Category: Contracts
;    Summary: Settle the article waiting on its word, if one is: "an" if the
;             word wants it
;
; ------------------------------------------------------------------------------
;
; The checker's rule (tools/contracts_soup.py, article_for): a word starting
; with one of the exceptions in con_apre takes what the entry says (a silent
; h takes "an", a "you" sound takes "a"), else a vowel takes "an". The
; word's first six letters are in con_aw, in lower case, con_awn of them; a
; word shorter than an entry does not match it.
;
; ******************************************************************************

con_asettle:

        lda     con_apos+1         ; No article waiting: return from the
        bne     :+                 ; subroutine
        rts

:

        lda     con_awn            ; Its word not begun: there is none, so leave
        bne     :+                 ; the marker as it is, with no article
        stz     con_apos+1         ; waiting now
        rts

:

        lda     con_farb_ld+1      ; Where con_farb is, kept: the decoder is
        pha                        ; reading its text through it
        lda     con_farb_ld+2
        pha
        lda     con_farb_bk+1
        pha

        lda     #<con_apre         ; con_farb at the exceptions, in the strings
        sta     con_farb_ld+1      ; bank
        lda     #>con_apre
        sta     con_farb_ld+2
        lda     #BANK_CONSTR
        sta     con_farb_bk+1

        ldx     #0                 ; The exceptions, an entry each: its length
                                   ; with bit 7 set for "an", then its letters,
                                   ; padded to six

@entry:

        jsr     con_farb
        cmp     #0
        beq     @vowel
        sta     con_t              ; The entry's flag and length
        and     #%01111111
        sta     con_t+1
        cmp     con_awn            ; Longer than the word's letters: jump to
        beq     :+                 ; @next
        bcs     @next

:

        ldy     #0                 ; Compare that many letters

@cmp:

        inx
        jsr     con_farb
        cmp     con_aw,y
        bne     @miss
        iny
        cpy     con_t+1
        bne     @cmp

        bit     con_t              ; A match: as the entry says
        bmi     @an
        bra     @back

@miss:

        sty     con_t+1            ; Back to the entry's start: Y + 1 bytes were
        txa                        ; taken
        sec
        sbc     con_t+1
        tax
        dex

@next:

        txa                        ; The next entry, seven bytes on
        clc
        adc     #7
        tax
        bra     @entry

@vowel:

        lda     con_aw             ; No exception: a vowel wants "an"
        cmp     #'a'
        beq     @an
        cmp     #'e'
        beq     @an
        cmp     #'i'
        beq     @an
        cmp     #'o'
        beq     @an
        cmp     #'u'
        bne     @back

@an:

        jsr     con_apatch         ; "an": the marker becomes "n"

@back:

        pla                        ; con_farb back where it was
        sta     con_farb_bk+1
        pla
        sta     con_farb_ld+2
        pla
        sta     con_farb_ld+1

@clear:

        stz     con_apos+1         ; No article waiting now

@done:

        rts

; ******************************************************************************
;
;       Name: con_apatch
;       Type: Subroutine
;   Category: Contracts
;    Summary: Make the waiting article's marker "n", keeping the request's end
;
; ******************************************************************************

con_apatch:

        lda     con_farw_st+1      ; The request's end, kept
        pha
        lda     con_farw_st+2
        pha

        lda     con_apos           ; The marker's place, and "n" over it
        sta     con_farw_st+1
        lda     con_apos+1
        sta     con_farw_st+2
        lda     #'n'
        jsr     con_farw

        pla                        ; The end back
        sta     con_farw_st+2
        pla
        sta     con_farw_st+1
        rts

; ******************************************************************************
;
;       Name: con_fld
;       Type: Subroutine
;   Category: Contracts
;    Summary: Fill in a field, or add its text to the request being composed
;
; ------------------------------------------------------------------------------
;
; A field is printed by the game's own printers: a name by cpl, the goods by
; TT27, a number by BPRNT, and all of them print through DASC (TT26). While
; DTW4 has bit 7 set, DASC buffers what it is given at BUF instead of printing
; it (its justified mode, which prints the buffer at the paragraph's end), so
; with that set the field's text lands in BUF, and is copied from there into
; the request. BUF is only 90 bytes, too few for a request, which is why the
; request has a buffer of its own, in the strings bank (con_farw); a field
; is at most 20 characters.
;
; A number's leading spaces are dropped (BPRNT pads to its width).
;
; A field goes into the request in its colour, as the facts rows have it: a
; name, the goods, the destination and an organisation in white, a number in
; yellow, the rest of the request in the body's green: a colour code goes in
; before the field, and the body's after it. A code is the colour's attribute
; (x16-text's, below the space), and con_just takes it as the colour of what
; follows, no column wide.
;
; ******************************************************************************

con_fld:

        bit     con_cap            ; If we are not composing a request, fill the
        bmi     :+                 ; field in on the screen, returning from the
        jmp     con_field          ; subroutine using a tail call

:

        sta     con_fcode          ; The field, for after
        pha                        ; DASC's buffer on, and empty
        lda     #%10000000
        sta     DTW4
        stz     DTW5
        pla

        stz     con_fcol           ; A field in its colour, as the facts rows
        cmp     #F_A               ; have it: a name, the goods, the destination
        bcs     :+                 ; and an organisation in white, a number in
        tax                        ; yellow, the goat soup's words in the body's
        lda     con_fcols-1,x      ; green (con_fcols; none): the code before
        beq     :+                 ; it, and the body's colour in con_fcol to
        jsr     con_app            ; follow it
        lda     #TXT_GREEN
        sta     con_fcol

:

        lda     con_fcode
        jsr     con_field          ; The field's text, into BUF

        stz     DTW4               ; DASC prints again

        lda     con_fcode          ; <hereian>: the system's name without a
        cmp     #F_HEREIAN         ; final E or I, and "ian" after it (the
        bne     @sp0               ; planet descriptions' rule)
        ldx     DTW5
        beq     @sp0
        lda     BUF-1,x
        ora     #%00100000
        cmp     #'e'
        beq     :+
        cmp     #'i'
        bne     @sp0

:

        dec     DTW5

@sp0:

        ldx     #0                 ; Skip the leading spaces

@sp:

        cpx     DTW5
        beq     @end
        lda     BUF,x
        cmp     #' '
        bne     @cp
        inx
        bra     @sp

@cp:

        lda     BUF,x              ; Add the rest to the request
        phx
        jsr     con_app
        plx
        inx
        cpx     DTW5
        bne     @cp

@end:

        stz     DTW5               ; DASC's buffer empty again

        lda     con_fcode          ; "ian" after <hereian>
        cmp     #F_HEREIAN
        bne     :+
        lda     #'i'
        jsr     con_app
        lda     #'a'
        jsr     con_app
        lda     #'n'
        jsr     con_app

:

        lda     con_fcol           ; And the body's colour after a name
        beq     :+
        jsr     con_app

:

        rts

; ******************************************************************************
;
;       Name: con_coin
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print (or compose) an invented word: two or three of the system
;             names' letter pairs, in Sentence Case
;
; ------------------------------------------------------------------------------
;
; The checker's coin: two pairs, or three one time in two, each 1 to 31 of
; the pairs in QQ16 (never the empty first), a "?" being no letter, as the
; system names have it; a word shorter than three letters is drawn again
; (DASC's buffer is put back, so this is for a request being composed, where
; the texts have it). The letters print through TT27, which gives them
; Sentence Case.
;
; ******************************************************************************

con_coin:

        lda     DTW5               ; Where DASC's buffer is, to draw again from
        sta     con_t+2

@again:

        lda     #%10000000         ; Sentence Case: the first letter a capital,
        sta     QQ17               ; the rest lower

        jsr     con_gh             ; Two pairs, or three one time in two, and no
        lda     #2                 ; letters yet
        adc     #0
        sta     con_t
        stz     con_t+1

@pair:

        lda     #31                ; A pair, 1 to 31, and its letters
        jsr     con_gp
        inc     a
        asl     a
        tax
        lda     QQ16,x
        jsr     @let
        lda     QQ16+1,x
        jsr     @let
        dec     con_t
        bne     @pair

        lda     con_t+1            ; Fewer than three letters: the buffer back
        cmp     #3                 ; to where it was, and again
        bcs     @done
        lda     con_t+2
        sta     DTW5
        bra     @again

@done:

        rts

@let:

        cmp     #'?'               ; A letter prints (and counts); a "?" is none
        beq     :+
        phx
        jsr     TT27
        plx
        inc     con_t+1

:

        rts

; ******************************************************************************
;
;       Name: con_hours
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set K(0 1 2 3) to the game clock in whole hours, for the
;             stardate
;
; ------------------------------------------------------------------------------
;
; The clock counts game minutes, so this is the clock divided by 60. BPRNT
; takes K(0 1 2 3) big-endian, with K the most significant byte, and the clock
; is little-endian, so the bytes are turned round on the way in.
;
; ******************************************************************************

con_hours:

        ldx     #3                 ; Copy the clock into K(0 1 2 3), turning it
        ldy     #0                 ; round: K is its top byte, con_clock + 3

:

        lda     con_clock,x
        sta     K,y
        iny
        dex
        bpl     :-

        lda     #60                ; Divide it by 60, returning from the
        jmp     con_divk           ; subroutine using a tail call

; ******************************************************************************
;
;       Name: con_div6
;       Type: Subroutine
;   Category: Contracts
;    Summary: Divide the big-endian K(0 1 2 3) by 6, for a number of minutes
;             in tenths of an hour (con_div6), or by A (con_divk)
;
; ------------------------------------------------------------------------------
;
; The division is the long kind, a bit at a time: shift the dividend up into
; the remainder, and wherever the remainder reaches the divisor, take the
; divisor off it and set the quotient's bit that the shift has just freed.
;
; ******************************************************************************

con_div6:

        lda     #6                 ; Divide by 6, falling through into con_divk

con_divk:

        sta     con_dv             ; The divisor (at most 128, so the
                                   ; remainder's shift cannot lose a bit)

        stz     con_rem            ; The remainder starts at zero

        ldx     #32                ; And there are 32 bits to go

@bit:

        asl     K+3                ; Shift the dividend up a bit, the top bit
        rol     K+2                ; going into the remainder
        rol     K+1
        rol     K
        rol     con_rem

        lda     con_rem            ; If the remainder is at least the divisor,
        sec                        ; take the divisor off it and set the
        sbc     con_dv             ; quotient's new bit, which is the bottom bit
        bcc     @next              ; of K+3
        sta     con_rem
        inc     K+3

@next:

        dex                        ; Loop back until we have done all 32 bits
        bne     @bit

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_gen
;       Type: Subroutine
;   Category: Contracts
;    Summary: Make the board: a few trivial jobs, then some from each standing,
;             walking the galaxy for each as Elite-A does
;
; ------------------------------------------------------------------------------
;
; See the deep dive on generating the board. Nothing below a combat rating of
; Poor: the board is empty, and con_show says why. Then the board's seed
; (con_bseed, so the same board comes back while nothing changes) deals the
; counts: first 0 to 4 trivial jobs, every category at tier 0 (its entry types,
; two jumps out), the rows shared round in turn; then, for each category with a
; standing tier, 0 to 3 more at its tier, with its range and its types. So a
; board can be empty by chance, or hold up to CON_MAX. The governments weigh
; the categories alike: only the voice differs. A category can fill fewer rows
; than its count, as its walk may find less, and the rows it leaves are left
; empty.
;
; ******************************************************************************

con_gen:

        stz     of_n               ; No contracts yet

        lda     TALLY+1            ; Below Poor, no work: return from the
        bne     :+                 ; subroutine with the board empty
        lda     TALLY
        cmp     #CON_POOR
        bcs     :+
        rts

:

        lda     #6                 ; Ask the route bank to search from here to
        jsr     route_call         ; every system, so we can ask it about each
                                   ; candidate

        ldx     #2                 ; Each category's tier (con_tier), kept in
                                   ; g_tsave while the trivial jobs are walked
                                   ; at tier 0

@tier:

        lda     con_rep,x
        jsr     con_tier
        sta     g_tsave,x
        stz     g_tier,x
        stz     g_rows,x
        dex
        bpl     @tier

        jsr     con_bseed          ; The board's seed, for the counts

        ldx     #3

:

        lda     con_bs,x
        sta     con_gs,x
        dex
        bpl     :-

        lda     #5                 ; 0 to 4 trivial jobs, the rows shared round
        jsr     con_gp             ; the categories in turn
        sta     g_t2
        ldx     #0

@spread:

        lda     g_t2
        beq     @walka
        inc     g_rows,x
        dec     g_t2
        inx
        cpx     #3
        bne     @spread
        ldx     #0
        bra     @spread

@walka:

        jsr     con_walks          ; Walked at tier 0

        ldx     #0                 ; Then each category with a standing tier:
                                   ; its tier back, and 0 to 3 jobs at it

@tiers:

        lda     g_tsave,x
        sta     g_tier,x
        stz     g_rows,x
        beq     :+
        phx
        lda     #4
        jsr     con_gp
        plx
        sta     g_rows,x

:

        inx
        cpx     #3
        bne     @tiers

                                   ; Fall through into con_walks to walk them

; ******************************************************************************
;
;       Name: con_walks
;       Type: Subroutine
;   Category: Contracts
;    Summary: Walk the galaxy for each category in turn, Courier, then Bounty
;             Hunter, then Covert, for the rows in g_rows
;
; ******************************************************************************

con_walks:

        stz     g_cat

@cat:

        ldx     g_cat
        lda     g_rows,x
        beq     :+
        jsr     con_walk

:

        inc     g_cat
        lda     g_cat
        cmp     #3
        bne     @cat
        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_walk
;       Type: Subroutine
;   Category: Contracts
;    Summary: Walk the galaxy for one category, as Elite-A does, adding its
;             contracts to the board
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   g_cat               The category: 0 Courier, 1 Bounty Hunter, 2 Covert
;
; ******************************************************************************

con_walk:

        ldx     g_cat              ; Set g_i = QQ26 EOR QQ0 EOR QQ1 EOR FIST EOR
        lda     QQ26               ; TALLY EOR the category's salt, the systems
        eor     QQ0                ; to move on by for the first candidate
        eor     QQ1
        eor     FIST
        eor     TALLY
        eor     con_salt,x
        sta     g_i

        lda     con_rep,x          ; Set g_t = the category's standing / 16, 0
        lsr     a                  ; to 15, which is the range of Elite-A's ship
        lsr     a                  ; type, whose place it takes
        lsr     a
        lsr     a
        sta     g_t

        sec                        ; Set g_j = 1 + FIST + GCNT + g_t, the
        lda     FIST               ; systems to move on by for each candidate
        adc     GCNT               ; after it
        adc     g_t
        sta     g_j

        lda     g_rows,x           ; The rows the category is given; none, so
        beq     @done              ; return from the subroutine

        clc                        ; Set g_n = the board's count when the
        adc     of_n               ; category has them all, at most CON_MAX
        cmp     #CON_MAX + 1
        bcc     :+
        lda     #CON_MAX

:

        sta     g_n

        cmp     of_n               ; If the board is full already (the earlier
        beq     @done              ; categories filled it), return from the
                                   ; subroutine: a walk that started full would
                                   ; make a ninth offer, never meet its count,
                                   ; and run on over the arrays

        ldy     g_tier,x           ; Set g_max to the most jumps that the
        lda     con_range,y        ; category's tier can see
        sta     g_max

        ldx     #5                 ; Start the walk at system 0, whose seeds are
                                   ; in QQ21

:

        lda     QQ21,x
        sta     con_w,x
        dex
        bpl     :-

        stz     g_sys

        lda     g_i                ; The first candidate is g_i systems on
        sta     g_step

@move:

        ldy     #4                 ; Move on by one system, which is four twists
                                   ; of the seeds

:

        jsr     con_twist
        dey
        bne     :-

        inc     g_sys              ; If that was past system 255, the walk is
        beq     @done              ; over, so return from the subroutine

        dec     g_step             ; Loop back until we have moved on by g_step
        bne     @move              ; systems (a g_step of 0 is 256, which ends
                                   ; the walk, as in Elite-A)

        ldx     g_sys              ; Ask the route bank about this system: A =
        lda     #7                 ; the jumps ($FF if no route reaches it), (Y
        jsr     route_call         ; X) = the route's length

        cmp     #$FF               ; If no route reaches it, jump to @next
        beq     @next

        cmp     #0                 ; If it is the present system, jump to @next
        beq     @next

        cmp     g_max              ; If it is further than the tier can see,
        beq     :+                 ; jump to @next
        bcs     @next

:

        jsr     con_make           ; Make a contract to it, in the next slot; if
        bcs     @next              ; con_make refuses (the C flag set), jump to
                                   ; @next

        inc     of_n               ; If the category has all it wants (or more,
        lda     of_n               ; which cannot be), return from the
        cmp     g_n                ; subroutine
        bcs     @done

@next:

        lda     g_j                ; The next candidate is g_j systems on
        sta     g_step
        bra     @move

@done:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_make
;       Type: Subroutine
;   Category: Contracts
;    Summary: Make a contract of the walk's category to the system whose seeds
;             are in con_w
;
; ------------------------------------------------------------------------------
;
; The type comes from the category's pool (con_pool), from the entries that its
; tier has reached. An illegal type (smuggling, a fugitive) needs a legality,
; which is Elite-A's rule: s1_hi EOR s2_hi EOR j if that is less than our
; FIST, else nothing, so a clean commander is never offered dirty work, and the
; dirtier the record, the dirtier the work. If there is no legality to be had,
; the contract is the category's first legal type instead (for Covert, a
; covert package, so a clean commander can still start that career), unless
; that is classified work and our combat rating is below Average, when there
; is no contract (the C flag set on return).
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The route's jumps
;
;   (Y X)               The route's length, in chart units
;
; ******************************************************************************

con_make:

        sta     g_jmp              ; Keep the route, and put it in the slot,
        stx     g_dist             ; which is of_n
        sty     g_dist+1
        ldx     of_n
        sta     of_jmp,x
        lda     g_dist
        sta     of_dlo,x
        lda     g_dist+1
        sta     of_dhi,x
        lda     g_cat
        sta     of_cat,x
        lda     g_sys
        sta     of_sys,x

        lda     con_w+3            ; Seed the private generator from the
        eor     g_i                ; destination's s1_hi and s2_hi, the walk's i
        sta     con_r              ; and j, and the slot, making sure it is not
        lda     con_w+5            ; zero
        eor     g_j
        eor     of_n
        sta     con_r+1
        ora     con_r
        bne     :+
        inc     con_r

:

        ldx     g_cat              ; Count the entries of the category's pool
        jsr     con_pcount         ; that can be offered, into g_t2
        sta     g_t2


        jsr     con_rnd            ; Pick one of them: g_t = the random number
        ldx     g_t2               ; mod the count
        jsr     con_mod
        sta     g_t

        ldx     g_cat              ; Find the g_t-th reachable entry again, in Y
        ldy     con_pools,x

@find:

        jsr     con_ok             ; Count only the entries that can be offered
        bcs     @fnx
        lda     g_t
        beq     @got
        dec     g_t

@fnx:

        iny
        bra     @find

@got:

        lda     con_pool,y         ; The entry: the type in bits 0 to 3, the
        pha                        ; classified subtype in bits 4 to 6
        and     #%00001111
        ldx     of_n
        sta     of_type,x
        pla
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     of_sub,x
        stz     of_leg,x
        stz     of_com,x
        stz     of_ton,x

        lda     of_type,x          ; If the type is not an illegal one, jump to
        cmp     #CT_CONTRBND       ; @legal
        beq     :+
        cmp     #CT_FUGITIVE
        bne     @legal

:

        lda     con_w+3            ; The legality, Elite-A's rule: s1_hi EOR
        eor     con_w+5            ; s2_hi EOR j, if that is less than FIST
        eor     g_j
        cmp     FIST
        bcs     @clean
        cmp     #0
        bne     :+

@clean:

        ldy     g_cat              ; No legality to be had: the category's first
        lda     con_plegal,y       ; legal type instead, unless that is
        cmp     #CT_CLASSIFD       ; classified work and we are below Average,
        bne     @fall              ; when there is no contract: jump to @drop
        ldy     TALLY+1
        bne     @fall
        ldy     TALLY
        cpy     #CON_AVERAGE
        bcs     @fall
        jmp     @drop

@fall:

        sta     of_type,x
        stz     of_sub,x
        bra     @legal

:

        sta     of_leg,x           ; Store the legality

@legal:

        jsr     con_rnd            ; The name seed, for a name (and for the text
        ldx     of_n               ; to come)
        sta     of_n0,x
        jsr     con_rnd
        ldx     of_n
        sta     of_n1,x

        jsr     con_rnd            ; A spare random byte for the type's own
        sta     g_t                ; detail, in g_t
        ldx     of_n
        ldy     of_type,x          ; The type's detail: cargo, tonnage or count,
        lda     con_det-1,y        ; from con_det's entry for the type
        bne     :+
        jmp     @route             ; 0: nothing more

:

        cmp     #DET_GOODS
        bne     @d_sal

        lda     g_t                ; Goods sold by the tonne that are legal, 2
        ldx     #CON_NLEGAL        ; to 20 tonnes (1 to 8 for express)
        jsr     con_mod
        tax
        lda     con_legal,x
        ldx     of_n
        sta     of_com,x
        jsr     con_rnd
        ldy     of_type,x
        cpy     #CT_EXPRESS
        beq     :+
        ldx     #19
        jsr     con_mod
        clc
        adc     #2
        bra     @ton

:

        and     #7
        inc     a
        bra     @ton

@d_sal:

        cmp     #DET_SALV
        bne     @d_ill

        lda     g_t                ; Salvage: minerals or alloys, 2 to 13 tonnes
        and     #1
        tax
        lda     con_salv,x
        ldx     of_n
        sta     of_com,x
        jsr     con_rnd
        ldx     #12
        jsr     con_mod
        clc
        adc     #2
        bra     @ton

@d_ill:

        cmp     #DET_ILLEG
        bne     @d_cnt

        lda     g_t                ; Contraband: slaves, narcotics or firearms,
        ldx     #3                 ; 2 to 13 tonnes
        jsr     con_mod
        tax
        lda     con_illeg,x
        ldx     of_n
        sta     of_com,x
        jsr     con_rnd
        ldx     #12
        jsr     con_mod
        clc
        adc     #2
        bra     @ton

@d_cnt:

        ldx     g_cat              ; A patrol's kills, or a survey's hours: 2
        lda     g_tier,x           ; and up to twice the tier + 2 more
        asl     a
        clc
        adc     #3
        tax
        lda     g_t
        jsr     con_mod
        clc
        adc     #2

@ton:

        ldx     of_n
        sta     of_ton,x

@route:

        lda     g_dist             ; Set g_ten = the route's length * 4, in
        sta     g_ten              ; tenths of a light year, as TT111's QQ8 is
        lda     g_dist+1
        sta     g_ten+1
        asl     g_ten
        rol     g_ten+1
        asl     g_ten
        rol     g_ten+1

                                   ; THE PAY, in whole credits, into g_pay: 2 a
                                   ; tenth of a light year and 12 a jump, then
                                   ; the type's own

        lda     g_ten              ; g_pay = g_ten * 2
        sta     m_b
        lda     g_ten+1
        sta     m_b+1
        lda     #2
        jsr     con_mul
        lda     m_r
        sta     g_pay
        lda     m_r+1
        sta     g_pay+1

        lda     g_jmp              ; g_pay = g_pay + g_jmp * 12
        sta     m_b
        stz     m_b+1
        lda     #12
        jsr     con_mul
        jsr     con_addpay

        ldx     of_n               ; The type's scaling of the pay: con_scale
        ldy     of_type,x          ; has it in quarters (4 = as it is)
        lda     con_scale-1,y
        cpy     #CT_CLASSIFD       ; A classified removal or interception, the
        bne     :+                 ; top tier's, pays a quarter more
        ldy     of_sub,x
        cpy     #SUB_REMOVAL
        bcc     :+
        adc     #0                 ; The C flag is set, so this adds 1

:

        pha
        lda     g_pay
        sta     m_b
        lda     g_pay+1
        sta     m_b+1
        pla
        jsr     con_mul
        lda     m_r                ; g_pay = the product / 4
        sta     g_pay
        lda     m_r+1
        sta     g_pay+1
        lda     m_r+2
        lsr     a
        ror     g_pay+1
        ror     g_pay
        lsr     a
        ror     g_pay+1
        ror     g_pay

        ldx     of_n               ; And the type's pay for each tonne, kill or
        lda     of_ton,x           ; hour, from con_per
        sta     m_b
        stz     m_b+1
        ldy     of_type,x
        lda     con_per-1,y
        cpy     #CT_SUPPLY         ; But a supply run's tonne pays for the
        bne     :+                 ; goods, which we buy: the station's price
        lda     of_com,x           ; here and a quarter again, which is QQ24 / 2
        jsr     con_price          ; in credits, as QQ24 is a quarter of the
        lda     QQ24               ; price in tenths (so the player who buys
        lsr     a                  ; here makes a quarter, and one who buys
                                   ; cheaper on the way makes more)

:

        jsr     con_mul
        jsr     con_addpay

        ldx     of_n               ; And the type's fixed sum, from con_fix, in
        ldy     of_type,x          ; tens of credits
        lda     con_fix-1,y
        sta     m_b
        stz     m_b+1
        lda     #10
        jsr     con_mul
        jsr     con_addpay

        ldx     of_n               ; And 10 a point of legality
        lda     of_leg,x
        sta     m_b
        stz     m_b+1
        lda     #10
        jsr     con_mul
        jsr     con_addpay

        lda     g_pay              ; And up to a quarter more from the
        sta     m_b                ; generator, and a tenth more to an anarchy:
        lda     g_pay+1            ; g_pay + g_pay * (0 to 63, and CON_ANARCHY
        sta     m_b+1              ; more to an anarchy) / 256
        jsr     con_rnd
        and     #63
        tax
        lda     con_w+2            ; If the destination is an anarchy (its
        and     #%00111000         ; government, bits 3 to 5 of its seeds'
        bne     :+                 ; s1_lo, is 0), whose danger the request
        txa                        ; tells (con_lists), add its tenth to the
        clc                        ; generator's
        adc     #CON_ANARCHY
        tax

:

        txa
        jsr     con_mul
        lda     m_r+1              ; Add the product / 256
        sta     m_r
        lda     m_r+2
        sta     m_r+1
        jsr     con_addpay

        ldx     of_n               ; Store the pay in the slot
        lda     g_pay
        sta     of_plo,x
        lda     g_pay+1
        sta     of_phi,x

                                   ; THE TIME ALLOWED, in minutes, into g_est(2
                                   ; 1 0): the estimate is the jumps *
                                   ; (CON_JMP_MIN + CON_SYS_MIN) and g_ten *
                                   ; CON_LY_MIN, and an hour for each kill or
                                   ; hour of the job

        lda     #<(CON_JMP_MIN + CON_SYS_MIN)
                                   ; g_est = the jumps * 300
        sta     m_b
        lda     #>(CON_JMP_MIN + CON_SYS_MIN)
        sta     m_b+1
        lda     g_jmp
        jsr     con_mul
        lda     m_r
        sta     g_est
        lda     m_r+1
        sta     g_est+1
        lda     m_r+2
        sta     g_est+2

        lda     g_ten              ; g_est = g_est + g_ten * 15
        sta     m_b
        lda     g_ten+1
        sta     m_b+1
        lda     #CON_LY_MIN
        jsr     con_mul
        jsr     con_addest

        ldx     of_n               ; g_est = g_est + the job's hours: a kill, or
        ldy     of_type,x          ; an hour of survey, is an hour; a target is
        lda     con_jobh-1,y       ; six
        beq     :+
        cmp     #1
        bne     @fixed
        lda     of_ton,x

@fixed:

        sta     m_b
        stz     m_b+1
        lda     #60
        jsr     con_mul
        jsr     con_addest

:

        ldx     of_n               ; An extraction has two legs, to the pickup
        lda     of_type,x          ; and away from it: the estimate twice
        cmp     #CT_CLASSIFD
        bne     :+
        lda     of_sub,x
        cmp     #SUB_EXTRACT
        bne     :+
        asl     g_est
        rol     g_est+1
        rol     g_est+2

:

        lda     g_est+1            ; And the slack. Set (m_b+1 m_b) = g_est /
        sta     m_b                ; 32, which is g_est's top two bytes shifted
        lda     g_est+2            ; left three with the top three bits of its
        sta     m_b+1              ; low byte brought in (the estimate is under
        lda     g_est              ; 2^21, so it fits)
        asl     a
        rol     m_b
        rol     m_b+1
        asl     a
        rol     m_b
        rol     m_b+1
        asl     a
        rol     m_b
        rol     m_b+1

        jsr     con_rnd            ; Times 4 to 7, an eighth to a fifth again,
        and     #3                 ; or for express 2 or 3, a sixteenth to a
        ora     #4                 ; tenth
        ldx     of_n
        ldy     of_type,x
        cpy     #CT_EXPRESS
        bne     :+
        and     #1
        clc
        adc     #2

:

        jsr     con_mul

        ldx     of_n               ; Store g_est + that in the slot's time
        clc                        ; allowed
        lda     g_est
        adc     m_r
        sta     of_t0,x
        lda     g_est+1
        adc     m_r+1
        sta     of_t1,x
        lda     g_est+2
        adc     m_r+2
        sta     of_t2,x

        clc                        ; A contract made
        rts                        ; Return from the subroutine

@drop:

        sec                        ; No contract to this system
        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_pcount
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set A to the entries of category X's pool that can be offered
;
; ******************************************************************************

con_pcount:

        ldy     con_pools,x        ; Y walks the pool, from con_pools' start for
        stz     con_pc             ; the category

@c:

        lda     con_pool,y         ; The end of the pool is a zero
        beq     @d
        jsr     con_ok             ; Count the entry if it can be offered
        bcs     :+
        inc     con_pc

:

        iny
        bra     @c

@d:

        lda     con_pc
        rts

; ******************************************************************************
;
;       Name: con_ok
;       Type: Subroutine
;   Category: Contracts
;    Summary: Can the pool's entry Y be offered in category X? C clear if it
;             can
;
; ------------------------------------------------------------------------------
;
; An entry can be offered if its tier is no higher than the category's, and it
; is not classified work while our combat rating is below Average. X and Y are
; kept.
;
; ******************************************************************************

con_ok:

        lda     con_ptier,y        ; A tier higher than ours: no
        cmp     g_tier,x
        beq     :+
        bcs     @no

:

        lda     con_pool,y         ; Classified work below a combat rating of
        and     #%00001111         ; Average: no
        cmp     #CT_CLASSIFD
        bne     :+
        lda     TALLY+1
        bne     :+
        lda     TALLY
        cmp     #CON_AVERAGE
        bcc     @no

:

        clc                        ; It can be offered
        rts

@no:

        sec
        rts

; ******************************************************************************
;
;       Name: con_addpay
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set g_pay = g_pay + (m_r+1 m_r), held at 65535
;
; ******************************************************************************

con_addpay:

        clc
        lda     g_pay
        adc     m_r
        sta     g_pay
        lda     g_pay+1
        adc     m_r+1
        sta     g_pay+1
        bcc     :+                 ; If it overflowed, hold it at the most,
        lda     #$FF               ; 65535 (no route in any galaxy comes near)
        sta     g_pay
        sta     g_pay+1

:

        rts

; ******************************************************************************
;
;       Name: con_addest
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set g_est = g_est + m_r(2 1 0)
;
; ******************************************************************************

con_addest:

        clc
        lda     g_est
        adc     m_r
        sta     g_est
        lda     g_est+1
        adc     m_r+1
        sta     g_est+1
        lda     g_est+2
        adc     m_r+2
        sta     g_est+2
        rts

; ******************************************************************************
;
;       Name: con_rnd
;       Type: Subroutine
;   Category: Contracts
;    Summary: The board's private generator: a 16-bit xorshift
;
; ------------------------------------------------------------------------------
;
; The xorshift with shifts 7, 9 and 8 (x ^= x << 7, x ^= x >> 9, x ^= x << 8),
; in John Metcalf's 6502 form. Its state, con_r(1 0), is never zero, and it
; runs through every other value before it repeats.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The next random byte
;
; ******************************************************************************

con_rnd:

        lda     con_r+1
        lsr     a
        lda     con_r
        ror     a
        eor     con_r+1
        sta     con_r+1
        ror     a
        eor     con_r
        sta     con_r
        eor     con_r+1
        sta     con_r+1
        rts

; ******************************************************************************
;
;       Name: con_g
;       Type: Subroutine
;   Category: Contracts
;    Summary: The goat soup generator: A = the next number from the request's
;             four bytes
;
; ------------------------------------------------------------------------------
;
; The BBC's DORND2 (the carry clear first), on con_gs rather than RAND, so
; the game's own sequence is left alone: Text Elite's gen_rnd_number, which
; the checker's GoatRng (tools/contracts_soup.py) mirrors. con_compose seeds
; it for each request.
;
; ******************************************************************************

con_g:

        clc                        ; The first byte doubled, with the second
        lda     con_gs             ; added and the carry out kept, the old
        rol     a                  ; doubled byte to the second
        tax
        adc     con_gs+2
        sta     con_gs
        stx     con_gs+2

        lda     con_gs+1           ; The third byte plus the fourth and that
        tax                        ; carry is the number, the old third byte to
        adc     con_gs+3           ; the fourth
        sta     con_gs+1
        stx     con_gs+3
        rts

; ******************************************************************************
;
;       Name: con_g5
;       Type: Subroutine
;   Category: Contracts
;    Summary: A = one of five, 0 to 4, by the goat soup thresholds
;
; ------------------------------------------------------------------------------
;
; The planet descriptions' pick: the number against $33, $66, $99 and $CC.
;
; ******************************************************************************

con_g5:

        jsr     con_g
        ldx     #0
        cmp     #$33
        bcc     :+
        inx
        cmp     #$66
        bcc     :+
        inx
        cmp     #$99
        bcc     :+
        inx
        cmp     #$CC
        bcc     :+
        inx

:

        txa
        rts

; ******************************************************************************
;
;       Name: con_gh
;       Type: Subroutine
;   Category: Contracts
;    Summary: One time in two: the C flag set if the next number is $80 or more
;
; ******************************************************************************

con_gh:

        jsr     con_g
        cmp     #$80
        rts

; ******************************************************************************
;
;       Name: con_gp
;       Type: Subroutine
;   Category: Contracts
;    Summary: A = (the next number * A) / 256: one of A, 0 to A - 1
;
; ------------------------------------------------------------------------------
;
; The checker's pick(n), with an 8 x 8 multiply: the number's bits from the
; bottom, A gaining n for each that is set and shifting right, so after eight
; A is the product's high byte.
;
; ******************************************************************************

con_gp:

        sta     con_gt             ; n, and the number
        jsr     con_g
        sta     con_gt+1

        lda     #0                 ; The product's high byte, bit by bit
        ldx     #8

@bit:

        lsr     con_gt+1
        bcc     :+
        clc
        adc     con_gt

:

        ror     a
        dex
        bne     @bit
        rts

; ******************************************************************************
;
;       Name: con_mod
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set A = A mod X, for a small X
;
; ******************************************************************************

con_mod:

        stx     g_t

:

        cmp     g_t
        bcc     :+
        sbc     g_t
        bra     :-

:

        rts

; ******************************************************************************
;
;       Name: con_mul
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set m_r(2 1 0) = m_b(1 0) * A
;
; ******************************************************************************

con_mul:

        sta     g_t                ; The multiplier, whose bits we take from the
                                   ; bottom

        stz     m_r                ; The product starts at zero
        stz     m_r+1
        stz     m_r+2

        lda     m_b                ; And the multiplicand, which is shifted up
        sta     m_s                ; as we go, is m_b(1 0) in three bytes
        lda     m_b+1
        sta     m_s+1
        stz     m_s+2

        ldx     #8

@bit:

        lsr     g_t                ; If this bit of the multiplier is set, add
        bcc     :+                 ; the multiplicand to the product
        clc
        lda     m_r
        adc     m_s
        sta     m_r
        lda     m_r+1
        adc     m_s+1
        sta     m_r+1
        lda     m_r+2
        adc     m_s+2
        sta     m_r+2

:

        asl     m_s                ; Shift the multiplicand up for the next bit
        rol     m_s+1
        rol     m_s+2

        dex                        ; Loop back for all eight bits
        bne     @bit

        rts

; ******************************************************************************
;
;       Name: con_twist
;       Type: Subroutine
;   Category: Contracts
;    Summary: Twist the seeds in con_w once, as TT54 does (four twists move on
;             by one system)
;
; ******************************************************************************

con_twist:

        clc                        ; Set (g_t2 g_t) = s0 + s1
        lda     con_w
        adc     con_w+2
        sta     g_t
        lda     con_w+1
        adc     con_w+3
        sta     g_t2

        lda     con_w+2            ; s0 = s1
        sta     con_w
        lda     con_w+3
        sta     con_w+1

        lda     con_w+4            ; s1 = s2
        sta     con_w+2
        lda     con_w+5
        sta     con_w+3

        clc                        ; s2 = (g_t2 g_t) + s1, which is the old s0 +
        lda     g_t                ; s1 + s2
        adc     con_w+2
        sta     con_w+4
        lda     g_t2
        adc     con_w+3
        sta     con_w+5

        rts

; ******************************************************************************
;
;       Name: con_list
;       Type: Subroutine
;   Category: Contracts
;    Summary: List the board's contracts, a row each
;
; ------------------------------------------------------------------------------
;
; A row has the type, the destination, the time allowed and the pay, and no
; more: the description, the jumps and the rest are for the detail screen, so
; the board leaves something to find out.
;
; ******************************************************************************

con_list:

        lda     #CON_ROW_OFF       ; The first row
        sta     YC

        stz     con_rows           ; Count the board's rows, for the bar

        lda     con_slot+SL_TYPE   ; If a contract is in hand, it is the first
        beq     @offers            ; row, its type in the label colour (the
        jsr     con_unpack         ; offers' are green): unpack it into the
        lda     #CON_MAX           ; offers' spare entry, CON_MAX, and list it
        sta     g_slot
        lda     #TXT_LTCYAN
        sta     con_lcol
        jsr     con_row
        inc     YC
        inc     con_rows

@offers:

        lda     of_n               ; If there are no offers, say so, unless the
        bne     :+                 ; contract in hand is on the board, and
        lda     con_rows           ; return from the subroutine
        bne     @done
        lda     #LABEL_COL
        sta     XC
        lda     #TXT_WHITE
        sta     text_attr
        ldx     #con_s_none - con_strs
        jmp     con_puts

:

        stz     g_slot             ; The offers, their types in green

@row:

        lda     #TXT_GREEN
        sta     con_lcol
        jsr     con_row
        inc     YC
        inc     con_rows
        inc     g_slot
        lda     g_slot
        cmp     of_n
        bcc     @row

@done:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_row
;       Type: Subroutine
;   Category: Contracts
;    Summary: List a contract on the board's row YC: its type, destination,
;             time and pay
;
; ------------------------------------------------------------------------------
;
; An offer that cannot be taken (con_elig) has N/A for its pay. The contract in
; hand shows the time it has left and the pay still to come.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   g_slot              The offer, or CON_MAX for the contract in hand
;
;   con_lcol            The type's colour
;
; ******************************************************************************

con_row:

        lda     con_lcol           ; The type's label
        sta     text_attr
        lda     #TYPE_COL
        sta     XC
        ldx     g_slot
        ldy     of_type,x
        ldx     con_tlab-1,y
        jsr     con_puts

        lda     #TXT_WHITE         ; The destination's name, in the body colour
        sta     text_attr
        lda     #DEST_COL
        sta     XC
        jsr     con_dname

        lda     #DUE_COL           ; The time allowed (or left), in hours to a
        sta     XC                 ; tenth, then "h"
        ldx     g_slot
        stz     K
        lda     of_t2,x
        sta     K+1
        lda     of_t1,x
        sta     K+2
        lda     of_t0,x
        sta     K+3
        jsr     con_div6
        lda     #6
        sta     U
        sec
        jsr     BPRNT
        lda     #TXT_WHITE
        sta     text_attr
        lda     #'h'
        jsr     CHPR

        ldx     g_slot             ; If this is an offer that cannot be taken,
        cpx     #CON_MAX           ; jump to @na
        beq     :+
        jsr     con_elig
        bne     @na

:

        lda     #PAY_COL           ; The pay, then "Cr"
        sta     XC
        ldx     g_slot
        stz     K
        stz     K+1
        lda     of_phi,x
        sta     K+2
        lda     of_plo,x
        sta     K+3
        lda     #5
        sta     U
        clc
        jsr     BPRNT
        lda     #TXT_WHITE
        sta     text_attr
        ldx     #con_s_cr - con_strs
        jmp     con_puts

@na:

        lda     #PAY_COL + 4       ; N/A, in the body colour, ending where "Cr"
        sta     XC                 ; ends
        ldx     #con_s_na - con_strs
        jmp     con_puts

; ******************************************************************************
;
;       Name: con_detail
;       Type: Subroutine
;   Category: Contracts
;    Summary: Show an offer's detail screen: its facts, and the request itself
;
; ------------------------------------------------------------------------------
;
; The screen is laid out as the System Data screen is, in its colours: the
; header row has the type and its headline; then the facts, a label and a
; value a row (the destination, the route, the time allowed, the offer, and
; the job's own: the cargo, the passenger, the target, the kills or the
; survey's hours; for classified work, what the job is, which only this
; screen tells; and whether it is illegal); then the request, justified, in
; the description's green, as the typewriter types it out.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The row on the board: the contract in hand, if there is
;                       one, is the first
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   0 if the menu's first item (Accept, or Abandon for the
;                       contract in hand) can be done, else the reason it
;                       cannot (con_elig), which the menu shows
;
; ******************************************************************************

con_detail:

        jsr     con_rowslot        ; The offer on the board's row X, or the
        stx     g_slot             ; contract in hand

        cpx     #CON_MAX           ; An offer whose client will not take us: its
        beq     :+                 ; terms and not the job (con_terms, with the
        jsr     con_vet            ; track con_vet left in Y), returning from
        bcc     :+                 ; the subroutine using a tail call
        phy
        jmp     con_terms

:

        jsr     con_compose        ; The request, composed into the strings
                                   ; bank, and its pager at its start

con_page:

        lda     #CON_QQ11          ; Clear the terminal and draw its border,
        jsr     TRADEMODE          ; with the board's view type (the keys go on
                                   ; coming to the board's code, which knows
                                   ; this is the detail)

        lda     #CON_HDR_ROW       ; The header row: the type's label and its
        sta     YC                 ; headline, in the band's light cyan
        lda     #TYPE_COL
        sta     XC
        ldx     g_slot
        ldy     of_type,x
        cpy     #CT_CLASSIFD       ; Classified work: the job's short name in
        bne     :+                 ; the title, where the board says only
        ldy     of_sub,x           ; CLASSIFD
        ldx     con_slab,y
        jsr     con_putn
        lda     #' '               ; A space, and the headline from DEST_COL, or
        jsr     CHPR               ; from here if the name reaches it (INTERCEPT
        lda     XC                 ; is nine letters, and would touch it)
        cmp     #DEST_COL
        bcs     @say
        bra     @head

:

        ldx     con_tlab-1,y
        jsr     con_puts

@head:

        lda     #DEST_COL          ; The headline: the type's or the classified
        sta     XC                 ; subtype's, or for a removal the issuing
                                   ; government's euphemism, a variant from its
                                   ; list

@say:

        ldy     txt_v+TP_HEAD      ; The headline, the variant the text record
        lda     txt_l+TP_HEAD      ; dealt it (con_compose made the record)
        jsr     con_sayv

        lda     #CON_ROW_OFF       ; The facts, two to a row, so the request has
        sta     con_frow           ; the rows left over: the destination and the
                                   ; route, then the time and the pay

        jsr     con_newrow         ; "To:" and the destination's name
        ldx     #d_to - con_dstr
        jsr     con_putd
        lda     #' '
        jsr     CHPR
        jsr     con_dname

        ldx     #d_paren - con_dstr
                                   ; The route, in brackets: its jumps and its
        jsr     con_putd           ; length in light years to a tenth, "ly"
        ldx     g_slot             ; tucked to the number as the market tucks
        lda     of_jmp,x           ; its units
        jsr     con_num
        ldx     #d_jump - con_dstr
        jsr     con_putd
        ldx     g_slot
        lda     of_jmp,x
        cmp     #1
        beq     :+
        lda     #'s'
        jsr     CHPR

:

        ldx     #d_comma - con_dstr
        jsr     con_putd
        ldx     g_slot             ; K(0 1 2 3) = the length * 4, in tenths of a
        stz     K                  ; light year
        stz     K+1
        lda     of_dhi,x
        sta     K+2
        lda     of_dlo,x
        sta     K+3
        asl     K+3
        rol     K+2
        asl     K+3
        rol     K+2
        jsr     con_numt
        ldx     #d_ly - con_dstr
        jsr     con_putd

        jsr     con_newrow         ; The labels first ("Expires:", and "Offer:"
        ldx     #d_exp - con_dstr  ; for an offer, "Pays:" for the contract in
        jsr     con_putd           ; hand), as the terminal colours a row up to
        lda     #PAYL_COL          ; its last colon as a label, then the values
        sta     XC
        ldx     g_slot
        cpx     #CON_MAX
        bne     :+
        ldx     #d_pays - con_dstr
        bra     :++

:

        ldx     #d_offer - con_dstr

:

        jsr     con_putd

        lda     #EXP_VAL           ; The time allowed, in hours to a tenth, and
        sta     XC                 ; "h"
        lda     #TXT_WHITE
        sta     text_attr
        ldx     g_slot
        stz     K
        lda     of_t2,x
        sta     K+1
        lda     of_t1,x
        sta     K+2
        lda     of_t0,x
        sta     K+3
        jsr     con_div6
        jsr     con_numt
        lda     #'h'
        jsr     CHPR

        lda     #PAYV_COL          ; The credits
        sta     XC
        ldx     g_slot
        stz     K
        stz     K+1
        lda     of_phi,x
        sta     K+2
        lda     of_plo,x
        sta     K+3
        jsr     con_numk
        ldx     #d_cr - con_dstr
        jsr     con_putd

        ldx     g_slot             ; The job's own fact, from con_fl and con_fv;
        ldy     of_type,x          ; classified work's job is in the title
        cpy     #CT_CLASSIFD       ; (@cls)
        beq     @cls
        lda     con_fl-1,y
        tax
        jsr     con_fact
        ldx     g_slot
        ldy     of_type,x
        ldx     con_fv-1,y
        jsr     con_putd

        ldx     g_slot             ; And for a survey or a patrol in hand, its
        cpx     #CON_MAX           ; progress: ", N done"; for a bounty, ", at
        bne     @tleg              ; large" or ", destroyed"
        ldy     of_type,x
        cpy     #CT_BOUNTY
        beq     @tgt
        cpy     #CT_SURVEY
        beq     :+
        cpy     #CT_PATROL
        bne     @tleg

:

        ldx     #d_comma - con_dstr
        jsr     con_putd
        lda     con_slot+SL_PROG
        jsr     con_num
        ldx     #d_done - con_dstr
        jsr     con_putd
        bra     @leg

@tgt:

        jsr     con_tsuf           ; ", at large" or ", destroyed"
        bra     @leg

@tleg:

        jmp     @leg

@cls:

        cpx     #CON_MAX           ; Classified work: for a recovery or an
        bne     @sfl               ; interception in hand, the canister's state
        ldy     of_sub,x           ; as a fact ("Status:", the state without its
        ldx     con_slot+SL_PROG   ; leading comma: for a recovery adrift,
        cpy     #SUB_RECOVER       ; recovered or destroyed; for an interception
        bne     :+                 ; at large, canister adrift, recovered or
        lda     con_rsuf,x         ; destroyed); then, for an extraction or a
        bra     @put               ; removal, whom (@sfl)

:

        cpy     #SUB_INTCPT
        bne     @sfl
        lda     con_isuf,x

@put:

        inc     a
        inc     a
        pha
        ldx     #d_status - con_dstr
        jsr     con_fact
        pla
        tax
        jsr     con_putn

@sfl:

        ldx     g_slot
        ldy     of_sub,x
        lda     con_sfl,y
        beq     @leg
        tax
        jsr     con_fact
        ldx     #d_fname - con_dstr
        jsr     con_putd

        ldx     g_slot             ; And for a removal in hand, the target: ",
        cpx     #CON_MAX           ; at large" or ", destroyed"; for an
        bne     @leg               ; extraction, the mark: ", waiting at " the
        ldy     of_sub,x           ; destination, or ", aboard"
        cpy     #SUB_REMOVAL
        bne     @ext
        jsr     con_tsuf
        bra     @leg

@ext:

        cpy     #SUB_EXTRACT
        bne     @leg
        lda     con_slot+SL_PROG
        bne     @abd
        ldx     #k_wait - con_kstr
        jsr     con_putk
        jsr     con_dname
        bra     @leg

@abd:

        ldx     #k_abd - con_kstr
        jsr     con_putk

@leg:

        ldx     g_slot             ; And if it is illegal, say so, on the fact's
        lda     of_leg,x           ; row
        beq     @req
        ldx     #d_illegs - con_dstr
        jsr     con_putd

@req:

        lda     con_frow           ; The request's next page, justified a row
        inc     a                  ; beneath the facts, in the colour it is at
        sta     YC                 ; (the description's green, or white in a
        lda     j_attr             ; name that broke across pages)
        sta     text_attr
        jsr     con_just

        lda     text_attr          ; The colour it stops in, for the next page
        sta     j_attr
        lda     #TXT_WHITE
        sta     text_attr

        bcc     con_menu           ; All printed: jump to con_menu for the menu

        lda     #MENU_ROW          ; More: "...more" on the menu's first row,
        sta     YC                 ; and after a key, the screen again for the
        lda     #LABEL_COL         ; next page
        sta     XC
        ldx     #d_more - con_dstr
        jsr     con_putd
        jsr     con_anykey
        jmp     con_page

; ******************************************************************************
;
;       Name: con_terms
;       Type: Subroutine
;   Category: Contracts
;    Summary: The detail screen of classified work whose client will not take
;             us: the client's terms, and not the job
;
; ------------------------------------------------------------------------------
;
; When the client wants a higher standing than ours, the screen does not show
; the job: it says what the client asks for. The title is CLASSIFD, as the
; board has it, and the terms are where the facts go, in the request's green;
; the menu follows, with N/A and the reason for its first item.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   Stack               The track the client looks at (con_vet's Y), pushed
;                       by con_detail
;
; ******************************************************************************

con_terms:

        lda     #CON_QQ11          ; Clear the terminal and draw its border,
        jsr     TRADEMODE          ; with the board's view type

        lda     #CON_HDR_ROW       ; The title: CLASSIFD, in the band's light
        sta     YC                 ; cyan
        lda     #TYPE_COL
        sta     XC
        ldx     con_tlab + CT_CLASSIFD - 1
        jsr     con_puts

        lda     #CON_ROW_OFF       ; The terms, where the facts go, in the
        sta     con_frow           ; request's green: "Client requests minimum",
        jsr     con_newrow         ; then on the next row (the whole is wider
        lda     #TXT_GREEN         ; than the screen) the track, "standing" and
        sta     text_attr          ; the tier
        ldx     #t_terms - con_tstr
        jsr     con_putt
        inc     YC
        lda     #LABEL_COL
        sta     XC
        plx
        lda     con_xtrk,x
        tax
        jsr     con_putx
        ldx     #t_tstand - con_tstr
        jsr     con_putt

        jmp     con_menu           ; And the menu, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: con_menu
;       Type: Subroutine
;   Category: Contracts
;    Summary: The detail screen's menu: Accept (or Abandon for the contract in
;             hand, or N/A and the reason), View Route and Return
;
; ------------------------------------------------------------------------------
;
; The docked bank's F2 keys move the bar over it (x16-market's mkt_board_key),
; and act on it: the first item asks "Confirm?" (con_confirm) and then does it
; (con_act), as the equipment screen confirms a purchase; View Route shows the
; galactic chart with the crosshairs on the destination, and F2 there comes
; back to this screen; Return goes back to the board.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   0 if the first item can be done, else the reason
;
; ******************************************************************************

con_menu:

        lda     #MENU_ROW          ; The menu's first row, in the body colour
        sta     YC
        lda     #LABEL_COL
        sta     XC
        lda     #TXT_WHITE
        sta     text_attr

        lda     g_slot             ; The contract in hand: Abandon, which can
        cmp     #CON_MAX           ; always be done
        bne     @offer
        ldx     #x_quit - con_xstr
        jsr     con_putx
        stz     con_why
        bra     @ret

@offer:

        tax                        ; An offer: Accept, if it can be taken
        jsr     con_elig
        sta     con_why
        bne     @na
        ldx     #x_take - con_xstr
        jsr     con_putx
        bra     @ret

@na:

        ldx     #con_s_na - con_strs
                                   ; Or N/A and the reason
        jsr     con_puts
        ldx     #d_comma - con_dstr
        jsr     con_putd
        ldx     con_why
        ldy     con_whys-1,x
        tya
        tax
        jsr     con_putx

@ret:

        inc     YC                 ; View Route: the galactic chart, with the
        lda     #LABEL_COL         ; crosshairs on the destination; F2 comes
        sta     XC                 ; back here
        ldx     #x_view - con_xstr
        jsr     con_putx

        inc     YC                 ; Return
        lda     #LABEL_COL
        sta     XC
        ldx     #x_back - con_xstr
        jsr     con_putx

        lda     con_why            ; Return the first item's reason
        rts

; ******************************************************************************
;
;       Name: con_anykey
;       Type: Subroutine
;   Category: Contracts
;    Summary: Wait for a key: for none to be held, then one, then its release
;
; ------------------------------------------------------------------------------
;
; The seed's t waits for a key to be pressed, ignoring one already held; this
; also waits for it to be released, so the dock loop does not take it when
; the detail screen returns (as x16-market's mkt_release does after View
; Route). A couple of frames between scans, as t has.
;
; ******************************************************************************

con_anykey:

        jsr     @up                ; No key held, then a key, then none again
                                   ; (@up, fallen into, returns)

@dn:

        jsr     RDKEY
        beq     @dn

@up:

        ldy     #2
        jsr     DELAY
        jsr     RDKEY
        bne     @up
        rts

; ******************************************************************************
;
;       Name: con_confirm
;       Type: Subroutine
;   Category: Contracts
;    Summary: Ask "Confirm?" beside the detail screen's first menu item
;
; ******************************************************************************

con_confirm:

        lda     #MENU_ROW
        sta     YC
        lda     #CONF_COL
        sta     XC
        lda     #TXT_WHITE
        sta     text_attr
        ldx     #x_conf - con_xstr
        jmp     con_putx

; ******************************************************************************
;
;       Name: con_act
;       Type: Subroutine
;   Category: Contracts
;    Summary: Accept the offer on the board's row X, or abandon the contract in
;             hand if that is the row; then the board again, and its bar
;
; ******************************************************************************

con_act:

        jsr     con_rowslot        ; The offer on the row, or the contract in
        cpx     #CON_MAX           ; hand
        bne     @take

        jsr     con_abandon        ; Abandon it
        bra     @board

@take:

        jsr     con_accept         ; Or accept the offer (which checks again
                                   ; that it can be taken)

@board:

        jsr     con_reboard        ; The board again: the contract in hand on
                                   ; its first row

        lda     con_rows           ; And the bar on the first row, returning
        beq     @empty             ; from the subroutine using the bracket's
        jsr     bank_call          ; return to our caller (or, with no rows
        .word   mkt_board_on       ; left, on the empty board's Return)
        .byte   BANK_DOCKED

@empty:

        jsr     bank_call
        .word   mkt_board_empty
        .byte   BANK_DOCKED

; ******************************************************************************
;
;       Name: con_rowslot
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set X to the offer on the board's row X, or CON_MAX for the
;             contract in hand, which is the first row if there is one
;
; ******************************************************************************

con_rowslot:

        lda     con_slot+SL_TYPE   ; No contract in hand: the row is the offer
        beq     @issuer
        txa                        ; The first row is the contract in hand
        beq     @hand
        dex                        ; The rest are the offers
        bra     @issuer

@hand:

        jsr     con_unpack         ; The contract in hand, unpacked into the
        ldx     #CON_MAX           ; spare entry, in the voice of the government
        lda     con_slot+SL_GOV    ; we took it from
        sta     con_igov
        rts

@issuer:

        lda     gov                ; An offer, in the voice of this station's
        and     #7                 ; government
        sta     con_igov
        rts

; ******************************************************************************
;
;       Name: con_fact
;       Type: Subroutine
;   Category: Contracts
;    Summary: Start a fact on the detail screen's next row: its label, then
;             a space, in the body colour, for the value
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The label's offset from con_dstr
;
; ******************************************************************************

con_factx:

        sec                        ; The label is in con_xstr: C set
        bra     con_fact1

con_fact:

        clc                        ; The label is in con_dstr: C clear

con_fact1:

        php
        lda     con_frow           ; The next row
        sta     YC
        inc     con_frow

        lda     #LABEL_COL         ; The label, in the label colour (its colon
        sta     XC                 ; would make it so anyway), from its table
        lda     #TXT_LTCYAN
        sta     text_attr
        plp
        bcs     :+
        jsr     con_putd
        bra     :++

:

        jsr     con_putx

:

        lda     #TXT_WHITE         ; The value, a space after the colon, in the
        sta     text_attr          ; body colour
        lda     #' '
        jmp     CHPR               ; Returning from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: con_tsuf
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print the state of the contract in hand's target: ", at large",
;             or ", destroyed"
;
; ******************************************************************************

con_tsuf:

        ldx     #d_large - con_nstr
        lda     con_slot+SL_PROG
        beq     :+
        ldx     #d_dead - con_nstr

:

        jmp     con_putn           ; Returning from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: con_bseed
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set con_bs to the board's seed
;
; ------------------------------------------------------------------------------
;
; The checker's (tools/contracts_soup.py, Board): the current system's second
; seed word with the market's random byte in both bytes, and its third with
; the galaxy's number (1 to 8) in its low byte and the random byte in its
; high byte; all zero, which never moves, is $5A. The seed changes as the
; board does: with a jump out and back.
;
; ******************************************************************************

con_bseed:

        lda     QQ2+2              ; The second seed word, both bytes with the
        eor     QQ26               ; market's random byte (the generator's first
        sta     con_bs             ; draws barely feel its first byte, so the
        lda     QQ2+3              ; byte that changes between visits goes into
        eor     QQ26               ; three of the four)
        sta     con_bs+1

        lda     GCNT               ; The third, its low byte with the galaxy's
        inc     a                  ; number, 1 to 8, its high byte with the
        eor     QQ2+4              ; random byte again
        sta     con_bs+2
        lda     QQ2+5
        eor     QQ26
        sta     con_bs+3

        ora     con_bs             ; All zero never moves: $5A then, as the
        ora     con_bs+1           ; checker has it
        ora     con_bs+2
        bne     :+
        lda     #$5A
        sta     con_bs

:

        rts

; ******************************************************************************
;
;       Name: con_child
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set txt_g to offer X's generator seed: the board's seed's X + 1th
;             child
;
; ------------------------------------------------------------------------------
;
; The checker's: each contract's generator is the next child of the board's
; (four draws), in the order of the offers.
;
; ******************************************************************************

con_child:

        stx     con_di             ; The board's seed, and the children before
        ldy     #3                 ; this offer's drawn and dropped

:

        lda     con_bs,y
        sta     con_gs,y
        dey
        bpl     :-

@skip:

        lda     con_di
        beq     @take
        ldy     #4

:

        jsr     con_g
        dey
        bne     :-
        dec     con_di
        bra     @skip

@take:

        ldy     #0                 ; This offer's: four draws, kept (Y, as the
                                   ; generator uses X)

:

        jsr     con_g
        sta     txt_g,y
        iny
        cpy     #4
        bne     :-
        rts

; ******************************************************************************
;
;       Name: con_halves
;       Type: Subroutine
;   Category: Contracts
;    Summary: Draw offer X's one-in-twos from its generator seed txt_g
;
; ------------------------------------------------------------------------------
;
; The generator starts from the seed, and is left where the draws leave it,
; for the Words to come. The checker's order: for a plain job a turn, a twist
; and a tag; for classified work a twist (a removal has none), a sign-off,
; and a tag unless a sign-off. Bit 7 of con_hturn, con_htwist, con_htag and
; con_hsign is set for yes.
;
; ******************************************************************************

con_halves:

        ldy     #3                 ; The generator from the seed

:

        lda     txt_g,y
        sta     con_gs,y
        dey
        bpl     :-

        stz     con_hturn          ; A plain job: a turn, a twist and a tag
        stz     con_htwist
        stz     con_htag
        stz     con_hsign
        lda     of_type,x
        cmp     #CT_CLASSIFD
        beq     @cls
        jsr     con_gh
        ror     con_hturn
        jsr     con_gh
        ror     con_htwist
        jsr     con_gh
        ror     con_htag
        rts

@cls:

        lda     of_sub,x           ; Classified work: a twist (a removal has
        cmp     #SUB_REMOVAL       ; none), a sign-off, and if not a sign-off a
        beq     :+                 ; tag
        jsr     con_gh
        ror     con_htwist

:

        jsr     con_gh
        ror     con_hsign
        bmi     @done
        jsr     con_gh
        ror     con_htag

@done:

        rts

; ******************************************************************************
;
;       Name: con_lists
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set txt_l to the lists of offer X's seven parts, $FF for a part it
;             does not have
;
; ------------------------------------------------------------------------------
;
; The parts the job's type and its one-in-twos give (con_lparts), and for a
; destination that is an anarchy, the twist the Dangerous list's, every time
; (the danger raises the pay too, in con_make). A removal, which has no twist
; of its own, gains one there too.
;
; ******************************************************************************

con_lists:

        phx                        ; The parts as the type and the one-in-twos
        jsr     con_lparts         ; give them
        plx

        lda     of_sys,x           ; The destination's government: an anarchy
        jsr     con_sysseed        ; (0, bits 3 to 5 of its seeds' s1_lo) has
        lda     con_w+2            ; the danger twist
        and     #%00111000
        bne     :+
        lda     #CTX_L_DANGER
        sta     txt_l+TP_TWIST

:

        rts

; ******************************************************************************
;
;       Name: con_lparts
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set txt_l to the lists of offer X's seven parts as its type and
;             its one-in-twos give them, $FF for a part it does not have
;
; ------------------------------------------------------------------------------
;
; From its type and subtype, the issuing government (con_igov) and its
; one-in-twos (con_halves): a plain job's headline, opening (with its turn),
; core (with its twist) and closing (with its tag); classified work's
; headline, core (with its twist) and closing (a sign-off, or the
; government's with its tag), a removal's headline the government's
; euphemism and its core the government's wet work.
;
; ******************************************************************************

con_lparts:

        lda     #$FF               ; No parts yet
        ldy     #6

:

        sta     txt_l,y
        dey
        bpl     :-

        lda     of_type,x          ; Classified work: jump to @cls
        cmp     #CT_CLASSIFD
        beq     @cls

        clc                        ; A plain job: its type's headline, core and
        adc     #CTX_L_HEAD - 1    ; twist (one time in two), each addition
        sta     txt_l+TP_HEAD      ; carrying on from the last
        adc     #CTX_L_CORE - CTX_L_HEAD
        sta     txt_l+TP_CORE
        adc     #CTX_L_TWIST - CTX_L_CORE
        bit     con_htwist
        bpl     :+
        sta     txt_l+TP_TWIST

:

        lda     con_igov           ; The government's opening, and its turn one
        clc                        ; time in two
        adc     #CTX_L_OPEN
        sta     txt_l+TP_OPEN
        adc     #CTX_L_OTURN - CTX_L_OPEN
        bit     con_hturn
        bpl     @close
        sta     txt_l+TP_TURN
        bra     @close

@cls:

        lda     of_sub,x           ; Classified work: a removal has the
        cmp     #SUB_REMOVAL       ; government's euphemism for its headline and
        bne     :+                 ; the government's wet work for its core
        lda     con_igov
        clc
        adc     #CTX_L_EUPH
        sta     txt_l+TP_HEAD
        adc     #CTX_L_WET - CTX_L_EUPH
        sta     txt_l+TP_CORE
        bra     @close

:

        clc                        ; Another subtype: its own core, twist (one
        adc     #CTX_L_CCORE       ; time in two) and headline, chained alike
        sta     txt_l+TP_CORE
        adc     #CTX_L_CTWIST - CTX_L_CCORE
        bit     con_htwist
        bpl     :+
        sta     txt_l+TP_TWIST

:

        adc     #CTX_L_CHEAD - CTX_L_CTWIST
        sta     txt_l+TP_HEAD

@close:

        bit     con_hsign          ; The closing: a sign-off, or the
        bpl     :+                 ; government's with its tag one time in two
        lda     #CTX_L_SIGN
        sta     txt_l+TP_CLOSE
        rts

:

        lda     con_igov
        clc
        adc     #CTX_L_CLOSE
        sta     txt_l+TP_CLOSE
        adc     #CTX_L_CTAG - CTX_L_CLOSE
        bit     con_htag
        bpl     :+
        sta     txt_l+TP_TAG

:

        rts

; ******************************************************************************
;
;       Name: con_deal
;       Type: Subroutine
;   Category: Contracts
;    Summary: A = the variant that deal Y of list A gets on this board
;
; ------------------------------------------------------------------------------
;
; The checker's deck: the list's variants in order, shuffled once
; (Fisher-Yates, from the top, each swapped with one of itself and those
; below) by a generator seeded from the board's seed with the list's number
; in its first and third bytes, and dealt in order, round again when they run
; out: so no variant repeats on a board until its list does. Any deck can be
; made again on its own, so none is kept: a deal shuffles the list into
; con_deck and takes its entry.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The list
;
;   Y                   The deals of the list before this one, on this board
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The variant (0 for an empty list)
;
; ******************************************************************************

con_deal:

        sty     con_dc             ; The deal's number, and the list's count and
        jsr     con_lset           ; array; an empty list is variant 0, jump to
        lda     con_cnt            ; @done
        beq     @done

        ldx     #3                 ; The deck's generator: the board's seed with
                                   ; the list's number in its first and third
                                   ; bytes (all zero, which never moves, is $5A)

:

        lda     con_bs,x
        sta     con_gs,x
        dex
        bpl     :-

        lda     con_lid
        eor     con_gs
        sta     con_gs
        lda     con_lid
        eor     con_gs+2
        sta     con_gs+2
        ora     con_gs
        ora     con_gs+1
        ora     con_gs+3
        bne     :+
        lda     #$5A
        sta     con_gs

:

        ldx     con_cnt            ; The deck in order

:

        dex
        txa
        sta     con_deck,x
        bne     :-

        ldx     con_cnt            ; Shuffled: from the top, each entry swapped
        dex                        ; with one of itself and those below

@shuffle:

        beq     @pick
        stx     con_di
        txa
        inc     a
        jsr     con_gp
        ldx     con_di
        tay
        lda     con_deck,x
        pha
        lda     con_deck,y
        sta     con_deck,x
        pla
        sta     con_deck,y
        dex
        bra     @shuffle

@pick:

        lda     con_dc             ; The deal: the entry at the deal's number
        ldx     con_cnt            ; mod the count
        jsr     con_mod
        tax
        lda     con_deck,x

@done:

        rts

; ******************************************************************************
;
;       Name: con_textrec
;       Type: Subroutine
;   Category: Contracts
;    Summary: Make the text record of the contract in g_slot: txt_l its parts'
;             lists, txt_v their variants, txt_g its generator seed, txt_sys
;             its issuing system
;
; ------------------------------------------------------------------------------
;
; For an offer, the checker's way: the board's seed (con_bseed), the offer's
; generator its child in turn (con_child), its one-in-twos (con_halves) and
; so its parts' lists (con_lists); then each list's deal is the count of the
; earlier offers that use it (their lists from their own generators), and
; con_deal gives the variant. The generator is left where the one-in-twos
; left it, for the Words as the request is said. The issuing system is this
; one ($FF).
;
; ------------------------------------------------------------------------------
;
; For the contract in hand, the record comes from the slot (con_rec), where
; con_accept put it, with the one-in-twos drawn again from its seed for the
; lists.
;
; ******************************************************************************

con_textrec:

        lda     g_slot             ; An offer: jump to @offer
        cmp     #CON_MAX
        bne     @offer

        ldx     #TXT_LEN - 1       ; The contract in hand: the record from the
                                   ; slot

:

        lda     con_rec,x
        sta     txt_v,x
        dex
        bpl     :-

        ldx     #CON_MAX           ; Its one-in-twos again from its seed, and
        jsr     con_halves         ; its parts' lists, returning from the
        ldx     #CON_MAX           ; subroutine using a tail call
        jmp     con_lists

@offer:

        jsr     con_bseed          ; The board's seed, the offer's generator,
        ldx     g_slot             ; its one-in-twos and its parts' lists
        jsr     con_child
        ldx     g_slot
        jsr     con_halves
        ldx     g_slot
        jsr     con_lists

        ldx     #6                 ; Keep the lists, with no deals of them yet,
                                   ; and the generator where the one-in-twos
                                   ; left it

:

        lda     txt_l,x
        sta     txt_s,x
        stz     txt_c,x
        dex
        bpl     :-

        ldx     #3

:

        lda     con_gs,x
        sta     con_gk,x
        dex
        bpl     :-

        stz     txt_j              ; Count the deals of those lists before this
                                   ; offer: each earlier offer's lists, from its
                                   ; own generator

@earlier:

        lda     txt_j
        cmp     g_slot
        bcs     @deals
        tax
        jsr     con_child
        ldx     txt_j
        jsr     con_halves
        ldx     txt_j
        jsr     con_lists
        ldy     #6

@list:

        lda     txt_l,y
        cmp     #$FF
        beq     @nolist
        ldx     #6

@match:

        cmp     txt_s,x
        bne     :+
        inc     txt_c,x

:

        dex
        bpl     @match

@nolist:

        dey
        bpl     @list
        inc     txt_j
        bra     @earlier

@deals:

        ldx     #6                 ; The lists back, and each part's variant
                                   ; dealt (0 for a part it does not have)

@deal:

        lda     txt_s,x
        sta     txt_l,x
        cmp     #$FF
        beq     @none
        ldy     txt_c,x
        phx
        jsr     con_deal
        plx
        sta     txt_v,x
        bra     @next

@none:

        stz     txt_v,x

@next:

        dex
        bpl     @deal

        ldx     #3                 ; The generator back where the one-in-twos
                                   ; left it, for the Words to come

:

        lda     con_gk,x
        sta     con_gs,x
        dex
        bpl     :-

        lda     #$FF               ; The issuing station is this one
        sta     txt_sys
        rts

; ******************************************************************************
;
;       Name: con_homen
;       Type: Subroutine
;   Category: Contracts
;    Summary: A = the number of the current system in this galaxy
;
; ------------------------------------------------------------------------------
;
; From the route bank, which looked it up for the board's search (request 6)
; and keeps it (r_src): its request 8. For the record of a contract accepted,
; so <here> is this station wherever the contract is read.
;
; ******************************************************************************

con_homen:

        lda     #8                 ; The route bank found it for its search from
        jmp     route_call         ; here (request 6, at the board's dial): its
                                   ; request 8 gives it back, returning from the
                                   ; subroutine using a tail call

; ******************************************************************************
;
;       Name: con_compose
;       Type: Subroutine
;   Category: Contracts
;    Summary: Compose the request of the offer in g_slot into the request
;             buffer, in the strings bank, and set its pager to its start
;
; ------------------------------------------------------------------------------
;
; The request is its text record's parts after the headline (con_textrec:
; the opening and its turn, the core and its twist, the closing and its tag,
; those it has), each the variant dealt, with a space between them, and
; their Words, articles and coined words drawn from the record's generator
; as they are met. The same contract reads the same wherever it is opened:
; an offer's record is made again from the board, the contract in hand's
; is in the slot.
;
; ******************************************************************************

con_compose:

        jsr     con_cstart         ; An empty request, and the record: the
                                   ; parts' lists and variants, and the
                                   ; generator where its one-in-twos left it

        stz     txt_j              ; The parts after the headline, those it has:
        ldx     #TP_OPEN           ; a paragraph's end (CON_PARA) before the
                                   ; core and the closing, a space before a
                                   ; turn, a twist or a tag

@part:

        lda     txt_l,x
        cmp     #$FF
        beq     @next
        ldy     txt_j
        beq     :+
        lda     #CON_PARA
        cpx     #TP_CORE
        beq     @mark
        cpx     #TP_CLOSE
        beq     @mark
        lda     #' '

@mark:

        phx
        jsr     con_app
        plx

:

        inc     txt_j
        ldy     txt_v,x
        lda     txt_l,x
        phx
        jsr     con_sayv
        plx

@next:

        inx
        cpx     #7
        bne     @part

                                   ; Fall through into con_cend to end it

con_cend:

        jsr     con_asettle        ; An article whose word ran to the end is
                                   ; settled

        stz     con_cap            ; Printing goes to the screen again

        lda     con_farw_st+1      ; The request's length, for the pager: its
        sta     j_rem              ; end from CON_FBUF (whose low byte is 0)
        lda     con_farw_st+2
        sec
        sbc     #>CON_FBUF
        sta     j_rem+1

        lda     #TXT_GREEN         ; Its first page starts in the body's colour
        sta     j_attr
        rts

; ******************************************************************************
;
;       Name: con_cstart
;       Type: Subroutine
;   Category: Contracts
;    Summary: Start composing into the request buffer: empty, the pager at its
;             start, and the text record of the contract in g_slot made
;
; ------------------------------------------------------------------------------
;
; For the request (con_compose) and the last word on a job complete
; (con_final), which end with con_cend.
;
; ******************************************************************************

con_cstart:

        lda     #<CON_FBUF         ; An empty request at CON_FBUF (con_farw),
        sta     con_farw_st+1      ; and its pager at its start (con_farr,
        sta     con_farr_ld+1      ; con_just)
        lda     #>CON_FBUF
        sta     con_farw_st+2
        sta     con_farr_ld+2

        lda     #%10000000         ; Everything printed from here on goes into
        sta     con_cap            ; it, at the start of a sentence, with no
        sta     con_sent           ; article waiting
        stz     con_apos+1

        jmp     con_textrec        ; The record: the parts' lists and variants,
                                   ; and the generator where its one-in-twos
                                   ; left it, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: con_wsay
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print (or compose) one of the five options of the Words table
;             whose list is A
;
; ------------------------------------------------------------------------------
;
; The goat soup's way: the option is the generator's number against the
; thresholds $33, $66, $99 and $CC (con_g5), as the planet descriptions pick
; theirs. An option can hold Words of its own (at most four deep).
;
; ******************************************************************************

con_wsay:

        jsr     con_lset           ; The table's five options
        jsr     con_g5             ; One of them, by the goat soup thresholds
        jsr     con_lget           ; Its far pointer, and con_farb pointed at it
        bra     con_sayp           ; Print it

; ******************************************************************************
;
;       Name: con_sayv
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print (or compose) variant Y of list A
;
; ------------------------------------------------------------------------------
;
; The lists are the text banks' (tools/contracts_text.py): the governments'
; openings, opening turns, closings, closing tags, euphemisms and wet work,
; the types' headlines, cores and twists, the classified jobs' headlines,
; cores and twists, the sign-offs and the Words tables, CTX_L_* numbering
; them. The variant is the one the text record dealt (con_textrec).
;
; ******************************************************************************

con_sayv:

        phy                        ; The list's count and array, and the
        jsr     con_lset           ; variant's far pointer, with con_farb
        pla                        ; pointed at it
        jsr     con_lget

con_sayp:

        lda     con_farb_ld+2      ; Print it from the text bank, from its start
        ldy     con_farb_ld+1
        ldx     #%10000000
        stx     con_far
        ldx     #0
        jmp     con_putq

; ******************************************************************************
;
;       Name: con_lset
;       Type: Subroutine
;   Category: Contracts
;    Summary: Point con_farb at list A: its count in con_cnt, its array in
;             con_ptr(1 0)
;
; ------------------------------------------------------------------------------
;
; A list is three bytes at the start of the first text bank, 3 * its number in
; (a 16-bit offset: there are more than 127 lists, so the doubling can carry
; too): its count, and the far pointer to its array of far pointers, one a
; variant.
;
; ******************************************************************************

con_lset:

        sta     con_lid            ; The list's three bytes, at 3 * its number
        ldx     #0                 ; in the first text bank, which can pass 255:
        asl     a                  ; the doubling's carry, then the addition's,
        bcc     :+                 ; into X
        inx
        clc

:

        adc     con_lid
        bcc     :+
        inx

:

        jsr     con_fset

        ldx     #0                 ; Its count, and its array's far pointer
        jsr     con_farb
        sta     con_cnt
        ldx     #1
        jsr     con_farb
        sta     con_ptr
        ldx     #2
        jsr     con_farb
        sta     con_ptr+1
        rts

; ******************************************************************************
;
;       Name: con_lget
;       Type: Subroutine
;   Category: Contracts
;    Summary: Point con_farb at variant A of the list con_lset set
;
; ******************************************************************************

con_lget:

        asl     a                  ; Its entry in the array, two bytes a variant
        clc                        ; (an array does not cross a bank)
        adc     con_ptr
        pha
        lda     con_ptr+1
        adc     #0
        tax
        pla
        jsr     con_fset

                                   ; Fall through into con_fget to read the
                                   ; variant's far pointer, and point con_farb
                                   ; at it

; ******************************************************************************
;
;       Name: con_fget
;       Type: Subroutine
;   Category: Contracts
;    Summary: Read the far pointer that con_farb points at, and point con_farb
;             at where it points
;
; ******************************************************************************

con_fget:

        ldx     #1                 ; The high byte, then the low byte
        jsr     con_farb
        sta     con_ptr+1
        ldx     #0
        jsr     con_farb
        ldx     con_ptr+1

                                   ; Fall through into con_fset to point
                                   ; con_farb there

; ******************************************************************************
;
;       Name: con_fset
;       Type: Subroutine
;   Category: Contracts
;    Summary: Point con_farb at the far pointer (X A), X the high byte
;
; ------------------------------------------------------------------------------
;
; A far pointer is a bank's offset in its low 13 bits and, in its top three,
; the bank less BANK_CONTEXT.
;
; ******************************************************************************

con_fset:

        sta     con_farb_ld+1      ; The address: the offset, from $A000
        txa
        and     #%00011111
        ora     #$A0
        sta     con_farb_ld+2

        txa                        ; The bank: the top three bits, from
        lsr     a                  ; BANK_CONTEXT
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        clc
        adc     #BANK_CONTEXT
        sta     con_farb_bk+1
        rts

; ******************************************************************************
;
;       Name: con_phrase
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print (or compose) phrase con_pn(1 0)
;
; ------------------------------------------------------------------------------
;
; The phrases' far pointers are a table in the first text bank, at CTX_PHR,
; two bytes a phrase. A phrase is plain characters.
;
; ******************************************************************************

con_phrase:

        lda     con_pn             ; con_pn = CTX_PHR + 2 * the phrase's number,
        asl     a                  ; its entry's offset in the first text bank
        sta     con_pn
        rol     con_pn+1
        clc
        lda     con_pn
        adc     #<CTX_PHR
        pha
        lda     con_pn+1
        adc     #>CTX_PHR
        tax
        pla
        jsr     con_fset           ; Point con_farb at the entry, then at the
                                   ; phrase

        jsr     con_fget

        lda     con_farb_ld+2      ; And print it, from the text bank, from its
        ldy     con_farb_ld+1      ; start
        ldx     #%10000000
        stx     con_far
        ldx     #0
        jmp     con_putq

; ******************************************************************************
;
;       Name: con_sp
;       Type: Subroutine
;   Category: Contracts
;    Summary: Add a space to the request
;
; ******************************************************************************

con_sp:

        lda     #' '
        jmp     con_app

; ******************************************************************************
;
;       Name: con_just
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print a page of the request justified, from row YC to the row
;             above the menu
;
; ------------------------------------------------------------------------------
;
; The way the system description is printed (DASC's justified mode, which
; cannot take a request: see con_fld): the words that fit in JUST_W columns
; make a line, and the columns left over are shared out between its spaces,
; one more to the first ones when they do not share evenly. The last line is
; left as it is. A word longer than a line (there are none) would be broken.
;
; ------------------------------------------------------------------------------
;
; The request is in the strings bank, read through con_farr, whose address
; is the start of what is still to print: a line's characters are offsets
; from it, and when the line is printed the address moves past it and j_rem
; (the characters still to print) comes down by it. A page ends when the row
; above the menu is done and there is more to print: con_detail shows
; "...more", waits for a key, and calls again for the next page. A colour
; code (a byte below the space) takes no column, and is the colour of the
; text that follows: a name is in white (con_fld). A paragraph's end
; (CON_PARA, between the opening, the core and the closing) ends the line as
; it is and leaves a row.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Clear if the request is all printed, set if there is
;                       more for another page
;
; ******************************************************************************

con_just:

@line:

        ldx     #0                 ; Skip the spaces at the start of a line, and
                                   ; if that is the end of the request, jump to
                                   ; @done

@skip:

        lda     j_rem+1
        bne     :+
        cpx     j_rem
        bcs     @done

:

        jsr     con_farr
        cmp     #' '
        bne     @start
        inx
        bra     @skip

@done:

        clc                        ; All printed
        rts

@more:

        sec                        ; More for another page
        rts

@start:

        lda     YC                 ; If the page is full (the row above the menu
        cmp     #CON_LAST_ROW + 1  ; is done), jump to @more: the rest on the
        bcs     @more              ; next page

        stx     j_pos              ; The line starts here, in the first column
        lda     #LABEL_COL
        sta     XC

        stz     j_gaps             ; Count the line's columns in j_gaps, to
        stz     j_brk              ; JUST_W, and keep the last space met in
                                   ; j_brk (0 for none: the line starts with a
                                   ; character)

@scan:

        lda     j_rem+1            ; At the end of the request the rest fits:
        bne     :+                 ; jump to @last to print it as it is
        cpx     j_rem
        bcs     @last

:

        jsr     con_farr           ; A paragraph's end: jump to @para; a colour
        cmp     #CON_PARA          ; code takes no column: jump to @code; a
        beq     @para              ; space is where the line could end; a space
        cmp     #' '               ; or a character is a column, and if the line
        bcc     @code              ; is not full yet, scan on
        bne     :+
        stx     j_brk

:

        inc     j_gaps
        inx
        lda     j_gaps
        cmp     #JUST_W
        bcc     @scan
        bra     @peek

@code:

        inx
        bra     @scan

@peek:

        lda     j_rem+1            ; The line is full: if that is the end of the
        bne     :+                 ; request, the rest fits exactly, jump to
        cpx     j_rem              ; @last
        bcs     @last

:

        jsr     con_farr           ; A paragraph's end after it ends the line
        cmp     #CON_PARA          ; exactly full, jump to @brk (the mark then
        beq     @brk               ; starts the next line, and leaves its row);
        cmp     #' '               ; a colour code after it goes on this line; a
        bcs     :+                 ; space after it ends the line exactly full,
        inx                        ; jump to @brk; else the line ends at its
        bra     @peek              ; last space, if it has one, or a word longer
                                   ; than a line is broken here

:

        beq     @brk
        lda     j_brk
        beq     @broken
        tax

@brk:

        stx     j_end              ; The line is j_pos to j_end: print it
        jsr     con_jline          ; justified
        bra     @next

@broken:

        stx     j_end              ; The broken word, as it is
        jsr     con_pline
        bra     @next

@para:

        stx     j_end              ; A paragraph's last line, as it is, then the
        jsr     con_pline          ; mark stepped over and a row left
        inc     j_end
        inc     YC
        bra     @next

@last:

        lda     j_rem              ; The last line, as it is
        sta     j_end
        jsr     con_pline

@next:

        inc     YC                 ; The next row, from where this line ended:
        lda     j_end              ; the address past the line, and the
        clc                        ; characters still to print down by it
        adc     con_farr_ld+1
        sta     con_farr_ld+1
        bcc     :+
        inc     con_farr_ld+2

:

        lda     j_rem
        sec
        sbc     j_end
        sta     j_rem
        bcs     :+
        dec     j_rem+1

:

        jmp     @line

; ******************************************************************************
;
;       Name: con_jline
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print the request from j_pos to j_end, justified to JUST_W
;
; ******************************************************************************

con_jline:

        stz     j_gaps             ; Count its spaces, and its columns (a colour
        stz     j_cols             ; code has none)
        ldx     j_pos

@cnt:

        jsr     con_farr
        cmp     #' '
        bcc     :++
        bne     :+
        inc     j_gaps

:

        inc     j_cols

:

        inx
        cpx     j_end
        bne     @cnt

        lda     j_gaps             ; One word: print it as it is, returning from
        beq     con_pline          ; the subroutine using a tail call

        lda     #JUST_W            ; A = the columns left over: JUST_W - the
        sec                        ; columns
        sbc     j_cols

        stz     j_q                ; j_q = those / the spaces, j_r = what is
                                   ; left over

@div:

        cmp     j_gaps
        bcc     :+
        sbc     j_gaps
        inc     j_q
        bra     @div

:

        sta     j_r

        ldx     j_pos              ; Print it: each space as 1 + j_q spaces, and
                                   ; one more for the first j_r of them; a
                                   ; colour code as the colour of what follows

@ch:

        jsr     con_farr
        cmp     #' '
        bcc     @col
        bne     @put
        lda     j_q
        inc     a
        ldy     j_r
        beq     :+
        dec     j_r
        inc     a

:

        sta     j_n
        phx

@spc:

        lda     #' '
        jsr     CHPR
        dec     j_n
        bne     @spc
        plx
        bra     @nx

@col:

        cmp     #CON_COLMAX        ; A colour sets the colour; another code (an
        bcs     @nx                ; article's marker) is nothing
        sta     text_attr
        bra     @nx

@put:

        phx
        jsr     CHPR
        plx

@nx:

        inx
        cpx     j_end
        bne     @ch
        rts

; ******************************************************************************
;
;       Name: con_pline
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print the request from j_pos to j_end, as it is
;
; ******************************************************************************

con_pline:

        ldx     j_pos

@ch:

        cpx     j_end
        beq     @done

        jsr     con_farr           ; A colour code is the colour of what
        cmp     #' '               ; follows; another code is nothing
        bcs     :+
        cmp     #CON_COLMAX
        bcs     @nx
        sta     text_attr
        bra     @nx

:

        phx
        jsr     CHPR
        plx

@nx:

        inx
        bra     @ch

@done:

        rts

; ******************************************************************************
;
;       Name: con_num2
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print A in two columns, right-aligned, in the number colour
;
; ------------------------------------------------------------------------------
;
; For the detail screen's jumps.
;
; ******************************************************************************

con_num2:

        sta     K+3
        stz     K
        stz     K+1
        stz     K+2
        lda     #2
        sta     U
        clc
        jmp     BPRNT

; ******************************************************************************
;
;       Name: con_num
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print A (con_num), or K(0 1 2 3) up to 65535 (con_numk), in as
;             few digits as it needs, in the number colour
;
; ******************************************************************************

con_num:

        sta     K+3                ; K(0 1 2 3) = A, and fall through into
        stz     K                  ; con_numk
        stz     K+1
        stz     K+2

con_numk:

        jsr     con_digits         ; U = the digits K needs, and print it with
        clc                        ; no decimal point
        jmp     BPRNT

; ******************************************************************************
;
;       Name: con_numt
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print K(0 1 2 3), a number of tenths, with its decimal point, in
;             as few characters as it needs
;
; ******************************************************************************

con_numt:

        jsr     con_digits         ; U = the digits, at least two (0.5), and one
        lda     U                  ; more for the point, as BPRNT's width counts
        cmp     #2                 ; it
        bcs     :+
        lda     #2

:

        inc     a
        sta     U
        sec
        jmp     BPRNT

; ******************************************************************************
;
;       Name: con_digits
;       Type: Subroutine
;   Category: Contracts
;    Summary: Set U to the decimal digits of the 24-bit number in K+1 (high),
;             K+2 and K+3 (low), 1 to 8
;
; ******************************************************************************

con_digits:

        ldx     #1                 ; One digit, and one more for every power of
        ldy     #0                 ; ten the number reaches

@pow:

        lda     K+3                ; The number (24 bits, K+1 the top) less the
        cmp     con_pow_lo,y       ; power: if it borrows, the number is below
        lda     K+2                ; it
        sbc     con_pow_hi,y
        lda     K+1
        sbc     con_pow_up,y
        bcc     @done
        inx
        iny
        cpy     #7
        bne     @pow

@done:

        stx     U
        rts

con_pow_lo:

        .byte   <10, <100, <1000, <10000, <100000, <1000000, <10000000

con_pow_hi:

        .byte   >10, >100, >1000, >10000, >100000, >1000000, >10000000

con_pow_up:

        .byte   ^10, ^100, ^1000, ^10000, ^100000, ^1000000, ^10000000

; ******************************************************************************
;
;       Name: con_dname
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print the destination's name of the offer in g_slot
;
; ------------------------------------------------------------------------------
;
; The offer's six bytes of of_seed, at slot * 6, are the destination's seeds.
;
; ******************************************************************************

con_dname:

        ldx     g_slot             ; Its seeds from its number (con_sysseed),
        lda     of_sys,x           ; into con_nm
        jsr     con_sysseed
        ldx     #5

:

        lda     con_w,x
        sta     con_nm,x
        dex
        bpl     :-

        jmp     con_name           ; Print it, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: con_person
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print a made-up name from the generator, the way a system's name
;             is made
;
; ------------------------------------------------------------------------------
;
; Six bytes from con_rnd stand in for a system's seeds, and con_name prints the
; name that they would give a system. Elite Legend's names are made the same
; way, from the same two-letter tokens.
;
; ******************************************************************************

con_person:

        ldx     #0

:

        phx
        jsr     con_rnd
        plx
        sta     con_nm,x
        inx
        cpx     #6
        bne     :-

                                   ; Fall through into con_name to print it

; ******************************************************************************
;
;       Name: con_name
;       Type: Subroutine
;   Category: Contracts
;    Summary: Print the name that the seeds in con_nm give a system
;
; ------------------------------------------------------------------------------
;
; cpl prints the name of the system whose seeds are in QQ15, which are the
; selected system's, so we put ours there and theirs back after, as the route
; bank's name does.
;
; ******************************************************************************

con_name:

        ldx     #5                 ; Swap con_nm with QQ15, so QQ15 has ours and
                                   ; con_nm has the selected system's

:

        lda     QQ15,x
        ldy     con_nm,x
        sta     con_nm,x
        sty     QQ15,x
        dex
        bpl     :-

        lda     con_case           ; In the case asked for: Sentence Case with
        sta     QQ17               ; the next letter in capitals, or capitals
                                   ; for an in-flight message (con_mess)

        jsr     cpl                ; Print the name

        ldx     #5                 ; Swap them back, so QQ15 is the selected
                                   ; system's again

:

        lda     QQ15,x
        ldy     con_nm,x
        sta     con_nm,x
        sty     QQ15,x
        dex
        bpl     :-

        rts

; ******************************************************************************
;
;       Name: con_range
;       Type: Variable
;   Category: Contracts
;    Summary: The most jumps that a category's tier can see
;
; ******************************************************************************

con_range:

        .byte   2, 4, 6, 12        ; Tiers 0 to 3: short hops at first, a dozen
                                   ; jumps at the top, as the whole galaxy would
                                   ; allow a 19-jump trek of weeks

; ******************************************************************************
;
;       Name: con_legal
;       Type: Variable
;   Category: Contracts
;    Summary: The market's items that freight can be: sold by the tonne, and
;             legal
;
; ******************************************************************************

con_legal:

        .byte   0, 1, 2, 4, 5, 7, 8, 9, 11, 12
                                   ; Food, textiles, radioactives, liquor,
                                   ; luxuries, computers, machinery, alloys,
                                   ; furs, minerals

CON_NLEGAL  = * - con_legal

; ******************************************************************************
;
;       Name: con_salt
;       Type: Variable
;   Category: Contracts
;    Summary: The categories' salts, which keep each category's walk its own
;
; ******************************************************************************

con_salt:

        .byte   SALT_COUR, SALT_BOUN, SALT_COV

; ******************************************************************************
;
;       Name: con_pool
;       Type: Variable
;   Category: Contracts
;    Summary: The contract types that each category offers, and the tier each
;             needs
;
; ------------------------------------------------------------------------------
;
; The table of tiers: entry (0), mid (1) and top (2). Each entry is a type in
; bits 0 to 3 and, for a classified contract, its subtype in bits 4 to 6. Each
; category's list ends with a zero, and con_pools has where each starts.
; con_ptier has each entry's tier, in step.
;
; ******************************************************************************

con_pool:

con_pool_c:                        ; Courier

        .byte   CT_FREIGHT, CT_COURIER, CT_PASSNGR, CT_SURVEY
        .byte   CT_EXPRESS, CT_SUPPLY, CT_SALVAGE
        .byte   CT_DIPLOMAT, CT_VIP
        .byte   0

con_pool_b:                        ; Bounty Hunter

        .byte   CT_PATROL
        .byte   CT_BOUNTY
        .byte   0

con_pool_v:                        ; Covert: smuggling is its way in

        .byte   CT_CONTRBND, CT_CLASSIFD + SUB_COVERT * 16
        .byte   CT_FUGITIVE, CT_CLASSIFD + SUB_RECOVER * 16
        .byte   CT_CLASSIFD + SUB_EXTRACT * 16
        .byte   CT_CLASSIFD + SUB_REMOVAL * 16
        .byte   CT_CLASSIFD + SUB_INTCPT * 16
        .byte   0

con_ptier:

        .byte   0, 0, 0, 0, 1, 1, 1, 2, 2, 0
        .byte   0, 1, 0
        .byte   0, 0, 1, 1, 1, 2, 2, 0

.assert * - con_ptier = con_ptier - con_pool, error, "con_ptier"

con_pools:

        .byte   con_pool_c - con_pool
        .byte   con_pool_b - con_pool
        .byte   con_pool_v - con_pool

con_plegal:                        ; Each category's type when an illegal one
                                   ; has no legality to be had

        .byte   CT_COURIER, CT_PATROL, CT_CLASSIFD

; ******************************************************************************
;
;       Name: con_det
;       Type: Variable
;   Category: Contracts
;    Summary: The contract types' details, pay and time
;
; ------------------------------------------------------------------------------
;
; One byte for each type in each table, from CT_FREIGHT on. SUPPLY's pay for
; each tonne is not here: con_make pays the goods' price at the station and a
; quarter again, as we buy them, since a flat rate would lose money on the
; dearer goods.
;
; ******************************************************************************

con_det:                           ; The type's detail: DET_GOODS, DET_SALV,
                                   ; DET_ILLEG, DET_COUNT, or 0 for none

        .byte   DET_GOODS, 0, 0, DET_GOODS, 0, 0, DET_GOODS
        .byte   DET_SALV, DET_COUNT, DET_COUNT, 0, DET_ILLEG, 0, 0

con_scale:                         ; The route's pay, in quarters: a package
                                   ; pays three, a VIP or a fugitive twice,
                                   ; classified work one and a quarter times
                                   ; (and a removal or interception one and a
                                   ; half)

        .byte   4, 3, 5, 6, 6, 8, 4
        .byte   4, 4, 4, 4, 4, 8, 5

con_per:                           ; The pay for each tonne, kill or hour;
                                   ; SUPPLY's is the goods' price, which
                                   ; con_make looks up

        .byte   5, 0, 0, 5, 0, 0, 0
        .byte   6, 24, 45, 0, 12, 0, 0

con_fix:                           ; A fixed sum, in tens of credits: a bounty's
                                   ; 150, a classified job's 60

        .byte   0, 0, 0, 0, 0, 0, 0
        .byte   0, 0, 0, 15, 0, 0, 6

con_jobh:                          ; The job's hours on the clock: 0 none, 1 the
                                   ; count (a kill or a survey's hour each),
                                   ; else that many (a supply run has few, as
                                   ; its goods are bought docked, where the
                                   ; clock stops)

        .byte   0, 0, 0, 0, 0, 0, 4
        .byte   12, 1, 1, 6, 0, 0, 6

con_salv:                          ; Salvage: minerals or alloys

        .byte   12, 9

con_illeg:                         ; Contraband: slaves, narcotics or firearms

        .byte   3, 6, 10


con_tlab:                          ; The contract types' labels, as offsets from
                                   ; con_strs, from CT_FREIGHT on

        .byte   con_l_frt - con_strs, con_l_cou - con_strs
        .byte   con_l_pas - con_strs, con_l_exp - con_strs
        .byte   con_l_dip - con_strs, con_l_vip - con_strs
        .byte   con_l_sup - con_strs, con_l_sal - con_strs
        .byte   con_l_sur - con_strs, con_l_pat - con_strs
        .byte   con_l_bou - con_strs, con_l_con - con_strs
        .byte   con_l_fug - con_strs, con_l_cla - con_strs

con_track:                         ; The three tracks' names, as offsets from
                                   ; con_strs

        .byte   con_s_cour - con_strs
        .byte   con_s_boun - con_strs
        .byte   con_s_cov - con_strs



con_rsuf:                          ; The state of a recovery in hand, by
                                   ; SL_PROG, as offsets from con_nstr

        .byte   d_adrift - con_nstr, d_recov - con_nstr, d_dead - con_nstr

con_isuf:                          ; And of an interception in hand

        .byte   d_large - con_nstr, d_cadrift - con_nstr, d_recov - con_nstr
        .byte   d_dead - con_nstr



con_fl:                            ; Each type's own fact: its label, as an
                                   ; offset from con_dstr, from CT_FREIGHT on
                                   ; (classified work has its own, con_subn)

        .byte   d_cargo - con_dstr, d_cargo - con_dstr
        .byte   d_pass - con_dstr, d_cargo - con_dstr
        .byte   d_cargo - con_dstr, d_pass - con_dstr
        .byte   d_cargo - con_dstr, d_cargo - con_dstr
        .byte   d_survey - con_dstr, d_kills - con_dstr
        .byte   d_target - con_dstr, d_cargo - con_dstr
        .byte   d_pass - con_dstr, d_job - con_dstr

con_fv:                            ; And its value

        .byte   d_fcargo - con_dstr, d_pkg - con_dstr
        .byte   d_fname - con_dstr, d_fcargo - con_dstr
        .byte   d_pouch - con_dstr, d_fname - con_dstr
        .byte   d_fcargo - con_dstr, d_fcargo - con_dstr
        .byte   d_fsurv - con_dstr, d_fton - con_dstr
        .byte   d_fname - con_dstr, d_fcargo - con_dstr
        .byte   d_fname - con_dstr, d_fname - con_dstr

con_fcols:                         ; The fields' colours in a request (con_fld),
                                   ; F_TON to F_EST: a number in yellow, a name,
                                   ; the goods, the destination and an
                                   ; organisation in white (there is no field 4)

        .byte   TXT_YELLOW, TXT_WHITE, TXT_WHITE, 0
        .byte   TXT_WHITE, TXT_YELLOW, TXT_WHITE, TXT_YELLOW

con_slab:                          ; The classified subtypes' short names for
                                   ; the detail screen's title (nine characters
                                   ; at most, so the headline's 28 still fit),
                                   ; as offsets from con_nstr

        .byte   n_covert - con_nstr, n_recov - con_nstr, n_extr - con_nstr
        .byte   n_remov - con_nstr, n_intc - con_nstr

con_subn:                          ; The classified subtypes' names, as offsets
                                   ; from con_nstr

        .byte   d_sub0 - con_nstr, d_sub1 - con_nstr
        .byte   d_sub2 - con_nstr, d_sub3 - con_nstr
        .byte   d_sub4 - con_nstr


con_cls:                           ; The types' classes, from CT_FREIGHT on
                                   ; (classified work's are by subtype,
                                   ; con_scls)

        .byte   CL_CARGO, 0, CL_PASS, CL_CARGO, CL_CLEAN, CL_PASS, 0
        .byte   0, CL_FLY, CL_FLY, CL_FLY, CL_CARGO, CL_PASS, 0

con_scls:                          ; Covert, recovery, extraction, removal,
                                   ; interception

        .byte   0, CL_FLY, CL_PICK, CL_FLY, CL_FLY

con_whys:                          ; The reasons an offer cannot be taken, as
                                   ; offsets from con_xstr, from R_INHAND on

        .byte   x_w_hand - con_xstr, x_w_stand - con_xstr
        .byte   x_w_dirty - con_xstr, x_w_hold - con_xstr
        .byte   x_w_room - con_xstr

con_vtrk:                          ; The track whose standing each subtype's
                                   ; client looks at (con_vet): a courier's for
                                   ; a covert delivery, a recovery and an
                                   ; extraction, a bounty hunter's for a removal
                                   ; and an interception

        .byte   0, 0, 0, 1, 1

con_sfl:                           ; And a subtype's second fact, a person, by
                                   ; its label (0 for none): the extraction's
                                   ; passenger, the removal's target

        .byte   0, 0, d_pass - con_dstr, d_target - con_dstr, 0

; ******************************************************************************
;
;       Name: con_kind
;       Type: Variable
;   Category: Contracts
;    Summary: The kinds of company an organisation can be (F_ORG)
;
; ******************************************************************************

con_kinds:

        .byte   k_hold - con_kind, k_ind - con_kind, k_corp - con_kind
        .byte   k_dyn - con_kind, k_synd - con_kind, k_comb - con_kind

CON_NKIND   = * - con_kinds


con_xtrk:                          ; The tracks' names for the docking screen,
                                   ; as offsets from con_xstr

        .byte   x_t0 - con_xstr, x_t1 - con_xstr, x_t2 - con_xstr

; ******************************************************************************
;
;       Name: CTXHDR
;       Type: Variable
;   Category: Contracts
;    Summary: The load header of CONTEXT.BIN, the contracts' texts
;
; ******************************************************************************

.segment "CTXHDR"

        .word   $A000              ; The KERNAL loads the bank's body here

.segment "CTXBANK"

; ******************************************************************************
;
;       Name: CTXBANK
;       Type: Variable
;   Category: Contracts
;    Summary: The contracts' texts, encoded (tools/contracts_text.py)
;
; ------------------------------------------------------------------------------
;
; The goat soup texts (assets/contracts/texts.txt: sentences with five-way
; Words tables nested in them, as the planet descriptions), packed with their
; phrases into BANK_CONTEXT and the three banks after it (the fourth in
; CTX4BANK, below), the lists first, then the phrases' table, the lists' arrays
; and the strings. The make rule writes the include from
; tools/contracts_text.py, which checks the texts with tools/contracts_soup.py
; (the reference generator) as it goes. A text's bytes: 0 its end; 1 to 8 a
; field; 9 to 12 <a>, <here>, <hereian> and <coined>; 13 to 28 a Words table
; and 29 n table 16 + n; 30 n an extended phrase; 32 to 126 a character; 128 up
; a phrase.
;
; ******************************************************************************

.include "context_text.inc"

; ******************************************************************************
;
;       Name: CTX4BANK
;       Type: Variable
;   Category: Contracts
;    Summary: The contracts' texts' fourth bank
;
; ------------------------------------------------------------------------------
;
; The encoder lays out the four banks as one, but a segment cannot run past
; $FFFF, so the fourth bank is a segment of its own, which the link writes on
; after the first three (filled to their end) into CONTEXT.BIN.
;
; ******************************************************************************

.segment "CTX4BANK"

.include "context_text4.inc"

; ******************************************************************************
;
;       Name: CSTRHDR
;       Type: Variable
;   Category: Contracts
;    Summary: The load header of CONSTR.BIN, the contracts' strings
;
; ******************************************************************************

.segment "CSTRHDR"

        .word   $A000              ; The KERNAL loads the bank's body here

.segment "CSTRBANK"

; ******************************************************************************
;
;       Name: CSTRBANK
;       Type: Variable
;   Category: Contracts
;    Summary: The screens' fixed strings, in the strings bank
;
; ------------------------------------------------------------------------------
;
; The six tables that the putters print (con_puts to con_putx), the in-flight
; messages, the last words, the article exceptions and the company kinds live
; in a bank of their own (BANK_CONSTR, CONSTR.BIN), so the contracts bank has
; its room and the texts have all three of theirs. con_putf and the rest point
; con_farb at them. Their offsets (con_tlab, con_fl and the rest, in the
; contracts bank) are from their own labels, so they hold whichever bank the
; tables are in. The top kilobyte of the bank (CON_FBUF) is the request buffer,
; which the tables are asserted to stop short of.
;
; ******************************************************************************

; ******************************************************************************
;
;       Name: con_strs
;       Type: Variable
;   Category: Contracts
;    Summary: The board's strings, each ending with a zero byte
;
; ******************************************************************************

con_strs:

                                   ; The column headers, from column 0, over the
                                   ; row's columns: TYPE at TYPE_COL, SYSTEM at
                                   ; DEST_COL, EXPIRES (the time allowed)
                                   ; right-aligned over its "h" in column 27,
                                   ; and OFFER over its "Cr" in column 38

con_s_hdr:   .byte " TYPE     SYSTEM     EXPIRES      OFFER", 0

con_s_time:  .byte "Stardate ", 0

con_s_sd:    .byte "3120.1984.", 0

con_s_cour:  .byte "Courier ", 0

con_s_boun:  .byte "  Bounty ", 0

con_s_cov:   .byte "  Covert ", 0

con_s_none:  .byte "No contracts on offer.", 0

con_s_jump:  .byte " jump", 0

con_s_cr:    .byte "Cr", 0

con_s_na:    .byte "N/A", 0


                                   ; The types' labels, 8 characters at most

con_l_frt:   .byte "FREIGHT", 0

con_l_cou:   .byte "COURIER", 0

con_l_pas:   .byte "PASSNGR", 0

con_l_exp:   .byte "EXPRESS", 0

con_l_dip:   .byte "DIPLOMAT", 0

con_l_vip:   .byte "VIP", 0

con_l_sup:   .byte "SUPPLY", 0

con_l_sal:   .byte "SALVAGE", 0

con_l_sur:   .byte "SURVEY", 0

con_l_pat:   .byte "PATROL", 0

con_l_bou:   .byte "BOUNTY", 0

con_l_con:   .byte "CONTRBND", 0

con_l_fug:   .byte "FUGITIVE", 0

con_l_cla:   .byte "CLASSIFD", 0

.assert * - con_strs <= 256, error, "con_strs"

; ******************************************************************************
;
;       Name: con_tstr
;       Type: Variable
;   Category: Contracts
;    Summary: The inventory's words for the contract in hand, and a
;             client's terms
;
; ------------------------------------------------------------------------------
;
; The inventory's words, and the client's terms for classified work it will not
; give us (con_terms). The types' headlines are in the text banks' lists
; (tools/contracts_text.py).
;
; ******************************************************************************

con_tstr:

t_inv_c:     .byte " contract", 0

t_inv_p:     .byte "Hold used by ", F_NAME, 0

t_terms:     .byte "Client requests minimum", 0
                                   ; The client's terms, for classified work it
                                   ; will not give us (con_terms), the tier it
                                   ; wants as a digit

t_tstand:    .byte "standing ", '0' + CON_VTIER, 0

.assert * - con_tstr <= 256, error, "con_tstr"

; ******************************************************************************
;
;       Name: con_dstr
;       Type: Variable
;   Category: Contracts
;    Summary: The detail screen's words, and each type's fact
;
; ------------------------------------------------------------------------------
;
; The labels end with a colon, so the text layer colours them as labels, as it
; does the System Data screen's: the labels light cyan, the values white, the
; numbers yellow and the request in the description's green.
;
; ******************************************************************************

con_dstr:

d_to:        .byte "To:", 0

d_exp:       .byte "Expires:", 0

d_offer:     .byte "Offer:", 0

d_pays:      .byte "Pays:", 0

d_cargo:     .byte "Cargo:", 0

d_pass:      .byte "Passenger:", 0

d_target:    .byte "Target:", 0

d_kills:     .byte "Kills:", 0

d_survey:    .byte "Survey:", 0

d_job:       .byte "Job:", 0

d_status:    .byte "Status:", 0

d_illegs:    .byte ", illegal", 0

d_jump:      .byte " jump", 0

d_comma:     .byte ", ", 0

d_ly:        .byte "ly)", 0

d_paren:     .byte " (", 0

d_hours:     .byte " hours", 0

d_done:      .byte " done", 0

d_aboard:    .byte "Aboard:", 0

d_cr:        .byte " Cr", 0
d_more:      .byte "...more", 0

d_pkg:       .byte "Sealed package", 0

d_pouch:     .byte "Diplomatic pouch", 0

d_can:       .byte "Recovered canister", 0

d_fcargo:    .byte F_TON, "t ", F_GOODS, 0

d_fname:     .byte F_NAME, 0

d_fton:      .byte F_TON, 0

d_fsurv:     .byte F_TON, " hours", 0

d_node:      .byte " node", 0


.assert * - con_dstr <= 256, error, "con_dstr"

con_nstr:                          ; The classified jobs' names, which the
                                   ; detail screen tells, and the states of a
                                   ; job in hand

d_sub0:      .byte "Covert delivery", 0

d_sub1:      .byte "Recovery", 0

d_sub2:      .byte "Extraction", 0

d_sub3:      .byte "Removal", 0

d_sub4:      .byte "Interception", 0

n_covert:    .byte "COVERT", 0

n_recov:     .byte "RECOVERY", 0

n_extr:      .byte "EXTRACT", 0

n_remov:     .byte "REMOVAL", 0

n_intc:      .byte "INTERCEPT", 0

d_large:     .byte ", at large", 0

d_dead:      .byte ", destroyed", 0

d_adrift:    .byte ", adrift", 0

d_recov:     .byte ", recovered", 0

d_cadrift:   .byte ", canister adrift", 0

.assert * - con_nstr <= 256, error, "con_nstr"

con_kstr:                          ; The pickup's words: the docking screen's,
                                   ; and the detail screen's state of the mark

k_head:      .byte "PASSENGER ABOARD", 0

k_next:      .byte "Any other station pays, in time.", 0

k_sold:      .byte "Sold to make room in the hold:", 0

k_wait:      .byte ", waiting at ", 0

k_abd:       .byte ", aboard", 0

k_norep:     .byte "Insufficient reputation.", 0

k_none:      .byte "Nothing on offer today.", 0

k_thanks:    .byte "GAL-TEL thanks you for your interest.", 0

.assert * - con_kstr <= 256, error, "con_kstr"

; ******************************************************************************
;
;       Name: con_xstr
;       Type: Variable
;   Category: Contracts
;    Summary: The menu's words, the reasons an offer cannot be taken, and the
;             docking screen's words
;
; ******************************************************************************

con_xstr:

x_take:      .byte "Accept", 0

x_quit:      .byte "Abandon", 0

x_back:      .byte "Return", 0

x_view:      .byte "View Route", 0

x_conf:      .byte "Confirm?", 0

x_done:      .byte "CONTRACT COMPLETE", 0

x_late:      .byte "CONTRACT EXPIRED", 0

x_w_hand:    .byte "contract in hand", 0

x_w_stand:   .byte "below the client's minimum", 0

x_w_dirty:   .byte "record not clean", 0

x_w_hold:    .byte "hold not empty", 0

x_w_room:    .byte "no room in the hold", 0

x_paid:      .byte "Paid:", 0



x_stand:     .byte "Standing:", 0

x_client:    .byte "The client is not pleased.", 0

x_t0:        .byte "Courier ", 0

x_t1:        .byte "Bounty ", 0

x_t2:        .byte "Covert ", 0

.assert * - con_xstr <= 256, error, "con_xstr"

con_mtab:                          ; The in-flight messages' addresses
                                   ; (con_mess), a word a message from CM_KILL
                                   ; on: the contracts' own seven, then the
                                   ; spawn announcements from CM_SEEN, four an
                                   ; event (context_flight.inc, from texts.txt's
                                   ; In flight::), whose strings follow

        .word   m_kill, m_patrol, m_survey, m_target, m_recov, m_lost
        .word   m_courier

.include "context_flight.inc"

.assert m_seen0 = con_mtab + 2 * (CM_SPOLICE + 3), error, "con_mtab order"

con_mstr:                          ; The contracts' own in-flight messages, in
                                   ; capitals; a byte of 1 is the patrol's kills
                                   ; to go, 2 the target's name, 3 its last
                                   ; words

m_kill:      .byte "ONE LESS PIRATE, ", 1, " TO GO", 0
m_patrol:    .byte "PATROL COMPLETE", 0
m_survey:    .byte "SURVEY COMPLETE", 0
m_target:    .byte 2, ": ", 3, 0
m_recov:     .byte "CANISTER RECOVERED", 0
m_lost:      .byte "CANISTER DESTROYED", 0
m_courier:   .byte "COURIER DESTROYED, CANISTER ADRIFT", 0


con_wstr:                          ; The target's last words, in the strings
                                   ; bank, a table of their own (the messages'
                                   ; table is indexed in eight bits)

con_lastw:                         ; Their offsets in con_wstr, by the name
                                   ; seed's low four bits (con_putw reads one
                                   ; first): "Noooooooo!" and its variations,
                                   ; and the easter eggs

        .byte   m_lw0 - con_wstr, m_lw1 - con_wstr, m_lw2 - con_wstr
        .byte   m_lw3 - con_wstr, m_lw4 - con_wstr, m_lw5 - con_wstr
        .byte   m_lw6 - con_wstr, m_lw7 - con_wstr, m_lw8 - con_wstr
        .byte   m_lw9 - con_wstr, m_lw10 - con_wstr, m_lw11 - con_wstr
        .byte   m_lw12 - con_wstr, m_lw13 - con_wstr, m_lw14 - con_wstr
        .byte   m_lw15 - con_wstr

m_lw0:       .byte "NOOOOOOOO!", 0
m_lw1:       .byte "THIS CANNOT BE!", 0
m_lw2:       .byte "I'LL PAY DOUB...", 0
m_lw3:       .byte "LIKE TEARS IN...", 0
m_lw4:       .byte "NOT LIKE THIS!", 0
m_lw5:       .byte "I'LL BE BAC...", 0
m_lw6:       .byte "SO SAY WE AL...", 0
m_lw7:       .byte "SEE YOU IN HE...", 0
m_lw8:       .byte "WE HAD A DEAL!", 0
m_lw9:       .byte "UNBELIEVABLE!", 0
m_lw10:      .byte "YOU'LL NEVER...", 0
m_lw11:      .byte "GAME OVER, MAN!", 0
m_lw12:      .byte "ROSEBUD...", 0
m_lw13:      .byte "I'M MELTING...", 0
m_lw14:      .byte "IT'S A TRAP!", 0
m_lw15:      .byte "MY PRECIOUS...", 0

.assert * - con_wstr <= 256, error, "con_wstr"

; ******************************************************************************
;
;       Name: con_apre
;       Type: Variable
;   Category: Contracts
;    Summary: The article exceptions, in the strings bank: a silent h takes
;             "an" (bit 7 set), a "you" sound takes "a"
;
; ******************************************************************************

con_apre:

        .byte   4 | $80, "heir", 0, 0
        .byte   4 | $80, "hour", 0, 0
        .byte   6 | $80, "honest"
        .byte   6 | $80, "honour"
        .byte   3, "uni", 0, 0, 0
        .byte   4, "unan", 0, 0
        .byte   3, "use", 0, 0, 0
        .byte   3, "usu", 0, 0, 0
        .byte   2, "eu", 0, 0, 0, 0
        .byte   3, "one", 0, 0, 0
        .byte   2, "ur", 0, 0, 0, 0
        .byte   0

con_kind:

k_hold:      .byte "Holdings", 0

k_ind:       .byte "Industries", 0

k_corp:      .byte "Corporation", 0

k_dyn:       .byte "Dynamics", 0

k_synd:      .byte "Syndicate", 0

k_comb:      .byte "Combine", 0


.assert * <= CON_FBUF, error, "the strings run into the request buffer"

; ******************************************************************************
;
;       Name: con_rem
;       Type: Workspace
;   Category: Contracts
;    Summary: The contracts bank's workspace, past the code in the bank's RAM
;
; ******************************************************************************

.segment "CONBSS"

con_rem:    .res 1                 ; con_divk: the remainder of the division

con_t:      .res 3                 ; con_jump: the jump's distance times 4

con_u:      .res 3                 ; con_jump: the jump's distance times 64,
                                   ; then times 60

of_n:       .res 1                 ; The board (and in the spare entry, CON_MAX,
                                   ; the contract in hand, unpacked): the number
                                   ; of contracts on it, and each one's
                                   ; category, type and classified subtype,
                                   ; legality, route (jumps, and length in chart
                                   ; units), cargo and tonnage (or count), pay
                                   ; (whole credits), time allowed (minutes,
                                   ; 24-bit), name seed and destination's seeds

of_cat:     .res CON_MAX + 1

of_type:    .res CON_MAX + 1

of_sub:     .res CON_MAX + 1

of_leg:     .res CON_MAX + 1

of_jmp:     .res CON_MAX + 1

of_dlo:     .res CON_MAX + 1

of_dhi:     .res CON_MAX + 1

of_com:     .res CON_MAX + 1

of_ton:     .res CON_MAX + 1

of_plo:     .res CON_MAX + 1

of_phi:     .res CON_MAX + 1

of_t0:      .res CON_MAX + 1

of_t1:      .res CON_MAX + 1

of_t2:      .res CON_MAX + 1

of_n0:      .res CON_MAX + 1

of_n1:      .res CON_MAX + 1

of_sys:     .res CON_MAX + 1

of_end:

.assert of_end - of_cat = OF_ARRAYS * (CON_MAX + 1), error, "con_drop"

g_cat:      .res 1                 ; con_gen: the category being walked, and
                                   ; each category's tier, weight and share of
                                   ; the rows

g_tier:     .res 3

g_tsave:    .res 3                 ; con_gen: the categories' tiers, while the
                                   ; trivial jobs are walked at tier 0

g_rows:     .res 3

g_i:        .res 1                 ; con_walk: the walk's first step, its later
                                   ; steps, the board's count when the category
                                   ; is done, the steps to go, the system
                                   ; reached, and the tier's range

g_j:        .res 1

g_n:        .res 1

g_step:     .res 1

g_sys:      .res 1

g_max:      .res 1

g_slot:     .res 1                 ; con_list: the contract being listed

g_jmp:      .res 1                 ; con_make: the route's jumps and length, the
                                   ; length in tenths of a light year, the pay
                                   ; and the estimate

g_dist:     .res 2

g_ten:      .res 2

g_pay:      .res 2

g_est:      .res 3

g_t:        .res 1                 ; Scratch

g_t2:       .res 1

con_w:      .res 6                 ; con_gen: the seeds of the system that the
                                   ; walk has reached

con_nm:     .res 6                 ; con_name: the seeds of the name to print,
                                   ; swapped with QQ15

con_r:      .res 2                 ; con_rnd: the private generator's state

m_b:        .res 2                 ; con_mul: the multiplicand, the product, and
                                   ; the shifted multiplicand

m_r:        .res 3

m_s:        .res 3

con_dv:     .res 1                 ; con_divk: the divisor

con_cap:    .res 1                 ; con_chr and con_fld: bit 7 set while a
                                   ; request is being composed into the strings
                                   ; bank

con_case:   .res 1                 ; The case con_person prints a name in:
                                   ; Sentence Case (%10000000), or 0 for the
                                   ; capitals of an in-flight message

con_far:    .res 1                 ; con_putp: bit 7 set while printing from the
                                   ; text bank (con_farb)

con_fcol:   .res 1                 ; con_fld: the colour code to add after the
                                   ; field (after a name), or 0

con_fcode:  .res 1                 ; con_fld: the field being filled in

con_gs:     .res 4                 ; The goat soup generator's four bytes
                                   ; (con_g)

con_gt:     .res 2                 ; con_gp: the multiplier and the number

con_hturn:  .res 1                 ; con_compose: the one-in-twos, bit 7 set for
                                   ; yes: a turn, a twist, a tag, a sign-off

con_htwist: .res 1

con_htag:   .res 1

con_hsign:  .res 1

con_sent:   .res 1                 ; con_app: bit 7 set at the start of a
                                   ; sentence (for an article's capital)

con_apos:   .res 2                 ; con_article: where the waiting article's
                                   ; marker is in the request, the high byte 0
                                   ; for none waiting

con_awn:    .res 1                 ; con_app: the letters of the waiting
                                   ; article's word taken so far, up to six, in
                                   ; lower case

con_aw:     .res 6

txt_v:      .res 7                 ; The text record being shown (con_textrec):
                                   ; its seven parts' variants, its generator's
                                   ; seed and its issuing system ($FF for this
                                   ; one), as con_rec keeps them for the
                                   ; contract in hand

txt_g:      .res 4

txt_sys:    .res 1

.assert txt_sys + 1 - txt_v = TXT_LEN, error, "the text record"

txt_l:      .res 7                 ; con_textrec: the parts' lists ($FF for
                                   ; none), the offer's own while the earlier
                                   ; offers' are counted, and their deals before
                                   ; it

txt_s:      .res 7

txt_c:      .res 7

txt_j:      .res 1                 ; con_textrec: the earlier offer being
                                   ; counted; con_compose: the parts said

con_bs:     .res 4                 ; The board's seed (con_bseed)

con_gk:     .res 4                 ; con_textrec: the generator kept while the
                                   ; deals shuffle

con_dc:     .res 1                 ; con_deal: the deal's number

con_di:     .res 1                 ; con_deal, con_child: a counter kept across
                                   ; the generator

con_deck:   .res CTX_MAXVAR        ; con_deal: the deck being shuffled, a byte a
                                   ; variant

con_pn:     .res 2                 ; con_putp: the phrase to print

con_ret:    .res 2                 ; con_putp: the return address, kept while
                                   ; where we are is pushed beneath it

con_lid:    .res 1                 ; con_lset: the list, its count and its
                                   ; array's far pointer

con_cnt:    .res 1

con_ptr:    .res 2

con_frow:   .res 1                 ; con_fact: the detail screen's next fact row

j_pos       = txt_s                ; con_just's workspace is con_textrec's
                                   ; scratch (the record is made before a page
                                   ; is printed): the line's start and end, its
                                   ; spaces and its columns, and the columns
                                   ; left over shared between the spaces (j_q
                                   ; each, j_r one more), and the spaces still
                                   ; to print for one

j_end       = txt_s + 1

j_gaps      = txt_s + 2

j_q         = txt_s + 3

j_r         = txt_s + 4

j_n         = txt_s + 5

j_cols      = txt_s + 6

j_brk       = txt_c                ; con_just: the last space met on the line

j_rem       = txt_c + 1            ; con_just: the characters of the request
                                   ; still to print

j_attr      = txt_c + 3            ; con_just: the colour the request is at, for
                                   ; its next page

con_jv:     .res 2                 ; con_body: the request's routine

con_rows:   .res 1                 ; con_list: the board's rows (the contract in
                                   ; hand's and the offers'), for the bar

con_lcol:   .res 1                 ; con_row: the type's colour

con_igov:   .res 1                 ; The issuing government of the contract
                                   ; being shown

con_why:    .res 1                 ; con_menu: why the first item cannot be done
                                   ; (0: it can)

con_paid:   .res 2                 ; con_settle: what was paid on completion

con_res:    .res 1                 ; con_dock: what happened

con_dtype:  .res 1                 ; con_dock: the contract's type before
                                   ; settling cleared it, for con_final

con_sold:   .res CON_TONNE         ; con_pickup: the tonnes of each item sold to
                                   ; make room, for the docking screen

con_cat:    .res 1                 ; con_repup: the track

con_sn:     .res 1                 ; con_sysseed: the systems still to move on
                                   ; by

con_vrow:   .res 1                 ; con_vdest: the board's row that View Route
                                   ; is showing, for W

con_pc:     .res 1                 ; con_pcount: the count

con_k:      .res 1                 ; con_drop: the arrays still to move, and the
                                   ; last entry to move into

con_end:    .res 1
