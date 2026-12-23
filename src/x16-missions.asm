; ******************************************************************************
;
; COMMANDER X16 ELITE: THE MISSIONS BANK
;
; x16-missions.asm
;
; ------------------------------------------------------------------------------
;
; This module is the home of the missions that the port adds to the Master's
; own two, and of the state that they keep. It holds the extension to the
; commander file, where that state is saved, and the link in the docking chain
; that offers the missions and pays them off.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The commander file extension
; ---------------------------------------
; A commander file is a 256-byte page. The game only uses the first NT% bytes
; of it, which is 76, for the commander data block. When it saves, wfile copies
; the block into the file buffer at commbuf and sets the other 180 bytes to
; zero, and when it loads, the whole page lands in commbuf and only the first
; 76 bytes are taken from it. So every commander file that has ever been saved
; ends in 180 zeroes, and those bytes are ours.
;
; The extension is what we put there. It starts with a version byte, so a file
; with no extension, which has zero there, is simply version 0, and means that
; nothing has been started. It ends with a two-byte checksum. The layout in
; between is given by the X_ offsets below.
;
; Two rules matter more than the layout.
;
; The first is that a commander is never lost to a fault in the extension. If
; the version is one we do not know, or the checksum does not match, the
; commander data block still loads as it always has, and the extension is
; taken to be empty.
;
; The second is that the extension follows the game's two-copy rule. The game
; keeps the commander twice: the live copy, which changes as we play, and the
; last saved copy, which is what we go back to when we die. A save copies the
; live one to the saved one and writes that; a load fills the saved one;
; DFAULT copies the saved one to the live one at the start of every game; and
; JAMESON sets the saved one to the default commander. If the extension did
; not do the same, dying would not undo a mission that had been started since
; the last save. So there are two copies of the extension too, ext_live and
; ext_saved, and four hooks, one in each of those routines, that keep them in
; step:
;
;   Request     Hooked into     What it does
;
;   1 save      wfile           Copy ext_live to ext_saved, stamp the version
;                               and the checksum on it, and copy it into the
;                               file buffer after the commander data block
;
;   2 load      LOD             Copy the rest of the file buffer into ext_saved,
;                               and empty it if it does not check out
;
;   3 new game  DFAULT          Copy ext_saved to ext_live, and refresh the
;                               copies in main memory
;
;   4 default   JAMESON         Empty ext_saved
;
; All four of those routines are in the docked bank, and none of them is
; reached more than a handful of times in a session, so the hooks cost nothing
; while we are flying.
;
; ------------------------------------------------------------------------------
;
; Deep dive: Where the state lives
; --------------------------------
; Both copies of the extension are in this bank, along with the code that
; works on them, because only one bank can be mapped at a time, so code and
; the data it works on have to share one. That keeps 360 bytes out of main
; memory.
;
; ext_saved is in the part of the bank that is loaded from MISSION.BIN, so it
; is zero when the game starts. ext_live is in the workspace after it, which
; is not part of the file, and is filled in by the first new game.
;
; The flight code cannot map a bank in just to look at a status bit, so the
; few bytes that it needs are copied into main memory, as TP2 and EQ2. The
; extension in the bank is the truth, and ext_sync brings the copies into line
; with it, so anything that changes those bytes in ext_live calls ext_sync
; afterwards.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The docking link
; ---------------------------
; The Master offers its missions when we dock. DOENTRY runs down a chain of
; checks, the first that matches wins, and a match ends in a briefing and then
; the docking bay. The chain ends at EN4, where the port's Trumble offer is.
;
; Our link is at EN4, before the Trumble offer, so a mission is never lost to
; it. It is two instructions in the seed, which call this bank with request 5,
; once for each docking that the Master's own missions have no use for. If we
; have nothing to say, dock_body returns and the chain goes on to the Trumble
; offer. If we have, it prints the briefing and jumps to BAY without returning,
; which is how the Master's own briefings end: the docked loop's entry puts the
; bank stack straight, and the main loop resets the stack.
;
; The briefings are extended tokens, like the Master's. The token table TKN1
; is full, so ours are added to the end of RUTOK, the table of the Constrictor's
; trail, which is the last thing in the token bank and so can grow without
; moving anything. DETOK3 prints a token from RUTOK by number, and ours number
; on from 27. The words are in tools/mission_text.py.
;
; The added missions run in order among themselves - the Supernova, the
; Cloaking Device, the Thargoid Invasion - each needing the one before it to be
; over, and each gated on kill points as the Master's are. They do not need
; missions 1 and 2, which are tied to the first three galaxies and can be
; missed for good. The Supernova comes only in galaxy 2, as the Spectrum's
; does, and the two after it can start in any galaxy.
;
; ------------------------------------------------------------------------------
;
; Deep dive: Choosing the invaded system
; --------------------------------------
; The Navy sends us to a system that the Thargoids have taken. No version of
; the game says which, so we choose one when the mission is offered: a system
; a few jumps from where we are, that we can be sure of reaching.
;
; We are sure of it because we get there by jumps. From the present system we
; look at every system within one jump, by the game's own rule for that (see
; inv_scan), and take the one that is furthest from where we started. Then we
; do the same from there, and again, up to INV_HOPS times, each time only
; accepting a system that is further from the start than the last, so the walk
; always heads outwards and always ends. Wherever it stops is the invaded
; system, at most INV_HOPS jumps away. If there is nowhere to go from the
; present system, which is the case in the few systems that are out of range of
; every other, the mission is not offered at this docking.
;
; The crosshairs are then put on the system and TT111 selects it, just as if we
; had chosen it on the chart. That gives us its name for the briefing, which
; prints the selected system, and its number in ZZ to keep in the extension;
; and it means that the chart opens with the crosshairs on the place that the
; Navy has just told us to go to.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The invaded system in flight
; ---------------------------------------
; While the Thargoid Invasion is in progress, one system in one galaxy has a
; space station that the Thargoids hold. Nothing about a system survives our
; leaving it - the game builds each one afresh from its seeds when we arrive -
; so the station is made what it is each time, from two bytes in main memory:
;
;   inv_here            INV_HERE_ON (bit 7 set) if the present system is the
;                       invaded one, else 0
;
;   inv_type            The type of ship that a hostile station launches here:
;                       Thargoids in the invaded system, Vipers everywhere else
;
; They are set in one place, inv_arrive_x16, which TT18 calls as we come out of
; hyperspace, once a jump. It asks this bank (request 6), which knows the
; system by twisting the galaxy's seeds up to its number and comparing them
; with the present system's. A new game clears them, as it starts docked, and
; we cannot dock at the invaded station.
;
; Everything else reads those two bytes, and each reader is a hook in a branch
; that the game already takes rarely, so the flight loop has no new test in it:
;
;   * NWSPS, which spawns the station when we reach the planet, calls
;     inv_newb_x16, which makes the invaded station hostile from the start. A
;     hostile station refuses docking and launches ships at us, both of which
;     the game already does
;
;   * TACTICS, in the part that a hostile station reaches when it decides to
;     launch a ship, jumps to inv_launch_x16, and this bank does the launch
;     (request 18, inv_launch) by inv_type, so the invaded station launches
;     Thargoids, and keeps INV_THG_MAX of them in the air
;
;   * stn_pal_refresh in x16-draw, which shades the station by its system's
;     government when we enter its space, gives the invaded one the pale
;     Thargoid green instead. The station has a palette slot of its own that
;     is repainted there already, so nothing is borrowed
;
;   * The main game loop, where it has decided to spawn a pack of pirates or a
;     bounty hunter, calls inv_ze_x16, which in the invaded system has this
;     bank spawn one Thargoid instead, a scout (request 19, inv_scout), and
;     sends the loop round again, so pirates do not jump us there
;
;   * TACTICS stops a pirate from attacking inside a station's safe zone, and a
;     Thargoid counts as a pirate, so the ones that the station launched simply
;     flew away. inv_safe_x16 tells that rule that the invaded station's space
;     is not safe
;
;   * In this game a station cannot be destroyed: a laser hit on one skips the
;     damage, and a missile that reaches one is thrown away. inv_sst_x16 and
;     inv_msl_x16 take the invaded station out of those two exceptions, so it
;     can be destroyed by the standard weapons. It is not an ordinary ship,
;     though: taken as one, it would be trivially easy to destroy, so our
;     laser does it a sixteenth of the usual damage and a missile takes a
;     sixth of its energy rather than all of it, which makes it a job for
;     lasers and missiles together. The energy bomb stays useless against it,
;     as it is against every mission's target
;
;   * KS4, which takes a station out of the bubble, calls inv_kill_x16, which
;     tells a kill from our having flown out of range, and records the kill
;     with the missions bank (request 7). inv_here then becomes INV_HERE_GONE,
;     which means that there is no station here until we leave, and inv_sspr_x16
;     stops the flight loop's check, every 32 iterations, from spawning a new
;     one in the wreckage of the old
;
; The Thargoids are heard in the invaded system, on the PCM voice (inv_say).
; Their second clip, VOICE_ALIEN2, starts as we come out of hyperspace there
; (inv_check). Their first, VOICE_ALIEN1, starts each time that a Thargoid
; comes out of the station (inv_launch) and each time that a scout turns up
; (inv_scout), once the ship is in the bubble. A clip takes the voice from the
; flight's voice alerts, which wait their turn while it is being fed (see
; vw_say in x16-sound).
;
; The E.C.M. jammer is not particular to the invaded system. A ship fires its
; E.C.M. in one place, in the tactics of our missile as it closes on a ship that
; has one, and jam_x16 is there: with the jammer fitted, it never fires.
;
; The jammer can be lost. When our hull is hit, OUCH may destroy an item of
; cargo or of equipment, and the E.C.M. system is one that it can choose. The
; jammer is our E.C.M. system, so it goes with it: jam_lost_x16 has the bank
; clear its bit, and it is not fitted again, even if the mission is still in
; progress. (The station can still be destroyed without it, by military
; lasers.) An E.C.M. system bought afterwards is an ordinary one.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The Supernova
; ------------------------
; This is the Spectrum's mission. There is no briefing. We come out of
; hyperspace, in any system of galaxy 2, and the sun is about to go: space is
; a deep crimson, our fuel has leaked away, and the station is calling for
; help. The offer comes when we dock there. Whether we take it or not the sun
; goes as we launch, and the only way out is the galactic hyperdrive, which is
; why the mission does not start unless we have one aboard.
;
; It starts in nova_arrive, which runs with the Thargoid Invasion's check on
; every arrival (request 6): when mission status 2 says that the Supernova has
; not started, we have NOVA_KILLS * 256 kill points, the galactic hyperdrive is
; fitted, and one roll in four says so. From then on, until we leave:
;
;   nova_here           Bit 7 is set while we are in the system whose sun is
;                       going. Bit 6 is set when the clock has run out. Bit 5
;                       is set once we have docked there: the sun goes as we
;                       launch, and the clock is a short fuse
;
;   nova_clk            The clock, in ticks of 32 iterations of the main loop,
;                       which is 1.6 seconds
;
; The clock rides a branch that the flight loop already has: every 32
; iterations, at iteration 20, it sets the cabin temperature from how close
; the sun is. nova_tick_x16 is on the first instruction of that, and while
; nova_here is set it has this bank run the clock (request 9): the fuel is
; kept at nothing, so that there is no skimming the sun for a way out; the
; station's messages come up as the clock passes their times (nova_sched: a
; mayday, then nags that come faster); and when it runs out, we have dawdled,
; and we die. If we use the galactic hyperdrive without taking the station's
; people, the mission is over, and the first tick in the new galaxy shows us
; what we did, "for good conscience".
;
; Nothing is spawned in the doomed system - no traders, no police, no pirates:
; nobody goes to a star that is about to blow, and a commander who dawdles
; there is not to be jumped while he does. The main game loop decides what to
; spawn once in 256 iterations, and begins by asking whether we are in
; witchspace, where it spawns nothing; nova_mj_x16 answers that question, and
; says yes here as well.
;
; The offer is made by the docking link (nova_offer), when we dock in the
; system. If we say no, the station damns us and throws us out: we are
; launched at once, with no chance to buy or to save. Yes or no, the clock
; becomes the fuse, NOVA_FUSE ticks from the
; launch, in which to make the galactic jump. If we said yes, our cargo has
; gone to make room for the station's people, the status is %11, and the first
; docking in the new galaxy pays us in gem-stones (nova_paid). The equipment
; screen will not sell fuel where the sun is going (eqp_buy in x16-equip).
; While they are aboard, the refugees are on the inventory screen with the
; cargo (nova_cargo_x16): a hold's worth of them, as the game carries people a
; tonne apiece, in capsules. And they fill it: tnpr, which is what says whether
; there is room for more cargo, bought or scooped, says that there is none
; (nova_crgo_x16).
;
; If we leave without the station's people, having said no or never having
; docked, that is not the end of it. Bit 0 of X_MISS is set, and at our next
; docking the news is waiting (nova_news): the star went supernova, there were
; no survivors, and a ship that could have helped did not - and the law makes
; a fugitive of us for it. A commander who did carry them out gets news too,
; after the refugees' thanks at the first docking in the new galaxy: what he
; did, and that Captain Curruthers of the Navy has noticed, which is why, some
; missions later, it is Curruthers who puts his name forward for the Thargoid
; Invasion. The news names the system. We only kept its number, and we are in
; the next galaxy by then, so its seeds are made from this galaxy's by undoing
; the galactic hyperdrive's rotation and twisting up to the number.
;
; The end is seen (the deep dive on the sun's end is next). The crimson is
; palette entry 0, the backdrop of the whole screen, painted by
; sys_pal_refresh in x16-draw with the system's other colours. The dashboard is
; safe from it because its artwork has not one black pixel.
;
; The messages are in-flight messages with words of our own. MESS prints a
; standard token, and that table is full, so mess_tok_x16 stands in for the two
; calls to TT27 that MESS makes: given MSG_EXT, a control code that the game
; never prints, it prints the token from RUTOK whose number is in msg_tok.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The sun's end
; ------------------------
; When the star goes, we see it go, in one of two ways.
;
; Inside the station's space there is no sun to see: the station has the sun's
; slot in the bubble. There the blast comes in from the top corner of the view
; as a solid disc, as it did on the Spectrum, growing through the whole of the
; fuse until it covers everything as we die. The disc is the port's sun
; routine, SUN_body, which fills a circle of radius K about (K3, K4) very fast,
; clipped to the view. Its radius can be 248 at most, which from a corner would
; never reach the far side, so the centre travels in from the corner to the
; middle of the view as the radius grows.
;
; Out in the system, where a dawdler is, the sun is a real object, in slot 1,
; and it is the star itself that grows. Each frame we take a sixteenth off all
; three of its coordinates, which leaves it where it is in our view and brings
; it nearer, until it fills the sky - and the flight loop's own check on the
; sun's heat does the rest.
;
; Both the star and the disc are drawn in the star's two palette slots, which
; sys_pal_refresh in x16-draw paints for each system as we arrive. The doomed
; system has a row of its own there, a bright orange-red with a dark red
; corona, so its sun is red from the moment we arrive, and so is the blast.
;
; Either way it has to happen every frame, and nothing is to be added to the
; main loop for the sake of one mission. The main flight loop ends, in a space
; view, with JMP STARS. While the star is going, nova_arm points that one jump
; at nova_frame_x16, which has this bank do the frame's work (request 10) and
; then jumps to STARS itself; nova_disarm points it back. It is armed when the
; fuse is set, and when a dawdler's clock reaches the station's last word, and
; disarmed by every arrival and every new game. An ordinary game runs the
; seed's own instruction, and pays nothing.
;
; ******************************************************************************

.include "x16-defs.inc"
.include "x16-mem.inc"
.include "voice.inc"               ; out/: the numbers of the voice bank's
                                   ; phrases, of which the invaded system plays
                                   ; VOICE_ALIEN1 and VOICE_ALIEN2

; ******************************************************************************
;
; Imports
;
; ******************************************************************************
.import bank_call                  ; x16-bank: the shared bracket that maps a
                                   ; bank, calls a routine in it, and maps the
                                   ; caller's bank back in again

.import commbuf                    ; The seed: the 256-byte file buffer that a
                                   ; commander file is saved from and loaded
                                   ; into

.import TALLY                      ; The seed: the number of kill points, of
                                   ; which the high byte is what the missions
                                   ; are gated on, as each unit of it is 256
                                   ; kill points

.import GCNT                       ; The seed: the number of the galaxy that we
                                   ; are in, 0 to 7

.import TP                         ; The seed: the first byte of the commander
                                   ; data block, so a variable's offset in a
                                   ; commander file is its address less TP

.import con_state                  ; x16-contracts: the contracts board's state
                                   ; in main memory, which the save and the new
                                   ; game keep in step with X_BBS

.importzp CON_LEN                  ; x16-contracts: its size, a small constant,
                                   ; so it is exported as zero page

.importzp CON_ALL                  ; x16-contracts: its size with the run-time
                                   ; bytes after it (the clock's tick, the
                                   ; messages, the target), which the new game
                                   ; zeroes

.import con_call                   ; x16-contracts: the contracts bank's
                                   ; requests (the jump's time on the clock, and
                                   ; the contract settled at the docking)

.import con_rsv                    ; x16-contracts: the tonnes that the contract
                                   ; in hand has booked in the hold

.import con_msg, con_mess_x16      ; x16-contracts: an in-flight message of the
                                   ; contracts' (con_mshow), and the printer
                                   ; that mess_tok_x16 sends it to

.import con_frame_x16              ; x16-contracts: the flight loop shows the
                                   ; message the interrupt left (from
                                   ; nova_tick_x16)

.import con_here, con_tgt, con_slot, con_pend
                                   ; x16-contracts: the flags for the contract
                                   ; in hand's destination system, the target's
                                   ; slot, the contract in hand and the message
                                   ; left for the flight loop, for the
                                   ; contracts' spawning (con_spawn), which is
                                   ; in this bank for the contracts bank's room

.importzp CH_SPAWN, CH_HUNT, CH_RECOV, CH_INTCPT
                                   ; x16-contracts: what the destination system
                                   ; wants (con_here's bits)

.importzp SL_TYPE, SL_NAME, SL_GOV, SL_PROG
                                   ; x16-contracts: the contract in hand's
                                   ; bytes, in con_slot

.importzp CT_REMOVAL, CT_FUGITIVE  ; x16-contracts: a removal's type, and a
                                   ; fugitive's

.importzp CON_OIL, CON_PACK, CON_COPS, CON_NOSH
                                   ; x16-contracts: a canister's ship type, the
                                   ; pursuers in a pack, a Viper's ship type,
                                   ; the slots in the local bubble

.importzp CM_PEND, CM_SEEN, CM_SCOURIER, CM_SCAN, CM_SPIRATE, CM_SPOLICE
                                   ; x16-contracts: a message left for the
                                   ; flight loop, and the spawn announcements'
                                   ; first lines, four an event

.import FRIN                       ; The seed: the slots of the ships in our
                                   ; local bubble of universe, 0 for an empty
                                   ; one

.import con_scoop_x16              ; x16-contracts: the recovery's canister
                                   ; scooped (from cou_scoop_x16)

.importzp REC_MARK                 ; x16-contracts: what the recovery's canister
                                   ; carries in its AI byte

.import QQ0, QQ1                   ; The seed: the galactic coordinates of the
                                   ; present system

.importzp QQ9, QQ10                ; The seed: the galactic coordinates of the
                                   ; crosshairs, which TT111 moves onto the
                                   ; system that it selects

.import QQ21                       ; The seed: the three 16-bit seeds of system
                                   ; 0 in the current galaxy, from which every
                                   ; other system's seeds are made by twisting

.import TT111                      ; The seed: select the system nearest to the
                                   ; crosshairs at (QQ9, QQ10), returning its
                                   ; seeds in QQ15 and its number in ZZ

.import DETOK3                     ; The seed: print an extended token from the
                                   ; table at RUTOK, which is where our
                                   ; briefings are

.import BAY                        ; The seed: go to the docking bay, which is
                                   ; where every briefing ends

.import DORND                      ; The seed: set A and X to random numbers

.import ECM                        ; The seed: the commander's E.C.M. system,
                                   ; $FF if one is fitted

.import TT27                       ; The seed: print a standard text token,
                                   ; which for 32 to 95 is a character, in the
                                   ; case that QQ17 asks for

.import TT67                       ; The seed: print a newline

.import plf2                       ; The seed: print standard token A, a newline
                                   ; and an indent of six, which is how the
                                   ; status screen prints a line of equipment

.importzp YC                       ; The seed: the text cursor's row

.importzp QQ17                     ; The seed: the case that text prints in, 0
                                   ; for capitals

.import LASER                      ; The seed: the laser power fitted to each of
                                   ; the four views, 0 for none

.importzp POW, Armlas, Mlas        ; The seed: the laser powers that tell a
                                   ; beam, a military and a mining laser apart
                                   ; (a beam is POW + 128)

.importzp XC                       ; The seed: the text cursor's column

.import QQ2                        ; The seed: the three 16-bit seeds of the
                                   ; present system

.import RES2                       ; The seed: reset a number of flight
                                   ; variables and workspaces, which TT18 does
                                   ; as we arrive

.import MANY                       ; The seed: the number of ships of each type
                                   ; in our local bubble of universe, indexed by
                                   ; type

.importzp NEWB                     ; The seed: the NEWB flags of the ship that
                                   ; is being spawned, of which bit 2 makes it
                                   ; hostile

.importzp INWK                     ; The seed: the workspace of the ship that
                                   ; the flight loop is working on, of which
                                   ; byte #31 has bit 7 set if the ship has been
                                   ; killed

.importzp LAS                      ; The seed: the power of the laser that we
                                   ; are firing, which is what a hit takes from
                                   ; a ship's energy. The flight loop sets it
                                   ; afresh for each shot, and quarters it in
                                   ; place for the Constrictor, as we do for the
                                   ; invaded station

.importzp V                        ; The seed: in the tactics of a missile, the
                                   ; address of the data block of the ship that
                                   ; it is aimed at

.import SSPR                       ; The seed: non-zero if we are inside a space
                                   ; station's safe zone, which is also what
                                   ; says that there is a station

.import ZINF                       ; The seed: reset the INWK workspace, which
                                   ; is how KS4 starts

.import TA19                       ; The seed: where the tactics of a missile go
                                   ; on to when its target does not fire an
                                   ; E.C.M.

.import ECBLB2                     ; The seed: set off an E.C.M.

.import Ze                         ; The seed: set INWK up for a fairly
                                   ; aggressive new ship at a random place in
                                   ; front of us, returning a random number in A

.importzp ENERGY                   ; The seed: our energy banks, 0 to 255

.importzp ECMA                     ; The seed: non-zero while an E.C.M. is going
                                   ; off, ours or another ship's

.importzp QQ22                     ; The seed: the hyperspace countdown, whose
                                   ; second byte is the number on the screen, 0
                                   ; when no jump is under way

.import LASNO                      ; The seed: the sound of our laser firing

.import FRMIS                      ; The seed: fire a missile at our target

.import BOMB                       ; The seed: the energy bomb, $7F when fitted
                                   ; and going negative as it goes off

.import ssc_mode                   ; x16-dash: the Stellar Compass's
                                   ; toggle, which goes with the device
.import de                         ; The seed: the flag that makes MESS append
                                   ; DESTROYED to a message

.importzp KY17                     ; The seed: the E.C.M. key's slot in the key
                                   ; logger, which cloak_key_x16 reads for the
                                   ; flight loop

.importzp KY_Y                     ; The Y key's slot in the key logger
                                   ; (x16-bbczp-reloc), which the port adds for
                                   ; the cloaking device

.import SPIN                       ; The seed: scatter a random few bits of
                                   ; debris of the type in Y from the wreck of
                                   ; the ship in INWK

.import SFS1                       ; The seed: spawn a child ship of type X with
                                   ; the AI flag in A from the ship in INWK

.import MA65                       ; The seed: the point in the main flight loop
                                   ; past the collision checks, which is where a
                                   ; scooped canister rejoins it

.import LL9                        ; The seed: draw the ship in INWK.
                                   ; cou_draw_x16 stands in front of the flight
                                   ; loop's call to it while a cloaked Cougar is
                                   ; in the sky

.import cou_jsr                    ; The seed: the flight loop's one call to
                                   ; LL9, whose operand cou_arm and cou_disarm
                                   ; write

.importzp MCNT                     ; The seed: the main loop counter, which
                                   ; counts a pass at a time and is the Cougar's
                                   ; blink

.importzp TYPE                     ; The seed: the type of the ship that the
                                   ; flight loop is working on

.import NWSHP                      ; The seed: add a ship of type A to our local
                                   ; bubble of universe, from INWK

.import NWSPS                      ; The seed: add the space station, which the
                                   ; main flight loop calls at stn_nwsps

.import SFS2                       ; The seed: move the coordinate at INWK+X by
                                   ; twice the sign-magnitude value in A

.import SFS1                       ; The seed: launch a ship of type X from the
                                   ; ship in INWK, with A for its AI flag,
                                   ; setting the C flag if it went into the
                                   ; bubble

.import MLOOP                      ; The seed: the top of the main game loop,
                                   ; which resets the stack

.import GHYP                       ; The seed: the galactic hyperdrive, $FF if
                                   ; one is fitted

.import QQ14                       ; The seed: the fuel level, in units of 0.1
                                   ; light years

.import MESS                       ; The seed: show the standard token in A as
                                   ; an in-flight message

.import DEATH                      ; The seed: we have been killed

.import DLY                        ; The seed: the number of main loop
                                   ; iterations for which the in-flight message
                                   ; stays up

.import YESNO                      ; The seed: wait for Y or N, returning the C
                                   ; flag set for Y

.import QQ20                       ; The seed: the cargo in our hold, a byte for
                                   ; each of the 17 kinds

.importzp QQ15                     ; The seed: the three 16-bit seeds of the
                                   ; selected system, which is the system whose
                                   ; name control code 3 prints

.import TT24                       ; The seed: work out the selected system's
                                   ; data - its economy, government, technical
                                   ; level, population and productivity - from
                                   ; its seeds in QQ15

.importzp QQ6                      ; The seed: the selected system's population,
                                   ; in tenths of a billion

.import pr2                        ; The seed: print the number in X, with a
                                   ; decimal point before its last digit if the
                                   ; C flag is set

.import pr6                        ; The seed: print the number in (Y X) to
                                   ; five digits

.import TT68                       ; The seed: print text token A and a colon

.import TT60, TTX69                ; The seed: print text token A and a
                                   ; paragraph break, or the break alone, then
                                   ; set Sentence Case

.import TT162                      ; The seed: print a space

.import TT66                       ; The seed: clear the screen and set the view
                                   ; type to A

.importzp YC                       ; The seed: the text cursor's row

.import TT69                       ; The seed: set Sentence Case and print a
                                   ; newline

.import DOXC                       ; The seed: move the text cursor to column A

.import TT26                       ; The seed: print the character in A, as it
                                   ; is

.import FRCE                       ; The seed: the entry to the main game loop
                                   ; that acts on the key in A, as if we had
                                   ; pressed it, which is how BAY shows the
                                   ; status screen

.importzp QQ12                     ; The seed: the docked flag, $FF when we are
                                   ; docked

.import MJ                         ; The seed: non-zero if we are in witchspace
                                   ; after a mis-jump, where nothing is spawned

.import stn_wpls, stn_nwsps        ; The seed: the main flight loop's JSR WPLS
                                   ; and JSR NWSPS, which make way for the
                                   ; station and add it as we come within range
                                   ; of the planet

.import pod_bne                    ; The seed: the BNE that refuses the escape
                                   ; pod in witchspace

.import nova_jmp                   ; The seed: the JMP STARS that ends the main
                                   ; flight loop in a space view, whose operand
                                   ; nova_arm and nova_disarm change

.import STARS                      ; The seed: process the stardust, which is
                                   ; what that jump is to

.import SUN_body                   ; The seed: draw the sun as a filled disc of
                                   ; radius K about (K3(1 0), K4(1 0)), clipped
                                   ; to the view. This is the routine without
                                   ; the wrapper that zeroes the LSO heap first,
                                   ; which inside a station's space is the
                                   ; station's line heap

.import K_pct                      ; The seed: the ships' data blocks, of which
                                   ; the second, NI bytes in, is the sun's when
                                   ; we are not in a station's space

.importzp K, K3, K4                ; The seed: the radius and the centre that
                                   ; SUN_body draws

.import DNOIZ                      ; The seed: non-zero when the sound is off
                                   ; (Q)

.import VOL                        ; The seed: the volume setting, 0 to 7

.import mus_on                     ; x16-zsm: bit 7 set while the music plays,
                                   ; when it owns the YM2151

.import ym_write                   ; x16-sound: write the value in A to the
                                   ; YM2151's register X

.import con_tick                   ; x16-contracts: the vertical blanks into the
                                   ; second, which is the neutron star's beat

.import col_force                  ; x16-draw: when non-zero, the palette slot
                                   ; that every line is drawn in

.import LL145                      ; x16-draw: clip the line from (XX15(1 0),
                                   ; XX15(3 2)) to (XX15(5 4), XX12(1 0)) to
                                   ; the view, into (X1, Y1) and (X2, Y2), with
                                   ; the C flag set if none of it is in view

.import LOINQ                      ; x16-draw: draw the line from (X1, Y1) to
                                   ; (X2, Y2)

.import FMLTU                      ; The seed: A = A * Q / 256

.importzp XX15, XX12, Q            ; The seed: the clip's two ends, and FMLTU's
                                   ; second number

.import FIST                       ; The seed: our legal status, where 50 or
                                   ; more is a fugitive

.import CRGO                       ; The seed: the size of our cargo hold plus
                                   ; 2, which is 22 for the standard 20-tonne
                                   ; hold and 37 with the extension

.importzp ZZ                       ; The seed: temporary storage, which TT111
                                   ; uses to return the number of the system
                                   ; that it selects

.importzp COL                      ; The seed: the colour that text is printed
                                   ; in

; ******************************************************************************
;
; Exports
;
; ******************************************************************************


.export ext_call                   ; Called from wfile, LOD, DFAULT and JAMESON
                                   ; in the docked bank, from DOENTRY, from
                                   ; inv_arrive_x16, inv_kill_x16, jam_lost_x16,
                                   ; nova_tick_x16 and nova_frame_x16, and from
                                   ; x16-trumbles' offer, with the request in A

.export TP2, EQ2                   ; The copies in main memory of the mission
                                   ; status and the equipment in the extension

.export stat_head_x16              ; Called from STATUS in the screens bank as
                                   ; it prints EQUIPMENT:, to print LASERS:
                                   ; beside it and the lasers under that

.export stat_cloak_x16             ; Jumped to from STATUS where its own laser
                                   ; loop began, to print the cloaking device as
                                   ; the last item and return

.export stat_ecm_x16               ; Called from STATUS in the screens bank, in
                                   ; place of its JSR plf2 for the E.C.M.
                                   ; system's line

.export inv_arrive_x16             ; Called from TT18 as we come out of
                                   ; hyperspace, in place of its JSR RES2

.export inv_newb_x16               ; Called from NWSPS as it spawns the station,
                                   ; in place of its STX NEWB

.export inv_launch_x16             ; Jumped to from TACTICS where a hostile
                                   ; station would launch a ship, in place of
                                   ; its LDA MANY+COPS and the launch that
                                   ; followed it

.export inv_here                   ; What the present system is to the Thargoid
                                   ; Invasion (see the deep dive on the invaded
                                   ; system in flight)

.export inv_safe_x16               ; Called from TACTICS where it asks whether a
                                   ; hostile pirate is inside a safe zone, in
                                   ; place of its LDA SSPR

.export inv_sspr_x16               ; Called from the main flight loop where it
                                   ; asks whether there is a station already, in
                                   ; place of its LDA SSPR

.export inv_sst_x16                ; Called from the main flight loop where our
                                   ; laser has hit a ship, in place of its CMP
                                   ; #SST

.export inv_msl_x16                ; Called from TACTICS where a missile has
                                   ; reached its target, in place of its CMP
                                   ; #%10000010

.export inv_kill_x16               ; Called from KS4 as it takes a station out
                                   ; of the bubble, in place of its JSR ZINF

.export jam_x16                    ; Jumped to from TACTICS where a missile's
                                   ; target sets off its E.C.M., in place of its
                                   ; JMP ECBLB2

.export inv_ze_x16                 ; Called from the main game loop where it is
                                   ; about to spawn pirates or a bounty hunter,
                                   ; in place of its JSR Ze

.export jam_lost_x16               ; Called from OUCH where it has destroyed our
                                   ; E.C.M. system, in place of the LDA #108 of
                                   ; its message

.export nova_tick_x16              ; Called from the main flight loop every 32
                                   ; iterations, where it is about to work out
                                   ; the cabin temperature, in place of its LDA
                                   ; #30

.export mess_tok_x16               ; Called from MESS and mes9 to print a
                                   ; message's token, in place of their JSR TT27

.export nova_here                  ; Bit 7 is set in the system whose sun is
                                   ; going supernova (see the deep dive on the
                                   ; Supernova)

.export cloak_on                   ; x16-draw's sys_pal_refresh reads it: space
                                   ; is a deep blue while the device is on

.import trumb_jsr                  ; x16-draw: the main loop's call of the
                                   ; Trumbles' mover, whose opcode trumb_arm
                                   ; writes

.import trumb_tay                  ; x16-trumbles: the first instruction of the
                                   ; Trumbles' slide in the hyperspace tunnel,
                                   ; whose opcode trumb_arm writes

.import sys_pal_refresh            ; x16-draw: repaint the per-system palette
                                   ; entries, and with them the backdrop, which
                                   ; is the cloak's blue while it is on

.import spr_seed, spr_tint         ; x16-draw: the two instructions in
                                   ; sys_pal_refresh that rem_arm points at the
                                   ; remnant's colours, and rem_disarm puts back

.import rem_row, rem_bg            ; x16-draw: where rem_arm points them, to
                                   ; choose the remnant's row of star colours
                                   ; and to tint its backdrop

.import spr_pl, spr_pl1            ; x16-draw: the two loads of the planet's
                                   ; colour in sys_pal_refresh, which rem_arm
                                   ; points at the remnant's colour

.import planet_pal, rem_pl_pal     ; x16-draw: the planet's colours by the
                                   ; economy, and the remnant's ember orange

.import pal_regime                 ; x16-draw: 0 while the flight table is in
                                   ; palette window 0, so entry 13 is the
                                   ; planet's (rem_hue)

.import rem_vbl_j                  ; x16-irq: the vertical blank's call of
                                   ; rem_vbl, which rem_arm makes a JSR in the
                                   ; remnant, and rem_disarm a BIT

.import sunr_c1, sunr_k, sunr_c2   ; x16-draw: the three calls of sun_span in
                                   ; sun_row_x16, the corona's two and the
                                   ; core's, which rem_arm points at the
                                   ; remnant's spans

.import sun_span                   ; x16-draw: the span that the game fills
                                   ; with one colour, where rem_disarm points
                                   ; them back

.import rem_cor_span, rem_core_span ; x16-draw: the remnant's spans, a random
                                   ; lace for the corona and facets for the core

.import suns_j, sunl_cnt           ; x16-draw: the jump to SUN_body in sun_shim,
                                   ; which rem_arm points at rem_sun, and the
                                   ; fringe's AND CNT in sun_loop_x16, which it
                                   ; makes an AND with an immediate

.import rem_sun                    ; x16-draw: the neutron star's size and
                                   ; fringe

.import SUN_body                   ; The seed: draw the sun, where rem_disarm
                                   ; points the jump in sun_shim back

.importzp CNT                      ; The seed: the size of the sun's fringe,
                                   ; which the fringe's AND reads as the game
                                   ; has it

.import voice_play                 ; x16-sound: start a phrase of the voice bank
                                   ; on the PCM voice, which inv_say does with
                                   ; the Thargoids' clips in the invaded system

.importzp ALIEN_VOL                ; x16-hyper: the volume that the Thargoids'
                                   ; clips play at on the PCM voice

.export cloak_key_x16              ; Called from the main flight loop in place
                                   ; of its read of the E.C.M. key, so that the
                                   ; Y key can be read first

.export cloak_drain_x16            ; Called from the main flight loop in place
                                   ; of the ADC that recharges the energy banks
                                   ; every eight passes

.export cloak_seen_x16, cloak_ecma_x16
                                   ; Called from TACTICS in place of the two
                                   ; tests that let a hostile ship fire its
                                   ; laser at us or launch at us

.export cloak_las_x16, cloak_msl_x16, cloak_bomb_x16
                                   ; Called from the main flight loop as we fire
                                   ; the laser, launch a missile or set off the
                                   ; energy bomb

.export cloak_hyp_x16              ; Called from wW2 in place of the store that
                                   ; starts a hyperspace countdown, of either
                                   ; kind

.export cloak_ouch_x16             ; Called from OUCH in place of the test that
                                   ; bounds its roll of what a hull hit can
                                   ; destroy

.export cou_plt_x16, cou_oil_x16   ; Called from the main flight loop as a wreck
                                   ; scatters its debris, in place of its two
                                   ; JSR SPINs: the mission's Cougar leaves no
                                   ; alloy plates and exactly one canister

.export cou_scoop_x16              ; Called from the main flight loop as a cargo
                                   ; canister is scooped, in place of the JSR
                                   ; DORND that would give it a random market
                                   ; item

.export cou_spawn_x16              ; Called from the main game loop at the head
                                   ; of the spawning section, in place of its
                                   ; JSR DORND, so that the Cloaking Device's
                                   ; Cougar can go into the sky before anything
                                   ; else does

.export rem_vbl                    ; Called from the vertical blank in the
                                   ; remnant of the Supernova (rem_vbl_j)
.export nova_mj_x16                ; Called from the main game loop where it
                                   ; asks whether we are in witchspace, before
                                   ; it spawns anything, in place of its LDA MJ

.export nova_frame_x16             ; Jumped to from the end of the main flight
                                   ; loop, in place of STARS, while the star is
                                   ; going

.export nova_cargo_x16             ; Called from TT210 in the docked bank, after
                                   ; it has listed the cargo in our hold, in
                                   ; place of its JSR TT69

.export nova_crgo_x16, nova_kg_x16 ; Called from tnpr, where it asks whether
                                   ; there is room in the hold, in place of its
                                   ; CMP CRGO and its CMP #200

; ******************************************************************************
;
; Configuration variables
;
; ******************************************************************************

EXT_OFF     = 76                   ; The offset of the extension in the
                                   ; commander file, which is the size of the
                                   ; commander data block, NT%

EXT_LEN     = 180                  ; The size of the extension, which is the
                                   ; rest of the 256-byte file

EXT_VERSION = 1                    ; The version of the layout below. A file
                                   ; with no extension has 0 here

EXT_SEED    = $5A                  ; The value that both bytes of the checksum
                                   ; start from, so that an extension of all
                                   ; zeroes does not check out by accident

X_VER       = 0                    ; The offset within the extension of the
                                   ; version

X_FLAGS     = 1                    ; The offset of the flags. Bit 0 is kept for
                                   ; announcing a companion file, should one
                                   ; ever be needed; the intention is that one
                                   ; never is

X_TP2       = 2                    ; The offset of mission status 2: bits 0-1
                                   ; are the Supernova, bits 2-3 the Cloaking
                                   ; Device and bits 4-5 the Thargoid Invasion.
                                   ; Each pair is %00 before the mission, %01
                                   ; while it is in progress, %11 once it is
                                   ; done but before the debriefing, and %10
                                   ; when it is finished

X_NOVA      = 3                    ; The offset of the Supernova's system
                                   ; number, followed by its galaxy number

X_INVA      = 5                    ; The offset of the Thargoid Invasion's
                                   ; system number, followed by its galaxy
                                   ; number

X_EQ2       = 7                    ; The offset of the new equipment: bit 0 is
                                   ; the E.C.M. jammer, bit 1 the cloaking
                                   ; device and bit 2 the Stellar Compass

X_MISS      = 8                    ; The offset of eight bytes kept for the
                                   ; missions. In the first of them: bit 0 is
                                   ; set when the news of the Supernova is owed
                                   ; to us (we left its system without the
                                   ; station's people, and we have not yet
                                   ; docked anywhere to hear of it); bit 1 is
                                   ; set when we carried the Supernova's
                                   ; refugees to safety, as the mission's status
                                   ; is 'over' for the commander who did and for
                                   ; the one who left them, and only one of
                                   ; those is to wear its badge; bit 2 is set
                                   ; when we have bought a Trumble, as TP only
                                   ; says that one was offered, and the badge is
                                   ; for having bought one and been rid of them
                                   ; all

X_BBS       = 16                   ; The offset of 162 bytes kept for the
                                   ; contracts board

X_CHK       = 178                  ; The offset of the first byte of the
                                   ; checksum of the 178 bytes before it, which
                                   ; is the sum of those bytes

X_CHK2      = 179                  ; The offset of the second byte of the
                                   ; checksum, which is the sum of the running
                                   ; sums

NOVA_KILLS  = 8                    ; The high byte of the kill points at which
                                   ; the Supernova can happen: 8 * 256 = 2,048,
                                   ; which is late in Dangerous

NOVA_CHANCE = 64                   ; The Supernova happens on an arrival when a
                                   ; random number is less than this, which is
                                   ; one arrival in four, so that it does not
                                   ; come the moment that we qualify

NOVA_TICKS  = 153                  ; How long the Supernova's clock runs, in
                                   ; ticks of 1.6 seconds. The station's last
                                   ; word comes at 240 seconds, which is tick
                                   ; 150, and we are left three ticks more to
                                   ; read it (see nova_sched for the rest)

NOVA_FUSE   = 13                   ; How long we have from launching in the
                                   ; system, in ticks of 1.6 seconds: about 20
                                   ; seconds, in which to start the galactic
                                   ; hyperdrive's countdown and see it through

NOVA_GEMS   = 100                  ; What the refugees pay us, in grams of gem-
                                   ; stones, which is what the Spectrum's did

GEMS        = 15                   ; The number of gem-stones among the 17 kinds
                                   ; of cargo in QQ20

KEY_F0      = $80                  ; The seed's f0, the internal number of the
                                   ; key that launches us when we are docked

NI          = 37                   ; The seed's NI%, the size of a ship's data
                                   ; block

BLAST_MAX   = 248                  ; The greatest radius that SUN_body draws,
                                   ; which from the middle of the view covers
                                   ; all of it

BLAST_FUSE  = 153                  ; What the blast's radius grows by each frame
                                   ; on the fuse, in 256ths of a pixel: 248
                                   ; pixels over the fuse's 13 ticks of 32
                                   ; frames

BLAST_LATE  = 661                  ; The same for a dawdler who is inside a
                                   ; station's space at the end, where there are
                                   ; only 3 ticks to do it in

NOVA_FIST   = %11000000            ; What the bad news adds to our legal status,
                                   ; FIST, where 50 or more is a fugitive. The
                                   ; galactic hyperdrive that got us out also
                                   ; wiped our record, so we arrive clean, and
                                   ; the law catches up with the news. Every
                                   ; jump halves FIST, so this is a fugitive
                                   ; here and in the next system, and an
                                   ; offender in the one after. Killing a
                                   ; policeman is worth 64

NOVA_T_GONE = 3                    ; How many ticks after we arrive in the new
                                   ; galaxy our conscience speaks: about four
                                   ; seconds, so that the jump's display has
                                   ; settled and we are looking. The first tick,
                                   ; half a second after arriving, would be too
                                   ; soon to notice it

NOVA_DLY    = 60                   ; How long the Supernova's messages stay up,
                                   ; in iterations of the main loop, of which
                                   ; there are 20 a second: three seconds. MESS
                                   ; gives a message 20, which is a second here,
                                   ; and that is not long enough to read a
                                   ; sentence

MSG_EXT     = 11                   ; What we give MESS to show a message of our
                                   ; own: a control code that TT27 would print
                                   ; as a character, and that the game never
                                   ; does

TOK_SSC_NAME  = 63                 ; The number in RUTOK of "STELLAR
                                   ; COMPASS", the name OUCH puts DESTROYED
                                   ; after
TOK_REM_DESC  = 64                 ; The number in RUTOK of the data screen's
                                   ; description of the Supernova's system once
                                   ; the star has gone
TOK_NOVA_LEAK = 34                 ; The number in RUTOK of "FUEL LEAK". (These
                                   ; have to agree with tools/mission_text.py)

TOK_NOVA_CALL = 35                 ; The number in RUTOK of the station's
                                   ; distress call

TOK_NOVA_NAG  = 36                 ; The number in RUTOK of the first of the
                                   ; station's nags. The other four, which get
                                   ; more desperate, are TOK_NOVA_NAG2 on

TOK_NOVA_LATE = 37                 ; The number in RUTOK of "TOO LATE!"

TOK_NOVA_GONE = 38                 ; The number in RUTOK of what our conscience
                                   ; hears if we leave without the station's
                                   ; people

TOK_NOVA_JUMP = 39                 ; The number in RUTOK of the in-flight
                                   ; message as we launch: the sun is going,
                                   ; jump

TOK_NOVA_OFFER = 40                ; The number in RUTOK of the station's plea,
                                   ; which ends in a question

TOK_NOVA_YES  = 41                 ; The number in RUTOK of what the station
                                   ; says to yes

TOK_NOVA_NO   = 42                 ; The number in RUTOK of what the station
                                   ; says to no

TOK_NOVA_PAID = 43                 ; The number in RUTOK of the refugees'
                                   ; thanks, in the new galaxy

TOK_NOVA_NEWS = 44                 ; The number in RUTOK of the news that waits
                                   ; for a commander who left the station's
                                   ; people behind, as far as the number of the
                                   ; dead

TOK_NOVA_NEWS2 = 45                ; The number in RUTOK of the rest of the news

TOK_NOVA_GOOD = 50                 ; The number in RUTOK of the news for a
                                   ; commander who carried the station's people
                                   ; out, which Captain Curruthers has something
                                   ; to say in

TOK_NOVA_NAG2 = 46                 ; The number in RUTOK of the station's second
                                   ; nag, which the third, fourth and fifth
                                   ; follow

CLOAK_KILLS = 11                   ; The high byte of the kill points at which
                                   ; the Cloaking Device is offered: 11 * 256 =
                                   ; 2,816, which is most of the way from Deadly
                                   ; to Elite, and half way between the
                                   ; Supernova's gate and the Thargoid
                                   ; Invasion's. The versions that had this
                                   ; mission counted hyperspace jumps instead
                                   ; (the ZX Spectrum's wants a rank of
                                   ; Competent, a galaxy after the first, and
                                   ; 128 jumps in it), but jumps can be ground
                                   ; out between two neighbours where kill
                                   ; points cannot, and this game's chain
                                   ; already runs on them. A galaxy after the
                                   ; first comes with the chain in any case, as
                                   ; the only way out of the Supernova is the
                                   ; galactic hyperdrive

TOK_CLK_BRIEF = 51                 ; The number in RUTOK of the Cloaking
                                   ; Device's briefing, as far as what Captain
                                   ; Curruthers said of us

TOK_CLK_REST  = 52                 ; The number in RUTOK of the rest of the
                                   ; briefing

TOK_CLK_DONE  = 53                 ; The number in RUTOK of what is said at the
                                   ; station to the commander who brings the
                                   ; device in

TOK_CLK_LOST  = 54                 ; The number in RUTOK of what is said to the
                                   ; one who lost it with the wreck

INV_KILLS   = 14                   ; The high byte of the kill points at which
                                   ; the Thargoid Invasion is offered: 14 * 256
                                   ; = 3,584, which is about half way from
                                   ; Deadly to Elite. (The Master offers mission
                                   ; 1 at 1 and mission 2 at 5)

INV_HOPS    = 3                    ; The most jumps that the invaded system can
                                   ; be from the system where the mission is
                                   ; offered

TOK_INV_BRIEF = 27                 ; The number in RUTOK of the Thargoid
                                   ; Invasion's briefing, as far as what Captain
                                   ; Curruthers said of us. (These numbers have
                                   ; to agree with tools/mission_text.py, which
                                   ; is where the words are)

TOK_INV_REST  = 28                 ; The number in RUTOK of the rest of the
                                   ; briefing

TOK_INV_DONE  = 29                 ; The number in RUTOK of the Thargoid
                                   ; Invasion's debrief

TOK_SAID      = 30                 ; The number in RUTOK of the first of the
                                   ; four things that Captain Curruthers might
                                   ; have said of us

TOK_SAID2     = 55                 ; The number in RUTOK of the first of the
                                   ; other four, which are not next to them, as
                                   ; the Supernova's messages came between

SAID_MASK     = %00000111          ; The mask that turns a random number into a
                                   ; choice of one of the eight

BRIEF_COL   = %11111111            ; The colour that a briefing is printed in,
                                   ; which is the seed's CYAN, as set by BRP for
                                   ; the Master's own briefings

SST         = 2                    ; The seed's ship type for a space station

COU         = 32                   ; The seed's ship type for a Cougar, which is
                                   ; the ship the Cloaking Device is taken from.
                                   ; The Master has one already, as a spawn so
                                   ; rare that few players have seen it: no AI
                                   ; until it is hit, an E.C.M., and a scanner
                                   ; colour of 0, which is to say no blip at
                                   ; all. The seed's own comment says it behaves
                                   ; "like a ship with a cloaking device that
                                   ; hides it from the scanner", and this
                                   ; mission only makes that true

COU_CHANCE  = 85                   ; A cloaked Cougar finds us on an arrival
                                   ; when a random number, 0 to 255, is less
                                   ; than this: 85 is one arrival in three,
                                   ; which keeps the hunt from being long-winded

COU_SPEED   = 18                   ; The speed that the Master gives its own
                                   ; Cougar

COU_AI      = %11111001            ; What the mission's Cougar gets for its AI
                                   ; flag: bit 7 for AI, an aggression of 60 out
                                   ; of 63, and bit 0 for an E.C.M. The Master's
                                   ; own has the same but for bit 7, as it sits
                                   ; still until it is hit; ours is hunting us

FUEL_MARK   = %00010000            ; What a fuel canister in the wreck in the
                                   ; remnant of the Supernova carries in its AI
                                   ; byte: not COU_MARK or the contracts'
                                   ; REC_MARK, bit 7 clear so it has no AI, and
                                   ; bit 0 clear so nothing takes it for a ship
                                   ; with an E.C.M.

REM_FUEL    = 10                   ; The fuel in each of those canisters, in
                                   ; tenths of a light year: Ororra, the nearest
                                   ; system to the remnant, is 0.8 away

REM_PLT     = 4                    ; The seed's PLT, the ship type of an alloy
                                   ; plate

COU_MARK    = %01000000            ; What the canister that holds the cloaking
                                   ; device carries in its AI flag, which is the
                                   ; one byte SFS1 lets us set on a child ship.
                                   ; Every other bit of debris in the game is
                                   ; spawned with a flag of 0, so any non-zero
                                   ; value tells ours apart; bit 7 is clear so
                                   ; the canister has no AI and never runs
                                   ; TACTICS, and bit 0 is clear so nothing
                                   ; takes it for a ship with an E.C.M.

OIL         = 5                    ; The seed's ship type for a cargo canister

TOK_CLK_GOT = 59                   ; The number in RUTOK of the in-flight word
                                   ; as the device comes aboard

CLOAK_DRAIN = 5                    ; What the cloaking device takes from the
                                   ; energy banks every sixteen passes of the
                                   ; main loop, which is every other one of the
                                   ; eight-pass steps on which they would
                                   ; otherwise have recharged (the banks hold on
                                   ; the steps between). From full to the floor
                                   ; is 44 steps, 704 passes, about 35 seconds
                                   ; at the port's 20 passes a second

CLOAK_FLOOR = 32                   ; The energy at which the device switches
                                   ; itself off, an eighth of full, and below
                                   ; which it will not switch on. The drain
                                   ; alone cannot kill us; it leaves us with
                                   ; nothing to soak a hit, which is the gamble

STAT_IND    = 3                    ; The column that the status screen's items
                                   ; print in, an indent of 2 under EQUIPMENT:
                                   ; at column 1 (the Master's is 6)

STAT_COL2   = 23                   ; The column of the second heading, LASERS:.
                                   ; The widest item on the left, Galactic
                                   ; Hyperspace, ends at column 22

STAT_IND2   = 25                   ; The column that the lasers print in, an
                                   ; indent of 2 under their heading. Right
                                   ; Military, the widest, ends at column 38

TOK_CLK_NAME = 60                  ; The number in RUTOK of the device's name,
                                   ; for OUCH's word, which appends DESTROYED

TOK_CLK_ON  = 61                   ; The number in RUTOK of the word as the
                                   ; device goes on

TOK_CLK_OFF = 62                   ; The number in RUTOK of the word as it goes
                                   ; off, however it goes off

COU_FLICK   = %00000011            ; The mask that the main loop counter is read
                                   ; through for the blink: the Cougar is drawn
                                   ; on the passes where the masked bits are
                                   ; zero, so one pass in four, and is not there
                                   ; on the other three

COPS        = 16                   ; The seed's ship type for a Viper, which is
                                   ; what a hostile station launches

THG         = 29                   ; The seed's ship type for a Thargoid, which
                                   ; is what the invaded station launches

INV_HERE_ON = %10000110            ; What inv_here holds in the invaded system
                                   ; while its station stands. Each bit has a
                                   ; reader: bit 7 is tested with BIT and BMI or
                                   ; BPL; bit 6 has to be CLEAR, as it is the
                                   ; "station destroyed" bit that inv_sspr_x16
                                   ; tests with BVC; bit 2 is the hostile flag
                                   ; that inv_newb_x16 masks out for NEWB; and
                                   ; bit 1 is there so that inv_msl_x16's BIT
                                   ; finds a bit in common with both of the
                                   ; values that it is called with

INV_HERE_GONE = %01000000          ; What inv_here holds once we have destroyed
                                   ; the invaded station: bit 6 only, so that
                                   ; every reader but inv_sspr_x16 sees an
                                   ; ordinary system

INV_LAS_SHIFT = 4                  ; How far our laser's power is shifted down
                                   ; before it is taken from the invaded
                                   ; station's energy: 4 is a sixteenth. The
                                   ; station has the most energy that a ship can
                                   ; have, 240, but a military laser takes 23 of
                                   ; it a hit, and would have the fight over at
                                   ; once. At a sixteenth the military laser
                                   ; takes 1, the mining laser 3, and the pulse
                                   ; and beam lasers nothing at all, which is
                                   ; the Constrictor's rule taken further: only
                                   ; the best will do

INV_MSL_DMG = 40                   ; What a missile of ours takes from the
                                   ; invaded station's energy, where it would
                                   ; kill any other ship outright. At 80 a rack
                                   ; of four missiles would be enough. At 40 a
                                   ; rack takes two thirds of the station's 240,
                                   ; less what it recharges, so the rest is for
                                   ; the lasers, while the station is launching
                                   ; Thargoids

INV_THG_MAX = 4                    ; The number of Thargoids that the invaded
                                   ; station keeps in the air: it launches
                                   ; another, within a few seconds, whenever
                                   ; there are fewer. (Each of them can launch
                                   ; Thargons of its own.)

STN_COPS_MAX = 6                   ; The number of Vipers that a hostile station
                                   ; keeps in the air, which is the seed's own
                                   ; number

; ******************************************************************************
;
;       Name: Missions workspace (main memory)
;       Type: Workspace
;   Category: Missions
;    Summary: The parts of the extension that the flight code needs
;
; ------------------------------------------------------------------------------
;
; These are copies. See the deep dive on where the state lives.
;
; ******************************************************************************

.segment "BSS"

TP2:        .res 1                 ; Mission status 2, from X_TP2 in ext_live

.export EQ2                        ; (x16-equip, x16-input: the Stellar
                                   ; Compass is bit 2)
EQ2:        .res 1                 ; The new equipment, from X_EQ2 in ext_live

inv_here:   .res 1                 ; INV_HERE_ON if the present system is the
                                   ; one that the Thargoids have invaded and the
                                   ; mission is in progress; INV_HERE_GONE if we
                                   ; have destroyed the station here, and there
                                   ; is to be no station until we leave;
                                   ; otherwise 0

nova_here:  .res 1                 ; Bit 7 is set while we are in the system
                                   ; whose sun is going supernova, and bit 6
                                   ; when the clock there has run out. Bit 0
                                   ; alone is set when we have left that system
                                   ; without the station's people, until the
                                   ; next tick of the flight loop's clock has
                                   ; shown us what that did

nova_clk:   .res 1                 ; The Supernova's clock, in ticks of 1.6
                                   ; seconds, counting down

msg_tok:    .res 1                 ; The number of the RUTOK token that
                                   ; mess_tok_x16 prints when MESS is given
                                   ; MSG_EXT

cloak_on:   .res 1                 ; Bit 7 is set while the cloaking device is
                                   ; on. Cleared at boot, on every arrival and
                                   ; on every docking, as it is in the BSS,
                                   ; which is power-on noise

cloak_key:  .res 1                 ; Bit 7 is set while the Y key is held, so
                                   ; that a held key toggles the device once and
                                   ; not on every pass

cou_due:    .res 1                 ; Non-zero while a cloaked Cougar is owed to
                                   ; the system we are in and has not been put
                                   ; in the sky yet. cou_arrive sets it on an
                                   ; arrival and cou_make clears it once the
                                   ; ship goes in

inv_type:   .res 1                 ; The type of ship that a hostile station
                                   ; launches in the present system: THG if
                                   ; inv_here is set, otherwise COPS

.segment "CODE"

; ******************************************************************************
;
;       Name: ext_call
;       Type: Subroutine
;   Category: Save and load
;    Summary: Call ext_body in the missions bank
;
; ------------------------------------------------------------------------------
;
; This is the stub for ext_body. It is a subroutine of its own, called by a JSR,
; because the shared bracket returns to the caller of its stub. It is called
; from the docked bank, and the bracket puts that bank back before it returns.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The request:
;
;                         * 1 = the commander is being saved
;
;                         * 2 = a commander has been loaded
;
;                         * 3 = a new game is starting
;
;                         * 4 = the saved commander has been set to the default
;
;                         * 5 = we have just docked, and the Master's own
;                               missions have nothing to say
;
;                         * 6 = we have just come out of hyperspace
;
;                         * 7 = we have destroyed the invaded station
;
;                         * 8 = our E.C.M. jammer has been destroyed
;
;                         * 9 = the Supernova's clock has ticked
;
;                         * 10 = a frame has been drawn, and the star is going
;
;                         * 11 = we have bought a Trumble
;
;                         * 12 = we have destroyed the Cloaking Device's Cougar
;
;                         * 13 = we have scooped the canister it left
;
;                         * 14 = a hull hit has destroyed the cloaking device
;
;                         * 15 = the contracts' spawning section (con_spawn)
;
;                         * 16 = the Stellar Compass has been bought
;
;                         * 17 = a hull hit has destroyed the Stellar Compass
;
;                         * 18 = a hostile station would launch a ship
;
;                         * 19 = a Thargoid scout is due in the invaded system
;
;                         * 20 = we have mis-jumped into witchspace
;
;                         * 21 = the neutron star has beaten, in view
;
;                         * 22 = the neutron star's flash is white, in view
;
;                         * 23 = a commander file is in the buffer: refuse it
;                                if it is docked in the remnant of the
;                                Supernova, as an illegal file is refused
;
;                         * 24 = the data screen is about to print the selected
;                                system's figures: print them zeroed if it is
;                                the remnant of the Supernova
;
;                         * 25 = the data screen is about to print the selected
;                                system's description: print the remnant's if it
;                                is the remnant of the Supernova
;
;                         * 26 = we have come within range of the planet in the
;                                remnant of the Supernova: scatter the wreck
;
; ******************************************************************************

ext_call:

        jsr     bank_call          ; Call ext_body in bank BANK_MISSIONS,
                                   ; returning to our caller when it is done

        .word   ext_body
        .byte   BANK_MISSIONS

; ******************************************************************************
;
;       Name: nova_frame_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: The end of the main flight loop, while the star is going: do the
;             frame's part of the sun's end, and then the stardust
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the sun's end. The main flight loop only comes here
; while nova_arm has pointed its last jump at us, in place of STARS.
;
; ******************************************************************************

nova_frame_x16:

        lda     #10                ; Have the missions bank grow the blast, or
        jsr     ext_call           ; the sun

        jmp     STARS              ; Process the stardust, as the main flight
                                   ; loop was about to

; ******************************************************************************
;
;       Name: nova_mj_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Tell the main game loop whether this is a place where nothing is
;             spawned, which the doomed system is
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the Supernova. The main game loop calls this once in 256
; iterations, in place of the LDA MJ with which its spawning begins, and skips
; the spawning if we return anything but zero.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   MJ, or $FF in the system whose sun is going supernova,
;                       with the Z flag set to match
;
; ******************************************************************************

nova_mj_x16:

        bit     nova_here          ; If bit 7 of nova_here is set, this is the
                                   ; doomed system, so jump to nmj_none

nmj_bmi:                           ; In the remnant of the Supernova, rem_arm
                                   ; makes this BMI a BRA, so nothing is
        bmi     nmj_none           ; spawned there either

        lda     MJ                 ; Return MJ, as the seed's LDA MJ did
        rts

nmj_none:

        lda     #$FF               ; Nothing is spawned here. Return from the
        rts                        ; subroutine

; ******************************************************************************
;
;       Name: rem_vbl
;       Type: Subroutine
;   Category: Missions
;    Summary: The vertical blank's call in the remnant of the Supernova: move
;             the scorched planet's hue on, in the missions bank
;
; ------------------------------------------------------------------------------
;
; The vertical blank in x16-irq calls this through rem_vbl_j, which is a BIT as
; the game has it and which rem_arm makes a JSR in the remnant, so in every
; other system the blank pays four cycles and does nothing. This is the
; interrupt, so it maps the missions bank itself, as the voice maps its own,
; and puts back whatever bank the interrupted code had mapped.
;
; ******************************************************************************

rem_vbl:

        lda     RAM_BANK           ; Store the bank that the interrupted code
        pha                        ; has mapped on the stack

        lda     #BANK_MISSIONS     ; Map the missions bank
        sta     RAM_BANK

        jsr     rem_hue            ; Move the planet's hue on

        pla                        ; Map the interrupted code's bank again
        sta     RAM_BANK

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: nova_tick_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: The flight loop's check on the sun, every 32 iterations: run the
;             Supernova's clock if the sun here is going
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the Supernova. The main flight loop calls this in place
; of the LDA #30 with which it starts to work out the cabin temperature, so we
; return with A = 30. The contracts board's con_frame_x16 rides it too.
;
; ******************************************************************************

nova_tick_x16:

        jsr     con_frame_x16      ; The contracts board's turn first: a message
                                   ; the clock's tick left (a survey's
                                   ; completion)

        lda     nova_here          ; If nova_here is zero, the Supernova has
        beq     @plain             ; nothing to do here, so jump to @plain

        lda     #9                 ; Have the missions bank run the clock
        jsr     ext_call

        bit     nova_here          ; If bit 6 of nova_here is still clear, the
        bvc     @plain             ; clock has not run out, so jump to @plain

        jmp     DEATH              ; We have dawdled, the sun has gone, and so
                                   ; have we. The flight loop kills us from this
                                   ; same place when we fly into the sun, and
                                   ; DEATH resets the stack

@plain:

        lda     #30                ; Set A to 30, the cabin temperature in deep
        rts                        ; space, as the flight loop was about to, and
                                   ; return from the subroutine

; ******************************************************************************
;
;       Name: mess_tok_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Print the token of an in-flight message, which may be one of ours
;
; ------------------------------------------------------------------------------
;
; MESS prints its token twice, once into the buffer to find how long it is, so
; that it can centre it, and once for real, in mes9. Both of those calls to TT27
; come here. To show words of our own, put the number of a token in RUTOK in
; msg_tok and call MESS with A = MSG_EXT.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The standard token to print, or MSG_EXT
;
; ******************************************************************************

mess_tok_x16:

        cmp     #MSG_EXT           ; If this is not a message of ours, jump to
        bne     @std               ; TT27 to print the standard token, as MESS
                                   ; was about to

        lda     con_msg            ; If it is the contracts board's (con_mshow
        beq     :+                 ; sets con_msg), the contracts bank prints
        jmp     con_mess_x16       ; it, returning from the subroutine using a
                                   ; tail call

:

        lda     msg_tok            ; Print our token from RUTOK, returning from
        jmp     DETOK3             ; the subroutine using a tail call

@std:

        jmp     TT27

; ******************************************************************************
;
;       Name: nova_kg_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Tell tnpr whether there is room in the hold, which there is not
;             while the refugees are in it
;
; ------------------------------------------------------------------------------
;
; tnpr is asked whether we can take A more units of a cargo, when we buy and
; when we scoop. It adds up what we have and compares the total with a limit,
; leaving the C flag set if there is no room: CMP #200 for gold, platinum,
; gem-stones and alien items, which are limited by weight, and CMP CRGO for the
; rest, which are limited by the hold. Those two comparisons come here.
;
; With the Supernova's bits at %11 the station's people are aboard, and they
; have the whole hold, so we set the C flag whatever the comparison said.
; tnpr's callers only look at the C flag.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The total that tnpr has added up
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Set if there is no room. A is unchanged
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   nova_crgo_x16       The same for the comparison with CRGO
;
; ******************************************************************************

nova_kg_x16:

        cmp     #200               ; Make tnpr's comparison for a cargo that is
        bra     nova_full          ; limited by weight, and jump to nova_full

nova_crgo_x16:

        clc                        ; Add the tonnes that the contract in hand
        adc     con_rsv            ; has booked in the hold (x16-contracts: its
        bcs     nova_fr            ; cargo, or 255 for a passenger, who has the
                                   ; whole hold, which carries out, and there is
                                   ; no room)

        cmp     CRGO               ; Make tnpr's comparison for a cargo that is
                                   ; limited by the hold

nova_full:

        bcs     nova_fr            ; If there is no room anyway, return from the
                                   ; subroutine

        pha                        ; Set the C flag if the Supernova's bits are
        lda     TP2                ; %11, and clear it if they are anything
        and     #%00000011         ; less, keeping A, which tnpr's callers want
        cmp     #%00000011         ; back
        pla

nova_fr:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: inv_arrive_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: We have come out of hyperspace: work out whether this is the
;             invaded system
;
; ------------------------------------------------------------------------------
;
; TT18 calls this in place of its JSR RES2, straight after hyp1 has made the
; system that we have arrived in the present one. Every jump comes this way, a
; galactic one included. A mis-jump into witchspace does not, which does no
; harm, as there is no station there to be hostile or green.
;
; It is the arrival for the contracts board too: the jump's time goes on the
; game clock here (x16-contracts; a mis-jump's goes on at MJP, con_mj_x16).
;
; ******************************************************************************

inv_arrive_x16:

        lda     #6                 ; Ask the missions bank to set inv_here and
        jsr     ext_call           ; inv_type for the system that we are now in

        lda     #1                 ; Ask the contracts bank to put the jump's
        jsr     con_call           ; time on the game clock (CR_JUMP; QQ8 is
                                   ; still the jump's distance, 0 for a galactic
                                   ; jump)

        jmp     RES2               ; Reset the flight variables, as TT18 was
                                   ; about to, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: inv_newb_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Set the NEWB flags of the station that is being spawned, making
;             it hostile if the Thargoids hold it
;
; ------------------------------------------------------------------------------
;
; NWSPS calls this in place of its STX NEWB, which sets the flags to zero.
; NWSHP then adds the station's default flags to whatever is there, so a
; hostile bit that we set here stays set. X is zero when we are called, and
; NWSPS goes on to use it, so we leave it alone.
;
; ******************************************************************************

inv_newb_x16:

        lda     inv_here           ; Set NEWB to %00000100 (hostile) if this is
        and     #%00000100         ; the invaded system, where inv_here has that
        sta     NEWB               ; bit set, and to zero if it is not

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: inv_launch_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: A hostile station would launch a ship: have the missions bank
;             launch it
;
; ------------------------------------------------------------------------------
;
; TACTICS jumps here in place of its LDA MANY+COPS, with the station in INWK,
; on the one pass in sixteen where a hostile station would launch a ship. The
; count of the ships that are out, the limit on it and the launch itself are in
; the missions bank (inv_launch), which starts the Thargoids' clip as a Thargoid
; comes out of the invaded station. We are jumped to, so the return from the
; bank is the return from TACTICS, as it was from the seed's JMP SFS1.
;
; ******************************************************************************

inv_launch_x16:

        lda     #18                ; Ask the missions bank to launch a ship from
        jmp     ext_call           ; the station if it has fewer out than its
                                   ; limit (inv_launch), returning from the
                                   ; subroutine using a tail call

; ******************************************************************************
;
;       Name: inv_safe_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Tell TACTICS whether a hostile pirate is inside a station's safe
;             zone, which the invaded station's space is not
;
; ------------------------------------------------------------------------------
;
; Inside a safe zone TACTICS takes the aggression from a hostile pirate, and
; it flies off. A Thargoid has the pirate's flag, so the Thargoids that the
; invaded station launched would do just that. This is called in place of the
; LDA SSPR of that rule.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   SSPR, or 0 in the invaded system, with the Z flag set
;                       to match
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   inv_sspr_x16        Tell the main flight loop whether there is a station
;                       already, as it decides every 32 iterations whether to
;                       spawn one: SSPR, or $FF where we have destroyed the
;                       invaded station, so that another does not appear
;
; ******************************************************************************

inv_safe_x16:

        bit     inv_here           ; If bit 7 of inv_here is set, this is the
        bmi     inv_zero           ; invaded system, so jump to inv_zero to say
                                   ; that we are not in a safe zone

inv_ld:

        lda     SSPR               ; Return SSPR, as the seed's LDA SSPR did,
        rts                        ; returning from the subroutine

inv_sspr_x16:

        bit     inv_here           ; If bit 6 of inv_here is clear, we have not
        bvc     inv_ld             ; destroyed a station here, so jump to inv_ld
                                   ; to return SSPR

        lda     #$FF               ; We have, so say that there is a station
        rts                        ; already, and return from the subroutine

inv_zero:

        lda     #0                 ; Say that we are not in a safe zone, and
        rts                        ; return from the subroutine

; ******************************************************************************
;
;       Name: inv_msl_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: A missile of ours has reached its target: if that is the invaded
;             station, take the missile's damage from the station's energy
;
; ------------------------------------------------------------------------------
;
; In this game a station cannot be harmed. Where a missile has reached its
; target, TACTICS compares the missile's AI flag with %10000010, which is a
; missile whose target is in slot 1, the station's, and throws the missile away
; if they match; if they do not, the target is killed outright, whatever it is.
; That comparison is replaced by a call here.
;
; For the invaded station we do neither of those. A station that died to one
; missile would be no fight at all, so the missile takes INV_MSL_DMG from the
; station's energy, and only kills it if that is more than it has left. If the
; station survives, we return as for an ordinary station, and the missile is
; spent: TACTICS destroys it, which is the explosion against the station's hull.
;
; BIT sets the Z flag if A AND inv_here is zero. A is %10000010 here (and SST,
; %00000010, in inv_sst_x16), and INV_HERE_ON has bit 1 set for this, so the
; result is non-zero in the invaded system with its station standing, and zero
; when inv_here is 0 or INV_HERE_GONE.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The missile's AI flag
;
;   V(1 0)              The address of the target's data block
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   Z flag              Set if the missile is to be thrown away, clear if it is
;                       to kill its target
;
; ******************************************************************************

inv_msl_x16:

        cmp     #%10000010         ; If the missile's target is not the station,
        bne     @r                 ; return from the subroutine with the Z flag
                                   ; clear, so the target is killed

        bit     inv_here           ; If this is not the invaded station, return
        beq     @r                 ; from the subroutine with the Z flag set, so
                                   ; the missile is thrown away

        ldy     #35                ; Take the missile's damage from the
        lda     (V),y              ; station's energy, which is byte #35 of its
        sec                        ; data block. If that leaves less than
        sbc     #INV_MSL_DMG       ; nothing, jump to @kill
        bcc     @kill

        sta     (V),y              ; The station survives, so store its energy

        lda     #0                 ; Set the Z flag, so that the missile is
        rts                        ; spent, and return from the subroutine

@kill:

        lda     #1                 ; Clear the Z flag, so that TACTICS kills the
                                   ; station as it would any other ship

@r:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: inv_sst_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Our laser has hit a ship: if that is the invaded station, let it
;             take the damage, but only a sixteenth of it
;
; ------------------------------------------------------------------------------
;
; Where our laser has hit a ship, the main flight loop compares the ship's type
; with SST and skips the damage if they match, "as we can't destroy a space
; station". That comparison is replaced by a call here. For the invaded station
; we let the damage through, having shifted the laser's power down by
; INV_LAS_SHIFT places first (see there for why). The flight loop does the same
; thing itself a few instructions later, for the Constrictor and the Cougar,
; which take a quarter. If the shift leaves no power at all, the last LSR sets
; the Z flag, and the station is not harmed.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The type of the ship that our laser has hit
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   Z flag              Set if this is a station that our laser cannot harm. A
;                       is unchanged, for the flight loop's next comparison
;
; ******************************************************************************

inv_sst_x16:

        cmp     #SST               ; If the ship is not a station, return from
        bne     @r                 ; the subroutine with the Z flag clear

        bit     inv_here           ; If this is not the invaded station, return
        beq     @r                 ; from the subroutine with the Z flag set,
                                   ; and our laser does nothing (see inv_msl_x16
                                   ; for how this BIT works)

.repeat INV_LAS_SHIFT

        lsr     LAS                ; Shift the laser's power down

.endrepeat

@r:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: inv_kill_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: A station is being taken out of the bubble: if it is the invaded
;             one and we have killed it, the mission's deed is done
;
; ------------------------------------------------------------------------------
;
; KS4 is where KILLSHP sends a station, to put the sun back in its slot, and it
; is reached both when a station has been killed and when we have flown out of
; its range. The flight loop is working on the station when it gets here, so
; the station's byte #31 is in INWK, and bit 7 of it says which. KS4 calls this
; in place of its JSR ZINF, which is what would clear INWK.
;
; ******************************************************************************

inv_kill_x16:

        bit     inv_here           ; If this is not the invaded system with its
        bpl     @z                 ; station standing, jump to @z

        bit     INWK+31            ; If bit 7 of the station's byte #31 is
        bpl     @z                 ; clear, it has not been killed, and we have
                                   ; only flown out of its range, so jump to @z

        lda     #7                 ; We have destroyed the invaded station, so
        jsr     ext_call           ; tell the missions bank

@z:

        jmp     ZINF               ; Reset the INWK workspace, as KS4 was about
                                   ; to, returning from the subroutine using a
                                   ; tail call

; ******************************************************************************
;
;       Name: jam_lost_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Our E.C.M. system has been destroyed: if it was the E.C.M.
;             jammer, that has gone too
;
; ------------------------------------------------------------------------------
;
; OUCH calls this at ou2, where it has just set ECM to zero and is about to
; print "E.C.M.SYSTEM DESTROYED", in place of the LDA #108 that loads the
; message's token. The message is left as it is: the jammer is the ship's
; E.C.M. system, and that is what has been destroyed.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   108, the token for OUCH's message
;
; ******************************************************************************

jam_lost_x16:

        lda     EQ2                ; If bit 0 of the new equipment is clear, we
        lsr     a                  ; did not have the jammer, so jump to @m
        bcc     @m

        lda     #8                 ; Tell the missions bank that the jammer has
        jsr     ext_call           ; been destroyed, which clears its bit in the
                                   ; extension and in main memory

@m:

        lda     #108               ; Set A to recursive token 108
        rts                        ; ("E.C.M.SYSTEM"), as OUCH was about to, and
                                   ; return from the subroutine

; ******************************************************************************
;
;       Name: inv_ze_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: The main game loop is about to spawn pirates or a bounty hunter:
;             in the invaded system, spawn a Thargoid scout instead
;
; ------------------------------------------------------------------------------
;
; Part 4 of the main game loop calls this in place of the JSR Ze at LABEL_2,
; which it reaches when it has decided, by the system's government and the luck
; of the draw, that something hostile is to turn up. Ze sets INWK up for the
; new ship and returns a random number, which the loop uses to choose between a
; pack of pirates and a lone bounty hunter.
;
; A system that the Thargoids hold has neither. What turns up there is one
; Thargoid, without the Thargon that GTHG gives it elsewhere (it will launch
; its own), and at the rate at which the system would have had pirates. The
; missions bank puts it in the sky (inv_scout), and starts the Thargoids' clip
; as it arrives. We then go back to the top of the main loop, as the loop does
; itself when it has spawned its pirates. That abandons our return address,
; which does no harm, as the first thing that MLOOP does is to reset the stack.
;
; ******************************************************************************

inv_ze_x16:

        jsr     Ze                 ; Set INWK up for the new ship, as the loop
                                   ; was about to, which also sets A to a random
                                   ; number

        bit     inv_here           ; If this is the invaded system, jump to
        bmi     @scout             ; @scout

        rts                        ; It is not, so return from the subroutine
                                   ; for the loop to spawn its pirates (A is
                                   ; still Ze's random number; the loop does not
                                   ; look at the flags)

@scout:

        lda     #19                ; Ask the missions bank to add one Thargoid
        jsr     ext_call           ; to our local bubble of universe, at the
                                   ; place that Ze has set up in INWK
                                   ; (inv_scout)

        jmp     MLOOP              ; Go back to the top of the main loop, which
                                   ; resets the stack

; ******************************************************************************
;
;       Name: jam_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: A ship is about to set off its E.C.M. against our missile: stop
;             it if we have the E.C.M. jammer
;
; ------------------------------------------------------------------------------
;
; TACTICS jumps here in place of its JMP ECBLB2. That jump is in the tactics of
; a missile of ours that is closing on a ship with an E.C.M., and it is taken
; in one iteration in sixteen, which is the chance that the ship notices. It is
; the only place where a ship other than ours sets off an E.C.M., so this is
; all that the jammer has to do. Our own E.C.M. is not affected.
;
; ******************************************************************************

jam_x16:

        lda     EQ2                ; If bit 0 of the new equipment is clear, we
        lsr     a                  ; do not have the jammer, so jump to @ecm
        bcc     @ecm

        jmp     TA19               ; We do, so the E.C.M. does not fire, and the
                                   ; missile's tactics go on as they do when the
                                   ; target has no E.C.M.

@ecm:

        jmp     ECBLB2             ; Set off the E.C.M., as TACTICS was about to

; ******************************************************************************
;
;       Name: cou_draw_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Draw the ship the flight loop is working on, unless it is the
;             cloaked Cougar on one of the passes where it cannot be seen
;
; ------------------------------------------------------------------------------
;
; The Cougar of the Cloaking Device mission flickers in and out of sight, as
; the ships of this mission did in the version that had it. There is nothing to
; it but not drawing the ship: the port clears the band of the back buffer that
; was drawn into and redraws it every frame, and LSCLR, the BBC's erase, is a
; bare RTS here, so a ship that is not drawn on a pass simply is not there, and
; the next pass draws it as though nothing had happened.
;
; This is NOT in the flight loop unless the mission put a Cougar in the sky:
; cou_arm writes this routine's address into the operand of the loop's one call
; to LL9 and cou_disarm writes LL9's back, so the instruction is the seed's own
; until the moment it is wanted (the Supernova's frame hook works the same way,
; see nova_arm). While it is armed it costs eleven cycles a ship a pass, which
; is a thirtieth of one per cent of a frame with a full sky.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   INWK                The ship to draw, as LL9 takes it
;
;   TYPE                Its type
;
; ******************************************************************************

cou_draw_x16:

        lda     TYPE               ; If this is not a Cougar, jump to @draw to
        cmp     #COU               ; draw it as the flight loop meant to
        bne     @draw

        lda     MCNT               ; The main loop counter is the blink. If any
        and     #COU_FLICK         ; of the masked bits are set, which they are
        bne     @gone              ; on three passes in four, return without
                                   ; drawing: the Cougar is not there this time

@draw:

        jmp     LL9                ; Draw the ship, returning from the
                                   ; subroutine using a tail call

@gone:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_spawn_x16
;       Type: Subroutine
;   Category: Contracts
;    Summary: The flight loop's spawning section: the job's target, courier or
;             canister into the sky, if wanted and not there, or a hunted
;             contract's pursuers at the jump's exit
;
; ------------------------------------------------------------------------------
;
; cou_spawn_x16 calls this first, every time the section runs. The spawning it
; asks for (con_spawn) is in the missions bank, with this, for the contracts
; bank's room; the contracts' state it reads is in main memory.
;
; ******************************************************************************

con_spawn_x16:

        lda     con_here           ; If this is not the destination system of a
        and     #CH_SPAWN          ; job with something to put in the sky (the
        beq     :+                 ; job's end clears the flag), return from the
                                   ; subroutine

        lda     con_tgt            ; If the job's target, courier or canister is
        bne     :+                 ; in the sky, return from the subroutine
                                   ; (pursuers are not tracked, and come while
                                   ; CH_HUNT is set)

        lda     #15                ; Have the missions bank put it in the sky
        jmp     ext_call           ; (con_spawn), returning from the subroutine
                                   ; using a tail call

:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: cou_spawn_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Put the cloaked Cougar in the sky if one is owed to this system,
;             and then do what the spawning section was about to
;
; ------------------------------------------------------------------------------
;
; This stands on the JSR DORND at the head of the main loop's spawning section,
; which is reached once in 256 iterations and not at all in witchspace, so the
; Cougar arrives within thirteen seconds of the jump and often sooner. The
; random number the section wanted is still returned, as the asteroid roll that
; follows reads it. The contracts board's con_spawn_x16 rides it too.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A, X                Random numbers, as DORND leaves them
;
; ******************************************************************************

cou_spawn_x16:

        jsr     con_spawn_x16      ; The contracts board's turn first: a
                                   ; bounty's target, if one is wanted here

        lda     cou_due            ; If no Cougar is owed to this system, jump
        beq     @none              ; to @none

        jsr     cou_make           ; Put one in the sky

@none:

        jmp     DORND              ; Set A and X to random numbers, as the
                                   ; spawning section asked for, returning from
                                   ; the subroutine using a tail call

; ******************************************************************************
;
;       Name: cou_make
;       Type: Subroutine
;   Category: Missions
;    Summary: Spawn the mission's Cougar and arm its flicker
;
; ------------------------------------------------------------------------------
;
; Ze sets INWK up for a fairly aggressive ship a fair distance off, which is
; what the seed uses for pirates, and then we give it the Master's own numbers
; for a Cougar with its AI switched on. It keeps the Cougar's blueprint, and
; with it a scanner colour of 0, which the port honours (see blip_scacol in
; x16-dash), so nothing of it shows on the scanner either.
;
; If there is no room in the sky the ship is not added and cou_due is left set,
; so the next time the spawning section comes round we try again.
;
; ******************************************************************************

cou_make:

        lda     TP2                ; If the Cloaking Device's two bits of the
        and     #%00001100         ; mission status are not %01, the mission is
        cmp     #%00000100         ; not in progress and nothing should go into
        bne     cou_r              ; the sky. cou_due is in the BSS, which is
                                   ; power-on noise until something writes it,
                                   ; and this is what stands between that noise
                                   ; and a Cougar in a commander's first hour of
                                   ; play

        jsr     Ze                 ; Set INWK up for a fairly aggressive ship a
                                   ; fair distance off

        lda     #COU_SPEED         ; Give it the speed the Master gives its own
        sta     INWK+27            ; Cougar

        lda     #COU_AI            ; And an E.C.M., an aggression of 60 out of
        sta     INWK+32            ; 63, and its AI switched on: this one is
                                   ; hunting us

        lda     #COU               ; Add a Cougar to our local bubble of
        jsr     NWSHP              ; universe, and if there was no room for it,
        bcc     cou_r              ; return from the subroutine with cou_due
                                   ; still set, to try again next time

        stz     cou_due            ; It is in the sky, so it is no longer owed

                                   ; Fall through into cou_arm to put the
                                   ; flicker in the flight loop

; ******************************************************************************
;
;       Name: cou_arm
;       Type: Subroutine
;   Category: Missions
;    Summary: Put the Cougar's flicker into the flight loop, or take it out
;
; ------------------------------------------------------------------------------
;
; The flight loop draws each ship with one JSR, at cou_jsr. cou_arm points it
; at cou_draw_x16 and cou_disarm points it back at LL9, so the loop runs the
; seed's own instruction whenever there is no cloaked Cougar to hide. This is
; the same trick as nova_arm, which the Supernova uses on the loop's JMP STARS.
;
; ******************************************************************************

cou_arm:

        lda     #<cou_draw_x16     ; Point the operand of the flight loop's
        ldx     #>cou_draw_x16     ; ship-draw call at cou_draw_x16
        bra     cou_point

cou_disarm:

        lda     #<LL9              ; Point it at LL9, which is what the seed has
        ldx     #>LL9              ; there

cou_point:

        sta     cou_jsr+1          ; Write the address into the operand
        stx     cou_jsr+2

cou_r:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: cloak_key_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Read the Y key for the cloaking device, then the E.C.M. key for
;             the flight loop
;
; ------------------------------------------------------------------------------
;
; This stands on the flight loop's LDA KY17, the read of the E.C.M. key, and
; ends with that read. Y toggles the device, on a press rather than while held,
; which the latch in cloak_key sees to. It will not go on below the floor, as
; there is nothing to run it on. The word on going on is said here; the word on
; going off is cloak_off's, which every way of going off runs through.
;
; ******************************************************************************

cloak_key_x16:

        lda     KY_Y               ; If Y is not being pressed, jump to @up to
        beq     @up                ; clear the latch

        bit     cloak_key          ; If Y was already being pressed on the last
        bmi     @ecm               ; pass, jump to @ecm: a held key toggles once

        dec     cloak_key          ; Set bit 7 of the latch (it was zero)

        lda     EQ2                ; If bit 1 of the new equipment is clear, we
        and     #%00000010         ; have no cloaking device, so jump to @ecm
        beq     @ecm

        bit     cloak_on           ; If the device is on, jump to @off to switch
        bmi     @off               ; it off

        lda     ENERGY             ; If our energy is below the floor, jump to
        cmp     #CLOAK_FLOOR       ; @ecm: it will not go on
        bcc     @ecm

        lda     QQ22+1             ; If a hyperspace countdown is running, jump
        bne     @ecm               ; to @ecm: the engines have all the power
                                   ; there is

        dec     cloak_on           ; Set bit 7 of cloak_on (it was zero): the
                                   ; device is on

        jsr     sys_pal_refresh    ; Space goes a deep blue: the backdrop is
                                   ; repainted with the rest of the system's
                                   ; entries

        ldx     #TOK_CLK_ON        ; Say so, and jump to @ecm
        jsr     cloak_say
        bra     @ecm

@off:

        jsr     cloak_off          ; Switch it off, which says so, and jump to
        bra     @ecm               ; @ecm

@up:

        stz     cloak_key          ; Y is up, so clear the latch

@ecm:

        lda     KY17               ; Set A to the E.C.M. key's flag, as the
        rts                        ; flight loop was about to, and return from
                                   ; the subroutine

; ******************************************************************************
;
;       Name: cloak_off
;       Type: Subroutine
;   Category: Missions
;    Summary: Switch the cloaking device off, if it is on, and say so
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   cloak_say           Show token X from RUTOK as an in-flight message
;
;   cloak_r             Contains an RTS
;
; ******************************************************************************

cloak_off:

        bit     cloak_on           ; If the device is not on, return from the
        bpl     cloak_r            ; subroutine

        jsr     cloak_dark         ; It is off, and space is its own colour
                                   ; again

        ldx     #TOK_CLK_OFF       ; Say so, falling through into cloak_say

cloak_say:

        stx     msg_tok            ; Show token X from RUTOK as an in-flight
        lda     #MSG_EXT           ; message, returning from the subroutine
        jmp     MESS               ; using a tail call

cloak_r:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: cloak_dark
;       Type: Subroutine
;   Category: Missions
;    Summary: Switch the cloaking device off without a word, and give space its
;             own colour back
;
; ******************************************************************************

cloak_dark:

        stz     cloak_on           ; The device is off

        jmp     sys_pal_refresh    ; Repaint the backdrop with the rest of the
                                   ; system's entries, which is black, or
                                   ; crimson where the sun is going, returning
                                   ; from the subroutine using a tail call

; ******************************************************************************
;
;       Name: cloak_drain_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Drain the energy banks for the cloaking device, or recharge them
;             as the flight loop was about to
;
; ------------------------------------------------------------------------------
;
; This stands on the ADC ENERGY of the flight loop's recharge, which runs every
; eight passes: SEC, LDA ENGY, ADC ENERGY, BCS paen1, STA ENERGY. It is entered
; with A = ENGY and the C flag set, and the flight loop stores A in ENERGY if it
; returns with the C flag clear. With the device off it does the addition. With
; it on, the banks lose CLOAK_DRAIN instead, down to the floor, where the device
; switches itself off and the banks are left as they are.
;
; ******************************************************************************

cloak_drain_x16:

        bit     cloak_on           ; If the device is on, jump to @drain
        bmi     @drain

        adc     ENERGY             ; Set A = ENGY + ENERGY + 1, as the flight
        rts                        ; loop was about to, and return from the
                                   ; subroutine with the C flag as the addition
                                   ; leaves it

@drain:

        lda     MCNT               ; This is one of the eight-pass steps (bits
        and     #%00001000         ; 0-2 of the counter are zero), and bit 3
        bne     @hold              ; tells the two kinds apart: if it is set,
                                   ; jump to @hold, as the banks drain on every
                                   ; other step only

        lda     ENERGY             ; Set A = ENERGY - CLOAK_DRAIN
        sec
        sbc     #CLOAK_DRAIN

        cmp     #CLOAK_FLOOR       ; If that is below the floor, jump to @floor
        bcc     @floor

        clc                        ; Return from the subroutine with the C flag
        rts                        ; clear, so that the flight loop stores A in
                                   ; ENERGY

@floor:

        jsr     cloak_off          ; The device switches itself off, and says so

@hold:

        sec                        ; Return from the subroutine with the C flag
        rts                        ; set, so that the flight loop leaves ENERGY
                                   ; as it is

; ******************************************************************************
;
;       Name: cloak_seen_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Is our ship in a hostile ship's line of fire? Not while cloaked
;
; ------------------------------------------------------------------------------
;
; This stands on TACTICS's CPX #160, which is followed by BCC TA4: X is the dot
; product of the hostile ship's nose and the line to us, and below 160 we are
; not in its line of fire, so it neither fires nor hits. With the device on
; the answer is always no, and the ship flies on as ever, just unable to find
; us. The rest of TACTICS is untouched, so it still turns towards where we are.
;
; ******************************************************************************

cloak_seen_x16:

        bit     cloak_on           ; If the device is on, jump to @hid
        bmi     @hid

        cpx     #160               ; Set the C flag as TACTICS was about to, and
        rts                        ; return from the subroutine

@hid:

        clc                        ; Clear the C flag: we are not in its line of
                                   ; fire
        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: cloak_ecma_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Is an E.C.M. going off, which stops a ship launching at us? While
;             cloaked, the answer is always yes
;
; ------------------------------------------------------------------------------
;
; This stands on the LDA ECMA in TACTICS's missile launch, which is followed by
; BNE TA3. A Thargoid's Thargons come through the same gate, so nothing is
; launched at a cloaked ship.
;
; ******************************************************************************

cloak_ecma_x16:

        lda     ECMA               ; Set A to the E.C.M. flag, or to non-zero if
        ora     cloak_on           ; the device is on, and return from the
        rts                        ; subroutine

; ******************************************************************************
;
;       Name: cloak_las_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Offensive action switches the cloaking device off: the laser, a
;             missile, the energy bomb
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   cloak_msl_x16       Stands on the flight loop's JSR FRMIS
;
;   cloak_bomb_x16      Stands on the flight loop's ASL BOMB
;
;   cloak_hyp_x16       Stands on wW2's STA QQ22+1, the start of a hyperspace
;                       countdown of either kind (all power to the
;                       engines)
;
; ******************************************************************************

cloak_las_x16:

        jsr     cloak_off          ; Switch the device off, if it is on

        jmp     LASNO              ; Make the sound of our laser firing, as the
                                   ; flight loop was about to, returning from
                                   ; the subroutine using a tail call

cloak_msl_x16:

        jsr     cloak_off          ; Switch the device off, if it is on

        jmp     FRMIS              ; Fire the missile, as the flight loop was
                                   ; about to, returning from the subroutine
                                   ; using a tail call

cloak_hyp_x16:

        sta     QQ22+1             ; Start the countdown, as wW2 was about to: A
                                   ; is the number that is shown on the screen

        jmp     cloak_off          ; Switch the device off, if it is on: all
                                   ; power to the engines. Returning from the
                                   ; subroutine using a tail call

cloak_bomb_x16:

        lda     BOMB               ; If we have no energy bomb, jump to @asl:
        beq     @asl               ; the key does nothing, so nor do we

        jsr     cloak_off          ; Switch the device off, if it is on

@asl:

        asl     BOMB               ; Set the bomb off, as the flight loop was
        rts                        ; about to, and return from the subroutine

; ******************************************************************************
;
;       Name: cloak_ouch_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: A hull hit can destroy the cloaking device
;
; ------------------------------------------------------------------------------
;
; This stands on OUCH's CPX #22, which is followed by BCS out: OUCH has rolled
; X, and 0 to 21 are the cargo and equipment in QQ20 it can destroy. 22 is the
; device, which is not in QQ20, so its case is done here, as OUCH does the
; rest of them: not if a message is up already, then the loss, the word with
; DESTROYED after it, and the C flag set to take OUCH out. As with the jammer,
; it can be destroyed, and there is no refit.
;
; ******************************************************************************

cloak_ouch_x16:

        cpx     #22                ; If X is below 22, return from the
        bcc     cloak_r            ; subroutine with the C flag clear: one of
                                   ; OUCH's own

        beq     @cloak             ; If X is 22, jump to @cloak: the device

        cpx     #23                ; If X is above 23, jump to @out
        bne     @out

                                   ; X is 23: the Stellar Compass, which OUCH
                                   ; can destroy like the rest

        lda     EQ2                ; If bit 2 of the new equipment is clear, we
        and     #%00000100         ; have no star compass to lose, so jump to
        beq     @out               ; @out

        lda     DLY                ; If there is already an in-flight message
        bne     @out               ; on-screen, jump to @out, as OUCH would

        lda     #17                ; Tell the missions bank that the compass is
        jsr     ext_call           ; destroyed, which clears its bit and its
                                   ; toggle

        ldy     #3                 ; Set bit 1 of de, so that MESS appends
        sty     de                 ; DESTROYED

        ldx     #TOK_SSC_NAME      ; Show the compass's name, and DESTROYED
        jsr     cloak_say          ; after it

        bra     @out               ; Jump to @out

@cloak:

        lda     EQ2                ; If bit 1 of the new equipment is clear, we
        and     #%00000010         ; have no cloaking device to lose, so jump to
        beq     @out               ; @out

        lda     DLY                ; If there is already an in-flight message
        bne     @out               ; on-screen, jump to @out, as OUCH would

        lda     #14                ; Tell the missions bank that the device is
        jsr     ext_call           ; destroyed, which clears its bit

        jsr     cloak_dark         ; It is off, and space is its own colour
                                   ; again, without the word for that: DESTROYED
                                   ; is the word

        ldy     #3                 ; Set bit 1 of de, so that MESS appends
        sty     de                 ; DESTROYED

        ldx     #TOK_CLK_NAME      ; Show the device's name, and DESTROYED after
        jsr     cloak_say          ; it

@out:

        sec                        ; Return from the subroutine with the C flag
        rts                        ; set, which takes OUCH out

; ******************************************************************************
;
;       Name: cou_mine
;       Type: Subroutine
;   Category: Missions
;    Summary: Is the wreck we are scattering the mission's Cougar?
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Set if the ship that has just been destroyed is a Cougar
;                       and the Cloaking Device is in progress
;
; ******************************************************************************

cou_mine:

        lda     TYPE               ; If the ship that has just been destroyed is
        cmp     #COU               ; not a Cougar, jump to cou_nw
        bne     cou_nw

        lda     TP2                ; If the Cloaking Device's two bits of the
        and     #%00001100         ; mission status are %01, return with the C
        cmp     #%00000100         ; flag set, which the comparison has already
        beq     cou_wr             ; done

cou_nw:

        clc                        ; This is somebody else's wreck

cou_wr:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: cou_plt_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Scatter a wreck's alloy plates, unless the wreck is the Cougar's
;
; ******************************************************************************

cou_plt_x16:

        jsr     cou_mine           ; If this is the mission's Cougar, return
        bcs     cou_wr             ; without scattering anything: it leaves one
                                   ; canister and nothing else

        jmp     SPIN               ; Scatter the plates, as the flight loop
                                   ; meant to, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: cou_oil_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Scatter a wreck's cargo canisters, or leave the one that holds
;             the cloaking device
;
; ------------------------------------------------------------------------------
;
; The version that had this mission left "a single cargo canister, as opposed
; to the 2 alloys normally released as debris", and so does this. The canister
; is marked in the one byte SFS1 lets us choose, its AI flag, and cou_scoop_x16
; knows it by that. The mission's deed is done here rather than at the scoop:
; the Cougar is dead either way, and the commander who loses the canister is
; still owed the word at the station for killing it.
;
; ******************************************************************************

cou_oil_x16:

        jsr     cou_mine           ; If this is somebody else's wreck, jump to
        bcc     @plain             ; @plain

        lda     #12                ; Tell the missions bank that the Cougar is
        jsr     ext_call           ; dead

        jsr     cou_disarm         ; Take the flicker back out of the flight
                                   ; loop: there is nothing left to hide

        lda     #COU_MARK          ; Leave one cargo canister, with the device
        ldx     #OIL               ; in it
        jmp     SFS1               ; Returning from the subroutine using a tail
                                   ; call

@plain:

        jmp     SPIN               ; Scatter the canisters, as the flight loop
                                   ; meant to, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: cou_scoop_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Give a scooped canister its contents, which for the one the
;             Cougar left is the cloaking device, and for a recovery
;             contract's is the contracts board's business
;
; ------------------------------------------------------------------------------
;
; The device takes nothing out of the hold. A commander who has just spent ten
; minutes on the hardest ship in the game should not lose its prize to a full
; hold, so this leaves the flight loop before the part that asks for room.
;
; ******************************************************************************

cou_scoop_x16:

        lda     INWK+32            ; If this is the canister the Cougar left,
        cmp     #COU_MARK          ; jump to cou_got
        beq     cou_got

        cmp     #REC_MARK          ; If it is a recovery contract's canister,
        bne     :+                 ; the contracts board takes it
        jmp     con_scoop_x16      ; (x16-contracts' con_scoop_x16), returning
                                   ; from the subroutine using a tail call

:

        cmp     #FUEL_MARK         ; If it is one of the fuel canisters in the
        beq     rem_fuel_got       ; wreck in the remnant of the Supernova, jump
                                   ; to rem_fuel_got


        jmp     DORND              ; Anything else is the flight loop's own
                                   ; business, a random market item: set A and X
                                   ; to random numbers, returning from the
                                   ; subroutine using a tail call

cou_got:

        lda     #13                ; Tell the missions bank that the device is
        jsr     ext_call           ; aboard

        ldx     #TOK_CLK_GOT       ; Say so, in flight
        stx     msg_tok
        lda     #MSG_EXT
        jsr     MESS

        asl     NEWB               ; Set bit 7 of the canister's flags, which is
        sec                        ; what the flight loop does to an item that
        ror     NEWB               ; has been taken

        jmp     MA65               ; Rejoin the flight loop past the collision
                                   ; checks, leaving this routine's return
                                   ; address on the stack: MLOOP sets the stack
                                   ; pointer back to $FF on every pass, which is
                                   ; how the seed's own jumps out of this loop
                                   ; work

; ******************************************************************************
;
;       Name: rem_fuel_got
;       Type: Subroutine
;   Category: Missions
;    Summary: Pour a fuel canister from the wreck in the remnant of the
;             Supernova into the tank
;
; ------------------------------------------------------------------------------
;
; There is no station in the remnant to buy fuel from, so two of the wreck's
; canisters hold fuel, REM_FUEL tenths of a light year each, which is enough to
; reach Ororra, the nearest system. It goes straight into the tank, capped at
; the full tank, and takes nothing out of the hold, so a full hold cannot leave
; us stranded. We are told of it as a scooped item is named, in flight: "FUEL",
; recursive token 105. Scooping needs fuel scoops, as for any canister.
;
; ******************************************************************************

rem_fuel_got:

        lda     QQ14               ; Set A = the fuel level + REM_FUEL, at most
        clc                        ; 70, a full tank of 7.0 light years
        adc     #REM_FUEL
        cmp     #70
        bcc     :+
        lda     #70

:

        sta     QQ14               ; Store the new fuel level

        lda     #105               ; Show recursive token 105 ("FUEL") as an
        jsr     MESS               ; in-flight message, as a scooped item is
                                   ; named

        asl     NEWB               ; Set bit 7 of the canister's flags, which is
        sec                        ; what the flight loop does to an item that
        ror     NEWB               ; has been taken

        jmp     MA65               ; Rejoin the flight loop past the collision
                                   ; checks, as cou_got does

; ******************************************************************************
;
;       Name: rem_wreck_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: The main flight loop's call where the station would be added, in
;             the remnant of the Supernova: scatter the wreck instead
;
; ------------------------------------------------------------------------------
;
; rem_arm points the JSR NWSPS at stn_nwsps here, and rem_wreck (request 26)
; makes it a BIT once the wreck is in the sky.
;
; ******************************************************************************

rem_wreck_x16:

        lda     #26                ; Scatter the wreck (request 26), returning
        jmp     ext_call           ; from the subroutine using a tail call

; ******************************************************************************
;
;       Name: Missions bank header
;       Type: Variable
;   Category: Missions
;    Summary: The load address of the missions bank
;
; ******************************************************************************

.segment "MISSHDR"

        .word   $A000              ; The two-byte header of MISSION.BIN, which
                                   ; tells the KERNAL's LOAD where to put the
                                   ; rest of the file. $A000 is the start of the
                                   ; banked RAM window

; ******************************************************************************
;
;       Name: ext_live
;       Type: Workspace
;   Category: Save and load
;    Summary: The live copy of the extension
;
; ------------------------------------------------------------------------------
;
; This follows the code in the bank's RAM but is not part of MISSION.BIN, so it
; holds whatever was last left there until the first new game fills it in.
;
; ******************************************************************************

.segment "MISSBSS"

ext_live:   .res EXT_LEN           ; The extension as it stands in the game
                                   ; being played. The version and the checksum
                                   ; in this copy mean nothing; they are stamped
                                   ; on the saved copy when it is made

e_s1:       .res 1                 ; The first byte of the checksum that ext_sum
                                   ; has just calculated

e_s2:       .res 1                 ; The second byte of that checksum

d_seed:     .res 6                 ; The seeds of the system that inv_scan is
                                   ; looking at, twisted up from those of system
                                   ; 0

d_n:        .res 1                 ; The number of the system that inv_scan is
                                   ; looking at

d_px:       .res 1                 ; The galactic x-coordinate of the system
                                   ; that the walk has reached, which inv_scan
                                   ; looks for jumps from

d_py:       .res 1                 ; The galactic y-coordinate of that system

d_bx:       .res 1                 ; The galactic x-coordinate of the best
                                   ; system that inv_scan has found

d_by:       .res 1                 ; The galactic y-coordinate of that system

d_best:     .res 1                 ; How far the walk has come from the system
                                   ; that it started at, as a score (see
                                   ; inv_scan)

d_found:    .res 1                 ; Non-zero if inv_scan has found a system
                                   ; that is further out than d_best

d_hops:     .res 1                 ; The number of jumps that the walk has left

d_t:        .res 1                 ; Temporary storage

d_t1:       .res 1                 ; Temporary storage

b_r:        .res 2                 ; The blast's radius, in 256ths of a pixel,
                                   ; so the high byte is the radius

b_step:     .res 2                 ; What the radius grows by each frame

b_t:        .res 3                 ; Temporary storage, for a coordinate of the
                                   ; sun's while it is scaled

d_news:     .res 1                 ; Which news nova_news is showing: 0 for the
                                   ; bad, non-zero for the good

d_keep:     .res 6                 ; The selected system's seeds, kept while
                                   ; nova_news borrows QQ15 to print another
                                   ; system's name

sp_slot:    .res 1                 ; con_spawn: the first empty slot, which
                                   ; NWSHP takes

sp_n:       .res 1                 ; con_spawn: the pursuers still to come;
                                   ; con_say: the event's first line

rem_axis:   .res 1                 ; The angle of the neutron star's beams, in
                                   ; 128ths of a turn (bits 0 to 6), which
                                   ; rem_tock turns on at each beat (any value
                                   ; at power-on will do)

rb_len:     .res 1                 ; rem_beams: the length of the beams

rb_dh:      .res 1                 ; rem_beams: the high byte of the offset
                                   ; that rbm_mul returns

rb_sg:      .res 1                 ; rbm_mul: the sign of the sine in bit 7

rl_min:     .res 1                 ; rem_lod: the distance of the nearest
                                   ; system found so far

rl_half:    .res 1                 ; rem_lod: half the x-distance of the system
                                   ; being looked at

rl_sys:     .res 1                 ; rem_lod: the number of the nearest system
                                   ; found so far

rh_step:    .res 1                 ; rem_hue: the step through the drift of the
                                   ; scorched planet's hue, 0 to 15 in bits 0
                                   ; to 3 (any value at power-on will do)

rh_wait:    .res 1                 ; rem_hue: the vertical blanks left until the
                                   ; next step

rw_at:      .res 9                 ; rem_wreck: the point where the station
                                   ; would have been, the coordinates of INWK
                                   ; as the main flight loop left them

rw_n:       .res 1                 ; rem_wreck: the pirates still to come

.segment "MISSBANK"

; ******************************************************************************
;
;       Name: ext_saved
;       Type: Variable
;   Category: Save and load
;    Summary: The last saved copy of the extension
;
; ------------------------------------------------------------------------------
;
; This is in the part of the bank that is loaded from MISSION.BIN, so it is zero
; when the game starts, which is the extension of the default commander.
;
; ******************************************************************************

ext_saved:  .res EXT_LEN           ; The extension as it was last saved or
                                   ; loaded, which is what a new game starts
                                   ; from

; ******************************************************************************
;
;       Name: ext_body
;       Type: Subroutine
;   Category: Save and load
;    Summary: Do what the missions bank has been asked to, which is one of the
;             requests that ext_call lists
;
; ------------------------------------------------------------------------------
;
; The first four requests keep the two copies of the extension in step with the
; commander (see the deep dive on the commander file extension); the rest are
; the missions' own.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The request, 1 to 26 (see ext_call)
;
; ******************************************************************************

ext_body:

        dec     a                  ; The requests count from 1, so take 1 off
                                   ; for the table. A request of 0 becomes 255,
                                   ; and fails the next test

        cmp     #(ext_tab_end-ext_tab)/2
                                   ; If this is not a request that we know,
        bcs     @no                ; return from the subroutine

        asl     a                  ; Jump to the request's routine through the
        tax                        ; table, which has two bytes for each
        jmp     (ext_tab,x)

@no:

        rts                        ; Return from the subroutine

ext_tab:

        .word   ext_save           ; 1: the commander is being saved
        .word   ext_load           ; 2: a commander has been loaded
        .word   ext_new            ; 3: a new game is starting
        .word   ext_default        ; 4: the saved commander has been set to the
                                   ; default
        .word   dock_body          ; 5: we have just docked
        .word   arrive             ; 6: we have just come out of hyperspace
        .word   inv_killed         ; 7: we have destroyed the invaded station
        .word   jam_gone           ; 8: our E.C.M. jammer has been destroyed
        .word   nova_tick          ; 9: the Supernova's clock has ticked
        .word   nova_frame         ; 10: a frame has been drawn, and the star is
                                   ; going
        .word   trumb_bought       ; 11: we have bought a Trumble

        .word   cou_dead           ; 12: we have destroyed the Cloaking Device's
                                   ; Cougar

        .word   cou_taken          ; 13: we have scooped the canister it left

        .word   cloak_gone         ; 14: a hull hit has destroyed the cloaking
                                   ; device

        .word   con_spawn          ; 15: the contracts' spawning section

        .word   ssc_fit            ; 16: the Stellar Compass has been
                                   ; bought

        .word   ssc_gone           ; 17: a hull hit has destroyed it

        .word   inv_launch         ; 18: a hostile station would launch a ship

        .word   inv_scout          ; 19: a Thargoid scout is due in the invaded
                                   ; system

        .word   rem_disarm         ; 20: we have mis-jumped into witchspace,
                                   ; which never reaches the arrival request

        .word   rem_tock           ; 21: the neutron star has beaten, in view

        .word   rem_beams          ; 22: the neutron star's flash is white, in
                                   ; view

        .word   rem_lod            ; 23: a commander file is in the buffer

        .word   rem_data           ; 24: the data screen's figures

        .word   rem_desc           ; 25: the data screen's description

        .word   rem_wreck          ; 26: the wreck, where the station would
                                   ; have been

ext_tab_end:

; ******************************************************************************
;
;       Name: ext_save
;       Type: Subroutine
;   Category: Save and load
;    Summary: Put the extension into the commander file that is being saved
;
; ------------------------------------------------------------------------------
;
; This is called from wfile, after it has copied the commander data block into
; the file buffer and zeroed the rest of it, and before it saves the buffer.
;
; ******************************************************************************

ext_save:

        ldx     #<(CON_LEN-1)      ; The contracts board keeps its state in main
                                   ; memory (con_state, x16-contracts), where
                                   ; the flight code moves its clock on, so put
                                   ; it into its place in ext_live first, and
                                   ; the saved copy has it

:

        lda     con_state,x
        sta     ext_live+X_BBS,x

        dex
        bpl     :-

        ldx     #0                 ; Copy ext_live to ext_saved, as the game has
                                   ; just done with the commander data block

:

        lda     ext_live,x
        sta     ext_saved,x

        inx
        cpx     #EXT_LEN
        bne     :-

        lda     #EXT_VERSION       ; Stamp the version on the saved copy
        sta     ext_saved+X_VER

        jsr     ext_sum            ; Stamp the checksum on it
        lda     e_s1
        sta     ext_saved+X_CHK
        lda     e_s2
        sta     ext_saved+X_CHK2

        ldx     #0                 ; Copy ext_saved into the file buffer, after
                                   ; the commander data block

:

        lda     ext_saved,x
        sta     commbuf+EXT_OFF,x

        inx
        cpx     #EXT_LEN
        bne     :-

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: ext_load
;       Type: Subroutine
;   Category: Save and load
;    Summary: Take the extension from the commander file that has been loaded
;
; ------------------------------------------------------------------------------
;
; This is called from LOD, once the file is in the file buffer and the
; commander data block has been taken from it. If the extension is not one that
; we can use, it is emptied, and the commander loads all the same: see the deep
; dive on the commander file extension.
;
; ******************************************************************************

ext_load:

        jsr     trumb_arm          ; The commander that has been loaded may
                                   ; have Trumbles in the hold, so have the
                                   ; main loop call their mover and the
                                   ; hyperspace tunnel run their slide

        stz     cloak_on           ; The cloaking device is off in a loaded
                                   ; game: it is not saved, and the one being
                                   ; left may have had it on

        ldx     #0                 ; Copy the part of the file buffer after the
                                   ; commander data block into ext_saved

:

        lda     commbuf+EXT_OFF,x
        sta     ext_saved,x

        inx
        cpx     #EXT_LEN
        bne     :-

        lda     ext_saved+X_VER    ; If the version is not ours, jump to
        cmp     #EXT_VERSION       ; ext_default to empty the extension. This is
        bne     ext_default        ; where a file from before there was an
                                   ; extension goes, as its version is 0

        jsr     ext_sum            ; If the first byte of the checksum does not
        lda     e_s1               ; match, jump to ext_default to empty the
        cmp     ext_saved+X_CHK    ; extension
        bne     ext_default

        lda     e_s2               ; If the second byte of the checksum does not
        cmp     ext_saved+X_CHK2   ; match, jump to ext_default to empty the
        bne     ext_default        ; extension

        rts                        ; The extension checks out, so return from
                                   ; the subroutine

; ******************************************************************************
;
;       Name: ext_default
;       Type: Subroutine
;   Category: Save and load
;    Summary: Empty the saved copy of the extension
;
; ------------------------------------------------------------------------------
;
; This is called from JAMESON, which sets the saved commander to the default,
; and it is where ext_load goes with an extension that it cannot use.
;
; ******************************************************************************

ext_default:

        stz     cloak_on           ; The cloaking device is off, whatever the
                                   ; BSS held at power-on

        ldx     #0                 ; Zero ext_saved

:

        stz     ext_saved,x

        inx
        cpx     #EXT_LEN
        bne     :-

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: ext_new
;       Type: Subroutine
;   Category: Save and load
;    Summary: Start a game from the saved copy of the extension
;
; ------------------------------------------------------------------------------
;
; This is called from DFAULT, which copies the last saved commander to the live
; one, at the start of every game, after a death, and after a save.
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   ext_sync            Refresh the copies in main memory from ext_live. Call
;                       this after changing mission status 2 or the new
;                       equipment in ext_live
;
; ******************************************************************************

ext_new:

        jsr     trumb_arm          ; The commander that the game starts with
                                   ; may have Trumbles in the hold, so have the
                                   ; main loop call their mover and the
                                   ; hyperspace tunnel run their slide

        stz     cloak_on           ; The cloaking device is off in a new game,
                                   ; whatever the last one was doing when it
                                   ; ended

        ldx     #0                 ; Copy ext_saved to ext_live

:

        lda     ext_saved,x
        sta     ext_live,x

        inx
        cpx     #EXT_LEN
        bne     :-

        ldx     #<(CON_LEN-1)      ; Take the contracts board's state out of
                                   ; ext_live into main memory, where
                                   ; x16-contracts keeps it (see ext_save). Only
                                   ; here: ext_sync is called in flight too, and
                                   ; would put the clock back

:

        lda     ext_live+X_BBS,x
        sta     con_state,x

        dex
        bpl     :-

        ldx     #<(CON_ALL-1)      ; And zero its run-time bytes after it: they
                                   ; are BSS, power-on noise at a boot (a
                                   ; pending in-flight message there showed a
                                   ; garbled one on the first launch), and a
                                   ; death or a load starts them afresh

:

        stz     con_state,x
        dex
        cpx     #<(CON_LEN-1)
        bne     :-

        jsr     inv_clear          ; A new game starts docked, and we cannot
                                   ; dock at the invaded station, so this is not
                                   ; the invaded system

        jsr     nova_wake          ; But it may be the system whose sun is going
                                   ; supernova, as we can dock there, and save

ext_sync:

        lda     ext_live+X_TP2     ; Copy mission status 2 into main memory
        sta     TP2

        lda     ext_live+X_EQ2     ; Copy the new equipment into main memory
        sta     EQ2

        and     #%00000100         ; If bit 2 is clear there is no Stellar
        bne     :+                 ; Compass aboard - a load, a new game, a hull
        stz     ssc_mode           ; hit - so its toggle comes off with it: the
                                   ; needle is the planet's

:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: ext_sum
;       Type: Subroutine
;   Category: Save and load
;    Summary: Calculate the checksum of the saved copy of the extension, or
;             of the extension at a given address
;
; ------------------------------------------------------------------------------
;
; The checksum covers the 178 bytes before it, and has two bytes. The first is
; the sum of those bytes, and the second is the sum of what the first byte was
; after each one was added, so a byte near the start of the extension goes into
; the second byte many more times than a byte near the end. Between them they
; catch a changed byte wherever it is, and two bytes that have changed places,
; which a plain sum would miss. (This is Fletcher's checksum, with everything
; done modulo 256.) Both bytes start from EXT_SEED.
;
; A first version rotated a single byte left after each addition. The rotation
; pushed the top bit out and lost it, so after eight more bytes nothing was
; left of a byte that had been added, and the checksum only checked the end of
; the extension. The simulator test found that, with a changed bit at byte 50.
;
; tools/mk_commander.py does the same sum, and the two have to agree.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   (e_s2 e_s1)         The checksum
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   ext_sum_at          Calculate the checksum of the extension at (X A),
;                       which rem_lod uses for the extension in a commander
;                       file that is still in the file buffer
;
; ******************************************************************************

ext_sum:

        lda     #<ext_saved        ; Set (X A) to the address of the saved copy
        ldx     #>ext_saved        ; of the extension, and fall into ext_sum_at
                                   ; to sum it

ext_sum_at:

        sta     es_adc+1           ; Modify the ADC instruction below so that it
        stx     es_adc+2           ; adds the bytes of the extension at (X A)

        lda     #EXT_SEED          ; Start both bytes of the checksum from the
        sta     e_s1               ; seed
        sta     e_s2

        ldx     #0                 ; Set X to the offset of the byte to add,
                                   ; starting with the first

:

        clc                        ; Add this byte to the first byte of the
        lda     e_s1               ; checksum. This instruction is modified by
                                   ; the code above, so it adds the X-th byte
                                   ; of the extension that we are summing

es_adc:

        adc     ext_saved,x
        sta     e_s1

        clc                        ; Add the new value of the first byte to the
        adc     e_s2               ; second
        sta     e_s2

        inx                        ; Move on to the next byte, looping back
        cpx     #X_CHK             ; until we have done all 178
        bne     :-

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: dock_body (Part 1 of 3)
;       Type: Subroutine
;   Category: Missions
;    Summary: The docking link: see whether an added mission has something to
;             say, starting with a mission that has just been completed
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the docking link. We read the mission status from
; ext_live rather than from its copy in main memory, as we are in the bank and
; ext_live is the truth.
;
; The status of each mission is a pair of bits, which works as the pairs in TP
; do: %01 means that the mission is in progress, %11 that we have done the deed
; and have not yet been thanked for it, and %10 that it is over.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   If there is nothing to say, the routine returns. If there is, it does not:
;   it ends by jumping to BAY.
;
; ******************************************************************************

dock_body:

        stz     cloak_on           ; The cloaking device is off in dock, and off
                                   ; when we launch

        lda     #7                 ; The contracts bank first (CR_DOCK): a
        jsr     con_call           ; contract that is done here, or has run out
                                   ; of time, is settled at the docking it is
                                   ; due at, and says so, ending in the docking
                                   ; bay; if it has nothing to say it returns,
                                   ; and a mission's news waits no longer than
                                   ; it would have

        jsr     cou_disarm         ; And if the Cougar was still in the sky when
                                   ; we docked, it is not in the sky when we
                                   ; launch, as the launch empties it, so the
                                   ; flight loop goes back to drawing every ship
                                   ; it is given (an arrival does this too; this
                                   ; is for the commander who docks in the same
                                   ; system)

        lda     ext_live+X_MISS    ; If bit 0 of X_MISS is set, the news of the
        lsr     a                  ; Supernova is waiting for us, so jump to
        bcc     :+                 ; nova_news
        jmp     nova_news

:

        lda     ext_live+X_TP2     ; Set A to the Supernova's two bits of the
        and     #%00000011         ; mission status

        cmp     #%00000001         ; If they are %01, we have docked where the
        bne     :+                 ; sun is going and have not been asked, so
        jmp     nova_offer         ; jump to nova_offer

:

        cmp     #%00000011         ; If they are %11 and we are no longer in
        bne     :+                 ; that system, the refugees have reached
        bit     nova_here          ; safety, so jump to nova_paid
        bmi     :+
        jmp     nova_paid

:

; ******************************************************************************
;
;       Name: dock_body (Part 2 of 3)
;       Type: Subroutine
;   Category: Missions
;    Summary: The docking link: the Cloaking Device, offered and thanked for
;
; ------------------------------------------------------------------------------
;
; The mission is offered when the Supernova is over and this one has not been
; started, which is bits 0 to 3 of the mission status being %0010, and when we
; have CLOAK_KILLS * 256 kill points. Unlike the Thargoid Invasion it names no
; system: the Cougar that carries the device comes to us.
;
; Nothing is fitted at the briefing. The device is the prize, and the only way
; to it is through the Cougar and the canister it leaves.
;
; ******************************************************************************

        lda     ext_live+X_TP2     ; If bits 2 and 3 of the mission status are
        and     #%00001100         ; both set, then the Cougar is dead and we
        cmp     #%00001100         ; have not been spoken to about it, so jump
        bne     :+                 ; to cloak_done
        jmp     cloak_done

:

        lda     ext_live+X_TP2     ; If bits 0 to 3 of the mission status are
        and     #%00001111         ; not %0010, then either the Supernova is not
        cmp     #%00000010         ; over or this mission has already been
        bne     @nocloak           ; started, so jump to @nocloak to fall
                                   ; through to the next part

        lda     TALLY+1            ; If we have fewer than CLOAK_KILLS * 256
        cmp     #CLOAK_KILLS       ; kill points, jump to @nocloak
        bcc     @nocloak

        lda     ext_live+X_TP2     ; Set bit 2 of the mission status, to say
        ora     #%00000100         ; that the Cloaking Device is in progress
        sta     ext_live+X_TP2

        jsr     ext_sync           ; Bring the copies in main memory into line
                                   ; with what we have just changed

        ldx     #BRIEF_COL         ; Set the text colour, as BRP does for the
        stx     COL                ; Master's own briefings

        lda     #TOK_CLK_BRIEF     ; Print the briefing as far as "Captain
        jsr     DETOK3             ; Curruthers ". The text is justified, so it
                                   ; gathers in the game's line buffer, and what
                                   ; we print next carries on in the same
                                   ; paragraph

        jsr     said               ; Print what he said of us

        lda     #TOK_CLK_REST      ; Set A to the token for the rest of the
        jmp     brief              ; briefing and jump to brief to print it.
                                   ; This is a JMP where the other offers use a
                                   ; BNE, as brief is on the far side of the
                                   ; next part

@nocloak:


; ******************************************************************************
;
;       Name: dock_body (Part 3 of 3)
;       Type: Subroutine
;   Category: Missions
;    Summary: The docking link: offer the Thargoid Invasion
;
; ------------------------------------------------------------------------------
;
; The mission is offered when the two before it are over and this one has not
; been started, which is bits 0 to 5 of the mission status being %001010, and
; when we have INV_KILLS * 256 kill points, and when there is a system to send
; us to.
;
; The E.C.M. jammer is fitted here, at the briefing, as it is what makes the
; mission possible: the invaded station has an E.C.M., and the jammer is what
; gets our missiles past it. It replaces our E.C.M. system, as it did in the
; versions of the game that had it, and it does that job too, so fitting it
; gives us an E.C.M. system if we had none (see stat_ecm_x16).
;
; The briefing is printed in three parts, so that one sentence of it can vary:
; the captain tells us that Captain Curruthers, who is the Master's captain in
; galaxy 1, suggested us, or mentioned our name, or one of two other things.
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   brief               Print the briefing in A, which is a token in RUTOK, and
;                       go to the docking bay
;
; ******************************************************************************

        lda     ext_live+X_TP2     ; If bits 4 and 5 of the mission status are
        and     #%00110000         ; both set, then we have destroyed the
        cmp     #%00110000         ; invaded station and have not been thanked
        bne     :+                 ; for it, so jump to inv_done
        jmp     inv_done

:

        lda     ext_live+X_TP2     ; If bits 0 to 5 of the mission status are
        and     #%00111111         ; not %001010, then either the missions
        cmp     #%00001010         ; before this one are not both over or this
        bne     @no                ; one has already been started, so jump to
                                   ; @no to return with nothing to say

        lda     TALLY+1            ; If we have fewer than INV_KILLS * 256 kill
        cmp     #INV_KILLS         ; points, jump to @no
        bcc     @no

        jsr     inv_pick           ; Choose the invaded system, returning its
        bcs     @no                ; coordinates in (d_px, d_py), or the C flag
                                   ; set if there is nowhere to send us from
                                   ; here, in which case jump to @no, and the
                                   ; mission will be offered at another docking

        lda     d_px               ; Put the crosshairs on the invaded system
        sta     QQ9                ; and select it, which sets QQ15 to its
        lda     d_py               ; seeds, for the briefing to print its name
        sta     QQ10               ; from, and ZZ to its number
        jsr     TT111

        lda     ZZ                 ; Keep the system's number and the galaxy's
        sta     ext_live+X_INVA    ; in the extension, which is how we will know
        lda     GCNT               ; the system when we arrive in it
        sta     ext_live+X_INVA+1

        lda     ext_live+X_TP2     ; Set bit 4 of the mission status, to say
        ora     #%00010000         ; that the Thargoid Invasion is in progress
        sta     ext_live+X_TP2

        lda     ext_live+X_EQ2     ; Set bit 0 of the new equipment, to fit the
        ora     #%00000001         ; E.C.M. jammer
        sta     ext_live+X_EQ2

        lda     #$FF               ; The jammer is an E.C.M. system that also
        sta     ECM                ; jams, and it replaces the one that we have,
                                   ; if we have one. So we have an E.C.M. system
                                   ; from now on

        jsr     ext_sync           ; Bring the copies in main memory into line
                                   ; with what we have just changed

        ldx     #BRIEF_COL         ; Set the text colour, as BRP does for the
        stx     COL                ; Master's own briefings

        lda     #TOK_INV_BRIEF     ; Print the briefing as far as "Captain
        jsr     DETOK3             ; Curruthers ". The text is justified, so it
                                   ; gathers in the game's line buffer, and what
                                   ; we print next carries on in the same
                                   ; paragraph

        jsr     said               ; Print what he said of us, which is one of
                                   ; eight phrases, chosen at random

        lda     #TOK_INV_REST      ; Set A to the token for the rest of the
        bne     brief              ; briefing and jump to brief to print it
                                   ; (this BNE is effectively a JMP, as A is
                                   ; never zero)

@no:

        rts                        ; We have nothing to say, so return to the
                                   ; docking chain

brief:

        ldx     #BRIEF_COL         ; Set the text colour, as BRP does for the
        stx     COL                ; Master's own briefings

        jsr     DETOK3             ; Print token A from RUTOK. The token clears
                                   ; the screen, shows the incoming message
                                   ; screen and waits for a key at its end

        jmp     BAY                ; Go to the docking bay, without returning to
                                   ; the docking chain (see the deep dive on the
                                   ; docking link)

; ******************************************************************************
;
;       Name: said
;       Type: Subroutine
;   Category: Missions
;    Summary: Print one of the things that Captain Curruthers said of us
;
; ------------------------------------------------------------------------------
;
; Both of the Navy's briefings name Captain Curruthers, the Master's captain in
; galaxy 1, and follow his name with one of eight phrases. The eight are in two
; runs of four in RUTOK, as the Supernova's messages were written between them,
; so the choice is a table rather than a sum.
;
; ******************************************************************************

said:

        jsr     DORND              ; Set X to a random number from 0 to 7
        and     #SAID_MASK
        tax

        lda     said_tab,x         ; Set A to that one of the eight tokens

        jmp     DETOK3             ; Print it, returning from the subroutine
                                   ; using a tail call

said_tab:

        .byte   TOK_SAID, TOK_SAID+1, TOK_SAID+2, TOK_SAID+3

        .byte   TOK_SAID2, TOK_SAID2+1, TOK_SAID2+2, TOK_SAID2+3

; ******************************************************************************
;
;       Name: cloak_done
;       Type: Subroutine
;   Category: Missions
;    Summary: The Cloaking Device's debrief, warm or cold
;
; ------------------------------------------------------------------------------
;
; The Cougar is dead, which is the deed, so the 256 kill points are ours either
; way. Which word we get depends on whether we scooped the canister it left:
; bit 1 of the new equipment is the device. The commander who has it keeps it;
; the one who shot the canister, or left it behind, has nothing to show but the
; log data the Navy took off his computers, which is enough for them to build a
; device of their own. The mission is over either way, and the Thargoid
; Invasion follows it, as the chain must not dead-end.
;
; ******************************************************************************

cloak_done:

        lda     ext_live+X_TP2     ; Clear bit 2 of the mission status, leaving
        and     #%11111011         ; bit 3 set, to say that the mission is over
        sta     ext_live+X_TP2

        jsr     ext_sync           ; Bring the copy in main memory into line
                                   ; with it

        inc     TALLY+1            ; Award 256 kill points for completing the
                                   ; mission, which is what the Master gives for
                                   ; each of its own two. The Cougar's end earns
                                   ; them whether or not we brought its device
                                   ; in, as the Navy has the ship's logs to
                                   ; build from either way

        lda     ext_live+X_EQ2     ; If bit 1 of the new equipment is clear then
        and     #%00000010         ; we did not salvage the device, so jump to
        beq     cloak_lost         ; cloak_lost

        lda     #TOK_CLK_DONE      ; Print the debrief and go to the docking bay
        bne     brief

cloak_lost:

        lda     #TOK_CLK_LOST      ; Print the word for the commander who has no
        bne     brief              ; device to show, and go to the docking bay

; ******************************************************************************
;
;       Name: inv_done
;       Type: Subroutine
;   Category: Missions
;    Summary: The Thargoid Invasion's debrief
;
; ------------------------------------------------------------------------------
;
; We keep the E.C.M. jammer, and we get 256 kill points, which is what the
; Master gives for each of its own two missions.
;
; ******************************************************************************

inv_done:

        lda     ext_live+X_TP2     ; Clear bit 4 of the mission status, leaving
        and     #%11101111         ; bit 5 set, to say that the mission is over
        sta     ext_live+X_TP2

        jsr     ext_sync           ; Bring the copy in main memory into line
                                   ; with it

        inc     TALLY+1            ; Award 256 kill points for completing the
                                   ; mission

        lda     #TOK_INV_DONE      ; Print the debrief and go to the docking bay
        bne     brief

; ******************************************************************************
;
;       Name: nova_offer
;       Type: Subroutine
;   Category: Missions
;    Summary: We have docked where the sun is going supernova: the station asks
;             us to take its people
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the Supernova. The sun goes as we launch whatever we
; answer, so the fuse is set before we ask. Yes costs us our cargo, all of it,
; which is what makes room.
;
; ******************************************************************************

nova_offer:

        jsr     nova_fuse          ; The clock is the fuse from here on: it does
                                   ; not run while we are docked, and it will be
                                   ; NOVA_FUSE ticks when we launch

        ldx     #BRIEF_COL         ; Set the text colour, as BRP does for the
        stx     COL                ; Master's own briefings

        lda     #TOK_NOVA_OFFER    ; Print the station's plea, which ends by
        jsr     DETOK3             ; asking

        jsr     YESNO              ; Wait for Y or N, and jump to @no if it is N
        bcc     @no

        ldx     #16                ; We will take them. Dump our cargo, every
                                   ; kind of it, to make room

        lda     #0

:

        sta     QQ20,x

        dex
        bpl     :-

        lda     ext_live+X_TP2     ; Set the Supernova's bits to %11: the
        ora     #%00000010         ; station's people are aboard
        sta     ext_live+X_TP2

        jsr     ext_sync           ; Bring the copy in main memory into line

        lda     #TOK_NOVA_YES      ; Print the station's thanks under the
        jsr     DETOK3             ; question, and wait for a key, which the
                                   ; token does

        jmp     BAY                ; Go to the docking bay

@no:

        lda     #TOK_NOVA_NO       ; Print the station's curse under the
        jsr     DETOK3             ; question, and wait for a key

        lda     #$FF               ; We are not welcome here: no docking bay,
        sta     QQ12               ; nothing bought, nothing saved. Do what BAY
                                   ; does, which is to set the docked flag and
                                   ; enter the main loop with a key already
                                   ; pressed - but the key is the one that
                                   ; launches us, not the one for the status
                                   ; screen

        lda     #KEY_F0
        jmp     FRCE

; ******************************************************************************
;
;       Name: nova_paid
;       Type: Subroutine
;   Category: Missions
;    Summary: We have docked in the new galaxy with the refugees aboard: they
;             pay us, and the mission is over
;
; ******************************************************************************

nova_paid:

        lda     ext_live+X_TP2     ; Clear bit 0 of the mission status, leaving
        and     #%11111110         ; the Supernova's bits at %10: the mission is
        sta     ext_live+X_TP2     ; over

        lda     ext_live+X_MISS    ; Set bit 1 of X_MISS: we are the commander
        ora     #%00000010         ; who carried them out, which the mission's
        sta     ext_live+X_MISS    ; status alone does not say

        jsr     ext_sync           ; Bring the copy in main memory into line

        lda     QQ20+GEMS          ; Add NOVA_GEMS grams of gem-stones to the
        clc                        ; hold, which can hold 255 of them. They take
        adc     #NOVA_GEMS         ; up no room
        bcc     :+
        lda     #255

:

        sta     QQ20+GEMS

        ldx     #BRIEF_COL         ; Set the text colour, as BRP does for the
        stx     COL                ; Master's own briefings

        lda     #TOK_NOVA_PAID     ; Print the refugees' thanks, which waits for
        jsr     DETOK3             ; a key at its end

        lda     #1                 ; Then the news of what we did, which ends in
        jmp     news_show          ; the docking bay

; ******************************************************************************
;
;       Name: nova_news
;       Type: Subroutine
;   Category: Missions
;    Summary: We left a station to the Supernova, and have docked for the first
;             time since: the news
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   news_show           Show the Supernova's news: the bad news if A = 0, the
;                       good news if not (nova_paid jumps here with 1)
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the Supernova. The news names the system, and a token
; can only name the selected system, whose seeds are in QQ15. So we keep QQ15,
; put the doomed system's seeds there, print, and put QQ15 back, as the
; selected system is also where the hyperdrive is aimed.
;
; The doomed system's seeds come from its number, which is in X_NOVA. It is in
; the galaxy before this one: the way out of it was the galactic hyperdrive,
; which can only be used once before docking to buy another. That drive makes a
; galaxy's seeds from the last one's by rotating each of the six bytes one
; place to the left, so we rotate this galaxy's one place to the right, which
; gives us the seeds of system 0 there, and twist four times for each system up
; to the number.
;
; ******************************************************************************

nova_news:

        lda     ext_live+X_MISS    ; Clear bit 0 of X_MISS: we are hearing the
        and     #%11111110         ; news now
        sta     ext_live+X_MISS

        lda     FIST               ; The full force of the law: make us a
        ora     #NOVA_FIST         ; fugitive
        sta     FIST

        lda     #0                 ; Set A = 0 for the bad news, and fall
                                   ; through into news_show

news_show:

        sta     d_news             ; Keep which news this is: 0 for the bad,
                                   ; non-zero for the good

        ldx     #5                 ; Keep the selected system's seeds in d_keep,
                                   ; and put the seeds of system 0 of the galaxy
                                   ; before this one in d_seed: each byte of
                                   ; this galaxy's, rotated one place to the
                                   ; right

@rot:

        lda     QQ15,x
        sta     d_keep,x

        lda     QQ21,x
        lsr     a
        bcc     :+
        ora     #%10000000

:

        sta     d_seed,x

        dex
        bpl     @rot

        lda     ext_live+X_NOVA    ; Set d_n to the doomed system's number,
        sta     d_n                ; which is the number of systems to twist
        beq     @name              ; past, and jump to @name if that is none

@sys:

        jsr     d_twist            ; Twist the seeds four times to make the next
        jsr     d_twist            ; system's
        jsr     d_twist
        jsr     d_twist

        dec     d_n                ; Loop back until d_seed holds the doomed
        bne     @sys               ; system's seeds

@name:

        ldx     #5                 ; Make it the selected system, for the token
                                   ; to name

:

        lda     d_seed,x
        sta     QQ15,x

        dex
        bpl     :-

        jsr     TT24               ; Work out the doomed system's data, for the
                                   ; number of its dead

        lda     #1                 ; Clear the screen for a text view, as a
        jsr     TT66               ; briefing's token does with control code 9.
                                   ; We do it here because the news is long, and
                                   ; has to start higher up the screen than the
                                   ; row that a token can move to

        lda     #1                 ; Move the text cursor to column 1 of row 2
        sta     XC
        inc     a
        sta     YC

        ldx     #BRIEF_COL         ; Set the text colour, as BRP does for the
        stx     COL                ; Master's own briefings

        lda     d_news             ; If this is the good news, jump to @good
        bne     @good

        lda     #TOK_NOVA_NEWS     ; Print the bad news as far as "all ", which
        jsr     DETOK3             ; leaves a highlight open, so that the figure
                                   ; that follows is in the colour of a number

        ldx     QQ6                ; Print the doomed system's population, which
        sec                        ; is in tenths of a billion, with a decimal
        jsr     pr2                ; point. It goes into the line buffer with
                                   ; the text around it, as the text is
                                   ; justified

        lda     #TOK_NOVA_NEWS2    ; Set A to the rest of the bad news, and skip
        .byte   $2C                ; the next instruction

@good:

        lda     #TOK_NOVA_GOOD     ; Set A to the good news

        jsr     DETOK3             ; Print it, and wait for a key, which the
                                   ; token does

        ldx     #5                 ; Put the selected system's seeds back

:

        lda     d_keep,x
        sta     QQ15,x

        dex
        bpl     :-

        jsr     TT24               ; And the selected system's data, which we
                                   ; have overwritten with the doomed system's

        jmp     BAY                ; Go to the docking bay

; ******************************************************************************
;
;       Name: inv_pick
;       Type: Subroutine
;   Category: Missions
;    Summary: Choose the system that the Thargoids have invaded
;
; ------------------------------------------------------------------------------
;
; See the deep dive on choosing the invaded system.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Clear if a system was chosen, set if there is no system
;                       within a jump of the present one
;
;   (d_px, d_py)        The galactic coordinates of the system
;
; ******************************************************************************

inv_pick:

        lda     QQ0                ; Start the walk at the present system
        sta     d_px
        lda     QQ1
        sta     d_py

        stz     d_best             ; We have come no distance yet

        lda     #INV_HOPS          ; Set the number of jumps that the walk can
        sta     d_hops             ; make

@hop:

        jsr     inv_scan           ; Find the system within a jump of (d_px,
        bcs     @end               ; d_py) that is furthest from the start, and
                                   ; further than d_best. If there is none, the
                                   ; walk ends here, so jump to @end

        lda     d_bx               ; Move the walk on to that system
        sta     d_px
        lda     d_by
        sta     d_py

        dec     d_hops             ; Loop back until the walk has made all of
        bne     @hop               ; its jumps

@end:

        lda     d_best             ; If the walk has come any distance, it has
        bne     @ok                ; left the present system, so jump to @ok to
                                   ; return with the C flag clear

        sec                        ; The walk never left the present system, so
        rts                        ; set the C flag and return from the
                                   ; subroutine

@ok:

        clc                        ; Clear the C flag to say that we have a
        rts                        ; system, and return from the subroutine

; ******************************************************************************
;
;       Name: inv_scan
;       Type: Subroutine
;   Category: Missions
;    Summary: Find the system within a jump of a point that is furthest from
;             the present system
;
; ------------------------------------------------------------------------------
;
; This makes the seeds of all 256 systems in the galaxy in turn, by twisting
; the seeds of system 0 four times for each, and looks at the coordinates of
; each one, which are in two of the seed bytes.
;
; A system is within a jump if the game would let us jump to it with a full
; tank of 7.0 light years. TT111 works a distance out as the root of
; dx^2 + (dy / 2)^2, multiplied by 4, in tenths of a light year, so a system is
; in range when the root is 17 or less, which is when the sum of the squares is
; less than 18^2 = 324. That saves us the root. Neither dx nor dy / 2 can be
; more than 17 if the system is in range, so those are tested first, which
; throws most systems out early and keeps the squares to a table of 18.
;
; How far out a system is, is scored as dx / 2 + dy / 4 from the present
; system, which is half of the distance that the game would measure if the
; chart's roads ran only north-south and east-west. It fits in a byte, and it
; is only used to tell which of two systems is further out.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   (d_px, d_py)        The galactic coordinates to look for jumps from
;
;   d_best              The score to beat
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Clear if a system was found, set if not
;
;   (d_bx, d_by)        The galactic coordinates of the system found
;
;   d_best              Its score
;
; ******************************************************************************

inv_scan:

        ldx     #5                 ; Copy the seeds of system 0 in this galaxy
                                   ; into d_seed

:

        lda     QQ21,x
        sta     d_seed,x

        dex
        bpl     :-

        stz     d_n                ; Start with system 0

        stz     d_found            ; We have not found a system yet

@sys:

        lda     d_seed+3           ; Set A = |dx|, where dx is from (d_px, d_py)
        sec                        ; to this system, whose x-coordinate is the
        sbc     d_px               ; high byte of its second seed
        bcs     :+
        eor     #$FF
        adc     #1

:

        cmp     #18                ; If |dx| is 18 or more then the system is
        bcs     @next              ; out of range, so jump to @next

        tax                        ; Set X = |dx|

        lda     d_seed+1           ; Set A = |dy| / 2, where the system's
        sec                        ; y-coordinate is the high byte of its first
        sbc     d_py               ; seed. The chart is twice as wide as it is
        bcs     :+                 ; tall, which is why the game halves dy
        eor     #$FF
        adc     #1

:

        lsr     a

        cmp     #18                ; If |dy| / 2 is 18 or more then the system
        bcs     @next              ; is out of range, so jump to @next

        tay                        ; Set Y = |dy| / 2

        clc                        ; Set (A d_t) = dx^2 + (dy / 2)^2, from the
        lda     sq_lo,x            ; table of squares
        adc     sq_lo,y
        sta     d_t
        lda     sq_hi,x
        adc     sq_hi,y

        beq     @in                ; If the sum is less than 256, the system is
                                   ; in range, so jump to @in

        cmp     #2                 ; If the sum is 512 or more, the system is
        bcs     @next              ; out of range, so jump to @next

        lda     d_t                ; The sum is between 256 and 511, so the
        cmp     #68                ; system is in range if the low byte is less
        bcs     @next              ; than 324 - 256 = 68

@in:

        lda     d_seed+3           ; Set d_t1 = |dx| / 2, where dx is now from
        sec                        ; the present system to this one
        sbc     QQ0
        bcs     :+
        eor     #$FF
        adc     #1

:

        lsr     a
        sta     d_t1

        lda     d_seed+1           ; Set A = |dy| / 4 in the same way
        sec
        sbc     QQ1
        bcs     :+
        eor     #$FF
        adc     #1

:

        lsr     a
        lsr     a

        clc                        ; Set A to the system's score, |dx| / 2 +
        adc     d_t1               ; |dy| / 4, which is 190 at most

        cmp     d_best             ; If the score is not more than the best so
        bcc     @next              ; far, jump to @next
        beq     @next

        sta     d_best             ; This is the furthest system yet, so keep
        lda     d_seed+3           ; its score and its coordinates
        sta     d_bx
        lda     d_seed+1
        sta     d_by

        lda     #1                 ; Note that we have found a system
        sta     d_found

@next:

        jsr     d_twist            ; Twist the seeds four times to make the next
        jsr     d_twist            ; system's
        jsr     d_twist
        jsr     d_twist

        inc     d_n                ; Move on to the next system, looping back
        beq     @all               ; until we have done all 256 (the loop is too
        jmp     @sys               ; long for a branch to reach its start)

@all:

        lda     d_found            ; If we found a system, jump to @ok to return
        bne     @ok                ; with the C flag clear

        sec                        ; We found nothing, so set the C flag and
        rts                        ; return from the subroutine

@ok:

        clc                        ; Clear the C flag to say that we found a
        rts                        ; system, and return from the subroutine

; ******************************************************************************
;
;       Name: d_twist
;       Type: Subroutine
;   Category: Missions
;    Summary: Twist the seeds in d_seed, as the seed's TT54 does those in QQ15
;
; ------------------------------------------------------------------------------
;
; The three 16-bit seeds s0, s1 and s2 become s1, s2 and s0 + s1 + s2. Four
; twists make the next system's seeds.
;
; ******************************************************************************

d_twist:

        clc                        ; Set (d_t1 d_t) = s0 + s1
        lda     d_seed+0
        adc     d_seed+2
        sta     d_t
        lda     d_seed+1
        adc     d_seed+3
        sta     d_t1

        lda     d_seed+2           ; Set s0 = s1
        sta     d_seed+0
        lda     d_seed+3
        sta     d_seed+1

        lda     d_seed+4           ; Set s1 = s2
        sta     d_seed+2
        lda     d_seed+5
        sta     d_seed+3

        clc                        ; Set s2 = (d_t1 d_t) + s1, which is the
        lda     d_t                ; original s0 + s1 + s2, as s1 now holds the
        adc     d_seed+2           ; original s2
        sta     d_seed+4
        lda     d_t1
        adc     d_seed+3
        sta     d_seed+5

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: sq_lo
;       Type: Variable
;   Category: Missions
;    Summary: The low bytes of the squares of 0 to 17
;
; ******************************************************************************

sq_lo:

        .byte   <(0*0),   <(1*1),   <(2*2),   <(3*3),   <(4*4),   <(5*5)
        .byte   <(6*6),   <(7*7),   <(8*8),   <(9*9),   <(10*10), <(11*11)
        .byte   <(12*12), <(13*13), <(14*14), <(15*15), <(16*16), <(17*17)

; ******************************************************************************
;
;       Name: sq_hi
;       Type: Variable
;   Category: Missions
;    Summary: The high bytes of the squares of 0 to 17
;
; ******************************************************************************

sq_hi:

        .byte   >(0*0),   >(1*1),   >(2*2),   >(3*3),   >(4*4),   >(5*5)
        .byte   >(6*6),   >(7*7),   >(8*8),   >(9*9),   >(10*10), >(11*11)
        .byte   >(12*12), >(13*13), >(14*14), >(15*15), >(16*16), >(17*17)

; ******************************************************************************
;
;       Name: arrive
;       Type: Subroutine
;   Category: Missions
;    Summary: We have just come out of hyperspace: see what the new system is to
;             the Supernova, and then to the Thargoid Invasion
;
; ******************************************************************************

arrive:

        jsr     nova_arrive        ; See what the system is to the Supernova

        jsr     cou_arrive         ; And to the Cloaking Device

        jmp     inv_check          ; And to the Thargoid Invasion, returning
                                   ; from the subroutine using a tail call

; ******************************************************************************
;
;       Name: cou_arrive
;       Type: Subroutine
;   Category: Missions
;    Summary: We have just come out of hyperspace: see whether the cloaked
;             Cougar is waiting for us here
;
; ------------------------------------------------------------------------------
;
; The Cloaking Device names no system. The Navy has put the word out on us, so
; the Cougar comes looking, and it finds us on one arrival in three while the
; mission is in progress - which is to say the two bits of mission status 2 are
; %01, set at the briefing and set to %11 when we take the device from the
; wreck. Nothing is spawned here: this is called before RES2, which empties the
; sky, so all we do is leave word for the spawning section.
;
; ******************************************************************************

cou_arrive:

        jsr     cou_disarm         ; Whatever we were flying from, no Cougar of
                                   ; ours is in the sky now, so the flight loop
                                   ; goes back to drawing every ship it is given

        stz     cou_due            ; And nothing is owed to this system until we
                                   ; say so below

        stz     cloak_on           ; And we arrive with the cloaking device off,
                                   ; whatever it was doing before the jump

        lda     ext_live+X_TP2     ; If the Cloaking Device's two bits are not
        and     #%00001100         ; %01, the mission is not in progress, so
        cmp     #%00000100         ; return from the subroutine
        bne     cou_ar

        jsr     DORND              ; Return from the subroutine on three
        cmp     #COU_CHANCE        ; arrivals in four
        bcs     cou_ar

        inc     cou_due            ; A cloaked Cougar is looking for us in this
                                   ; system, and the spawning section will put
                                   ; it in the sky

cou_ar:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: cou_dead
;       Type: Subroutine
;   Category: Missions
;    Summary: The Cloaking Device's Cougar has been destroyed
;
; ------------------------------------------------------------------------------
;
; The deed, which is what the word at the station waits for. Whether we come
; away with the device as well depends on the canister, and cloak_done reads
; the equipment to see.
;
; ******************************************************************************

cou_dead:

        lda     ext_live+X_TP2     ; Set bit 3 of the mission status, leaving
                                   ; bit 2 set, to say that the Cougar is dead
                                   ; and we have not been spoken to about it

        ora     #%00001000
        sta     ext_live+X_TP2

        jmp     ext_sync           ; Bring the copies in main memory into line,
                                   ; returning from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: cou_taken
;       Type: Subroutine
;   Category: Missions
;    Summary: We have scooped the canister that holds the cloaking device
;
; ******************************************************************************

cou_taken:

        lda     ext_live+X_EQ2     ; Set bit 1 of the new equipment: the
                                   ; cloaking device is ours

        ora     #%00000010
        sta     ext_live+X_EQ2

        jmp     ext_sync           ; Bring the copies in main memory into line,
                                   ; returning from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: cloak_gone
;       Type: Subroutine
;   Category: Missions
;    Summary: A hull hit has destroyed the cloaking device
;
; ******************************************************************************

cloak_gone:

        lda     ext_live+X_EQ2     ; Clear bit 1 of the new equipment: the
                                   ; device is gone, and there is no refit

        and     #%11111101
        sta     ext_live+X_EQ2

        jmp     ext_sync           ; Bring the copies in main memory into line,
                                   ; returning from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: ssc_fit
;       Type: Subroutine
;   Category: Save and load
;    Summary: The Stellar Compass has been bought
;
; ------------------------------------------------------------------------------
;
; Request 16, from the equipment screen (x16-equip): set bit 2 of the new
; equipment. The compass is an upgrade of the navigation compass that can be
; switched to point at the star rather than the planet (the N key in flight,
; ssc_mode in x16-dash); its sibling below takes it away again.
;
; ******************************************************************************

ssc_fit:

        lda     ext_live+X_EQ2     ; Set bit 2 of the new equipment
        ora     #%00000100
        sta     ext_live+X_EQ2

        jmp     ext_sync           ; Bring the copies in main memory into line,
                                   ; returning from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: ssc_gone
;       Type: Subroutine
;   Category: Save and load
;    Summary: A hull hit has destroyed the Stellar Compass
;
; ------------------------------------------------------------------------------
;
; Request 17, from cloak_ouch_x16: clear bit 2 of the new equipment. ext_sync
; drops the compass's toggle with it, so the needle is the planet's again.
;
; ******************************************************************************

ssc_gone:

        lda     ext_live+X_EQ2     ; Clear bit 2 of the new equipment
        and     #%11111011
        sta     ext_live+X_EQ2

        jmp     ext_sync           ; Bring the copies in main memory into line,
                                   ; returning from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: nova_arrive
;       Type: Subroutine
;   Category: Missions
;    Summary: We have just come out of hyperspace: leave the Supernova behind,
;             or arrive at it
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the Supernova. The mission's two bits of mission status
; 2 are %00 before it, %01 while we are in the system and have not taken the
; station's people aboard, %11 once we have, and %10 when it is over.
;
; ******************************************************************************

nova_arrive:

        jsr     nova_disarm        ; Wherever we were, the star that was going
                                   ; is behind us, so the main flight loop ends
                                   ; as it always has

        jsr     rem_disarm         ; And so is the neutron star, if that is
                                   ; where we were, so every system is drawn as
                                   ; it always has been unless we arm it again
                                   ; below

        stz     nova_here          ; Wherever we were, we have left it, and the
                                   ; sun in a system that we have just arrived
                                   ; in is not going supernova unless we say so
                                   ; below

        lda     ext_live+X_TP2     ; Set A to the Supernova's two bits
        and     #%00000011

        beq     @gate              ; If they are %00, the mission has not
                                   ; happened yet, so jump to @gate to see
                                   ; whether it does now

        cmp     #%00000001         ; If they are not %01, jump to @gone: either
        bne     @gone              ; we have the refugees aboard, and the
                                   ; docking link will see to them, or the
                                   ; mission is over, and the star has gone

        lda     ext_live+X_TP2     ; They are %01: we have left the system
        eor     #%00000011         ; without the station's people, so the
        sta     ext_live+X_TP2     ; mission is over, with nothing to show for
                                   ; it. Set the bits to %10

        lda     ext_live+X_MISS    ; Set bit 0 of X_MISS: the news of what
        ora     #%00000001         ; happened there is owed to us at our next
        sta     ext_live+X_MISS    ; docking

        inc     nova_here          ; Set bit 0 of nova_here (which we have just
                                   ; set to zero), so that the flight loop's
                                   ; clock tells us what we have done. It cannot
                                   ; be shown from here, as the arrival is about
                                   ; to clear the screen

        lda     #NOVA_T_GONE       ; And not on the clock's first tick either,
        sta     nova_clk           ; but a few seconds after we arrive

        jmp     ext_sync           ; Bring the copy in main memory into line,
                                   ; returning from the subroutine using a tail
                                   ; call

@gone:

        cmp     #%00000010         ; If the bits are not %10, we have the
        bne     nova_r             ; refugees aboard, so return from the
                                   ; subroutine

                                   ; The mission is over and the star has gone,
                                   ; so if we have just arrived in its system,
                                   ; a neutron star is what is left of it

        lda     GCNT               ; If we are not in the galaxy that the
        cmp     ext_live+X_NOVA+1  ; Supernova was in, return from the
        bne     nova_r             ; subroutine

        jsr     sys_number         ; If we are not in the system that it was
        cmp     ext_live+X_NOVA    ; in, return from the subroutine
        bne     nova_r

        jmp     rem_arm            ; This is the remnant, so arm it, returning
                                   ; from the subroutine using a tail call

@gate:

        lda     TALLY+1            ; If we have fewer than NOVA_KILLS * 256 kill
        cmp     #NOVA_KILLS        ; points, return from the subroutine
        bcc     nova_r

        lda     GCNT               ; If we are not in galaxy 2, return from the
        cmp     #1                 ; subroutine: the Supernova is galaxy 2's
        bne     nova_r             ; alone, as the Spectrum's is. The chain
                                   ; leaves us there - the Constrictor hunt ends
                                   ; in galaxy 2 and the Thargoid plans are
                                   ; carried within it - and the galactic jump
                                   ; that gets us out of the doomed system takes
                                   ; us on to galaxy 3, where the two missions
                                   ; after this one are offered in any galaxy

        lda     GHYP               ; If we have no galactic hyperdrive, return
        beq     nova_r             ; from the subroutine: it is the only way
                                   ; out, and the mission must not be a dead end

        jsr     DORND              ; Return from the subroutine on three
        cmp     #NOVA_CHANCE       ; arrivals in four
        bcs     nova_r

        lda     ext_live+X_TP2     ; The sun of this system is about to go
        ora     #%00000001         ; supernova. Set the Supernova's bits to %01
        sta     ext_live+X_TP2

        jsr     sys_number         ; Keep the system's number, and the galaxy's,
        sta     ext_live+X_NOVA    ; in the extension. The number is worked out
        lda     GCNT               ; from the present system's seeds: ZZ, where
        sta     ext_live+X_NOVA+1  ; TT111 left it when the jump was chosen, is
                                   ; only temporary storage, and the flight code
                                   ; has used it many times over since (the news
                                   ; named the wrong system until this was
                                   ; found)

        jsr     ext_sync           ; Bring the copy in main memory into line

        lda     #NOVA_TICKS        ; Start the clock

nova_on:

        sta     nova_clk           ; Set the clock to A

        lda     #%10000000         ; Set bit 7 of nova_here: this is the system

        sta     nova_here

nova_r:

        rts                        ; Return from the subroutine

nova_fuse:

        lda     #<BLAST_FUSE       ; The star goes as we launch, so arm the
        ldx     #>BLAST_FUSE       ; blast now, to grow through the whole of the
        jsr     nova_arm           ; fuse

        lda     #NOVA_FUSE         ; Set the clock to the fuse

        sta     nova_clk

        lda     #%10100000         ; Set bits 7 and 5 of nova_here: this is the
        sta     nova_here          ; system, and we have docked in it, returning
                                   ; from the subroutine

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: sys_number
;       Type: Subroutine
;   Category: Missions
;    Summary: Work out the number of the present system from its seeds
;
; ------------------------------------------------------------------------------
;
; The game keeps the present system's seeds, in QQ2, and not its number. A
; system's seeds are those of system 0 in its galaxy twisted four times for each
; system before it, so we twist our way up from system 0, counting, until the
; seeds match. inv_check does the same thing the other way about.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The system's number, 0 to 255 (and 0 if no system in the
;                       galaxy has these seeds, which cannot happen)
;
; ******************************************************************************

sys_number:

        ldx     #5                 ; Copy the seeds of system 0 in this galaxy
                                   ; into d_seed

:

        lda     QQ21,x
        sta     d_seed,x

        dex
        bpl     :-

        stz     d_n                ; Start counting from system 0

@sys:

        ldx     #5                 ; If d_seed is not the present system's
                                   ; seeds, jump to @next

:

        lda     d_seed,x
        cmp     QQ2,x
        bne     @next

        dex
        bpl     :-

        lda     d_n                ; It is, so return its number
        rts

@next:

        jsr     d_twist            ; Twist the seeds four times to make the next
        jsr     d_twist            ; system's
        jsr     d_twist
        jsr     d_twist

        inc     d_n                ; Count it, and loop back until we have been
        bne     @sys               ; through all 256

        lda     #0                 ; No system matched, so return 0
        rts

; ******************************************************************************
;
;       Name: nova_wake
;       Type: Subroutine
;   Category: Missions
;    Summary: A new game is starting: if the commander is docked in the system
;             whose sun is going supernova, say so
;
; ------------------------------------------------------------------------------
;
; We can dock in that system, so a commander can be saved there. It is the
; system if the Supernova's bits are %01, which they only are there, or if they
; are %11 and we are still in the galaxy that it is in, as the only way out is
; the galactic hyperdrive.
;
; ******************************************************************************

nova_wake:

        jsr     nova_disarm        ; A new game starts with the main flight loop
                                   ; as the seed has it

        jsr     rem_disarm         ; And with every system drawn as it always
                                   ; has been: a new game starts docked, and
                                   ; the remnant is only armed as we arrive in
                                   ; it

        stz     nova_here          ; Start by saying that this is not the system

        lda     ext_live+X_TP2     ; Set A to the Supernova's two bits
        and     #%00000011

        cmp     #%00000001         ; If they are %01, jump to @here
        beq     @here

        cmp     #%00000011         ; If they are not %11, return from the
        bne     @r                 ; subroutine

        lda     GCNT               ; If we are not in the Supernova's galaxy,
        cmp     ext_live+X_NOVA+1  ; return from the subroutine
        bne     @r

@here:

        jsr     nova_fuse          ; This is the system, and a new game starts
                                   ; docked, so the clock is the fuse

@r:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: nova_tick
;       Type: Subroutine
;   Category: Missions
;    Summary: Run the Supernova's clock by one tick
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the Supernova. This runs every 1.6 seconds while we are
; flying in the system.
;
; ******************************************************************************

nova_tick:

        bit     nova_here          ; If bit 7 of nova_here is set, we are in the
        bmi     @sys               ; system, so jump to @sys

        dec     nova_clk           ; We are not: we have left it without the
        bne     @r                 ; station's people, and our conscience is
                                   ; waiting for us to settle in the new galaxy.
                                   ; Count down to it, returning from the
                                   ; subroutine until it is time

        stz     nova_here          ; It is time. Clear nova_here, and jump to
        ldx     #TOK_NOVA_GONE     ; @say (this BNE is effectively a JMP, as X
        bne     @say               ; is never zero)

@sys:

        stz     QQ14               ; The fuel has leaked away, and it stays
                                   ; away: there is no skimming this sun for a
                                   ; way out

        lda     nova_clk           ; If the clock has already run out, jump to
        beq     @out               ; @out

        dec     nova_clk           ; Count the clock down, and jump to @out if
        beq     @out               ; that is the end of it

        lda     nova_here          ; If bit 5 of nova_here is clear, we have not
        and     #%00100000         ; docked here, so jump to @sched for the
        beq     @sched             ; station's messages

        lda     nova_clk           ; We have launched from the station and the
        cmp     #NOVA_FUSE-1       ; sun is going. The fuse has one message, on
        bne     @r                 ; its first tick, so return from the
                                   ; subroutine on the rest

        lda     ext_live+X_TP2     ; And it is only for a commander who took the
        and     #%00000011         ; station's people aboard, which is the
        cmp     #%00000011         ; Supernova's bits being %11. One who said no
        bne     @r                 ; is running away, and nobody is cheering him
                                   ; on, so return from the subroutine

        ldx     #TOK_NOVA_JUMP     ; Tell the commander to jump
        bne     @say

@sched:

        lda     nova_clk           ; When the clock reaches the station's last
        cmp     #NOVA_TICKS-150    ; word, the star goes: arm the sun's end,
        bne     :+                 ; which has the ticks that are left to happen
                                   ; in

        lda     #<BLAST_LATE
        ldx     #>BLAST_LATE
        jsr     nova_arm

:

        ldy     #nova_sched_end-nova_sched-2
                                   ; Look for the clock's reading in the
                                   ; schedule, which has two bytes for each
                                   ; message, from the last to the first

@l:

        lda     nova_clk
        cmp     nova_sched,y
        beq     @hit

        dey
        dey
        bpl     @l

@r:

        rts                        ; There is no message for this reading, so
                                   ; return from the subroutine

@hit:

        ldx     nova_sched+1,y     ; Set X to the message's token

@say:

        stx     msg_tok            ; Show token X from RUTOK as an in-flight
        lda     #MSG_EXT           ; message
        jsr     MESS

        lda     #NOVA_DLY          ; Keep it up for long enough to read, where
        sta     DLY                ; MESS has just given it a second, and return
                                   ; from the subroutine

        rts

@out:

        lda     nova_here          ; The clock has run out, so set bit 6 of
        ora     #%01000000         ; nova_here, which nova_tick_x16 is waiting
        sta     nova_here          ; for

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: nova_arm
;       Type: Subroutine
;   Category: Missions
;    Summary: The star is going: have the main flight loop come to us every
;             frame
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the sun's end.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   (X A)               What the blast's radius is to grow by each frame, in
;                       256ths of a pixel
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   nova_disarm         Put the main flight loop's last jump back as the seed
;                       has it, to STARS
;
; ******************************************************************************

nova_arm:

        sta     b_step             ; Keep the blast's rate of growth, and start
        stx     b_step+1           ; it from nothing
        stz     b_r
        stz     b_r+1

        lda     #<nova_frame_x16   ; Point the operand of the main flight loop's
        ldx     #>nova_frame_x16   ; JMP STARS at nova_frame_x16, and return
        bne     nova_point         ; from the subroutine

nova_disarm:

        lda     #<STARS            ; Point it at STARS
        ldx     #>STARS

nova_point:

        sta     nova_jmp+1
        stx     nova_jmp+2

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: rem_arm
;       Type: Subroutine
;   Category: Missions
;    Summary: We have arrived where the Supernova's star was: make it the
;             neutron star that is left
;
; ------------------------------------------------------------------------------
;
; Nothing in the game tests for the remnant as it runs. Instead, the code that
; draws a system is pointed at the remnant's own routines as we arrive in it,
; and put back as we leave, so every other system pays nothing for it. Two
; places are an instruction of three bytes, a BIT with an absolute operand as
; the game has it, which we make a JMP to the remnant's routine:
;
;   spr_seed            In sys_pal_refresh, where the star's row of colours is
;                       chosen: rem_row chooses the remnant's row
;
;   spr_tint            In sys_pal_refresh, where the backdrop is chosen:
;                       rem_bg tints it
;
; and three are a JSR sun_span in sun_row_x16, whose operand we point at the
; remnant's spans, which fill the row with a pattern instead of one colour:
;
;   sunr_c1, sunr_c2    The corona's two calls: rem_cor_span, a random lace
;
;   sunr_k              The core's call: rem_core_span, the facets
;
; The sun's size and its fringe take two more:
;
;   suns_j              The JMP SUN_body in sun_shim, which we point at
;                       rem_sun, to draw the sun at a quarter of its size
;
;   sunl_cnt            The AND CNT in sun_loop_x16 that sizes the fringe of
;                       each row, which we make an AND with an immediate, so
;                       rem_sun can give the small star the full sun's fringe
;
; The system itself takes four more, as there is no station here, and nothing
; comes to the system:
;
;   stn_wpls            The JSR WPLS in the main flight loop that takes the sun
;                       out of its slot as we come within range of the planet,
;                       to make way for the station, which we make a BIT, so the
;                       star stays
;
;   stn_nwsps           The JSR NWSPS after it that adds the station, which we
;                       point at rem_wreck_x16, so the wreck is scattered there
;                       instead, once a visit (rem_wreck makes the call a BIT
;                       when it has done so), and no station comes
;
;   pod_bne             The BNE in the main flight loop that refuses the escape
;                       pod in witchspace, which we make a BRA, so it is refused
;                       here too: it would take us to a station
;
;   nmj_bmi             The BMI in nova_mj_x16 that spawns nothing in the doomed
;                       system, which we make a BRA, so nothing is spawned here
;
; The planet is scorched, which takes three more:
;
;   spr_pl, spr_pl1     The two loads of the planet's colour in sys_pal_refresh,
;                       which we point at rem_pl_pal, an ember orange
;
;   rem_vbl_j           The vertical blank's call of rem_vbl in x16-irq, a BIT
;                       as the game has it, which we make a JSR, so the whole
;                       planet's colour drifts through a run of ember hues
;
; nova_arrive puts them all back before it looks at a new system, a new game
; does the same in nova_wake, and a mis-jump, which never reaches nova_arrive,
; asks for it with request 20.
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   rem_disarm          Put every instruction back as the game has it
;
; ******************************************************************************

rem_arm:

        lda     #<rem_cor_span     ; Point the corona's two calls of sun_span
        sta     sunr_c1+1          ; at rem_cor_span
        sta     sunr_c2+1
        lda     #>rem_cor_span
        sta     sunr_c1+2
        sta     sunr_c2+2

        lda     #<rem_core_span    ; Point the core's call at rem_core_span
        sta     sunr_k+1
        lda     #>rem_core_span
        sta     sunr_k+2

        lda     #<rem_sun          ; Point the jump in sun_shim at rem_sun,
        sta     suns_j+1           ; which draws the sun at a quarter of its
                                   ; size
        lda     #>rem_sun
        sta     suns_j+2

        lda     #OP_AND_IMM        ; Make the fringe's AND CNT an AND with an
        sta     sunl_cnt           ; immediate, whose operand rem_sun sets each
                                   ; time that it draws the star

        lda     #OP_BIT            ; Make the main flight loop's call of WPLS a
        sta     stn_wpls           ; BIT, so as we come within range of the
                                   ; planet, the star stays in its slot

        lda     #<rem_wreck_x16    ; Point the call of NWSPS after it at
        sta     stn_nwsps+1        ; rem_wreck_x16, so the wreck is scattered
        lda     #>rem_wreck_x16    ; where the station would have been, and no
        sta     stn_nwsps+2        ; station comes (rem_wreck makes the call a
                                   ; BIT once it has done so, so it happens
                                   ; once a visit; the opcode is the JSR that
                                   ; the game has, or that rem_disarm left)
        lda     #OP_JSR
        sta     stn_nwsps

        lda     #OP_BRA            ; Make the escape pod's test for witchspace
        sta     pod_bne            ; and the spawner's test for the doomed
        sta     nmj_bmi            ; system a BRA, so the pod is refused and
                                   ; nothing is spawned

        lda     #<rem_bg           ; Point the operand at spr_tint at rem_bg
        sta     spr_tint+1
        lda     #>rem_bg
        sta     spr_tint+2

        lda     #<rem_pl_pal       ; Point the two loads of the planet's colour
        sta     spr_pl+1           ; at rem_pl_pal, the scorched planet's ember
        lda     #<(rem_pl_pal+1)   ; orange
        sta     spr_pl1+1
        lda     #>rem_pl_pal
        sta     spr_pl+2
        lda     #>(rem_pl_pal+1)
        sta     spr_pl1+2

        lda     #OP_JSR            ; Make the vertical blank's BIT rem_vbl a
        sta     rem_vbl_j          ; JSR, so the planet's hue drifts

        ldx     #<rem_row          ; Set (Y X) to rem_row, for the operand at
        ldy     #>rem_row          ; spr_seed

        lda     #OP_JMP            ; Set A to the opcode of a JMP, and jump to
        bne     rem_point          ; rem_point to write them (this BNE is
                                   ; effectively a JMP, as A is never zero)

rem_disarm:

        lda     #<sun_span         ; Point all three calls in sun_row_x16 back
        sta     sunr_c1+1          ; at sun_span
        sta     sunr_c2+1
        sta     sunr_k+1
        lda     #>sun_span
        sta     sunr_c1+2
        sta     sunr_c2+2
        sta     sunr_k+2

        lda     #<SUN_body         ; Point the jump in sun_shim back at SUN_body
        sta     suns_j+1
        lda     #>SUN_body
        sta     suns_j+2

        lda     #OP_AND_ZP         ; Put the fringe's AND CNT back
        sta     sunl_cnt
        lda     #CNT
        sta     sunl_cnt+1

        lda     #OP_JSR            ; Put the calls of WPLS and NWSPS back
        sta     stn_wpls
        sta     stn_nwsps
        lda     #<NWSPS
        sta     stn_nwsps+1
        lda     #>NWSPS
        sta     stn_nwsps+2

        lda     #OP_BNE            ; Put the escape pod's BNE back
        sta     pod_bne

        lda     #OP_BMI            ; Put the spawner's BMI back
        sta     nmj_bmi

        lda     #<planet_pal       ; Point the two loads of the planet's colour
        sta     spr_pl+1           ; back at planet_pal, the colours by the
        lda     #<(planet_pal+1)   ; economy
        sta     spr_pl1+1
        lda     #>planet_pal
        sta     spr_pl+2
        lda     #>(planet_pal+1)
        sta     spr_pl1+2

        lda     #OP_BIT            ; Put the vertical blank's BIT rem_vbl back,
        sta     rem_vbl_j          ; so the planet's colour stays as painted

        ldx     #<nova_here        ; Point the operand at spr_tint back at
        ldy     #>nova_here        ; nova_here, as the game has it, and set
        stx     spr_tint+1         ; (Y X) to the same for the operand at
        sty     spr_tint+2         ; spr_seed

        lda     #OP_BIT            ; Set A to the opcode of a BIT with an
                                   ; absolute operand

rem_point:

        stx     spr_seed+1         ; Write the operand at spr_seed
        sty     spr_seed+2

        sta     spr_seed           ; Write the opcode at both places
        sta     spr_tint

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: rem_tock
;       Type: Subroutine
;   Category: Missions
;    Summary: Sound the neutron star's beat: a low tock on the YM2151
;
; ------------------------------------------------------------------------------
;
; Request 21, from rem_sun in x16-draw, on the first frame of a beat that the
; neutron star is drawn in, so the beat is heard once a second while the star
; is in view.
;
; The tock is one short note on channel REM_CH of the YM2151, set up afresh
; each time, so whatever used the channel last does not matter. Only the first
; operator sounds, with its own output fed back into it for the click at the
; start, and it starts at full level and decays to silence on its own, so the
; note needs no attention once it has started. The explosion's thump has
; channel 1 and the hyperspace sounds have channels 0, 2, 3 and 4, so nothing
; else that can sound in flight here cuts it off. The docking music owns every
; channel while it plays, so there is no tock then.
;
; The level falls by REM_TL_STEP (0.75 dB each) for each time that the radius
; of the sun halves, from REM_TL at a radius of 128 or more, so the tock is
; louder the closer we come, and the volume setting cuts it as it does the
; hyperspace sounds: 6 dB a step below 7, and silence at 0.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   K                   The radius of the sun, before rem_sun cuts it
;
; ******************************************************************************

rem_tock:

        lda     rem_axis           ; Turn the axis of the beams on by REM_TURN,
        clc                        ; so they point a new way on each beat, and
        adc     #REM_TURN          ; do so whether or not the tock is heard
        sta     rem_axis

        lda     DNOIZ              ; If the sound is off, return from the
        bne     rtk_rts            ; subroutine

        bit     mus_on             ; If the music is playing, it owns the
        bmi     rtk_rts            ; YM2151, so return from the subroutine

        lda     VOL                ; If the volume is set to 0, return from the
        beq     rtk_rts            ; subroutine

        eor     #7                 ; Set A = (7 - VOL) * 8, the cut in the level
        asl     a                  ; for the volume setting, in 0.75 dB steps,
        asl     a                  ; which leaves the C flag clear, as A is 48
        asl     a                  ; at most

        adc     #REM_TL + 7 * REM_TL_STEP ; Add the level for the smallest sun,
                                   ; a radius of 1, which is seven halvings
                                   ; below 128

        ldx     K                  ; Copy the radius into d_t, so we can halve
        stx     d_t                ; it without changing K

rtk_half:

        lsr     d_t                ; Halve the copy of the radius, and if that
        beq     rtk_play           ; leaves 0, jump to rtk_play with the level
                                   ; in A

        sec                        ; Otherwise the sun is twice as large as the
        sbc     #REM_TL_STEP       ; last size we tried, so make the tock louder
        bra     rtk_half           ; by a step and loop back to halve it again

rtk_play:

        pha                        ; Store the level on the stack

        ldx     #$08               ; Key the channel off, so its envelope starts
        lda     #REM_CH            ; again when we key it on
        jsr     ym_write

        ldy     #rtk_val - rtk_reg - 1 ; Set Y to count through the registers

rtk_reg_loop:

        ldx     rtk_reg,y          ; Write the value in rtk_val to the register
        lda     rtk_val,y          ; in rtk_reg, for each of the registers that
        jsr     ym_write           ; set up the note (ym_write leaves Y alone)

        dey                        ; Loop back for the next register
        bpl     rtk_reg_loop

        pla                        ; Retrieve the level and set the first
        ldx     #$60 + REM_CH      ; operator's total level to it (a larger
        jsr     ym_write           ; number is quieter)

        ldx     #$08               ; Key the channel on, with all four of its
        lda     #%01111000 | REM_CH ; operators, returning from the subroutine
        jmp     ym_write           ; using a tail call

rtk_rts:

        rts                        ; Return from the subroutine

REM_CH      = 7                    ; The tock's channel on the YM2151

REM_TURN    = 4                    ; How far the beams' axis turns at each beat,
                                   ; in 128ths of a turn: 11.25 degrees, so it
                                   ; comes full circle in 32 beats

REM_TL      = 12                   ; The tock's level at a radius of 128 or
                                   ; more, in 0.75 dB steps down from full

REM_TL_STEP = 4                    ; How much quieter the tock is each time the
                                   ; radius halves: 3 dB

REM_KC      = $2A                  ; The tock's pitch: octave 2, note A (110 Hz)

REM_FB      = 6                    ; The first operator's feedback, 0 to 7: the
                                   ; click at the start of the tock

REM_D1R     = 14                   ; The rate at which the tock decays, 0 to 31
                                   ; (larger is shorter)

; The registers that set up the tock, and their values, written from the last
; to the first. The first operator's total level is written after them.

rtk_reg:

        .byte   $20 + REM_CH       ; Both outputs, the feedback and algorithm 7,
                                   ; in which all four operators are outputs
        .byte   $28 + REM_CH       ; The pitch
        .byte   $30 + REM_CH       ; No key fraction
        .byte   $38 + REM_CH       ; No vibrato or tremolo
        .byte   $40 + REM_CH       ; The first operator: no detune, multiple 1
        .byte   $68 + REM_CH       ; The other three operators are silent
        .byte   $70 + REM_CH
        .byte   $78 + REM_CH
        .byte   $80 + REM_CH       ; The first operator: the fastest attack
        .byte   $A0 + REM_CH       ; Its decay
        .byte   $C0 + REM_CH       ; A second decay, so the note never holds
        .byte   $E0 + REM_CH       ; It decays to silence, and is gone at once
                                   ; when it is keyed off

rtk_val:

        .byte   %11000111 | (REM_FB << 3)
        .byte   REM_KC
        .byte   0
        .byte   0
        .byte   $01
        .byte   $7F
        .byte   $7F
        .byte   $7F
        .byte   $1F
        .byte   REM_D1R
        .byte   $0A
        .byte   $FF

; ******************************************************************************
;
;       Name: rem_beams
;       Type: Subroutine
;   Category: Missions
;    Summary: Draw the neutron star's beams: a fan of rays from each pole
;
; ------------------------------------------------------------------------------
;
; Request 22, from rem_sun in x16-draw, on each frame of the first two steps of
; the flash after the beat, while the core is white, so the beams are seen only
; in the flash, and only while the star is in view.
;
; The beams come out of the star's two poles, which are at opposite ends of an
; axis through its centre that rem_tock turns on at each beat. Each beam is a
; tight fan of three rays that opens out from the pole in a cone of about 6
; degrees, the rays 2.8 degrees apart, so near the star they run together into
; one shaft of light. Like a laser's beam, the shaft is white at its heart and
; coloured at its edges, in the star's own two colours: the ray in the middle
; is the corona's lavender white and the two either side of it the core's
; electric blue, and they are drawn from the edges in, so the white is on top.
; The rays either side are shorter, so each beam tapers. The rays are drawn
; from the centre of the star, and rem_sun draws the star over them, so the
; beams seem to come out from behind its core.
;
; The beams are REM_BEAM_BASE * 2 pixels long, plus eight times the core's
; radius on this frame, so a distant star throws long beams and a close one
; throws them right across the view, up to 510 pixels. The lengths are worked
; in half-pixels so they fit into a byte, and rbm_mul doubles its results. On
; the second step of the flash the beams are a quarter shorter. The clipper
; takes care of rays that run out of the view.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   K                   The radius of the core on this frame
;
;   K3(1 0)             The x-coordinate of the centre of the star
;
;   K4(1 0)             The y-coordinate of the centre of the star
;
; ******************************************************************************

rem_beams:

        lda     K                  ; Set A = 4 * K + REM_BEAM_BASE, the length
        asl     a                  ; of the beams in half-pixels, or 255 if that
        bcs     rbm_long           ; does not fit into a byte (the C flag is
        asl     a                  ; clear for the addition, as neither shift
        bcs     rbm_long           ; overflowed)
        adc     #REM_BEAM_BASE
        bcc     rbm_step

rbm_long:

        lda     #255               ; The length does not fit, so set A = 255

rbm_step:

        ldx     con_tick           ; If this is the second step of the flash
        cpx     #4                 ; (four vertical blanks or more into the
        bcc     rbm_len            ; second), take a quarter off the length:
        sta     rb_len             ; A = A - A / 4
        lsr     a
        lsr     a
        sta     d_t
        lda     rb_len
        sec
        sbc     d_t

