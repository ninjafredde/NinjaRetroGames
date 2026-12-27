; levels/space.s: level 1, open space. No terrain: an empty map (art/levels/space/map.txt) in
; the belt's tiles. Behind it, stars: a strip of eight 8-line rows (art/levels/space/stars.png,
; tools/stars.py), far and dim to near and bright, shown in 32 bands, each a row at its own speed.
; Assembled on its own into a file on the disk (build.bat). The layout: src/level.i.

        include "level.i"
        include "gen/space_map.i"       ; MAP_W
        include "gen/space_stars.i"     ; BACK_W, BACK_H, BACK_REPEAT

        LEVEL_HEADER lv,tiles,tile_pal,map,back,back_pal,sky,bands

; COLOR00: deep space all the way down, a little blue in the middle
sky:    dc.w    $000,$000,$000,$001,$001,$001,$002,$002
        dc.w    $002,$003,$003,$013,$013,$014,$014,$014
        dc.w    $014,$014,$013,$013,$003,$003,$002,$002
        dc.w    $002,$001,$001,$001,$000,$000,$000,$000

; The bands, top to bottom: speed (row k moves at (k+1)/16: the far stars crawl), where along the
; strip it starts, and its row's first line. Each row shows in four bands, never two side by side.
bands:
        dc.w    3,330
        dc.l    16                      ; band  0: row 2
        dc.w    8,443
        dc.l    56                      ; band  1: row 7
        dc.w    2,387
        dc.l    8                       ; band  2: row 1
        dc.w    6,499
        dc.l    40                      ; band  3: row 5
        dc.w    1,351
        dc.l    0                       ; band  4: row 0
        dc.w    7,540
        dc.l    48                      ; band  5: row 6
        dc.w    2,482
        dc.l    8                       ; band  6: row 1
        dc.w    4,16
        dc.l    24                      ; band  7: row 3
        dc.w    1,429
        dc.l    0                       ; band  8: row 0
        dc.w    6,133
        dc.l    40                      ; band  9: row 5
        dc.w    2,526
        dc.l    8                       ; band 10: row 1
        dc.w    8,406
        dc.l    56                      ; band 11: row 7
        dc.w    5,74
        dc.l    32                      ; band 12: row 4
        dc.w    3,341
        dc.l    16                      ; band 13: row 2
        dc.w    6,184
        dc.l    40                      ; band 14: row 5
        dc.w    3,339
        dc.l    16                      ; band 15: row 2
        dc.w    5,178
        dc.l    32                      ; band 16: row 4
        dc.w    7,302
        dc.l    48                      ; band 17: row 6
        dc.w    4,498
        dc.l    24                      ; band 18: row 3
        dc.w    7,143
        dc.l    48                      ; band 19: row 6
        dc.w    2,529
        dc.l    8                       ; band 20: row 1
        dc.w    6,3
        dc.l    40                      ; band 21: row 5
        dc.w    1,84
        dc.l    0                       ; band 22: row 0
        dc.w    4,277
        dc.l    24                      ; band 23: row 3
        dc.w    8,285
        dc.l    56                      ; band 24: row 7
        dc.w    3,604
        dc.l    16                      ; band 25: row 2
        dc.w    1,139
        dc.l    0                       ; band 26: row 0
        dc.w    5,604
        dc.l    32                      ; band 27: row 4
        dc.w    7,197
        dc.l    48                      ; band 28: row 6
        dc.w    4,78
        dc.l    24                      ; band 29: row 3
        dc.w    8,70
        dc.l    56                      ; band 30: row 7
        dc.w    5,568
        dc.l    32                      ; band 31: row 4

tiles:  incbin  "gen/belt_tiles.bin"
tile_pal:
        incbin  "gen/belt_tiles_pal.bin"
map:    incbin  "gen/space_map.bin"     ; map2bin.py: art/levels/space/map.txt
back_pal:
        incbin  "gen/space_stars_pal.bin"
        even
back:   incbin  "gen/space_stars.bin"   ; png2bitmap.py: art/levels/space/stars.png
