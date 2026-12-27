; main.s: Wasteroids for the Amiga 500. Step 7: levels, loaded off the disk as the game goes
; (open space, then the asteroid belt), on top of step 6's title, three ships, GAME OVER, the
; Dilettante launching Sparrow One into each wave and taking it back aboard, and the memos.
;
; The bootblock (boot.s) loaded this file into chip memory and jumped to its first byte,
; with BSS_SIZE bytes of cleared memory straight after it (the screens live there).
; From here on the OS is gone: we drive the custom chips ourselves.
;
; What it shows: a level of 16x16 tiles (the belt's: art/levels/belt/tiles.png, map.txt) scrolling
; sideways, one pixel at a time, at 50 frames a second. Behind it a painted picture
; (art/levels/belt/back.png: stars, distant rocks, the Dilettante far off) scrolls at a quarter of the speed,
; and behind both the copper sky from step 0 shows wherever the two are see-through.
; In front of it all flies Sparrow One (art/ship.png), made of hardware sprites.
; Joystick (port 2): left/right turns the ship that way and thrusts (with nothing held it
; coasts to a stop), up/down climbs and dives, fire shoots.
; Rocks drift through the belt (art/rock_big.png): shoot a big one and it splits into two small
; ones (art/rock_small.png) that fly off diagonally; shoot a small one and it explodes
; (art/boom.png). They come in waves (art/waves.txt); the counter at the top left shows the
; wave and the hits left in it.
; Fly into the terrain or a rock and the ship explodes; a moment later it comes back, flashing,
; and rocks can't hurt it until it stops.
;
; HOW THE ROCKS ARE DRAWN: BLITTER OBJECTS (BOBS)
; The rocks are drawn into the front playfield's memory by the BLITTER, the chip that copies
; and combines blocks of memory while the CPU gets on with other things. Each rock has a
; picture and a MASK (1 where the rock is). The blitter's four channels read the mask (A),
; the picture (B) and the screen (C), and write the screen (D) with
;     D = (A and B) or (not A and C)       minterm $CA, the "cookie cut"
; shifting A and B right by 0-15 pixels on the way, so a rock can sit at any pixel. Before
; that, the background under the rock is copied away (A -> D), and next time it is pasted
; back, so the tiles come back when the rock moves on.
; Because the screen is interleaved, one blit does all 3 planes: each plane line is a row.
;
; DOUBLE BUFFERING
; Drawing a rock where the beam is showing it would flicker. So there are two front screens:
; one on show while the next frame is drawn into the other, and at the vertical blank they
; swap. Each screen keeps its own scroll ring (the columns it has drawn) and its own list of
; backgrounds to paste back. The order of drawing a frame matters: paste the old backgrounds
; back (newest first), then draw new columns, then save backgrounds and cut the rocks in.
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
; A sprite can be used again further down the screen once it has ended: its list just goes on
; with new position words. So sprites 4-6 first show the counter at the top (lines 2-8),
; then the shots, which never go above line 11.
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
; The back is pointed at band by band: 32 bands of 8 lines. Before each band (at the end of the
; line above, once bitplane DMA is done with it) the copper writes the back's 3 plane pointers and
; BPLCON1 again, so each band can show any 8 lines of the back picture at its own speed. The belt
; shows its picture whole, every band at 1/4 speed. Open space shows one 640x64 strip of stars
; in 32 bands at 1/16 to 8/16 speed: far stars crawl, near ones hurry, from 24 KB instead of 95.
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

        include "level.i"               ; LV_...: what a level file holds (src/levels/*.s)
        include "gen/ship.i"            ; SHIP_W, SHIP_H, SHIP_SPRITES, SHIP_BYTES
        include "gen/rock_big.i"        ; BIG_W, BIG_H, BIG_FRAMES, BIG_WORDS, BIG_BYTES
        include "gen/rock_small.i"      ; SMALL_...
        include "gen/boom.i"            ; BOOM_...
        include "gen/waves.i"           ; WAVES: lines in art/waves.txt
        ifd     NO_SOUND                ; (silent: no tune either)
NO_MUSIC        = 1
        endif
        include "gen/snd_shot.i"        ; SND_SHOT_LEN (words), SND_SHOT_PER: wav2sample.py
        include "gen/snd_split.i"
        include "gen/snd_boom.i"
        include "gen/snd_crash.i"
        include "gen/snd_squelch.i"
        include "gen/title.i"           ; TITLE_W, TITLE_H, TITLE_PLANES: iff2bitmap.py
        include "gen/dilettante.i"      ; DIL_W, DIL_H, DIL_WORDS, DIL_BYTES: png2bob.py
        include "gen/memo.i"            ; MEMO_W, MEMO_H, MEMO_PLANES: the memo's picture
        include "gen/memos.i"           ; MEMO_COLS, MEMO_LINES, END_LINES: memos2bin.py
        include "gen/ending.i"          ; END_W, END_H, END_PLANES: the ending's picture
        include "gen/disk.i"            ; DISK_<file>_BLOCK, _BLOCKS: mkadf.py --layout
        ifd     DEMO                    ; demo build (for videos): the autopilot aims at the rocks
AUTOPLAY        = 1                     ; and keeps its ships, the title shows for 8 s
TITLE_AUTO      = 1
        endif
        ifd     AUTOPLAY                ; (test builds go straight into the game,
        ifnd    TITLE_AUTO              ; unless TITLE_AUTO: the title leaves by itself)
NO_TITLE        = 1
        endif
        endif
TITLE_ROW       = TITLE_W/8             ; bytes in a line of one plane of the title

CUSTOM          = $dff000               ; the custom chips' registers, offsets below
DMACONR         = $002
BLTCON0         = $040                  ; the blitter: channels used + minterm (+ A's shift)
BLTCON1         = $042                  ; B's shift
BLTAFWM         = $044                  ; masks for A's first and last word of each row
BLTCPT          = $048                  ; channel pointers
BLTBPT          = $04c
BLTAPT          = $050
BLTDPT          = $054
BLTSIZE         = $058                  ; rows << 6 | words per row: writing it starts the blit
BLTCMOD         = $060                  ; modulos: bytes to skip from a row's end to the next
BLTBMOD         = $062
BLTAMOD         = $064
BLTDMOD         = $066
VPOSR           = $004                  ; + VHPOSR at $006: the beam's position
JOY1DAT         = $00c                  ; joystick in port 2
INTENA          = $09a
INTREQ          = $09c
DMACON          = $096
AUD0LC          = $0a0                  ; Paula's channel 0; each next channel $10 on:
AUD_LEN         = 4                     ;   + the length in words
AUD_PER         = 6                     ;   + the period (colour clocks a sample)
AUD_VOL         = 8                     ;   + the volume, 0-64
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


SCREEN_SIZE     = LINE_W*LINES          ; 67,584 bytes
SCREEN_PAD      = LINE_W                ; a spare line above and below each screen: a rock
                                        ; half off the edge may touch a word outside
SCREEN_STRIDE   = SCREEN_PAD+SCREEN_SIZE+SCREEN_PAD
MAX_BOBS        = 12                    ; rocks and explosions on a screen at once
SAVE_MAX        = BIG_WORDS*2*BIG_H*PLANES ; the background under the biggest bob
DIL_SAVE        = DIL_WORDS*2*DIL_H*PLANES ; ... and under the Dilettante
SAVES_SIZE      = MAX_BOBS*SAVE_MAX+DIL_SAVE
LEVEL_AT        = 2*SCREEN_STRIDE+2*SAVES_SIZE ; the level's memory: after the screens and saves
LEVEL_SIZE      set DISK_SPACE_BLOCKS*512 ; ...as big as the biggest level file
        ifgt    DISK_BELT_BLOCKS*512-LEVEL_SIZE
LEVEL_SIZE      set DISK_BELT_BLOCKS*512
        endif
        ifgt    DISK_PLANET_BLOCKS*512-LEVEL_SIZE
LEVEL_SIZE      set DISK_PLANET_BLOCKS*512
        endif
BSS_SIZE        = LEVEL_AT+LEVEL_SIZE   ; cleared memory after the program (see the end)

; A screen's bookkeeping (two of them, at scrs)
SCR_BASE        = 0                     ; .l its memory
SCR_COL         = 4                     ; .l the ring's first world column
SCR_VIEW        = 8                     ; .l the view it was last drawn at (1/8 pixels)
SCR_SAVES       = 12                    ; .l where its saved backgrounds go
SCR_COUNT       = 16                    ; .w bobs drawn, to paste back
SCR_NEXT        = 18                    ; .l where the next background saved goes
SCR_LIST        = 22                    ; per bob: screen address .l, saved at .l (0: nothing was
                                        ; behind it, it's cleared instead), BLTSIZE .w, modulo .w
SCR_ENTRY       = 12
SCR_RING        = SCR_LIST+MAX_BOBS*SCR_ENTRY ; .w per ring column: the map column it holds
SCR_SIZE        = SCR_RING+RING*2       ; (-1: unknown, fill_ring)

; A rock (also a small rock, or an explosion)
ROCK_TYPE       = 0                     ; .w 0 = free, BIG, SMALL, BOOM
ROCK_X          = 2                     ; .l x in the level, 1/8 pixels, 0 to LEVEL_W*8
ROCK_Y          = 6                     ; .w y on the display, 1/8 pixels
ROCK_VX         = 8                     ; .w speed, 1/8 pixels per frame
ROCK_VY         = 10                    ; .w
ROCK_T          = 12                    ; .w an explosion's age in frames
ROCK_DX         = 14                    ; .w its x on the display, as move_rocks left it
ROCK_SIZE       = 16
MAX_ROCKS       = MAX_BOBS
BIG             = 1
SMALL           = 2
BOOM            = 3
ROCK_TOP        = 8                     ; big rocks bounce between this and as far from the bottom
SPLIT_VX        = 16                    ; the halves fly off at 2 pixels a frame along the shot...
        ifd     TEST_ROCKS
SPLIT_VY        = 1                     ; test build: the halves stay on the line of fire
        else
SPLIT_VY        = 12                    ; ...and 1.5 up or down
        endif
BOOM_TICKS      = 4                     ; frames per explosion frame
BIG_FAR         = 160                   ; a big rock this far off the display is let go
ROCK_EDGE       = 3                     ; the ship touches a rock this far inside its square
DEAD_TIME       = 50                    ; frames from the ship exploding to it coming back
SAFE_TIME       = 100                   ; frames it flashes after, and rocks can't hurt it
        ifd     ONE_LIFE                ; (test build: game over at the first crash)
LIVES           = 1
        else
LIVES           = 3                     ; ships at the start of a game
        endif
OVER_TIME       = 250                   ; frames GAME OVER shows before the title comes back

; The wave under way (at wv)
WV_NUM          = 0                     ; .w its number, from 1
WV_ROCKS        = 2                     ; .w big rocks in it (art/waves.txt)
WV_ONCE         = 4                     ; .w big rocks about at once
WV_SPEED        = 6                     ; .w top drift speed, 1/8 pixels per frame
WV_SPAWNED      = 8                     ; .w big rocks sent in so far
WV_LEFT         = 10                    ; .w hits left, for the counter
WV_SIZE         = 12

; The Dilettante's visits: it launches the ship at a wave's start and takes it back aboard at
; the end. Its picture (art/dilettante.png, tools/dilettante.py) faces right: the docking bay
; is in its stern, the launch tube under its nose. Its x is on the display, not in the level.
DIL_Y           = 124                   ; its top line on the display (clear sky: map rows 8-9)
DIL_BAY_X       = 6                     ; the bay's left edge, in the picture
DIL_BAY_Y       = 14                    ; the ship's top line, to fly into it
DIL_TUBE_X      = 118                   ; the ship's left edge waiting in the tube
DIL_TUBE_Y      = 18                    ; its top line there
DIL_OUT_X       = 166                   ; its left edge once it's out, clear of the nose
DOCK_X          = 112                   ; where it waits for the ship at a wave's end
LAUNCH_X        = 16                    ; where it launches the ship from
DIL_OFF         = -DIL_W-16             ; off the left edge
DOCK_SLIDE      = 2                     ; pixels per frame the ship slides in or out
CRUISE          = 3*8                   ; the speed it all flies at, 1/8 pixels per frame
DOCK_PAUSE      = 75                    ; frames between the two visits: WAVE n on show
DK_PLAY         = 0                     ; dock: the player flies
DK_COME         = 1                     ; the wave's over: it comes in ahead, the ship lines up
DK_IN           = 2                     ; the ship slides into the bay
DK_AWAY         = 3                     ; it speeds off ahead, the ship aboard
DK_PAUSE        = 4                     ; WAVE n
DK_BACK         = 5                     ; it comes in from behind, the ship in the tube
DK_OUT          = 6                     ; the ship slides out
DK_DROP         = 7                     ; the player flies; it falls back behind and is gone

; A picture page: a picture and a text panel below it typing out, its own copper list. The
; captain's memo (MEMO_H lines of picture) and the ending (END_H: half the screen, a taller panel).
; Both pictures come off the disk into screen 0's memory, and the panel is the memory after the
; picture (nothing on that screen is needed while a picture shows).
MEMO_ROW        = MEMO_W/8              ; bytes per line of a plane
PIC_LINE        = MEMO_ROW*MEMO_PLANES  ; bytes per line of a picture, all planes
TEXT_HEAD_Y     = 6                     ; the heading's top line in the panel
TEXT_BODY_Y     = 20                    ; the text's first line...
TEXT_GAP        = 10                    ; ...and from one line to the next
TEXT_BG         = $0112                 ; its colours: dark blue, an amber heading, pale text
TEXT_HEAD       = $0fa2
TEXT_INK        = $0ddc
MEMO_TYPE       = 2                     ; frames per letter as it types out
MEMO_WAIT       = 500                   ; frames it stays once typed, if fire isn't pressed
        ifgt    TEXT_BODY_Y+(MEMO_LINES-2)*TEXT_GAP+8-(LINES-MEMO_H)
        fail    "the memo's lines don't fit in the panel"
        endif
        ifgt    TEXT_BODY_Y+(END_LINES-2)*TEXT_GAP+8-(LINES-END_H)
        fail    "the ending's lines don't fit in its panel"
        endif
        ifne    (END_W-MEMO_W)|(END_PLANES-MEMO_PLANES)
        fail    "the ending's picture is drawn like the memo's: as wide, as many planes"
        endif
        ifd     WIN_AT                  ; test build: an earlier last wave (-DWIN_AT=1)
WIN_WAVE        = WIN_AT
        else
WIN_WAVE        = 8                     ; the last wave: once it's cleared, the ending
        endif
PG_BLOCK        = 0                     ; a picture page (memo_page, end_page): .w its disk block,
PG_BLOCKS       = 2                     ; .w blocks,
PG_H            = 4                     ; .w lines of picture,
PG_PAL          = 6                     ; .l its palette, from sfx_table (past a pc-relative reach)

        ifne    SHIP_W-32
        fail    "ship_terrain expects a 32 pixel wide ship (one long of mask per line)"
        endif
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

; Sounds: an entry of sfx_table each (SFX_ENTRY bytes): the sample's offset from the table.l,
; length.w, period.w, volume.w, channel.w, frames.w. Effects use channels 2 and 3 only: the
; music's melody and bass stay on 0 and 1. Channels 0 and 3 are heard left, 1 and 2 right.
SFX_SHOT        = 0
SFX_SPLIT       = 1
SFX_BOOM        = 2
SFX_CRASH       = 3
SFX_SQUELCH     = 4
SFX_ENTRY       = 16                    ; + frames it plays (from length and period), + spare
FRAME_CLOCKS    = 3546895/50            ; colour clocks in a PAL frame
SV_STARTED      = 0                     ; sfx_vars
SV_LINE         = 2
SV_WISH         = 4
SV_ON           = 6
SV_WANT         = 8
SV_LEFT         = 16
SV_REP          = 24
COUNTER_X       = 8                     ; the counter: where on the display
COUNTER_Y       = 2
COUNTER_H       = 7                     ; lines (the font's height)
COUNTER_GAP     = 24                    ; pixels from one sprite of it to the next
MSG_X           = (VIS_W-21)/2          ; a message (GAME OVER, WAVE n): two rows of 4 letters
MSG_Y           = 88                    ; (above the Dilettante's band)
MSG_ROW         = 10                    ; lines from one row to the next
MSG_LIST        = 2*(4+COUNTER_H*4)+4   ; bytes of one sprite's message list
SHOT_LIST       = 4+COUNTER_H*4         ; a shot's own position words: after the counter's
SHOT_SPRITE     = SHOT_LIST+(2+SHOT_H*2+2)*2 ; bytes of a shot sprite's whole list
        ifgt    COUNTER_Y+COUNTER_H+2-(SHIP_TOP+SHIP_GUN_Y)
        fail    "a shot could start before the counter on its sprite has ended"
        endif

; Wait for the blitter to finish its blit (DMACONR bit 14, BBUSY, is bit 6 of the high byte).
WAITBLIT macro
        tst.b   DMACONR(a6)             ; early Agnus chips can get the first test wrong
.wb\@:  btst    #6,DMACONR(a6)
        bne.s   .wb\@
        endm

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

        ifd     DEBUG_TRAPS             ; test build: a crash shows where it happened
        lea     trap_bus(pc),a0
        move.l  a0,$08.w                ; bus error
        lea     trap_address(pc),a0
        move.l  a0,$0c.w                ; address error
        lea     trap_other(pc),a0       ; illegal, divide by 0, CHK, TRAPV, privilege, trace,
        lea     $10.w,a1                ; line A, line F
        moveq   #8-1,d0
.vec:   move.l  a0,(a1)+
        dbf     d0,.vec
        endif

        lea     start(pc),a0            ; the cleared memory after the program: 2 screens,
        move.l  a0,d0                   ; then 2 save areas, then the level (the start + a
        add.l   #bss_start-start,d0     ; fixed distance: the code stays position independent)
        lea     scrs(pc),a5
        move.l  d0,d1
        add.l   #SCREEN_PAD,d1
        move.l  d1,SCR_BASE(a5)
        add.l   #SCREEN_STRIDE,d1
        move.l  d1,SCR_SIZE+SCR_BASE(a5)
        move.l  d0,d1
        add.l   #2*SCREEN_STRIDE,d1
        move.l  d1,SCR_SAVES(a5)
        move.l  d1,SCR_NEXT(a5)
        add.l   #SAVES_SIZE,d1
        move.l  d1,SCR_SIZE+SCR_SAVES(a5)
        move.l  d1,SCR_SIZE+SCR_NEXT(a5)

        ifnd    NO_TITLE
        bsr     title_show              ; the title picture shows while the game sets up
        endif
        move.w  #$8240,DMACON(a6)       ; the blitter now (it draws the columns)
        bsr     build_copper
        move.l  #START_X*8,d0           ; the view's position, in 1/8 pixels
        lea     view_x(pc),a0
        move.l  d0,(a0)                 ; (view_lx: once a level is in, level_setup)
        ifnd    NO_MUSIC
        lea     sfx_table(pc),a0        ; the tune starts with the game (it's past the
        add.l   #music-sfx_table,a0     ; reach of a pc-relative address)
        bsr     mod_init
        endif
        lea     frame_sound(pc),a0      ; from now on the tune plays on while the disk loads
        lea     tl_hook(pc),a1
        move.l  a0,(a1)
new_game:                               ; (game over comes back here, the title on show)
        ifd     NO_TITLE
        move.w  #$0100,DMACON(a6)       ; (no title: no picture while the level loads)
        endif
        moveq   #1,d0                   ; wave 1's level, loading while the title shows
        bsr     need_level
        ifnd    NO_TITLE
        bsr     title_wait              ; the theme plays over the title until fire
        endif
        ifd     TEST_END                ; test build: the ending first
        bsr     ending
        endif
        bsr     game_back               ; (the title borrowed screen 0's memory)
        bsr     reset_game              ; (wave 1 comes after its pause: WAVE 1 shows)
        bsr     update_sprites
        move.w  #$87e0,DMACON(a6)       ; SET + DMAEN (master) + BPLEN (bitplanes) + COPEN (copper)
                                        ; + BLTEN (blitter) + SPREN (sprites) + BLTPRI (the
                                        ; blitter goes first: the CPU only waits for it anyway)
        ifd     SHOW_LATE
        lea     tod_last(pc),a0
        move.b  $bfe801,(a0)
        endif

; The test build's second gauge (SHOW_LOAD), on the ships counter: the frame's share used up
; to probe LOAD_AT (10, the end of the logic, unless the build says another)
        ifd     SHOW_LOAD
        ifnd    LOAD_AT
LOAD_AT set     10
        endif
        endif
PROBE   macro
        ifd     SHOW_LOAD
        ifeq    LOAD_AT-\1
        lea     logic_max(pc),a0
        bsr     line_max
        endif
        endif
        endm

main_loop:
        bsr     wait_vblank
        ifd     SHOW_LATE               ; test build: count frames the loop didn't make in time
        move.b  $bfe801,d0              ; CIA-A's TOD low byte counts frames (vertical syncs)
        lea     tod_last(pc),a0
        move.b  d0,d1
        sub.b   (a0),d1                 ; frames since the last time round: 1 if on time
        move.b  d0,(a0)
        subq.b  #1,d1
        bls.s   .on_time
        lea     late(pc),a0
        ext.w   d1
        add.w   d1,(a0)
.on_time:
        moveq   #127,d0                 ; every 128 times round: show how many were missed
        and.w   frame(pc),d0
        bne.s   .shown
        lea     late(pc),a0
        move.w  (a0),2(a0)              ; late_shown
        clr.w   (a0)
.shown:
        endif
        bsr     show_screen             ; last frame's drawing goes on show (the copper list)...
        PROBE   1
        bsr     update_sprites          ; ...and the sprites where they were when it was drawn
        PROBE   2
        bsr     sound_frame             ; sounds asked for last frame: set up (sound_start below)
        PROBE   3
        bsr     read_joystick           ; then the next frame: the ship's speed and height,
        PROBE   4
        bsr     move_ship               ; the view moves on
        PROBE   5
        bsr     move_shots
        PROBE   6
        bsr     move_rocks
        PROBE   7
        bsr     hit_rocks
        PROBE   8
        bsr     check_ship
        PROBE   9
        bsr     run_wave
        PROBE   10
        move.w  won(pc),d0              ; the ending has been: the title
        bne     game_over
        move.w  over(pc),d0             ; GAME OVER on show: when its time is up, the title
        beq.s   .playing
        lea     over(pc),a0
        subq.w  #1,(a0)
        beq     game_over
.playing:
        bsr     sound_start             ; ...and they start, the frame's work done
        bsr     render                  ; and drawn into the screen not on show
        ifd     SHOW_LOAD               ; test build: how much of the frame that took
        bsr     load_gauge
        endif
        lea     frame(pc),a0
        addq.w  #1,(a0)
        bra     main_loop

        ifd     SHOW_LOAD
; The frame's work is done: the beam's line now, counted from VBLANK_LINE where it began, is the
; time it took. The most in each 128 frames shows, as a percentage of a frame (99 = all of it:
; a frame missed, or nearly).
load_gauge:
        lea     load_max(pc),a0
; a0 = a max and its shown value: the beam's line now, if more than the max so far, and every
; 128 frames the max, as a percentage of the frame, to be shown
line_max:
        move.l  VPOSR(a6),d0
        lsr.l   #8,d0
        and.w   #$1ff,d0                ; the line, 0-312
        sub.w   #VBLANK_LINE,d0
        bpl.s   .wrapped
        add.w   #313,d0                 ; (past the frame's end and round again)
.wrapped:
        cmp.w   (a0),d0
        bls.s   .less
        move.w  d0,(a0)
.less:  moveq   #127,d0
        and.w   frame(pc),d0
        bne.s   .done
        move.w  (a0),d0                 ; every 128: the most, in hundredths of 313 lines
        clr.w   (a0)
        mulu    #100,d0
        divu    #313,d0
        move.w  d0,2(a0)                ; shown
.done:  rts
        endif

        ifd     DEBUG_TRAPS
; A crash: no more DMA, and the screen shows what and where, over and over. The top band is the
; kind (red bus error, yellow address error, blue other); below it 20 stripes, one per bit of
; the crashing instruction's distance from start, bit 19 first: light = 1, dark = 0.
trap_bus:
        move.w  #$f00,d6
        move.l  10(sp),d7               ; bus and address errors push 8 more bytes first
        bra.s   trap_show
trap_address:
        move.w  #$ff0,d6
        move.l  10(sp),d7
        bra.s   trap_show
trap_other:
        move.w  #$00f,d6
        move.l  2(sp),d7
trap_show:
        lea     CUSTOM,a6
        move.w  #$7fff,DMACON(a6)
        move.w  #$7fff,INTENA(a6)
        lea     start(pc),a0
        sub.l   a0,d7
.frame: move.l  VPOSR(a6),d0            ; wait for line 20
        and.l   #$1ff00,d0
        cmp.l   #20<<8,d0
        bne.s   .frame
        move.w  d6,$180(a6)
        moveq   #19,d5                  ; then a stripe of 10 lines per bit
        move.w  #40,d4
.bit:   move.l  VPOSR(a6),d0
        and.l   #$1ff00,d0
        lsr.l   #8,d0
        cmp.w   d4,d0
        bne.s   .bit
        move.w  #$222,d1
        btst    d5,d7
        beq.s   .set
        move.w  #$eee,d1
.set:   move.w  d1,$180(a6)
        add.w   #10,d4
        dbf     d5,.bit
        bra.s   .frame
        endif

; A screen's whole ring of columns at the view (a5 = the screen).
fill_ring:
        move.l  SCR_SAVES(a5),SCR_NEXT(a5) ; (no bobs on it: nothing saved)
        lea     SCR_RING(a5),a0         ; what the ring holds: forgotten, so all of it is drawn
        moveq   #RING-1,d7
.forget:
        move.w  #-1,(a0)+
        dbf     d7,.forget
        move.l  view_x(pc),d0
        move.l  d0,SCR_VIEW(a5)
        lsr.l   #3+4,d0                 ; -> its first column
        move.l  d0,SCR_COL(a5)
        moveq   #RING-1,d7              ; the 21 on show + the next
.fill:  movem.l d0/d7,-(sp)
        bsr     draw_column
        movem.l (sp)+,d0/d7
        addq.l  #1,d0
        dbf     d7,.fill
        rts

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
; A new game: LIVES ships, no rocks or shots about, the wave count from 0 (next_wave makes it
; wave 1). The level's view stays where it was: the screens are already drawn there.
reset_game:
        lea     won(pc),a0
        clr.w   (a0)
        lea     lives(pc),a0
        move.w  #LIVES,(a0)
        lea     over(pc),a0
        clr.w   (a0)
        lea     dead(pc),a0
        clr.w   (a0)
        lea     safe(pc),a0
        clr.w   (a0)
        lea     fire_wait(pc),a0
        clr.w   (a0)
        lea     speed(pc),a0
        clr.w   (a0)
        lea     facing(pc),a0
        clr.w   (a0)
        lea     ship_x(pc),a0
        move.w  #SHIP_X_RIGHT,(a0)
        lea     ship_y(pc),a0
        move.w  #120,(a0)
        lea     rocks(pc),a0            ; (their pictures still on the screens come off at
        move.w  #MAX_ROCKS*ROCK_SIZE/2-1,d0 ; the next render: each screen keeps its own list)
.rocks: clr.w   (a0)+
        dbf     d0,.rocks
        lea     shots(pc),a0
        moveq   #SHOTS*SHOT_SIZE/2-1,d0
.shots: clr.w   (a0)+
        dbf     d0,.shots
        lea     wv(pc),a0
        moveq   #WV_SIZE/2-1,d0
.wave:  clr.w   (a0)+
        dbf     d0,.wave
        ifd     START_WAVE              ; (test build: the game starts at this wave)
        lea     wv(pc),a0
        move.w  #START_WAVE-1,WV_NUM(a0)
        endif
        lea     dock(pc),a0             ; wave 1: WAVE 1, then the Dilettante launches the ship
        move.w  #DK_PAUSE,(a0)
        lea     dock_t(pc),a0
        move.w  #DOCK_PAUSE,(a0)
        rts

; The last ship lost and GAME OVER shown: the title again (sprites off: they'd keep showing
; their last lines over it), the theme from the top, and a new game when fire is pressed.
game_over:
        ifnd    NO_TITLE
        bsr     sprites_off
        bsr     title_show
        ifnd    NO_MUSIC
        lea     sfx_table(pc),a0
        add.l   #music-sfx_table,a0
        bsr     mod_init
        endif
        endif
        bra     new_game

; Sprite DMA off, and all 8 sprites off: they'd keep showing their last data.
sprites_off:
        move.w  #$0020,DMACON(a6)
        moveq   #7,d0
        lea     SPR0CTL(a6),a0
.spr:   clr.w   (a0)
        addq.l  #8,a0
        dbf     d0,.spr
        rts

; ---------------------------------------------------------------------------
; The title: a 32-colour picture (art/title.iff, 5 planes) with a copper list of its own. It goes
; on show first, the game sets itself up behind it, then title_wait plays the tune until fire is
; pressed. The tune carries on into the game.
title_show:
        lea     title_cop_colours(pc),a1 ; black while it loads
        bsr     black_colours
        bsr     pic_buffers             ; a0 = where it goes (screen memory), a1 = track buffer
        move.l  a0,d0
        lea     title_cop_planes+2(pc),a1
        moveq   #TITLE_PLANES-1,d7
.plane: swap    d0
        move.w  d0,(a1)                 ; BPLxPTH
        swap    d0
        move.w  d0,4(a1)                ; BPLxPTL
        add.l   #TITLE_ROW,d0           ; interleaved: the next plane's line follows this one's
        addq.l  #8,a1
        dbf     d7,.plane
        bsr     wait_vblank
        move.w  #$0020,DMACON(a6)       ; no sprites
        lea     title_copper(pc),a0
        move.l  a0,COP1LC(a6)
        move.w  d0,COPJMP1(a6)
        move.w  #$8380,DMACON(a6)       ; SET + DMAEN + BPLEN + COPEN
        bsr     pic_buffers
        move.w  #DISK_TITLE_BLOCK,d0    ; off the disk
        move.w  #DISK_TITLE_BLOCKS,d1
        bsr     load_blocks
        lea     title_palette(pc),a0    ; and its colours
        lea     title_cop_colours(pc),a1
        bra     set_colours

; The 32 colour moves at a1 (COLOR00-31) all black.
black_colours:
        move.w  #$0180,d0
        moveq   #32-1,d7
.col:   move.w  d0,(a1)+
        clr.w   (a1)+
        addq.w  #2,d0
        dbf     d7,.col
        rts

; The 32 colour moves at a1 from the palette at a0, at the top of the next frame.
set_colours:
        bsr     wait_vblank
        move.w  #$0180,d0
        moveq   #32-1,d7
.col:   move.w  d0,(a1)+
        move.w  (a0)+,(a1)+
        addq.w  #2,d0
        dbf     d7,.col
        rts

; Where a picture off the disk goes: the game's screens, not on show while it is (a0 = screen
; 0's memory, a1 = screen 1's, for the track buffer). The game draws them again after.
pic_buffers:
        lea     start(pc),a0
        add.l   #bss_start-start,a0
        move.l  a0,a1
        add.l   #SCREEN_STRIDE,a1
        rts
        ifgt    DISK_TITLE_BLOCKS*512-SCREEN_STRIDE
        fail    "the title doesn't fit in a screen's memory"
        endif
        ifgt    DISK_MEMO_BLOCKS*512-MEMO_H*PIC_LINE
        fail    "the memo's picture file is longer than its picture: it would load over the panel"
        endif
        ifgt    DISK_END_BLOCKS*512-END_H*PIC_LINE
        fail    "the ending's picture file is longer than its picture: it would load over the panel"
        endif
        ifgt    MEMO_H*PIC_LINE+(LINES-MEMO_H)*MEMO_ROW-SCREEN_STRIDE
        fail    "the memo's picture and panel don't fit in a screen's memory"
        endif
        ifgt    END_H*PIC_LINE+(LINES-END_H)*MEMO_ROW-SCREEN_STRIDE
        fail    "the ending's picture and panel don't fit in a screen's memory"
        endif

; Back to the game from a picture (the title, a memo) that borrowed screen 0's memory: screen 1
; is drawn first while the picture is still on show, then the game's copper list goes on showing
; it, and screen 0 is drawn out of sight. (Drawn while on show, the old memory would show
; through for the few frames it takes.)
game_back:
        movem.l d0-d7/a0-a5,-(sp)
        lea     scrs+SCR_SIZE(pc),a5
        clr.w   SCR_COUNT(a5)
        bsr     fill_ring
        WAITBLIT
        lea     drawn(pc),a0            ; screen 1 drawn last: on show next
        move.w  #1,(a0)
        bsr     show_screen             ; its pointers in the copper list
        bsr     wait_vblank
        lea     copper(pc),a0
        move.l  a0,COP1LC(a6)
        move.w  d0,COPJMP1(a6)
        lea     scrs(pc),a5
        clr.w   SCR_COUNT(a5)
        bsr     fill_ring
        WAITBLIT
        movem.l (sp)+,d0-d7/a0-a5
        rts

; Both screens drawn again from the map at the view, no rocks on them.
fill_screens:
        movem.l d0-d7/a0-a5,-(sp)
        lea     scrs(pc),a5
        clr.w   SCR_COUNT(a5)
        bsr     fill_ring
        lea     SCR_SIZE(a5),a5
        clr.w   SCR_COUNT(a5)
        bsr     fill_ring
        WAITBLIT
        movem.l (sp)+,d0-d7/a0-a5
        rts

; tl_hook while loading: the frame's sound.
frame_sound:
        bsr     sound_frame
        bra     sound_start

title_wait:
        movem.l d0-d7/a0-a6,-(sp)
        ifd     DEMO
        move.w  #400,-(sp)
        else
        move.w  #150,-(sp)              ; (TITLE_AUTO test build: 3 s, then on without fire;
        endif
.loop:  bsr     wait_vblank             ; on the stack: the sound routines use every register)
        bsr     sound_frame             ; the tune, as in the game's loop
        bsr     sound_start
        ifd     TITLE_AUTO
        subq.w  #1,(sp)
        beq.s   .go
        endif
        btst    #7,CIAA_PRA             ; 0 = fire held
        bne.s   .loop
.go:    addq.l  #2,sp
        bsr     wait_vblank             ; the game's copper list goes in at the top of a frame
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; The captain's memo for wave d0, if art/memos.txt has one: the memo's picture (art/memo.iff)
; with a text panel below, the copper's own list like the title's. The lines type out; fire
; shows them all, fire again (or MEMO_WAIT frames) and the game comes back as it was. The tune
; plays on. A press counts only once fire has been let go, so a held fire can't skip it.
; If the wave is in another level, that level loads while the memo types out.
memo:
        movem.l d0-d7/a0-a6,-(sp)
        lea     memo_vars(pc),a4
        move.w  d0,MV_WAVE(a4)
        lea     sfx_table(pc),a2        ; the memos are past a pc-relative address's reach
        add.l   #memos-sfx_table,a2
        cmp.w   (a2),d0                 ; waves 1..count
        bhi     .none
        add.w   d0,d0
        move.w  (a2,d0.w),d0            ; its offset, 0 = none
        beq     .none
        lea     (a2,d0.w),a2
        lea     memo_page(pc),a3
        bsr     page_open

        lea     memo_hook(pc),a0        ; the level, if it's another, while the text types out
        lea     tl_hook(pc),a1
        move.l  a0,(a1)
        move.w  memo_vars+MV_WAVE(pc),d0
        bsr     need_level
        lea     frame_sound(pc),a0
        lea     tl_hook(pc),a1
        move.l  a0,(a1)
.frame: move.w  memo_vars+MV_CLOSE(pc),d0 ; then on until it's over
        bne.s   .close
        bsr     wait_vblank
        bsr     memo_hook
        bra.s   .frame
.close: bsr     game_back               ; the game again (the picture borrowed screen 0)
        move.w  #$8020,DMACON(a6)       ; sprites on
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

.none:  move.w  MV_WAVE(a4),d0          ; no memo: if the level changes, it loads with no
        bsr     level_of                ; picture on show, only the sky
        cmp.w   level_on(pc),d1
        beq.s   .out
        move.w  #$0100,DMACON(a6)       ; bitplanes off
        bsr     sprites_off
        move.w  MV_WAVE(a4),d0
        bsr     need_level
        bsr     fill_screens
        move.w  #$8120,DMACON(a6)
        bra.s   .out

; The ending, after the last wave: the crew at the coffee machine, their words typing out under
; it, the tune playing on. Over when fire is pressed (or after a while); the title comes next.
ending:
        movem.l d0-d7/a0-a6,-(sp)
        lea     sfx_table(pc),a2
        add.l   #memos-sfx_table,a2
        move.w  (a2),d0                 ; the ending's offset follows the waves'
        addq.w  #1,d0
        add.w   d0,d0
        move.w  (a2,d0.w),d0
        beq.s   .out                    ; (memos.txt has no @ end)
        lea     (a2,d0.w),a2
        lea     end_page(pc),a3
        bsr     page_open
.frame: move.w  memo_vars+MV_CLOSE(pc),d0
        bne.s   .out
        bsr     wait_vblank
        bsr     memo_hook
        bra.s   .frame
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; Put picture page a3 on show with text a2 (lines, each ended by a 0, one more 0 after the last)
; to type out: the panel cleared, the copper list pointed and fitted to the picture's height,
; the picture and its palette off the disk (the tune playing on).
page_open:
        lea     memo_vars(pc),a4
        move.l  a2,MV_TEXT(a4)
        clr.l   MV_ROW(a4)              ; row and column 0
        move.w  #MEMO_TYPE,MV_TICK(a4)
        move.w  #MEMO_WAIT,MV_WAIT(a4)
        move.w  #-1,MV_FIRE(a4)         ; as if held: it has to be let go first
        clr.l   MV_DONE(a4)             ; and MV_CLOSE
        bsr     pic_buffers             ; the picture's planes, interleaved, in screen memory
        move.w  PG_H(a3),d1
        mulu    #PIC_LINE,d1
        lea     (a0,d1.l),a1            ; the panel: right after it
        move.l  a1,MV_PANEL(a4)
        move.w  #LINES,d7               ; cleared: its lines x a plane's bytes, in longs
        sub.w   PG_H(a3),d7
        mulu    #MEMO_ROW/4,d7
        subq.w  #1,d7
.clear: clr.l   (a1)+
        dbf     d7,.clear
        move.l  a0,d0
        lea     memo_cop_planes+2(pc),a1
        moveq   #MEMO_PLANES-1,d7
.plane: swap    d0
        move.w  d0,(a1)
        swap    d0
        move.w  d0,4(a1)
        add.l   #MEMO_ROW,d0
        addq.l  #8,a1
        dbf     d7,.plane
        move.l  MV_PANEL(a4),d0         ; the panel's one plane
        lea     memo_cop_text+2(pc),a1
        swap    d0
        move.w  d0,(a1)
        swap    d0
        move.w  d0,4(a1)
        move.w  PG_H(a3),d0             ; the copper's waits, where this picture ends:
        add.w   #FIRST_LINE-1,d0        ; its last line, at the end of it, one plane from there
        lsl.w   #8,d0
        move.b  #$df,d0
        lea     memo_cop_split(pc),a1
        move.w  d0,(a1)
        move.w  PG_H(a3),d0             ; and the panel's ink, past the heading
        add.w   #FIRST_LINE+TEXT_HEAD_Y+10,d0
        lsl.w   #8,d0
        move.b  #$07,d0
        lea     memo_cop_head(pc),a1
        move.w  d0,(a1)
        lea     memo_cop_colours(pc),a1 ; black while it loads
        bsr     black_colours
        bsr     wait_vblank
        bsr     sprites_off             ; no sprites over it
        lea     memo_copper(pc),a0
        move.l  a0,COP1LC(a6)
        move.w  d0,COPJMP1(a6)
        move.w  #$8380,DMACON(a6)       ; copper and bitplanes on (a page can come first: TEST_END)
        moveq   #SFX_SQUELCH,d0         ; the channel opens
        bsr     play_sfx
        bsr     pic_buffers             ; the picture off the disk, the tune playing on
        move.w  PG_BLOCK(a3),d0
        move.w  PG_BLOCKS(a3),d1
        bsr     load_blocks
        ifd     LOAD_STATS              ; test build: the load's numbers as the memo's heading
        bsr     load_stats
        endif
        lea     sfx_table(pc),a0
        add.l   PG_PAL(a3),a0
        lea     memo_cop_colours(pc),a1
        bra     set_colours

memo_page:
        dc.w    DISK_MEMO_BLOCK,DISK_MEMO_BLOCKS,MEMO_H
        dc.l    memo_palette-sfx_table
end_page:
        dc.w    DISK_END_BLOCK,DISK_END_BLOCKS,END_H
        dc.l    end_palette-sfx_table

; A frame of the memo: the sound, then memo_tick. It is also tl_hook while a level loads.
memo_hook:
        bsr     frame_sound
; Fire (pressed just now?), the next letter when it's time, the wait once all are typed.
; MV_CLOSE once it's over.
memo_tick:
        lea     memo_vars(pc),a4
        moveq   #0,d1                   ; d1 = 1: fire pressed just now
        btst    #7,CIAA_PRA
        seq     d0                      ; $ff = held
        ext.w   d0
        tst.w   MV_FIRE(a4)
        bne.s   .was
        tst.w   d0
        beq.s   .was
        moveq   #1,d1
.was:   move.w  d0,MV_FIRE(a4)
        tst.w   MV_DONE(a4)
        bne.s   .typed
        tst.w   d1
        bne.s   .all
        subq.w  #1,MV_TICK(a4)
        bne.s   .out
        move.w  #MEMO_TYPE,MV_TICK(a4)
        bra     memo_letter
.all:   bsr     memo_letter             ; fire: the rest at once
        tst.w   MV_DONE(a4)
        beq.s   .all
.out:   rts
.typed: tst.w   MV_CLOSE(a4)
        bne.s   .out
        tst.w   d1                      ; typed: fire, or wait, and it's over
        bne.s   .close
        ifd     AUTOPLAY                ; (test build: 2 s)
        cmp.w   #MEMO_WAIT-100,MV_WAIT(a4)
        bls.s   .close
        endif
        subq.w  #1,MV_WAIT(a4)
        bne.s   .out
.close: move.w  #1,MV_CLOSE(a4)
        rts

        ifd     LOAD_STATS
; Test build: the last load's numbers (tl_stats) become the memo's text.
load_stats:
        lea     tl_stats(pc),a0
        lea     stats_text(pc),a1
        moveq   #3-1,d6
.stat:  move.w  (a0),d0
        clr.w   (a0)+
        ext.l   d0
        moveq   #4-1,d7                 ; 4 digits
        lea     4(a1),a2
.digit: divu    #10,d0
        swap    d0
        add.b   #'0',d0
        move.b  d0,-(a2)
        clr.w   d0
        swap    d0
        dbf     d7,.digit
        addq.l  #5,a1                   ; "nnnn "
        dbf     d6,.stat
        lea     memo_vars(pc),a4
        lea     stats_text(pc),a0
        move.l  a0,MV_TEXT(a4)
        rts
        endif

; The memo's next letter (a4 = memo_vars) into the panel. At a line's end, the next line; after
; the last line, MV_DONE.
memo_letter:
        move.l  MV_TEXT(a4),a0
.again: moveq   #0,d0
        move.b  (a0)+,d0
        bne.s   .letter
        tst.b   (a0)                    ; a line ends: was it the last?
        bne.s   .line
        move.w  #1,MV_DONE(a4)
        bra.s   .out
.line:  addq.w  #1,MV_ROW(a4)
        clr.w   MV_COL(a4)
        bra.s   .again                  ; (no wait between lines)
.letter:
        move.w  MV_ROW(a4),d1           ; the letter's top line: the heading, or a text line
        moveq   #TEXT_HEAD_Y,d2
        tst.w   d1
        beq.s   .y
        mulu    #TEXT_GAP,d1
        moveq   #TEXT_BODY_Y-TEXT_GAP,d2
        add.w   d1,d2
.y:     mulu    #MEMO_ROW,d2
        move.l  MV_PANEL(a4),a1
        adda.l  d2,a1
        move.w  MV_COL(a4),d1
        lea     1(a1,d1.w),a1           ; a margin of one letter
        addq.w  #1,MV_COL(a4)
        sub.w   #32,d0                  ; its glyph
        lsl.w   #3,d0
        lea     sfx_table(pc),a2
        add.l   #memo_font-sfx_table,a2
        adda.w  d0,a2
        moveq   #8-1,d1
.row:   move.b  (a2)+,(a1)
        lea     MEMO_ROW(a1),a1
        dbf     d1,.row
.out:   move.l  a0,MV_TEXT(a4)
        rts

; ---------------------------------------------------------------------------
; Left/right: face that way and thrust. Nothing held: coast, losing 1/8 pixel per frame every
; other frame. Up/down: climb and dive. Fire: shoot. The view moves on by the speed.
read_joystick:
        move.w  dock(pc),d0             ; the Dilettante's visit: nobody at the stick (but as
        beq.s   .player                 ; it falls back behind)
        cmp.w   #DK_DROP,d0
        bne     auto_pilot
.player:
        move.w  JOY1DAT(a6),d0
        ifd     AUTOPLAY                ; test build: right held (bits 1 and 0, so not down)
        moveq   #3,d0
        endif
        ifd     DEMO
        bsr     demo_stick
        endif
        move.w  dead(pc),d1
        beq.s   .live
        moveq   #0,d0                   ; exploded: nobody at the stick
.live:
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
        bsr     set_view_lx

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
.ready: move.w  dead(pc),d1
        bne.s   .no_fire
        ifnd    AUTOPLAY                ; (test build: fire held)
        btst    #7,CIAA_PRA             ; 0 = held
        bne.s   .no_fire
        endif
        bsr.s   fire_shot
.no_fire:
        rts

; The Dilettante's visit: the ship faces right and cruises along, and lining up behind it, it
; climbs or dives to the bay's line.
auto_pilot:
        lea     facing(pc),a0
        clr.w   (a0)
        lea     speed(pc),a0
        move.w  (a0),d1
        cmp.w   #CRUISE,d1
        beq.s   .speed
        blt.s   .faster
        subq.w  #2,d1
.faster:
        addq.w  #1,d1
.speed: move.w  d1,(a0)
        ext.l   d1
        lea     view_x(pc),a0
        add.l   d1,(a0)
        bsr     set_view_lx
        move.w  dock(pc),d0
        cmp.w   #DK_COME,d0
        bne.s   .done
        lea     ship_y(pc),a0
        move.w  #DIL_Y+DIL_BAY_Y,d1
        sub.w   (a0),d1                 ; how far to go
        beq.s   .done
        bpl.s   .down
        cmp.w   #-SHIP_CLIMB,d1
        bge.s   .move
        moveq   #-SHIP_CLIMB,d1
        bra.s   .move
.down:  cmp.w   #SHIP_CLIMB,d1
        ble.s   .move
        moveq   #SHIP_CLIMB,d1
.move:  add.w   d1,(a0)
.done:  rts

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
        moveq   #SFX_SHOT,d0
        bra     play_sfx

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
        move.w  dock(pc),d0             ; in the bay or the tube, run_dock moves it
        beq.s   .glide
        cmp.w   #DK_COME,d0
        beq.s   .glide
        cmp.w   #DK_DROP,d0
        bne.s   .done
.glide: move.w  #SHIP_X_RIGHT,d1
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
        move.w  #$0024,d1               ; BPLCON2 on the Dilettante's lines: the ship in front
        move.w  dock(pc),d0
        cmp.w   #DK_IN,d0
        beq.s   .behind
        cmp.w   #DK_OUT,d0
        bne.s   .prio
.behind:
        moveq   #$0020,d1               ; ...or, in the bay or the tube, behind its hull (the
.prio:  lea     cop_lines+DIL_COP+2(pc),a0 ; front playfield in front of all sprites)
        move.w  d1,(a0)
        lea     cop_sprites+2(pc),a3
        cmp.w   #DK_AWAY,d0             ; no ship while it's aboard,
        blo.s   .flying
        cmp.w   #DK_BACK,d0
        bls.s   .hidden
.flying:
        move.w  dead(pc),d0             ; or while it's exploded,
        bne.s   .hidden
        move.w  safe(pc),d0             ; and every other 4 frames while it's flashing
        beq.s   .shown
        btst    #2,frame+1(pc)
        beq.s   .shown
.hidden:
        moveq   #SHIP_SPRITES-1,d7
.hide:  lea     null_sprite(pc),a0
        bsr     point_sprite
        dbf     d7,.hide
        bra.s   .shots
.shown: lea     ship_sprites(pc),a2
        move.w  facing(pc),d0
        beq.s   .right
        lea     SHIP_SPRITES*SHIP_BYTES(a2),a2 ; facing left: the mirrored set
.right:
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

.shots: bsr     message                 ; a message mid-screen instead of the counter and shots?
        bne     .message
        lea     shots(pc),a4            ; sprites 4-6
        lea     shot_sprites(pc),a2
        moveq   #SHOTS-1,d7
.shot:  lea     SHOT_LIST(a2),a0        ; after the counter:
        clr.l   (a0)                    ; no shot, the list ends there
        tst.w   (a4)
        beq.s   .point
        move.w  2(a4),d0
        move.w  4(a4),d1
        moveq   #SHOT_H,d2
        moveq   #0,d3
        bsr     set_sprite
.point: move.l  a2,a0
        bsr     point_sprite
        addq.l  #SHOT_SIZE,a4
        lea     SHOT_SPRITE(a2),a2
        dbf     d7,.shot
        lea     null_sprite(pc),a0      ; sprite 7: nothing
        bsr     point_sprite

        lea     shot_sprites(pc),a0     ; the counter's place, top left
        moveq   #COUNTER_X,d0
        moveq   #COUNTER_Y,d1
        moveq   #COUNTER_H,d2
        moveq   #0,d3
        moveq   #SHOTS-1,d7
.cnt:   bsr     set_sprite
        add.w   #COUNTER_GAP,d0
        lea     SHOT_SPRITE(a0),a0
        dbf     d7,.cnt
        lea     shot_sprites+4(pc),a0   ; the counter: sprite 4 the ships left, 5 the hits left
        lea     glyph_ship(pc),a1       ; (sprite 6 can't show text: the early bitplane fetch
        move.w  lives(pc),d0            ; for the scroll takes some of its DMA time)
        ifd     SHOW_LOAD
        move.w  logic_shown(pc),d0
        endif
        bsr     draw_number
        lea     shot_sprites+SHOT_SPRITE+4(pc),a0
        lea     glyph_rock(pc),a1
        move.w  wv+WV_LEFT(pc),d0
        ifd     SHOW_LATE               ; test build: frames missed instead of hits left
        move.w  late_shown(pc),d0
        endif
        ifd     SHOW_LOAD               ; test build: the busiest frame's share instead
        move.w  load_shown(pc),d0
        endif
        cmp.w   #99,d0
        bls     draw_number
        moveq   #99,d0
        bra     draw_number

; A message: two rows of four letters mid-screen on sprites 4 and 5 (msg_sprites: a list each,
; a segment per row), sprites 6 and 7 off. a2 = its glyph words: sprite 4's rows, then 5's.
.message:
        lea     msg_sprites(pc),a0
        move.w  #MSG_X,d0
        moveq   #COUNTER_H,d2
        moveq   #0,d3
        moveq   #2-1,d6                 ; sprite 4, then 5
.msg:   move.w  #MSG_Y,d1
        bsr     set_sprite              ; the first row's position
        addq.l  #4,a0
        bsr     draw_letters
        add.w   #MSG_ROW,d1
        bsr     set_sprite              ; the second's
        addq.l  #4,a0
        bsr     draw_letters
        clr.l   (a0)+                   ; the end
        add.w   #16,d0
        dbf     d6,.msg
        lea     msg_sprites(pc),a0
        bsr     point_sprite
        lea     MSG_LIST(a0),a0
        bsr     point_sprite
        lea     null_sprite(pc),a0
        bsr     point_sprite
        bra     point_sprite

; Is a message on show? GAME OVER while it lasts, WAVE and the coming wave's number while the
; Dilettante brings the ship for it. Out: Z clear and a2 = its glyph words, or Z set (none).
message:
        lea     over_text(pc),a2
        move.w  over(pc),d0
        bne.s   .yes
        move.w  dock(pc),d0             ; WAVE n while the Dilettante brings the ship
        cmp.w   #DK_PAUSE,d0
        blo.s   .no
        cmp.w   #DK_OUT,d0
        bhi.s   .no
        lea     wave_text(pc),a2        ; WAVE n: n under the A and V
        move.w  wv+WV_NUM(pc),d0
        addq.w  #1,d0
        cmp.w   #99,d0
        bls.s   .n
        moveq   #99,d0
.n:     ext.l   d0
        divu    #10,d0
        move.w  #10*COUNTER_H,d1        ; blank tens under 10
        tst.w   d0
        beq.s   .tens
        move.w  d0,d1
        mulu    #COUNTER_H,d1
.tens:  move.w  d1,8(a2)                ; sprite 4's second row: blank, tens, units
        swap    d0
        mulu    #COUNTER_H,d0
        move.w  d0,10(a2)
.yes:   moveq   #1,d0
        rts
.no:    moveq   #0,d0
        rts

; A counter sprite's 7 lines: an icon in colour 1 at its left, then a number in colour 3
; (blank tens under 10). a0 = the lines (DATA, DATB), a1 = the icon, d0 = 0-99.
; Each glyph is 7 bytes, a line each, the leftmost pixel in bit 7.
NUMBER_TENS     = 7                     ; the digits' pixels in the sprite
NUMBER_UNITS    = 12
draw_number:
        ext.l   d0
        divu    #10,d0                  ; tens, units in the high word
        tst.w   d0
        bne.s   .tens
        move.w  #10,d0                  ; glyph 10: blank (only the low word: units are above)
.tens:  lea     digits(pc),a2
        move.w  d0,d1
        mulu    #COUNTER_H,d1
        lea     (a2,d1.w),a3
        swap    d0
        mulu    #COUNTER_H,d0
        lea     (a2,d0.w),a2
        moveq   #COUNTER_H-1,d7
.line:  moveq   #0,d1                   ; the digits' pixels: shift the byte to its place
        move.b  (a3)+,d1
        lsl.w   #8,d1
        lsr.w   #NUMBER_TENS,d1
        moveq   #0,d2
        move.b  (a2)+,d2
        lsr.w   #NUMBER_UNITS-8,d2      ; (<< 8 >> 12: a shift takes at most 8 at once)
        or.w    d2,d1
        moveq   #0,d2
        move.b  (a1)+,d2
        lsl.w   #8,d2                   ; the icon's
        or.w    d1,d2
        move.w  d2,(a0)+                ; DATA: colour bit 0, icon and digits
        move.w  d1,(a0)+                ; DATB: colour bit 1, digits only
        dbf     d7,.line
        rts

; Three letters side by side in colour 3 (a counter sprite's 7 lines at a0, moved on past
; them), a2 = three words, each a glyph's distance from digits (moved on past them).
draw_letters:
        movem.l d0-d2/d7/a1/a3-a5,-(sp)
        lea     digits(pc),a1
        move.w  (a2)+,d0
        lea     (a1,d0.w),a3
        move.w  (a2)+,d0
        lea     (a1,d0.w),a4
        move.w  (a2)+,d0
        lea     (a1,d0.w),a5
        moveq   #COUNTER_H-1,d7
.line:  moveq   #0,d1
        move.b  (a3)+,d1
        lsl.w   #8,d1                   ; the first at pixel 0
        moveq   #0,d2
        move.b  (a4)+,d2
        lsl.w   #3,d2                   ; the second at 5 (<< 8 >> 5)
        or.w    d2,d1
        moveq   #0,d2
        move.b  (a5)+,d2
        lsr.w   #2,d2                   ; the third at 10 (<< 8 >> 10)
        or.w    d2,d1
        move.w  d1,(a0)+                ; DATA and DATB: colour 3
        move.w  d1,(a0)+
        dbf     d7,.line
        movem.l (sp)+,d0-d2/d7/a1/a3-a5
        rts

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
; column, and BPLCON1's delays for the pixels in between. The back is set band by band, each
; band at its own speed (the level's band table), in the copper's band blocks (build_copper).
;   x      = the layer's position in pixels (a back band's is the front's * its speed / 16)
;   column = x / 16          the DMA starts at column (column mod columns-before-it-repeats)
;   delay  = 15 - x mod 16   the picture moves right by the delay: more x, less delay
; The pointers sit in the copper list in plane order: BPL1 (front 0), BPL2 (back 0),
; BPL3 (front 1), ... so each playfield's are 16 bytes apart.
scroll_copper:                          ; a5 = the screen to show
        move.l  SCR_VIEW(a5),d0
        lsr.l   #3,d0                   ; 1/8 pixels -> pixels
        bsr     .delay
        move.w  d2,d5                   ; front delay: BPLCON1 bits 0-3
        lsr.l   #4,d0                   ; pixels -> column
        divu    #RING,d0                ; remainder in the high word
        swap    d0
        add.w   d0,d0                   ; 2 bytes a column
        move.l  SCR_BASE(a5),a1
        adda.w  d0,a1
        lea     cop_planes+2(pc),a0     ; BPL1PT
        move.l  #PLANE_W,d3
        bsr     .pointers

        move.l  SCR_VIEW(a5),d0         ; the back, band by band (each its own speed):
        lsr.l   #3,d0                   ; x mod 16 back widths, so that x * speed / 16 comes
        divu    lv+LV_BACK_LOOP(pc),d0  ; out the same, round the back's loop, as the whole x
        clr.w   d0                      ; would (and fits a mulu)
        swap    d0
        move.l  lv+LV_BANDS(pc),a2
        lea     cop_lines+BB_CON1(pc),a0 ; band 0's block: BPLCON1's value
        move.w  lv+LV_BACK_COLS(pc),d4
        moveq   #0,d3
        move.w  lv+LV_BACK_PLANE_W(pc),d3
        moveq   #BANDS-1,d7
        moveq   #-1,d6                  ; (no band worked out yet)
.band:  move.l  BAND_SPEED(a2),d1       ; its speed and start (BAND_X follows BAND_SPEED)
        cmp.l   d1,d6
        beq.s   .same                   ; as the band above's: the same place (a range, the belt)
        move.l  d1,d6
        move.w  d0,d1
        mulu    BAND_SPEED(a2),d1       ; its position: x * speed / 16, + where it starts
        lsr.l   #4,d1
        add.w   BAND_X(a2),d1
        moveq   #15,d2                  ; its delay, as for the front
        and.w   d1,d2
        eor.w   #15,d2
        lsl.w   #4,d2                   ; back delay: BPLCON1 bits 4-7, the front's in 0-3
        or.w    d5,d2
        move.w  d2,a3                   ; (kept for bands that share it)
        lsr.w   #4,d1                   ; its column, round the loop
        divu    d4,d1
        swap    d1
        add.w   d1,d1
        move.w  d1,a1                   ; that column's bytes
.same:  move.w  a3,(a0)                 ; BPLCON1
        move.l  BAND_LINE(a2),d2        ; its lines' address (level_setup), at the column
        add.l   a1,d2
        swap    d2
        move.w  d2,BB_PT-BB_CON1(a0)    ; BPL2PTH
        swap    d2
        move.w  d2,BB_PT-BB_CON1+4(a0)  ; BPL2PTL
        add.l   d3,d2                   ; the next plane
        swap    d2
        move.w  d2,BB_PT-BB_CON1+8(a0)  ; BPL4PTH
        swap    d2
        move.w  d2,BB_PT-BB_CON1+12(a0)
        add.l   d3,d2
        swap    d2
        move.w  d2,BB_PT-BB_CON1+16(a0) ; BPL6PTH
        swap    d2
        move.w  d2,BB_PT-BB_CON1+20(a0)
        lea     BAND_SIZE(a2),a2
        lea     BAND_BLOCK+BAND_H*COP_LINE(a0),a0 ; the next band's block
        dbf     d7,.band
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
; A screen's ring holds world columns SCR_COL .. SCR_COL+21. When its view's column changes,
; draw the column that has come into the ring: going right the new one at the far end
; (+21, out of sight), going left the new first one. a5 = the screen.
catch_up:
        move.l  SCR_VIEW(a5),d0
        lsr.l   #3+4,d0                 ; the view's column now
        move.l  SCR_COL(a5),d1
        cmp.l   d1,d0
        beq.s   .done
        bgt.s   .right
        subq.l  #1,d1
        move.l  d1,d0
        bra.s   .draw
.right: addq.l  #1,d1
        move.l  d1,d0
        add.l   #RING-1,d0
.draw:  move.l  d1,SCR_COL(a5)
        bsr.s   draw_column
        bra.s   catch_up                ; until the ring is up to date
.done:  rts

; ---------------------------------------------------------------------------
; Draw world column d0 (16 tiles) into both copies of its ring column, on screen a5.
; The blitter copies each tile: its 16 lines x 3 planes are 48 words in a row in tiles.bin,
; and 48 rows of one word on the interleaved screen (each PLANE_W bytes below the last).
; Only tiles that differ from what that ring column holds now (SCR_RING: the map column drawn
; there before) are drawn: in open sky, empty over empty, nothing at all. Empty tiles that must
; go are cleared, as many in a row as there are in one blit (D alone, all 0).
draw_column:
        move.l  d0,d1
        divu    #RING,d1
        swap    d1                      ; ring column
        add.w   d1,d1
        move.l  SCR_BASE(a5),a1
        adda.w  d1,a1                   ; the column's top line, plane 0, first copy
        lea     SCR_RING(a5),a4
        adda.w  d1,a4
        divu    lv+LV_MAP_W(pc),d0
        swap    d0                      ; the level loops: map column = column mod its width
        move.w  (a4),d2                 ; the map column there now...
        move.w  d0,(a4)                 ; ...and from now on
        move.l  lv+LV_MAP(pc),a2
        lea     never(pc),a4            ; (none known: never the same)
        tst.w   d2
        bmi.s   .old
        lsl.w   #4,d2                   ; 16 bytes a map column
        lea     (a2,d2.w),a4
.old:   lsl.w   #4,d0
        adda.w  d0,a2
        move.l  lv+LV_TILES(pc),a3
        WAITBLIT
        move.l  #-1,BLTAFWM(a6)
        move.w  #0,BLTAMOD(a6)          ; the tile: packed
        move.w  #PLANE_W-2,BLTDMOD(a6)  ; the screen: on to the next plane line
        moveq   #MAP_H-1,d7
.row:   moveq   #0,d3
        move.b  (a2)+,d3                ; tile number
        cmp.b   (a4)+,d3
        beq.s   .same                   ; the one there already
        tst.b   d3
        beq.s   .empty
        mulu    #TILE_BYTES,d3
        lea     (a3,d3.l),a0
        WAITBLIT
        move.l  #$09f00000,BLTCON0(a6)  ; A -> D, a plain copy
        move.l  a0,BLTAPT(a6)
        move.l  a1,BLTDPT(a6)
        move.w  #(TILE*PLANES)<<6|1,BLTSIZE(a6)
        move.l  a1,d5                   ; and the second copy, 44 bytes on
        add.l   #RING*2,d5
        WAITBLIT
        move.l  a0,BLTAPT(a6)
        move.l  d5,BLTDPT(a6)
        move.w  #(TILE*PLANES)<<6|1,BLTSIZE(a6)
.same:  lea     LINE_W*TILE(a1),a1      ; the next row of tiles
        dbf     d7,.row
        rts
.empty: moveq   #TILE*PLANES,d3         ; empty where something was: and the next ones like it
        bra.s   .count
.more:  tst.b   (a2)
        bne.s   .clear
        tst.b   (a4)
        beq.s   .clear
        addq.l  #1,a2
        addq.l  #1,a4
        add.w   #TILE*PLANES,d3
.count: dbf     d7,.more
.clear: lsl.w   #6,d3
        addq.w  #1,d3                   ; BLTSIZE: those lines, one word
        WAITBLIT
        move.l  #$01000000,BLTCON0(a6)
        move.l  a1,BLTDPT(a6)
        move.w  d3,BLTSIZE(a6)
        move.l  a1,d5
        add.l   #RING*2,d5
        WAITBLIT
        move.l  d5,BLTDPT(a6)
        move.w  d3,BLTSIZE(a6)
        lsr.w   #6,d3
        mulu    #PLANE_W,d3
        adda.l  d3,a1                   ; past them
        tst.w   d7
        bpl     .row
        rts
never:  dcb.b   MAP_H,$ff               ; no tile is $ff

; ---------------------------------------------------------------------------
; The screen drawn last frame goes on show; the next frame is drawn into the other.
show_screen:
        lea     scrs(pc),a5
        move.w  drawn(pc),d0
        beq.s   .first
        lea     SCR_SIZE(a5),a5
.first: bra     scroll_copper

render:
        lea     scrs(pc),a5
        move.w  drawn(pc),d0
        bne.s   .first                  ; screen 1 was drawn last: draw into 0
        lea     SCR_SIZE(a5),a5
.first: bsr     restore_bobs            ; the backgrounds back, as they were before the rocks
        PROBE   11
        move.l  view_x(pc),SCR_VIEW(a5)
        bsr     catch_up                ; new columns
        PROBE   12
        bsr     draw_dil                ; and the Dilettante and the rocks on top
        WAITBLIT                        ; done before it goes on show
        lea     drawn(pc),a0
        eori.w  #1,(a0)
        rts

; ---------------------------------------------------------------------------
; Paste back the backgrounds saved under this screen's rocks, newest first (where two rocks
; overlap, the later one saved a piece of the earlier: undone in the opposite order).
restore_bobs:                           ; a5 = the screen
        move.l  SCR_SAVES(a5),SCR_NEXT(a5) ; the saved copies' room is free again
        move.w  SCR_COUNT(a5),d7
        beq.s   .done
        lea     SCR_LIST(a5),a2
        move.w  d7,d0
        mulu    #SCR_ENTRY,d0
        adda.l  d0,a2                   ; past the newest
        subq.w  #1,d7
        WAITBLIT
        move.l  #-1,BLTAFWM(a6)         ; all of every word
        move.w  #0,BLTAMOD(a6)          ; the saved copy is packed
.bob:   lea     -SCR_ENTRY(a2),a2
        WAITBLIT
        move.l  4(a2),d0                ; from the saved copy...
        beq.s   .clear
        move.l  #$09f00000,BLTCON0(a6)  ; A -> D, a plain copy (BLTCON1 0)
        move.l  d0,BLTAPT(a6)
        bra.s   .go
.clear: move.l  #$01000000,BLTCON0(a6)  ; ...or nothing was behind it: D alone, all 0 (half
.go:    move.l  (a2),BLTDPT(a6)         ; the memory turns of a copy, and nothing saved)
        move.w  10(a2),BLTDMOD(a6)
        move.w  8(a2),BLTSIZE(a6)       ; go
        dbf     d7,.bob
        clr.w   SCR_COUNT(a5)
        WAITBLIT                        ; done before the columns are drawn here
.done:  rts

; Cut a bob into screen a5, saving the background under it first.
;   a0 = the frame (picture, then mask, png2bob.py), d4 = bytes of picture (= of mask)
;   d0 = x on the display relative to the view (may be off the edge a little), d1 = y
;   d2 = words per plane line (with the spare), d3 = lines
draw_bob:
        movem.l d0-d7/a0-a4,-(sp)
        cmp.w   #MAX_BOBS,SCR_COUNT(a5)
        bhs     .full
        move.l  SCR_VIEW(a5),d5         ; where x is in memory: the screen's first word on show
        lsr.l   #3,d5                   ; holds world pixels from (view & ~15), so the bob is
        moveq   #15,d6                  ; x + (view & 15) pixels into it
        and.w   d5,d6
        add.w   d6,d0
        lsr.l   #4,d5
        divu    #RING,d5
        swap    d5                      ; the first ring column on show
        move.w  d0,d6
        asr.w   #4,d6                   ; whole words in (negative off the left edge)
        bsr     open_sky                ; d7 = 0 if only empty tiles are behind it,
        bsr     bob_alone               ; -1 if no other bob either
        add.w   d5,d6
        add.w   d6,d6
        move.l  SCR_BASE(a5),a1
        adda.w  d6,a1
        mulu    #LINE_W,d1
        adda.l  d1,a1                   ; the top left word under the bob
        and.w   #15,d0
        ror.w   #4,d0                   ; the shift, in bits 12-15
        move.w  d3,d5
        mulu    #PLANES,d5              ; every plane line is a row
        lsl.w   #6,d5
        or.w    d2,d5                   ; BLTSIZE
        move.w  #PLANE_W,d6
        sub.w   d2,d6
        sub.w   d2,d6                   ; modulo: a row's end to the next plane line

        move.w  SCR_COUNT(a5),d1        ; its entry in the list
        lea     SCR_LIST(a5),a2
        mulu    #SCR_ENTRY,d1
        adda.w  d1,a2
        addq.w  #1,SCR_COUNT(a5)
        move.l  a1,(a2)
        move.w  d5,8(a2)
        move.w  d6,10(a2)
        clr.l   4(a2)                   ; nothing saved...
        tst.w   d7
        beq.s   .cut                    ; ...when there's only empty sky behind it
        bmi     .copy                    ; (and nothing at all: a plain copy will do)
        move.l  SCR_NEXT(a5),a3         ; where to save
        move.l  a3,4(a2)
        move.w  d5,d1                   ; and after it, the next: rows x words x 2 bytes
        lsr.w   #6,d1
        move.w  d5,d7
        and.w   #63,d7
        mulu    d1,d7
        add.l   d7,d7
        add.l   a3,d7
        move.l  d7,SCR_NEXT(a5)

        WAITBLIT                        ; save: A (the screen) -> D (the saved copy)
        move.l  #$09f00000,BLTCON0(a6)
        move.l  #-1,BLTAFWM(a6)
        move.l  a1,BLTAPT(a6)
        move.l  a3,BLTDPT(a6)
        move.w  d6,BLTAMOD(a6)
        move.w  #0,BLTDMOD(a6)
        move.w  d5,BLTSIZE(a6)

.cut:   WAITBLIT                        ; cut: D = (A and B) or (not A and C)
        move.w  d0,d7
        or.w    #$0fca,d7               ; channels A B C D + minterm $CA, A shifted
        move.w  d7,BLTCON0(a6)
        move.w  d0,BLTCON1(a6)          ; B shifted the same
        lea     (a0,d4.l),a4
        move.l  a4,BLTAPT(a6)           ; A: the mask
        move.l  a0,BLTBPT(a6)           ; B: the picture
        move.l  a1,BLTCPT(a6)           ; C: the screen
        move.l  a1,BLTDPT(a6)           ; D: the screen
        move.w  #0,BLTAMOD(a6)
        move.w  #0,BLTBMOD(a6)
        move.w  d6,BLTCMOD(a6)
        move.w  d6,BLTDMOD(a6)
        move.w  d5,BLTSIZE(a6)          ; go: the CPU carries on while it runs
.full:  movem.l (sp)+,d0-d7/a0-a4
        rts

.copy:  WAITBLIT                        ; alone in the sky: D = B, the picture shifted (its
        move.w  #$05cc,BLTCON0(a6)      ; pixels outside the mask are 0, like the sky; each
        move.w  d0,BLTCON1(a6)          ; line's spare word is 0, so nothing shifts in). Half
        move.l  a0,BLTBPT(a6)           ; the memory turns of a cut
        move.l  a1,BLTDPT(a6)
        move.w  #0,BLTBMOD(a6)
        move.w  d6,BLTDMOD(a6)
        move.w  d5,BLTSIZE(a6)
        bra.s   .full

; Is there only empty sky (tile 0) behind a bob? Then its background needn't be saved: it's put
; back by clearing. (Where it covers a bob drawn before it, that one's own restore, later in
; restore_bobs, repaints its part.) Only bobs wholly on show are checked: off the edges, the
; ring's memory holds other columns.
;   d6 = the bob's first word on show (from 0), d2 = its words, d1 = its top line, d3 = lines,
;   a5 = the screen. Out: d7 = 0 if open sky, else 1. Keeps the rest.
open_sky:
        moveq   #1,d7
        tst.w   d6
        bmi.s   .out                    ; off the left
        movem.l d0-d6/a0,-(sp)
        move.w  d6,d0
        add.w   d2,d0
        cmp.w   #RING,d0
        bgt.s   .no                     ; off the right
        move.l  SCR_VIEW(a5),d0
        lsr.l   #3+4,d0                 ; the view's world column
        add.w   d6,d0
        divu    lv+LV_MAP_W(pc),d0
        clr.w   d0
        swap    d0                      ; the bob's first map column
        move.w  d1,d4
        lsr.w   #4,d4                   ; its first row of tiles
        add.w   d3,d1
        subq.w  #1,d1
        lsr.w   #4,d1
        sub.w   d4,d1                   ; its rows of tiles, less 1
        subq.w  #1,d2                   ; its columns, less 1
        move.l  lv+LV_MAP(pc),a0
.col:   move.w  d0,d5
        lsl.w   #4,d5                   ; 16 bytes a map column
        add.w   d4,d5
        move.w  d1,d6
.tile:  tst.b   (a0,d5.w)
        bne.s   .no
        addq.w  #1,d5
        dbf     d6,.tile
        addq.w  #1,d0                   ; the next column, round the loop
        cmp.w   lv+LV_MAP_W(pc),d0
        blo.s   .in
        moveq   #0,d0
.in:    dbf     d2,.col
        movem.l (sp)+,d0-d6/a0
        moveq   #0,d7
        rts
.no:    movem.l (sp)+,d0-d6/a0
.out:   rts

; Notes the bob's place (bob_rects, by its number on the screen), and if it's in open sky (d7 =
; 0), whether a bob drawn before it on this screen overlaps it: if none does, d7 = -1.
;   d6 = its first word on show, d2 = its words, d1 = its top line, d3 = lines. Keeps the rest.
bob_alone:
        movem.l d0-d5/a0-a1,-(sp)
        lea     bob_rects(pc),a0
        move.w  SCR_COUNT(a5),d0        ; the bobs before it
        move.w  d0,d4
        lsl.w   #3,d4
        lea     (a0,d4.w),a1            ; its own place in the list
        move.w  d6,d4                   ; left word
        move.w  d6,d5
        add.w   d2,d5                   ; right (past it)
        add.w   d1,d3                   ; bottom (past it)
        move.w  d4,(a1)+
        move.w  d5,(a1)+
        move.w  d1,(a1)+
        move.w  d3,(a1)
        tst.w   d7
        bne.s   .done
        subq.w  #1,d0
        bmi.s   .alone
.other: cmp.w   2(a0),d4                ; left of its right edge,
        bge.s   .next
        cmp.w   (a0),d5                 ; right of its left,
        ble.s   .next
        cmp.w   6(a0),d1                ; above its bottom,
        bge.s   .next
        cmp.w   4(a0),d3                ; below its top: they overlap
        bgt.s   .done
.next:  addq.l  #8,a0
        dbf     d0,.other
.alone: moveq   #-1,d7
.done:  movem.l (sp)+,d0-d5/a0-a1
        rts

; ---------------------------------------------------------------------------
; The Dilettante on screen a5, when it's in sight: a bob like the rocks, drawn first so they
; fly in front of it. Off the edges, what's outside the shown part of the ring lands in
; memory not on show, and goes back with the rest at the next restore_bobs.
draw_dil:
        move.w  dock(pc),d0
        beq.s   .none
        cmp.w   #DK_PAUSE,d0
        beq.s   .none
        move.w  dil_x(pc),d0
        asr.w   #3,d0
        cmp.w   #DIL_OFF,d0
        ble.s   .none
        cmp.w   #VIS_W,d0
        bge.s   .none
        lea     sfx_table(pc),a0        ; (past a pc-relative address's reach)
        add.l   #dilettante-sfx_table,a0
        move.w  #DIL_Y,d1
        moveq   #DIL_WORDS,d2
        moveq   #DIL_H,d3
        move.l  #DIL_BYTES/2,d4
        bsr     draw_bob
.none:                                  ; then on into draw_rocks: the rocks in front of it

; ---------------------------------------------------------------------------
; Every rock, explosion and all, as a bob on screen a5, if it's near the display.
draw_rocks:
        lea     rocks(pc),a3
        moveq   #MAX_ROCKS-1,d7
.rock:  move.w  (a3),d6
        beq.s   .next
        move.l  a3,a0
        bsr     rock_dx
        cmp.w   #-BIG_W-16,d0
        blt.s   .next
        cmp.w   #VIS_W+16,d0
        bgt.s   .next
        move.w  ROCK_Y(a3),d1
        asr.w   #3,d1
        bmi.s   .next                   ; flying off the top or bottom: gone from view
        cmp.w   #BIG,d6
        bne.s   .small
        lea     rock_big(pc),a0
        moveq   #BIG_WORDS,d2
        moveq   #BIG_H,d3
        move.l  #BIG_BYTES/2,d4
        bra.s   .draw
.small: cmp.w   #SMALL,d6
        bne.s   .boom
        lea     rock_small(pc),a0
        moveq   #SMALL_WORDS,d2
        moveq   #SMALL_H,d3
        move.l  #SMALL_BYTES/2,d4
        bra.s   .draw
.boom:  lea     boom(pc),a0
        move.w  ROCK_T(a3),d2
        lsr.w   #2,d2                   ; / BOOM_TICKS: the frame
        mulu    #BOOM_BYTES,d2
        adda.l  d2,a0
        moveq   #BOOM_WORDS,d2
        moveq   #BOOM_H,d3
        move.l  #BOOM_BYTES/2,d4
.draw:  move.w  #LINES,d5
        sub.w   d3,d5
        cmp.w   d5,d1
        bgt.s   .next                   ; past the bottom
        bsr     draw_bob
.next:  lea     ROCK_SIZE(a3),a3
        dbf     d7,.rock
        rts

; d0 = rock a0's x on the display: its place in the level less the view's, the short way
; round the loop.
rock_dx:
        move.w  view_lx(pc),d1          ; the view's place in the level
        move.l  ROCK_X(a0),d0
        lsr.l   #3,d0
        sub.w   d1,d0
        move.w  lv+LV_LEVEL_W(pc),d1
        asr.w   #1,d1                   ; half the level
        cmp.w   d1,d0
        blt.s   .not_far
        sub.w   lv+LV_LEVEL_W(pc),d0
.not_far:
        neg.w   d1
        cmp.w   d1,d0
        bge.s   .done
        add.w   lv+LV_LEVEL_W(pc),d0
.done:  rts

; ---------------------------------------------------------------------------
; Rocks drift, round the level's loop. Big ones bounce between top and bottom; small ones fly
; on until they're off the display; explosions play their frames and go.
move_rocks:
        lea     rocks(pc),a0
        moveq   #MAX_ROCKS-1,d7
.rock:  move.w  (a0),d6
        beq     .next
        cmp.w   #BOOM,d6
        bne.s   .fly
        addq.w  #1,ROCK_T(a0)
        cmp.w   #BOOM_FRAMES*BOOM_TICKS,ROCK_T(a0)
        blo     .next
        bra     .free
.fly:   moveq   #0,d1                   ; the level's width, 1/8 pixels
        move.w  lv+LV_LEVEL_W(pc),d1
        lsl.l   #3,d1
        move.w  ROCK_VX(a0),d0
        ext.l   d0
        add.l   ROCK_X(a0),d0
        bpl.s   .x_low
        add.l   d1,d0
.x_low: cmp.l   d1,d0
        blt.s   .x_ok
        sub.l   d1,d0
.x_ok:  move.l  d0,ROCK_X(a0)
        move.w  ROCK_Y(a0),d0
        add.w   ROCK_VY(a0),d0
        cmp.w   #BIG,d6
        bne.s   .small
        cmp.w   #ROCK_TOP*8,d0
        bge.s   .not_top
        neg.w   ROCK_VY(a0)
        move.w  #ROCK_TOP*8,d0
.not_top:
        cmp.w   #(LINES-BIG_H-ROCK_TOP)*8,d0
        ble.s   .store
        neg.w   ROCK_VY(a0)
        move.w  #(LINES-BIG_H-ROCK_TOP)*8,d0
.store: move.w  d0,ROCK_Y(a0)
        bsr     rock_dx                 ; left far behind: let it go, it comes again ahead
        move.w  d0,ROCK_DX(a0)          ; (kept for the tests that follow this frame)
        cmp.w   #-BIG_FAR,d0
        blt.s   .let_go
        cmp.w   #VIS_W+BIG_FAR,d0
        ble.s   .next
.let_go:
        lea     wv+WV_SPAWNED(pc),a1
        subq.w  #1,(a1)
        bra.s   .free
.small: move.w  d0,ROCK_Y(a0)
        cmp.w   #-SMALL_H*8,d0
        blt.s   .free
        cmp.w   #LINES*8,d0
        bgt.s   .free
        bsr     rock_dx
        move.w  d0,ROCK_DX(a0)
        cmp.w   #-64,d0
        blt.s   .free
        cmp.w   #VIS_W+64,d0
        ble.s   .next
.free:  clr.w   (a0)
.next:  lea     ROCK_SIZE(a0),a0
        dbf     d7,.rock
        rts

; A shot that meets a rock is spent. A big rock splits in two small ones that fly off along the
; shot, one up and one down; a small one explodes.
hit_rocks:
        lea     shots(pc),a2
        moveq   #SHOTS-1,d7
.shot:  move.w  (a2),d5                 ; its direction, 0 = free
        beq     .next_shot
        lea     rocks(pc),a3
        moveq   #MAX_ROCKS-1,d6
.rock:  move.w  (a3),d4
        beq     .next_rock
        cmp.w   #BOOM,d4
        beq     .next_rock
        move.w  ROCK_DX(a3),d0          ; the rock's x on the display
        moveq   #BIG_W,d3
        cmp.w   #BIG,d4
        beq.s   .size
        moveq   #SMALL_W,d3
.size:  move.w  2(a2),d1                ; across: the shot's core (x+2 to x+14)...
        addq.w  #2,d1
        move.w  d0,d2
        add.w   d3,d2
        subq.w  #2,d2                   ; ...against the rock less a 2-pixel edge
        cmp.w   d2,d1
        bge     .next_rock
        add.w   #12,d1
        addq.w  #2,d0
        cmp.w   d1,d0
        bge     .next_rock
        move.w  ROCK_Y(a3),d0           ; and down
        asr.w   #3,d0
        move.w  4(a2),d1
        move.w  d0,d2
        add.w   d3,d2
        subq.w  #2,d2
        cmp.w   d2,d1
        bge     .next_rock
        addq.w  #SHOT_H,d1
        addq.w  #2,d0
        cmp.w   d1,d0
        bge     .next_rock

        clr.w   (a2)                    ; a hit: the shot is spent
        cmp.w   #BIG,d4
        beq.s   .split
        move.w  #BOOM,(a3)              ; a small rock explodes
        clr.w   ROCK_T(a3)
        moveq   #SFX_BOOM,d0
        bsr     play_sfx
        bra.s   .next_shot
.split: moveq   #SFX_SPLIT,d0
        bsr     play_sfx
        move.w  #SMALL,(a3)             ; a big one: this half flies up...
        moveq   #SPLIT_VX,d0
        tst.w   d5
        bpl.s   .along
        neg.w   d0
.along: add.w   d0,ROCK_VX(a3)
        move.w  #-SPLIT_VY,ROCK_VY(a3)
        add.l   #8*8,ROCK_X(a3)         ; (the small one sits in the big one's middle)
        addq.w  #8,ROCK_DX(a3)
        add.w   #8*8,ROCK_Y(a3)
        bsr     free_rock               ; ...and the other half down, if there's room
        beq.s   .next_shot
        move.l  (a3),(a0)
        move.l  4(a3),4(a0)
        move.l  8(a3),8(a0)
        move.l  12(a3),12(a0)
        move.w  #SPLIT_VY,ROCK_VY(a0)
        bra.s   .next_shot
.next_rock:
        lea     ROCK_SIZE(a3),a3
        dbf     d6,.rock
.next_shot:
        addq.l  #SHOT_SIZE,a2
        dbf     d7,.shot
        rts

; a0 = a free rock, and Z clear; Z set if there's none.
free_rock:
        lea     rocks(pc),a0
        moveq   #MAX_ROCKS-1,d0
.find:  tst.w   (a0)
        beq.s   .found
        lea     ROCK_SIZE(a0),a0
        dbf     d0,.find
        moveq   #0,d0
        rts
.found: moveq   #1,d0
        rts

; ---------------------------------------------------------------------------
; Waves (art/waves.txt): each sends in its big rocks, a few at a time, just off the display
; ahead of the ship. When they and all their halves are gone: a pause, then the next wave.
; Hits left (the counter): 3 for each big rock to come or about, 1 for each small one.
run_wave:
        move.w  dock(pc),d0             ; the Dilettante's visit instead
        bne     run_dock
        lea     wv(pc),a4
        lea     rocks(pc),a0            ; count the big and the small ones about
        moveq   #0,d1
        moveq   #0,d2
        moveq   #MAX_ROCKS-1,d0
.count: move.w  (a0),d3
        cmp.w   #BIG,d3
        bne.s   .not_big
        addq.w  #1,d1
.not_big:
        cmp.w   #SMALL,d3
        bne.s   .not_small
        addq.w  #1,d2
.not_small:
        lea     ROCK_SIZE(a0),a0
        dbf     d0,.count
        move.w  WV_ROCKS(a4),d0
        sub.w   WV_SPAWNED(a4),d0
        add.w   d1,d0
        mulu    #3,d0
        add.w   d2,d0
        move.w  d0,WV_LEFT(a4)
        bne.s   .more
        move.w  dead(pc),d0             ; all gone: the Dilettante comes for the ship (once it
        bne.s   .done                   ; flies again, if it's in pieces)
        lea     dock(pc),a0
        move.w  #DK_COME,(a0)
        lea     safe(pc),a0
        clr.w   (a0)
        lea     dil_x(pc),a0
        move.w  #VIS_W*8,(a0)           ; in from the right
        rts
.more:  cmp.w   WV_ONCE(a4),d1          ; room for another big one?
        bhs.s   .done
        move.w  WV_SPAWNED(a4),d0
        cmp.w   WV_ROCKS(a4),d0
        bhs.s   .done
        bsr     free_rock
        beq.s   .done
        addq.w  #1,WV_SPAWNED(a4)
        bsr     random
        and.w   #127,d0
        move.w  facing(pc),d1
        bne.s   .left
        move.w  #VIS_W+16,d3            ; facing right: off the right edge
        add.w   d0,d3
        bra     spawn_big
.left:  move.w  #-BIG_W-16,d3           ; facing left: off the left edge
        sub.w   d0,d3
        bra     spawn_big
.done:  rts

; ---------------------------------------------------------------------------
; The Dilettante's visit, a step a frame. dil_x and dil_v are in 1/8 pixels; the ship's x in
; the bay or the tube is dock_off from the Dilettante's.
run_dock:
        lea     dil_x(pc),a2
        add.w   d0,d0
        move.w  .steps-2(pc,d0.w),d0
        jmp     .steps(pc,d0.w)
.steps: dc.w    .come-.steps,.in-.steps,.away-.steps,.pause-.steps
        dc.w    .back-.steps,.out-.steps,.drop-.steps

.come:  move.w  #DOCK_X*8,d1            ; it comes in ahead and slows...
        bsr     ease_dil
        bne     .wait
        move.w  ship_y(pc),d0           ; ...and waits for the ship to line up
        cmp.w   #DIL_Y+DIL_BAY_Y,d0
        bne     .wait
        move.w  ship_x(pc),d0
        cmp.w   #SHIP_X_RIGHT,d0
        bne     .wait
        sub.w   #DOCK_X,d0
        lea     dock_off(pc),a0
        move.w  d0,(a0)
        moveq   #DK_IN,d0
        bra     .next

.in:    lea     dock_off(pc),a0         ; the ship slides in, behind the hull
        bsr     .slide
        bsr     ship_on_dil
        cmp.w   #DIL_BAY_X+SHIP_W+8,(a0)
        blt     .wait
        clr.w   2(a2)                   ; aboard: it speeds off
        moveq   #DK_AWAY,d0
        bra     .next

.away:  addq.w  #1,2(a2)
        move.w  2(a2),d0
        add.w   d0,(a2)
        cmp.w   #VIS_W*8,(a2)
        blt     .wait
        lea     dock_t(pc),a0
        move.w  #DOCK_PAUSE,(a0)
        moveq   #DK_PAUSE,d0
        bra     .next

.pause: lea     dock_t(pc),a0           ; the ship aboard: the captain's memo, then WAVE n
        cmp.w   #DOCK_PAUSE,(a0)
        bne.s   .count
        move.w  wv+WV_NUM(pc),d0
        addq.w  #1,d0
        cmp.w   #WIN_WAVE,d0
        bls.s   .memo
        bsr     ending                  ; the last wave cleared: the ending, then the title
        lea     won(pc),a0
        move.w  #1,(a0)
        rts
.memo:  bsr     memo
        lea     dil_x(pc),a2
        lea     dock_t(pc),a0
.count: subq.w  #1,(a0)
        bne     .wait
        move.w  #DIL_OFF*8,(a2)         ; then it comes in from behind, the ship in the tube
        lea     dock_off(pc),a0
        move.w  #DIL_TUBE_X,(a0)
        lea     ship_y(pc),a0
        move.w  #DIL_Y+DIL_TUBE_Y,(a0)
        moveq   #DK_BACK,d0
        bra     .next

.back:  bsr     ship_on_dil
        move.w  #LAUNCH_X*8,d1
        bsr     ease_dil
        bne     .wait
        moveq   #DK_OUT,d0
        bra     .next

.out:   lea     dock_off(pc),a0         ; the ship slides out of the tube
        bsr     .slide
        bsr     ship_on_dil
        cmp.w   #DIL_OUT_X,(a0)
        blt     .wait
        clr.w   2(a2)                   ; out: the player has it
        moveq   #DK_DROP,d0
        bra     .next

.drop:  subq.w  #1,2(a2)                ; it slows and falls behind: its speed in the level,
        move.w  2(a2),d0                ; CRUISE + dil_v, less the view's
        add.w   #CRUISE,d0
        sub.w   speed(pc),d0
        add.w   d0,(a2)
        move.w  (a2),d0
        cmp.w   #DIL_OFF*8,d0
        ble.s   .gone
        cmp.w   #VIS_W*8,d0
        blt.s   .wait
.gone:  lea     dock(pc),a0             ; gone: the wave starts
        clr.w   (a0)
        lea     wv(pc),a4
        bra     next_wave

.next:  lea     dock(pc),a0
        move.w  d0,(a0)
.wait:  rts

.slide:                                 ; dock_off (a0) a step on
        ifd     SLOW_DOCK               ; (test build: a step every 16 frames, to watch)
        moveq   #15,d0
        and.w   frame(pc),d0
        bne.s   .still
        endif
        addq.w  #DOCK_SLIDE,(a0)
.still: rts

; The ship's x in the bay or the tube: the Dilettante's and dock_off.
ship_on_dil:
        move.w  dil_x(pc),d0
        asr.w   #3,d0
        add.w   dock_off(pc),d0
        lea     ship_x(pc),a1
        move.w  d0,(a1)
        rts

; The Dilettante (x at a2) a sixteenth of the way to d1 (1/8 pixels), at least a pixel.
; Z set once it's there.
ease_dil:
        move.w  d1,d0
        sub.w   (a2),d0                 ; how far
        beq.s   .there
        move.w  d0,d2
        asr.w   #4,d2
        bpl.s   .right
        cmp.w   #-8,d2
        ble.s   .move
        moveq   #-8,d2
        bra.s   .move
.right: cmp.w   #8,d2
        bge.s   .move
        moveq   #8,d2
.move:  move.w  d0,d3                   ; the last step: straight there
        bpl.s   .far
        neg.w   d3
.far:   move.w  d2,d4
        bpl.s   .step
        neg.w   d4
.step:  cmp.w   d3,d4
        bhs.s   .snap
        add.w   d2,(a2)
        moveq   #1,d0                   ; Z clear: not yet
        rts
.snap:  move.w  d1,(a2)
.there: moveq   #0,d0
        rts

; The next wave (a4 = wv): its line of art/waves.txt (after the last, the last again), and
; its first big rocks straight away, in sight ahead of the ship.
next_wave:
        cmp.w   #99,WV_NUM(a4)
        bhs.s   .num
        addq.w  #1,WV_NUM(a4)
.num:   move.w  WV_NUM(a4),d0
        subq.w  #1,d0
        cmp.w   #WAVES,d0
        blo.s   .line
        move.w  #WAVES-1,d0
.line:  mulu    #6,d0
        lea     waves(pc),a0
        adda.w  d0,a0
        move.w  (a0)+,WV_ROCKS(a4)
        move.w  (a0)+,WV_ONCE(a4)
        move.w  (a0)+,WV_SPEED(a4)
        clr.w   WV_SPAWNED(a4)
        move.w  WV_ONCE(a4),d7
        subq.w  #1,d7
        move.w  #150,d3                 ; facing right: from x 150 on to the right
        moveq   #60,d4
        move.w  facing(pc),d0
        beq.s   .first
        move.w  #VIS_W-150-BIG_W,d3     ; facing left: the same to the left
        moveq   #-60,d4
.first: move.w  WV_SPAWNED(a4),d0
        cmp.w   WV_ROCKS(a4),d0
        bhs.s   .done
        bsr     free_rock
        beq.s   .done
        addq.w  #1,WV_SPAWNED(a4)
        bsr.s   spawn_big
        add.w   d4,d3
        dbf     d7,.first
.done:  rts

; A big rock in slot a0, at x d3 on the display, somewhere up or down, drifting a little.
spawn_big:
        move.w  #BIG,(a0)
        clr.w   ROCK_T(a0)
        bsr.s   rock_at
        bsr     random
        mulu    #LINES-BIG_H-2*ROCK_TOP,d0
        swap    d0                      ; 0 to the range
        add.w   #ROCK_TOP,d0
        lsl.w   #3,d0
        move.w  d0,ROCK_Y(a0)
        ifd     TEST_ROCKS              ; test build: rocks on the ship's line of fire, still
        move.w  #110*8,ROCK_Y(a0)
        endif
        bsr     random
        move.w  wv+WV_SPEED(pc),d1      ; across: -speed to +speed
        add.w   d1,d1
        addq.w  #1,d1
        mulu    d1,d0
        swap    d0
        sub.w   wv+WV_SPEED(pc),d0
        move.w  d0,ROCK_VX(a0)
        bsr     random
        and.w   #7,d0
        subq.w  #4,d0                   ; and up or down
        bne.s   .vy
        moveq   #3,d0
.vy:    move.w  d0,ROCK_VY(a0)
        ifd     TEST_ROCKS
        clr.w   ROCK_VY(a0)
        endif
        rts

; view_lx = the view's place in the level, 0 to its width-1 pixels: once each time it moves,
; rather than a division for every rock.
set_view_lx:
        move.l  view_x(pc),d1
        lsr.l   #3,d1
        divu    lv+LV_LEVEL_W(pc),d1
        swap    d1
        lea     view_lx(pc),a1
        move.w  d1,(a1)
        rts

; Rock a0's place in the level: d3 pixels across the display (round the level's loop).
rock_at:
        move.w  view_lx(pc),d1          ; the view's place in the level
        add.w   d3,d1
        ext.l   d1
        moveq   #0,d2
        move.w  lv+LV_LEVEL_W(pc),d2
        tst.l   d1
        bpl.s   .x_low
        add.l   d2,d1
.x_low: cmp.l   d2,d1
        blt.s   .x_ok
        sub.l   d2,d1
.x_ok:  lsl.l   #3,d1
        move.l  d1,ROCK_X(a0)
        rts

        ifd     DEMO
; Demo build: the stick for the nearest rock ahead of the nose, right and up or down to put the
; gun on its middle, unless that would fly the ship into the ground. Out: d0 as JOY1DAT.
demo_stick:
        movem.l d1-d5/a0,-(sp)
        lea     rocks(pc),a0
        move.w  #VIS_W,d4               ; the nearest so far: its x
        moveq   #-1,d5                  ; and its middle's y (none)
        move.w  ship_x(pc),d3
        add.w   #SHIP_W,d3              ; ahead of the nose
        moveq   #MAX_ROCKS-1,d2
.rock:  move.w  (a0),d1
        cmp.w   #BIG,d1
        beq.s   .big
        cmp.w   #SMALL,d1
        bne.s   .next
        moveq   #SMALL_W/2,d1
        bra.s   .size
.big:   moveq   #BIG_W/2,d1
.size:  move.w  ROCK_DX(a0),d0
        cmp.w   d3,d0
        blt.s   .next
        cmp.w   d4,d0
        bge.s   .next
        move.w  d0,d4
        move.w  ROCK_Y(a0),d5
        asr.w   #3,d5
        add.w   d1,d5
.next:  lea     ROCK_SIZE(a0),a0
        dbf     d2,.rock
        move.w  #3,d1                   ; right
        tst.w   d5
        bmi.s   .done
        sub.w   #SHIP_GUN_Y,d5          ; how far the ship is from putting its gun there
        sub.w   ship_y(pc),d5
        move.w  ship_y(pc),d3
        cmp.w   #SHIP_CLIMB,d5
        bgt.s   .down
        cmp.w   #-SHIP_CLIMB,d5
        bge.s   .done
        subq.w  #8,d3                   ; up, if it's clear a little way up
        bsr     ship_terrain
        bne.s   .done
        move.w  #$0103,d1
        bra.s   .done
.down:  addq.w  #8,d3
        bsr     ship_terrain
        bne.s   .done
        moveq   #2,d1
.done:  move.w  d1,d0
        movem.l (sp)+,d1-d5/a0
        rts
        endif

; ---------------------------------------------------------------------------
; The ship against the terrain (pixel by pixel) and the rocks (squares a little smaller than
; their pictures). A hit and it explodes; DEAD_TIME later it comes back, safe from rocks for
; SAFE_TIME.
check_ship:
        move.w  dock(pc),d0             ; nothing hurts it on the Dilettante's visit (but as it
        beq.s   .play                   ; falls back behind, the player flying)
        cmp.w   #DK_DROP,d0
        beq.s   .play
        rts
.play:  lea     dead(pc),a0
        tst.w   (a0)
        beq.s   .alive
        subq.w  #1,(a0)
        bne.s   .wait
        move.w  lives(pc),d0
        bne     respawn                 ; another ship
        move.w  #$7fff,(a0)             ; none left: it stays gone, GAME OVER shows
        lea     over(pc),a0
        move.w  #OVER_TIME,(a0)
.wait:  rts
.alive: move.w  ship_y(pc),d3           ; the terrain always (it comes back somewhere clear)
        bsr     ship_terrain
        bne     .hit
        lea     safe(pc),a0             ; the rocks unless it's just come back
        tst.w   (a0)
        beq.s   .rocks
        subq.w  #1,(a0)
        rts
.rocks: lea     rocks(pc),a3
        moveq   #MAX_ROCKS-1,d6
.rock:  move.w  (a3),d4
        beq.s   .next
        cmp.w   #BOOM,d4
        beq.s   .next
        move.w  ROCK_DX(a3),d0          ; the rock's left edge on the display
        moveq   #BIG_W-ROCK_EDGE,d3
        cmp.w   #BIG,d4
        beq.s   .size
        moveq   #SMALL_W-ROCK_EDGE,d3
.size:  move.w  ship_x(pc),d1           ; across: the ship's x+3 to x+29...
        addq.w  #3,d1
        move.w  d0,d2
        add.w   d3,d2                   ; ...against the rock less its edge
        cmp.w   d2,d1
        bge.s   .next
        add.w   #SHIP_W-6,d1
        addq.w  #ROCK_EDGE,d0
        cmp.w   d1,d0
        bge.s   .next
        move.w  ROCK_Y(a3),d0           ; and down: the ship's lines 3 to 13
        asr.w   #3,d0
        move.w  ship_y(pc),d1
        addq.w  #3,d1
        move.w  d0,d2
        add.w   d3,d2
        cmp.w   d2,d1
        bge.s   .next
        add.w   #10,d1
        addq.w  #ROCK_EDGE,d0
        cmp.w   d1,d0
        bge.s   .next
        move.w  #BOOM,(a3)              ; the rock goes up too
        clr.w   ROCK_T(a3)
        bra.s   .hit
.next:  lea     ROCK_SIZE(a3),a3
        dbf     d6,.rock
        rts
.hit:   lea     dead(pc),a0
        move.w  #DEAD_TIME,(a0)
        ifnd    DEMO                    ; (the demo keeps its ships)
        lea     lives(pc),a0            ; a ship lost
        tst.w   (a0)
        beq.s   .lost
        subq.w  #1,(a0)
.lost:
        endif
        moveq   #SFX_CRASH,d0
        bsr     play_sfx
        moveq   #2,d5                   ; two bursts, along the ship
.boom:  bsr     free_rock
        beq.s   .no_room
        move.w  ship_x(pc),d3
        add.w   d5,d3
        bsr     rock_at
        move.w  #BOOM,(a0)
        clr.w   ROCK_T(a0)
        move.w  ship_y(pc),d0
        lsl.w   #3,d0
        move.w  d0,ROCK_Y(a0)
        clr.l   ROCK_VX(a0)             ; and ROCK_VY: they stay put
        add.w   #12,d5
        cmp.w   #14,d5
        ble.s   .boom
.no_room:
        rts

; The ship comes back where it was across, at the first height near the middle that's clear.
respawn:
        lea     respawn_ys(pc),a2
.try:   move.w  (a2)+,d3
        bmi.s   .any
        bsr.s   ship_terrain
        bne.s   .try
        bra.s   .set
.any:   move.w  respawn_ys(pc),d3       ; nowhere clear: the middle, it's safe for a while
.set:   lea     ship_y(pc),a0
        move.w  d3,(a0)
        lea     safe(pc),a0
        move.w  #SAFE_TIME,(a0)
        rts
respawn_ys:
        dc.w    120,104,136,88,152,72,168,56,184,40,200,24,216,-1

; Does the ship, at height d3, touch a solid pixel of the tiles? d0 nonzero (Z clear) if it does.
; Each line of the ship's picture has a 32-bit mask (png2sprite.py --mask). The tiles' pixels
; under that line are gathered the same way, 32 bits from the 3 map columns the ship can span
; (any colour but 0 is solid), and the two are ANDed.
ship_terrain:
        movem.l d1-d7/a0-a5,-(sp)
        lea     ship_mask(pc),a0
        move.w  facing(pc),d0
        beq.s   .right
        lea     SHIP_H*4(a0),a0         ; facing left: the mirrored mask
.right: move.l  view_x(pc),d5
        lsr.l   #3,d5
        moveq   #0,d0
        move.w  ship_x(pc),d0
        add.l   d0,d5                   ; the ship's left edge in the world, in pixels
        moveq   #15,d6
        and.w   d5,d6                   ; its pixel in its column: the shift
        lsr.l   #4,d5
        divu    lv+LV_MAP_W(pc),d5
        clr.w   d5
        swap    d5                      ; its map column (the level loops)
        move.l  lv+LV_MAP(pc),a2
        move.w  d5,d0
        lsl.w   #4,d0                   ; 16 bytes a map column
        lea     (a2,d0.w),a1
        bsr     .next_col
        lea     (a2,d0.w),a3
        bsr     .next_col
        lea     (a2,d0.w),a4
        moveq   #-1,d4                  ; the row of tiles looked up: none yet
        moveq   #SHIP_H-1,d7
.line:  move.l  (a0)+,d5                ; the ship's pixels on this line
        beq.s   .next
        move.w  d3,d0
        lsr.w   #4,d0                   ; its row of tiles
        cmp.w   d0,d4
        beq.s   .same
        move.w  d0,d4                   ; a new row: its three tiles' addresses
        bsr.s   .row
.same:  move.l  ter_tiles(pc),d0
        beq.s   .next                   ; all three empty: nothing to touch on this row
        moveq   #15,d2
        and.w   d3,d2
        mulu    #PLANES*2,d2            ; the line's bytes in a tile
        move.l  d0,a5
        bsr.s   .pixels
        move.w  d0,d1
        swap    d1
        move.l  ter_tiles+4(pc),a5
        bsr.s   .pixels
        move.w  d0,d1                   ; column 0's 16 pixels, then column 1's
        lsl.l   d6,d1                   ; from the ship's left edge on
        move.l  ter_tiles+8(pc),a5
        bsr.s   .pixels
        and.l   #$ffff,d0               ; and the first of column 2's that shifted in
        lsl.l   d6,d0
        swap    d0
        or.w    d0,d1
        and.l   d5,d1
        bne.s   .hit
.next:  addq.w  #1,d3
        dbf     d7,.line
        moveq   #0,d0
        bra.s   .out
.hit:   moveq   #1,d0
.out:   movem.l (sp)+,d1-d7/a0-a5
        tst.l   d0
        rts

.pixels:                                ; d0.w = which of the 16 pixels on this line of the
        move.w  (a5,d2.w),d0            ; tile at a5 are solid: any plane set, not colour 0
        or.w    2(a5,d2.w),d0
        or.w    4(a5,d2.w),d0
        rts

.row:                                   ; ter_tiles = the tiles in row d4 of the map columns at
        movem.l d0-d1/a0,-(sp)          ; a1, a3, a4 (ter_tiles = 0 if all three are empty)
        lea     ter_tiles+12(pc),a0
        moveq   #0,d1                   ; any not empty?
        move.l  a4,a5
        bsr.s   .tile
        move.l  a3,a5
        bsr.s   .tile
        move.l  a1,a5
        bsr.s   .tile
        tst.w   d1
        bne.s   .some
        clr.l   (a0)
.some:  movem.l (sp)+,d0-d1/a0
        rts
.tile:  moveq   #0,d0
        move.b  (a5,d4.w),d0
        or.w    d0,d1
        mulu    #TILE_BYTES,d0
        add.l   lv+LV_TILES(pc),d0
        move.l  d0,-(a0)
        rts

.next_col:                              ; d0 = the next map column's offset, round the loop
        addq.w  #1,d5
        cmp.w   lv+LV_MAP_W(pc),d5
        blo.s   .col_ok
        moveq   #0,d5
.col_ok:
        move.w  d5,d0
        lsl.w   #4,d0
        rts


; d0.w = the next number from a simple generator (seed * 25173 + 13849, 16 bits).
; ---------------------------------------------------------------------------
; Sound. Paula plays a sample by DMA: given where it is (AUDxLC), its length (AUDxLEN), how
; fast (AUDxPER) and how loud (AUDxVOL), and its channel's DMA turned on, it fetches the
; sample by itself, and when it reaches the end it starts again from AUDxLC/AUDxLEN. Those two
; are only read at each (re)start, so once a sound is under way we point them at what should
; repeat: a word of silence for a sound effect (it plays once), a note's loop for music.
;
; Two things want Paula: the music (modplay.s: it says per channel what should be heard) and
; the sound effects (play_sfx). An effect holds its channel while it plays; the music goes on
; underneath and is heard there again from its next note. So tunes keep their melody and bass
; on channels 0 and 1, which the effects never take.
;
; play_sfx only notes the wish (d0 = SFX_...; every register kept), so the game can ask from
; anywhere; sound_frame, once a frame, does the hardware part.
play_sfx:
        ifd     NO_SOUND                ; test build: silent, everything else the same
        rts
        endif
        movem.l d0-d1/a0,-(sp)
        lsl.w   #4,d0                   ; * SFX_ENTRY
        lea     sfx_table(pc),a0
        move.w  10(a0,d0.w),d1          ; its channel
        lea     sfx_vars(pc),a0
        bset    d1,SV_WISH+1(a0)
        add.w   d1,d1
        move.w  d0,SV_WANT(a0,d1.w)     ; the newest wish on a channel wins
        movem.l (sp)+,d0-d1/a0
        rts

sound_frame:
        lea     sfx_vars(pc),a0
        move.w  SV_STARTED(a0),d2       ; started last frame: now what repeats after
        beq.s   .count
        clr.w   SV_STARTED(a0)
        lea     SV_REP(a0),a1
        lea     AUD0LC(a6),a2
.rep:   lsr.w   #1,d2
        bcc.s   .r_next
        move.l  (a1),(a2)
        move.w  4(a1),AUD_LEN(a2)
.r_next:
        addq.l  #6,a1
        lea     $10(a2),a2
        tst.w   d2
        bne.s   .rep
.count: move.w  SV_ON(a0),d2            ; effects played out: their channel's DMA off
        beq.s   .music
        lea     SV_LEFT(a0),a1
        moveq   #0,d3
        moveq   #1,d4
.c:     lsr.w   #1,d2
        bcc.s   .c_next
        subq.w  #1,(a1)
        bne.s   .c_next
        or.w    d4,d3
.c_next:
        addq.l  #2,a1
        add.w   d4,d4
        tst.w   d2
        bne.s   .c
        tst.w   d3
        beq.s   .music
        move.w  d3,DMACON(a6)
        eor.w   d3,SV_ON(a0)

.music: moveq   #0,d3                   ; d3: the channels to (re)start this frame
        lea     mod_state(pc),a4
        tst.w   MS_PLAY(a4)
        beq.s   .wishes
        bsr     mod_frame
        moveq   #0,d3                   ; (again: the player used d3. Left over, its bits went
        lea     sfx_vars(pc),a0         ; to DMACON and turned the picture off at every note)
        move.w  SV_ON(a0),d5            ; the channels effects hold (or are about to)
        or.w    SV_WISH(a0),d5
        lea     mod_ch(pc),a3
        lea     AUD0LC(a6),a2
        lea     SV_REP(a0),a1
        moveq   #0,d4
.mus:   btst    d4,d5
        bne.s   .m_held
        tst.w   MCH_TRIG(a3)            ; a new note: set up to start
        beq.s   .m_now
        clr.w   MCH_TRIG(a3)
        bset    d4,d3
        move.l  MCH_START(a3),(a2)
        move.w  MCH_LEN(a3),AUD_LEN(a2)
        move.l  MCH_REP(a3),(a1)
        move.w  MCH_REPLEN(a3),4(a1)
.m_now: move.w  MCH_OUTPER(a3),AUD_PER(a2) ; and its period and volume, every frame
        move.w  MCH_VOL(a3),AUD_VOL(a2)
        bra.s   .m_next
.m_held:
        clr.w   MCH_TRIG(a3)            ; (an effect's channel: the note isn't heard)
.m_next:
        lea     MCH_SIZE(a3),a3
        lea     $10(a2),a2
        addq.l  #6,a1
        addq.w  #1,d4
        cmp.w   #4,d4
        blo.s   .mus

.wishes:
        lea     sfx_vars(pc),a0
        move.w  SV_WISH(a0),d2          ; new sound effects
        beq.s   .start
        clr.w   SV_WISH(a0)
        or.w    d2,d3
        or.w    d2,SV_ON(a0)
        lea     sfx_table(pc),a3
        lea     SV_WANT(a0),a1
        lea     AUD0LC(a6),a2
        lea     silence(pc),a5
        moveq   #0,d4
.set:   btst    d4,d2
        beq.s   .s_next
        move.w  (a1),d0
        move.l  a3,d1
        add.l   (a3,d0.w),d1
        move.l  d1,(a2)                 ; AUDxLC: where the sample is
        move.w  4(a3,d0.w),AUD_LEN(a2)
        move.w  6(a3,d0.w),AUD_PER(a2)
        move.w  8(a3,d0.w),AUD_VOL(a2)
        move.w  12(a3,d0.w),SV_LEFT-SV_WANT(a1) ; frames it plays
        move.w  d4,d0                   ; then silence repeats
        mulu    #6,d0
        move.l  a5,SV_REP(a0,d0.w)
        move.w  #1,SV_REP+4(a0,d0.w)
.s_next:
        addq.l  #2,a1
        lea     $10(a2),a2
        addq.w  #1,d4
        cmp.w   #4,d4
        blo.s   .set

.start: and.w   #15,d3                  ; only ever the 4 audio channels' bits in DMACON
        beq.s   .done
        move.w  d3,DMACON(a6)           ; their DMA off (no SET bit): they stop
        move.w  d3,SV_STARTED(a0)       ; sound_start turns them on
        move.b  VPOSR+2(a6),SV_LINE(a0) ; the beam's line now (its low 8 bits)
.done:  rts

; Paula only notices a channel's DMA went off at the end of a sample period, so it must stay
; off a while: 3 whole lines (227 colour clocks each, more than the slowest period here). The
; game's own work since sound_frame nearly always takes longer; if not, wait the rest here.
sound_start:
        lea     sfx_vars(pc),a0
        move.w  SV_STARTED(a0),d3
        beq.s   .none
.wait:  move.b  VPOSR+2(a6),d0
        sub.b   SV_LINE(a0),d0
        cmp.b   #3,d0
        blo.s   .wait
        and.w   #15,d3
        or.w    #$8000,d3
        move.w  d3,DMACON(a6)           ; SET + those channels: they start
.none:  rts

        include "modplay.s"
        include "trackload.s"
        ifgt    TL_BUFFER-SCREEN_STRIDE
        fail    "the track buffer doesn't fit in a screen's memory"
        endif

random:
        move.w  seed(pc),d0
        mulu    #25173,d0
        add.w   #13849,d0
        lea     seed(pc),a1
        move.w  d0,(a1)
        rts

; ---------------------------------------------------------------------------
; The copper list: the display set-up (fixed, below), the colours, then for each display line a
; WAIT and a COLOR00 for the sky behind the tiles (as in step 0). The level's part (its colours,
; its sky, the back's modulo) level_copper fills in.
; Each line: a spare instruction (a no-op, or the "end of line 255" wait), WAIT, MOVE COLOR00.
; Before each band of the back (BAND_H lines), a band block: WAIT for the end of the line
; before, then BPLCON1 and the back's 3 plane pointers.
COP_LINE        = 12
COP_SKY         = 10                    ; a line's COLOR00 value
BAND_BLOCK      = 32
BB_CON1         = 6                     ; a band block's BPLCON1 value
BB_PT           = 10                    ; its BPL2PTH value (PTL 4 on, the next plane 8 on)
COP_SIZE        = LINES*COP_LINE+BANDS*BAND_BLOCK
DIL_COP         = (DIL_Y+1)*COP_LINE+((DIL_Y+1)/BAND_H+1)*BAND_BLOCK ; line DIL_Y+1's entry
DIL_COP_END     = (DIL_Y+DIL_H+1)*COP_LINE+((DIL_Y+DIL_H+1)/BAND_H+1)*BAND_BLOCK
        ifne    LINES-BANDS*BAND_H
        fail    "the bands must fill the display"
        endif

build_copper:
        lea     ship_palette+2(pc),a0   ; sprite colours 17-31
        lea     cop_sprite_colours+2(pc),a1
        moveq   #15-1,d7
.scol:  move.w  (a0)+,(a1)
        addq.l  #4,a1
        dbf     d7,.scol

        lea     cop_lines(pc),a0
        move.w  #FIRST_LINE,d0          ; the beam's line
        moveq   #0,d2                   ; the display's, 0-255
        move.w  #LINES-1,d7
.line:  moveq   #BAND_H-1,d1            ; a band starts: its block first, at the end of the
        and.w   d2,d1                   ; line before (bitplane DMA is done with that line by
        bne.s   .entry                  ; then; the new pointers count from the next)
        move.w  d0,d1
        subq.w  #1,d1
        lsl.w   #8,d1
        or.w    #$df,d1
        move.w  d1,(a0)+                ; WAIT line-1, $de
        move.w  #$fffe,(a0)+
        move.l  #$01020000,(a0)+        ; BPLCON1: the delays (scroll_copper)
        move.l  #$00e40000,(a0)+        ; BPL2PTH/L, BPL4PTH/L, BPL6PTH/L: the back's planes
        move.l  #$00e60000,(a0)+
        move.l  #$00ec0000,(a0)+
        move.l  #$00ee0000,(a0)+
        move.l  #$00f40000,(a0)+
        move.l  #$00f60000,(a0)+
.entry: cmp.w   #$100,d0
        bne.s   .spare
        move.l  #$ffdffffe,(a0)+        ; wait for the end of line 255
        bra.s   .wait
.spare: move.l  #$01fe0000,(a0)+        ; $1fe is no register: a copper no-op
.wait:  move.w  d0,d1
        lsl.w   #8,d1                   ; line in the high byte (bit 8 falls off)
        or.w    #$07,d1
        move.w  d1,(a0)+
        move.w  #$fffe,(a0)+
        move.l  #$01800000,(a0)+        ; COLOR00 = the sky (level_copper)
        addq.w  #1,d0
        addq.w  #1,d2
        dbf     d7,.line
        lea     cop_lines+DIL_COP(pc),a0 ; on the Dilettante's lines, their spare
        move.l  #$01040024,(a0)         ; instructions set BPLCON2: the ship's priority there
        move.l  #$01040024,DIL_COP_END-DIL_COP(a0) ; (update_sprites), then as before below
        rts

; The level's colours into the copper list: the tiles' (front colours 1-7; 0 is see-through),
; the back's (9-15; 8 is see-through), the sky (8 lines a colour), and the back's modulo.
level_copper:
        move.l  lv+LV_TILE_PAL(pc),a0
        addq.l  #2,a0
        lea     cop_colours+2(pc),a1
        moveq   #7-1,d7
.col:   move.w  (a0)+,(a1)
        addq.l  #4,a1
        dbf     d7,.col
        move.l  lv+LV_BACK_PAL(pc),a0
        addq.l  #2,a0
        lea     cop_back_colours+2(pc),a1
        moveq   #7-1,d7
.bcol:  move.w  (a0)+,(a1)
        addq.l  #4,a1
        dbf     d7,.bcol
        move.l  lv+LV_SKY(pc),a0        ; the sky: a colour a band
        lea     cop_lines+BAND_BLOCK+COP_SKY(pc),a1
        moveq   #BANDS-1,d6
.band:  move.w  (a0)+,d0
        moveq   #BAND_H-1,d7
.sky:   move.w  d0,(a1)
        lea     COP_LINE(a1),a1
        dbf     d7,.sky
        lea     BAND_BLOCK(a1),a1       ; past the next band's block
        dbf     d6,.band
        move.w  lv+LV_BACK_PLANE_W(pc),d0 ; BPL2MOD: one line of all 3 planes, less the fetch
        mulu    #PLANES,d0
        sub.w   #FETCH,d0
        lea     cop_back_mod+2(pc),a1
        move.w  d0,(a1)
        rts

; ---------------------------------------------------------------------------
; LEVELS. Each level is a file on the disk (src/levels/*.s, layout in level.i) and lasts some
; waves; the last lasts for ever. A wave of another level loads that level into the level's
; memory (during the captain's memo, or while the title shows), and the game reads it from there.
levels: dc.w    DISK_SPACE_BLOCK,DISK_SPACE_BLOCKS,2    ; 1: open space, waves 1-2
        dc.w    DISK_BELT_BLOCK,DISK_BELT_BLOCKS,2      ; 2: the belt, waves 3-4
        dc.w    DISK_PLANET_BLOCK,DISK_PLANET_BLOCKS,0  ; 3: over a planet, wave 5 on
LEVEL_ENTRY     = 6                     ; first block, blocks, waves (0 = the rest)

; d1 = the level of wave d0 (from 0), a0 = its entry in levels.
level_of:
        lea     levels(pc),a0
        moveq   #0,d1
.find:  move.w  4(a0),d2                ; its waves
        beq.s   .got                    ; the last: the rest
        sub.w   d2,d0
        ble.s   .got                    ; wave d0 is one of them
        addq.w  #1,d1
        addq.l  #LEVEL_ENTRY,a0
        bra.s   .find
.got:   rts

; The level of wave d0 in memory: loaded off the disk if another is there (tl_hook runs while
; it loads), and set up. The screens are drawn from the map again after (fill_screens).
need_level:
        movem.l d0-d7/a0-a6,-(sp)
        bsr.s   level_of
        lea     level_on(pc),a1
        cmp.w   (a1),d1
        beq.s   .done
        move.w  d1,(a1)
        move.w  (a0)+,d0                ; first block
        move.w  (a0),d1                 ; blocks
        bsr     pic_buffers             ; a1 = the track buffer (screen 1's memory)
        add.l   #LEVEL_AT,a0            ; (pic_buffers' a0 = the cleared memory's start)
        move.l  a0,-(sp)
        bsr     load_blocks
        move.l  (sp)+,a0
        bsr.s   level_setup
.done:  movem.l (sp)+,d0-d7/a0-a6
        rts

; The level file just loaded at a0: its header into lv, the pointers made addresses.
level_setup:
        lea     lv(pc),a1
        move.l  a0,d1
        moveq   #LV_PTRS-1,d7
.ptr:   move.l  (a0)+,d0
        add.l   d1,d0
        move.l  d0,(a1)+
        dbf     d7,.ptr
        move.w  (a0)+,(a1)+             ; LV_MAP_W
        move.w  (a0)+,(a1)+             ; LV_BACK_COLS
        move.w  (a0)+,(a1)+             ; LV_BACK_PLANE_W
        move.w  lv+LV_MAP_W(pc),d0
        lsl.w   #4,d0
        move.w  d0,(a1)+                ; LV_LEVEL_W
        move.w  lv+LV_BACK_COLS(pc),d0
        lsl.w   #8,d0
        move.w  d0,(a1)                 ; LV_BACK_LOOP: 16 widths of the back, in pixels
        move.l  lv+LV_BANDS(pc),a0      ; each band's first line made its address
        move.w  lv+LV_BACK_PLANE_W(pc),d1
        mulu    #PLANES,d1              ; a line of the back, all planes
        moveq   #BANDS-1,d7
.band:  move.l  BAND_LINE(a0),d0
        mulu    d1,d0
        add.l   lv+LV_BACK(pc),d0
        move.l  d0,BAND_LINE(a0)
        addq.l  #BAND_SIZE,a0
        dbf     d7,.band
        bsr     set_view_lx
        bra     level_copper

; ---------------------------------------------------------------------------
lv:             dcb.b   LV_SIZE,0       ; the level in memory: its header (level_setup)
level_on:       dc.w    -1              ; which level that is (from 0), -1 = none yet
view_x:         dc.l    0               ; the view's left edge, in 1/8 pixels
view_lx:        dc.w    0               ; its place in the level, pixels (set_view_lx)
drawn:          dc.w    0               ; the screen drawn last frame (0 or 1): on show next
seed:           dc.w    $1234
scrs:           dcb.b   2*SCR_SIZE,0    ; the two screens' bookkeeping
rocks:          dcb.b   MAX_ROCKS*ROCK_SIZE,0
speed:          dc.w    0               ; 1/8 pixels per frame, + = right
frame:          dc.w    0               ; counts frames
facing:         dc.w    0               ; 0 = right, 1 = left
ship_x:         dc.w    SHIP_X_RIGHT    ; on the display
ship_y:         dc.w    120
fire_wait:      dc.w    0               ; frames until the next shot
dead:           dc.w    0               ; frames until the exploded ship comes back, 0 = flying
safe:           dc.w    0               ; frames rocks can't hurt it (flashing)
lives:          dc.w    LIVES           ; ships left, this one included
dock:           dc.w    0               ; the Dilettante's visit: DK_PLAY (none) to DK_DROP
dock_t:         dc.w    0               ; frames left of DK_PAUSE
dil_x:          dc.w    0               ; its x on the display, 1/8 pixels
dil_v:          dc.w    0               ; (right after dil_x) its speed, 1/8 pixels per frame
dock_off:       dc.w    0               ; the ship's x from its, in the bay or the tube
MV_TEXT         = 0                     ; memo_vars: .l the next letter
MV_ROW          = 4                     ; .w the line it's on (0 = the heading)
MV_COL          = 6                     ; .w the letter in the line
MV_TICK         = 8                     ; .w frames to the next letter
MV_WAIT         = 10                    ; .w frames left once it's typed
MV_FIRE         = 12                    ; .w fire last frame: -1 held
MV_DONE         = 14                    ; .w all typed
MV_CLOSE        = 16                    ; .w (right after MV_DONE) it's over
MV_WAVE         = 18                    ; .w the wave it's for
MV_PANEL        = 20                    ; .l the text panel (after the picture, page_open)
memo_vars:      dcb.b   24,0
        ifd     LOAD_STATS
stats_text:     dc.b    "0000 0000 0000 MOTOR READS FRAMES",0,0
        even
        endif
over:           dc.w    0               ; frames GAME OVER still shows, 0 = playing
won:            dc.w    0               ; the last wave cleared, the ending seen: the title next
wv:             dcb.b   WV_SIZE,0       ; the wave under way
sfx_vars:                               ; the sound bookkeeping, at SV_... offsets
        dc.w    0                       ; SV_STARTED: channels set up this frame
        dc.b    0,0                     ; SV_LINE: the beam's line then
        dc.w    0                       ; SV_WISH: channels play_sfx asked for
        dc.w    0                       ; SV_ON: channels effects hold
        dc.w    0,0,0,0                 ; SV_WANT: per channel, the effect asked for (table offset)
        dc.w    0,0,0,0                 ; SV_LEFT: per channel, frames until it has played
        dcb.b   4*6,0                   ; SV_REP: per channel, what repeats after the start (.l, .w)
        ifd     SHOW_LATE
late:           dc.w    0               ; frames the main loop missed (so far in this 128)
late_shown:     dc.w    0               ; ... in the last 128 times round
tod_last:       dc.w    0
        endif
        ifd     SHOW_LOAD
load_max:       dc.w    0               ; the most lines a frame's work took (so far in this 128)
load_shown:     dc.w    0               ; ... in the last 128, as a percentage of the frame
logic_max:      dc.w    0               ; the same, up to the end of the game's logic
logic_shown:    dc.w    0
        endif
bob_rects:      dcb.w   MAX_BOBS*4,0    ; draw_bob: left word, right, top line, bottom, per bob
ter_tiles:      dcb.l   3,0             ; ship_terrain: the 3 tiles beside the ship on a row
shots:          dcb.b   SHOTS*SHOT_SIZE,0

; Colours are 12 bits, $0RGB, 16 steps per gun.
ship_palette:   incbin  "gen/ship_pal.bin"
title_palette:  incbin  "gen/title_pal.bin" ; iff2bitmap.py: art/title.iff
        even

; Sprite lists (sprite DMA reads these, so they live in chip memory like everything here).
ship_sprites:   incbin  "gen/ship.bin"  ; png2sprite.py: art/ship.png, then mirrored
ship_mask:      incbin  "gen/ship_mask.bin" ; a long per line: where the ship is, for collisions
shot_sprites:                           ; sprites 4-6: the counter, then a shot
        rept    SHOTS
        dc.w    0,0                     ; the counter's SPRxPOS, SPRxCTL (start)
        dcb.w   COUNTER_H*2,0           ; its lines (draw_number; sprite 6's stay empty)
        dc.w    0,0                     ; the shot's (update_sprites): 0,0 = none, the end
        dc.w    $3ffc,$0ff0             ; DATA, DATB: colour 1 at the ends, 3 in the middle
        dc.w    $3ffc,$0ff0
        dc.w    0,0
        endr
msg_sprites:    dcb.b   2*MSG_LIST,0    ; sprites 4 and 5 while a message shows (update_sprites)
null_sprite:    dc.w    0,0             ; a sprite that ends before it begins

; The counter's font: 7 bytes a glyph, a byte a line, the leftmost pixel in bit 7.
digits: dc.b    $60,$90,$90,$90,$90,$90,$60     ; 0
        dc.b    $40,$c0,$40,$40,$40,$40,$e0     ; 1
        dc.b    $60,$90,$10,$20,$40,$80,$f0     ; 2
        dc.b    $e0,$10,$10,$60,$10,$10,$e0     ; 3
        dc.b    $90,$90,$90,$f0,$10,$10,$10     ; 4
        dc.b    $f0,$80,$e0,$10,$10,$90,$60     ; 5
        dc.b    $60,$80,$80,$e0,$90,$90,$60     ; 6
        dc.b    $f0,$10,$20,$20,$40,$40,$40     ; 7
        dc.b    $60,$90,$90,$60,$90,$90,$60     ; 8
        dc.b    $60,$90,$90,$70,$10,$10,$60     ; 9
        dc.b    0,0,0,0,0,0,0                   ; blank
glyph_rock:
        dc.b    $30,$78,$dc,$fc,$f8,$78,$30     ; a rock
glyph_ship:
        dc.b    $80,$c0,$f0,$fc,$f0,$c0,$80     ; a ship: the ships left
glyph_g:dc.b    $60,$90,$80,$b0,$90,$90,$70
glyph_a:dc.b    $60,$90,$90,$f0,$90,$90,$90
glyph_m:dc.b    $90,$f0,$f0,$90,$90,$90,$90
glyph_e:dc.b    $f0,$80,$80,$e0,$80,$80,$f0
glyph_v:dc.b    $90,$90,$90,$90,$90,$60,$60
glyph_r:dc.b    $e0,$90,$90,$e0,$a0,$90,$90
glyph_w:dc.b    $90,$90,$90,$90,$f0,$f0,$90     ; (4 wide: the counter's W is 5)
        even                            ; (the font is an odd number of bytes: words start even)
; Messages: glyphs as distances from digits; sprite 4's rows (3 letters each), then sprite 5's.
over_text:
        dc.w    glyph_g-digits,glyph_a-digits,glyph_m-digits    ; GAM  E
        dc.w    0,glyph_v-digits,glyph_e-digits                 ; OVE  R
        dc.w    glyph_e-digits,10*COUNTER_H,10*COUNTER_H
        dc.w    glyph_r-digits,10*COUNTER_H,10*COUNTER_H
wave_text:
        dc.w    glyph_w-digits,glyph_a-digits,glyph_v-digits    ; WAV  E
        dc.w    10*COUNTER_H,0,0                                ;  nn (message fills them in)
        dc.w    glyph_e-digits,10*COUNTER_H,10*COUNTER_H
        dc.w    10*COUNTER_H,10*COUNTER_H,10*COUNTER_H
waves:  incbin  "gen/waves.bin"         ; waves2bin.py: art/waves.txt
        even

; Bobs (the blitter reads these, so they too live in chip memory).
rock_big:       incbin  "gen/rock_big.bin"   ; png2bob.py: art/rock_big.png
rock_small:     incbin  "gen/rock_small.bin" ; art/rock_small.png
boom:           incbin  "gen/boom.bin"       ; art/boom.png, 4 frames

; Sounds (Paula reads these by DMA: chip memory too). wav2sample.py: art/sounds/*.wav
sfx_table:
        dc.l    snd_shot-sfx_table
        dc.w    SND_SHOT_LEN,SND_SHOT_PER,40,3,SND_SHOT_LEN*2*SND_SHOT_PER/FRAME_CLOCKS+2,0
        dc.l    snd_split-sfx_table
        dc.w    SND_SPLIT_LEN,SND_SPLIT_PER,56,2,SND_SPLIT_LEN*2*SND_SPLIT_PER/FRAME_CLOCKS+2,0
        dc.l    snd_boom-sfx_table
        dc.w    SND_BOOM_LEN,SND_BOOM_PER,52,2,SND_BOOM_LEN*2*SND_BOOM_PER/FRAME_CLOCKS+2,0
        dc.l    snd_crash-sfx_table
        dc.w    SND_CRASH_LEN,SND_CRASH_PER,64,2,SND_CRASH_LEN*2*SND_CRASH_PER/FRAME_CLOCKS+2,0
        dc.l    snd_squelch-sfx_table
        dc.w    SND_SQUELCH_LEN,SND_SQUELCH_PER,36,3,SND_SQUELCH_LEN*2*SND_SQUELCH_PER/FRAME_CLOCKS+2,0
silence:        dc.w    0               ; what a channel loops once its sound is done

copper:
        dc.w    $008e,$2c81             ; DIWSTRT: the display window, PAL 320x256
        dc.w    $0090,$2cc1             ; DIWSTOP
        dc.w    $0092,$0030             ; DDFSTRT: fetch from one word early (for the delay)
        dc.w    $0094,$00d0             ; DDFSTOP: 21 words a line
        dc.w    $0100,(PLANES*2<<12)|$600 ; BPLCON0: 6 planes, DBLPF (dual playfield), colour on
        dc.w    $0104,$0024             ; BPLCON2: sprites in front of both playfields,
                                        ; playfield 1 (the front) in front of 2
        dc.w    $0108,MODULO            ; BPL1MOD: odd planes (front) skip to their next line
cop_back_mod:
        dc.w    $010a,0                 ; BPL2MOD: even planes (back) (level_copper)
        dc.w    $0102,$0000             ; BPLCON1 (the band blocks set it)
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
        dcb.b   COP_SIZE,0              ; the lines and the bands (build_copper)
        dc.w    $2c07,$fffe             ; after the last line (300 = $12c)...
        dc.w    $0180,$0000             ; ...black again
        dc.w    $ffff,$fffe             ; end: wait for a line that never comes

; The title's copper list (title_show fills in the pointers and the colours).
title_copper:
        dc.w    $008e,$2c81             ; DIWSTRT: PAL 320x256
        dc.w    $0090,$2cc1             ; DIWSTOP
        dc.w    $0092,$0038             ; DDFSTRT: 20 words a line, no scroll
        dc.w    $0094,$00d0             ; DDFSTOP
        dc.w    $0100,(TITLE_PLANES<<12)|$200 ; BPLCON0: 5 planes, colour on
        dc.w    $0102,$0000             ; BPLCON1: no delay
        dc.w    $0104,$0000             ; BPLCON2
        dc.w    $0108,TITLE_ROW*(TITLE_PLANES-1) ; BPL1MOD, BPL2MOD: skip the other planes' lines
        dc.w    $010a,TITLE_ROW*(TITLE_PLANES-1)
title_cop_planes:
        dc.w    $00e0,0,$00e2,0         ; BPL1PTH/L
        dc.w    $00e4,0,$00e6,0
        dc.w    $00e8,0,$00ea,0
        dc.w    $00ec,0,$00ee,0
        dc.w    $00f0,0,$00f2,0         ; BPL5PTH/L
title_cop_colours:
        dcb.l   32,0                    ; COLOR00-31 (title_show)
        dc.w    $ffff,$fffe

; The captain's memo's copper list (memo fills in the pointers and colours): the picture in 32
; colours, then from line MEMO_H one plane of text in 2, the heading's colour changed after it.
memo_copper:
        dc.w    $008e,$2c81             ; DIWSTRT: PAL 320x256
        dc.w    $0090,$2cc1             ; DIWSTOP
        dc.w    $0092,$0038             ; DDFSTRT: 20 words a line, no scroll
        dc.w    $0094,$00d0             ; DDFSTOP
        dc.w    $0100,(MEMO_PLANES<<12)|$200 ; BPLCON0: 5 planes, colour on
        dc.w    $0102,$0000             ; BPLCON1
        dc.w    $0104,$0000             ; BPLCON2
        dc.w    $0108,MEMO_ROW*(MEMO_PLANES-1) ; BPL1MOD, BPL2MOD: skip the other planes' lines
        dc.w    $010a,MEMO_ROW*(MEMO_PLANES-1)
memo_cop_planes:
        dc.w    $00e0,0,$00e2,0         ; BPL1PTH/L
        dc.w    $00e4,0,$00e6,0
        dc.w    $00e8,0,$00ea,0
        dc.w    $00ec,0,$00ee,0
        dc.w    $00f0,0,$00f2,0         ; BPL5PTH/L
memo_cop_colours:
        dcb.l   32,0                    ; COLOR00-31 (memo)
memo_cop_split:                         ; (page_open fits these two waits to the picture)
        dc.w    ((FIRST_LINE+MEMO_H-1)<<8)|$df,$fffe ; the picture's last line, at its end:
        dc.w    $0100,$1200             ; one plane
        dc.w    $0108,0                 ; BPL1MOD: its lines follow each other
memo_cop_text:
        dc.w    $00e0,0,$00e2,0         ; BPL1PTH/L: the panel (memo)
        dc.w    $0180,TEXT_BG
        dc.w    $0182,TEXT_HEAD
memo_cop_head:
        dc.w    ((FIRST_LINE+MEMO_H+TEXT_HEAD_Y+10)<<8)|$07,$fffe ; past the heading
        dc.w    $0182,TEXT_INK
        dc.w    $ffff,$fffe
        ifgt    FIRST_LINE+MEMO_H+TEXT_HEAD_Y+10-255
        fail    "the memo's copper waits need line 256 and on (the $ffdf wait)"
        endif
        ifgt    FIRST_LINE+END_H+TEXT_HEAD_Y+10-255
        fail    "the ending's copper waits need line 256 and on (the $ffdf wait)"
        endif

; The samples and the tune are past a pc-relative address's reach: sfx_table's 32-bit offsets
; reach them.
snd_shot:       incbin  "gen/snd_shot.bin"
snd_split:      incbin  "gen/snd_split.bin"
snd_boom:       incbin  "gen/snd_boom.bin"
snd_crash:      incbin  "gen/snd_crash.bin"
snd_squelch:    incbin  "gen/snd_squelch.bin"
dilettante:     incbin  "gen/dilettante.bin" ; png2bob.py: art/dilettante.png
memos:          incbin  "gen/memos.bin" ; memos2bin.py: art/memos.txt
memo_font:      incbin  "gen/memos_font.bin" ; art/font.txt
memo_palette:   incbin  "gen/memo_pal.bin" ; iff2bitmap.py: art/memo.iff
end_palette:    incbin  "gen/ending_pal.bin" ; art/ending.iff
music:          incbin  "gen/music.mod"   ; art/music/*.mod (build.bat says which)
        even
; (the title, the memo's picture and the levels are on the disk: DISK_..., loaded as needed)
        even

; The last long: how much cleared memory this program wants straight after itself.
; mkadf.py hands it to the bootblock, which allocates it along with the program.
        dc.l    BSS_SIZE
bss_start:                              ; = the first byte after the program: BSS_SIZE bytes
