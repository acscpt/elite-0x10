; ---------------------------------------------------------------------------
; x16-equip.asm - THE EQUIPMENT SCREEN: F3 is the interactive Equip Ship
; terminal - every item the station sells listed with its price, the
; commander's credits along the bottom, the market's highlight bar as the row
; cursor, RIGHT buys. There is no put-back: what you buy, you keep.
;
; THE BANK RULE (the market's): everything lives in BANK_DOCKED, beside the
; market whose cursor and bar it shares. Low RAM keeps EQSHP - the seed's own
; name, now the resident bracket trampoline (TT102's f3 dispatch is a tail JMP
; EQSHP) - and hm, the charts' home key, which is here too. The cursor rides
; the market's HME1 hook (mkt_key_x16 branches on QQ11 = 32) and its vertical
; half (mkt_vert, generalised on mkt_n) and its bar.
;
; THE LIST: the BBC's EQSHP shows items 1 .. tech level + 3 (at most 14),
; the fuel first, each name a recursive token (104 + item) and each price
; from PRXS in tenths of a credit except the fuel's, (70 - QQ14) * 2 - the
; same rule and the same table, ours in the bank (eqp_prices). Sentence
; Case rows as the BBC prints them, the price two columns left of the
; BBC's 25 (the third column needed the room).
;
; THE LOADED COLUMN: what is aboard, a four-character cell a row - the fuel
; row shows the tank ("7.0"), the missile row the count, a unitary item Y or
; -, a laser row the MOUNTS carrying that laser as the letters F L R X in that
; order (front, left, right, rear; - where the mount carries something else),
; or a single - when none does. Always all four characters, so a reprint after
; a purchase overwrites the old cell exactly.
; ---------------------------------------------------------------------------

.include "x16-defs.inc"
.include "x16-mem.inc"

.importzp XC, YC                   ; the text cursor (seed ZP)
.importzp QQ17                     ; the case flags
.importzp T1                       ; the key this dock-loop pass (the hook's
                                   ;   store: the seed's STA T1), 0 = none
.import TT27                       ; the token / character printer
.import TT11                       ; print (Y X) in A characters + the point
.import TRADEMODE                  ; clear + border + view type + FLKB
.import tek                        ; the station's tech level
.import QQ14                       ; the fuel, tenths of a light year
.import nova_here                  ; x16-missions: bit 7 set in the system whose
                                   ;   sun is going supernova (no fuel for sale)
.import NOMSL                      ; the missiles aboard (0-4)
.import CRGO                       ; the cargo bay: 37 = the large one fitted
.import ECM, BST, ESCP, BOMB       ; the unitary items' flags (non-zero =
.import ENGY, DKCMP, GHYP          ;   fitted; BOMB $7F fitted, bit 7 armed)
.import LASER                      ; the four mounts' laser powers
.import TT103, TT111, CLYNS        ; hm's three calls
.import LCASH                      ; cash -= (Y X); C set = paid
.import MCASH                      ; cash += (Y X): a replaced laser's refund
.import BEEP, BOOP                 ; a purchase / a refusal
.import msblob                     ; the dashboard's missile indicators
.import bank_call                  ; x16-bank - the shared bracket
.import mkt_pal_set                ; x16-market: the bar's blues
.import mkt_bar_on                 ;   the bar onto row A
.import mkt_bar_off                ;   and back to the panel
.import mkt_vert                   ;   the row cursor (Y = the y-delta)
.import mkt_reset                  ;   the cursor to the top, latches clear
.import mkt_n                      ;   the row count the cursor wraps on
.import mkt_cur                    ;   the cursor row (the item to buy)
.import EQ2                        ; x16-missions: the new equipment (bit 2 the
                                   ;   Stellar Compass)
.import ext_call                   ;   the extension's requests (16: fitted)

.export EQSHP                      ; TT102's f3 site (the seed's name)
.export hm                         ; the charts' home key (relocated)
.export eqp_cursor                 ; mkt_key_x16's QQ11 = 32 branch (in-bank)

