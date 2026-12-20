; X16 HAL input module.
;
; Replaces BBC Elite's FILLKL (keyboard matrix scan via 6522 VIA) with a
; modern X16 implementation:
;
;   - We install a custom scancode handler at $032E/$032F. KERNAL's IRQ
;     handler calls it on every key press AND release. The handler
;     maintains a 16-byte "held-state bitmap" indexed by X16 keynum.
;
;   - fillkl_x16, which is the game's FILLKL, reads the bitmap through
;     the key tables and writes BBC's standard outputs: KY17..KY32
;     flight-key flags ($FF = held) and KL = the BBC internal key number
;     of the held key that comes last in KEYMAP. RDKEY's downstream
;     TRTB% translation works on it as it does on the BBC.
;
;   - This gives BBC the chord/multi-key state it needs (flight: roll +
;     pitch + fire simultaneously) while preserving the contract that
;     RDKEY / TRTB% / BBC menu code rely on.
;
; Why FILLKL not RDKEY: FILLKL is what does the work; RDKEY just wraps
; it with save-Y, TRTB% lookup, and a KL write. Hooking at FILLKL means
; we don't disturb BBC's translation logic, the BCD-only RDKEY-1 entry
; point, or anything else BBC builds on top of FILLKL.

GETIN = $FFE4
KEYNUM_VEC = $032E                     ; KERNAL custom scancode handler vector
.include "build_opts.inc"              ; DEBUG: Ctrl-T's FPS readout toggle is
                                       ;   assembled only in a debug build
.if DEBUG
KN_T       = $15                       ; the T key's keynum: Ctrl-T toggles the
                                       ;   FPS readout (keynum_handler)
.endif

; --- BBC ZP slot bindings ---
; KL + every KY slot is imported from its actual zp address. Three
; (KY17/KY14/KY18) live in bbczp-reloc.asm at $E7-$E9; the rest sit at
; BBC-natural addresses in elite-source.asm. KEYMAP below references slots by
; label so the linker resolves them transparently.
.importzp KL
.importzp KY17, KY14, KY15, KY20, KY7, KY5, KY18
.importzp KY6, KY19, KY12, KY2, KY16, KY3, KY4, KY1, KY13
.importzp KY_Y                     ; the cloaking device's key slot (x16-bbczp-reloc)
.import auto                       ; the docking computer engaged: the lock
.importzp QQ22                     ; the hyperspace countdown (+1 = the
                                   ;   on-screen digit, 0 = none): the lock

.export rdkey_drain
.export fillkl_x16
.export keynum_handler
.export keynum_install
.export held_bitmap
.import sight_col_cycle            ; x16-dash: reticle colour step + apply
.import ssc_mode                   ; x16-dash: the Stellar Compass's toggle
.import scan_zoom                  ; x16-dash: the scanner's range, 1x / 2x
.import EQ2                        ; x16-missions: the new equipment (bit 2 =
                                   ;   the compass aboard)
.if DEBUG
.import telem_on                   ; x16-irq: the FPS readout switch (Ctrl-T)
.endif
.export dks4mc_x16

; BBC-name alias, so the game's calls to FILLKL come here. BBC RDKEY is KEPT
; and wraps FILLKL (JSR FILLKL + TRTB% + KL).
.export FILLKL
FILLKL = fillkl_x16

.segment "BSS"
ky_keep:    .res 1                 ; the keylock's spared slot (zp lo byte)

; Held-state bitmap: 128 keynums / 8 bits per byte = 16 bytes.
; Bit set = key is currently held down.
;   held_bitmap[X16_keynum / 8]  has bit  (X16_keynum & 7)  set
held_bitmap:    .res 16

key_snap:   .res 16                ; The keyboard scan's copy of held_bitmap,
                                   ; which it takes at the start of each scan

key_any:    .res 1                 ; Every byte of that copy ORed together, so
                                   ; it is non-zero when any key is held

