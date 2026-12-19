[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/UPDATES.md)

# Updates über GitHub

**[Desktop Alpha 9](https://github.com/richard-skn/whisperless/releases/tag/v0.1.0-alpha.9)** ist öffentlich verfügbar. Die Desktop-App lädt Updates ab Alpha 8 ohne GitHub-Konto oder Kommandozeilenwerkzeug. Von älteren Ausgaben wechselst du einmal per [manueller Installation](INSTALLATION.md). Auf [Android](ANDROID.md#app-updates) ist Alpha 8 die aktuelle Ausgabe.

## Ohne Anmeldung aktualisieren

Sichere wichtige Notizen und öffne **Allgemein**. Falls ein zusätzlicher GitHub-Zugriff aktiviert ist, schalte ihn für die öffentlichen Releases aus. Starte dann die Suche.

| System | Schalter ausschalten | Suche starten |
| --- | --- | --- |
| macOS, Alpha 8 | **Privater GitHub-Zugriff** | **Jetzt prüfen** |
| macOS, Alpha 9 | **Updates → … → Privater Zugriff über GitHub CLI** | **Jetzt prüfen** |
| Linux und Windows, Alpha 8 | **Privates GitHub-Repository** | **Prüfen** |
| Linux und Windows, Alpha 9 | **Privater GitHub-Zugriff** | **Prüfen** |

Bei aktivierter Automatik prüft die Desktop-App beim Start und etwa alle sechs Stunden die [Releases von Whisperless](https://github.com/richard-skn/whisperless/releases). GitHub erlaubt öffentliche Abrufe der [Release-Liste](https://docs.github.com/en/rest/releases/releases#list-releases) und der [Paketdateien](https://docs.github.com/en/rest/releases/assets#get-a-release-asset) ohne Anmeldung. Ein Commit oder ein Tag allein startet kein Update.

Veröffentlichte Vorabversionen zählen mit. Ein Entwurf wird übersprungen. Wenn ein Update fehlt, prüfe die Internetverbindung und die Systemzeit. Vergleiche außerdem System und Prozessor mit den [verfügbaren Paketen](INSTALLATION.md).

## Was beim Aktualisieren passiert

| System | Verhalten |
| --- | --- |
| [macOS, Apple Silicon](BUILD.md) | Die App lädt das direkte App-ZIP. Bei aktivierter Automatik wird die geprüfte App beim Beenden ausgetauscht, sofern die aktuelle Installation in `/Applications` oder im persönlichen Programme-Ordner sicher beschreibbar ist. Bei fehlenden Rechten oder nach einer fehlgeschlagenen Installation bleibt der manuelle Weg über den Installer. macOS kann erneut nach Freigaben fragen. |
| [Arch und Omarchy](ARCH-PAKET.md), [Debian und Fedora](LINUX.md) auf x86_64 | Die paketierte GTK-App lädt im Hintergrund. **Installieren** öffnet die systemeigene Freigabe über Polkit. Ohne grafischen Polkit-Agenten kannst du das geprüfte Paket mit dem Paketmanager installieren. Beende Whisperless nach dem Wechsel und öffne es erneut. Der getrennte CLI-Build hat keinen Updater. |
| [Windows x64](WINDOWS.md) | Der Installer läuft im eigenen Benutzerkonto. Bei aktiver Automatik wird er beim regulären Beenden gestartet, sofern die App nicht beschäftigt ist. Alternativ **Installieren** wählen. Der Installer wartet auf das Prozessende und bricht bei einer blockierten App ab. |
| [Android ab 12](ANDROID.md) | Android bleibt auf Alpha 8. Es gibt keine APK für Alpha 9. Die App prüft beim Start und planmäßig etwa alle zwölf Stunden bei verfügbarem Netz und ausreichendem Akku. Android bestimmt den tatsächlichen Zeitpunkt. Eine Installation erfordert deine Bestätigung. |

Das bloße Schließen des Fensters kann Whisperless im Hintergrund lassen. Beende auf dem Mac zuerst alle weiteren laufenden Kopien. Wähle in der zu aktualisierenden App **Whisperless → Whisperless beenden** oder drücke <kbd>⌘</kbd>&nbsp;<kbd>Q</kbd>. Die Update-Einstellung ist von **Bei Anmeldung starten** unabhängig. Wenn du die automatische Prüfung abschaltest, bleibt die manuelle Suche verfügbar.

## Vertrauenskette und Grenzen

- Die [Desktop-Implementierung](../crates/core/src/update/github.rs) berücksichtigt bis zu 20 Einträge der [GitHub Release-API](https://docs.github.com/en/rest/releases/releases#list-releases), Android bis zu zehn. Entwürfe bleiben außen vor. Der Desktop-Kern überspringt Releases ohne Paket für das eigene System. Ein vorhandenes passendes Paket braucht den vollständigen Signaturnachweis. Auch Alpha-, Beta- und RC-Versionen kommen infrage. Versionsnummer und Build müssen gegenüber der installierten App steigen.
- [GitHub Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases) stellt die Downloads bereit. Die Sichtbarkeit von Quellcode und [Historie](VERSIONIERUNG.md#vor-einer-öffentlichen-freigabe) gilt für das gesamte Repository.
- Der [Rust-Kern](../crates/core/src/update.rs) und [Android](../android/src/app/whisperless/android/UpdateRelease.java) prüfen die unveränderten Bytes von `Whisperless-Update-v1.json` mit der abgetrennten DER-Signatur `Whisperless-Update-v1.sig`. Der öffentliche [P-256-Schlüssel](../updates/publisher.b64) gehört zur App. Eine auf GitHub geänderte SHA-256-Datei allein berechtigt zu keiner Installation.
- Das Manifest enthält Schema 1, Version, Buildnummer, Ablaufzeit in Unix-Sekunden und je Plattform Dateiname, Größe und SHA-256. Der Tag lautet `v<Version>`. Nach 90 Tagen läuft der Katalog ab. Gerätezeit und Ablaufdatum müssen stimmen. Ein neuer signierter Katalog für unveränderte Pakete darf deren Inhalt oder Version nicht ändern. Ein verändertes Paket erhält stets eine neue Version und Buildnummer.
- Ein vollständiger Download wird vor der Übergabe erneut geprüft. [Linux](../crates/core/src/update/linux.rs) übergibt die Daten an die installierte App mit Systemfreigabe. Sie prüft die Signatur selbst und ruft den zum Paketmarker gehörenden Paketmanager mit festgelegten Argumenten auf. Abweichende Eigentümer oder Paketversionen führen zum Abbruch. Systemrichtlinien für Paketsignaturen gelten weiter. Das Manifest ersetzt keine Distributionssignatur, Apple-Notarisierung oder Windows-Authenticode-Signatur.
- Der [Update-Cache](../crates/core/src/update/cache.rs) sperrt parallele Zugriffe, räumt eigene unvollständige Übertragungen auf und entfernt ersetzte, eindeutig zuordenbare alte Pakete. Manipulierte Daten werden nicht installiert. Bei einem beschädigten Download kann der nächste erfolgreiche signierte Abruf die Paketdatei wiederherstellen. Die App löscht weder beliebige Dateien gleichen Namens noch Downloads, Notizen, Sprachmodelle oder manuell aufbewahrte Installer.
- Wenn der Speicherplatz knapp ist, beende die App. Prüfe den freien Platz und die Zugriffsrechte im Update-Ordner des Benutzerkontos. Lass Bibliothek, Notizen und Sprachmodelle unverändert. Verwende bei einer dauerhaft fehlgeschlagenen Prüfung den [manuellen Installationsweg](GITHUB-INSTALLATION.md).

## Nur macOS bereitstellen

Baue den geprüften Stand gemäß [Mac-Build](BUILD.md). Übergib zum Signieren ausschließlich einen absoluten Pfad zu einer externen, nur für den Eigentümer lesbaren Schlüsseldatei. Die nachfolgenden Aufrufe führen keine GitHub-Veröffentlichung aus.

```sh
./scripts/package.sh release
./scripts/prepare-macos-release.sh "$SIGNIERSCHLUESSEL"
```

Der [Paketierer](../scripts/prepare-macos-release.sh) prüft DMG, Installer und direktes App-ZIP. In einem neuen Verzeichnis `dist/Whisperless-<Version>-macOS` landen ausschließlich diese sechs Dateien.

| Datei | Zweck |
| --- | --- |
| `Whisperless-<Version>.dmg` und `.dmg.sha256` | Manuelle Installation und Prüfsumme |
| `Whisperless-<Version>-macos-arm64.zip` und `.zip.sha256` | Direkter Austausch der App und Prüfsumme |
| `Whisperless-Update-v1.json` und `Whisperless-Update-v1.sig` | Signierter Katalog mit dem Eintrag `macos-arm64` |

Der Herausgeberschlüssel signiert den Katalog des Updaters. Apples [Developer-ID-Signatur und Notarisierung](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) sind eigene Schritte. Die aktuelle Alpha verwendet eine lokale Ad-hoc-Signatur. Ein fremder Mac kann den Start einer heruntergeladenen App blockieren.

Der Paketierer vergleicht die Quellprüfsumme und schützt vorhandene Ausgaben vor dem Überschreiben. Stelle die sechs Dateien gemeinsam unter dem zugehörigen Tag `v<Version>` bereit. Wähle die Dateien einzeln aus. Der übrige Buildordner kann lokale Arbeitsstände enthalten.

## Pakete zusammenstellen und offline signieren

Der Katalog von **Alpha 9** umfasst die fünf Desktop-Pakete. Die Skripte erzeugen und prüfen Dateien lokal. Die [Veröffentlichung](VERSIONIERUNG.md#vor-einer-öffentlichen-freigabe) erfolgt getrennt.

| Plattform im Katalog | Dateiname für Build 9 |
| --- | --- |
| `macos-arm64` | `Whisperless-0.1.0-alpha.9-macos-arm64.zip` |
| `arch-x86_64` | `whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst` |
| `debian-x86_64` | `whisperless_0.1.0-alpha.9-1_amd64.deb` |
| `fedora-x86_64` | `whisperless-0.1.0-alpha.9-1.x86_64.rpm` |
| `windows-x86_64` | `Whisperless-0.1.0-alpha.9-windows-x86_64.exe` |

1. Baue die Pakete nach den Anleitungen für [macOS](BUILD.md), [Arch](ARCH-LINUX.md#desktop-paket-selbst-bauen), [Debian und Fedora](LINUX.md) sowie [Windows](WINDOWS.md). Nur das direkte Mac-ZIP enthält `Whisperless.app` im Stammverzeichnis. DEB und RPM verwenden intern `~` für die Vorabversion. Die [Dateinamen bei GitHub](https://docs.github.com/en/rest/releases/assets#upload-a-release-asset) enthalten dafür einen Bindestrich.
2. Kopiere die fünf Dateien mit den zugehörigen `.sha256`-Dateien in einen eigenen Ordner. Bei Übernahme aus dem Mac-Verzeichnis den reinen Mac-Katalog und dessen Signatur dort belassen. Prüfe Versionsangaben, Inhalte, Berechtigungen und Installation.
3. Den privaten Schlüssel außerhalb des Repositorys und des Ausgabeordners aufbewahren, nur für den Besitzer lesbar. Sichere ihn verschlüsselt und getrennt von der Android-Signaturidentität. Ein Schlüsselwechsel braucht einen vorbereiteten Übergang oder eine neue Vertrauensprüfung bei der manuellen Installation.
4. Zum Signieren dienen Python 3.9 oder neuer, OpenSSL und bsdtar. Die Variablen enthalten absolute Pfade. Der zweite Befehl prüft Katalog, Ablaufdatum und die fünf Paketdateien ohne privaten Schlüssel.

```sh
python3 -I -B scripts/sign-updates.py "$PAKETORDNER" --desktop-only --key "$SIGNIERSCHLUESSEL"
python3 -I -B scripts/sign-updates.py "$PAKETORDNER" --desktop-only --verify
```

5. Für die drei System-ZIPs lege auch DMG und Installer-ZIP mit ihren Prüfsummen in den Paketordner. Der Ausgabeordner muss neu sein.

```sh
python3 -I -B scripts/package-installers.py "$PAKETORDNER" "$AUSGABEORDNER" --desktop-only
```

6. Vergleiche vor der Freigabe Dateinamen, Größen und Prüfsummen. Gib nur die vorgesehenen Dateien frei. Schlüssel und Anmeldedaten gehören nicht ins Release. Kontrolliere die öffentlichen Downloads anschließend ohne Anmeldung. Falls ein Paket korrigiert werden muss, erhält es eine neue Version und Buildnummer.

### Andere Zusammenstellungen

`--macos-only` wählt das einzelne Mac-Paket. Ohne Auswahl verlangt das Skript alle sechs Ziele einschließlich Android. Dafür braucht die APK-Prüfung das Android SDK mit Build Tools 36.0.0 unter `ANDROID_HOME` und ein passendes JDK. Die APK muss dem [hinterlegten Android-Zertifikat](../updates/android-cert.sha256) entsprechen. Für Alpha 9 gibt es keine APK. Die [Android-Version](ANDROID.md) bleibt auf Alpha 8.