EQP_QQ11      = 32                 ; the Equip Ship view type (the BBC's)
EQP_HDR_ROW   = 1                  ; the header on the band's lower row
EQP_ROW0      = 3                  ; the first item row (= the bar's base)
EQP_MAXITEMS  = 14                 ; the BBC's list is at most 14 long
EQP_COL_NAME  = 1
EQP_COL_PRICE = 23                 ; the price field (six characters, to 28; the
                                   ;   BBC's was 25)
EQP_COL_FIT   = 34                 ; the LOADED cell, a character in under its
                                   ;   header (33-38, which ends with the bar in
                                   ;   column 38: the table runs 1 to 38,
                                   ;   symmetrical)
EQP_CASH_ROW  = 21
; the laser powers LASER,X holds (the seed's POW / Armlas / Mlas)
LAS_PULSE     = 15
LAS_BEAM      = 15 + 128
LAS_MILITARY  = 151
LAS_MINING    = 50
; THE MOUNT PICKER: RIGHT on a laser row clears to a screen of its own - the
; four mounts in the LOADED cell's order, front / left / right / rear, each
; with the laser it carries or -, the item being fitted and its price below,
; the cash along the bottom - with the bar on the mounts; up / down pick,
; RIGHT fits, LEFT cancels; either way the equipment list rebuilds with the
; bar back on its row. Its own screen keeps the picker off the cash line and
; leaves the list free to grow. The BBC asked "VIEW ?" with keys 0-3. The fit:
; the same laser again is BOOP; the price is paid (short = BOOP); the mount's
; OLD laser is refunded at its own price - the BBC's rule, a replacement is
; not a sale - and the new one fitted.
EQP_PICK_ROW0 = 3                  ; the mounts' rows (3-6; the bar's base)
EQP_PICK_COL  = 15                 ; the laser aboard, under LOADED
EQP_PICK_ITEM = 9                  ; the item being fitted, and its price
EQP_PROMPT_ROW = 12                ; the confirm prompt's row
KEY_Y         = 'Y'                ; the Y key as T1 has it: the key logger's
                                   ;   key (KL) through TRTB%, which gives ASCII
                                   ;   'Y' for its internal $44
; THE CONFIRM, against an accidental purchase: RIGHT on a mount prints
; "Confirm?" and waits for EVERY key to lift (the RIGHT that chose the mount
; would confirm at once otherwise), then Y or RIGHT fits and anything else -
; LEFT included - cancels to the list. The key is the hook's own store, T1.
; the item kinds (eqp_kind)
K_FUEL        = 0
K_MISSILE     = 1
K_CARGO       = 2                  ; CRGO = 37 when fitted
K_FLAG        = 3                  ; a flag byte, non-zero when fitted
K_LASER       = 4                  ; a laser type on the mounts
K_SSC         = 5                  ; the Stellar Compass: EQ2 bit 2, set
                                   ;   through the missions bank (request 16)
EQP_SSC_ITEM  = 14                 ; its item number, after the BBC's fourteen
EQP_SSC_TECH  = 10                 ; stocked from this tech level (shown as 11:
                                   ;   the upper third of the range)
EQP_MAXROWS   = EQP_MAXITEMS + 1   ; the rows a list can have

.segment "CODE"

; EQSHP - the F3 screen: the bracket stub into the bank (BANK_DOCKED; A, X
; and Y preserved - the bank-move stub's shape, x16-bank's bank_call).
EQSHP:
        jsr     bank_call          ; the shared bracket (x16-bank): A, X, Y
        .word   eqp_screen_cold    ;   survive, the bank stack nests
        .byte   BANK_DOCKED

; hm - the BBC's, verbatim: select the home system (the charts' H key)
; and clear the bottom. Relocated: the seed's copy sat between qv3 and
; refund, inside the reclaimed equipment tail.
hm:
        jsr     TT103
        jsr     TT111
        jsr     TT103
        jmp     CLYNS

.segment "DOCKBANK"

; eqp_screen_cold - the whole F3 screen: the terminal cleared and typed
; (TRADEMODE), the bar's blues, the header, the rows, the credits, the
; cursor at the top with the bar on it.
eqp_screen_cold:
        lda     #EQP_QQ11
        jsr     TRADEMODE          ; clear, border, QQ11 = 32, FLKB
        jsr     mkt_pal_set        ; the bar's blues into the idle slots
        lda     #EQP_HDR_ROW
        sta     YC
        stz     XC
        stz     QQ17               ; verbatim caps
        ldx     #0
@hdr:   lda     eqp_hdr,x
        beq     @count
        phx                        ; TT27 clobbers X
        jsr     TT27
        plx
        inx
        bne     @hdr
@count: lda     tek                ; the items on offer: tech level + 3,
        clc                        ;   at most 14 (the BBC's rule)...
        adc     #3
        cmp     #EQP_MAXITEMS
        bcc     :+
        lda     #EQP_MAXITEMS
:       sta     mkt_n
        ldx     #0                 ; ...each row its item, in order (the row
@map:   txa                        ;   map: a row's item is not its number
        sta     eqp_rowitem,x      ;   once ours joins a short list)...
        inx
        cpx     mkt_n
        bne     @map
        lda     tek                ; ...and the Stellar Compass after
        cmp     #EQP_SSC_TECH      ;   them where the tech level reaches its
        bcc     @rows
        lda     #EQP_SSC_ITEM
        sta     eqp_rowitem,x
        inc     mkt_n
@rows:  stz     eqp_i
@row:   lda     eqp_i
        clc
        adc     #EQP_ROW0
        sta     YC
        ldx     eqp_i
        lda     eqp_rowitem,x
        jsr     eqp_row
        inc     eqp_i
        lda     eqp_i
        cmp     mkt_n
        bcc     @row
        lda     #EQP_CASH_ROW      ; the commander's credits, bottom-left
        sta     YC
        lda     #1
        sta     XC
        lda     #119               ; "CASH:{cash} CR{crlf}"
        jsr     TT27
        jsr     mkt_reset          ; the cursor at the top on every build
        stz     eqp_lastx
        stz     eqp_mode           ; the list has the keys
        lda     #0
        jmp     mkt_bar_on

; eqp_row - one item row at the current YC. A = the item (0 = the fuel).
eqp_row:
        sta     eqp_item
        lda     #%10000000         ; Sentence Case (the BBC's rows)
        sta     QQ17
        lda     #EQP_COL_NAME
        sta     XC
        lda     eqp_item
        cmp     #EQP_SSC_ITEM      ; ours has no token: its own string, in
        bne     @tok               ;   the rows' Sentence Case
        ldx     #0
@sn:    lda     eqp_ssc_name,x
        beq     @named
        phx
        jsr     TT27
        plx
        inx
        bne     @sn
@tok:   clc
        adc     #105               ; recursive token 104 + the item number
        jsr     TT27
@named: lda     #EQP_COL_PRICE
        sta     XC
        lda     eqp_item
        jsr     eqp_price
        sec                        ; the point; SIX characters, as the BBC
        lda     #6                 ;   printed them: the five-character field
        jsr     TT11               ;   would let 1000.0 spill a column
        lda     #EQP_COL_FIT
        sta     XC
        lda     eqp_item
        ; FALLS INTO eqp_fit_cell

; eqp_fit_cell - the EQUIPPED cell of item A at the current XC / YC (see
; the header). Prints in caps: the case machine would fold a lone Y.
eqp_fit_cell:
        sta     eqp_item
        stz     QQ17               ; verbatim caps for the cell
        tax
        lda     eqp_kind,x
        cmp     #K_LASER
        beq     @laser
        cmp     #K_FLAG
        beq     @flag
        cmp     #K_SSC
        beq     @ssc
        cmp     #K_CARGO
        beq     @cargo
        cmp     #K_MISSILE
        beq     @missile
@fuel:  lda     QQ14               ; the tank, tenths: "d.d "
        ldx     #0
:       cmp     #10
        bcc     :+
        sbc     #10
        inx
        bra     :-
:       pha                        ; the tenths digit
        txa
        ora     #'0'
        jsr     TT27
        lda     #'.'
        jsr     TT27
        pla
        ora     #'0'
        jsr     TT27
        lda     #' '
        jmp     TT27
@missile:
        lda     NOMSL
        beq     @dash
        ora     #'0'               ; the count, then three spaces
        jsr     TT27
        bra     @pad3
@cargo: lda     CRGO
        cmp     #37
        beq     @yes
        bra     @dash
@ssc:   lda     EQ2                ; the Stellar Compass: its bit
        and     #%00000100
        bne     @yes
        bra     @dash
@flag:  lda     eqp_arg_lo,x       ; the flag's address into the load below
        sta     @ld+1
        lda     eqp_arg_hi,x
        sta     @ld+2
@ld:    lda     $FFFF              ; (self-modifying: the flag byte; a cheap
        bne     @yes               ;   local so the scope holds)
@dash:  lda     #'-'               ; not aboard: "-   "
        jsr     TT27
@pad3:  lda     #' '
        jsr     TT27
        lda     #' '
        jsr     TT27
        lda     #' '
        jmp     TT27
@yes:   lda     #'Y'               ; aboard: "Y   "
        jsr     TT27
        bra     @pad3
@laser: lda     eqp_arg_lo,x       ; this laser's power byte
        sta     eqp_las
        ldx     #0                 ; any mount carrying it?
        ldy     #0
:       lda     LASER,x
        cmp     eqp_las
        bne     :+
        iny
:       inx
        cpx     #4
        bne     :--
        tya
        beq     @dash              ; none: the single dash
        ldy     #0                 ; the cell's four positions: the mount's
@m:     ldx     eqp_las_pos,y      ;   letter if it carries this laser, -
        lda     LASER,x            ;   otherwise
        cmp     eqp_las
        bne     @nm
        lda     eqp_las_chr,y
        bra     @pm
@nm:    lda     #'-'
@pm:    phy
        jsr     TT27
        ply
        iny
        cpy     #4
        bne     @m
        rts

; eqp_price - (Y X) = item A's price in tenths of a credit: the fuel's
; from the tank (the BBC's (70 - QQ14) * 2), the rest from the table.
eqp_price:
        tax
        bne     @tab
        lda     #70                ; the fuel: what fills the tank
        sec
        sbc     QQ14
        asl     a
        tax
        ldy     #0
        rts
@tab:   asl     a                  ; a word an item
        tay
        ldx     eqp_prices,y
        lda     eqp_prices+1,y
        tay
        rts

; eqp_cursor - the market's HME1 hook lands here on the equipment screen with
; X / Y = TT17's deltas: the row cursor (Y), and RIGHT (X positive) buys the
; cursor item - ONCE a press, no repeat (a fitting is one-shot; the market's
; held-key repeat suits units). LEFT does nothing: there is no put-back.
eqp_cursor:
        lda     eqp_mode           ; the picker, or its prompt, has the keys
        beq     :++                ;   while open
        cmp     #1
        beq     :+
        jmp     eqp_prompt_keys
:       jmp     eqp_pick_cursor
:       stx     eqp_dx
        jsr     mkt_vert
        lda     eqp_dx
        beq     @release
        cmp     eqp_lastx
        beq     @done              ; held: the one purchase is done
        sta     eqp_lastx
        bmi     @done              ; left: nothing to put back
        jmp     eqp_buy
@release:
        stz     eqp_lastx
@done:  rts

; eqp_buy - buy the cursor item, the BBC's order with one change: the "aboard
; already" test comes BEFORE paying (the BBC paid, then refunded on
; "PRESENT"). Nothing to buy - the tank full, four missiles, the item aboard -
; or too little cash is BOOP; a purchase fits the item as the BBC does (the
; fuel to 7.0, a missile and the dashboard's blobs, the large bay, a flag to
; its fitted value), reprints the row's price and LOADED cells and the cash
; line, and BEEPs. The lasers go to the mount picker.
eqp_buy:
        jsr     eqp_cur_item       ; the cursor row's item
        tax
        lda     eqp_kind,x
        cmp     #K_LASER
        bne     :+
        jmp     eqp_pick_open      ; a laser: the mount picker
:       cmp     #K_FLAG
        beq     @flag
        cmp     #K_SSC
        beq     @ssc
        cmp     #K_CARGO
        beq     @cargo
        cmp     #K_MISSILE
        beq     @missile
        bit     nova_here          ; the fuel: none is for sale where the sun
        bmi     @no                ;   is going supernova (x16-missions)
        lda     QQ14               ; ... and a full tank is nothing to buy
        cmp     #70
        bcs     @no
        bra     @pay
@missile:
        lda     NOMSL              ; four is the rack
        cmp     #4
        bcs     @no
        bra     @pay
@cargo: lda     CRGO               ; the large bay, aboard already?
        cmp     #37
        beq     @no
        bra     @pay
@ssc:   lda     EQ2                ; the Stellar Compass: aboard already?
        and     #%00000100
        bne     @no
        bra     @pay
@flag:  lda     eqp_arg_lo,x       ; the flag byte: aboard already?
        sta     @ld+1
        lda     eqp_arg_hi,x
        sta     @ld+2
@ld:    lda     $FFFF              ; (self-modifying)
        bne     @no
        bra     @pay
@no:    jmp     BOOP               ; (mid-routine: every branch reaches it)
@pay:   jsr     eqp_cur_item
        jsr     eqp_price          ; (Y X) = the price, tenths
        jsr     LCASH              ; pay; C set = paid
        bcc     @no
        jsr     eqp_cur_item       ; --- the fitting
        tax
        lda     eqp_kind,x
        cmp     #K_FLAG
        beq     @setf
        cmp     #K_SSC
        beq     @setssc
        cmp     #K_CARGO
        beq     @setc
        cmp     #K_MISSILE
        beq     @setm
        lda     #70                ; the fuel: full
        sta     QQ14
        bra     @done
@setssc:
        lda     #16                ; the Stellar Compass: its bit, set in
        jsr     ext_call           ;   the commander's extension by the
        bra     @done              ;   missions bank (request 16)
@setm:  inc     NOMSL
        jsr     msblob             ; the dashboard's missile indicators
        bra     @done
@setc:  lda     #37
        sta     CRGO
        bra     @done
@setf:  lda     eqp_arg_lo,x       ; the flag to its fitted value
        sta     @st+1
        lda     eqp_arg_hi,x
        sta     @st+2
        lda     eqp_setv,x
@st:    sta     $FFFF              ; (self-modifying)
@done:  jsr     eqp_refresh
        jmp     BEEP

; eqp_refresh - the cursor row's price and LOADED cells, then the cash
; line, reprinted in place (fixed-width cells, nothing to blank).
eqp_refresh:
        lda     mkt_cur
        clc
        adc     #EQP_ROW0
        sta     YC
        lda     #EQP_COL_PRICE
        sta     XC
        jsr     eqp_cur_item
        jsr     eqp_price
        sec
        lda     #6
        jsr     TT11
        lda     #EQP_COL_FIT
        sta     XC
        jsr     eqp_cur_item
        jsr     eqp_fit_cell
        lda     #EQP_CASH_ROW      ; the commander's credits again
        sta     YC
        lda     #1
        sta     XC
        lda     #119               ; "CASH:{cash} CR{crlf}"
        jmp     TT27

; ---------------------------------------------------------------------------
; THE MOUNT PICKER
; ---------------------------------------------------------------------------

; eqp_pick_open - RIGHT on a laser row: the picker screen built (the list
; row remembered), the bar on its first mount.
eqp_pick_open:
        lda     mkt_cur
        sta     eqp_lasitem
        sta     eqp_row_keep
        lda     #1
        sta     eqp_mode
        stz     eqp_pick
        stz     eqp_plast
        jsr     eqp_pick_screen
        ; falls into eqp_pick_bar

; eqp_pick_bar - the bar onto the picker's cursor row.
eqp_pick_bar:
        lda     eqp_pick
        clc
        adc     #EQP_PICK_ROW0 - EQP_ROW0
        jmp     mkt_bar_on

; eqp_pick_screen - the picker's screen: cleared and typed as the list is
; (QQ11 stays 32: the hook still routes here), the bar's blues, the
; header, the four mount rows (the name from the view tokens, Sentence
; Case, and the laser aboard or -), the item being fitted with its price,
; the cash.
eqp_pick_screen:
        lda     #EQP_QQ11
        jsr     TRADEMODE
        jsr     mkt_pal_set
        lda     #EQP_HDR_ROW
        sta     YC
        stz     XC
        stz     QQ17               ; verbatim caps
        ldx     #0
@hdr:   lda     eqp_pick_hdr,x
        beq     @rows
        phx
        jsr     TT27
        plx
        inx
        bne     @hdr
@rows:  ldy     #0
@r:     sty     eqp_i
        tya
        clc
        adc     #EQP_PICK_ROW0
        sta     YC
        lda     #EQP_COL_NAME
        sta     XC
        lda     #%10000000         ; Sentence Case: "Front"
        sta     QQ17
        ldy     eqp_i
        lda     eqp_pick_tok,y
        jsr     TT27
        lda     #EQP_PICK_COL
        sta     XC
        lda     #%10000000         ; a fresh word: the name's capital (the
        sta     QQ17               ;   move of XC is no space to the case
        ldy     eqp_i              ;   machine, which printed "pulse")
        ldx     eqp_las_pos,y      ; the mount
        lda     LASER,x
        jsr     eqp_las_name
        ldy     eqp_i
        iny
        cpy     #4
        bne     @r
        lda     #EQP_PICK_ITEM     ; the item being fitted, and its price
        sta     YC
        lda     #EQP_COL_NAME
        sta     XC
        lda     #%10000000
        sta     QQ17
        lda     eqp_lasitem
        clc
        adc     #105
        jsr     TT27
        lda     #EQP_COL_PRICE
        sta     XC
        lda     eqp_lasitem
        jsr     eqp_price
        sec
        lda     #6
        jsr     TT11
        lda     #EQP_CASH_ROW      ; the commander's credits
        sta     YC
        lda     #1
        sta     XC
        lda     #119               ; "CASH:{cash} CR{crlf}"
        jmp     TT27

; eqp_las_name - the laser with power A by its short name, or - for none
; (a power the shop does not sell prints - too).
eqp_las_name:
        jsr     eqp_las_index
        bmi     @none
        tax
        ldy     eqp_las_str_off,x
@c:     lda     eqp_las_str,y
        beq     @done
        phy
        jsr     TT27
        ply
        iny
        bra     @c
@none:  lda     #'-'
        jmp     TT27
@done:  rts

; eqp_las_index - A = 0-3 (pulse, beam, military, mining) for the laser
; power A, or $FF (N set) for none / unknown.
eqp_las_index:
        ldx     #0
@f:     cmp     eqp_las_pow,x
        beq     @hit
        inx
        cpx     #4
        bne     @f
        lda     #$FF
        rts
@hit:   txa
        rts

; eqp_pick_cursor - the picker's keys (X = dx, Y = dy): up / down among
; the four mounts (edge-triggered, wrapping), RIGHT fits, LEFT cancels.
eqp_pick_cursor:
        stx     eqp_dx
        tya
        beq     @vrel
        cmp     eqp_plast
        beq     @horz
        sta     eqp_plast
        pha
        lda     eqp_pick           ; the old row back to the panel
        clc
        adc     #EQP_PICK_ROW0 - EQP_ROW0
        jsr     mkt_bar_off
        pla
        bmi     @down
        dec     eqp_pick           ; up, wrapping to the bottom
        bpl     @show
        lda     #3
        sta     eqp_pick
        bra     @show
@down:  inc     eqp_pick           ; down, wrapping to the top
        lda     eqp_pick
        cmp     #4
        bcc     @show
        stz     eqp_pick
@show:  jsr     eqp_pick_bar
        bra     @horz
@vrel:  stz     eqp_plast
@horz:  lda     eqp_dx
        beq     @hrel
        cmp     eqp_lastx
        beq     @done              ; held
        sta     eqp_lastx
        bmi     @cancel
        jmp     eqp_confirm_open
@cancel:
        jmp     eqp_pick_close
@hrel:  stz     eqp_lastx
@done:  rts

; eqp_confirm_open - "Confirm?" under the item line; then every key must lift
; before it listens.
eqp_confirm_open:
        lda     #%10000000         ; Sentence Case: "Confirm?"
        sta     QQ17
        lda     #EQP_PROMPT_ROW
        sta     YC
        lda     #EQP_COL_NAME
        sta     XC
        ldx     #0
@c:     lda     eqp_prompt,x
        beq     @done
        phx
        jsr     TT27
        plx
        inx
        bne     @c
@done:  lda     #2
        sta     eqp_mode
        rts

; eqp_prompt_keys - the prompt's keys: mode 2 waits for silence (no key,
; no arrow), mode 3 acts on the next: RIGHT or Y fits, anything else
; cancels to the list.
eqp_prompt_keys:
        stx     eqp_dx
        lda     eqp_mode
        cmp     #3
        beq     @armed
        lda     T1                 ; still held from the choice?
        ora     eqp_dx
        bne     @done
        lda     #3
        sta     eqp_mode
        rts
