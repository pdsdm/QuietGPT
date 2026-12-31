<div align="center">

<img src="QuietGPT/Resources/Assets.xcassets/AppIcon.appiconset/icon.png" alt="QuietGPT icon" width="96" />

# QuietGPT

**Private AI for iPhone. Your words stay on your iPhone.**

A chat, a calendar and a keyboard that run on the Apple Neural Engine. Rewrite any message with your own rules, in one tap, in any app. No account, no cloud, no tracking.

[Neural Engine](#runs-on-the-apple-neural-engine) · [Get the app](#get-the-app) · [Features](#features) · [Privacy](#privacy) · [Build from source](#build-from-source) · [Contributing](#contributing)

[![App Store](https://img.shields.io/badge/App%20Store-Download-black?logo=apple)](https://apps.apple.com/app/quietgpt-private-ai/id6832662016)
![iOS 26+](https://img.shields.io/badge/iOS-26%2B-black?logo=apple)
![iPhone](https://img.shields.io/badge/device-iPhone-lightgrey?logo=apple)
[![Apple Neural Engine](https://img.shields.io/badge/runs%20on-Apple%20Neural%20Engine-2ea44f?logo=apple)](docs/neural-engine/README.md)
![Runs on device](https://img.shields.io/badge/runs-on%20device-2ea44f)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

**[Download QuietGPT on the App Store](https://apps.apple.com/app/quietgpt-private-ai/id6832662016)**

<img src="docs/media/quietgpt-film.gif" width="300" alt="Airplane Mode goes on, QuietGPT still answers, and a sales chart comes out of the iPhone as 3D bars">

**[Watch the film](brand/video/quietgpt-3d-film-wide.mp4)** · [Vertical version](brand/video/quietgpt-3d-film.mp4)

<img src="docs/screenshots/sales.png" width="190" alt="Sales of each quarter as 3D bars above the chat">
<img src="docs/screenshots/power.png" width="190" alt="A year of electricity bills as a line chart">
<img src="docs/screenshots/budget.png" width="190" alt="A monthly budget as a ring chart">
<img src="docs/screenshots/document.png" width="190" alt="The lines of the answer marked in the document">
<br>
<img src="docs/screenshots/offers.png" width="190" alt="Two job offers in a table">
<img src="docs/screenshots/calendar.png" width="190" alt="Calendar week">
<img src="docs/screenshots/keyboard.png" width="190" alt="Keyboard tab with the styles">
<img src="docs/screenshots/settings.png" width="190" alt="Settings with the switches for the chat">

<sub>3D renders with screens from the simulator and sample files. The answers are copies of real answers from an iPhone, some shorter. The film plays them faster.</sub>

</div>

## Why QuietGPT?

Most AI apps send your words to a server. QuietGPT does not. The AI runs on your iPhone, so your chats and your messages do not leave it.

- **Private by default.** The AI runs inside the app, on your iPhone. QuietGPT has no server.
- **Runs on the Neural Engine.** Replies come from the part of the chip made for AI work, not from the GPU. [We measured it](#runs-on-the-apple-neural-engine).
- **Your rules, each time.** You write the rules once. QuietGPT follows them in each rewrite.
- **In all apps.** Use the keyboard. You do not copy and paste between apps.
- **Works offline.** The chat, the calendar and the keyboard work in Airplane Mode. The web agent and MCP connectors use the network when you choose to use them. Chat web search also starts automatically for questions about current facts, unless you turn that off.
- **Free and open source.** No account and no subscription. MIT license for the code.

## Runs on the Apple Neural Engine

Most apps that run AI on an iPhone use the GPU. QuietGPT chat replies come from the Apple Neural Engine (ANE). The chat engine is inside the app: [LFM3-1.7B](https://huggingface.co/LiquidAI/LFM3-1.7B) by Liquid AI, converted to Core ML with 8-bit weights.

**How we do it.** QuietGPT loads the engine with Core ML and the compute units `cpuAndNeuralEngine`, so the GPU is not used. The Core ML compute plan puts all 3,766 operations on the ANE.

All tests ran on an iPhone 16 Pro Max, with 98 test prompts.

| What we measured | ANE | Same weights on the GPU |
|---|---|---|
| Write speed, median | **25.5 tokens/s** | 16.8 tokens/s |
| First text, median | **0.97 s** | 1.15 s |
| Test prompts passed | 90 of 98 with the thought step, 82 without | 77 of 98 without |
| Thermal state, same 68 prompts on a cool phone | **nominal for all** | fair after the same work |
| Peak memory | 2,232 MB | 346 MB |

Apple Foundation Models, the engine of the first version, passed 71 of 98.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/neural-engine/charts/iphone-busy-dark.png">
  <img src="docs/neural-engine/charts/iphone-busy-light.png" alt="Neural Engine busy percent for each second of one reply with the first chat engine. It is zero before the reply, between 76 and 93 percent while the text streams, and zero after the reply.">
</picture>

This recording comes from the first chat engine, Apple Foundation Models, which the keyboard still uses.

**Why it is better.** The ANE writes 52 % faster than the GPU and heats the phone less in our test. The AI work does not take GPU time, so the interface stays smooth.

**Tradeoffs.** The app download is about 1.9 GB larger. The first launch needs up to about 1 minute of setup. The app needs iPhone 15 Pro or later for the memory.

**Limits of this data.** We have no watt or battery data. We tested one iPhone. The quality score comes from our own test prompts.

**Read the full report:** [method, data, tradeoffs, limits and steps to repeat the tests](docs/neural-engine/README.md).

## Contents

- [Runs on the Apple Neural Engine](#runs-on-the-apple-neural-engine)
- [Features](#features)
- [Get the app](#get-the-app)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [Privacy](#privacy)
- [How it works](#how-it-works)
- [Troubleshooting](#troubleshooting)
- [Build from source](#build-from-source)
- [Developer tools](#developer-tools)
- [Project structure](#project-structure)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [License](#license)
- [Acknowledgments](#acknowledgments)

## Features

### Rewrite

- **QuietGPT keyboard.** It looks and types like the iOS keyboard. It has accent variants, cursor control on the space bar and an emoji page with all categories, recent emojis and skin tones. The lock key opens the rewrite panel. The top row shows the logo, which opens the panel, and the functions that you choose in the Keyboard tab.
- **Styles.** Kinder, Shorter, Longer, Formal, Fix, English, Spanish or your own instruction. Edit, add and order styles in the Keyboard tab. You can also change the base instructions.
- **My rules.** Up to 10 short rules that QuietGPT follows in each rewrite. Each style can turn them off. Fix and the translations do not use them by default.
- **People.** Save how you write to one person. People show first in the panel.
- **Language.** The panel sets the language to Auto, English or Spanish.
- **Style packs.** Send your rules and styles as a `.quietgpt` file. Open a file to read it and add it. QuietGPT does not share your people.

### Chat

- **Private chat.** Replies stream on the iPhone. Markdown, lists and code blocks have their own styles.
- **Thought step.** QuietGPT can think before it replies. You can open the thought, or turn the step off.
- **Helper tools.** For dates, times, sums and units, the app calculates the answer, not the chat engine. A small box above the reply shows each step, for example `14:50 - 25 min = 14:25`. The chat gets these tools only when your message needs them. In our test, they answered 26 of 26 tasks in English, Spanish and Catalan.
- **Honest replies.** If a reply says that QuietGPT set a reminder or sent a message, and no tool did it, the app shows an honest reply in its place.
- **Chats.** QuietGPT keeps your chats on the iPhone. You can search them.

### Calendar

- **Your week.** A row of days with an ASCII meter that shows how full each day is. Swipe to go to another week.
- **Your day.** A timeline with your events, all-day events, a line for the time now and your free time from 08:00 to 22:00.
- **Events.** Tap an event to see it. Tap + to make an event in the iOS editor.
- **On this iPhone.** QuietGPT reads your calendar with EventKit. Your events do not leave the iPhone.

### Web agent

- **Web pages.** The web agent works on a web page for you. Open it from the Privacy tab. It uses the internet only when you turn it on.
- **Search from chat.** Tap the globe to search on the next message. Questions about current facts, such as prices, weather or results, also start a search. You can turn that off in Settings. QuietGPT sends the question without an approval step to a search service, with no key and no account. It asks Wikipedia first for facts that do not change often. For other questions it asks Parallel. If a service reaches its free limit, the next one answers: Exa, You.com, Firecrawl and then Wikipedia. It answers on the iPhone from the returned excerpts and links the sources below its answer.
- **Connected tools.** Tap the plug to connect an HTTPS MCP server and call its tools from the chat. See the [CLI bridge setup](docs/cli-connectors.md) for a train-search example and instructions for other CLIs.

### Protection

- **Face ID lock.** QuietGPT locks when it goes to the background.
- **Monitor panel.** It shows reply speed, CPU, frames, memory, network and thermal state.

### Design

- **Dark and light themes.**
- **Live background.** An ASCII lava lamp follows gravity. You can drag it with your finger.

## Get the app

**[QuietGPT on the App Store](https://apps.apple.com/app/quietgpt-private-ai/id6832662016)**. It is free.

The App Store has version 1.0. This page describes version 1.1, with the chat engine inside the app, the files and the calendar. Version 1.1 is not in the App Store yet. To use it now, [build it from source](#build-from-source).

## Requirements

### To use QuietGPT

| Item | Requirement |
|---|---|
| System | iOS 26 or later |
| iPhone | iPhone 15 Pro, iPhone 15 Pro Max, iPhone Air, iPhone 16 or later |
| Apple Intelligence | On, and finished its download |
| Language | Device and Siri set to the same language, and Apple Intelligence supports it |
| Storage | On iOS 27: up to 8 GB for Apple Intelligence, or up to 14 GB on iPhone 17 Pro and later |

QuietGPT does not include this download. iOS installs Apple Intelligence. See [How to get Apple Intelligence](https://support.apple.com/en-us/121115) for the current list.

QuietGPT runs only on iPhone. It does not have an iPad version.

### To build QuietGPT

| Item | Requirement |
|---|---|
| Mac | A Mac that runs Xcode 26 or later |
| Xcode | 26 or later, with the iOS 26 SDK or later |
| Apple account | Necessary to run on an iPhone. Not necessary for the simulator |
| Packages | No Swift packages. [llama.cpp](https://github.com/ggml-org/llama.cpp) is built from source with `scripts/build-llama.sh` (needs CMake) |

Real replies need iPhone 15 Pro or later. Keyboard rewrites also need Apple Intelligence. Release builds include the chat files from `Convert/bundles/lfm3-lut8-step-app` and the file search files from `Convert/bundles/granite-embed-app`, which `Convert/embed.py` makes. Debug builds include them only with `QUIETGPT_EMBED_BUNDLE=YES`. In the simulator, use [`-QuietGPTSimulate YES`](#debug-launch-options) to get a sample reply.

## Quick start

1. Open QuietGPT and complete the first launch screens.
2. Go to Settings > General > Keyboard > Keyboards > Add New Keyboard and select QuietGPT. The keyboard does not ask for full access.
3. Open the Keyboard tab in QuietGPT. Add your rules, and add the people you write to.
4. In any app, write a message and switch to the QuietGPT keyboard.
5. Tap the lock key and select a style or a person.

## Privacy

| Data | Where it stays |
|---|---|
| Chat messages | The chat engine inside the app reads them on the iPhone. During the first setup, Apple Foundation Models on the iPhone answers |
| Text that you rewrite | It goes to Apple Foundation Models on the iPhone |
| Chats | SwiftData in a private app folder, with `NSFileProtectionComplete`. iCloud Backup and computer backups do not include this folder, so chats do not move to a new iPhone |
| Files and their search index | A private app folder, with `NSFileProtectionComplete`. Backups do not include it |
| Rules, styles and people | The app group on the iPhone, shared with the keyboard. Backups do not include this settings folder |
| Style packs | On the iPhone, until you send the file. A pack does not include your people |
| Calendar events | QuietGPT reads them with EventKit on the iPhone. It does not keep a copy |
| Web agent pages and chat searches | The web agent loads pages when enabled. The chat sends the question to Parallel, Exa, You.com or Firecrawl, and key words to Wikipedia, when you select web search or the automatic search starts |

QuietGPT has no account, no analytics and no ads. LFM3 and llama.cpp run on the device. The keyboard does not ask for full access. **Delete all data** in Settings removes chats, rules, people and styles. Read the [privacy policy](PRIVACY.md).

### What the Privacy tab measures

Each second, the app looks for its own internet connections and reads the bytes sent on TCP connections. The Privacy tab shows these bytes and the number of connections.

| Limit | Effect |
|---|---|
| Apple's writing service | It runs outside QuietGPT, and iOS does not count its bytes. The value does not include this service |
| Short connections | A connection that opens and closes between two checks is not counted |
| UDP | The connection is counted, but its bytes are not available |
| Keyboard | Its count is added only if iOS lets it save to the app group |

To check network activity on the iPhone, go to Settings > Privacy & Security > App Privacy Report.

### Check it yourself

Turn on Airplane Mode and send a message. Or search the source for network code:

```sh
grep -rlE 'URLSession|import Network|WKWebView|https?://' QuietGPT QuietGPTKeyboard Rewrite --include='*.swift'
```

The command prints only these files:

| File | Why |
|---|---|
| `QuietGPT/Core/Agent/AgentBrowser.swift`, `QuietGPT/Features/Agent/AgentScreen.swift` | The web agent |
| `QuietGPT/Core/Reply/Llama/WeightStore.swift` | A download for debug builds only |
| `QuietGPT/Features/Privacy/PrivacyScreen.swift` | The link to the source code |

The Monitor panel also shows live network use for the full iPhone.

## How it works

| Layer | What it does |
|---|---|
| **Keyboard** | `QuietGPTKeyboard` reads the text in the field. |
| **Rewrite** | `Rewriter` adds your style, rules and base instructions to the text. It streams the result. All targets use this shared code. |
| **Chat** | `ReplyEngine` streams each reply to the chat screen. SwiftData keeps the chat. |
| **Chat engine** | `CoreMLTextEngine` runs LFM3-1.7B with Core ML on the ANE. `FallbackTextEngine` uses Apple Foundation Models during the first setup. |
| **Tools** | `ToolRouter` gives the helper tools only to messages that need them. The engine writes a tool call, the app runs the tool and sends the result back, for up to 6 rounds. `ToolGuard` stops false "done" replies. |
| **Calendar** | `CalendarStore` reads events with EventKit. `CalendarMath` finds busy and free time. |
| **Apple Foundation Models** | The system framework for the keyboard. It runs on the iPhone, and iOS manages the download. |
| **Apple Neural Engine** | The hardware that does the AI work. See the [report](docs/neural-engine/README.md). |

## Troubleshooting

| Problem | Solution |
|---|---|
| The panel shows "QuietGPT needs Apple Intelligence" | Go to Settings > Apple Intelligence & Siri and turn it on. |
| The panel shows "Apple Intelligence is still getting ready" | Wait for the download to finish. Then try again. |
| "This text is too long" | Select a shorter part of the text. |
| "The text field changed, so the rewrite stopped" | Stay in the same field until the rewrite is done. |
| "The cursor moved, so undo is off" | Undo works only while the cursor is after the rewritten text. |
| The chat shows "I can't think yet on this iPhone" | Do the same step. Then make sure that your iPhone is in the [list](#to-use-quietgpt). |
| "QuietGPT can't rewrite this language yet" | Apple Intelligence does not support this language. Set the panel to a language that it supports. |
| "QuietGPT can't rewrite this one" | The system refused this text. Try another style. |
| The keyboard is not in the list | Add it. See [Quick start](#quick-start), step 2. |
| Xcode shows a signing error | Create `Config/Local.xcconfig`. See [Build from source](#build-from-source), step 2. |
| The Calendar tab says "Calendar access is off" | Go to Settings > Apps > QuietGPT > Calendars and choose Full Access. |
| The chat says "I can't do that from here yet" | The chat can calculate dates, times, sums and units. It can't change your calendar, reminders, alarms or messages yet. |
| The simulator gives no replies | Use [`-QuietGPTSimulate YES`](#debug-launch-options) if the simulator has no Apple Intelligence. |

## Build from source

1. Clone the repository, build llama.cpp and generate the Xcode project. The repository does not contain `QuietGPT.xcodeproj`. [XcodeGen](https://github.com/yonaskolb/XcodeGen) makes it from `project.yml`. `scripts/build-llama.sh` builds a fixed llama.cpp release into `Vendor/llama.xcframework`. The first build takes some minutes.

   ```sh
   git clone https://github.com/pdsdm/QuietGPT.git
   cd QuietGPT
   brew install xcodegen cmake
   ./scripts/build-llama.sh
   xcodegen generate
   open QuietGPT.xcodeproj
   ```

   Run `xcodegen generate` again after you change `project.yml`. New files in the source folders do not need it.

2. To sign the app, create `Config/Local.xcconfig` with your team and a bundle prefix that you own. It overrides `Config/Base.xcconfig`, and git ignores it.

   ```
   DEVELOPMENT_TEAM = YOUR_TEAM_ID
   QUIETGPT_BUNDLE_PREFIX = com.yourname.quietgpt
   ```

3. Run the `QuietGPT` scheme in Xcode, or build from the command line:

   ```sh
   xcodebuild build -project QuietGPT.xcodeproj -scheme QuietGPT -destination 'platform=iOS Simulator,name=iPhone 17 Pro' CODE_SIGNING_ALLOWED=NO
   ```

### Tests

Press `Cmd+U` or run this command. To see the simulators that you have, run `xcrun simctl list devices available`. If you have more than one iOS version and the command does not find the simulator, add the version that `xcodebuild` shows for this simulator, for example `name=iPhone 17 Pro,OS=26.0.1`.

```sh
xcodebuild test -project QuietGPT.xcodeproj -scheme QuietGPT -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

## Developer tools

### Debug launch options

Debug builds read these launch arguments:

| Argument | Result |
|---|---|
| `-QuietGPTTab chat\|chats\|calendar\|keyboard\|privacy` | Opens a tab |
| `-QuietGPTSeedCalendar YES` | Adds sample events, in the simulator only |
| `-QuietGPTPrompt "text"` | Sends a message on launch |
| `-QuietGPTSimulate YES` | Streams a sample reply, for the simulator |
| `-QuietGPTMonitor YES` | Opens the monitor panel |
| `-QuietGPTFocus YES` | Puts the cursor in the input box |
| `-QuietGPTFilesSeed YES` | Adds sample files, if there are no files |
| `-QuietGPTShowcase YES` | The sample files are bills, a budget, job offers, sales and a training plan, for answers with charts |
| `-QuietGPTOpenSource YES` | Opens the source of the answer |

### Reply speed

Hold the send button for 10 seconds to open the monitor panel above the input box.

Each reply logs its speed in the `chat` category. Replace `com.example.quietgpt` with your bundle prefix:

```sh
log stream --predicate 'subsystem == "com.example.quietgpt"' --level info
```

`scripts/ane-report.py` reads an Instruments recording from an iPhone. It makes a table of Neural Engine and GPU use for each second. See [Repeat the tests](docs/neural-engine/README.md#repeat-the-tests).

### Generated files

```sh
swift scripts/make-icon.swift QuietGPT/Resources/Assets.xcassets/AppIcon.appiconset
```

`scripts/make-emoji.py` makes `QuietGPTKeyboard/EmojiData.swift` from the Unicode emoji list.

`scripts/make-screenshot-frames.py <input folder> docs/screenshots` puts each simulator screenshot in a phone frame with the island. It needs Pillow.

`scripts/make-store-screenshots.py <render folder> <en|es> <output folder>` adds a caption to each 3D render and makes the 1320 x 2868 images for the App Store. The render folder needs `sales.png`, `power.png`, `budget.png`, `document.png`, `offers.png`, `calendar.png`, `keyboard.png` and `settings.png`. The renders come from Blender. The images are in `docs/app-store/screenshots`.

`scripts/make-app-preview.sh <recordings folder> <output.mp4> <sales start> <budget start> <document start>` joins simulator recordings into the App Store preview video. It needs ffmpeg.

## Project structure

| Folder | Content |
|---|---|
| `QuietGPT/App` | App entry, root view, tab bar, lock flow, settings keys, debug launch options |
| `QuietGPT/Features` | One folder for each screen: `Chat`, `History`, `Calendar`, `Agent`, `Keyboard`, `Voice`, `Privacy`, `Onboarding`, `Lock`, `Splash`, `Monitor`, `StoreFailure` |
| `QuietGPT/Core` | `ReplyEngine` and reply metrics, helper tools and router (`Tools`), calendar data (`Calendar`), web agent (`Agent`), SwiftData objects, Markdown parser |
| `QuietGPT/DesignSystem` | Palettes, type styles, motion, components, the live ASCII background |
| `QuietGPT/Resources` | Asset catalog with the app icon and accent color |
| `Rewrite` | `Rewriter`, styles, style packs, brand font and keyboard colors. The app and the keyboard use this code |
| `QuietGPTKeyboard` | The keyboard extension |
| `QuietGPTTests` | Unit tests, in the same folders as the code that they test |
| `project.yml` | The targets and build settings. XcodeGen makes `QuietGPT.xcodeproj` from this file |
| `Config` | Build settings, entitlements and Info.plist files |
| `scripts` | App icon generator, emoji list generator, Neural Engine report and charts |
| `docs/neural-engine` | Neural Engine report, data and charts |
| `docs/screenshots` | Screenshots for this file |

## Roadmap

- **Calendar, reminders, contacts and alarms in the chat.** The chat reads your events, reminders and contacts. Before each change, it shows a card with Allow and Cancel.
- **Messages, calls and maps.** The chat prepares a message, and you tap Send in the iOS sheet.
- **Voice.** Voice comes in a future update. `VoiceScreen` is in the source, but the app does not show it.

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) first. In short:

- **Bugs and ideas.** Open an [issue](https://github.com/pdsdm/QuietGPT/issues) with the template. For a bug, give your iPhone, your iOS version and the steps. Do not paste private messages.
- **Code.** Open an issue before a large change. Add tests in `QuietGPTTests`, and make sure that all tests pass before you open a pull request.
- **Translations.** Each target has a `Localizable.xcstrings` file: `QuietGPT` and `QuietGPTKeyboard`. They have English and Spanish now. The Monitor panel stays in English.
- **Privacy.** Do not add network code, analytics or third-party packages.

## License

The code is available under the MIT License. The QuietGPT name and icon are not. Forks and copies need their own name, icon and bundle identifier. See [LICENSE](LICENSE).

## Acknowledgments

- [Geist](https://github.com/vercel/geist-font), the brand font, under the [SIL Open Font License](Rewrite/Fonts/Geist-OFL.txt).
- [Unicode emoji data](https://www.unicode.org/Public/emoji/), the source of the emoji list in the keyboard, under the [Unicode License](docs/licenses/Unicode-LICENSE.txt).
- [LFM3-1.7B](https://huggingface.co/LiquidAI/LFM3-1.7B) by Liquid AI, which answers in the chat on the Apple Neural Engine, under the [LFM Open License v1.0](docs/licenses/LFM-Open-License-v1.0.txt). QuietGPT ships converted files. [LFM3-1.7B-DFlash2](https://huggingface.co/LiquidAI/LFM3-1.7B-DFlash2), under the same license, proposes the next words, and LFM3-1.7B checks them. See the [notice](docs/licenses/NOTICE-LFM3.txt).
- [Granite Embedding 97M Multilingual R2](https://huggingface.co/ibm-granite/granite-embedding-97m-multilingual-r2) by IBM, which finds passages in your files by meaning, under the [Apache License 2.0](docs/licenses/Granite-LICENSE.txt). QuietGPT ships converted files. See the [notice](docs/licenses/NOTICE-Granite.txt).
- [llama.cpp](https://github.com/ggml-org/llama.cpp), which reads the tokenizer, under the [MIT License](docs/licenses/llama.cpp-LICENSE.txt).
- [Apple Foundation Models](https://developer.apple.com/foundation-models-framework/), which rewrites text in the keyboard and answers in the chat when the Neural Engine is not ready.

<br>

<p align="center">
  <img src="QuietGPT/Resources/Assets.xcassets/AppIcon.appiconset/icon.png" width="64" height="64" alt="">
  <br>
  <sub>The code has the MIT License. The QuietGPT name and icon do not, so forks need their own. See <a href="LICENSE">LICENSE</a>.</sub>
  <br>
  <sub>Designed and built by <a href="https://github.com/pdsdm">pdsdm</a>.</sub>
</p>
