; ******************************************************************************
;
; COMMANDER X16 ELITE: THE DISC COMMANDS
;
; x16-diskio.asm
;
; ------------------------------------------------------------------------------
;
; The Master Compact's disc routines load, save and catalogue by building star
; commands and passing them to the MOS through OSCLI. The port runs those
; routines as they are, and this module stands in for the MOS: it reads each
; command and does the same job with the X16 KERNAL, on device 8, which is the
; SD card or the emulator's host filesystem.
;
; The module is the disk bank, BANK_DISKIO. It is linked on its own at $A000,
; wrapped into FILEIO.BIN and loaded into the bank at boot. The seed's OSCLI is
; oscli_stub in x16-osstubs, which stores the address of the command in r14 and
; calls dio_oscli, at $A000, with the disk bank mapped.
;
; ------------------------------------------------------------------------------
;
; Deep dive: The disc commands
; ----------------------------
; The game sends three commands. The Compact has a single drive, so none of them
; names one:
;
;   * LOAD <name> <address> loads the whole file to the address, which is in
;     hexadecimal: 414 for commbuf, the commander file buffer at $0414
;
;   * SAVE <name> <address> +<length> 0 0 saves the given number of bytes from
;     the address, both in hexadecimal: 414 and 100 for the 256 bytes of
;     commbuf. The two zeroes are the BBC's execution and reload addresses, and
;     are ignored
;
;   * CAT prints the catalogue
;
; Any other command is ignored. That includes the BBC's DIR and DELETE, which
; the game doesn't send, as the port does no disc maintenance.
;
; A commander file is the 256 bytes of the buffer and nothing more, as it was on
; the BBC, because the address the file goes to is in the command and not in the
; file. So the load uses secondary address 2, which loads the whole file to the
; address in X and Y, and the save uses BSAVE, which writes the bytes with no
; address in front of them. The name of a save has the prefix "@:", which tells
; CMDR-DOS to replace any file with the same name.
;
; If a load fails, the first byte at the load address is set to $FF. rfile
; copies the buffer to TAP_pct, where LOD finds bit 7 set in the first byte, as
; it would for a file that isn't a commander file, and prints "ILLEGAL ELITE II
; FILE". So the game reports the error itself, and no BRK is needed.
;
; The catalogue is the DOS's directory listing, read from the file "$" and
; printed through CHPR, without each line's block count.
;
; The KERNAL can be called from this bank, as it leaves RAM_BANK as it found it,
; and everything that the KERNAL reads or writes here is in low RAM, so the bank
; window plays no part:
;
;   * DIO_NAME, the filename buffer, is at $0400, in the low block (it is
;     LOW_DIO_NAME in x16-mem.inc). The KERNAL reads the name with its own RAM
;     bank mapped, so a name in this bank, at $A000 or above, would be read from
;     another bank. The name can't go in $0200 to $03FF either, as that holds
;     the KERNAL's variables and the interrupt trampoline at $038B, and a name
;     there would derail the next interrupt
;
;   * commbuf, which the files load into and save from, is at $0414
;
; The address of the command is in r14 ($1E and $1F), which is one of the
; KERNAL's sixteen registers and is free between KERNAL calls, and dio_save
; gives BSAVE the start address in r0 ($02 and $03).
;
; ******************************************************************************

.include "x16-defs.inc"
.include "x16-mem.inc"

.include "out/gameapi.inc"         ; The address of CHPR, taken from the game's
                                   ; label file, as this bank is linked on its
                                   ; own

SETNAM = $FFBD                     ; KERNAL: set the filename
SETLFS = $FFBA                     ; KERNAL: set the logical file, device and
                                   ; secondary address
