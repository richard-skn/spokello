[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/SPRACHE.md)

# Diktieren mit Spokello

Setze den Cursor in ein Textfeld. Halte auf dem Mac **⌃ ⌥ 2** gedrückt, sprich und lass los. Unter Linux und Windows ist **Strg+Alt+2** voreingestellt. Wenn du die Belegung geändert hast, schau unter **Tastenkürzel** nach. Spokello fügt den fertigen Text in ein bestätigtes Feld ein. Wann du ihn abschickst, entscheidest du.

Unter **Anbieter** richtest du [lokale Modelle](LOKAL.md) und [API-Zugänge](ANBIETER.md) ein. Das Durchsehen des Katalogs ändert deine Auswahl nicht. Auf dem Mac legst du unter **Audio & Sprache** das Sprachmodell für Diktate, Notizen und Meetings fest. Für Notizen und Meetings kannst du auch **Wie bei Diktaten** wählen. Die Gliederung hängt vom Modus und beim gemeinsamen Diktat auch von der aktiven App ab.

## Wohin Ton und Text gehen

| Deine Wahl | Was übertragen wird |
| --- | --- |
| **Lokal · Open Source** | Nach dem einmaligen Modelldownload bleiben Aufnahme und Text bei der Erkennung auf deinem Gerät. Der Helfer verarbeitet das Diktat nach Aufnahmeende ohne API-Schlüssel. Live und eine zusätzliche Online-Korrektur des Diktats sind dabei ausgeschlossen. |
| **Nach dem Diktat** (API, Standard) | Sobald du die Aufnahme beendest und die lokale Tonprüfung gelingt, geht eine WAV-Datei aus dem Arbeitsspeicher an OpenAI, Groq, Mistral, Deepgram, ElevenLabs oder xAI. Mit Esc während der Aufnahme verwirfst du den Ton vor dem Versand. |
| **Live** (nur OpenAI) | Bereits während du sprichst, geht Ton an `gpt-live-transcribe`. In der Einrichtung erscheinen vorläufige Wörter. Erst nach dem Aufnahmeende wird der bestätigte Text weiterverarbeitet. |
| **OpenAI als Sprachanbieter** | Die Sprachanfrage enthält keinen Chatverlauf. Bei **Diktieren**, **Intelligent korrigiert** und **KI-Prompt** ist die anschließende Textbearbeitung mit OpenAI voreingestellt. Auf dem Mac überspringt **Schnell** diese Bearbeitung. [Ausnahmen](#was-nach-dem-loslassen-zeit-kostet) sparen den zweiten Aufruf. |
| **Andere API-Anbieter** | Sie erhalten die Aufnahme, die Modellwahl und je nach Modell Sprachhinweise. Gesprächsausschnitte und Textaufträge gehören nicht zur Sprachanfrage. Eine weitere Textanfrage hängt von deiner Auswahl ab. |

Unter **Audio & Sprache → Diktate → Textkorrektur** wählst du auf dem Mac **Schnell** für die lokale Gliederung oder ein Textmodell von OpenAI, Anthropic, Groq oder Mistral. Dafür brauchst du einen Zugang beim gewählten Textdienst. Bei einem Wechsel des Sprachanbieters prüfe die Auswahl erneut. Ein fehlender Schlüssel für die Korrektur lässt die Gliederung lokal.

Bei einer freigegebenen Textanfrage erhält der gewählte Textdienst den erkannten Wortlaut und auf dem Mac gegebenenfalls den freigegebenen Gesprächsausschnitt. Diese zweite Anfrage enthält kein Audio. **Originalgetreu** überspringt sie immer. Der [Terminalstil](#im-terminal) des gemeinsamen Diktats kommt ebenfalls ohne eigene Textanfrage aus. Bei einem Cloud-Diktat läuft die Spracherkennung selbst beim gewählten Anbieter.

Die [Anbieterübersicht](ANBIETER.md) beschreibt die zwölf API-Dateimodelle, Sprachhinweise, Schlüsselprüfungen und Datenwege.

In der [GTK-App](../linux/src/views/processing.rs) unter [Linux](LINUX.md) und [Windows](WINDOWS.md) wählst du das Sprachmodell und die **Nachbearbeitung** unter **Audio & Sprache → Diktate**. Für **Notizen** und **Meetings** lassen sich getrennte Modelle für Sprache und Text einstellen. Bei **Diktieren** kann GTK den [Schreibstil anhand der Ziel-App](../linux/src/desktop/shared.rs) anpassen. Im Privatmodus, in der Einrichtung und bei der schnellen Notiz entfällt [diese Anpassung](../linux/src/audio.rs). GTK übergibt beim [Diktat](../linux/src/capture.rs) keinen Gesprächsausschnitt.

Die [Linux-Kommandozeile](ARCH-LINUX.md) verwendet ebenfalls `standard`, erkennt aber keine Ziel-App. Dort erlaubt bei einem anderen API-Anbieter erst die ausdrückliche Angabe von `--text-model` die zusätzliche Textübertragung an OpenAI.

## Mikrofon und Modell auf dem Mac einrichten

| Prüfung auf dem Mac | Was sie zeigt |
| --- | --- |
| **Audio & Sprache → Pegel testen** | Bis zu zwölf Sekunden lang siehst du den lokalen Mikrofonpegel. Die App speichert und sendet dabei keinen Ton. |
| **Anbieter → Lokal · Open Source** | **Aktiv** bedeutet, dass die [Modelldatei geprüft](LOKAL.md) und der Helfer verfügbar ist. |
| **Anbieter → API → Prüfen** | Die [Leseanfrage](../crates/speech/src/providers.rs) enthält kein Audio. OpenAI, Anthropic, Groq und Mistral bestätigen die Sichtbarkeit des Modells. Deepgram prüft den Token, xAI den Schlüssel- und Teamstatus. Bei [ElevenLabs](ANBIETER.md) belegt die Modellliste weder einen gültigen Schlüssel noch den Zugriff auf Scribe. |
| **Einrichtung → Dein erstes Diktat** | Die [gewählte Erkennung](../macOS/UI/Audio.swift) verarbeitet deine Stimme. Die App zeigt das Ergebnis an, ohne es in den Verlauf oder ein fremdes Feld zu schreiben. |

Das erste Diktat in der Einrichtung läuft mit einem lokalen Modell offline. Bei einer API können die Spracherkennung und eine zusätzliche Textbearbeitung Kosten verursachen. Die Sprechtaste verwendet im Standardbetrieb **Diktieren**, bei getrennten Modi **Originalgetreu**. Bei einem Fehler bleiben Modell und Anbieter unverändert.

## Audio und Kontext

Die Eingabe ist vorzeichenbehaftetes 16-Bit-PCM, mono, 24 kHz, höchstens acht Minuten. Acht Minuten ergeben eine WAV-Datei mit 23.040.044 Byte. Der Kern lehnt Aufnahmen unter einer Sechstelsekunde und solche mit weniger als drei hörbaren 20-ms-Abschnitten ab. Auch Geräusche können diese Schwelle erreichen.

Sprachhinweise wie `de` und `en` lassen sich gemeinsam auswählen. Welche davon übertragen werden, hängt vom [API-Modell](ANBIETER.md) ab. Bei [lokalem Whisper](LOKAL.md) gibt die Mac-App nur eine einzelne unterstützte Sprache vor. Sonst erkennt Whisper die Sprache automatisch. Die gewählten Kürzel bleiben für API-Modelle erhalten.

**Chatkontext ist auf dem Mac anfangs aus.** Bei aktiver Textkorrektur und deiner Freigabe kann der gewählte Textdienst einen Ausschnitt am Cursor erhalten. Mit der gesonderten Option **Schreibweisen aus dem Chat** kommen bis zu sechs erkennbare Begriffe aus sichtbaren Nachrichten eines zugeordneten ChatGPT- oder Claude-Webgesprächs infrage. Der [Kern](../crates/core/src/safety.rs) filtert die Hinweise und begrenzt sie zusammen auf 480 Zeichen. Die Spracherkennung erhält den Ausschnitt nicht. [Beispiele und Grenzen](UEBERGABE.md)

Die Desktop-Apps setzen ausdrücklich aktivierte [Schreibweisen](WOERTERBUCH.md) lokal ein. Die Liste wird keinem Modell als Hinweis mitgegeben. Bei erkannten Zugangsdaten im Rohtext entfällt die zusätzliche Textanfrage. Der [Filter](DATEN.md#was-der-filter-für-zugangsdaten-erkennt) kann Geheimnisse übersehen. Den Ton prüft er nicht.

Bei Diktaten aus der Einrichtung, erneuten Transkriptionen, ausgeschlossenen Ausgangs-Apps und im Privatmodus entfällt der Chatkontext. Die gewählte Sprach- und Textverarbeitung bleibt aktiv. Eine erneute Transkription nutzt das gewählte Dateimodell, auch bei aktiviertem Live-Modus. Für [Meetings](MEETINGS.md) gibt es eine eigene Bestätigung vor dem Cloud-Versand.

### Die beiden Übertragungswege bei OpenAI

Für jedes neue OpenAI-Diktat rufen die Desktop-Clients nach `begin` einmal `connect` auf einem Hintergrundthread auf. Das Mikrofon liefert während der [Startprüfung](ANBIETER.md#verbindung-zu-beginn-eines-diktats) weiter Ton an den Kern. Auch bei frühem Loslassen wartet der Abschluss auf das Ergebnis. Im Dateimodus prüft der Kern die Modell-ID und kann für den späteren Upload dieselbe Verbindung nutzen.

Der Datei-Upload übermittelt `dictation.wav` als `audio/wav`. Bei `gpt-transcribe` stehen die Sprachhinweise in den Formularfeldern `languages[]`. Meldet OpenAI eine Modell-ID zurück, muss sie der Auswahl oder einer datierten Version davon entsprechen. Antworten ohne Modell-ID bleiben verwendbar. Dann gibt es keine gesonderte Modellbestätigung.

Bei der Live-Erkennung wartet `connect` über `Live::wait_ready` auf ein passendes `session.updated`. Danach übergibt der Kern den gepufferten Ton und alle weiteren Blöcke an `push`. Die Live-Sitzung sendet `audio/pcm` in 100-ms-Blöcken. Hinweise gehen als JSON-Listen an OpenAI. `partial` liefert die vorläufige Vorschau. Die Sitzung wartet bei Sprechpausen auf das ausdrückliche Ende. Beim Loslassen kann der Mac mit `sealLive` den Rest und den Abschluss bereits in die Warteschlange legen, während er das Zielfeld prüft. `finish` holt das bei Bedarf nach und wartet auf das Ergebnis. Jede Äußerung wird nur einmal abgeschlossen. Die Bestätigung `input_audio_buffer.committed` und das Ereignis `conversation.item.input_audio_transcription.completed` müssen dieselbe `item_id` tragen. Die Reihenfolge der beiden Ereignisse ist unerheblich. Fehlt das [optionale Feld `delta`](https://developers.openai.com/api/reference/resources/realtime/server-events), setzt die Sitzung die Aufnahme ohne diesen Vorschautext fort.

Bei den älteren [OpenAI-Dateimodellen](ANBIETER.md) und eigenen IDs außerhalb der Familie `gpt-transcribe` verwendet die [App](../crates/speech/src/http.rs) bei genau einer Sprache einen einzelnen Sprachcode.

### Wechsel des Eingabefelds

Bei externen Diktaten merken sich Mac und Windows standardmäßig das erste bestätigte Feld und den zugehörigen Schreibstil. Ein Wechsel zu einer anderen App liefert keinen neuen Kontext und gibt kein neues Ziel frei. Für das [Einfügen im Hintergrund](UEBERGABE.md) prüft Spokello das ursprüngliche Feld beim Stopp und vor dem Schreiben erneut. Fehlt schon beim Start ein eindeutiges Ziel, wird ein später gewähltes Feld nicht automatisch verwendet.

Ist **Im ursprünglichen Textfeld einfügen** ausgeschaltet, verfolgt die Mac-App das Eingabefeld bis zum Loslassen der Sprechtaste. Danach prüft sie das festgelegte Ziel erneut. Ein späterer Wechsel leitet das Ergebnis nicht automatisch um. Beim Wechsel der aktiven App und regelmäßig innerhalb derselben App prüft sie den Fokus. Ein neues Feld liefert für das laufende Diktat weder einen neuen Gesprächsausschnitt noch ein neues Projekt. Feste Notizzielwahl, Einrichtungsdiktat und Wiederholung folgen dem Fokus nicht.

Meldet der Mac den Wechsel mit `targetChanged`, entfernt der Kern die bisherigen Hinweise vor dem nächsten Versand. Das gilt auch zwischen Transkription und Textbearbeitung. Der Wechsel bleibt für diesen Versuch vermerkt, auch bei Rückkehr ins erste Feld.

Ein bereits abgeschickter Textauftrag lässt sich durch einen Fokuswechsel nicht zurückholen. Geht ein Zielwechsel noch vor Abschluss im Kern ein, verwirft er eine vorliegende Modellfassung mit vorherigem Feld- oder Projektkontext. In diesem Fall verwendet er den Rohtext. Er schickt keine zweite Korrekturanfrage. Die [Regeln für die Zuordnung](DATEN.md#schnittstelle-für-den-app-kern) gelten bis zum Abschluss im Kern.

Wenn bereits Kontext aus dem ersten Feld oder Projekt verwendet worden sein kann, verlangt die App vor dem Einfügen in ein neues Feld eine Zielbestätigung. Das gilt auch bei einer Auswahl im neuen Feld. Beim gemeinsamen Diktat aktualisiert der Mac außerdem den Schreibstil. Ändert sich dieser während der Textanfrage, verwirft der Kern die Fassung für die vorherige App und kann den Text für das neue Ziel lokal gliedern. Eine späte Fokusänderung macht einen abgeschlossenen Speichervorgang nicht rückgängig.

## Was nach dem Loslassen Zeit kostet

Bei eingeschalteter Pegelanzeige wechselt die Welle nach dem Stopp direkt zur Verarbeitungsanimation. Sie zählt keine Sekunden und hat keine Mindestlaufzeit. Eine Runde entspricht keinem bestimmten Fortschritt. Bei reduzierter Bewegung bleibt die Anzeige ruhig. Die Aufnahmedauer im Verlauf und die Messwerte in der Einrichtung bleiben erhalten.

Bei einem Live-Diktat in ein anderes Programm können auf dem Mac der Abschluss der Sprachübertragung und die letzte Zielprüfung gleichzeitig laufen. Zum Schreiben muss das Ziel weiterhin stimmen. Bei einem [lokalen Diktat](LOKAL.md) kann Spokello den Helfer für kleinere Modelle schon beim Sprechen vorbereiten. Er bekommt den Ton erst nach dem Stopp. Beide Wege können die Wartezeit verkürzen. Die Erkennung und eine gewählte Textbearbeitung müssen trotzdem zu Ende laufen.

Beim Loslassen darf die Prüfung nur das bereits festgelegte Eingabefeld bestätigen. Die Abfrage läuft im Hintergrund, damit die Welle weiterläuft und Esc reagiert. Bei geändertem Ziel, weiterer Eingabe im Zielprogramm oder ausbleibender Bestätigung innerhalb von 850 ms verliert das Feld die Freigabe. Der Text bleibt dann als Entwurf verfügbar. Eine verspätete Antwort darf weder ein anderes Ziel wählen noch den Auftrag erneut abschließen.

Nach einem Schreibversuch kann das Feld selbst noch Zeit brauchen, bis der neue Text lesbar ist. Die App prüft die Rückmeldung in kurzen Abständen und schreibt dabei kein zweites Mal. Falls im [Verlauf](UEBERGABESTATUS.md) **Einfügen nicht bestätigt** steht, prüfe zuerst das Zielfeld. Der Text kann dort bereits angekommen sein.

Die Einstellung **Textkorrektur** gilt getrennt von der Übertragungsart. Mit **Schnell** verarbeitet Spokello das Transkript lokal weiter. Es liest dafür keinen Gesprächsausschnitt. Die Spracherkennung selbst kann weiterhin kostenpflichtig sein. Bei einem gewählten Textmodell kann eine zusätzliche Anfrage Formulierungen überarbeiten. In der Einrichtung stehen die Zeitangaben und verwendeten Modelle unter dem Ergebnis. Bei getrennten Modi verwendet der Halteknopf nur **Originalgetreu**. Für einen Vergleich mit Korrektur nutze das entsprechende Kürzel oder den Standardmodus.

Unter **Audio & Sprache → Live-Vorschau** bestimmst du, wie viel Ton das Live-Modell vor der Ausgabe von Zwischentext berücksichtigt. „Früh“ wählt `low`, „Ausgewogen“ wählt `medium` und „Gründlich“ wählt `high`. Eine frühe Vorschau kann Wörter ungenauer wiedergeben. Die Wartezeit auf den fertigen Text ist damit nicht festgelegt.

Bei lokaler Erkennung, **Originalgetreu**, im Terminalstil des gemeinsamen Diktats und ohne freigegebene Textbearbeitung reicht die Spracherkennung. Andernfalls erhält der gewählte Textdienst in der Regel anschließend den endgültigen Wortlaut. Bei Verarbeitung nach dem Diktat teilen sich Upload und Textbearbeitung innerhalb desselben Versuchs einen HTTP-Client mit Verbindungspool und eine Tokio-Laufzeit. Gehen beide Anfragen an OpenAI und hält der Server die Verbindung offen, kann die zweite Anfrage den Verbindungsaufbau sparen. Jede Anfrage erhält ihren eigenen Autorisierungsheader. Der Client endet mit dem Diktat. Live-Audio hat weiterhin eine eigene WebSocket-Verbindung. Es gibt weder Vorabanfragen zum Aufwärmen noch eine zweite Korrekturanfrage für Zwischentexte.

Eine [eng begrenzte Ausnahme](../crates/core/src/engine.rs) gilt bei **Diktieren** und **Intelligent korrigiert** für bereits fertige Antworten. Die Schreibweise muss einschließlich Großschreibung genau einem der folgenden Ausdrücke mit einem abschließenden Punkt oder Ausrufezeichen entsprechen.

- Auf Deutsch gelten „Ja“, „Nein“, „Okay“, „Danke“, „Danke schön“, „Vielen Dank“, „Gerne“, „Alles klar“, „Bis später“, „Bis morgen“, „Passt“ und „Verstanden“.
- Auf Englisch gelten „Yes“, „No“, „Thanks“, „Thank you“ und „Got it“.

Der Kern übernimmt etwa „Vielen Dank!“ direkt und meldet `finishedReply: true`, wenn keine Kontexthinweise oder Schlüsselwörter vorliegen und die Ersetzungen den Wortlaut unverändert lassen. Bei Diktaten aus der Einrichtung, Wiederholungen und dem ausdrücklichen Notizziel entfällt diese Ausnahme. „danke“, „Danke?“ und „Vielen Dank für die Hilfe!“ erfüllen die Bedingung ebenfalls nicht.

| Zeitwert | Messbereich |
| --- | --- |
| `transcriptionMs` | Vom Start der Abschlussverarbeitung im Kern einschließlich Tonprüfung bis zum fertigen Transkript. Bei Live zählt nur die Restzeit. |
| `rewriteMs` | Textanfrage einschließlich lokaler Inhaltsprüfung, auch bei einem Fehlversuch. Ohne Textanfrage entfällt dieser Wert. |
| `latencyMs` | Im Kern die gesamte Abschlussverarbeitung einschließlich lokaler Gliederung und gegebenenfalls Speicherung. Für die Anzeige in der Einrichtung misst der Mac vom Beenden der Aufnahme bis zur Rückkehr des Ergebnisses in die Oberfläche. |

Die Teilzeiten enthalten weder den lokalen Wortersatz noch die abschließende Gliederung. Die Gesamtzeit in der Einrichtung umfasst auch das letzte Audiopaket und die Warteschlange. Die Zeit bis zur Einfügung in einer anderen App lässt sich daraus nicht ablesen.

## Abbruch und Privatmodus

Der Rust-Kern vergibt für jeden Versuch ein eigenes Abbruchsignal. Es gilt für den lokalen Helfer, den Datei-Upload, die Live-Verbindung und die anschließende Textbearbeitung. Abbrechen während der Aufnahme verwirft die Live-Sitzung ohne Abschlussanforderung. Während der Verarbeitung beendet das Signal das Warten auf eine Antwort, auch wenn die Abschlussanforderung schon unterwegs ist. Bereits übertragene Daten lassen sich damit nicht zurückholen. Die Oberfläche wartet beim Abbruch auf keine Netzwerkantwort.

Esc verhindert auch dann eine noch ausstehende Einfügung, wenn die Verarbeitung im Hintergrund schon fertig ist. In diesem kurzen Übergang kann eine Speicherung gemäß den gewählten Regeln bereits abgeschlossen sein. Die Meldung weist dann auf den Abschluss hin. Die App meldet einen Abbruch nur für einen noch aktiven Vorgang.

Bei einem Live-Fehler zeigt die App die Ursache auch bei einer sehr kurzen oder stillen Aufnahme an. Unbrauchbaren Ton verwirft sie ohne Abschlussanforderung oder Audioablage. Ausreichend lange, hörbare Aufnahmen können bei aktivierter Audioablage für Fehlerfälle im Verlauf bleiben. Das gilt auch für Ton, der vor einem Verbindungsfehler bereits eingetroffen ist. Bei abgeschalteter Tonablage kann [Live-Diktat retten](UEBERGABE.md) einen Versuch kurz im Arbeitsspeicher halten. Einen neuen Versuch startest du selbst.

Vor dem Speichern prüft der [Kern](../crates/core/src/engine.rs), ob der Versuch noch aktiv ist. Nach einem Abbruch, bei Diktaten aus der Einrichtung und im Privatmodus legt er keine neue Aufnahme ab. Ein privates Diktat erzeugt auch keinen Textverlauf oder Statistikeintrag. Eine ausdrücklich gewählte Notiz kann nach der Prüfung gespeichert werden. Die automatische Ersatznotiz bleibt aus.

`check_key`, `transcribe`, `rewrite` und `finish` gehören auf einen Hintergrundthread. Außerhalb der Startprüfung gelten für den HTTP-Verbindungsaufbau und die manuelle Schlüsselprüfung jeweils höchstens 15 Sekunden. Eine vollständige HTTP-Anfrage darf bis zu 120 Sekunden dauern. Für die automatische Textkorrektur in `standard`, `message` und `structured` gilt eine kürzere Frist von acht Sekunden für die ersten 500 Zeichen und je vier Sekunden für weitere angefangene 500 Zeichen, insgesamt höchstens 120 Sekunden. Bei Zeitüberschreitung bleibt das erkannte Original erhalten. Die Einstellung zur manuellen Prüfung gilt weiterhin. Bewusst angeforderte Bearbeitungen, Prompts und Zusammenfassungen behalten die volle Frist. Auf dem Mac wartet die App auf den Schlüsselbund für ein Diktat höchstens 12 Sekunden. Läuft diese Frist bei einem Live-Diktat mit bereits erfasstem Ton ab, nimmt Spokello bis zum Loslassen weiter auf, sofern die Einstellungen eine Rettung im Arbeitsspeicher oder die Speicherung der Fehleraufnahme erlauben. Eine verspätete Antwort löst keinen Versand aus. Für den Live-Abschluss stehen bei bis zu 30 Sekunden Ton 12 Sekunden zur Verfügung, bei bis zu zwei Minuten 25 Sekunden, darüber 45 Sekunden. Die Zeit beginnt mit dem ersten Abschlussauftrag. Eine parallele Zielprüfung setzt die Frist nicht zurück. Die vorausgehende Schlüsselabfrage und die anschließende Textbearbeitung können die sichtbare Wartezeit verlängern. Bei einem Rückstau liest Spokello weiter die Antworten des Anbieters. So kann etwa eine Kontingentmeldung eintreffen, während die Übertragung noch wartet. Der Fehlercode `SP-LIVE-04` allein sagt nicht aus, ob alle Tondaten angekommen sind.

## Optionale Textbearbeitung

Beim gemeinsamen **Diktieren** wählt die Mac-App den Schreibstil [lokal anhand der Ziel-App](../macOS/App/Preferences.swift). Die Stilwahl braucht weder Chatkontext noch Zugriff auf Browser-Tabs. In die Anweisung an das Textmodell gelangen weder App-Kennung noch Fenstertitel.

- **Allgemeine Textfelder** erhalten den persönlichen Wortlaut mit passenden Absätzen. Kurze Aussagen können unverändert bleiben.
- **Nachrichten** in erkannten Messengern wie WhatsApp, Signal und Telegram bleiben kompakt. Anrede, Ton und Gruß sollen erhalten bleiben. Die lokale Gliederung berücksichtigt ausdrücklich angesagte Listen und verzichtet auf zusätzliche Absätze oder abgeleitete Aufgabenlisten.
- **ChatGPT, Claude und Codex** als Mac-Apps erhalten übersichtlicher gegliederte Eingaben. Hintergrund, Anliegen, Beispiele und Bedingungen sollen erhalten bleiben. Eine Überlegung bleibt eine Überlegung, eine Frage bleibt offen.
- **Unterstützte Terminals** haben einen eigenen, zurückhaltenden [Stil](#im-terminal). Er gilt auch im Privatmodus und bei ausgeschlossenen Apps. Bei anderen ausgeschlossenen Apps und im Privatmodus gilt sonst der allgemeine Stil.

### Getrennte Modi

Unter **Tastenkürzel → Erweitert** kannst du die bisherigen Modi separat belegen. Sie verwenden jeweils den gewählten Modus unabhängig von der Ziel-App.

| Voreinstellung | Modus | Ergebnis |
| --- | --- | --- |
| ⌃ ⌥ 1 | **Originalgetreu** | Der ursprüngliche Wortlaut der Erkennung ohne weitere Textanfrage oder automatische Gliederung. |
| ⌃ ⌥ 2 | **Intelligent korrigiert** | Das Textmodell glättet Satzbau und Zeichensetzung, entfernt Fülllaute und versehentliche Wiederholungen und bewahrt Anrede, Perspektive und Ton. |
| ⌃ ⌥ 3 | **KI-Prompt** | Das Textmodell ordnet Ziel, Kontext und Anforderungen. Eine Bitte kann zum direkten Auftrag werden. Eine reine Frage bleibt eine Frage. |
| ⌃ ⌥ 4 | **Schnelle Notiz** | Der Korrekturmodus mit dem Notizeingang als Ziel. Dieses Kürzel ist anfangs ausgeschaltet. |

**Auch im KI-Prompt sollen alle Details erhalten bleiben.** Dazu zählen Begründungen, Nebenbemerkungen, Beispiele, Einschränkungen, Ausnahmen, Verbote, Abhängigkeiten und offene Entscheidungen. Bei einer eindeutigen Selbstkorrektur gilt die letzte Fassung. Unklare Stellen sollen im Wortlaut stehen bleiben. Das Modell soll den Auftrag weder ausführen noch zusammenfassen, Fragen beantworten oder Vorgaben hinzuerfinden. Die [lokale Inhaltsprüfung](#inhaltsprüfung-und-rückgriff-auf-den-ausgangstext) kann Abweichungen übersehen.

Die beschriebenen Umformulierungen setzen eine aktivierte Textbearbeitung voraus. Ohne sie bleibt bei **Diktieren**, **Intelligent korrigiert** und **KI-Prompt** die lokale Gliederung verfügbar. Aus einer höflichen Bitte wird dann lokal kein neuer Auftrag.

### Was das Textmodell erhält

Die [Sprachbibliothek](../crates/speech/src/http.rs) trennt Arbeitsauftrag und Quellmaterial. Für die Diktatstile `standard`, `message`, `structured`, `corrected` und `prompt` erhält das gewählte Textmodell den Ausgangstext und die jeweils freigegebenen Hinweise. Eine unvollständige, abgelehnte oder unpassende Modellantwort ergibt einen Fehler.

Die [Textaktionen in Notizen](OBERFLAECHE.md#notizen-auf-dem-mac-und-in-gtk) übermitteln die angezeigte Auswahl oder den ganzen Notiztext an das gewählte Textmodell. Nur die ausdrücklich gewählte Zusammenfassung (`summary`) soll den Inhalt kürzen. Eine [Meeting-Analyse](MEETINGS.md) bittet um Stichpunkte, Entscheidungen und Aufgaben.

| Textanbieter | Anfrage und Antwortverarbeitung |
| --- | --- |
| OpenAI | Responses API ohne Werkzeuge und mit `store: false`. Die Grenze von 8.192 Ausgabetokens enthält auch den Denkaufwand. GPT-6 Luna verwendet `none`, GPT-6.2 Sol und GPT-6.3 Astra jeweils `low`. Bei anderen Modell-IDs bleibt diese Einstellung offen. |
| Groq | Chat Completions mit bis zu 8.192 Ausgabetokens und niedrigem Denkaufwand. |
| Mistral | Chat Completions mit bis zu 8.192 Ausgabetokens. Die App erkennt auch den gleichwertigen versionierten Namen des angebotenen Small-Modells. |
| Anthropic | Messages API mit bis zu 8.192 Ausgabetokens. Die App verwendet einen eigenen Schlüssel für die [Textanfrage](ANBIETER.md). |

Bei OpenAI akzeptiert die Modellbestätigung eine datierte Version des ausgewählten Modells. Bei Antworten mit Phasenangabe verwirft die App Zwischenmeldungen und übernimmt nur `final_answer`. Sie setzt die Textteile ohne zusätzliche Zeilenumbrüche zusammen.

### Lokale Gliederung

Der [Rust-Kern](../crates/core/src/layout.rs) kann auch ohne Textanfrage Absätze und Listen bilden. Er arbeitet dabei mit der fertigen, einzeiligen Fassung. Bei vorhandenen Zeilenumbrüchen, Tabulatoren, Backticks, bestimmten Anführungszeichen, URLs mit `://` oder erkennbarer Befehlssyntax lässt er die Gliederung stehen.

- **Ausdrückliche Aufzählungen** brauchen mindestens zwei zusammengehörige Punkte. „Erstens … zweitens“, „Punkt eins … Punkt zwei“, „A) … B)“ oder wiederholte „Stichpunkt“-Ansagen werden zu nummerierten, alphabetischen oder einfachen Listen. Einzelne Varianten wie „Plan A oder Plan B“ bleiben im Satz. Hat das Modell die Kennzeichnungen einer am Anfang angesagten Liste entfernt, kann der Kern sie bei genau einem vollständigen Satz je Punkt wiederherstellen.
- **Angekündigte Listen ohne Nummerierung** können schon bei zwei klaren Punkten entstehen. „Ich habe zwei Fragen. Wer prüft das? Wann ist der Termin?“ behält die Einleitung und erhält je einen Spiegelstrich pro Frage. Eine genannte Anzahl muss zu den erkannten Punkten passen. Eine Wortreihe wie „Breite, Höhe und Tiefe prüfen“ bleibt zusammen.
- **Ohne Einleitung und Nummerierung** braucht es mindestens drei aufeinanderfolgende, gleichartig formulierte Anweisungen oder Anforderungen. Jede enthält mindestens drei Wörter. Das können etwa drei Aufforderungen oder drei Sätze mit „soll“ oder „muss“ sein. Die Erkennung nutzt ausgewählte deutsche Satzanfänge. Einleitung, gemeinsame Bedingung und abschließende Frage können als eigene Absätze stehen bleiben.
- **Absätze** entstehen an Satzgrenzen, etwa vor „Außerdem“, „Danach“ oder „Wichtig“. Auch längere Gruppen vollständiger Sätze können einen Absatz bilden. In erkannten KI-Chat-Apps und im Prompt-Modus greift diese Regel früher als im allgemeinen Stil. Kurze Nachrichten und fortlaufende Erzählungen sollen zusammenhängend lesbar bleiben.

Aus „Prüfe die Tastenkürzel. Überprüfe das Mikrofon. Vergleiche die Ergebnisse.“ kann in einem allgemeinen Textfeld eine Liste entstehen.

```text
- Prüfe die Tastenkürzel.
- Überprüfe das Mikrofon.
- Vergleiche die Ergebnisse.
```

Gibt das Textmodell den Ausgangstext wortgleich zurück, kann die App zusätzlich einzelne „äh“ und „ähm“ entfernen. Formulierungen wie „das Wort ähm“ behalten den genannten Laut. Nur im Prompt-Modus werden in diesem Fall einige einfache Bitten zu direkten Aufträgen, etwa „Kannst du bitte die Datei prüfen?“ zu „Prüfe die Datei.“ Bei einer verworfenen oder fehlgeschlagenen Modellantwort beschränkt sich die lokale Nachbearbeitung auf die Gliederung. Es erfolgt kein weiterer Modellaufruf.

### Im Terminal

Erkennt **Diktieren** ein unterstütztes Terminal, nimmt der Kern den ursprünglichen Erkennungstext ohne nachgeschaltete Textkorrektur. Nur bei mindestens drei klar parallelen, natürlich formulierten Anweisungen oder Anforderungen in einer einzigen Zeile kann er lokal das Trennzeichen ` • ` einfügen. Das Beispiel von oben bleibt dann eine einzige Zeile.

```text
Prüfe die Tastenkürzel. • Überprüfe das Mikrofon. • Vergleiche die Ergebnisse.
```

Zwei Anweisungen, gewöhnliche Erzählungen, erkannte Befehle wie `git status --short`, Umleitungen und mehrzeiliger Text bleiben unverändert. Spokello fügt keine Zeilenumbrüche oder Shell-Zeichen hinzu. Die Erkennung des Stils ersetzt keine Prüfung des Befehls. Für die separat gewählten Modi unter **Erweitert** gilt weiterhin deren eigene Textverarbeitung.

Wechselst du erst mit dem fertigen Entwurf ins Terminal, kann der Text schon für eine andere App bearbeitet sein. Weicht ein Standarddiktat vom erkannten Wortlaut ab, öffnet **Text prüfen** die [Prüfung des Entwurfs](../macOS/App/Drafts.swift). Das gilt auch für den Verlauf. Du kannst die Fassung bearbeiten oder das vorliegende Original übernehmen. **Zurück** behält Änderungen ohne Freigabe. **Ziel wählen** bestätigt den angezeigten Text.

Erst **Hier einfügen** bestätigt die [aktive Terminaleingabe](MAC-SYSTEM.md#terminal). Zulässig ist eine Zeile mit höchstens 8.192 UTF-8-Bytes ohne Steuer- oder Formatzeichen. Spokello verwendet kurz die Zwischenablage, liest keine Terminalausgabe und drückt keine Eingabetaste. Prüfe die Zeile vor dem Ausführen. Nach einem unbestätigten Schreibversuch bleibt dieser Weg für den Entwurf gesperrt.

### Inhaltsprüfung und Rückgriff auf den Ausgangstext

Vor automatischem Einfügen und automatischer Notizablage vergleicht der Kern die Modellfassung mit ihrem Ausgangstext. Die [lokale Prüfung](../crates/core/src/safety.rs) sucht nach verlorenen Fragen, ausgelassenen Bedingungen und neu hinzugekommenen oder veränderten Aufgaben. Sie vergleicht dafür unter anderem auffällige Inhaltswörter in beide Richtungen. Im KI-Prompt darf eine einfache höfliche Bitte zum Auftrag werden. Auch Änderungen an erkanntem Code oder Text zwischen Backticks lösen eine Warnung aus.

Die Prüfung erkennt deutsche und englische Verneinungen, darunter „keinesfalls“. Sie achtet auf zugehörige Buchstaben wie in „A nicht löschen, B löschen“. Bei einem einzelnen „nicht“ können auch vertauschte Handlungen oder Bezeichnungen auffallen, etwa bei „Nicht öffnen, nur sichern“ oder „Alt nicht löschen, Neu löschen“. Ein Wechsel von „kein“ zu „keine“ allein löst keine Prüfung aus.

Erfasst sind deutsche Zahlwörter bis 99 und gängige Schreibweisen für Uhrzeiten und Beträge. „14 Uhr 30“ und „14:30 Uhr“ gelten als gleichwertig, ebenso „1.200,50 €“ und „1200,50 Euro“ sowie „10.50 Euro“ und „10,50 €“. Der Bindestrich in „A-007“ oder „1-3“ ist ein Trennzeichen.

Der Vergleich prüft Dezimalstellen, Vorzeichen und bestimmte direkt zugeordnete Einheiten zusammen mit der Zahl. Dazu zählen Euro, Dollar, Prozent, Kilogramm, Gramm, Millisekunden und Sekunden. Eine Umstellung im Prompt-Modus darf aus „20 € und 5 %“ nicht „20 % und 5 €“ machen. „5 ms“ und „5 Millisekunden“ gelten als gleichwertig. Eine Umrechnung zwischen Einheiten findet nicht statt.

Der Vergleich berücksichtigt ausgeschriebene deutsche und englische Wochentage und einige Datumsformen wie „1. Mai“ und „01.05.“. „Montag, nein, auf Freitag“ darf zu „Freitag“ werden. Aus „Montag und Freitag“ darf kein Termin verschwinden. Im Prompt-Modus sind Umstellungen zulässig. Eine vertauschte Zuordnung von Uhrzeiten zu Wochentagen oder von Beträgen zu Personen kann dabei unbemerkt bleiben. Das gilt auch für den Bezug einer Verneinung im Satz und für Fehler der Spracherkennung selbst.

Bei mindestens zwei fortlaufenden Listenpunkten ab 1 auf eigenen Zeilen kann der Zahlenvergleich neu hinzugekommene Listennummern auslassen. Die Angaben innerhalb der Punkte werden weiterhin geprüft. Alleinstehende Ziffern und Tageszahlen vor ausgeschriebenen Monatsnamen zählen weiter. Zusätzlich achtet der Vergleich auf markante Großschreibung innerhalb eines Wortes und ausdrücklich eingeführte Namen wie „Frau Schulz“. Das ist keine vollständige Namenserkennung.

Auf dem Mac ist **Allgemein → Diktate → Unsichere Korrekturen prüfen** anfangs aus. Die App setzt dann `originalOnWarning` bei normalen Diktaten und im gemeinsamen Modus auch bei Diktaten aus der Einrichtung und Wiederholungen. Erkennt der Kern eine Abweichung oder schlägt die optionale Überarbeitung fehl, verwirft `finish` die Modellfassung und setzt `usedOriginal: true`. Das Ergebnis kann weiterhin lokale Absätze oder Listen (`locallyFormatted`) enthalten. `rawText` bleibt unverändert. `rewriteWarning` unterscheidet eine mögliche Inhaltsänderung, eine fehlgeschlagene Textbearbeitung und einen Wechsel mit vorherigem Feldkontext. Die Meldung enthält weder Diktattext noch die Fehlermeldung des Dienstes.

Ist der Schalter an, behält die App eine unsichere Modellfassung nur im befristeten Prüfentwurf. Während dieser Prüfung entfällt die lokale Gliederung. „Zurück“ oder Esc behält dort nicht leere Änderungen. Erst „Ziel wählen“ bestätigt den Text. Verlauf und Wortzählung verwenden bei ausstehender Prüfung den Rohtext. Die GTK-App fordert bei Diktaten mit `originalOnWarning: true` die Ausgangsfassung an. Die Linux-Kommandozeile verwendet bei Warnungen im Standardmodus die Ausgangsfassung mit möglicher lokaler Gliederung, in `corrected` und `prompt` den Rohtext.

Ein reiner Speicherfehler bleibt als `warning` sichtbar und löst keine Textprüfung aus (`needsReview: false`). Eine nicht gesicherte Notiz bleibt als befristeter Entwurf verfügbar. Scheitert die Transkription selbst, fehlt der Ausgangstext und es gibt keine Einfügung.

Für Cloud-Anfragen nutzt die Sprachbibliothek [feste HTTPS-Ziele](ANBIETER.md), für Live eine WSS-Verbindung zu `api.openai.com`. Sie folgt keinen Weiterleitungen. Nur den Verbindungsaufbau für Live versucht sie bei vorübergehenden Störungen einmal erneut, bevor sie Einstellungen oder Audio sendet. Jeder Verbindungsversuch hat bis zu drei Sekunden Zeit. Einschließlich einer möglichen Wiederholung nach 180 Millisekunden und der Sitzungsbestätigung bleiben insgesamt sechs Sekunden. Nach dem Senden der Sitzungseinstellungen gibt es keine automatische Wiederholung. Fehlermeldungen übernehmen keine Antworttexte des Dienstes. Die Bibliothek `spokello-speech` selbst schreibt weder Ton noch Text auf die Festplatte. Die App entscheidet über [Notizen, Verlauf und Wiederherstellung](DATEN.md). Lokale Speicherregeln und `store: false` schließen eine Verarbeitung und Aufbewahrung beim Anbieter nicht aus.
