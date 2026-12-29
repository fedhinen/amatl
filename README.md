<p align="center"><img src="design/logo/amatl-horizontal-color.svg" alt="amatl" width="420"></p>

Notas a mano alzada y por bloques para macOS y tablets Android. Funciona sin conexión: no hay cuentas ni servidor, y cada dispositivo guarda las suyas.

*Amatl* es «papel» en náhuatl.

## Qué hace

- **Escribir a mano** con lápiz, dedo o ratón: trazo sólido o punteado, 8 colores y borrador. Al dibujar con el dedo, dos dedos desplazan la página.
- **Figuras**: líneas, flechas, polígonos, ejes de coordenadas y más; se seleccionan para moverlas y cambiarles el tamaño.
- **Página como lienzo**: cajas de texto donde quieras, con títulos, listas, tareas, tablas, citas y desplegables.
- **Imágenes y PDF** para escribir y dibujar encima: con `/`, con el botón de la barra y, en macOS, pegando o arrastrando desde Finder. Cada página del PDF queda como imagen; su texto no se puede buscar.
- **Ecuaciones LaTeX**, en bloque o dentro del texto.
- **Blocs, secciones y subpáginas**, con enlaces entre páginas y búsqueda en todo.

## Instalar

Descarga la versión 1.2 desde [Releases](https://github.com/fedhinen/amatl/releases).

- **macOS 12 o posterior**: descomprime `amatl-1.2-macos.zip` y mueve `amatl.app` a Aplicaciones. No está notarizada por Apple: si macOS la bloquea al abrirla, permítela en Ajustes del Sistema → Privacidad y seguridad → Abrir de todos modos.
- **Android 7 o posterior**: abre `amatl-1.2-android.apk` en la tablet y permite instalar desde esa fuente.

## Dónde están las notas

Son archivos JSON, uno por página, con las imágenes en la subcarpeta `images`. En macOS, en `~/Library/Application Support/amatl/notes`; copia esa carpeta para respaldarlas. En Android están en el almacenamiento privado de la app, y **desinstalarla las borra**.

## Atajos en macOS

| Atajo | Acción |
|---|---|
| ⌘N | Página nueva |
| ⌘K o ⌘F | Buscar |
| ⌘Z / ⇧⌘Z | Deshacer / rehacer |

## Desarrollo

```sh
flutter run -d macos
flutter test
flutter build macos   # build/macos/Build/Products/Release/amatl.app
flutter build apk     # build/app/outputs/flutter-apk/app-release.apk; necesita el SDK de Android y Java 17
```

El APK se firma con la clave indicada en `android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`), que no está en el repositorio. Sin ese archivo se usa la clave de depuración, y el resultado no puede actualizar una versión publicada.

El logo y sus reglas de uso están en [design/logo](design/logo/GUIA.md).

## Licencia

Copyright © 2026 Victor Adrian Ruiz Espindola. [GPL-3.0](LICENSE), solo la versión 3. Puedes usar, modificar y redistribuir amatl, pero si distribuyes una versión, modificada o no, debes ofrecer su código fuente bajo la misma licencia.