rbm_len:

        sta     rb_len             ; Store the length of the beams in rb_len

        lda     col_force          ; Store the colour override on the stack, so
        pha                        ; we can put it back when we are done

        ldy     #rb_taper - rb_off - 1 ; There are six rays, three in each beam,
                                   ; so set a counter in Y for them, which
                                   ; counts down, so the rays are drawn from the
                                   ; edges of the beams in

rbm_ray:

        lda     rb_col,y           ; Draw this ray in its colour from rb_col
        sta     col_force

        lda     rb_len             ; Set A to the length of the beams, and X to
        ldx     rb_taper,y         ; the taper of this ray from rb_taper. If the
        beq     rbm_q              ; taper is 0, this is the ray in the middle
                                   ; of the beam, which has the full length, so
                                   ; jump to rbm_q

:       lsr     a                  ; Otherwise shift A right by the taper, to
        dex                        ; give the part of the length that this ray
        bne     :-                 ; is shorter by

        sta     d_t                ; Set A = rb_len - A, the length of this ray
        lda     rb_len
        sec
        sbc     d_t

rbm_q:

        sta     Q                  ; Set Q to the length of the ray in
                                   ; half-pixels, for rbm_mul

        lda     rb_off,y           ; Set d_t1 to the ray's angle, which is the
        clc                        ; axis plus the ray's offset from rb_off, in
        adc     rem_axis           ; 128ths of a turn
        and     #127
        sta     d_t1

        clc                        ; Set X to the angle plus a quarter of a
        adc     #32                ; turn, which gives the cosine of the angle
        and     #127               ; from the sine table
        tax

        jsr     rbm_mul            ; Set (rb_dh A) = Q * cos(angle), the ray's
                                   ; offset along the x-axis

        clc                        ; Set XX15(5 4) = K3(1 0) + (rb_dh A), the
        adc     K3                 ; x-coordinate of the outer end of the ray
        sta     XX15+4
        lda     rb_dh
        adc     K3+1
        sta     XX15+5

        ldx     d_t1               ; Set (rb_dh A) = Q * sin(angle), the ray's
        jsr     rbm_mul            ; offset along the y-axis

        clc                        ; Set XX12(1 0) = K4(1 0) + (rb_dh A), the
        adc     K4                 ; y-coordinate of the outer end of the ray
        sta     XX12
        lda     rb_dh
        adc     K4+1
        sta     XX12+1

        lda     K3                 ; Set (XX15(1 0), XX15(3 2)) to the centre of
        sta     XX15               ; the star, the inner end of the ray
        lda     K3+1
        sta     XX15+1
        lda     K4
        sta     XX15+2
        lda     K4+1
        sta     XX15+3

        phy                        ; Store the counter on the stack, as LOINQ
                                   ; changes Y

        jsr     LL145              ; Clip the ray to the view, and if any of it
        bcs     :+                 ; is in view, draw it
        jsr     LOINQ

