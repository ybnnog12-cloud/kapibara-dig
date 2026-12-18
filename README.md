# Kapibara Dig

Juego incremental en **3D y primera persona**. Eres Kapi, una capibara joven que cava un agujero en su jardín junto al río.
Bajas por las capas de la orilla, reúnes hallazgos y los vendes a Celestina, la garza comerciante, a cambio de yuzus.
Con eso mejoras garras, bolsa, energía, luz y cuerdas, y reclutas amigos que viajan en tu cabeza.
La meta es llegar al manantial templado, a 388 m, que llena el baño de la orilla.

Hecho con **Godot 4.8** y **Blender 5.3**. Todos los modelos 3D y sus animaciones se generan con un script de Blender
(`tools/blender/build_models.py`). El terreno es un vóxel 3D destructible y el sonido y la música se sintetizan en código.

## Jugar

- **Linux:** descomprime `KapibaraDig-linux.zip` y ejecuta `./kapibara-dig.sh`.
- **Windows:** descomprime `KapibaraDig-windows.zip` y abre `kapibara-dig.exe` (o `Jugar.bat`).
  Windows puede avisar de que el programa no está firmado: "Más información → Ejecutar de todas formas".
  La primera vez que crees una partida en red, permite el acceso en el aviso del Firewall de Windows.
- Linux y Windows pueden jugar **juntos en la misma partida en red**: es el mismo juego y el mismo protocolo.
- **Desde el proyecto:** `~/.local/opt/godot/godot --path .`

## Controles

| Acción | Teclado y ratón | Mando |
| --- | --- | --- |
| Moverse | W A S D | stick izquierdo |
| Mirar | ratón | stick derecho |
| Saltar / trepar (pegada a una pared) / nadar arriba | Espacio | A |
| Correr | Shift | L3 |
| Bucear abajo | C o Ctrl | R3 |
| Cavar la tierra que miras | clic izquierdo o J | RT o X |
| Poner tapón de arcilla | clic derecho o F | B |
| Usar (puesto, percha, baño, cofres, cesta) · pasar diálogo | E | Y |
| Cuerda de rescate (subir al instante) | R | LB |
| Diario | Tab | Select |
| Pausa | Esc | Start |
| Chat (en partida en red) | T o Intro | |

Puedes cambiar las teclas, la sensibilidad del ratón y la inversión del eje en **Ajustes**.

## La historia

El invierno llega y la poza de la Abuela Yaya está seca. Ella jura que el manantial templado no se fue: se escondió bajo la orilla.
Hace treinta inviernos, Bruno el topo bajó a buscarlo y nunca volvió. Kapi coge sus garras y empieza a cavar.

Por el camino encuentras las páginas perdidas del **Diario de Bruno**, conoces a Martín el martín pescador, a Mango el mono,
a Doña Tula la tortuga y a Pipo el patito, y Celestina te compra todo lo que desentierras. La historia avanza en **13 capítulos**:
cada uno tiene un objetivo en pantalla y diálogos de los personajes. Al romper la costra del fondo… mejor descúbrelo tú.

## La historia completa (3 actos, unas 4 horas)

1. **Invierno — El manantial escondido.** Kapi baja a buscar el manantial y rescata a Bruno el topo.
2. **Primavera — Las raíces que cantan.** La crecida rellena el túnel. El Sauce Abuelo habla por sus raíces: hay que
   devolverle tres reliquias escondidas en cofres que brillan en verde.
3. **Verano — El corazón del río.** Las reliquias revelan que el corazón de piedra del río está partido.
   Kapi baja una última vez con la escama, la lágrima y el latido.
4. **Estaciones libres.** Después del final puedes seguir: cada estación tiene roca más dura y tesoros más caros.

Cada estación nueva empieza desde la superficie: las garras, la bolsa y los yuzus vuelven a cero, en un terreno nuevo.
Conservas amigos, diario, reliquias, baño y talentos. Al terminar una estación ganas **Ámbar del manantial** y lo gastas
en el **taller de Bruno** (junto al baño, tecla E) en talentos permanentes: garras de topo, ojo de garza, bolsillos,
pulmones de nutria y ahorros de invierno.

