# Colibrì Models

**English** · [Italiano](README.it.md)

Switch the model that [Colibrì](https://github.com/JustVugg/colibri) runs on Windows, with one click.

![The Colibrì Models window, listing the installed models](docs/screenshot-en.png)

On Windows, Colibrì's own Models page cannot restart the server on another model: that works on Linux only.
The other way is to stop Colibrì and run its setup again from a command line. This small program does it for you.

> Unofficial project, not affiliated with the authors of Colibrì. Colibrì is not included: install it first.

## What it does

- Lists the models already on your disk, with their size and the speed Colibrì estimates for your PC.
- Switches model in one click: it stops the current one, configures the new one, waits until it is ready and opens the chat.
- Puts the previous model back if the new one does not start.
- Starts and stops Colibrì, and opens its chat.
- Adjusts the parameters: temperature, answer length, loop detection, chat memory and context.
- Exports the parameters to a file and imports them, to keep several versions or take them to another PC.
- Has its instructions inside: the **Instructions** button or F1.
- Warns you before cutting off an answer in progress.
- Speaks English and Italian. It follows the language of Windows, and a button changes it.

<p>
  <img src="docs/parameters-en.png" width="43%" alt="The Parameters window, with the values for a small model">
  <img src="docs/instructions-en.png" width="54%" alt="The instructions inside the program">
</p>

It does not download models. Incomplete downloads are listed but cannot be selected, so a large download never starts by accident.

## Requirements

- Windows 10 or 11, 64-bit
- Colibrì, already set up once with its `START-HERE.bat` (tested with versions 2.4.0 and 2.5.0)
- Python 3.10 or newer, which Colibrì needs too

## Install

1. Download the zip from the [latest release](https://github.com/weaverspider/colibri-model-switcher/releases/latest) and extract it.
2. Run `ColibriModelli.exe`. There is nothing to install.

The program finds Colibrì from its saved configuration, or in a `colibri-v…` folder next to it. If it finds neither, it asks for the folder.

The program is not signed, so Windows may show a SmartScreen warning the first time. You can also build it yourself, as described below.

## Good to know

- **Speeds** are estimates made by Colibrì. They appear after the first switch, because they come out far too low while a model is running.
- **Closing the program** does not stop Colibrì. Use the **Stop** button for that.
- **Your settings** are kept in `%LOCALAPPDATA%\ColibriModelli`.
- **Parameters**, except the context, need a small addition to Colibrì's server. The **Install module** button in the Parameters window does it: it adds `loop_guard.py`, changes `openai_server.py` and keeps the original as `openai_server.py.originale`. Tested with Colibrì 2.4.0 and 2.5.0; when the server differs from what is expected nothing is changed. To go back, put the original in its place. Do it again after installing a new version of Colibrì.
- **Network:** the program itself only talks to the Colibrì server on your own PC.
- To force a language for one run, use `ColibriModelli.exe --lang=en` or `--lang=it`.

## Build

You need [Lazarus](https://www.lazarus-ide.org/) (tested with 4.8 and FPC 3.2.2). No extra packages are required.

Open `ColibriModelli.lpi` and choose *Run > Build*, or from a terminal:

```
C:\lazarus\lazbuild.exe ColibriModelli.lpi
```

| File | Contents |
|---|---|
| `umain.pas` | The window |
| `ucontrols.pas` | Hand-drawn controls and colours |
| `ugdi.pas` | Anti-aliased drawing through GDI+ |
| `ucolibri.pas` | Finding Colibrì, reading its state, switching model |
| `ulang.pas` | The two languages |
| `uabout.pas` | The information window |
| `uparams.pas` | The parameters window |
| `uhelp.pas` | The instructions window |
| `uinstall.pas` | Adds the parameters module to Colibrì's server |
| `loop_guard.py` | The module, included in the program |

Most of the window is drawn by code, so it looks almost empty in the form designer.

### How it switches

It runs Colibrì's own commands: `coli stop`, `coli setup --model … --no-start`, then `coli start --background`.
Before that it keeps a copy of Colibrì's `setup.json`, which it writes back if a step fails.

## Author

Giuseppe Buttafuoco · [www.weaverspider.com](https://www.weaverspider.com)

## License

[Apache License 2.0](LICENSE). Copyright 2026 Giuseppe Buttafuoco.
