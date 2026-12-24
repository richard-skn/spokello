[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../LOKAL.md)

# Local Whisper and Hugging Face

With a model installed, Spokello can recognize speech without an internet connection, API account or usage charge. The desktop app runs the open-source [whisper.cpp](https://github.com/ggml-org/whisper.cpp) engine on your machine after you stop recording. A missing or damaged model stops local recognition. It never triggers an automatic cloud fallback.

## Choose a first model

If **Tiny** mishears words, compare the same sentence with **Whisper Base** (about 60 MB). If you dictate exclusively in German, choose only **German** under **Audio & Language → Dictations** to skip language detection. The control is called **Languages** on Mac and **Language** on Windows. Larger models may take longer. Use automatic detection if you switch languages.

For a quick download or limited memory, try **Tiny**. With more memory and processing time available, also try **Small**. A model’s file size is different from its memory use while running.

1. Open **Providers** (`Anbieter`) and select **Local & Open Source**. Browsing leaves your active model unchanged.
2. Download a model and wait for verification. Select **Use** or **Use for** and choose dictation, notes or meetings. During Mac setup, **Download & use** selects the verified model for the first dictation automatically. Wait for **Active** before continuing. Cancellation or a failed download keeps the previous selection.
3. In **Audio & Language**, confirm the model for each task. Set the language of the recording or choose automatic detection. Begin a new recording to use a changed selection.
4. Keep summaries local too if you want the transcript to stay on the device. [Cloud text processing](ANBIETER.md#text-processing) can receive a note or meeting transcript that you recognized offline.

On Mac, a neutral ring around the arrow at the bottom of the sidebar shows download progress. The model card shows the percentage. Once verification succeeds, a green checkmark and a short confirmation appear for four seconds. Then the regular status dot returns.

## Featured multilingual models

| Whisper | App and CLI ID | File | MB |
| --- | --- | --- | ---: |
| Tiny | `local/tiny` | `ggml-tiny-q5_1.bin` | 32.2 |
| Base | `local/base` | `ggml-base-q5_1.bin` | 59.7 |
| Small | `local/small` | `ggml-small-q5_1.bin` | 190.1 |
| Medium | `local/medium` | `ggml-medium-q5_0.bin` | 539.2 |
| Large v3 Turbo | `local/turbo` | `ggml-large-v3-turbo-q5_0.bin` | 574.0 |
| Large v3 | `local/large-v3` | `ggml-large-v3-q5_0.bin` | 1081.1 |

Sizes use decimal megabytes. The [Mac client](../../macOS/UI/LocalModelsPanel.swift) estimates fit from memory, processor cores and free disk space. Treat this as a guide. Other workloads and the recording itself can change processing time.

<details>
<summary>15 more weight variants in the desktop catalog</summary>

| Whisper | App and CLI ID | File | MB |
| --- | --- | --- | ---: |
| Base · Q8 | `local/base-q8` | `ggml-base-q8_0.bin` | 81.8 |
| Base · F16 | `local/base-f16` | `ggml-base.bin` | 148.0 |
| Large v1 · F16 | `local/large-v1-f16` | `ggml-large-v1.bin` | 3094.6 |
| Large v2 | `local/large-v2` | `ggml-large-v2-q5_0.bin` | 1080.7 |
| Large v2 · Q8 | `local/large-v2-q8` | `ggml-large-v2-q8_0.bin` | 1656.1 |
| Large v2 · F16 | `local/large-v2-f16` | `ggml-large-v2.bin` | 3094.6 |
| Large v3 Turbo · Q8 | `local/turbo-q8` | `ggml-large-v3-turbo-q8_0.bin` | 874.2 |
| Large v3 Turbo · F16 | `local/turbo-f16` | `ggml-large-v3-turbo.bin` | 1624.6 |
| Large v3 · F16 | `local/large-v3-f16` | `ggml-large-v3.bin` | 3095.0 |
| Medium · Q8 | `local/medium-q8` | `ggml-medium-q8_0.bin` | 823.4 |
| Medium · F16 | `local/medium-f16` | `ggml-medium.bin` | 1533.8 |
| Small · Q8 | `local/small-q8` | `ggml-small-q8_0.bin` | 264.5 |
| Small · F16 | `local/small-f16` | `ggml-small.bin` | 487.6 |
| Tiny · Q8 | `local/tiny-q8` | `ggml-tiny-q8_0.bin` | 43.5 |
| Tiny · F16 | `local/tiny-f16` | `ggml-tiny.bin` | 77.7 |

Q5 and Q8 store the weights at lower precision to reduce the download size. F16 files use half precision and generally need more space. Choose a file that fits your device and compare the words you care about.

</details>

## Search Hugging Face

Type a public model name such as `whisper-small` in the model search box. The local catalog filters as you type. Submitting a Hub search sends the query to the [Hugging Face Hub API](https://huggingface.co/docs/hub/api). Search needs an internet connection. It requires no Hugging Face account.

Spokello requests up to twelve public speech recognition results, sorted by downloads. You can open a result’s model card. Only supported files from the [whisper.cpp model repository](https://huggingface.co/ggerganov/whisper.cpp) are available for direct installation. An arbitrary search result cannot supply executable code or a download address to the app.

The [model manager](../../crates/core/src/models.rs) pins a repository revision, file name, byte length and SHA-256 digest. It downloads to a temporary file and checks the bytes before publishing the model to the local catalog. Keep private content and access credentials out of search queries.

During regular dictation with a local model up to 512 MiB, the [core](../../crates/core/src/engine.rs) can start the helper during speech. It checks a short level window about every 250 ms. The audio pipe stays empty until recording ends and the model passes another check. Cancellation stops the helper. A process that exits before receiving audio can be replaced once. After delivery begins, the app never retries automatically. Larger models, setup tests, retries and meeting segments keep the normal start after recording.

Below 30 seconds the helper uses its short recording mode. For 30 seconds or more, whisper.cpp uses timestamps while decoding. These help it resume after the last recognized segment. Spokello removes the helper’s time labels and keeps the original text, including spoken times. A helper already waiting when you cross 30 seconds is replaced before receiving audio. Only the final helper gets the recording. This can take longer for extended speech.

## If a model will not run

- **Missing model.** Select the correct task and download its assigned weight file. If you prefer another model, switch the task explicitly.
- **Incomplete download.** Check disk space and retry. Canceling a download leaves existing models and notes in place.
- **Missing helper.** Install the complete desktop package. On [Mac](BUILD.md), the helper is inside the app. On [Windows](WINDOWS.md), `whisper-cli.exe` sits next to the GTK executable. On [Linux](LINUX.md), the app checks protected system paths for `whisper-cli`.
- **Removing a model.** Reassign tasks that use it first. Confirm removal from the catalog. This deletes the model file and leaves your notes and history intact.

## Arch command line

For the separate [command-line client](ARCH-LINUX.md), select a local model explicitly with each dictation. Without a model argument the CLI uses its cloud default.

```sh
spokello models
spokello models download local/small
spokello dictate --copy --model local/small
```
