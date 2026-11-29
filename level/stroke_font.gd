class_name StrokeFont
extends RefCounted
## Stroke (vector line) font for lettering in the 3D world: street signs, neon shop
## signs, stall signs, lanterns, paint on the road. A glyph is a handful of polylines on
## a unit em square (x right, y up, baseline at y = 0, cap height 1). This class lays
## text out and hands it back as polylines, as quads of a chosen stroke thickness, or
## writes those quads straight into a WireBuf. Data and 2D geometry only: no nodes, no
## materials, nothing imported.
##
## A text is `height` tall (the cap height, and the em of a hanzi) and measure() wide,
## side bearings included. The stroke thickness is the caller's: WEIGHT (Latin) and
## WEIGHT_HANZI times the height are what the glyphs were drawn for; about 0.085 suits a
## line that mixes the two. A hanzi fills 0.85 of its em, so beside capitals of the same
## height it looks the smaller one: a sign sets it taller, or on a line of its own.
## Lower case is drawn as upper case. A character the font lacks is skipped like a space.
##
## THE TABLES
##
##   LATIN, on a grid of 12 units to the em (LATIN_GRID):
##       "A": [8, [0,0, 4,12, 8,0], [2,4.5, 6,4.5]],
##     The first number is the width of the glyph in grid units; every array after it is
##     one stroke, a flat list x0,y0, x1,y1, ... . The glyph sits at x = 0 .. width and
##     y = 0 (baseline) .. 12 (cap height); a descender goes below 0. The code puts
##     BEARING units of air on either side, so the pen moves width + 2 * BEARING.
##     Widths: 8 for most letters, 7 for E F L and the digits, 10 for M, 11 for W, 0
##     for I. Round shapes are octagons: the corners of a full-height round are cut by
##     2.5 units (O C G Q U ...), those of a bowl by 2 (B P R 3 5 6 9 ...).
##
##   HANZI, on a grid of 24 units to the em (HANZI_GRID):
##       "山": [[12,22.5, 12,4], [3.5,17.5, 3.5,4, 20.5,4], [20.5,17.5, 20.5,2]],
##     Strokes only: the pen always moves one em. The character is drawn in the square
##     0 .. 24, its body centred on 12,12 and its strokes inside 1.5 .. 22.5, which is
##     the air between two characters set side by side. Traditional forms, the build of
##     a signage sans: straight strokes, a long sweep in three or four segments, the
##     sides of a 口 standing a little below its floor, hooks as a short bend.
##
## TO ADD A GLYPH: add one line to a table. Draw the centre line of every stroke on the
## grid; halves are fine. A stroke that returns to its first point is a closed loop. A
## dot is a very short stroke (its square ends make it a block). A stroke that lands on
## another runs to that stroke's centre line; a slanted one stops half a unit short of
## it, so that its square end stays inside the other stroke. Then run
## tests/test_level_font.gd (it checks the box, the stroke lengths and the advance of
## every glyph) and look at the glyph on the specimen sheets, tests/shot_level_font.tscn.
##
## STROKES TO QUADS
##
## Every segment of a polyline becomes one quad `thickness` wide, its long sides
## parallel to the segment. The two ends of a polyline are cut square, thickness / 2
## beyond the last point. At a joint inside a polyline the two quads meet in a mitre:
## they share the cut, nothing overlaps, the corner is closed and sharp. A joint that
## doubles back by more than about 115 degrees would make a long spike, so there
## - an upright or level stroke keeps its square end and the slanted stroke is cut
##   off inside it (the corners of N, Z, 4, 子), or
## - two slanted strokes are both cut by one line, half a thickness beyond the joint,
##   to a flat point (A, V, W, the fold at the left of 台).
## A mitre is also given up where the stroke is so fat that the cut would pass the
## middle of a segment; those two quads get square ends and overlap. write() outlines
## every quad except along its mitre cuts, so a polyline is drawn as one outline.

const ALIGN_LEFT := 0
const ALIGN_CENTER := 1
const ALIGN_RIGHT := 2

