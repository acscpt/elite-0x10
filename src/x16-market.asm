; ---------------------------------------------------------------------------
; x16-market.asm - THE MARKET UI: F1, the Buy Cargo screen, is the interactive
; market - a full-screen terminal with NO title bar, columns PRODUCT / UNIT /
; PRICE / FOR SALE / HOLD and the commander's credits along the bottom. F7,
; the Market Prices screen, keeps its classic title and rule but its table is
; RESTYLED to match: the same column spacing as F1, capitalised headers, and -
; having no HOLD column - the whole table centred (every column +3).
;
; THE BANK RULE: everything lives in BANK_DOCKED (bank 4). F1 and F7 share the
; row printer and its price table, and the equipment screen shares the cursor
; and the bar, so all three share this bank and none of their data goes to low
; RAM (only one bank is mapped at a time). Resident: mkt_key_x16 (TT102's
; hook). TT151, F7's row entry, sits in the bank beside its one caller,
; TT167_cold; F1's divert (TT219_cold) enters mkt_screen_cold with a direct
; in-bank JMP.
;
; ONE ROW PRINTER serves both screens: mkt_row keys its column set on QQ11 (2
; = F1 with HOLD, 16 = F7 centred without), runs the name token and the BBC
; price computation VERBATIM - instruction order and carry choreography
; included - on the exported helpers (var/GC2/pr5) and tables (QQ23/QQ26), and
; leaves QQ19+1 (the unit byte), QQ19+4 (the item) and QQ24 (the price)
; exactly where the BBC flows and the transactions expect them. F7
; additionally shows nothing in witchspace (the BBC TT151q behaviour) and
; stores QQ25 the same.
;
; The F1 header sits on row 1 of the banner band (row 0's glyph tops clip at
; the display edge); F7's header prints at TT167's own row through the
; tt163_colour_shim bracket (x16-text), verbatim caps.
; ---------------------------------------------------------------------------

.include "x16-defs.inc"            ; the VERA registers + FX constants
.include "x16-mem.inc"             ; VRAM_PALETTE

.import route_key_x16              ; x16-route: the chart's route keys
.importzp XC, YC                   ; the text cursor (seed ZP)
.importzp QQ11                     ; the screen: 2 = F1, 16 = F7
.importzp QQ17                     ; the case flags: 0 = ALL CAPS for the
                                   ;   headers, bit 7 = Sentence Case rows
.importzp QQ19                     ; +0 the QQ23 index, +1 the unit byte,
                                   ;   +3 the economy term, +4 the item
.importzp P                        ; GC2's input (the price before x4)
.import MJ                         ; the witchspace flag (F7's guard)
.import TT27                       ; the token / character printer
.import pr2                        ; print X to 3 digits, right-aligned
.import pr5                        ; print (Y X) to 5 digits + the point
.import TT152                      ; print the item's unit (reads QQ19+1)
.import GC2                        ; (Y X) = (A P) * 4
.import var                        ; QQ19+3 = economy * |economic_factor|
.import QQ23                       ; the market table (4 bytes per item)
.import QQ24                       ; the computed price (the trades use it)
.import QQ26                       ; the visit's price random
.import AVL                        ; per-item availability (17 bytes)
.import QQ20                       ; the hold (17 bytes)
.import QQ25                       ; the stock-contract byte (BBC flows
                                   ;   read the row's availability here)
.import tnpr                       ; room for A units of QQ29? (C set = no)
.import GCASH                      ; (Y X) = P * Q * 4: the sum of a trade
.import LCASH                      ; cash -= (Y X); C set = paid
.import MCASH                      ; cash += (Y X)
.import QQ29                       ; the item tnpr checks (the buy flow's)
.importzp Q                        ; GCASH's price/4 (P is its quantity)
.import BEEP, BOOP                 ; a trade / a refusal
.import scr_push, dock_push, tok_pop ; the bank brackets (x16-bank)
.importzp T1                       ; TT102's key save (the hook's replaced
                                   ;   store)
.import rowtab_lo, rowtab_hi       ; the bitmap's row VRAM bases (x16-draw)
.import draw_buf                   ; the buffer the docked screens show

.export mkt_screen_cold            ; TT219_cold's diverted build (in-bank)
.export mkt_hdr7_cold              ; F7's header (the tt163 shim brackets in)
.export mkt_price                  ; an item's price, unprinted (x16-contracts)
.export TT151                      ; F7's row printer - OURS outright: the name
                                   ;   is the in-bank entry TT167_cold calls
.export mkt_key_x16                ; TT102's HME1 hook (resident)
.export mkt_pal_set, mkt_bar_on    ; THE BAR, shared with the equipment
.export mkt_bar_off                ;   screen (x16-equip; the same borrowed
                                   ;   slots - no new palette use)
.export mkt_vert, mkt_reset        ; the row cursor's vertical half + reset
.export mkt_n, mkt_cur             ; the row count it wraps on, the row
.export mkt_board_empty            ; the empty board's bar, on its Return (x16-contracts)
.export mkt_board_on               ; the contracts board's bar (x16-contracts,
                                   ;   through the shared bracket)
.export mkt_board_back             ; F2 back from View Route (x16-contracts)
.export mkt_dial                   ; the dial-up's typer (x16-contracts' con_dial)
.import eqp_cursor                 ; x16-equip: the equipment screen's
                                   ;   cursor (in-bank)
