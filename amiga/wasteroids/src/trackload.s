; trackload.s: reading the floppy with no OS, straight from the hardware.
;
; The bootblock still had the OS to load the game. After the takeover there's no OS, so loading
; anything later (pictures, levels) is ours to do, the way Amiga games did it:
;
;   - The drive: CIA-B's port B drives it (all its lines are active low): motor, select, side,
;     direction and step. CIA-A's port A reads it back: ready, track 0.
;   - The motor: it's latched when the drive is selected, so set MTR low, then select DF0.
;   - Seeking: one pulse on STEP moves the heads one cylinder, in or out by DIR. At first we
;     don't know where the heads are, so we step out until the drive says "track 0".
;     3 ms between steps, 18 ms for the heads to settle after the last.
;   - Reading: Paula's disk DMA copies the bits off the disk into chip memory by itself. It waits
;     for the sync word $4489 (an MFM pattern no data can make), then takes DSKLEN words. We take
;     a little more than one turn of the disk, so every sector on the track passes once.
;   - Decoding: on the disk every data bit has a clock bit in front of it (MFM), and AmigaDOS
;     stores each piece as its odd bits, then its even bits. So a long of data is
;     ((odd AND $55555555) << 1) OR (even AND $55555555). A sector after its sync words:
;       info     2 longs  (odd, even): $FF, track, sector, sectors to the gap
;       label    8 longs  (unused)
;       header checksum 2 longs, data checksum 2 longs
;       data     256 longs: 512 bytes of odd bits, then 512 of even bits
;     A checksum is the XOR of the raw longs it covers, AND $55555555.
;   - A disk of 80 cylinders x 2 sides x 11 sectors: block b is on track b/11 (cylinder
;     track/2, side track&1), sector b mod 11.
;
; While it waits (the motor, the heads, the DMA), it calls tl_hook once a frame if that's set:
; the tune keeps playing while the game loads.
;
; Free for anyone, people and AIs alike (MIT, like the rest of NinjaRetroGames).

CIAB_PRB        = $bfd100               ; the drive's control lines (outputs, active low):
CIAB_DDRB       = $bfd300
PRB_MTR         = 7                     ;   motor (latched when the drive is selected)
PRB_SEL0        = 3                     ;   select DF0
PRB_SIDE        = 2                     ;   0 = the upper head (side 1)
PRB_DIR         = 1                     ;   0 = step in (to higher cylinders)
PRB_STEP        = 0                     ;   a low pulse = one step
CIAA_RDY        = 5                     ; CIA-A port A: 0 = the drive is ready (up to speed)
CIAA_TK0        = 4                     ;   0 = the heads are on cylinder 0
DSKPT           = $020
DSKLEN          = $024
DSKSYNC         = $07e
ADKCON          = $09e
INTREQR         = $01e
TL_WORDS        = $1900                 ; words read a time: 12,800 bytes, a turn and a bit
TL_BUFFER       = TL_WORDS*2            ; the track buffer the caller gives (chip memory)
TL_SECTOR       = 1080                  ; bytes of a sector after its sync words
TL_TRIES        = 5                     ; reads of a track before giving up

; Load d1 blocks from block d0 into a0, using a1 as the track buffer (TL_BUFFER bytes of chip
; memory). Out: d0 = 0 if all went well, -1 if a sector couldn't be read. a6 = CUSTOM.
load_blocks:
        movem.l d1-d7/a0-a5,-(sp)
        lea     tl_vars(pc),a5
        move.w  d0,TL_FIRST(a5)
        add.w   d0,d1
        move.w  d1,TL_END(a5)
        move.l  a0,TL_DEST(a5)
        move.l  a1,TL_BUF(a5)
        bsr     tl_motor_on
        move.w  TL_FIRST(a5),d0
        ext.l   d0
        divu    #11,d0
        move.w  d0,TL_TRACK(a5)         ; the first track
.track: move.w  TL_TRACK(a5),d0         ; this track's blocks we want: a bit per sector
        mulu    #11,d0
        move.w  d0,d2                   ; its first block
        moveq   #0,d3
        moveq   #11-1,d7
.want:  cmp.w   TL_FIRST(a5),d2
        blo.s   .skip
        cmp.w   TL_END(a5),d2
        bhs.s   .skip
        moveq   #10,d1
        sub.w   d7,d1
        bset    d1,d3
.skip:  addq.w  #1,d2
        dbf     d7,.want
        tst.w   d3
        beq.s   .done                   ; past the end
        move.w  d3,TL_WANT(a5)
        move.w  TL_TRACK(a5),d0
        bsr     tl_seek
        move.w  #TL_TRIES,TL_TRY(a5)
.read:  bsr     tl_read
        bsr     tl_decode
        tst.w   TL_WANT(a5)
        beq.s   .next                   ; every sector we wanted
        subq.w  #1,TL_TRY(a5)
        bne.s   .read
        moveq   #-1,d0                  ; this track won't read
        bra.s   .out
