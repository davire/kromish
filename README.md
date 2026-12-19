# Kromish

A look and feel **inspired by ChromeOS** for **KDE Plasma 6** (Wayland): Material-style themes, a floating shelf, a launcher, a taskbar and a status area.

![Kromish Desktop and Quick Settings](docs/screenshots/desktop-light.png)

## Features

- **Material-style Light & Dark Themes** (`KromishLight` / `KromishDark`) with live **Monet** dynamic accent color extracted from your wallpaper (or KDE `AccentColor`), plus flat ChromeOS-style Breeze window borders.
- **Floating Shelf** (`org.kromish.light`) with a centered custom taskbar, launcher on the left, and status pills on the right.
- **Launcher (`org.kromish.launcher`)**:
  - Local **KRunner** search (`Milou`), recent documents (*Continue where you left off*), and a 5-column app grid with right-click pinning.
- **Taskbar (`org.kromish.tasks`)**:
  - Activity-scoped pinned apps, virtual desktop badges, attention rings, shelf outline for signaled apps, multi-window switcher, process/resource info popup, and keyboard shortcuts (`Meta+1`…`Meta+9`, and `Meta+&`, `Meta+é`… on French keyboards).
- **Status Area (`org.kromish.statusarea`) & Native Tray (`org.kromish.tray`)**:
  - **Quick Settings**: Wi-Fi list, Bluetooth, Audio output/input, Display brightness (multi-monitor) & Night Light / Dark Mode, Focus timer wired to Do Not Disturb, Power profiles, Screen-lock inhibition (*Keep awake*), mDNS Cast discovery, VPN, and Power menu.
  - **Calendar**: Month view with event dots (`PlasmaCalendar` + holidays), selected-day event card, and live world timezones.
  - **Clipboard**: Keyboard-driven (`Meta+V`) history with accent-insensitive search, favorites (`Ctrl+S`), and one-click send to KDE Connect.
  - **Tote**: Pinned & recent files with asynchronous background thumbnail previews (`QQuickAsyncImageProvider` for images, PDFs, and Freedesktop cache).
  - **Input Methods**: Layout switcher, recent emojis, integrated emoji & Unicode character search, and keyboard map (`tastenbrett`).
  - **Phone & Notifications**: KDE Connect integration (battery, cellular network, locate/ping/SMS/SFTP/clipboard), floating LayerShell notification toasts with hover-pause and action buttons.
- **Dictation (`org.kromish.dictation`)**:
  - Streaming EN/FR voice dictation backed by `kromish-dictationd` (`sherpa-onnx` Nemotron 3.5 & Zipformer FR, or Kyutai STT on CUDA), live partial transcript, editable glossary, `Alt+Shift+D` / `Meta+D` shortcut, and a centered click-through pastel status overlay (blue while loading, green while listening, red on error).

## Gallery

| Launcher | Quick Settings | Calendar & Timezones |
| :---: | :---: | :---: |
| ![Launcher](docs/screenshots/launcher.png) | ![Quick Settings](docs/screenshots/quicksettings.png) | ![Calendar](docs/screenshots/calendar.png) |

| Clipboard | Tote (File Previews) | Input Methods & Emoji Search |
| :---: | :---: | :---: |
| ![Clipboard](docs/screenshots/clipboard.png) | ![Tote](docs/screenshots/tote.png) | ![Input Methods](docs/screenshots/input.png) |

| Dictation (Listening) | Dictation (Dark Theme) | Dictation Overlay (Loading / Ready) |
| :---: | :---: | :---: |
| ![Dictation](docs/screenshots/dictation.png) | ![Dictation Dark](docs/screenshots/dictation-dark.png) | ![Dictation Overlay](docs/screenshots/dictation-overlay.png) |

## Installation

### Prerequisites
- KDE Plasma 6 (Wayland), Qt 6 (`Core`, `Gui`, `Widgets`, `DBus`, `Network`, `Qml`, `Quick`)
- `cmake`, `ninja-build`, `pkg-config`, `libdbusmenu-qt6-dev`, `qt6-declarative-dev`, `ydotool`, `ydotoold` (Debian and Ubuntu package names)
- For the input method of the dictation: `libwayland-dev`, `wayland-protocols` (without them, the dictation pastes its text)
- For EN/FR dictation (`org.kromish.dictation`): `ydotool`, `ydotoold` (required for KDE Plasma 6 Wayland typing — KWin 6 rejects `wtype`) and PipeWire (`pw-record` / `pipewire-bin`); ASR runtimes (`sherpa-onnx`, `whisper.cpp`, `qwen-asr`, `moshi`, `vllm`) are installed separately per hardware tier (Parakeet TDT 0.6B v3 INT8 can be downloaded from the widget).
- Optional: `pdftoppm` (PDF thumbnails in Tote), `tastenbrett` (keyboard map), `kdeconnect` (Phone and Nearby sharing), `avahi-browse` (Cast discovery)

### Install

```bash
# Build the C++ QML plugin and install themes, icons, and plasmoids:
./install.sh

# Apply the full Kromish Look & Feel and Shelf layout. Your Plasma configuration is saved first
# in ~/.local/state/kromish/before-apply-<date>:
./install.sh --apply
```

To rebuild and reload after local edits:

```bash
./reinstall.sh
```

If a Plasma update breaks the Shelf, restore the standard KDE panel anytime with:

```bash
./rescue.sh           # switch back to standard KDE panel
./rescue.sh --restore # return to Kromish
```

### Uninstall

```bash
./uninstall.sh
```

It puts the standard KDE panel back, switches to Breeze where Kromish themes are in use, and removes
every installed file. Your Plasma settings are kept.

## Compatibility

Kromish uses some private modules of Plasma, which may change from one version to the next.

| Tested with | Version |
| --- | --- |
| KDE Plasma | 6.8.4 |
| Qt | 6.12 |
| KDE Frameworks | 6.32 |
| Distribution | KDE neon (Ubuntu 24.04 base) |

After a Plasma or Qt update, run `./tests/run.sh` first: it rebuilds the plugin and tests it against the
new version without touching your desktop. A check at login offers to do it when it notices an update.

## Testing

The test suite runs in isolated virtual Wayland sessions (`kwin_wayland --virtual`) without touching your desktop:

```bash
./tests/run.sh
```

## License

Kromish is licensed under the **GNU General Public License v3.0 or later** — see [LICENSE](LICENSE) for details.

## Trademarks

Kromish is an independent project. It is not affiliated with, endorsed by or sponsored by Google.
ChromeOS, Chromebook, Material You and Google Cast are trademarks of Google LLC, used here only to
describe what Kromish is inspired by or works with.