.import con_call                   ; x16-contracts: the contracts bank's
                                   ;   requests (the board's detail screen)
.import con_view                   ; x16-contracts: set while the galactic
                                   ;   chart is a contract's View Route
.import TT22, TT103, TT111         ; View Route: the galactic chart, the
                                   ;   crosshairs and the system under them
.importzp QQ9, QQ10                ;   (the crosshairs' x and y)
.import RDKEY, DELAY               ; the wait for a key's release
.import TRADEMODE                  ; the terminal cleared, for the dial-up's logo
.import STATUS                     ; F8's screen, where the empty board's Return goes
.import CHPR, text_attr            ; the dial-up's typer: the character
                                   ;   printer and the text colour (x16-text)
.import tek                        ; the system's tech level, for the line speed
.import con_farr                   ; x16-contracts: the far read of the
                                   ;   request buffer, where con_dial composes
                                   ;   the node and connect lines
.import pdt_tick                   ; x16-planetdata: the data screen's
                                   ;   globe (BANK_SCREENS - the hook
                                   ;   brackets that bank for it)

MKT_HDR_ROW  = 1                   ; F1: the header on the band's LOWER row
MKT_ROW0     = 3                   ; F1: the first item row
MKT_NITEMS   = 17
MKT_CASH_ROW = 21

; THE HIGHLIGHT BAR: the panel is the bitmap's alternating lit/dark pixel rows
; under a transparent text layer, so the bar paints INTO the bitmap over the
; cursor row's 8-pixel band and no glyph is touched. It is only as wide as the
; table - columns 1 to 38, the first letter through the D of HOLD, a column
; inside the border each side. Vacating a row paints the panel's stripes back
; over that span.
;
; THE BAR'S BLUES: while F1 is up the market BORROWS two of window 0's
; chart-star slots (9-14 are idle on a screen with no chart) for the bar,
; which is STRIPED like the panel but with its dark lines in a deep BLUE, not
; black - the raster hint stays, quietly. They are written after TT66 has laid
; the canonical screens table, and the NEXT view's build - docked or space -
; rewrites all sixteen from its own table, so the put-back is automatic. THE
; PANEL IS THE CANONICAL LCD, untouched: the scanlines are the same blue on
; every screen.
MKT_LIT_PAT   = $88                ; slot 8 (S_LCD): the panel's lit rows
MKT_DARK_PAT  = $00                ;   over black (pixel 0)
MKT_SLOT_BARL = 13                 ; S_STAR_K's slot, borrowed: the bar's
                                   ;   lit rows
MKT_SLOT_BARD = 14                 ; S_STAR_M's: the bar's line hints
MKT_BARL_PAT  = MKT_SLOT_BARL * $11  ; the nibble pairs: $DD
MKT_BARD_PAT  = MKT_SLOT_BARD * $11  ;   $EE
MKT_BAR_COL0  = 1                  ; the first text column under the bar
KEY_RETURN    = 13                 ; the RETURN key as T1 has it: the key
                                   ;   the key logger reads (KL), through
                                   ;   TRTB%, which gives ASCII 13 for
                                   ;   RETURN's internal $49
CR_DETAIL     = 3                  ; the contracts bank's requests
CR_BOARD      = 4                  ;   (x16-contracts con_body): a row's
CR_CONFIRM    = 5                  ;   detail (X = the row), the board again
CR_ACT        = 6                  ;   without the dial, "Confirm?", and
                                   ;   accept or abandon (X = the row)
CR_VDEST      = 10                 ;   and the row's destination (X, Y = its
                                   ;   x and y), for View Route
MENU_BAR      = 20 - 3             ; the detail screen's menu, as a bar row:
                                   ;   x16-contracts' MENU_ROW less the
                                   ;   bar's base (MKT_ROW0)
MKT_BAR_COLS  = 38                 ; ...through column 38 (304 pixels): the
                                   ;   market's, the equipment screen's and the
                                   ;   contracts board's tables all run 1 to 38,
                                   ;   a column inside the border each side

; THE TRANSACTIONS: right buys, left puts back, SHIFT makes it four (TT17's
; x-delta, the same edge-and-repeat latch as the cursor, so a held key trades
; at the repeat rate). The BBC's own maths, in its order: a buy is tnpr
; (room?), GCASH (the sum), LCASH (the cash; C set = paid), then QQ20 += n and
; AVL -= n; a put-back is QQ20 -= n, GCASH, MCASH. Two calls of our own: the
; quantity CLAMPS to what is there (the stock, or the hold) instead of
; refusing, and a put-back returns the goods to the shelf (AVL += n - the
; BBC's sell does not, but on one buy-and-sell screen the stock must visibly
; come back). The row's FOR SALE and HOLD cells and the cash line reprint in
; place; BEEP on a trade, BOOP when there is nothing to trade, no room, or no
; cash.
MKT_REP_DELAY = 10                 ; a held arrow: passes before the first
MKT_REP_RATE  = 3                  ;   repeat, then every N (the dock loop
                                   ;   runs about 25 passes a second)

.segment "CODE"

; F1 is both of the Master's trading screens: the market screen buys AND
; sells. TT208, f2's routine, is the contracts board's (x16-contracts).

; mkt_key_x16 - TT102's HME1 hook: the seed's `STA T1` came here, every
; dock-loop pass, with X / Y = TT17's arrow deltas still intact. On the market
; screen they drive the row cursor (and the trades); every other screen falls
; straight through to the chart gate that follows. The market, the equipment
; screen and the contracts board's bar are in BANK_DOCKED (mkt_dock_key tells
; them apart there), the data screen's globe in BANK_SCREENS: each branch
; brackets its own bank.
mkt_key_x16:
        sta     T1                 ; the store the patch replaced
        lda     QQ11
        bit     #%11000000         ; any screen but a chart: the chart is no
        bne     :+                 ;   longer a contract's View Route, so F2
        stz     con_view           ;   dials the board again (x16-contracts)
:
        cmp     #1                 ; F6: the data screen's globe
        bne     @dock
        phx
        jsr     scr_push           ; clobbers A and X; Y survives
        plx
        jsr     pdt_tick           ; (x16-planetdata; needs no deltas)
        bra     @pop
@dock:  cmp     #2                 ; F1: the market
        beq     @go
        cmp     #4                 ; F2: the contracts board (x16-contracts)
        beq     @go
        cmp     #32                ; F3: the equipment screen (x16-equip)
        bne     @chart
