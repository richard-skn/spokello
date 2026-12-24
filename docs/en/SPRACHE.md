# From speech to a finished dictation

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../SPRACHE.md)

Place the caret in a text field. On a Mac, hold **Control–Option–2**, speak and release. On Windows and Linux the default combination is **Ctrl+Alt+2**. Confirm the binding under **Shortcuts** if you have customized it. Spokello inserts the finished text into a confirmed field. You decide when to send it.

## Choose the speech route and text route

Open **Providers** to manage [local models](LOKAL.md) and [cloud access](ANBIETER.md). Browsing the catalog leaves your active model unchanged. In **Audio & Language**, set up dictation, notes and meetings separately. On Mac, **Same as dictation** lets notes or meetings follow the dictation model.

| Speech route | When audio leaves the device | What happens next |
| --- | --- | --- |
| **Local · Open source** | Audio stays on the device after the model download. | A local helper processes the finished recording without an API key. Dictation uses local formatting, with no live stream or extra online rewrite. |
| **After dictation** | After recording stops and the local audio check passes, the app sends an in-memory WAV to your selected provider. | The returned transcript may be formatted locally or sent to an authorized text model. Press **Esc** while recording to cancel before upload. |
| **Live** | Audio streams to OpenAI's `gpt-live-transcribe` while you speak. | Interim words can appear in the preview. Only the confirmed transcript is eligible for subsequent text processing. |

The released app includes twelve file models across OpenAI, Groq, Mistral, Deepgram, ElevenLabs and xAI. See the [provider catalog](ANBIETER.md) for model-specific language support and access requirements.

On Mac, choose **Audio & Language → Dictations → Text correction**. **Fast** formats the transcript locally without collecting a conversation excerpt. A cloud speech request may still be billable. To enable rewriting, choose a text model from OpenAI, Anthropic, Groq or Mistral. It needs its own provider access. OpenAI speech defaults to OpenAI correction for eligible modes. Review the selection after changing providers. A missing correction credential leaves local formatting available.

A separate text request contains recognized wording and potentially permitted context, without audio. **Verbatim** always skips the rewrite. Standard dictation in a recognized terminal skips it too. Speech requests to all providers include audio, model choice and supported language hints without chat excerpts or rewriting instructions.

In GTK on [Linux](LINUX.md) and [Windows](WINDOWS.md), choose **Audio & Language → Dictations → Post-processing**. Configure speech and text for notes and meetings separately. GTK can adapt standard dictation to the destination app. It skips adaptation in private mode, during setup and for quick notes. It sends no conversation excerpt with dictation.

The [Linux command line](ARCH-LINUX.md) uses the standard style without detecting a target app. With a non-OpenAI API speech provider, an additional transfer to OpenAI requires an explicit `--text-model` selection.

## Confirm your configuration on Mac

| Control | What a successful result establishes |
| --- | --- |
| **Audio & Language → Test level** | The microphone delivers samples. The local meter runs for up to 12 seconds without saving or sending audio. |
| **Providers → Local · Open source → Active** | The local file has been verified and the helper is available. |
| **Providers → API → Check** | A read request with no audio checks model visibility for OpenAI, Anthropic, Groq and Mistral, token access for Deepgram or credential and team status for xAI. The ElevenLabs model list alone cannot establish key validity or Scribe access. |
| **Setup → Your first dictation** | The selected recognizer processes your voice. The result appears in setup without entering history or an external field. |

The spoken exercise can incur provider charges. It uses **Dictate** in standard mode and **Verbatim** when advanced modes are separate. Use the correction shortcut to review a corrected dictation. A failed request leaves the provider and model selection in place.

## Audio, languages and context

The input is signed 16-bit mono PCM at 24 kHz. A dictation lasts at most eight minutes, equivalent to 23,040,044 bytes as WAV. The core rejects a recording shorter than one sixth of a second or with fewer than three audible 20 ms windows. This filters empty or nearly silent input. It does not establish that the sound contains speech.

