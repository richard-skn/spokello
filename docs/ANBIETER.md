[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/ANBIETER.md)

# Spracherkennung und Textmodelle

Unter **Anbieter → API** kannst du auf dem Desktop sechs Dienste für die Erkennung nach Aufnahmeende einrichten. Für [lokales Whisper](LOKAL.md) öffnest du auf dem Mac **Lokal · Open Source**, unter Windows und Linux **Lokal & Open Source**. Das [Android-Paket](ANDROID.md) nutzt für die lokale Erkennung den Dienst des Geräts.

Je Cloud-Anbieter verwendest du einen eigenen API-Schlüssel. Die Modelle eines Dienstes teilen sich den gespeicherten Zugang. Auf dem Mac liegt er im Schlüsselbund, unter Linux im Secret Service und unter Windows in der Anmeldeinformationsverwaltung. Bei einem Anbieterwechsel bleibt der bisherige Zugang erhalten. Auch bei Fehlern weicht die App nicht auf den Schlüssel eines anderen Anbieters aus.

**Prüfen** sendet eine Leseanfrage ohne Ton und ohne Diktattext. Die Tabelle zeigt, was sich damit feststellen lässt. Fehlen Leserechte, kann bereits diese Anfrage scheitern. Ein tatsächlich gestartetes Cloud-Diktat kann Kosten verursachen.

## Eine Aufgabe einrichten

1. Öffne **Anbieter → API** und wähle einen Dienst. **Verbunden** zeigt an, dass ein Zugang gespeichert ist. Mit **Prüfen** fragst du den Status ab. Der bisherige Dienst bleibt beim Durchsehen des Katalogs aktiv.
2. Unter **Audio & Sprache** wählst du **Diktate**, **Notizen** oder **Meetings**. Lege jeweils Sprachmodell, Sprache und gegebenenfalls Textmodell fest. Eine explizite Zuordnung bleibt beim Wechsel des Diktiermodells erhalten. **Wie bei Diktaten** übernimmt das aktuelle Sprachmodell. Geprüfte lokale Modelle sind nach der Installation auswählbar.
3. Für ein Diktat kann die App das Ergebnis anschließend korrigieren. Bei Notizen geht es um eine bewusst ausgelöste Zusammenfassung, bei Meetings um die Analyse eines Transkripts. Die Auswahl eines Textmodells für Notizen gibt keine laufende Übermittlung der Notizen frei.

## Modelle und Prüfung

Die Modell-IDs in der Tabelle gelten für die [Arch-Kommandozeile](ARCH-LINUX.md) und den [Rust-Katalog](../crates/speech/src/lib.rs). Auf dem Mac und in GTK wählst du Anbieter und Modell. Das Präfix vor dem Schrägstrich dient lokal zur Auswahl des Ziels und des Schlüssels.

