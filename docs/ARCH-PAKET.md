[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/ARCH-PAKET.md)

# Spokello für Arch Linux und Omarchy

Die Desktop-Ausgabe für x86_64 enthält die grafische App, die Kommandozeile (CLI) und den Helfer für die lokale Spracherkennung. Modelle kannst du nach der Installation einzeln herunterladen.

Mit `spokello` öffnest du die Desktop-App. Die Paketkennung und der Befehl `whisperless` bleiben erhalten, damit Pacman die bisherige Installation aktualisiert und Skripte weiterlaufen. Auch der separate CLI-Installer legt `spokello` an, wenn der Name frei ist.

## Mit Pacman oder im Benutzerkonto

Lade das [Pacman-Paket für 0.1.0](https://github.com/richard-skn/spokello/releases/download/v0.1.0/spokello-0.1.0-1-x86_64.pkg.tar.zst) herunter. Mit dem folgenden Befehl kannst du die enthaltenen Dateien auflisten. Achte auf `usr/bin/whisperless-gtk` und `whisperless.service`.

```sh
pacman -Qlp ./spokello-0.1.0-1-x86_64.pkg.tar.zst
```

[Prüfsumme vergleichen und mit Pacman installieren](GITHUB-INSTALLATION.md#arch-linux-oder-omarchy). Das Paket ist unsigniert. Ein Prüfsummenvergleich erkennt eine abweichende Datei. Eine gemeinsam mit der Datei bezogene Prüfsumme allein belegt deren Herkunft nicht. Behalte die [Signaturregeln von Pacman](https://man.archlinux.org/man/pacman.8.en) bei.

Starte **Spokello** über das App-Menü oder öffne `/usr/bin/whisperless` als normaler Benutzer. Das Menü ruft direkt `/usr/bin/whisperless-gtk` auf. Sollte im Terminal noch die ältere Kommandozeile starten, prüfe mit `command -v whisperless`, welcher Pfad Vorrang hat.

Du kannst den [Desktop aus dem Quellcode bauen](ARCH-LINUX.md#desktop-paket-selbst-bauen) oder die [separate Kommandozeile](#kommandozeile-und-separates-cli-archiv) nur für dein Benutzerkonto einrichten. Für das fertige Desktop-Paket brauchst du keinen Compiler.

Eigene Desktop-Builds enthalten `/usr/bin/spokello-mcp` für die [Wörterbuchfreigabe](WOERTERBUCH.md). Bei vorgebauten Programmen gib `--gtk` und `--cli` gemeinsam an und ergänze bei Bedarf `--mcp`. Der Helfer startet erst beim Aufruf durch dich oder einen Client.

## Ohne offenes Fenster diktieren

Schließe zuerst die Einrichtung im Fenster ab. Wähle unter **Tastenkürzel** freie Tasten und prüfe Anzeige und Abbruch mit einem kurzen Satz. Aktiviere unter **Allgemein** die Option **Im Hintergrund aktiv**. Jetzt bleibt Spokello nach dem Schließen des Fensters für Diktate erreichbar. Sichere oder verwirf ein laufendes Meeting zuerst. Das App-Menü öffnet dieselbe Instanz wieder. **Spokello beenden** oder `Strg+Q` beendet auch die Hintergrundarbeit.

Ein direkter Start mit `whisperless-gtk --background` öffnet kein Hauptfenster. Ein erneuter Aufruf blendet ein bereits offenes Fenster nicht aus. Das ist der GTK-Prozess der angemeldeten Sitzung. Ohne grafische Sitzung und Benutzer-D-Bus ist dieser Dienst nicht für den Systemstart vorgesehen. Der Start allein nimmt kein Diktat auf. Die Option **Updates automatisch laden** gilt auch für den Hintergrundbetrieb.

| Wunsch | Aufruf |
| --- | --- |
| Fenster öffnen oder zurückholen | `whisperless-gtk` |
| Eine Notiz oder die Meeting-Ansicht öffnen | `whisperless-gtk --note` oder `whisperless-gtk --meetings` |
| Desktop-Aufnahme abbrechen | `whisperless-gtk --cancel` |
| Desktop beenden | `whisperless-gtk --quit` |
| CLI prüfen | `whisperless-cli --version` oder `spokello --help` |

### Bei der Anmeldung starten

Wähle **genau einen** der drei Wege. Für den manuellen Start über das App-Menü kannst du alle drei weglassen.

**1. In der App.** Aktiviere **Allgemein → Bei Anmeldung starten**, wenn deine Sitzung [XDG-Autostart](https://specifications.freedesktop.org/autostart/latest/) verarbeitet. Spokello verwaltet dafür nur den eigenen Eintrag `app.whisperless.Background.desktop` im persönlichen Autostart-Verzeichnis. Der Schalter steuert weder die systemd-Unit noch Hyprland-Dateien. Zum Rückgängigmachen den Schalter wieder ausschalten.

**2. Als systemd-Benutzerdienst.** [Aktuelles Hyprland und UWSM](https://wiki.hypr.land/configuring/extra/systemd/) können `graphical-session.target` bereitstellen. Prüfe im angemeldeten Desktop mit `systemctl --user is-active graphical-session.target`, ob das Target aktiv ist. Der Benutzermanager braucht die Anzeige und unter Hyprland die aktuelle Instanzkennung. Beende eine manuell gestartete App zuerst vollständig. Speichere laufende Arbeit. Führe dann ohne `sudo` aus.

```sh
systemctl --user daemon-reload
systemctl --user enable --now whisperless.service
systemctl --user is-active whisperless.service
```

Bei `active` ist der Dienst gestartet. Für einen einzelnen Start ohne Autostart genügt `systemctl --user start whisperless.service`. Eine bereits manuell geöffnete App bleibt eigenständig. In diesem Fall kann die Unit inaktiv sein, obwohl Spokello läuft. Bei Problemen prüfe `systemctl --user status whisperless.service` und die Sitzung. Unter Hyprland müssen `WAYLAND_DISPLAY` und `HYPRLAND_INSTANCE_SIGNATURE` auch für den Dienst verfügbar sein. Verwende bei fehlender Sitzungsumgebung den direkten Start unten. Zum Abschalten nach dem Sichern offener Arbeit `systemctl --user disable --now whisperless.service` ausführen.

**3. Direkt in Hyprland.** Sichere die persönliche Startdatei, die deine [Lua-Konfiguration](https://wiki.hypr.land/configuring/core/autostart/) lädt. Bei Omarchy kann dies das Modul `hypr.autostart` sein. Ergänze den folgenden Block genau einmal.

```lua
hl.on("hyprland.start", function()
    hl.exec_cmd("/usr/bin/whisperless-gtk --background")
end)
```

Nur bei einer älteren Hyprlang-Konfiguration mit `.conf` verwende stattdessen `exec-once = /usr/bin/whisperless-gtk --background`. Prüfe `hyprctl configerrors`. Der Start greift bei der nächsten Anmeldung. Zum Entfernen nimm ausschließlich deinen eigenen Eintrag zurück. Das Paket ändert keine Hyprland-Dateien.

### Desktop aktualisieren oder entfernen

Spokello sucht bei aktivierter Automatik beim Start und etwa alle sechs Stunden nach [Updates](UPDATES.md). Du kannst unter **Allgemein** auch **Prüfen** wählen. Für öffentliche Downloads ist keine Anmeldung bei GitHub erforderlich. Bei einer neueren Ausgabe prüft die App das signierte Manifest und lädt das passende Paket. Wähle **Installieren** und bestätige den Systemdialog. Dafür müssen Polkit und ein grafischer Anmeldeagent verfügbar sein.

Beende Aufnahmen und sichere offene Notizen sowie Meetings. Für ein manuelles Update beende Spokello, installiere das nächste geprüfte Desktop-Paket mit `sudo pacman -U ./DATEI.pkg.tar.zst` und starte es wieder über denselben Weg. Ältere reine CLI-Pakete mit dem Namen `whisperless` würden den Desktop ersetzen. Das aktuelle separate CLI-Paket heißt `whisperless-cli`. Für die Deinstallation schalte zuerst den gewählten Autostart aus, beende die App und führe `sudo pacman -R whisperless` aus. Benutzerdateien und Schlüsselbund bleiben separat erhalten.

## Kommandozeile und separates CLI-Archiv

Das zusätzliche Paket `whisperless-cli` enthält nur die Terminalversion. Es wird für den Desktop nicht benötigt. Das vollständige Paket `whisperless` liefert beide Programme.

Die folgenden Abschnitte beschreiben die CLI. Mit dem Desktop-Paket kannst du `whisperless` für die bisherigen Befehle wie `spokello mic test` weiterverwenden. `spokello cancel` betrifft die CLI, `whisperless-gtk --cancel` die GTK-App. Lege die Beispielkürzel der CLI nur an, wenn du sie zusätzlich brauchst und keine Belegung mit der App kollidiert.

### Arch-Archiv ohne Compiler

Wenn du das [CLI-Archiv selbst erstellt hast](ARCH-LINUX.md#arch-archiv-einzeln-erzeugen), brauchst du auf dem Zielrechner weder Rust noch Python. Vergleiche vor dem Entpacken die SHA-256-Prüfsumme mit dem Wert vom Build-Rechner. Entpacke das Archiv im eigenen Benutzerkonto. Die Lizenzhinweise für die Rust-Pakete findest du in `ThirdPartyNotices.txt`. Öffne im entpackten Ordner ein Terminal und installiere ohne `sudo`.

```sh
./scripts/install.sh --prebuilt
```

Die CLI liegt anschließend unter `$HOME/.local/bin/whisperless`. Ist der Ordner nicht im Suchpfad, verwende in den folgenden Befehlen `"$HOME/.local/bin/whisperless"` statt `whisperless`.

### Benötigte Pakete

Ein aktuelles Arch Linux mit glibc ab 2.39 und OpenSSL 4 ist vorgesehen. Benötigt werden `pipewire-audio` mit einer laufenden PipeWire-Sitzung, ein Sitzungsmanager wie WirePlumber, `openssl` und `ca-certificates`. Für Cloud-Schlüssel benötigst du zusätzlich `libsecret` mit entsperrbarem Secret Service. Spokello prüft die Sitzung über `loginctl` aus `systemd` und unter Hyprland zusätzlich über [`hyprctl` aus dem Paket `hyprland`](https://archlinux.org/packages/extra/x86_64/hyprland/files/). Zum Kopieren unter Wayland brauchst du `wl-clipboard` ab 2.3. Für sichtbare Desktopmeldungen sind `libnotify` und ein Benachrichtigungsdienst nötig. Auf Omarchy ist vieles davon vorinstalliert. Der Desktop benötigt außerdem GTK 4 und GTK4 Layer Shell.

Fehlt eine Bibliothek, nutze die reguläre Systemaktualisierung oder den nativen Bau aus dem Quellcode. Keine älteren Bibliotheken durch Umbenennen oder Links ersetzen.

Für `--copy` prüft Spokello vorab, ob der Wayland-Socket vorhanden ist und `/usr/bin/wl-copy --help` die [Option `--sensitive`](https://github.com/bugaevc/wl-clipboard/blob/v2.3.0/src/wl-copy.c#L104-L123) aufführt. Scheitert das Kopieren später trotzdem, gibt es in der CLI keinen Textverlauf zur Wiederherstellung. Wähle `--note` nur, wenn du das Ergebnis dauerhaft ablegen möchtest.

## Erst das Mikrofon testen

```sh
spokello --version
spokello mic test
```

Sprich fünf Sekunden lang. Der Pegel sollte sich bewegen. Dieser Test bleibt lokal, ohne Aufnahme auf der Festplatte und ohne Schlüssel.

Bei WirePlumber zeigt [`wpctl status --name`](https://man.archlinux.org/man/extra/wireplumber/wpctl.1.en) unter **Audio → Sources** die Namen an. Wähle ein Mikrofon und meide Monitorquellen des Desktop-Tons. Teste mit `spokello mic test --input NODE`. Ersetze `NODE` durch den Namen `node.name` oder die Seriennummer `object.serial` aus `wpctl inspect ID`. Die Nummer am Zeilenanfang ist die ID für `inspect`. Übernimm in Befehle und Kürzel nur Namen aus ASCII-Buchstaben, Ziffern und den Zeichen `.`, `_`, `:`, `-` ohne führendes Minus.

**Bei einem Sitzungsfehler** öffne ein Terminal direkt auf deinem entsperrten Omarchy-Desktop und prüfe die beiden Ausgaben.

```sh
loginctl show-session auto -p Id -p Active -p LockedHint --no-pager
hyprctl locked
```

Erwartet werden eine Kennung, `Active=yes`, `LockedHint=no` und bei [`hyprctl locked`](https://wiki.hypr.land/configuring/core/advanced-configuration/using-hyprctl/) genau `false`. Die zweite Abfrage gilt nur für Hyprland. Fehlt dort die aktuelle Instanz oder brauchen beide Prüfungen zusammen mehr als 300 ms, startet die Aufnahme nicht. Während der Aufnahme prüft Spokello etwa alle zwei Sekunden erneut. Beende jede Aufnahme vor dem Sperren oder Zuklappen.

## Lokal und ohne Schlüssel diktieren

Das öffentliche Desktop-Paket für 0.1.0 enthält den Helfer `/usr/lib/whisperless/whisper-cli`. Für eigene Builds oder die separate Kommandozeile ohne integrierten Helfer eignet sich das [Arch-Paket whisper-cpp](https://archlinux.org/packages/extra/x86_64/whisper-cpp/files/). Als weitere Pfade prüft Spokello `/usr/bin/whisper-cli` und `/usr/local/bin/whisper-cli`. Die Modelle lädst du nach Bedarf.

```sh
spokello models
spokello models download local/tiny
spokello dictate --copy --model local/tiny --languages de
```

`models` zeigt den Helfer und die verfügbaren Modelle an. Der erste Download lädt rund 32 MB von [Hugging Face](https://huggingface.co/ggerganov/whisper.cpp) und prüft Größe und SHA-256. Mit Strg+C kannst du ihn abbrechen. Nach dem Download funktioniert die Erkennung offline. Warte beim Diktieren auf **Aufnahme läuft.** und bestätige nach dem Sprechen mit Enter auf leerer Zeile.

**Bei jedem lokalen Start wieder `--model local/tiny` angeben.** Alternativen sind `local/base`, `local/small`, `local/medium` und `local/turbo`. `--live` und `--text-model` sind mit lokalen Modellen ausgeschlossen. Bei einem Fehler erfolgt kein Wechsel in die Cloud. Mit `spokello models remove local/tiny` entfernst du nur dieses Modell.

## Ein Cloud-Diktat im Terminal

Cloud-Diktate übertragen Ton an den ausgewählten Anbieter und können Kosten verursachen. Ohne Modellangabe ist OpenAI eingestellt. Gib deinen Schlüssel ausschließlich in die verdeckte Eingabe im Terminal ein. Enter bestätigt, Escape bricht ab.

```sh
spokello key set
```

Zur Auswahl stehen außerdem Groq, Mistral, Deepgram, ElevenLabs und xAI. `spokello --help` zeigt alle Modell-IDs. Für Deepgram etwa `spokello key set deepgram/nova-3` verwenden. Alle Modelle eines Anbieters teilen sich einen Eintrag im Secret Service. Eine neue Eingabe ersetzt den bisherigen Schlüssel dieses Anbieters nach erfolgreicher Leseanfrage.

**Bei ElevenLabs** prüft Spokello vor dem Speichern lediglich, ob es die Modellliste abrufen kann. Das kann auch mit einem ungültigen Schlüssel gelingen. Ob Scribe den Schlüssel akzeptiert, zeigt erst ein Diktat. Dabei können Kosten entstehen. Bei Deepgram und xAI fragt Spokello den Schlüsselstatus ab, bei OpenAI, Groq und Mistral das gewählte Modell.

**Die Mikrofonwahl gilt nur für einen Aufruf.** Für das zuvor getestete Gerät ergänze hier und bei jedem weiteren Start wieder `--input NODE`. Ohne diese Option gilt die Standardquelle.

```sh
spokello dictate --copy
```

Warte auf **Aufnahme läuft.** Sprich einen kurzen Satz ohne vertrauliche Angaben. Drücke **Enter auf leerer Zeile**. Mit **Strg+C** brichst du ab. Nach der Erfolgsmeldung in ein leeres Textfeld klicken und den Text selbst einfügen. Kontrolliere Namen, Zahlen und Verneinungen, bevor du den Text verwendest.

| Wunsch | Befehl |
| --- | --- |
| Deepgram verwenden und den Text lokal gliedern | `spokello dictate --copy --model deepgram/nova-3` |
| Deepgram verwenden und das Transkript zusätzlich an OpenAI geben | `spokello dictate --copy --model deepgram/nova-3 --text-model gpt-6-luna` |
| Wortlaut beibehalten | `spokello dictate raw --copy` |
| KI-Auftrag als Notiz speichern | `spokello dictate prompt --note` |
| Bereits während des Sprechens übertragen | `spokello dictate --copy --live` |
| Aktivität und lokalen OpenAI-Eintrag prüfen | `whisperless status` |
| Aktivität und lokalen Deepgram-Eintrag prüfen | `whisperless status --model deepgram/nova-3` |
| Laufendes Diktat von einem zweiten Terminal aus abbrechen | `spokello cancel` |
| Notizen ansehen oder Statistik abrufen | `whisperless notes` oder `whisperless stats` |

Bei `dictate` bleiben Eingabe, Ausgabe und Fehlerausgabe am aktiven Terminal. Frühes Enter, eine nicht leere Zeile oder acht Minuten ohne Bestätigung brechen ab. Ein grafischer Fensterwechsel stoppt die Aufnahme nicht zuverlässig. Im Live-Modus kann ein Abbruch schon übertragene Daten nicht zurückholen.

### Optionen für ein einzelnes Diktat

Ohne Modusangabe gilt für `dictate`, `press`, `toggle` und `release` der Modus `standard`. Ist die Textbearbeitung fehlgeschlagen oder könnte sie Inhalte verändern, bleibt das ursprüngliche Diktat mit möglicher lokaler Gliederung erhalten. `raw` behält den erkannten Wortlaut. Die Modi `corrected` und `prompt` bleiben verfügbar.

Bei `dictate`, `press` und `toggle` gelten die Optionen vom Start bis zum Ende dieses Diktats. Beim zweiten Druck auf eine Umschalttaste lässt sich der Privatmodus für die laufende Aufnahme nicht nachholen.

| Option | Wirkung |
| --- | --- |
| `--private` | Zählt weder Wörter noch Diktate. Die gewählte Cloud-Verarbeitung bleibt aktiv. `--copy` ersetzt die Zwischenablage, `--note` speichert weiterhin dauerhaft. |
| `--languages de,en` | Deutsch und Englisch sind voreingestellt. Eine einzelne Sprache wie `de`, mehrere Kürzel ohne Leerzeichen oder `auto` für die automatische Erkennung sind möglich. Alle Kürzel zeigt `spokello --help`. |
| `--model MODELL` | Ton nach dem Loslassen oder Bestätigen lokal oder beim gewählten Anbieter verarbeiten. Standard ist OpenAIs `gpt-transcribe`. Modell-IDs anderer Anbieter enthalten ein Präfix wie `groq/` oder `deepgram/`. |
| `--live` | Ton bereits während des Sprechens an OpenAIs `gpt-live-transcribe` übertragen. Schließt `--model` aus. |
| `--text-model MODELL` | Nur für `standard`, `corrected` und `prompt`. Bei OpenAI ist `gpt-6-luna` voreingestellt. Alternativ `gpt-6.2-sol` oder `gpt-6.3-astra`. |

**Bei anderen Cloud-Anbietern bleibt die anschließende Gliederung lokal.** Erst mit `--text-model` erhält OpenAI zusätzlich das Transkript zur Textbearbeitung. Das kann weitere Kosten verursachen. Die CLI prüft in diesem Fall vor der Aufnahme beide Schlüsseleinträge. Fehlt der Zugang zu einem der benötigten Schlüssel, startet das Mikrofon nicht.

Ein Beispiel für ein deutsches Diktat ohne Statistik mit bewusst gewähltem Dateimodell.

```sh
spokello dictate raw --copy --private --languages de --model gpt-transcribe
```

## Tastenkürzel unter Omarchy und Hyprland

Richte die Kürzel erst nach einem erfolgreichen Terminaldiktat mit der installierten Version ein. Prüfe vorhandene Belegungen und die Sichtbarkeit von [Desktopmeldungen](https://man.archlinux.org/man/extra/libnotify/notify-send.1.en).

```sh
hyprctl binds
notify-send --transient --expire-time=2000 Spokello "Meldungen sichtbar"
```

Bleibt die Meldung aus, verwende vorerst `dictate`. Die vorgeschlagenen Tasten wirken global und können App-Funktionen wie F11 für Vollbild verdrängen. Wähle bei Konflikten freie Tasten. Verwende nur einen der folgenden Blöcke und pro Modus nur eine Halte-Taste.

| Taste | Bedienung |
| --- | --- |
| F7 | Halten für den Standardmodus |
| F8 | Halten für den ursprünglichen Wortlaut |
| F9 | Freisprechen im Standardmodus starten, erneut drücken zum Beenden |
| F10 | Halten für einen KI-Auftrag |
| F11 | Abbrechen |

Die Beispiele verwenden `/usr/bin/whisperless-cli` aus dem Pacman-Paket. Bei einer Installation im Benutzerkonto passe den Programmpfad an. Mit `--copy` landet der Text in der Zwischenablage. Ohne Modellangabe geht der Ton an OpenAI. Für lokale Erkennung ändere `options` in `" --copy --model local/tiny"`. In der älteren Konfiguration ergänze jede Zeile mit `--copy` um `--model local/tiny`.

**Beim Loslassen oder zweiten Druck beginnt die Verarbeitung.** Bleibt das Stoppsignal aus, verarbeiten diese Kürzel nach acht Minuten automatisch. Bei Unsicherheit gleich F11 drücken oder im Terminal `spokello cancel` eingeben und mit `whisperless status` prüfen, ob die Aufnahme beendet ist.

### Aktuelle Lua-Konfiguration

Sichere die von deiner Konfiguration geladene Datei für Tastenkürzel, zum Beispiel `bindings.lua`. Füge den Block am Ende ein. Für ein festes Mikrofon ergänze `options` um ` --input NODE` mit deinem Gerätenamen. Behalte das führende Leerzeichen bei. [`release = true`](https://wiki.hypr.land/configuring/core/binds/flags/) beendet das Halten beim Loslassen.

```lua
-- Spokello
do
    local app = '/usr/bin/whisperless-cli '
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
-- Ende Spokello
```

<details>
<summary>Ältere Konfiguration mit bindings.conf</summary>

Verwendest du eine ältere Konfiguration, die `bindings.conf` lädt, sichere diese Datei und ergänze dort ausschließlich den folgenden [Hyprlang-Block](https://wiki.hypr.land/0.54.0/configuring/binds/). Ändere bei jeder Halte-Taste beide Zeilen. Für ein festes Mikrofon hänge `--input NODE` an jede Zeile mit `--copy` an.

```ini
# Spokello
bind  = , F7,  exec, /usr/bin/whisperless-cli press standard --copy
bindr = , F7,  exec, /usr/bin/whisperless-cli release standard
bind  = , F8,  exec, /usr/bin/whisperless-cli press raw --copy
bindr = , F8,  exec, /usr/bin/whisperless-cli release raw
bind  = , F9,  exec, /usr/bin/whisperless-cli toggle standard --copy
bind  = , F10, exec, /usr/bin/whisperless-cli press prompt --copy
bindr = , F10, exec, /usr/bin/whisperless-cli release prompt
bind  = , F11, exec, /usr/bin/whisperless-cli cancel
# Ende Spokello
```

</details>

### Prüfen und zurücknehmen

1. Speichere die Datei. Lade bei Bedarf mit [`hyprctl reload`](https://wiki.hypr.land/configuring/core/advanced-configuration/using-hyprctl/) neu. Prüfe `hyprctl configerrors` und `hyprctl binds`. Hinterlege weder Schlüssel noch private Texte in der Konfiguration.
2. Prüfe zuerst den Abbruch. Drücke F9 einmal, warte auf **Aufnahme läuft.** und drücke F11. Kontrolliere mit `whisperless status`, dass das Diktat inaktiv ist. Ein unbestätigter Abbruch kann neue Starts für zwei Sekunden sperren.
3. Halte F8 und sprich nach der Meldung einen kurzen Satz. Lass die Taste los und prüfe die Kopiermeldung. Prüfe danach F7 und F10 sowie zweimaliges Drücken von F9. Bei fehlender Rückmeldung brich im Terminal ab.
4. **Zum Entfernen** beende zuerst jede Aufnahme. Lösche nur deine eigenen Zeilen von `Spokello` bis `Ende Spokello`. Lade die Konfiguration erneut und kontrolliere die Belegungen.

## Lokale Daten und Entfernen

Die CLI zählt standardmäßig Wörter und Diktate. Mit `--private` entfällt die Zählung für dieses Diktat. Es gibt keinen automatischen Textverlauf und keine Tondateien. `--note` speichert die Notiz dauerhaft in der lokalen SQLite-Datei. Diese ist durch Dateirechte geschützt und nicht zusätzlich verschlüsselt. Sie liegt unter `$XDG_DATA_HOME/whisperless/` oder `$HOME/.local/share/whisperless/`. Zwischenablageverwalter können kopierten Text aufbewahren. GTK und CLI nutzen dieselbe lokale Linux-Bibliothek. Die App kann nach deiner Wahl Verlauf und Audio aufbewahren. Bei abweichender Aufbewahrung oder vorhandenem Verlauf verweigert die CLI den Bibliothekszugriff und lässt diese Einstellungen bestehen.

Beende laufende Diktate vor einem Update. Die folgenden Dateischritte gelten nur für das Arch-Archiv. Verwende im neuen vertrauenswürdigen Paket `./scripts/install.sh --prebuilt --update`. Bei abweichender lokaler Prüfsumme bleibt die vorhandene Installation erhalten.

Zum Entfernen des lokalen OpenAI-Schlüssels zuerst `spokello key remove` ausführen. Für andere Anbieter jeweils eine zugehörige Modell-ID angeben, zum Beispiel `spokello key remove --model deepgram/nova-3`. Das entfernt den gemeinsamen Eintrag aller Modelle dieses Anbieters. Den Schlüssel bei Bedarf zusätzlich beim jeweiligen Anbieter widerrufen. Bei der Installation aus dem separaten Archiv entferne danach nur die eigenen Dateien `whisperless` und `.whisperless.sha256` aus `$HOME/.local/bin/`. Sichere zuvor benötigte Notizen. Das Datenverzeichnis bleibt separat erhalten.
