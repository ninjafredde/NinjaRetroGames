; main.s: Wasteroids for the Amiga 500. Step 3: Sparrow One as hardware sprites.
;
; The bootblock (boot.s) loaded this file into chip memory and jumped to its first byte,
; with BSS_SIZE bytes of cleared memory straight after it (the screen lives there).
; From here on the OS is gone: we drive the custom chips ourselves.
;
; What it shows: an asteroid belt of 16x16 tiles (art/tiles.png, art/map.txt) scrolling
; sideways, one pixel at a time, at 50 frames a second. Behind it a painted picture
; (art/back.png: stars, distant rocks, the Dilettante far off) scrolls at a quarter of the speed,
; and behind both the copper sky from step 0 shows wherever the two are see-through.
; In front of it all flies Sparrow One (art/ship.png), made of hardware sprites.
; Joystick (port 2): left/right turns the ship that way and thrusts (with nothing held it
; coasts to a stop), up/down climbs and dives, fire shoots.
;
; HOW THE SPRITES WORK
; The Amiga has 8 hardware sprites: 16 pixels wide, any height, 3 colours + see-through,
; drawn by the chips on top of (or under) the playfields at any position, without touching
; the screen's memory. Each one is a list in chip memory (position words, then two data words
; per line) that its DMA channel reads; the copper points the channels at the lists each frame.
; Two sprites can be ATTACHED (0 with 1, 2 with 3, ...): the pair then shows one sprite in
; 15 colours (COLOR17-31). Sparrow One is 32x16 in 15 colours: two attached pairs side by side,
; sprites 0-3. The shots are sprites 4, 5 and 6 (3 colours each: COLOR25-27 for 4 and 5,
; COLOR29-31 for 6, which are also ship colours). Sprite 7 can't be used: fetching the extra
; word for the scroll (DDFSTRT $30) takes its DMA time.
; Facing left uses a mirrored copy of the ship's sprites, made at build time (png2sprite.py).
;
; HOW THE PARALLAX WORKS: DUAL PLAYFIELD
; With BPLCON0's DBLPF bit the 6 bitplanes become two separate 3-plane pictures: the odd planes
; (1, 3, 5) are playfield 1, in front, with colours 0-7; the even planes (2, 4, 6) are
; playfield 2, behind, with colours 8-15. Each has its own bitplane pointers, its own modulo
; (BPL1MOD for odd planes, BPL2MOD for even) and its own scroll delay (BPLCON1 bits 0-3 for
; playfield 1, bits 4-7 for playfield 2). Colour 0 of each playfield is see-through: where both
; are, COLOR00 shows, and that is the copper's sky.
;
; The back picture is 640 pixels wide and loops. Its memory holds the picture and then its
; first 352 pixels again (png2bitmap.py --repeat), so the display can start anywhere in the
; first 640 and find 21 words in order: it is never drawn, only pointed at.
;
; HOW THE SCROLLING WORKS
; The display shows 320 pixels of each line, fetched from memory by bitplane DMA. To move the
; picture by whole words (16 pixels) we point the DMA 2 bytes further along; to move it by the
; pixels in between, BPLCON1 delays the picture by 0-15 pixels. The DMA fetches one word more
; than the 320 pixels (21 words, DDFSTRT $30 instead of $38) so there is always something to
; delay into view.
;
; The screen memory is a ring of 22 columns, 16 pixels each, held twice side by side (44 in
; all). World column w is drawn into ring column w mod 22, and into the same column of the
; second copy. Wherever the display starts in the first copy, its 21 words are all there in
; order, and it never runs off the end. As the view moves one column on, the column that has
; just gone out of sight is drawn over with the one that comes next.
;
; The screen is "interleaved": each display line holds plane 0's 88 bytes, then plane 1's,
; then plane 2's. A line of a tile is then 3 words close together, and later the blitter can
; draw all planes of a bob in one go.
;
; The code is position independent: it may be loaded anywhere, so every address is taken
; relative to the program counter, like lea label(pc),a0 (vasm -pic checks it).

        include "gen/map.i"             ; MAP_W, the level's width in columns
        include "gen/back.i"            ; BACK_W, BACK_H, BACK_REPEAT: the back picture
        include "gen/ship.i"            ; SHIP_W, SHIP_H, SHIP_SPRITES, SHIP_BYTES

