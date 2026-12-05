# VoiceNote

A local, private meeting and lecture notetaker for macOS. It records your mic and system audio, transcribes the recording with speaker labels, and writes a summary with a small on-device model. Nothing leaves your Mac.

> **Status:** work in progress. Recording, live and final transcription, speaker identification and AI summaries work. Polish (onboarding, model manager, search, export) is next.

## Features

- **Three-pane layout** like chatgpt.com / claude.ai: recordings sidebar, summary + notes, and a chat-style transcript.
- **Mic + system audio** recorded as separate tracks (`mic.caf`, `system.caf`). System audio uses a Core Audio process tap, so Zoom, Meet and Teams work without a virtual audio driver.
- **Speakers told apart by voice.** On calls your mic is "Me" and each remote voice gets its own label; in person, every voice in the room does. Echo from your speakers is detected and removed.
- **AI summaries on-device.** Meeting, 1:1 and lecture templates; your notes are the outline, as in Granola. Runs Gemma 4 E4B with MLX (about 5 GB of memory at peak).
- **Search, export and names.** Search finds words in titles, notes, summaries and transcripts and jumps to them. Export a meeting as Markdown or text, or copy its action items. Names you type in the notes or give to speakers fix how the transcript spells them.
- **Everything stays on-device.** Each meeting is a folder under `~/Library/Application Support/VoiceNote/Meetings/`. Settings → Models shows what's downloaded and lets you delete it.

## Roadmap

| Milestone | | |
|---|---|---|
| 1 | Three-pane UI and recording bar | ✅ |
| 2 | Mic + system audio recording | ✅ |
| 3 | Transcription with WhisperKit (large-v3-turbo) | ✅ |
| 4 | Speaker identification with SpeakerKit (pyannote) | ✅ |
| 5 | Summaries with MLX (Gemma 4 E4B, Qwen3 4B option) | ✅ |
| 6 | Live transcript while recording | ✅ |
| 7 | Setup, model manager, language, search, export, menu bar, release build | ✅ |

## Accuracy

On six Supreme Court arguments (about 9 hours, 11–12 speakers each), scored against the official
transcripts: **5.6–6.4% word error rate** (5.8% on the 95-minute Crowther argument, 4.9% there not
counting stutters the reference writes out) and **98.6% of words attributed to the right speaker**,
about 2–3 minutes of processing per hour of audio on a 16 GB MacBook. Details and how to reproduce:
[Tools/Evaluation](Tools/Evaluation/README.md).

## Requirements

- An Apple Silicon Mac with macOS 15 or later. The app is developed on an M-series MacBook with 16 GB of RAM.
- Full **Xcode**, not just the Command Line Tools. The build uses Xcode's toolchain automatically.
- Xcode's **Metal Toolchain** for MLX's GPU kernels: `xcodebuild -downloadComponent MetalToolchain`.
- About 6 GB of disk for models (Whisper, speaker models and the summary model), downloaded on first use.

## Build and run

```sh
make run          # build, wrap into build/VoiceNote.app, and open it
make test         # unit tests
make install      # optimized build, copied to /Applications
```

On first launch, a short setup asks for **Microphone** and **System Audio Recording** access and offers to download the models (they otherwise download on first use). If system audio comes out silent, enable VoiceNote under System Settings → Privacy & Security → Screen & System Audio Recording.

Run with `--demo` to see sample meetings without touching the mic:

```sh
build/VoiceNote.app/Contents/MacOS/VoiceNote --demo
```