:

        ply                        ; Retrieve the counter

        dey                        ; Loop back for the next ray, until we have
        bpl     rbm_ray            ; drawn all six

        pla                        ; Put the colour override back as it was
        sta     col_force

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: rbm_mul
;       Type: Subroutine
;   Category: Missions
;    Summary: Calculate (rb_dh A) = 2 * Q * sin(X), as a signed 16-bit number
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The angle, in 128ths of a turn (0 to 127)
;
;   Q                   The length to multiply by, in half-pixels (0 to 255)
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   (rb_dh A)           2 * Q * sin(X), the offset in pixels, from -510 to 510
;
;   X, Y                X and Y are preserved
;
; ******************************************************************************

rbm_mul:

        lda     rb_sin,x           ; Set A to the sine from the table, which has
        asl     a                  ; the sign in bit 7 and the size in bits 0 to
                                   ; 6, so this shifts the sign into the C flag
                                   ; and leaves A = 2 * size, from 0 to 254

        ror     rb_sg              ; Shift the sign into bit 7 of rb_sg

        jsr     FMLTU              ; Set A = A * Q / 256, the size of the result
                                   ; in half-pixels

        stz     rb_dh              ; Set (rb_dh A) = 2 * A, the size of the
        asl     a                  ; result in pixels
        rol     rb_dh

        bit     rb_sg              ; If the sine is positive, return from the
        bpl     rbm_rts            ; subroutine

        eor     #$FF               ; Otherwise negate (rb_dh A), by flipping
        clc                        ; all the bits and adding 1, which gives the
        adc     #1                 ; negative result (and 0 when the size is 0)
        pha
        lda     rb_dh
        eor     #$FF
        adc     #0
        sta     rb_dh
        pla

