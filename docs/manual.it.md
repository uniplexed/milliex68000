# Manuale utente di MillieX68000

[English](manual.md) | [Español](manual.es.md) | [Français](manual.fr.md) | [Deutsch](manual.de.md) | [Italiano](manual.it.md) | [日本語](manual.ja.md)

Per MillieX68000 0.5.0 su Analogue Pocket.

MillieX68000 è un core FPGA per Analogue Pocket che fa girare il computer domestico Sharp X68000. È portato dall'RTL
dell'X68000 del progetto MiSTer, l'X68000 FPGA di Puu-san, che ricrea nell'FPGA i chip del computer. Legge immagini di
floppy disk e di dischi rigidi SASI e SxSI, e tiene sulla scheda SD la SRAM con batteria del computer. È un core
openFPGA. Non include ROM, sistema operativo né immagini di dischi: li procuri tu.

I nomi delle impostazioni compaiono qui in inglese, così come li mostra il Pocket.

## Indice

1. [Cosa ti serve](#cosa-ti-serve)
2. [Avviare un gioco](#avviare-un-gioco)
3. [Comandi](#comandi)
4. [Il menu](#il-menu)
5. [Dischi floppy](#dischi-floppy)
6. [Dischi rigidi](#dischi-rigidi)
7. [Salvataggi](#salvataggi)
8. [Velocità](#velocità)
9. [Cose che un gioco fa e sembrano difetti](#cose-che-un-gioco-fa-e-sembrano-difetti)
10. [Quando qualcosa va storto](#quando-qualcosa-va-storto)

## Cosa ti serve

Scarica `uniplexed.MillieX68000_0.5.0.zip` da [Releases](https://github.com/uniplexed/milliex68000/releases) e
decomprimilo nella radice della scheda SD, unendo le cartelle. Il core va in `Cores/uniplexed.MillieX68000/`. Poi aggiungi
i tuoi file in `Assets/x68000/common/`:

| File | Cos'è |
|---|---|
| `boot.rom` | L'IPL e la ROM dei caratteri dell'X68000 in un unico file di 1.048.576 byte. È lo stesso `boot.rom` che usa il core X68000 per MiSTer. Il core lo carica dal nome |
| Una cartella per gioco | Le immagini dei floppy del gioco: `.xdf`, `.dim`, `.hdm` o `.d88` |

La scheda diventa così:

    Assets/x68000/common/
        boot.rom
        Akumajou Dracula/
            Disk 1.xdf
            Disk 2.xdf
        Gradius/
            Gradius.dim

Le immagini dei dischi rigidi possono stare nello stesso posto. Vedi [Dischi rigidi](#dischi-rigidi).

## Avviare un gioco

### Dall'elenco dei giochi

Il Pocket elenca un gioco solo se ne ha un file di istanza: un piccolo file JSON che indica la cartella del gioco e i suoi
dischi. `make_instances.py` ne scrive uno per ogni cartella di gioco. Si trova in un file a parte con ogni
[release](https://github.com/uniplexed/milliex68000/releases), non dentro lo zip del core, e richiede Python 3. Con la
scheda in un computer, esegui:

    python make_instances.py <card root>

I file vanno in `Assets/x68000/uniplexed.MillieX68000/`,
uno per cartella di gioco, e lo script dice quanti ne ha scritti. Per ogni gioco:

- i dischi sono presi in ordine di nome, quindi chiamali in modo che il disco 1 venga per primo;
- il disco di avvio, quello con `HUMAN.SYS`, passa in testa quando il primo disco in ordine di nome non è un disco di
  avvio e ce n'è esattamente un altro che lo è. Questo controllo non guarda dentro le immagini `.d88`, che restano in ordine
  di nome;
- nell'insieme entrano fino a sette dischi. Il primo va nel drive 0 (FDD0), il secondo nel drive 1 (FDD1), gli altri
  aspettano il [cambio disco automatico](#il-cambio-disco-automatico). Per un gioco con più di sette dischi lo script
  stampa un avviso: carica i dischi in più dal menu.

Esegui di nuovo lo script dopo aver aggiunto dei giochi. Riscrive i file che sono cambiati e non ne cancella mai uno,
quindi il JSON di un gioco che togli dalla scheda va rimosso a mano.

Sul Pocket apri openFPGA, poi Computer, poi X68000, e scegli un gioco. Il core carica `boot.rom` e i dischi del gioco, e
l'X68000 si avvia dal drive 0.

### Senza un gioco

Puoi anche avviare il core senza scegliere un gioco: in openFPGA, Computer, X68000, l'elenco ha una voce per il core
stesso accanto ai giochi. L'X68000 si avvia e il suo IPL chiede un disco. Apri il menu del Pocket, vai in Core Settings e
carica un'immagine di disco in FDD0, e il secondo disco in FDD1 se il gioco ne ha uno. Se l'X68000 non si avvia dal disco
da solo, scegli Reset.

Un gioco avviato così non ha un insieme di dischi, quindi non c'è il cambio disco automatico: i dischi li cambi a mano dal
menu quando il gioco li chiede.

### Uscire

Apri il menu del Pocket e scegli Quit. In quel momento il Pocket scrive la SRAM sulla scheda SD, quindi esci con Quit
invece di spegnere il Pocket a metà partita. Vedi [Salvataggi](#salvataggi).

## Comandi

| Pocket | X68000 |
|---|---|
| Croce direzionale | Joystick |
| A, B | Pulsanti 1 e 2 |
| X, Y, L, R | Pulsanti da 3 a 6, per i tipi di pad che li hanno |
| Start | RUN. Anche il tasto F1 (F2 per il giocatore 2) |
| Select | Mostra o nasconde la tastiera su schermo |

Alcuni giochi, tra cui Parodius Da!, partono con F1 invece che con un pulsante del joystick, quindi Start invia anche
quello. Start invia F1 solo mentre la tastiera su schermo è nascosta e il mouse con il pad è spento.

Un secondo controller, tramite il Dock, è il giocatore 2. [Joystick swap](#7-joystick-swap) scambia i due giocatori.

### La tastiera su schermo

Select mostra la tastiera dell'X68000 sopra l'immagine. Finché è visibile, il pad non arriva al gioco come joystick.

- La croce direzionale si sposta tra i tasti.
- A preme il tasto sotto il cursore e lo tiene premuto finché tieni premuto A. SHIFT, CTRL e gli altri tasti modificatori
  restano premuti fino al rilascio del tasto successivo, quindi premi prima il modificatore e poi il tasto.
- B o Select nasconde la tastiera.
- Start accende o spegne il mouse con il pad.

La tastiera ha i tasti OPT.1 e OPT.2 dell'X68000, che alcuni giochi usano.

### Il pad come mouse

Alcuni giochi richiedono un mouse: SimCity, e After Burner, che non accetta un joystick digitale. Per usare il pad come
mouse:

1. Premi Select per mostrare la tastiera.
2. Premi Start. La scritta MOUSE compare in alto a sinistra per circa due secondi.
3. Premi Select per nascondere la tastiera.

Ora la croce direzionale muove il mouse, A o L è il pulsante sinistro e B o R è il pulsante destro. Con il mouse con il pad
attivo, il pad non è un joystick. Ripeti gli stessi tre passi per tornare indietro: compare la scritta JOYSTICK.

### Tastiera e mouse tramite il Dock

Con il Pocket nel Dock, una tastiera USB e un mouse USB funzionano come quelli dell'X68000. [Keyboard
layout](#4-keyboard-layout) stabilisce come si associano i tasti. La tastiera, il mouse e un secondo pad tramite il Dock non sono ancora stati provati su un Pocket.

## Il menu

Con un gioco in corso, apri il menu del Pocket e vai in Core Settings. Core Settings ha le voci per caricare un file in
FDD0, FDD1, SASI HD e SxSI HD, e poi le voci del core, nell'ordine qui sotto.

Il Pocket ricorda ogni voce per la volta successiva, tranne Disk / buttons, che è un elenco di azioni. Per tornare ai
valori predefiniti, usa Reset all to default del Pocket.

### 1. Reset

Riavvia l'X68000, come fa il suo pulsante di reset. Con un gioco dell'elenco, i primi due dischi del gioco tornano nei
drive, quindi il gioco si avvia di nuovo dal disco 1.

### 2. Disk / buttons

Un elenco di azioni. Ne scegli una e si esegue una volta; poi la voce mostra di nuovo (choose).

- NMI. Preme l'interruttore NMI (interrupt) dell'X68000.
- Power button. Preme l'interruttore di accensione dell'X68000. Cosa succede dopo dipende dal programma in esecuzione.
- Eject FDD0, Eject FDD1. Toglie il disco da quel drive. Il cambio disco automatico non riempie un drive che hai svuotato
  in questo modo.
- Save FDD0 changes, Save FDD1 changes. Vengono dal core MiSTer e qui non fanno nulla: il core scrive da solo ogni
  modifica nell'immagine sulla scheda SD. Vedi [Salvataggi](#salvataggi).
- Inject SxSI driver. Scrive nella SRAM il driver del disco rigido SxSI. Vedi [Dischi rigidi](#dischi-rigidi).

### 3. CPU / video frequency

Normal, original, il valore predefinito, fa girare il 68000 a 10 MHz come l'originale. Turbo, original lo fa girare a circa
20 MHz. Entrambi mantengono la temporizzazione video propria dell'X68000. Vedi [Velocità](#velocità).

### 4. Keyboard layout

Come i tasti di una tastiera USB tramite il Dock si associano alla tastiera dell'X68000: MiSTer (il valore predefinito),
JP Func., JP Pos., US Std o US Alt. Sono i layout del core X68000 per MiSTer, descritti nella sua scheda dei layout di
tastiera.

### 5. Joy1 type

Il tipo di controller che l'X68000 vede sulla porta joystick 1:

| Tipo | Cos'è |
|---|---|
| 2 Button | Il joystick standard dell'X68000, il valore predefinito |
| 2 Turbo | Lo stesso, con pulsanti in più che ripetono i pulsanti 1 e 2 a frequenze più alte |
| MegaDrive 3 | Un pad Mega Drive a 3 pulsanti |
| Magical 6 | Il pad a 6 pulsanti fornito con Garou Densetsu 2 |
| Capcom 6 | Il pad a 6 pulsanti di Capcom, venduto con alcuni giochi di Street Fighter II |
| Double-DPad | Due croci direzionali, per giochi come Crazy Climber |
| CyberStick | Il controller analogico CyberStick (XE-1AP) |

Con 2 Turbo, X e R premono il pulsante 1 a ripetizione, circa 7,5 e 15 volte al secondo a 60 Hz, e Y e L fanno lo
stesso per il pulsante 2. Il CyberStick legge lo stick analogico sinistro del primo
controller, quindi serve un controller con stick collegato al Dock; il Pocket da solo non ne ha.

Molti giochi richiedono di impostare il tipo di controller anche nel loro menu di configurazione.

### 6. Joy2 type

Lo stesso per la porta joystick 2. Il valore predefinito è 2 Button.

### 7. Joystick swap

Yes scambia i giocatori 1 e 2, insieme ai loro tipi. No è il valore predefinito.

### 8. Floppy speed

Quanto veloci lavorano i drive dei floppy: Real, XDF/DIM turbo, D88 turbo o Turbo drives. Turbo drives è il valore
predefinito. Vedi [Velocità](#velocità).

### 9. Disk change / SxSI boot

Due impostazioni in un solo elenco:

| Impostazione | Disk change | Driver SxSI all'avvio |
|---|---|---|
| Auto, il valore predefinito | Automatico | No |
| Auto, SxSI boot | Automatico | Sì |
| Manual | A mano | No |
| Manual, SxSI boot | A mano | Sì |

Il cambio disco è descritto in [Dischi floppy](#dischi-floppy), il driver SxSI in [Dischi rigidi](#dischi-rigidi).

### 10. Video mode

Native, il valore predefinito, mostra ogni modo schermo dell'X68000. Un modo con più fotogrammi al secondo di quanti ne
accetti lo schermo del Pocket (oltre circa 62) viene rallentato a circa 62 fotogrammi al secondo perché si veda. Chase
H.Q. e Heavy Nova usano modi di questo tipo.

Native, original Hz mantiene in ogni modo la frequenza propria dell'X68000. Il Pocket mostra allora uno schermo nero per
quei modi veloci. I modi fino a 62 fotogrammi al secondo hanno lo stesso aspetto e la stessa velocità con entrambe le
impostazioni.

Per ingrandire l'immagine, usa i Display Modes del Pocket.

### 11. Visible memory

Auto, il valore predefinito, oppure da 1MB a 12MB. L'X68000 legge la dimensione della sua memoria principale da
un'impostazione conservata nella SRAM, che il programma SWITCH.X modifica. Auto lascia decidere a quell'impostazione. Ogni
altro valore fa vedere all'X68000 quella dimensione, senza modificare la SRAM.

## Dischi floppy

Il core ha due drive per floppy, FDD0 e FDD1. Legge e scrive queste immagini, fino a 2 MB ciascuna:

| Estensione | Cos'è |
|---|---|
| `.xdf` | Una copia semplice di un disco 2HD |
| `.hdm` | La stessa cosa, con un altro nome |
| `.dim` | Un disco 2HD con una piccola intestazione |
| `.d88` | Un'immagine di disco con la disposizione di tracce e settori scritta per esteso |

L'insieme di un gioco può mescolare immagini `.xdf` e `.dim`.

### I sette slot per i dischi

Un gioco dell'elenco porta fino a sette dischi. I primi due partono in FDD0 e FDD1. Gli altri sono tenuti pronti per il
cambio disco automatico. Non compaiono in Core Settings, che carica solo in FDD0 e FDD1.

### Il cambio disco automatico

Con Disk change su Auto, il core cambia i dischi come faresti tu. Quando il gioco espelle un disco e aspetta con il drive
vuoto, il core inserisce il disco successivo dell'insieme del gioco: il primo disco, girando intorno all'insieme a partire
dall'ultimo inserito, che non sia in nessuno dei due drive. Aspetta che il motore del drive sia fermo da un secondo, oppure
che il drive sia vuoto da cinque secondi. Davanti a una richiesta di disco, il disco successivo di solito entra entro circa
tre secondi.

Il core non cambia un disco mentre il menu del Pocket è aperto né mentre il gioco legge o scrive.

Un gioco di due dischi non ha nulla da cambiare: entrambi sono nei drive fin dall'inizio. Street Fighter II' Champion
Edition e A-Jax, con tre o quattro dischi, arrivano ai loro combattimenti e livelli con tutti i cambi fatti dal core.

### Cambiare i dischi a mano

Puoi caricare qualsiasi disco in FDD0 o FDD1 da Core Settings in qualsiasi momento, con Disk change su Auto o su Manual. Il
drive prende il disco che carichi. Su Auto, il cambio automatico prosegue poi da lì con il resto dell'insieme.

Su Manual il core non cambia mai un disco: il gioco aspetta alla sua richiesta finché non carichi il disco che chiede.
Caricalo nel drive che il gioco legge. Alcuni giochi prendono un disco successivo nel drive 0, non nel drive 1: Street
Fighter II' Champion Edition e A-Jax leggono il terzo disco da FDD0.

### Le scritture vanno sulla scheda

Quando un programma scrive su un floppy, il core riscrive i settori modificati nel file immagine sulla scheda SD, un
attimo dopo la scrittura. Non c'è un passo di salvataggio separato. Conserva una copia delle immagini originali di un gioco
se vuoi poter ricominciare da quelle.

Aspetta qualche secondo dopo che un gioco ha salvato prima di caricare un altro disco nello stesso drive. Un settore che
aspetta ancora di essere scritto quando cambi il disco va perso per il vecchio disco. Il disco nuovo non viene mai scritto
per errore.

## Dischi rigidi

Il core accetta un disco rigido SASI, come immagine `.hdf`, e un disco rigido SxSI, come immagine `.hds`. Caricali da Core
Settings con SASI HD e SxSI HD. Un'immagine vuota va formattata da Human68k con `FORMAT.X` prima dell'uso.

### SASI

Caricare un'immagine SASI riavvia l'X68000. Human68k usa il disco SASI solo se la SRAM dice quanti ce ne sono: esegui
`SWITCH.X` e imposta HD_MAX al numero di dischi SASI, qui 1. L'impostazione è conservata nella SRAM, che il Pocket salva
con Quit. Dopo il prossimo avvio il disco compare come un drive, senza altri passi.

Human68k 3.02 su un disco SASI è stato provato su un Pocket: formattato, file copiati e ancora presenti dopo un riavvio.

Carica un'immagine di disco rigido e un floppy a distanza di almeno un secondo. Due caricamenti più ravvicinati possono
dare al floppy la dimensione sbagliata.

### SxSI

Un disco SxSI richiede il driver SxSI, un piccolo programma che il core scrive nella SRAM. Inject SxSI driver, in Disk /
buttons, lo scrive una volta. Le scelte SxSI boot di [Disk change / SxSI boot](#9-disk-change--sxsi-boot) lo scrivono a
ogni avvio del core. Il driver resta nella SRAM e va in `sram.sav` con Quit insieme al resto della SRAM.

I dischi rigidi SxSI non sono ancora stati provati su un Pocket.

## Salvataggi

| Salvataggio | Dove va |
|---|---|
| Tutto ciò che un programma scrive su un floppy | Direttamente nell'immagine di quel disco sulla scheda SD |
| Tutto ciò che un programma scrive su un disco rigido | Direttamente nell'immagine `.hdf` o `.hds` |
| La SRAM con batteria dell'X68000: le sue impostazioni, come la dimensione della memoria e HD_MAX, e il driver SxSI | `Saves/x68000/common/sram.sav` |

Il Pocket carica `sram.sav` prima dell'avvio del core e lo riscrive quando scegli Quit. Le modifiche alla SRAM fatte dopo
l'avvio del core vanno perse se spegni il Pocket senza Quit. Il core non ha la modalità di sospensione né gli stati di
salvataggio.

Nel menu non ci sono Load SRAM né Save SRAM: la SRAM viene caricata e salvata da sola. Un file SRAM `.ram` del core
X68000 per MiSTer ha la stessa disposizione dei byte, quindi può essere rinominato `sram.sav`; non è stato provato con un
file creato su MiSTer.

## Velocità

### CPU / video frequency

Il 68000 dell'X68000 gira a 10 MHz. Turbo, original lo fa girare a circa 20 MHz. Un processore più veloce svolge più
lavoro in ogni fotogramma, quindi un gioco che rallenta nelle scene affollate rallenta meno. La temporizzazione video resta
quella propria dell'X68000 con entrambe le scelte.

### Floppy speed

| Impostazione | `.xdf`, `.dim`, `.hdm` | `.d88` |
|---|---|---|
| Real | Gli spostamenti della testina e la velocità dei dati del drive reale | La rotazione del drive reale, 360 giri al minuto |
| XDF/DIM turbo | Veloce | La rotazione del drive reale |
| D88 turbo | Gli spostamenti della testina e la velocità dei dati del drive reale | Il doppio della velocità reale |
| Turbo drives, il valore predefinito | Veloce | Il doppio della velocità reale |

Veloce significa nessuna attesa: i dati arrivano non appena il programma li chiede. Con Real un'immagine `.xdf` o `.dim`
non aspetta comunque che il disco giri, cosa che un drive reale fa.

La differenza si nota di più con le immagini `.d88`. Akumajou Dracula da immagini `.d88` impiega circa 30-40 secondi per
avviarsi con il valore predefinito, e chiaramente di più con Real.

I dischi rigidi non hanno un'impostazione di velocità.

## Cose che un gioco fa e sembrano difetti

Un gioco che si carica da un'immagine `.d88` a velocità Real suona la sua musica su uno schermo nero per molto tempo prima
che compaia il gioco. Sta ancora caricando. Turbo drives accorcia l'attesa.

Akumajou Dracula suona musica su uno schermo nero se c'è solo il primo disco. Gli serve il disco 2 in FDD1 fin
dall'inizio. Dall'elenco dei giochi è già così.

Parodius Da! non parte con un pulsante del joystick. Parte con F1, che il pulsante Start invia.

After Burner non accetta un joystick digitale. Usa il pad come mouse, oppure un CyberStick.

Street Fighter II' Champion Edition e A-Jax chiedono il terzo disco nel drive 0. Con Disk change su Manual, caricalo in
FDD0.

Subito dopo Reset, il drive 1 resta vuoto per circa un secondo mentre il core rimette il secondo disco. Un gioco che legge
il drive 1 subito può dire che il drive non è pronto, poi leggerlo al tentativo successivo.

L'X68000 si riavvia quando carichi un'immagine di disco rigido SASI. Il riavvio è il modo in cui vede il nuovo disco.

Con Video mode su Native, original Hz, Chase H.Q. e Heavy Nova mostrano uno schermo nero dopo il testo del titolo. I loro
modi schermo sono più veloci dello schermo del Pocket. Native, il valore predefinito, li mostra.

## Quando qualcosa va storto

| Cosa vedi | Cosa controllare |
|---|---|
| Il gioco non è nell'elenco | La cartella del gioco è dentro `Assets/x68000/common/`, e `make_instances.py` è stato eseguito dopo averla messa lì |
| Il Pocket dice che manca un file | `boot.rom` è in `Assets/x68000/common/`, con quel nome |
| Il gioco avvia il disco sbagliato | Il disco di avvio viene per primo in ordine di nome. Rinomina i file in modo che il disco 1 venga per primo, ed esegui di nuovo `make_instances.py` |
| Il core è partito senza un gioco, c'è un disco in FDD0 e non succede nulla | Scegli Reset |
| Il gioco aspetta un disco che non arriva mai | Disk change è su Auto e il gioco è stato avviato dall'elenco. Un gioco di più di sette dischi richiede che i dischi in più siano caricati a mano. Su Manual, carica il disco che il gioco chiede nel drive che legge |
| Un gioco veloce mostra uno schermo nero | Video mode è su Native |
| Il disco rigido non ha una lettera di unità | HD_MAX è impostato con `SWITCH.X`, e dopo averlo impostato il core è stato lasciato con Quit |
| Un'impostazione conservata nella SRAM è sparita | Il core è stato lasciato senza Quit. Vedi [Salvataggi](#salvataggi) |
| Un gioco D88 impiega moltissimo ad avviarsi | Floppy speed è su Turbo drives o D88 turbo |
| Detana!! TwinBee lascia parte del suo logo di caricamento in basso a destra sullo schermo | Un difetto noto del core, non ancora corretto |

Per qualunque altra cosa, apri una segnalazione su [github.com/uniplexed/milliex68000](https://github.com/uniplexed/milliex68000/issues)
e indica versione, gioco, file dei dischi e impostazioni.
