; ******************************************************************************
;
; COMMANDER X16 ELITE: BOOT
;
; x16-boot.asm
;
; ------------------------------------------------------------------------------
;
; The BBC Master version boots through a loader (elite-loader.asm in the
; original source) that relocates the game, sets up the screen and runs the copy
; protection. On the X16 the program file starts here instead, at start, which
; is reached by a one-line BASIC program at the front of the file.
;
; The boot does four things:
;
;   * It sets up VERA for the game's bitmap (vera_init)
;
;   * It loads the game's banks and its VRAM assets, either all at once from the
;     package file ELITE-0X10.DAT, or file by file on a development disk that
;     doesn't have it
;
;   * It runs the splash and every routine that sets something up once, from the
;     boot bank (boot_bank_run)
;
;   * It maps the resting bank and jumps to BEGIN, the game's own start
;
; The setup routines live in the BOOT segment of their own modules, which is
; assembled into the boot bank along with the splash, so none of them costs any
; main memory. Only the code that loads the banks, or maps them, is in main
; memory, as it can't run from a bank that it is loading or mapping away.
;
; ******************************************************************************

.include "x16-defs.inc"
.include "x16-mem.inc"

SETNAM = $FFBD                     ; KERNAL SETNAM: set the name of the file to
                                   ; load
SETLFS = $FFBA                     ; KERNAL SETLFS: set the file number, the
                                   ; device and the secondary address
LOAD   = $FFD5                     ; KERNAL LOAD: load the file
MOUSE_CONFIG = $FF68               ; KERNAL mouse_config, which disables the
                                   ; mouse when called with A = 0

.import BEGIN                      ; The game's own start, which the boot jumps
                                   ; to when it has finished
.import saturn_splash              ; x16-saturn: the splash, in the boot bank
.import boot_load_tab              ; x16-saturn: the table of files that
                                   ; boot_loads loads, in the boot bank
.import __BOOTCOPY_LOAD__, __BOOTCOPY_RUN__, __BOOTCOPY_SIZE__
                                   ; The linker's addresses of the package's
                                   ; VRAM copier, which is assembled into the
                                   ; boot bank and run in main memory
.import __BOOTBSS_RUN__, __BOOTBSS_SIZE__
                                   ; The linker's address and size of the boot
                                   ; workspace, which lies over the boot code
                                   ; after start and holds the XX3 heap and the
                                   ; drawing code's scratch variables
.import irq_install               ; x16-irq: install our interrupt handler
.import irq_single_source          ; x16-irq: disable the VIAs' interrupts, so
                                   ; VERA is the only source
.import text_init                  ; x16-text: set up the text layer
.import sprite_init                ; x16-draw: silence the sound and set up the
                                   ; cursor and the viewport's frame
.import dash_init                  ; x16-dash: the dashboard's flags, with the
                                   ; blips hidden
.import bank_init                  ; x16-bank: empty the bank stack
.import las_armed, las_draw        ; x16-draw: the flags that put off drawing
                                   ; the laser until the ships are drawn
.import hypsnd_init                ; x16-hypsnd: the hyperspace sound's flag
.import zsm_boot_init              ; x16-zsm: set up ZSMKit, the music player,
                                   ; and the music's slot
.import view_init                  ; x16-draw: the view's X bias, the line
                                   ; drawing's variables and its tables in the
                                   ; low block
.import keynum_install             ; x16-input: install the key handler on the
                                   ; KEYNUM vector at $032E
.import rdkey_drain                ; x16-input: empty the KERNAL's keyboard
                                   ; buffer
.import held_bitmap                ; x16-input: the 16-byte bitmap of the keys
                                   ; that are held down
.importzp DL                       ; The vertical sync flag, which the interrupt
                                   ; handler sets at each vertical blank

; ******************************************************************************
;
;       Name: BASIC stub
;       Type: Variable
;   Category: Loader
;    Summary: The program file's load address and the BASIC line that runs it
;
; ------------------------------------------------------------------------------
;
; The file loads at $0801, where BASIC programs start, and the first bytes are
; the one-line program 10 SYS 2061, so RUN calls start at $080D, the first byte
; after it.
;
; ******************************************************************************

.export __LOADADDR__: absolute = 1
.segment "LOADADDR"

        .word   $0801              ; The load address, which the KERNAL reads
                                   ; from the first two bytes of the file

