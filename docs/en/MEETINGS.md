# Record and review meetings

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../MEETINGS.md)

**Meetings** records up to 60 minutes. Recording, transcribing audio, sending text for analysis and saving a note are separate decisions. Before recording, explain the sources you plan to capture and who will process them. Obtain everyone's agreement, including consent to any proposed cloud processing. Check the rules that apply to the conversation.

**Meetings are disabled in private mode.** Check the speech model and the analysis option separately. Cloud analysis can send the transcript to a provider even when speech recognition runs locally.

| Platform | Available audio |
| --- | --- |
| macOS 14 through 15.1 | Microphone only |
| macOS 15.2 or later | Microphone, optionally mixed with one selected app |
| Windows and Linux | Microphone, optionally mixed with the entire default output for a manual recording |

## Record on a Mac

1. Under **Audio & Language**, choose a microphone and use **Test level** to check the level. Dictation and meetings share this device. Select **Meetings** to set the recognition model, language and analysis method. **Same as dictation** follows your dictation choice. Live dictation settings do not stream a meeting.
2. Open **Meetings → Start recording** to prepare a recording. This also works with call detection off. On macOS 15.2 or later, use **App audio → Choose app…** to add one app. Check the name. A browser can include other tabs and notifications. Close unnecessary sources and wear headphones to reduce echo.
3. After everyone agrees, select **Everyone has consented to being recorded.** and choose **Record now**. Choosing an app alone never starts capture.
4. Wait for **Recording meeting**. **Starting recording** means the app is waiting for a valid microphone buffer, which may be silent. Watch both meters while others speak.
5. Write under **Key points**, **Decisions** and **Tasks**. Choose **Stop** on the page or **Stop recording** in the menu bar to stop. **Discard…** stops recording and asks before discarding it.

Switching apps or closing the Spokello window leaves capture running with the same sources. Return through **Go to current meeting…** in the menu bar. Dictation is unavailable during meeting capture and transcription.

### If a source goes quiet

After six seconds without audible app output, or an earlier stop, a warning appears. Three 20 ms windows with sound clear the warning. A notification can meet that threshold. Check that the meter responds to other participants. Protected audio may be unavailable. Device timing can cause lag, gaps or duplicated voices.

Revoking microphone access discards the audio and temporarily retains typed entries. A device failure or interrupted app share stops recording. Previously received segments may still be available. Check the message and elapsed time. Spokello never switches sources automatically.

### Save before locking the Mac

**Locking the session, switching users, display sleep or Mac sleep discards the unsaved meeting, including typed notes.** Stop and save a note first. Normal quit warns about unsaved content. A crash or forced quit cannot provide that warning.

Spokello keeps the display awake only during capture. Stopping or interrupting recording releases that temporary activity without changing system settings. The display can sleep again during transcription and editing.

## Choose what to keep

Recording consent alone does not authorize an upload. Audio remains in memory after stopping.

| Goal | Action on Mac |
| --- | --- |
| Keep written entries or a partial transcript | Choose **Save as note**. If audio remains, **Save text** saves the available text and discards that audio. |
| Transcribe locally | Set up a [local model](LOKAL.md), then choose **Transcribe**. Check for an additional transfer if automatic cloud analysis is enabled. |
| Send audio to a speech provider | Choose **Transkribieren …**, review the named [provider](ANBIETER.md) and confirm **Allow transfer**. Charges may apply. |
| Resume after an interruption | Choose **Resume**. Completed segments remain. Confirm any further cloud transfer. |
| Remove unsaved material | Choose **Discard…** and confirm. |

Time markers refer to segment starts. For example, `[03:00]` marks the segment beginning at minute three. There are no speaker labels or word-level timings. Very short or quiet passages can be missing and words near boundaries can be misheard.

For local recognition the app looks for a pause if the three-minute cut falls inside speech. It searches the previous eight seconds for a quiet stretch of at least 300 ms. The longest suitable pause wins, with the nearest one used to break a tie. Each sample goes to one segment. The next label can therefore be earlier than `[03:00]`. The cut stays in place if it is already quiet or speech does not continue. Cloud boundaries are unchanged. These labels mark the real start of each segment, including on retry.

Silence is filtered before upload. If the recognizer explicitly reports no speech in a noisy segment, the next segment keeps its original timestamp. An incomplete response counts as an error. Resuming starts at the first outstanding segment. A canceled request may already have reached the provider, so a retry can incur another charge.

### Review decisions and tasks

**Analyze** proposes key points, decisions and tasks. Local analysis extracts existing sentences using boundaries and cues such as “Wir haben beschlossen”. It can miss points or put them in the wrong section. Review each suggestion.

To use a text model, choose **Audio & Language → Meetings → Analysis**. A manual request asks for confirmation. For a new meeting, the model receives the transcript without your separately typed entries. **Analyze automatically** authorizes an additional text request after successful transcription with the approved configuration. Re-enable it when changing providers. Review costs and the destination even if audio stays on the Mac.

Choose **Copy** to copy a report or **Apply** to add it to the meeting sections. **Save as note** creates a local note containing the title, filled sections and available transcript. Without a title, Spokello uses the date and time.