sight_key_prev: .res 1                 ; sight_key_tick edge latch (zeroed by
                                       ;   keynum_install)
ssc_key_prev:   .res 1                 ; ssc_key_tick's, the same
scanz_key_prev: .res 1                 ; scanz_key_tick's, the same

; Scratch used by keynum_handler to BIT-test the release flag without
; trashing more registers.
keynum_scratch: .res 1

.segment "RODATA"

; ----------------------------------------------------------------------
; Bit mask table: bit_mask[N] = 1 << N for N = 0..7. Used by
; keynum_handler for indexing into held_bitmap by the low 3 bits of
; the keynum.
; ----------------------------------------------------------------------
bit_mask:
        .byte $01, $02, $04, $08, $10, $20, $40, $80

; ******************************************************************************
;
;       Name: KEY
;       Type: Macro
;   Category: Keyboard
;    Summary: Emit one key's entry in one of the six key tables
;
; ------------------------------------------------------------------------------
;
; The KEYMAP macro lists every key the game reads, one KEY line for each, and
; the key tables are six expansions of KEYMAP, one for each value of col. Each
; expansion emits one byte for each key that belongs in its table.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   col                 The table being built:
;
;                         * 0 = km_byte, the key's byte in the held keys
;
;                         * 1 = km_mask, the key's bit in that byte
;
;                         * 2 = km_bbc, the key's BBC internal key number
;
;                         * 3 = ky_byte, as km_byte, for the flight keys
;
;                         * 4 = ky_mask, as km_mask, for the flight keys
;
;                         * 5 = ky_addr, the zero-page address of the flight
;                               key's flag in the key logger
;
;   kn                  The key's X16 keynum, from 0 to 127
;
;   bbc                 The key's BBC internal key number, which FILLKL returns
;                       and TRTB% translates
;
;   slot                For a flight key, the key's flag in the key logger
;
; ******************************************************************************

.macro KEY col, kn, bbc, slot

  .if col = 0

        .byte   kn >> 3

  .elseif col = 1

        .byte   1 << (kn & 7)

  .elseif col = 2

        .byte   bbc

  .else

    .ifnblank slot

      .if col = 3

        .byte   kn >> 3

      .elseif col = 4

        .byte   1 << (kn & 7)

      .else

        .byte   <slot

      .endif

    .endif

  .endif

.endmacro

; ******************************************************************************
;
;       Name: KEYMAP
;       Type: Macro
;   Category: Keyboard
;    Summary: Every key the game reads, in the order of the keyboard scan
;
; ------------------------------------------------------------------------------
;
; The keys are in the order in which the scan has always checked them, which is
; the order of the BBC's internal key numbers with RETURN before "[". When more
; than one of them is held, KL is given the one that comes last in this list.
;
; A line with three values is a flight key, and the third value is the key's
; flag in the key logger.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   col                 The table being built, which is passed on to KEY
;
; ******************************************************************************

