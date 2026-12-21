[Anleitungen](README.md) · [Diktieren](OBERFLAECHE.md) · [English](en/WOERTERBUCH.md)

# Eigene Schreibweisen und Projektwörter

In Spokello 0.1.1 findest du **Wörterbuch** in der Seitenleiste auf Mac, Windows und Linux. Für diese Funktion brauchst du weder ein Konto noch ein KI-Modell.

## Die erste Schreibweise ausprobieren

1. Öffne **Wörterbuch** und wähle **Allgemein**. Mit **Beispiel bearbeiten** kannst du direkt loslegen. In einer gefüllten Liste öffnet das Plus einen neuen Eintrag.
2. Trage unter **Schreibweise** `Spokello` ein und unter **Erkannte Formen** `Spokelo, Spo kello`. Ohne erkannte Form wird nur die Groß- und Kleinschreibung angepasst, etwa von `macos` zu `macOS`.
3. Lass **Beim Diktieren verwenden** eingeschaltet und sichere den Eintrag. Gib unten `Ich teste Spokelo.` ein und wähle **Testen**. Es erscheint `Ich teste Spokello.` Der Test benutzt den lokalen Ersetzungsschritt, ohne Aufnahme oder Netzwerkzugriff.
4. Schalte den Eintrag aus und teste noch einmal. Mit **Wörterbuch anwenden** kannst du alle Regeln gemeinsam pausieren.

Du kannst bis zu acht erkannte Formen mit Kommas trennen. Probiere auch `Spo kello` im Testfeld aus. Ergänze nur Varianten, die dir unter **Original** tatsächlich begegnen. Teste einen zweiten Satz, der unverändert bleiben soll. Wer „Stein“ immer durch „Steyn“ ersetzt, verändert auch „Der Stein fällt ins Wasser“. Für mehrdeutige Wörter eignet sich eine eigene Projektliste.

Die Vorschau gilt für die angezeigte Liste und die allgemeinen Wörter. **Für Diktate wählen** aktiviert eine Projektliste für die Sitzung. Beim Durchsehen einer anderen Liste bleibt die Auswahl für das Diktat erhalten. Ein Projektwechsel, der Privatmodus, Sperren oder Beenden beendet die Auswahl. Wähle **Allgemein** für Diktate, um wieder nur die allgemeinen Regeln zu verwenden. In einer geöffneten Projektnotiz hat deren Projekt Vorrang. Beim Start wird die passende Liste für dieses Diktat festgelegt.

Beispiel für zwei Projekte mit verschiedenen Kunden. Im allgemeinen Wörterbuch steht `Maier => Meier`. Im Projekt „Atelier“ legst du `Maier => Mayer` an. Nur mit diesem Projekt wird „Mayer“ eingesetzt. Ein ausgeschalteter Projekteintrag lässt die allgemeine Regel wieder zu. Eine alte Sperre kann eine Schreibweise dagegen vollständig ausschließen.

## Eine Form mit der eigenen Stimme prüfen

Speichere zuerst eine Schreibweise und eine erkannte Form. Öffne eine leere Notiz, diktiere einen kurzen Satz und vergleiche ihn im Verlauf mit **Original**. Ergänze eine weitere Form nur, wenn die Erkennung tatsächlich anders ausfällt.

## Listen übernehmen oder weitergeben

Über **Wortliste importieren …** kannst du Text einfügen oder eine Datei auswählen. Eine Zeile steht für eine Schreibweise. Leerzeilen sind erlaubt.

```text
Spokelo, Spo kello => Spokello
Open AI => OpenAI
macOS
```

Für Tabellenexporte gilt die Reihenfolge **Schreibweise**, Tabulator, **erkannte Formen**. Das portable JSON-Format ist ebenfalls erlaubt.

```json
{
  "whisperless": "dictionary/1",
  "entries": [
    {"term": "Spokello", "alias": "Spokelo, Spo kello"},
    {"term": "macOS"}
  ]
}
```