CUSTOM          = $dff000               ; the custom chips' registers, offsets below
VPOSR           = $004                  ; + VHPOSR at $006: the beam's position
JOY1DAT         = $00c                  ; joystick in port 2
INTENA          = $09a
INTREQ          = $09c
DMACON          = $096
COP1LC          = $080                  ; where the copper list starts
COPJMP1         = $088                  ; write anything here: copper restarts at COP1LC
SPR0CTL         = $142                  ; sprite n's control word is at $142 + 8*n
CIAA_PRA        = $bfe001               ; bit 7 = 0 while port 2 fire is held

LINES           = 256                   ; PAL lowres display height
FIRST_LINE      = $2c                   ; the first display line (beam line 44)
VBLANK_LINE     = 301                   ; below the display: safe to rewrite the copper list

PLANES          = 3                     ; per playfield: 8 colours each
TILE            = 16
TILE_BYTES      = TILE*PLANES*2         ; per line, one word per plane (png2tiles.py)
MAP_H           = 16                    ; rows of tiles: 16 x 16 = 256 lines
RING            = 22                    ; columns in the ring: 21 on show + the one coming next
PLANE_W         = RING*2*2              ; bytes per plane per line: the ring twice, 2 bytes a column
LINE_W          = PLANE_W*PLANES        ; bytes per display line, all planes
FETCH           = 21*2                  ; bytes the DMA fetches per plane per line
MODULO          = LINE_W-FETCH          ; bytes skipped after each fetch: to the next line's plane

BACK_COLS       = BACK_W/16             ; the back picture's columns before it repeats
BACK_PLANE_W    = (BACK_W+BACK_REPEAT)/8 ; bytes per plane per line: 124
BACK_LINE_W     = BACK_PLANE_W*PLANES   ; bytes per line, all planes
BACK_MODULO     = BACK_LINE_W-FETCH
BACK_SHIFT      = 2                     ; the back moves at 1/4 of the front's speed (>> 2)

SCREEN_SIZE     = LINE_W*LINES          ; 67,584 bytes
BSS_SIZE        = SCREEN_SIZE           ; cleared memory after the program (see the end)

SPEED_MAX       = 6*8                   ; speeds are in 1/8 pixel per frame: 6 pixels
START_X         = $10000                ; far from 0, so the view can go left as well

VIS_W           = 320                   ; the display's width
SPRITE_X0       = $80                   ; a sprite's HSTART for the display's left edge
SHIP_X_RIGHT    = 48                    ; where the ship sits facing right: room to see ahead
SHIP_X_LEFT     = VIS_W-48-SHIP_W       ; ... and facing left
SHIP_GLIDE      = 4                     ; pixels per frame it glides across when it turns
SHIP_CLIMB      = 2                     ; pixels per frame up or down
SHIP_TOP        = 4
SHIP_BOTTOM     = LINES-SHIP_H-4
SHIP_GUN_Y      = 7                     ; the nose's line in the picture
SHOTS           = 3                     ; one per free sprite: 4, 5, 6
SHOT_SPEED      = 10                    ; pixels per frame across the screen
SHOT_GAP        = 6                     ; frames between shots while fire is held
SHOT_H          = 2                     ; lines
SHOT_SIZE       = 6                     ; a shot: direction (0 = free), x, y
SHOT_SPRITE     = (2+SHOT_H*2+2)*2      ; bytes of a shot's sprite list

        section game,code
start:
        lea     CUSTOM,a6
        move.w  #$7fff,INTENA(a6)       ; all interrupts off: the OS stops here
        move.w  #$7fff,INTREQ(a6)
        move.w  #$7fff,INTREQ(a6)       ; twice: some machines need it
        bsr     wait_vblank
        move.w  #$7fff,DMACON(a6)       ; all DMA off: no picture, no sound, no disk
        moveq   #7,d0                   ; switch off all 8 sprites (they keep showing
        lea     SPR0CTL(a6),a0          ; their last data when sprite DMA stops)