@go:    phx
        jsr     dock_push          ; clobbers A and X; Y survives
        plx
        jsr     mkt_dock_key       ; the screen's keys, in the bank
@pop:   phx
        jsr     tok_pop
        plx
@no:    rts
@chart: and     #%11000000         ; a chart (the galactic one has bit 6 set,
        beq     @no                ;   the short-range one bit 7): the banked
        jmp     route_key_x16      ;   route and the route keys (x16-route; X
                                   ;   and Y survive)

.segment "DOCKBANK"

; TT151 - the market row printer's public name: A = the item, preserved. IN
; THE BANK, not a resident bracket: its one caller, F7's row loop
; (TT167_cold), runs in this bank and calls it direct. A caller outside
; BANK_DOCKED would need a bracket back.
TT151:
        pha
        jsr     mkt_row
        pla
        rts

; mkt_price - the station's price of item A into QQ24, with nothing
;   printed: the BBC arithmetic of mkt_row's PRICE column, the visit's
;   random masked plus the base, then economy * |factor| (var) added or
;   taken off, as the row does it. For the contracts board's extraction,
;   which sells the hold at the pickup (x16-contracts' con_pickup, at the
;   docking, before any market screen has set mkt_prices). Clobbers A, X
;   and QQ19 (+0 the index, +1 the unit byte, +3 var's product, +4 the
;   item), as the row does.
mkt_price:
        sta     QQ19+4
        asl     a
        asl     a
        sta     QQ19
        tax
        lda     QQ23+1,x           ; units + economic_factor
        sta     QQ19+1
        lda     QQ26               ; the visit's random, masked, plus the
        and     QQ23+3,x           ;   base price
        clc
        adc     QQ23,x
        sta     QQ24
        jsr     var                ; QQ19+3 = economy * |factor|
        lda     QQ19+1
        bmi     @neg
        lda     QQ24               ; positive factor: add (the BBC's own
        adc     QQ19+3             ;   carry choreography, no clc)
        bra     @st
@neg:   lda     QQ24
        sec
        sbc     QQ19+3
@st:    sta     QQ24
        rts
; mkt_screen_cold - the whole F1 screen, entered by a direct JMP from
; TT219_cold with the screen cleared and QQ11 = 2. The final print's RTS
; returns to TT219's trampoline, which unwinds the bank bracket.
mkt_screen_cold:
        jsr     mkt_pal_set        ; the bar's blues into the idle slots
        lda     #MKT_HDR_ROW       ; the header, on the band's lower row
        sta     YC
        stz     XC
        stz     QQ17               ; verbatim caps
        ldx     #0
@hdr:   lda     mkt_hdr,x
        beq     @rows
        phx                        ; TT27 clobbers X (the header index)
        jsr     TT27
        plx
        inx
        bne     @hdr
@rows:  stz     mkt_i
@row:   lda     mkt_i
        clc
        adc     #MKT_ROW0
        sta     YC
        lda     mkt_i
        jsr     mkt_row
        inc     mkt_i
        lda     mkt_i
        cmp     #MKT_NITEMS
        bcc     @row
        lda     #MKT_CASH_ROW      ; the commander's credits, bottom-left
        sta     YC
        lda     #1
        sta     XC
        lda     #119               ; "CASH:{cash} CR{crlf}"
        jsr     TT27
        lda     #MKT_NITEMS        ; the rows the cursor wraps on
        sta     mkt_n
        jsr     mkt_reset          ; the cursor starts at the top on every build
        lda     #0
        jmp     mkt_bar_on

