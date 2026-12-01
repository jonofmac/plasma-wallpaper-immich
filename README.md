# Plasma Wallpaper Immich

KDE Plasma wallpaper plugin that fetches photos from an [Immich](https://immich.app/) server and rotates them as your desktop background.

This is a community-created plugin. It is not an official Immich addon.

This plugin was created with AI coding tools.

## Features

- Authenticate with an Immich API key
- Show photos from selected albums, selected tags, favorites, or all photos
- Configurable slideshow interval
- Fade transition between photos
- Wallpaper fill mode and fallback background color controls
- Original photos are saved under `~/.cache/plasma-wallpaper-immich` and shown from those files, including after a restart or when the network is unavailable. A photo already on disk is used instead of downloading it again. If the server cannot be reached, the slideshow shuffles the photos already downloaded for the current album, tags, or other selection. Changing that selection clears the cache so old photos are not shown. Each screen keeps its own list, with a default limit of 50 photos. The oldest photo is dropped when a screen reaches its limit, and a file is deleted only after every screen has dropped it.

## API key permissions

Create a key in Immich under account settings, then paste it into the wallpaper configuration. The key needs these permissions:

- `asset.read`
- `asset.view`
- `asset.download`
- `album.read`
- `tag.read`

## Requirements

- KDE Plasma 6
- `curl` (used to save original photos to the cache)

There is no compiler step. The package is QML and runs on any CPU architecture Plasma supports.

## Install

From a checkout of this repository:

```bash
kpackagetool6 --type Plasma/Wallpaper --install package
```

From a `.zip` whose root contains `metadata.json` (the archive built below, or a download from the KDE Store):

```bash
kpackagetool6 --type Plasma/Wallpaper --install com.github.jonofmac.plasma.wallpaper.immich.zip
```

When a copy is already installed, use `--upgrade` with the same path or zip file:

```bash
kpackagetool6 --type Plasma/Wallpaper --upgrade com.github.jonofmac.plasma.wallpaper.immich.zip
```

Remove it by plugin id. The zip file name does not work with `--remove`:

```bash
kpackagetool6 --type Plasma/Wallpaper --remove com.github.jonofmac.plasma.wallpaper.immich
```

Then reload Plasma:

```bash
systemctl --user restart plasma-plasmashell.service
```

Log out and back in if the wallpaper type does not appear. An older revision also installed a compiled library under `~/.local/lib/qt6/qml/org/kde/plasma/wallpapers/immich` or `~/.local/lib64/qt6/qml/org/kde/plasma/wallpapers/immich`. Delete that directory if it is still there.

## Tests

```bash
qmltestrunner -input tests
tests/test_cachectl.sh
```

The QML tests check server URL and API key validation, and the messages shown when Immich rejects a key or reports a missing permission. The shell test checks that each screen keeps its own cache list and that a photo file remains while any screen still uses it.

## KDE Store

Upload a zip of the `package/` directory to the Plasma 6 Wallpaper Plugins category. `metadata.json` must be at the root of the archive:

```bash
cd package && zip -r ../com.github.jonofmac.plasma.wallpaper.immich.zip .
```

## Usage

1. Open **Configure Desktop and Wallpaper**
2. Select **Immich** as the wallpaper type
3. Enter the server URL and an API key
4. Choose album, tag, favorites, or all photos
5. Set the slideshow interval and appearance options

The last photo stays on screen across restarts and network drops. Photos already saved in the cache are reused when the slideshow advances, so a laptop can keep showing those files with no Wi-Fi. The list of photos to rotate through is loaded from the server, so the first launch with no network can only show the last cached photo.

## Security

The API key is stored in the Plasma wallpaper configuration. Downloads write it to a `curl` config file in the cache directory for the duration of that download, then delete the file.

## License

GPL-2.0-or-later