.spr:   clr.w   (a0)
        addq.l  #8,a0
        dbf     d0,.spr

        lea     start(pc),a0            ; where the far-off parts are: the start + a fixed
        move.l  a0,d0                   ; distance (label - start is a plain number, so the
        add.l   #back-start,d0          ; code stays position independent)
        lea     back_at(pc),a1
        move.l  d0,(a1)
        move.l  a0,d0
        add.l   #screen-start,d0
        lea     screen_at(pc),a1
        move.l  d0,(a1)

        bsr     build_copper
        move.l  #START_X*8,d0           ; the view's position, in 1/8 pixels
        lea     view_x(pc),a0
        move.l  d0,(a0)
        lsr.l   #3+4,d0                 ; -> its first column
        lea     view_col(pc),a0
        move.l  d0,(a0)
        moveq   #RING-1,d7              ; draw the whole ring: the 21 on show + the next
.fill:  movem.l d0/d7,-(sp)
        bsr     draw_column
        movem.l (sp)+,d0/d7
        addq.l  #1,d0
        dbf     d7,.fill
        bsr     scroll_copper

        lea     copper(pc),a0
        move.l  a0,COP1LC(a6)
        move.w  d0,COPJMP1(a6)
        bsr     update_sprites
        move.w  #$83a0,DMACON(a6)       ; SET + DMAEN (master) + BPLEN (bitplanes) + COPEN (copper)
                                        ; + SPREN (sprites)

main_loop:
        bsr     wait_vblank
        bsr     read_joystick           ; the ship's speed and height, the view moves on
        bsr     move_ship
        bsr     move_shots
        bsr     scroll_copper           ; the copper list first, while the beam is below the picture
        bsr     update_sprites
        bsr     catch_up                ; then draw any column that came into the ring
        lea     frame(pc),a0
        addq.w  #1,(a0)
        bra.s   main_loop

; ---------------------------------------------------------------------------
; Wait until the beam reaches VBLANK_LINE (once per frame, 50 times a second).
; First wait until it is NOT on that line, so a fast loop never sees the same line twice.
wait_vblank:
.off:   move.l  VPOSR(a6),d0
        and.l   #$1ff00,d0              ; bits 16..8 = beam line 0-312
        cmp.l   #VBLANK_LINE<<8,d0
        beq.s   .off
.on:    move.l  VPOSR(a6),d0
        and.l   #$1ff00,d0
        cmp.l   #VBLANK_LINE<<8,d0
        bne.s   .on
        rts

; ---------------------------------------------------------------------------
; Left/right: face that way and thrust. Nothing held: coast, losing 1/8 pixel per frame every
; other frame. Up/down: climb and dive. Fire: shoot. The view moves on by the speed.
read_joystick:
        move.w  JOY1DAT(a6),d0
        move.w  d0,d2
        lsr.w   #1,d2
        eor.w   d0,d2                   ; bit 0 = down (bit 1 xor 0), bit 8 = up (bit 9 xor 8)
        move.w  speed(pc),d1
        lea     facing(pc),a0
        btst    #1,d0                   ; right
        beq.s   .not_right
        clr.w   (a0)
        addq.w  #1,d1
        bra.s   .clamp
.not_right:
        btst    #9,d0                   ; left
        beq.s   .coast
        move.w  #1,(a0)
        subq.w  #1,d1
        bra.s   .clamp
.coast: btst    #0,frame+1(pc)          ; every other frame
        bne.s   .clamp
        tst.w   d1
        beq.s   .clamp
        bmi.s   .coast_up
        subq.w  #1,d1
        bra.s   .clamp
.coast_up:
        addq.w  #1,d1
.clamp: cmp.w   #SPEED_MAX,d1
        ble.s   .not_fast
        move.w  #SPEED_MAX,d1
.not_fast:
        cmp.w   #-SPEED_MAX,d1
        bge.s   .store
        move.w  #-SPEED_MAX,d1
.store: lea     speed(pc),a0
        move.w  d1,(a0)
        ext.l   d1
        lea     view_x(pc),a0
        add.l   d1,(a0)

        move.w  ship_y(pc),d3           ; up and down
        btst    #8,d2
        beq.s   .not_up
        subq.w  #SHIP_CLIMB,d3
.not_up:
        btst    #0,d2
        beq.s   .not_down
        addq.w  #SHIP_CLIMB,d3
.not_down:
        cmp.w   #SHIP_TOP,d3
        bge.s   .top_ok
        moveq   #SHIP_TOP,d3
.top_ok:
        cmp.w   #SHIP_BOTTOM,d3
        ble.s   .bottom_ok
        move.w  #SHIP_BOTTOM,d3
.bottom_ok:
        lea     ship_y(pc),a0
        move.w  d3,(a0)

        lea     fire_wait(pc),a0        ; fire, once every SHOT_GAP frames while held
        tst.w   (a0)
        beq.s   .ready
        subq.w  #1,(a0)
        rts
.ready: btst    #7,CIAA_PRA             ; 0 = held
        bne.s   .no_fire
        bsr.s   fire_shot
.no_fire:
        rts

; ---------------------------------------------------------------------------
; A shot from the ship's nose, if one of the three sprites is free.
fire_shot:
        lea     shots(pc),a0
        moveq   #SHOTS-1,d7
.find:  tst.w   (a0)                    ; direction 0 = free
        beq.s   .free
        addq.l  #SHOT_SIZE,a0
        dbf     d7,.find
        rts                             ; all three in flight
.free:  move.w  ship_y(pc),d0
        addq.w  #SHIP_GUN_Y,d0
        move.w  d0,4(a0)
        move.w  ship_x(pc),d0
        move.w  facing(pc),d1
        bne.s   .left
        add.w   #SHIP_W-8,d0            ; facing right: from the nose on the right
        move.w  #SHOT_SPEED,(a0)
        bra.s   .set
.left:  subq.w  #8,d0                   ; facing left: the nose is on the left
        move.w  #-SHOT_SPEED,(a0)
.set:   move.w  d0,2(a0)
        lea     fire_wait(pc),a1
        move.w  #SHOT_GAP,(a1)
        rts

; Shots fly straight across the screen until they leave it.
move_shots:
        lea     shots(pc),a0
        moveq   #SHOTS-1,d7
.shot:  move.w  (a0),d1
        beq.s   .next
        add.w   2(a0),d1
        move.w  d1,2(a0)
        cmp.w   #-16,d1
        blt.s   .gone
        cmp.w   #VIS_W,d1
        blt.s   .next
.gone:  clr.w   (a0)
.next:  addq.l  #SHOT_SIZE,a0
        dbf     d7,.shot
        rts

; The ship glides to its side of the screen: the left third facing right, the right third
; facing left, so there's always room to see what's coming.
move_ship:
        move.w  #SHIP_X_RIGHT,d1
        move.w  facing(pc),d0
        beq.s   .target
        move.w  #SHIP_X_LEFT,d1
.target:
        lea     ship_x(pc),a0
        sub.w   (a0),d1                 ; how far there is to go
        beq.s   .done
        bpl.s   .go_right
        cmp.w   #-SHIP_GLIDE,d1
        bge.s   .move
        moveq   #-SHIP_GLIDE,d1
        bra.s   .move
.go_right:
        cmp.w   #SHIP_GLIDE,d1
        ble.s   .move
        moveq   #SHIP_GLIDE,d1
.move:  add.w   d1,(a0)
.done:  rts

; ---------------------------------------------------------------------------
; Every frame: the ship's and the shots' position words, and the copper's sprite pointers.
update_sprites:
        lea     ship_sprites(pc),a2
        move.w  facing(pc),d0
        beq.s   .right
        lea     SHIP_SPRITES*SHIP_BYTES(a2),a2 ; facing left: the mirrored set
.right: lea     cop_sprites+2(pc),a3
        moveq   #0,d6                   ; this strip's x within the ship
        moveq   #SHIP_SPRITES/2-1,d7
.strip: move.w  ship_x(pc),d0
        add.w   d6,d0
        move.w  ship_y(pc),d1
        moveq   #SHIP_H,d2
        moveq   #0,d3                   ; the even sprite: colour bits 0-1
        move.l  a2,a0
        bsr     set_sprite
        bsr     point_sprite
        lea     SHIP_BYTES(a2),a2
        move.w  #$80,d3                 ; the odd sprite: colour bits 2-3, ATTACHed
        move.l  a2,a0
        bsr     set_sprite
        bsr     point_sprite
        lea     SHIP_BYTES(a2),a2
        add.w   #16,d6
        dbf     d7,.strip

        lea     shots(pc),a4            ; sprites 4-6
        lea     shot_sprites(pc),a2
        moveq   #SHOTS-1,d7
.shot:  lea     null_sprite(pc),a0
        tst.w   (a4)
        beq.s   .point
        move.l  a2,a0
        move.w  2(a4),d0
        move.w  4(a4),d1
        moveq   #SHOT_H,d2
        moveq   #0,d3
        bsr     set_sprite
.point: bsr     point_sprite
        addq.l  #SHOT_SIZE,a4
        lea     SHOT_SPRITE(a2),a2
        dbf     d7,.shot
        lea     null_sprite(pc),a0      ; sprite 7: nothing
        bra     point_sprite

; A sprite's position words. a0 = its list, d0 = x, d1 = y (on the display), d2 = height,
; d3 = $80 to attach it to the sprite before it.
;   SPRxPOS = VSTART bits 0-7 | HSTART bits 1-8
;   SPRxCTL = VSTOP bits 0-7 | ATTACH | VSTART bit 8 | VSTOP bit 8 | HSTART bit 0
set_sprite:
        movem.l d0-d1/d4-d5,-(sp)
        add.w   #SPRITE_X0,d0           ; HSTART, 9 bits
        add.w   #FIRST_LINE,d1          ; VSTART, 9 bits
        move.w  d1,d4
        add.w   d2,d4                   ; VSTOP: the line after the last
        move.w  d4,d5
        lsl.w   #8,d5
        or.b    d3,d5
        btst    #8,d1
        beq.s   .v8
        bset    #2,d5
.v8:    btst    #8,d4
        beq.s   .e8
        bset    #1,d5
.e8:    btst    #0,d0
        beq.s   .h0
        bset    #0,d5
.h0:    move.w  d5,2(a0)                ; SPRxCTL
        lsl.w   #8,d1
        lsr.w   #1,d0
        move.b  d0,d1
        move.w  d1,(a0)                 ; SPRxPOS
        movem.l (sp)+,d0-d1/d4-d5
        rts

; Point the next sprite channel's copper pointer (a3) at a0's list.
point_sprite:
        move.l  a0,d4
        swap    d4
        move.w  d4,(a3)                 ; SPRxPTH
        swap    d4
        move.w  d4,4(a3)                ; SPRxPTL
        addq.l  #8,a3
        rts

; ---------------------------------------------------------------------------
; Point the copper list at the view, for both playfields: bitplane pointers at the right
; column, and BPLCON1's delays for the pixels in between.
;   x      = the layer's position in pixels (the back's is the front's / 4)
;   column = x / 16          the DMA starts at column (column mod columns-before-it-repeats)
;   delay  = 15 - x mod 16   the picture moves right by the delay: more x, less delay
; The pointers sit in the copper list in plane order: BPL1 (front 0), BPL2 (back 0),
; BPL3 (front 1), ... so each playfield's are 16 bytes apart.
scroll_copper:
        move.l  view_x(pc),d0
        lsr.l   #3,d0                   ; 1/8 pixels -> pixels
        bsr.s   .delay
        move.w  d2,d5                   ; front delay: BPLCON1 bits 0-3
        lsr.l   #4,d0                   ; pixels -> column
        divu    #RING,d0                ; remainder in the high word
        swap    d0
        add.w   d0,d0                   ; 2 bytes a column
        move.l  screen_at(pc),a1
        adda.w  d0,a1
        lea     cop_planes+2(pc),a0     ; BPL1PT
        move.l  #PLANE_W,d3
        bsr.s   .pointers

        move.l  view_x(pc),d0
        lsr.l   #3+BACK_SHIFT,d0        ; the back's position in pixels
        bsr.s   .delay
        lsl.w   #4,d2                   ; back delay: BPLCON1 bits 4-7
        or.w    d2,d5
        lsr.l   #4,d0
        divu    #BACK_COLS,d0
        swap    d0
        add.w   d0,d0
        move.l  back_at(pc),a1
        adda.w  d0,a1
        lea     cop_planes+8+2(pc),a0   ; BPL2PT
        move.l  #BACK_PLANE_W,d3
        bsr.s   .pointers

        lea     cop_scroll+2(pc),a0
        move.w  d5,(a0)
        rts

.delay: moveq   #15,d1                  ; d2 = 15 - (d0 mod 16)
        and.w   d0,d1
        moveq   #15,d2
        sub.w   d1,d2
        rts

.pointers:                              ; a1 = plane 0's first word, d3 = bytes to the next plane
        move.l  a1,d1
        moveq   #PLANES-1,d7
.plane: swap    d1
        move.w  d1,(a0)                 ; BPLxPTH: the high word
        swap    d1
        move.w  d1,4(a0)                ; BPLxPTL: the low word
        lea     16(a0),a0               ; this playfield's next pointer (skip the other's)
        add.l   d3,d1
        dbf     d7,.plane
        rts

