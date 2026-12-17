<p align="center">
  <img src="Support/icon-preview.png" width="128" alt="Icono de MusicWidget">
</p>

<h1 align="center">MusicWidget</h1>

<p align="center">
  Lo que suena en tu Mac, en el escritorio y a un clic.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/versi%C3%B3n-0.9.0-e8365d" alt="Versión 0.9.0">
  <img src="https://img.shields.io/badge/macOS-13%2B-1d1d1f" alt="macOS 13 o posterior">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-1d1d1f" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-5.9-f05138" alt="Swift 5.9">
  <img src="https://img.shields.io/badge/dependencias-ninguna-2ea44f" alt="Sin dependencias">
  <img src="https://img.shields.io/badge/licencia-MIT-2ea44f" alt="Licencia MIT">
</p>

<p align="center">
  <img src="docs/captura.png" width="408" alt="MusicWidget en el escritorio, con una canción sonando">
</p>

Reproductor compacto que vive en el escritorio de macOS, a la altura de los widgets del sistema. Está pensado para Apple Music, con carátula y todos sus controles, y además muestra y controla lo que suene en cualquier otra aplicación: un vídeo en el navegador, Spotify, un pódcast.

## Índice

- [Qué hace](#qué-hace)
- [Requisitos](#requisitos)
- [Instalación](#instalación)
- [Uso](#uso)
- [Cómo funciona](#cómo-funciona)
- [Estructura del proyecto](#estructura-del-proyecto)
- [Problemas frecuentes](#problemas-frecuentes)
- [Desarrollo](#desarrollo)
- [Versiones](#versiones)
- [Licencia](#licencia)

## Qué hace

- Carátula, título y «Artista — Álbum» de lo que suena. Si el texto no cabe, termina en puntos suspensivos y se desliza al pasar el ratón por encima.
- Barra de progreso con tiempo transcurrido y restante. Se puede hacer clic o arrastrar para saltar a otro punto, y sigue al momento los saltos que se hagan desde la propia Música.
- Unas barras del color de la carátula se mueven mientras suena la música y se quedan como puntos en pausa.
- Controles de aleatorio, anterior, reproducir/pausa, siguiente y repetir (desactivado → todo → una).
- Se queda pegado al escritorio: nunca tapa otras ventanas, aparece en todos los espacios y no se mueve con Mission Control.
- Mide lo mismo que un widget mediano de macOS (344 × 164) y, al soltarlo cerca de otro widget o del borde de la pantalla, se alinea con él.
- Si un widget del sistema cae encima, se aparta solo al hueco libre más cercano y vuelve a su sitio cuando queda libre.
- Reconoce también lo que suena fuera de Música y deja pausarlo, saltar y moverse por él. Lo que esa app no admite aparece apagado y con una cruz.
- Se atenúa cuando trabajas en otra aplicación y recupera el color al volver al escritorio, como los widgets del sistema.
- Recuerda dónde lo dejaste. La posición se puede bloquear desde la barra de menús.
- No tiene icono en el Dock, solo una nota musical en la barra de menús.
- Funciona igual si Música se controla desde otro sitio (el teclado, los auriculares, el Centro de control u otra app).
- En reposo no consume CPU: no pregunta nada a Música hasta que Música avisa de un cambio.

## Requisitos

| | |
|---|---|
| Sistema | macOS 13 Ventura o posterior |
| Procesador | Apple Silicon (ver [Desarrollo](#desarrollo) para Intel) |
| Para compilar | Command Line Tools de Xcode (`xcode-select --install`); no hacen falta si se instala desde el `.dmg` |
| App | Música (Apple Music) para todas las funciones; cualquier otra app con funciones básicas |

No hace falta Xcode completo ni cuenta de desarrollador.

## Instalación

### Arrastrando la app (lo más sencillo)

1. Descarga `MusicWidget-x.y.z.dmg` desde la sección [Releases](https://github.com/pttb6dhg24-tech/MusicWidget/releases).
2. Ábrelo con doble clic.
3. Arrastra **MusicWidget** sobre la carpeta **Aplicaciones**.
4. Ábrelo desde Launchpad o Spotlight.

La app no está notarizada por Apple, así que la primera vez macOS la bloqueará. Para autorizarla: intenta abrirla, ve a **Ajustes del Sistema → Privacidad y seguridad**, baja hasta el aviso sobre MusicWidget y pulsa **Abrir igualmente**. Solo hace falta una vez.

### Desde el código

Hacen falta las Command Line Tools (`xcode-select --install`). Al compilarlo en tu propio Mac no aparece ningún aviso de seguridad.

```bash
git clone https://github.com/pttb6dhg24-tech/MusicWidget.git
cd MusicWidget
./build.sh install
```

`install` compila en modo release, copia `MusicWidget.app` a `/Applications` y lo abre.

Si solo quieres generar la app sin instalarla:

```bash
./build.sh
open build/MusicWidget.app
```

### Primer arranque

La primera vez que el widget hable con Música, macOS preguntará si permites que «MusicWidget» controle «Música». Hay que aceptar: sin ese permiso no hay datos de la canción ni funcionan los botones.

Si se rechazó por error, se puede cambiar en **Ajustes del Sistema → Privacidad y seguridad → Automatización**.

### Abrir al iniciar sesión

Icono de la barra de menús → **Abrir al iniciar sesión**. La app tiene que estar en la carpeta Aplicaciones.

Se puede desactivar desde el mismo menú o en **Ajustes del Sistema → General → Ítems de inicio**.

### Desinstalar

Salir desde el icono de la barra de menús y borrar `/Applications/MusicWidget.app`. Para borrar también las preferencias:

```bash
defaults delete local.musicwidget
```

## Uso

| Acción | Cómo |
|---|---|
| Mover el widget | Arrastrar desde cualquier zona salvo la barra de progreso |
| Saltar dentro de la canción | Clic o arrastre sobre la barra de progreso |
| Bloquear la posición | Icono de la barra de menús → **Bloquear posición** (⌘L) |
| Arrancar con el Mac | Icono de la barra de menús → **Abrir al iniciar sesión** |
| Volver a la esquina inferior derecha | Icono de la barra de menús → **Restablecer posición** |
| Cerrar | Icono de la barra de menús → **Salir de MusicWidget** (⌘Q) |

El botón de reproducir abre Música si estaba cerrada. El resto de botones no hacen nada con Música cerrada, para no lanzarla sin querer.

## Cómo funciona

### La ventana

Es una `NSWindow` sin bordes que nunca acepta el teclado, colocada un nivel por encima de los iconos del escritorio (`kCGDesktopIconWindowLevel + 1`). Ahí queda por detrás de cualquier ventana de aplicación pero sigue recibiendo clics. Un nivel más abajo, pegada al fondo de pantalla, la ventana se vería pero Finder se quedaría con el ratón.

El comportamiento `[.canJoinAllSpaces, .stationary, .ignoresCycle]` la mantiene en todos los espacios, quieta durante Mission Control y fuera del ciclo de ⌘`.

El fondo es un `NSVisualEffectView` con material `.hudWindow` y esquinas de radio 22. Encima va la interfaz en SwiftUI.

### La conversación con Música

Hay dos canales:

1. **Avisos.** Música publica la notificación distribuida `com.apple.Music.playerInfo` cada vez que cambia la canción o el estado de reproducción. El widget se limita a escucharla; mientras no llega, no hace nada.
2. **Consultas y órdenes.** Cuando llega un aviso, un único AppleScript lee de golpe estado, posición, aleatorio, repetición y datos de la pista. Otros scripts de una línea piden la carátula o envían las órdenes de los botones. Todo esto corre en una cola en segundo plano para no frenar la interfaz.

Música publica cada cambio de reproducir o pausa dos veces: primero con el estado anterior y después con el nuevo, entre 2 y 230 ms más tarde. El widget espera 0,15 s y se queda con el último aviso; justo después de un cambio, Música tarda además una o dos décimas en contestar bien a las consultas. Por eso:

- Tras una pulsación en el widget, durante un segundo manda lo pulsado y se descarta cualquier aviso que lo contradiga.
- Tras cualquier aviso, venga de donde venga, se hace una lectura de confirmación en cuanto pasa ese margen. Si algo quedó mal (un aviso perdido o atrasado), se corrige ahí, sin que haya que tocar nada.
- Si una consulta falla con Música abierta (estaba ocupada), se repite; no se borra lo que se ve.
- La carátula se lee junto con el identificador de la canción, y solo se acepta si es de la que se muestra.

Música no avisa de todo: ni al mover la posición desde su ventana ni cuando «anterior» vuelve a empezar la misma canción. Esos cambios los recoge el proceso auxiliar descrito en el apartado siguiente, que también vigila a Música.

### Otras aplicaciones

macOS sabe en todo momento qué app es «lo que suena» (lo que muestra el Centro de control), pero no ofrece una API pública para consultarlo, y desde macOS 15.4 el framework privado que lo gestiona, MediaRemote, solo responde a procesos firmados por Apple. El widget lo resuelve con un proceso auxiliar de `osascript`, que sí lo está: vive mientras vive el widget, consulta cada medio segundo si suena algo y cada tres si no, y solo informa cuando el contenido cambia: una canción que avanza con normalidad no genera ningún dato. También informa de Música, porque el sistema registra cada salto de posición con la hora a la que se hizo; así el widget lo refleja en menos de un segundo. Las órdenes (reproducir, pausar, anterior, siguiente, saltar) salen por la misma vía.

Hay canciones de Música (algunas de emisoras o de streaming) que no llevan la carátula dentro: Música solo anuncia su dirección en `mzstatic.com`, el servidor de imágenes de Apple, y la descarga de ahí. El widget hace lo mismo para esas canciones, solo si la dirección es de ese dominio y solo si el sistema confirma que suena esa misma canción. Es la única conexión a internet del widget, y no envía nada aparte de pedir la imagen.

La miniatura del contenido va por otro camino, porque el sistema solo la entrega mediante una función con retrollamada que `osascript` no sabe usar. Para eso existe `NowPlayingAdapter`, una biblioteca mínima que se carga dentro de `/usr/bin/perl` (también firmado por Apple), pide la imagen, la vuelca y termina. Solo se ejecuta cuando cambia el contenido.

Qué fuente se muestra: la otra app cuando el sistema la da como «lo que suena», salvo que esté en pausa y Música esté sonando. Con Música se usa siempre el canal propio, que es más completo.

Limitaciones de esta vía:

- La miniatura es la que publique la app, a veces pequeña (YouTube entrega 150 px). Si no publica ninguna, se muestra su icono.
- Aleatorio y repetir no existen fuera de Música.
- Anterior y siguiente dependen de que la app los atienda; en una web con un solo vídeo no hacen nada.
- Es una vía no oficial. Si una versión futura de macOS la cierra, el widget seguirá funcionando solo con Música.

### El progreso

Música no avisa de por dónde va la canción, así que el widget toma la posición una vez y la proyecta con el reloj del sistema. Un temporizador de medio segundo actualiza los tiempos y existe solo mientras suena algo; en pausa se destruye. Los saltos los detecta el proceso auxiliar (ver «Otras aplicaciones»), y cada diez segundos se vuelve a leer todo como red de seguridad. Si la diferencia es de menos de tres cuartos de segundo no se toca, para que la barra no dé saltitos.

La barra no se redibuja en cada fotograma: entre un tic y el siguiente la desliza Core Animation.

### Las barras animadas

Son seis capas, cada una con su recorrido de alturas y una duración distinta, para que nunca se sincronicen y el movimiento no parezca un bucle. Las ejecuta el servidor de ventanas, así que la app no hace nada por fotograma, y piden 30 fotogramas por segundo para que la pantalla no tenga que ir a 120 Hz por ellas. En pausa se quedan como puntos; si el widget queda completamente tapado o el sistema tiene activado «Reducir movimiento», se quedan quietas.

Su color sale de la carátula: el tono dominante, con brillo suficiente para leerse sobre el fondo oscuro. Con carátulas grises o sin carátula, blancas.

### El atenuado

Con el estilo de widgets en automático, macOS apaga el color de los widgets cuando hay una ventana activa. El widget hace lo mismo: mira qué aplicación está en primer plano y, si no es Finder ni él mismo, baja la saturación y la opacidad del contenido. Si en Ajustes del Sistema se ha elegido monocromo o color fijo, se respeta.

### La alineación

Al soltar el widget se buscan las ventanas de los widgets del sistema (pertenecen al Centro de notificaciones) y los márgenes de la pantalla. Si alguna alineación posible está a menos de 28 puntos, el widget se desplaza hasta ella. Las medidas salen de una captura de pantalla: cada widget del sistema ocupa una ventana de 180 o 360 puntos, con la tarjeta visible 8 puntos hacia dentro, así que entre dos widgets quedan 16 puntos.

### Convivencia con los widgets del sistema

Para macOS este widget no es un widget: es la ventana de una app pegada al escritorio. Los widgets del sistema los dibuja el Centro de notificaciones en una capa justo por encima y solo se reparten el sitio entre ellos, así que uno nuevo puede caer encima de este. Para que no se pisen:

- Al soltarlo encima de un widget del sistema, se va al hueco libre más cercano.
- Se recuerda el sitio que elegiste. Si un widget del sistema lo ocupa, este se aparta al hueco libre más cercano, y vuelve en cuanto el sitio queda libre.
- Los widgets del sistema solo se mueven con el escritorio delante, así que solo entonces se comprueba, cada 2 segundos. También al arrancar, al despertar el Mac y al cambiar de pantalla. Con otra app delante no se hace nada.

## Estructura del proyecto

```
MusicWidget/
├── Package.swift               Paquete de Swift Package Manager
├── build.sh                    Compila, empaqueta la .app y la instala
├── Support/
│   ├── Info.plist              Identidad de la app, LSUIElement, permiso de Automatización
│   ├── AppIcon.icns            Icono de la aplicación
│   ├── make-icon.swift         Dibujo del icono
│   └── make-icon.sh            Genera AppIcon.icns a partir del dibujo
├── Sources/NowPlayingAdapter/
│   └── Adapter.swift           Biblioteca que obtiene la miniatura de otras apps
└── Sources/MusicWidget/
    ├── main.swift              Punto de entrada
    ├── AppDelegate.swift       Ventana, posición, bloqueo, inicio de sesión, menú de la barra
    ├── WidgetGrid.swift        Alineación y huecos libres junto a los widgets del sistema
    ├── SystemNowPlaying.swift  Lo que suena en otras apps: lectura y órdenes
    ├── MusicController.swift   AppleScript: lectura de estado, carátula y órdenes
    ├── PlayerModel.swift       Estado observable, avisos de Música, temporizador
    ├── PlayerView.swift        Interfaz en SwiftUI
    ├── ProgressBar.swift       Barra de progreso (AppKit + Core Animation)
    ├── Equalizer.swift         Barras animadas de «está sonando» y su color
    └── DebugLog.swift          Registro de diagnóstico (apagado por defecto)
```

Sin dependencias externas.

## Problemas frecuentes

**Pone «Sin reproducción» aunque está sonando algo.**
Casi siempre es el permiso de Automatización. Revisa que MusicWidget tenga activada «Música» en Ajustes del Sistema → Privacidad y seguridad → Automatización. Si no aparece en la lista, fuerza que se vuelva a preguntar y abre de nuevo el widget:

```bash
tccutil reset AppleEvents local.musicwidget
```

**Después de recompilar vuelve a pedir permiso.**
Es normal con firma local: para macOS cada compilación es una app distinta.

**No reconoce lo que suena en el navegador u otra app.**
Solo se reconoce lo que el propio macOS muestra en el Centro de control como «Ahora suena». Si ahí no aparece, el widget tampoco lo verá.

**Aparece una cruz en aleatorio y repetir.**
Lo que suena no viene de Música y esa app no ofrece esas funciones. Vuelven en cuanto suene Música.

**Sale una nota musical en vez de la carátula.**
Con algunas canciones en streaming, Música no entrega la imagen ni anuncia su dirección. Suele aparecer al cabo de unos segundos; si no, añadir la canción a la biblioteca lo resuelve.

**Algo no se actualiza como debería.**
El widget tiene un registro de diagnóstico, apagado por defecto. Al activarlo anota con la hora exacta cada aviso de Música, cada lectura y cada decisión, en `~/Library/Logs/MusicWidget/debug.log`:

```bash
defaults write local.musicwidget debugLog -bool true
```

Después hay que salir del widget y abrirlo de nuevo. Para apagarlo, lo mismo con `defaults delete local.musicwidget debugLog`.

**No consigo hacer clic o arrastrarlo.**
Comprueba que no esté bloqueado (barra de menús). Si hay una ventana encima, el widget queda detrás por diseño.

**Lo perdí al desconectar un monitor.**
Barra de menús → Restablecer posición. Al arrancar, si la posición guardada ya no cae en ninguna pantalla, vuelve sola a la esquina inferior derecha.

**No se alinea bien con mis widgets.**
Las medidas están en `WidgetGrid.swift` (`metrics` y `threshold`) y se tomaron en macOS 27. Se agradece un aviso con la versión de macOS y cuánto se desvía.

## Desarrollo

```bash
swift build              # compilación de depuración
./build.sh               # release + build/MusicWidget.app
./build.sh install       # lo anterior + copia a /Applications y lo abre
./build.sh dmg           # lo anterior + imagen de disco en build/ para repartir
./Support/make-icon.sh   # regenera el icono si se cambia su dibujo
```

El binario sale para la arquitectura del Mac que compila. Para un binario universal (Apple Silicon + Intel) hace falta Xcode completo:

```bash
swift build -c release --arch arm64 --arch x86_64
```

Cada versión publicada lleva su `.dmg` adjunto en Releases; se genera con `./build.sh dmg`.

Para repartir la app sin avisos de seguridad haría falta firmarla con un certificado Developer ID y notarizarla, lo que requiere el Apple Developer Program. No está montado todavía.

Pendiente:

- Tamaño pequeño (164 × 164) además del mediano.
- Firma Developer ID y notarización.

## Versiones

El proyecto sigue [versionado semántico](https://semver.org/lang/es/). Cada versión publicada lleva una etiqueta `vX.Y.Z` en git, y todos los cambios quedan anotados con su fecha en [CHANGELOG.md](CHANGELOG.md).

Mientras la versión mayor sea 0, cualquier versión puede cambiar el comportamiento sin previo aviso.

## Licencia

Publicado bajo la [licencia MIT](LICENSE): se puede usar, copiar, modificar y redistribuir libremente, conservando el aviso de autoría. Se ofrece tal cual, sin garantía.

Apple Music y macOS son marcas de Apple Inc. Este proyecto no está afiliado a Apple.
