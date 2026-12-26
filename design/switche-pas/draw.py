"""Draws the taped light switch: SWITCHE PAS in marker on painter's tape.

Three frames of one object:
  on    the switch is up, the tape holds it there
  off   someone is pushing it down, the tape stretches
  snap  just let go, the tape overshoots before it settles

Usage: python3 draw.py OUTDIR   (needs shapely)
"""
import math, random, sys, pathlib
from shapely.geometry import Polygon, Point
from shapely.ops import unary_union
from shapely import affinity

R = random.Random(1969)
W, H = 460, 560
CX, CY = 230, 268          # centre of the plate
TAPE_Y = 214               # centre line of the tape
TAPE_H = 84

# Letters as pen strokes, in a 1x1 box, y down. Written the way someone prints
# a note for a light switch: capitals, quick, not careful.
L = {
 'S': (.74, [[(.92,.17),(.58,.0),(.16,.12),(.2,.36),(.62,.52),(.9,.74),(.6,.99),(.04,.88)]]),
 'W': (1.12, [[(.0,.03),(.13,.5),(.27,.99)],[(.27,.99),(.38,.62),(.5,.28)],[(.5,.28),(.63,.66),(.73,.98)],[(.73,.98),(.87,.5),(1.0,.0)]]),
 'I': (.2, [[(.5,.02),(.44,.5),(.52,.99)]]),
 'T': (.82, [[(.0,.06),(.5,.02),(1.0,.03)],[(.52,.0),(.49,.5),(.46,1.0)]]),
 'C': (.76, [[(.95,.2),(.62,.01),(.2,.22),(.05,.58),(.27,.93),(.62,1.0),(.98,.8)]]),
 'H': (.78, [[(.08,.0),(.05,.5),(.1,1.0)],[(.95,.03),(.92,.5),(.94,.98)],[(.05,.53),(.5,.48),(.95,.49)]]),
 'E': (.66, [[(.1,.0),(.07,.5),(.1,1.0)],[(.08,.03),(.5,.02),(.95,.0)],[(.08,.5),(.45,.47),(.8,.49)],[(.08,.98),(.5,.98),(1.0,.94)]]),
 'P': (.72, [[(.1,.02),(.12,.5),(.07,1.02)],[(.06,.05),(.55,.0),(.95,.22),(.7,.5),(.12,.56)]]),
 'A': (.86, [[(.0,1.0),(.22,.5),(.5,.0)],[(.5,.0),(.74,.5),(1.0,1.0)],[(.17,.68),(.5,.64),(.86,.65)]]),
}

def catmull(p, n=9):
    if len(p) < 3: return p
    q = [p[0]] + p + [p[-1]]; out = []
    for i in range(1, len(q) - 2):
        a, b, c, d = q[i-1], q[i], q[i+1], q[i+2]
        for k in range(n):
            t = k / n
            out.append(tuple(.5*((2*b[j]) + (-a[j]+c[j])*t + (2*a[j]-5*b[j]+4*c[j]-d[j])*t*t + (-a[j]+3*b[j]-3*c[j]+d[j])*t**3) for j in (0, 1)))
    return out + [p[-1]]

def pen(points, w):
    """A chisel marker: thick one way, thinner the other, heavier where it lands."""
    dots = []
    n = len(points)
    for i, (x, y) in enumerate(points):
        a, b = points[max(0, i-1)], points[min(n-1, i+1)]
        ang = math.atan2(b[1]-a[1], b[0]-a[0])
        k = .84 + .26*abs(math.sin(ang - math.radians(28)))
        k *= 1.10 if i < 2 else (.93 if i > n-3 else 1)
        k *= 1 + R.uniform(-.035, .035)
        dots.append(affinity.scale(Point(x + R.uniform(-.25,.25), y + R.uniform(-.25,.25)).buffer(w*k/2, 6), 1.0, .93))
    return unary_union([unary_union([dots[i], dots[i+1]]).convex_hull for i in range(n-1)])