LOAD   = $FFD5                     ; KERNAL: load a file
BSAVE  = $FEBA                     ; KERNAL: save memory with no address header
                                   ; (the KERNAL's R42 release and later)
OPEN   = $FFC0                     ; KERNAL: open a logical file
CLOSE  = $FFC3                     ; KERNAL: close a logical file
CHKIN  = $FFC6                     ; KERNAL: take input from a logical file
CHRIN  = $FFCF                     ; KERNAL: read a byte from the input channel
CLRCHN = $FFCC                     ; KERNAL: restore the default input and
                                   ; output channels
READST = $FFB7                     ; KERNAL: read the I/O status

OSCP   = $1E                       ; r14, which holds the address of the command
                                   ; string
DIO_NAME = $0400                   ; The filename buffer, 20 bytes in the low
                                   ; block, which the KERNAL can read whichever
                                   ; RAM bank is mapped

.segment "DISKIO"

; ******************************************************************************
;
;       Name: dio_oscli
;       Type: Subroutine
;   Category: Save and load
;    Summary: Run a star command (the disk bank's OSCLI)
;
; ------------------------------------------------------------------------------
;
; This is the bank's entry point, and it must stay first in the bank, as
; oscli_stub calls $A000. It skips any stars and spaces at the start of the
; command, and looks at the command's first letter: L to load, S to save and C
; for the catalogue. It ignores anything else.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   OSCP(1 0)           The address of the command string, which ends with a
;                       carriage return (13)
;
; ******************************************************************************

dio_oscli:

        ldy     #0                 ; Set Y = 0 to point at the first character
                                   ; of the command

@skip:

        lda     (OSCP),y           ; Fetch the Y-th character of the command

        cmp     #'*'               ; If it is a star, jump to @next to skip it
        beq     @next

        cmp     #' '               ; If it isn't a space, jump to @verb, as we
        bne     @verb              ; have reached the command

@next:

        iny                        ; Move on to the next character and loop back
        bra     @skip              ; to @skip

@verb:

        cmp     #'L'               ; If the command starts with L, jump to @load
        beq     @load              ; to load a file

        cmp     #'S'               ; If it starts with S, jump to @save to save
        beq     @save              ; a file

        cmp     #'C'               ; If it starts with C, jump to @cat to print
        beq     @cat               ; the catalogue

@done:

        rts                        ; Otherwise this is a command that we ignore,
                                   ; so return from the subroutine

@load:

        jmp     dio_load           ; Jump to dio_load to load the file,
                                   ; returning from the subroutine using a tail
                                   ; call

@save:

        jmp     dio_save           ; Jump to dio_save to save the file,
                                   ; returning from the subroutine using a tail
                                   ; call

@cat:

        jmp     dio_cat            ; Jump to dio_cat to print the catalogue,
                                   ; returning from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: skip_word
;       Type: Subroutine
;   Category: Save and load
;    Summary: Move past the word in the command, and the spaces after it
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   Y                   The offset of the word in the command
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   Y                   The offset of the next word, or of the carriage return
;                       at the end of the command
;
; ******************************************************************************

skip_word:

@w:

        lda     (OSCP),y           ; Fetch the Y-th character of the command

        cmp     #13                ; If it is a carriage return, we have reached
        beq     @out               ; the end of the command, so jump to @out to
                                   ; return

        cmp     #' '               ; If it is a space, we have reached the end
        beq     @sp                ; of the word, so jump to @sp to skip the
                                   ; spaces after it

        iny                        ; Otherwise move on to the next character and
        bra     @w                 ; loop back to @w

@sp:

        lda     (OSCP),y           ; Loop round, moving Y on, until the Y-th
        cmp     #' '               ; character of the command isn't a space
        bne     @out
        iny
        bra     @sp

@out:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: copy_name
;       Type: Subroutine
;   Category: Save and load
;    Summary: Copy the filename in the command into the filename buffer
;
; ------------------------------------------------------------------------------
;
; The name ends at a space or a carriage return, and the buffer holds 20
; characters at most, including any prefix that is already in it. The name is
; copied with no change of case.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   X                   The number of characters already in the buffer (2 for
;                       the "@:" prefix of a save)
;
;   Y                   The offset of the name in the command
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   X                   The length of the name in the buffer, including any
;                       prefix
;
;   Y                   The offset of the character after the name
;
; ******************************************************************************

copy_name:

@c:

        lda     (OSCP),y           ; Fetch the Y-th character of the command

        cmp     #13                ; If it is a carriage return or a space, we
        beq     @out               ; have reached the end of the name, so jump
        cmp     #' '               ; to @out to return
        beq     @out

        sta     DIO_NAME,x         ; Store the character in the X-th byte of the
                                   ; filename buffer

        inx                        ; Move on to the next byte of the buffer and
        iny                        ; the next character of the command

        cpx     #20                ; Loop back to copy the next character until
        bne     @c                 ; the buffer holds 20 characters

@out:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: parse_hex
;       Type: Subroutine
;   Category: Save and load
;    Summary: Read a hexadecimal number from the command into (dio_vh dio_vl)
;
; ------------------------------------------------------------------------------
;
; The number ends at the first character that isn't a hexadecimal digit. The
; letters must be capitals, as they are in the game's commands.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   Y                   The offset of the number in the command
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   (dio_vh dio_vl)     The number
;
;   Y                   The offset of the character after the number
;
; ******************************************************************************

parse_hex:

        stz     dio_vl             ; Set (dio_vh dio_vl) = 0 to start the number
        stz     dio_vh

@h:

        lda     (OSCP),y           ; Fetch the Y-th character of the command

        cmp     #'0'               ; If it is below "0", it isn't a digit, so
        bcc     @out               ; jump to @out to return

        cmp     #'9'+1             ; If it is "0" to "9", jump to @dig to add it
        bcc     @dig               ; to the number

        cmp     #'A'               ; If it is between "9" and "A", or above "F",
        bcc     @out               ; it isn't a digit, so jump to @out to return
        cmp     #'F'+1
        bcs     @out

        sbc     #6                 ; The character is "A" to "F", and the C flag
                                   ; is clear, so this subtracts 7, which takes
                                   ; "A" ($41) to $3A, whose low nibble is 10,
                                   ; and so on up to "F", whose low nibble is 15

@dig:

        and     #$0F               ; Set A to the value of the digit, which is
                                   ; now in the low nibble of A ("0" is $30)

        asl     dio_vl             ; Shift (dio_vh dio_vl) left by four places,
        rol     dio_vh             ; to multiply the number so far by 16
        asl     dio_vl
        rol     dio_vh
        asl     dio_vl
        rol     dio_vh
        asl     dio_vl
        rol     dio_vh

        ora     dio_vl             ; Put the digit into the low nibble of
        sta     dio_vl             ; (dio_vh dio_vl), which the shifts have
                                   ; cleared

        iny                        ; Move on to the next character and loop back
        bra     @h                 ; to @h

@out:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: dio_load
;       Type: Subroutine
;   Category: Save and load
;    Summary: Load a file to the address in the command (LOAD <name> <address>)
;
; ------------------------------------------------------------------------------
;
; The whole file goes to the address, as the file has no address header. If the
; load fails, the first byte at the address is set to $FF, which LOD reports as
; an illegal file.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   Y                   The offset of the command's first letter
;
; ******************************************************************************

dio_load:

        jsr     skip_word          ; Move Y past "LOAD" to the filename

        ldx     #0                 ; Copy the filename to the start of the
        jsr     copy_name          ; filename buffer, as there is no prefix, so
                                   ; X is the length of the name

        phx                        ; Store the length of the name on the stack

        jsr     skip_sp            ; Move Y past the spaces to the load address

        jsr     parse_hex          ; Set (dio_vh dio_vl) to the load address

        pla                        ; Call SETNAM to set the filename to the A
        ldx     #<DIO_NAME         ; characters at DIO_NAME, fetching the length
        ldy     #>DIO_NAME         ; of the name from the stack
        jsr     SETNAM

        lda     #1                 ; Call SETLFS to set logical file 1 on device
        ldx     #8                 ; 8, with secondary address 2, which loads
        ldy     #2                 ; the whole file to the address in X and Y,
        jsr     SETLFS             ; as the file has no address header

        lda     #0                 ; Call LOAD with A = 0 (load rather than
        ldx     dio_vl             ; verify) to load the file to (dio_vh dio_vl)
        ldy     dio_vh
        jsr     LOAD

        bcc     @ok                ; If the C flag is clear, the load worked, so
                                   ; jump to @ok to return

        lda     dio_vl             ; The load failed, so set OSCP(1 0) to the
        sta     OSCP               ; load address, as we have finished with the
        lda     dio_vh             ; command
        sta     OSCP+1

        lda     #$FF               ; Set the first byte at the load address to
        sta     (OSCP)             ; $FF, so it has bit 7 set, and LOD's check
                                   ; on the file reports an illegal file

@ok:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: skip_sp
;       Type: Subroutine
;   Category: Save and load
;    Summary: Move past any spaces in the command
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   Y                   The offset in the command
;
; ------------------------------------------------------------------------------
;
; Returns:
;
;   Y                   The offset of the next character that isn't a space
;
; ******************************************************************************

skip_sp:

@s:

        lda     (OSCP),y           ; Loop round, moving Y on, until the Y-th
        cmp     #' '               ; character of the command isn't a space
        bne     @o
        iny
        bra     @s

@o:

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: dio_save
;       Type: Subroutine
;   Category: Save and load
;    Summary: Save memory to a file (SAVE <name> <address> +<length> 0 0)
;
; ------------------------------------------------------------------------------
;
; The name is given the prefix "@:", so the save replaces any file with the same
; name. BSAVE writes the bytes from the address up to address + length, with no
; address header in front of them. The C flag that BSAVE returns is not checked,
; so a save that fails is not reported.
;
; ------------------------------------------------------------------------------
;
; Arguments:
;
;   Y                   The offset of the command's first letter
;
; ******************************************************************************

dio_save:

        jsr     skip_word          ; Move Y past "SAVE" to the filename

        lda     #'@'               ; Put "@:" at the start of the filename
        sta     DIO_NAME           ; buffer, which tells CMDR-DOS to replace any
        lda     #':'               ; file with the same name
        sta     DIO_NAME+1

        ldx     #2                 ; Copy the filename into the buffer after the
        jsr     copy_name          ; two-character prefix, so X is the length of
                                   ; the prefix and the name

        phx                        ; Store the length on the stack

        jsr     skip_sp            ; Move Y past the spaces to the start address

        jsr     parse_hex          ; Set (dio_vh dio_vl) to the start address

        lda     dio_vl             ; Store the start address in r0, at $02 and
        sta     $02                ; $03, for BSAVE
        lda     dio_vh
        sta     $03

        jsr     skip_sp            ; Move Y past the spaces to the length

        lda     (OSCP),y           ; If the length starts with a "+", as it
        cmp     #'+'               ; should, move Y past it
        bne     @nolen
        iny

@nolen:

        jsr     parse_hex          ; Set (dio_vh dio_vl) to the length

        clc                        ; Set (Y X) = the start address + the length,
        lda     dio_vl             ; which is the address after the last byte to
        adc     $02                ; save
        tax
        lda     dio_vh
        adc     $03
        tay

        phx                        ; Copy (Y X) into (dio_vh dio_vl) by way of
        phy                        ; the stack, as SETNAM and SETLFS are about
        pla                        ; to change X and Y
        sta     dio_vh
        pla
        sta     dio_vl

        pla                        ; Call SETNAM to set the filename to the A
        ldx     #<DIO_NAME         ; characters at DIO_NAME, fetching the length
        ldy     #>DIO_NAME         ; of the prefix and the name from the stack
        jsr     SETNAM

        lda     #1                 ; Call SETLFS to set logical file 1 on device
        ldx     #8                 ; 8, with secondary address 0
        ldy     #0
        jsr     SETLFS

        lda     #$02               ; Call BSAVE to save the bytes from the
        ldx     dio_vl             ; address in r0 (A holds r0's zero page
        ldy     dio_vh             ; address, $02) up to the address in (dio_vh
        jsr     BSAVE              ; dio_vl), with no address header

        rts                        ; Return from the subroutine

; ******************************************************************************
;
;       Name: dio_cat
;       Type: Subroutine
;   Category: Save and load
;    Summary: Print the catalogue (CAT)
;
; ------------------------------------------------------------------------------
;
; The DOS gives the directory as a BASIC program, in the file "$". Each line of
; the program starts with a two-byte link to the next line, which is 0 after the
; last line, and a two-byte line number, which is the size of the file in
; blocks. Then comes the line's text, which ends with a 0.
;
; We print the text of each line through CHPR, skipping any characters that
; aren't printable ASCII, and dropping the spaces at the start, as they line up
; the block counts, which we don't print, and would leave a ragged left edge.
; The quotes are kept, so the listing reads like a catalogue.
;
; ******************************************************************************

dio_cat:

        lda     #'$'               ; Call SETNAM to set the filename to "$", the
        sta     DIO_NAME           ; directory, which goes in the filename
        lda     #1                 ; buffer in low RAM, where the KERNAL can
        ldx     #<DIO_NAME         ; read it
        ldy     #>DIO_NAME
        jsr     SETNAM

        lda     #2                 ; Call SETLFS to set logical file 2 on device
        ldx     #8                 ; 8, with secondary address 0, which reads
        ldy     #0                 ; the directory as a BASIC listing
        jsr     SETLFS

        jsr     OPEN               ; Open the directory

        ldx     #2                 ; Take input from logical file 2, the
        jsr     CHKIN              ; directory

        jsr     CHRIN              ; Read and discard the listing's two-byte
        jsr     CHRIN              ; load address

@line:

        jsr     CHRIN              ; Read the two bytes of the link to the next
        sta     dio_vl             ; line, and if they are both 0, we have
        jsr     CHRIN              ; reached the end of the listing, so jump to
        ora     dio_vl             ; @end
        beq     @end

        jsr     CHRIN              ; Read and discard the two bytes of the line
        jsr     CHRIN              ; number, which is the size in blocks

@lead:

        jsr     CHRIN              ; Read the next character of the line, and if
        beq     @eol               ; it is the 0 at the end of the line, jump to
                                   ; @eol

        cmp     #' '               ; If it is a space, loop back to @lead to
        beq     @lead              ; skip it, as we drop the spaces at the start
                                   ; of each line

        bra     @have              ; Otherwise we have reached the first
                                   ; character of the line that isn't a space,
                                   ; so jump to @have to print it

@ch:

        jsr     CHRIN              ; Read the next character of the line, and if
        beq     @eol               ; it is the 0 at the end of the line, jump to
                                   ; @eol

@have:

        cmp     #' '               ; If the character is a control code, below "
        bcc     @ch                ; ", loop back to @ch to skip it

        cmp     #127               ; If it is 127 or above, loop back to @ch to
        bcs     @ch                ; skip it

        jsr     CHPR               ; Print the character and loop back to @ch
        bra     @ch                ; for the next one

@eol:

        lda     #12                ; Print character 12, which CHPR prints as a
        jsr     CHPR               ; carriage return and a line feed, to end the
                                   ; line

        jsr     READST             ; If the I/O status is 0, there is more to
        beq     @line              ; read, so loop back to @line for the next
                                   ; line

@end:

        lda     #2                 ; Close logical file 2, the directory
        jsr     CLOSE

        jmp     CLRCHN             ; Restore the default input channel and
                                   ; return from the subroutine using a tail
                                   ; call

; ******************************************************************************
;
;       Name: dio_vl
;       Type: Variable
;   Category: Save and load
;    Summary: The low byte of a number read from a command, and of the link to
;             the next line in the catalogue
;
; ******************************************************************************

dio_vl:

        .res 1, 0

; ******************************************************************************
;
;       Name: dio_vh
;       Type: Variable
;   Category: Save and load
;    Summary: The high byte of a number read from a command
;
; ******************************************************************************

dio_vh:

        .res 1, 0