.segment "EXEHDR"

        .word   end_of_basic       ; The address of the next line of BASIC,
                                   ; where the program ends

        .word   10                 ; The line number, 10

        .byte   $9E                ; The BASIC token for SYS
        .byte   "2061", $00        ; The address to call, 2061 = $080D, and the
                                   ; end of the line

end_of_basic:

        .word   $0000              ; A zero line address, which ends the program

; ******************************************************************************
;
;       Name: start
;       Type: Subroutine
;   Category: Loader
;    Summary: Boot the game: set up VERA, load the banks, run the boot bank's
;             setup and jump to BEGIN
;
; ------------------------------------------------------------------------------
;
; The banks load from the package file if it is there, and file by file if it
; isn't, which is the case on a development disk. Then ZSMKit is set up, as its
; banks are now loaded, and the boot bank is mapped to run the splash and the
; one-off setup.
;
; The boot leaves the blueprints bank mapped, as that is the resting bank: the
; game's own code reads the ship blueprints through XX21 with it mapped, and
; BEGIN reads XX21 straight away. BEGIN zeroes the configuration settings, sets
; up the last saved commander and falls into TT170, which resets the stack, so
; the boot never returns.
;
; The rest of the boot code in main memory, from vera_init to the end of this
; module, has finished by the time boot_bank_run returns. The linker places the
; boot workspace, BOOTBSS, over it, and boot_bank_run zeroes the workspace as
; its last step. start itself is still running then, so the workspace begins
; after it (see the checks at the end of this module).
;
; ******************************************************************************

.segment "CODE"
.export start

start:

        jsr     vera_init          ; Set up VERA for the game's 320x240 bitmap

        jsr     load_pkg_dat       ; Load the package file into the banks, and
        bcs     @dev               ; if it isn't there (the C flag is set), jump
                                   ; to @dev to load the files one by one

        jsr     boot_copies        ; Copy the package's VRAM assets from the
        bra     @loaded            ; banks to VRAM, and jump to @loaded

@dev:

        jsr     load_boot_bank     ; Load the boot bank, and then every other
        jsr     boot_loads         ; file in boot_load_tab

@loaded:

        jsr     zsm_boot_init      ; Set up ZSMKit and the music's slot, now
                                   ; that their banks are loaded

        sei                        ; Disable interrupts. The splash waits for
                                   ; each vertical blank by polling VERA itself,
                                   ; and interrupts stay disabled until
                                   ; irq_install enables them at the end of
                                   ; boot_bank_run

        lda     #BOOT_BANK         ; Map the boot bank and call boot_bank_run in
        sta     RAM_BANK           ; it, to show the splash and run the one-off
        jsr     boot_bank_run      ; setup

        lda     #BANK_BLUEPRINTS   ; Map the blueprints bank, which is the
        sta     RAM_BANK           ; resting bank

        jmp     BEGIN              ; Jump to BEGIN to start the game

start_end:

; ******************************************************************************
;
;       Name: boot_bank_run
;       Type: Subroutine
;   Category: Loader
;    Summary: Show the splash and run the setup that is done once, from the
;             boot bank
;
; ------------------------------------------------------------------------------
;
; This runs in the boot bank, so nothing it calls may leave a different bank
; mapped, as the CPU would lose the code it is running. Nothing does: the KERNAL
; routines it calls (screen_set_charset inside text_init, mouse_config, and
; GETIN inside rdkey_drain) and our interrupt handler all put the caller's bank
; back.
;
; Interrupts are disabled when it starts, and the order of the setup matters.
; The KERNAL calls that can enable the VIAs' interrupts, screen_set_charset and
; mouse_config, come first. Then irq_single_source disables the VIAs'
; interrupts, and only then does irq_install enable ours, so the first keyboard
; scan never runs with a VIA interrupt waiting. The key handler is installed
; before that, so the first scan finds it.
;
; Main memory is not zeroed at boot, so several of these routines zero variables
; that would otherwise start with whatever was in memory.
;
; The last step zeroes the boot workspace, BOOTBSS, which lies over the boot
; code in main memory that has finished by then (see start). It holds the XX3
; heap, which was zero when it was part of the program file, so the game starts
; with it as it did. It also holds the scratch variables of the line, clipping
; and sun routines, which are set before they are used. Nothing that runs
; before this uses the workspace, and nor does the interrupt handler, which is
; already running.
;
; The workspace is more than 256 bytes, so the loop zeroes its first 256 bytes
; and its last 256 bytes in the same pass. Between them they cover any size
; from 256 to 512 bytes, and the bytes in the middle are zeroed twice.
;
; ******************************************************************************

