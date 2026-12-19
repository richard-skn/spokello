[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/VERSIONIERUNG.md)

# Versionen und Freigaben

Die veröffentlichte Desktop-Ausgabe heißt **0.1.0-alpha.9** und verwendet Build 9. Die [Android-Ausgabe](ANDROID.md) bleibt bei **0.1.0-alpha.8** mit Build 8. Der sichtbare Quellstand kann bereits Änderungen enthalten, die in den [verfügbaren Downloads](GITHUB-INSTALLATION.md) fehlen.

## Versionsnummern

Jede neue Auslieferung erhält eine höhere Versionsnummer und eine höhere numerische Buildnummer. Der Tag lautet `v<Version>`, zum Beispiel `v0.1.0-alpha.9`. Freigegebene Paketdateien und Versionsmarken bleiben unverändert. Eine Korrektur wird als neue Version bereitgestellt.

| Angabe | Wo sie gepflegt wird |
| --- | --- |
| Version der Rust-Pakete | [Kern](../crates/core/Cargo.toml), [CLI](../crates/arch-cli/Cargo.toml), [GTK-App](../linux/Cargo.toml) und die zugehörigen Lockdateien |
| macOS | Die [Info.plist](../macOS/Resources/Info.plist) enthält die Kurzversion und die numerische Buildnummer `CFBundleVersion`. Bei Alpha 9 lautet die Kurzversion `0.1.0`. |
| Linux und Windows | Die [GTK-App](../linux/src/main.rs) verwendet dieselbe Buildnummer wie die Desktop-Ausgabe. Die Paketnamen folgen dem jeweiligen Paketformat. |
| Android | Das [Buildskript](../android/build.py) übernimmt Version und Buildnummer aus den Metadaten von Rust-Kern und Mac-App. Eine neue APK wird separat freigegeben. |

## Lokaler Schutz bei Commit und Push

Arbeite in einem eigenen Klon. Überprüfe die vorgemerkten Änderungen, Dateinamen, Autorendaten und Nachrichten vor jeder Übertragung. Persönliche Aufnahmen, Chattexte, Notizen, Wörterbücher, Diagnosen, Signaturschlüssel und Zugangsdaten bleiben außerhalb der veröffentlichten Quellen. Die [Ausschlüsse für Git](../.gitignore) decken typische Pfade ab. Ein vertraulicher Satz kann auch in einer gewöhnlichen Textdatei stehen.

Im eingerichteten Klon prüfen die [Git-Hooks](../scripts/git_guard.py) vorgemerkte und ausgehende Dateien auf Zugangsdaten, persönliche Pfade und lokale Entwicklungsdateien. Sie erkennen auch typische eingebettete Prüfblöcke in Rust, Swift und Java. Die lokale Zielbindung muss zur Sichtbarkeit und zur einzigen Push-Adresse von `origin` passen. Für das öffentliche Original ist zusätzlich die numerische Repository-ID hinterlegt. Fehlt der Scanner oder lässt sich das Ziel nicht bestätigen, stoppt die Prüfung. Die Regeln in `.gitignore` gelten nur für neue, noch nicht erfasste Dateien.

## Von der Quelle zum Paket

1. Halte die Versionen in den Paketdefinitionen und Lockdateien synchron. Baue die Pakete aus einem sauberen, eindeutig zugeordneten Quellstand.
2. Kontrolliere für jede Architektur Paketname, Buildnummer, Größe, SHA-256 und [Lizenzhinweise](ABHAENGIGKEITEN.md). Übernimm die endgültigen Prüfsummen in die Installationsskripte und in die Downloadanleitung. Lege Installer als Release-Dateien ab.
3. Für [macOS allein](UPDATES.md#nur-macos-bereitstellen) enthält der signierte Katalog das direkte App-ZIP. Für [alle Desktop-Systeme](UPDATES.md#pakete-zusammenstellen-und-offline-signieren) umfasst er fünf Pakete. Verwende `--desktop-only` beim Signieren und beim Erzeugen der System-ZIPs. Ohne diese Auswahl wird zusätzlich die Android-APK erwartet.
4. Der öffentliche Herausgeberschlüssel und der Fingerabdruck des Android-Zertifikats gehören zur Vertrauenskette. Bewahre die zugehörigen privaten Schlüssel getrennt von den Quellen und Ausgabeordnern auf.

## Vor einer öffentlichen Freigabe

- Prüfe die [Lizenz](../LICENSE) und die Rechte an Code, Marken, Schriften und Beispieldaten. Die Lizenz erlaubt eine kostenlose private Nutzung. Für berufliche oder kommerzielle Zwecke und für den Einsatz durch oder für Unternehmen ist eine vorherige Erlaubnis erforderlich.
- Prüfe den gesamten freizugebenden Quellstand einschließlich der erreichbaren Historie, Tags und automatisch angebotenen Quellarchive. Auch Anhänge, Screenshots und Protokolle können vertrauliche Inhalte enthalten. GitHub beschreibt die [Folgen der Repository-Sichtbarkeit](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/managing-repository-settings/setting-repository-visibility).
- Vergleiche die endgültigen Dateien mit dem signierten Katalog. Die Freigabe eines Katalogs ersetzt weder eine Apple-Notarisierung noch eine Authenticode- oder Distributionssignatur. Benenne die Grenzen der jeweiligen Ausgabe bei den Downloads.
- Sollte ein Zugangsschlüssel versehentlich veröffentlicht worden sein, sperre oder ersetze ihn beim jeweiligen Anbieter. Behandle [verbliebene Kopien und Referenzen](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository) gesondert.