## Multijugador cooperativo (hasta 4 capibaras)

1. Una persona abre **Multijugador → Crear partida** (o, ya jugando, **Pausa → Abrir partida en red**).
   La pantalla muestra su dirección IP local y el puerto **24680 (UDP)**.
2. Las demás eligen **Multijugador → Unirse**, escriben esa IP y eligen con qué ranura juegan.
3. Todas cavan en el mismo mundo: lo que una rompe o tapona lo ven las demás al momento, con su capibara,
   su bufanda de color, su nombre y sus golpes. El progreso (yuzus, mejoras, amigos, historia) es de cada una
   y se guarda en su propia ranura; el mundo de la anfitriona no se mezcla con el tuyo.

En la misma red local funciona directamente. Por Internet, la anfitriona tiene que abrir el puerto 24680 UDP
en su router (o usar una VPN tipo LAN). Mientras hay partida en red el juego no se pausa y no se puede
empezar una nueva temporada.

## Novedades de la versión 3.0

- **Ya no se atraviesa el suelo.** Las paredes dibujadas se colocan siempre sobre la superficie de colisión.
  Antes, el suavizado las adelantaba hacia el hueco y la cámara las cruzaba.
  El cuerpo de Kapi cabe con holgura en un túnel de 1×1 (antes cabía justo, se atascaba y se colaba).
  Si alguna vez queda dentro de la tierra, se recoloca en el hueco libre más cercano.
  Rozando una pared se ve tierra oscura, nunca el cielo ni una pantalla negra.
  Hay pruebas automáticas que lo vigilan.
- **Texturas nuevas, horneadas en Blender** (`tools/blender/bake_terrain_textures.py`).
  Son 16 materiales con 4 variantes, a 512 px, sin costuras: barro, arcilla agrietada, raíces, grava,
  arenisca en estratos, caliza, roca mojada, basalto en columnas, costra de magma con grietas que brillan, etc.
  Cada uno tiene relieve real, mapa de normales, rugosidad y oclusión en las grietas.
  En calidad baja se reducen a la mitad para las gráficas integradas.
- **Modelos con mucha más definición.** Árbol nuevo con raíces, ramas que se bifurcan y copa por grupos;
  rocas con lascas; colinas y arboledas con detalle; texturas de los modelos a 512–1024 px.
- **Motor gráfico automático.** En gráficas dedicadas, el primer arranque activa el motor avanzado (Vulkan,
  calidad Ultra con iluminación global SDFGI y reflejos). En gráficas integradas usa el motor ligero.
- **Pantalla de inicio propia** (ya no aparece el logo de Godot) e icono nuevo.
- **Ambiente por capa:** cada capa tiene su niebla, su luz y el color de la linterna.
- **Historia:** Kapi piensa en voz alta al entrar en cada capa, y en profundidad se oyen ecos de la estación.
- **Golpes críticos** (uno de cada diez zarpazos pega el doble) y **premio por racha** al cavar sin parar.

## Novedades de la versión 2.6

- **Colisiones nuevas**: Kapi choca con el terreno tal como se ve (la superficie suave), no con cajas invisibles.
  Se acabaron los bordes fantasma, los huecos donde flotabas y la cámara metida en la tierra.
- **Puedes girar la cámara mientras andas**: el ratón ya no se pierde cuando hay paneles del HUD debajo.
  (En portátiles con touchpad, Linux y Windows suelen desactivarlo mientras pulsas teclas: desactiva
  "desactivar el panel táctil al escribir" en los ajustes del sistema, o usa un ratón.)
- **Texturas del terreno al doble de resolución** (256 px por material), con grano fino, piedras de verdad en la
  grava y estratos de arenisca más suaves; variación de color a gran escala para que no se note la repetición.