You can select language hints such as `de` and `en` together. Each model determines which hints it accepts. On Mac, local Whisper receives an explicit language only when exactly one supported language is selected. Otherwise it detects the language automatically. Your other language choices remain available for API models.

**Conversation context starts off.** On Mac, the text provider may receive a short excerpt at the caret only when correction and context are enabled for a permitted destination. **Spellings from the chat** separately allows up to six spelling hints from visible messages in a recognized ChatGPT or Claude web conversation. The [core filter](../../crates/core/src/safety.rs) limits the combined context to 480 characters. The speech provider does not receive the excerpt. See [handoff limits](UEBERGABE.md).

Setup, retries, excluded source apps and private mode omit this context. The chosen recognition and text processing can still run. Only explicitly activated [spellings](WOERTERBUCH.md) apply locally. No dictionary hints are sent. If recognized text appears to contain credentials, extra rewriting is skipped. The [filter](DATEN.md) can miss secrets and never checks the audio itself.

Retry uses the selected file model even when live recognition is enabled. [Meetings](MEETINGS.md) have their own cloud approval and processing flow.

### OpenAI file and live recognition

For every new OpenAI dictation, desktop clients call `connect` once on a worker after `begin`. The engine buffers incoming microphone packets during the [startup check](ANBIETER.md#connection-check-at-the-start-of-dictation). Even on early release, completion waits for the result. In file mode the engine checks the model ID and can reuse the connection for the upload.

[File upload](../../crates/speech/src/http.rs) sends `dictation.wav` as `audio/wav`. The `gpt-transcribe` family takes `languages[]` form fields. Older models and custom IDs outside this family receive one language code when exactly one is selected. If a model ID comes back, it must match the selection or an accepted dated variant. A response without an ID lacks independent model confirmation.

In live mode, `connect` waits for a matching `session.updated` through [`Live::wait_ready`](../../crates/speech/src/live.rs). The engine then hands buffered and subsequent audio to `push`. The stream sends `audio/pcm` in 100 ms blocks. Language hints use JSON lists. A pause does not end the utterance. On release the Mac can use `sealLive` to queue the remainder and commit while it checks the destination. `finish` does this if needed and waits for the result. Each utterance is committed only once. The commit and completed-transcription events must have the same `item_id` in either order. A missing [optional `delta` field](https://developers.openai.com/api/reference/resources/realtime/server-events) skips that preview update and keeps the session running.

**Live preview** controls how much audio the preview considers. On Mac, **Early**, **Balanced** and **Thorough** map to low, medium and high delay. Earlier words may be less reliable. GTK labels these choices **Fast**, **Balanced** and **Accurate**. Preview delay does not predict time to the final transcript.

### If focus changes during dictation

On Mac and Windows, external dictation keeps the first verified field and its writing style by default. Switching apps supplies no new context or recipient. For [background insertion](UEBERGABE.md), Spokello rechecks the original field at stop and before writing. Without a verified starting field, a later selection cannot become the automatic recipient.

With **Insert in the original text field** off, the Mac follows the external field until release. It rechecks that destination before insertion. Switching fields while waiting does not redirect the text. A new field provides no new context or project to the current request. Explicit note destinations, setup and retries do not follow external focus.

A reported change clears unsent hints, even between transcription and rewriting. Returning to the original field does not undo this change. Previously submitted text requests cannot be recalled. A rewrite using stale context can be discarded in favor of the original. A style change during a rewrite can also lead to local formatting for the new destination. There is no second rewrite request.

Spokello asks for confirmation before writing to a new selection or to a different recipient after earlier context may have been used. A change before storage removes the previous app and project association. A late change cannot undo a completed save. See [Mac target verification](MAC-SYSTEM.md).

## Understand the delay after releasing the keys

When the recording indicator is enabled, the waveform switches to a processing animation as soon as recording stops. It has no timer or minimum duration. Each cycle is independent of progress. The indicator stays still with reduced motion. History still shows the length of the recording and setup still shows measured processing times.

When dictating live to an external field on Mac, the app can finish sending audio while it checks the destination. The field must still pass the checks before the app can write. For [local dictation](LOKAL.md), the app can prepare the helper for smaller models while you speak. It only hands over audio after recording stops. Both paths can shorten the wait. Recognition and any selected text processing still have to finish.

When you release the shortcut, the Mac can confirm only the established destination. It checks in the background so the waveform and Escape key stay responsive. A changed destination, input in the target app or a missing confirmation within 850 ms revokes permission to write to that field. The text remains available as a draft. A late reply cannot choose another field or finish the job again.

Editors can take time to expose new text after a write. Spokello checks again at short intervals without repeating the write. If history reports that insertion was unconfirmed, check the destination first. The text may already be there.

A file upload and rewrite share a per-dictation HTTP client, connection pool and Tokio runtime. If the service keeps a connection open, two requests to the same endpoint can reuse it. Authorization belongs to each request. Live audio has its own WebSocket. There are no warm-up requests or extra rewrites of interim words.

| Reported time | What it measures |
| --- | --- |
| `transcriptionMs` | Core completion start, including sound checks, through the final transcript. For live speech this is only the remaining time. |
| `rewriteMs` | Text request and local content review, including failed attempts. Omitted when there was no request. |
| `latencyMs` | Core completion including final local formatting and storage. In Mac setup, the display measures from recording stop until the UI receives the result. |

The partial times exclude final local formatting. Setup's total also includes the final audio packet and queueing. None of these readings measures time to insertion in another app.

The [core](../../crates/core/src/engine.rs) can skip the rewrite for complete acknowledgements in **Dictate** or **Smart correction**. It requires exact capitalization and a final period or exclamation mark. Eligible German replies are “Ja”, “Nein”, “Okay”, “Danke”, “Danke schön”, “Vielen Dank”, “Gerne”, “Alles klar”, “Bis später”, “Bis morgen”, “Passt” and “Verstanden”. The English set is “Yes”, “No”, “Thanks”, “Thank you” and “Got it”.

This applies when context and keywords are absent and replacements leave the wording unchanged. Setup, retries and explicit note targets are excluded. “Thank you!” qualifies. “Thank you?” and “Thank you for the help!” do not.

## Choose a writing style

For **Dictate**, the Mac chooses a [profile](../../macOS/App/Preferences.swift) locally. This does not require chat context or browser-tab access. App identifiers and window titles do not become model instructions.

- **General fields** preserve wording and add appropriate paragraphs. A short sentence may remain unchanged.
- **Messaging apps**, including WhatsApp, Signal and Telegram, keep messages compact. Preserve greetings, tone and sign-offs. Local formatting respects explicitly spoken lists without inferring task lists.
- **ChatGPT, Claude and Codex** receive a more structured input while retaining background, examples, requests, questions and conditions.
- **Supported terminals** use the original recognition with limited single-line formatting. This precaution also applies in private mode and excluded apps. Other excluded apps and private dictation generally use the general style.

Under **Shortcuts → Advanced**, separate shortcuts choose the mode independently of the app.

| Mac default | Mode | Expected behavior |
| --- | --- | --- |
| ⌃ ⌥ 1 | **Verbatim** | Keep the transcript without automatic layout or a second model request. |
| ⌃ ⌥ 2 | **Smart correction** | Smooth sentences and punctuation, remove filler sounds and accidental repetition, preserve tone and perspective. |
| ⌃ ⌥ 3 | **AI prompt** | Organize goals, context and requirements. A request can become a direct instruction. A question remains a question. |
| ⌃ ⌥ 4 | **Quick note** | Use correction mode and target the note inbox. Initially disabled. |

The prompt mode asks the model to preserve reasons, examples, exceptions, prohibitions, dependencies and open decisions. It should take the final version of an explicit self-correction and retain uncertain wording. It must neither act on dictated instructions nor answer questions or invent constraints. Check the result before use. With rewriting disabled, only local formatting is available.

### What a text model receives

The speech library separates the editing instructions from the source text. Dictation styles send the wording plus authorized hints. A note action receives the displayed selection or note body. Only a requested summary is intended to shorten that note. A meeting analysis requests separate lists of points, decisions and tasks.

| Text route | Request and response handling in 0.1.3 |
| --- | --- |
| OpenAI | Responses API without tools, with storage disabled on the request. The output budget is 8,192 tokens including reasoning. Luna uses reasoning effort `none`, Sol and Astra use `low`. Other IDs leave the setting unspecified. |
| Groq | Chat completions with up to 8,192 completion tokens and low reasoning effort. |
| Mistral | Chat completions with an 8,192-token limit. The adapter recognizes the equivalent versioned name for the bundled Small model. |
| Anthropic | Messages API with up to 8,192 output tokens, using a separate key for [text requests](ANBIETER.md). |

Incomplete, refused or mismatched responses are rejected. The OpenAI adapter accepts dated variants of the selected model. For phased messages it keeps only `final_answer` and joins text parts without added line breaks. Unrequested tool calls are not executed. Request settings and local retention preferences cannot guarantee that a provider retains no data.

### Local formatting

The [layout engine](../../crates/core/src/layout.rs) works from a finished single line. Existing line breaks, tabs, backticks, some quotation marks, URLs with a scheme and recognized command syntax can prevent reformatting. Many list and paragraph cues are specific to German.

- Explicit sequences need at least two related items. “Erstens … zweitens”, “Punkt eins … Punkt zwei”, “A) … B)” and repeated “Stichpunkt” can become numbered, lettered or bulleted lists. “Plan A oder Plan B” stays in prose. Missing initial markers can be restored when each item maps to one complete sentence.
- An announced list can start with two clear items. “Ich habe zwei Fragen. Wer prüft das? Wann ist der Termin?” keeps the introduction and places each question on its own line. Any spoken count must match. A short series of nouns stays together.
- Without an announcement, the engine needs at least three consecutive parallel instructions or requirements of at least three words each. A shared condition or final question can retain its own paragraph.
- Words such as “Außerdem”, “Danach” and “Wichtig” can start a new paragraph at sentence boundaries. Structured and prompt styles split long groups of complete sentences earlier than the general style.