; mkt_reset - the cursor to the top, both latches released (every screen
; build; the equipment screen's too).
mkt_reset:
        stz     mkt_cur
        stz     mkt_last
        stz     mkt_lastx
        rts

; mkt_hdr7_cold - F7's column header at TT167's own row, printed inside
; the tt163_colour_shim bracket (colour + caps set there).
mkt_hdr7_cold:
        stz     XC
        ldx     #0
@h:     lda     mkt_hdr7,x
        beq     @d
        phx
        jsr     TT27
        plx
        inx
        bne     @h
@d:     rts

; mkt_row - one goods row at the current YC. A = the item. The column
; set keys on the screen; F7 shows nothing in witchspace.
mkt_row:
        sta     mkt_item
        ldx     #0                 ; the F1 column set
        lda     QQ11
        cmp     #16
        bne     @cols
        lda     MJ                 ; F7 in witchspace: no market
        beq     @f7
        rts
@f7:    ldx     #5                 ; the F7 set: centred +3, no HOLD
@cols:  stx     mkt_cbase
        ldx     #%10000000         ; Sentence Case per row (the BBC move)
        stx     QQ17
        ldx     mkt_cbase
        lda     mkt_cols,x         ; PRODUCT
        sta     XC
        lda     mkt_item
        sta     QQ19+4             ; the item, where the BBC flows keep it
        asl     a
        asl     a
        sta     QQ19               ; item * 4 = the QQ23 index
        lda     mkt_item
        clc
        adc     #208               ; recursive token 48 + item: the name
        jsr     TT27
        ldx     QQ19
        lda     QQ23+1,x           ; units + economic_factor
        sta     QQ19+1
        ldx     mkt_cbase
        lda     mkt_cols+1,x       ; UNIT
        sta     XC
        jsr     TT152
        ldx     mkt_cbase
        lda     mkt_cols+2,x       ; PRICE - the BBC computation VERBATIM
        sta     XC                 ;   from here...
        ldx     QQ19
        lda     QQ26               ; the visit's random, masked, plus the
        and     QQ23+3,x           ;   base price
        clc
        adc     QQ23,x
        sta     QQ24
        jsr     var                ; QQ19+3 = economy * |factor|
        lda     QQ19+1
        bmi     @neg
        lda     QQ24               ; positive factor: add (the BBC's own
        adc     QQ19+3             ;   carry choreography, no clc)
        jmp     @st
@neg:   lda     QQ24
        sec
        sbc     QQ19+3
@st:    sta     QQ24               ; ...to here: QQ24 = the price, as the
        sta     P                  ;   BBC leaves it for the buy flow
        ldx     mkt_item
        sta     mkt_prices,x       ;   and kept per item for the trades
        lda     #0
        jsr     GC2                ; (Y X) = price * 4
        sec
        jsr     pr5                ; five digits + the decimal point
                                   ; FALLS INTO mkt_cells
; mkt_cells - the FOR SALE and HOLD cells of the row at YC: QQ19+4 = the
; item, QQ19+1 = its unit byte, mkt_cbase = the column set. Five
; characters each (three digits + the unit, or the dash cell), so a
; reprint after a trade overwrites the old cell exactly.
mkt_cells:
        ldx     mkt_cbase          ; FOR SALE: the count with the unit riding it
        lda     mkt_cols+3,x       ;   ("16t", "7kg")
        sta     XC
        ldy     QQ19+4
        ldx     AVL,y
        stx     QQ25               ; the stock contract, dash or not
        bne     @sale
        jsr     mkt_dash           ; "  -  "
        bra     @hold
@sale:  jsr     pr2                ; "  6".."63", right-aligned 3
        jsr     TT152              ; "t ", "kg", "g "
@hold:  ldx     mkt_cbase          ; HOLD - F1 only ($FF = no column)
        lda     mkt_cols+4,x
        cmp     #$FF
        beq     @done
        sta     XC
        ldy     QQ19+4
        ldx     QQ20,y
        bne     @have
        jmp     mkt_dash
@have:  jsr     pr2
        jmp     TT152              ; the unit rides a non-zero hold too
@done:  rts

; mkt_dock_key - the docked screens' keys, from mkt_key_x16 with the bank
; mapped and X / Y = the arrow deltas: F1 the market's rows and trades, F3
; the equipment screen's, F2 the contracts board (mkt_board_key).
mkt_dock_key:
        lda     QQ11
        cmp     #2
        bne     :+
        jmp     mkt_cursor         ; F1: the market
:       cmp     #32
        bne     mkt_board_key
        jmp     eqp_cursor         ; F3: the equipment screen

; mkt_board_key - F2's keys, in four modes (mkt_bmode; the fourth, 3, is
; the empty board: RIGHT or RETURN on its Return goes to the status screen). THE BOARD (0): up
; and down move the bar over the rows (the contract in hand, if any, is the
; first), with the market's repeat; RIGHT or RETURN opens the row's detail
; screen, drawn by the contracts bank, with the bar on its menu. THE DETAIL
; SCREEN (1): up and down move the bar over the menu's three items (Accept,
; or Abandon for the contract in hand; View Route; Return), wrapping; RIGHT
; or RETURN acts on it (Accept or Abandon asks "Confirm?"; an item that
; cannot be done BOOPs; View Route shows the galactic chart with the
; crosshairs on the destination, and F2 there comes back, through
; x16-contracts' con_board and mkt_board_back); LEFT goes back to the
; board, redrawn without the dial, the bar on the row it left. THE CONFIRM
; (2): RIGHT, RETURN or Y does it (the contracts bank
; accepts or abandons, and shows the board again, its bar on the first row),
; and any other key goes back to the detail screen. The equipment screen's
; confirm, and the picker's way in and out. Keys act on the pass they go
; down (mkt_bnow against mkt_blast), except the board's up and down, which
; repeat as the market's do.
mkt_board_key:
        lda     #0                 ; this pass's keys, as bits: RIGHT 1,
        cpx     #0                 ;   LEFT 2, RETURN 4, Y 8, up 16, down
        beq     @dy                ;   32, any other key 64
        bmi     @left
        ora     #%0000001
        bra     @dy
@left:  ora     #%0000010
@dy:    cpy     #0                 ; (TT17's y-delta: up is positive)
        beq     @key
        bmi     @down
        ora     #%0010000
        bra     @key
@down:  ora     #%0100000
@key:   ldx     T1                 ; the key, as TRTB% gives it
        beq     @edge
        cpx     #KEY_RETURN
        bne     :+
        ora     #%0000100
        bra     @edge
:       cpx     #'Y'
        bne     :+
        ora     #%0001000
        bra     @edge
:       cpx     #$8C               ; the arrows' own codes ($8C to $8F)
        bcc     @other             ;   are counted by their deltas
        cpx     #$90
        bcc     @edge
@other: ora     #%1000000
@edge:  sta     mkt_bnow           ; the keys that went down this pass
        eor     mkt_blast
        and     mkt_bnow
        sta     mkt_bedge
        lda     mkt_bnow
        sta     mkt_blast
        ldx     mkt_bmode          ; which mode?
        beq     @board
        dex
        beq     @menu
        dex
        beq     @confirm
        lda     mkt_bedge          ; THE EMPTY BOARD (3): RIGHT or RETURN on
        and     #%0000101          ;   its Return is the status screen, as F8
        beq     @wait
        jmp     STATUS
@confirm:                          ; THE CONFIRM
        lda     mkt_bedge          ; nothing new: wait
        bne     :+
@wait:  rts
:       and     #%0001101          ; RIGHT, RETURN or Y: do it
        beq     @open              ; anything else: the detail again
        ldx     mkt_cur
        lda     #CR_ACT            ; the contracts bank accepts or abandons,
        jsr     con_call           ;   and shows the board and its bar
        jmp     BEEP
@board: lda     mkt_n              ; THE BOARD: nothing on it, nothing to do
        bne     :+
        rts
:
        lda     mkt_bedge          ; RIGHT or RETURN opens the row
        and     #%0000101
        bne     @open
        jmp     mkt_vert           ; up and down: the bar (Y is the delta)
@open:  lda     #0                 ; the row's detail screen, the bar on its
        jmp     mkt_detail         ;   menu's first item
@menu:  lda     mkt_bedge          ; THE DETAIL SCREEN
        bit     #%0000010          ; LEFT: back to the board
        bne     @back
        bit     #%0010000          ; up: the item above (wrapping)
        bne     @mup
        bit     #%0100000          ; down: the item below (wrapping)
        bne     @mdown
        and     #%0000101          ; RIGHT or RETURN: act on the item
        beq     @none
        lda     mkt_mcur
        beq     @first             ; 0: Accept or Abandon
        cmp     #1
        beq     @view              ; 1: View Route
        bra     @back              ; 2: Return, back to the board
@first: lda     mkt_mok            ; Accept or Abandon: if it cannot be
        beq     @ask               ;   done, BOOP
        jmp     BOOP
@ask:   lda     #2                 ; else "Confirm?"
        sta     mkt_bmode
        lda     #CR_CONFIRM
        jmp     con_call
@mup:   jsr     @off               ; the bar off this item, onto the one
        dec     mkt_mcur           ;   above, or the last
        bpl     @on
        lda     #2
        sta     mkt_mcur
        bra     @on
@mdown: jsr     @off               ; or the one below, or the first
        inc     mkt_mcur
        lda     mkt_mcur
        cmp     #3
        bcc     @on
        stz     mkt_mcur
@on:    lda     mkt_mcur
        clc
        adc     #MENU_BAR
        jmp     mkt_bar_on
@off:   lda     mkt_mcur
        clc
        adc     #MENU_BAR
        jmp     mkt_bar_off
@view:  lda     #%10000000         ; VIEW ROUTE: F2 on the chart comes back
        sta     con_view           ;   to this contract (x16-contracts)
        jsr     TT22               ; the galactic chart, as f4 draws it
        ldx     mkt_cur            ; the crosshairs on the row's destination,
        lda     #CR_VDEST          ;   as W does on the chart (x16-route):
        jsr     con_call           ;   X and Y are its x and y
        stx     QQ9
        sty     QQ10
        jsr     TT111              ; select the system there, which snaps the
        jsr     TT103              ;   crosshairs onto it, and the cursor
        jmp     mkt_release        ; and wait for the key to lift, or a held
                                   ;   RIGHT would move the crosshairs off it
@back:  stz     mkt_bmode          ; the board again, without the dial, the
        lda     #CR_BOARD          ;   bar back on the row we left
        jsr     con_call
        jsr     mkt_pal_set
        lda     mkt_cur
        jmp     mkt_bar_on
@none:  rts

; mkt_detail - a row's detail screen (the contracts bank draws it), in the
; detail mode, with the bar on the menu's item A: 0 when it is opened from
; the board, 1 (View Route) when F2 comes back from the chart.
mkt_detail:
        sta     mkt_mcur
        lda     #1
        sta     mkt_bmode
        ldx     mkt_cur
        lda     #CR_DETAIL
        jsr     con_call
        sta     mkt_mok            ; 0: the first item can be done
        jsr     mkt_pal_set        ; (the view's build rewrote the palette)
        lda     mkt_mcur
        clc
        adc     #MENU_BAR
        jmp     mkt_bar_on

; mkt_board_back - F2 on the galactic chart when it is a contract's View
; Route (x16-contracts' con_board calls this through the shared bracket):
; the contract's detail screen again, with the bar on View Route; then wait
; for F2 to lift, or the dock loop would take it again and dial the board.
mkt_board_back:
        lda     #1
        jsr     mkt_detail
                                   ; falls into mkt_release

; mkt_release - wait until no key is held (the first half of the seed's t).
mkt_release:
:       ldy     #2
        jsr     DELAY
        jsr     RDKEY
        bne     :-
        rts

; mkt_board_on - the contracts board's bar (x16-contracts calls it through
; the shared bracket once the board is listed): the bar's blues, the
; cursor to the top, the board's row count as the wrap, and the bar on the
; first row if there is one. A = the offers on the board.
mkt_board_on:
        pha
        stz     mkt_bmode          ; the board, not an offer's detail
        jsr     mkt_pal_set
        jsr     mkt_reset
        pla
        sta     mkt_n
        beq     @none              ; an empty board has no bar
        lda     #0
        jmp     mkt_bar_on
@none:  rts

; mkt_dial - the Prestel dial-up before the board (x16-contracts' con_dial
; calls it through the shared bracket): the sequence typed a line at a time by
; the terminal typewriter (x16-text's tw_tick paces and chirps every character
; the plot path prints, so the sound and the rate are the screens' own), half
; a second's wait at each line's end and two seconds after the last; then the
; terminal cleared for the GAL-TEL logo, Prestel's diamond (rows of the first
; 1, 3, 5, 7, 5, 3 and 1 letters of GAL-TEL, three spaces between, a blank row
; between, the middle row white and the rest light cyan), held two seconds. A
; key during any wait moves it on, and skips the waits from then on. The fixed
; lines are here, with their colours in them (a byte below 8 sets the text
; colour: GAL-TEL in white, the line speed in yellow, the rest in the headers'
; light cyan); the node line and the government's connect line, in green, were
; composed into the request buffer by con_dial, which left con_farr pointed at
; them (a line ends with 13, the text with 0). The speed is the tech level's
; (TL 1-5 300/300, 6-10 1200/75, 11-15 2400), a word on the screen. The F2
; that dialled is let go of first, or it would skip its own show. From row 2:
; rows 0 and 1 are the banner band, which the plot colours by position, so a
; colour set there is lost.
DIAL_ROW      = 2                  ; below the banner band
DIAL_COL      = 1
DIAL_QQ11     = 4                  ; the board's view type (x16-contracts' CON_QQ11)
TXT_WHITE     = 1                  ; x16-text's colours
TXT_LTCYAN    = 2
TXT_YELLOW    = 3
DIAL_LINE     = 30                 ; frames at a line's end, half a second
DIAL_REST     = 120                ; frames after the last line, and the logo's, two seconds
LOGO_ROW      = 5                  ; the diamond's first row; its rows are two apart, centred in the terminal
LOGO_CENTRE   = 22                 ; a row of n letters starts at this less 2n: centred on column 20
mkt_dial:
        jsr     mkt_release        ; the dialling key up first
        stz     mkt_dskip          ; no key yet
        ldx     #0                 ; the speed's word from the tech level
        lda     tek
        cmp     #5
        bcc     :+
        inx
        cmp     #10
        bcc     :+
        inx
:       stx     mkt_dspd
        lda     #DIAL_ROW
        sta     YC
        lda     #DIAL_COL
        sta     XC
        ldy     #<mkt_dtext        ; "Connecting to GAL-TEL..."
        lda     #>mkt_dtext
        jsr     mkt_dstr
        ldx     mkt_dspd           ; the speed's word, and "CARRIER DETECTED",
        ldy     mkt_dspdl,x        ;   "GAL-TEL Contracts Exchange"
        lda     mkt_dspdh,x
        jsr     mkt_dstr
        ldy     #<mkt_dcarr
        lda     #>mkt_dcarr
        jsr     mkt_dstr
        ldx     #0                 ; the node line and the connect line, from
mkt_dfar:                          ;   the request buffer, to its 0
        jsr     con_farr
        cmp     #0
        beq     @rest
        phx
        jsr     mkt_dchr
        plx
        inx
        bne     mkt_dfar
@rest:  lda     #DIAL_REST         ; two seconds' rest, or a key
        jsr     mkt_dwait
        lda     #DIAL_QQ11         ; the terminal cleared, and the logo: a row
        jsr     TRADEMODE          ;   each of the first n letters of GAL-TEL
        ldx     #0
@row:   lda     mkt_dlogo,x        ; n, and the row: two apart from LOGO_ROW
        sta     mkt_dcnt
        txa
        asl     a
        clc
        adc     #LOGO_ROW
        sta     YC
        lda     #LOGO_CENTRE       ; from column 22 - 2n, so the row is centred
        sec
        sbc     mkt_dcnt
        sbc     mkt_dcnt
        sta     XC
        ldy     #TXT_LTCYAN        ; light cyan, the middle row (all seven) white
        lda     mkt_dcnt
        cmp     #7
        bne     :+
        ldy     #TXT_WHITE
:       sty     text_attr
        ldy     #0
@let:   lda     mkt_dname,y        ; the letters, three columns between
        phx
        phy
        jsr     CHPR
        ply
        plx
        lda     XC
        clc
        adc     #3
        sta     XC
        iny
        cpy     mkt_dcnt
        bne     @let
        inx
        cpx     #7
        bne     @row
        lda     #DIAL_REST         ; held two seconds, or a key
        jmp     mkt_dwait

; mkt_dwait - wait A frames, or until a key is pressed (RDKEY each frame),
; which also skips every wait after it (mkt_dskip); nothing at all once one
; has
mkt_dwait:
        bit     mkt_dskip
        bmi     @done
        sta     mkt_dcnt
@frame: ldy     #1
        jsr     DELAY
        jsr     RDKEY
        bne     @key
        dec     mkt_dcnt
        bne     @frame
        rts
@key:   dec     mkt_dskip          ; $FF: no more waits
@done:  rts

; mkt_dstr - type the string at (A Y), to its 0, through mkt_dchr
mkt_dstr:
        sty     @ld+1
        sta     @ld+2
        ldx     #0
@ld:    lda     $FFFF,x
        beq     @done
        phx
        jsr     mkt_dchr
        plx
        inx
        bne     @ld
@done:  rts

; mkt_dchr - type the character in A: a 13 ends the line (half a second's
; wait, or a key; then the next row), a byte below 8 sets the text colour,
; and the rest print through CHPR, which the typewriter paces and chirps
mkt_dchr:
        cmp     #13
        bne     @col
        lda     #DIAL_LINE
        jsr     mkt_dwait
        inc     YC
        lda     #DIAL_COL
        sta     XC
        rts
@col:   cmp     #8
        bcs     @print
        sta     text_attr
        rts
@print: jmp     CHPR

mkt_dtext: .byte TXT_LTCYAN, "Connecting to ", TXT_WHITE, "GAL-TEL", TXT_LTCYAN, "...", 13
           .byte TXT_YELLOW, 0
mkt_dspd0: .byte "300/300", 0
mkt_dspd1: .byte "1200/75", 0
mkt_dspd2: .byte "2400", 0
mkt_dspdl: .byte <mkt_dspd0, <mkt_dspd1, <mkt_dspd2
mkt_dspdh: .byte >mkt_dspd0, >mkt_dspd1, >mkt_dspd2
mkt_dcarr: .byte TXT_LTCYAN, " CARRIER DETECTED", 13
           .byte TXT_WHITE, "GAL-TEL", TXT_LTCYAN, " Contracts Exchange", 13, 0
mkt_dname: .byte "GAL-TEL"         ; the logo's letters
mkt_dlogo: .byte 1, 3, 5, 7, 5, 3, 1 ; its rows: the first n of them

; mkt_board_empty - the board with nothing on it (x16-contracts calls it
; through the shared bracket): the empty mode, and the bar on its Return,
; three rows under the message.
mkt_board_empty:
        lda     #3
        sta     mkt_bmode
        jsr     mkt_pal_set
        jsr     mkt_reset
        lda     #1
        sta     mkt_n
        lda     #3
        jmp     mkt_bar_on

; mkt_cursor - the row cursor and the trades. Y = TT17's y-delta (+1 up,
; -1 down; SHIFT makes it 4 - only the sign matters for the cursor), X =
; the x-delta (+1 right = buy, -1 left = put back; 4 with SHIFT = the
; quantity). Each axis is edge-triggered with auto-repeat on its own
; latch: a press (or a change of direction) acts at once; a held key
; waits MKT_REP_DELAY passes, then repeats every MKT_REP_RATE. Releasing
; clears the latch.
mkt_cursor:
        stx     mkt_dx
        jsr     mkt_vert
        jmp     mkt_horz

mkt_vert:
        tya
        beq     @release
        cmp     mkt_last
        bne     @press
        dec     mkt_rep            ; held: count down to the repeat
        bne     @done
        lda     #MKT_REP_RATE
        sta     mkt_rep
        bra     @move
@press: sta     mkt_last
        lda     #MKT_REP_DELAY
        sta     mkt_rep
@move:  lda     mkt_cur            ; the old row back to the panel
        jsr     mkt_bar_off
        lda     mkt_last
        bmi     @down
        dec     mkt_cur            ; up, wrapping to the bottom
        bpl     @show
        ldx     mkt_n
        dex
        stx     mkt_cur
        bra     @show
@down:  inc     mkt_cur            ; down, wrapping to the top
        lda     mkt_cur
        cmp     mkt_n
        bcc     @show
        stz     mkt_cur
@show:  lda     mkt_cur
        jmp     mkt_bar_on
@release:
        stz     mkt_last
@done:  rts

mkt_horz:
        lda     mkt_dx
        beq     @release
        cmp     mkt_lastx
        bne     @press
        dec     mkt_repx           ; held: count down to the repeat
        bne     @done
        lda     #MKT_REP_RATE
        sta     mkt_repx
        bra     @trade
@press: sta     mkt_lastx
        lda     #MKT_REP_DELAY
        sta     mkt_repx
@trade: lda     mkt_lastx
        bmi     @sell
        jmp     mkt_buy
@sell:  jmp     mkt_sell
@release:
        stz     mkt_lastx
@done:  rts

; mkt_buy - buy |dx| of the cursor item, clamped to the stock.
mkt_buy:
        ldy     mkt_cur
        sty     QQ29               ; tnpr's item
        lda     AVL,y
        beq     @no                ; nothing for sale
        lda     mkt_lastx          ; +1 or +4
        cmp     AVL,y
        bcc     @qty
        lda     AVL,y              ; all that is left
@qty:   sta     mkt_qty
        jsr     tnpr               ; room for A of QQ29? (A preserved)
        bcs     @no                ; C set: the hold is full
        lda     mkt_qty
        sta     P
        ldy     mkt_cur
        lda     mkt_prices,y
        sta     Q
        jsr     GCASH              ; (Y X) = the sum
        jsr     LCASH              ; pay; C set = paid
        bcc     @no
        ldy     mkt_cur
        lda     QQ20,y
        clc
        adc     mkt_qty
        sta     QQ20,y
        lda     AVL,y
        sec
        sbc     mkt_qty
        sta     AVL,y
        jsr     mkt_refresh
        jmp     BEEP
@no:    jmp     BOOP

; mkt_sell - put back |dx| of the cursor item, clamped to the hold, at
; the same price; the goods return to the shelf.
mkt_sell:
        ldy     mkt_cur
        lda     QQ20,y
        beq     @no                ; nothing in the hold
        lda     mkt_lastx          ; -1 or -4: negate
        eor     #$FF
        inc     a
        cmp     QQ20,y
        bcc     @qty
        lda     QQ20,y             ; all we have
@qty:   sta     mkt_qty
        sta     P
        lda     mkt_prices,y
        sta     Q
        jsr     GCASH              ; (Y X) = the sum
        jsr     MCASH              ; the refund
        ldy     mkt_cur
        lda     QQ20,y
        sec
        sbc     mkt_qty
        sta     QQ20,y
        lda     AVL,y
        clc
        adc     mkt_qty
        bcc     @shelf
        lda     #255               ; the shelf saturates (199 kg of gold
@shelf: sta     AVL,y              ;   back onto 63 would wrap the byte)
        jsr     mkt_refresh
        jmp     BEEP
