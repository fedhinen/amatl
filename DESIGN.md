---
name: Grant
description: Utilidad de escritorio para macOS, local y centrada en el teclado. Barra lateral con listas agrupadas, un solo acento azul y precisión al nivel de Raycast o Linear.
colors:
  ground: "#F7F7F8"
  sidebar: "#EEEEF0"
  surface: "#FFFFFF"
  row-hover: "#FAFAFB"
  hover: "#F3F3F5"
  sidebar-hover: "#E3E3E7"
  segment-track: "#E9E9EC"
  segment-hover: "#DFDFE3"
  tile-neutral: "#F0F0F3"
  hairline: "#E4E4E8"
  border: "#D4D4DA"
  ink: "#1C1C1F"
  secondary: "#5F5F68"
  tertiary: "#76767E"
  accent: "#0B63D6"
  accent-hover: "#0A56BB"
  accent-soft: "#E8F0FC"
  accent-selection: "#CFE0FA"
  accent-on-fill-muted: "#DCE8FB"
  success: "#1E7F45"
  warning: "#A25C00"
  warning-soft: "#FDF3E6"
  warning-edge: "#F1D6AE"
  danger: "#C4313A"
  danger-soft: "#FBEDEE"
  danger-edge: "#F0C9CC"
  vendor-tile: "#FFF4E6"
  white: "#FFFFFF"
  tag-blue: "#2563D9"
  tag-indigo: "#5B4FD6"
  tag-violet: "#8B3FC4"
  tag-raspberry: "#C23768"
  tag-orange: "#C25414"
  tag-amber: "#A87405"
  tag-green: "#1F8A55"
  tag-graphite: "#4F5560"
  brand-ink: "#14161B"
  brand-granted: "#0F8F5C"
  brand-granted-light: "#3DDC97"
typography:
  headline:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    fontSize: "20px"
    fontWeight: 600
    lineHeight: "26px"
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 400
  body-strong:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 500
  input:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    fontSize: "14px"
    fontWeight: 400
    lineHeight: "20px"
  caption:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: "17px"
  field-label:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: 500
  section-label:
    fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', system-ui, sans-serif"
    fontSize: "11px"
    fontWeight: 600
  mono:
    fontFamily: "Menlo, 'SF Mono', ui-monospace, monospace"
    fontSize: "11.5px"
    fontWeight: 400
rounded:
  xs: "6px"
  sm: "7px"
  md: "8px"
  lg: "9px"
  xl: "10px"
  tile-lg: "12px"
  full: "9999px"
spacing:
  hair: "1px"
  xxs: "2px"
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "20px"
  2xl: "32px"
  section: "56px"
  page-end: "72px"
