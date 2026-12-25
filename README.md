<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Resources/logo/mark-dark.svg">
  <img src="Resources/logo/mark-light.svg" width="96" alt="ctrlclick logo: a mouse with its right button lifted">
</picture>

# ctrlclick

**Describe a command. It's in your right-click menu.**

ctrlclick is a small Mac app that turns a sentence like "compress my videos under 50 MB" into a Finder action. Type it or say it, try it on a real file, then add it to your right-click menu.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/try-dark.png">
  <img src="docs/images/try-light.png" width="720" alt="A command being tried in ctrlclick: a 58 MB video before, a 4 MB video after">
</picture>

## How it works

1. **Ask.** Type or dictate what you want. The AI writes the command, and asks one question if something important is missing.
2. **Try.** Drop a file and compare before and after. Not quite right? Say "without sound" and try again.
3. **Right-click.** Add it to the menu. The result appears next to the original.

File commands run on your Mac, without AI and without internet. Your original file is never changed, replaced or deleted.

Text commands work on text you select in any app. They call your AI provider each time.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/home-dark.png">
  <img src="docs/images/home-light.png" width="720" alt="The list of commands, each with a switch">
</picture>

## Ready-made commands

| Command | What you get |
|---|---|
| MOV to MP4 | An MP4 that plays everywhere |
| Video for Framer | A light MP4, 1080p at most, under 50 MB |
| Background video | A muted, very light video and its poster image |
| Thumbnail | The first frame as a JPG |
| Extract audio | The video's sound as an MP3 |
| Images to WebP | WebP files, 2400 px wide at most |
| Favicon pack | Every site icon size from one logo |
| Reprompt | A rough draft rewritten as a clear prompt |

These work without an AI provider, except Reprompt.

## Install

There is no download yet, so you build the app yourself. You need macOS 15 or later and Xcode 26 or later.

```bash
git clone https://github.com/theouassim/ctrlclick.git
cd ctrlclick
scripts/build-app.sh
```

Then move `dist/ctrlclick.app` to your Applications folder and open it.

Some commands use free tools from [Homebrew](https://brew.sh). The app tells you which one is missing. To install the ones the built-in commands need:

```bash
brew install ffmpeg webp
```

Dictation needs macOS 26. On macOS 15, you can type instead.

## Connect an AI

You only need one to create commands and to use text commands. Open Settings and pick:

- **Anthropic**, with your API key
- **Any OpenAI-compatible service**, with its address and your key
- **Ollama**, to keep everything on your Mac

Your provider bills you directly for what you use.

## Privacy

- No account, no server of ours, no analytics.
- Your API key is stored in the macOS Keychain.
- Creating a command sends your sentence to your provider. Changing one also sends its code, and the error message if a test failed. Your files are never sent.
- Text commands send the selected text, and the personal context you may have written in Settings.
- The app tells you what is sent, and where, before the first time.
- Dictation is transcribed on your Mac.

## Safety

The AI writes code that runs on your Mac, and shared commands are written by other people. ctrlclick limits what that code can do:

- It works on a copy of your file, inside the macOS sandbox. It can't open your other files, use the internet or control other apps.
- The app, not the script, puts the result next to the original. If the name is taken, it adds a number.
- A command stays off until you turn it on. If its code changes, it turns off again.

**A command is still code.** The sandbox lowers the risk but doesn't replace reading it. The code is always one click away. Only add commands from people you trust.

The isolation relies on `sandbox-exec`, a macOS tool that Apple has marked as deprecated but still ships.

## Share a command

Open a command, choose **Share…**, sign it with a name or a nickname, then send the `.ctrlclick` file. The app warns you if the code seems to contain something personal, such as a path or an email address.

To add a command you received, open the file. You see the code first, and the command stays off until you have tried it.

You can also [add yours to the library](CONTRIBUTING.md) for everyone.

## Contributing

Commands, fixes and translations are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE). Icons are from [Lucide](https://lucide.dev), under the [ISC license](Resources/icons/LICENSE-lucide.txt).