If a model returns the source verbatim, local processing may remove isolated German filler sounds while retaining explicit mentions of those sounds. In prompt mode, it can also turn certain simple requests into instructions. When the model fails or its response is discarded, only local layout remains. No further model request is made.

### Terminal text

The standard terminal style skips AI correction. At least three parallel natural-language instructions on one line can be separated with ` • `. Two instructions, ordinary narrative, recognized commands, redirects and multiline input remain unchanged. No shell syntax or line breaks are added. Advanced modes retain their own text processing.

If you switch to a terminal after processing elsewhere, review any changed standard dictation with **Review text**. Compare or restore the original as needed. **Back** keeps edits without approval. **Choose destination** accepts the displayed text for target selection. Only **Insert here** authorizes the [active terminal destination](MAC-SYSTEM.md). One line of up to 8,192 UTF-8 bytes is allowed, without control or format characters. The app briefly uses the clipboard, reads no terminal output and never presses Return. Review the line before executing it. An unconfirmed write blocks repetition through this path.

## Check meaning before insertion

The [content check](../../crates/core/src/safety.rs) compares the proposed rewrite with the source before automatic insertion or note creation. It looks for missing questions or conditions, altered tasks, changed code or backtick spans and significant words added or removed. It allows a simple polite request to become a direct instruction in prompt mode.