@no:    jmp     BOOP

; mkt_refresh - the cursor row's FOR SALE and HOLD cells, then the cash
; line, reprinted in place (the cells are a fixed five characters, the
; cash a fixed field, so nothing needs blanking).
mkt_refresh:
        lda     mkt_cur
        sta     QQ19+4             ; the item, where mkt_cells reads it
        clc
        adc     #MKT_ROW0
        sta     YC
        lda     mkt_cur
        asl     a
        asl     a
        tax
        lda     QQ23+1,x
        sta     QQ19+1             ; the unit byte for TT152
        lda     #%10000000         ; Sentence Case: the units lower case
        sta     QQ17
        stz     mkt_cbase          ; the F1 column set
        jsr     mkt_cells
        lda     #MKT_CASH_ROW      ; the commander's credits again
        sta     YC
        lda     #1
        sta     XC
        lda     #119               ; "CASH:{cash} CR{crlf}"
        jmp     TT27

; mkt_dash - the full five-character cell "  -  ", the dash on the units
; digit so it lines up with the numbers above and below; the full cell
; so a stock or hold that runs out overwrites its old digits and unit.
mkt_dash:
        ldx     #0
@d:     lda     mkt_dashs,x
        phx                        ; TT27 clobbers X
        jsr     TT27
        plx
        inx
        cpx     #5
        bne     @d
        rts