.macro KEYMAP col

        KEY col, $11, $10          ; Q
        KEY col, $04, $11          ; 3
        KEY col, $05, $12          ; 4
        KEY col, $06, $13          ; 5
        KEY col, $73, $14          ; F4
        KEY col, $09, $15          ; 8
        KEY col, $76, $16          ; F7
        KEY col, $0C, $17          ; "-", for typing a name
        KEY col, $4F, $19          ; Left arrow, which moves the chart
                                   ; crosshairs (TRTB% gives $8C)
        KEY col, $79, $20          ; F10, which is the BBC's red key f0: launch
                                   ; when docked, and the front view in flight
                                   ; (TRTB% gives $80)
        KEY col, $12, $21          ; W, for typing a name
        KEY col, $13, $22, KY17    ; E, the E.C.M.
        KEY col, $15, $23, KY14    ; T, which targets a missile
        KEY col, $08, $24          ; 7
        KEY col, $18, $25          ; I
        KEY col, $0A, $26          ; 9
        KEY col, $0B, $27          ; 0
        KEY col, $54, $29          ; Down arrow, which moves the chart
                                   ; crosshairs (TRTB% gives $8E)
        KEY col, $02, $30          ; 1
        KEY col, $03, $31          ; 2
        KEY col, $21, $32          ; D
        KEY col, $14, $33          ; R
        KEY col, $07, $34          ; 6
        KEY col, $17, $35, KY15    ; U, which unarms a missile
        KEY col, $19, $36          ; O
        KEY col, $1A, $37, KY20    ; P, which disengages the docking computer
        KEY col, $53, $39          ; Up arrow, which moves the chart crosshairs
                                   ; (TRTB% gives $8F)
        KEY col, $1F, $41, KY7     ; A, which fires the lasers
        KEY col, $2F, $42, KY5     ; X, which pulls the nose up
        KEY col, $22, $43          ; F
        KEY col, $16, $44, KY_Y    ; Y, the cloaking device
        KEY col, $25, $45, KY18    ; J, the in-system jump
        KEY col, $26, $46          ; K
        KEY col, $2B, $49          ; RETURN
        KEY col, $1B, $47          ; "[", which sits to the right of P as the
                                   ; BBC's "@" key does, and opens the disc
                                   ; access menu as that key does (TRTB% gives
                                   ; "@")
        KEY col, $20, $51, KY6     ; S, which pushes the nose down
        KEY col, $30, $52, KY19    ; C, the docking computer
        KEY col, $23, $53          ; G
        KEY col, $24, $54          ; H
        KEY col, $33, $55          ; N
        KEY col, $27, $56          ; L
        KEY col, $0F, $59          ; BACKSPACE, which deletes a character (TRTB%
                                   ; gives $7F)
        KEY col, $4C, $59          ; DELETE, which does the same, and resumes
                                   ; the game from a pause
        KEY col, $51, $69          ; END, which is the BBC's COPY key: it pauses
                                   ; the game (TRTB% gives $8B)
        KEY col, $10, $60, KY12    ; TAB, the energy bomb
        KEY col, $2E, $61          ; Z
        KEY col, $3D, $62, KY2     ; SPACE, which speeds up
        KEY col, $31, $63          ; V
        KEY col, $32, $64          ; B
        KEY col, $34, $65, KY16    ; M, which fires a missile
        KEY col, $35, $66, KY3     ; ",", which rolls to the left
        KEY col, $36, $67, KY4     ; ".", which rolls to the right
        KEY col, $37, $68, KY1     ; "/", which slows down
        KEY col, $6E, $70, KY13    ; ESCAPE, the escape pod
        KEY col, $70, $71          ; F1
        KEY col, $71, $72          ; F2
        KEY col, $72, $73          ; F3
        KEY col, $74, $74          ; F5
        KEY col, $75, $75          ; F6
        KEY col, $77, $76          ; F8
        KEY col, $78, $77          ; F9
        KEY col, $59, $79          ; Right arrow, which moves the chart
                                   ; crosshairs (TRTB% gives $8D)

.endmacro

; ******************************************************************************
;
;       Name: The key tables
;       Type: Variable
;   Category: Keyboard
;    Summary: The keys the game reads, as six tables for the keyboard scan
;
; ------------------------------------------------------------------------------
;
; The three km tables have one entry for every key in KEYMAP, and the scan uses
; them to find the key for KL. The three ky tables have one entry for every
; flight key, and the scan uses them to set the key logger.
;
; A key with keynum kn is held when bit (kn AND 7) of byte (kn DIV 8) of the
; held keys is set, so a key's byte and its bit mask are all the scan needs to
; test it.
;
; ******************************************************************************

km_byte:

        KEYMAP  0                  ; The byte of the held keys that holds each
                                   ; key

km_mask:

        KEYMAP  1                  ; The mask for each key's bit in that byte

km_bbc:

        KEYMAP  2                  ; The BBC internal key number of each key

