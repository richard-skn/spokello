[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/VERSIONIERUNG.md)

# Versionen und Freigaben

[Spokello 0.1.4](https://github.com/richard-skn/spokello/releases/tag/v0.1.4) für macOS verwendet Build **14** und den Tag `v0.1.4`. Die [Windows- und Linux-Pakete](https://github.com/richard-skn/spokello/releases/tag/v0.1.3) bleiben auf **0.1.3 · Build 13**. Die Versionsfelder im Quellcode bleiben für alle Plattformen synchron.

## Versionsnummern

Jede neue Auslieferung erhält eine höhere Versionsnummer und eine höhere numerische Buildnummer. Der Tag lautet `v<Version>`, zum Beispiel `v0.1.3`. Freigegebene Paketdateien und Versionsmarken bleiben unverändert. Eine Korrektur wird als neue Version bereitgestellt.

| Angabe | Wo sie gepflegt wird |
| --- | --- |
| Version der Rust-Pakete | [Kern](../crates/core/Cargo.toml), [CLI](../crates/arch-cli/Cargo.toml), [GTK-App](../linux/Cargo.toml) und die zugehörigen Lockdateien |
| macOS | Die [Info.plist](../macOS/Resources/Info.plist) enthält die Kurzversion und die numerische Buildnummer `CFBundleVersion`. Bei 0.1.4 lautet die Kurzversion `0.1.4`. |
| Linux und Windows | Die [GTK-App](../linux/src/main.rs) verwendet dieselbe Buildnummer wie die Desktop-Ausgabe. Die Paketnamen folgen dem jeweiligen Paketformat. |
| Android | Das [Buildskript](../android/build.py) übernimmt Version und Buildnummer aus den Metadaten von Rust-Kern und Mac-App. Eine neue APK wird separat freigegeben. |

## Lokaler Schutz bei Commit und Push

Arbeite in einem eigenen Klon. Überprüfe die vorgemerkten Änderungen, Dateinamen, Autorendaten und Nachrichten vor jeder Übertragung. Persönliche Aufnahmen, Chattexte, Notizen, Wörterbücher, Diagnosen, Signaturschlüssel und Zugangsdaten bleiben außerhalb der veröffentlichten Quellen. Die [Ausschlüsse für Git](../.gitignore) decken typische Pfade ab. Ein vertraulicher Satz kann auch in einer gewöhnlichen Textdatei stehen.

Im eingerichteten Klon prüfen die [Git-Hooks](../scripts/git_guard.py) vorgemerkte und ausgehende Dateien auf Zugangsdaten, persönliche Pfade und lokale Entwicklungsdateien. Sie erkennen auch typische eingebettete Prüfblöcke in Rust, Swift und Java. Die lokale Zielbindung muss zur Sichtbarkeit und zur einzigen Push-Adresse von `origin` passen. Für das öffentliche Original ist zusätzlich die numerische Repository-ID hinterlegt. Fehlt der Scanner oder lässt sich das Ziel nicht bestätigen, stoppt die Prüfung. Die Regeln in `.gitignore` gelten nur für neue, noch nicht erfasste Dateien.

## Stichpunkte für jedes GitHub-Release

1. Sammle Änderungen unter **Unreleased** im [Changelog](../CHANGELOG.md). Übernimm vor dem Build die Version, Buildnummer und ein bis vier kurze, konkrete Stichpunkte pro ausgelieferter Plattform in [locales/release.json](../locales/release.json). Nenne die Auswirkung für die Nutzer. Gemeinsame Punkte bekommen mehrere Plattformen. Desktop benötigt alle acht App-Sprachen, reine Android-Punkte Deutsch und Englisch.
2. Erzeuge die englische und deutsche GitHub-Beschreibung. Übernimm die englischen Stichpunkte einschließlich Plattformen in den Abschnitt `## [Spokello <Version> · …]` im Changelog. Beim Signieren werden Nummern, Sprachen, Abdeckung und Changelog geprüft. Neben dem Katalog entsteht **RELEASE-NOTES.md** für das Beschreibungsfeld. Diese Datei bleibt lokal. Die App liest nur die im Build enthaltenen Texte.
3. Verwende für den GitHub-Entwurf die erzeugte Beschreibung, bei der GitHub CLI mit `--notes-file "$PAKETORDNER/RELEASE-NOTES.md"`. Ergänze bei Bedarf Installation, bekannte Einschränkungen und abweichende Plattformversionen außerhalb des Blocks. Vor der Veröffentlichung und danach den tatsächlich auf GitHub gespeicherten Text mit `--check-notes` prüfen. Veröffentliche bei Abweichungen erst nach der Korrektur.

```sh
python3 -IB scripts/sign-updates.py --macos-only --notes
# Sobald ein autorisierter Entwurf existiert
gh release view "$TAG" -R richard-skn/spokello --json body --jq .body > "$ARBEITSORDNER/entwurf.md"
python3 -IB scripts/sign-updates.py --macos-only --check-notes "$ARBEITSORDNER/entwurf.md"
```

Verwende für 0.1.4 `--macos-only`. Für die fünf Desktop-Pakete von 0.1.3 gilt `--desktop-only`. Auf Linux gilt die [Paketumbenennung seit 0.1.2](LINUX.md#paketname-ab-012).

## Von der Quelle zum Paket

1. Halte die Versionen in den Paketdefinitionen und Lockdateien synchron. Baue die Pakete aus einem sauberen, eindeutig zugeordneten Quellstand.
2. Kontrolliere für jede Architektur Paketname, Buildnummer, Größe, SHA-256 und [Lizenzhinweise](ABHAENGIGKEITEN.md). Prüfe unter Linux auch die interne Paketkennung mit `dpkg-deb -f DATEI.deb Package Version`, `rpm -qp DATEI.rpm` oder `pacman -Qp DATEI.pkg.tar.zst`. Das Desktop-Paket muss nach 0.1.1 `spokello` heißen. Übernimm die endgültigen Prüfsummen in die Installationsskripte und in die Downloadanleitung. Lege Installer als Release-Dateien ab.
3. Für [macOS allein](UPDATES.md#nur-macos-bereitstellen) enthält der signierte Katalog das direkte App-ZIP. Für [alle Desktop-Systeme](UPDATES.md#pakete-zusammenstellen-und-offline-signieren) umfasst er fünf Pakete. Verwende `--desktop-only` beim Signieren und beim Erzeugen der System-ZIPs. Ohne diese Auswahl wird zusätzlich die Android-APK erwartet.
4. Der öffentliche Herausgeberschlüssel und der Fingerabdruck des Android-Zertifikats gehören zur Vertrauenskette. Bewahre die zugehörigen privaten Schlüssel getrennt von den Quellen und Ausgabeordnern auf.

## Vor einer öffentlichen Freigabe

- Prüfe die [Lizenz](../LICENSE) und die Rechte an Code, Marken, Schriften und Beispieldaten. Die Lizenz erlaubt eine kostenlose private Nutzung. Für berufliche oder kommerzielle Zwecke und für den Einsatz durch oder für Unternehmen ist eine vorherige Erlaubnis erforderlich.
- Prüfe den gesamten freizugebenden Quellstand einschließlich der erreichbaren Historie, Tags und automatisch angebotenen Quellarchive. Auch Anhänge, Screenshots und Protokolle können vertrauliche Inhalte enthalten. GitHub beschreibt die [Folgen der Repository-Sichtbarkeit](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/managing-repository-settings/setting-repository-visibility).
- Vergleiche die endgültigen Dateien mit dem signierten Katalog. Die Freigabe eines Katalogs ersetzt weder eine Apple-Notarisierung noch eine Authenticode- oder Distributionssignatur. Benenne die Grenzen der jeweiligen Ausgabe bei den Downloads.
- Sollte ein Zugangsschlüssel versehentlich veröffentlicht worden sein, sperre oder ersetze ihn beim jeweiligen Anbieter. Behandle [verbliebene Kopien und Referenzen](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository) gesondert.
