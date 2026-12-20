; ===========================================================================
; x16-defs.inc - shared X16 hardware register + boot equates.
;
; Included by the boot bootstrap (x16-boot.asm), the Saturn boot-bank module
; (x16-saturn.asm), and - going forward - every VERA-touching HAL module (the
; frame loop, dashboard, drawing primitives). Equates are file-scoped, so each
; including object gets its own copy; nothing here is exported or linked.
; ===========================================================================

; --- Bank select register ---
RAM_BANK = $00                     ; HiRAM bank ($A000-$BFFF window) select

; --- VERA registers ($9F20-$9F3F) ---
VERA_ADDR_L = $9F20
VERA_ADDR_M = $9F21
VERA_ADDR_H = $9F22
VERA_DATA0  = $9F23
VERA_DATA1  = $9F24
VERA_CTRL   = $9F25
VERA_IEN    = $9F26
VERA_ISR    = $9F27
VERA_SCANLINE = $9F28      ; read: current scanline 7:0 (bit 8 = IEN bit 6;
                           ;   0-479 visible, counts on, $1FF for 512-524)
VERA_IRQLINE_L = $9F28     ; write: IRQ line bits 7:0 (bit 8 rides IEN bit 7)
VERA_DC_VIDEO  = $9F29
VERA_AUDIO_CTRL = $9F3B    ; PCM: write bit 7 FIFO reset, bit 5 16-bit, bit 4
                           ;   stereo, bits 0-3 volume; read bit 7 FIFO full
VERA_AUDIO_RATE = $9F3C    ; PCM sample rate = n * 48828.125 / 128 Hz
VERA_AUDIO_DATA = $9F3D    ; the 4 KB PCM FIFO
VERA_DC_HSCALE = $9F2A
VERA_DC_VSCALE = $9F2B
VERA_DC_BORDER = $9F2C     ; (DCSEL=0) the border colour, a palette INDEX
VERA_DC_HSTART = $9F29     ; (DCSEL=1) active area start, x in units of 4 px
VERA_DC_VSTART = $9F2B     ; (DCSEL=1) active area start, y in units of 2 lines
                           ;   - the composer origin: raising them shifts the
                           ;   WHOLE picture (layers, sprites) right / down
VERA_L0_CONFIG    = $9F2D
VERA_L0_MAPBASE   = $9F2E
VERA_L0_TILEBASE  = $9F2F
VERA_L0_HSCROLL_L = $9F30
VERA_L0_HSCROLL_H = $9F31
VERA_L0_VSCROLL_L = $9F32
VERA_L0_VSCROLL_H = $9F33

; --- VERA ADDR_H control nibbles (address-increment field + bit 16) ---
ADDRH_INC1 = %00010000             ; increment +1, bit 16 = 0
ADDRH_INC0 = %00000000             ; increment 0 (RMW the same byte), bit 16 = 0
ADDRH_INC4 = %00110000             ; increment +4, bit 16 = 0 (FX cache-write fill)
FXA_ROWSTEP = %11010000            ; increment +160 (index 13): one bitmap row
ADDRH_INC8 = %01000000             ; increment +8, bit 16 = 0 (sprite-attr stride)
ADDRH_INC160  = %11010000          ; increment +160 (index 13: the 320px 4bpp
                                   ;   row stride) - vertical walks, bit 16 = 0
ADDRH_DEC160  = %11011000          ; decrement 160 (bit 3 = DECR), bit 16 = 0
ADDRH_PAL  = %00010001             ; increment +1, bit 16 = 1 (palette at $1FA00)

; --- VERA FX registers (DCSEL-banked, share $9F29-$9F2C). VERA_CTRL bits 6:1 =
;     DCSEL select which bank is visible there; the FX-clear uses DCSEL 6 (the
;     32-bit cache = fill value) then DCSEL 2 (FX_CTRL bit 6 = cache-write). ---
VERA_FX_CTRL    = $9F29             ; DCSEL=2
VERA_FX_CACHE_L = $9F29             ; DCSEL=6
VERA_FX_CACHE_M = $9F2A
VERA_FX_CACHE_H = $9F2B
VERA_FX_CACHE_U = $9F2C
CTRL_DCSEL0 = $00                  ; VERA_CTRL: DCSEL=0 (DC_VIDEO / HSCALE / VSCALE)
CTRL_DCSEL1 = $02                  ; VERA_CTRL: DCSEL=1 (DC_HSTART / HSTOP / VSTART / VSTOP)
CTRL_DCSEL2 = $04                  ; VERA_CTRL: DCSEL=2 (FX_CTRL / FX_MULT)
CTRL_DCSEL3 = $06                  ; VERA_CTRL: DCSEL=3 (FX_X_INCR - line slope)
CTRL_DCSEL6 = $0C                  ; VERA_CTRL: DCSEL=6 (FX cache)