ky_byte:

        KEYMAP  3                  ; The byte of the held keys that holds each
                                   ; flight key

ky_mask:

        KEYMAP  4                  ; The mask for each flight key's bit in that
                                   ; byte

ky_addr:

        KEYMAP  5                  ; The zero-page address of each flight key's
                                   ; flag in the key logger

KM_COUNT = km_mask - km_byte       ; The number of keys in the km tables

KY_COUNT = ky_mask - ky_byte       ; The number of flight keys in the ky tables

.segment "CODE"

.pushseg
.segment "BOOT"                    ; boot-only: run once from boot_bank_run
                                   ;   (x16-boot) with BOOT_BANK mapped
; ******************************************************************************
;
;       Name: keynum_install
;       Type: Subroutine
;
; Install our keynum_handler in the KERNAL custom scancode vector at
; $032E/$032F. After this, KERNAL's keyboard IRQ handler calls our
; routine on every press AND release event, with A = keynum (bit 7
; clear = press, bit 7 set = release).
;
; Call once at boot. After installation, the held_bitmap will start
; tracking key state in real time as long as IRQs are enabled.
;
; Clobbers A.
;
; ******************************************************************************
keynum_install:
        php
        sei
        ldx     #15                    ; zero the 16-byte held_bitmap so a stale
@z:     stz     held_bitmap,x          ; BSS byte never reads as a held key
        dex
        bpl     @z
        stz     sight_key_prev         ; and the reticle-key edge latch
        stz     ssc_key_prev           ;   and the star compass key's
        stz     scanz_key_prev         ;   and the scanner range key's
        lda     #<keynum_handler
        sta     KEYNUM_VEC
        lda     #>keynum_handler
        sta     KEYNUM_VEC+1
        plp
        rts
.popseg


