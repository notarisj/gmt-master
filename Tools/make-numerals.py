#!/usr/bin/env python3
"""Makes "Watch Numerals.ttf", the digits of the clock, which are those of the watch's date.

Usage: make-numerals.py "Watch Numerals.ttf"

They are drawn over the numbers 20 to 29 on the date wheel of the model, which are too small there for smooth curves. All
are equally far apart, whatever their widths, so the 1 takes up less room than on the wheel. The watch has no colon or
full stop.
"""
import sys

from shapes import cubic, disc, hole, oval, solid
from truetype import write_font

FAMILY, POSTSCRIPT = "Watch Numerals", "WatchNumerals-Regular"
HEIGHT = 700
GAP = 118         # Between two digits.
DOT = 54          # The radius of the colon's.


def outline(*pieces):
    """A closed line through points, and curves given as two handles and an end."""
    loop = []
    for piece in pieces:
        if isinstance(piece[0], tuple): loop += cubic(loop[-1], *piece, steps=5)
        else: loop.append(piece)
    return solid(loop[:-1] if loop[0] == loop[-1] else loop)


def six():
    return outline((606, 514), ((560, 650), (480, 700), (340, 700)), ((115, 700), (0, 570), (0, 355)), ((0, 135), (115, 0), (310, 0)),
                   ((495, 0), (606, 90), (606, 238)), ((606, 370), (485, 449), (335, 449)), ((235, 449), (172, 416), (93, 386)),
                   ((90, 525), (190, 623), (340, 623)), ((440, 623), (474, 585), (495, 495))) + hole(oval(110, 79, 512, 371))


def digits():
    """The width of each and its loops."""
    return [
        (631, solid(oval(0, 0, 631, 700)) + hole(oval(100, 88, 531, 612))),
        (140, outline((0, 0), (0, 16), ((12, 26), (23, 40), (23, 62)), (23, 638), ((23, 660), (12, 674), (0, 684)), (0, 700), (140, 700),
                      (140, 684), ((128, 674), (117, 660), (117, 638)), (117, 62), ((117, 40), (128, 26), (140, 16)), (140, 0))),
        (612, outline((26, 431), ((26, 590), (170, 700), (345, 700)), ((500, 700), (612, 612), (612, 488)), ((612, 330), (420, 290), (268, 233)),
                      ((175, 198), (121, 160), (121, 87)), (558, 87), (606, 128), (606, 0), (4, 0), (0, 50), ((0, 250), (170, 292), (342, 351)),
                      ((450, 388), (505, 420), (505, 487)), ((505, 562), (432, 614), (340, 614)), ((215, 614), (112, 556), (128, 429)))),
        (644, outline((50, 567), ((130, 655), (205, 700), (318, 700)), ((490, 700), (595, 636), (595, 518)), ((595, 470), (558, 432), (526, 377)),
                      ((600, 335), (644, 285), (644, 213)), ((644, 70), (500, 0), (307, 0)), ((155, 0), (90, 46), (0, 148)), (81, 213),
                      ((143, 122), (195, 84), (307, 84)), ((460, 84), (539, 125), (539, 213)), ((539, 300), (430, 324), (340, 324)),
                      ((300, 324), (268, 321), (233, 316)), (230, 412), (375, 410), ((440, 410), (500, 450), (500, 510)),
                      ((500, 588), (430, 628), (333, 628)), ((245, 628), (180, 590), (115, 509)))),
        (623, outline((0, 158), (0, 221), (247, 700), (567, 700), (535, 643), (535, 245), (583, 245), (623, 278), (623, 125), (583, 158),
                      (535, 158), (535, 48), (559, 0), (416, 0), (440, 48), (440, 158))
              + hole(outline((440, 613), (298, 613), (145, 328), ((118, 277), (135, 245), (185, 245)), (440, 245))[0])),
        (629, outline((24, 700), (604, 700), (604, 570), (586, 615), (114, 615), (114, 449), ((190, 473), (260, 486), (340, 486)),
                      ((510, 486), (629, 390), (629, 240)), ((629, 95), (500, 0), (301, 0)), ((160, 0), (85, 36), (0, 118)), (67, 198),
                      ((130, 112), (200, 79), (303, 79)), ((435, 79), (537, 148), (537, 247)), ((537, 348), (440, 403), (313, 403)),
                      ((205, 403), (130, 382), (63, 317)), (24, 333))),
        (606, six()),
        (625, outline((0, 700), (620, 700), (625, 611), (307, 54), (326, 0), (157, 0), (157, 20), (218, 77), (485, 552),
                      ((506, 590), (490, 614), (452, 614)), (53, 614), (0, 540))),
        (642, outline((109, 379), ((85, 420), (44, 450), (44, 516)), ((44, 640), (170, 700), (321, 700)), ((472, 700), (598, 640), (598, 516)),
                      ((598, 450), (557, 420), (533, 379)), ((590, 325), (642, 290), (642, 212)), ((642, 70), (500, 0), (321, 0)),
                      ((142, 0), (0, 70), (0, 212)), ((0, 290), (52, 325), (109, 379)))
              + hole(oval(143, 417, 499, 629)) + hole(oval(98, 80, 544, 340))),
        (606, [[(606 - q[0], 700 - q[1], *q[2:]) for q in loop] for loop in six()]),
    ]


def main(target):
    def glyph(width, loops, gap=GAP):
        return round(width + gap), [[(round(q[0] + gap / 2), round(q[1]), *q[2:]) for q in loop] for loop in loops]
    glyphs = [(500, []), (260, [])] + [glyph(*digit) for digit in digits()]
    glyphs.append(glyph(DOT * 2, disc(DOT, 140, DOT) + disc(DOT, 514, DOT)))
    glyphs.append(glyph(DOT * 2, disc(DOT, DOT, DOT)))
    write_font(target, glyphs, {32: 1, 58: 12, 46: 13, **{48 + d: 2 + d for d in range(10)}}, FAMILY, POSTSCRIPT, HEIGHT)


main(sys.argv[1])