; ---------------------------------------------------------------------------
; The ring holds world columns view_col .. view_col+21. When the view's column changes,
; draw the column that has come into the ring: going right the new one at the far end
; (+21, still out of sight), going left the new first one (drawn ahead of the beam).
catch_up:
        move.l  view_x(pc),d0
        lsr.l   #3+4,d0                 ; the view's column now
        move.l  view_col(pc),d1
        cmp.l   d1,d0
        beq.s   .done
        bgt.s   .right
        subq.l  #1,d1
        move.l  d1,d0
        bra.s   .draw
.right: addq.l  #1,d1
        move.l  d1,d0
        add.l   #RING-1,d0
.draw:  lea     view_col(pc),a0
        move.l  d1,(a0)
        bsr.s   draw_column
        bra.s   catch_up                ; until the ring is up to date
.done:  rts

; ---------------------------------------------------------------------------
; Draw world column d0 (16 tiles) into both copies of its ring column.
draw_column:
        move.l  d0,d1
        divu    #RING,d1
        swap    d1                      ; ring column
        add.w   d1,d1
        move.l  screen_at(pc),a1
        adda.w  d1,a1                   ; the column's top line, plane 0, first copy
        divu    #MAP_W,d0
        swap    d0                      ; the level loops: map column = column mod MAP_W
        lsl.w   #4,d0                   ; 16 bytes a map column
        lea     map(pc),a2
        adda.w  d0,a2
        lea     tiles(pc),a3
        moveq   #MAP_H-1,d7