; ******************************************************************************
;
;       Name: keynum_handler
;       Type: Subroutine
;
; Called from KERNAL's keyboard IRQ on every press / release event.
;
; On entry:
;   A = keynum (bit 7 clear = key down, bit 7 set = key up)
;   I-flag = 1 (we are inside KERNAL's IRQ ISR, IRQs already masked)
;
; Maintains held_bitmap: bit (keynum & 7) of held_bitmap[keynum / 8].
; Sets it on press, clears it on release.
;
; Returns A unchanged so the default KERNAL handler continues to
; process the event (queues PETSCII into KEYD for GETIN consumers).
; This means menus / text entry that use GETIN keep working in parallel.
; EXCEPT Ctrl-T (debug builds only): a T press with either Ctrl held toggles the FPS readout
; (telem_on) and returns A = 0, which the KERNAL's key fetch reads as no
; key - so T, the missile target key, is never recorded held, and no
; PETSCII reaches KEYD.
;
; Clobbers X, Y, keynum_scratch.
;
; ******************************************************************************
keynum_handler:
        sta     keynum_scratch         ; full keynum incl release bit
.if DEBUG
        cmp     #KN_T                  ; T pressed (a release has bit 7 set)
        bne     @map
        lda     held_bitmap + 7        ; with either Ctrl held?
        and     #$04                   ; LCTRL bit
        bne     @telem
        lda     held_bitmap + 8
        and     #$01                   ; RCTRL bit
        beq     @plain
@telem: lda     telem_on               ; Ctrl-T: the FPS readout on / off
        eor     #$80
        sta     telem_on
        lda     #0                     ; A = 0, Z set: the KERNAL drops the key
        rts
@plain: lda     keynum_scratch
.endif
@map:   and     #$7F                   ; mask off release bit
        pha                            ; save raw keynum
        lsr     a
        lsr     a
        lsr     a                      ; A = keynum / 8 = byte index
        tay                            ; Y = byte index
        pla                            ; recover raw keynum
        and     #$07                   ; A = bit position 0..7
        tax
        lda     bit_mask,x             ; A = 1 << bit_position
        bit     keynum_scratch         ; sets N flag from bit 7 (release)
        bmi     @release
        ; --- press ---
        ora     held_bitmap,y
        sta     held_bitmap,y
        lda     keynum_scratch         ; restore A for default-handler chain
        rts
@release:
        eor     #$FF                   ; invert mask
        and     held_bitmap,y          ; clear the bit
        sta     held_bitmap,y
        lda     keynum_scratch         ; restore A
        rts


; ******************************************************************************
;
;       Name: fillkl_x16
;       Type: Subroutine
;   Category: Keyboard
;    Summary: Scan the keyboard, setting the key logger and KL from the keys
;             that are held
;
; ------------------------------------------------------------------------------
;
; This is the port's FILLKL. The original scans the BBC's keyboard matrix
; through the System VIA. Here the keys come from held_bitmap, which the
; KERNAL's keyboard interrupt keeps up to date through keynum_handler.
;
; The scan works in four steps:
;
;   * It copies held_bitmap into key_snap, so that it reads every key in one
;     state for the whole scan, whatever the interrupt does while it runs.
;
;   * It sets the flag of each flight key in the key logger, to $FF if the key
;     is held and to 0 if it is up.
;
;   * It sets KL to the BBC internal key number of the held key that comes last
;     in KEYMAP, or to 0 if none of those keys is held.
;
;   * It applies the keylocks. While the docking computer is engaged, the
;     flight keys that work are E (the E.C.M.) and P (which disengages the
;     computer). During a hyperspace countdown they are E and ESCAPE (the
;     escape pod). The scan clears the flags of all the other flight keys, and
;     it clears KL if the key there is H, which starts a jump.
;
; RDKEY is the scan's one caller, by way of tw_rdkey_x16. On return it restores
; its own Y and translates the key number in X.
;
; RDKEY-1 enters the scan with the D flag set. The scan's arithmetic is AND,
; compare and store, which work the same way with the D flag set or clear.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   A                   The key number in KL
;
;   X                   The key number in KL
;
;   KL                  The BBC internal key number of the held key that comes
;                       last in KEYMAP, or $47 for SHIFT-2, or 0
;
;   C flag              Set when no keylock is on. When one is on, the result of
;                       comparing KL with $54 (so it is set if KL >= $54)
;
;   D flag              Clear
;
; ******************************************************************************

fillkl_x16:

        stz     key_any            ; Set key_any = 0, ready to collect a set bit
                                   ; for every key that is held

        ldx     #15                ; Set X as a counter for the 16 bytes of
                                   ; held_bitmap, working from the last byte to
                                   ; the first

@snap:

        lda     held_bitmap,x      ; Copy byte X of held_bitmap into key_snap,
        sta     key_snap,x         ; which is the copy the rest of the scan
                                   ; reads

        tsb     key_any            ; Set the bits of A in key_any, so that
                                   ; key_any ends up non-zero if any key is held
                                   ; (TSB leaves A and the C flag as they are)

        dex                        ; Decrement the byte counter

        bpl     @snap              ; Loop back until we have copied all 16 bytes

        ldx     #KY_COUNT - 1      ; Set X as a counter for the flight keys in
                                   ; the ky tables, working from the last key to
                                   ; the first

@flag:

        ldy     ky_byte,x          ; Set A to the byte of key_snap that holds
        lda     key_snap,y         ; flight key X

        and     ky_mask,x          ; Extract the key's bit, so A is non-zero if
                                   ; the key is held and 0 if it is up

        beq     @store             ; If the key is up, jump to @store to store A
                                   ; = 0 in its flag

        lda     #$FF               ; The key is held, so set A = $FF to store in
                                   ; its flag

@store:

        ldy     ky_addr,x          ; Store A in the key's flag in the key
        sta     a:$0000,y          ; logger. The flag is in zero page at the
                                   ; address in ky_addr, so we index from
                                   ; address 0 (the a: makes this an absolute
                                   ; address, which is the mode STA has for
                                   ; indexing by Y)

        dex                        ; Decrement the key counter

        bpl     @flag              ; Loop back until we have set the flag of
                                   ; every flight key

        stz     KL                 ; Set KL = 0, which is the result when none
                                   ; of the keys in KEYMAP is held

        lda     key_any            ; If no key at all is held, jump to @locks
        beq     @locks             ; with KL = 0

        ldx     #KM_COUNT - 1      ; Set X as a counter for the keys in the km
                                   ; tables, working from the last key to the
                                   ; first, so that the first held key we find
                                   ; is the last one in KEYMAP

@last:

        ldy     km_byte,x          ; Set A to the byte of key_snap that holds
        lda     key_snap,y         ; key X

        and     km_mask,x          ; Extract the key's bit, and if the key is
        bne     @found             ; held, jump to @found

        dex                        ; Decrement the key counter

        bpl     @last              ; Loop back until we have checked every key

        bra     @locks             ; The keys that are held are all outside
                                   ; KEYMAP, so jump to @locks with KL = 0

@found:

        lda     km_bbc,x           ; Set KL to the BBC internal key number of
        sta     KL                 ; key X

        lda     key_snap           ; If the "2" key is up, jump to @locks (the
        and     #%00001000         ; "2" key is keynum 3, which is bit 3 of byte
        beq     @locks             ; 0)

        lda     key_snap + 5       ; If the left SHIFT key is held, jump to @at
        and     #%00010000         ; (left SHIFT is keynum $2C, which is bit 4
        bne     @at                ; of byte 5)

        lda     key_snap + 7       ; If the right SHIFT key is up, jump to
        and     #%00000010         ; @locks (right SHIFT is keynum $39, which is
        beq     @locks             ; bit 1 of byte 7)

