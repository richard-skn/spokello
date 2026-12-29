[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/UPDATES.md)

# Updates über GitHub

**Umstieg von der Alpha-Version** · Sichere wichtige Notizen und beende die bisherige App. Installiere [0.1.6 für macOS](https://github.com/richard-skn/spokello/releases/tag/v0.1.6) oder [0.1.3 für Windows und Linux](https://github.com/richard-skn/spokello/releases/tag/v0.1.3) einmal von Hand über die vorhandene Installation. Die Alpha-Versionen kennen noch die alten Paketnamen. Auf dem Mac übernimmt der Installer im DMG den Wechsel nach deiner Bestätigung. Unter Windows und Linux nimmst du das Paket für dein bisheriges System. Lass die bisherigen Datenordner bestehen.

**Erster Start auf dem Mac** · Zeigt Spokello „Schlüssel fehlt“, prüfe zuerst, ob [macOS erneut um Zugriff auf den Schlüsselbund bittet](https://support.apple.com/de-de/guide/keychain-access/kyca1331/mac). Vergleiche den App-Namen und den angeforderten Eintrag, bevor du entscheidest. Ein Eintrag mit dem bisherigen Namen kann zu deiner Installation gehören. Öffne anschließend **Anbieter**, um den Status zu prüfen.

Wenn du das Wörterbuch bereits mit Codex oder einem anderen MCP-Client nutzt, aktualisiere den [Pfad zum Helfer](WOERTERBUCH.md#codex-oder-einen-anderen-mcp-client-einbinden) in dessen Konfiguration.

## Ohne Anmeldung aktualisieren

Sichere wichtige Notizen und öffne **Allgemein**. Falls ein zusätzlicher GitHub-Zugriff aktiviert ist, schalte ihn für die öffentlichen Releases aus. Starte dann die Suche.

| System | Schalter ausschalten | Suche starten |
| --- | --- | --- |
| macOS, ab 0.1.2 | **Updates → … → Privater Zugriff über GitHub CLI** | **Jetzt prüfen** |
| Linux und Windows, ab 0.1.2 | **Privater GitHub-Zugriff** | **Prüfen** |

Bei aktivierter Automatik prüft die Desktop-App beim Start und etwa alle sechs Stunden die [Releases von Spokello](https://github.com/richard-skn/spokello/releases). GitHub erlaubt öffentliche Abrufe der [Release-Liste](https://docs.github.com/en/rest/releases/releases#list-releases) und der [Paketdateien](https://docs.github.com/en/rest/releases/assets#get-a-release-asset) ohne Anmeldung. Ein Commit oder ein Tag allein startet kein Update.

Stabile Installationen überspringen Entwürfe und Vorabversionen. Das gilt auch für eine höhere Versionsnummer mit dem Zusatz Alpha, Beta oder RC. Prüfe bei Problemen die Internetverbindung und die Systemzeit.

## Neu ab Desktop-Version 0.1.2

- Sobald der Download geprüft ist, erscheint die Version unten links über dem Status. **Jetzt neu starten** installiert das Update auf Mac und Windows und öffnet Spokello wieder. Beim normalen Beenden bleibt die App geschlossen. Schließe Aufnahmen ab und sichere offene Entwürfe zuerst.
- Auf Linux wählst du zuerst **Installieren** und bestätigst den Systemdialog. Erst nach dem Paketwechsel erscheint **Jetzt neu starten**. Für den [Wechsel von `whisperless` zu `spokello`](LINUX.md#paketname-ab-012) ist einmalig der Paketmanager nötig.
- Beim ersten sichtbaren Öffnen einer neueren Version erscheint in der Übersicht ein schließbarer Hinweis mit der installierten Version und den wichtigsten Änderungen. Du findest sie weiterhin unter **Allgemein → Neu in Spokello**. Der Hinweis ist an die laufende Buildnummer gebunden. Bei älteren Versionen ohne gespeicherte Buildnummer dient ein bereits eingerichtetes Profil als Anhaltspunkt. Neue Profile erhalten keinen Erfolgshinweis.
- Die neue Schaltfläche erscheint ab Version 0.1.2. In 0.1.0 und 0.1.1 auf dem Mac installierst du ein bereits freigegebenes Update weiterhin durch vollständiges Beenden und erneutes Öffnen.

## Was beim Aktualisieren passiert

So werden Updates ab Version 0.1.2 installiert.

| System | Verhalten |
| --- | --- |
| [macOS, Apple Silicon](BUILD.md) | Die App lädt das direkte App-ZIP. Bei aktivierter Automatik wird die geprüfte App beim Beenden ausgetauscht, sofern die aktuelle Installation in `/Applications` oder im persönlichen Programme-Ordner sicher beschreibbar ist. Bei fehlenden Rechten oder nach einer fehlgeschlagenen Installation bleibt der manuelle Weg über den Installer. macOS kann erneut nach Freigaben fragen. |
| [Arch und Omarchy](ARCH-PAKET.md), [Debian und Fedora](LINUX.md) auf x86_64 | Die paketierte GTK-App lädt im Hintergrund. **Installieren** öffnet die systemeigene Freigabe über Polkit. Ohne grafischen Polkit-Agenten kannst du das geprüfte Paket mit dem Paketmanager installieren. Nach dem Wechsel wählst du **Jetzt neu starten**. Der getrennte CLI-Build hat keinen Updater. |
| [Windows x64](WINDOWS.md) | Der Installer läuft im eigenen Benutzerkonto. Bei aktiver Automatik wird er beim regulären Beenden gestartet, sofern die App nicht beschäftigt ist. Wähle **Jetzt neu starten**, um die App dabei wieder zu öffnen. Der Installer wartet auf das Prozessende und bricht bei einer blockierten App ab. |

Das bloße Schließen des Fensters kann Spokello im Hintergrund lassen. Beende auf dem Mac zuerst alle weiteren laufenden Kopien. Wähle in der zu aktualisierenden App **Spokello → Spokello beenden** oder drücke <kbd>⌘</kbd>&nbsp;<kbd>Q</kbd>. Die Update-Einstellung ist von **Bei Anmeldung starten** unabhängig. Wenn du die automatische Prüfung abschaltest, bleibt die manuelle Suche verfügbar.

## Vertrauenskette und Grenzen

- Die [Desktop-Implementierung](../crates/core/src/update/github.rs) berücksichtigt bis zu 20 Einträge der [GitHub Release-API](https://docs.github.com/en/rest/releases/releases#list-releases), Android bis zu zehn. Entwürfe bleiben außen vor. Der Desktop-Kern überspringt Releases ohne Paket für das eigene System. Ein vorhandenes passendes Paket braucht den vollständigen Signaturnachweis. Stabile Ausgaben akzeptieren nur reguläre Veröffentlichungen. Versionsnummer und Build müssen gegenüber der installierten App steigen.
- [GitHub Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases) stellt die Downloads bereit. Die Sichtbarkeit von Quellcode und [Historie](VERSIONIERUNG.md#vor-einer-öffentlichen-freigabe) gilt für das gesamte Repository.
- Der [Rust-Kern](../crates/core/src/update.rs) und [Android](../android/src/app/whisperless/android/UpdateRelease.java) prüfen die unveränderten Bytes von `Spokello-Update-v1.json` mit der abgetrennten DER-Signatur `Spokello-Update-v1.sig`. Der öffentliche [P-256-Schlüssel](../updates/publisher.b64) gehört zur App. Eine auf GitHub geänderte SHA-256-Datei allein berechtigt zu keiner Installation.
- Das Manifest enthält Schema 1, Version, Buildnummer, Ablaufzeit in Unix-Sekunden und je Plattform Dateiname, Größe und SHA-256. Der Tag lautet `v<Version>`. Nach 90 Tagen läuft der Katalog ab. Gerätezeit und Ablaufdatum müssen stimmen. Ein neuer signierter Katalog für unveränderte Pakete darf deren Inhalt oder Version nicht ändern. Ein verändertes Paket erhält stets eine neue Version und Buildnummer.
- Ein vollständiger Download wird vor der Übergabe erneut geprüft. [Linux](../crates/core/src/update/linux.rs) übergibt die Daten an die installierte App mit Systemfreigabe. Sie prüft die Signatur selbst und ruft den zum Paketmarker gehörenden Paketmanager mit festgelegten Argumenten auf. Abweichende Eigentümer oder Paketversionen führen zum Abbruch. Systemrichtlinien für Paketsignaturen gelten weiter. Das Manifest ersetzt keine Distributionssignatur, Apple-Notarisierung oder Windows-Authenticode-Signatur.
- Der [Update-Cache](../crates/core/src/update/cache.rs) sperrt parallele Zugriffe, räumt eigene unvollständige Übertragungen auf und entfernt ersetzte, eindeutig zuordenbare alte Pakete. Manipulierte Daten werden nicht installiert. Bei einem beschädigten Download kann der nächste erfolgreiche signierte Abruf die Paketdatei wiederherstellen. Die App löscht weder beliebige Dateien gleichen Namens noch Downloads, Notizen, Sprachmodelle oder manuell aufbewahrte Installer.
- Wenn der Speicherplatz knapp ist, beende die App. Prüfe den freien Platz und die Zugriffsrechte im Update-Ordner des Benutzerkontos. Lass Bibliothek, Notizen und Sprachmodelle unverändert. Verwende bei einer dauerhaft fehlgeschlagenen Prüfung den [manuellen Installationsweg](GITHUB-INSTALLATION.md).

## Nur macOS bereitstellen

[0.1.6 · Build 16](https://github.com/richard-skn/spokello/releases/tag/v0.1.6) aktualisiert ausschließlich die Mac-App. Der Katalog enthält `Spokello-0.1.6-macos-arm64.zip`. Windows und Linux überspringen diese Version und verwenden weiterhin die Pakete aus [0.1.3 · Build 13](https://github.com/richard-skn/spokello/releases/tag/v0.1.3).

Baue den geprüften Stand gemäß [Mac-Build](BUILD.md). Übergib zum Signieren ausschließlich einen absoluten Pfad zu einer externen, nur für den Eigentümer lesbaren Schlüsseldatei. Die nachfolgenden Aufrufe führen keine GitHub-Veröffentlichung aus.

```sh
./scripts/package.sh release
./scripts/prepare-macos-release.sh "$SIGNIERSCHLUESSEL"
```

Der [Paketierer](../scripts/prepare-macos-release.sh) prüft DMG, Installer und direktes App-ZIP. In einem neuen Verzeichnis `dist/Spokello-<Version>-macOS` landen sechs Downloads und die [Beschreibung für GitHub](VERSIONIERUNG.md#stichpunkte-für-jedes-github-release).

| Datei | Zweck |
| --- | --- |
| `Spokello-<Version>.dmg` und `.dmg.sha256` | Manuelle Installation und Prüfsumme |
| `Spokello-<Version>-macos-arm64.zip` und `.zip.sha256` | Direkter Austausch der App und Prüfsumme |
| `Spokello-Update-v1.json` und `Spokello-Update-v1.sig` | Signierter Katalog mit dem Eintrag `macos-arm64` |

Der Herausgeberschlüssel signiert den Katalog des Updaters. Die [Developer-ID-Signatur](BUILD.md#developer-id-für-mac-releases) und die [Notarisierung](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) sind eigene Schritte. Seit Version 0.1.5 verwendet Spokello die Developer ID. Die Apple-Notarisierung steht aus. Ein fremder Mac kann den Start einer heruntergeladenen App blockieren.

Der [Mac-Installer und der integrierte Updater](../scripts/installer-copy.swift) ermöglichen den ersten Wechsel von einer Ad-hoc-Signatur zur Developer ID. Danach muss das neue Programm die Signaturanforderung der installierten App erfüllen. Ein Wechsel zu einer Ad-hoc-Signatur oder einem anderen Apple-Team stoppt das Update vor dem Austausch. Die Prüfung des Katalogs bleibt beim integrierten Update zusätzlich erforderlich.

Der Paketierer vergleicht die Quellprüfsumme und schützt vorhandene Ausgaben vor dem Überschreiben. Verwende `RELEASE-NOTES.md` als Beschreibung. Stelle die sechs Downloads gemeinsam unter dem zugehörigen Tag `v<Version>` bereit. Wähle die Dateien einzeln aus. Der übrige Buildordner kann lokale Arbeitsstände enthalten.

## Pakete zusammenstellen und offline signieren

Der Katalog von **0.1.3** umfasst fünf Desktop-Pakete. Verwende für diesen Katalog den Quellstand von `v0.1.3`. Die Skripte erzeugen und prüfen Dateien lokal. Die [Veröffentlichung](VERSIONIERUNG.md#vor-einer-öffentlichen-freigabe) erfolgt getrennt.

Ab Version 0.1.2 beginnen auf Linux die Dateinamen mit `spokello-desktop`. Ältere Updater akzeptieren nur die bisherige Paketkennung und überspringen die neuen Dateien. Die Namen für Windows und Mac bleiben unverändert.

| Plattform im Katalog | Dateiname für Build 13 |
| --- | --- |
| `macos-arm64` | `Spokello-0.1.3-macos-arm64.zip` |
| `arch-x86_64` | `spokello-desktop-0.1.3-1-x86_64.pkg.tar.zst` |
| `debian-x86_64` | `spokello-desktop_0.1.3-1_amd64.deb` |
| `fedora-x86_64` | `spokello-desktop-0.1.3-1.x86_64.rpm` |
| `windows-x86_64` | `Spokello-0.1.3-windows-x86_64.exe` |

1. Baue die Pakete nach den Anleitungen für [macOS](BUILD.md), [Arch](ARCH-LINUX.md#desktop-paket-selbst-bauen), [Debian und Fedora](LINUX.md) und [Windows](WINDOWS.md). Nur das direkte Mac-ZIP enthält `Spokello.app` im Stammverzeichnis. DEB und RPM verwenden intern `~` für die Vorabversion. Die [Dateinamen bei GitHub](https://docs.github.com/en/rest/releases/assets#upload-a-release-asset) enthalten dafür einen Bindestrich.
2. Kopiere die fünf Dateien mit den zugehörigen `.sha256`-Dateien in einen eigenen Ordner. Bei Übernahme aus dem Mac-Verzeichnis den reinen Mac-Katalog, dessen Signatur und die zugehörige `RELEASE-NOTES.md` dort belassen. Prüfe Versionsangaben, Inhalte, Berechtigungen und Installation.
3. Den privaten Schlüssel außerhalb des Repositorys und des Ausgabeordners aufbewahren, nur für den Besitzer lesbar. Sichere ihn verschlüsselt und getrennt von der Android-Signaturidentität. Ein Schlüsselwechsel braucht einen vorbereiteten Übergang oder eine neue Vertrauensprüfung bei der manuellen Installation.
4. Zum Signieren dienen Python 3.9 oder neuer, OpenSSL und bsdtar. Die Variablen enthalten absolute Pfade. Der zweite Befehl prüft Katalog, Ablaufdatum und die fünf Paketdateien ohne privaten Schlüssel.

```sh
python3 -I -B scripts/sign-updates.py --desktop-only "$PAKETORDNER" --key "$SIGNIERSCHLUESSEL"
python3 -I -B scripts/sign-updates.py --desktop-only "$PAKETORDNER" --verify
```

5. Für die drei System-ZIPs lege auch DMG und Installer-ZIP mit ihren Prüfsummen in den Paketordner. Der Ausgabeordner muss neu sein.

```sh
python3 -I -B scripts/package-installers.py --desktop-only "$PAKETORDNER" "$AUSGABEORDNER"
```

6. Vergleiche vor der Freigabe Dateinamen, Größen und Prüfsummen. Gib nur die vorgesehenen Dateien frei. Schlüssel und Anmeldedaten gehören nicht ins Release. Kontrolliere die öffentlichen Downloads anschließend ohne Anmeldung. Falls ein Paket korrigiert werden muss, erhält es eine neue Version und Buildnummer.

### Andere Zusammenstellungen

Für 0.1.3 gilt bei allen drei Befehlen `--desktop-only`. Für einen reinen Mac-Katalog gibt es `--macos-only`.
