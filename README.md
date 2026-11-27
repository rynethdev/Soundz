# Soundz

Una pequeña utilidad para la barra de menús de macOS: ambiente y música, con volúmenes independientes.

Swift, SwiftUI, AppKit y AVFoundation. Sin Electron, WebView, servidor local ni paquetes externos de Swift. yt-dlp se ejecuta al buscar o seleccionar música y termina al completar la operación. El reproductor nativo mantiene el stream.

## Usar

La app compilada está en `dist/Soundz.app`. Ábrela y usa el icono de onda en la barra superior. No aparece en el Dock. Cerrar el panel mantiene el audio; «Pausar todo» lo detiene. Clic derecho en el icono permite pausar o salir.

- Seis ambientes locales con los archivos originales de Sonidos de fondo de macOS: lluvia, océano, chimenea, ruido marrón, rosa y blanco. No se sintetizan ni se convierten.
- Pulsa un ambiente para reproducirlo o pausarlo. El botón superior reanuda el último ambiente elegido.
- Escribe una búsqueda o pega un enlace y pulsa Intro. Selecciona un resultado para reproducirlo.
- Las flechas recorren los resultados de la búsqueda o la lista de recientes elegida. Al finalizar una pista sigue la siguiente de esa lista.
- «Reproducir todo» reproduce la lista de resultados en orden. Los enlaces a playlists cargan hasta 50 pistas.
- «Radio» continúa con recomendaciones del mix de YouTube de la canción actual. El icono de radio junto a cada resultado permite comenzar desde esa canción. «Cola» muestra las siguientes canciones y permite elegir cualquiera.
- La radio repone la cola cuando quedan dos pistas, usando la canción que estás escuchando. Evita repetir las últimas 300 entradas y conserva solo un historial pequeño en memoria. Al desactivarla termina la lista ya preparada; al pausar cancela las peticiones pendientes. Puede reintentarse si YouTube o la conexión fallan.
- La línea de tiempo usa la duración obtenida de cada canción. Solo utiliza la estimación del reproductor si falta ese dato; los directos se muestran como «EN VIVO».
- Para YouTube se prefiere audio HLS: AVFoundation interpreta correctamente su duración y sus saltos, evitando las estimaciones incorrectas que puede producir con M4A DASH.
- Las barras con hoja y nota musical controlan ambiente y música por separado.
- Recuerda volúmenes, ambiente y ocho pistas recientes. Siempre inicia en pausa.

## Compilar

Requiere macOS 14 o posterior y las herramientas de línea de comandos de Xcode. No necesita un proyecto de Xcode.

```sh
xcode-select --install                 # si todavía no tienes las herramientas
brew install yt-dlp deno              # solo para la música
python3 scripts/update-extractor.py   # opcional: incluir la versión oficial compacta
python3 scripts/import-apple-sounds.py # importar los originales del catálogo de este Mac
bash scripts/build.sh
bash scripts/install.sh              # actualizar tu carpeta Aplicaciones
```

También detecta una instalación existente de Node o Bun para yt-dlp. Busca los ejecutables en Homebrew, `/usr/local/bin`, el PATH y `Contents/Helpers` de la app. No instala ni actualiza herramientas automáticamente. `update-extractor.py` descarga el ejecutable compacto oficial, verifica el SHA-256 publicado y lo guarda en `.tools`. La siguiente compilación lo incluye junto a sus licencias. Esa variante requiere Python 3.11 o posterior, que ya está instalado en este Mac.

La compilación usa la arquitectura de tu Mac y una firma local ad hoc. Puedes copiar `dist/Soundz.app` a Aplicaciones. Python y el motor JavaScript son dependencias externas; yt-dlp solo se incluye si preparaste la copia compacta con el script anterior. Los audios de Apple se importan para esta compilación local y se guardan en `.local-audio`, fuera del control de versiones. `provenance.json` registra origen y SHA-256 de cada clip.

## Verificar

```sh
bash scripts/test.sh
.build/release/Soundz --diagnostics
.build/release/Soundz --probe 'https://www.youtube.com/watch?v=ID'
.build/release/Soundz --probe-radio 'https://www.youtube.com/watch?v=ID'
```

`--probe` comprueba búsqueda, extracción y reproducción real del stream con AVFoundation a volumen cero. `--probe-radio` verifica dos tandas de recomendaciones, deduplicación y reproducción de una pista de la radio. Ambos necesitan internet. Los tests comprueban los seis audios, metadatos, entradas, procesos, orden y tamaño de la cola, avance automático de canciones con el panel cerrado y cancelación de la radio al pausar.

## Diseño y consumo

Se reproduce un solo archivo M4A original a la vez con AVAudioPlayer y repetición nativa. La preparación ocurre fuera del hilo principal. Al pausar se detiene la reproducción. Los archivos originales se conservan comprimidos, sin cargar una biblioteca completa de PCM en memoria. El progreso de música solo se actualiza cuando el panel está abierto. Las búsquedas anteriores se cancelan y los procesos tienen un límite de 50 segundos. yt-dlp verifica el formato con un pequeño fragmento temporal antes de entregarlo al reproductor; elimina ese fragmento al terminar la comprobación. No se descargan canciones completas a disco.

La reproducción de música depende de los sitios admitidos por [yt-dlp](https://github.com/yt-dlp/yt-dlp). Se prefieren streams de solo audio compatibles con AVFoundation, como M4A, MP3 o HLS. Si el sitio solo ofrece MP4 con audio y video, se usa el de menor calidad sin mostrar video; este respaldo consume más tráfico que un stream de solo audio. Los enlaces que solo ofrecen Opus/WebM no son compatibles con esta versión. No se importan cookies del navegador ni se inicia sesión. Algunas fuentes pueden exigir autenticación, bloquear peticiones o requerir una versión más reciente de yt-dlp. La radio utiliza recomendaciones de YouTube y depende de que el sitio siga ofreciendo nuevas pistas.

## Archivos

`AmbientEngine.swift` contiene la localización y reproducción de los ambientes originales. `YTDLP.swift` se ocupa de la extracción y los procesos cancelables. `MusicPlayer.swift` mantiene AVPlayer y la cola. `Views.swift` dibuja el panel; `AppDelegate.swift` lo ancla a la barra de menús.