@at:

        lda     #$47               ; SHIFT-2 is "@" on this keyboard, so set KL
        sta     KL                 ; to $47, the BBC internal key number of the
                                   ; "@" key, which opens the disc access menu

@locks:

        sec                        ; Set the C flag, which is the value the scan
                                   ; returns in it when no keylock is on

        lda     auto               ; If the docking computer is engaged, jump to
        bne     @dock              ; @dock

        lda     QQ22+1             ; If there is no hyperspace countdown, jump
        beq     @ticks             ; to @ticks, as no keylock is on

        ldx     #<KY13             ; A countdown is running, and the flight key
                                   ; that stays with E is ESCAPE, so set X to
                                   ; the address of its flag, KY13

        bra     @keep              ; Jump to @keep to apply the lock

@dock:

        ldx     #<KY20             ; The docking computer is engaged, and the
                                   ; flight key that stays with E is P, so set X
                                   ; to the address of its flag, KY20

@keep:

        stx     ky_keep            ; Store the address of that flag in ky_keep

        ldx     #KY_COUNT - 1      ; Set X as a counter for the flight keys in
                                   ; the ky tables once again

@lock:

        ldy     ky_addr,x          ; Set Y to the address of flight key X's flag

        cpy     #<KY17             ; If this is KY17, the flag for E, jump to
        beq     @next              ; @next to move on to the next key

        cpy     ky_keep            ; If this is the flag whose address is in
        beq     @next              ; ky_keep, jump to @next to move on to the
                                   ; next key

        lda     #0                 ; Clear the key's flag, which locks the key
        sta     a:$0000,y

@next:

        dex                        ; Decrement the key counter

        bpl     @lock              ; Loop back until we have been through every
                                   ; flight key

        lda     KL                 ; If KL is anything other than $54, the BBC
        cmp     #$54               ; internal key number of H, jump to @ticks
        bne     @ticks

        stz     KL                 ; H is held, and H starts a hyperspace jump,
                                   ; so set KL = 0 to lock it

