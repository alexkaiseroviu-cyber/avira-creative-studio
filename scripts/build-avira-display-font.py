from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from pathlib import Path

UPM = 1000
family = "AVIRA Display Prototype"
style = "Regular"
out = Path("assets/fonts/AVIRADisplayPrototype-Regular.ttf")

def polygon(points):
    pen = TTGlyphPen(None)
    pen.moveTo(points[0])
    for point in points[1:]: pen.lineTo(point)
    pen.closePath()
    return pen.glyph()

def glyph_a():
    pen = TTGlyphPen(None)
    pen.moveTo((80, 0)); pen.lineTo((250, 760)); pen.lineTo((410, 760)); pen.lineTo((580, 0)); pen.lineTo((435, 0)); pen.lineTo((395, 190)); pen.lineTo((265, 190)); pen.lineTo((225, 0)); pen.closePath()
    pen.moveTo((290, 330)); pen.lineTo((365, 330)); pen.lineTo((328, 530)); pen.closePath()
    return pen.glyph()

def glyph_r():
    pen = TTGlyphPen(None)
    pen.moveTo((80, 0)); pen.lineTo((80, 760)); pen.lineTo((350, 760)); pen.lineTo((470, 680)); pen.lineTo((470, 490)); pen.lineTo((350, 410)); pen.lineTo((80, 410)); pen.closePath()
    pen.moveTo((220, 525)); pen.lineTo((330, 525)); pen.lineTo((350, 545)); pen.lineTo((350, 625)); pen.lineTo((330, 645)); pen.lineTo((220, 645)); pen.closePath()
    pen.moveTo((300, 410)); pen.lineTo((445, 0)); pen.lineTo((590, 0)); pen.lineTo((420, 410)); pen.closePath()
    return pen.glyph()

def glyph_period():
    return polygon([(80, 0), (170, 0), (200, 30), (200, 120), (170, 150), (80, 150), (50, 120), (50, 30)])

glyphs = {
    ".notdef": polygon([(0, 0), (500, 0), (500, 700), (0, 700)]),
    "space": TTGlyphPen(None).glyph(),
    "A": glyph_a(),
    "V": polygon([(50, 760), (200, 760), (330, 170), (460, 760), (610, 760), (410, 0), (250, 0)]),
    "I": polygon([(100, 0), (480, 0), (480, 125), (370, 125), (370, 635), (480, 635), (480, 760), (100, 760), (100, 635), (210, 635), (210, 125), (100, 125)]),
    "R": glyph_r(),
    "period": glyph_period(),
}

advance = {".notdef": 620, "space": 230, "A": 660, "V": 660, "I": 580, "R": 660, "period": 250}
fb = FontBuilder(UPM, isTTF=True)
fb.setupGlyphOrder(list(glyphs))
fb.setupGlyf(glyphs)
fb.setupHorizontalMetrics({name: (advance[name], 0) for name in glyphs})
fb.setupHorizontalHeader(ascent=800, descent=-200)
fb.setupCharacterMap({32: "space", 46: "period", 65: "A", 73: "I", 82: "R", 86: "V"})
fb.setupOS2(sTypoAscender=800, sTypoDescender=-200, usWinAscent=800, usWinDescent=200)
fb.setupNameTable({
    "familyName": family,
    "styleName": style,
    "fullName": f"{family} {style}",
    "psName": "AVIRADisplayPrototype-Regular",
    "uniqueFontIdentifier": "AVIRA Display Prototype 1.0",
})
fb.setupPost()
fb.setupHead(unitsPerEm=UPM)
out.parent.mkdir(parents=True, exist_ok=True)
fb.save(out)
print(out, out.stat().st_size)
