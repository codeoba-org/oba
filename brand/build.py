# /// script
# dependencies = ["fonttools[woff]", "skia-pathops"]
# ///
"""Draws oba's logo: a felt tent of a nomad camp (an "oba"), with its door half open.

Run from anywhere: uv run brand/build.py    (needs rsvg-convert and magick for the PNG and ICO files)

The tent has the same proportions as the ones in Codeoba's own artwork. Every file is one flattened path,
so the gaps are really open and the logo works in one color on any background."""
import io, math, subprocess
from pathlib import Path
import pathops
from fontTools.misc.transform import Transform as T
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib.path import parse_path
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

HERE = Path(__file__).resolve().parent
SITE = HERE.parent / 'site'
FONT = SITE / 'node_modules/@fontsource-variable/unbounded/files/unbounded-latin-wght-normal.woff2'
MADDER, WOOL, INK = '#9c1f2e', '#f3eee6', '#1a1214'

def P(): return pathops.Path()
def union(*ps):
    r = P(); pathops.union([c for p in ps for c in p.contours], r.getPen()); return r
def cut(a, *bs): return pathops.op(a, union(*bs), pathops.PathOp.DIFFERENCE)
def both(a, b): return pathops.op(a, b, pathops.PathOp.INTERSECTION)
def move(p, t):
    r = P(); p.draw(TransformPen(r.getPen(), t)); return r
def shape(d):
    r = P(); parse_path(d, r.getPen()); return r
def rect(x, y, w, h, r=0):
    if not r: return shape(f'M{x} {y}h{w}v{h}h{-w}z')
    k = r * .44772; a = r - k
    return shape(f'M{x+r} {y}h{w-2*r}c{a} 0 {r} {k} {r} {r}v{h-2*r}c0 {a} {-k} {r} {-r} {r}h{-(w-2*r)}c{-a} 0 {-r} {-k} {-r} {-r}v{-(h-2*r)}c0 {-a} {k} {-r} {r} {-r}z')
def grow(p, d):
    s = P(); p.draw(s.getPen()); s.stroke(2 * d, pathops.LineCap.ROUND_CAP, pathops.LineJoin.ROUND_JOIN, 4); s.convertConicsToQuads(); return union(p, s)

def tent(w=100, small=False):
    """Stands on y = 0, centred on x = 0."""
    h = w * .72; wall = h * .46; r = w / 2; g = w * (.05 if small else .032)
    body = shape(f'M{-r*.94} 0L{-r*.98} {-wall}C{-r*.8} {-h*.78} {-r*.42} {-h*.95} {-r*.2} {-h*.97}L{r*.2} {-h*.97}C{r*.42} {-h*.95} {r*.8} {-h*.78} {r*.98} {-wall}L{r*.94} 0Z')
    crown = rect(-r * .19, -h * 1.09, r * .38, h * .085, h * .035)
    door = rect(-r * .25, -wall * .86, r * .5, wall * 1.2, r * .12)
    eave = rect(-r * 1.1, -wall - g * .5, r * 2.2, g)
    xs = (-.62, 0, .62) if small else (-1, -.5, 0, .5, 1)
    ribs = [shape(f'M{x*r*.2-g*.28} {-h*.95}L{x*r*.82-g*.38} {-wall-g}L{x*r*.82+g*.38} {-wall-g}L{x*r*.2+g*.28} {-h*.95}Z') for x in xs]
    gaps = [eave, grow(door, g * .9), *ribs]
    if small:
        gaps.append(rect(-r * 1.1, -wall * .5 - g * .3, r * 2.2, g * .8))
    else:
        # The woven band that holds the felt: two ropes with a row of diamonds between them.
        top, bottom = wall * .78, wall * .36; mid = (top + bottom) / 2; n = 12; step = r * 1.88 / n; a = step * .36; b = (top - bottom) * .33
        gaps += [rect(-r * 1.1, -f - g * .3, r * 2.2, g * .6) for f in (top, bottom)]
        gaps += [shape(f'M{x-a} {-mid}L{x} {-mid-b}L{x+a} {-mid}L{x} {-mid+b}Z') for x in (-r * .94 + (i + .5) * step for i in range(n))]
    flap = both(door, rect(r * .02, -h, w, h))             # half open: the right side is the door, the left the way in
    return union(cut(body, *gaps), crown, flap)

def word(size, text='oba'):
    tt = instantiateVariableFont(TTFont(FONT), {'wght': 700}); tt.flavor = None
    b = io.BytesIO(); tt.save(b); tt = TTFont(io.BytesIO(b.getvalue()))
    gs, cmap, k, x, parts = tt.getGlyphSet(), tt.getBestCmap(), size / tt['head'].unitsPerEm, 0, []
    for ch in text:
        g = P(); name = cmap[ord(ch)]
        gs[name].draw(TransformPen(g.getPen(glyphSet=gs), T(k, 0, 0, -k, x, 0))); parts.append(g)
        x += gs[name].width * k - size * .02
    return union(*parts)