.pushseg
.segment "BOOT"

boot_bank_run:

        jsr     saturn_splash      ; Show the splash, which is in this bank

        jsr     text_init          ; Set up the text layer. This calls the
                                   ; KERNAL's screen_set_charset, which copies
                                   ; the font into VRAM at $1F000

        jsr     dash_init          ; Set the dashboard's flags, with the blips
                                   ; hidden

        jsr     sprite_init        ; Silence the sound chip, and set up the
                                   ; chart cursor's sprite (hidden) and the
                                   ; viewport's frame

        jsr     bank_init          ; Empty the bank stack, before any token
                                   ; routine can push to it

        stz     las_armed          ; Zero the flags that put off drawing the
        stz     las_draw           ; laser until the ships have been drawn. If
                                   ; they start non-zero, the first frame of the
                                   ; space view draws a red laser beam from the
                                   ; top-left corner, aimed at the uninitialised
                                   ; point (0, 0)

        jsr     hypsnd_init        ; Zero the hyperspace sound's flag

        jsr     view_init          ; Set the view's X bias and the line
                                   ; drawing's variables, and copy the line
                                   ; tables and the sine and arctan tables from
                                   ; this bank to the low block

        lda     #0                 ; Disable the KERNAL's mouse, so the SMC
        jsr     MOUSE_CONFIG       ; doesn't queue up mouse events for the
                                   ; keyboard scan's ps2data_fetch to read

        jsr     keynum_install     ; Install our key handler on the KEYNUM
                                   ; vector, so the first keyboard scan finds
                                   ; it. It zeroes held_bitmap

        jsr     irq_single_source  ; Disable the VIAs' interrupts, now that the
                                   ; KERNAL calls that enable them are done

        jsr     irq_install        ; Install our interrupt handler and enable
                                   ; interrupts. From here the vertical blank
                                   ; sets DL, which WSCAN waits on, and scans
                                   ; the keyboard

        jsr     clear_keyboard     ; Wait for the keyboard to go quiet and empty
                                   ; its buffers, so a key that is still down
                                   ; from launching the game isn't read as the
                                   ; first key in the game

        ldx     #0                 ; Set X = 0 to count through 256 bytes

@zero:

        stz     __BOOTBSS_RUN__,x  ; Zero the X-th byte of the boot workspace

        stz     BOOTBSS_END-256,x  ; Zero the X-th byte of the last 256 bytes of
                                   ; the boot workspace

        inx                        ; Increment the byte counter

        bne     @zero              ; Loop back until X wraps round to 0, when we
                                   ; have zeroed both stretches of 256 bytes,
                                   ; and with them the whole workspace

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: clear_keyboard
;       Type: Subroutine
;   Category: Keyboard
;    Summary: Wait for the keyboard to go quiet, then empty the keyboard buffer
;             and the held keys
;
; ------------------------------------------------------------------------------
;
; A key that is still held down, or a character still in a buffer, when the game
; starts would be read as the first key in the game. Keys are held in two
; places: the KERNAL's keyboard buffer, which GETIN empties, and held_bitmap in
; x16-input, which RDKEY reads.
;
; The KERNAL decodes the keyboard over the frames after interrupts are enabled,
; so we wait until held_bitmap has been empty for eight frames in a row,
; emptying the KERNAL's buffer each frame, and then zero held_bitmap. A key that
; stays down can't hold up the boot, as we give up after 90 frames, about a
; second and a half. This needs the interrupt handler, which sets DL at each
; vertical blank.
;
; ******************************************************************************

clear_keyboard:

        stz     tmp                ; Set tmp = 0, the number of quiet frames in
                                   ; a row so far

        ldy     #90                ; Set Y = 90, the most frames we wait

@frame:

        stz     DL                 ; Wait for the next vertical blank, which
