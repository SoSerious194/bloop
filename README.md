<p align="center">
  <img src="docs/icon.png" width="96" alt="Bloop icon">
</p>

<h1 align="center">Bloop</h1>

<p align="center">
  A free, open-source iOS keyboard with glide typing, on-device Apple Intelligence,<br>
  web search, translation, GIFs and haptics you can actually feel.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-26%2B-black" alt="iOS 26+">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
  <img src="https://img.shields.io/badge/iPhone%20%C2%B7%20iPad%20%C2%B7%20iPhone%20Duo-supported-blue" alt="iPhone, iPad, iPhone Duo">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license">
</p>

<p align="center">
  <a href="docs/video/bloop-promo.mp4">
    <img src="docs/video/bloop-promo.gif" width="360" alt="Bloop in action: glide typing, an AI rewrite, themes and the emoji picker">
  </a>
  <br>
  <sub><a href="docs/video/bloop-promo.mp4">Watch in full quality</a></sub>
</p>

<p align="center">
  <img src="docs/screenshots/keyboard.jpg" width="19%" alt="Typing with suggestions and an emoji suggestion">
  <img src="docs/screenshots/ai.jpg" width="19%" alt="Asking Apple Intelligence from the keyboard">
  <img src="docs/screenshots/emoji.jpg" width="19%" alt="Emoji picker">
  <img src="docs/screenshots/themes.jpg" width="19%" alt="Bloop gradient theme in dark mode">
  <img src="docs/screenshots/app.jpg" width="19%" alt="The Bloop app">
</p>

Bloop isn't on the App Store. You build it from this repo with Xcode and a free Apple ID; the steps are below.

## Highlights

- **Glide typing** that works: swipe across the letters and Bloop picks the word, with alternates in the suggestion bar.
- **Ask AI from the keyboard.** Apple's on-device model answers questions and rewrites what you typed (fix grammar, shorter, formal, friendly…). Free, private and offline.
- **Search without leaving the chat.** Web results and images (Google via SerpApi, or free fallbacks), right in the keyboard.
- **Live translation** as you type, in 30+ languages, mostly offline.
- **GIFs, emoji and clipboard** built in, including an emoji suggestion for the word you just typed ("coffee" → ☕).
- **Haptics on every key**, with five strengths. Key sounds are always off.
- **Themes**: 14 of them, plus any accent colour.
- **Made for big screens too.** On iPad and the unfolded iPhone Duo, a split key moves the letters to both edges for two-thumb typing.

## Features

<details open>
<summary><b>Typing</b></summary>

- **Glide typing.** The decoder matches your finger's path against each candidate word's ideal path, trusting where your finger lands and lifts more than the corners in between. It weighs each word by how common it is (a bundled 80k-word lexicon, names included) and by the word before it, so "the" and "there" don't get mixed up. One backspace deletes a whole glided word.
- **Suggestions and next-word predictions** that learn from what you type, on this device only.
- **Three suggestion engines** to choose from in settings, all on-device:
  - **Bloop** (default, recommended): everyday phrases built into Bloop, the lightest option
  - **Wikipedia**: adds a word model built from Simple English Wikipedia
  - **Apple Intelligence**: reads your whole sentence and adds its best guess to Wikipedia's (on supported iPhones)
- **Autocorrect.** Backspace straight after a correction undoes it and teaches Bloop the word.
- **Emoji suggestions.** Type "laugh", "pizza" or "party" and the matching emoji appears in the suggestion bar.
- **Gboard-style gestures:**
  - drag the space bar to move the cursor
  - slide left from backspace to delete word by word (slide back to undo)
  - hold backspace to delete letters, then whole words
- **Long-press** for accents, numbers and symbols, plus multi-finger rollover, auto-caps and double-space for a period.
- **Optional number row**, and three keyboard heights.
</details>

<details open>
<summary><b>✨ Apple Intelligence</b></summary>

- Tap ✨ and type a question into the keyboard's own field. Apple's on-device Foundation Model answers in a second or two. **Insert** puts the answer in your message; **Copy** copies it.
- **Quick actions** work on what you've already typed and can replace it in place: Fix grammar, Rewrite, Shorter, Formal, Friendly and Add emoji.
- Shown only on iPhones that support Apple Intelligence. If it's turned off or still downloading, Bloop tells you how to turn it on.
</details>

<details>
<summary><b>🔎 Web and image search</b></summary>