- **Límite de FPS en Ajustes**: 30, 60, 100, 120, 240 o sin límite (sin sincronía vertical, para poder pasar de la
  frecuencia del monitor), y contador de FPS opcional. El trabajo por fotograma del HUD y del mallado se ajusta
  al límite elegido para poder ir a muchos FPS.
- **Versión para Windows**, con multijugador cruzado Linux ↔ Windows.

## Novedades de la versión 2.5

- **Multijugador cooperativo** por red (ver arriba), con chat, lista de jugadoras y avisos de entrada y salida.
- **HUD nuevo, de aspecto profesional**: profundidad grande con la capa y el récord, contador de yuzus que sube
  con un "+N", paneles de energía y bolsa que laten en rojo al agotarse, cinturón con teclas, panel de misión
  con capítulo y barra de progreso, tarjetas de logro, título de cada capa con letra de cartel, punto de mira con
  marcador de golpe, ráfaga al romper y temblor en roca dura, y racha de excavación.
- **Todos los menús rediseñados**: tipografías Noto, botones con relieve y animación, tarjetas, ventanas con
  cabecera y fundido. Pantalla de título con el jardín en 3D de fondo, polen flotante y logotipo nuevo.
- **Manos nuevas** modeladas como patas de verdad (antebrazo, palma, almohadillas, cuatro dedos con uñas)
  y **animación procedimental hueso a hueso**: cada pata se mueve por su cuenta y los dedos tienen vida propia.
  El zarpazo tiene preparación, golpe, impacto, arrastre de tierra y vuelta con rebote; en roca dura rebota y
  tiembla; al romper el bloque hay remate. Cada cinco golpes seguidos, golpe doble con las dos patas.
  También andar, correr, saltar, aterrizar, trepar mano sobre mano, nadar a braza y coger hallazgos.
  En reposo, Kapi se mira las uñas, se sacude la tierra, se estira o tamborilea con los dedos.
- El golpe se aplica justo cuando la garra toca la tierra, así sonido, polvo y temblor coinciden con el gesto.
- **Texturas**: césped al doble de resolución y variación de color a gran escala en el terreno para que no se
  note la repetición.
- **Arreglo**: la cámara ya no atraviesa el suelo al subir escalones, aterrizar o cavar en pozos estrechos
  (antes se veía el cielo a través de la tierra).

## Novedades de la versión 2.4

- **Historia tres veces más larga:** 30 capítulos en tres actos, con 6 reliquias, el Sauce Abuelo como personaje nuevo
  y tres finales distintos. Hay estaciones libres para seguir jugando después.
- **Progresión incremental de verdad:** las estaciones funcionan como prestigio, hay talentos permanentes y logros
  nuevos (simulación de partida: unas 4 horas).
- **Manos nuevas:** modeladas en Blender con antebrazo, muñeca, palma, cuatro dedos articulados, almohadillas y garras curvas.
  El pelo es real, hecho con capas (shell fur). Las manos se animan por código: el golpe alterna izquierda y derecha
  (preparación, zarpazo, impacto y arrastre de tierra), rebotan y tiemblan contra roca demasiado dura, se cierran al
  recoger algo y se mueven al trepar, nadar y andar.
- **Cosas que saltan:** terrones de tierra con física que rebotan en el terreno y se asientan, polvo, chispas en la roca
  dura, una micropausa al romper cada bloque, hallazgos en 3D que salen girando y vuelan a tus manos, y lluvia de yuzus
  al abrir cofres.
- **Sin píxeles:** todos los objetos, frutas y personajes del HUD, el puesto, el diario y los diálogos son renders 3D hechos
  en Blender (con iluminación de estudio) en lugar de dibujos pixelados.
- **Modelos y texturas:** todos los modelos llevan texturas de mayor resolución con mapas de relieve. El terreno tiene
  microdetalle de cerca. Las garras ya no reflejan el cielo bajo tierra.
- **Motor gráfico Ultra (Vulkan / Forward+):** la nueva calidad **Ultra** en Ajustes reinicia el juego con el motor avanzado:
  oclusión ambiental (SSAO), iluminación indirecta (SSIL), niebla volumétrica, sombras suaves de 4 cascadas,
  escalado FSR2 con TAA y tonemapping AgX. Es para gráficas potentes: en una Intel UHD 600 va a unos 7 FPS,
  así que ahí conviene Media o Alta.