const LATIN_GRID := 12.0
const HANZI_GRID := 24.0
## Air on either side of a LATIN glyph, in grid units.
const BEARING := 1.5
## Advance of a space, and of any character the font does not have (em).
const SPACE_ADVANCE := 0.5
## Stroke thickness the tables were drawn for, as a fraction of the text height.
const WEIGHT := 0.12
const WEIGHT_HANZI := 0.07

# a joint is mitred while the cosine of its turn is above this (a turn of about 115 degrees)
const _MITRE_COS := -0.42
# how a quad ends: cut square half a thickness beyond the point; in a mitre shared with
# the next quad; with the next quad to a common flat point; cut square at the point
const _END_SQUARE := 0
const _END_MITRE := 1
const _END_POINT := 2
const _END_BUTT := 3

const LATIN: Dictionary = {
	# letters
	"A": [8, [0,0, 4,12, 8,0], [2,4.5, 6,4.5]],
	"B": [8, [0,0, 0,12, 5,12, 7,10, 7,8, 5,6, 4,6], [0,6, 6,6, 8,4, 8,2, 6,0, 0,0]],
	"C": [8, [8,9.5, 5.5,12, 2.5,12, 0,9.5, 0,2.5, 2.5,0, 5.5,0, 8,2.5]],
	"D": [8, [0,0, 0,12, 5.5,12, 8,9.5, 8,2.5, 5.5,0, 0,0]],
	"E": [7, [7,12, 0,12, 0,0, 7,0], [0,6, 5.5,6]],
	"F": [7, [7,12, 0,12, 0,0], [0,6, 5.5,6]],
	"G": [8, [8,9.5, 5.5,12, 2.5,12, 0,9.5, 0,2.5, 2.5,0, 5.5,0, 8,2.5, 8,5.5, 4.5,5.5]],
	"H": [8, [0,0, 0,12], [8,0, 8,12], [0,6, 8,6]],
	"I": [0, [0,0, 0,12]],
	"J": [6, [6,12, 6,2.5, 3.5,0, 2.5,0, 0,2.5]],
	"K": [8, [0,0, 0,12], [8,12, 0.5,4.5], [3,7, 8,0]],
	"L": [7, [0,12, 0,0, 7,0]],
	"M": [10, [0,0, 0,12, 5,3, 10,12, 10,0]],
	"N": [8, [0,0, 0,12, 8,0, 8,12]],
	"O": [8, [2.5,0, 5.5,0, 8,2.5, 8,9.5, 5.5,12, 2.5,12, 0,9.5, 0,2.5, 2.5,0]],
	"P": [8, [0,0, 0,12, 6,12, 8,10, 8,7.5, 6,5.5, 0,5.5]],
	"Q": [8, [2.5,0, 5.5,0, 8,2.5, 8,9.5, 5.5,12, 2.5,12, 0,9.5, 0,2.5, 2.5,0], [5,3, 8.5,-0.5]],
	"R": [8, [0,0, 0,12, 6,12, 8,10, 8,7.5, 6,5.5, 0,5.5], [4.8,5, 8,0]],
	"S": [8, [8,9.5, 5.5,12, 2.5,12, 0,9.5, 0,8.5, 2.5,6, 5.5,6, 8,3.5, 8,2.5, 5.5,0, 2.5,0, 0,2.5]],
	"T": [8, [0,12, 8,12], [4,12, 4,0]],
	"U": [8, [0,12, 0,2.5, 2.5,0, 5.5,0, 8,2.5, 8,12]],
	"V": [8, [0,12, 4,0, 8,12]],
	"W": [11, [0,12, 3,0, 5.5,9, 8,0, 11,12]],
	"X": [8, [0,0, 8,12], [0,12, 8,0]],
	"Y": [8, [0,12, 4,6, 8,12], [4,6, 4,0]],
	"Z": [8, [0,12, 8,12, 0,0, 8,0]],
	# digits
	"0": [7, [2.5,0, 4.5,0, 7,2.5, 7,9.5, 4.5,12, 2.5,12, 0,9.5, 0,2.5, 2.5,0]],
	"1": [3, [0,9.5, 3,12, 3,0]],
	"2": [7, [0,9.5, 2.5,12, 4.5,12, 7,9.5, 7,7.5, 0,0, 7,0]],
	"3": [7, [0,10, 2,12, 5,12, 7,10, 7,8, 5,6, 2.5,6], [5,6, 7,4, 7,2, 5,0, 2,0, 0,2]],
	"4": [7, [5,0, 5,12, 0,4, 7,4]],
	"5": [7, [7,12, 0,12, 0,7, 5,7, 7,5, 7,2, 5,0, 2,0, 0,2]],
	"6": [7, [7,10, 5,12, 2,12, 0,10, 0,2, 2,0, 5,0, 7,2, 7,5, 5,7, 0,7]],
	"7": [7, [0,12, 7,12, 2.5,0]],
	"8": [7, [2,6, 0.5,7.5, 0.5,10.5, 2,12, 5,12, 6.5,10.5, 6.5,7.5, 5,6], [2,6, 5,6, 7,4, 7,2, 5,0, 2,0, 0,2, 0,4, 2,6]],
	"9": [7, [0,2, 2,0, 5,0, 7,2, 7,10, 5,12, 2,12, 0,10, 0,7, 2,5, 7,5]],
	# punctuation and signs (a dot is a stroke half a unit long)
	".": [0, [0,0, 0,0.5]],
	",": [1, [1,0.5, 1,0, 0,-2]],
	":": [0, [0,0, 0,0.5], [0,6.5, 0,7]],
	";": [1, [1,0.5, 1,0, 0,-2], [1,6.5, 1,7]],
	"!": [0, [0,12, 0,3.5], [0,0, 0,0.5]],
	"?": [6, [0,10, 2,12, 4,12, 6,10, 6,8, 3,5.5, 3,3.5], [3,0, 3,0.5]],
	"-": [5, [0,6, 5,6]],
	"+": [6, [0,6, 6,6], [3,3, 3,9]],
	"/": [5, [0,0, 5,12]],
	"'": [0, [0,12, 0,9.5]],
	"\"": [2.5, [0,12, 0,9.5], [2.5,12, 2.5,9.5]],
	"&": [8.5, [8.5,0, 1.5,8.5, 1.5,10.5, 3,12, 4.5,12, 6,10.5, 6,9, 0,3.5, 0,2, 2,0, 4.5,0, 8.5,4.5]],
	"%": [9, [1,0, 8,12], [0,9, 0,11, 1,12, 2,12, 3,11, 3,9, 2,8, 1,8, 0,9], [6,1, 6,3, 7,4, 8,4, 9,3, 9,1, 8,0, 7,0, 6,1]],
	"#": [8, [1.5,0, 3,12], [5,0, 6.5,12], [0,4, 8,4], [0,8, 8,8]],
	"(": [3, [3,12, 0,9, 0,3, 3,0]],
	")": [3, [0,12, 3,9, 3,3, 0,0]],
	"<": [6, [6,10, 0,6, 6,2]],
	">": [6, [0,10, 6,6, 0,2]],
	"=": [6, [0,4, 6,4], [0,8, 6,8]],
	"*": [6, [3,5, 3,11], [0.4,6.5, 5.6,9.5], [0.4,9.5, 5.6,6.5]],
	# arrows, one character each
	"←": [10, [10,6, 0,6], [4,10, 0,6, 4,2]],
	"→": [10, [0,6, 10,6], [6,10, 10,6, 6,2]],
	"↑": [8, [4,0, 4,12], [0,8, 4,12, 8,8]],
	"↓": [8, [4,12, 4,0], [0,4, 4,0, 8,4]],
	"↖": [9, [9,1.5, 0,10.5], [0,5, 0,10.5, 5.5,10.5]],
	"↗": [9, [0,1.5, 9,10.5], [3.5,10.5, 9,10.5, 9,5]],
}