- With a free [SerpApi](https://serpapi.com) key (250 searches a month), web and image search show **Google** results, including Google's quick answers.
- Without a key, results come from Wikipedia and DuckDuckGo (or Brave Search with a key), and images from Openverse/Wikimedia.
- Tap an image to add it to your message; touch and hold for more options.
</details>

<details>
<summary><b>🌐 Translate</b></summary>

- The translate button turns the keyboard into a live translator: type in one language and the translation appears in the text field as you type.
- **26 offline languages** use Apple's on-device translator. Bloop asks before downloading a language pair.
- **6 beta languages** use Apple Intelligence on-device: Afrikaans, Catalan, Czech, Nepali, Persian and Urdu.
- **About 50 more** (Tamil, Telugu, Bengali, Filipino…) appear once you add a Google Cloud Translation key.
</details>

<details>
<summary><b>😀 Emoji, GIFs and clipboard</b></summary>

- **Emoji:**
  - opens on your most-used emoji, then every category, including the latest Unicode emoji your iOS can draw
  - search
  - long-press for skin tones (your pick becomes the default)
- **GIFs and stickers** from GIPHY: trending, search and recents. Needs a free GIPHY API key. Keyboards can only type text, so tapping a GIF copies it (still animated) for you to paste.
- **Clipboard history** for text and images:
  - pin clips to keep them; unpinned clips expire after an hour
  - after you copy something, a Paste chip appears in the suggestion bar
  - Bloop reads the clipboard only when you tap the clipboard button or Paste
</details>

<details>
<summary><b>🎨 Themes and settings</b></summary>

- **Themes:** Auto, Light, Dark, Obsidian, Black, gradient themes (Bloop, Ocean, Midnight, Sunset, Forest, Neon) and pastels (Lavender, Rose, Mint, Sand).
- **Accent colour:** pick one of 10, or any colour.
- **Key borders on or off**, plus a **Seamless** background that blends into iOS's keyboard panel.
- **Gboard-style settings**, in the app and on the keyboard itself (⚙︎): suggestion strip, autocorrect, auto-caps, glide typing, gesture trail, number row, key popups, keyboard height, haptic strength and more.
</details>

<details>
<summary><b>📱 iPad and iPhone Duo</b></summary>

<p align="center"><img src="docs/screenshots/duo-split.jpg" width="80%" alt="Split keyboard on the unfolded iPhone Duo"></p>

- On wide keyboards (iPad, or the iPhone Duo unfolded), a **split key** moves the letters to the left and right edges so both thumbs reach everything. Bloop remembers your choice. It never shows on regular iPhones.
- The app keeps its settings at a comfortable reading width on big screens, and follows folding, rotation and Stage Manager.
</details>

## Install it (no App Store needed)

### What you need

- A Mac with **Xcode 26 or newer**.
- An iPhone or iPad on **iOS 26 or newer**.
- An **Apple ID**. A free one works.
- For the AI features: an iPhone that supports Apple Intelligence (iPhone 15 Pro or newer), with Apple Intelligence turned on.

### Steps

1. **Get the code and generate the Xcode project:**
   ```bash
   git clone https://github.com/SoSerious194/bloop.git
   cd bloop
   brew install xcodegen
   xcodegen generate
   ```
2. **Make the IDs your own.** Bundle IDs and App Groups belong to one developer team, so change them before you build:
   - in `project.yml`, set `DEVELOPMENT_TEAM` to your Team ID (Xcode → Settings → Accounts shows it), and change both `PRODUCT_BUNDLE_IDENTIFIER`s (for example to `com.yourname.bloop` and `com.yourname.bloop.Keyboard`)
   - in `App/Bloop.entitlements`, `Keyboard/Keyboard.entitlements` and `Shared/Settings.swift` (`appGroup`), change `group.com.tactilekb2q.Tactile` to your own group, for example `group.com.yourname.bloop`
   - then run `xcodegen generate` again
3. **Run it.** Open `Bloop.xcodeproj`, plug in your iPhone, pick it as the destination and press **Run** (⌘R) on the **Bloop** scheme. The first time, approve the developer on the iPhone: **Settings → General → VPN & Device Management**.
4. **Turn the keyboard on:**
   - **Settings → General → Keyboard → Keyboards → Add New Keyboard → Bloop**
   - tap **Bloop** and turn on **Allow Full Access**. iOS only lets a keyboard use haptics and the network with Full Access.
5. In any text field, hold 🌐 and choose **Bloop**.

> [!NOTE]
> Apps installed with a **free** Apple ID stop opening after **7 days**. Your settings stay; just press Run in Xcode again to renew. A paid Apple Developer account extends this to a year.

### Optional API keys

Everything works without keys. These unlock extras, and you paste them into the Bloop app. They're stored on your device, never in this repo.

| Key | What it unlocks | Cost |
| --- | --- | --- |
| [SerpApi](https://serpapi.com/manage-api-key) | Google web and image results | Free: 250 searches a month |
| [GIPHY](https://developers.giphy.com/dashboard/) (choose **API**, not SDK) | GIFs and stickers | Free |
| [Google Cloud Translation](https://cloud.google.com/translate) | About 50 extra translation languages | Billed by Google |
| [Brave Search](https://brave.com/search/api/) | An alternative web search source | See Brave's pricing |

## Privacy

- **Typing stays on your device.** Learned words, predictions, emoji history and the clipboard are stored only on your device, in the App Group shared by the app and the keyboard.
- **AI runs on-device**, through Apple's Foundation Models.
- **Text leaves your device only when you ask for it:**
  - search queries go to the search provider you set up
  - GIF searches go to GIPHY
  - Google translations go to Google, if you added a key
- **No analytics, no tracking, no accounts.**

## How it's built

| Folder | What's inside |
| --- | --- |
| `Keyboard/` | The keyboard extension: `KeyboardViewController`, `KeyboardView` (touch handling and drawing), `SwipeDecoder`, `Lexicon`, `Suggestions`, `NextWordPredictor`, `Haptics`, and the AI, search, emoji, GIF and clipboard panels |
| `Shared/` | Code used by both the app and the keyboard: settings (App Group), `AIService` (Foundation Models), `WebSearch`, `TranslateService`, `GiphyService`, `ClipboardStore`, themes |
| `App/` | The companion app: setup guide, settings, haptics tester, AI test screen |
| `Resources/` | The bundled word list and emoji list |
| `Tools/` | Generators and benchmarks (below) |

- **One view draws every key.** Touches aren't split across a button per key, which is what makes glide typing, rollover, the space-bar cursor and gesture delete possible without dead zones.
- **Tools:**
  - `Tools/gen_emoji.py` rebuilds `Resources/emoji.txt` from Unicode's `emoji-test.txt`.
  - `Tools/gen_lexicon.swift` scores words from macOS's spell-checker suggestions, and `Tools/rescore_lexicon.py` blends in real Wikipedia word counts to make `Resources/lexicon.txt`.
  - `Tools/gen_names.py` adds names (people, places, brands, months) to the lexicon: the words Wikipedia nearly always capitalises and the spell checker (`Tools/check_names.swift`) agrees are names; the steps are at the top of the file.
  - `Tools/gen_ngrams.py` builds the Wikipedia next-word model (`Resources/ngrams.txt`) from a Wikipedia dump; the steps are at the top of the file.
  - `Tools/PredictBench` scores next-word accuracy for each suggestion engine:
    ```bash
    swiftc -O -parse-as-library -o /tmp/predictbench Shared/Settings.swift Shared/GiphyService.swift Keyboard/NGramModel.swift Keyboard/NextWordPredictor.swift Keyboard/AIPredictor.swift Tools/PredictBench/*.swift && /tmp/predictbench
    ```
  - `Tools/SwipeBench` is an offline glide-typing accuracy benchmark. It fakes swipes for 2,000 common words using the error pattern measured from real iPhone swipes (precise touch-down, cut corners, lift-off that overshoots or stops short), and can replay real swipes the keyboard saved. `--tune` searches for better decoder weights; see the top of the file for all options:
    ```bash
    swiftc -O -o /tmp/bench Shared/Settings.swift Shared/GiphyService.swift Keyboard/Lexicon.swift Keyboard/SwipeDecoder.swift Keyboard/NGramModel.swift Keyboard/NextWordPredictor.swift Tools/SwipeBench/main.swift && /tmp/bench
    ```
  - `Tools/IconRenderer` draws the app icon.

## Notes and limits

- Third-party apps can't call Siri itself. Bloop uses the same Apple Intelligence model through the Foundation Models framework.
- Apple's larger **Private Cloud Compute** model needs a managed entitlement that Apple grants separately. That code only compiles with `-D BLOOP_PCC` in `OTHER_SWIFT_FLAGS`.
- iOS doesn't let keyboards open other apps or Safari, so link buttons copy the link instead.
- Keyboards can only type text, so images and GIFs are copied for you to paste.
- Debug builds run one AI request at launch when started with `-aiSelfTest`, which is handy with `xcrun devicectl device process launch --console`.

## Contributing

Issues and pull requests are welcome. If you change how typing feels, run `SwipeBench` before and after so we can see the accuracy difference.

## License

Bloop is released under the [MIT License](LICENSE). Use it, change it and ship it however you like, as long as you **keep the copyright notice crediting Hozefa Khety**. A link back to this repo is appreciated.

Two data files are different: `Resources/ngrams.txt` and the names and word scores in `Resources/lexicon.txt` are derived from [Simple English Wikipedia](https://simple.wikipedia.org) text, so they're under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Credit Wikipedia's contributors if you reuse them, and share changes to those files under the same license. The rest of the code stays MIT.