@w:     lda     DL                 ; sets DL
        beq     @w

        jsr     rdkey_drain        ; Empty the KERNAL's keyboard buffer

        ldx     #15                ; If any of the 16 bytes of held_bitmap is
@chk:   lda     held_bitmap,x      ; non-zero, a key is held down, so jump to
        bne     @busy              ; @busy
        dex
        bpl     @chk

        inc     tmp                ; This frame was quiet, so add it to the run,
        lda     tmp                ; and if that makes eight in a row, jump to
        cmp     #8                 ; @done
        bcs     @done

        bra     @next              ; Jump to @next to wait for another frame

@busy:

        stz     tmp                ; A key is held down, so start the run again

@next:

        dey                        ; Loop back to wait for the next frame, until
        bne     @frame             ; we have waited 90

@done:

        ldx     #15                ; Zero all 16 bytes of held_bitmap
@z:     stz     held_bitmap,x
        dex
        bpl     @z

        rts                        ; Return from the subroutine
.popseg

; ******************************************************************************
;
;       Name: vera_init
;       Type: Subroutine
;   Category: Loader
;    Summary: Set up VERA for the game's 320x240 bitmap on layer 0
;
; ------------------------------------------------------------------------------
;
; Layer 0 is a 320x240 bitmap with four bits per pixel at VRAM $00000, and it is
; the only layer shown. text_init turns on layer 1, the text layer, later in the
; boot.
;
; ******************************************************************************

vera_init:

        stz     VERA_CTRL          ; Select DCSEL 0, for the display registers
                                   ; below

        lda     #$11               ; Set DC_VIDEO to output mode 1, VGA (bits 0
        sta     VERA_DC_VIDEO      ; and 1), with layer 0 shown (bit 4)

        lda     #$40               ; Set both scales to $40, which doubles each
        sta     VERA_DC_HSCALE     ; pixel, so the 640x480 screen shows 320x240
        sta     VERA_DC_VSCALE

        lda     #$06               ; Set layer 0 to bitmap mode (bit 2) with
        sta     VERA_L0_CONFIG     ; four bits per pixel (2 in bits 0 and 1)

        stz     VERA_L0_MAPBASE    ; Zero MAPBASE, which bitmap mode doesn't
        stz     VERA_L0_TILEBASE   ; use, and TILEBASE, which puts the bitmap at
                                   ; VRAM $00000, 320 pixels wide (bit 0 clear)

        stz     VERA_L0_HSCROLL_L  ; Zero the scroll registers. In bitmap mode,
        stz     VERA_L0_HSCROLL_H  ; L0_HSCROLL_H holds the palette offset, so
        stz     VERA_L0_VSCROLL_L  ; this also selects palette window 0
        stz     VERA_L0_VSCROLL_H

        lda     #59                ; Set the border to palette entry 59, the
        sta     VERA_DC_BORDER     ; grey of the viewport's frame. The border
                                   ; only shows when the hyperspace jump shakes
                                   ; the picture down (with DC_VSTART), and
                                   ; entry 0 is the tunnel's animated background
                                   ; there, so this grey makes the gap read as
                                   ; the top of the frame growing with the shake

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: load_pkg_dat
;       Type: Subroutine
;   Category: Loader
;    Summary: Load the package file, ELITE-0X10.DAT, into the banks
;
; ------------------------------------------------------------------------------
;
; The package holds every bank's image in order from bank 1, with the VRAM
; assets after them, and it loads in one KERNAL LOAD at bank 1's $A000: the
; KERNAL moves on to the next bank each time the load reaches $C000. The boot
; bank is among them, at BOOT_BANK.
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   C flag              Clear if the package loaded, set if the KERNAL couldn't
;                       load it, as on a development disk, which doesn't have it
;
; ******************************************************************************

load_pkg_dat:

        lda     #1                 ; Map bank 1, where the package starts
        sta     RAM_BANK

        lda     #datname_end - datname
                                   ; Set the file name to ELITE-0X10.DAT
        ldx     #<datname
        ldy     #>datname
        jsr     SETNAM

        lda     #1                 ; Set the file number to 1, the device to 8,
        ldx     #8                 ; and the secondary address to 0, which loads
        ldy     #0                 ; to the address in X and Y and skips the
        jsr     SETLFS             ; file's two-byte header

        lda     #0                 ; Load the file to $A000 and return from the
        ldx     #$00               ; subroutine using a tail call, with the C
        ldy     #$A0               ; flag set if the KERNAL couldn't load it
        jmp     LOAD

