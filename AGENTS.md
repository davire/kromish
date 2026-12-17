# AGENTS.md — ChromeOS KDE Plasma 6

Guidance for AI coding agents working on this repository.

## Project Overview
A KDE Plasma 6 (Qt 6.12 / Plasma 6.8+) theme, Look & Feel package, and custom widget suite reproducing the ChromeOS Material You Light look & feel:
- `color-schemes/KromishLight.colors`: ChromeOS Material You Light color palette.
- `plasma/desktoptheme/Kromish-Light/`: Plasma desktop theme SVGs generated via `scripts/generate_theme_svgs.py`.
- `plasma/look-and-feel/org.kromish.light/`: Global Look & Feel and Shelf layout (`org.kde.plasma.desktop-layout.js`).
- `plasma/plasmoids/org.kromish.launcher/`: Kromish Launcher (KRunner `Milou.ResultsView`, recent docs, 5-column app grid).
- `plasma/plasmoids/org.kromish.statusarea/`: Kromish Status Area (`^` Tray, Tote, Input Methods, Media, Clipboard, Phone Hub, Notifications, Calendar, Quick Settings).
- `plugins/kromish-tray/`: C++/Qt6 QML plugin (`org.kromish.tray`) for D-Bus `StatusNotifierWatcher`, `dbusmenu-qt6`, `QTimeZone`, Wi-Fi (`nmcli`), keyboard layouts, screen-lock inhibition, and power profiles.

## Build, Install & Reload Workflow
- **Incremental reinstall & reload**: Always run `/home/david/code/chromeos/reinstall.sh` (which runs `install.sh`, clears Plasma SVG caches, restarts `plasma-plasmashell`, and prints `journalctl` logs).
- **SVG regeneration**: When modifying `scripts/generate_theme_svgs.py`, run `python3 scripts/generate_theme_svgs.py` before `reinstall.sh`.
- **Full layout reset**: `/home/david/code/chromeos/install.sh --apply` (only when testing/resetting the panel layout).

## Visual Verification Rule (Mandatory)
For **every** UI feature or visual fix implemented:
1. Run `reinstall.sh` and verify `journalctl --user -u plasma-plasmashell` has zero QML/plugin errors.
2. Capture the live desktop via:
   ```bash
   WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/1000 spectacle -b -n -o /tmp/kromish_screen.png
   ```
3. Crop the relevant region (Shelf, Launcher, Quick Settings, Tray, etc.) to the artifact directory and inspect it with `read_file`.
4. **Show the cropped screenshot** to the user in your response. If the screenshot shows the wanted result is not achieved, iterate and fix before moving on; ask the user if in doubt.

## Coding & Repository Conventions
- **Qt6 / Plasma 6 QML**:
  - `font.pixelSize` must strictly be an `int` (no decimals).
  - Never use `Kirigami.Icon` for `data:image/png;base64,...` URLs; use `Image` (`fillMode: Image.PreserveAspectFit`) for data URLs and `Kirigami.Icon` for theme icons.
  - Never put `MouseArea { anchors.fill: parent }` directly inside a `RowLayout`/`ColumnLayout`; wrap in an `Item` or `Rectangle`.
  - Avoid uppercase `required property` names on model roles; use `required property var model` and `model.RoleName`.
  - Convert `Plasmoid.configuration.*` (`QStringList`) into plain JS arrays via a helper loop before calling `.indexOf()` / `.filter()`.
- **Git & Tracking**:
  - Maintain `DESIGN.md`, `DEVLOG.md`, and `TODO.md` (review `DESIGN.md` at each cycle to ensure no approved design choice regresses).
  - Commit one logical feature or fix per commit after verification.
  - Keep `plugins/*/build/` and `exemples/` out of commits.
  - **GitHub account**: This is a personal project under `davire` (not `mrm-david`). Run `gh auth switch -u davire` before `gh` / `git push` operations.