mkt_dashs:
        .byte   "  -  "

; mkt_pal_set - the bar's two blues into the borrowed slots (VERA
; palette RAM, two bytes an entry: GGGGBBBB then 0000RRRR).
mkt_pal_set:
        stz     VERA_CTRL
        lda     #<(VRAM_PALETTE + MKT_SLOT_BARL * 2)
        sta     VERA_ADDR_L
        lda     #>(VRAM_PALETTE + MKT_SLOT_BARL * 2)
        sta     VERA_ADDR_M
        lda     #ADDRH_PAL
        sta     VERA_ADDR_H
        ldx     #0
@p:     lda     mkt_palette,x
        sta     VERA_DATA0
        inx
        cpx     #4
        bne     @p
        rts

mkt_palette:                       ; TUNE BY EYE - two entries, in slot
        .byte   $6B, $03           ;   order: 13 the bar's lit rows #3366BB
                                   ;   (the header cyan #7CF is too bright under
                                   ;   the body text)
        .byte   $48, $02           ;   14 the bar's line hints #224488 - a third
                                   ;   down on every channel.

; mkt_bar_on / mkt_bar_off - paint item A's row band (8 pixel rows by the
; table's width) in the bar's stripes, or give it back to the panel's
; (the band starts on an even pixel row, so both stay in phase with the
; screen). Both run mkt_fill: the panel's own engine (lcd_span_fill - FX
; cache-write, 4-byte flushes, the cache reloaded per row) on counted
; loops, from a byte column (4 bytes a text column at 4 bpp). Docked
; screens draw live into the shown buffer, so it lands at once.
mkt_bar_on:
        ldx     #MKT_BARL_PAT      ; lit, hint, lit, ... - the bar
        stx     mkt_fpat
        ldx     #MKT_BARL_PAT ^ MKT_BARD_PAT
        stx     mkt_feor
        bra     mkt_band
