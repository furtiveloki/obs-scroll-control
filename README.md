# OBS Scroll Control

A teleprompter for OBS Studio. It adds a **Teleprompter** source that scrolls your words from a text file, with hotkeys to pause, change speed, jump back and return to the top.

<!-- GitHub only shows the video player for a bare URL on its own line. -->
<!-- markdownlint-disable MD034 -->

https://github.com/user-attachments/assets/134145ae-882b-4508-beda-d939d56ea1e0

<!-- markdownlint-enable MD034 -->

This video shows an earlier version. The setup and settings have changed since then, and are shown below.

## Requirements

[OBS Studio](https://obsproject.com/). There's nothing else to install, because OBS runs Lua scripts itself.

Tested with OBS 33.0.3 on Windows 11. It only uses features that OBS has on Windows, macOS and Linux, but it hasn't been tested on macOS or Linux yet. If you try it there, please [say how it went](https://github.com/furtiveloki/obs-scroll-control/issues).

## Installation

1. Download [`teleprompter.lua`](https://github.com/furtiveloki/obs-scroll-control/releases/latest/download/teleprompter.lua) from the latest release and save it somewhere permanent. OBS loads it from there each time it starts.
2. In OBS, go to `Tools > Scripts`, click **+** and add `teleprompter.lua`.

## Setup

### 1. Add the teleprompter

In your scene, click **+** under Sources, choose **Teleprompter**, and pick your text file. When you edit and save the file, the text updates by itself.

![The Teleprompter properties window, with a preview of the text above its settings](assets/teleprompter-properties.png)

| Setting | What it does |
| --- | --- |
| **Text file** | The `.txt` file containing the words you want to read, saved as UTF-8. |
| **Font** and **Text colour** | How the text looks. |
| **Background** | Tick this for a coloured background. Leave it unticked for a transparent one. |
| **Colour** | The background colour. It starts as one that suits your text colour. |
| **Suggest from text colour** | Goes back to the suggested background after you've chosen your own. |
| **Opacity** | How solid the background is. |
| **Width** and **Height** | The size of the teleprompter, in pixels. |
| **Margin** | The space to the left and right of the text, in pixels. |
| **Speed** | The scroll speed in pixels per second, from 0 to 1000. |
| **Start again at the end** | Goes back to the start of the text when it reaches the end. |
| **Paused** | Stops the text where it is. |
| **Show the speed in the corner** | Shows the current speed in the bottom right corner. |

### 2. Set the hotkeys

Go to `File > Settings > Hotkeys` and choose keys for these actions. They have no keys assigned by default, so the ones in this picture are only examples.

![The six Teleprompter hotkeys in the OBS settings window](assets/teleprompter-hotkeys.png)

| Hotkey | What it does |
| --- | --- |
| **Teleprompter: Pause or Resume** | Stops or starts scrolling, keeping your place. |
| **Teleprompter: Faster** | Speeds up scrolling by 10 pixels per second. |
| **Teleprompter: Slower** | Slows down scrolling by 10 pixels per second. |
| **Teleprompter: Jump Back** | Goes back about three lines, so you can read something again. |
| **Teleprompter: Return to Top** | Goes back to the start of the text. |
| **Teleprompter: Show or Hide Speed** | Shows or hides the speed in the corner. |

The hotkeys control every Teleprompter source at once.

### 3. Keep it out of your recording

The teleprompter appears in any scene you add it to. To see it without recording it, put it in a scene of its own, then right-click that scene and open it as a projector on the screen you read from.

## Upgrading from version 2

Version 3 replaces the Python script, the text source and the Scroll filter with the single Teleprompter source.

1. Follow the steps above to add `teleprompter.lua` and a Teleprompter source, and choose the same text file.
2. Set your hotkeys again. They aren't carried over.
3. Remove `scroll_control.py` from `Tools > Scripts`, and delete your old text source.

You no longer need Python for this. The Python script is still available from [version 2.0.0](https://github.com/furtiveloki/obs-scroll-control/releases/tag/v2.0.0), but it won't be updated.

## Troubleshooting

### Nothing scrolls

- Press the **Pause or Resume** hotkey, or untick **Paused** in the source's properties.
- Check that the **Speed** isn't 0.

### The text is missing or looks wrong

- Check that the right **Text file** is chosen.
- If accents or curly quotes look wrong, save the file as UTF-8.

### OBS freezes when I choose a text file

The file is probably very long. OBS takes about four times as long to lay out text that's twice the length, and the picture freezes while it does. A talk of an hour or less should be fine, but a file of 190,000 characters froze OBS for 13 seconds. It happens again each time the file is saved.

Split a long script into several files, and don't edit a long one while you're recording.

### Teleprompter isn't in the list of sources

Check that `teleprompter.lua` is listed in `Tools > Scripts`, and look for errors in **Script Log**.

## Controlling it from other programs

The source's settings can be read and changed through OBS's built-in websocket server, using `GetInputSettings` and `SetInputSettings`. The most useful are `speed`, `paused` and `show_speed`. To jump back or return to the top, use `TriggerHotkeyByName` with `teleprompter_back` or `teleprompter_top`.

To scroll by hand, change `scroll_by`, which isn't shown in the source's properties. It's a running total of lines, and the text moves by the difference each time it changes. For example, changing it from 5 to 7 moves forward about two lines, and changing it back to 5 returns to where you were. Scrolling back stops at the top. It works whether or not the teleprompter is paused.

## Support

[Open an issue](https://github.com/furtiveloki/obs-scroll-control/issues) to report a bug or suggest an improvement, or [join the Discord server](https://discord.gg/uXRb7ARDeM) to ask a question.

## Contributing

Suggestions and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to set up, test and send a change.

## Licence

[MIT](LICENCE.txt) © 2025 FurtiveLoki