def write(text, height, w, gap):
    x, shapes = 0, []
    for ch in text:
        if ch == ' ': x += height*.46; continue
        adv, strokes = L[ch]
        h = height*R.uniform(.95, 1.05); dy = R.uniform(-2.2, 2.2); lean = R.uniform(-.035, .05)
        for s in strokes:
            pts = [(x + (px + R.uniform(-.018,.018))*adv*height - (py-.5)*lean*height, dy + (py + R.uniform(-.018,.018))*h) for px, py in s]
            shapes.append(pen(catmull(pts), w))
        x += adv*height + gap*R.uniform(.8, 1.25)
    return unary_union(shapes), x

def torn(x, y0, y1, side):
    pts, y = [], y0
    while y < y1:
        pts.append((x + side*R.uniform(-1, 6.5), y)); y += R.uniform(3.5, 8)
    return pts + [(x + side*R.uniform(-1, 4), y1)]

def tape_shape():
    x0, x1, y0, y1 = 14, W-14, TAPE_Y-TAPE_H/2, TAPE_Y+TAPE_H/2
    top = [(x, y0 + math.sin(x/61)*1.1) for x in range(int(x0), int(x1), 9)]
    bot = [(x, y1 + math.sin(x/47+2)*1.0) for x in range(int(x1), int(x0), -9)]
    return Polygon(top + torn(x1, y0, y1, 1) + bot + torn(x0, y0, y1, -1)[::-1]).buffer(0)

def sag(amount):
    # the bump under the tape is the switch: only the middle moves
    return lambda x, y: (x, y + amount*math.exp(-((x-CX)/74)**2)*(1 + .10*(y-TAPE_Y)/TAPE_H))

