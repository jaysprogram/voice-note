# VoiceNote

A local, private meeting and lecture notetaker for macOS. It records your mic and system audio, transcribes the recording with speaker labels, and writes a summary with a small on-device model. Nothing leaves your Mac.

> **Status:** work in progress. Recording, transcription and speaker identification work. AI summaries are next.

## Features

- **Three-pane layout** like chatgpt.com / claude.ai: recordings sidebar, summary + notes, and a chat-style transcript.
- **Mic + system audio** recorded as separate tracks (`mic.caf`, `system.caf`). System audio uses a Core Audio process tap, so Zoom, Meet and Teams work without a virtual audio driver.
- **Speakers told apart by voice.** On calls your mic is "Me" and each remote voice gets its own label; in person, every voice in the room does. Echo from your speakers is detected and removed.
- **Your notes guide the summary**, as in Granola.
- **Everything stays on-device.** Each meeting is a folder under `~/Library/Application Support/VoiceNote/Meetings/`.

## Roadmap

| Milestone | | |
|---|---|---|
| 1 | Three-pane UI and recording bar | ✅ |
| 2 | Mic + system audio recording | ✅ |
| 3 | Transcription with WhisperKit (large-v3-turbo) | ✅ |
| 4 | Speaker identification with SpeakerKit (pyannote) | ✅ |
| 5 | Summaries with MLX (Qwen3 4B) | 🚧 |
| 6 | Live transcript while recording | |
| 7 | Onboarding, model manager, search, export | |

## Requirements

- An Apple Silicon Mac with macOS 15 or later. The app is developed on an M-series MacBook with 16 GB of RAM.
- Full **Xcode**, not just the Command Line Tools. The build uses Xcode's toolchain automatically.

## Build and run

```sh
make run          # build, wrap into build/VoiceNote.app, and open it
make release      # optimized build
```

On first recording, macOS asks for **Microphone** and **System Audio Recording** access. If system audio comes out silent, enable VoiceNote under System Settings → Privacy & Security → Screen & System Audio Recording.

Run with `--demo` to see sample meetings without touching the mic:

```sh
build/VoiceNote.app/Contents/MacOS/VoiceNote --demo
```