| Anbieter | Dateimodelle | Was die Leseanfrage prüft |
| --- | --- | --- |
| [OpenAI](https://developers.openai.com/api/docs/guides/speech-to-text) | `gpt-transcribe`, `gpt-4o-mini-transcribe`, `gpt-4o-transcribe`, `whisper-1` | [Ausgewählte Modell-ID](https://developers.openai.com/api/reference/resources/models/methods/retrieve) |
| [Groq](https://console.groq.com/docs/speech-to-text) | `groq/whisper-large-v3-turbo`, `groq/whisper-large-v3` | [Ausgewählte Modell-ID](https://console.groq.com/docs/api-reference#models-retrieve) |
| [Mistral](https://docs.mistral.ai/studio/audio/speech-to-text/transcribe-files) | `mistral/voxtral-mini-transcribe-3`, `mistral/voxtral-small-transcribe-3` | [Ausgewählte Modell-ID](https://docs.mistral.ai/api/endpoint/models), einschließlich der [Voxtral-3-Versionen mit der Endung `-3-0`](https://docs.mistral.ai/studio/audio/migrate-from-voxtral-2) |
| [Deepgram](https://developers.deepgram.com/reference/speech-to-text/listen-pre-recorded) | `deepgram/nova-3` | [Schlüsselstatus](https://developers.deepgram.com/guides/fundamentals/authenticating) |
| [ElevenLabs](https://elevenlabs.io/docs/api-reference/speech-to-text/convert) | `elevenlabs/scribe_v3`, `elevenlabs/scribe_v2` | Abruf der [Modellliste](https://elevenlabs.io/docs/api-reference/models/list) mit dem angegebenen Schlüssel. Der Hersteller führt den Schlüssel für diesen Abruf als optional. Eine erfolgreiche Antwort belegt daher weder seine Gültigkeit noch den Zugriff auf Scribe. |
| [xAI](https://docs.grok.com/developers/model-capabilities/audio/speech-to-text) | `xai/grok-voice-transcribe-2.0` | [Status von Schlüssel und Team](https://docs.grok.com/developers/rest-api-reference/inference/other) |

Bei OpenAI ist `gpt-transcribe` die Voreinstellung. Für `gpt-4o-mini-transcribe`, `gpt-4o-transcribe` und `whisper-1` hat OpenAI die [Abschaltung zum 26. Februar 2027](https://developers.openai.com/api/docs/deprecations) angekündigt. Bei [Live-Diktaten](https://developers.openai.com/api/docs/guides/realtime-transcription) verwendet Spokello `gpt-live-transcribe`. Dabei erreicht der Ton OpenAI bereits während der Aufnahme.

**Live** und das Tempo der Vorschau erscheinen auf dem Mac bei OpenAI für Diktate und Notizen. Ein Dateimodell bleibt für die erneute Erkennung und Meetings hinterlegt. Beim Anbieterwechsel startet keine Live-Übertragung. Andere Dienste sind hier mit ihren Datei-Schnittstellen eingebunden, auch wenn sie weitere APIs anbieten.

In der [GTK-App](../linux/src/views/processing.rs) wählst du **Audio & Sprache → Diktate** oder **Notizen**. Die Live-Vorschau ist bei den unterstützten OpenAI-Modellen einstellbar. Für Meetings und die erneute Erkennung bleibt ein Dateimodell verfügbar.

## Verbindung zu Beginn eines Diktats

Bei jedem neuen OpenAI-Diktat auf dem Desktop prüft Spokello die Verbindung, auch bei diktierten Notizen und Testaufnahmen. Du kannst sofort sprechen. Die App puffert den Anfang im Arbeitsspeicher, während sie auf die Antwort wartet. Nach dem Abruf des Schlüssels hat die Live-Verbindung einschließlich Sitzungsbestätigung bis zu **6 Sekunden** Zeit. Für die Modellprüfung bei der Dateierkennung gelten **2,5 Sekunden**. Bei einer Ablehnung oder einem Verbindungsfehler stoppt die Aufnahme, sobald der Fehler feststeht.

- **Live** wartet auf die Bestätigung der gewählten Sitzung. Erst danach sendet die App den gepufferten Anfang und den laufenden Ton. Eine zusätzliche Modellabfrage entfällt.
- **Nach dem Diktat** ruft Spokello beim Start die [gewählte Modell-ID](https://developers.openai.com/api/reference/resources/models/methods/retrieve) ab. Die Anfrage enthält weder Ton noch Diktattext und benötigt Leserechte für das Modell. Die Antwort belegt die Erreichbarkeit zu diesem Zeitpunkt. Der spätere Upload kann weiterhin scheitern.

Auf dem Mac läuft die Prüfung beim Drücken der Sprechtaste im Hintergrund. Auch bei anderen Cloud-Anbietern nutzt Spokello die jeweilige Leseanfrage für den gewählten Zugang. Bei Fehlern erscheint unten ein kurzer Hinweis. Die technischen Details stehen im [lokalen Protokoll](UEBERGABE.md#lokales-protokoll). Ein als abgelaufen gemeldeter Schlüssel bleibt bis zur erfolgreichen Prüfung in der laufenden App gekennzeichnet. Vorab prüft Spokello das Format der Sprachhinweise. Die tatsächliche Sprache lässt sich erst anhand des Tons erkennen. Ein Anbieter kann einen Sprachhinweis auch bei der Transkription noch ablehnen.

Lokales Whisper prüft die Modellverfügbarkeit auf dem Mac ohne Anbieteranfrage. Meetings und Wiederholungen lösen keine Startanfrage aus. Unter Windows und Linux gilt die Online-Startprüfung nur für OpenAI.

## Wartezeit nach dem Diktat

Bei **Nach dem Diktat** überträgt die App den Ton erst nach der Aufnahme. Bei **Live** kannst du schon vorher Wörter sehen. Nach dem Loslassen wartet die App noch auf das bestätigte Transkript. Eine frühe Vorschau sagt wenig darüber aus, wann der endgültige Text bereitsteht.

Auf dem Mac spart **Textkorrektur → Schnell** die zweite Anfrage. Die App kann Absätze und Listen lokal gliedern. **Originalgetreu** bleibt beim erkannten Wortlaut. Für die Umformulierung mit **KI-Prompt** brauchst du ein Textmodell. Die Einrichtung zeigt die Zeiten für Erkennung und Textbearbeitung getrennt.

### Textmodelle

| Anbieter | Auswahl und Schnittstelle |
| --- | --- |
| OpenAI | [Responses API](https://developers.openai.com/api/docs/guides/text), Textmodelle gemäß [Katalog](../crates/speech/src/lib.rs) und geeignete eigene IDs |
| [Anthropic](https://platform.claude.com/docs/en/api/http/messages/create) | `anthropic/claude-haiku-5-5` über die Messages API. Nur Text, eigener Schlüssel. |
| Groq | [GPT-OSS 20B](https://console.groq.com/docs/model/openai/gpt-oss-20b) und [GPT-OSS 120B](https://console.groq.com/docs/model/openai/gpt-oss-120b) über Chat Completions |
| Mistral | [Mistral Small 4](https://docs.mistral.ai/models/mistral-small-4-0-26-03) über [Chat Completion](https://docs.mistral.ai/inference/conversations/chat-completion) |

Die lokale Kennung enthält bei Anthropic, Groq oder Mistral den Zielanbieter als erstes Präfix. So läuft `groq/openai/gpt-oss-20b` über Groq. Spokello verwendet den Schlüssel des Textanbieters. Verfügbarkeit, Untergrenzen für Konten und Preise können sich je Dienst ändern.

In GTK wählst du unter **Audio & Sprache** für jede Aufgabe ein Textmodell. **Lokale Stichpunkte** für Notizen und **Lokale Vorschläge** für Meetings funktionieren ohne API-Schlüssel. Eine externe Analyse erfordert eine Freigabe. Für die automatische Meeting-Analyse gibt es einen eigenen Schalter.

Für die Integration über den [Diktatkern](../crates/core/src/engine.rs) unterbindet `skipRewrite: true` beim Start die automatische Textkorrektur. Das gilt auch bei einer zuvor erteilten Freigabe. Davon unabhängig kannst du in einer Notiz eine Textaktion von Hand auslösen.

## Welche Daten gehen wohin?

- **Audio** geht bei einer Cloud-Erkennung an den für die Aufgabe ausgewählten Sprachanbieter. Groq, Mistral, xAI, Deepgram und ElevenLabs erhalten bei der Spracherkennung Modell- und Sprachhinweise. Der [Gesprächsausschnitt](SPRACHE.md) bleibt bei der Spracherkennung aus. Er ist ausschließlich für die freigegebene Textanfrage vorgesehen.
- **Text** kann bei aktivierter Korrektur als eigene Anfrage mit freigegebenen Hinweisen an den Textanbieter gehen. Der Empfänger steht unter **Datenschutz**. Beim Wechsel des Anbieters wird die Kontextfreigabe zurückgesetzt. Die zweite Anfrage enthält keinen Ton. Der Diktatmodus „Schnell“, lokale Diktate und deaktivierte Korrektur überspringen diesen Schritt.
- **Notizen und Meetings** zeigen vor einer manuellen Textanfrage das Ziel an. Eine automatische Meeting-Analyse braucht eine gesonderte Aktivierung. Nur die abgeschlossene Transkription geht in diesem Fall an den Textanbieter. Eine bewusst geöffnete, bereits gesicherte Meetingnotiz kann auch eigene Inhalte enthalten. Lokale Stichpunkte nutzen keine externe Text-API.

- **Privatmodus** schränkt die lokale Speicherung und die Nutzung von Hinweisen ein. Die gewählte Cloud-Verarbeitung bleibt aktiv. Für die Aufbewahrung beim Anbieter sind dessen Bedingungen und die Einstellungen des jeweiligen Kontos maßgeblich.
- **Deepgram** erhält bei jeder Aufnahme `mip_opt_out=true`. Damit schließt Spokello die Anfrage nach den [Hinweisen von Deepgram](https://developers.deepgram.com/trust-security/your-data) von der Modellverbesserung aus. Nutzungsmetadaten können erhalten bleiben. Beachte mögliche Auswirkungen auf den Tarif laut [API-Referenz](https://developers.deepgram.com/reference/speech-to-text/listen-pre-recorded). Der verwendete globale Endpunkt garantiert keine bestimmte Verarbeitungsregion.
- **ElevenLabs** kann Aufnahmen und Transkripte speichern. Die [Transkriptions-API](https://elevenlabs.io/docs/api-reference/speech-to-text/convert) aktiviert die Protokollierung standardmäßig. Der Schalter für eine Verarbeitung ohne Speicherung ist laut Hersteller Enterprise-Konten vorbehalten. Spokello fordert diesen Sondermodus nicht an.

## Sprachhinweise

Bei automatischer Erkennung bleibt die Sprache offen. Für Groq, Mistral und xAI übermittelt Spokello nur bei genau einem geeigneten Sprachkürzel einen zweistelligen Code. Bei [xAI](https://docs.grok.com/developers/model-capabilities/audio/speech-to-text) funktionieren zusätzlich `fil` und `yue`. Bei Modellen mit Platz für nur eine Sprache zeigt die Mac-App an, wenn eine Mehrfachauswahl zur automatischen Erkennung führt. Scribe v2 erhält ebenfalls höchstens eine einzelne Sprache. Bei [Scribe v3](https://elevenlabs.io/docs/eleven-api/guides/how-to/speech-to-text/batch/number-and-language-options) ist die erste Auswahl die Hauptsprache, weitere werden als zusätzliche Sprachen angegeben. [Nova-3 Multilingual](https://developers.deepgram.com/docs/nova-3-language-prompting) erhält die gewählten Sprachen als einzelne Hinweise. Der Anbieter kann unbekannte Sprachcodes ablehnen. Bei einer solchen Meldung hilft eine Probe mit automatischer Spracherkennung.

## Technische Grenzen

Die [Anbieterzuordnung](../crates/speech/src/providers.rs) lässt nur feste HTTPS-Ziele zu. IDs mit Schrägstrich müssen im Katalog stehen. Eigene IDs ohne Präfix gehen ausschließlich an OpenAI. Die Verfügbarkeit eines Modells bestätigt noch nicht, dass es den benötigten Endpunkt unterstützt. Die App unterstützt keine gesonderte Sprecherzuordnung. Sie blockiert erkennbare Zugänge im Modellfeld, bekannte Git-Zugangsdaten, administrative OpenAI-Schlüssel und ElevenLabs-Einmaltoken. Bei unbekannten Formaten kann die Prüfung eine Verwechslung übersehen.

Für die Anthropic-Textverarbeitung verwendet die App `api.anthropic.com/v1/messages` mit `anthropic-version: 2026-10-21`. Die Schlüsselprüfung liest `/v1/models/{id}`. Der [Modellkatalog](https://platform.claude.com/docs/en/about-claude/models/overview) und die Berechtigungen des Kontos bestimmen die Verfügbarkeit. [Lokale Auswertung und MCP](UEBERGABE.md) bleiben davon unabhängig.

| HTTPS-Ziel | Leseanfrage mit GET | Aufnahme mit POST |
| --- | --- | --- |
| `api.openai.com` | `/v1/models/{id}` | `/v1/audio/transcriptions` |
| `api.groq.com` | `/openai/v1/models/{id}` | `/openai/v1/audio/transcriptions` |
| `api.mistral.ai` | `/v1/models/{id}` | `/v1/audio/transcriptions` |
| `api.deepgram.com` | `/v1/auth/token` | `/v1/listen` |
| `api.elevenlabs.io` | `/v1/models` | `/v1/speech-to-text` |
| `api.x.ai` | `/v1/api-key` | `/v1/stt` |

Die [HTTP-Schicht](../crates/speech/src/http.rs) folgt keinen Weiterleitungen und wiederholt Anfragen nicht automatisch. Sie überträgt Schlüssel ausschließlich im jeweiligen HTTP-Header. Fehlermeldungen enthalten keine vom Anbieter gelieferten Freitexte. Abbrechen beendet das Warten, bereits übertragene Daten kann die App nicht zurückholen.

Ein Diktat darf höchstens acht Minuten dauern. Die Sprachbibliothek akzeptiert bis zu 64 verschiedene Sprachkürzel und maximal 1 MiB pro Antwort. Bei einer Dateianfrage liegt die Aufnahme als 24-kHz-Mono-WAV mit 16 Bit im Arbeitsspeicher. Außerhalb der Startprüfung gelten für den HTTP-Verbindungsaufbau und die manuelle Schlüsselprüfung jeweils 15 Sekunden, für eine vollständige Datei- oder Textanfrage 120 Sekunden. Bei Groq muss die Aufnahme mindestens 10 ms lang sein, bei ElevenLabs mindestens 100 ms. Die App prüft zusätzlich die Hörbarkeit.