# 台 tai, 北 north (台北 Taipei), 夜 night, 市 market (夜市 night market), 小 small,
# 吃 eat (小吃 snacks), 大 big, 中 middle, 山 mountain, 水 water, 火 fire, 天 sky,
# 口 mouth, 入 enter (入口 entrance), 出 go out (出口 exit), 門 gate, 寺 temple, 吉 luck
# (大吉 great luck), 平 level, 安 peace (平安 safe and sound), 冰 ice, 茶 tea, 牛 ox,
# 肉 meat (牛肉 beef), 包 wrap, 子 child (包子 steamed bun), 米 rice, 光 light, 月 moon,
# 東 east, 西 west, 南 south, 花 flower, 豆 bean (豆花 tofu pudding), 龍 dragon.
const HANZI: Dictionary = {
	"台": [[12,22, 3.5,13.5, 18,14.5], [16,18, 20.5,12], [5.5,2, 5.5,10, 18.5,10, 18.5,2], [5.5,4, 18.5,4]],
	"北": [[9,22.5, 9,1.5], [2,15.5, 9,15.5], [1.5,4.5, 8.5,6.5], [14.5,22.5, 14.5,4, 16,2.5, 21.5,2.5, 22.5,7.5], [21,18.5, 15,14]],
	"夜": [[10.5,22.5, 12.5,20.5], [2,20, 22,20], [7.5,19, 5.5,13.5, 2,9], [6,13.5, 6,1.5], [13,19, 10.5,13.5, 7,10], [12,15.5, 18.5,15.5, 17,10.5, 14.5,6.5, 11.5,4, 7.5,2.5], [13.5,14, 15,11], [11.5,13.5, 14.5,7.5, 17.5,4.5, 22,2.5]],
	"市": [[10,22.5, 12.5,19.5], [1.5,18.5, 22.5,18.5], [5.5,4, 5.5,14.5, 18.5,14.5, 18.5,5.5, 17.5,4.5, 15.5,4], [12,18.5, 12,1.5]],
	"小": [[13,22.5, 13,3.5, 12,2.5, 9.5,2.5], [8,16.5, 5.5,11.5, 2,7.5], [17,16.5, 22.5,7.5]],
	"吃": [[2.5,8, 2.5,18.5, 8,18.5, 8,8], [2.5,9.5, 8,9.5], [14,22, 12,18, 9.5,14], [12.5,18, 22,18], [11,13.5, 19.5,13.5, 11.5,6, 11,4.5, 13,3, 21.5,3, 22,7]],
	"大": [[2.5,16, 21.5,16], [12,22.5, 12,15.5, 11,11.5, 9,8, 6,5, 2.5,2.5], [12,15.5, 13,11.5, 15,8, 18,5, 22,2.5]],
	"中": [[3.5,9.5, 3.5,17.5, 20.5,17.5, 20.5,9.5], [3.5,11, 20.5,11], [12,22.5, 12,1.5]],
	"山": [[12,22.5, 12,4], [3.5,17.5, 3.5,4, 20.5,4], [20.5,17.5, 20.5,2]],
	"水": [[12.5,22.5, 12.5,3.5, 11.5,2.5, 9.5,2.5], [2.5,16.5, 9,16.5, 8,11.5, 6,8, 2,4], [20.5,18, 13.5,13], [12.5,15.5, 14.5,11.5, 17.5,8, 22,4.5]],
	"火": [[7,17, 4,10.5], [19.5,17.5, 16.5,13, 14,10.5], [12,22.5, 12,15.5, 11,11.5, 9,8, 6,5, 2.5,2.5], [12,15.5, 13,11.5, 15,8, 18,5, 22,2.5]],
	"天": [[4.5,21, 19.5,21], [2.5,14, 21.5,14], [12,21, 12,13.5, 11,10, 9,7, 6,4.5, 2.5,2.5], [12,13.5, 13,10, 15,7, 18,4.5, 22,2.5]],
	"口": [[4,3.5, 4,19.5, 20,19.5, 20,3.5], [4,5.5, 20,5.5]],
	"入": [[12.5,17.5, 11,12, 8.5,7.5, 5.5,4.5, 2,2], [9,22, 11.5,21.5, 13.5,19, 15.5,10, 17.5,6, 22,2]],
	"出": [[12,22.5, 12,4.5], [4.5,19.5, 4.5,13.5, 19.5,13.5, 19.5,19.5], [3.5,11, 3.5,4.5, 20.5,4.5], [20.5,11, 20.5,2]],
	"門": [[3.5,1.5, 3.5,21.5, 10,21.5, 10,14.5, 3.5,14.5], [3.5,18, 10,18], [14,13.5, 14,21.5, 20.5,21.5, 20.5,3.5, 19.5,2.5, 17.5,2.5], [14,18, 20.5,18], [14,14.5, 20.5,14.5]],
	"寺": [[12,22.5, 12,14.5], [3.5,19, 20.5,19], [1.5,14.5, 22.5,14.5], [2,9.5, 22,9.5], [16,12, 16,3.5, 15,2.5, 12.5,2.5], [6.5,8, 9.5,4.5]],
	"吉": [[12,22.5, 12,13], [1.5,18, 22.5,18], [3.5,13, 20.5,13], [5,2, 5,9.5, 19,9.5, 19,2], [5,3.5, 19,3.5]],
	"平": [[3,21, 21,21], [5,18.5, 8,13], [19,18.5, 16,13], [1.5,11.5, 22.5,11.5], [12,21, 12,1.5]],
	"安": [[10.5,22.5, 12.5,20.5], [3.5,16.5, 3.5,19.5, 20.5,19.5, 20.5,16.5], [11,18, 8,8.5, 13,6.5, 20.5,2], [16,13.5, 15,10, 13,7, 10,4.5, 6.5,3, 3,2], [1.5,13.5, 22.5,13.5]],
	"冰": [[3,22, 5.5,18.5], [3,3.5, 6.5,15], [14.5,22.5, 14.5,3.5, 13.5,2.5, 11.5,2.5], [8,16, 11.5,16, 11,11.5, 9.5,7.5, 6.5,4.5], [20.5,18, 15.5,13.5], [14.5,16, 16.5,12, 19,8.5, 22,5]],
	"茶": [[1.5,19.5, 22.5,19.5], [8,22.5, 8,17.5], [16,22.5, 16,17.5], [2,10.5, 5.5,12, 8.5,14, 12,17.5, 15.5,14, 18.5,12, 22,10.5], [5,10, 19,10], [12,13.5, 12,3.5, 11,2.5, 9.5,2.5], [9,8, 6.5,5, 3,2.5], [15,8, 21,2.5]],
	"牛": [[7.5,20.5, 5.5,16, 3,12.5], [6,17, 20.5,17], [1.5,10.5, 22.5,10.5], [12.5,22.5, 12.5,1.5]],
	"肉": [[3.5,1.5, 3.5,18, 20.5,18, 20.5,3.5, 19.5,2.5, 17,2.5], [12,22, 11.5,17.5, 9.5,14.5, 5.5,11.5], [11.5,16, 17,12.5], [12.5,12.5, 11.5,9, 9,6.5, 5.5,5], [12,9.5, 17.5,5.5]],
	"包": [[9,22, 6.5,16.5, 2,11.5], [8,18.5, 19.5,18.5, 19.5,8.5, 18.5,7, 16.5,7], [14.5,9, 14.5,15, 7.5,15, 7.5,4, 9,2.5, 21.5,2.5, 22,6.5], [7.5,10, 14.5,10]],
	"子": [[4.5,21, 18.5,21, 12,16, 12,3.5, 11,2.5, 9,2.5], [1.5,12.5, 22.5,12.5]],
	"米": [[4.5,20, 8.5,15], [19.5,20, 15.5,15], [1.5,13.5, 22.5,13.5], [12,22.5, 12,1.5], [10.5,13, 8.5,9, 5.5,6, 2,4], [13.5,13, 15.5,9, 18.5,6, 22,4]],
	"光": [[12,22.5, 12,12.5], [5,20, 8.5,14.5], [19,20, 15.5,14.5], [1.5,12.5, 22.5,12.5], [9.5,12.5, 9.5,10, 8.5,7, 6.5,4.5, 2.5,2.5], [14,12.5, 14,4, 15.5,2.5, 21,2.5, 21.5,7]],
	"月": [[3.5,2.5, 5.5,3.5, 7.5,5.5, 8.5,9, 8.5,20.5, 18.5,20.5, 18.5,3.5, 17.5,2.5, 15.5,2.5], [8.5,15.5, 18.5,15.5], [8.5,10.5, 18.5,10.5]],
	"東": [[2,19.5, 22,19.5], [12,22.5, 12,1.5], [5,10.5, 5,16.5, 19,16.5, 19,10.5, 5,10.5], [5,13.5, 19,13.5], [11.5,10, 9,7, 6,5, 2,3.5], [12.5,10, 15,7, 18,5, 22,3.5]],
	"西": [[1.5,20.5, 22.5,20.5], [4.5,2, 4.5,16.5, 19.5,16.5, 19.5,2], [4.5,4, 19.5,4], [9.5,20.5, 9.5,13, 8,9.5, 5,7.5], [14.5,20.5, 14.5,10, 16,9, 19.5,9]],
	"南": [[1.5,19, 22.5,19], [12,22.5, 12,15.5], [4,1.5, 4,15.5, 20,15.5, 20,3.5, 19,2.5, 17,2.5], [8,14, 10.5,10.5], [16,14, 13.5,10.5], [6,10, 18,10], [5.5,6.5, 18.5,6.5], [12,10, 12,1.5]],
	"花": [[1.5,19.5, 22.5,19.5], [8,22.5, 8,17], [16,22.5, 16,17], [9.5,15.5, 7,11, 2,6.5], [8,12.5, 8,1.5], [21,14.5, 16.5,10, 9.5,7], [14.5,16, 14.5,4, 16,2.5, 21.5,2.5, 22.5,7.5]],
	"豆": [[2.5,21, 21.5,21], [6.5,11.5, 6.5,17, 17.5,17, 17.5,11.5, 6.5,11.5], [7.5,9, 9.5,5.5], [16.5,9, 14.5,5.5], [1.5,4, 22.5,4]],
	"龍": [[5.5,22.5, 7,20.5], [2,20, 11.5,20], [4,18.5, 5.5,15.5], [9.5,18.5, 8,15.5], [1.5,15, 12,15], [4,1.5, 4,12.5, 10,12.5, 10,3.5, 9,2.5, 7.5,2.5], [4,9.5, 10,9.5], [4,6.5, 10,6.5], [13.5,22.5, 13.5,17, 20.5,17, 20.5,14, 13.5,14, 13.5,4, 15,2.5, 21.5,2.5, 22,5.5], [13.5,20, 21.5,20], [13.5,11, 20.5,11], [13.5,8, 20.5,8], [13.5,5.5, 20.5,5.5]],
}

