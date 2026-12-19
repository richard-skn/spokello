# Whisperless für Arch Linux und Omarchy

**[Pacman-Paket für Arch und Omarchy](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.8/whisperless-0.1.0alpha.8-1-x86_64.pkg.tar.zst)** · [Installationsanleitung](GITHUB-INSTALLATION.md)

## Mit Pacman oder im Benutzerkonto

Für den Desktop brauchst du das **Pacman-Paket mit GTK**. Die älteren CLI-Pakete und das Archiv für `~/.local/bin` enthalten kein Fenster und keine systemd-Unit. Prüfe bei einem erhaltenen Paket die SHA-256-Summe über einen unabhängigen, vertrauenswürdigen Weg. Die lokale `.sha256`-Datei allein belegt die Herkunft nicht. Zeigt die folgende Liste kein `usr/bin/whisperless-gtk` oder keine `whisperless.service`, hast du die CLI-Ausgabe vor dir.

```sh
pacman -Qlp ./whisperless-0.1.0alpha.8-1-x86_64.pkg.tar.zst
sudo pacman -U ./whisperless-0.1.0alpha.8-1-x86_64.pkg.tar.zst
```

[Pacman](https://man.archlinux.org/man/pacman.8.en) installiert oder aktualisiert das Paket `whisperless`. Es aktiviert keinen Autostart. Das lokale Paket ist unsigniert. Lass die Signaturregeln deines Systems unverändert. Öffne danach **Whisperless** im App-Menü oder starte `/usr/bin/whisperless` als normaler Benutzer. Eine frühere Datei unter `~/.local/bin/whisperless` kann im Suchpfad Vorrang haben. Prüfe das mit `command -v whisperless`. Der Menüeintrag ruft direkt `/usr/bin/whisperless-gtk` auf.

**Aus dem vollständigen Quellcode** kannst du im Projektordner als normaler Benutzer auch `./scripts/install.sh` ausführen. Das Skript fragt [Pacman nach fehlenden Paketen](https://man.archlinux.org/man/pacman.8.en) und lässt die Installation bestätigen. Ist Rustup über Pacman installiert, kann es die [fehlende Projektversion von Rust nachladen](https://rust-lang.github.io/rustup/environment-variables.html). Für die fertige Paketdatei brauchst du keinen Compiler.

## Ohne offenes Fenster diktieren

Schließe zuerst die Einrichtung im Fenster ab. Wähle unter **Tastenkürzel** freie Tasten und prüfe Anzeige und Abbruch mit einem unverfänglichen Test. Aktiviere unter **Allgemein** die Option **Im Hintergrund aktiv**. Jetzt bleibt Whisperless nach dem Schließen des Fensters für Diktate erreichbar. Sichere oder verwirf ein laufendes Meeting zuerst. Das App-Menü öffnet dieselbe Instanz wieder. **Whisperless beenden** oder `Strg+Q` beendet auch die Hintergrundarbeit.

Ein direkter Start mit `whisperless-gtk --background` öffnet kein Hauptfenster. Ein erneuter Aufruf blendet ein bereits offenes Fenster nicht aus. Das ist der GTK-Prozess der angemeldeten Sitzung. Ohne grafische Sitzung und Benutzer-D-Bus ist dieser Dienst nicht für den Systemstart vorgesehen. Der Start allein nimmt kein Diktat auf. Die Option **Updates automatisch laden** gilt auch für den Hintergrundbetrieb.

| Wunsch | Aufruf |
| --- | --- |
| Fenster öffnen oder zurückholen | `whisperless-gtk` |
| Eine Notiz oder die Meeting-Ansicht öffnen | `whisperless-gtk --note` oder `whisperless-gtk --meetings` |
| Desktop-Aufnahme abbrechen | `whisperless-gtk --cancel` |
| Desktop beenden | `whisperless-gtk --quit` |
| CLI prüfen | `whisperless-cli --version` oder `whisperless --help` |

### Bei der Anmeldung starten

Wähle **genau einen** der drei Wege. Für den manuellen Start über das App-Menü kannst du alle drei weglassen.

**1. In der App.** Aktiviere **Allgemein → Bei Anmeldung starten**, wenn deine Sitzung [XDG-Autostart](https://specifications.freedesktop.org/autostart/latest/) verarbeitet. Whisperless verwaltet dafür nur den eigenen Eintrag `app.whisperless.Background.desktop` im persönlichen Autostart-Verzeichnis. Das ist üblicherweise `~/.config/autostart/`. Der Schalter steuert weder die systemd-Unit noch Hyprland-Dateien. Zum Rückgängigmachen den Schalter wieder ausschalten.

**2. Als systemd-Benutzerdienst.** [Aktuelles Hyprland und UWSM](https://wiki.hypr.land/configuring/extra/systemd/) können `graphical-session.target` bereitstellen. Prüfe im angemeldeten Desktop mit `systemctl --user is-active graphical-session.target`, ob das Target aktiv ist. Der Benutzermanager braucht die Anzeige und unter Hyprland die aktuelle Instanzkennung. Beende eine manuell gestartete App zuerst vollständig. Speichere laufende Arbeit. Führe dann ohne `sudo` aus.

```sh
systemctl --user daemon-reload
systemctl --user enable --now whisperless.service
systemctl --user is-active whisperless.service
```

Bei `active` ist der Dienst gestartet. Für einen einzelnen Start ohne Autostart genügt `systemctl --user start whisperless.service`. Eine bereits manuell geöffnete App bleibt eigenständig. In diesem Fall kann die Unit inaktiv sein, obwohl Whisperless läuft. Bei Problemen prüfe `systemctl --user status whisperless.service` und die Sitzung. Unter Hyprland müssen `WAYLAND_DISPLAY` und `HYPRLAND_INSTANCE_SIGNATURE` auch für den Dienst verfügbar sein. Verwende bei fehlender Sitzungsumgebung den direkten Start unten. Zum Abschalten nach dem Sichern offener Arbeit `systemctl --user disable --now whisperless.service` ausführen.

**3. Direkt in Hyprland.** Ergänze bei einer [Lua-Konfiguration](https://wiki.hypr.land/configuring/core/autostart/) diesen Block einmal in deiner geladenen persönlichen Startdatei. Bei [Omarchy mit dem Modul `hypr.autostart`](https://github.com/omacom/omarchy/blob/v4.6.1/config/hypr/hyprland.lua#L16-L23) ist das `~/.config/hypr/autostart.lua`. Sichere die Datei vorher.

```lua
hl.on("hyprland.start", function()
    hl.exec_cmd("/usr/bin/whisperless-gtk --background")
end)
```

Nur bei einer älteren Hyprlang-Konfiguration mit `.conf` verwende stattdessen `exec-once = /usr/bin/whisperless-gtk --background`. Prüfe `hyprctl configerrors`. Der Start greift bei der nächsten Anmeldung. Zum Entfernen nimm ausschließlich deinen eigenen Eintrag zurück. Das Paket ändert keine Hyprland-Dateien.

### Desktop aktualisieren oder entfernen

**[GitHub-Updates](UPDATES.md)** sind ab dieser Ausgabe verfügbar.

Beende Aufnahmen und sichere offene Notizen sowie Meetings. Für ein manuelles Update beende Whisperless, installiere das nächste geprüfte Desktop-Paket mit `sudo pacman -U ./DATEI.pkg.tar.zst` und starte es wieder über denselben Weg. Ältere reine CLI-Pakete mit dem Namen `whisperless` würden den Desktop ersetzen. Das aktuelle separate CLI-Paket heißt `whisperless-cli`. Für die Deinstallation schalte zuerst den gewählten Autostart aus, beende die App und führe `sudo pacman -R whisperless` aus. Benutzerdateien und Schlüsselbund bleiben separat erhalten.

## Kommandozeile und separates CLI-Archiv

Das zusätzliche Paket `whisperless-cli` enthält nur die Terminalversion. Es wird für den Desktop nicht benötigt. Das vollständige Paket `whisperless` liefert beide Programme.

Die folgenden Abschnitte beschreiben die CLI. Mit dem Desktop-Paket kannst du `whisperless` für die bisherigen Befehle wie `whisperless mic test` weiterverwenden. `whisperless cancel` betrifft die CLI, `whisperless-gtk --cancel` die GTK-App. Lege die Beispielkürzel der CLI nur an, wenn du sie zusätzlich brauchst und keine Belegung mit der App kollidiert.

### Arch-Archiv ohne Compiler

1. Vergleiche vor dem Entpacken die SHA-256-Prüfsumme des Archivs mit dem unabhängig erhaltenen Wert der Vorabversion. Verwende nur eine vertrauenswürdige Kopie. Eine beigelegte Prüfsummendatei allein bestätigt die Herkunft nicht.
2. Entpacke das Archiv als normaler Benutzer und öffne im entpackten Ordner ein Terminal. Lies bei Bedarf `Build.txt` und die beiden Skripte. Die Hinweise zu den Rust-Paketen liegen in `ThirdPartyNotices.txt`.
3. Installiere ohne `sudo`. Du brauchst weder Rust noch Python auf dem Zielrechner.

```sh
./scripts/install.sh --prebuilt
```

Der Befehl prüft die Systemdateien und kopiert das Programm nach `~/.local/bin/whisperless`. Falls dieser Ordner nicht im Suchpfad liegt, verwende unten jeweils `"$HOME/.local/bin/whisperless"` anstelle von `whisperless`. Für eine Probe ohne Installation kannst du mit `./scripts/check-arch.sh --prebuilt` die Dateien prüfen und dann `./bin/whisperless` aufrufen.

### Benötigte Pakete

Ein aktuelles Arch Linux mit glibc ab 2.39 und OpenSSL 4 ist vorgesehen. Benötigt werden `pipewire-audio` mit einer laufenden PipeWire-Sitzung, ein Sitzungsmanager wie WirePlumber, `openssl` und `ca-certificates`. Für Cloud-Schlüssel benötigst du zusätzlich `libsecret` mit entsperrbarem Secret Service. Whisperless prüft die Sitzung über `loginctl` aus `systemd` und unter Hyprland zusätzlich über [`hyprctl` aus dem Paket `hyprland`](https://archlinux.org/packages/extra/x86_64/hyprland/files/). Zum Kopieren unter Wayland brauchst du `wl-clipboard` ab 2.3. Für sichtbare Desktopmeldungen sind `libnotify` und ein Benachrichtigungsdienst nötig. Auf Omarchy ist vieles davon vorinstalliert. Der Installer verändert keine Systempakete oder Tastenbelegungen.

Fehlt eine Bibliothek, nutze die reguläre Systemaktualisierung oder den nativen Bau aus dem Quellcode. Keine älteren Bibliotheken durch Umbenennen oder Links ersetzen.

Für `--copy` prüft Whisperless vorab, ob der Wayland-Socket vorhanden ist und `/usr/bin/wl-copy --help` die [Option `--sensitive`](https://github.com/bugaevc/wl-clipboard/blob/v2.3.0/src/wl-copy.c#L104-L123) aufführt. Scheitert das Kopieren später trotzdem, gibt es in Whisperless keinen Textverlauf zur Wiederherstellung. Wähle `--note` nur, wenn du das Ergebnis dauerhaft ablegen möchtest.

## Erst das Mikrofon testen

```sh
whisperless --version
whisperless mic test
```

Sprich fünf Sekunden lang. Der Pegel sollte sich bewegen. Dieser Test bleibt lokal, ohne Aufnahme auf der Festplatte und ohne Schlüssel.

Bei WirePlumber zeigt [`wpctl status --name`](https://man.archlinux.org/man/extra/wireplumber/wpctl.1.en) unter **Audio → Sources** die Namen an. Wähle ein Mikrofon und meide Monitorquellen des Desktop-Tons. Teste mit `whisperless mic test --input NODE`. Ersetze `NODE` durch den Namen `node.name` oder die Seriennummer `object.serial` aus `wpctl inspect ID`. Die Nummer am Zeilenanfang ist die ID für `inspect`. Übernimm in Befehle und Kürzel nur Namen aus ASCII-Buchstaben, Ziffern und den Zeichen `.`, `_`, `:`, `-` ohne führendes Minus.

**Bei einem Sitzungsfehler** öffne ein Terminal direkt auf deinem entsperrten Omarchy-Desktop und prüfe die beiden Ausgaben.

```sh
loginctl show-session auto -p Id -p Active -p LockedHint --no-pager
hyprctl locked
```

Erwartet werden eine Kennung, `Active=yes`, `LockedHint=no` und bei [`hyprctl locked`](https://wiki.hypr.land/configuring/core/advanced-configuration/using-hyprctl/) genau `false`. Die zweite Abfrage gilt nur für Hyprland. Fehlt dort die aktuelle Instanz oder brauchen beide Prüfungen zusammen mehr als 300 ms, startet die Aufnahme nicht. Während der Aufnahme prüft Whisperless etwa alle zwei Sekunden erneut. Beende jede Aufnahme vor dem Sperren oder Zuklappen.

## Lokal und ohne Schlüssel diktieren

Verwende das separate [Arch-Paket whisper-cpp](https://archlinux.org/packages/extra/x86_64/whisper-cpp/files/). Whisperless sucht den ausführbaren Helfer zuerst unter `/usr/bin/whisper-cli` und danach unter `/usr/local/bin/whisper-cli`. Die Modelle sind separat erhältlich.

```sh
whisperless models
whisperless models download local/tiny
whisperless dictate --copy --model local/tiny --languages de
```

`models` zeigt den Helfer und die verfügbaren Modelle an. Der erste Download lädt rund 32 MB von [Hugging Face](https://huggingface.co/ggerganov/whisper.cpp) und prüft Größe und SHA-256. Mit Strg+C kannst du ihn abbrechen. Nach dem Download funktioniert die Erkennung offline. Warte beim Diktieren auf **Aufnahme läuft.** und bestätige nach dem Sprechen mit Enter auf leerer Zeile.

**Bei jedem lokalen Start wieder `--model local/tiny` angeben.** Alternativen sind `local/base`, `local/small`, `local/medium` und `local/turbo`. `--live` und `--text-model` sind mit lokalen Modellen ausgeschlossen. Bei einem Fehler erfolgt kein Wechsel in die Cloud. Mit `whisperless models remove local/tiny` entfernst du nur dieses Modell.

## Ein Cloud-Diktat im Terminal

Cloud-Diktate übertragen Ton an den ausgewählten Anbieter und können Kosten verursachen. Ohne Modellangabe ist OpenAI eingestellt. Gib deinen Schlüssel ausschließlich in die verdeckte Eingabe im Terminal ein. Enter bestätigt, Escape bricht ab.

```sh
whisperless key set
```

Zur Auswahl stehen außerdem Groq, Mistral, Deepgram, ElevenLabs und xAI. `whisperless --help` zeigt alle Modell-IDs. Für Deepgram etwa `whisperless key set deepgram/nova-3` verwenden. Alle Modelle eines Anbieters teilen sich einen Eintrag im Secret Service. Eine neue Eingabe ersetzt den bisherigen Schlüssel dieses Anbieters nach erfolgreicher Leseanfrage.

**Bei ElevenLabs** prüft Whisperless vor dem Speichern lediglich, ob es die Modellliste abrufen kann. Das kann auch mit einem ungültigen Schlüssel gelingen. Erst ein kostenpflichtiges Diktat prüft die Gültigkeit des Schlüssels für Scribe. Bei Deepgram und xAI fragt Whisperless den Schlüsselstatus ab, bei OpenAI, Groq und Mistral das gewählte Modell.

**Die Mikrofonwahl gilt nur für einen Aufruf.** Für das zuvor getestete Gerät ergänze hier und bei jedem weiteren Start wieder `--input NODE`. Ohne diese Option gilt die Standardquelle.

```sh
whisperless dictate --copy
```

Warte auf **Aufnahme läuft.** Sprich einen kurzen Beispielsatz, etwa „Verschiebe den Termin auf Freitag um 14 Uhr. Bitte den alten Eintrag nicht löschen.“ Drücke **Enter auf leerer Zeile**. Mit **Strg+C** brichst du ab. Nach der Erfolgsmeldung in ein leeres Textfeld klicken und den Text selbst einfügen. Prüfe besonders Freitag, 14 Uhr und das Wort „nicht“.

| Wunsch | Befehl |
| --- | --- |
| Deepgram verwenden und den Text lokal gliedern | `whisperless dictate --copy --model deepgram/nova-3` |
| Deepgram verwenden und das Transkript zusätzlich an OpenAI geben | `whisperless dictate --copy --model deepgram/nova-3 --text-model gpt-6-luna` |
| Wortlaut beibehalten | `whisperless dictate raw --copy` |
| KI-Auftrag als Notiz speichern | `whisperless dictate prompt --note` |
| Bereits während des Sprechens übertragen | `whisperless dictate --copy --live` |
| Aktivität und lokalen OpenAI-Eintrag prüfen | `whisperless status` |
| Aktivität und lokalen Deepgram-Eintrag prüfen | `whisperless status --model deepgram/nova-3` |
| Leseanfrage beim Anbieter wiederholen | `whisperless key test` für OpenAI, `whisperless key test deepgram/nova-3` für Deepgram |
| Laufendes Diktat von einem zweiten Terminal aus abbrechen | `whisperless cancel` |
| Notizen ansehen oder Statistik abrufen | `whisperless notes` oder `whisperless stats` |

Bei `dictate` bleiben Eingabe, Ausgabe und Fehlerausgabe am aktiven Terminal. Frühes Enter, eine nicht leere Zeile oder acht Minuten ohne Bestätigung brechen ab. Ein grafischer Fensterwechsel stoppt die Aufnahme nicht zuverlässig. Im Live-Modus kann ein Abbruch schon übertragene Daten nicht zurückholen.

### Optionen für ein einzelnes Diktat

Ohne Modusangabe gilt für `dictate`, `press`, `toggle` und `release` der Modus `standard`. Ist die Textbearbeitung fehlgeschlagen oder könnte sie Inhalte verändern, bleibt das ursprüngliche Diktat mit möglicher lokaler Gliederung erhalten. `raw` behält den erkannten Wortlaut. Die bisherigen Modi `corrected` und `prompt` bleiben verfügbar.

Bei `dictate`, `press` und `toggle` gelten die Optionen vom Start bis zum Ende dieses Diktats. Beim zweiten Druck auf eine Umschalttaste lässt sich der Privatmodus für die laufende Aufnahme nicht nachholen.

| Option | Wirkung |
| --- | --- |
| `--private` | Zählt weder Wörter noch Diktate. Die gewählte Cloud-Verarbeitung bleibt aktiv. `--copy` ersetzt die Zwischenablage, `--note` speichert weiterhin dauerhaft. |
| `--languages de,en` | Deutsch und Englisch sind voreingestellt. Eine einzelne Sprache wie `de`, mehrere Kürzel ohne Leerzeichen oder `auto` für die automatische Erkennung sind möglich. Alle Kürzel zeigt `whisperless --help`. |
| `--model MODELL` | Ton nach dem Loslassen oder Bestätigen lokal oder beim gewählten Anbieter verarbeiten. Standard ist OpenAIs `gpt-transcribe`. Modell-IDs anderer Anbieter enthalten ein Präfix wie `groq/` oder `deepgram/`. |
| `--live` | Ton bereits während des Sprechens an OpenAIs `gpt-live-transcribe` übertragen. Schließt `--model` aus. |
| `--text-model MODELL` | Nur für `standard`, `corrected` und `prompt`. Bei OpenAI ist `gpt-6-luna` voreingestellt. Alternativ `gpt-6.2-sol` oder `gpt-6.3-astra`. |

**Bei anderen Cloud-Anbietern bleibt die anschließende Gliederung lokal.** Erst mit `--text-model` erhält OpenAI zusätzlich das Transkript zur Textbearbeitung. Das kann weitere Kosten verursachen. Die CLI prüft in diesem Fall vor der Aufnahme beide Schlüsseleinträge. Fehlt der Zugang zu einem der benötigten Schlüssel, startet das Mikrofon nicht.

Ein Beispiel für ein deutsches Diktat ohne Statistik mit bewusst gewähltem Dateimodell.

```sh
whisperless dictate raw --copy --private --languages de --model whisper-1
```

## Tastenkürzel unter Omarchy und Hyprland

Richte die Kürzel erst nach einem erfolgreichen Terminaldiktat mit der installierten Version ein. Prüfe vorhandene Belegungen und die Sichtbarkeit von [Desktopmeldungen](https://man.archlinux.org/man/extra/libnotify/notify-send.1.en).

```sh
hyprctl binds
notify-send --transient --expire-time=2000 Whisperless "Meldungen sichtbar"
```

Bleibt die Meldung aus, verwende vorerst `dictate`. Die vorgeschlagenen Tasten wirken global und können App-Funktionen wie F11 für Vollbild verdrängen. Wähle bei Konflikten freie Tasten. Verwende nur einen der folgenden Blöcke und pro Modus nur eine Halte-Taste.

| Taste | Bedienung |
| --- | --- |
| F7 | Halten für den Standardmodus |
| F8 | Halten für den ursprünglichen Wortlaut |
| F9 | Freisprechen im Standardmodus starten, erneut drücken zum Beenden |
| F10 | Halten für einen KI-Auftrag |
| F11 | Abbrechen |

Die Beispiele kopieren das Ergebnis und nutzen ohne Modellangabe OpenAI. Für lokale Kürzel ersetze den Wert von `options` durch `" --copy --model local/tiny"`. Im älteren Format ergänze dazu jede Zeile mit `--copy` um `--model local/tiny`. Nach einer Pacman-Installation ersetze in beiden Varianten den Pfad `$HOME/.local/bin/whisperless` bzw. `~/.local/bin/whisperless` durch `/usr/bin/whisperless`.

**Beim Loslassen oder zweiten Druck beginnt die Verarbeitung.** Bleibt das Stoppsignal aus, verarbeiten diese Kürzel nach acht Minuten automatisch. Bei Unsicherheit gleich F11 drücken oder im Terminal `whisperless cancel` eingeben und mit `whisperless status` prüfen, ob die Aufnahme beendet ist.

### Aktuelle Lua-Konfiguration

Wenn [`~/.config/hypr/hyprland.lua`](https://github.com/omacom/omarchy/blob/v4.6.1/config/hypr/hyprland.lua#L19-L22) deine persönlichen Belegungen lädt, ergänze den folgenden Block einmal am Ende von `~/.config/hypr/bindings.lua`. Sichere die Datei vorher. Für ein festes Mikrofon ändere nur den Wert von `options` in `" --copy --input NODE"` mit deinem geprüften Gerätenamen. Behalte das führende Leerzeichen bei. [`release = true`](https://wiki.hypr.land/configuring/core/binds/flags/) beendet das Halten beim Loslassen.

```lua
-- Whisperless
do
    local app = '"$HOME/.local/bin/whisperless" '
    local options = " --copy"
    local function hold(key, mode)
        hl.bind(key, hl.dsp.exec_cmd(app .. "press " .. mode .. options))
        hl.bind(key, hl.dsp.exec_cmd(app .. "release " .. mode), { release = true })
    end
    hold("F7", "standard")
    hold("F8", "raw")
    hold("F10", "prompt")
    hl.bind("F9", hl.dsp.exec_cmd(app .. "toggle standard" .. options))
    hl.bind("F11", hl.dsp.exec_cmd(app .. "cancel"))
end
-- Ende Whisperless
```

<details>
<summary>Ältere Konfiguration mit bindings.conf</summary>

Nur wenn [deine Hyprland-Konfiguration](https://github.com/omacom/omarchy/blob/v3.5.0/config/hypr/hyprland.conf#L13-L17) tatsächlich `~/.config/hypr/bindings.conf` lädt, ergänze dort ausschließlich diesen [Hyprlang-Block](https://wiki.hypr.land/0.54.0/configuring/binds/). Sichere die Datei vorher. Passe beim Umbelegen beide Zeilen jeder Halte-Taste an. Für ein festes Mikrofon hänge `--input NODE` mit dem gewählten Namen an jede Zeile mit `--copy` an.

```ini
# Whisperless
bind  = , F7,  exec, ~/.local/bin/whisperless press standard --copy
bindr = , F7,  exec, ~/.local/bin/whisperless release standard
bind  = , F8,  exec, ~/.local/bin/whisperless press raw --copy
bindr = , F8,  exec, ~/.local/bin/whisperless release raw
bind  = , F9,  exec, ~/.local/bin/whisperless toggle standard --copy
bind  = , F10, exec, ~/.local/bin/whisperless press prompt --copy
bindr = , F10, exec, ~/.local/bin/whisperless release prompt
bind  = , F11, exec, ~/.local/bin/whisperless cancel
# Ende Whisperless
```

</details>

### Prüfen und zurücknehmen

1. Speichere die Datei. Lade bei Bedarf mit [`hyprctl reload`](https://wiki.hypr.land/configuring/core/advanced-configuration/using-hyprctl/) neu. Prüfe `hyprctl configerrors` und `hyprctl binds`. Hinterlege weder Schlüssel noch private Texte in der Konfiguration.
2. Teste zuerst den Abbruch. Drücke F9 einmal, warte auf **Aufnahme läuft.** und drücke F11. Kontrolliere mit `whisperless status`, dass das Diktat inaktiv ist. Ein unbestätigter Abbruch kann neue Starts für zwei Sekunden sperren.
3. Halte F8 und sprich nach der Meldung einen unkritischen Beispielsatz. Lass die Taste los und prüfe die Kopiermeldung. Teste danach F7 und F10 sowie zweimaliges Drücken von F9. Bei fehlender Rückmeldung brich im Terminal ab.
4. **Zum Entfernen** beende zuerst jede Aufnahme. Lösche nur deine eigenen Zeilen von `Whisperless` bis `Ende Whisperless`. Lade die Konfiguration erneut und kontrolliere die Belegungen.

## Lokale Daten und Entfernen

Die CLI zählt standardmäßig Wörter und Diktate. Mit `--private` entfällt die Zählung für dieses Diktat. Es gibt keinen automatischen Textverlauf und keine Tondateien. `--note` speichert die Notiz dauerhaft in der lokalen SQLite-Datei. Diese ist durch Dateirechte geschützt und nicht zusätzlich verschlüsselt. Sie liegt unter `$XDG_DATA_HOME/whisperless/` oder `~/.local/share/whisperless/`. Zwischenablageverwalter können kopierten Text aufbewahren. Verwende eine eigene Linux-Bibliothek. GTK und CLI teilen sich diese Bibliothek. Die App kann nach deiner Wahl Verlauf und Audio aufbewahren. Bei abweichender Aufbewahrung oder vorhandenem Verlauf verweigert die CLI den Bibliothekszugriff und lässt diese Einstellungen bestehen.

Beende laufende Diktate vor einem Update. Die folgenden Dateischritte gelten nur für das Arch-Archiv. Verwende im neuen vertrauenswürdigen Paket `./scripts/install.sh --prebuilt --update`. Bei abweichender lokaler Prüfsumme bleibt die vorhandene Installation erhalten.

Zum Entfernen des lokalen OpenAI-Schlüssels zuerst `whisperless key remove` ausführen. Für andere Anbieter jeweils eine zugehörige Modell-ID angeben, zum Beispiel `whisperless key remove --model deepgram/nova-3`. Das entfernt den gemeinsamen Eintrag aller Modelle dieses Anbieters. Den Schlüssel bei Bedarf zusätzlich beim jeweiligen Anbieter widerrufen. Entferne danach nur die eigenen Dateien `whisperless` und `.whisperless.sha256` aus `~/.local/bin/`. Sichere zuvor benötigte Notizen. Das Datenverzeichnis bleibt separat erhalten.
