; levels/space.s: level 1, open space. No terrain: an empty map (art/levels/space/map.txt) in
; the belt's tiles, and for now the belt's back picture behind.
; Assembled on its own into a file on the disk (build.bat). The layout: src/level.i.

        include "level.i"
        include "gen/space_map.i"       ; MAP_W
        include "gen/belt_back.i"       ; BACK_W, BACK_H, BACK_REPEAT

        LEVEL_HEADER lv,tiles,tile_pal,map,back,back_pal,sky

; COLOR00: deep space all the way down, a little blue in the middle
sky:    dc.w    $000,$000,$000,$001,$001,$001,$002,$002
        dc.w    $002,$003,$003,$013,$013,$014,$014,$014
        dc.w    $014,$014,$013,$013,$003,$003,$002,$002
        dc.w    $002,$001,$001,$001,$000,$000,$000,$000
tiles:  incbin  "gen/belt_tiles.bin"
tile_pal:
        incbin  "gen/belt_tiles_pal.bin"
map:    incbin  "gen/space_map.bin"     ; map2bin.py: art/levels/space/map.txt
back_pal:
        incbin  "gen/belt_back_pal.bin"
        even
back:   incbin  "gen/belt_back.bin"
