# Plasma Wallpaper Immich

KDE Plasma wallpaper plugin that fetches photos from an [Immich](https://immich.app/) server and rotates them as your desktop background.

This plugin was created with AI coding tools.

## Features

- Authenticate with an Immich API key
- Show photos from selected albums, selected tags, favorites, or all photos
- Configurable slideshow interval
- Fade transition between photos
- Wallpaper fill mode and fallback background color controls
- Original photos are saved under `~/.cache/plasma-wallpaper-immich` and shown from those files, including after a restart or when the network is unavailable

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

```bash
./install.sh
```

This copies the wallpaper into `$HOME/.local/share/plasma/wallpapers/`. The same thing, done by hand:

```bash
kpackagetool6 --type Plasma/Wallpaper --install package
```

If it is already installed:

```bash
kpackagetool6 --type Plasma/Wallpaper --upgrade package
```

Restart Plasma or log out and back in if the wallpaper type does not appear. A previous install of this plugin also placed a compiled library under `~/.local/lib/qt6/qml` or `~/.local/lib64/qt6/qml`. `./install.sh` removes that library.

## Packaging

`./package-plasmoid.sh` creates a `.plasmoid` archive from `package/` for the KDE Store. `./kpac` wraps install, remove, and package.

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