@ticks:

        jsr     sight_key_tick     ; Check L, which steps the colour of the
                                   ; laser sights

        jsr     ssc_key_tick       ; Check N, which switches the stellar compass
                                   ; between the planet and the sun

        jsr     scanz_key_tick     ; Check R, which switches the range of the
                                   ; scanner

        lda     KL                 ; Set A and X to the key number in KL
        tax

        cld                        ; Clear the D flag, so that the game runs in
                                   ; binary mode from here on, whichever entry
                                   ; to RDKEY was used

        rts                        ; Return from the subroutine


; ******************************************************************************
;
;       Name: sight_key_tick
;       Type: Subroutine (internal, called from fillkl_x16)
;
; Cycle the laser-sight reticle colour (its own palette entry - see
; sight_col_cycle in x16-dash) on each PRESS of SIGHT_KEY. Edge-detected
; against held_bitmap so holding the key steps once, not per frame.
;
; ******************************************************************************
SIGHT_KEY = $27                        ; X16 keynum 'L' ("laser sight") - a
                                       ;   KL-only keymap row, no BBC flight
                                       ;   action; change to taste

sight_key_tick:
        lda     held_bitmap + (SIGHT_KEY >> 3)
        and     #(1 << (SIGHT_KEY & 7))
        bne     @held
        stz     sight_key_prev         ; released: re-arm the edge
        rts
@held:  lda     sight_key_prev         ; rising edge only
        bne     @out
        inc     sight_key_prev
        jmp     sight_col_cycle        ; x16-dash: step + write the entry
@out:   rts

; ******************************************************************************
;
;       Name: ssc_key_tick
;       Type: Subroutine
;
; The Stellar Compass's toggle: on each PRESS of SSC_KEY, while the device is
; aboard (EQ2 bit 2), flip ssc_mode (x16-dash) between the planet and the sun.
; Edge-detected as the reticle key is. Without the device the key is nothing.
;
; ******************************************************************************
SSC_KEY = $33                          ; X16 keynum 'N' ("navigation"); a
                                       ;   KL-only keymap row, no BBC flight
                                       ;   action

ssc_key_tick:
        lda     held_bitmap + (SSC_KEY >> 3)
        and     #(1 << (SSC_KEY & 7))
        bne     @held
        stz     ssc_key_prev           ; released: re-arm the edge
        rts
@held:  lda     ssc_key_prev           ; rising edge only
        bne     @out
        inc     ssc_key_prev
        lda     EQ2                    ; the device aboard?
        and     #%00000100
        beq     @out
        lda     ssc_mode               ; the needle: planet <-> sun
        eor     #$FF
        sta     ssc_mode
@out:   rts


; ******************************************************************************
;
;       Name: scanz_key_tick
;       Type: Subroutine
;
; The scanner's range toggle: on each PRESS of SCANZ_KEY flip scan_zoom
; (x16-dash) between 1x and 2x. SCAN reads it per blip (the projection
; doubles, pinned at the dish's edge, so a close fight spreads over the whole
; dish and nothing in range is lost), scanner_live (x16-draw) shows the "--
; ELITE --" label under the dish while it is up, and BAY drops it back to 1x.
; Edge-detected as the reticle key is.
;
; ******************************************************************************
SCANZ_KEY = $14                        ; X16 keynum 'R' ("range"); a KL-only
                                       ;   keymap row, no BBC flight action

scanz_key_tick:
        lda     held_bitmap + (SCANZ_KEY >> 3)
        and     #(1 << (SCANZ_KEY & 7))
        bne     @held
        stz     scanz_key_prev         ; released: re-arm the edge
        rts
@held:  lda     scanz_key_prev         ; rising edge only
        bne     @out
        inc     scanz_key_prev
        lda     scan_zoom              ; the range: 1x <-> 2x
        eor     #1
        sta     scan_zoom
@out:   rts


