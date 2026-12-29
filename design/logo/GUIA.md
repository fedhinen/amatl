# Logo de amatl

*Amatl* es «papel» en náhuatl. El símbolo es una hoja con la «a» escrita de un solo trazo que sale por el borde.

| Color | HEX | RGB | Uso |
|---|---|---|---|
| Amate | `#A8471C` | 168 71 28 | la hoja |
| Papel | `#FBF3E4` | 251 243 228 | el trazo en los iconos |
| Tinta | `#1C1C1F` | 28 28 31 | la palabra; es la tinta de la app |

El azul `#0B63D6` sigue siendo el acento de la interfaz; el amate es solo de la marca.

## Qué archivo usar

- `amatl-horizontal-*`: el logo principal. `amatl-vertical-*`: espacios cuadrados.
- `amatl-simbolo-*`, `amatl-palabra-*`: por separado.
- `amatl-simbolo-pequeno`: a 32 px o menos; el trazo es más grueso.
- `-color` sobre fondos claros, `-blanco` sobre oscuros o de color, `-negro` a una tinta.

## Reglas

- Espacio libre alrededor: un cuarto del lado de la hoja.
- Mínimos: símbolo 16 px, horizontal 24 px de alto.
- No cerrar el trazo antes del borde, no inclinar, no añadir sombras ni degradados, no escribir la palabra con una tipografía.

`build.py` genera los SVG. `conceptos/` guarda las tres propuestas iniciales.
