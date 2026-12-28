<p align="center">
  <img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="96" alt="Vibess-Logo">
</p>

<h1 align="center">Vibess</h1>

<p align="center">
  Schach gegen Vibi, für Windows und Android.<br>
  Spielt offline, ohne Konto und ohne Werbung. Freunde können per Code live zuschauen.
</p>

<p align="center">
  <img src="docs/start.png" width="24%" alt="Startbildschirm mit der Wahl zwischen Weiß und Schwarz">
  <img src="docs/partie.png" width="24%" alt="Laufende Partie, Punkte zeigen die möglichen Züge der Dame">
  <img src="docs/sieg.png" width="24%" alt="Gewonnene Partie mit dem Schriftzug SIEG!">
  <img src="docs/analyse.png" width="24%" alt="Analyse mit einem Pfeil für den besseren Zug">
</p>

Vibi ist dein Gegner und Trainer: Es spielt etwa so stark wie du, kommentiert die Partie und zeigt dir danach, wo ein besserer Zug möglich war.

## Installieren

Lade dir die passende Datei vom [neuesten Release](../../releases/latest):

- **Windows 10 und 11:** `vibess-setup-….exe` herunterladen und starten. Administratorrechte sind nicht nötig. Warnt Windows vor einer unbekannten App, geht es über *Weitere Informationen* → *Trotzdem ausführen* weiter.
- **Android:** `vibess-….apk` auf dem Handy öffnen und die Installation aus dieser Quelle erlauben.

Für ein Update installierst du einfach die neue Version darüber. Elo und Einstellungen bleiben erhalten.

## So spielst du

### Partie starten

Tippe auf **Weiß** oder **Schwarz**. Vibess zeigt dir noch Vibis Spielstärke und deine Bedenkzeit, mit **STARTEN** geht es los.

### Ziehen

Tippe eine Figur an und dann das Zielfeld, oder ziehe sie direkt dorthin.

<img src="docs/kreuze.png" width="280" align="right" alt="König im Schach: zwei Felder mit Punkt, eines mit Kreuz">

- **Punkt:** Dorthin darf die Figur ziehen.
- **Helles Feld:** Diese gegnerische Figur kannst du schlagen.
- **Kreuz:** Dorthin könnte die Figur eigentlich ziehen, aber dein König stünde danach im Schach. Tippst du darauf, erklärt Vibi, warum es nicht geht.
- **Rotes Feld:** Dieser König steht im Schach.

Erreicht ein Bauer die letzte Reihe, wählst du die neue Figur aus.

<br clear="right">

### Die Leiste unter dem Brett

| Anzeige | Bedeutung |
| --- | --- |
| **ELO** | deine Spielstärke, nach der Partie mit der Veränderung |
| **PUNKTE** | dein Vorsprung oder Rückstand nach Figurenwert (Bauer 1, Springer und Läufer 3, Turm 5, Dame 9) |
| **Uhr** | deine restliche Bedenkzeit; Vibi spielt ohne Uhr |

### Partie beenden

Mit **AUFGEBEN** hast du die Wahl: weiterspielen, aufgeben (zählt als Niederlage) oder die Partie nicht werten. Dann bleibt deine Elo unverändert.

## Aus Fehlern lernen

Nach der Partie spielt **ANALYSE** sie noch einmal ab. Hattest du einen deutlich besseren Zug, hält die Wiedergabe an: Rot markiert ist dein Zug, der Pfeil zeigt den besseren, und Vibi sagt, was er gebracht hätte. Starke Züge werden gelobt.

**WEITER** setzt die Wiedergabe fort, mit den Pfeilknöpfen daneben gehst du Zug für Zug vor und zurück. Die Punkte im Balken oben zeigen, wo es etwas zu sehen gibt.

## Anderen zuschauen

<p>
  <img src="docs/uebertragen.png" width="24%" alt="Fenster mit dem Code der eigenen Partie">
  <img src="docs/code.png" width="24%" alt="Eingabe des Codes in fünf Kästchen">
  <img src="docs/zuschauen.png" width="24%" alt="Blick auf eine fremde Partie, der letzte Zug ist markiert">
</p>

**Deine Partie zeigen:** Tippe in der Partie oben links auf den Fernseher und dann auf **ZUSCHAUEN ERLAUBEN**. Gib den fünfstelligen Code weiter. Solange du überträgst, ist der Fernseher gelb, daneben steht die Zahl der Zuschauer. Schaltest du **Neue Zuschauer erlauben** aus, kommt niemand mehr dazu; wer schon zuschaut, bleibt dabei. Mit der Partie endet auch die Übertragung, die nächste bekommt einen neuen Code.

**Zuschauen:** Tippe auf der Startseite auf **PARTIE ZUSCHAUEN** und gib den Code ein. Du siehst jeden Zug, Vibis Kommentare und die Uhr. Reißt die Verbindung ab, kommst du mit demselben Code wieder hinein, solange die Partie übertragen wird.

Beide Geräte brauchen Internet und dieselbe Version von Vibess. Manche Netze, vor allem im Mobilfunk oder in Firmen, lassen keine direkte Verbindung zu. Dann hilft oft ein anderes WLAN.

## Einstellungen

<img src="docs/einstellungen.png" width="240" align="right" alt="Einstellungen für Gegner, Bedenkzeit und Ton">

Das Zahnrad oben rechts öffnet die Einstellungen.

- **Automatische Stärke:** Vibi spielt immer so stark wie du. Ausgeschaltet legst du Vibis Elo selbst fest, von 100 bis 2000.
- **Deine Bedenkzeit:** getrennt für Partien mit Weiß und mit Schwarz, von 1 bis 90 Minuten oder ohne Limit.
- **Ton:** schaltet alle Klänge ein oder aus.
- **Vibi stumm schalten:** Partie und Analyse ohne Vibi und Kommentare.

Du beginnst mit einer Elo von 100. Die Zahlen gelten nur innerhalb der App und sind nicht mit denen von Vereinen oder Schachseiten vergleichbar.

<br clear="right">

## Am PC

Unter Windows sieht alles genauso aus, gespielt wird mit der Maus.

<img src="docs/windows.png" width="640" alt="Vibess im Fenster unter Windows">

## Deine Daten

Elo, Statistik und Einstellungen liegen nur auf deinem Gerät. Ins Internet geht Vibess nur, wenn du eine Partie überträgst oder einer zuschaust:

- Die Partie läuft verschlüsselt direkt zwischen den Geräten, ohne Server dazwischen. Dabei erfahren beide Seiten die IP-Adresse der anderen.
- Damit sich die Geräte per Code finden, vermittelt der öffentliche Dienst [PeerJS](https://peerjs.com). STUN-Server von Cloudflare und Google teilen jedem Gerät seine Adresse im Internet mit. Diese Dienste sehen deine IP-Adresse, aber nicht die Partie.
- Wer den Code kennt oder errät, kann zuschauen, solange du neue Zuschauer erlaubst.

## Verwendetes

- Schrift [Nunito](https://github.com/googlefonts/nunito), SIL Open Font License ([Text](assets/fonts/OFL.txt))
- Stellungsbewertung mit den Tabellen von PeSTO (Ronald Friederich)

Gebaut mit [Flutter](https://flutter.dev).