rbm_rts:

        rts                        ; Return from the subroutine

REM_BEAM_BASE = 24                 ; The length that every beam has, before the
                                   ; core's radius is added, in half-pixels: 48
                                   ; pixels

; The six rays: their offsets from the axis in 128ths of a turn, in the order
; that they are drawn in from the last to the first, so the edges of the two
; beams go first and the middles last. The beam from one pole is round the
; axis and the beam from the other half a turn round

rb_off:

        .byte   0, 64              ; The middles of the two beams
        .byte   128 - 1, 1         ; Either side of the middle of the first
        .byte   64 - 1, 64 + 1     ; Either side of the middle of the second

; The rays' tapers: a ray is shorter than the beam's length by the length
; shifted right by its taper, so the rays either side of the middle are an
; eighth shorter (0 is the middle ray, at the full length)

rb_taper:

        .byte   0, 0
        .byte   3, 3, 3, 3

; The rays' colours, as palette slots from the remnant's row of class_pal, the
; star's own two colours: the corona's lavender white (STAR2) in the middle,
; and the core's electric blue (STAR1) either side of it

rb_col:

        .byte   10, 10
        .byte   9, 9, 9, 9

; The sine table: 128 sines for a whole turn, each with the sign in bit 7 and
; 127 times the size of the sine in bits 0 to 6