datname:

        .byte   "ELITE-0X10.DAT"   ; The package's file name, in upper case,
                                   ; which the emulator's host file system needs

datname_end:

; ******************************************************************************
;
;       Name: boot_copies
;       Type: Subroutine
;   Category: Loader
;    Summary: Copy the package's VRAM assets from the banks into VRAM
;
; ------------------------------------------------------------------------------
;
; The copier is assembled into the boot bank (the BOOTCOPY segment in
; x16-saturn), but it maps the banks that hold the assets, so it can't run from
; a bank. So we copy it to $0400, which is free during the boot, and run it
; there, which leaves only this short loop in main memory. The copier is less
; than 256 bytes long, so X can count it.
;
; ******************************************************************************

boot_copies:

        lda     #BOOT_BANK         ; Map the boot bank, which holds the copier
        sta     RAM_BANK

        ldx     #0                 ; Copy the copier from the boot bank to its
@b:     lda     __BOOTCOPY_LOAD__,x ; place in main memory
        sta     __BOOTCOPY_RUN__,x
        inx
        cpx     #<__BOOTCOPY_SIZE__
        bne     @b

        jmp     __BOOTCOPY_RUN__   ; Run the copier, which returns from the
                                   ; subroutine for us

; ******************************************************************************
;
;       Name: load_boot_bank
;       Type: Subroutine
;   Category: Loader
;    Summary: Load the boot bank from BOOTBANK.BIN, on a development disk
;
; ------------------------------------------------------------------------------
;
; The secondary address of 0 skips the file's two-byte header, so the body of
; the BOOT segment lands at $A000 in BOOT_BANK. The file is less than 8K, so it
; fits in the one bank. If the load fails, the boot stops at load_error.
;
; ******************************************************************************

load_boot_bank:

        lda     #BOOT_BANK         ; Map the boot bank
        sta     RAM_BANK

        lda     #bootname_end - bootname
                                   ; Set the file name to BOOTBANK.BIN
        ldx     #<bootname
        ldy     #>bootname
        jsr     SETNAM

        lda     #1                 ; Set the file number to 1, the device to 8
        ldx     #8                 ; (the SD card, or the emulator's host file
        ldy     #0                 ; system), and the secondary address to 0, to
        jsr     SETLFS             ; load to the address in X and Y and skip the
                                   ; header

        lda     #0                 ; Load the file (A = 0, as 1 would verify it)
        ldx     #$00               ; to $A000
        ldy     #$A0
        jsr     LOAD

        bcs     @err               ; If the C flag is set, the load failed, so
                                   ; jump to load_error via @err, with the
                                   ; KERNAL's error code in A

        rts                        ; Return from the subroutine

@err:   jmp     load_error

; ******************************************************************************
;
;       Name: boot_loads
;       Type: Subroutine
;   Category: Loader
;    Summary: Load every file in boot_load_tab, on a development disk
;
; ------------------------------------------------------------------------------
;
; boot_load_tab is in the boot bank, and has a row for each file: the length of
; its name, the bank to load it into ($FF for VRAM), the value of A for LOAD (0
; to load into main memory, 2 or 3 for VRAM bank 0 or 1), the address, and the
; name. A zero length ends the table.
;
; The KERNAL reads RAM_BANK as it stores each block of the file, so the target
; bank must be mapped before the LOAD. The KERNAL also uses zero page from $22
; to $7F during a LOAD, so the cursor through the table is kept in bl_ptr, and
; copied to $22 each time round. A failed load is not checked.
;
; ******************************************************************************

boot_loads:

        lda     #<boot_load_tab    ; Point bl_ptr at the first row of the table
        sta     bl_ptr
        lda     #>boot_load_tab
        sta     bl_ptr+1