| Content | Examples of what the comparison considers |
| --- | --- |
| Negation | German and English negatives, including “keinesfalls”, and some nearby labels or actions. “A nicht löschen, B löschen” should keep the negation attached to A. |
| Numbers and times | German number words through 99, signs, decimal places, common currency formats and “14 Uhr 30” versus “14:30 Uhr”. Hyphens in identifiers and ranges can act as separators. |
| Units | Euros, dollars, percentages, kilograms, grams, milliseconds and seconds stay associated with their numbers. “5 ms” and “5 Millisekunden” can match. The app does no unit conversion. |
| Dates | German and English weekday names and selected date formats. A clear correction from Monday to Friday differs from mentioning both days. |
| Lists and names | Consecutive list numbers starting at one can be ignored while quantities inside each item remain checked. Internal capitals and explicitly introduced names receive additional attention. |

The comparison can miss a changed relationship between a time and a weekday, an amount and a person, or a negation and its subject. It cannot correct every recognition error or reliably identify every name.

### If a correction looks unsafe

On Mac, **General → Dictations → Review uncertain corrections** starts off. For ordinary dictations, a failed or suspect rewrite falls back to the original wording, possibly with local paragraphs or lists. Standard-mode setup and retries also use that fallback. The original transcript stays unchanged. Warnings distinguish a possible content change, a failed rewrite and a stale destination without displaying dictated text or a provider's response body.