.next:  addq.w  #1,TL_TRACK(a5)
        bra.s   .track
.done:  moveq   #0,d0
.out:   move.l  d0,-(sp)
        bsr     tl_motor_off
        move.l  (sp)+,d0
        movem.l (sp)+,d1-d7/a0-a5
        rts

; The motor on, DF0 selected; then wait for the drive to be ready (at most a second).
tl_motor_on:
        move.b  #$ff,CIAB_DDRB          ; all of port B are outputs
        move.b  #$ff,CIAB_PRB           ; nothing selected, the step line idle
        bclr    #PRB_MTR,CIAB_PRB       ; motor on...
        bclr    #PRB_SEL0,CIAB_PRB      ; ...latched as DF0 is selected
        moveq   #50,d2
.wait:  btst    #CIAA_RDY,CIAA_PRA
        beq.s   .ready
        ifd     LOAD_STATS
        lea     tl_stats(pc),a0
        addq.w  #1,(a0)                 ; frames waiting for the motor
        endif
        move.w  #312,d0                 ; a frame's worth of lines
        bsr     tl_lines
        dbf     d2,.wait
.ready: rts

tl_motor_off:
        move.b  #$ff,CIAB_PRB           ; deselect, motor line high...
        bclr    #PRB_SEL0,CIAB_PRB      ; ...latched off as DF0 is selected
        bset    #PRB_SEL0,CIAB_PRB
        rts

; The heads to track d0: its cylinder, its side.
tl_seek:
        move.w  d0,d4
        move.w  tl_cyl(pc),d5
        bpl.s   .known
        moveq   #0,d5                   ; first time: step out to cylinder 0
        bset    #PRB_DIR,CIAB_PRB
        move.w  #85,d6
.out:   btst    #CIAA_TK0,CIAA_PRA
        beq.s   .zero
        bsr.s   tl_step
        dbf     d6,.out
.zero:  move.w  #300,d0
        bsr     tl_lines
.known: move.w  d4,d6
        lsr.w   #1,d6                   ; the cylinder we want
        sub.w   d5,d6                   ; steps to go
        beq.s   .there
        bpl.s   .in
        bset    #PRB_DIR,CIAB_PRB       ; out, to lower cylinders
        neg.w   d6
        bra.s   .go
.in:    bclr    #PRB_DIR,CIAB_PRB
.go:    subq.w  #1,d6
.step:  bsr.s   tl_step
        dbf     d6,.step
        move.w  #300,d0                 ; 18 ms to settle
        bsr     tl_lines
.there: lea     tl_cyl(pc),a0
        move.w  d4,d0
        lsr.w   #1,d0
        move.w  d0,(a0)
        btst    #0,d4                   ; the side
        beq.s   .lower
        bclr    #PRB_SIDE,CIAB_PRB      ; side 1: the upper head
        rts
.lower: bset    #PRB_SIDE,CIAB_PRB
        rts

tl_step:                                ; one step, then 3 ms
        bclr    #PRB_STEP,CIAB_PRB
        nop
        nop
        bset    #PRB_STEP,CIAB_PRB
        moveq   #50,d0
        bra     tl_lines

; A turn of the track into the buffer, by DMA (at most 2 seconds).
tl_read:
        ifd     LOAD_STATS
        lea     tl_stats+2(pc),a0
        addq.w  #1,(a0)                 ; track reads
        endif
        move.l  TL_BUF(a5),a0
        move.w  #$4000,DSKLEN(a6)       ; disk DMA off while it's set up
        move.l  a0,DSKPT(a6)
        move.w  #$7f00,ADKCON(a6)       ; clear the disk bits (not the audio ones)
        move.w  #$9500,ADKCON(a6)       ; set: MFM, sync on a word, 2 us bits
        move.w  #$4489,DSKSYNC(a6)
        move.w  #$0002,INTREQ(a6)       ; DSKBLK: set again when the read is done
        move.w  #$8210,DMACON(a6)       ; disk DMA on
        move.w  #$8000|TL_WORDS,DSKLEN(a6)
        move.w  #$8000|TL_WORDS,DSKLEN(a6) ; written twice, it starts
        move.w  #100*312,d2             ; checked every line, so not a moment is lost
.wait:  btst    #1,INTREQR+1(a6)
        bne.s   .done
        moveq   #1,d0
        bsr     tl_lines
        dbf     d2,.wait
.done:  move.w  #$4000,DSKLEN(a6)
        move.w  #$0002,INTREQ(a6)
        rts

; The sectors in the buffer that we want (TL_WANT), checked and decoded to their places.
tl_decode:
        move.l  TL_BUF(a5),a2
        lea     TL_BUFFER-TL_SECTOR(a2),a3 ; a sector must start before here to be whole
        move.l  #$55555555,d5
.scan:  cmp.l   a3,a2
        bhs     .end
        cmp.w   #$4489,(a2)+
        bne.s   .scan
.sync:  cmp.w   #$4489,(a2)             ; past the sync words
        bne.s   .sector
        addq.l  #2,a2
        bra.s   .sync