@next:

        lda     #BOOT_BANK         ; Map the boot bank, which holds the table
        sta     RAM_BANK

        lda     bl_ptr             ; Copy bl_ptr to ($22 $23), so we can read
        sta     $22                ; the row through it
        lda     bl_ptr+1
        sta     $23

        ldy     #0                 ; Fetch the length of the name, and if it is
        lda     ($22),y            ; zero, we have reached the end of the table,
        beq     @done              ; so jump to @done
        sta     bl_len

        iny                        ; Fetch the target bank into bl_bank
        lda     ($22),y
        sta     bl_bank

        iny                        ; Fetch the value of A for LOAD into bl_a
        lda     ($22),y
        sta     bl_a

        iny                        ; Fetch the address into bl_addr
        lda     ($22),y
        sta     bl_addr
        iny
        lda     ($22),y
        sta     bl_addr+1

        ldx     #0                 ; Copy the name into bl_name, out of the boot
@cp:    iny                        ; bank
        lda     ($22),y
        sta     bl_name,x
        inx
        cpx     bl_len
        bne     @cp

        lda     bl_len             ; Move bl_ptr on to the next row, which is
        clc                        ; the length of the name plus 5 bytes further
        adc     #5                 ; on
        clc
        adc     bl_ptr
        sta     bl_ptr
        bcc     :+
        inc     bl_ptr+1

:

        lda     bl_bank            ; If the file goes into a bank (the target is
        cmp     #$FF               ; not $FF), map that bank
        beq     :+
        sta     RAM_BANK

:

        lda     bl_len             ; Set the file name to bl_name
        ldx     #<bl_name
        ldy     #>bl_name
        jsr     SETNAM

        lda     #1                 ; Set the file number to 1, the device to 8
        ldx     #8                 ; and the secondary address to 0
        ldy     #0
        jsr     SETLFS

        lda     bl_a               ; Load the file to bl_addr, with A from the
        ldx     bl_addr            ; row
        ldy     bl_addr+1
        jsr     LOAD

        jmp     @next              ; Loop back for the next row

@done:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: Boot load workspace
;       Type: Workspace
;   Category: Loader
;    Summary: boot_loads' copy of the row it is loading
;
; ------------------------------------------------------------------------------
;
; These are in main memory rather than the boot bank, as the load maps other
; banks, and rather than zero page, as the KERNAL uses zero page during a LOAD.
;
; ******************************************************************************

bl_ptr:  .res 2                    ; The address of the row in boot_load_tab

bl_len:  .res 1                    ; The length of the file's name

bl_bank: .res 1                    ; The bank to load the file into, or $FF for
                                   ; VRAM

bl_a:    .res 1                    ; The value of A for LOAD

bl_addr: .res 2                    ; The address to load the file to

bl_name: .res 16                   ; The file's name

; ******************************************************************************
;
;       Name: load_error
;       Type: Subroutine
;   Category: Loader
;    Summary: Stop the boot when the boot bank fails to load
;
; ******************************************************************************

load_error:

        sta     tmp                ; Store the KERNAL's error code in tmp, where
                                   ; a debugger can read it

@e:     bra     @e                 ; Loop here for ever

; ******************************************************************************
;
;       Name: bootname
;       Type: Variable
;   Category: Loader
;    Summary: The file name of the boot bank, for load_boot_bank
;
; ******************************************************************************

bootname:

        .byte   "BOOTBANK.BIN"

bootname_end:

; ******************************************************************************
;
;       Name: Boot workspace checks
;       Type: Variable
;   Category: Loader
;    Summary: Check at link time that the boot workspace fits over the boot code
;
; ------------------------------------------------------------------------------
;
; The linker config places the boot workspace, BOOTBSS, at a fixed address over
; the boot code in main memory (cfg/cx16-game.cfg). These checks stop the build
; if a change to the boot code would leave the workspace over start, which is
; still running when the workspace is zeroed, or past the end of the boot code,
; over code the game uses. The zeroing loop in boot_bank_run zeroes the first
; and last 256 bytes of the workspace, so it must be from 256 to 512 bytes.
;
; ******************************************************************************

BOOTBSS_END = __BOOTBSS_RUN__ + __BOOTBSS_SIZE__
                                   ; The address after the boot workspace

.assert __BOOTBSS_RUN__ >= start_end, error, "BOOTBSS overlaps start"
.assert BOOTBSS_END <= bootname_end, error, "BOOTBSS runs past the boot code"
.assert __BOOTBSS_SIZE__ >= 256, error, "BOOTBSS is under 256 bytes"
.assert __BOOTBSS_SIZE__ <= 512, error, "BOOTBSS is over 512 bytes"
