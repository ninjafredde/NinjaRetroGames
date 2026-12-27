; ---------------------------------------------------------------------------
; modplay.s: a ProTracker MOD player, written for Wasteroids and for reading.
;
; A MOD (see ../tools/modfile.py for the file's layout) is samples, patterns of 64 rows x 4
; channels, and an order of patterns. This player reads it where it lies in chip memory
; (Paula plays the samples straight from it) and steps through it 50 times a second: each
; step is a TICK, and every SPEED ticks (6 unless the tune says otherwise) comes a new ROW.
; On a row's first tick the notes start; on the ticks between, the effects move them
; (slides, vibrato, volume slides...).
;
; It plays the common ProTracker effects:
;   0xy arpeggio   1xx/2xx slide up/down   3xx slide to note   4xy vibrato
;   5xy 3 + volume slide   6xy 4 + volume slide   9xx sample offset   Axy volume slide
;   Bxx jump to order   Cxx volume   Dxy break to the next order at row xy   Fxx speed/tempo
;   E1x/E2x fine slides   EAx/EBx fine volume slides   ECx note cut
; Not (yet): tremolo (7), E3-E9 and EDx-EFx, finetune. A tune that needs one sounds a little
; off, it doesn't crash.
;
; It doesn't touch Paula itself: each tick it leaves, per channel, what should be heard
; (a note to start, the period now, the volume now) in mod_ch, and the game's sound_frame
; (main.s) hands that to Paula, unless a sound effect holds the channel.
;
; Free for anyone to use, learn from and build on, people and AIs alike (MIT).
;
;   mod_init   a0 = the MOD in chip memory: ready to play from the start
;   mod_frame  once a frame (sound_frame calls it): runs this frame's ticks
; ---------------------------------------------------------------------------

; A channel's state (mod_ch, MCH_SIZE bytes each)
MCH_SMP         = 0                     ; .l the sample (its mod_samples entry), 0 = none yet
MCH_START       = 4                     ; .l a note to start: where its sound begins...
MCH_LEN         = 8                     ; .w ...its length in words
MCH_REP         = 10                    ; .l then the part that repeats (or silence)
MCH_REPLEN      = 14                    ; .w ...in words
MCH_PERIOD      = 16                    ; .w the note's period (slides change it)
MCH_OUTPER      = 18                    ; .w the period heard this tick (arpeggio, vibrato on top)
MCH_VOL         = 20                    ; .w 0-64
MCH_NOTE        = 22                    ; .w the note as a place in mod_periods (for arpeggio)
MCH_TARGET      = 24                    ; .w where a 3xx slide is going
MCH_PSPEED      = 26                    ; .w how fast (kept from the last 3xx)
MCH_CMD         = 28                    ; .w this row's effect, 0-15
MCH_PARAM       = 30                    ; .w and its parameter, 0-255
MCH_VIBPOS      = 32                    ; .w vibrato: where in the wave, 0-63
MCH_VIBSPD      = 34                    ; .w how fast through it
MCH_VIBDEP      = 36                    ; .w how deep
MCH_OFFSET      = 38                    ; .w the last 9xx
MCH_TRIG        = 40                    ; .w 1: start the note (sound_frame clears it)
MCH_SIZE        = 42

; mod_samples: per sample, where it is and how it loops (MSMP_SIZE bytes each)
MSMP_ADDR       = 0                     ; .l
MSMP_LEN        = 4                     ; .w words
MSMP_VOL        = 6                     ; .w
MSMP_REP        = 8                     ; .l where the repeating part starts (or silence)
MSMP_REPLEN     = 12                    ; .w words (1 with silence: no loop)
MSMP_SIZE       = 14

; mod_state
MS_MOD          = 0                     ; .l the MOD
MS_PATS         = 4                     ; .l its first pattern
MS_LEN          = 8                     ; .w orders in the song
MS_ORDER        = 10                    ; .w the order playing
MS_ROW          = 12                    ; .w the row, 0-63
MS_TICK         = 14                    ; .w the tick in the row, 0..speed-1
MS_SPEED        = 16                    ; .w ticks a row
MS_BPM          = 18                    ; .w tempo: 125 = one tick a frame
MS_ACC          = 20                    ; .w ticks owed, x 125
MS_BREAK        = 22                    ; .w after this row go to this order (-1 = just on)
MS_BROW         = 24                    ; .w ...at this row
MS_PLAY         = 26                    ; .w 1 = playing
MS_SIZE         = 28

PERIOD_MIN      = 113                   ; B-3, ProTracker's highest note
PERIOD_MAX      = 856                   ; C-1, its lowest

; ---------------------------------------------------------------------------
mod_init:
        movem.l d0-d7/a0-a5,-(sp)
        lea     mod_state(pc),a1
        move.l  a0,MS_MOD(a1)
        moveq   #0,d0
        move.b  950(a0),d0
        move.w  d0,MS_LEN(a1)
        lea     952(a0),a2              ; the order: the highest pattern number in it says
        moveq   #0,d1                   ; how many patterns the file holds
        moveq   #127,d7
.most:  move.b  (a2)+,d0
        cmp.b   d1,d0
        bls.s   .less
        move.b  d0,d1
.less:  dbf     d7,.most
        lea     1084(a0),a2
        move.l  a2,MS_PATS(a1)
        and.l   #$ff,d1
        addq.l  #1,d1
        moveq   #10,d0
        lsl.l   d0,d1                   ; x 1024 bytes a pattern
        add.l   d1,a2                   ; the samples' data follows the patterns

        lea     20(a0),a3               ; the 31 sample headers
        lea     mod_samples(pc),a4
        lea     silence(pc),a5
        moveq   #30,d7
.smp:   moveq   #0,d2
        move.w  22(a3),d2               ; length in words
        move.l  a2,MSMP_ADDR(a4)
        move.w  d2,MSMP_LEN(a4)
        moveq   #0,d3
        move.b  25(a3),d3
        cmp.w   #64,d3
        bls.s   .vol
        moveq   #64,d3
.vol:   move.w  d3,MSMP_VOL(a4)
        move.w  28(a3),d3               ; loop length in words: 1 (or 0) = no loop
        cmp.w   #1,d3
        bhi.s   .loops
        move.l  a5,MSMP_REP(a4)         ; played once, then silence
        move.w  #1,MSMP_REPLEN(a4)
        bra.s   .next
.loops: moveq   #0,d4
        move.w  26(a3),d4               ; loop start in words
        add.l   d4,d4
        add.l   a2,d4
        move.l  d4,MSMP_REP(a4)
        move.w  d3,MSMP_REPLEN(a4)
.next:  add.l   d2,d2
        add.l   d2,a2
        lea     30(a3),a3
        lea     MSMP_SIZE(a4),a4
        dbf     d7,.smp

        clr.w   MS_ORDER(a1)
        clr.w   MS_ROW(a1)
        clr.w   MS_TICK(a1)
        move.w  #6,MS_SPEED(a1)
        move.w  #125,MS_BPM(a1)
        clr.w   MS_ACC(a1)
        move.w  #-1,MS_BREAK(a1)
        lea     mod_ch(pc),a2           ; every channel quiet, no sample yet
        move.w  #4*MCH_SIZE/2-1,d7
.clr:   clr.w   (a2)+
        dbf     d7,.clr
        move.w  #1,MS_PLAY(a1)
        movem.l (sp)+,d0-d7/a0-a5
        rts

; ---------------------------------------------------------------------------
; Ticks are due at the tempo: BPM/2.5 a second, so 125 BPM is one a frame. Other tempos owe
; part ticks (x 125) until a whole one is due.
mod_frame:
        lea     mod_state(pc),a4
        tst.w   MS_PLAY(a4)
        beq.s   .done
        move.w  MS_BPM(a4),d0
        add.w   d0,MS_ACC(a4)
.due:   cmp.w   #125,MS_ACC(a4)
        blo.s   .done
        sub.w   #125,MS_ACC(a4)
        bsr.s   mod_tick
        bra.s   .due
.done:  rts

mod_tick:                               ; a4 = mod_state
        tst.w   MS_TICK(a4)
        bne.s   .between
        bsr     mod_row                 ; a row's first tick: its notes
        bra.s   .on
.between:
        bsr     mod_effects             ; the ticks after: its effects
.on:    addq.w  #1,MS_TICK(a4)
        move.w  MS_TICK(a4),d0
        cmp.w   MS_SPEED(a4),d0
        blo.s   .same
        clr.w   MS_TICK(a4)             ; the row is done: the next one
        move.w  MS_BREAK(a4),d0
        bmi.s   .down
        move.w  #-1,MS_BREAK(a4)        ; a jump or break
        move.w  MS_BROW(a4),MS_ROW(a4)
        bra.s   .order
.down:  addq.w  #1,MS_ROW(a4)
        cmp.w   #64,MS_ROW(a4)
        blo.s   .same
        clr.w   MS_ROW(a4)
        move.w  MS_ORDER(a4),d0
        addq.w  #1,d0
.order: cmp.w   MS_LEN(a4),d0           ; past the end: the song starts again
        blo.s   .set
        moveq   #0,d0
.set:   move.w  d0,MS_ORDER(a4)
.same:  rts

; ---------------------------------------------------------------------------
; A row: per channel, a cell of 4 bytes:  ssss pppp  pppp pppp  ssss eeee  xxxx yyyy
; (sample high/low nibbles, period, effect, parameter).
mod_row:
        move.l  MS_MOD(a4),a1
        move.w  MS_ORDER(a4),d0
        moveq   #0,d1
        lea     952(a1),a1              ; the order
        move.b  (a1,d0.w),d1            ; the pattern
        moveq   #10,d0
        lsl.l   d0,d1
        move.l  MS_PATS(a4),a0
        add.l   d1,a0
        move.w  MS_ROW(a4),d1
        lsl.w   #4,d1                   ; 16 bytes a row
        add.w   d1,a0
        lea     mod_ch(pc),a2
        moveq   #3,d6
.ch:    moveq   #0,d2                   ; the sample: high nibble of byte 0, high of byte 2
        move.b  (a0),d2
        and.b   #$f0,d2
        moveq   #0,d3
        move.b  2(a0),d3
        lsr.b   #4,d3
        or.b    d3,d2
        moveq   #0,d3                   ; the period: low nibble of byte 0, byte 1
        move.b  (a0),d3
        and.w   #15,d3
        lsl.w   #8,d3
        move.b  1(a0),d3
        moveq   #0,d4
        move.b  2(a0),d4
        and.w   #15,d4                  ; the effect
        moveq   #0,d5
        move.b  3(a0),d5                ; its parameter
        move.w  d4,MCH_CMD(a2)
        move.w  d5,MCH_PARAM(a2)

        tst.w   d2                      ; a sample number: this channel's instrument, at its
        beq.s   .no_smp                 ; own volume
        subq.w  #1,d2
        mulu    #MSMP_SIZE,d2
        lea     mod_samples(pc),a3
        add.w   d2,a3
        move.l  a3,MCH_SMP(a2)
        move.w  MSMP_VOL(a3),MCH_VOL(a2)
.no_smp:
        tst.w   d3                      ; a note
        beq.s   .no_note
        cmp.w   #3,d4                   ; with 3xx or 5xy it isn't played: it's where to slide
        beq.s   .slide_to
        cmp.w   #5,d4
        beq.s   .slide_to
        move.w  d3,MCH_PERIOD(a2)
        bsr     mod_note_of
        clr.w   MCH_VIBPOS(a2)
        move.l  MCH_SMP(a2),d0
        beq.s   .no_note                ; no instrument yet: nothing to play
        move.l  d0,a3
        move.l  MSMP_ADDR(a3),MCH_START(a2)
        move.w  MSMP_LEN(a3),MCH_LEN(a2)
        move.l  MSMP_REP(a3),MCH_REP(a2)
        move.w  MSMP_REPLEN(a3),MCH_REPLEN(a2)
        move.w  #1,MCH_TRIG(a2)
        cmp.w   #9,d4                   ; 9xx: start xx * 256 bytes into the sample
        bne.s   .no_note
        tst.w   d5
        beq.s   .old_off
        move.w  d5,MCH_OFFSET(a2)
.old_off:
        move.w  MCH_OFFSET(a2),d0
        lsl.w   #7,d0                   ; in words
        cmp.w   MCH_LEN(a2),d0
        bhs.s   .off_end
        sub.w   d0,MCH_LEN(a2)
        moveq   #0,d1
        move.w  d0,d1
        add.l   d1,d1
        add.l   d1,MCH_START(a2)
        bra.s   .no_note
.off_end:
        move.w  #1,MCH_LEN(a2)          ; past its end: just the repeat
        bra.s   .no_note
.slide_to:
        move.w  d3,MCH_TARGET(a2)
.no_note:
        move.w  MCH_PERIOD(a2),MCH_OUTPER(a2)

        cmp.w   #$c,d4                  ; Cxx: volume
        bne.s   .not_c
        cmp.w   #64,d5
        bls.s   .vol
        moveq   #64,d5
.vol:   move.w  d5,MCH_VOL(a2)
        bra     .next
.not_c: cmp.w   #$f,d4                  ; Fxx: under 32 the speed, else the tempo (BPM)
        bne.s   .not_f
        tst.w   d5
        beq     .next
        cmp.w   #32,d5
        bhs.s   .bpm
        move.w  d5,MS_SPEED(a4)
        bra     .next
.bpm:   move.w  d5,MS_BPM(a4)
        bra     .next
.not_f: cmp.w   #$b,d4                  ; Bxx: after this row, order xx
        bne.s   .not_b
        move.w  d5,MS_BREAK(a4)
        clr.w   MS_BROW(a4)
        bra     .next
.not_b: cmp.w   #$d,d4                  ; Dxy: after this row, the next order at row xy
        bne.s   .not_d                  ; (decimal, as ProTracker shows it)
        tst.w   MS_BREAK(a4)
        bpl.s   .brow
        move.w  MS_ORDER(a4),d0
        addq.w  #1,d0
        move.w  d0,MS_BREAK(a4)
.brow:  move.w  d5,d0
        lsr.w   #4,d0
        mulu    #10,d0
        and.w   #15,d5
        add.w   d5,d0
        cmp.w   #63,d0
        bls.s   .brow_ok
        moveq   #0,d0
.brow_ok:
        move.w  d0,MS_BROW(a4)
        bra     .next
.not_d: cmp.w   #3,d4                   ; 3xx: a new slide speed (00 = keep the last)
        bne.s   .not_3
        tst.w   d5
        beq     .next
        move.w  d5,MCH_PSPEED(a2)
        bra     .next
.not_3: cmp.w   #4,d4                   ; 4xy: vibrato speed x, depth y (0 = keep)
        bne.s   .not_4
        move.w  d5,d0
        lsr.w   #4,d0
        beq.s   .keep_spd
        move.w  d0,MCH_VIBSPD(a2)
.keep_spd:
        and.w   #15,d5
        beq     .next
        move.w  d5,MCH_VIBDEP(a2)
        bra     .next
.not_4: cmp.w   #$e,d4                  ; Exy: the extended effects, x says which
        bne     .next
        move.w  d5,d0
        lsr.w   #4,d0
        and.w   #15,d5
        cmp.w   #1,d0                   ; E1y: slide up by y, once
        bne.s   .not_e1
        sub.w   d5,MCH_PERIOD(a2)
        bra.s   .e_clamp
.not_e1:
        cmp.w   #2,d0                   ; E2y: down
        bne.s   .not_e2
        add.w   d5,MCH_PERIOD(a2)
.e_clamp:
        bsr     mod_clamp
        move.w  MCH_PERIOD(a2),MCH_OUTPER(a2)
        bra.s   .next
.not_e2:
        cmp.w   #$a,d0                  ; EAy: louder by y, once
        bne.s   .not_ea
        add.w   d5,MCH_VOL(a2)
        bsr     mod_vol_clamp
        bra.s   .next
.not_ea:
        cmp.w   #$b,d0                  ; EBy: quieter
        bne.s   .next
        sub.w   d5,MCH_VOL(a2)
        bsr     mod_vol_clamp
.next:  addq.l  #4,a0
        lea     MCH_SIZE(a2),a2
        dbf     d6,.ch
        rts

; ---------------------------------------------------------------------------
; The ticks between rows: the effects that move.
mod_effects:
        moveq   #0,d0                   ; the tick, mod 3, for arpeggio
        move.w  MS_TICK(a4),d0
        divu    #3,d0
        swap    d0
        move.w  d0,d7
        lea     mod_ch(pc),a2
        moveq   #3,d6
.ch:    move.w  MCH_CMD(a2),d4
        move.w  MCH_PARAM(a2),d5
        move.w  MCH_PERIOD(a2),MCH_OUTPER(a2)
        tst.w   d4
        bne.s   .not_0
        tst.w   d5                      ; 0xy: note, +x semitones, +y, note, ...
        beq     .next
        moveq   #0,d0
        cmp.w   #1,d7
        bne.s   .arp2
        move.w  d5,d0
        lsr.w   #4,d0
        bra.s   .arp
.arp2:  cmp.w   #2,d7
        bne.s   .arp
        move.w  d5,d0
        and.w   #15,d0
.arp:   add.w   MCH_NOTE(a2),d0
        cmp.w   #35,d0
        bls.s   .arp_ok
        moveq   #35,d0
.arp_ok:
        add.w   d0,d0
        lea     mod_periods(pc),a3
        move.w  (a3,d0.w),MCH_OUTPER(a2)
        bra     .next
.not_0: cmp.w   #1,d4                   ; 1xx: up
        bne.s   .not_1
        sub.w   d5,MCH_PERIOD(a2)
        bra.s   .clamp
.not_1: cmp.w   #2,d4                   ; 2xx: down
        bne.s   .not_2
        add.w   d5,MCH_PERIOD(a2)
.clamp: bsr     mod_clamp
        move.w  MCH_PERIOD(a2),MCH_OUTPER(a2)
        bra     .next
.not_2: cmp.w   #3,d4                   ; 3xx: towards the note
        bne.s   .not_3
        bsr     mod_slide_to
        bra     .next
.not_3: cmp.w   #4,d4                   ; 4xy: vibrato
        bne.s   .not_4
        bsr     mod_vibrato
        bra     .next
.not_4: cmp.w   #5,d4                   ; 5xy: 3 on, and a volume slide
        bne.s   .not_5
        bsr     mod_slide_to
        bsr     mod_vol_slide
        bra.s   .next
.not_5: cmp.w   #6,d4                   ; 6xy: 4 on, and a volume slide
        bne.s   .not_6
        bsr     mod_vibrato
        bsr     mod_vol_slide
        bra.s   .next
.not_6: cmp.w   #$a,d4                  ; Axy: volume slide
        bne.s   .not_a
        bsr     mod_vol_slide
        bra.s   .next
.not_a: cmp.w   #$e,d4                  ; ECy: silent from tick y
        bne.s   .next
        move.w  d5,d0
        and.w   #$f0,d0
        cmp.w   #$c0,d0
        bne.s   .next
        and.w   #15,d5
        cmp.w   MS_TICK(a4),d5
        bne.s   .next
        clr.w   MCH_VOL(a2)
.next:  lea     MCH_SIZE(a2),a2
        dbf     d6,.ch
        rts

mod_slide_to:                           ; the period towards MCH_TARGET by MCH_PSPEED
        move.w  MCH_TARGET(a2),d0
        beq.s   .done
        move.w  MCH_PERIOD(a2),d1
        move.w  MCH_PSPEED(a2),d2
        cmp.w   d0,d1
        beq.s   .done
        blo.s   .up
        sub.w   d2,d1                   ; above it (a lower note): down to it
        cmp.w   d0,d1
        bge.s   .set
        move.w  d0,d1
        bra.s   .set
.up:    add.w   d2,d1
        cmp.w   d0,d1
        ble.s   .set
        move.w  d0,d1
.set:   move.w  d1,MCH_PERIOD(a2)
        move.w  d1,MCH_OUTPER(a2)
        move.w  d1,d3
        bsr     mod_note_of             ; (arpeggio after it starts from here)
.done:  rts

mod_vibrato:                            ; the heard period = the period + a sine wave
        move.w  MCH_VIBPOS(a2),d0
        move.w  d0,d1
        and.w   #31,d1
        lea     mod_sine(pc),a3
        moveq   #0,d2
        move.b  (a3,d1.w),d2
        mulu    MCH_VIBDEP(a2),d2
        lsr.w   #7,d2
        btst    #5,d0                   ; the wave's second half is below the line
        beq.s   .plus
        neg.w   d2
.plus:  add.w   MCH_PERIOD(a2),d2
        move.w  d2,MCH_OUTPER(a2)
        add.w   MCH_VIBSPD(a2),d0
        and.w   #63,d0
        move.w  d0,MCH_VIBPOS(a2)
        rts

mod_vol_slide:                          ; d5 = xy: up by x, else down by y
        move.w  d5,d0
        lsr.w   #4,d0
        beq.s   .down
        add.w   d0,MCH_VOL(a2)
        bra.s   mod_vol_clamp
.down:  move.w  d5,d0
        and.w   #15,d0
        sub.w   d0,MCH_VOL(a2)
mod_vol_clamp:                          ; MCH_VOL into 0-64
        tst.w   MCH_VOL(a2)
        bpl.s   .not_neg
        clr.w   MCH_VOL(a2)
.not_neg:
        cmp.w   #64,MCH_VOL(a2)
        ble.s   .ok
        move.w  #64,MCH_VOL(a2)
.ok:    rts

mod_clamp:                              ; MCH_PERIOD into ProTracker's range
        cmp.w   #PERIOD_MIN,MCH_PERIOD(a2)
        bge.s   .not_high
        move.w  #PERIOD_MIN,MCH_PERIOD(a2)
.not_high:
        cmp.w   #PERIOD_MAX,MCH_PERIOD(a2)
        ble.s   .ok
        move.w  #PERIOD_MAX,MCH_PERIOD(a2)
.ok:    rts

mod_note_of:                            ; d3 = a period: MCH_NOTE = the nearest note at or above it
        movem.l d0/a3,-(sp)
        lea     mod_periods(pc),a3
        moveq   #0,d0
.find:  cmp.w   (a3)+,d3
        bhs.s   .found
        addq.w  #1,d0
        cmp.w   #35,d0
        blo.s   .find
.found: move.w  d0,MCH_NOTE(a2)
        movem.l (sp)+,d0/a3
        rts

; ProTracker's periods, finetune 0: C-1 to B-3.
mod_periods:
        dc.w    856,808,762,720,678,640,604,570,538,508,480,453
        dc.w    428,404,381,360,340,320,302,285,269,254,240,226
        dc.w    214,202,190,180,170,160,151,143,135,127,120,113
; Half a sine wave in 32 steps, for vibrato (ProTracker's).
mod_sine:
        dc.b    0,24,49,74,97,120,141,161,180,197,212,224,235,244,250,253
        dc.b    255,253,250,244,235,224,212,197,180,161,141,120,97,74,49,24

mod_state:      dcb.b   MS_SIZE,0
mod_ch:         dcb.b   4*MCH_SIZE,0
mod_samples:    dcb.b   31*MSMP_SIZE,0
