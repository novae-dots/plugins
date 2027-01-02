<h1 align=center>novae plugins</h1>

<div align=center>

Optional extras for [novae-dots/shell](https://github.com/novae-dots/shell).

</div>

## Installing

Open *Nexus → Plugins*, pick one and press Install. Updates show up in the same place. Removing a plugin
keeps its settings for next time.

## Plugins

### Tools

| Plugin | What it does |
|---|---|
| [KDE Connect integration](plugins/phone) | Send files to, browse and mirror an Android phone, run its apps in a window, or use it as a second display, over KDE Connect or [Caelestia Connect](https://github.com/maylton/caelestia-connect) |
| [AI search & chat](plugins/ai) | Ask an AI from the launcher, or chat with it in the sidebar |
| [GitHub build watcher](plugins/builds) | A GitHub repository's builds in the notch, the taskbar and on the desktop |
| [Screen time](plugins/screentime) | Time in each app and on each website, and what it cost the battery |
| [QR & barcode scanner](plugins/qrscan) | Reads a code from a part of the screen |
| [Webcam mirror](plugins/webcam) | A live picture from the camera in a small window |

### Media

| Plugin | What it does |
|---|---|
| [Music player & library](plugins/music) | Plays your own music from a tab in the sidebar |
| [System-wide equalizer](plugins/equalizer) | Ten bands for everything you hear |
| [Song recognition](plugins/songid) | Names the song playing on the computer or around you, with Shazam through [SongRec](https://github.com/marin-m/SongRec) |

### System

| Plugin | What it does |
|---|---|
| [SDDM login screen](plugins/loginscreen) | A login screen in the shell's colours and wallpaper |
| [Desktop portals (Wormhole)](plugins/wormhole) | File, screen sharing and permission dialogs that match the shell |
| [ASUS GPU mode](plugins/supergfxctl) | Graphics modes on ASUS laptops through `asusctl`, from the launcher |
| [Shell priority fix](plugins/scheduling) | Stops ananicy treating the shell as a background daemon |
| [OpenRGB lighting](plugins/rgb) | Syncs OpenRGB hardware lighting with the shell's colours |

### Fun and festive

| Plugin | What it does |
|---|---|
| [Drag select](plugins/dragselect) | A selection box to draw across the bare wallpaper |
| [Let it snow](plugins/snow) | Snow that falls over the wallpaper and settles on the widgets |
| [Christmas lights](plugins/lights) | A string of lights around the screen and the settings window |

## Making your own

Copy [`template`](template) and follow [CONTRIBUTING.md](CONTRIBUTING.md). A plugin runs from a folder on
your own machine while you work on it. From there you can open a pull request to put it in the store, or
share it from a repository of your own.

## What else is here

- [`sddm`](sddm) is the theme the SDDM login screen plugin installs, and how to install it without the plugin
- [`assets`](assets) has the font the theme uses

## Credits

- **[Wormhole](https://github.com/AstraSuite/Wormhole)** - Material 3 `xdg-desktop-portal` backend by
  [@dim-ghub](https://github.com/dim-ghub) and the AstraSuite contributors.

- **equalizer** - from
  [caelestia-equalizer](https://github.com/DevMagician543/caelestia-equalizer) by [@DevMagician543](https://github.com/DevMagician543).

- **KDE-Connect card** - based on [PR #4](https://github.com/novae-dots/shell/pull/4) by
  [@Mestane](https://github.com/Mestane).
- **[Caelestia Connect](https://github.com/maylton/caelestia-connect)** - the phone's taskbar icon, notch bubble
  and popout, by [@maylton](https://github.com/maylton), brought to the plugin by
  [@GwynnN7](https://github.com/GwynnN7) in [PR #3](https://github.com/novae-dots/plugins/pull/3).

## Licence

[GPL-3.0](LICENSE). The font in `assets/google-sans-flex` is under its own licence, included next to it.