.row:   moveq   #0,d3
        move.b  (a2)+,d3                ; tile number
        mulu    #TILE_BYTES,d3
        lea     (a3,d3.l),a0
        move.l  a1,a4
        moveq   #TILE-1,d6
.line:  move.w  (a0)+,d4                ; plane 0
        move.w  d4,(a4)
        move.w  d4,RING*2(a4)           ; the second copy, 44 bytes on
        move.w  (a0)+,d4                ; plane 1
        move.w  d4,PLANE_W(a4)
        move.w  d4,PLANE_W+RING*2(a4)
        move.w  (a0)+,d4                ; plane 2
        move.w  d4,PLANE_W*2(a4)
        move.w  d4,PLANE_W*2+RING*2(a4)
        lea     LINE_W(a4),a4
        dbf     d6,.line
        lea     LINE_W*TILE(a1),a1      ; the next row of tiles
        dbf     d7,.row
        rts

; ---------------------------------------------------------------------------
; The copper list: the display set-up (fixed, below), the tile colours, then for each display
; line a WAIT and a COLOR00 for the sky behind the tiles (as in step 0).
; Each line: a spare instruction (a no-op, or the "end of line 255" wait), WAIT, MOVE COLOR00.
COP_LINE        = 12

build_copper:
        lea     tile_palette+2(pc),a0   ; front colours 1-7 (0 is see-through)
        lea     cop_colours+2(pc),a1
        moveq   #7-1,d7