mkt_bar_off:
        ldx     #MKT_LIT_PAT       ; lit, dark, lit, ... - the panel
        stx     mkt_fpat
        ldx     #MKT_LIT_PAT ^ MKT_DARK_PAT
        stx     mkt_feor
mkt_band:
        clc
        adc     #MKT_ROW0
        asl     a
        asl     a
        asl     a                  ; text row * 8 = the first pixel row
        tay
        lda     #8
        sta     mkt_frows
        lda     #MKT_BAR_COL0 * 4
        sta     mkt_fcol
        lda     #MKT_BAR_COLS
        sta     mkt_fcols
mkt_fill:                          ; Y = the first pixel row; mkt_f* set
        lda     #CTRL_DCSEL2
        sta     VERA_CTRL
        lda     #%01000000         ; FX_CTRL: cache-write enable
        sta     VERA_FX_CTRL
        lda     #CTRL_DCSEL6
        sta     VERA_CTRL
@row:   clc
        lda     rowtab_lo,y
        adc     mkt_fcol
        sta     VERA_ADDR_L
        lda     rowtab_hi,y
        adc     #0
        sta     VERA_ADDR_M
        lda     draw_buf
        ora     #ADDRH_INC4        ; +4 auto-increment
        sta     VERA_ADDR_H
        lda     mkt_fpat
        sta     VERA_FX_CACHE_L    ; four bytes = eight pixels of one colour
        sta     VERA_FX_CACHE_M
        sta     VERA_FX_CACHE_H
        sta     VERA_FX_CACHE_U
        ldx     mkt_fcols