def path(p, digits=2):
    pen = SVGPathPen(None, ntos=lambda v: f'{v:.{digits}f}'.rstrip('0').rstrip('.') or '0'); p.draw(pen); return pen.getCommands()

def svg(p, color, pad=0, back=None, box=None):
    x0, y0, x1, y1 = box or p.bounds
    x0 -= pad; y0 -= pad; w = x1 + pad - x0; h = y1 + pad - y0
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{x0:.2f} {y0:.2f} {w:.2f} {h:.2f}">'
            + (back or '') + f'<path fill="{color}" d="{path(p)}"/></svg>\n')

def lockup():
    t = tent(); w = word(74); x0, y0, x1, y1 = w.bounds
    return union(t, move(w, T().translate(66 - x0, 0)))

def icon(radius=22):
    t = move(tent(82, small=True), T().translate(50, 81))
    return svg(t, WOOL, back=f'<rect width="100" height="100" rx="{radius}" fill="{MADDER}"/>', box=(0, 0, 100, 100))

def hills(width=1600, height=520):
    """The land behind the camp, as contour lines. Used by the website."""
    bell = lambda x, c, h, s: h * math.exp(-((x - c) / s) ** 2)
    shapes = [lambda x: bell(x, 330, 470, 210) + bell(x, 980, 200, 260) + bell(x, 1560, 330, 200),
              lambda x: bell(x, 1190, 400, 215) + bell(x, 640, 230, 190) + bell(x, 20, 260, 170),
              lambda x: bell(x, 400, 150, 260) + bell(x, 850, 130, 190) + bell(x, 1420, 170, 210)]
    page = rect(0, -height, width, height); art = P()
    for f in shapes:
        sky = shape(f'M-90 {-height-90}L{width+90} {-height-90}' + ''.join(f'L{x} {-f(x):.2f}' for x in range(width + 90, -91, -10)) + 'Z')
        hill = cut(rect(-90, -height - 90, width + 180, height + 90), sky)
        art = cut(art, grow(hill, 9)); d = 0; i = 0
        while d < 230:
            t = max(6.5 - i * .3, 3)
            line = both(grow(sky, d + t), hill)
            art = union(art, cut(line, grow(sky, d)) if d else line); d += t + 9.5; i += 1
    return both(art, page)

def preview():
    """The picture that chats and social networks show: 1200 x 630."""
    camp = union(*[move(tent(w), T().translate(x, 548)) for x, w in ((150, 170), (345, 130), (600, 250), (855, 140), (1050, 180))])
    line = lambda text, y: move(word(62, text), T().translate(70, y))
    land = move(hills(), T().translate(-60, 548).scale(.8))
    art = f'<path fill="#7f1524" d="{path(land, 1)}"/><path fill="{MADDER}" d="{path(grow(move(camp, T()), 7), 1)}"/><rect y="548" width="1200" height="82" fill="{INK}"/>'
    text = union(move(lockup(), T().translate(70 + 40, 118).scale(.8)), line('Ruby and Svelte,', 214), line('one folder per page', 288))
    return svg(union(camp, text), WOOL, back=f'<rect width="1200" height="630" fill="{MADDER}"/>' + art, box=(0, 0, 1200, 630))

def png(source, target, width, height=None):
    subprocess.run(['rsvg-convert', '-w', str(width), *(['-h', str(height)] if height else []), str(source), '-o', str(target)], check=True)

def main():
    public = SITE / 'public'
    for name, art, color in (('oba-mark', tent(), MADDER), ('oba-mark-wool', tent(), WOOL), ('oba-mark-small', tent(small=True), MADDER),
                             ('oba-logo', lockup(), MADDER), ('oba-logo-wool', lockup(), WOOL), ('oba-logo-ink', lockup(), INK)):
        (HERE / f'{name}.svg').write_text(svg(art, color))
    (HERE / 'oba-icon.svg').write_text(icon())
    (HERE / 'square.svg').write_text(icon(0))               # phones cut their own corners
    (public / 'icon.svg').write_text(icon())
    png(HERE / 'square.svg', public / 'apple-touch-icon.png', 180)
    png(HERE / 'oba-icon.svg', HERE / 'oba-icon.png', 512)
    subprocess.run(['magick', str(HERE / 'oba-icon.png'), '-define', 'icon:auto-resize=48,32,16', str(public / 'favicon.ico')], check=True)
    (HERE / 'square.svg').write_text(preview())
    png(HERE / 'square.svg', public / 'og.png', 1200)
    (HERE / 'square.svg').unlink()
    x0, y0, x1, y1 = lockup().bounds
    (public / 'hills.svg').write_text(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 -520 1600 520" preserveAspectRatio="xMidYMax slice"><path fill="#7f1524" d="{path(hills(), 1)}"/></svg>\n')
    (SITE / 'web/art.ts').write_text(
        '// Made by brand/build.py. Do not edit.\n'
        f"export const logo = {{ box: '{x0:.2f} {y0:.2f} {x1-x0:.2f} {y1-y0:.2f}', path: '{path(lockup())}' }}\n")

if __name__ == '__main__': main()