components:
  button-primary:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.white}"
    typography: "{typography.body-strong}"
    rounded: "{rounded.sm}"
    height: "28px"
    padding: "0 11px"
  button-primary-hover:
    backgroundColor: "{colors.accent-hover}"
  button-secondary:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    typography: "{typography.body-strong}"
    rounded: "{rounded.sm}"
    height: "28px"
    padding: "0 11px"
  button-secondary-hover:
    backgroundColor: "{colors.hover}"
  button-ghost:
    textColor: "{colors.ink}"
    typography: "{typography.body-strong}"
    rounded: "{rounded.sm}"
    height: "28px"
    padding: "0 11px"
  button-ghost-hover:
    backgroundColor: "{colors.sidebar-hover}"
  button-danger:
    textColor: "{colors.danger}"
    typography: "{typography.body-strong}"
    rounded: "{rounded.sm}"
    height: "28px"
    padding: "0 11px"
  button-danger-hover:
    backgroundColor: "{colors.danger-soft}"
  icon-button:
    textColor: "{colors.secondary}"
    rounded: "{rounded.sm}"
    size: "28px"
  icon-button-hover:
    backgroundColor: "{colors.sidebar-hover}"
  text-input:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    typography: "{typography.input}"
    rounded: "{rounded.sm}"
    padding: "4px 10px"
    height: "32px"
  nav-item:
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.sm}"
    height: "30px"
    padding: "0 7px"
  nav-item-selected:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.white}"
  nav-item-hover:
    backgroundColor: "{colors.sidebar-hover}"
  sidebar:
    backgroundColor: "{colors.sidebar}"
    width: "232px"
    padding: "0 8px"
  group:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.xl}"
  list-row:
    padding: "8px 12px"
    height: "54px"
  list-row-hover:
    backgroundColor: "{colors.row-hover}"
  list-row-top-match:
    backgroundColor: "{colors.accent-soft}"
  select-row:
    padding: "7px 38px 7px 12px"
    height: "46px"
  select-row-selected:
    backgroundColor: "{colors.accent-soft}"
  chip:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    rounded: "{rounded.sm}"
    height: "30px"
    padding: "0 9px"
  chip-selected:
    backgroundColor: "{colors.accent-soft}"
  segmented-track:
    backgroundColor: "{colors.segment-track}"
    rounded: "{rounded.md}"
    padding: "2px"
  segmented-option-selected:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    rounded: "{rounded.xs}"
    height: "26px"
  menu:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.xl}"
    padding: "5px"
  menu-item:
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.xs}"
    height: "28px"
    padding: "0 8px"
  menu-item-hover:
    backgroundColor: "{colors.hover}"
  toast:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.xl}"
    padding: "10px 14px"
  tooltip:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.white}"
    typography: "{typography.caption}"
    rounded: "{rounded.xs}"
    padding: "4px 8px"
  banner-warning:
    backgroundColor: "{colors.warning-soft}"
    textColor: "{colors.ink}"
    rounded: "{rounded.lg}"
    padding: "8px 16px"
  inline-error:
    backgroundColor: "{colors.danger-soft}"
    textColor: "{colors.ink}"
    rounded: "{rounded.lg}"
    padding: "10px 12px"
  empty-state:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.xl}"
    padding: "56px 0"
  leading-tile:
    backgroundColor: "{colors.tile-neutral}"
    rounded: "{rounded.md}"
    size: "32px"
---

# Design System: Grant

## Overview

**Creative North Star: "La utilidad que dejas de notar"**

Grant es una herramienta de Mac que se abre muchas veces al día para hacer una cosa y cerrarse. El sistema toma el estándar de la categoría (barra lateral de Ajustes del Sistema y listas agrupadas de macOS) y lo ejecuta con la precisión de Raycast y Linear: rápido, pensado para el teclado y sin adornos. La interfaz desaparece; lo que queda a la vista es el objeto con el que se trabaja (aquí, un acceso) y la acción que toca.

La ventana es clara y de neutros fríos. La estructura se marca con líneas finas de 1 px y cambios de tono, no con sombras. Hay un solo color de acción, un azul profundo, y se reserva para la selección y la acción principal. El resto del color tiene un significado fijo: verde, ámbar y rojo para el estado; ocho colores de etiqueta para que el usuario distinga sus agrupaciones. La única ilustración es la marca del proveedor dentro de un tile.

Rechazos explícitos: la cuadrícula de tarjetas idénticas, las páginas de ajustes usadas como flujo de trabajo, el aspecto genérico de "generado por IA", los degradados, el glassmorphism y el tono de marketing en el texto.

**Key Characteristics:**
- Barra lateral más listas agrupadas: el patrón nativo de macOS, sin reinventarlo.
- Un acento azul que solo aparece en la selección y la acción principal.
- Profundidad por tono y líneas finas. Solo flota lo que de verdad flota (menús, toasts).
- Densidad de escritorio: texto base de 13 px, controles de 28 px, filas de 54 px.
- El teclado primero: ⌘K busca, Enter ejecuta, Esc cancela, Tab recorre.
- Texto en español: corto, directo, sin tono comercial.

## Colors

Neutros fríos y casi grises, un azul profundo de acción y colores semánticos sobrios, oscurecidos para pasar contraste sobre blanco.