.col:   move.w  (a0)+,(a1)
        addq.l  #4,a1
        dbf     d7,.col
        lea     back_palette+2(pc),a0   ; back colours 9-15 (8 is see-through)
        lea     cop_back_colours+2(pc),a1
        moveq   #7-1,d7
.bcol:  move.w  (a0)+,(a1)
        addq.l  #4,a1
        dbf     d7,.bcol
        lea     ship_palette+2(pc),a0   ; sprite colours 17-31
        lea     cop_sprite_colours+2(pc),a1
        moveq   #15-1,d7
.scol:  move.w  (a0)+,(a1)
        addq.l  #4,a1
        dbf     d7,.scol

        lea     cop_lines(pc),a0
        lea     sky(pc),a1
        move.w  #FIRST_LINE,d0
        moveq   #0,d2                   ; display line 0-255
        move.w  #LINES-1,d7
.line:  cmp.w   #$100,d0
        bne.s   .spare
        move.l  #$ffdffffe,(a0)+        ; wait for the end of line 255
        bra.s   .wait
.spare: move.l  #$01fe0000,(a0)+        ; $1fe is no register: a copper no-op
.wait:  move.w  d0,d1
        lsl.w   #8,d1                   ; line in the high byte (bit 8 falls off)
        or.w    #$07,d1
        move.w  d1,(a0)+
        move.w  #$fffe,(a0)+
        move.w  #$0180,(a0)+            ; COLOR00 = the sky, 8 lines per colour
        move.w  d2,d1
        lsr.w   #3,d1
        add.w   d1,d1
        move.w  (a1,d1.w),(a0)+
        addq.w  #1,d0
        addq.w  #1,d2
        dbf     d7,.line
        rts