Open a saved meeting from its row. Recognized apps use their installed icon or a fallback. Unknown sources get a neutral icon. **Open in Notes** opens the editable note for assignment to a project. Review the **entire saved meeting text** before sending it for fresh analysis. This may include your own entries. **As new note** keeps the new report separate. [Note retention](DATEN.md) is independent of dictation history. Local deletion cannot recall data already sent.

## Recognize calls on a Mac

**Detect calls** starts off and requires macOS 14.2 or later. **Open meeting** on a hint opens preparation. A hint alone never records.

- Recognized apps include Zoom, Teams, Webex, FaceTime, Slack, Discord, WhatsApp, Signal and Telegram. Supported browsers include Safari, Firefox, Zen, Chrome, Edge, Brave and Arc. Use the sliders beside the switch, then **Choose app…**, to add an app.
- Per-app exceptions under **Privacy** suppress hints, including for added apps. With exclusions configured, ambiguous shared browser helpers are skipped.
- For one upcoming call, choose **Automatic…**, select the app and microphone, confirm consent and choose **Enable once**. This grant applies once within 30 minutes. Recognized browsers require manual recording. Use **Disable** to withdraw the grant.
- Starting the recording consumes the grant. A source change, lock or change to exclusions cancels it. Automatic recording stops when detected input activity ends. You still decide whether to transcribe.

[Call detection](../../macOS/System/MeetingDetection.swift) observes the local Core Audio process list and input activity. Basic detection needs no audio capture, camera, Accessibility or tab content. It creates no history or network requests.

Browser platform identification is a separate, initially disabled setting. With existing accessibility permissions, the app can check the address of the active browser page locally when microphone activity is detected. [Recognized HTTPS patterns](../../crates/core/src/meeting_site.rs) include Google Meet, Teams, Zoom, Webex, Jitsi Meet and Whereby. Only the platform label is used in the hint. The address is neither stored nor transmitted.

Spokello checks again after about three seconds. Simultaneous starts produce one hint. A later app can generate another while the first remains active. Inputs already active when detection starts or the screen unlocks are skipped. A gap shorter than two minutes suppresses another hint for that app, even for a new call. Detection pauses while locked and in private mode.

A voice message or microphone check can resemble a call. The tab using the microphone may differ from the active one, even with a platform label. Browser recording always needs a manual start. Unknown apps or missing input events may prevent detection. You can still record manually.

## How Mac capture works

[ScreenCaptureKit integration](../../macOS/System/MeetingCapture.swift) uses the system picker for a single app. macOS may describe this as screen sharing. Spokello registers an audio output only and receives no image buffers. It checks the app and its windows, rejecting Spokello itself, excluded apps and mismatched windows.

[Meeting capture](../../macOS/App/Meetings.swift) mixes the sources into a single in-memory 24 kHz, 16-bit mono PCM track. One hour needs about 173 MB plus working buffers and any local model. Up to six seconds of approved app audio can wait for microphone startup. A cancellation or failure before startup discards that buffer. No separate audio file survives a restart.

The speech engine processes segments sequentially, normally in three-minute units. Received app audio is retained across segment boundaries at stop. A tail shorter than two seconds joins the last full segment. Successful processing releases each segment's audio. Dictation history, saved audio, statistics, learning and conversation context are disabled for this operation. Typed notes do not travel with the audio.

## Record on Windows or Linux

The [GTK meeting view](../../linux/src/capture/meetings.rs) lists saved meetings with service, date and time. Choose **Open** to edit the associated note or **Analyze** for a proposal.

1. Select the model name in **Meetings** to open **Audio & Language → Meetings**. Choose the speech model, language and analysis option. Check the microphone level.
2. For a manual recording, enable **System audio** only if everyone agrees to capture the full default output. PipeWire on [Linux](LINUX.md) and WASAPI loopback on [Windows](WINDOWS.md) can include notifications and other apps. Windows can include audio from other sessions. The option resets for the next meeting.
3. Choose **Record** and confirm **Everyone agreed, record**. Use **Stop recording** to stop. The 60-minute limit applies here too.
4. Choose **Transcribe locally** or confirm transfer of outstanding audio to your provider. The in-memory recording waits for this decision. Retrying skips successful segments.
5. Edit the title and text. **Analyze** prepares a proposal. Only **Append to transcript** appends it. **Save as note** saves the current text. **Discard** discards unsaved material after confirmation.

Local analysis uses keyword cues and can misclassify sentences. A manual text-model request asks for confirmation. **Analyze automatically** can send the transcript to your provider after local or cloud transcription.

### GTK call detection and one-time recording

**Detect calls** starts off. GTK matches a supported foreground calling app, messenger or browser to repeated microphone activity. Linux uses PipeWire client information. Windows uses the audio session process ID. Matched browser helpers are supported. Ambiguous ownership can prevent detection. A separate opt-in can examine the active address locally for a platform label. Browser hints never trigger automatic recording.

Choose **Auto-record…**, select the app and confirm agreement. The in-memory grant covers one detected call within 30 minutes using the displayed microphone. A detected lock or session change, disabling detection or changing capture settings cancels it. When microphone activity ends, the next check stops recording and waits for your transcription choice. A session lock during recording discards temporary audio.

## Turn an agreement into a calendar entry

Choose **Schedule …** to verify the proposed time and edit the summary. Save a calendar file or [export to MCP for Google Calendar and Outlook](UEBERGABE.md). Spokello does not sign into calendar accounts or invite attendees.
