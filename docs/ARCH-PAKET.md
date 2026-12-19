# Whisperless für Arch Linux und Omarchy

**Vorabversion 0.1.0-alpha.6 · x86-64 · Terminal und Tastenkürzel**

Whisperless nimmt ein Diktat auf und legt den Text wahlweise in die Wayland-Zwischenablage oder in eine eigene Notiz. Du fügst ihn selbst ein. Das Programm sendet keine Nachricht und öffnet keine fremden Fenster. Das Paket wurde auf einem Mac für Linux gebaut. Die Prüfung auf einem echten Arch-Rechner steht noch aus.

## Mit Pacman oder im Benutzerkonto

Das native Paket `whisperless-0.1.0alpha.6-1-x86_64.pkg.tar.zst` installiert die CLI unter `/usr/bin/whisperless`. Vergleiche vor der Installation die SHA-256-Prüfsumme mit dem unabhängig erhaltenen Wert. Installiere das geprüfte Paket mit `sudo pacman -U ./whisperless-0.1.0alpha.6-1-x86_64.pkg.tar.zst`. Verlangt deine Paketverwaltung eine Signatur, verwende das Archiv und lasse die Signaturregeln unverändert. Die Befehle für Updates und Entfernen im Benutzerkonto gelten nur für das Archiv. Nutze für das native Paket ausschließlich die Paketverwaltung. Die Dokumente liegen unter `/usr/share/doc/whisperless/`.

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

Die Linux-Vorschau zählt standardmäßig Wörter und Diktate. Mit `--private` entfällt die Zählung für dieses Diktat. Es gibt keinen automatischen Textverlauf und keine Tondateien. `--note` speichert die Notiz dauerhaft in der lokalen SQLite-Datei. Diese ist durch Dateirechte geschützt und nicht zusätzlich verschlüsselt. Sie liegt unter `$XDG_DATA_HOME/whisperless/` oder `~/.local/share/whisperless/`. Zwischenablageverwalter können kopierten Text aufbewahren. Verwende eine eigene Linux-Bibliothek.

Beende laufende Diktate vor einem Update. Die folgenden Dateischritte gelten nur für das Arch-Archiv. Verwende im neuen vertrauenswürdigen Paket `./scripts/install.sh --prebuilt --update`. Bei abweichender lokaler Prüfsumme bleibt die vorhandene Installation erhalten.

Zum Entfernen des lokalen OpenAI-Schlüssels zuerst `whisperless key remove` ausführen. Für andere Anbieter jeweils eine zugehörige Modell-ID angeben, zum Beispiel `whisperless key remove --model deepgram/nova-3`. Das entfernt den gemeinsamen Eintrag aller Modelle dieses Anbieters. Den Schlüssel bei Bedarf zusätzlich beim jeweiligen Anbieter widerrufen. Entferne danach nur die eigenen Dateien `whisperless` und `.whisperless.sha256` aus `~/.local/bin/`. Sichere zuvor benötigte Notizen. Das Datenverzeichnis bleibt separat erhalten.