; ******************************************************************************
;
;       Name: rdkey_drain
;       Type: Subroutine
;
; Drain any queued chars in KERNAL's KEYD buffer (via GETIN). Useful at
; boot to consume the autotyped RUN<CR> from x16emu's -run flag, so
; downstream BBC menus don't pick up that buffered CR as a real
; keystroke. Not called by anything yet; provided for the integration
; phase.
;
; ******************************************************************************
rdkey_drain:
@loop:
        jsr     GETIN
        bne     @loop
        rts


; ******************************************************************************
;
;       Name: dks4mc_x16
;       Type: Subroutine
;
; HAL replacement for BBC's DKS4mc ("is this specific key held?", the
; Master Compact variant of DKS5). Both routines poke the 6522 System
; VIA registers at SHEILA $FE40 / $FE43 / $FE4F to scan a single key
; by internal BBC keynum. None of those registers exist on X16, so the
; original returns garbage. This shim reads our held_bitmap instead.
; The Compact and SNG47 builds use different names but the contract
; is identical; this shim covers the routine our _VARIANT=2 build
; actually emits.
;
; The callers in the codebase: TJ1 (cursor-key handler in TT17) passes
; A=$00 (BBC SHIFT) for the 4x chart-cursor speedup, RETURN (via the
; catalogue pager in chpr_plot_x16) passes A=$49 (BBC RETURN), and the
; CTRLmc entry head passes A=$01 (BBC CTRL) - the gate hyp/ee5 test for
; the GALACTIC hyperdrive (CTRL-H -> Ghy) and the countdown abort. Those
; three keynums are dispatched; any other returns "not pressed" since no
; caller needs it. Extend the dispatch if a future caller asks.
;
; Pre/post-condition contract matches BBC DKS5:
;   A on entry  = BBC internal keynum to check
;   A on exit   = input A with bit 7 set if the key is held, unchanged
;                 if not
;   X on exit   = same as A
;
; DKS4mc's BBC body is replaced by `jmp dks4mc_x16`, so every caller - and the
; stacked SHIFT / RETURN / CTRLmc entry heads that fall into DKS4mc - reaches
; this shim.
;
; X16 keynum math:
;   LSHIFT keynum = $2C -> byte 5 of held_bitmap, bit 4, mask $10
;   RSHIFT keynum = $39 -> byte 7 of held_bitmap, bit 1, mask $02
;   ENTER  keynum = $2B -> byte 5 of held_bitmap, bit 3, mask $08
;   LCTRL  keynum = $3A -> byte 7 of held_bitmap, bit 2, mask $04
;   RCTRL  keynum = $40 -> byte 8 of held_bitmap, bit 0, mask $01
;
; Contract bonus for CTRL: the BBC promises %10000001 (129) held / 1 not
; held - input $01 with bit 7 ORed in lands on exactly those values.
;
; ******************************************************************************
dks4mc_x16:
        pha                            ; save input A (BBC contract: return
                                       ; A unchanged if not pressed)
        cmp     #$00                   ; SHIFT keynum?
        beq     @shift
        cmp     #$01                   ; BBC CTRL keynum (the CTRLmc head:
        beq     @ctrl                  ;   hyp's galactic-hyperdrive gate)
        cmp     #$49                   ; BBC RETURN keynum (the catalogue
        bne     @restore               ;   pager's wait loop; other keynums
        lda     held_bitmap + 5        ;   always return "not held")
        and     #$08                   ; X16 ENTER bit
        bne     @held
        bra     @restore
@ctrl:
        lda     held_bitmap + 7
        and     #$04                   ; LCTRL bit
        bne     @held
        lda     held_bitmap + 8
        and     #$01                   ; RCTRL bit
        bne     @held
        bra     @restore
@shift:
        lda     held_bitmap + 5
        and     #$10                   ; LSHIFT bit
        bne     @held
        lda     held_bitmap + 7
        and     #$02                   ; RSHIFT bit
        beq     @restore
@held:
        pla                            ; recover input A
        ora     #$80                   ; set bit 7 = key held
        tax
        rts
@restore:
        pla                            ; recover input A unchanged
        tax
        rts
