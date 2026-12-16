# Literate

Look up a word while you read. Literate runs in the menu bar on Apple silicon Macs with macOS 27 or later and Firefox.

## Start reading

1. From a fresh clone, run `make run` in this folder with Xcode 27 selected. After the first build, double-click **Literate.app** in Finder or run `open Literate.app`.
2. Allow microphone access. The first launch may download Apple's US English speech model. Click the book icon in the menu bar to check the status.
3. When it says **Listening**, say **“ephemeral”** and pause. Literate says the word and reads a short definition. Firefox opens [the full Merriam-Webster entry](https://www.merriam-webster.com/dictionary/ephemeral).

The book menu has a few controls.

- **Require “define”** is useful if you read aloud or have other people nearby. Say **“define ephemeral”** in one breath. Literate remembers this setting.
- **Ping on lookup** plays a soft chime as soon as Literate accepts a spoken or typed word. It confirms the lookup started. Ignored speech and replays stay quiet.
- **Read word and definition** starts on. **Stop** interrupts playback. **Replay** repeats the last lookup without opening a new tab. Turn off both audio switches for silent lookups.
- **Edit** lets you correct the last spelling. You can also type a word and press Return, even while paused.
- **Pause** turns off the microphone. **Resume** starts it again. **Quit** closes the app. Launching the app starts listening again.

## Choose a voice

Open the book menu and turn on **Read word and definition**. **Preview** plays a sample with the selected voice. **Compare voices** reads the same short definition with each installed female English voice. Click **Use** beside the name you like to stop the comparison and save your choice. Neither action opens Firefox.

**Automatic** prefers Premium voices, then Enhanced voices. Among US Premium voices, Literate tries Ava first and Zoe second. If only standard voices are available, it tries Moira (Irish English) first. A voice you choose manually stays selected until you select Automatic or remove that voice.

To try Ava, click **Open Read & Speak settings**, or open System Settings → Accessibility → Read & Speak. Click the info button next to **System voice**, choose English (US), and select **Ava (Premium)** if available. You can also try Zoe or, for British English, Serena. [Apple’s instructions for downloading voices](https://support.apple.com/guide/mac-help/mchlp2290/mac) explain the controls. Reopen the book menu after the download to see the new voice. With Automatic selected, Literate uses the highest-ranked installed voice on your next lookup.

## Spoken definitions

Literate uses the first meaning it can extract from your Mac’s active dictionaries, so the wording can differ from Firefox. If no short meaning is available locally, Literate requests the same Merriam-Webster entry directly and tries its summary. If neither source provides a definition, you’ll hear the word and a short notice.

While the voice is speaking and for about half a second afterward, Literate ignores microphone audio to avoid hearing itself. The microphone stays on until you pause or quit. To check playback separately, pause listening, type a word, and press Return.

## Privacy

Literate uses [Apple’s on-device speech recognition](https://developer.apple.com/documentation/speech/asking-permission-to-use-speech-recognition). It doesn't save audio or transcripts to disk. The last lookup is held in memory for spelling corrections and replay. Each accepted word goes to Merriam-Webster through Firefox and may appear in browser history. Single words from nearby speech can trigger lookups in the default mode.

Narration and voice comparisons run entirely on your Mac. No voice-service account or API key is required.

## Troubleshooting

- **The microphone keeps switching on and off.** Quit Literate from its menu, then reopen the updated app. Version 1.1 shows the reason for a disconnect and stops after three quick retries. Check the selected microphone in System Settings → Sound → Input, then click **Retry**. If the problem continues, copy the error under the status, including any code.
- **A warning triangle replaces the book.** Click it for details and retry. For microphone access, go to System Settings → Privacy & Security → Microphone and enable Literate.
- **You hear the word but no definition.** In the Dictionary app, open Settings and enable New Oxford American Dictionary. After it downloads, try the word again.
- **A window opens instead of a tab.** In Firefox → Settings → General → Tabs, enable [Open links in tabs instead of new windows](https://support.mozilla.org/en-US/kb/tab-preferences-and-settings). Literate opens the link directly in Firefox, which controls how external links are displayed.
- **A word doesn't open.** Say one word with a pause before and after it. Literate ignores multiword transcripts other than “define” followed by one word. It suppresses consecutive repeats for six seconds and skips a few common hesitation sounds. You can look up “define” itself by saying “define define”.

## Build from source

With Xcode 27 selected, run `make` to build and locally sign the app, `make run` to open it, or `make test` to build and run the tests. Quit an older copy before rebuilding. Tests feed generated tones through the audio converter, simulate speech events and interruptions, and check the lookup links without opening Firefox or turning on the microphone.