- **Vorschau** zeigt neue, doppelte, vorhandene, gesperrte, ungültige und widersprüchliche Einträge. Nur neue, eindeutige Wörter sind vorausgewählt. Eine Abweichung von einem allgemeinen Wort musst du für das Projekt einzeln auswählen. Ungeklärte Konflikte lassen sich nicht übernehmen.
- **Übernehmen** prüft deine Auswahl erneut. Bei einer zwischenzeitlichen Kollision bleibt die gesamte Auswahl ungespeichert. Öffne die Vorschau neu. Bearbeite eine bestehende Regel direkt in ihrer Liste.
- **Für MCP exportieren …** gibt nur die von dir ausgewählten, aktivierten Schreibweisen und ihre erkannten Formen aus. Projektname, Erklärungen, Verlauf, Notizen und Ton gehören nicht zum Export. Eine bereits exportierte Datei bleibt auch nach Löschen, Sperren oder Aktivieren des Privatmodus erhalten.
- Eine UTF-8-Datei darf bis zu 256 KiB und 500 Einträge enthalten. Die Schreibweise und jede einzelne Variante dürfen jeweils bis zu zehn Wörter enthalten. Für die Schreibweise und für die gesamte Variantenliste inklusive Trennzeichen gilt jeweils eine Grenze von 192 UTF-8-Bytes. Pro Projekt sind zusammen mit den allgemeinen Regeln bis zu 256 unterschiedliche Ersetzungsformen möglich. Auch pausierte Formen belegen diesen Platz. Reine Schreibweisen ohne erkannte Form brauchen keinen Ersetzungsplatz.

Mehrere Formen stehen auch in `dictionary/1` gemeinsam als Zeichenkette in `alias`. Trenne sie wie im Editor durch Kommas. Leere und doppelte Varianten sind unzulässig. Verwende für solche Dateien einen aktuellen Helfer. Die Vorgängerversion kann nur Einzelvarianten importieren. Nach einem Rückwechsel liest sie aus der lokalen Datenbank nur die erste Form. Bearbeitest du dort den Begriff, entfernt das die weiteren Formen und setzt die Freigabe zurück.

## Codex oder einen anderen MCP-Client einbinden

**Lokale MCP-Pfade** · Bei einer systemweiten Mac-Installation liegt der Helfer unter `/Applications/Spokello.app/Contents/Helpers/spokello-mcp`, unter Linux in `/usr/bin/spokello-mcp` und bei Windows unter `%LOCALAPPDATA%\Programs\Whisperless\spokello-mcp.exe`. Trage im Client den tatsächlichen absoluten Pfad ein. Löse Umgebungsvariablen vorher auf. Passe den Pfad bei einer Installation im eigenen Programme-Ordner an. Ein direkter Cargo-Build erzeugt `target/release/whisperless-mcp`. Der Server akzeptiert weiter die bisherigen Werkzeugnamen mit `whisperless_` und das bisherige JSON-Feld.

MCP ist hier ein optionaler Weg, aus einer bewusst zusammengestellten Liste Schreibweisen nachzuschlagen oder neue vorzuschlagen. Für normale Diktate reicht das Wörterbuch in der App.