### Primary
- **Azul de acción** (#0B63D6): fondo del botón principal, ítem seleccionado de la barra lateral, borde y anillo de foco, cursor de texto, check de selección. Hover del botón principal: **Azul hundido** (#0A56BB).
- **Azul velo** (#E8F0FC): fondo de la fila seleccionada, del chip activo y de la primera coincidencia de una búsqueda.
- **Azul selección** (#CFE0FA): selección de texto en los campos y la pista "↵" dentro de un botón principal. **Azul tenue** (#DCE8FB): contadores dentro de un ítem seleccionado de la barra lateral.

### Secondary (semánticos de estado)
- **Verde activo** (#1E7F45): estado correcto o vigente ("Sesión activa").
- **Ámbar vencido** (#A25C00): requiere atención pero no es un error ("Sesión vencida"). Banner: fondo #FDF3E6, borde #F1D6AE.
- **Rojo error** (#C4313A): errores y acciones destructivas. Fondo suave #FBEDEE, borde #F0C9CC.
- El estado se muestra siempre como **punto de 7 px y etiqueta**, nunca solo con color. El estado neutro o desconocido usa un punto Terciario y texto Secundario.

### Tertiary (etiquetas del usuario)
Ocho colores para identificar agrupaciones (organizaciones, proyectos, espacios). Todos son lo bastante oscuros para llevar texto blanco encima: Azul #2563D9, Índigo #5B4FD6, Violeta #8B3FC4, Frambuesa #C23768, Naranja #C25414, Ámbar #A87405, Verde #1F8A55, Grafito #4F5560. Se usan solo en el emblema del monograma y en los trazos y figuras del lienzo, nunca en fondos de página ni en texto.

### Neutral
- **Suelo** (#F7F7F8): fondo de la ventana y de la columna de contenido.
- **Barra lateral** (#EEEEF0): un tono más oscuro que el suelo y separada por una línea fina.
- **Superficie** (#FFFFFF): listas agrupadas, campos, menús, toasts y estados vacíos.
- **Hovers**: fila #FAFAFB, control sobre superficie #F3F3F5, control sobre barra lateral #E3E3E7.
- **Pista del segmentado** (#E9E9EC) y su hover (#DFDFE3). **Tile neutro** (#F0F0F3).
- **Línea fina** (#E4E4E8): separadores entre filas y entre zonas, borde de los grupos.
- **Borde** (#D4D4DA): borde de los controles (campos, botón secundario, chips) y de lo que flota (menús, toasts).
- **Tinta** (#1C1C1F): texto principal y fondo del tooltip. **Secundario** (#5F5F68): sublíneas, labels e iconos. **Terciario** (#76767E): etiquetas de sección, placeholders, contadores y atajos.

### Marca
Solo para el logo y el icono de la app, nunca en la interfaz: Tinta de marca #14161B, Verde concedido #0F8F5C y Verde concedido claro #3DDC97 (sobre oscuro). En una app nueva, cambia esta sección por su propia marca y mantén intacta la paleta de interfaz.

### Named Rules
**The One Blue Rule.** El azul de acción solo marca "esto está seleccionado" o "esta es la acción". Si un elemento azul no es ninguna de las dos cosas, está mal.

**The Dot-and-Word Rule.** Todo estado lleva un punto de color y una palabra. El color por sí solo nunca comunica.

**The Line-Not-Shadow Rule.** Las zonas se separan con una línea de 1 px #E4E4E8 o con un cambio de tono, no con sombra.

## Typography

**Fuente de interfaz:** la del sistema (SF Pro en macOS; `-apple-system, system-ui` en la web). Es nativa y neutra, y no hace falta licenciarla.
**Mono:** Menlo (o `ui-monospace`), solo para lo que el usuario copia a una terminal: nombres de perfil CLI, comandos e identificadores técnicos.

Escala compacta de escritorio: el texto base es de 13 px y el título de página de 20 px. No hay un tamaño display, porque en una herramienta que se maneja, el título no necesita gritar.

### Hierarchy
- **Headline** (600, 20 px / 26 px): título de página o formulario. Uno por vista.
- **Body Strong** (500, 13 px): nombre principal de una fila, títulos de paso de un formulario, texto de botones y toasts.
- **Body** (400, 13 px): texto base de la ventana, ítems de navegación y de menú.
- **Input** (400, 14 px / 20 px): texto dentro de los campos, un punto más grande que el cuerpo para que se lea bien al escribir.
- **Caption** (400, 12 px / 17 px, Secundario): sublíneas, subtítulos de página, ayudas y etiquetas de estado.
- **Field Label** (500, 12 px, Secundario): rótulo encima de un campo y título de un grupo de lista.
- **Section Label** (600, 11 px, Terciario): encabezado de sección en la barra lateral y en los menús ("Organizaciones", "Mover a"). En mayúsculas y minúsculas normales, sin versalitas.
- **Mono** (400, 11.5 px): nombres CLI, comandos y rutas.

### Named Rules
**The Mono-Means-Copyable Rule.** La monoespaciada indica que el texto es literal y se puede pegar en una terminal. No se usa para decorar.

**The Grouped-Digits Rule.** Los identificadores numéricos largos se muestran agrupados para compararlos de un vistazo (`1111 2222 3333`). Los metadatos de una sublínea se separan con "  ·  ".

## Layout

- **Ventana:** 1180 × 760 por defecto y mínimo 980 × 520. Barra de título transparente, con los semáforos en (14, 14).
- **Estructura:** tres columnas: blocs con sus secciones (barra lateral), páginas de la sección elegida y contenido. La columna de páginas mide 220 px y comparte fondo, línea, espacio superior e ítems con la barra lateral; arriba lleva la búsqueda de todos los blocs, cuyos resultados ocupan la columna mientras se escribe. Secciones y subpáginas se sangran 18 px. La barra lateral mide 232 px de ancho fijo, con un espacio superior de 38 px para los semáforos, la navegación desplazable en el centro y Ajustes fijo abajo, tras una línea fina. La columna de contenido es flexible, con un espacio superior de 28 px y padding lateral de 32 px, 12 px arriba y 72 px abajo para que el último elemento no quede bajo un toast.
- **Menú plegable:** un botón de 28 px (44 × 38 px en Android) en el espacio superior de 38 px, a la derecha de los semáforos, pliega a la vez las columnas de blocs y páginas. Plegadas, el contenido deja libres esos 38 px. Con menos de 700 px de ancho empieza plegado y flota sobre la página, con un velo negro al 20 % detrás; las columnas se estrechan para caber, y se cierra al elegir una página, al tocar el velo o con Atrás.
- **Lienzo de la página:** blanco, crece hacia la derecha y hacia abajo y se desplaza en las dos direcciones a la vez. El título va en el origen (texto a 33 px de la izquierda y 28 px de arriba) y se desplaza con el resto; siempre quedan 240 px libres tras la última caja. Un clic en un punto vacío crea ahí una caja.
- **Caja de bloques:** 668 px de ancho la primera y 360 px las creadas con un clic; 120 px como mínimo. El marco mide 12 px más, para que el texto tenga 20 px libres a cada lado y 12 px bajo la franja y sobre el borde inferior. El alto sigue al contenido. Sin marco en reposo; al pasar el ratón, línea fina, radio de 7 px y una franja superior de 12 px (#F3F3F5) para moverla, con un × rojo a la derecha (24 px; 44 px en Android) que la elimina con su contenido y sus trazos, sin confirmar: se deshace. En Android la franja mide 24 px, sobre el aire del texto, con un asa centrada de 32 × 4 px (Terciario); los ⋮⋮ de cada bloque van a 16 px y se agarran en 32 px de ancho y todo el alto del bloque. El borde derecho (8 px) cambia el ancho. Sin sombra.
- **Fórmulas:** LaTeX entre `$` dentro del texto, a su mismo tamaño y sobre su línea base; en un bloque «Ecuación», centradas, a 18 px y con 8 px de aire arriba y abajo. Con el cursor en el campo se ve el código, en la fuente normal; al salir, la fórmula, en #1C1C1F. Las más anchas que la caja se encogen. Si el LaTeX no es válido queda el código en #C4313A.
- **Trazos a mano alzada:** van sobre el texto; los que tienen el centro dentro de una caja se mueven con ella; el lienzo crece con ellos. Sólido de 2 px; punteado con puntos de 3 px cada 6 px. Extremos redondos. Al quedarse quieto medio segundo sin soltar, el trazo se corrige a recta, elipse, triángulo, rectángulo o rombo; deshacer devuelve el original.
- **Figuras:** mismos grosores y colores que los trazos. Arrastrar da el tamaño; un toque crea una de 120 px. Mayús mantiene la proporción. Al soltar queda seleccionada.
- **Selección:** marco de 1 px #0B63D6 y tiradores blancos de 8 px con el mismo borde, en las esquinas o en los dos extremos de una línea. Vale para cualquier trazo o figura.
- **Barra de dibujo:** flotante, centrada a 12 px del borde inferior del editor, con la superficie de un menú (borde #D4D4DA, radio de 10 px, padding de 5 px, sombra lg). Botones de 28 px de alto: Deshacer y Rehacer (icono de 16 px, atenuado si no hay nada que hacer), Texto, sólido, punteado, Figuras, Borrar y Seleccionar; el elegido lleva fondo #E8F0FC. Las muestras de color (18 px) solo aparecen con un trazo o Figuras elegido. Con Figuras, el catálogo va en una segunda barra, 6 px por encima. Con una herramienta de dibujo el cursor es una cruz; con Seleccionar, una flecha. Un lápiz óptico dibuja siempre, también con Texto elegido. Con una herramienta de dibujo, un dedo hace lo mismo que el ratón, con el doble de alcance para borrar y seleccionar, y dos dedos desplazan la página; desde que se usa un lápiz, los dedos solo desplazan hasta cerrar la app, para que la palma no dibuje. En Android, lo que en macOS aparece al pasar el ratón (⋯, ⋮⋮, franja de la caja) está siempre visible.
- **Cabecera de página:** título y subtítulo a la izquierda; búsqueda (280 px), menú ⋯ y acción principal a la derecha, en una sola línea, con 20 px de separación por debajo.
- **Listas:** los grupos se apilan con 20 px de separación. Cada grupo lleva un título de 12 px encima, con 6 px de aire, y debajo una caja blanca con sus filas.
- **Anatomía de fila (54 px):** tile de 32 px, una columna flexible con el nombre y la sublínea, una columna fija de 150 px para el estado, la acción principal (122 px como mínimo) y el menú ⋯. Las columnas fijas alinean el estado y las acciones de todas las filas.
- **Formularios:** una sola columna centrada de 640 px como máximo (620 px en ajustes). Arriba, "Volver"; después el título y el subtítulo, el cuerpo, el error en línea y un pie con línea superior y los botones a la derecha (Cancelar y luego la acción principal).
- **Pickers desplazables:** filas de 44 px, con 6 visibles como máximo. La página solo se desplaza cuando la lista llega a su borde.
- **Ritmo:** múltiplos de 4 (4, 8, 12, 16, 20, 32), con ajustes ópticos de 1, 2, 5, 6, 7, 9 y 10 px dentro de los componentes. Separaciones de 8 px dentro de una fila de controles, 12 px entre las partes de una fila de lista y 20 px entre bloques.
- **Toasts:** centrados abajo, a 20 px del borde inferior de la columna de contenido.

## Elevation & Depth

El sistema es plano y se ordena por capas de tono: suelo, barra lateral y superficie. Solo hay sombra en lo que flota sobre el contenido o en lo que imita un control físico.

**Shadow Vocabulary**
- **xs** (`0 1px 2px 0 rgba(0,0,0,0.05)`): botón secundario y opción seleccionada del segmentado, para darles un ligero relieve de control.
- **lg** (`0 10px 15px -3px rgba(0,0,0,0.1), 0 4px 6px -4px rgba(0,0,0,0.1)`): menús emergentes y toasts. Siempre junto con un borde #D4D4DA.
- **Anillo de foco** (`0 0 0 3px hsla(214, 90%, 44%, 0.22)` y borde #0B63D6): campos de texto enfocados.

**The Only-Floaters-Cast Rule.** Si un elemento no se superpone a otro, no lleva sombra lg. Las listas, los grupos y la barra lateral no tienen sombra.

## Shapes

Las esquinas son suaves y escalan con el tamaño del elemento:
- 6 px: ítems de menú, opciones del segmentado y tooltips.
- 7 px: botones, botones de icono, campos, ítems de navegación y chips (el radio de los controles).
- 8 px: tiles de 32 px y pista del segmentado.
- 9 px: banners y errores en línea.
- 10 px: grupos de lista, menús, toasts y estados vacíos (el radio de los contenedores).
- 12 px: tile grande de 48 px.
- Círculo completo: puntos de estado (7 px), muestras de color (30 px con un anillo de 2 px y un círculo interior de 20 px) y el punto pulsante de "ocupado" (8 px).
- **Emblema de monograma:** cuadrado con radio del 28 % de su lado, fondo con el color de la etiqueta, inicial en blanco al 56 % del tamaño y peso 600. Se usa a 16, 18, 24 y 38 px. Sobre una fila seleccionada lleva un borde blanco de 1 px, para que el azul no se pierda.

Todos los bordes son de 1 px. Los contenedores recortan su contenido (`overflow: hidden`), así que las filas heredan las esquinas del grupo.

## Components

### Buttons
*Compactos, nativos y con un solo botón principal por zona.* Altura de 28 px, padding horizontal de 11 px, radio de 7 px, texto de 13 px en peso 500 y 6 px de separación con el icono (14 px).
- **Principal:** azul #0B63D6 con texto blanco; hover #0A56BB.
- **Secundario:** blanco con borde #D4D4DA, sombra xs y texto Tinta; hover #F3F3F5.
- **Fantasma:** sin fondo ni borde; hover #E3E3E7. Se usa para "Volver" y "Cerrar".
- **Peligro:** texto rojo sin fondo; hover #FBEDEE. Se usa para eliminar, siempre lejos del botón principal (a la izquierda del pie).
- **Foco:** el borde transparente de 1 px pasa a azul (`focus-visible`). **Deshabilitado:** opacidad del 45 %, sin hover ni cursor.
- En una fila, la acción principal es Principal cuando hace falta actuar (renovar, iniciar sesión, probar) y Secundario cuando todo está listo y la acción es rutinaria. La primera coincidencia de una búsqueda siempre la muestra como Principal, con la pista "↵".

### Icon Buttons
Cuadrado de 28 px (22 px en las cabeceras de la barra lateral), radio de 7 px e icono de trazo de 16 px en Secundario; hover #E3E3E7. Siempre llevan `aria-label` y tooltip. Mientras su menú está abierto, mantienen el fondo de hover.

### Text Inputs
Blancos, con borde de 1 px #D4D4DA, radio de 7 px, padding de 4 × 10 px y texto de 14 px. Al enfocarse, el borde pasa a azul y aparece un anillo de 3 px de azul al 22 %. Placeholder en Terciario, cursor azul de 1.5 px y selección en #CFE0FA. El campo de búsqueda muestra "⌘K" en 11 px Terciario, alineado a la derecha dentro del campo.

### Navigation (barra lateral)
Ítems de 30 px con padding de 7 px, radio de 7 px y 9 px entre el icono o emblema (17 a 18 px) y el nombre; contador opcional a la derecha en 12 px Terciario. **Seleccionado:** fondo azul sólido, texto e icono blancos, contador #DCE8FB. Hover #E3E3E7. **Arrastrar:** una línea azul de 2 px marca que el elemento caerá antes del ítem; un velo #CFE0FA al 60 %, que caerá dentro. Si no se permite soltar, no aparece nada. Hay 1 px entre ítems y las secciones se encabezan con un Section Label que puede llevar un "+" de 22 px.

### Grouped List (Signature Component)
*El núcleo del sistema: cada objeto es una fila y cada fila tiene una acción.* Caja blanca con borde #E4E4E8 y radio de 10 px. Las filas miden 54 px como mínimo, con padding de 8 × 12 px y 12 px de separación entre partes, y se separan con una línea superior (salvo la primera). Hover #FAFAFB. La anatomía se describe en Layout. Lo secundario de una fila (mover, copiar, editar, eliminar) va en su menú ⋯, nunca como botones sueltos.

### Selectable Rows
Variante de la lista para elegir una opción: 46 px de alto, padding derecho de 38 px reservado para un check azul de 16 px, fondo #E8F0FC cuando están seleccionadas y hover #F3F3F5.

### Chips de opción
Para elegir una opción entre pocas que se ven a la vez. Alto de 30 px, padding de 9 px, radio de 7 px, borde #D4D4DA y fondo blanco. Pueden llevar un icono o emblema de 16 px. **Seleccionado:** borde azul y fondo #E8F0FC. Se colocan con flex-wrap y 8 px de separación.

### Segmented Control
Para elegir entre 2 y 4 modos excluyentes. Pista #E9E9EC con padding de 2 px y radio de 8 px. Opciones de 26 px de alto que se reparten el ancho, en 13 px y peso 500. La seleccionada es blanca, con sombra xs y texto Tinta; las demás llevan texto Secundario y hover #DFDFE3.

### Menus (popover ⋯)
Superficie blanca con borde #D4D4DA, radio de 10 px, padding de 5 px, sombra lg y 1 px entre ítems. Se ancla arriba a la derecha del disparador, a 32 px, y se mantiene a 10 px del borde de la ventana. Ítems de 28 px con radio de 6 px, un hueco de icono de 16 px y 8 px de separación; hover #F3F3F5. Los ítems de peligro van en rojo con hover #FBEDEE. Separador: 1 px #E4E4E8 con 4 px de margen. Admite submenús en el mismo panel, con un Section Label arriba ("Mover a") y un check en la opción actual. Se cierra al hacer clic fuera, al desplazar la página o con Esc.

### Feedback
- **Toast:** blanco con borde #D4D4DA, radio de 10 px, padding de 10 × 14 px y sombra lg, centrado abajo. Si es de éxito, lleva un check azul y se oculta solo a los 4.2 s. Si es de error, lleva un icono rojo de alerta, texto de 440 px como máximo y un botón fantasma "Cerrar", y no se oculta solo. Si es de "ocupado", lleva un punto azul pulsante de 8 px, el texto de la tarea y, si se puede, un botón "Cancelar".
- **Error en línea:** dentro de los formularios sustituye al toast. Fondo #FBEDEE con borde #F0C9CC, radio de 9 px, padding de 10 × 12 px e icono de alerta rojo.
- **Banner de aviso:** bajo la barra de título, con fondo #FDF3E6, borde #F1D6AE, radio de 9 px, texto en 500 y un botón secundario para resolverlo ("Reintentar").
- **Tooltip:** fondo Tinta, texto blanco de 12 px, radio de 6 px, padding de 4 × 8 px y 420 px de ancho máximo.

### Empty States
Caja blanca del grupo con 56 px de padding vertical y contenido centrado: un título en Body Strong, una explicación en Caption de 380 px como máximo y, si aplica, la acción que resuelve el vacío. Distinguen "no hay nada", "nada coincide" y "todo está en orden" con textos distintos.

### Tiles y emblemas
- **Tile de proveedor:** 32 px, radio de 8 px, fondo cálido #FFF4E6 y marca del proveedor de 24 × 15 px. Es la única ilustración.
- **Tile neutro:** 32 px, radio de 8 px, fondo #F0F0F3 e icono de 17 px en Secundario.
- **Emblema de monograma:** se describe en Shapes.

### Iconos
Trazo lineal en un viewBox de 24, con un grosor visual de unos 1.6 px, y solo en estos colores: Secundario, blanco, Tinta, azul y rojo. Tamaños de 14 px (dentro de botones), 16 px (botones de icono y menús) y 17 px (navegación).

### Motion
Es breve, se apoya en la opacidad y desacelera con `ease-out-quint` (`cubic-bezier(0.22, 1, 0.36, 1)`).
- Cambio de página: 180 ms, opacidad de 0 a 1 y subida de 6 px.
- Menú: 140 ms, opacidad y caída de 4 px desde arriba.
- Toast: 200 ms, opacidad y subida de 10 px.
- Splash: 240 ms; el texto de estado pulsa entre 0.45 y 1 cada 1.4 s.
- Punto de ocupado: pulso continuo de 900 ms (opacidad de 0.35 a 1).
- Nada rebota ni se escala. Con `prefers-reduced-motion`, solo cambia la opacidad.

### Patrones de UX
- **Navegación por teclado:** ⌘K y ⌘F enfocan la búsqueda global; Enter en la búsqueda ejecuta la acción principal del primer resultado; ⌘N crea un elemento nuevo; Esc cancela o cierra (menú, formulario, tarea); Tab y Shift+Tab recorren los controles con el foco visible.
- **La búsqueda abarca todos los ámbitos:** al escribir, la vista pasa a "N resultados" de todas las agrupaciones, la sublínea indica a cuál pertenece cada uno y el primero se resalta con #E8F0FC.
- **Una acción principal por fila,** derivada del estado (abrir, renovar, iniciar sesión, probar). Lo demás va en el menú ⋯.
- **Formularios en este orden:** primero lo esencial (lo que identifica el objeto), después el nombre y la agrupación, y al final "Más opciones" plegado, con todo lo que se puede deducir o dejar para después. Los pasos se titulan con Body Strong y una ayuda en Caption.
- **Elegir sin escribir:** chips o segmentado cuando las opciones caben a la vista, y picker desplazable cuando son muchas. Lo que el sistema ya sabe se sugiere, no se pregunta.
- **Configurar no bloquea:** la configuración vive en sus propias secciones (Configuración, Ajustes) y nunca interrumpe la tarea diaria.
- **Primera ejecución:** una pantalla de configuración centrada, sin barra lateral, que solo pide lo imprescindible.
- **Arranque:** un splash con el logo horizontal (160 × 48) y el texto de lo que la app está haciendo.
- **Voz:** español, frases cortas, verbo primero en los botones ("Nuevo perfil", "Guardar cambios", "Añadir conexión", "Reintentar"). Los estados son sustantivos breves ("Sesión activa", "Sin sesión", "Comprobando…"). Se usa "…" como carácter único.

## Do's and Don'ts

### Do:
- **Do** usar el azul #0B63D6 solo para la selección, el foco y la acción principal.
- **Do** separar las zonas con líneas de 1 px #E4E4E8 y capas de tono (#F7F7F8, #EEEEF0, #FFFFFF).
- **Do** mostrar cada estado con un punto de 7 px y una palabra, en verde #1E7F45, ámbar #A25C00 o rojo #C4313A.
- **Do** mantener los controles a 28 px de alto con radio de 7 px y los contenedores con radio de 10 px.
- **Do** reservar la sombra lg, siempre con borde #D4D4DA, para menús y toasts.
- **Do** alinear el estado y las acciones de todas las filas con columnas fijas (150 px y 122 px como mínimo).
- **Do** dar a cada acción frecuente un atajo de teclado y mostrar la pista (⌘K, ↵) donde se usa.
- **Do** poner las acciones secundarias de un objeto en su menú ⋯.
- **Do** usar Menlo solo para el texto literal que se copia a una terminal.

### Don't:
- **Don't** usar una cuadrícula de tarjetas idénticas para listar objetos: se usa la lista agrupada.
- **Don't** usar páginas de ajustes como flujo de trabajo, ni bloquear la tarea principal con configuración.
- **Don't** introducir un segundo color de acción, degradados, glassmorphism ni sombras en listas o grupos.
- **Don't** comunicar un estado solo con color.
- **Don't** usar los colores de etiqueta fuera del emblema, ni los colores de marca (#14161B, #0F8F5C) en la interfaz.
- **Don't** usar texto mayor de 20 px dentro de la app, ni pesos por encima de 600.
- **Don't** animar con rebotes, escalados o duraciones de más de 240 ms en transiciones de interfaz.
- **Don't** escribir con tono de marketing ni con un aspecto genérico de "generado por IA".