@armed: lda     eqp_dx
        bmi     @cancel            ; left: no
        bne     @yes               ; right: yes
        lda     T1
        beq     @done              ; nothing yet
        cmp     #KEY_Y
        beq     @yes
@cancel:
        jmp     eqp_pick_close     ; any other key: the list again
@yes:   jmp     eqp_fit
@done:  rts

; eqp_pick_close - back to the equipment list: rebuilt (the cells reflect
; the fit; the list has the keys again), the bar back on the row it left.
eqp_pick_close:
        jsr     eqp_screen_cold    ; ...which parks the bar on row 0
        lda     #0
        jsr     mkt_bar_off
        lda     eqp_row_keep
        sta     mkt_cur
        jmp     mkt_bar_on

; eqp_fit - RIGHT in the picker: the mount carries this laser already =
; BOOP; pay (short = BOOP); refund the mount's old laser at its own price;
; fit; the picker closed; the laser rows' LOADED cells and the cash
; reprinted; BEEP.
eqp_fit:
        ldy     eqp_pick
        ldx     eqp_las_pos,y      ; the mount
        stx     eqp_mount
        ldy     eqp_lasitem
        lda     eqp_arg_lo,y       ; this laser's power
        sta     eqp_las
        cmp     LASER,x
        beq     @no                ; the same laser: nothing to buy
        lda     eqp_lasitem
        jsr     eqp_price
        jsr     LCASH              ; pay; C set = paid
        bcc     @no
        ldx     eqp_mount          ; the old laser's refund, if one is
        lda     LASER,x            ;   there and the shop knows it
        beq     @fit
        jsr     eqp_las_index
        bmi     @fit
        tax
        lda     eqp_las_items,x
        jsr     eqp_price
        jsr     MCASH