static var _cache: Dictionary = {}   # character -> [advance (em), Array of PackedVector2Array (em)]


## True if the font draws this character (a space counts: it is a glyph without strokes).
static func has(ch: String) -> bool:
	return not _glyph(ch).is_empty()


## The strokes of one character as polylines in em units, x from the pen position
## (side bearing included). Empty for a space and for a character the font lacks.
static func strokes(ch: String) -> Array:
	var out: Array = []
	var glyph := _glyph(ch)
	if glyph.is_empty():
		return out
	for line: PackedVector2Array in glyph[1]:
		out.append(line.duplicate())
	return out


## Em units the pen moves for this character, side bearings included. 1.0 for a hanzi,
## the advance of a space for a character the font lacks.
static func advance(ch: String) -> float:
	var glyph := _glyph(ch)
	if glyph.is_empty():
		return SPACE_ADVANCE
	return float(glyph[0])


## Width of the text in the unit of `height`. tracking is extra air between neighbouring
## characters, in em.
static func measure(text: String, height: float, tracking: float = 0.0) -> float:
	var ems := 0.0
	for ch in text:
		ems += advance(ch)
	return (ems + tracking * maxi(text.length() - 1, 0)) * height


## The strokes of the text as polylines in the text plane: x right, y up, the origin on
## the baseline at the left end, the middle or the right end of the text.
static func polylines(text: String, height: float, align: int = ALIGN_CENTER, tracking: float = 0.0) -> Array:
	var out: Array = []
	var pen := 0.0
	if align == ALIGN_CENTER:
		pen = -0.5 * measure(text, height, tracking)
	elif align == ALIGN_RIGHT:
		pen = -measure(text, height, tracking)
	for ch in text:
		var glyph := _glyph(ch)
		if glyph.is_empty():
			pen += (SPACE_ADVANCE + tracking) * height
			continue
		for line: PackedVector2Array in glyph[1]:
			var placed := PackedVector2Array()
			placed.resize(line.size())
			for i in line.size():
				placed[i] = Vector2(pen + line[i].x * height, line[i].y * height)
			out.append(placed)
		pen += (float(glyph[0]) + tracking) * height
	return out