rb_sin:

        .byte   $00, $06, $0C, $13, $19, $1F, $25, $2B ; 0 to 7
        .byte   $31, $36, $3C, $41, $47, $4C, $51, $55 ; 8 to 15
        .byte   $5A, $5E, $62, $66, $6A, $6D, $70, $73 ; 16 to 23
        .byte   $75, $78, $7A, $7B, $7D, $7E, $7E, $7F ; 24 to 31
        .byte   $7F, $7F, $7E, $7E, $7D, $7B, $7A, $78 ; 32 to 39
        .byte   $75, $73, $70, $6D, $6A, $66, $62, $5E ; 40 to 47
        .byte   $5A, $55, $51, $4C, $47, $41, $3C, $36 ; 48 to 55
        .byte   $31, $2B, $25, $1F, $19, $13, $0C, $06 ; 56 to 63
        .byte   $00, $86, $8C, $93, $99, $9F, $A5, $AB ; 64 to 71
        .byte   $B1, $B6, $BC, $C1, $C7, $CC, $D1, $D5 ; 72 to 79
        .byte   $DA, $DE, $E2, $E6, $EA, $ED, $F0, $F3 ; 80 to 87
        .byte   $F5, $F8, $FA, $FB, $FD, $FE, $FE, $FF ; 88 to 95
        .byte   $FF, $FF, $FE, $FE, $FD, $FB, $FA, $F8 ; 96 to 103
        .byte   $F5, $F3, $F0, $ED, $EA, $E6, $E2, $DE ; 104 to 111
        .byte   $DA, $D5, $D1, $CC, $C7, $C1, $BC, $B6 ; 112 to 119
        .byte   $B1, $AB, $A5, $9F, $99, $93, $8C, $86 ; 120 to 127

