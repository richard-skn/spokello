[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/ANDROID.md)

# Spokello für Android

**[Android 0.1.2 herunterladen](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.apk) · [SHA-256-Prüfsumme](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.apk.sha256)**

Für Android ab 12 gibt es die APK **0.1.2** (Build 12, `app.whisperless.android`). Auf Android diktierst du in einen bearbeitbaren Entwurf und kannst ihn anschließend kopieren oder teilen. Die App ersetzt keine Systemtastatur.

## Erstes Diktat

1. Vergleiche zuerst die SHA-256-Summe mit der veröffentlichten Prüfsumme. Öffne dann die Datei `Spokello-0.1.2.apk` auf deinem Android-Gerät. Prüfe bei der Installation den App-Namen. Für Updates brauchst du eine APK mit derselben [Signatur](https://developer.android.com/studio/publish/app-signing). Eine Deinstallation löscht die lokalen Einstellungen und Schlüssel.
2. Die App startet mit **Auf diesem Gerät**. Android braucht dafür einen lokalen Erkennungsdienst und das passende Sprachpaket für die Systemsprache. Fehlt der Dienst, kannst du den Entwurf weiter von Hand bearbeiten oder einen Anbieter wählen.
3. Öffne bei Bedarf die **Einstellungen** über die Regler oben rechts. Wähle **Spracherkennung**, danach das Modell. Füge bei einem Cloud-Dienst deinen eigenen API-Schlüssel ein. **OK** speichert die Auswahl lokal. Die Eingabe wird auf Format und bekannte Verwechslungen geprüft. Eine Onlineprüfung findet beim Speichern nicht statt.
4. Erlaube das Mikrofon. Die Freigabe startet keine Aufnahme. Tippe zum Starten und Stoppen auf die Sprechtaste. Bei **Beim Sprechen halten** beendet Loslassen die Aufnahme. Ziehe zum Verwerfen den Finger von der Taste. Mit Tastatur und Bedienungshilfen schaltet die Taste bei jedem Auslösen um.
5. Bei der lokalen Erkennung kann eine Pause das Diktat beenden. Bei einer Cloud-Aufnahme siehst du die Dauer und den ausgewählten Dienst. Erst **An … übertragen** schickt das Audio an diesen Dienst und kann Kosten verursachen. **Aufnahme verwerfen** löscht die wartende Aufnahme aus der App.
6. Weitere Diktate kommen in eine neue Zeile. Mit **Kopieren** legst du den ganzen Entwurf in die Systemzwischenablage. **Teilen** öffnet die Android-Auswahl mit einer Vorschau. **Leeren** fragt vor dem Löschen nach. Ein Wechsel der Ausrichtung erhält den Entwurf. Android kann ihn beim Beenden des Prozesses verlieren.

## Hinweise ab Android-Version 0.1.2

Beim ersten Öffnen nach einem Update zeigt Spokello die installierte Version und die Android-Änderungen an. Unter **App-Updates** kannst du die Punkte erneut lesen. Bei einer Erstinstallation entfällt die Meldung. Für Updates von älteren APKs ohne Versionsmerker vergleicht die App die lokalen [Installationszeiten von Android](https://developer.android.com/reference/android/content/pm/PackageInfo#lastUpdateTime). Ausgaben ohne passende APK werden übersprungen. Zu einer angebotenen APK müssen weiterhin Katalog und Signatur vorliegen.

## App-Updates

Wenn du von einer früheren Ausgabe wechselst, öffne die signierte APK über der bisherigen Installation. Sie muss zum bisherigen Zertifikat passen. Damit bleiben Schlüssel und Einstellungen erhalten. Bei einem Signaturkonflikt zuerst die Herkunft der APK und das bisherige Zertifikat klären. Eine Neuinstallation nach dem Löschen verwirft deine lokalen Daten.

Unter **Einstellungen · App-Updates** siehst du die installierte Version und das letzte Ergebnis. **Jetzt suchen** funktioniert auch bei ausgeschalteter Automatik.

1. Standardmäßig prüft Spokello beim Prozessstart und über [Androids JobScheduler](https://developer.android.com/reference/android/app/job/JobInfo.Builder#setPeriodic(long)) ungefähr alle zwölf Stunden, sofern ein Netz verfügbar und der Akkustand ausreichend ist. Android kann den Job verschieben. Nach einem Geräteneustart wird er beim nächsten Öffnen neu eingerichtet. Ein erneutes Öffnen innerhalb von fünf Minuten im selben Prozess löst keine weitere automatische Anfrage aus.
2. Die Suche läuft ohne Popup. Ein gültiges Paket wird im App-Cache vorbereitet. **Bei neuen Versionen benachrichtigen** ist freiwillig und standardmäßig aus. Android 13 und neuer fragt erst beim Aktivieren nach der [Benachrichtigungsfreigabe](https://developer.android.com/develop/ui/compose/notifications/notification-permission).
3. Tippe bei einem verfügbaren Paket auf **Installation erlauben**, falls nötig. Android öffnet die [Freigabe für die Installationsquelle](https://developer.android.com/reference/android/content/pm/PackageManager#canRequestPackageInstalls()). Kehre zu Spokello zurück und tippe auf **Installieren**. Android [fragt vor jeder Installation nach](https://developer.android.com/reference/android/content/pm/PackageInstaller.SessionParams#setRequireUserAction(int)). Du kannst die Freigabe danach wieder entziehen. Eine Unternehmensrichtlinie, die Geräteprüfung oder eine abweichende Signatur kann die Installation blockieren.

### Daten und Sicherheitsgrenzen

- Auch im lokalen Diktiermodus kontaktiert die aktivierte Updatesuche GitHub. GitHub erhält dabei Verbindungsdaten einschließlich IP-Adresse. Ton, Text, Diktiermodell und Sprachdienst-Schlüssel bleiben aus den Anfragen heraus. **Automatisch prüfen und laden** ausschalten beendet die regelmäßige Suche und entfernt das vorbereitete Paket. Eine bereits versandte Anfrage lässt sich nicht zurückholen.
- Für die öffentlichen Downloads ist kein GitHub-Zugang nötig. Wenn du früher einen Zugang gespeichert hast, entfernst du ihn lokal über **GitHub-Zugang verwalten → Entfernen**. Einen nicht mehr benötigten Zugang widerrufst du zusätzlich bei GitHub.
- Die App liest die zehn von der [Release-API](https://docs.github.com/en/rest/releases/releases#list-releases) gelieferten Einträge. Ab Version 0.1.0 überspringen stabile Installationen Entwürfe und Vorabversionen. Erforderlich sind ein passender Versions-Tag, eine neuere Version und eine höhere Buildnummer.
- Fehlen APK, Manifest oder Signatur, prüft die App weitere Einträge. Gibt es nur unvollständige neuere Veröffentlichungen, weist sie darauf hin. Gegenüber einem gültigen vorbereiteten Paket dürfen weder Version noch Buildnummer sinken. Bei gleicher Buildnummer müssen Version, Dateigröße und SHA-256 übereinstimmen. So kann die App ein neu signiertes Manifest übernehmen, ohne dieselbe APK erneut zu laden.
- Ablaufzeit, exakter APK-Name, Länge bis 32 MiB, SHA-256, Paketkennung, Versionsname, Buildnummer und [aktuelles APK-Signaturzertifikat](https://developer.android.com/reference/android/content/pm/SigningInfo#getApkContentsSigners()) werden geprüft. Vor der Übergabe an Android prüft die App das Paket erneut. Beim Schreiben in die Installationssitzung berechnet sie den Hash noch einmal. Es gibt höchstens einen vorbereiteten Stand und während des Downloads eine temporäre Datei. Abgebrochene Downloads werden beim Aufräumen verworfen, abgelaufene oder ersetzte Pakete entfernt. Nach einer erfolgreichen Aktualisierung entfernt die App ihre Cachekopie. Manuell im Download-Ordner gespeicherte APKs bleiben unberührt.
- Für die Direktinstallation nutzt die App neben Internet und Mikrofon die Android-Berechtigungen `ACCESS_NETWORK_STATE`, `POST_NOTIFICATIONS` und `REQUEST_INSTALL_PACKAGES`. Installiere nur Pakete mit verlässlicher Herkunft. Wenn Android die Installation blockiert, prüfe Quelle, Signatur und Geräterichtlinien.

## Verarbeitung und Daten

Die [Modellliste](../android/src/app/whisperless/android/Provider.java) entspricht den zwölf Dateimodellen im [Desktop-Katalog](ANBIETER.md). Die Auswahl bleibt für jeden Anbieter getrennt erhalten. Bei Cloud-Anfragen gibt die App keine einzelne Sprache vor. Bei Deepgram gilt der mehrsprachige Modus.

| Anbieter | Modelle | Übertragung |
| --- | --- | --- |
| [OpenAI](https://developers.openai.com/api/docs/guides/speech-to-text) | `gpt-transcribe`, `gpt-4o-mini-transcribe`, `gpt-4o-transcribe`, `whisper-1` | WAV und Modell als Formulardaten |
| [ElevenLabs](https://elevenlabs.io/docs/api-reference/speech-to-text/convert) | `scribe_v3`, `scribe_v2` | WAV mit `model_id`, ohne Zeitmarken und Geräuschbeschriftung |
| [Groq](https://console.groq.com/docs/speech-to-text) | `whisper-large-v3-turbo`, `whisper-large-v3` | WAV und Modell als Formulardaten |
| [Mistral](https://docs.mistral.ai/studio/audio/speech-to-text/transcribe-files) | `voxtral-mini-transcribe-3`, `voxtral-small-transcribe-3` | WAV und Modell als Formulardaten |
| [Deepgram](https://developers.deepgram.com/reference/speech-to-text/listen-pre-recorded) | `nova-3` | WAV direkt mit `language=multi`, Zeichensetzung und `mip_opt_out=true` |
| [xAI](https://docs.grok.com/developers/model-capabilities/audio/speech-to-text) | `grok-voice-transcribe-2.0` | Modell und WAV als letztes Formularfeld |

- **Lokal** ruft die App ausschließlich [Androids Erkennung auf dem Gerät](https://developer.android.com/reference/android/speech/SpeechRecognizer#createOnDeviceSpeechRecognizer(android.content.Context)) auf. Sie wechselt bei Fehlern nie selbstständig in die Cloud. Dienst, Sprachpaket und Mikrofon hängen vom Android-Gerät ab.
- **Cloud** nutzt [AudioRecord](https://developer.android.com/reference/android/media/AudioRecord) im Vordergrund. Bis zu acht Minuten Mono-Ton mit 16 Bit und 24 kHz, ersatzweise 16 kHz, liegen im Arbeitsspeicher. Zu kurze und zu leise Aufnahmen bleiben lokal. Beim Verlassen der App oder Drehen des Bildschirms bricht ein laufender Vorgang ab. Bereits übertragene Daten lassen sich nicht zurückholen.
- **Sprachanfragen** gehen per [HTTPS](../android/src/app/whisperless/android/Upload.java) an feste Ziele. Der Schlüssel steht im passenden HTTP-Header. Beim Diktat folgt die App keinen Weiterleitungen und wiederholt keine Anfrage von sich aus. Der Verbindungsaufbau hat 15 Sekunden Zeit, die gesamte Übertragung 120 Sekunden. Die Antwort ist auf 1 MiB begrenzt. Bei HTTP-Fehlern liest die App den Antworttext des Dienstes nicht aus. Der bestehende Entwurf geht nie mit. Eine weitere Textkorrektur, Live-Übertragung oder Synchronisierung gibt es in dieser Ausgabe nicht.
- **Zugangsdaten.** Verwende einen regulären API-Schlüssel des gewählten Dienstes. Administrative Schlüssel, Einmaltoken, erkannte Git-Zugänge und vollständige HTTP-Header lehnt Spokello ab. Die Formatprüfung kann unbekannte Präfixe übersehen. Prüfe bei einem Anmeldefehler Modellzugriff, Berechtigungen und Guthaben beim betreffenden Anbieter.
- **Aufbewahrung.** Was ein Dienst speichert, hängt vom Konto und den Bedingungen des Anbieters ab. Die App setzt bei Deepgram `mip_opt_out=true` und nutzt bei ElevenLabs die Standardeinstellungen für die Protokollierung. [Mehr zu den Anbietern](ANBIETER.md#welche-daten-gehen-wohin).
- **Schlüssel** liegen je Anbieter mit AES-256-GCM verschlüsselt in den App-Einstellungen. Den zugehörigen, nicht exportierbaren AES-Schlüssel verwaltet [Android Keystore](https://developer.android.com/privacy-and-security/keystore). Beim Eingeben und beim Versand liegt der API-Schlüssel vorübergehend im Arbeitsspeicher vor. Ein kompromittiertes Gerät kann diesen Schutz unterlaufen. **Schlüssel löschen** entfernt den lokalen Zugang für den ausgewählten Anbieter. Eine Sperre beim Anbieter ist ein eigener Schritt.
- **Entwurf und Freigabe** bleiben ohne lokale Verlaufsdatei. Die App schließt Einstellungen von [Sicherung und Gerätekopie](https://developer.android.com/identity/data/autobackup) aus. Schlüsseldialog und gefüllter Entwurf sind für [Screenshots gesperrt](https://developer.android.com/reference/android/view/WindowManager.LayoutParams#FLAG_SECURE). Die Schaltfläche **Kopieren** markiert den Text als [vertraulich](https://developer.android.com/privacy-and-security/risks/secure-clipboard-handling). Tastatur, Zwischenablage und Ziel-App verarbeiten Daten eigenständig. Kopierte Inhalte löscht **Leeren** dort nicht. Bei über 100.000 UTF-16-Einheiten den Text in Abschnitten kopieren.

## Lokal bauen

Benötigt werden Python 3, ein JDK mit `java`, `javac` und `keytool` im Suchpfad sowie Android SDK Platform 36 mit Build Tools 36.0.0. `ANDROID_HOME` oder `ANDROID_SDK_ROOT` zeigt auf das SDK. [Das Buildskript](../android/build.py) arbeitet offline, installiert nichts und braucht weder Gradle noch Drittbibliotheken. Die Versionsnummer stammt aus [Cargo.toml](../crates/core/Cargo.toml), die Buildnummer aus [Info.plist](../macOS/Resources/Info.plist).

Im Projektordner erstellst du eine lokal signierte APK ohne dauerhaft hinterlegte Signaturidentität.

```sh
python3 -I -B android/build.py
```

Die Datei landet unter `target/android/Spokello-<Version>-debug.apk`. Für jeden solchen Lauf wird eine neue Signaturidentität erzeugt. Ein erneuter Build eignet sich daher nicht als Update der installierten Ausgabe. Die Versionsnummer folgt dem Quellstand und kann bereits höher sein als die der veröffentlichten Android-APK.

Für eigene signierte Pakete gibst du zwei absolute Dateipfade außerhalb des Repositorys an. Der PKCS#12-Speicher enthält genau eine Signaturidentität. Die zweite Datei enthält das Passwort. Halte beide Dateien nur für dein Benutzerkonto lesbar und bewahre sie geschützt für spätere Aktualisierungen auf.

```sh
python3 -I -B android/build.py \
  --keystore "$WHISPERLESS_ANDROID_KEYSTORE" \
  --password-file "$WHISPERLESS_ANDROID_PASSWORD_FILE"
```

Unter `dist/` findest du `Spokello-<Version>.apk` und die zugehörige `.sha256`. Das Buildskript prüft Ausrichtung, Paketkennung, Version, Berechtigungen, Startaktivität, Signatur und Dateitypen. Eine selbst signierte APK hat eine andere Identität als die veröffentlichte App.

Mit dem SDK kannst du das Zertifikat noch einmal kontrollieren. Setze `APK` auf den Pfad der erzeugten Datei und vergleiche den angezeigten Fingerabdruck mit dem erwarteten Zertifikat.

```sh
"$ANDROID_HOME/build-tools/36.0.0/apksigner" verify --verbose --print-certs "$APK"
```

Für den integrierten [Updateweg](UPDATES.md#vertrauenskette-und-grenzen) sind ein gültiger signierter Katalog und eine passende APK im selben Release erforderlich.
