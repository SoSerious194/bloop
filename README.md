# Bloop

A Gboard-style keyboard with glide typing, Apple Intelligence answers, quick web search and strong haptics. Key sounds are always off.

## Features
- **Glide typing**: swipe across letters. The decoder matches the finger path to every candidate word's ideal path, weighted by word frequency from a bundled 70k-word lexicon. Alternates show in the suggestion bar, and one backspace deletes a whole swiped word.
- **Typing**: suggestions, next-word predictions (learned from what you type), autocorrect (backspace right after undoes it and learns the word), auto-caps, double-space for ".", long-press for accents and numbers, multi-finger rollover, drag the space bar to move the cursor, slide left from backspace to delete word by word (slide back to undo), and hold backspace to delete characters and then whole words.
- **Emoji**: a 🙂 key next to the comma opens a Gboard-style picker that opens on your **Most used** emoji, with category tabs, long-press skin tones (your pick becomes the default) and emoji search. You can turn the key off with "Show emoji key".
- **Translate**: the translate button turns the keyboard into a live translator. Type in any language and the translation appears in the text field as you type; **Done** keeps it. You pick the languages from the keyboard (From can be "Detect"). 26 languages are **Offline** (Apple's translator; Bloop asks before downloading a language pair), 6 are **Beta** via Apple Intelligence (Afrikaans, Catalan, Czech, Nepali, Persian, Urdu, the ones it translated correctly in on-device tests of 55), and about 50 more (Tamil, Telugu, Bengali, Filipino…) appear once you add a Google Cloud key. Translation runs on Apple's on-device engine (free and offline once languages are downloaded in the app), falls back to Apple Intelligence, or uses Google Cloud Translation if you add an API key.
- **GIFs**: the GIF button opens a GIPHY-powered picker with trending GIFs, stickers, recents and search (live results while you type). Tapping one copies it, still animated, for pasting. Needs a free GIPHY API key (choose "API", not "SDK") in the app's GIFs section.
- **Clipboard**: the clipboard button in the top bar opens your history of copied text **and images** (tap to paste, pin to keep, delete). Keyboards can only type text, so tapping an image puts it back on the clipboard for a normal paste. After you copy something, a **Paste** chip appears in the suggestion bar. Unpinned clips expire after an hour, and everything stays on the device. Bloop only reads the clipboard when you tap 📋 or Paste.
- **Themes**: a Gboard-style picker with preview tiles. Auto (follows light/dark), Light, Dark, Obsidian, Black, gradients (Bloop, Ocean, Midnight, Sunset, Forest, Neon) and pastels (Lavender, Rose, Mint, Sand), plus a **Key borders** switch for flat keys and an **Accent colour** picker (10 swatches, or any colour from the app).
- **Gboard-style settings**, in the app and on the keyboard (⚙︎ in the top bar): suggestion strip, next-word suggestions, auto-correction, auto-capitalization, double-space period, auto-space after punctuation, learn new words, glide typing / gesture trail / gesture delete / gesture cursor, number row, long-press symbols, key popups, keyboard height and haptic strength.
- **✨ Ask AI**: type a question into the keyboard's own field. Apple's on-device Foundation Model answers in a second or two. You can then Insert it or Copy it. Quick actions (Fix grammar, Rewrite, Shorter, Formal, Friendly, Add emoji) work on what you've already typed and can replace it in place.
- **Search**: with a SerpApi key (250 free searches a month), web and Images show **Google** results, including Google's quick answers. Without one, results come from Wikipedia and DuckDuckGo (or Brave with a key) and images from Openverse/Wikimedia. Tap an image to preview it, or touch and hold to copy it. Each tab also has a link to the full Google results.
- **Haptics**: a crisp tick on touch-down for every key, a heavier tick for modifier keys, a light texture while swiping, detents on the cursor and backspace repeat, and a pulse on long-press. Five strength levels are in the app.

## Run it on your iPhone
1. `brew install xcodegen` (already installed here), then `xcodegen generate` in this folder.
2. Open `Bloop.xcodeproj` and set your **Team** on both targets (or set `DEVELOPMENT_TEAM` in `project.yml`). If Xcode complains, change the bundle IDs and the App Group `group.com.tactilekb2q.Tactile` to your own; the App Group is also in `Shared/Settings.swift`.
3. Run the **Bloop** scheme on your iPhone.
4. Go to Settings → General → Keyboard → Keyboards → Add New Keyboard → **Bloop**, then turn on **Allow Full Access**. iOS only lets a keyboard use haptics and the network with Full Access.

Requirements: iOS 26+. AI needs an Apple Intelligence iPhone (15 Pro or newer) with Apple Intelligence turned on.

## Notes and limits
- "Siri" itself can't be called by third-party apps. What you get is the same Apple Intelligence model, through the Foundation Models framework. It's free and runs on-device.
- The **Private Cloud** model (iOS 27, larger, free with a quota) needs Apple's managed PCC entitlement. Without it FoundationModels crashes the process, so that code only compiles with `-D BLOOP_PCC` (add it to `OTHER_SWIFT_FLAGS` once you have the entitlement).
- Debug builds of the app run one AI request at launch when started with `-aiSelfTest`, which is handy with `xcrun devicectl device process launch --console`.
- Keyboards can't open Safari (Xcode requires extension-safe APIs), so link buttons copy or insert the URL instead.

## Layout
- `Keyboard/`: the extension (`KeyboardViewController`, `KeyboardView` for touch and rendering, `SwipeDecoder`, `Lexicon`, `Haptics`, `Suggestions`, and the AI/search panel).
- `Shared/`: settings (App Group), `AIService` (Foundation Models), `WebSearch`.
- `App/`: setup guide, settings, haptics tester, AI test screen.
- `Tools/gen_emoji.py` rebuilds `Resources/emoji.txt` from Unicode's `emoji-test.txt` (every emoji up to the latest Unicode release; the keyboard hides any the device can't draw yet, so new ones appear automatically after an iOS update).
- `Tools/gen_lexicon.swift` rebuilds `Resources/lexicon.txt` from macOS's spell-checker frequencies. `Tools/SwipeBench` is an offline glide-typing accuracy benchmark:
  `swiftc -O -o /tmp/bench Shared/Settings.swift Keyboard/Lexicon.swift Keyboard/SwipeDecoder.swift Tools/SwipeBench/main.swift && /tmp/bench 0.25`
