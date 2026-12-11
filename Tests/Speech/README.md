# Local speech QA

This standalone macOS QA tool uses the app’s engine request types and Apple Speech adapter. Whisper Small is included only as a benchmark comparison. It does not open ExactWhisper, use an existing app's settings, or record from the microphone. All fixture WAVs and the optional Whisper model go into Git-ignored `build/speech-qa/`. Apple assets are managed and shared by macOS; the QA tool does not remove them.

From the repository root, on Apple Silicon with Xcode 26, `ffmpeg`, and `python3`:

```sh
brew install whisper.cpp
bash Tests/Speech/run.sh build
bash Tests/Speech/run.sh fixtures
bash Tests/Speech/run.sh status
bash Tests/Speech/run.sh prepare-apple-one speech en-US
bash Tests/Speech/run.sh prepare-apple-one speech fr-FR
bash Tests/Speech/run.sh prepare-apple-one dictation en-US
bash Tests/Speech/run.sh prepare-apple-one dictation fr-FR
bash Tests/Speech/run.sh prepare-apple-one dictation tr-TR
bash Tests/Speech/run.sh check
bash Tests/Speech/run.sh offline
```

Before `check` or `offline`, copy a verified [Whisper Small model](https://huggingface.co/ggerganov/whisper.cpp/blob/80da2d8bfee42b0e836fc3a9890373e5defc00a6/ggml-small.bin) (488 MB) to `build/speech-qa/installed-ggml-small.bin`. Its SHA-256 is `1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b`. The QA runner also accepts a locally built `build/speech-qa/whisper-build/bin/whisper-cli`. Otherwise, QA uses the standard Apple Silicon Homebrew CLI at `/opt/homebrew/opt/whisper.cpp/bin/whisper-cli`.

## Imported files

```sh
bash Tests/Speech/run.sh file /path/to/media.mp4 decode-only
bash Tests/Speech/run.sh file /path/to/recording.opus en-US
```

These commands verify the production media decoder, its duration guard, and rejection of a removed source. The second also runs Apple Speech Standard with an installed language model. To use a local executable instead, pass `LANGUAGE MODEL PLUGIN MODEL_PATH` after the file path. The command runs with network access blocked for the checker and its subprocesses. It reports character counts, not transcript text, and removes temporary audio after the check.

## What was verified

M4 Pro, macOS 26.7.3 (25G342), Xcode 26.5, Homebrew whisper.cpp 1.9.6. `check` and `offline` exited 0. QA denies network access to the transcription executable and its child process; a direct HTTPS test fails under that profile and succeeds outside it. Apple system services aren't sandboxed by the QA profile; the on-device-only behavior of the two Apple modules is separately documented by Apple. The check covers real English recognition on all three engines, unreadable WAVs, empty/digital-silence WAVs, malformed language values, missing Whisper prerequisites, unsupported Apple assets, cancellation, and temporary Whisper output cleanup.

Times are **first call in a fresh QA process / median of three immediate repetitions**, in milliseconds. They include recognition setup (and first-use Whisper integrity check) but not downloads, recording, or paste. The Whisper CLI starts a new subprocess on every call, including warm runs. These are synthetic smoke clips, not human-voice accuracy scores or a controlled machine-cold benchmark.

| Model | English | French | Turkish | Mixed EN/TR, automatic |
| --- | --- | --- | --- | --- |
| SpeechTranscriber | 147 / 72, recognized | 228 / 72, recognized | Assets unsupported on this Mac | 161 / 86, English only |
| DictationTranscriber | 183 / 85, recognized | Download not complete; not measured | Download not complete; not measured | 392 / 209, English plus incorrect words |
| Whisper Small multilingual | 649 / 398, recognized | 682 / 449, recognized | 676 / 454, recognized | 753 / 487, English only; explicit Turkish retained only Turkish |

`SpeechTranscriber` resolved the Turkish locale but `AssetInventory` returned `.unsupported`, so locale matching on its own is not readiness. English SpeechTranscriber setup took 3.8 seconds and made English Dictation available too. French SpeechTranscriber setup took 157 seconds. The French and Turkish Dictation downloads did not complete during the QA window and were stopped after about 16 and 10 minutes, respectively; ready status and recognition for those combinations are unverified. `DictationTranscriber.Preset.shortDictation` emitted no final text for the spoken English WAV in this file flow; `.longDictation` recognized it. These results do not establish reliable mixed-language dictation.

## Follow-up: French and Turkish Apple assets

After the DictationTranscriber asset downloads finished, a second network-blocked run recognized all three measured keywords in each English, French, and Turkish clip. Cold / median warm model latency was 370 / 88 ms for English, 306 / 110 ms for French, and 280 / 83 ms for Turkish. The same run confirmed SpeechTranscriber was fastest for supported locales and selected only English on the mixed clip. DictationTranscriber and Whisper Small also missed one language on that clip.

Use SpeechTranscriber by default. Use DictationTranscriber for Turkish where its assets are available.

## Platform and benchmark notes

- Apple’s [file-analysis API](https://developer.apple.com/documentation/speech/speechanalyzer/analyzesequence(from:)), [WWDC25 SpeechAnalyzer file example](https://developer.apple.com/videos/play/wwdc2025/277/?time=321), [SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber), [DictationTranscriber](https://developer.apple.com/documentation/speech/dictationtranscriber), and [asset installation API](https://developer.apple.com/documentation/speech/assetinventory/assetinstallationrequest(supporting:)); also checked the installed macOS 26.5 Swift SDK interface. The WWDC example uses a pre-release `.offlineTranscription` name; the SDK exposes `.transcription`.
- [whisper.cpp v1.9.6 CLI source](https://github.com/ggml-org/whisper.cpp/blob/v1.9.6/examples/cli/cli.cpp) and [tagged tests](https://github.com/ggml-org/whisper.cpp/blob/v1.9.6/tests/CMakeLists.txt) establish language flags, structured JSON and nonzero failure exits. The [pinned small model](https://huggingface.co/ggerganov/whisper.cpp/blob/80da2d8bfee42b0e836fc3a9890373e5defc00a6/ggml-small.bin) is multilingual, not `small.en`.