; --- VERA FX line helper + multiplier registers (DCSEL-banked) ---
VERA_FX_XINC_L   = $9F29           ; DCSEL=3, write only: slope fraction -2..-9
VERA_FX_XINC_H   = $9F2A           ; DCSEL=3, write only: 32x | int 5:0 | -1;
                                   ;   writing recentres the subpixel accum
VERA_FX_MULT     = $9F2C           ; DCSEL=2, write only: bit4 = Multiplier En.
VERA_FX_ACCUM_RST = $9F29          ; DCSEL=6, READ: zeroes the FX accumulator

; --- Boot bank: the boot-only Saturn splash (code + data) loads here and the
;     bank is repurposed for game data after boot.
BOOT_BANK = 5

; The tokens bank: QQ18 / SNE / ACT / TKN1 from $A000 at their Master
; addresses, then RUPLA / RUGAL / RUTOK wherever the token text ends - the
; game code takes all of them from the data link (out/bdata_addr.inc), so the
; token tables may grow. They land inside the HiRAM window as linked, so token
; reads need NO operand patching, only this bank mapped. Loaded from
; TOKENS.BIN at boot; the DETOK / DTEN / ex bank wraps (x16-bank.asm) force it
; around every token read and restore the caller's bank after. SNE and ACT,
; the sine and arctan tables, are read from a copy in the low block
; (x16-draw's sne_tab and act_tab): a planet is drawn from them every frame,
; and what the flight loop uses every pass is in low RAM.
TOKEN_BANK = 2

; The diskio bank: the OSCLI command interpreter (FILEIO.BIN, x16-diskio.asm)
; - the Compact's disc IO builds OSCLI strings and the interpreter does the
; KERNAL/CMDR-DOS equivalent. Banked, as low RAM is kept for code that cannot
; be.
BANK_DISKIO = 6

; --- Boot-only ZP scratch ($02-$07). Used PRE-BEGIN only, so it overlaps the
;     KERNAL API registers r0-r2: no KERNAL call is live while these hold values
;     (SEI covers the splash replay, and they are set fresh after the LOAD), and
;     the BBC ZP that owns these addresses after BEGIN is (re)initialised by the
;     game's own ZERO / ZINF / RES2 chain.
sp   = $02                         ; record pointer (walks the plot records)
cnt  = $04                         ; records remaining
pace = $06                         ; plots left in this vblank
tmp  = $07

; --- A call that is made only while it has work (the Trumbles' mover, at
;     trumb_jsr in x16-draw's mloop_seam): its opcode is one of these two.
OP_JSR = $20                       ; JSR: the call is made
OP_BIT = $2C                       ; BIT with an absolute operand: the three
                                   ;   bytes read the operand's address and
                                   ;   the code moves on, in four cycles
OP_AND_IMM = $29                   ; AND with an immediate, and with a zero-page
OP_AND_ZP  = $25                   ;   operand: the remnant of the Supernova
                                   ;   makes the sun's AND CNT the first
                                   ;   (rem_arm, x16-missions)
OP_JMP = $4C                       ; JMP with an absolute operand: the remnant
                                   ;   of the Supernova points a BIT at its own
                                   ;   routine with this (rem_arm, x16-missions)
OP_BRA = $80                       ; BRA, and the two branches that the remnant
OP_BNE = $D0                       ;   of the Supernova makes one, so they are
OP_BMI = $30                       ;   always taken: the escape pod's BNE and
                                   ;   the spawner's BMI (rem_arm)

; --- A bank bracket that is entered only while it has work (the Trumbles'
;     slide in the hyperspace tunnel, at trumb_tay in x16-trumbles): its
;     first opcode is one of these two.
OP_TAY = $A8                       ; TAY: the bracket's own first instruction,
                                   ;   so the bracket runs
OP_RTS = $60                       ; RTS: the caller has its return at once,
                                   ;   with its bank still mapped

; --- view geometry (256 centred in 320; NAMED for the later 320 widening) ---
BUF_STRIDE   = 160                 ; bytes/row (320 px, 4bpp)
VIEW_X_BYTE  = 16                  ; left byte column ((320-256)/2 px / 2): the
                                   ;   primitives' per-view byte bias for the
                                   ;   256-wide screens (view_xbyte, which is 0
                                   ;   on the 320-wide space view)
VIEW_W_BYTES = 128                 ; 256 px / 2
VIEW_R_BYTE  = VIEW_X_BYTE + VIEW_W_BYTES - 1   ; right byte column
VIEW_SHIP    = 13                  ; BBC view type 13 = a ROTATING SHIP fills
                                   ;   the window: TITLE, DEATH and BRIEF. The
                                   ;   first two keep the black void; the
                                   ;   briefing opts back in (brief_comms_x16)
VIEW_ROWS    = 184                 ; rows 0-183 (the 8px clip)
VIEW_YC      = 92                  ; the projection centre = YCENTRE in the
                                   ;   seed (the one-constant view-height
                                   ;   adaptation: 92 = half of 184, the
                                   ;   view symmetric again - keep in step)