@flush: stz     VERA_DATA0
        dex
        bne     @flush
        lda     mkt_fpat
        eor     mkt_feor
        sta     mkt_fpat
        iny
        dec     mkt_frows
        bne     @row
        lda     #CTRL_DCSEL2       ; clear FX_CTRL, back to DCSEL0
        sta     VERA_CTRL
        stz     VERA_FX_CTRL
        stz     VERA_CTRL
        rts

mkt_i:     .res 1                  ; the F1 row loop counter
mkt_cur:   .res 1                  ; the highlighted item (0-16)
mkt_n:     .res 1                  ; the rows the cursor wraps on (17 here;
                                   ;   the equipment screen sets its own)
mkt_last:  .res 1                  ; the y-delta last seen (0 = released)
mkt_rep:   .res 1                  ; passes until the held key repeats
mkt_dx:    .res 1                  ; the x-delta this pass
mkt_lastx: .res 1                  ; the x-delta last seen (0 = released)
mkt_repx:  .res 1                  ; passes until a held trade key repeats
mkt_qty:   .res 1                  ; the trade's quantity, clamped
mkt_prices: .res MKT_NITEMS        ; each item's price/4, as the row left
                                   ;   QQ24 (the visit's prices are fixed)
mkt_fpat:  .res 1                  ; mkt_fill: the row's nibble pair
mkt_feor:  .res 1                  ;   EOR'd in after each row
mkt_frows: .res 1                  ;   rows left
mkt_fcol:  .res 1                  ;   the first byte column (text col * 4)
mkt_fcols: .res 1                  ;   flushes a row (text columns)
mkt_bmode: .res 1                  ; F2: 0 the board, 1 a row's detail, 2
                                   ;   its "Confirm?", 3 the empty board
mkt_bnow:  .res 1                  ; F2: this pass's keys (as bits), the
mkt_blast: .res 1                  ;   last pass's, and the ones that went
mkt_bedge: .res 1                  ;   down this pass
mkt_mcur:  .res 1                  ; F2: the detail menu's item (0 or 1)
mkt_mok:   .res 1                  ; F2: 0 if the menu's first item can be
                                   ;   done
mkt_item:  .res 1                  ; mkt_row: the item
mkt_dspd:  .res 1                  ; mkt_dial: the speed (0 to 2), bit 7 set
mkt_dskip: .res 1                  ;   once a key has skipped the waits, and a
mkt_dcnt:  .res 1                  ;   wait's frames or a logo row's letters
mkt_cbase: .res 1                  ; mkt_row: the column-set base (0 / 5)

mkt_cols:                          ; name, unit, price, sale, hold
        .byte   1, 15, 19, 27, 34  ; F1: the shop - HOLD's five-character cell
                                   ;   ends on the D of its header, in column
                                   ;   38: the table runs 1 to 38, symmetrical
        .byte   4, 18, 22, 30, $FF ; F7: centred +3, no HOLD

mkt_hdr:                           ; F1, row 1: the five columns
        .byte   " PRODUCT      UNIT PRICE FOR SALE  HOLD"
        .byte   0

mkt_hdr7:                          ; F7, at TT167's row: four, centred
        .byte   "    PRODUCT      UNIT PRICE FOR SALE"
        .byte   0
