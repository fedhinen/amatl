"""Genera el logo de amatl en contornos. Requiere: pip install skia-pathops"""
import re
from pathops import Path, LineCap, LineJoin, PathPen, op, PathOp, union

AMATE, PAPEL, TINTA = "#A8471C", "#FBF3E4", "#1C1C1F"

def path(d):
    p = Path(); pen = p.getPen(); cur = None
    for c, a in re.findall(r"([MLCZ])([^MLCZ]*)", d):
        n = [float(x) for x in a.split()]; pts = list(zip(n[::2], n[1::2]))
        if c == "M":
            if cur: pen.endPath()
            pen.moveTo(pts[0]); cur = True
        elif c == "L": [pen.lineTo(q) for q in pts]
        elif c == "C": [pen.curveTo(*pts[i:i+3]) for i in range(0, len(pts), 3)]
        else: pen.closePath(); cur = None
    if cur: pen.endPath()
    return p

def trazo(d, w):
    p = path(d); p.stroke(w, LineCap.ROUND_CAP, LineJoin.ROUND_JOIN, 4)
    p.convertConicsToQuads(); p.simplify(); return p

def d(p):
    f = lambda pts: " ".join(f"{x:.2f}".rstrip("0").rstrip(".") for q in pts for x in q)
    out = []
    for v, pts in p.segments:
        if v == "qCurveTo":  # puntos implícitos TrueType
            for i, q in enumerate(pts[:-1]):
                e = pts[-1] if i == len(pts)-2 else tuple((a+b)/2 for a, b in zip(q, pts[i+1]))
                out.append("Q" + f([q, e]))
        else: out.append({"moveTo":"M","lineTo":"L","curveTo":"C","closePath":"Z","endPath":""}[v] + f(pts))
    return "".join(out)

def hoja(x, y, s, r):
    k = r*.4477; X, Y = x+s, y+s
    return path(f"M{x+r} {y} L{X-r} {y} C{X-k} {y} {X} {y+k} {X} {y+r} L{X} {Y-r} C{X} {Y-k} {X-k} {Y} {X-r} {Y} "
                f"L{x+r} {Y} C{x+k} {Y} {x} {Y-k} {x} {Y-r} L{x} {y+r} C{x} {y+k} {x+k} {y} {x+r} {y} Z")

def a(x, fin):  # x = 0 es la posición de la a en el símbolo
    P = lambda *n: " ".join(str(v + (x if i % 2 == 0 else 0)) for i, v in enumerate(n))
    return (f"M{P(157,96)} C{P(150,82,134,76,116,76)} C{P(86,76,64,102,64,134)} C{P(64,162,79,180,102,180)} "
            f"C{P(132,180,154,142,164,80)} C{P(156,124,154,180,186,180)} C{P(*fin)}")

SIMBOLO = a(0, (208,180,226,162,256,122))
def simbolo(w=25): return op(hoja(24,24,208,40), trazo(SIMBOLO, w), PathOp.DIFFERENCE)

def palabra(w=25):
    m, a2, t, l = 236, 340, 580, 672
    ds = [a(0, (208,180,222,140,m,80)),
      f"M{m} 80 L{m-10} 180 M{m-6} 150 C{m+2} 104 {m+24} 76 {m+44} 76 C{m+62} 76 {m+66} 90 {m+63} 110 L{m+54} 180",
      f"M{m+59} 150 C{m+66} 104 {m+88} 76 {m+108} 76 C{m+126} 76 {m+130} 90 {m+127} 110 "
      f"C{m+122} 144 {m+116} 180 {m+140} 180 C{m+156} 180 {m+164} 164 {a2+64} 134",
      a(a2, (208,180,214,140,t-a2,80)),
      f"M{t+6} 36 L{t-4} 140 C{t-6} 164 {t} 180 {t+20} 180 C{t+48} 180 {t+70} 130 {l+2} 90 M{t-24} 80 L{t+42} 80",
      f"M{l+12} 12 L{l-2} 140 C{l-4} 164 {l+2} 180 {l+22} 180 C{l+36} 180 {l+46} 172 {l+54} 158"]
    p = Path(); union([trazo(x, w) for x in ds], p.getPen()); return p

def svg(nombre, vb, *capas):
    cuerpo = "".join(f'<path fill="{c}" d="{d(p)}"/>' if not isinstance(p, str) else p for c, p in capas)
    open(nombre, "w").write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{vb}"><title>amatl</title>{cuerpo}</svg>\n')

def mover(p, s, x, y): return p.transform(s, 0, 0, s, x, y)

if __name__ == "__main__":
    S, W = simbolo(), palabra()
    for n, c1, c2 in (("color",AMATE,TINTA),("negro","#000000","#000000"),("blanco","#FFFFFF","#FFFFFF")):
        svg(f"amatl-simbolo-{n}.svg", "0 0 256 256", (c1, S))
        svg(f"amatl-palabra-{n}.svg", "36 -16 716 224", (c2, W))
        svg(f"amatl-horizontal-{n}.svg", "0 0 960 256", (c1, S), (c2, mover(W, 1, 220, 0)))
        svg(f"amatl-vertical-{n}.svg", "0 0 480 420", (c1, mover(S, 1, 112, 0)), (c2, mover(W, .6, 4, 262)))
    # tamaños pequeños: trazo más grueso y sin margen
    svg("amatl-simbolo-pequeno.svg", "24 24 208 208", (AMATE, simbolo(31)))
    # iconos: papel en el trazo, porque no pueden depender del fondo
    icono = lambda w: [(PAPEL, op(hoja(24,24,208,46), trazo(SIMBOLO, w), PathOp.INTERSECTION))]
    svg("icono-macos.svg", "-1.24 -1.24 258.48 258.48", (AMATE, hoja(24,24,208,46)), *icono(25))
    svg("icono-macos-pequeno.svg", "12 12 232 232", (AMATE, hoja(24,24,208,46)), *icono(31))
    # adaptable de Android: lienzo 108, zona segura 66; el trazo sale de la máscara
    T = trazo(SIMBOLO, 25)
    cola = trazo("M186 180 C208 180 226 162 256 122 C275 97 294 74 316 48", 25)
    F = Path(); union([T, cola], F.getPen())
    svg("icono-android-frente.svg", "-34 -34 324 324", (PAPEL, op(F, path("M-34 -34 L290 -34 L290 290 L-34 290 Z"), PathOp.INTERSECTION)))
