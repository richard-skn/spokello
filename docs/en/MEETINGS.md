# Record and review meetings

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Whisperless](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../MEETINGS.md)

**Meetings** records up to 60 minutes. Recording, transcribing audio, sending text for analysis and saving a note are separate decisions. Before recording, explain the sources you plan to capture and who will process them. Obtain everyone's agreement, including consent to any proposed cloud processing. Check the rules that apply to the conversation.

**Meetings are disabled in private mode.** Check the speech model and the analysis option separately. Cloud analysis can send the transcript to a provider even when speech recognition runs locally.

| Platform | Available audio |
| --- | --- |
| macOS 14 through 15.1 | Microphone only |
| macOS 15.2 or later | Microphone, optionally mixed with one selected app |
| Windows and Linux | Microphone, optionally mixed with the entire default output for a manual recording |

## Record on a Mac

1. Under **Audio & Sprache**, choose a microphone and use **Pegel testen** to check the level. Dictation and meetings share this device. Select **Meetings** to set the recognition model, language and analysis method. **Wie bei Diktaten** follows your dictation choice. Live dictation settings do not stream a meeting.
2. Open **Meetings → Aufnahme starten** to prepare a recording. This also works with call detection off. On macOS 15.2 or later, use **App-Ton → App wählen …** to add one app. Check the name. A browser can include other tabs and notifications. Close unnecessary sources and wear headphones to reduce echo.
3. After everyone agrees, select **Alle Beteiligten stimmen der Aufnahme zu.** and choose **Jetzt aufnehmen**. Choosing an app alone never starts capture.
4. Wait for **Meeting wird aufgenommen**. **Aufnahme startet** means the app is waiting for a valid microphone buffer, which may be silent. Watch both meters while others speak.
5. Write under **Stichpunkte** (key points), **Entscheidungen** (decisions) and **Aufgaben** (tasks). Choose **Beenden** on the page or **Aufnahme beenden** in the menu bar to stop. **Verwerfen …** stops recording and asks before discarding it.

Switching apps or closing the Whisperless window leaves capture running with the same sources. Return through **Zum laufenden Meeting …** in the menu bar. Dictation is unavailable during meeting capture and transcription.

### If a source goes quiet

After six seconds without audible app output, or an earlier stop, a warning appears. Three 20 ms windows with sound clear the warning. A notification can meet that threshold. Check that the meter responds to other participants. Protected audio may be unavailable. Device timing can cause lag, gaps or duplicated voices.

Revoking microphone access discards the audio and temporarily retains typed entries. A device failure or interrupted app share stops recording. Previously received segments may still be available. Check the message and elapsed time. Whisperless never switches sources automatically.

### Save before locking the Mac

**Locking the session, switching users, display sleep or Mac sleep discards the unsaved meeting, including typed notes.** Stop and save a note first. Normal quit warns about unsaved content. A crash or forced quit cannot provide that warning.

Whisperless keeps the display awake only during capture. Stopping or interrupting recording releases that temporary activity without changing system settings. The display can sleep again during transcription and editing.

## Choose what to keep

Recording consent alone does not authorize an upload. Audio remains in memory after stopping.

| Goal | Action on Mac |
| --- | --- |
| Keep written entries or a partial transcript | Choose **Als Notiz sichern**. If audio remains, **Text sichern** saves the available text and discards that audio. |
| Transcribe locally | Set up a [local model](LOKAL.md), then choose **Transkribieren**. Check for an additional transfer if automatic cloud analysis is enabled. |
| Send audio to a speech provider | Choose **Transkribieren …**, review the named [provider](ANBIETER.md) and confirm **Übertragung freigeben**. Charges may apply. |
| Resume after an interruption | Choose **Fortsetzen**. Completed segments remain. Confirm any further cloud transfer. |
| Remove unsaved material | Choose **Verwerfen …** and confirm. |

Time markers refer to segment starts. For example, `[03:00]` marks the segment beginning at minute three. There are no speaker labels or word-level timings. Very short or quiet passages can be missing and words near boundaries can be misheard.

Silence is filtered before upload. If the recognizer explicitly reports no speech in a noisy segment, the next segment keeps its original timestamp. An incomplete response counts as an error. Resuming starts at the first outstanding segment. A canceled request may already have reached the provider, so a retry can incur another charge.

### Review decisions and tasks

**Analysieren** proposes key points, decisions and tasks. Local analysis extracts existing sentences using boundaries and cues such as “Wir haben beschlossen”. It can miss points or put them in the wrong section. Review each suggestion.

To use a text model, choose **Audio & Sprache → Meetings → Analyse**. A manual request asks for confirmation. For a new meeting, the model receives the transcript without your separately typed entries. **Automatisch analysieren** authorizes an additional text request after successful transcription with the approved configuration. Re-enable it when changing providers. Review costs and the destination even if audio stays on the Mac.

Choose **Kopieren** to copy a report or **Übernehmen** to add it to the meeting sections. **Als Notiz sichern** creates a local note containing the title, filled sections and available transcript. Without a title, Whisperless uses the date and time.

