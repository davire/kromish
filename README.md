# Kromish

A ChromeOS **Material You** look-and-feel, floating Shelf, launcher, taskbar, and status area for **KDE Plasma 6** (Wayland).

![Kromish Desktop and Quick Settings](docs/screenshots/desktop-light.png)

## Features

- **Material You Light & Dark Themes** (`KromishLight` / `KromishDark`) with live **Monet** dynamic accent color extracted from your wallpaper (or KDE `AccentColor`), plus flat ChromeOS-style Breeze window borders.
- **Floating ChromeOS Shelf** (`org.kromish.light`) with a centered custom taskbar, launcher on the left, and status pills on the right.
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
  - **Phone Hub & Notifications**: KDE Connect integration (battery, cellular network, locate/ping/SMS/SFTP/clipboard), floating LayerShell notification toasts with hover-pause and action buttons.

## Gallery

| Launcher | Quick Settings | Calendar & Timezones |
| :---: | :---: | :---: |
| ![Launcher](docs/screenshots/launcher.png) | ![Quick Settings](docs/screenshots/quicksettings.png) | ![Calendar](docs/screenshots/calendar.png) |

| Clipboard | Tote (File Previews) | Input Methods & Emoji Search |
| :---: | :---: | :---: |
| ![Clipboard](docs/screenshots/clipboard.png) | ![Tote](docs/screenshots/tote.png) | ![Input Methods](docs/screenshots/input.png) |

## Installation

### Prerequisites
- KDE Plasma 6 (Wayland), Qt 6 (`Core`, `Gui`, `Widgets`, `DBus`, `Qml`, `Quick`)
- `cmake`, `ninja-build`, `pkg-config`, `libdbusmenu-qt6-dev`
- Optional: `pdftoppm` (PDF thumbnails in Tote), `tastenbrett` (keyboard map), `kdeconnect` (Phone Hub), `avahi-browse` (Cast discovery)

### Install

```bash
# Build the C++ QML plugin and install themes, icons, and plasmoids:
./install.sh

# Apply the full Kromish Look & Feel and Shelf layout (backs up your Plasma panel config):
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

## Testing

The test suite runs in isolated virtual Wayland sessions (`kwin_wayland --virtual`) without touching your desktop:

```bash
./tests/run.sh
```

## License

Kromish is licensed under the **GNU General Public License v3.0 or later** — see [LICENSE](LICENSE) for details.