; ******************************************************************************
;
;       Name: rem_lod
;       Type: Subroutine
;   Category: Missions
;    Summary: Refuse a commander file that is docked in the remnant of the
;             Supernova
;
; ------------------------------------------------------------------------------
;
; This is request 23, which LOD makes once a commander file is in the file
; buffer, before the file is copied over the last saved commander. The remnant
; has no station, so a file that is docked there is refused, as an illegal
; file is: LOD jumps to ELT2F, which prints "ILLEGAL ELITE II FILE", waits for
; a key and shows the disc menu again. Only an edited file can be docked there,
; as the game saves only when docked. A file edited to a neighbouring system
; loads, as the jump into the remnant runs the arrival check.
;
; The file is docked in the remnant if its extension is one that ext_load
; keeps, the Supernova's two bits in it are %10 (the star has gone), the file
; is in the Supernova's galaxy, and the file is docked at the Supernova's
; system. That system is the one that TT111 picks from the file's coordinates,
; as a game starts with ping, TT111 and jmp, so the walk below is TT111's: the
; distance is half the x-distance plus half the y-distance, and the first of
; the nearest systems wins. The file's seeds and coordinates are read from the
; buffer, as a variable's offset in the file is its address less TP.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Set if the file is refused, clear if it loads
;
; ******************************************************************************