@fit:   ldx     eqp_mount
        lda     eqp_las
        sta     LASER,x
        jsr     eqp_pick_close     ; the list again, its cells and cash fresh
        jmp     BEEP
@no:    jsr     eqp_pick_close     ; refused: the list again, and BOOP
        jmp     BOOP

eqp_pick_tok:                      ; the mounts' names in the cell's order:
        .byte   96, 98, 99, 97     ;   FRONT, LEFT, RIGHT, REAR (the view
                                   ;   title tokens)
eqp_las_pow:                       ; the four lasers' powers...
        .byte   LAS_PULSE, LAS_BEAM, LAS_MILITARY, LAS_MINING
eqp_las_items:                     ;   ...and their items
        .byte   4, 5, 12, 13
eqp_las_str_off:                   ;   ...and their short names - UPPER case:
        .byte   0, 6, 11, 20       ;   TT27 reads any byte from 96 up as a
eqp_las_str:                       ;   recursive token; the Sentence Case flag
        .byte   "PULSE", 0         ;   lowers the rest
        .byte   "BEAM", 0
        .byte   "MILITARY", 0
        .byte   "MINING", 0

eqp_pick_hdr:                      ; the picker's row 1
        .byte   " MOUNT POINT   LOADED"
        .byte   0
eqp_prompt:                        ; the confirm prompt (caps for TT27;
        .byte   "CONFIRM?", 0      ;   Sentence Case prints "Confirm?")

