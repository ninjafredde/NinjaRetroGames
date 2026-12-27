; levels/belt.s: level 2, the asteroid belt. Rocky walls above and below, gaps to fly through.
; Assembled on its own into a file on the disk (build.bat); the game loads it when a wave of
; this level comes (main.s: levels, need_level). The layout: src/level.i.

        include "level.i"
        include "gen/belt_map.i"        ; MAP_W
        include "gen/belt_back.i"       ; BACK_W, BACK_H, BACK_REPEAT

        LEVEL_HEADER lv,tiles,tile_pal,map,back,back_pal,sky,bands

; COLOR00 behind both playfields, 8 lines per colour: deep space, blue, violet, a warm haze low down
sky:    dc.w    $000,$000,$001,$001,$001,$002,$002,$002
        dc.w    $003,$003,$013,$013,$014,$114,$114,$115
        dc.w    $215,$215,$225,$315,$325,$325,$425,$424
        dc.w    $534,$534,$634,$643,$743,$753,$853,$863
bands:  PLAIN_BANDS 4                   ; the back picture whole, at a quarter of the speed
tiles:  incbin  "gen/belt_tiles.bin"    ; png2tiles.py: art/levels/belt/tiles.png
tile_pal:
        incbin  "gen/belt_tiles_pal.bin"
map:    incbin  "gen/belt_map.bin"      ; map2bin.py: art/levels/belt/map.txt
back_pal:
        incbin  "gen/belt_back_pal.bin"
        even
back:   incbin  "gen/belt_back.bin"     ; png2bitmap.py: art/levels/belt/back.png