With review enabled, a suspect rewrite stays only in a time-limited draft. Automatic layout pauses during review. **Back** or **Esc** keeps nonempty edits. **Choose destination** confirms the text. History and word counts use the original while review is pending.

GTK requests the original on a warning. The Linux CLI uses the original with possible local formatting in standard mode and the raw transcript in correction and prompt modes. A storage error alone does not trigger content review. An unsaved note remains available temporarily. If speech recognition itself fails there is no transcript to insert.

## Cancel or retry

**Esc** cancels an active attempt without waiting for a network response. It signals the local helper, upload, live session and text request as applicable. During recording, cancellation closes live recognition without requesting completion. During processing it stops waiting even if completion is already in flight. Previously sent audio and text cannot be recalled.

Escape can still prevent pending insertion after the core has finished. At that point a permitted local save may already have completed. The app reports this distinction. A live connection error remains visible even for short or silent input. Unusable audio is discarded. Sufficient audible material may remain in history when failed audio retention is enabled. Without audio retention, an eligible failed live recording can remain briefly in memory for [manual recovery](UEBERGABE.md). Start any retry yourself.

The core checks the active attempt before saving. A canceled attempt, setup exercise or private dictation creates no new stored recording. Private dictation creates no text history or statistics. An explicit note can be saved after review. Automatic fallback to a note is disabled.

Cloud requests use fixed HTTPS destinations and live recognition uses WSS. The client follows no redirects. It can retry a transient live handshake failure once, before sending settings or audio. Each handshake has up to three seconds. The initial attempt, any retry after 180 milliseconds and session confirmation share a six-second startup limit. Once session settings are sent there are no automatic retries. Outside the startup check, HTTP connection setup and manual key checks have 15-second limits. A full HTTP request can take up to 120 seconds. Automatic cleanup in `standard`, `message` and `structured` has eight seconds for the first 500 characters and four more for each additional group of up to 500, capped at 120 seconds. On timeout the original transcript remains available and the review setting still applies. Explicit edits, prompts and summaries keep the full timeout. On Mac, the dictation keychain lookup has a separate 12-second limit. If that lookup times out during live dictation after audio has arrived and the user’s settings allow temporary recovery or storage of failed audio, capture continues until release. A late response cannot start transmission. Live completion has 12 seconds for up to 30 seconds of audio, 25 seconds for up to two minutes, and 45 seconds for longer recordings. This budget starts with the first request to finalize the stream. Checking the field in parallel cannot restart the timer. Waiting for the keychain and any subsequent text processing can increase the visible delay. Spokello continues to read provider responses while an upload is blocked. For example, it can receive a quota error before all audio has been sent. The code `SP-LIVE-04` alone cannot establish whether the full recording arrived. These operations run off the interface thread. The speech library does not write audio or text to disk. The app applies its own [retention settings](DATEN.md).
