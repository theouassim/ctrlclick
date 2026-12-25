# Contributing

## Add a command to the library

Each command is a folder in `library/`, named after its identifier:

```
library/images-webp/
├── command.json   name, description, icon, accepted files, author
└── run.sh         the script (prompt.md for a text command)
```

1. In ctrlclick, open your command, choose **Share…** and sign it. If you see **Submit to the Library…**, it prepares the folder for you. Otherwise, copy the folder from `~/Library/Application Support/ctrlclick/commands/` and change `author` in `command.json`, which can't stay `local`.
2. Put the folder in `library/`.
3. Update the index:

   ```bash
   python3 scripts/make-index.py
   ```

4. Run the tests:

   ```bash
   swift test
   ```

5. Open a pull request. Say what the command does and which files you tried it on.

Tests run on every pull request, then a person reads the script before merging.

### What makes a good command

- It does one thing, and its name says what you get.
- `name` and `description` are written in French and in English.
- It never enlarges, crops or lowers quality without saying so in the description.
- If there is nothing useful to do, it explains why in one sentence and creates no file.
- It handles names with spaces, accents, quotes and a leading dash.
- It contains nothing personal: no path from your Mac, no email address, no key.

### What a script can use

| Name | Meaning |
|---|---|
| `"$1"` | A copy of the selected file |
| `"$@"` | Every selected file, when `command.json` has `"input": "all"` |
| `$OUT_DIR` | Where to write results. Plain files only, no folders |
| `$TMPDIR` | Where to write temporary files |
| `$UI_LANG` | `fr` or `en` |
| `$ORIENTATION` | EXIF orientation of an image, 1 to 8 |

Scripts run with the Bash 3.2 that ships with macOS, without internet access or access to other files. `sudo`, `osascript`, `launchctl`, `security`, `crontab`, `curl`, `wget`, `ssh` and `eval` are refused.

Allowed tools beyond the ones in macOS: `ffmpeg`, `ffprobe`, `cwebp`, `magick`, `exiftool`, `gs`, `pdfunite`, `pdftotext`, `pdftoppm`, `qpdf`, `pandoc`. List the ones you use in `dependencies`.

Icons come from [Lucide](https://lucide.dev). Pick a name from `Resources/icons`, or add the SVG there.

## Change the app

You need Xcode 26 or later, plus `brew install ffmpeg webp` for the tests.

```bash
scripts/build-app.sh debug
```

```bash
swift test
```

To try things without touching your own commands, set `CTRLCLICK_HOME` and `CTRLCLICK_SERVICES` to two empty folders before starting the app from the Terminal.

Three rules never bend:

- The original file is never changed, replaced or deleted.
- Nothing is turned on without the user's agreement.
- No server, no account, no analytics. Keys stay in the Keychain.

If you change `Sandbox.swift`, add an attack that must fail to `testIsolation`.

Interface text is written in French and English with `tr("…", "…")`. Code comments are in French, and English ones are welcome.