Open a saved meeting from its row. Recognized apps use their installed icon or a fallback. Unknown sources get a neutral icon. **In Notizen öffnen** opens the editable note for assignment to a project. Review the **entire saved meeting text** before sending it for fresh analysis. This may include your own entries. **Als neue Notiz** keeps the new report separate. [Note retention](DATEN.md) is independent of dictation history. Local deletion cannot recall data already sent.

## Recognize calls on a Mac

**Anrufe erkennen** starts off and requires macOS 14.2 or later. **Meeting öffnen** on a hint opens preparation. A hint alone never records.

- Recognized apps include Zoom, Teams, Webex, FaceTime, Slack, Discord, WhatsApp, Signal and Telegram. Supported browsers include Safari, Firefox, Zen, Chrome, Edge, Brave and Arc. Use the sliders beside the switch, then **App auswählen …**, to add an app.
- Per-app exceptions under **Datenschutz** suppress hints, including for added apps. With exclusions configured, ambiguous shared browser helpers are skipped.
- For one upcoming call, choose **Automatisch …**, select the app and microphone, confirm consent and choose **Einmal aktivieren**. This grant applies once within 30 minutes. Recognized browsers require manual recording. Use **Deaktivieren** to withdraw the grant.
- Starting the recording consumes the grant. A source change, lock or change to exclusions cancels it. Automatic recording stops when detected input activity ends. You still decide whether to transcribe.

[Call detection](../../macOS/System/MeetingDetection.swift) observes the local Core Audio process list and input activity. Detection alone reads no audio, window titles or browser content, uses neither the camera nor Accessibility, and creates no history or network request.

Whisperless checks again after about three seconds. Simultaneous starts produce one hint. A later app can generate another while the first remains active. Inputs already active when detection starts or the screen unlocks are skipped. A gap shorter than two minutes suppresses another hint for that app, even for a new call. Detection pauses while locked and in private mode.

A voice message or microphone check can resemble a call. Browser activity cannot identify a tab or service reliably. Unknown apps or missing input events may prevent detection. You can still record manually.

## How Mac capture works

[ScreenCaptureKit integration](../../macOS/System/MeetingCapture.swift) uses the system picker for a single app. macOS may describe this as screen sharing. Whisperless registers an audio output only and receives no image buffers. It checks the app and its windows, rejecting Whisperless itself, excluded apps and mismatched windows.

[Meeting capture](../../macOS/App/Meetings.swift) mixes the sources into a single in-memory 24 kHz, 16-bit mono PCM track. One hour needs about 173 MB plus working buffers and any local model. Up to six seconds of approved app audio can wait for microphone startup. A cancellation or failure before startup discards that buffer. No separate audio file survives a restart.

The speech engine processes segments sequentially, normally in three-minute units. Received app audio is retained across segment boundaries at stop. A tail shorter than two seconds joins the last full segment. Successful processing releases each segment's audio. Dictation history, saved audio, statistics, learning and conversation context are disabled for this operation. Typed notes do not travel with the audio.

## Record on Windows or Linux

The [GTK meeting view](../../linux/src/capture/meetings.rs) lists saved meetings with service, date and time. Choose **Öffnen** to edit the associated note or **Analysieren** for a proposal.

1. Select the model name in **Meetings** to open **Audio & Sprache → Meetings**. Choose the speech model, language and analysis option. Check the microphone level.
2. For a manual recording, enable **Systemton** only if everyone agrees to capture the full default output. PipeWire on [Linux](LINUX.md) and WASAPI loopback on [Windows](WINDOWS.md) can include notifications and other apps. Windows can include audio from other sessions. The option resets for the next meeting.
3. Choose **Aufnehmen** and confirm **Zugestimmt, aufnehmen**. Use **Aufnahme beenden** to stop. The 60-minute limit applies here too.
4. Choose **Lokal transkribieren** or confirm transfer of outstanding audio to your provider. The in-memory recording waits for this decision. Retrying skips successful segments.
5. Edit the title and text. **Analysieren** prepares a proposal. Only **An Transkript anhängen** appends it. **Als Notiz sichern** saves the current text. **Verwerfen** discards unsaved material after confirmation.

Local analysis uses keyword cues and can misclassify sentences. A manual text-model request asks for confirmation. **Automatisch analysieren** can send the transcript to your provider after local or cloud transcription.

### GTK call detection and one-time recording

**Anrufe erkennen** starts off. A hint alone never records. Detection supports known processes for Zoom, Teams, Webex, Jitsi and GoTo Meeting. The foreground app itself must have an active microphone input. Linux uses PipeWire client information. Windows uses the audio session process ID. Browsers, helpers and ambiguous ownership can prevent detection.

Choose **Automatik …**, select the app and confirm agreement. The in-memory grant covers one detected call within 30 minutes using the displayed microphone. A detected lock or session change, disabling detection or changing capture settings cancels it. When microphone activity ends, the next check stops recording and waits for your transcription choice. A session lock during recording discards temporary audio.