; ---------------------------------------------------------------------------
back_at:        dc.l    0               ; the back picture's address
screen_at:      dc.l    0               ; the front screen's address
view_x:         dc.l    0               ; the view's left edge, in 1/8 pixels
view_col:       dc.l    0               ; the ring's first world column
speed:          dc.w    0               ; 1/8 pixels per frame, + = right
frame:          dc.w    0               ; counts frames
facing:         dc.w    0               ; 0 = right, 1 = left
ship_x:         dc.w    SHIP_X_RIGHT    ; on the display
ship_y:         dc.w    120
fire_wait:      dc.w    0               ; frames until the next shot
shots:          dcb.b   SHOTS*SHOT_SIZE,0

; Colours are 12 bits, $0RGB, 16 steps per gun.
sky:    ; 32 colours, top to bottom: deep space, blue, violet (darker than step 0's: it's behind)
        dc.w    $000,$000,$001,$001,$001,$002,$002,$002
        dc.w    $003,$003,$013,$013,$014,$114,$114,$115
        dc.w    $215,$215,$225,$315,$325,$325,$425,$424
        dc.w    $534,$534,$634,$643,$743,$753,$853,$863

tiles:          incbin  "gen/tiles.bin" ; png2tiles.py: art/tiles.png
tile_palette:   incbin  "gen/tiles_pal.bin"
map:            incbin  "gen/map.bin"   ; map2bin.py: art/map.txt
back_palette:   incbin  "gen/back_pal.bin"
ship_palette:   incbin  "gen/ship_pal.bin"
        even

; Sprite lists (sprite DMA reads these, so they live in chip memory like everything here).
ship_sprites:   incbin  "gen/ship.bin"  ; png2sprite.py: art/ship.png, then mirrored
shot_sprites:                           ; 3 shots: position words, 2 lines, the end
        rept    SHOTS
        dc.w    0,0                     ; SPRxPOS, SPRxCTL (update_sprites)
        dc.w    $3ffc,$0ff0             ; DATA, DATB: colour 1 at the ends, 3 in the middle
        dc.w    $3ffc,$0ff0
        dc.w    0,0
        endr
