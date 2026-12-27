; level.i: what a level file holds, for main.s and the level files (src/levels/*.s).
;
; A level is one file on the disk, assembled on its own (build.bat). It starts with this
; header, then its data. Pointers are offsets from the file's first byte: the game doesn't know
; where it will load the file until it does, so it adds that address as it copies the header
; into its own lv (level_setup). LV_LEVEL_W it works out itself.
;
; Everything in a level file is read by the chips (the blitter draws the tiles, bitplane DMA
; shows the back picture), so it loads into chip memory, like everything in this game.
;
; Rules a level keeps:
; - tile 0 is empty (all colour 0): the game skips work where there's nothing (open sky);
; - map rows 8-9 (lines 124-163, where the Dilettante flies) are clear of terrain;
; - the rocks and the Dilettante are drawn in the front playfield too, in the tiles' colours
;   1-7: a level's front palette should keep them looking right;
; - at least 64 columns wide: a rock waiting off the edge of the display mustn't be round the
;   loop and on it from the other side. Under 2048, so a column's offset fits in a word.

LV_TILES        = 0                     ; .l the tiles: 16 lines x 3 planes, a word each (png2tiles.py)
LV_TILE_PAL     = 4                     ; .l their 8 colours (colour 0 unused: see-through)
LV_MAP          = 8                     ; .l the map: 16 bytes a column (map2bin.py)
LV_BACK         = 12                    ; .l the back picture, 3 planes interleaved (png2bitmap.py)
LV_BACK_PAL     = 16                    ; .l its 8 colours
LV_SKY          = 20                    ; .l 32 COLOR00 values, top to bottom: one per band
LV_BANDS        = 24                    ; .l the back's bands (below)
LV_PTRS         = 7                     ; (the longs above)
LV_MAP_W        = 28                    ; .w the map's columns
LV_BACK_COLS    = 30                    ; .w the back's 16-pixel columns before it repeats
LV_BACK_PLANE_W = 32                    ; .w bytes per line of one of its planes, repeat included
LV_FILE         = 34                    ; the header's size in the file
LV_LEVEL_W      = 34                    ; .w (in lv only) the map's width in pixels: it loops
LV_BACK_LOOP    = 36                    ; .w (in lv only) 16 back widths: see scroll_copper
LV_SIZE         = 38

; The back is shown in BANDS bands of BAND_H lines, top to bottom. Before each band the copper
; points the back's planes somewhere new and sets its scroll: each band can show any lines of the
; back picture, at its own speed. A level's band table has an entry per band:
BANDS           = 32
BAND_H          = 8
BAND_SPEED      = 0                     ; .w sixteenths of the front's speed (16 = as fast)
BAND_X          = 2                     ; .w pixels it starts along, so bands of the same lines differ
BAND_LINE       = 4                     ; .l its first line in the back picture (level_setup
                                        ;    makes it that line's address)
BAND_SIZE       = 8

; The header, in a level file: label = its first byte; the other labels name its parts
; (tiles, tile palette, map, back, back palette, sky, bands).
LEVEL_HEADER    macro
\1:     dc.l    \2-\1,\3-\1,\4-\1,\5-\1,\6-\1,\7-\1,\8-\1
        dc.w    MAP_W,BACK_W/16,(BACK_W+BACK_REPEAT)/8
        ifne    *-\1-LV_FILE
        fail    "the level header isn't LV_FILE bytes"
        endif
        iflt    MAP_W-64
        fail    "a level is at least 64 columns wide"
        endif
        ifge    MAP_W-2048
        fail    "a level is under 2048 columns wide"
        endif
        ifge    BACK_W-4096
        fail    "a back picture is under 4096 pixels wide (16 widths fit a word: scroll_copper)"
        endif
        endm

; A plain back: every band at the same speed, showing the picture's lines in order (the belt).
PLAIN_BANDS     macro
PB_LINE set     0
        rept    BANDS
        dc.w    \1,0
        dc.l    PB_LINE
PB_LINE set     PB_LINE+BAND_H
        endr
        endm
