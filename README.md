<p align="center">
  <img src="docs/logo.svg" width="112" alt="BolDaal logo">
</p>

<h1 align="center">BolDaal</h1>

<p align="center">
  <strong>Private dictation and meeting notes for macOS.</strong><br>
  English, Hindi and Hinglish. Free, open source, and processed entirely on your Mac.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-5C33E6" alt="macOS 26 or later">
  <img src="https://img.shields.io/badge/Swift-6.2%2B-F05138" alt="Swift 6.2 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-0DB3BF" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/meetings.png" width="820" alt="A meeting in BolDaal, with its summary, decisions, action items and a transcript labelled by speaker">
</p>

*Bol daal* is Hindi for "just say it".

## Features

| | |
|---|---|
| 🎙️ **Dictation** | Double-tap <kbd>Fn</kbd> in any app, speak, and the text is pasted at your cursor. |
| 🌐 **Hindi and English** | Switches automatically. Hindi is written in Latin letters (Hinglish). |
| 👀 **Live text** | See your words appear while you speak. |
| 🧹 **Clean text** | Removes filler words, stutters and repeated words from English. |
| 📖 **Dictionary and snippets** | Teach BolDaal names and spellings, and expand a short phrase into longer text. |
| 🤝 **Meeting recording** | Microsoft Teams calls are recorded and transcribed automatically. Any other call starts from the menu bar. |
| 🗣️ **Speaker labels** | Your voice is "Me". Everyone else becomes Speaker 1, 2, 3 and so on. |
| 📝 **Summaries** | Each meeting gets a summary, decisions and action items. Copy them or export as Markdown. |
| 📊 **Dashboard** | Words per day, speaking speed, most-used apps, and search across meetings and dictations. |
| 🔔 **Notifications** | Get told when transcription starts, stops, and when the summary is ready. |
| 🔒 **Private** | No account, no analytics, no cloud. Audio is never written to disk. |

<p align="center">
  <img src="docs/overview.png" width="820" alt="The BolDaal overview page with word counts, a 14-day chart, most-used apps and recent meetings">
</p>

## Requirements

- A Mac with Apple silicon, running macOS 26 or later
- Apple Intelligence turned on, for text cleanup and meeting summaries. Dictation and transcripts work without it.

Developed and tested on an M4 Pro with macOS 27.

## Installation

**1. Download and install**

1. Download [**BolDaal.dmg**](https://github.com/Yatin03/BolDaal/releases/latest/download/BolDaal.dmg).
2. Open it and drag BolDaal onto the Applications folder.
3. Open BolDaal from Applications. macOS says it cannot verify the app, so choose **Done**.
4. Go to **System Settings → Privacy & Security**, scroll down and choose **Open Anyway** next to BolDaal. You only do this once per download.

BolDaal is not notarized by Apple, because that requires a paid developer account. Some company-managed Macs block apps like this completely. If that happens, [build it from source](#build-from-source).

**2. Free up the Fn key**

In **System Settings → Keyboard**, set **Press 🌐 key to** to **Do Nothing**.

**3. Allow permissions**

macOS asks for each permission when it is needed. You can change them later in **System Settings → Privacy & Security**, and notifications in **System Settings → Notifications**.

| Permission | Why it is needed |
|---|---|
| Microphone | To hear you |
| Accessibility | To detect the Fn key and paste text |
| Screen & System Audio Recording | To hear other people in meetings. The screen is never recorded. |
| Notifications | To tell you when transcription starts and stops (optional) |

The first launch downloads Apple's speech model. The first meeting with other speakers downloads a speaker model of about 21 MB.

## Usage

| To do this | Do this |
|---|---|
| Start dictating | Double-tap <kbd>Fn</kbd> |
| Finish and paste | Tap <kbd>Fn</kbd> once |
| Cancel | Press <kbd>Esc</kbd> |
| Record a Teams call | Join it in the Teams desktop app. Recording starts after about 5 seconds. |
| Record any other call | Menu bar icon → **Start Meeting** |
| Open the dashboard | Menu bar icon → **Open Dashboard…** |

Wear headphones in meetings. Otherwise your microphone also picks up the other people and labels them "Me".

> [!IMPORTANT]
> BolDaal does not tell other people that they are being recorded. Tell them yourself, and follow the laws and company policies that apply to you.

## Privacy

- Speech recognition, speaker labels and summaries all run on your Mac.
- The internet is used only to download models from Apple and Hugging Face.
- Audio is never written to disk. Call audio stays in memory until the speakers are labelled.
- Dictations are deleted after 30 days. Meetings are kept until you delete them. Both are stored unencrypted in `~/Library/Application Support/BolDaal`, readable only by your user account.
- Text dictated into password fields is not saved to history.

## Known limits

- Automatic recording works with the Teams desktop app, not Teams in a browser. If you join muted, it may not start until you unmute.
- Speaker labels are less reliable in short calls, and a few words can go to the wrong person when speakers change.
- English words spoken inside Hindi can be misheard.
- Summaries can contain mistakes, so check them against the transcript.

## Troubleshooting

| Problem | Try this |
|---|---|
| Fn does nothing | Check that **Press 🌐 key to** is set to **Do Nothing**, then turn BolDaal off and on under **Accessibility** and reopen it |
| "No call audio heard yet" | Allow BolDaal under **Screen & System Audio Recording** |
| No notifications | Turn on **Allow Notifications** for BolDaal, and check Focus mode |
| Summary failed | Turn on Apple Intelligence, then choose **Summarize** in the meeting |

To see what the app is doing (this log never contains your text):

```bash
/usr/bin/log show --last 10m --style compact --predicate 'subsystem == "io.github.yatin03.boldaal"'
```

## Uninstall

Quit BolDaal, then move `/Applications/BolDaal.app` to the Trash. To remove your data too, delete `~/Library/Application Support/BolDaal`. The speaker model is in `~/Library/Application Support/FluidAudio/Models/speaker-diarization`.

## Build from source

You need [Xcode](https://apps.apple.com/app/xcode/id497799835) 26 or later.

```bash
git clone https://github.com/Yatin03/BolDaal.git
cd BolDaal
zsh make-cert.sh   # once
zsh build.sh
cp -R build/BolDaal.app /Applications/
open /Applications/BolDaal.app
```

`make-cert.sh` adds a self-signed certificate called "BolDaal Dev" to your login keychain. Without it, macOS asks for every permission again each time you rebuild. If macOS asks whether `codesign` may use the key, choose **Always Allow**.

To package a DMG, run `zsh dmg.sh`.

## Development

```bash
swift test --no-parallel
```

The tests use the real speech and language models, so they need Apple Intelligence and the Samantha, Rishi and Lekha voices (**System Settings → Accessibility → Spoken Content**).

BolDaal is written in Swift with SwiftUI, SpeechAnalyzer, Foundation Models and Core Audio. Issues and pull requests are welcome.

## Credits

- [FluidAudio](https://github.com/FluidInference/FluidAudio) by Fluid Inference (Apache 2.0) tells speakers apart.
- Its [speaker models](https://huggingface.co/FluidInference/speaker-diarization-coreml) are modified Core ML conversions of work by [pyannote](https://huggingface.co/pyannote/speaker-diarization-community-1), WeSpeaker and BUT Speech@FIT, licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). They are downloaded when first needed and are not part of this repository.

BolDaal is an independent project and is not affiliated with Apple or Microsoft.

## License

[MIT](LICENSE)
