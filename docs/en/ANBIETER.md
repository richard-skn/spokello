[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../ANBIETER.md)

# Speech and text providers

Choose a speech model for each kind of recording. A second, optional model can edit a dictation, summarize a note or analyze a meeting. For example, you can send a voice memo to Groq for transcription and keep your meeting recordings and summaries on the Mac.

## Connect a provider

1. Open **Providers → API** (`Anbieter → API`) and select a provider. Add its credential in the app. Each provider uses a separate entry in macOS Keychain, Windows Credential Manager or the Linux Secret Service.
2. Open **Audio & Language** (`Audio & Sprache`). Choose dictation, notes or meetings. Assign a recognition model and language. A task that inherits the dictation model follows changes to that model. An explicit assignment stays in place.
3. Review the text step for that task. For a local workflow, use [local Whisper](LOKAL.md) and local formatting or extraction. Before sending a summary, confirm which text provider will receive it.

A connected status means the app found a stored credential. A read-only check can verify access to a model, account or model list without sending a recording. This cannot establish that a paid transcription request will succeed. Availability and charges depend on the account.

## Speech recognition

These are the built-in file transcription identifiers in the [Rust catalog](../../crates/speech/src/lib.rs). The prefix before the first slash tells Spokello which provider and credential to use. The desktop clients display names instead of requiring these IDs.

| Provider | File model IDs | What the connection check reads |
| --- | --- | --- |
| [OpenAI](https://developers.openai.com/api/docs/guides/speech-to-text) | `gpt-transcribe`, `gpt-4o-mini-transcribe`, `gpt-4o-transcribe`, `whisper-1` | Requested model |
| [Groq](https://console.groq.com/docs/speech-to-text) | `groq/whisper-large-v3-turbo`, `groq/whisper-large-v3` | Requested model |
| [Mistral](https://docs.mistral.ai/studio/audio/speech-to-text/transcribe-files) | `mistral/voxtral-mini-transcribe-3`, `mistral/voxtral-small-transcribe-3` | Requested model |
| [Deepgram](https://developers.deepgram.com/reference/speech-to-text/listen-pre-recorded) | `deepgram/nova-3` | Credential status |
| [ElevenLabs](https://elevenlabs.io/docs/api-reference/speech-to-text/convert) | `elevenlabs/scribe_v3`, `elevenlabs/scribe_v2` | [Model list](https://elevenlabs.io/docs/api-reference/models/list). This endpoint can respond without a credential, so success alone cannot confirm Scribe access. |
| [xAI](https://docs.grok.com/developers/model-capabilities/audio/speech-to-text) | `xai/grok-voice-transcribe-2.0` | Key and team status |

**Live dictation** uses OpenAI’s [realtime transcription](https://developers.openai.com/api/docs/guides/realtime-transcription) model `gpt-live-transcribe`. Audio starts leaving the device as you speak. The live option appears for supported dictation and note settings. Meetings and retries use a file model. Other providers in this release receive audio after recording ends.

## Connection check at the start of dictation

Spokello checks each new OpenAI dictation on the desktop, including dictated notes and test recordings. You can speak right away. The app buffers the first words in memory while it waits for a response. After retrieving the credential, it allows up to **6 seconds** to connect and confirm a live session. The model check for file transcription has a **2.5 second** limit. A rejection or connection failure stops recording as soon as the error is known.

- **Live** waits for confirmation of the selected session before sending the buffered audio and the rest of the dictation. It needs no separate model lookup.
- **After dictation** looks up the [selected model](https://developers.openai.com/api/reference/resources/models/methods/retrieve) at startup. This requires model read access and sends no audio or dictation text. The check confirms connectivity at that moment. The later upload can still fail.

On Mac, each new cloud dictation also checks the selected provider using its existing read-only check. The check runs silently. A short message at the bottom explains a failure. The [local log](UEBERGABE.md#local-log) contains technical details. An expired key stays flagged until a successful check. The app validates the format of language hints at startup. Speech detection needs audio and the provider can still reject a hint during transcription.

Local Whisper checks model availability on the Mac without contacting a provider. Meetings and retries skip these startup requests. On Windows and Linux the online startup check applies to OpenAI only.

## Text processing

| Route | Models in the app | Input |
| --- | --- | --- |
| Local | Built-in formatting and passage selection | Content stays on the device for this step. |
| [OpenAI Responses](https://developers.openai.com/api/reference/resources/responses/methods/create) | `gpt-6-luna`, `gpt-6.2-sol`, [`gpt-6.3-astra`](https://developers.openai.com/api/docs/models/gpt-6.3-astra) and compatible custom IDs | Text and any approved context |
| [Anthropic Messages](https://platform.claude.com/docs/en/api/http/messages/create) | `anthropic/claude-haiku-5-5`, separate credential, API version `2026-10-21` | Text and any approved context |
| [Groq Chat Completions](https://console.groq.com/docs/api-reference) | `groq/openai/gpt-oss-20b`, `groq/openai/gpt-oss-120b` | Text and any approved context |
| [Mistral Chat Completion](https://docs.mistral.ai/inference/conversations/chat-completion) | `mistral/mistral-small-2603` | Text and any approved context |

Conversation excerpts are restricted to approved text requests. The app does not add them to audio uploads or live speech streams. [Local statistics and MCP](UEBERGABE.md) do not require a provider key.

Local dictation skips the cloud rewrite. For cloud dictation, turning off correction or choosing the fast mode skips the second request. Text processing uses the text provider’s credential, even if a different service recognized the audio. A model ID cannot redirect the app to an arbitrary server. See the [provider map](../../crates/speech/src/providers.rs) and [HTTP client](../../crates/speech/src/http.rs).

For notes, the text input can be a selection or the full note. Automatic meeting analysis needs separate activation and receives the completed transcript. Analyzing an existing meeting note again can include your own edits. Check [meeting capture and analysis](MEETINGS.md) before using this with sensitive discussions.

## Troubleshooting

- **A model is missing.** Confirm the task and provider first. The catalog describes this build. Providers can retire models or limit access by account.
- **A key is rejected.** Check read permissions and whether it belongs to the selected provider. Spokello does not borrow another provider’s credential.
- **A transcript is correct but its rewrite is wrong.** Review the text model and the editing mode separately from the recognition language.
- **You want to stay offline.** Install a [local model](LOKAL.md) first, select local processing for all relevant tasks and review [data and retention](DATEN.md). Private mode alone changes storage behavior.
