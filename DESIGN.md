# DESIGN.md — Kromish Design Decisions & Invariants

Canonical list of design choices approved by the user across development sessions.
Review this document at each development cycle to catch regressions, broken behaviors, or UX inconsistencies.

---

## 1. Project Identity, Repository & Workflow
- **Project Name**: **Kromish** (pun on *Chrome* + *KDE* + *-ish*). All packages, themes, plasmoids, QML modules, and configs use `Kromish` / `org.kromish.*`.
- **GitHub Repository**: `https://github.com/davire/kromish`.
- **Workflow & Tracking**:
  - Maintain `DEVLOG.md`, `TODO.md`, and `DESIGN.md`.
  - One logical feature or fix per commit, after verification.
  - Mandatory visual verification via cropped screenshot (`scripts/capture_crop.sh` or `plasmawindowed`) with a unique filename for every UI change.
  - Incremental reload via `./reinstall.sh` with zero QML/C++ errors in `journalctl --user -u plasma-plasmashell`.

---

## 2. Global Look & Feel, Colors & Icons
- **Material You Light & Dark Themes**:
  - `KromishLight` / `Kromish-Light` and `KromishDark` / `Kromish-Dark`, each in a global theme: **Kromish Light** (`org.kromish.light`) and **Kromish Dark** (`org.kromish.dark`).
  - The *Display → Dark theme* switch is KDE's own (`DarkModeControl`): `install.sh` pairs the two global themes as `DefaultLightLookAndFeel` / `DefaultDarkLookAndFeel` in `kdeglobals`, so the switch, System Settings and the automatic day/night change agree.
  - **Splash screen**: "Kromish" and a progress bar, in the colours of the scheme in use (read from Qt's palette: Kirigami keeps its defaults in `ksplashqml`). Shared by both global themes.
  - Window decoration, application style, pointers and sounds stay KDE's (Breeze, set without borders or outline): drawing our own would copy ChromeOS's art or bring a dependency.
  - Dynamic **Material You / Monet** accent color extracted from the active desktop wallpaper (or KDE `AccentColor` in `kdeglobals`), updating pills, tiles, sliders, and calendar highlights live.
  - Colours are named by role in the plugin's `Theme`; texts keep a contrast of at least 4.5:1 in both themes.
- **Icon Pack (`Kromish-Icons`)**:
  - Rounded Material/ChromeOS SVG icons (`scripts/generate_kromish_icons.py`) inheriting `breeze,hicolor`.
- **KWin / Window Borders**:
  - Flat, borderless ChromeOS-style Breeze decoration (`BorderSize=None`, `OutlineIntensity=OutlineOff`, `DrawBackgroundGradient=false`, `DrawBorderOnMaximizedWindows=false`).
- **Touch and touchpad** (all tested in `tests/touch`, with real touches):
  - **A finger held still** is the right button: on a task, an application of the launcher, a pinned tray icon or a card of the tray, it opens the menu and starts nothing. The pointer keeps its right click; held long, it still clicks.
  - **Swiped up from the Shelf**, a pill opens its view (and leaves it open), the launcher button the launcher. The held pointer does the same.
  - **Swiped sideways** (a finger, the held pointer, or two fingers on a touchpad), a notification of the list, a toast or an entry of the clipboard goes away: `SwipeHandler.qml`, shared. The item follows and fades; past a third of its width, or flicked, it goes; else it comes back. On a touchpad it settles once the fingers stop (200 ms). Lists forward the touchpad through `SwipeWheel.qml`, placed around the list: the list scrolls first, and leaves to it the sideways moves it cannot use.
  - **Back from a page of the quick settings**: a finger swiped right from the left edge (20 px, the pointer clicks through), or two fingers swiped right on a touchpad.
  - **Tablet mode** (KWin's, read by `Kirigami.Settings.tabletMode`): small buttons grow to 40 px through `Theme.hit(size)`.
  - Directions on a touchpad follow the fingers, whether natural scrolling is on or not (`inverted`).

---

## 3. Bottom Shelf (Panel)
- **Replacing Plasma's panel** (`install.sh --apply`): what its widgets held comes along, through `scripts/carry-over.py`: the Kromish widgets of a former shelf get their settings back (each to the new widget of the same kind, the keys their `main.xml` declares); the time zones of Plasma's clock go to the calendar and the applications pinned to its task manager to the Kromish task bar, where Kromish has nothing yet. For an update, `./reinstall.sh` keeps the shelf as it is.
- **Floating & Rounded**: `48px` tall floating bottom Shelf with `16px` rounded corners on all sides.
- **Symmetric Layout**:
  - Left: `org.kromish.launcher`
  - Center: `org.kromish.tasks` filling the space between Launcher and Status Area so left spacing and right spacing (`1` & `2`) are always equal.
  - Right: `org.kromish.statusarea`

---

## 4. Launcher (`org.kromish.launcher`)
- **Shelf Button**: Ring + solid inner circle directly on the Shelf with **no permanent grey background** (accent background only on hover or when open).
- **Search**: Local **KRunner** search only via `Milou.ResultsView` — **no web search**. Styled inside a rounded `#F8FAFD` / `#282A2E` Material You card with category headers and `#E8F0FE` active pill highlight.
- **Recent Files (*Reprendre où vous avez arrêté*)**: can be hidden, 2 to 10 shown (4 by default). Populated from KDE recent docs (`Kicker.RecentUsageModel.OnlyDocs`), showing open timestamp (`"Ouvert par vous - HH:MM"` or `dd/MM HH:MM`).
- **App Grid**: 5-column app grid (4 to 8 in the settings, the popup widening with them) with ChromeOS-styled right-click context menu (*Ouvrir*, *Épingler à l'étagère* / *Retirer de l'étagère*, then the app's own actions).

---

## 5. Taskbar (`org.kromish.tasks`)
- **Custom Widget**: Dedicated `org.kromish.tasks` plasmoid (replacing `icontasks`), restricted to the **current KDE Activity** unless the settings show every activity (`filterByActivity: true`) and showing windows from **all virtual desktops** (`filterByVirtualDesktop: false`).
- **Icon Appearance**: Apps sit inside white circular backdrops with a subtle drop shadow and clean inner padding (no grey square under the focused icon).
- **Window State Indicators**:
  - Active/focused window: long bottom pill.
  - Open on current desktop (inactive): short bottom pill.
  - Open only on another virtual desktop: compact blue circular badge with the virtual desktop number (`1`, `2`, `9`…).
- **Pinned vs Unpinned Ordering**:
  - **Pinned tasks always come first** (in their exact pinned order, even when running), persisted across `reinstall.sh` and `plasmashell` restarts via `DelegateModel` + `tasksModel.launcherList`.
  - **Unpinned running tasks always stay to the right** of pinned tasks.
  - The separation holds **at all times**: pinning moves the icon to the end of the pinned zone at once, unpinning moves it out.
  - *Pinned* means **pinned in the current KDE Activity**. An app pinned only in another activity counts as unpinned here, and reordering never alters the pins of other activities.
- **Drag & Drop Reordering**:
  - Dragging an icon shows a floating ghost icon following the cursor and a vertical **`|`** drop marker at the target slot.
  - Clamped by zone: unpinned tasks **cannot** be dropped into the pinned zone (and vice versa).
- **Click on an icon**: shows what exists.
  - App closed: starts it.
  - App in the background: brings its window forward, changing virtual desktop if needed. With several windows: the most recent one of the current desktop, else the most recent one elsewhere.
  - App already in front: a single window is minimized; several windows are **listed** (most recent first, with their desktop; mouse or arrows, Enter, Escape). A second click closes the list.
  - Middle click: new instance.
- **Keyboard Shortcuts (`Meta+1`..`Meta+9`, plus `Meta+&`, `Meta+é`, `Meta+"`, … when a French layout is configured)**: start a **new instance** by default; the settings can make them act as a click instead (show the window, or start the app).
  - They follow the **position** on the shelf. Positions of pinned apps are stable: they come from the pinned list and do not move when apps open or close. Unpinned apps come after them.
- **What calls for the user**: an app asking for attention gets an **orange ring**; a click goes straight to the window concerned, on its desktop.
- **Signalled apps**: *Signaler en rouge* in the context menu outlines the whole Shelf in red while that app is in front. Meant for what must not be confused, such as a production terminal.
- **Right-Click Context Menu**:
  - Single shared ChromeOS-styled `PlasmaCore.Dialog` popup (*Nouvelle fenêtre*, *Épingler / Retirer de l'étagère*, *Signaler en rouge*, *Informations*, *Fermer*), with deferred reopen (`40ms` timer) when switching between icons.
  - Clicking outside the popup **or anywhere on the bottom panel** closes the menu.
- **Task Information Popup (*Informations*)**: windows with their virtual desktop, then CPU and private memory of the whole process tree (refreshed while open), uptime, PID, pin state, executable and launcher.
- **App Name Tooltip**: hovering an icon shows the name of the app, and nothing else. No window previews. Hidden while dragging or when a menu is open.

---

## 6. Status Area (`org.kromish.statusarea`) & Pills
- **Settings**: the tote, input, media, clipboard and phone pills can be hidden (a shortcut still opens their view); the battery percentage can sit next to the clock; the step of the wheel over the time pill (5 % by default).
- **Per-Pill Tooltips**: Every pill on the Shelf has its own informative tooltip, centred on the pill (never the generic *"Kromish Status Area"* text).
- **System Tray (`^` Pill & Pinned Pills — `org.kromish.tray`)**:
  - Native C++/Qt6 `StatusNotifierWatcher` + `dbusmenu-qt6` implementation (native KDE `systemtray` removed).
  - `^` pill opens a 3-column ChromeOS card grid with cleaned app names and monochrome icons: plain `#1F1F1F` for single-tone glyphs, **shades of grey** for multi-tone icons so that their inner drawing stays readable (never a solid black shape).
  - **Colour is the exception**, so that it means something: per icon, with the three-dot button shown when hovering its card (remembered, also on the Shelf); and automatically while an application asks for attention (`NeedsAttention`).
  - An alerting application appears on the Shelf for as long as the alert lasts, even when not pinned.
  - Users can pin/unpin (`☆`/`★`) specific tray icons onto the Shelf.
  - Listens to `NewIcon` / `NewTitle` / `NewStatus` / `NewToolTip` in real time.
- **Tote Pill**: Shows *Pinned Files* (`Plasmoid.configuration.pinnedFiles`) + KDE *Suggested Recent Files* (`Kicker.RecentUsageModel.OnlyDocs`) with pin/unpin toggle.
- **Input Methods Pill (`FR` / `US`…)**: Displays active layout code, opens layout switcher (`org.kde.keyboard /Layouts`) + emoji picker shortcut (`plasma-emojier`).
- **Media Pill (`MediaView.qml`)**: Dedicated ChromeOS media pill (replacing hover media tooltips) with album art, track/artist, playback controls, interactive seek bar, and pin toggle (`📌`).
- **Clipboard Pill (`ClipboardView.qml`)**: opens with **Meta+V** (or the key chosen in System Settings) and works from the keyboard: Up/Down to move, Left/Right to switch between history and favourites, Enter to copy, Delete to remove. Typing filters the list, without regard to case or accents; Escape clears the search. ChromeOS-styled clipboard history with **Tout / ★ Favoris** filter and per-card bookmark star (`☆`/`★`).
- **Global shortcuts** (component *Kromish Status Area*, changeable in System Settings → Shortcuts): **Alt+Shift+S** quick settings, **Alt+Shift+N** notifications, **Alt+Shift+C** calendar (as on ChromeOS), **Meta+Shift+Space** the emoji and character search, ready to type; *do not disturb* on or off, without a key by default. Pressed again, a shortcut closes its view.
- **Components**: views are built from the shared pieces of the status area (`FeatureTile`, `SmallTile`, `Card`, `SwitchCard`, `SectionLabel`, `ListRow`, `DeviceRow`, `IconButton`, `PillButton`, `ChoiceBar`, `PillSwitch`, `MaterialSlider`, `SubpageHeader`) rather than repeating their blocks.
- **No Google product names in the interface** (they are trademarks): *Nearby sharing*, not Quick Share; *Phone*, not Phone Hub. Code identifiers may keep the old names.
- **Phone (`PhoneHubView.qml`)**: Integrated with KDE Connect showing device battery/status, ChromeOS quick actions (**Localiser**, **Messages SMS**, **Ping**), and **Parcourir les fichiers**.
- **Notifications (`NotificationsView.qml` & Floating Toasts)**:
  - Floating ChromeOS toast positioned cleanly **above** the bottom Shelf via `LayerShell` for 5 seconds, then accessible via the reactive counter pill (`notifCount`).
  - Dynamic relative timestamps (`maintenant`, `1 m`, `16 m`), expandable cards (`^`/`v`), action buttons, and working **Tout effacer**.
  - **A click leads to the application** (toast and list): its default action if it has one, else its most recent window on any desktop, else the application is started. Notifications from background services are not clickable.
  - **Swiped sideways** (see *Touch and touchpad*), a card of the list or the toast goes away, and the notification is closed. The card opens with a `TapHandler`, not a `MouseArea`: an area would take the press for itself, while handlers of the same card share it, so a tap still opens and a sideways move swipes. Its buttons keep their own clicks.
- **Calendar (`CalendarView.qml`)**: week numbers (ISO 8601) left of the month; the weeks scroll smoothly, ten years on each side of today, with the wheel, a touchpad or a finger; the title follows the month of the second row, and the arrows slide to the previous or next month. It opens on the week of today. A thin line (`Theme.outline`) marks where each month begins: over its first seven days, and before its first day when that is not a Monday, so it steps between two weeks; it is drawn by the day cells and scrolls with them. Saved time zones show under it; an entry can carry its name (`Europe/Rome|Florence`).
  - Month grid with clickable day selection, event indicator dots under days with events, and a selected-day event card above the calendar (`PlasmaCalendar` + French holidays fallback).
  - Saved world timezones list with add/remove persistence (`QTimeZone`).

---

## 7. Quick Settings (`QuickSettingsView.qml`)
- **Dynamic Height**: Fits `mainCol.implicitHeight` dynamically with no excess bottom gap and no bottom truncation when optional rows (e.g. VPN) appear.
- **Battery & Power**: Live battery percentage + remaining/charging time (`XX % - H:MM avant charge complète`), plus **Power saver / Balanced / Performance**, read from Plasma (PowerDevil): a profile changed elsewhere shows, and a line says which application holds one, or why performance is reduced or refused.
- **Opens on its main page**, whatever subpage was left open.
- **Brightness**: the main slider moves **every screen** and keeps their differences; the *Écran* page has one slider per screen. Never below 5 %. Hidden when no screen can be adjusted.
- **Screens dimmed by the system** (as an idle one, by the power management): a line under the brightness, and under that screen on the *Display* page, with **Restore**. Read with `kscreen-doctor`, which has the only access to it.
- **Do not disturb**: for 1 h, 4 h, until tomorrow at 8:00, or without limit; silences toasts, which still go to the list; critical ones get through. Shared with Plasma's own setting. A **pill on the Shelf** recalls it and stops it with a click.
- **Microphone**: a button next to the volume turns it off and on.
- **Audio page**: output and input devices, then the volume of each application playing sound.
- **Volume**: the wheel over the time pill changes it by steps of 5 %, up to 100 %, with Plasma's indicator.
- **Screen-Lock Inhibition (*Garder allumé*)**: for 1, 2 or 4 hours, or without limit. A **cup on the Shelf** recalls it as long as it lasts, and stops it with a click. Inhibits `org.freedesktop.ScreenSaver` and `org.freedesktop.PowerManagement.Inhibit` and **persists across `plasmashell` restarts / `reinstall.sh`** (`~/.config/kromish-statusarea.conf`).
- **Subpages**:
  - **Wi-Fi**: Full available network list (signal, lock icon, connect on click via `nmcli`).
  - **Audio**: Selectable Output/Input devices with `✓` and integrated volume bars.
  - **Sans distractions (Focus)**: Timer with calculated end time (*« Jusqu'à HH:MM »*) and quick task chips.
  - **Nearby sharing**: *« Visible par tous (Pendant 10 min) »* toggle.
  - **VPN (Optional)**: Shown only when a VPN of NetworkManager (`nmcli`) or Cisco's own client is present.
    - **Cisco AnyConnect / Secure Client** (`/opt/cisco/{secureclient,anyconnect}`), whose tunnel runs outside NetworkManager, has its own row: the server last used (`~/.anyconnect`) and the state of its interface (`cscotun*` up in `/sys/class/net`), read every 3 s while the panel is open. Not `vpn state`: each run of Cisco's command-line client writes some twenty lines to the system journal. **Connect opens Cisco's own window** and closes the panel: Cisco asks for the password and any second factor, Kromish never handles credentials. **Disconnect** runs `vpn disconnect`, also while a connection is being set up. Its `cscotun0` interface is not listed a second time.
  - **Network tile**: single-line title (`Filaire + Wi-Fi` with the Wi-Fi name below when both are connected).
  - **Caster l'écran** (tile hidden when `avahi-browse` is not installed): mDNS discovery (`avahi-browse -t -r -p _googlecast._tcp`); selecting a device highlights it inline and offers **Ouvrir VLC** (avoiding broken Chromium).

---

## 8. Dictation (`org.kromish.dictation`, `dictation/`)
A daemon (`kromish-dictationd`, Python standard library only) captures the microphone, runs a speech engine and types the text; the widget talks to it over a socket. Tested in `tests/dictation`, with fake engines, microphone, keyboard and daemon: nothing there listens or types.
- **The microphone pill tells when to speak**: blue with an arc that turns while the engine loads (the first dictation, or one after a long pause), red once it listens. Every engine loads at the start, not at the first sentence, so red always means "heard".
- **Start and stop**: the microphone pill, or **Alt+Shift+D** (component *Kromish Dictation*, changeable in System Settings → Shortcuts). **Meta+D**, the key of the dictation on ChromeOS, works too where it is free. KDE gives it to *Peek at Desktop*: Kromish never takes a key from another action. The settings of the widget say who holds Meta+D and move it to the dictation with one button; the other action keeps its other keys.
- **Engines** are ranked in tiers by what the machine can run. Only an NVIDIA card raises the tier: no engine here uses another kind of GPU. An engine says it streams only if it does (`StreamingAsrEngine`); the others type at each pause.
  - The engine must understand the language: a French-only model is never the choice for English or *Auto*.
  - In automatic mode, an engine that will not start gives way to the next one that fits, and the view says so. Kyutai is not loaded without the video memory it needs (2.7 GB free).
  - Engines stay loaded between dictations, for a start without delay, and are stopped after 15 minutes without one (`KROMISH_DICTATION_IDLE_S`, 0 to keep them).
- **Writing through the input method** (`input-method/`, `kromish-input-method`): KWin runs it as its input method (`zwp_input_method_v1`). In a field that accepts it, the words still changing show **underlined** and are replaced at will; only the final sentence is written, punctuation and corrections included. Nothing is pasted, the clipboard and the keyboard layout play no part.
  - It does not take the keyboard: typing works as without it.
  - KWin runs one input method only. `install.sh` chooses Kromish's only when none is set (fcitx5, ibus, the virtual keyboard…), and lists it in System Settings → Virtual Keyboard, where it can be replaced or switched off. `uninstall.sh` removes it only if it is still the one set.
  - It tells the daemon, at each change of focus, whether the field takes text. Where it does not (an XWayland window, an application without text-input), the daemon pastes.
  - Tested in `tests/inputmethod`: KWin of the private session runs it, a fake daemon dictates into a Qt field.
- **Correcting each sentence** (`corrector.py`, *Correct mistakes*): a small language model reads each whole sentence before it is written and fixes what the engine misheard (homophones, agreement, hyphens, capitals, punctuation). It runs in llama.cpp's `llama-server`, built for **Vulkan**, so the same program uses NVIDIA, AMD and Intel cards alike, or the processor.
  - **Where it runs**: the speech engine comes first. When the engine uses the graphics card, the corrector goes to an integrated GPU if there is one, or stays on the card only if room is left; otherwise to the device with the most free memory; else the processor. The view names the device.
  - **It corrects, never rewrites**: an answer too far from the sentence heard (similarity under 0.8), on several lines, with a number changed, that loses a word of the vocabulary, or that answers a question is thrown away: the sentence is written as heard. Past 2.5 s, likewise. The model is shown worked examples, which small models follow far better than instructions.
  - **Measured** (RTX 3050 Ti, Iris Xe, i9-12900HK): about 0.3 s a sentence on the NVIDIA card, 1 s on the Intel one or the processor. It starts in 4 to 6 s, with one sentence to prepare the GPU (the first one otherwise took up to 10 s on NVIDIA).
  - **Ready early**: it starts with the daemon, when the view opens, and at the start of a dictation, and stops with the engines after the idle delay. Started before the engine, it leaves on the graphics card the room the engine will need.
  - **Held, not repaired**: a sentence said while it starts waits for it, shown underlined, for at most 8 s from its start; then it is written as heard. A sentence already written is never changed afterwards: the field may have changed meanwhile.
  - Only a sentence of its own is corrected: words already pasted from the drafts are not.
  - Through the input method, a sentence being corrected stays shown, underlined, before the words that follow.
  - Not installed, its switch says what it downloads (llama.cpp and Luth-2 2B, a model trained for French, about 1.3 GB) and turning it on downloads them; downloads are checked against their published checksums.
- **Typing** otherwise goes through the clipboard and a paste (`/dev/uinput` + `wl-copy`): on KWin no virtual keyboard can type text whatever the layout. One worker types, in order; the clipboard is given back when the dictation ends. Words typed from the drafts cannot be taken back: the final sentence only adds what follows them.
- **Never recording into the void**: a lost engine is reopened, then restarted, and hears the audio kept meanwhile; if it stays away the dictation stops and says why. At the stop, the engine is flushed so the last words are not lost.
- **Sentences** (engines that take whole ones) are cut at the pauses, with a level that follows the noise of the room, 300 ms kept before the voice, and never in the middle of a word when one grows too long.
- **Privacy**: what is dictated is not written to the log (only its length; `KROMISH_DICTATION_LOG_TEXT=1` to debug), and the logs are readable by the user alone. Downloads are checked against the published checksums.
- **The view** follows the quick settings: filled cards without frames, one large button (the same drawn microphone as on the Shelf, `MicGlyph.qml`), the language as three equal chips, plain words. No "tier", "daemon", "injection" or "JSON" on the main page.
  - One line under the title says where the dictation stands; the level of the voice shows only while listening.
  - *Type what I say* is a switch. *Engine* and *Vocabulary* stay folded and unfold in place; the engine part opens by itself when the engine is not installed. Engines are chosen by the graphics memory to use (*Auto*, *None*, 2, 6, 12 GB), not by tier numbers; the technical names of the microphone and typing tools are in one grey line there.
  - It shows what is heard, the words still changing in grey; with *Type what I say* off this is where the text is read and copied.
- Language, tier, engine and *Auto-type* are kept (`~/.config/kromish/dictation.json`).
