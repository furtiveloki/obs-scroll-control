# OBS Scroll Control

## Description

This is a small script that allows you to load a text file into a text source in OBS to create a form of teleprompter while recording content. Once the file is loaded you can use hotkeys to start/stop the scrolling of the text or increase and decrease the speed that text scrolls at.

https://github.com/user-attachments/assets/134145ae-882b-4508-beda-d939d56ea1e0

## Installation

Make sure that you have [Python installed](https://realpython.com/installing-python/) somewhere on your computer and set the Python path in `Tools > Scripts > Python Settings`.

Download the `scroll_control.py` file to a location of your choosing. In OBS, go to `Tools > Scripts > Scripts` and add (+ button) `scroll_control.py` to the Loaded Scripts. If both Python and the script are working you will see the options in the screenshot below.

## Usage

### OBS Scene / Source set up

In your chosen scene add a Text(GDI+) source. Set this source as you wish to give you a box that will provide a teleprompter style view or however you want to use your scrolling box. You need to give your text source large depth. Most of this will be hidden by the filter, but is required to enable scrolling.

![Screenshot of example config for Text source](assets/text-source-config.png "Text Source configuration")

Add a Scroll filter to your text source. Set the height to be the area that you want to see the text in on your scene.

![Screenshot of example config for Text filter](assets/text-filter-config.png "Text Filter configuration")

### Source configuration

Having added the script to OBS you will have these options available for the script.

![Screenshot of config for the scroll control script](assets/scrolling-options.png "Scrolling text options")

The `Script Path` is a file browser that allows you to load a text file containing the script that you would like to display in your text source to read while recording.

`Update scroll speed` sets the default scroll speed. Higher numbers means faster. Lower means slower. A speed of zero will prevent the text from scrolling.

`Text Source` is the name of the source that will display your loaded text.

### Hotkey configuration

You can find the hotkey configuration under `File > Settings > Hotkeys`

![Screenshot of config for the scroll control hotkeys](assets/hotkey-options.png "Scrolling hotkey options")

`Toggle Scroll` stops and starts the text scrolling.

## Support

Join my discord server <https://discord.gg/uXRb7ARDeM>

## Roadmap

Thoughts for additions.

* change the script to allow scrolling from top to bottom rather than bottom to top.
* create a configuration item to enable selection of the filter in the text source. (missing functionality in Python libraries)

## Contributing

Always welcome to improvement suggestions.

## License

Provided under MIT Licence 2025