## The text as quads (4 points each, in order round the outline) in the text plane:
## one per stroke segment, `thickness` wide, square ends, mitred joints (see the header).
static func quads(text: String, height: float, thickness: float, align: int = ALIGN_CENTER, tracking: float = 0.0) -> Array:
	var out: Array = []
	var cuts: PackedByteArray = PackedByteArray()
	for line: PackedVector2Array in polylines(text, height, align, tracking):
		_stroke_quads(line, thickness, out, cuts)
	return out


## Writes the quads of the text into `buf`, in the XY plane of `xf` (z = 0: x right,
## y up, origin on the baseline at the alignment point). `edge` is the WireBuf code of
## the outline (0 for none). Returns the width of the text.
## Strokes that cross lie in one plane; drawn with an outline they fight for the same
## depth where they overlap. `lift` stacks them instead: every quad is raised by `lift`
## over the one before (z = 0 .. 31 * lift, then from 0 again), a millimetre or two
## for letters a metre tall. Text without an outline does not need it.
static func write(buf: WireBuf, text: String, xf: Transform3D, height: float, thickness: float,
		edge: float = WireBuf.LINE, align: int = ALIGN_CENTER, tracking: float = 0.0, lift: float = 0.0) -> float:
	var list: Array = []
	var cuts: PackedByteArray = PackedByteArray()
	for line: PackedVector2Array in polylines(text, height, align, tracking):
		_stroke_quads(line, thickness, list, cuts)
	for i in list.size():
		var q: PackedVector2Array = list[i]
		var z := lift * (i % 32)
		buf.quad(xf * Vector3(q[0].x, q[0].y, z), xf * Vector3(q[1].x, q[1].y, z),
				xf * Vector3(q[2].x, q[2].y, z), xf * Vector3(q[3].x, q[3].y, z),
				edge, WireBuf.NONE if (cuts[i] & 2) != 0 else edge, edge, WireBuf.NONE if (cuts[i] & 1) != 0 else edge)
	return measure(text, height, tracking)