def warp(g, f):
    def ring(r):
        c = list(r.coords); out = []
        for (ax, ay), (bx, by) in zip(c, c[1:]):
            n = max(1, int(math.hypot(bx-ax, by-ay)//7))
            out += [f(ax+(bx-ax)*k/n, ay+(by-ay)*k/n) for k in range(n)]
        return out
    polys = g.geoms if hasattr(g, 'geoms') else [g]
    return [([ring(p.exterior)] + [ring(i) for i in p.interiors]) for p in polys]

def d(rings_by_poly):
    out = []
    for rings in rings_by_poly:
        for r in rings: out.append('M' + 'L'.join(f'{x:.1f} {y:.1f}' for x, y in r) + 'Z')
    return ''.join(out)

tape = tape_shape()
words, width = write('SWITCHE PAS', 45, 9.6, 6.6)
words = affinity.translate(affinity.rotate(affinity.scale(words, 1, 1), -1.3, origin='center'), 0, 0)
bx = words.bounds
fit = min(1, (W-74)/(bx[2]-bx[0]))
words = affinity.scale(words, fit, 1.06, origin=(bx[0], bx[1])); bx = words.bounds
words = affinity.translate(words, W/2-(bx[0]+bx[2])/2 + 3, TAPE_Y-(bx[1]+bx[3])/2 + 1).simplify(.22)

creases = [[(x, TAPE_Y-TAPE_H/2+3), (x+R.uniform(-5,5), TAPE_Y+R.uniform(-8,8)), (x+R.uniform(-9,9), TAPE_Y+TAPE_H/2-3)] for x in (47, 101, 173, 291, 352, 418)]

def frame(name, amount, bat):
    f = sag(amount)
    cre = ''.join('M' + 'L'.join(f'{x:.1f} {y:.1f}' for x, y in (f(*p) for p in catmull(c, 4))) for c in creases)
    up = bat == 'up'
    toggle = (f'<path d="M{CX-19} {CY+16}L{CX-22} {CY-62}Q{CX} {CY-76} {CX+22} {CY-62}L{CX+19} {CY+16}Z" class="bat"/>'
              f'<path d="M{CX-22} {CY-62}Q{CX} {CY-76} {CX+22} {CY-62}L{CX+20} {CY-48}Q{CX} {CY-60} {CX-20} {CY-48}Z" class="bat-tip"/>') if up else \
             (f'<path d="M{CX-19} {CY-16}L{CX-23} {CY+64}Q{CX} {CY+80} {CX+23} {CY+64}L{CX+19} {CY-16}Z" class="bat"/>'
              f'<path d="M{CX-23} {CY+64}Q{CX} {CY+80} {CX+23} {CY+64}L{CX+21} {CY+50}Q{CX} {CY+63} {CX-21} {CY+50}Z" class="bat-tip"/>')
    bump = f(CX, TAPE_Y)[1]
    return (f'<g class="f f-{name}">{toggle}'
            f'<path class="tape-shadow" d="{d(warp(tape, f))}" transform="translate(3 6)"/>'
            f'<path class="tape" d="{d(warp(tape, f))}"/>'
            f'<path class="bump" d="M{CX-26} {bump-TAPE_H/2+2:.1f}Q{CX-31} {bump:.1f} {CX-25} {bump+TAPE_H/2-3:.1f}M{CX+27} {bump-TAPE_H/2+2:.1f}Q{CX+32} {bump:.1f} {CX+26} {bump+TAPE_H/2-3:.1f}"/>'
            f'<path class="crease" d="{cre}"/>'
            f'<path class="ink" fill-rule="evenodd" d="{d(warp(words, f))}"/></g>')

PW, PH = 212, 336
plate = (f'<rect class="plate-shadow" x="{CX-PW/2+5}" y="{CY-PH/2+9}" width="{PW}" height="{PH}" rx="13"/>'
         f'<rect class="plate" x="{CX-PW/2}" y="{CY-PH/2}" width="{PW}" height="{PH}" rx="13"/>'
         f'<path class="plate-edge" d="M{CX-PW/2+9} {CY+PH/2-3}H{CX+PW/2-9}Q{CX+PW/2-2} {CY+PH/2-4} {CX+PW/2-2} {CY+PH/2-11}V{CY-PH/2+12}"/>'
         f'<rect class="slot" x="{CX-27}" y="{CY-51}" width="54" height="102" rx="5"/>')
for sy, turn in ((CY-126, 34), (CY+126, -71)):
    plate += (f'<circle class="screw" cx="{CX}" cy="{sy}" r="9.5"/>'
              f'<path class="screw-cut" d="M-7 0H7" transform="translate({CX} {sy}) rotate({turn})"/>')

body = plate + frame('on', 0, 'up') + frame('off', 66, 'down') + frame('snap', -9, 'up')
css = '''.plate{fill:#F4F0E6}.plate-shadow{fill:#000;opacity:.22}.plate-edge{fill:none;stroke:#C9C2B1;stroke-width:3;stroke-linecap:round}
.slot{fill:#2A2721}.bat{fill:#E9E3D4;stroke:#A8A08D;stroke-width:1.5}.bat-tip{fill:#FFFDF6}
.screw{fill:#D6CFBE;stroke:#A39B87;stroke-width:1.2}.screw-cut{stroke:#7B7362;stroke-width:2.6;stroke-linecap:round}
.tape{fill:#2E86D1}.tape-shadow{fill:#000;opacity:.2}.bump{fill:none;stroke:#0F4F88;stroke-width:2.4;opacity:.5;stroke-linecap:round}
.crease{fill:none;stroke:#0F4F88;stroke-width:1.1;opacity:.28}.ink{fill:#12110F}'''
out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else '.'); out.mkdir(parents=True, exist_ok=True)
(out/'switch-body.svgfrag').write_text(body)
hide = {'on': '.f-off,.f-snap', 'off': '.f-on,.f-snap', 'snap': '.f-on,.f-off'}
for k, h in hide.items():
    (out/f'switch-{k}.svg').write_text(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}"><style>{css}{h}{{display:none}}</style>{body}</svg>')
(out/'words.svg').write_text(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 {TAPE_Y-TAPE_H/2-8:.0f} {W} {TAPE_H+20}"><style>{css}</style><path class="tape" d="{d(warp(tape, sag(0)))}"/><path class="ink" fill-rule="evenodd" d="{d(warp(words, sag(0)))}"/></svg>')
print('frag', len(body), 'bytes')
