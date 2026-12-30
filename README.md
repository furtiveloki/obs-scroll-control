# OBS Scroll Control

Turn a text source in OBS Studio into a simple teleprompter: load your script from a text file, then start, stop and change the speed of the scrolling with hotkeys.

<!-- GitHub only shows the video player for a bare URL on its own line. -->
<!-- markdownlint-disable MD034 -->

https://github.com/user-attachments/assets/134145ae-882b-4508-beda-d939d56ea1e0

<!-- markdownlint-enable MD034 -->

## Requirements

- [OBS Studio](https://obsproject.com/) with a text source. The steps below use **Text (GDI+)**, which is Windows only. The script also lists **Text (FreeType 2)** sources.
- [Python 3.12](https://www.python.org/downloads/), matching the architecture of OBS (64-bit for a 64-bit OBS). OBS 33.0.3 supports Python 3.6 to 3.12 and **can't use 3.13 or later**, so the latest version of Python won't work. You can install 3.12 alongside a newer version.

Tested with OBS 33.0.3 and Python 3.12.10 on Windows 11.

## Installation

1. Install Python 3.12, if you don't have a supported version already.
2. In OBS, go to `Tools > Scripts > Python Settings` and select the folder Python is installed in. On Windows, that's the folder containing `python312.dll`.
3. Download [`scroll_control.py`](https://github.com/furtiveloki/obs-scroll-control/releases/latest/download/scroll_control.py) from the latest release and save it somewhere permanent. OBS loads it from there each time it starts.
4. In `Tools > Scripts > Scripts`, click **+** and add `scroll_control.py`.

If Python and the script are both working, the script's options appear when you select it.

## Setup

### 1. Add a text source

Add a **Text (GDI+)** source to your scene and set it up as follows:

- **Read from file:** leave this **unticked**. If it's ticked, OBS reads its own file and ignores the text this script loads.
- **Use Custom Text Extents:** tick this and set a width, plus a height large enough to hold your whole script. The filter in the next step hides most of it.
- **Wrap:** tick this so long lines fit the width.

![Text source properties, showing font, colour, custom text extents and wrap options](assets/text-source-config.png "Text source configuration")

The screenshot shows **Read from file** ticked. Untick it when using this script.

### 2. Add a Scroll filter

Right-click the text source, choose **Filters**, and add a **Scroll** effect filter.

- **Name:** it must be called exactly `Scroll`, including the capital S. The script finds the filter by this name.
- **Limit Height:** tick this and set the height of the area you want to see in your scene.
- **Loop:** tick this if you want the text to start again when it reaches the end.

Leave the speeds alone, because the script sets the vertical speed for you.

![Scroll filter settings, with Limit Height and Loop ticked](assets/text-filter-config.png "Scroll filter configuration")

### 3. Configure the script

Go back to `Tools > Scripts`, select `scroll_control.py` and set its options:

| Option | What it does |
| --- | --- |
| **Script Path** | The `.txt` file containing the words you want to read, saved as UTF-8. |
| **Scroll speed** | The scroll speed in pixels per second, from 1 to 1000. The default is 100. |
| **Text Source** | The text source you added in step 1. |
| **Load Script** | Loads the file into the text source. Click it again whenever you edit the file. |

![Script options for path, scroll speed and text source, with the Load Script button](assets/scrolling-options.png "Script options")

### 4. Set the hotkeys

Go to `File > Settings > Hotkeys` and choose keys for these actions. They have no keys assigned by default.

| Hotkey | What it does |
| --- | --- |
| **Toggle Scroll** | Pauses or resumes scrolling, keeping your place in the text. |
| **Increase Scroll Speed** | Speeds up scrolling by 10 pixels per second. |
| **Decrease Scroll Speed** | Slows down scrolling by 10 pixels per second, to a minimum of 0. |
| **Return Scroll to Top** | Goes back to the start of the text. It keeps scrolling, or stays paused, as it was before. |

Speed changes made with hotkeys aren't saved. The speed in the script's options applies again when OBS restarts.

![Hotkey settings for toggle, increase, decrease and return to top](assets/hotkey-options.png "Hotkey configuration")

## Troubleshooting

### The script's options don't appear

- Check that your Python version is one OBS supports. See [Requirements](#requirements).
- Check that `Tools > Scripts > Python Settings` points to your Python folder and shows a loaded Python version.
- Check that Python and OBS are both 64-bit.
- Look for errors in `Tools > Scripts > Script Log`.

### Nothing scrolls

- Check that the filter is on the text source itself and is called exactly `Scroll`.
- Check that the right source is selected under **Text Source**.
- Press the **Toggle Scroll** hotkey, in case scrolling is paused.
- Press the **Increase Scroll Speed** hotkey, in case the speed has been lowered to 0.

### The text doesn't change when I click Load Script

- Untick **Read from file** in the text source's properties.
- Look in `Tools > Scripts > Script Log` for a warning that the file couldn't be read. If it says so, save the file as UTF-8.

## Support

[Open an issue](https://github.com/furtiveloki/obs-scroll-control/issues) to report a bug or suggest an improvement, or [join the Discord server](https://discord.gg/uXRb7ARDeM) to ask a question.

## Roadmap

Ideas for future versions:

- Scroll from top to bottom as well as bottom to top.
- Choose which filter to control, instead of relying on its name. OBS doesn't currently make this easy from Python.

## Contributing

Suggestions and pull requests are welcome. For anything larger than a small fix, please open an issue first.

The tests use Python's built-in `unittest` and a stand-in for OBS, so you don't need OBS or any packages to run them:

```shell
python -m unittest discover tests
```

## Licence

[MIT](LICENCE.txt) © 2025 FurtiveLoki