# [advance, strokes] of a character, or an empty array if the font lacks it.
static func _glyph(ch: String) -> Array:
	var key := ch.substr(0, 1).to_upper()
	if _cache.has(key):
		return _cache[key]
	var glyph: Array = []
	if LATIN.has(key):
		var src: Array = LATIN[key]
		var lines: Array = []
		for i in range(1, src.size()):
			lines.append(_points(src[i], LATIN_GRID, BEARING))
		glyph = [(float(src[0]) + 2.0 * BEARING) / LATIN_GRID, lines]
	elif HANZI.has(key):
		var lines: Array = []
		for flat: Array in HANZI[key]:
			lines.append(_points(flat, HANZI_GRID, 0.0))
		glyph = [1.0, lines]
	elif key == " ":
		glyph = [SPACE_ADVANCE, []]
	else:
		return glyph
	_cache[key] = glyph
	return glyph


static func _points(flat: Array, grid: float, shift: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, flat.size() - 1, 2):
		out.append(Vector2((float(flat[i]) + shift) / grid, float(flat[i + 1]) / grid))
	return out


# One polyline to quads, appended to `out` (points: start right, end right, end left,
# start left, so the first and third edges are the long sides). `cuts` gets one byte
# per quad: bit 1 = the start is a mitre cut shared with the quad before, bit 2 = the
# end is one.
static func _stroke_quads(line: PackedVector2Array, thickness: float, out: Array, cuts: PackedByteArray) -> void:
	var pts := PackedVector2Array()
	for p in line:
		if pts.is_empty() or p.distance_squared_to(pts[pts.size() - 1]) > 1.0e-12:
			pts.append(p)
	var closed := pts.size() > 3 and pts[0].distance_squared_to(pts[pts.size() - 1]) <= 1.0e-12
	if closed:
		pts.remove_at(pts.size() - 1)
	var n := pts.size()
	if n < 2:
		return
	var segs := n if closed else n - 1
	var half := thickness * 0.5
	var dirs := PackedVector2Array()
	var lens := PackedFloat32Array()
	for i in segs:
		var d := pts[(i + 1) % n] - pts[i]
		lens.append(d.length())
		dirs.append(d.normalized())
	# How the segment before point i ends there (ends[i]) and how the one after it starts
	# (starts[i]): one of the _END_* kinds, cut along the line through the point (or half
	# a thickness beyond it) whose normal is normals[i].
	var normals := PackedVector2Array()
	var ends := PackedByteArray()
	var starts := PackedByteArray()
	normals.resize(n)
	ends.resize(n)
	starts.resize(n)
	ends.fill(_END_SQUARE)
	starts.fill(_END_SQUARE)
	for i in n:
		if not closed and (i == 0 or i == n - 1):
			continue
		var before := (i + segs - 1) % segs
		var cos_turn := dirs[before].dot(dirs[i])
		if cos_turn < _MITRE_COS:
			var level_before := _is_level(dirs[before])
			if level_before != _is_level(dirs[i]):
				ends[i] = _END_SQUARE if level_before else _END_BUTT
				starts[i] = _END_BUTT if level_before else _END_SQUARE
			else:
				normals[i] = (dirs[before] - dirs[i]).normalized()
				ends[i] = _END_POINT
				starts[i] = _END_POINT
			continue
		# how far a mitre leans along the two segments: not past the middle of either
		var lean := half * sqrt(maxf(1.0 - cos_turn, 0.0) / (1.0 + cos_turn))
		if lean <= 0.5 * minf(lens[before], lens[i]):
			normals[i] = dirs[before] + dirs[i]
			ends[i] = _END_MITRE
			starts[i] = _END_MITRE
	for i in segs:
		var j := (i + 1) % n
		var d := dirs[i]
		var a := _cut(pts[i], -d, d, half, normals[i], starts[i])
		var b := _cut(pts[j], d, d, half, normals[j], ends[j])
		out.append(PackedVector2Array([a[1], b[1], b[0], a[0]]))
		cuts.append((1 if starts[i] == _END_MITRE else 0) | (2 if ends[j] == _END_MITRE else 0))


# True for a stroke direction that runs along the grid (upright or level).
static func _is_level(dir: Vector2) -> bool:
	return absf(dir.x) < 1.0e-4 or absf(dir.y) < 1.0e-4


# The two corners [left, right] of a quad at one of its ends. `outward` points out of
# the segment there, `travel` is the direction of the segment (left and right are seen
# along it).
static func _cut(point: Vector2, outward: Vector2, travel: Vector2, half: float, normal: Vector2, kind: int) -> PackedVector2Array:
	var side := Vector2(-travel.y, travel.x) * half
	var reach := half if kind == _END_SQUARE or kind == _END_POINT else 0.0
	if kind == _END_SQUARE or kind == _END_BUTT:
		normal = outward
	var along := outward.dot(normal)
	return PackedVector2Array([
		point + side + outward * ((reach - side.dot(normal)) / along),
		point - side + outward * ((reach + side.dot(normal)) / along)])
