# Conceptos en trazo para explorar; el máster elegido se convierte a contornos.
H='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d 256"><title>amatl</title>%s</svg>'
def s(d,w,c="#111",cap="round",t=""): return f'<path d="{d}" fill="none" stroke="{c}" stroke-width="{w}" stroke-linecap="{cap}" stroke-linejoin="round"{t}/>'
sym={
# hoja maciza; la a se escribe de un trazo y sale por el borde derecho
'a':'<rect x="24" y="24" width="208" height="208" rx="36" fill="#111"/>'
    +s("M160 104 C150 86 134 78 116 78 C86 78 66 102 66 134 C66 162 80 180 102 180 C132 180 154 146 164 80 C156 124 154 180 186 180 C206 180 222 166 244 140",24,"#fff"),
# hoja doblada en pie = A: dos caras separadas por el pliegue; la barra es un trazo a mano
'b':'<path fill="#111" d="M86 28 H148 L84 228 H22 Z M163 28 L233 228 H171 L133 118 Z"/>'
    +s("M10 178 C44 142 76 142 112 160 C148 178 180 172 246 128",20,"#fff"),
# rollo de papel visto de canto = a: una vuelta interior y el extremo suelto como asta
'c':s("M206 52 V194 M206 140 A80 80 0 0 0 46 140 A57 57 0 0 0 160 140 A34 34 0 0 0 92 140",27),
}
def word(x,w=22):
    A="M96 136 A48 48 0 1 1 0 136 A48 48 0 1 1 96 136 M96 88 V184"
    M="M0 88 V184 M0 124 A36 36 0 0 1 72 124 V184 M72 124 A36 36 0 0 1 144 124 V184"
    T="M24 48 V156 A28 28 0 0 0 52 184 M0 88 H52"
    L="M0 40 V156 A28 28 0 0 0 28 184"
    o=""
    for d,adv in((A,146),(M,190),(A,134),(T,96),(L,40)):
        o+=s(d,w,t=f' transform="translate({x} 0)"'); x+=adv
    return o,x+10
for k,v in sym.items():
    open(f'{k}-symbol.svg','w').write(H%(256,v))
    o,W=word(300); open(f'{k}-lockup.svg','w').write(H%(W,v+o))
