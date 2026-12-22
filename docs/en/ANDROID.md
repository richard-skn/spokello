# Spokello for Android

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../ANDROID.md)

[Download the Android APK for 0.1.2](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.apk) · [SHA-256 checksum](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.apk.sha256)

**Android 12 or later · Version 0.1.2 · Build 12 · `app.whisperless.android`**

No GitHub account is required. The native app adds each dictation to an editable draft. You choose when to copy or share it. The app provides no system keyboard and never sends messages in other apps.

## Install or upgrade

Verify `Spokello-0.1.2.apk` before opening it on your device. Compare its digest and [signing certificate](../../updates/android-cert.sha256) with values obtained through an independently trusted channel. Check that the installer names **Spokello**.

If you have an earlier build, open the APK over the existing installation to keep your settings and keys. The [signing identity](https://developer.android.com/studio/publish/app-signing) must match. If Android reports a conflict, check the APK's origin and the existing certificate before proceeding. **Uninstalling deletes local settings and keys.**

## Dictate your first sentence

1. The default is **Auf diesem Gerät** (on this device). Android needs an on-device recognition service and a language pack for your system language. If you see **Lokale Erkennung fehlt**, you can still edit the draft manually or select a provider.
2. To change providers, tap the sliders at the top right to open **Einstellungen**. Choose **Spracherkennung**, select the model and enter your own API key for a cloud service. **OK** saves the selection locally. The app checks the input format and common mix-ups without contacting the provider during setup.
3. Tap **Zugriff erlauben** to allow microphone access. Recording starts only with your next action. Tap **Diktat starten** to begin and **Diktat stoppen** to finish. With **Beim Sprechen halten** enabled, hold while speaking and release to finish. Slide your finger off the button to discard. A keyboard or accessibility action toggles recording with each activation.
4. On-device recognition may finish when you pause. After a cloud recording, review the duration and provider. Only **An … übertragen** uploads the audio and can incur charges. **Aufnahme verwerfen** discards the pending recording.
5. Each new dictation starts on a new line. Edit the draft, then select **Kopieren** to copy the entire draft or **Teilen** to open the Android share chooser. **Leeren** asks for confirmation before clearing the text.

The draft survives rotation but can be lost if Android ends the process. Save important text elsewhere. Leaving the app or rotating during an active recording or upload cancels the operation. Data already sent cannot be recalled.

## Android updates from 0.1.2

On first launch after an update, Spokello shows the installed version and the changes for Android. Review them again under **App-Updates**. A fresh install skips the message. For older APKs without a saved build, the app compares the device’s [installation timestamps](https://developer.android.com/reference/android/content/pm/PackageInfo#lastUpdateTime). Releases without a matching APK are skipped. An APK still requires a catalog and signature.

## App updates

Under **Einstellungen → App-Updates**, check the installed version and last result. **Jetzt suchen** starts a manual check even when automatic checks are off.

If the update screen reports an incomplete release, keep your current installation and check again later. An update requires an APK, a catalog and a matching signature.

### Automatic checks and installation

- By default, the app checks at process startup and schedules a check about every twelve hours with Android's [JobScheduler](https://developer.android.com/reference/android/app/job/JobInfo.Builder#setPeriodic(long)). Scheduled checks need a network connection and sufficient battery. Android controls the timing. After reboot, opening the app schedules the job again. Reopening within five minutes in the same process skips a repeat automatic request.
- Checks run without a pop-up. The app prepares a valid package in its private cache. **Bei neuen Versionen benachrichtigen** enables optional notifications and is off by default. On Android 13 and later, enabling it can trigger the [notification permission prompt](https://developer.android.com/develop/ui/compose/notifications/notification-permission).
- When a package is ready, choose **Installation erlauben** if prompted. Android opens the settings for [this installation source](https://developer.android.com/reference/android/content/pm/PackageManager#canRequestPackageInstalls()). Return to Spokello and tap the version followed by **installieren**. The app [requires user confirmation](https://developer.android.com/reference/android/content/pm/PackageInstaller.SessionParams#setRequireUserAction(int)) for each installation. You can revoke the source permission afterwards. Device policy, device verification or a different signing certificate can block installation.

### Network access and credentials

Automatic checks contact GitHub even when you dictate locally. GitHub receives connection data including your IP address and, if configured, a GitHub credential. The requests exclude audio, text, dictation model and speech provider keys. Turning off **Automatisch prüfen und laden** stops periodic checks and removes the prepared package. It cannot recall requests already sent.

**Public releases need no token.** If you previously saved one, **GitHub-Zugang verwalten → Entfernen** removes the local copy. Revoke the token on GitHub separately if appropriate.

For private releases only, **Privaten GitHub-Zugang einrichten** accepts a time-limited [fine-grained token](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens) restricted to `richard-skn/spokello` with **Contents → Read-only**. Verify the scope on GitHub. Spokello checks the format but cannot inspect the actual permissions and rejects classic tokens. Account restrictions may prevent creation of a suitable token. If you have access, download the signed APK manually from [Releases](https://github.com/richard-skn/spokello/releases) instead.

The app encrypts the GitHub credential under a separate AES-GCM identity backed by [Android Keystore](https://developer.android.com/privacy-and-security/keystore). It sends the credential only to the fixed GitHub API endpoint. [Release asset downloads](https://docs.github.com/en/rest/releases/assets#get-a-release-asset) permit a single redirect to an approved GitHub HTTPS host with no authorization header.

### How an update is verified

1. The app examines ten entries from the [release API](https://docs.github.com/en/rest/releases/releases#list-releases). Stable installations skip drafts, previews and alpha, beta or release candidate tags. A matching version tag and an increased version and build number are required.
2. The original bytes of `Spokello-Update-v1.json` must verify against the detached DER signature `Spokello-Update-v1.sig` using the [embedded public key](../../updates/publisher.b64), ECDSA P-256 and SHA-256. The build number must exceed the installed build.
3. Neither version nor build may go backwards relative to a valid cached update. For the same build, the version, length and SHA-256 must match. This lets the app accept a renewed signed manifest without downloading an identical APK again.
4. The [release checks](../../android/src/app/whisperless/android/UpdateRelease.java) cover expiration, exact APK filename, size up to 32 MiB, SHA-256, package ID, version name, build number and the [current APK signing certificate](https://developer.android.com/reference/android/content/pm/SigningInfo#getApkContentsSigners()). The app rechecks the package before handing it to Android and hashes it again while writing to the installation session.
5. The cache holds at most one prepared package plus a temporary download. Cleanup removes interrupted downloads and expired or replaced packages. A successful update removes the app's cached copy. APKs you downloaded manually remain in your Downloads folder.

This direct distribution build uses `ACCESS_NETWORK_STATE`, `POST_NOTIFICATIONS` and `REQUEST_INSTALL_PACKAGES` in addition to microphone and internet permissions. A Google Play build would need a different update path under [Google Play's installation permission policy](https://support.google.com/googleplay/android-developer/answer/12085295?hl=en).

## Speech recognition and data handling

**On this device** uses only [Android's on-device recognizer](https://developer.android.com/reference/android/speech/SpeechRecognizer#createOnDeviceSpeechRecognizer(android.content.Context)). There is no automatic fallback to a cloud provider. Service availability, language support and microphone behavior depend on your device.

**Cloud recording** uses [AudioRecord](https://developer.android.com/reference/android/media/AudioRecord) while the app is in the foreground. The app holds up to eight minutes of 16-bit mono audio in memory at 24 kHz, falling back to 16 kHz. Very short or quiet recordings stay on the device.

The [Android catalog](../../android/src/app/whisperless/android/Provider.java) contains the same twelve file models as the [desktop catalog](ANBIETER.md). It remembers the selected model separately for each provider. Cloud requests omit a fixed language hint. Deepgram uses multilingual mode.

| Provider | Model IDs | What the app sends |
| --- | --- | --- |
| [OpenAI](https://developers.openai.com/api/docs/guides/speech-to-text) | `gpt-transcribe`, `gpt-4o-mini-transcribe`, `gpt-4o-transcribe`, `whisper-1` | WAV file and model as multipart form data |
| [ElevenLabs](https://elevenlabs.io/docs/api-reference/speech-to-text/convert) | `scribe_v3`, `scribe_v2` | WAV file and `model_id` with timestamps and audio event labels disabled |
| [Groq](https://console.groq.com/docs/speech-to-text) | `whisper-large-v3-turbo`, `whisper-large-v3` | WAV file and model as multipart form data |
| [Mistral](https://docs.mistral.ai/studio/audio/speech-to-text/transcribe-files) | `voxtral-mini-transcribe-3`, `voxtral-small-transcribe-3` | WAV file and model as multipart form data |
| [Deepgram](https://developers.deepgram.com/reference/speech-to-text/listen-pre-recorded) | `nova-3` | WAV body with `language=multi`, punctuation and `mip_opt_out=true` |
| [xAI](https://docs.grok.com/developers/model-capabilities/audio/speech-to-text) | `grok-voice-transcribe-2.0` | Model followed by the WAV file as the last form field |

The [upload code](../../android/src/app/whisperless/android/Upload.java) uses fixed HTTPS destinations and a provider-specific authorization header. It follows no redirects and performs no automatic retries for dictation. Connection setup has a 15-second timeout. The overall upload operation has a 120-second limit. Responses are capped at 1 MiB. For HTTP errors the app skips the provider's response body. It never uploads your existing draft. This version offers no additional text correction, live streaming or synchronization.

Retention depends on your provider and account. ElevenLabs may retain audio and text. Deepgram receives an opt-out from model improvement, which [may affect pricing](https://developers.deepgram.com/reference/speech-to-text/listen-pre-recorded). ElevenLabs requires a reusable API key. For an [HTTP 401](https://elevenlabs.io/docs/eleven-api/resources/errors), check your key, permissions and credit balance. The app cannot identify the exact cause.

### Keys, draft and sharing

- **Input checks.** Like the [desktop filter](../../crates/credentials/src/lib.rs), the app rejects administrative OpenAI keys, [single-use tokens](https://elevenlabs.io/docs/api-reference/tokens/create), recognized GitHub and GitLab credentials, HTTP header separators and embedded equals signs. One or two trailing equals signs are allowed for [Base64 padding](https://datatracker.ietf.org/doc/html/rfc4648#section-4). Checks run on save, after decryption and before connecting. Unknown or custom prefixes can escape detection. Check your selected provider before entering a key.
- **Key storage.** Provider keys are encrypted separately with AES-256-GCM in private app preferences. [Android Keystore](https://developer.android.com/privacy-and-security/keystore) manages the non-exportable AES key. API keys are temporarily present in memory during entry and transmission. A compromised device can defeat this protection. **Schlüssel löschen** removes the selected provider's local credential. Revoke it at the provider separately.
- **Draft privacy.** The app keeps no local draft history and excludes its settings from [backup and device transfer](https://developer.android.com/identity/data/autobackup). It applies [screenshot protection](https://developer.android.com/reference/android/view/WindowManager.LayoutParams#FLAG_SECURE) to the key dialog and nonempty draft. **Kopieren** marks clipboard text as [sensitive](https://developer.android.com/privacy-and-security/risks/secure-clipboard-handling). Keyboards, clipboard managers and destination apps handle data independently. **Leeren** cannot erase their copies. Above 100,000 UTF-16 code units, select and copy smaller sections in the editor.

## Build a signed APK

Use Python 3, a JDK with `java`, `javac` and `keytool` on your path, Android SDK Platform 36 and Build Tools 36.0.0. Set `ANDROID_HOME` or `ANDROID_SDK_ROOT` to the SDK directory. The [builder](../../android/build.py) works offline once the tools are installed. It needs neither Gradle nor third-party libraries.

The version name comes from [Cargo.toml](../../crates/core/Cargo.toml) and the build number from [Info.plist](../../macOS/Resources/Info.plist). **An APK built from a newer desktop source tree uses that tree's version.** A build signed with your own identity cannot update the published app in place.

For repeatable upgrades to your own builds, use a PKCS#12 keystore with exactly one signing identity and a separate password file. Protect both with owner-only permissions and keep secure backups for future upgrades. Set the two variables below to absolute paths outside the repository. The script receives file paths only.

```sh
python3 -I -B android/build.py \
  --keystore "$WHISPERLESS_ANDROID_KEYSTORE" \
  --password-file "$WHISPERLESS_ANDROID_PASSWORD_FILE"
```

Use the version from the source tree to verify the generated APK and its certificate.

```sh
version=$(sed -n 's/^version = "\([^"]*\)"$/\1/p' crates/core/Cargo.toml)
apk="Spokello-$version.apk"
(cd dist && shasum -a 256 -c "$apk.sha256")
"${ANDROID_HOME:-$ANDROID_SDK_ROOT}/build-tools/36.0.0/apksigner" verify --verbose --print-certs \
  "dist/$apk"
```

Before writing to `dist/`, the builder checks [alignment](https://developer.android.com/tools/zipalign), [signature](https://developer.android.com/tools/apksigner), package ID, version, permissions, launcher activity, file types and embedded local paths. The APK contains DEX bytecode without architecture-specific native libraries. A manual distribution needs the APK and checksum. Automatic discovery also requires a matching signed manifest and detached signature in the same release. Confirm the signing certificate fingerprint through an independent trusted channel.
