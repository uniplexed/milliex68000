# Manuel d'utilisation de MillieX68000

[English](manual.md) | [Español](manual.es.md) | [Français](manual.fr.md) | [Deutsch](manual.de.md) | [Italiano](manual.it.md) | [日本語](manual.ja.md)

Pour MillieX68000 0.5.1 sur l'Analogue Pocket.

Les noms des réglages apparaissent ici en anglais, tels que la Pocket les affiche.

MillieX68000 est un core FPGA pour l'Analogue Pocket qui fait tourner l'ordinateur personnel Sharp X68000. Il est porté
depuis le RTL X68000 du projet MiSTer, le FPGA X68000 de Puu-san, qui recrée dans le FPGA les puces de l'ordinateur. Il
lit les images de disquette et les images de disque dur SASI et SxSI, et conserve sur la carte SD la SRAM sur batterie
de l'ordinateur. C'est un core openFPGA. Il ne contient ni ROM, ni système d'exploitation, ni image de disque : c'est à
vous de les fournir.

## Sommaire

1. [Ce dont vous avez besoin](#ce-dont-vous-avez-besoin)
2. [Lancer un jeu](#lancer-un-jeu)
3. [Commandes](#commandes)
4. [Le menu](#le-menu)
5. [Disquettes](#disquettes)
6. [Disques durs](#disques-durs)
7. [Sauvegardes](#sauvegardes)
8. [Vitesse](#vitesse)
9. [Ce que fait un jeu et qui ressemble à des défauts](#ce-que-fait-un-jeu-et-qui-ressemble-à-des-défauts)
10. [En cas de problème](#en-cas-de-problème)

## Ce dont vous avez besoin

Téléchargez `uniplexed.MillieX68000_0.5.1.zip` depuis [Releases](https://github.com/uniplexed/milliex68000/releases) et
décompressez-le à la racine de la carte SD, en fusionnant les dossiers. Le core se place dans
`Cores/uniplexed.MillieX68000/`. Ajoutez ensuite vos propres fichiers dans `Assets/x68000/common/` :

| Fichier | Rôle |
|---|---|
| `boot.rom` | L'IPL et la ROM de caractères du X68000 en un seul fichier de 1 048 576 octets. C'est le même `boot.rom` que celui du core X68000 de MiSTer. Le core le charge par son nom |
| Un dossier par jeu | Les images de disquette du jeu : `.xdf`, `.dim`, `.hdm` ou `.d88` |

La carte ressemble alors à ceci :

    Assets/x68000/common/
        boot.rom
        Akumajou Dracula/
            Disk 1.xdf
            Disk 2.xdf
        Gradius/
            Gradius.dim

Les images de disque dur peuvent aller au même endroit. Voir [Disques durs](#disques-durs).

## Lancer un jeu

### Depuis la liste des jeux

La Pocket ne liste un jeu que s'il a un fichier d'instance : un petit fichier JSON qui nomme le dossier du jeu et ses
disques. Deux outils en écrivent un pour chaque dossier de jeu, selon les mêmes règles.

Avec pupdate ou Pocket Sync, ajoutez le plugin MillieX68000 Games,
`https://github.com/uniplexed/milliex68000-games-plugin`, et lancez-le avec la carte sélectionnée. Il ne pose aucune
question : « Update All » de pupdate le lance donc aussi. L'entrée d'un jeu dont les disques ne sont plus là passe dans
`uniplexed-MillieX68000-hidden/`, à la racine de la carte, et revient quand les disques reviennent.

Sans ces applications, lancez `make_instances.py`. Il est fourni comme fichier séparé avec chaque
[release](https://github.com/uniplexed/milliex68000/releases), et non dans le zip du core, et il demande Python 3 (sous
Windows, la commande peut être `py`). La carte étant dans un ordinateur :

    python make_instances.py <card root>

Le script ne supprime jamais une entrée : le JSON d'un jeu que vous retirez de la carte doit donc être supprimé à la
main.

Les fichiers vont dans `Assets/x68000/uniplexed.MillieX68000/`, un par dossier de jeu. Pour chaque jeu :

- les disques sont pris dans l'ordre des noms : nommez-les donc de sorte que le disque 1 vienne en premier ;
- quand le premier disque par nom n'est pas un disque de démarrage, un disque qui l'est est placé en tête. Un disque de
  démarrage a un secteur de démarrage et contient `HUMAN.SYS`. S'il y en a plusieurs, c'est celui dont le nom contient
  « system » qui est pris, sinon le premier par nom. Cette vérification ne regarde pas à l'intérieur des images
  `.d88`, qui gardent l'ordre des noms ;
- jusqu'à sept disques entrent dans le jeu. Le premier va dans le lecteur 0 (FDD0), le deuxième dans le lecteur 1
  (FDD1), et les autres attendent le [changement de disque automatique](#le-changement-de-disque-automatique). Pour un
  jeu de plus de sept disques, le plugin et le script affichent un avertissement : chargez les disques en trop depuis le menu.

Relancez le plugin ou le script après avoir ajouté des jeux.

Sur la Pocket, ouvrez openFPGA, puis Computer, puis X68000, et choisissez un jeu. Le core charge `boot.rom` et les
disques du jeu, et le X68000 démarre depuis le lecteur 0.

### Sans jeu

Vous pouvez aussi lancer le core sans choisir de jeu : dans openFPGA, Computer, X68000, la liste a une entrée pour le
core lui-même à côté des jeux. Le X68000 démarre et son IPL demande un disque. Ouvrez le menu de la Pocket, allez dans
Core Settings et chargez une image de disque dans FDD0, puis le deuxième disque dans FDD1 si le jeu en a un. Si le
X68000 ne démarre pas tout seul depuis le disque, choisissez Reset.

Un jeu lancé ainsi n'a pas de jeu de disques, donc pas de changement de disque automatique : vous changez de disque à la
main depuis le menu quand le jeu le demande.

### Quitter

Ouvrez le menu de la Pocket et choisissez Quit. C'est à ce moment que la Pocket écrit la SRAM sur la carte SD : quittez
donc avec Quit plutôt que d'éteindre la Pocket en pleine partie. Voir [Sauvegardes](#sauvegardes).

## Commandes

| Pocket | X68000 |
|---|---|
| Croix directionnelle | Joystick |
| A, B | Boutons 1 et 2 |
| X, Y, L, R | Boutons 3 à 6, pour les types de manette qui en ont. Avec [Turbo](#turbo) activé, L ou R est la touche turbo |
| Start | RUN. Aussi la touche F1 (F2 pour le joueur 2) |
| Select | Affiche ou masque le clavier à l'écran |

Certains jeux, Parodius Da! entre autres, démarrent avec F1 plutôt qu'avec un bouton du joystick : Start l'envoie donc
aussi. Start n'envoie F1 que lorsque le clavier à l'écran est masqué et que la souris à la manette est désactivée.

Le menu Controls de la Pocket permet de changer le rôle de ses boutons.

Une seconde manette, branchée au Dock, est le joueur 2. [Keyboard / pad swap](#keyboard-pad-swap) peut échanger les deux joueurs.

### Le clavier à l'écran

Select affiche le clavier du X68000 par-dessus l'image. Tant qu'il est affiché, la manette n'arrive plus au jeu comme un
joystick.

- La croix directionnelle déplace le curseur entre les touches.
- A appuie sur la touche sous le curseur et la maintient tant que vous maintenez A. SHIFT, CTRL et les autres touches
  de modification restent enfoncées jusqu'à ce que la touche suivante soit relâchée : appuyez donc d'abord sur la touche
  de modification, puis sur la touche.
- B ou Select masque le clavier.
- Start active ou désactive la souris à la manette.

Le clavier a les touches OPT.1 et OPT.2 du X68000, que certains jeux utilisent.

### La manette comme souris

Certains jeux demandent une souris : SimCity, et After Burner, qui n'accepte aucun joystick numérique. Pour utiliser la
manette comme souris :

1. Appuyez sur Select pour afficher le clavier.
2. Appuyez sur Start. Le mot MOUSE s'affiche en haut à gauche pendant environ deux secondes.
3. Appuyez sur Select pour masquer le clavier.

La croix directionnelle déplace alors la souris, A ou L est le bouton gauche et B ou R le bouton droit. La manette n'est
plus un joystick tant que la souris à la manette est activée. Refaites les mêmes trois étapes pour revenir en arrière :
le mot JOYSTICK s'affiche.

### Clavier et souris par le Dock

Avec la Pocket dans le Dock, un clavier USB et une souris USB fonctionnent comme ceux du X68000. [Keyboard / pad
swap](#keyboard-pad-swap) règle la correspondance des touches. Le clavier, la souris et une seconde manette par le Dock n'ont pas encore été essayés sur une Pocket.

## Le menu

Avec un jeu en cours, ouvrez le menu de la Pocket et allez dans Core Settings. Core Settings contient des entrées pour
charger un fichier dans FDD0, FDD1, SASI HD et SxSI HD, puis les éléments du core, en quatre groupes, numérotés comme
sur l'image. Sur la Pocket, ils forment une simple liste, sans les noms de groupes.

![Le menu du core, avec la valeur par défaut de chaque élément](img/menu.svg)

La Pocket mémorise chaque élément pour la fois suivante, sauf Disk / buttons, qui est une liste d'actions, et Floppy
speed, qui revient à Turbo drives à chaque ouverture du core. Pour revenir aux valeurs par défaut, utilisez le Reset all
to default de la Pocket.

### Système

1. Reset. Redémarre le X68000, comme son bouton de réinitialisation. Avec un jeu de la liste, les deux premiers disques
   du jeu retournent dans les lecteurs : le jeu démarre donc de nouveau depuis le disque 1.

2. Disk / buttons. Une liste d'actions. Choisissez-en une et elle s'exécute une fois ; l'élément affiche ensuite
   (choose) de nouveau.

   - NMI. Appuie sur l'interrupteur NMI (interruption) du X68000.
   - Power button. Appuie sur l'interrupteur d'alimentation du X68000. La suite dépend du programme en cours.
   - Eject FDD0, Eject FDD1. Retire le disque de ce lecteur. Le changement de disque automatique ne remplit pas un
     lecteur que vous avez vidé ainsi.
   - Inject SxSI driver. Écrit le pilote de disque dur SxSI dans la SRAM. Voir [Disques durs](#disques-durs).

3. CPU speed. Original (10 MHz), la valeur par défaut, fait tourner le 68000 à la vitesse de l'original. Turbo (20 MHz)
   le fait tourner deux fois plus vite. Les deux gardent le rythme vidéo propre au X68000. Voir [Vitesse](#vitesse).

4. Visible memory. Auto, la valeur par défaut, ou 1MB à 12MB. Le X68000 lit la taille de sa mémoire principale dans un
   réglage conservé dans la SRAM, que le programme SWITCH.X modifie. Auto s'en remet à ce réglage. Toute autre valeur
   fait voir cette taille au X68000 à la place, sans modifier la SRAM.

### Disques

5. Floppy speed. La vitesse de travail des lecteurs de disquette : Turbo drives, XDF/DIM turbo, D88 turbo ou Real.
   Turbo drives est la valeur par défaut, et le core démarre toujours avec : un autre réglage dure jusqu'à ce que vous
   quittiez le core. Voir [Vitesse](#vitesse).

<a id="disk-change-sxsi-boot"></a>

6. Disk change / SxSI boot. Deux réglages dans une seule liste :

   | Réglage | Changement de disque | Pilote SxSI au démarrage |
   |---|---|---|
   | Auto, la valeur par défaut | Automatique | Non |
   | Auto, SxSI boot | Automatique | Oui |
   | Manual | À la main | Non |
   | Manual, SxSI boot | À la main | Oui |

   Le changement de disque est décrit dans [Disquettes](#disquettes), le pilote SxSI dans [Disques durs](#disques-durs).

### Vidéo

7. Video mode. Arcade fill, la valeur par défaut, affiche tous les modes d'écran du X68000. Dans le mode 384 x 224 des
   adaptations d'arcade comme Street Fighter II' et Final Fight, il n'envoie que l'image du jeu, qui remplit alors
   l'écran. Native envoie toute la surface d'écran dans chaque mode, avec la bordure noire autour de ces jeux. Un mode
   qui a plus d'images par seconde que l'écran de la Pocket n'en accepte (au-dessus d'environ 62) est ralenti à environ
   62 images par seconde pour s'afficher. Chase H.Q. et Heavy Nova utilisent de tels modes.

   Arcade fill, original Hz et Native, original Hz gardent la cadence propre au X68000 dans tous les modes. La Pocket
   affiche alors un écran noir pour ces modes rapides. Les modes à 62 images par seconde ou moins tournent de la même
   façon avec ou sans original Hz.

   Pour agrandir l'image, utilisez les Display Modes de la Pocket.

### Commandes

<a id="pad-types"></a>

8. Joy1 type. Le type de manette que le X68000 voit sur le port joystick 1 :

   | Type | Rôle |
   |---|---|
   | 2 Button | Le joystick standard du X68000, la valeur par défaut |
   | MegaDrive 3 | Une manette Mega Drive à 3 boutons. Y est son bouton C |
   | Magical 6 | La manette à 6 boutons livrée avec Garou Densetsu 2 |
   | Capcom 6 | La manette à 6 boutons de Capcom, vendue avec certains jeux Street Fighter II |
   | Double-DPad | Deux croix directionnelles, pour des jeux comme Crazy Climber. A, B, X et Y sont la seconde croix |
   | CyberStick | La manette analogique CyberStick (XE-1AP) |

   Le CyberStick lit le stick analogique gauche de la première manette : il faut donc une manette du Dock avec des
   sticks, car la Pocket elle-même n'en a pas. Beaucoup de jeux demandent aussi que le type de manette soit réglé dans
   leur propre menu de configuration.

   Street Fighter II' Champion Edition en fait partie. Pour ses six coups, réglez Joy1 type sur Capcom 6. À l'écran
   titre, appuyez sur A, choisissez OPTION et mettez JOY1 MODE sur CPSF, pas sur CPSF-MD. Sur NORMAL, le jeu n'utilise
   que les boutons 1 et 2.

   La plupart des jeux utilisent le joystick standard. En lançant quelque 600 jeux X68000 dans MAME, on a trouvé ceux-ci,
   qui lisent le port autrement. MAME les a fait tourner avec une simple manette à 2 boutons ; le type ci-dessous est la
   manette qu'ils cherchent.

   | Jeu | Joy1 type |
   |---|---|
   | Street Fighter II' Champion Edition | Capcom 6, avec JOY1 MODE sur CPSF (ci-dessus) |
   | Super Street Fighter II | Capcom 6 : il lit le port comme Street Fighter II' |
   | Libble Rabble, Crazy Climber | Double-DPad |
   | F-15 Strike Eagle II, Gunship, Group X, Knight Arms, Super Hang-On, Thunder Blade, Star Luster, Star Cruiser | CyberStick, probablement : ils lisent le port comme le ferait une manette analogique |

9. Joy2 type. La même chose pour le port joystick 2. 2 Button est la valeur par défaut.

<a id="turbo"></a>

10. Turbo. Off, la valeur par défaut, ou une touche turbo, L ou R, avec une cadence de 10, 15 ou 30 pressions par
    seconde. Maintenez la touche et un bouton de tir : le bouton se répète. Relâchez la touche et il redevient un simple
    bouton ; les pressions maintenues et les tirs chargés marchent donc comme avant. La touche seule n'appuie sur rien.

    | Type de manette | Boutons qui se répètent |
    |---|---|
    | 2 Button | A et B |
    | MegaDrive 3 | A, B et Y (son C) |
    | Double-DPad | Start et Select, ses deux boutons. Sur la première manette, Select affiche aussi le clavier à l'écran |
    | Magical 6, Capcom 6, CyberStick | Aucun : L et R sont des boutons de ces manettes |

    La cadence suit les images du jeu : elle est exacte à 60 images par seconde, et un peu plus lente dans les modes 31
    kHz du X68000, qui tournent à environ 55. La manette de chaque joueur a son propre turbo.

<a id="keyboard-pad-swap"></a>

11. Keyboard / pad swap. Deux réglages dans une seule liste. Le premier est la correspondance entre les touches d'un
    clavier USB branché au Dock et le clavier du X68000 : MiSTer (la valeur par défaut), JP Func., JP Pos., US Std ou US
    Alt. Ce sont les dispositions du core X68000 de MiSTer, décrites dans sa fiche de disposition du clavier. Les options
    qui commencent par Swap échangent aussi les joueurs 1 et 2, avec leurs types.

## Disquettes

Le core a deux lecteurs de disquette, FDD0 et FDD1. Il lit et écrit ces images, de 2 Mo au plus chacune :

| Extension | Rôle |
|---|---|
| `.xdf` | Une copie brute d'une disquette 2HD |
| `.hdm` | La même, sous un autre nom |
| `.dim` | Une disquette 2HD avec un petit en-tête |
| `.d88` | Une image de disquette où la disposition des pistes et des secteurs est écrite |

Le jeu de disques d'un jeu peut mélanger des images `.xdf` et `.dim`.

### Les sept emplacements de disque

Un jeu de la liste apporte jusqu'à sept disques. Les deux premiers commencent dans FDD0 et FDD1. Les autres sont gardés
prêts pour le changement de disque automatique. Ils n'apparaissent pas dans Core Settings, qui ne charge que dans FDD0
et FDD1.

### Le changement de disque automatique

Avec Disk change sur Auto, le core change les disques comme vous le feriez. Quand le jeu éjecte un disque et attend avec
le lecteur vide, le core insère le disque suivant du jeu : le premier disque, en parcourant le jeu à partir du dernier
inséré, qui n'est dans aucun des deux lecteurs. Il attend que le moteur du lecteur soit arrêté depuis une seconde, ou
que le lecteur soit vide depuis cinq secondes. À une demande de disque, le disque suivant entre en général en trois
secondes environ.

Le core ne change pas de disque pendant que le menu de la Pocket est ouvert ni pendant que le jeu lit ou écrit.

Un jeu de deux disques n'a rien à changer : les deux sont dans les lecteurs dès le départ. Street Fighter II' Champion
Edition et A-Jax, avec trois ou quatre disques, atteignent leurs combats et leurs niveaux grâce à tous les changements
faits par le core.

### Changer de disque à la main

Vous pouvez charger n'importe quel disque dans FDD0 ou FDD1 depuis Core Settings à tout moment, avec Disk change sur
Auto ou Manual. Le lecteur prend le disque que vous chargez. Sur Auto, le changement automatique continue ensuite à
partir de là avec le reste du jeu.

Sur Manual, le core ne change jamais de disque : le jeu attend à sa demande jusqu'à ce que vous chargiez le disque
réclamé. Chargez-le dans le lecteur que le jeu lit. Certains jeux prennent un disque suivant dans le lecteur 0 et non
dans le lecteur 1 : Street Fighter II' Champion Edition et A-Jax lisent leur troisième disque depuis FDD0.

### Les écritures vont sur la carte

Quand un programme écrit sur une disquette, le core réécrit les secteurs modifiés dans le fichier image sur la carte SD,
un instant après l'écriture. Il n'y a pas d'étape de sauvegarde séparée. Gardez une copie des images d'origine d'un jeu
si vous voulez repartir de celles-ci.

Attendez quelques secondes après qu'un jeu a sauvegardé avant de charger un autre disque dans le même lecteur. Un
secteur encore en attente d'écriture quand vous changez de disque est perdu pour l'ancien disque. Le nouveau disque n'est
jamais écrit par erreur.

## Disques durs

Le core accepte un disque dur SASI, sous forme d'image `.hdf`, et un disque dur SxSI, sous forme d'image `.hds`.
Chargez-les depuis Core Settings avec SASI HD et SxSI HD. Une image vierge doit être formatée depuis Human68k avec
`FORMAT.X` avant usage.

### SASI

Charger une image SASI redémarre le X68000. Human68k n'utilise le disque SASI que si la SRAM indique combien il y en a :
lancez `SWITCH.X` et réglez HD_MAX sur le nombre de disques SASI, 1 ici. Le réglage est conservé dans la SRAM, que la
Pocket sauvegarde au Quit. Après le démarrage suivant, le disque apparaît comme un lecteur sans autre étape.

Human68k 3.02 sur un disque SASI a été testé sur une Pocket : formaté, fichiers copiés et toujours là après un
redémarrage.

Chargez une image de disque dur et une disquette à une seconde d'intervalle au moins. Deux chargements plus rapprochés
peuvent donner une mauvaise taille à la disquette.

### SxSI

Un disque SxSI a besoin du pilote SxSI, un petit programme que le core écrit dans la SRAM. Inject SxSI driver, dans
Disk / buttons, l'écrit une fois. Les choix SxSI boot de [Disk change / SxSI boot](#disk-change-sxsi-boot) l'écrivent
à chaque démarrage du core. Le pilote reste dans la SRAM et va dans `sram.sav` au Quit avec le reste de la SRAM.

Les disques durs SxSI n'ont pas encore été testés sur une Pocket.

## Sauvegardes

| Sauvegarde | Où elle va |
|---|---|
| Tout ce qu'un programme écrit sur une disquette | Directement dans l'image de ce disque sur la carte SD |
| Tout ce qu'un programme écrit sur un disque dur | Directement dans l'image `.hdf` ou `.hds` |
| La SRAM sur batterie du X68000 : ses réglages, comme la taille de la mémoire et HD_MAX, et le pilote SxSI | `Saves/x68000/common/sram.sav` |

La Pocket charge `sram.sav` avant le démarrage du core et le réécrit quand vous choisissez Quit. Les changements de la
SRAM depuis le démarrage du core sont perdus si vous éteignez la Pocket sans passer par Quit. Le core n'a ni mode veille
ni sauvegarde d'état.

Il n'y a pas de Load SRAM ni de Save SRAM dans le menu : la SRAM se charge et se sauvegarde toute seule. Un fichier SRAM
`.ram` du core X68000 de MiSTer a la même disposition d'octets : il peut donc être renommé en `sram.sav` ; cela n'a pas
été essayé avec un fichier créé sur MiSTer.

## Vitesse

### CPU speed

Le 68000 du X68000 tourne à 10 MHz. Turbo (20 MHz) le fait tourner deux fois plus vite. Un processeur plus rapide en fait
davantage à chaque image : un jeu qui ralentit dans les scènes chargées ralentit donc moins. Le rythme vidéo reste celui
du X68000 avec les deux choix.

### Floppy speed

| Réglage | `.xdf`, `.dim`, `.hdm` | `.d88` |
|---|---|---|
| Turbo drives, la valeur par défaut | Rapide | Deux fois la vitesse réelle |
| XDF/DIM turbo | Rapide | La rotation du vrai lecteur |
| D88 turbo | Les déplacements de tête et le débit du vrai lecteur | Deux fois la vitesse réelle |
| Real | Les déplacements de tête et le débit du vrai lecteur | La rotation du vrai lecteur, 360 tr/min |

Rapide signifie aucune attente : les données arrivent dès que le programme les demande. À Real, une image `.xdf` ou
`.dim` n'attend toujours pas que le disque tourne, ce que fait un vrai lecteur.

La différence se voit surtout avec les images `.d88`. Akumajou Dracula depuis des images `.d88` met environ 30 à 40
secondes à démarrer avec le réglage par défaut, et nettement plus à Real.

Les disques durs n'ont pas de réglage de vitesse.

## Ce que fait un jeu et qui ressemble à des défauts

Un jeu qui charge depuis une image `.d88` à la vitesse Real joue sa musique sur un écran noir pendant longtemps avant que
le jeu apparaisse. Il est encore en train de charger. Turbo drives raccourcit l'attente.

Akumajou Dracula joue de la musique sur un écran noir si seul son premier disque est inséré. Il lui faut le disque 2
dans FDD1 dès le départ. Depuis la liste des jeux, c'est déjà le cas.

Parodius Da! ne démarre pas avec un bouton du joystick. Il démarre avec F1, que le bouton Start envoie.

Phalanx valide son menu avec le bouton 2 (B), pas avec le bouton 1.

After Burner n'accepte aucun joystick numérique. Utilisez la manette comme souris, ou un CyberStick.

Street Fighter II' Champion Edition et A-Jax demandent leur troisième disque dans le lecteur 0. Avec Disk change sur
Manual, chargez-le dans FDD0.

Juste après Reset, le lecteur 1 reste vide pendant environ une seconde, le temps que le core remette le deuxième disque.
Un jeu qui lit le lecteur 1 aussitôt peut dire que le lecteur n'est pas prêt, puis le lire à l'essai suivant.

Le X68000 redémarre quand vous chargez une image de disque dur SASI. Le redémarrage est la façon dont il voit le nouveau
disque.

Avec Video mode sur l'un ou l'autre des réglages original Hz, Chase H.Q. et Heavy Nova affichent un écran noir après
leur texte de titre. Leurs modes d'écran sont plus rapides que l'écran de la Pocket. Arcade fill, la valeur par défaut,
et Native les affichent.

## En cas de problème

| Ce que vous voyez | Ce qu'il faut vérifier |
|---|---|
| Le jeu n'est pas dans la liste | Le dossier du jeu est dans `Assets/x68000/common/`, et le plugin ou `make_instances.py` a été lancé après qu'il y a été placé |
| La Pocket indique qu'un fichier manque | `boot.rom` est dans `Assets/x68000/common/`, sous ce nom |
| Le jeu démarre sur le mauvais disque | Le disque de démarrage vient en premier dans l'ordre des noms. Renommez les fichiers pour que le disque 1 vienne en premier, et relancez le plugin ou `make_instances.py` |
| Le core a démarré sans jeu, un disque est dans FDD0, et rien ne se passe | Choisissez Reset |
| Le jeu attend un disque qui ne vient jamais | Disk change est sur Auto, et le jeu a été lancé depuis la liste. Un jeu de plus de sept disques demande que ses disques en trop soient chargés à la main. Sur Manual, chargez le disque demandé par le jeu dans le lecteur qu'il lit |
| Un jeu rapide affiche un écran noir | Video mode est sur Arcade fill ou Native, pas sur un réglage original Hz |
| Le disque dur n'a pas de lettre de lecteur | HD_MAX est réglé avec `SWITCH.X`, et le core a été quitté avec Quit après ce réglage |
| Un réglage conservé dans la SRAM a disparu | Le core a été quitté sans passer par Quit. Voir [Sauvegardes](#sauvegardes) |
| Un jeu D88 met très longtemps à démarrer | Floppy speed est sur Turbo drives ou D88 turbo |

Pour tout autre cas, ouvrez un ticket sur [github.com/uniplexed/milliex68000](https://github.com/uniplexed/milliex68000/issues)
en indiquant la version, le jeu, les fichiers de disque et les réglages.
