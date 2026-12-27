; levels/planet.s: level 3, the flight over a planet. Open sky above, the ground rolling along
; the bottom (art/levels/planet/map.txt, tiles.png: in the belt's colours, which the rocks and the
; Dilettante share). Behind: a dusk sky, a few stars, and three mountain ranges, far to near
; (art/levels/planet/back.png), each in its own bands at its own speed. tools/planet.py drew them.
; Assembled on its own into a file on the disk (build.bat). The layout: src/level.i.

        include "level.i"
        include "gen/planet_map.i"      ; MAP_W
        include "gen/planet_back.i"     ; BACK_W, BACK_H, BACK_REPEAT

        LEVEL_HEADER lv,tiles,tile_pal,map,back,back_pal,sky,bands

; COLOR00, a band each: night at the top to a warm dusk behind the far peaks. From band 13 the
; mountains cover it, and it only shows in the border beside the picture: dark there.
sky:    dc.w    $102,$103,$203,$213,$314,$314,$415,$525
        dc.w    $635,$735,$845,$955,$a65,$b75,$201,$201
        dc.w    $201,$201,$201,$201,$201,$201,$201,$201
        dc.w    $201,$201,$201,$201,$201,$201,$201,$201

; The bands: speed (sixteenths of the front's), where along the picture they start, the line of
; the picture they show. A range's bands share a speed and a start, so it holds together; its
; strip is painted on the colour of the range behind, so the seams don't show.
bands:
        dc.w    1,37
        dc.l    0                       ; band  0: stars
        dc.w    1,402
        dc.l    0                       ; band  1: stars
        dc.w    1,211
        dc.l    0                       ; band  2: stars
        dc.w    1,590
        dc.l    0                       ; band  3: stars
        dc.w    1,128
        dc.l    0                       ; band  4: stars
        dc.w    1,466
        dc.l    0                       ; band  5: stars
        dc.w    1,300
        dc.l    0                       ; band  6: stars
        dc.w    1,555
        dc.l    0                       ; band  7: stars
        dc.w    2,0
        dc.l    8                       ; band  8: the far range
        dc.w    2,0
        dc.l    16                      ; band  9: the far range
        dc.w    2,0
        dc.l    24                      ; band 10: the far range
        dc.w    2,0
        dc.l    32                      ; band 11: the far range
        dc.w    2,0
        dc.l    40                      ; band 12: the far range
        dc.w    4,0
        dc.l    48                      ; band 13: the middle range
        dc.w    4,0
        dc.l    56                      ; band 14: the middle range
        dc.w    4,0
        dc.l    64                      ; band 15: the middle range
        dc.w    4,0
        dc.l    72                      ; band 16: the middle range
        dc.w    6,0
        dc.l    80                      ; band 17: the near hills
        dc.w    6,0
        dc.l    88                      ; band 18: the near hills
        dc.w    6,0
        dc.l    96                      ; band 19: the near hills
        dc.w    6,0
        dc.l    104                     ; band 20: the near hills
        dc.w    6,0
        dc.l    112                     ; band 21: below them, solid
        dc.w    6,0
        dc.l    112                     ; band 22: below them, solid
        dc.w    6,0
        dc.l    112                     ; band 23: below them, solid
        dc.w    6,0
        dc.l    112                     ; band 24: below them, solid
        dc.w    6,0
        dc.l    112                     ; band 25: below them, solid
        dc.w    6,0
        dc.l    112                     ; band 26: below them, solid
        dc.w    6,0
        dc.l    112                     ; band 27: below them, solid
        dc.w    6,0
        dc.l    112                     ; band 28: below them, solid
        dc.w    6,0
        dc.l    112                     ; band 29: below them, solid
        dc.w    6,0
        dc.l    112                     ; band 30: below them, solid
        dc.w    6,0
        dc.l    112                     ; band 31: below them, solid

tiles:  incbin  "gen/planet_tiles.bin"  ; png2tiles.py: art/levels/planet/tiles.png
tile_pal:
        incbin  "gen/planet_tiles_pal.bin"
map:    incbin  "gen/planet_map.bin"    ; map2bin.py: art/levels/planet/map.txt
back_pal:
        incbin  "gen/planet_back_pal.bin"
        even
back:   incbin  "gen/planet_back.bin"   ; png2bitmap.py: art/levels/planet/back.png