eqp_mode:   .res 1                 ; the keys: 0 the list, 1 the picker, 2 the
                                   ;   prompt waiting for silence, 3 armed
eqp_row_keep: .res 1               ; the list row to return the bar to
eqp_lasitem: .res 1                ; the laser item being bought
eqp_pick:   .res 1                 ; the picker's cursor (0-3)
eqp_plast:  .res 1                 ;   its y-delta latch
eqp_mount:  .res 1                 ; eqp_fit: the mount (LASER index)
eqp_i:      .res 1                 ; the row loop counter
eqp_item:   .res 1                 ; eqp_row: the item
eqp_las:    .res 1                 ; eqp_fit_cell: the laser power sought
eqp_dx:     .res 1                 ; eqp_cursor: the x-delta this pass
eqp_lastx:  .res 1                 ;   the x-delta last seen (0 = released)
eqp_rowitem: .res EQP_MAXROWS      ; the row map: each list row's item

; eqp_cur_item - A = the cursor row's item (the row map): the lasers' rows
; are their items, so the picker reads mkt_cur as it did.
eqp_cur_item:
        ldx     mkt_cur
        lda     eqp_rowitem,x
        rts

; eqp_kind / eqp_arg - what each item is aboard: its kind, and the flag's
; address (K_FLAG) or the laser power (K_LASER, the low byte).
eqp_kind:
        .byte   K_FUEL, K_MISSILE, K_CARGO, K_FLAG, K_LASER, K_LASER, K_FLAG
        .byte   K_FLAG, K_FLAG, K_FLAG, K_FLAG, K_FLAG, K_LASER, K_LASER
        .byte   K_SSC              ; 14: the Stellar Compass