1. Öffne **Wörterbuch → ••• → MCP einrichten …**. Starte mit **Nur Vorschläge**. Für die Suche exportiere zuerst gezielt einige Wörter und wähle diese JSON-Datei im Einrichtungsfenster.
2. Prüfe den angezeigten Pfad. **Konfiguration kopieren** erzeugt einen Eintrag für die [Codex-Konfiguration](https://learn.chatgpt.com/docs/extend/mcp?surface=cli). Das Einfügen und Aktivieren im Client entscheidest du selbst. Verwende einen vertrauenswürdigen, dauerhaft installierten Helfer. Nach einem Verschieben oder einer Neuinstallation kann sich sein Pfad ändern.
3. Ein Beispielauftrag an Codex wäre „Bereite nur für die beiden Schreibweisen Spokello und macOS einen Wörterbuchvorschlag vor. Spokelo ist die fehlerhaft erkannte Form. Gib mir das JSON zum Prüfen.“ Füge den Vorschlag in die Importansicht ein und prüfe die Vorschau.

Der lokale [Helfer](../crates/library/src/bin/whisperless-mcp.rs) spricht über die Standardein- und -ausgabe. Pro Prozess ist genau eine der folgenden Betriebsarten möglich.

| Startargumente | Was der Client damit tun kann |
| --- | --- |
| `--empty-dictionary` | Über `spokello_dictionary_propose` 1 bis 64 vorgegebene Schreibweisen prüfen und einen JSON-Entwurf erhalten. |
| `--dictionary /absoluter/pfad/wortliste.json` | Zusätzlich über `spokello_dictionary_lookup` in der beim Start gelesenen Liste suchen. Eine Anfrage liefert bis zu 20 Treffer. |
| `--input /absoluter/pfad/freigabe.json` | Separate [Zeitbilanz oder Kalenderfreigabe](UEBERGABE.md#optionalen-mcp-server-einrichten). Die Wörterbuchwerkzeuge sind in diesem Prozess ausgeschaltet. |

Der Helfer enthält keine Funktion zum Ändern der App-Datenbank. Ein Suchergebnis kann vom Client an dessen Anbieter gelangen. Eine exportierte Liste ist damit als Ganzes freigegeben. Diese Begrenzung gilt für den Spokello-Helfer. Prüfe die eigenen Datei- und Netzwerkrechte des verwendeten Clients separat. Zugangsdaten, private Nachrichten, Pfade, Quellcode und ganze Chats gehören weder in Anfragen noch in Listen. Die Erkennung sensibler Angaben ist unvollständig.

Zum Aktualisieren eine neue Auswahl exportieren und den Prozess im Client neu starten. Zum Beenden die Verbindung im Client entfernen, den laufenden Helfer beenden und nicht mehr benötigte Dateien getrennt löschen. Damit werden bereits übermittelte Inhalte beim Anbieter nicht zurückgerufen.

Mit `spokello-mcp --version` kannst du die Paketversion des Helfers prüfen, ohne eine Wortliste zu öffnen. Den Zusatz einer lokalen Fassung findest du in der Build-Information der Desktop-App.

## Was beim Diktieren passiert

- Die [Ersetzung](../crates/core/src/wording.rs) vergleicht ganze Wörter. Die längste passende Wortfolge gewinnt. Das Ergebnis einer Regel wird im selben Durchgang nicht erneut ersetzt. Die erkannte Fassung bleibt bei aktiviertem Textverlauf unter **Original** verfügbar.
- Die Liste wird lokal nach der Erkennung und gegebenenfalls auf das Ergebnis einer Korrektur angewandt. Die Einträge werden nicht als Erkennungshinweise hochgeladen. Ein ausgewählter Sprachanbieter erhält weiterhin den Ton. Bei aktivierter KI-Korrektur kann der Textdienst den erkannten Wortlaut und gesondert erlaubte Kontexthinweise verarbeiten.
- Privatmodus, ausdrücklich ausgenommene Apps, Rohmodus, Terminalprofil, Einrichtungstest, Wiederholungen und Meetingtranskripte lassen diese Ersetzungen aus. Auch bei einem rechtzeitig erkannten Zielwechsel verwirft die App die bisherige Projektzuordnung.
- Der Textabgleich spart erkennbare Pfade, Links, E-Mail-Adressen und Code aus. Das ist eine Heuristik. Verwende für Befehle, wörtliche Zitate und andere unverändert benötigte Passagen **Originalgetreu**.
- Frühere Einträge und Lernbelege bleiben erhalten und beginnen ausgeschaltet. Die App lernt keine Korrekturen aus fremden Fenstern. Auf dem Mac löscht **Datenschutz → Daten löschen → Auswählen → Wörterbuch leeren** nach Bestätigung auch die aktuellen Projektwörter. Notizen und Verlauf bleiben erhalten.
