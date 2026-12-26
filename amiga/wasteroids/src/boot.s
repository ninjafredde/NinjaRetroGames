; boot.s: the bootblock, the first 1024 bytes of the disk.
;
; At power-on Kickstart reads these two sectors, checks the checksum and calls the
; code at offset 12 with:
;   a6 = ExecBase (the OS's main library)
;   a1 = an IOStdReq already opened on trackdisk.device (the floppy driver)
; We use the OS one last time: ask for chip memory, read the game into it, turn the
; drive motor off and jump to the game. The game then takes the machine over.
;
; mkadf.py fills in the checksum (offset 4), the game's length (the last long) and how much
; cleared memory the game wants straight after itself (the long before).

; exec.library calls: negative offsets from ExecBase
AllocMem        = -198
DoIO            = -456
MEMF_CHIP       = $2
MEMF_CLEAR      = $10000

; IOStdReq fields (exec/io.i)
IO_COMMAND      = 28
IO_LENGTH       = 36
IO_DATA         = 40
IO_OFFSET       = 44
CMD_READ        = 2
TD_MOTOR        = 9

        section boot,code
start:
        dc.b    'DOS',0                 ; a bootable disk
        dc.l    0                       ; checksum (mkadf.py)
        dc.l    880                     ; root block (no file system here, but Kickstart expects it)

boot:   move.l  a1,a5                   ; keep the IO request
        move.l  gamesize(pc),d0
        add.l   bsssize(pc),d0          ; the game + its cleared memory, in one piece
        move.l  #MEMF_CHIP|MEMF_CLEAR,d1
        jsr     AllocMem(a6)            ; d0 = address, or 0 if there is not enough
        move.w  #$f00,d7                ; (red: not enough chip memory)
        tst.l   d0
        beq.s   .fail
        move.l  d0,a4

        move.l  a5,a1
        move.w  #CMD_READ,IO_COMMAND(a1)
        move.l  a4,IO_DATA(a1)
        move.l  gamesize(pc),IO_LENGTH(a1)
        move.l  #1024,IO_OFFSET(a1)     ; the game starts right after the bootblock
        jsr     DoIO(a6)
        move.w  #$f80,d7                ; (orange: the disk couldn't be read)
        tst.b   31(a5)                  ; io_Error
        bne.s   .fail

        move.l  a5,a1
        move.w  #TD_MOTOR,IO_COMMAND(a1)
        clr.l   IO_LENGTH(a1)           ; 0 = motor off
        jsr     DoIO(a6)

        jmp     (a4)                    ; the game, never returns

.fail:  move.w  #$7fff,$dff096           ; no going back: picture off, the screen in one colour
        move.w  d7,$dff180
        bra.s   .fail

        dcb.b   1016-(*-start),0
bsssize:
        dc.l    0                       ; mkadf.py: cleared bytes the game wants after itself
gamesize:
        dc.l    0                       ; mkadf.py: bytes to load, a multiple of 512