eqp_arg_lo:
        .byte   0, 0, 0, <ECM, LAS_PULSE, LAS_BEAM, <BST
        .byte   <ESCP, <BOMB, <ENGY, <DKCMP, <GHYP, LAS_MILITARY, LAS_MINING
        .byte   0
eqp_arg_hi:
        .byte   0, 0, 0, >ECM, 0, 0, >BST
        .byte   >ESCP, >BOMB, >ENGY, >DKCMP, >GHYP, 0, 0
        .byte   0

; eqp_setv - a K_FLAG item's fitted value (the BBC's: DEC from zero for
; most, $7F for the bomb, INC for the energy unit).
eqp_setv:
        .byte   0, 0, 0, $FF, 0, 0, $FF
        .byte   $FF, $7F, $01, $FF, $FF, 0, 0
        .byte   0

; eqp_las_pos / eqp_las_chr - the laser cell's positions: the mount each
; shows (LASER,X order: 0 front, 1 rear, 2 left, 3 right) and its letter.
eqp_las_pos:
        .byte   0, 2, 3, 1
eqp_las_chr:
        .byte   "FLRX"

; eqp_prices - the BBC's PRXS, tenths of a credit; entry 0 (the fuel) is
; computed, not read.
eqp_prices:
        .word   1, 300, 4000, 6000, 4000, 10000, 5250
        .word   10000, 9000, 15000, 10000, 50000, 60000, 8000
        .word   10000              ; 14: the Stellar Compass, 1,000 Cr

eqp_ssc_name:                      ; its row's name (Sentence Case prints it
        .byte   "STELLAR COMPASS", 0   ;   as the BBC's rows)

eqp_hdr:                           ; row 1: the three columns - EQUIPMENT
        .byte   " EQUIPMENT"        ;   at 1 (the screen has no banner, so
        .byte   "              "    ;   the first word names it),
        .byte   "PRICE    LOADED"   ;   PRICE right-aligned over its field
        .byte   0                  ;   (24-28), LOADED at 33-38