rem_lod:

        lda     commbuf+EXT_OFF+X_VER
                                   ; If the version of the file's extension is
        cmp     #EXT_VERSION       ; not ours, ext_load will empty it, so the
        bne     @ok                ; star has not gone: jump to @ok to load the
                                   ; file

        lda     #<(commbuf+EXT_OFF)
                                   ; Calculate the checksum of the file's
        ldx     #>(commbuf+EXT_OFF)
                                   ; extension
        jsr     ext_sum_at

        lda     e_s1               ; If the first byte of the checksum does not
        cmp     commbuf+EXT_OFF+X_CHK
                                   ; match, ext_load will empty the extension,
        bne     @ok                ; so jump to @ok to load the file

        lda     e_s2               ; If the second byte does not match, jump to
        cmp     commbuf+EXT_OFF+X_CHK2
                                   ; @ok to load the file
        bne     @ok

        lda     commbuf+EXT_OFF+X_TP2
                                   ; If the Supernova's two bits are not %10,
        and     #%00000011         ; the star has not gone, so jump to @ok to
        cmp     #%00000010         ; load the file
        bne     @ok

        lda     commbuf+GCNT-TP    ; If the file is in the galaxy that the
        cmp     commbuf+EXT_OFF+X_NOVA+1
                                   ; Supernova was in, jump to @walk to find
        beq     @walk              ; the system that the file is docked at

@ok:

        clc                        ; Clear the C flag to load the file

        rts                        ; Return from the subroutine

@walk:

        ldx     #5                 ; Copy the seeds of system 0 in the file's
                                   ; galaxy into d_seed
:

        lda     commbuf+QQ21-TP,x
        sta     d_seed,x

        dex
        bpl     :-

        lda     #127               ; Set rl_min to 127, the distance to beat,
        sta     rl_min             ; as TT111 sets T

        lda     commbuf+EXT_OFF+X_NOVA
                                   ; Set rl_sys to the number of a system other
        eor     #1                 ; than the Supernova's, which is the answer
        sta     rl_sys             ; if no system is nearer than 127

        stz     d_n                ; Start the walk from system 0

@sys:

        lda     d_seed+3           ; Set A = |x - QQ0|, where x is the system's
        sec                        ; x-coordinate (s1_hi) and QQ0 is the file's
        sbc     commbuf+QQ0-TP
        bcs     :+                 ; If the subtraction did not borrow, A is
                                   ; already positive, so skip the next two
                                   ; instructions

        eor     #$FF               ; Otherwise negate A (the C flag is clear)
        adc     #1

:

        lsr     a                  ; Set rl_half = A / 2
        sta     rl_half

        lda     d_seed+1           ; Set A = |y - QQ1|, where y is the system's
        sec                        ; y-coordinate (s0_hi) and QQ1 is the file's
        sbc     commbuf+QQ1-TP
        bcs     :+                 ; If the subtraction did not borrow, A is
                                   ; already positive, so skip the next two
                                   ; instructions

        eor     #$FF               ; Otherwise negate A (the C flag is clear)
        adc     #1

:

        lsr     a                  ; Set A = rl_half + A / 2, the distance as
        clc                        ; TT111 measures it
        adc     rl_half

        cmp     rl_min             ; If A >= rl_min, the system is no nearer
        bcs     @next              ; than the nearest so far, so jump to @next

        sta     rl_min             ; This is the nearest system so far, so keep
        lda     d_n                ; its distance in rl_min and its number in
        sta     rl_sys             ; rl_sys

@next:

        jsr     d_twist            ; Twist the seeds four times to make the next
        jsr     d_twist            ; system's
        jsr     d_twist
        jsr     d_twist

        inc     d_n                ; Count the system, and loop back until we
        bne     @sys               ; have been through all 256

        lda     rl_sys             ; If the file is not docked at the
        cmp     commbuf+EXT_OFF+X_NOVA
                                   ; Supernova's system, jump to @ok to load
        bne     @ok                ; the file

        sec                        ; The file is docked in the remnant, which
                                   ; has no station, so set the C flag to
                                   ; refuse it

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: rem_hue
;       Type: Subroutine
;   Category: Missions
;    Summary: Drift the scorched planet's colour through a run of ember hues
;
; ------------------------------------------------------------------------------
;
; This runs in the vertical blank, through rem_vbl, while we are in the remnant
; of the Supernova. The whole planet, outline, crater or meridians, is drawn in
; palette entry 13, and this writes entry 13 on every blank from rem_hues, a
; run of eight hues from a deep red to an amber yellow, stepping up the run and
; back down it, one step every REM_HUE_WAIT blanks. It writes the entry on
; every blank, not only on a step, so the economy's colour that a view change
; paints there is gone by the next blank.
;
; This is the one palette entry in the game that is cycled. Entry 13 is the
; planet's alone in flight, so nothing else changes colour with it. On the
; screens that load the screens' table, entry 13 is a star colour on the
; chart, so then nothing is written.
;
; The interrupt can come in the middle of a line or a cache fill, so the state
; of the VERA is saved first and put back afterwards, as the sound engine does:
; VERA_CTRL, FX_CTRL (zeroed while we write, so a fill's cache mode does not
; turn our two bytes into four) and ADDR0.
;
; ******************************************************************************

REM_HUE_WAIT = 12                  ; The vertical blanks between steps of the
                                   ; drift: 16 steps make a drift up and down of
                                   ; 192 blanks, 3.2 seconds

rem_hue:

        lda     pal_regime         ; If the screens' table is loaded, entry 13
        bne     rhu_rts            ; is not the planet's, so return from the
                                   ; subroutine

        dec     rh_wait            ; Count down the blanks to the next step, and
        bpl     rhu_write          ; if there are some left, jump to rhu_write

        lda     #REM_HUE_WAIT-1    ; Start the count to the next step again
        sta     rh_wait

        inc     rh_step            ; Take the next step

rhu_write:

        lda     rh_step            ; Set A to the step, 0 to 15
        and     #15

        cmp     #8                 ; If the step is 8 to 15, we are coming back
        bcc     rhu_up             ; down the run, so fold it into 7 to 0
        eor     #15

rhu_up:

        asl     a                  ; Set X to the offset of the step's hue in
        tax                        ; rem_hues, two bytes a hue

        lda     VERA_CTRL          ; Store VERA_CTRL on the stack
        pha

        lda     #4                 ; Set DCSEL to 2 to reach FX_CTRL, store it
        sta     VERA_CTRL          ; on the stack and zero it
        lda     VERA_FX_CTRL
        pha
        stz     VERA_FX_CTRL

        stz     VERA_CTRL          ; Select ADDR0, and store its three bytes on
        lda     VERA_ADDR_L        ; the stack
        pha
        lda     VERA_ADDR_M
        pha
        lda     VERA_ADDR_H
        pha

        lda     #<(VRAM_PALETTE + 2*13)
                                   ; Point ADDR0 at palette entry 13, the
        sta     VERA_ADDR_L        ; planet, stepping by one byte
        lda     #>(VRAM_PALETTE + 2*13)
        sta     VERA_ADDR_M
        lda     #ADDRH_PAL
        sta     VERA_ADDR_H

        lda     rem_hues,X         ; Write the step's hue to entry 13
        sta     VERA_DATA0
        lda     rem_hues+1,X
        sta     VERA_DATA0

        pla                        ; Put ADDR0 back
        sta     VERA_ADDR_H
        pla
        sta     VERA_ADDR_M
        pla
        sta     VERA_ADDR_L

        lda     #4                 ; Put FX_CTRL back as we found it, so a fill
        sta     VERA_CTRL          ; that we interrupted goes on as it was
        pla
        sta     VERA_FX_CTRL

        pla                        ; And put VERA_CTRL back
        sta     VERA_CTRL

rhu_rts:

        rts                        ; Return from the subroutine

; The scorched planet's hues, as palette words (GB, then R), from a deep red to
; an amber yellow. The fourth is the ember orange that rem_pl_pal paints when
; we arrive.

rem_hues:

        .byte   $00, $09           ; 900, a deep red
        .byte   $10, $0A           ; A10
        .byte   $20, $0B           ; B20
        .byte   $40, $0C           ; C40, the ember orange
        .byte   $50, $0D           ; D50
        .byte   $70, $0E           ; E70
        .byte   $90, $0F           ; F90
        .byte   $B0, $0F           ; FB0, an amber yellow

; ******************************************************************************
;
;       Name: rem_sel
;       Type: Subroutine
;   Category: Missions
;    Summary: Is the selected system the remnant of the Supernova?
;
; ------------------------------------------------------------------------------
;
; The selected system is the one the chart's cursor is on, whose seeds are in
; QQ15, and it is the remnant if the Supernova is over (its two bits are %10),
; we are in its galaxy, and the seeds are those of its system. The system's
; seeds are made from the galaxy's (QQ21) by twisting them four times a system,
; as TT111 makes them, rather than taken from ZZ, which the flight code uses as
; temporary storage after TT111 has left the selected system's number there.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Set if the selected system is the remnant, clear if not
;
; ******************************************************************************

rem_sel:

        lda     ext_live+X_TP2     ; If the Supernova's two bits are not %10,
        and     #%00000011         ; the star has not gone, so jump to rsl_no to
        cmp     #%00000010         ; return with the C flag clear
        bne     rsl_no

        lda     GCNT               ; If we are not in the galaxy that the
        cmp     ext_live+X_NOVA+1  ; Supernova was in, jump to rsl_no
        bne     rsl_no

        ldx     #5                 ; Copy the seeds of system 0 in this galaxy
                                   ; into d_seed
:

        lda     QQ21,x
        sta     d_seed,x

        dex
        bpl     :-

        ldy     ext_live+X_NOVA    ; Set Y to the number of the Supernova's
                                   ; system, the systems to twist past

        beq     rsl_cmp            ; If it is system 0, jump to rsl_cmp, as
                                   ; d_seed already has its seeds

rsl_next:

        jsr     d_twist            ; Twist the seeds four times to make the next
        jsr     d_twist            ; system's (d_twist leaves Y alone)
        jsr     d_twist
        jsr     d_twist

        dey                        ; Loop back until we have the Supernova's
        bne     rsl_next           ; system's seeds

rsl_cmp:

        ldx     #5                 ; If d_seed is not the selected system's
                                   ; seeds, jump to rsl_no
:

        lda     d_seed,x
        cmp     QQ15,x
        bne     rsl_no

        dex
        bpl     :-

        sec                        ; The selected system is the remnant, so set
        rts                        ; the C flag and return from the subroutine

rsl_no:

        clc                        ; Clear the C flag, as the selected system is
        rts                        ; not the remnant, and return from the
                                   ; subroutine

; ******************************************************************************
;
;       Name: rem_data
;       Type: Subroutine
;   Category: Missions
;    Summary: Print the data screen's figures zeroed for the remnant of the
;             Supernova
;
; ------------------------------------------------------------------------------
;
; This is request 24, which TT25 makes before it prints the selected system's
; economy. If the selected system is the remnant, its figures are printed here
; in place of TT25's, with the game's own labels and number printers so they
; are laid out as TT25 lays them out: no economy, no government, a tech level
; of 0, no population (and no species, as there is no one to name), and no
; productivity. TT25 then jumps on to the average radius, as the scorched
; planet is still there.
;
; "NONE" is printed a letter at a time through TT27 in Sentence Case: the
; colon after each label leaves the next letter in capitals, so it reads
; "None", as an economy or a government does.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Set if the figures have been printed, clear if the
;                       selected system is not the remnant, and TT25 is to
;                       print its own
;
; ******************************************************************************

rem_data:

        jsr     rem_sel            ; If the selected system is not the remnant,
        bcc     rdt_rts            ; return from the subroutine with the C flag
                                   ; clear

        lda     #194               ; Print recursive token 34 ("ECONOMY")
        jsr     TT68               ; followed by a colon, then "None" and a
        jsr     rdt_none           ; paragraph break

        lda     #162               ; Print recursive token 2 ("GOVERNMENT")
        jsr     TT68               ; followed by a colon, then "None" and a
        jsr     rdt_none           ; paragraph break

        lda     #196               ; Print recursive token 36 ("TECH.LEVEL")
        jsr     TT68               ; followed by a colon

        ldx     #0                 ; Print 0 as TT25 prints the tech level, as
        clc                        ; a number without a decimal point, then a
        jsr     pr2                ; paragraph break
        jsr     TTX69

        lda     #192               ; Print recursive token 32 ("POPULATION")
        jsr     TT68               ; followed by a colon

        sec                        ; Print 0 as TT25 prints the population, in
        ldx     #0                 ; tenths with a decimal point, and recursive
        jsr     pr2                ; token 38 (" BILLION") and a paragraph
        lda     #198               ; break
        jsr     TT60

        lda     #193               ; Print recursive token 33 ("GROSS
        jsr     TT68               ; PRODUCTIVITY") followed by a colon

        ldx     #0                 ; Print 0 as TT25 prints the productivity, to
        ldy     #0                 ; five digits, then a space
        jsr     pr6
        jsr     TT162

        stz     QQ17               ; Print "M" in ALL CAPS, then recursive token
        lda     #'M'               ; 66 (" CR") and a paragraph break, as TT25
        jsr     TT27               ; does
        lda     #226
        jsr     TT60

        sec                        ; Set the C flag, as the figures are printed

rdt_rts:

        rts                        ; Return from the subroutine

rdt_none:

        lda     #'N'               ; Print "None" a letter at a time, which
        jsr     TT27               ; Sentence Case prints with a capital N
        lda     #'O'
        jsr     TT27
        lda     #'N'
        jsr     TT27
        lda     #'E'
        jsr     TT27

        jmp     TTX69              ; Print a paragraph break, returning from the
                                   ; subroutine using a tail call

; ******************************************************************************
;
;       Name: rem_desc
;       Type: Subroutine
;   Category: Missions
;    Summary: Print the data screen's description of the remnant of the
;             Supernova
;
; ------------------------------------------------------------------------------
;
; This is request 25, which pdesc_colour_shim (x16-text) makes before it calls
; PDESC to print the selected system's description. If the selected system is
; the remnant, its description is printed here in place of the "goat soup":
; token 64 in RUTOK, laid out as the Master's own mission descriptions are,
; which name the system and warn us off.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Set if the description has been printed, clear if the
;                       selected system is not the remnant, and PDESC is to
;                       print its own
;
; ******************************************************************************

rem_desc:

        jsr     rem_sel            ; If the selected system is not the remnant,
        bcc     rds_rts            ; return from the subroutine with the C flag
                                   ; clear

        lda     #TOK_REM_DESC      ; Print the remnant's description
        jsr     DETOK3

        sec                        ; Set the C flag, as it is printed

rds_rts:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: rem_wreck
;       Type: Subroutine
;   Category: Missions
;    Summary: Scatter the wreck of the station in the remnant of the Supernova,
;             with a pair of pirates picking it over
;
; ------------------------------------------------------------------------------
;
; This is request 26. As we come within range of the planet, the main flight
; loop would put the station in the sky, and in the remnant rem_wreck_x16
; takes that call: INWK holds the point where the station would have been, and
; the wreck is scattered a quarter of the way from us to it. The call comes
; when that point is within 192 of us on every axis (x_hi, y_hi and z_hi),
; which is near enough to see a station, but a canister is too small to see
; from there, and the scanner shows nothing past 64, so a wreck at the point
; itself would go unseen. A quarter of the way is within 48, so the wreck is
; on the scanner as soon as it is in the sky, and lies on our way in. Three
; alloy plates and three cargo canisters, two of the canisters full of fuel
; (FUEL_MARK, poured into the tank by rem_fuel_got when scooped), and the
; third ordinary cargo. They look alike: we only know which is fuel when we
; scoop it. A pair of pirates is already at the wreck.
;
; Each piece is a clean INWK (ZINF) at the point, moved by a random amount of up
; to 254 on each axis (SFS2), drifting slowly and tumbling as debris does, so
; the wreck spreads as it drifts. Each pirate is Ze's hostile ship, with a hull
; from con_hulls as the contracts' pirates have, moved to the wreck twice as
; far. If the bubble fills, what is left is not added.
;
; The call is made a BIT first, so the wreck comes once a visit, however often
; we come within range of the planet: rem_arm points it here again on the next
; arrival.
;
; ******************************************************************************

REM_PIRATES = 2                    ; The pirates at the wreck

rem_wreck:

        lda     #OP_BIT            ; Make the main flight loop's call here a
        sta     stn_nwsps          ; BIT, so the wreck comes once a visit

        ldx     #8                 ; Keep the point where the station would have
                                   ; been in rw_at
:

        lda     INWK,x
        sta     rw_at,x

        dex
        bpl     :-

        ldx     #6                 ; Divide each of its three coordinates by
                                   ; four, so rw_at is a quarter of the way from
                                   ; us to the point. Only the low two bytes
                                   ; are shifted: the main flight loop calls us
                                   ; only when the sign bytes hold no magnitude
                                   ; (MAS1), so their sign bits stay as they are
:

        lsr     rw_at+1,x          ; Halve the coordinate at rw_at+X, twice
        ror     rw_at,x
        lsr     rw_at+1,x
        ror     rw_at,x

        dex                        ; Move on to the next axis, three bytes on,
        dex                        ; and loop back until we have done all three
        dex
        bpl     :-

        ldy     #rw_kinds_end-rw_kinds-2
                                   ; Set Y to the offset of the last piece in
                                   ; rw_kinds, two bytes a piece

rwk_piece:

        phy                        ; Store the offset on the stack

        jsr     rw_place           ; A clean INWK at the point, moved a little

        jsr     DORND              ; Drift slowly, at a speed of 1 to 4
        and     #3
        inc     a
        sta     INWK+27

        jsr     DORND              ; Tumble forever, in random directions, as
        ora     #%01111111         ; debris does (a counter of 127 is never
        sta     INWK+29            ; damped)
        txa
        ora     #%01111111
        sta     INWK+30

        ply                        ; Set the AI byte to the piece's mark, and A
        lda     rw_kinds+1,y       ; to its ship type
        sta     INWK+32
        lda     rw_kinds,y

        phy                        ; Into the sky, and if there is no room, jump
        jsr     con_nwshp          ; to rwk_done to stop
        ply
        bcc     rwk_done

        dey                        ; Move on to the next piece, looping back
        dey                        ; until they are all in the sky
        bpl     rwk_piece

        lda     #REM_PIRATES       ; Now the pirates
        sta     rw_n

rwk_pirate:

        jsr     Ze                 ; A hostile ship with its AI on, as the
                                   ; flight loop spawns its pirates, and A
                                   ; random

        and     #3                 ; A pirate hull by the draw, as the
        tax                        ; contracts' pirates have
        lda     con_hulls,x
        pha

        jsr     rw_move            ; Moved to the wreck, twice as far out as the
        jsr     rw_scatter         ; pieces
        jsr     rw_scatter

        pla                        ; Into the sky, and if there is no room, jump
        jsr     con_nwshp          ; to rwk_done to stop
        bcc     rwk_done

        dec     rw_n               ; Loop back until both pirates are in the sky
        bne     rwk_pirate

rwk_done:

        rts                        ; Return from the subroutine

rw_place:

        jsr     ZINF               ; Reset INWK, and fall into rw_move to move
                                   ; it to the point

rw_move:

        ldx     #8                 ; Copy the point into INWK's coordinates
:

        lda     rw_at,x
        sta     INWK,x

        dex
        bpl     :-

                                   ; Fall into rw_scatter to move it a little

rw_scatter:

        ldx     #0                 ; Move the x-coordinate, then the y and the
        jsr     rws_axis           ; z, by up to 254 each way, at random
        ldx     #3
        jsr     rws_axis
        ldx     #6

rws_axis:

        phx                        ; Store the axis on the stack, as DORND
                                   ; sets X

        jsr     DORND              ; Set A to a random sign and size

        plx                        ; Move the coordinate at INWK+X by twice A,
        jmp     SFS2               ; returning from the subroutine using a tail
                                   ; call

; The wreck's pieces, two bytes a piece: the ship type, then the mark in its AI
; byte. The last comes first.

rw_kinds:

        .byte   REM_PLT, 0         ; An alloy plate
        .byte   REM_PLT, 0         ; An alloy plate
        .byte   REM_PLT, 0         ; An alloy plate
        .byte   CON_OIL, 0         ; A cargo canister of ordinary cargo
        .byte   CON_OIL, FUEL_MARK ; A cargo canister of fuel
        .byte   CON_OIL, FUEL_MARK ; A cargo canister of fuel

rw_kinds_end:

; ******************************************************************************
;
;       Name: nova_frame (Part 1 of 2)
;       Type: Subroutine
;   Category: Missions
;    Summary: A frame of the sun's end: inside a station's space, the blast
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the sun's end. The blast's radius r grows by b_step a
; frame to BLAST_MAX, and its centre is at (0.66 * r, 0.375 * r), which takes it
; from the view's top left corner to (163, 93), near enough the middle of the
; 320 by 184 view, as r reaches its most. The multiplications are shifts:
; r/2 + r/8 + r/32, and r/4 + r/8.
;
; This is the last thing drawn in the frame, so the blast covers the ships and
; the station as it comes.
;
; ******************************************************************************

nova_frame:

        lda     SSPR               ; If we are not inside a station's space, the
        beq     nova_swell         ; sun is in the bubble, so jump to part 2 to
                                   ; swell it

        clc                        ; Grow the blast's radius, stopping it at
        lda     b_r                ; BLAST_MAX
        adc     b_step
        sta     b_r
        lda     b_r+1
        adc     b_step+1
        bcs     @max
        cmp     #BLAST_MAX
        bcc     @r

@max:

        lda     #BLAST_MAX

@r:

        sta     b_r+1

        tax                        ; If the radius is still nothing, there is
        beq     @out               ; nothing to draw yet, so return from the
                                   ; subroutine (the TAX sets the flags for A,
                                   ; which the STA has not)

        sta     K                  ; Set K(1 0) to the radius
        stz     K+1

        lsr     a                  ; Set K3(1 0) = r/2 + r/8 + r/32, the
        sta     K3                 ; centre's x-coordinate, which is 163 at
        lsr     a                  ; most, so it fits in a byte
        lsr     a
        sta     b_t
        adc     K3
        sta     K3
        lda     b_t
        lsr     a
        lsr     a
        adc     K3
        sta     K3
        stz     K3+1

        lda     b_r+1              ; Set K4(1 0) = r/4 + r/8, the centre's
        lsr     a                  ; y-coordinate
        lsr     a
        sta     K4
        lsr     a
        adc     K4
        sta     K4
        stz     K4+1

        jmp     SUN_body           ; Draw the disc, returning from the
                                   ; subroutine using a tail call

@out:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: nova_frame (Part 2 of 2)
;       Type: Subroutine
;   Category: Missions
;    Summary: A frame of the sun's end: out in the system, the sun itself swells
;
; ------------------------------------------------------------------------------
;
; The sun's data block is the second in K%, and it starts with its coordinates:
; three bytes for each of x, y and z, which are the low byte, the high byte,
; and a byte with the sign in bit 7 and the top of the magnitude in the rest. We
; take a sixteenth off the magnitude of each, which is the same fraction off
; all three, so the sun stays where it is in our view and comes closer. We stop
; when it is on top of us, by which time the flight loop's check on its heat
; has had its say.
;
; ******************************************************************************

nova_swell:

        lda     K_pct+NI+8         ; If the sun's z-coordinate is already less
        and     #%01111111         ; than 512, it fills the sky, so return from
        bne     :+                 ; the subroutine
        lda     K_pct+NI+7
        cmp     #2
        bcc     @out

:

        ldx     #6                 ; Set X to the offset of each coordinate in
                                   ; turn: 6 for z, 3 for y and 0 for x

@axis:

        lda     K_pct+NI,x         ; Set b_t(2 1 0) to the coordinate's
        sta     b_t                ; magnitude, shifted right by four places,
        lda     K_pct+NI+1,x       ; which is a sixteenth of it
        sta     b_t+1
        lda     K_pct+NI+2,x
        and     #%01111111
        sta     b_t+2

        ldy     #4

:

        lsr     b_t+2
        ror     b_t+1
        ror     b_t

        dey
        bne     :-

        sec                        ; Take it from the coordinate. The
        lda     K_pct+NI,x         ; subtraction cannot borrow from bit 7 of the
        sbc     b_t                ; top byte, as a sixteenth of the magnitude
        sta     K_pct+NI,x         ; is less than the magnitude, so the sign is
        lda     K_pct+NI+1,x       ; left as it was
        sbc     b_t+1
        sta     K_pct+NI+1,x
        lda     K_pct+NI+2,x
        sbc     b_t+2
        sta     K_pct+NI+2,x

        dex                        ; Move on to the next coordinate, looping
        dex                        ; back until we have done all three
        dex
        bpl     @axis

@out:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: nova_sched
;       Type: Variable
;   Category: Missions
;    Summary: When the Supernova's messages are shown
;
; ------------------------------------------------------------------------------
;
; Each entry is the clock's reading, which counts down from NOVA_TICKS, and
; the token in RUTOK to show at it. The nags are at 60, 120, 150, 180 and 210
; seconds, coming faster as the end comes nearer, and the station's last word
; at 240. A tick is 1.6 seconds, so 60 seconds is tick 38, near enough.
;
; ******************************************************************************

