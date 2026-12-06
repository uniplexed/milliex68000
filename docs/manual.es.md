# Manual de usuario de MillieX68000

[English](manual.md) | [Español](manual.es.md) | [Français](manual.fr.md) | [Deutsch](manual.de.md) | [Italiano](manual.it.md) | [日本語](manual.ja.md)

Para MillieX68000 0.5.0 en la Analogue Pocket.

Los nombres de los ajustes aparecen aquí en inglés, tal como los muestra la Pocket.

MillieX68000 es un core FPGA para la Analogue Pocket que ejecuta el ordenador doméstico Sharp X68000. Está portado del
RTL del X68000 del proyecto MiSTer, el X68000 en FPGA de Puu-san, que recrea en la FPGA los chips del ordenador. Lee
imágenes de disquete y de disco duro SASI y SxSI, y guarda en la tarjeta SD la SRAM con batería del ordenador. Es un core
de openFPGA. No incluye ROM, sistema operativo ni imágenes de disco: los pones tú.

## Contenido

1. [Qué necesitas](#qué-necesitas)
2. [Arrancar un juego](#arrancar-un-juego)
3. [Controles](#controles)
4. [El menú](#el-menú)
5. [Disquetes](#disquetes)
6. [Discos duros](#discos-duros)
7. [Partidas guardadas](#partidas-guardadas)
8. [Velocidad](#velocidad)
9. [Cosas que hace un juego y parecen fallos](#cosas-que-hace-un-juego-y-parecen-fallos)
10. [Si algo va mal](#si-algo-va-mal)

## Qué necesitas

Descarga `uniplexed.MillieX68000_0.5.0.zip` de [Releases](https://github.com/uniplexed/milliex68000/releases) y
descomprímelo en la raíz de la tarjeta SD, combinando las carpetas. El core va a `Cores/uniplexed.MillieX68000/`. Después
añade tus propios ficheros en `Assets/x68000/common/`:

| Fichero | Qué es |
|---|---|
| `boot.rom` | El IPL y la ROM de caracteres del X68000 en un solo fichero de 1.048.576 bytes. Es el mismo `boot.rom` que usa el core X68000 de MiSTer. El core lo carga por su nombre |
| Una carpeta por juego | Las imágenes de disquete del juego: `.xdf`, `.dim`, `.hdm` o `.d88` |

La tarjeta queda así:

    Assets/x68000/common/
        boot.rom
        Akumajou Dracula/
            Disk 1.xdf
            Disk 2.xdf
        Gradius/
            Gradius.dim

Las imágenes de disco duro pueden ir en el mismo sitio. Mira [Discos duros](#discos-duros).

## Arrancar un juego

### Desde la lista de juegos

La Pocket muestra un juego en la lista solo cuando tiene un fichero de instancia para él: un pequeño fichero JSON que
nombra la carpeta del juego y sus discos. `make_instances.py` escribe uno por cada carpeta de juego. Se entrega como un
fichero aparte con cada [release](https://github.com/uniplexed/milliex68000/releases), no dentro del zip del core, y
necesita Python 3. Con la tarjeta puesta en un ordenador, ejecuta:

    python make_instances.py <card root>

Los ficheros van a `Assets/x68000/uniplexed.MillieX68000/`, uno por carpeta de juego, y el script dice cuántos ha
escrito. Para cada juego:

- los discos se toman por orden de nombre, así que ponles nombre de modo que el disco 1 quede primero;
- el disco de arranque, el que lleva `HUMAN.SYS`, pasa al principio cuando el primer disco por nombre no es de arranque
  y hay exactamente otro que sí lo es. Esta comprobación no mira dentro de las imágenes `.d88`, que conservan el orden
  por nombre;
- en el conjunto entran hasta siete discos. El primero va a la unidad 0 (FDD0), el segundo a la unidad 1 (FDD1), y el
  resto espera al [cambio automático de disco](#el-cambio-automático-de-disco). Si un juego tiene más de siete discos,
  el script muestra un aviso: carga los discos que sobran desde el menú.

Vuelve a ejecutar el script después de añadir juegos. Reescribe los ficheros que han cambiado y nunca borra ninguno, así
que el JSON de un juego que quitas de la tarjeta lo tienes que borrar a mano.

En la Pocket abre openFPGA, luego Computer, luego X68000, y elige un juego. El core carga `boot.rom` y los discos del
juego, y el X68000 arranca desde la unidad 0.

### Sin juego

También puedes arrancar el core sin elegir un juego: en openFPGA, Computer, X68000, la lista tiene una entrada para el
propio core junto a los juegos. El X68000 arranca y su IPL pide un disco. Abre el menú de la Pocket, entra en Core
Settings y carga una imagen de disco en FDD0, y el segundo disco en FDD1 si el juego lo tiene. Si el X68000 no arranca
solo desde el disco, elige Reset.

Un juego iniciado así no tiene conjunto de discos, así que no hay cambio automático de disco: cambias los discos a mano
desde el menú cuando el juego lo pida.

### Salir

Abre el menú de la Pocket y elige Quit. En ese momento la Pocket escribe la SRAM en la tarjeta SD, así que sal con Quit
en lugar de apagar la Pocket a mitad de juego. Mira [Partidas guardadas](#partidas-guardadas).

## Controles

| Pocket | X68000 |
|---|---|
| Cruceta | Joystick |
| A, B | Botones 1 y 2 |
| X, Y, L, R | Botones 3 a 6, en los tipos de mando que los tienen |
| Start | RUN. También la tecla F1 (F2 para el jugador 2) |
| Select | Muestra u oculta el teclado en pantalla |

Algunos juegos, Parodius Da! entre ellos, arrancan con F1 en vez de con un botón del joystick, así que Start la envía
también. Start envía F1 solo mientras el teclado en pantalla está oculto y el ratón con el mando está desactivado.

Un segundo mando, conectado al Dock, es el jugador 2. [Joystick swap](#7-joystick-swap) intercambia los dos jugadores.

### El teclado en pantalla

Select muestra el teclado del X68000 sobre la imagen. Mientras se ve, el mando no llega al juego como joystick.

- La cruceta se mueve entre las teclas.
- A pulsa la tecla bajo el cursor, y la mantiene mientras mantienes A. SHIFT, CTRL y las demás teclas modificadoras
  siguen pulsadas hasta que se suelta la tecla siguiente, así que pulsa primero la modificadora y después la tecla.
- B o Select oculta el teclado.
- Start activa o desactiva el ratón con el mando.

El teclado tiene las teclas OPT.1 y OPT.2 del X68000, que algunos juegos usan.

### El mando como ratón

Algunos juegos necesitan un ratón: SimCity y After Burner, que no admite joystick digital. Para usar el mando como ratón:

1. Pulsa Select para mostrar el teclado.
2. Pulsa Start. La palabra MOUSE aparece arriba a la izquierda durante unos dos segundos.
3. Pulsa Select para ocultar el teclado.

Ahora la cruceta mueve el ratón, A o L es el botón izquierdo y B o R es el botón derecho. Mientras el ratón con el mando
está activado, el mando no es un joystick. Repite los mismos tres pasos para volver: aparece la palabra JOYSTICK.

### Teclado y ratón a través del Dock

Con la Pocket en el Dock, un teclado USB y un ratón USB funcionan como los propios del X68000. [Keyboard
layout](#4-keyboard-layout) fija cómo se asignan las teclas. El teclado, el ratón y un segundo mando a través del Dock
todavía no se han probado en una Pocket.

## El menú

Con un juego en marcha, abre el menú de la Pocket y entra en Core Settings. Core Settings tiene entradas para cargar un
fichero en FDD0, FDD1, SASI HD y SxSI HD, y los ajustes del core en el orden de abajo.

La Pocket recuerda todos los ajustes para la próxima vez, salvo Disk / buttons, que es una lista de acciones. Para volver
a los valores por defecto, usa Reset all to default de la Pocket.

### 1. Reset

Reinicia el X68000, como hace su botón de reset. Con un juego de la lista, los dos primeros discos del juego vuelven a
las unidades, así que el juego arranca otra vez desde el disco 1.

### 2. Disk / buttons

Una lista de acciones. Elige una y se ejecuta una vez; el ajuste vuelve a mostrar (choose).

- NMI. Pulsa el interruptor NMI (interrupción) del X68000.
- Power button. Pulsa el interruptor de encendido del X68000. Lo que pasa después depende del programa en ejecución.
- Eject FDD0, Eject FDD1. Saca el disco de esa unidad. El cambio automático de disco no rellena una unidad que has
  vaciado así.
- Save FDD0 changes, Save FDD1 changes. Vienen del core de MiSTer y aquí no hacen nada: el core escribe cada cambio en la
  imagen de la tarjeta SD por sí solo. Mira [Partidas guardadas](#partidas-guardadas).
- Inject SxSI driver. Escribe en la SRAM el controlador del disco duro SxSI. Mira [Discos duros](#discos-duros).

### 3. CPU / video frequency

Normal, original, el valor por defecto, ejecuta el 68000 a 10 MHz como el original. Turbo, original lo ejecuta a unos 20
MHz. Los dos conservan los tiempos de vídeo propios del X68000. Mira [Velocidad](#velocidad).

### 4. Keyboard layout

Cómo se asignan las teclas de un teclado USB, a través del Dock, al teclado del X68000: MiSTer (el valor por defecto),
JP Func., JP Pos., US Std o US Alt. Son las distribuciones del core X68000 de MiSTer, descritas en su hoja de
distribuciones de teclado.

### 5. Joy1 type

El tipo de mando que ve el X68000 en el puerto de joystick 1:

| Tipo | Qué es |
|---|---|
| 2 Button | El joystick estándar del X68000, el valor por defecto |
| 2 Turbo | Igual, con botones extra que repiten los botones 1 y 2 a ritmos más rápidos |
| MegaDrive 3 | Un mando de 3 botones de Mega Drive |
| Magical 6 | El mando de 6 botones que venía con Garou Densetsu 2 |
| Capcom 6 | El mando de 6 botones de Capcom, como el que se vendía con algunos Street Fighter II |
| Double-DPad | Dos cruces, para juegos como Crazy Climber |
| CyberStick | El mando analógico CyberStick (XE-1AP) |

Con 2 Turbo, X y R pulsan el botón 1 una y otra vez, unas 7,5 y 15 veces por segundo a 60 Hz, e Y y L hacen lo mismo con
el botón 2. El CyberStick lee el stick analógico izquierdo del primer mando, así que necesita un mando de Dock con
sticks; la Pocket por sí sola no tiene.

Muchos juegos necesitan además que el tipo de mando esté fijado en su propio menú de configuración.

### 6. Joy2 type

Lo mismo para el puerto de joystick 2. 2 Button es el valor por defecto.

### 7. Joystick swap

Yes intercambia los jugadores 1 y 2, con sus tipos. El valor por defecto es No.

### 8. Floppy speed

Con qué rapidez trabajan las unidades de disquete: Real, XDF/DIM turbo, D88 turbo o Turbo drives. Turbo drives es el valor
por defecto. Mira [Velocidad](#velocidad).

### 9. Disk change / SxSI boot

Dos ajustes en una lista:

| Ajuste | Cambio de disco | Controlador SxSI al arrancar |
|---|---|---|
| Auto, el valor por defecto | Automático | No |
| Auto, SxSI boot | Automático | Sí |
| Manual | A mano | No |
| Manual, SxSI boot | A mano | Sí |

El cambio de disco se describe en [Disquetes](#disquetes), el controlador SxSI en [Discos duros](#discos-duros).

### 10. Video mode

Native, el valor por defecto, muestra todos los modos de pantalla del X68000. Un modo con más fotogramas por segundo de
los que admite la pantalla de la Pocket (por encima de unos 62) se ralentiza a unos 62 fotogramas por segundo para que se
vea. Chase H.Q. y Heavy Nova usan modos así.

Native, original Hz conserva la frecuencia propia del X68000 en todos los modos. La Pocket muestra entonces una pantalla
negra en esos modos rápidos. Los modos de 62 fotogramas por segundo o menos se ven y funcionan igual con cualquiera de
los dos ajustes.

Para agrandar la imagen, usa los Display Modes de la propia Pocket.

### 11. Visible memory

Auto, el valor por defecto, o de 1MB a 12MB. El X68000 lee el tamaño de su memoria principal de un ajuste guardado en la
SRAM, que cambia el programa SWITCH.X. Auto se lo deja a ese ajuste. Cualquier otro valor hace que el X68000 vea ese
tamaño en su lugar, sin cambiar la SRAM.

## Disquetes

El core tiene dos unidades de disquete, FDD0 y FDD1. Lee y escribe estas imágenes, de hasta 2 MB cada una:

| Extensión | Qué es |
|---|---|
| `.xdf` | Una copia simple de un disco 2HD |
| `.hdm` | Lo mismo, con otro nombre |
| `.dim` | Un disco 2HD con una pequeña cabecera |
| `.d88` | Una imagen de disco con la organización de pistas y sectores escrita |

El conjunto de un juego puede mezclar imágenes `.xdf` y `.dim`.

### Las siete ranuras de disco

Un juego de la lista trae hasta siete discos. Los dos primeros empiezan en FDD0 y FDD1. Los demás quedan preparados para
el cambio automático de disco. No aparecen en Core Settings, que carga solo en FDD0 y FDD1.

### El cambio automático de disco

Con Disk change en Auto, el core cambia los discos como lo harías tú. Cuando el juego expulsa un disco y espera con la
unidad vacía, el core mete el disco siguiente del conjunto del juego: el primer disco, dando la vuelta al conjunto desde
el último que se metió, que no esté en ninguna de las dos unidades. Espera a que el motor de la unidad lleve un segundo
apagado, o a que la unidad lleve cinco segundos vacía. En una petición de disco, el disco siguiente suele entrar en unos
tres segundos.

El core no cambia un disco mientras el menú de la Pocket está abierto ni mientras el juego lee o escribe.

Un juego de dos discos no tiene nada que cambiar: los dos están en las unidades desde el principio. Street Fighter II'
Champion Edition y A-Jax, con tres o cuatro discos, llegan a sus combates y fases con todos los cambios hechos por el
core.

### Cambiar de disco a mano

Puedes cargar cualquier disco en FDD0 o FDD1 desde Core Settings en cualquier momento, con Disk change en Auto o en
Manual. La unidad toma el disco que cargas. En Auto, el cambio automático sigue entonces desde ahí con el resto del
conjunto.

En Manual el core nunca cambia un disco: el juego espera en su petición hasta que cargas el disco que pide. Cárgalo en la
unidad que lee el juego. Algunos juegos toman un disco posterior en la unidad 0, no en la 1: Street Fighter II' Champion
Edition y A-Jax leen su tercer disco desde FDD0.

### Las escrituras van a la tarjeta

Cuando un programa escribe en un disquete, el core escribe los sectores cambiados en el fichero de imagen de la tarjeta
SD, un momento después de la escritura. No hay un paso de guardado aparte. Conserva una copia de las imágenes originales
de un juego si quieres volver a empezar desde ellas.

Espera unos segundos después de que un juego guarde antes de cargar otro disco en la misma unidad. Un sector que sigue
esperando a ser escrito cuando cambias el disco se pierde del disco antiguo. El disco nuevo nunca se escribe por error.

## Discos duros

El core admite un disco duro SASI, como imagen `.hdf`, y un disco duro SxSI, como imagen `.hds`. Cárgalos desde Core
Settings con SASI HD y SxSI HD. Una imagen en blanco necesita formatearse desde Human68k con `FORMAT.X` antes de usarla.

### SASI

Cargar una imagen SASI reinicia el X68000. Human68k solo usa el disco SASI cuando la SRAM indica cuántos hay: ejecuta
`SWITCH.X` y pon HD_MAX en el número de discos SASI, 1 aquí. El ajuste se guarda en la SRAM, que la Pocket guarda al
hacer Quit. Tras el siguiente arranque, el disco aparece como una unidad sin más pasos.

Human68k 3.02 sobre un disco SASI se probó en una Pocket: formateado, ficheros copiados y todavía ahí después de
reiniciar.

Carga una imagen de disco duro y un disquete con al menos un segundo de diferencia. Dos cargas más seguidas pueden dar al
disquete un tamaño equivocado.

### SxSI

Un disco SxSI necesita el controlador SxSI, un pequeño programa que el core escribe en la SRAM. Inject SxSI driver, en
Disk / buttons, lo escribe una vez. Las opciones SxSI boot de [Disk change / SxSI boot](#9-disk-change--sxsi-boot) lo
escriben cada vez que arranca el core. El controlador se queda en la SRAM y pasa a `sram.sav` al hacer Quit, con el resto
de la SRAM.

Los discos duros SxSI todavía no se han probado en una Pocket.

## Partidas guardadas

| Guardado | Adónde va |
|---|---|
| Todo lo que un programa escribe en un disquete | Directamente en la imagen de ese disco en la tarjeta SD |
| Todo lo que un programa escribe en un disco duro | Directamente en la imagen `.hdf` o `.hds` |
| La SRAM con batería del X68000: sus ajustes, como el tamaño de memoria y HD_MAX, y el controlador SxSI | `Saves/x68000/common/sram.sav` |

La Pocket carga `sram.sav` antes de que arranque el core y lo vuelve a escribir cuando eliges Quit. Los cambios en la SRAM
desde que arrancó el core se pierden si apagas la Pocket sin Quit. El core no tiene modo de reposo ni save states.

No hay Load SRAM ni Save SRAM en el menú: la SRAM se carga y se guarda sola. Un fichero de SRAM `.ram` del core X68000 de
MiSTer tiene la misma organización de bytes, así que se puede renombrar a `sram.sav`; esto no se ha probado con un fichero
hecho en MiSTer.

## Velocidad

### CPU / video frequency

El 68000 del X68000 funciona a 10 MHz. Turbo, original lo ejecuta a unos 20 MHz. Un procesador más rápido hace más trabajo
en cada fotograma, así que un juego que se ralentiza en escenas con mucha carga se ralentiza menos. Los tiempos de vídeo
siguen siendo los propios del X68000 con las dos opciones.

### Floppy speed

| Ajuste | `.xdf`, `.dim`, `.hdm` | `.d88` |
|---|---|---|
| Real | Los movimientos de cabezal y la velocidad de datos de la unidad real | La rotación de la unidad real, 360 rpm |
| XDF/DIM turbo | Rápido | La rotación de la unidad real |
| D88 turbo | Los movimientos de cabezal y la velocidad de datos de la unidad real | El doble de la velocidad real |
| Turbo drives, el valor por defecto | Rápido | El doble de la velocidad real |

Rápido significa sin esperas de ningún tipo: los datos llegan en cuanto el programa los pide. En Real, una imagen `.xdf` o
`.dim` sigue sin esperar a que el disco gire, cosa que una unidad real sí hace.

La diferencia se nota más con las imágenes `.d88`. Akumajou Dracula desde imágenes `.d88` tarda de 30 a 40 segundos en
arrancar con el valor por defecto, y claramente más en Real.

Los discos duros no tienen ajuste de velocidad.

## Cosas que hace un juego y parecen fallos

Un juego que carga desde una imagen `.d88` a velocidad Real reproduce su música sobre una pantalla negra durante mucho
tiempo antes de que aparezca el juego. Sigue cargando. Turbo drives acorta la espera.

Akumajou Dracula reproduce música sobre una pantalla negra si solo está puesto su primer disco. Necesita el disco 2 en
FDD1 desde el principio. Desde la lista de juegos ya es así.

Parodius Da! no arranca con un botón del joystick. Arranca con F1, que envía el botón Start.

After Burner no admite joystick digital. Usa el mando como ratón, o un CyberStick.

Street Fighter II' Champion Edition y A-Jax piden su tercer disco en la unidad 0. Con Disk change en Manual, cárgalo en
FDD0.

Justo después de Reset, la unidad 1 queda vacía durante aproximadamente un segundo mientras el core vuelve a poner el
segundo disco. Un juego que lee la unidad 1 de inmediato puede decir que la unidad no está lista, y luego leerla en el
siguiente intento.

El X68000 se reinicia cuando cargas una imagen de disco duro SASI. El reinicio es como ve el disco nuevo.

Con Video mode en Native, original Hz, Chase H.Q. y Heavy Nova muestran una pantalla negra después del texto del título.
Sus modos de pantalla son más rápidos que la pantalla de la Pocket. Native, el valor por defecto, los muestra.

## Si algo va mal

| Lo que ves | Qué comprobar |
|---|---|
| El juego no está en la lista | La carpeta del juego está dentro de `Assets/x68000/common/`, y `make_instances.py` se ejecutó después de ponerla ahí |
| La Pocket dice que falta un fichero | `boot.rom` está en `Assets/x68000/common/`, con ese nombre |
| El juego arranca el disco equivocado | El disco de arranque va primero por orden de nombre. Renombra los ficheros para que el disco 1 quede primero y vuelve a ejecutar `make_instances.py` |
| El core arrancó sin juego, hay un disco en FDD0 y no pasa nada | Elige Reset |
| El juego espera un disco que nunca llega | Disk change está en Auto y el juego se inició desde la lista. Un juego de más de siete discos necesita que cargues a mano sus discos extra. En Manual, carga el disco que pide el juego en la unidad que lee |
| Un juego rápido muestra una pantalla negra | Video mode está en Native |
| El disco duro no tiene letra de unidad | HD_MAX está fijado con `SWITCH.X`, y el core se dejó con Quit después de fijarlo |
| Un ajuste guardado en la SRAM ha desaparecido | El core se dejó sin Quit. Mira [Partidas guardadas](#partidas-guardadas) |
| Un juego D88 tarda muchísimo en arrancar | Floppy speed está en Turbo drives o D88 turbo |
| Detana!! TwinBee deja parte de su logotipo de carga abajo a la derecha de la pantalla | Un fallo conocido del core, todavía sin corregir |

Para cualquier otra cosa, abre una incidencia en
[github.com/uniplexed/milliex68000](https://github.com/uniplexed/milliex68000/issues) e indica la versión, el juego, los
ficheros de disco y los ajustes.
