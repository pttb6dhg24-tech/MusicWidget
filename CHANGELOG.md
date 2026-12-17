# Historial de cambios

Todos los cambios relevantes del proyecto se anotan aquí.

El formato sigue [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/) y las versiones, [versionado semántico](https://semver.org/lang/es/).

## [Sin publicar]

## [0.9.0] - 2026-12-17

### Añadido
- Si un widget del sistema cae encima de este, se aparta solo al hueco libre más cercano y vuelve a su sitio cuando queda libre. Al soltarlo encima de uno, también busca hueco.

### Corregido
- Tamaño y separaciones de los widgets del sistema: ahora mide 344 × 164 como un mediano y deja 16 puntos con sus vecinos. Las medidas anteriores (364 × 170 y 24 puntos) salían de una ventana invisible del Centro de notificaciones que se tomó por un widget, y el imán no cuadraba con los widgets de verdad.

## [0.8.0] - 2026-12-15

### Añadido
- Las barras de «está sonando» toman el color de la carátula, se quedan como puntos en pausa y se animan a 30 fotogramas por segundo.
- Carátula para las canciones de Música que no la llevan dentro (algunas de emisoras o de streaming): se descarga de la dirección que anuncia la propia Música en el servidor de imágenes de Apple.
- Registro de diagnóstico opcional, apagado por defecto (`defaults write local.musicwidget debugLog -bool true`).

### Corregido
- Si se veía otra app en pausa (un vídeo) y Música empezaba a sonar desde fuera del widget (otra app, el teclado), el widget pasaba a Música pero se quedaba con el botón de reproducir y la barra parada hasta pausar y reanudar desde él.
- Al mover la posición desde la ventana de Música, o al pulsar «anterior» con la canción avanzada, el widget seguía con la posición vieja hasta diez segundos. Música no avisa de esos cambios; ahora se recogen del sistema en menos de un segundo.
- Tras cualquier cambio hecho desde fuera se hace una lectura de confirmación, así que un aviso perdido o atrasado ya no deja el widget desfasado.
- La carátula se comprueba contra la canción actual: con cambios rápidos de canción ya no puede quedarse la de otra. Más reintentos y más espaciados.
- Una consulta fallida con Música abierta ya no borra la canción que se está mostrando, y el instante sin canción al cambiar de pista ya no se confunde con «Sin reproducción».
- Al detenerse Música por completo se quita también la carátula.
- La barra de progreso podía quedarse «agarrada» si el contenido dejaba de admitir saltos mientras se arrastraba.
- Al pasar el ratón por encima, el widget vuelve a mirar Música (como mucho una vez cada 2 s).
- Fuga de un observador en las barras animadas.

## [0.7.0] - 2026-12-15

### Añadido
- El icono de la esquina pasa a ser un ecualizador de barras que se mueve mientras suena la música y se posa al pausar. Lo anima Core Animation, sin trabajo por fotograma en la app, y se detiene si el widget queda tapado o si está activado «Reducir movimiento».

## [0.6.1] - 2026-12-14

### Cambiado
- En reposo, bajo «Sin reproducción» aparece el nombre del widget en lugar de «Apple Music», ya que no depende solo de esa app.
- El proyecto pasa a publicarse bajo licencia MIT.
- Captura del widget en la portada del README.

## [0.6.0] - 2026-12-14

### Añadido
- Instalación arrastrando la app a Aplicaciones: `./build.sh dmg` genera una imagen de disco con la app y un acceso a la carpeta Aplicaciones, para adjuntarla a cada versión publicada.

### Cambiado
- README con cabecera nueva e instalación por imagen de disco como vía principal.

## [0.5.2] - 2026-12-14

### Añadido
- Miniatura real de lo que suena en otras apps (la del vídeo de YouTube, por ejemplo) en el lugar de la carátula. Si la app no publica ninguna, sigue mostrándose su icono.

### Corregido
- El botón de reproducir/pausa aún podía parpadear con Música cuando el segundo aviso tardaba más de lo previsto: durante un segundo tras la pulsación se descarta cualquier aviso que la contradiga.
- Con otras apps, si la orden no surtía efecto el botón se quedaba en el estado equivocado; ahora se corrige solo a los pocos segundos.

## [0.5.1] - 2026-12-14

### Añadido
- Los títulos que no caben terminan en puntos suspensivos y, mientras el ratón está sobre el widget, se deslizan de lado a lado para leerse enteros.

### Corregido
- Un título largo desbordaba el encabezado y expulsaba la carátula y el icono de la app.
- Las órdenes a otras apps (pausa, siguiente, salto) no llegaban: el proceso que las enviaba terminaba antes de que salieran.

## [0.5.0] - 2026-12-14

### Añadido
- El widget muestra y controla también lo que suena en otras aplicaciones: un vídeo en el navegador, Spotify, un pódcast. Título, autor, progreso, reproducir/pausa, anterior, siguiente y salto dentro del contenido.
- El icono de la app de origen aparece arriba a la derecha y, a falta de miniatura, en el lugar de la carátula.
- Las funciones que la app de origen no admite se muestran apagadas y con una cruz, y no responden: aleatorio y repetir fuera de Música, y la barra de progreso en contenidos sin duración (directos).

### Cambiado
- La ventana vuelve a ser una ventana normal en lugar de un panel no activable. Pulsar el widget activa de nuevo la app, pero sigue sin poder recibir teclado.

### Corregido
- El widget se colaba en los espacios a pantalla completa y desaparecía con un parpadeo al cambiar de espacio. Era efecto del panel no activable de la 0.4.2; ya no entra en esos espacios.

### Eliminado
- La detección de espacios a pantalla completa de la 0.4.3, que ya no hace falta.

## [0.4.3] - 2026-12-14

### Corregido
- El widget aparecía encima de las aplicaciones a pantalla completa. Ahora se retira al entrar en un espacio de pantalla completa y vuelve al regresar a un escritorio.

## [0.4.2] - 2026-12-14

### Cambiado
- Pulsar el widget ya no activa la aplicación ni le quita el foco a la ventana en la que se está trabajando.

### Corregido
- Arrastrar el widget agarrándolo por encima de un botón accionaba ese botón al soltar; en el centro, eso iniciaba la reproducción.
- Los botones ya no pueden recibir el foco del teclado, de modo que ninguna tecla puede accionarlos.

## [0.4.1] - 2026-12-14

### Añadido
- El widget se atenúa y pierde el color cuando hay otra aplicación en primer plano, igual que los widgets del sistema, y lo recupera al volver al escritorio o al pulsarlo. Respeta el estilo de widgets elegido en Ajustes del Sistema.

### Corregido
- El botón de reproducir/pausa seguía parpadeando. Música emite dos avisos por cada cambio, el primero todavía con el estado anterior; ahora solo se aplica el último.
- Reproducir y pausar envían órdenes explícitas en lugar de alternar, y se ignoran las dobles pulsaciones accidentales.

## [0.4.0] - 2026-12-14

### Añadido
- Icono propio de la aplicación, visible en Finder, Launchpad y Spotlight.
- Opción «Abrir al iniciar sesión» en el menú de la barra de menús.
- `Support/make-icon.sh` para regenerar el icono a partir de su código.

## [0.3.1] - 2026-12-14

### Corregido
- Al pulsar reproducir o pausa el botón parpadeaba entre los dos estados. Música tarda unas décimas en reflejar la orden y el widget leía el estado antiguo justo después del clic. Ahora el estado de reproducción se toma del aviso de Música y las lecturas inmediatas a una acción no lo pisan.
- Varias consultas solapadas podían aplicarse en desorden; solo cuenta la más reciente.
- Los avisos en ráfaga de Música se agrupan en una sola consulta.

## [0.3.0] - 2026-12-14

### Añadido
- Fundido al cambiar carátula, título y artista.
- Transición entre los iconos de reproducir y pausa (macOS 14 o posterior).
- `./build.sh install` copia la app a `/Applications` y la abre.

### Cambiado
- Las consultas a Música se hacen en segundo plano; la interfaz ya no se detiene al cambiar de canción ni al cargar la carátula.
- Los botones cambian de estado en el momento del clic, sin esperar la respuesta de Música.
- La barra de progreso avanza de forma continua en lugar de a saltos de medio segundo.
- La carátula se reduce al tamaño de pantalla antes de mostrarse.

## [0.2.0] - 2026-12-14

### Añadido
- Alineación automática con los widgets del sistema y con los bordes de la pantalla al soltar el widget.

### Cambiado
- El widget pasa a medir 364 × 170, el tamaño de un widget mediano de macOS.

### Corregido
- No se mostraba la canción en reproducción: el script de lectura usaba un nombre de variable reservado por Música y no llegaba a ejecutarse.

## [0.1.0] - 2026-12-14

### Añadido
- Widget de escritorio con carátula, título, artista y álbum.
- Barra de progreso con salto por clic o arrastre y tiempos transcurrido y restante.
- Controles de aleatorio, anterior, reproducir/pausa, siguiente y repetir.
- Ventana fija en el escritorio, visible en todos los espacios.
- Posición guardada entre sesiones, con opción de bloquearla.
- Icono en la barra de menús; sin icono en el Dock.

[Sin publicar]: https://github.com/pttb6dhg24-tech/MusicWidget/compare/v0.9.0...HEAD
[0.9.0]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.9.0
[0.8.0]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.8.0
[0.7.0]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.7.0
[0.6.1]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.6.1
[0.6.0]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.6.0
[0.5.2]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.5.2
[0.5.1]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.5.1
[0.5.0]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.5.0
[0.4.3]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.4.3
[0.4.2]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.4.2
[0.4.1]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.4.1
[0.4.0]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.4.0
[0.3.1]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.3.1
[0.3.0]: https://github.com/pttb6dhg24-tech/MusicWidget/releases/tag/v0.3.0
[0.2.0]: https://github.com/pttb6dhg24-tech/MusicWidget/blob/main/CHANGELOG.md#020---2026-12-14
[0.1.0]: https://github.com/pttb6dhg24-tech/MusicWidget/blob/main/CHANGELOG.md#010---2026-12-14