nova_sched:

        .byte   NOVA_TICKS - 1,   TOK_NOVA_LEAK
                                   ; 1.6 seconds: FUEL LEAK!
        .byte   NOVA_TICKS - 4,   TOK_NOVA_CALL
                                   ; 6 seconds: the station's mayday
        .byte   NOVA_TICKS - 38,  TOK_NOVA_NAG
                                   ; 60 seconds: PLEASE HELP US, COMMANDER!
        .byte   NOVA_TICKS - 75,  TOK_NOVA_NAG2
                                   ; 120 seconds: YOU ARE OUR ONLY HOPE!
        .byte   NOVA_TICKS - 94,  TOK_NOVA_NAG2+1
                                   ; 150 seconds: THERE IS NO ONE ELSE! PLEASE!
        .byte   NOVA_TICKS - 113, TOK_NOVA_NAG2+2
                                   ; 180 seconds: THE STAR IS FAILING! HURRY!
        .byte   NOVA_TICKS - 131, TOK_NOVA_NAG2+3
                                   ; 210 seconds: FOR PITY'S SAKE, DOCK NOW!
        .byte   NOVA_TICKS - 150, TOK_NOVA_LATE
                                   ; 240 seconds: TOO LATE!

nova_sched_end:

; ******************************************************************************
;
;       Name: trumb_bought
;       Type: Subroutine
;   Category: Missions
;    Summary: Record that we have bought a Trumble
;
; ------------------------------------------------------------------------------
;
; x16-trumbles calls this (request 11) when the Merchant Prince's offer is
; taken. Bit 4 of TP says that the offer was made, whatever we answered, so it
; cannot tell a commander who bought one and has since cooked the lot in the
; sun from one who said no; this bit can, with the Trumbles' count, which is
; saved with the commander.
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   trumb_arm           Have the main loop call the Trumbles' mover. The mover
;                       is in the screens bank, so the loop calls it only while
;                       it has work: the loop's call (trumb_jsr, in x16-draw's
;                       mloop_seam) is a JSR while the hold may have Trumbles
;                       in it, and a BIT of the same three bytes, which the
;                       loop passes over in low RAM, while it has none. This
;                       writes the JSR, at each point where a hold can gain
;                       Trumbles: a new game, where the last saved commander
;                       becomes the live one, a commander loaded from a file,
;                       and the purchase of the first Trumble. The mover
;                       writes the BIT back once it finds the hold empty and
;                       has hidden the last of them, so a call written here
;                       for an empty hold lasts one pass of the loop
;
;                       The hyperspace tunnel's slide of the Trumbles is in the
;                       screens bank too, behind a bracket in low RAM that the
;                       tunnel calls on each frame of a jump (trumble_slide, in
;                       x16-trumbles). The bracket's first instruction, at
;                       trumb_tay, is set with the loop's call: this writes its
;                       TAY, so the bracket runs, and the mover writes an RTS
;                       there with its BIT, so the tunnel's call returns with
;                       the jump's bank still mapped
;
; ******************************************************************************

trumb_bought:

        lda     ext_live+X_MISS    ; Set bit 2 of X_MISS
        ora     #%00000100
        sta     ext_live+X_MISS

                                   ; There is a Trumble in the hold now, so
                                   ; fall through into trumb_arm to have the
                                   ; main loop call their mover and the
                                   ; hyperspace tunnel run their slide

trumb_arm:

        lda     #OP_JSR            ; Write JSR's opcode over the main loop's
        sta     trumb_jsr          ; call of the mover

        lda     #OP_TAY            ; Write TAY's opcode over the first
        sta     trumb_tay          ; instruction of the slide's bracket, which
                                   ; the hyperspace tunnel calls

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: jam_gone
;       Type: Subroutine
;   Category: Missions
;    Summary: Record that our E.C.M. jammer has been destroyed
;
; ******************************************************************************

jam_gone:

        lda     ext_live+X_EQ2     ; Clear bit 0 of the new equipment, which is
        and     #%11111110         ; the E.C.M. jammer
        sta     ext_live+X_EQ2

        jmp     ext_sync           ; Bring the copy in main memory into line
                                   ; with it, returning from the subroutine
                                   ; using a tail call

; ******************************************************************************
;
;       Name: inv_killed
;       Type: Subroutine
;   Category: Missions
;    Summary: Record that we have destroyed the invaded station
;
; ------------------------------------------------------------------------------
;
; The mission's status becomes %11, the deed done and not yet debriefed, which
; is what the docking link looks for. The kill points and the explosion are the
; game's own, as for any ship. There is to be no station here until we leave,
; and a hostile station anywhere launches Vipers again.
;
; ******************************************************************************

inv_killed:

        lda     ext_live+X_TP2     ; Set bit 5 of the mission status, so that
        ora     #%00100000         ; bits 4 and 5 are both set
        sta     ext_live+X_TP2

        jsr     ext_sync           ; Bring the copy in main memory into line
                                   ; with it

        lda     #INV_HERE_GONE     ; This is no longer the invaded system, and
        sta     inv_here           ; it has no station until we leave it (see
                                   ; inv_sspr_x16)

        lda     #COPS              ; A hostile station launches Vipers, as it
        sta     inv_type           ; always has

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: inv_check
;       Type: Subroutine
;   Category: Missions
;    Summary: Work out whether the system that we have just arrived in is the
;             invaded one
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the invaded system in flight. The extension has the
; invaded system's number and its galaxy's. The game does not keep the number
; of the present system, but it does keep its seeds, in QQ2, and a system's
; seeds are those of system 0 in its galaxy twisted four times for each system
; before it. So we twist our way up to the invaded system's seeds and compare.
; No two systems in a galaxy have the same seeds, so this cannot mistake one
; for another, as comparing coordinates could.
;
; In the invaded system the Thargoids are heard as we arrive. TT18 calls us
; straight after the last frame of the hyperspace tunnel, so the clip that we
; start here comes with the exit from hyperspace and plays on into the flight.
; It is VOICE_ALIEN2, the clip that an arrival in witchspace plays with its
; exit flash, at the same volume (inv_say).
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   inv_clear           Say that this is not the invaded system
;
; ******************************************************************************

inv_check:

        jsr     inv_clear          ; Start by saying that this is not the
                                   ; invaded system

        lda     ext_live+X_TP2     ; If bits 4 and 5 of the mission status are
        and     #%00110000         ; not %01, the Thargoid Invasion is not in
        cmp     #%00010000         ; progress, so return from the subroutine
        bne     @no

        lda     GCNT               ; If we are not in the invaded system's
        cmp     ext_live+X_INVA+1  ; galaxy, return from the subroutine
        bne     @no

        ldx     #5                 ; Copy the seeds of system 0 in this galaxy
                                   ; into d_seed

:

        lda     QQ21,x
        sta     d_seed,x

        dex
        bpl     :-

        lda     ext_live+X_INVA    ; Set d_n to the invaded system's number,
        sta     d_n                ; which is the number of systems to twist
        beq     @cmp               ; past, and jump to @cmp if that is none

@sys:

        jsr     d_twist            ; Twist the seeds four times to make the next
        jsr     d_twist            ; system's
        jsr     d_twist
        jsr     d_twist

        dec     d_n                ; Loop back until d_seed holds the invaded
        bne     @sys               ; system's seeds

@cmp:

        ldx     #5                 ; Compare them with the present system's
                                   ; seeds, and return from the subroutine if
                                   ; any of the six bytes differ

:

        lda     d_seed,x
        cmp     QQ2,x
        bne     @no

        dex
        bpl     :-

        lda     #INV_HERE_ON       ; This is the invaded system, and its station
        sta     inv_here           ; stands

        lda     #THG               ; A hostile station launches Thargoids here
        sta     inv_type

        lda     #VOICE_ALIEN2      ; Start the Thargoids' clip that an arrival
        jmp     inv_say            ; plays, so that they are heard as we come
                                   ; out of hyperspace, returning from the
                                   ; subroutine using a tail call

@no:

        rts                        ; Return from the subroutine

inv_clear:

        stz     inv_here           ; This is not the invaded system

        lda     #COPS              ; A hostile station launches Vipers, as it
        sta     inv_type           ; always has

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: inv_launch
;       Type: Subroutine
;   Category: Missions
;    Summary: Launch a ship from a hostile station if it has fewer out than its
;             limit: a Viper, or a Thargoid from the invaded station
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the invaded system in flight. This is request 18 of
; ext_call, which TACTICS reaches through inv_launch_x16 with the station in
; INWK. A hostile station launches Vipers until STN_COPS_MAX of them are out,
; as it does in the seed. The invaded station launches Thargoids, and keeps
; INV_THG_MAX of them in the air, as a Thargoid is a good deal more ship than a
; Viper.
;
; The Thargoids' first clip, VOICE_ALIEN1, starts as a Thargoid comes out of
; the invaded station. SFS1 tells us whether the ship went into the bubble, so
; the clip is the sound of a Thargoid that is there.
;
; ******************************************************************************

inv_launch:

        ldx     inv_type           ; Set X to the type of ship that a hostile
        lda     MANY,x             ; station launches here, and A to the number
                                   ; of them in the vicinity

        cpx     #THG               ; If the type is the Thargoid, jump to @thg
        beq     @thg               ; for the invaded station's launch

        cmp     #STN_COPS_MAX      ; This station launches Vipers. If
        bcs     @r                 ; STN_COPS_MAX of them are out, return from
                                   ; the subroutine

        lda     #%11110001         ; Set the AI flag to give the ship E.C.M.,
                                   ; enable AI and make it very aggressive (56
                                   ; out of 63), as TACTICS does

        jmp     inv_sfs1           ; Launch the Viper from the station (through
                                   ; inv_sfs1, with the blueprint bank mapped),
                                   ; returning from the subroutine using a tail
                                   ; call

@thg:

        cmp     #INV_THG_MAX       ; If INV_THG_MAX Thargoids are out, return
        bcs     @r                 ; from the subroutine

        lda     #%11110001         ; Set the AI flag as it is for a Viper

        jsr     inv_sfs1           ; Launch the Thargoid from the station, which
                                   ; sets the C flag if it went into the bubble

        bcc     @r                 ; If the C flag is clear then the bubble was
                                   ; full, so return from the subroutine

        lda     #VOICE_ALIEN1      ; A Thargoid has come out of the station, so
        jmp     inv_say            ; start the Thargoids' first clip, returning
                                   ; from the subroutine using a tail call

@r:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: inv_sfs1
;       Type: Subroutine
;   Category: Missions
;    Summary: SFS1, with the blueprint bank mapped: launch a ship of type X
;             from the ship in INWK, C set if it went into the bubble
;
; ------------------------------------------------------------------------------
;
; SFS1 ends in NWSHP, which reads the ship's blueprint from XX21 at $A000 in
; the blueprint bank, and this bank's code is mapped there while it runs; so
; SFS1 is called through the shared bracket, which maps the blueprint bank for
; it (the pop keeps the carry).
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   The AI flag for the new ship's byte #32
;
;   X                   The type of ship to launch
;
; ******************************************************************************

inv_sfs1:

        jsr     bank_call          ; SFS1 with BANK_BLUEPRINTS mapped,
        .word   SFS1               ; returning to our caller when it is done
        .byte   BANK_BLUEPRINTS

; ******************************************************************************
;
;       Name: inv_scout
;       Type: Subroutine
;   Category: Missions
;    Summary: Add a Thargoid scout to the invaded system's sky, and start the
;             Thargoids' clip as it arrives
;
; ------------------------------------------------------------------------------
;
; See the deep dive on the invaded system in flight. This is request 19 of
; ext_call, which the main game loop reaches through inv_ze_x16 where pirates
; were due, with INWK set up by Ze for the new ship.
;
; ------------------------------------------------------------------------------
;
; Other entry points:
;
;   inv_say             Start phrase A of the voice bank at the volume of the
;                       Thargoids' clips
;
; ******************************************************************************

inv_scout:

        lda     #%11111111         ; Set the AI flag in byte #32 so that the
        sta     INWK+32            ; ship has AI, an aggression level of 63 out
                                   ; of 63, and E.C.M., as GTHG does for a
                                   ; Thargoid

        lda     #THG               ; Add one Thargoid to our local bubble of
        jsr     con_nwshp          ; universe (through con_nwshp, with the
                                   ; blueprint bank mapped), which sets the C
                                   ; flag if it was added

        bcc     inv_said           ; If the C flag is clear then the bubble was
                                   ; full, so jump to inv_said to return from
                                   ; the subroutine

        lda     #VOICE_ALIEN1      ; A Thargoid has turned up, so set A to the
                                   ; Thargoids' first clip and fall through
                                   ; into inv_say to start it

inv_say:

        ldx     #ALIEN_VOL         ; Set X to the volume of the Thargoids' clips
                                   ; on the PCM voice

        php                        ; Store the processor flags on the stack and
        sei                        ; disable interrupts, so that the whole of
                                   ; the phrase's state is in place when the
                                   ; next vertical blank interrupt reads it

        jsr     voice_play         ; Start phrase A at volume X, which takes the
                                   ; voice from whatever is playing

        plp                        ; Retrieve the flags from the stack, which
                                   ; enables interrupts again

inv_said:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_spawn
;       Type: Subroutine
;   Category: Contracts
;    Summary: Put the job's target, courier or canister in the sky, or a
;             hunted contract's pursuers, and announce them (request 15)
;
; ------------------------------------------------------------------------------
;
; The flight loop's spawning section asks for this (con_spawn_x16) while we are
; in the destination system of a bounty, a removal, a recovery or an
; interception with nothing of the job's in the sky, so it comes to us soon
; after an arrival or a launch, and comes back if it flies out of range (the
; job's end clears con_here, and the asking with it). A target is a hull a
; fair distance off with its AI on, as the flight loop spawns its own pirates
; (Ze): a pirate from con_hulls, or a clean ship from con_clean for a lawful
; issuer's removal and for the interception's courier; a canister is a cargo
; canister in the same place, marked REC_MARK in its AI byte, with no AI. The
; interception's canister comes once the courier is destroyed, where the
; recovery's comes at once. Its slot is kept in con_tgt: the first empty one,
; which is the one NWSHP takes. If there is no room, nothing happens, and the
; section asks again next time. A hunted contract's pursuers (CH_HUNT, set at
; the arrival by the contracts bank's con_hunted) come first, a pack of
; CON_PACK at once, and the bit goes with them.
;
; Whatever comes is announced (con_say), so we know we are in the fight: the
; target with its name, the courier, the canister, or the pack, pirates or for
; a fugitive the police; the interception's canister is not, as the courier's
; death has said it is adrift. It is in the missions bank, as the contracts
; bank has no room for it.
;
; ******************************************************************************

con_spawn:

        lda     con_here           ; Pursuers owed (CH_HUNT): a pack of them,
        and     #CH_HUNT           ; then the bit cleared, so one pack comes to
        beq     @job               ; each arrival
        lda     con_here
        and     #<~CH_HUNT
        sta     con_here
        lda     #CON_PACK
        sta     sp_n

@pack:

        jsr     con_hunter         ; One pursuer; if there was no room, stop
        bcc     @said
        dec     sp_n
        bne     @pack

@said:

        lda     sp_n               ; If none came, return from the subroutine
        cmp     #CON_PACK
        beq     @done

        ldy     #CM_SPIRATE        ; Announce them: pirates, or for a fugitive's
        lda     con_slot+SL_TYPE   ; contract the police, returning from the
        cmp     #CT_FUGITIVE       ; subroutine using a tail call
        bne     con_say
        ldy     #CM_SPOLICE
        bra     con_say

@done:

        rts                        ; Return from the subroutine

@job:

        lda     con_slot+SL_PROG   ; If the job is done or lost (its progress
        beq     :+                 ; past what a spawn is for: 0, or 1 for an
        cmp     #1                 ; interception past its courier), return from
        bne     @no                ; the subroutine
        lda     con_here
        and     #CH_INTCPT
        bne     :+

@no:

        rts

:

        ldx     #0                 ; The first empty slot, into sp_slot; if
                                   ; there is none, return from the subroutine

:

        lda     FRIN,x
        beq     :+
        inx
        cpx     #CON_NOSH
        bcc     :-
        rts

:

        stx     sp_slot

        jsr     Ze                 ; A ship a fair distance off, with its AI on
                                   ; and some aggression

        ldy     #CM_SCAN           ; A recovery: its canister, announced
        lda     con_here
        and     #CH_RECOV
        bne     @can

        ldy     #0                 ; An interception: once the courier is
        lda     con_here           ; destroyed (SL_PROG 1), its canister, not
        and     #CH_INTCPT         ; announced (the courier's death has said it
        beq     @target            ; is adrift); before that the courier, a
        lda     con_slot+SL_PROG   ; clean hull, announced
        bne     @can
        ldy     #CM_SCOURIER
        bra     @clean

@target:

        ldy     #CM_SEEN           ; A bounty's target, or an anarchy's removal:
        lda     con_slot+SL_TYPE   ; a pirate hull; a lawful issuer's removal: a
        cmp     #CT_REMOVAL        ; clean ship, an innocent trader by its
        bne     @pirate            ; blueprint, whose death the law does not see
        lda     con_slot+SL_GOV    ; (only a cop's raises FIST, MA15); announced
        bne     @clean             ; with its name

@pirate:

        lda     con_slot+SL_NAME   ; A hull from the name seed
        and     #3
        tax
        lda     con_hulls,x
        bra     @new

@clean:

        lda     con_slot+SL_NAME
        and     #3
        tax
        lda     con_clean,x
        bra     @new

@can:

        lda     #REC_MARK
        sta     INWK+32
        lda     #CON_OIL

@new:

        phy                        ; Into the sky, keeping the announcement; if
        jsr     con_nwshp          ; there was no room, return from the
        ply                        ; subroutine
        bcc     @none

        lda     sp_slot            ; It is in the sky: its slot is the target's
        sta     con_tgt            ; (or the canister's)

        tya                        ; Announce it, if there is anything to say,
        bne     con_say            ; returning from the subroutine using a tail
                                   ; call

@none:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_say
;       Type: Subroutine
;   Category: Contracts
;    Summary: Leave one of an event's four spawn announcements for the flight
;             loop to show
;
; ------------------------------------------------------------------------------
;
; The flight loop shows a message left in con_pend within a couple of seconds
; (con_frame_x16), as it does the survey's completion; the contracts bank
; prints it (con_mess), from texts.txt's In flight:: lines.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   Y                   The event's first line: CM_SEEN (the target),
;                       CM_SCOURIER, CM_SCAN, CM_SPIRATE or CM_SPOLICE
;
; ******************************************************************************

con_say:

        sty     sp_n               ; One of the event's four lines, at random
        jsr     DORND
        and     #3
        clc
        adc     sp_n

        ora     #CM_PEND           ; Left for the flight loop to show
        sta     con_pend

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: con_hunter
;       Type: Subroutine
;   Category: Contracts
;    Summary: Put one pursuer in the sky: a pirate hull, or a Viper for the
;             fugitive's contract
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Set if it is in the sky, clear if there was no room
;
; ******************************************************************************

con_hunter:

        jsr     Ze                 ; A ship a fair distance off, with its AI on
                                   ; and some aggression (and A, X random)

        and     #3                 ; A pirate hull by the draw, or for a
        tax                        ; fugitive's contract a Viper
        lda     con_hulls,x
        ldx     con_slot+SL_TYPE
        cpx     #CT_FUGITIVE
        bne     :+
        lda     #CON_COPS

:

        jmp     con_nwshp          ; Into the sky (through con_nwshp, with the
                                   ; blueprint bank mapped), returning from the
                                   ; subroutine using a tail call, with the C
                                   ; flag as NWSHP leaves it

; ******************************************************************************
;
;       Name: con_nwshp
;       Type: Subroutine
;   Category: Contracts
;    Summary: NWSHP, with the blueprint bank mapped: add a ship of type A to our
;             local bubble of universe, C set if it was added
;
; ------------------------------------------------------------------------------
;
; NWSHP reads the ship's blueprint from XX21 at $A000, in the blueprint bank,
; which this bank's code would map out; so it is called through the shared
; bracket with the blueprint bank mapped (the pop keeps the carry).
;
; ******************************************************************************

con_nwshp:

        jsr     bank_call          ; NWSHP with BANK_BLUEPRINTS mapped,
        .word   NWSHP              ; returning to our caller when it is done
        .byte   BANK_BLUEPRINTS

; ******************************************************************************
;
;       Name: con_hulls
;       Type: Variable
;   Category: Contracts
;    Summary: The hulls of a contract's ships
;
; ******************************************************************************

con_hulls:                         ; A pirate target's hull, by the name seed: a
                                   ; Krait, an Adder, a Cobra Mk III (pirate) or
                                   ; an Asp Mk II (the seed's KRA, ADA, CYL2 and
                                   ; ASP)

        .byte   19, 20, 24, 25

con_clean:                         ; A clean ship's hull, by the name seed: a
                                   ; Cobra Mk III, a Python, a Boa or a Cobra Mk
                                   ; III (the seed's CYL, PYT and BOA), whose
                                   ; blueprints make them innocent traders

        .byte   11, 12, 13, 11

; ******************************************************************************
;
;       Name: stat_ecm_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Print the E.C.M. system's line on the status screen, which is the
;             E.C.M. jammer's if we have one
;
; ------------------------------------------------------------------------------
;
; The status screen lists our equipment a line at a time, and it has no line to
; spare: the port's view is a text row shorter than the BBC's, and a row had to
; be found for a fully equipped commander's list to fit. So the jammer does not
; get a line of its own. It takes the E.C.M. system's, which is right in any
; case, as the jammer replaces that system and does its job.
;
; STATUS calls this where it called plf2 to print token 108, "E.C.M.SYSTEM",
; and only if we have an E.C.M. system, which with the jammer we always do.
; The standard token table has no room for the jammer's name, so it is printed
; here a character at a time, through TT27 as a token's characters are, so that
; it takes the same case as the lines around it: "E.C.M.Jammer".
;
; This routine is in the screens bank, with STATUS, which is why a plain JSR
; reaches it. It reads the copy of the new equipment that is in main memory.
;
; ******************************************************************************

.segment "SCRBANK"

stat_ecm_x16:

        lda     EQ2                ; If bit 0 of the new equipment is set, we
        lsr     a                  ; have the jammer, so jump to @jam to print
        bcs     @jam               ; its name

        lda     #108               ; We have an ordinary E.C.M. system, so print
        jmp     plf2               ; token 108 ("E.C.M.SYSTEM"), a newline and
                                   ; an indent of six, as STATUS was about to,
                                   ; returning from the subroutine using a tail
                                   ; call

@jam:

        ldy     #0                 ; Set Y to count through the characters of
                                   ; the jammer's name

@ch:

        lda     ecm_name,y         ; Fetch the next character, and jump to @end
        beq     @end               ; if it is the zero at the end of the name

        phy                        ; Print the character, keeping Y safe on the
        jsr     TT27               ; stack
        ply

        iny                        ; Move on to the next character (this BNE is
        bne     @ch                ; effectively a JMP, as Y is never zero)

@end:

        jsr     TT67               ; Print a newline and move the text cursor to
        ldx     #STAT_IND          ; the items' column, which is what plf2 does
        stx     XC                 ; after the token

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: ecm_name
;       Type: Variable
;   Category: Missions
;    Summary: The E.C.M. jammer's name on the status screen
;
; ******************************************************************************

ecm_name:

        .byte   "E.C.M.JAMMER", 0

; ******************************************************************************
;
;       Name: stat_head_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Print the status screen's two headings, EQUIPMENT: and LASERS:,
;             and the lasers under the second
;
; ------------------------------------------------------------------------------
;
; The Master lists the lasers under the equipment, and with four of them and
; all seven items the list runs to row 23, which on the port is under the
; dash. Here the lasers are a column of their own on the right, printed before
; the items, and the cursor is put back to the row under the headings for the
; items to follow on the left. Each laser is its view and its kind, without the
; word Laser, which the heading says: the kind is told from the power, as the
; seed's own loop tells it.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   A                   Token 18, EQUIPMENT:
;
; ******************************************************************************

stat_head_x16:

        jsr     TT27               ; Print EQUIPMENT: at the cursor, which is at
                                   ; column 1

        lda     YC                 ; Keep the headings' row on the stack
        pha

        lda     #STAT_COL2         ; Move the cursor to the second heading's
        sta     XC                 ; column

        lda     QQ17               ; Print LASERS: in capitals, keeping the case
        pha                        ; that the rest of the screen prints in
        stz     QQ17
        ldy     #<(s_lasers-stat_txt)
        jsr     stat_str
        pla
        sta     QQ17

        jsr     TT67               ; Move to the row under the headings

        ldx     #0                 ; Set X to count through the four views

@view:

        lda     LASER,x            ; If there is no laser on this view, jump to
        beq     @next              ; @next

        phx                        ; Keep the view on the stack, as the printing
                                   ; does not

        lda     #STAT_IND2         ; Move the cursor to the lasers' column
        sta     XC

        txa                        ; Print the view's name, token 96 to 99,
        clc                        ; FRONT to RIGHT, and a space
        adc     #96
        jsr     TT27
        lda     #' '
        jsr     TT27

        plx                        ; Set A to the laser's power, keeping the
        phx                        ; view on the stack still
        lda     LASER,x

        ldy     #<(s_pulse-stat_txt)
                                   ; Set Y to the kind's name from the power, as
        cmp     #<(128+POW)        ; the seed's loop does: a pulse laser unless
        bne     :+                 ; it is one of the other three
        ldy     #<(s_beam-stat_txt)
:
        cmp     #<Armlas
        bne     :+
        ldy     #<(s_military-stat_txt)
:
        cmp     #<Mlas
        bne     :+
        ldy     #<(s_mining-stat_txt)
:

        jsr     stat_str           ; Print it

        jsr     TT67               ; Move to the next row

        plx                        ; Get the view back

@next:

        inx                        ; Loop back for the next view, until all four
        cpx     #4                 ; are done
        bcc     @view

        pla                        ; Put the cursor on the row under the
        inc     a                  ; headings, at the items' column, for the
        sta     YC                 ; seed to print the items there
        lda     #STAT_IND
        sta     XC

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: stat_cloak_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: Print the cloaking device as the last item on the status screen,
;             if we have it, and end the screen
;
; ------------------------------------------------------------------------------
;
; This is jumped to from where the seed's laser loop began, so returning from
; here returns from STATUS. The cursor is at the items' column on the row
; after the last item, as plf2 leaves it.
;
; ******************************************************************************

stat_cloak_x16:

        lda     EQ2                ; If bit 1 of the new equipment is clear, we
        and     #%00000010         ; have no cloaking device, so jump to @ssc
        beq     @ssc

        ldy     #<(s_cloak-stat_txt)
                                   ; Print its name and a newline
        jsr     stat_str
        jsr     TT67

@ssc:

        lda     EQ2                ; If bit 2 of the new equipment is clear, we
        and     #%00000100         ; have no Stellar Compass, so return
        beq     stat_r             ; from the subroutine

        ldy     #<(s_ssc-stat_txt) ; Print its name and a newline
        jsr     stat_str
        jmp     TT67               ; Returning from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: stat_str
;       Type: Subroutine
;   Category: Missions
;    Summary: Print a string from stat_txt through TT27, so that it takes the
;             case the screen prints in
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   Y                   The string's offset in stat_txt; it ends with a zero
;
; ******************************************************************************

stat_str:

        lda     stat_txt,y         ; Fetch the next character, and return from
        beq     stat_r             ; the subroutine if it is the zero at the end

        phy                        ; Print it, keeping Y safe on the stack
        jsr     TT27
        ply

        iny                        ; Move on to the next character (this BNE is
        bne     stat_str           ; effectively a JMP, as Y is never zero)

stat_r:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: stat_txt
;       Type: Variable
;   Category: Missions
;    Summary: The status screen's second column, in the words the tokens do not
;             have: the heading, the four kinds of laser without the word
;             Laser, and the cloaking device
;
; ******************************************************************************

stat_txt:

s_lasers:

        .byte   "LASERS:", 0

s_pulse:

        .byte   "PULSE", 0

s_beam:

        .byte   "BEAM", 0

s_military:

        .byte   "MILITARY", 0

s_mining:

        .byte   "MINING", 0

s_cloak:

        .byte   "CLOAKING DEVICE", 0

s_ssc:

        .byte   "STELLAR COMPASS", 0

; ******************************************************************************
;
;       Name: nova_cargo_x16
;       Type: Subroutine
;   Category: Missions
;    Summary: List the refugees with the cargo on the inventory screen, while
;             they are aboard
;
; ------------------------------------------------------------------------------
;
; TT210 lists the cargo in our hold, a line for each kind that we have, and then
; calls TT69 for a new line before it counts the Trumbles. That call comes here
; instead. If the Supernova's bits are %11, the station's people are aboard, and
; they get a line of their own in the list, set out as the cargo's lines are:
; the name, then the amount at column 14, then the unit. The amount is the size
; of the hold, which they fill, in tonnes, as the game's people travel a tonne
; apiece (it is how it counts slaves).
;
; This routine is in the docked bank, with TT210, which is why a plain JSR
; reaches it. It reads the copy of the mission status that is in main memory.
;
; ******************************************************************************

.segment "DOCKBANK"

nova_cargo_x16:

        jsr     TT69               ; Set Sentence Case and print a newline, as
                                   ; TT210 was about to

        lda     #9                 ; The contract in hand's line, if it carries
        jsr     con_call           ; anything (x16-contracts' con_inv, request
                                   ; 9), which leaves us on a new line

        lda     TP2                ; If the Supernova's bits are not %11, there
        and     #%00000011         ; are no refugees aboard, so return from the
        cmp     #%00000011         ; subroutine
        bne     @r

        ldy     #0                 ; Print "Refugees", a character at a time
                                   ; through TT27, which gives it the case of
                                   ; the lines above it

@ch:

        lda     refu_name,y
        beq     @qty

        phy
        jsr     TT27
        ply

        iny                        ; (This BNE is effectively a JMP, as Y is
        bne     @ch                ; never zero)

@qty:

        lda     #14                ; Move the text cursor to column 14, where
        jsr     DOXC               ; the amounts are

        lda     CRGO               ; Print the size of the hold in tonnes, which
        sec                        ; is CRGO less 2, to three digits with no
        sbc     #2                 ; decimal point
        tax
        clc
        jsr     pr2

        lda     #'t'               ; Print the unit, as TT152 does for a cargo
        jsr     TT26               ; measured in tonnes

        jsr     TT69               ; Print another newline, as TT210 goes on to
                                   ; count the Trumbles on the line that it is
                                   ; left on

@r:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: refu_name
;       Type: Variable
;   Category: Missions
;    Summary: The refugees' line on the inventory screen
;
; ******************************************************************************

refu_name:

        .byte   "REFUGEES", 0
