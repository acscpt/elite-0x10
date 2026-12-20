; ******************************************************************************
;
; X16 ELITE BUILD OPTIONS (hand-maintained)
;
; The BBC build GENERATES its own elite-build-options.asm from the Makefile and
; overwrites it every build. The X16 port instead keeps this file as a tracked
; source carrying our fixed port choices, so the conditional assembly resolves
; the same way on every build. Every translated source (.include's this file at
; its top) reads these; the derived flags _SNG47 / _COMPACT come from _VARIANT.
;
; ca65 syntax: plain numeric constants. BeebAsm's TRUE / FALSE (-1 / 0) become
; 1 / 0 here, which is what the consumers expect: _SNG47 = (_VARIANT = 1) and
; Q_pct = _MAX_COMMANDER both want 1 / 0, and every other use is a .if test
; (any nonzero = true).
;
; ******************************************************************************

_VERSION                 = 4    ; 4 = BBC Master.

_VARIANT                 = 2    ; 1 = SNG47 (Acornsoft), 2 = Master Compact.
                                ; We build COMPACT for its digital-joystick
                                ; support (the joystick read is picked up in
                                ; src/x16-input.asm).

_REMOVE_CHECKSUMS        = 1    ; TRUE. Unencrypted build: drop the BBC checksum
                                ; / copy-protection routines.

_MATCH_ORIGINAL_BINARIES = 1    ; TRUE. REQUIRED to assemble under ca65: selects
                                ; the literal-data branch for the log / logL
                                ; tables (the .else branch is the original BASIC
                                ; FP FOR-loop, which ca65 cannot evaluate). Side
                                ; effect: emits the original workspace-noise
                                ; bytes.

; ------------------------------------------------------------------------------
; SCREEN LAYOUT (X16). Our view is 184px = 23 text rows where the BBC had
; 192px = 24, so screens that set an ABSOLUTE start row need that row
; expressed once, here, rather than as a bare number at the site.
;
; The market / buy-cargo list is the case in hand. TT167 sets the column header
; row and then the list row outright, so collapsing the header does NOT pull the
; list up on its own - the list row has to follow it.
; ------------------------------------------------------------------------------
MKT_HDR_ROW              = 3    ; TT167 puts the column header on this row.
MKT_HDR_ROWS             = 1    ; ...and it is ONE row for us: token 95's own
                                ; {cr} is a CONT 13 (carriage return without
                                ; line feed), so the "PRODUCT UNIT PRICE FOR
                                ; SALE" row overprints the "UNIT QUANTITY"
                                ; clarifier row above it. Set to 2 to restore
                                ; the BBC's two-row header (and re-enable the
                                ; matching token patch in elite-data.asm).
MKT_LIST_ROW             = MKT_HDR_ROW + MKT_HDR_ROWS + 1
                                ; first commodity row = header + its height +
                                ; one blank separator. 5 for us, 6 on the BBC.

; BUY CARGO (TT219) is laid out differently again, and has TWO row authorities
; that must agree. It never sets a start row, so item 0 lands wherever the
; header left the cursor - but TT222 then positions every LATER item at an
; ABSOLUTE row, QQ29 + a constant. Collapsing the header moved item 0 up and
; left the rest pinned, which skipped a row and showed as a blank between the
; first and second commodity.
BUY_LIST_ROW             = MKT_HDR_ROWS + 2
                                ; row of item 0 = where the header leaves the
                                ; cursor: its own row (1) + its height + the
                                ; trailing {cr}{lf}. 3 for us, 4 on the BBC.
BUY_ROW_BASE             = BUY_LIST_ROW + 1
                                ; what TT222 adds to QQ29. QQ29 is still the
                                ; PREVIOUS item's number when it runs, hence
                                ; the +1: item N lands on BUY_LIST_ROW + N.

_MAX_COMMANDER           = 0    ; FALSE. Standard JAMESON default commander (the
                                ; Stage 1 handoff target). Flip to 1 for a maxed
                                ; dev commander once flight works.