null_sprite:    dc.w    0,0             ; a sprite that ends before it begins

copper:
        dc.w    $008e,$2c81             ; DIWSTRT: the display window, PAL 320x256
        dc.w    $0090,$2cc1             ; DIWSTOP
        dc.w    $0092,$0030             ; DDFSTRT: fetch from one word early (for the delay)
        dc.w    $0094,$00d0             ; DDFSTOP: 21 words a line
        dc.w    $0100,(PLANES*2<<12)|$600 ; BPLCON0: 6 planes, DBLPF (dual playfield), colour on
        dc.w    $0104,$0024             ; BPLCON2: sprites in front of both playfields,
                                        ; playfield 1 (the front) in front of 2
        dc.w    $0108,MODULO            ; BPL1MOD: odd planes (front) skip to their next line
        dc.w    $010a,BACK_MODULO       ; BPL2MOD: even planes (back)
cop_scroll:
        dc.w    $0102,$0000             ; BPLCON1: the delay (scroll_copper)
cop_planes:
        dc.w    $00e0,0,$00e2,0         ; BPL1PTH/L: front plane 0 (scroll_copper)
        dc.w    $00e4,0,$00e6,0         ; BPL2PTH/L: back plane 0
        dc.w    $00e8,0,$00ea,0         ; BPL3PTH/L: front plane 1
        dc.w    $00ec,0,$00ee,0         ; BPL4PTH/L: back plane 1
        dc.w    $00f0,0,$00f2,0         ; BPL5PTH/L: front plane 2
        dc.w    $00f4,0,$00f6,0         ; BPL6PTH/L: back plane 2
cop_sprites:
        dc.w    $0120,0,$0122,0         ; SPR0PTH/L (update_sprites)
        dc.w    $0124,0,$0126,0
        dc.w    $0128,0,$012a,0
        dc.w    $012c,0,$012e,0
        dc.w    $0130,0,$0132,0
        dc.w    $0134,0,$0136,0
        dc.w    $0138,0,$013a,0
        dc.w    $013c,0,$013e,0         ; SPR7PTH/L
cop_colours:
        dc.w    $0182,0,$0184,0,$0186,0,$0188,0 ; COLOR01-07 (build_copper)
        dc.w    $018a,0,$018c,0,$018e,0
cop_back_colours:
        dc.w    $0192,0,$0194,0,$0196,0,$0198,0 ; COLOR09-15 (build_copper)
        dc.w    $019a,0,$019c,0,$019e,0
cop_sprite_colours:
        dc.w    $01a2,0,$01a4,0,$01a6,0,$01a8,0 ; COLOR17-31 (build_copper)
        dc.w    $01aa,0,$01ac,0,$01ae,0,$01b0,0
        dc.w    $01b2,0,$01b4,0,$01b6,0,$01b8,0
        dc.w    $01ba,0,$01bc,0,$01be,0
        dc.w    $0180,$0000             ; COLOR00 black above the display
cop_lines:
        dcb.b   LINES*COP_LINE,0        ; the sky (build_copper)
        dc.w    $2c07,$fffe             ; after the last line (300 = $12c)...
        dc.w    $0180,$0000             ; ...black again
        dc.w    $ffff,$fffe             ; end: wait for a line that never comes

; The back picture goes last: it is 95 KB, and pc-relative addresses only reach 32 KB, so
; nothing else should have to reach past it. Its address (and the screen's) is worked out
; once at the start, into back_at and screen_at.
        even
back:           incbin  "gen/back.bin"  ; png2bitmap.py: art/back.png, 3 planes interleaved

; The last long: how much cleared memory this program wants straight after itself.
; mkadf.py hands it to the bootblock, which allocates it along with the program.
        dc.l    BSS_SIZE
screen:                                 ; = the first byte after the program: SCREEN_SIZE bytes