## Novedades de la versión 2.3

- **Historia completa:** introducción animada al empezar partida, 13 capítulos con objetivos, diálogos con voz de cada
  personaje (con efecto máquina de escribir; E para pasar), diario de Bruno reescrito y un final nuevo con Bruno el topo.
- **Nuevo modelo en Blender:** Bruno el topo (gafas redondas, manos rosas de cavar, animación). La Abuela Yaya espera junto a la poza.
- **HUD nuevo:** panel de capítulo y objetivo con progreso, medidor de profundidad vertical con las capas, tu récord y el manantial,
  y una mira que cambia: blanca si puedes cavar, roja si la roca es demasiado dura, con un anillo dorado que muestra el progreso del golpe.
- **Ratón y primera persona:** la sensibilidad ya no depende del tamaño de la ventana, el movimiento se calcula cada fotograma
  (sin tirones a cualquier FPS), retroceso de cámara al golpear y pausa automática si la ventana pierde el foco.
- **Gráficos:** terrones de tierra y nubes de polvo al cavar, destellos suaves de hallazgos, grava redondeada más natural y,
  en calidad Alta, antialiasing MSAA y un filtro de nitidez con corrección de color.

## Novedades de la versión 2.2 (gráficos)

- **Terreno orgánico, sin bloques**: la tierra es una superficie suave y continua (surface nets con relajación y ruido). Al cavar se abren hoyos redondeados y túneles de paredes irregulares; los suelos siguen planos para que lo que ves coincida con donde pisas.
- **Texturas triplanares** de 128 px por material, sin juntas, con mapas de normales y rugosidad; los materiales se funden con un borde natural (grava en tierra, raíces en barro...).
- **Grietas pintadas sobre la propia roca** al golpearla, en lugar de un cubo.
- **Modelos nuevos en Blender**: capibara, garras, garza, martín pescador, mono, tortuga, patito y todos los objetos rehechos con formas suaves y texturas pintadas (pelo, plumas, madera, corteza, piedra, hojas, tela). Piezas fusionadas para dibujar menos.
- **Paisaje**: colinas y arboledas en el horizonte, niebla de distancia, brillo suave en calidad Alta.

## Novedades de la versión 2.1

Hechas a partir de lo que piden los jugadores en las reseñas del género (ver `replica/fixes.md`):

- **Mejoras que cambian cómo juegas**: garras anchas (cavas en cruz y luego 3x3), bigotes sensibles (ves brillar hallazgos y cofres a través de la tierra), patas de escalada y la cesta de la Garza (vendes desde el túnel).
- **14 madrigueras secretas**, dos por capa, con un cofre de yuzus y una nota de historia para el diario.
- **15 logros** desde la primera partida, en el diario (pestaña Logros).
- **Después del final** sigues cavando y puedes decorar el baño (farolillos, camino de piedras, flores, sombrilla, banco y campanillas).
- **Movimiento**: aceleración, correr, salto con margen (coyote time y buffer), subes escalones de un bloque sin saltar, caída con amortiguación y vibración de cámara al cavar.
- **Gráficos**: oclusión ambiental en el terreno, agua animada con reflejos, hierba que se mueve con el viento, nubes, polvo en los túneles, viñeta y efecto bajo el agua.
- **Calidad gráfica** Baja/Media/Alta en Ajustes. En ordenadores lentos el juego baja la calidad solo la primera vez.

## Desarrollo

- Tests (224 comprobaciones): `godot --headless --path . res://tests/tests.tscn`
- Medir FPS: `godot --path . -- --perf`
- Capturas automáticas: `godot --path . -- --shots=/carpeta`
- Rehacer los modelos: `blender -b -P tools/blender/build_models.py -- assets/models`
- Exportar el paquete: `godot --headless --path . --export-pack Linux build/kapibara-dig.pck`