.sector:
        cmp.l   a3,a2
        bhs     .end
        move.l  a2,a4                   ; the header's checksum: info + label, 10 longs
        moveq   #0,d2
        moveq   #10-1,d7
.hsum:  move.l  (a4)+,d0
        eor.l   d0,d2
        dbf     d7,.hsum
        and.l   d5,d2
        move.l  40(a2),d0
        move.l  44(a2),d1
        bsr     .mfm
        cmp.l   d0,d2
        bne.s   .scan                   ; not a good header: look for the next sync
        move.l  (a2),d0
        move.l  4(a2),d1
        bsr     .mfm                   ; info: $FF, track, sector, gap
        move.l  d0,d3
        lsr.l   #8,d3
        and.w   #$ff,d3                 ; the sector
        swap    d0
        and.w   #$ff,d0
        cmp.w   TL_TRACK(a5),d0
        bne.s   .past                   ; another track's (the heads in the wrong place)
        cmp.w   #11,d3
        bhs.s   .past
        move.w  TL_WANT(a5),d0
        btst    d3,d0
        beq.s   .past                   ; not one we want, or have already
        lea     56(a2),a4               ; the data's checksum
        moveq   #0,d2
        move.w  #256-1,d7
.dsum:  move.l  (a4)+,d0
        eor.l   d0,d2
        dbf     d7,.dsum
        and.l   d5,d2
        move.l  48(a2),d0
        move.l  52(a2),d1
        bsr.s   .mfm
        cmp.l   d0,d2
        bne.s   .past                   ; a bad read: it stays wanted, the track is read again
        move.w  TL_TRACK(a5),d0         ; where it goes: (block - first) * 512 on from TL_DEST
        mulu    #11,d0
        add.w   d3,d0
        sub.w   TL_FIRST(a5),d0
        mulu    #512,d0
        move.l  TL_DEST(a5),a1
        adda.l  d0,a1
        lea     56(a2),a4               ; odd bits
        lea     512(a4),a0              ; even bits
        moveq   #128-1,d7
.data:  move.l  (a4)+,d0
        move.l  (a0)+,d1
        and.l   d5,d0
        and.l   d5,d1
        add.l   d0,d0
        or.l    d1,d0
        move.l  d0,(a1)+
        dbf     d7,.data
        move.w  TL_WANT(a5),d0
        bclr    d3,d0
        move.w  d0,TL_WANT(a5)
        bsr     tl_poll                 ; a frame may have gone by: the tune
.past:  lea     TL_SECTOR(a2),a2
        bra     .scan
.end:   rts
.mfm:   and.l   d5,d0                   ; d0 = odd bits, d1 = even bits -> d0 = the long
        and.l   d5,d1
        add.l   d0,d0
        or.l    d1,d0
        rts

; Wait d0 lines (64 us each), calling tl_hook as each frame begins.
tl_lines:
        move.l  d1,-(sp)
.line:  move.b  VPOSR+2(a6),d1        ; VHPOSR's high byte: the line (low 8 bits)
.same:  cmp.b   VPOSR+2(a6),d1
        beq.s   .same
        bsr.s   tl_poll
        subq.w  #1,d0
        bne.s   .line
        move.l  (sp)+,d1
        rts

; Has a new frame begun (the beam back above where it was)? Then tl_hook, if set.
tl_poll:
        movem.l d0-d1/a0,-(sp)
        move.l  VPOSR(a6),d0
        lsr.l   #8,d0
        and.w   #$1ff,d0                ; the line
        lea     tl_line(pc),a0
        move.w  (a0),d1
        move.w  d0,(a0)
        cmp.w   d1,d0
        bhs.s   .same
        ifd     LOAD_STATS
        lea     tl_stats+4(pc),a0
        addq.w  #1,(a0)                 ; frames in all
        endif
        move.l  tl_hook(pc),d0
        beq.s   .same
        move.l  d0,a0
        movem.l d0-d7/a0-a6,-(sp)
        jsr     (a0)
        movem.l (sp)+,d0-d7/a0-a6
.same:  movem.l (sp)+,d0-d1/a0
        rts

TL_DEST         = 0                     ; tl_vars: .l where block TL_FIRST goes
TL_BUF          = 4                     ; .l the track buffer
TL_FIRST        = 8                     ; .w the first block
TL_END          = 10                    ; .w the block after the last
TL_TRACK        = 12                    ; .w the track being read
TL_WANT         = 14                    ; .w its sectors still wanted, a bit each
TL_TRY          = 16                    ; .w reads left
tl_vars:        dcb.b   18,0
tl_cyl:         dc.w    -1              ; the heads' cylinder, -1 = not known yet
tl_line:        dc.w    0
tl_hook:        dc.l    0               ; called once a frame while loading, 0 = nothing
        ifd     LOAD_STATS
tl_stats:       dc.w    0,0,0           ; test build: motor frames, track reads, frames
        endif
