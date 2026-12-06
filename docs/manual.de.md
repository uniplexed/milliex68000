# MillieX68000 Benutzerhandbuch

[English](manual.md) | [Español](manual.es.md) | [Français](manual.fr.md) | [Deutsch](manual.de.md) | [Italiano](manual.it.md) | [日本語](manual.ja.md)

Für MillieX68000 0.5.0 auf dem Analogue Pocket.

Die Namen der Einstellungen stehen hier auf Englisch, so wie der Pocket sie anzeigt.

MillieX68000 ist ein FPGA-Core für den Analogue Pocket, der den Heimcomputer Sharp X68000 nachbildet. Er ist vom
X68000-RTL des MiSTer-Projekts portiert, dem FPGA-X68000 von Puu-san, der die Chips des Computers im FPGA nachbaut. Er
liest Diskettenimages sowie SASI- und SxSI-Festplattenimages und legt das batteriegepufferte SRAM des Computers auf der
SD-Karte ab. Als openFPGA-Core bringt er kein ROM, kein Betriebssystem und kein Disk-Image mit, die besorgst du selbst.

## Inhalt

1. [Was du brauchst](#was-du-brauchst)
2. [Ein Spiel starten](#ein-spiel-starten)
3. [Steuerung](#steuerung)
4. [Das Menü](#das-menü)
5. [Disketten](#disketten)
6. [Festplatten](#festplatten)
7. [Spielstände](#spielstände)
8. [Geschwindigkeit](#geschwindigkeit)
9. [Dinge, die ein Spiel tut und die wie Fehler aussehen](#dinge-die-ein-spiel-tut-und-die-wie-fehler-aussehen)
10. [Wenn etwas schiefgeht](#wenn-etwas-schiefgeht)

## Was du brauchst

Lade `uniplexed.MillieX68000_0.5.0.zip` von [Releases](https://github.com/uniplexed/milliex68000/releases) herunter und
entpacke die Datei ins Hauptverzeichnis der SD-Karte. Gleichnamige Ordner führst du dabei zusammen. Der Core landet in
`Cores/uniplexed.MillieX68000/`. Danach legst du deine eigenen Dateien in `Assets/x68000/common/` ab:

| Datei | Was es ist |
|---|---|
| `boot.rom` | Das IPL und das Zeichen-ROM des X68000 in einer Datei von 1.048.576 Bytes. Es ist dieselbe `boot.rom`, die der MiSTer-X68000-Core benutzt. Der Core lädt sie über ihren Namen |
| Ein Ordner pro Spiel | Die Diskettenimages des Spiels: `.xdf`, `.dim`, `.hdm` oder `.d88` |

Die Karte sieht dann so aus:

    Assets/x68000/common/
        boot.rom
        Akumajou Dracula/
            Disk 1.xdf
            Disk 2.xdf
        Gradius/
            Gradius.dim

Festplattenimages können an dieselbe Stelle. Siehe [Festplatten](#festplatten).

## Ein Spiel starten

### Aus der Spieleliste

Der Pocket listet ein Spiel nur, wenn es dafür eine Instanzdatei gibt: eine kleine JSON-Datei, die den Ordner des Spiels
und seine Disks nennt. `make_instances.py` schreibt eine für jeden Spielordner. Es liegt als eigene Datei jedem
[Release](https://github.com/uniplexed/milliex68000/releases) bei, nicht im Zip des Cores, und braucht Python 3. Führe es
aus, während die Karte in einem Computer steckt:

    python make_instances.py <card root>

Die Dateien landen in `Assets/x68000/uniplexed.MillieX68000/`, eine pro Spielordner, und das Skript sagt, wie viele es
geschrieben hat. Für jedes Spiel gilt:

- Die Disks werden in der Reihenfolge ihrer Namen genommen. Benenne sie also so, dass Disk 1 zuerst einsortiert wird.
- Die Boot-Disk, die mit `HUMAN.SYS`, rückt an die erste Stelle, wenn die nach Namen erste Disk keine Boot-Disk ist und
  genau eine andere Disk eine ist. Diese Prüfung schaut nicht in `.d88`-Images hinein, die in der Namensreihenfolge
  bleiben.
- Bis zu sieben Disks kommen in den Satz. Die erste geht in Laufwerk 0 (FDD0), die zweite in Laufwerk 1 (FDD1), und die
  übrigen warten auf den [automatischen Diskettenwechsel](#der-automatische-diskettenwechsel). Bei einem Spiel mit mehr
  als sieben Disks gibt das Skript einen Hinweis aus: Lade die zusätzlichen Disks über das Menü.

Starte das Skript nach dem Hinzufügen von Spielen erneut. Es schreibt geänderte Dateien neu und löscht nie eine. Die JSON
eines Spiels, das du von der Karte nimmst, entfernst du also von Hand.

Öffne am Pocket openFPGA, dann Computer, dann X68000, und wähle ein Spiel. Der Core lädt `boot.rom` und die Disks des
Spiels, und der X68000 startet von Laufwerk 0.

### Ohne Spiel

Du kannst den Core auch starten, ohne ein Spiel zu wählen: In openFPGA, Computer, X68000 hat die Liste neben den Spielen
einen Eintrag für den Core selbst. Der X68000 startet, und sein IPL verlangt eine Disk. Öffne das Menü des Pocket, geh zu
Core Settings und lade ein Disk-Image in FDD0, und die zweite Disk in FDD1, wenn das Spiel eine hat. Wenn der X68000 nicht
von selbst von der Disk startet, wähle Reset.

Ein so gestartetes Spiel hat keinen Disk-Satz, also gibt es keinen automatischen Diskettenwechsel: Du wechselst die Disks
von Hand über das Menü, wenn das Spiel danach fragt.

### Beenden

Öffne das Menü des Pocket und wähle Quit. Erst dann schreibt der Pocket das SRAM auf die SD-Karte. Verlasse den Core
deshalb mit Quit, statt den Pocket mitten im Spiel auszuschalten. Siehe [Spielstände](#spielstände).

## Steuerung

| Pocket | X68000 |
|---|---|
| Steuerkreuz | Joystick |
| A, B | Tasten 1 und 2 |
| X, Y, L, R | Tasten 3 bis 6, bei den Pad-Typen, die sie haben |
| Start | RUN. Auch die Taste F1 (F2 für Spieler 2) |
| Select | Zeigt oder versteckt die Bildschirmtastatur |

Manche Spiele, darunter Parodius Da!, starten mit F1 statt mit einer Joystick-Taste, deshalb sendet Start sie ebenfalls.
Start sendet F1 nur, solange die Bildschirmtastatur versteckt und die Pad-Maus aus ist.

Ein zweiter Controller am Dock ist Spieler 2. [Joystick swap](#7-joystick-swap) tauscht die beiden Spieler.

### Die Bildschirmtastatur

Select zeigt die Tastatur des X68000 über dem Bild. Solange sie sichtbar ist, erreicht das Pad das Spiel nicht als
Joystick.

- Das Steuerkreuz bewegt sich zwischen den Tasten.
- A drückt die Taste unter dem Cursor und hält sie, solange du A hältst. SHIFT, CTRL und die anderen Modifikatortasten
  bleiben gedrückt, bis die nächste Taste losgelassen wird. Drücke also zuerst den Modifikator und dann die Taste.
- B oder Select versteckt die Tastatur.
- Start schaltet die Pad-Maus ein oder aus.

Die Tastatur hat die Tasten OPT.1 und OPT.2 des X68000, die manche Spiele benutzen.

### Das Pad als Maus

Manche Spiele brauchen eine Maus: SimCity und After Burner, das keinen digitalen Joystick annimmt. So benutzt du das Pad
als Maus:

1. Drücke Select, um die Tastatur zu zeigen.
2. Drücke Start. Das Wort MOUSE erscheint etwa zwei Sekunden lang oben links.
3. Drücke Select, um die Tastatur zu verstecken.

Jetzt bewegt das Steuerkreuz die Maus, A oder L ist die linke und B oder R die rechte Taste. Solange die Pad-Maus an ist,
ist das Pad kein Joystick. Mit denselben drei Schritten kehrst du zurück: Das Wort JOYSTICK erscheint.

### Tastatur und Maus über das Dock

Steckt der Pocket im Dock, arbeiten eine USB-Tastatur und eine USB-Maus als die des X68000. [Keyboard
layout](#4-keyboard-layout) legt fest, wie die Tasten belegt sind. Tastatur, Maus und ein zweites Pad über das Dock sind
auf einem Pocket noch nicht ausprobiert worden.

## Das Menü

Öffne bei laufendem Spiel das Menü des Pocket und geh zu Core Settings. Core Settings enthält Einträge, um eine Datei in
FDD0, FDD1, SASI HD und SxSI HD zu laden, und die Einträge des Cores in der Reihenfolge unten.

Der Pocket merkt sich jeden Eintrag für das nächste Mal, außer Disk / buttons, das eine Liste von Aktionen ist. Um zu den
Standardwerten zurückzukehren, benutze das Reset all to default des Pocket.

### 1. Reset

Startet den X68000 neu, wie sein Reset-Knopf. Bei einem Spiel aus der Liste gehen die ersten zwei Disks des Spiels wieder
in die Laufwerke, das Spiel bootet also erneut von Disk 1.

### 2. Disk / buttons

Eine Liste von Aktionen. Wähle eine, und sie geschieht einmal; der Eintrag zeigt danach wieder (choose).

- NMI. Drückt den NMI-Schalter (Interrupt) des X68000.
- Power button. Drückt den Netzschalter des X68000. Was dann geschieht, hängt vom laufenden Programm ab.
- Eject FDD0, Eject FDD1. Nimmt die Disk aus diesem Laufwerk. Der automatische Diskettenwechsel füllt kein Laufwerk, das
  du so geleert hast.
- Save FDD0 changes, Save FDD1 changes. Sie stammen vom MiSTer-Core und bewirken hier nichts: Der Core schreibt jede
  Änderung von selbst ins Image auf der SD-Karte. Siehe [Spielstände](#spielstände).
- Inject SxSI driver. Schreibt den SxSI-Festplattentreiber ins SRAM. Siehe [Festplatten](#festplatten).

### 3. CPU / video frequency

Normal, original, der Standard, lässt den 68000 wie beim Original mit 10 MHz laufen. Turbo, original lässt ihn mit etwa
20 MHz laufen. Beide behalten das eigene Bildtiming des X68000. Siehe [Geschwindigkeit](#geschwindigkeit).

### 4. Keyboard layout

Wie die Tasten einer USB-Tastatur am Dock auf die Tastatur des X68000 abgebildet werden: MiSTer (der Standard), JP Func.,
JP Pos., US Std oder US Alt. Das sind die Belegungen des MiSTer-X68000-Cores, beschrieben in dessen Tastaturbelegungsblatt.

### 5. Joy1 type

Die Art von Controller, die der X68000 an Joystick-Port 1 sieht:

| Type | Was es ist |
|---|---|
| 2 Button | Der Standard-Joystick des X68000, der Standardwert |
| 2 Turbo | Derselbe, mit zusätzlichen Tasten, die Taste 1 und 2 mit höherer Rate wiederholen |
| MegaDrive 3 | Ein Mega-Drive-Pad mit 3 Tasten |
| Magical 6 | Das 6-Tasten-Pad, das Garou Densetsu 2 beilag |
| Capcom 6 | Das 6-Tasten-Pad von Capcom, wie es zu manchen Street-Fighter-II-Spielen verkauft wurde |
| Double-DPad | Zwei Steuerkreuze, für Spiele wie Crazy Climber |
| CyberStick | Der analoge Controller CyberStick (XE-1AP) |

Mit 2 Turbo drücken X und R immer wieder Taste 1, etwa 7,5 und 15 Mal pro Sekunde bei 60 Hz, und Y und L tun dasselbe
für Taste 2. Der CyberStick liest den linken Analogstick des ersten Controllers, braucht also einen Controller am Dock
mit Sticks; der Pocket selbst hat keine.

Viele Spiele brauchen den Controller-Typ zusätzlich in ihrem eigenen Konfigurationsmenü.

### 6. Joy2 type

Dasselbe für Joystick-Port 2. 2 Button ist der Standardwert.

### 7. Joystick swap

Yes tauscht Spieler 1 und 2 samt ihren Typen. No ist der Standardwert.

### 8. Floppy speed

Wie schnell die Diskettenlaufwerke arbeiten: Real, XDF/DIM turbo, D88 turbo oder Turbo drives. Turbo drives ist der
Standardwert. Siehe [Geschwindigkeit](#geschwindigkeit).

### 9. Disk change / SxSI boot

Zwei Einstellungen in einer Liste:

| Einstellung | Diskettenwechsel | SxSI-Treiber beim Start |
|---|---|---|
| Auto, der Standardwert | Automatisch | Nein |
| Auto, SxSI boot | Automatisch | Ja |
| Manual | Von Hand | Nein |
| Manual, SxSI boot | Von Hand | Ja |

Der Diskettenwechsel steht unter [Disketten](#disketten), der SxSI-Treiber unter [Festplatten](#festplatten).

### 10. Video mode

Native, der Standard, zeigt jeden Bildschirmmodus des X68000. Ein Modus mit mehr Bildern pro Sekunde, als der Bildschirm
des Pocket annimmt (über etwa 62), wird auf etwa 62 Bilder pro Sekunde verlangsamt, damit er sichtbar wird. Chase H.Q.
und Heavy Nova benutzen solche Modi.

Native, original Hz behält in jedem Modus die eigene Rate des X68000. Der Pocket zeigt dann für diese schnellen Modi
einen schwarzen Bildschirm. Modi mit höchstens 62 Bildern pro Sekunde sehen mit beiden Einstellungen gleich aus und
laufen gleich.

Um das Bild zu vergrößern, benutze die Display Modes des Pocket.

### 11. Visible memory

Auto, der Standardwert, oder 1MB bis 12MB. Der X68000 liest die Größe seines Hauptspeichers aus einer Einstellung im
SRAM, die das Programm SWITCH.X ändert. Auto überlässt es dieser Einstellung. Jeder andere Wert lässt den X68000 stattdessen
diese Größe sehen, ohne das SRAM zu ändern.

## Disketten

Der Core hat zwei Diskettenlaufwerke, FDD0 und FDD1. Er liest und schreibt diese Images, jeweils bis zu 2 MB:

| Endung | Was es ist |
|---|---|
| `.xdf` | Eine einfache Kopie einer 2HD-Diskette |
| `.hdm` | Dasselbe unter anderem Namen |
| `.dim` | Eine 2HD-Diskette mit einem kleinen Header |
| `.d88` | Ein Disk-Image mit ausgeschriebenem Spur- und Sektoraufbau |

Der Satz eines Spiels darf `.xdf`- und `.dim`-Images mischen.

### Die sieben Disk-Slots

Ein Spiel aus der Liste bringt bis zu sieben Disks mit. Die ersten zwei beginnen in FDD0 und FDD1. Die anderen werden für
den automatischen Diskettenwechsel bereitgehalten. Sie erscheinen nicht in Core Settings, das nur in FDD0 und FDD1 lädt.

### Der automatische Diskettenwechsel

Steht Disk change auf Auto, wechselt der Core die Disks so, wie du es tätest. Wenn das Spiel eine Disk auswirft und mit
leerem Laufwerk wartet, legt der Core die nächste Disk aus dem Satz des Spiels ein: die erste Disk, gezählt rund um den
Satz ab der zuletzt eingelegten, die in keinem der beiden Laufwerke steckt. Er wartet, bis der Motor des Laufwerks eine
Sekunde lang aus war oder das Laufwerk fünf Sekunden lang leer war. Bei einer Disk-Abfrage kommt die nächste Disk meist
innerhalb von etwa drei Sekunden hinein.

Der Core wechselt keine Disk, solange das Menü des Pocket offen ist oder das Spiel liest oder schreibt.

Ein Spiel mit zwei Disks hat nichts zu wechseln: Beide stecken von Anfang an in den Laufwerken. Street Fighter II'
Champion Edition und A-Jax mit drei oder vier Disks erreichen ihre Kämpfe und Stages mit jedem vom Core vorgenommenen
Wechsel.

### Disketten von Hand wechseln

Du kannst jederzeit jede Disk aus Core Settings in FDD0 oder FDD1 laden, ob Disk change auf Auto oder Manual steht. Das
Laufwerk nimmt die Disk, die du lädst. Bei Auto geht der automatische Wechsel dann von dort mit dem Rest des Satzes
weiter.

Bei Manual wechselt der Core nie eine Disk: Das Spiel wartet an seiner Abfrage, bis du die verlangte Disk lädst. Lade sie
in das Laufwerk, das das Spiel liest. Manche Spiele nehmen eine spätere Disk in Laufwerk 0 statt in Laufwerk 1: Street
Fighter II' Champion Edition und A-Jax lesen ihre dritte Disk aus FDD0.

### Schreibzugriffe landen auf der Karte

Wenn ein Programm auf eine Diskette schreibt, schreibt der Core die geänderten Sektoren einen Moment nach dem Schreiben
zurück in die Image-Datei auf der SD-Karte. Es gibt keinen eigenen Speicherschritt. Bewahre eine Kopie der originalen
Images eines Spiels auf, wenn du wieder von ihnen aus beginnen willst.

Warte einige Sekunden, nachdem ein Spiel gespeichert hat, bevor du eine andere Disk in dasselbe Laufwerk lädst. Ein
Sektor, der beim Wechsel der Disk noch auf das Schreiben wartet, geht für die alte Disk verloren. Die neue Disk wird nie
aus Versehen beschrieben.

## Festplatten

Der Core nimmt eine SASI-Festplatte als `.hdf`-Image und eine SxSI-Festplatte als `.hds`-Image. Lade sie aus Core
Settings mit SASI HD und SxSI HD. Ein leeres Image muss vor der Benutzung von Human68k aus mit `FORMAT.X` formatiert
werden.

### SASI

Das Laden eines SASI-Images startet den X68000 neu. Human68k benutzt die SASI-Festplatte nur, wenn das SRAM sagt, wie
viele es gibt: Führe `SWITCH.X` aus und setze HD_MAX auf die Anzahl der SASI-Festplatten, hier 1. Die Einstellung liegt im
SRAM, das der Pocket bei Quit speichert. Nach dem nächsten Start erscheint die Festplatte ohne weiteren Schritt als
Laufwerk.

Human68k 3.02 auf einer SASI-Festplatte wurde auf einem Pocket getestet: formatiert, Dateien kopiert und nach einem
Neustart noch vorhanden.

Lade ein Festplattenimage und eine Diskette mit mindestens einer Sekunde Abstand. Zwei näher beieinanderliegende
Ladevorgänge können der Diskette die falsche Größe geben.

### SxSI

Eine SxSI-Festplatte braucht den SxSI-Treiber, ein kleines Programm, das der Core ins SRAM schreibt. Inject SxSI driver
in Disk / buttons schreibt ihn einmal. Die SxSI-boot-Auswahlen von [Disk change / SxSI boot](#9-disk-change--sxsi-boot)
schreiben ihn bei jedem Start des Cores. Der Treiber bleibt im SRAM und kommt bei Quit mit dem übrigen SRAM in
`sram.sav`.

SxSI-Festplatten sind auf einem Pocket noch nicht getestet worden.

## Spielstände

| Spielstand | Wohin er geht |
|---|---|
| Alles, was ein Programm auf eine Diskette schreibt | Direkt ins Image dieser Disk auf der SD-Karte |
| Alles, was ein Programm auf eine Festplatte schreibt | Direkt ins `.hdf`- oder `.hds`-Image |
| Das batteriegepufferte SRAM des X68000: seine Einstellungen, etwa die Speichergröße und HD_MAX, und der SxSI-Treiber | `Saves/x68000/common/sram.sav` |

Der Pocket lädt `sram.sav`, bevor der Core startet, und schreibt es zurück, wenn du Quit wählst. Änderungen am SRAM seit
dem Start des Cores gehen verloren, wenn du den Pocket ohne Quit ausschaltest. Der Core hat keinen Ruhezustand und keine
Save States.

Im Menü gibt es kein Load SRAM und kein Save SRAM: Das SRAM wird von selbst geladen und gespeichert. Eine `.ram`-SRAM-Datei
vom MiSTer-X68000-Core hat dasselbe Byte-Layout und lässt sich daher in `sram.sav` umbenennen; das ist mit einer auf
MiSTer erzeugten Datei noch nicht ausprobiert worden.

## Geschwindigkeit

### CPU / video frequency

Der 68000 des X68000 läuft mit 10 MHz. Turbo, original lässt ihn mit etwa 20 MHz laufen. Ein schnellerer Prozessor schafft
pro Bild mehr Arbeit, deshalb wird ein Spiel, das in vollen Szenen langsamer wird, weniger langsam. Das Bildtiming bleibt
bei beiden Auswahlen das des X68000.

### Floppy speed

| Einstellung | `.xdf`, `.dim`, `.hdm` | `.d88` |
|---|---|---|
| Real | Kopfbewegung und Datenrate des echten Laufwerks | Rotation des echten Laufwerks, 360 U/min |
| XDF/DIM turbo | Schnell | Rotation des echten Laufwerks |
| D88 turbo | Kopfbewegung und Datenrate des echten Laufwerks | Doppelte echte Geschwindigkeit |
| Turbo drives, der Standardwert | Schnell | Doppelte echte Geschwindigkeit |

Schnell heißt: gar keine Wartezeiten, die Daten kommen, sobald das Programm sie verlangt. Bei Real wartet ein
`.xdf`- oder `.dim`-Image trotzdem nicht darauf, dass sich die Disk dreht, was ein echtes Laufwerk tut.

Der Unterschied zeigt sich am meisten bei `.d88`-Images. Akumajou Dracula von `.d88`-Images braucht beim Standardwert
etwa 30 bis 40 Sekunden zum Start, bei Real deutlich länger.

Die Festplatten haben keine Geschwindigkeitseinstellung.

## Dinge, die ein Spiel tut und die wie Fehler aussehen

Ein Spiel, das bei Real-Geschwindigkeit von einem `.d88`-Image lädt, spielt lange Zeit seine Musik über einem schwarzen
Bildschirm, bevor das Spiel erscheint. Es lädt noch. Turbo drives verkürzt die Wartezeit.

Akumajou Dracula spielt Musik auf einem schwarzen Bildschirm, wenn nur seine erste Disk eingelegt ist. Es braucht von
Anfang an Disk 2 in FDD1. Aus der Spieleliste ist das schon so.

Parodius Da! startet nicht mit einer Joystick-Taste. Es startet mit F1, das die Start-Taste sendet.

After Burner nimmt keinen digitalen Joystick an. Benutze das Pad als Maus oder einen CyberStick.

Street Fighter II' Champion Edition und A-Jax verlangen ihre dritte Disk in Laufwerk 0. Lade sie bei Disk change auf
Manual in FDD0.

Direkt nach Reset bleibt Laufwerk 1 etwa eine Sekunde lang leer, während der Core die zweite Disk zurücklegt. Ein Spiel,
das Laufwerk 1 sofort liest, meldet eventuell, das Laufwerk sei nicht bereit, und liest es beim nächsten Versuch.

Der X68000 startet neu, wenn du ein SASI-Festplattenimage lädst. Der Neustart ist der Weg, auf dem er die neue Festplatte
sieht.

Bei Video mode auf Native, original Hz zeigen Chase H.Q. und Heavy Nova nach ihrem Titeltext einen schwarzen Bildschirm.
Ihre Bildschirmmodi sind schneller als der Bildschirm des Pocket. Native, der Standard, zeigt sie.

## Wenn etwas schiefgeht

| Was du siehst | Was du prüfen solltest |
|---|---|
| Das Spiel steht nicht in der Liste | Der Ordner des Spiels liegt in `Assets/x68000/common/`, und `make_instances.py` wurde danach ausgeführt |
| Der Pocket meldet, dass eine Datei fehlt | `boot.rom` liegt mit diesem Namen in `Assets/x68000/common/` |
| Das Spiel bootet die falsche Disk | Die Boot-Disk steht in der Namensreihenfolge zuerst. Benenne die Dateien so um, dass Disk 1 zuerst einsortiert wird, und führe `make_instances.py` erneut aus |
| Der Core startete ohne Spiel, in FDD0 steckt eine Disk, und nichts geschieht | Wähle Reset |
| Das Spiel wartet auf eine Disk, die nie kommt | Disk change steht auf Auto, und das Spiel wurde aus der Liste gestartet. Bei einem Spiel mit mehr als sieben Disks müssen die zusätzlichen Disks von Hand geladen werden. Bei Manual lade die Disk, die das Spiel verlangt, in das Laufwerk, das es liest |
| Ein schnelles Spiel zeigt einen schwarzen Bildschirm | Video mode steht auf Native |
| Die Festplatte hat keinen Laufwerksbuchstaben | HD_MAX ist mit `SWITCH.X` gesetzt, und der Core wurde nach dem Setzen mit Quit verlassen |
| Eine im SRAM gespeicherte Einstellung ist weg | Der Core wurde ohne Quit verlassen. Siehe [Spielstände](#spielstände) |
| Ein D88-Spiel braucht sehr lange zum Start | Floppy speed steht auf Turbo drives oder D88 turbo |
| Detana!! TwinBee lässt einen Teil seines Lade-Logos unten rechts auf dem Bildschirm stehen | Ein bekannter Fehler des Cores, noch nicht behoben |

Für alles andere eröffne ein Issue unter [github.com/uniplexed/milliex68000](https://github.com/uniplexed/milliex68000/issues)
und nenne Version, Spiel, Disk-Dateien und Einstellungen.
