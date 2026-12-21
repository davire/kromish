# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- Dictation: *Correct mistakes* has a small language model read each sentence before it is written, to fix what was misheard (« si jointe » becomes « ci-jointe »). It runs on NVIDIA, AMD or Intel graphics, or on the processor, leaving the graphics card to the speech engine; a correction that rewrites the sentence is thrown away.
- Dictation: an input method of Kromish writes the dictation into the text field, the words still changing underlined until the sentence is final, then written once, corrected and punctuated, without the clipboard. It is installed only where no other input method is set; elsewhere, and in applications that do not support it, the dictation pastes as before.
- Hardware-adaptive EN/FR dictation widget (`org.kromish.dictation`) backed by a local Unix-socket daemon (`kromish-dictationd`) with PipeWire capture, `wtype` injection, user-editable Frenglish tech glossary, and Tiers 0–3 auto-selection (`wtype` listed as a required runtime dependency for future `.deb` packaging).
- Dictation: a centered, click-through microphone overlay shows when to speak (pastel blue with rotating arcs while getting ready, pastel green while listening, pastel red briefly on error), with settings to turn it off or show it on all monitors.
- Activities: the shelf pill can now also show the virtual desktops (1–3 row dot/grid indicator, plus optional desktop name and number), separated from the activity by a subtle vertical divider.
- Dictation: an arc turns around the microphone while the engine loads, so you know when to speak; Parakeet now loads at the start instead of at the first sentence.
- Dictation: the view is redrawn in the manner of the quick settings, with plain words; the engine and the vocabulary stay folded; the start button shows a microphone instead of a square.
- Dictation: **Meta+D**, as on ChromeOS, starts and stops it where the key is free; where KDE's *Peek at Desktop* holds it, the settings of the widget offer to move it.
- Dictation: **Alt+Shift+D** starts and stops it; the view shows what is heard, the words still changing in grey; language, tier, engine and auto-type are kept across restarts.
- Dictation: the engine is chosen for the language (a French-only model no longer answers to English), an engine that will not start gives way to the next, sentences are no longer cut in a word nor lose their first sound, and engines left unused for 15 minutes free their memory.
- Dictation: what is dictated is no longer written to the log, logs are private, and downloads are checked against their published checksums; the sherpa-onnx programs are fetched for ARM and RISC-V machines too.
- Dictation: words are typed one paste at a time and in order (two could cross, be doubled or lost), the end of the sentence is no longer cut when the dictation stops, and a speech engine that dies or hangs is restarted without losing the audio spoken meanwhile; if it does not come back, the dictation stops and says so. The clipboard is given back when the dictation ends.
- A notification of the list goes away when swiped sideways, with a finger or the pointer.
- Touch: a finger held on a task, an application of the launcher or a tray icon opens its menu; swiped up from the shelf, it opens the launcher or the view of a pill; swiped from the left edge of a page of the quick settings, it goes back.
- Toasts and entries of the clipboard go away when swiped sideways too, and two fingers on a touchpad swipe like a finger.
- In tablet mode, small buttons grow to the size of a finger.
- A thin line in the calendar marks where each month begins.
- The VPN page of the quick settings lists Cisco AnyConnect (or Secure Client) with its server and state: Connect opens Cisco's window, which asks for the password, and Disconnect stops the tunnel.
- The calendar shows the number of each week (ISO 8601).
- The calendar scrolls smoothly from week to week with the wheel, a touchpad or a finger, its title following the month shown; a saved time zone can carry the name of a city (Europe/Rome|Florence).
- A setting of the task bar hides the number of the virtual desktop under the icons.
- Settings: pills shown, battery percentage and volume step for the status area; recent files and columns for the launcher; windows of every activity and the action of Meta and a number for the task bar.
- Shortcuts for the quick settings (Alt+Shift+S), the notifications (Alt+Shift+N), the calendar (Alt+Shift+C), the emoji and character search (Meta+Shift+Space) and do not disturb, all changeable in System Settings.
- Do not disturb for 1 hour, 4 hours or until tomorrow morning, and its end in the tooltip of its pill.
- Volume of each application, and a button to turn the microphone off.
- A screen dimmed by the system, as an idle one, is pointed out with a button to restore it.
- Hibernation in the power menu, where the computer allows it.
- A Kromish Dark global theme, and a Kromish splash screen when the session starts.

### Changed
- Phone: recent photos, screenshots and downloads are cached on disk with their thumbnails and known folders, so the strip shows immediately while refreshing or offline (stale-while-revalidate).
- Task bar: context menu, window switcher, and Information popup now float cleanly above the shelf with rounded corners and a subtle border; the context menu includes the app header, a divider, and a red hover state on Close, and the Information popup shows a live CPU sparkline, memory card, desktop pill badges, and all process metadata without clipping.
- Activities: default shortcuts are now **Meta+A** and **Meta+Q** (releasing them from Plasma's built-in activity actions so `Alt+A` and `Alt+Q` stay free for other apps), with sequential shortcut registration to avoid startup races.
- The refresh button of the phone's recent files turns while they are read.
- Power profiles come from Plasma: they follow changes made elsewhere, and say which application holds one or why performance is reduced. The panel no longer waits for `powerprofilesctl` when it starts.
- The Wi-Fi list comes from Plasma's network module: a new secured network asks for its password in place, and each network shows whether it is connecting, saved or out of range.

### Fixed
- `install.sh --apply` keeps what the replaced panel held: the settings of the Kromish widgets when it was already a Kromish shelf, or the time zones of Plasma's clock and the applications pinned to its task manager. The new shelf used to lose them.
- A few texts of the quick settings were in French whatever the language; the switch "Visible to everyone" sits at the end of its row again.
- The dark theme switch goes back to the light theme: it now uses KDE's own switch, between Kromish Light and Kromish Dark.
- The activity switcher closes when the shelf is clicked, like the other popups.

### Removed
- Task bar: *Highlight in red* and the red outline of the shelf for chosen apps. The outline was far from where one types, and it could crash Plasma after the computer woke up; a terminal profile marks a production terminal better.

## [0.1.0] - 2026-12-18

First public version.

### Added
- Light and dark Plasma themes, colour schemes and a rounded icon pack, with an accent colour taken
  from the wallpaper.
- A floating shelf with a launcher, an activity switcher, a taskbar and a status area.
- Launcher: KRunner search, recent files, application grid, pinning to the shelf.
- Taskbar: pinned apps per activity, window list, attention rings, a red outline for chosen apps,
  shortcuts `Meta+1`…`Meta+9` (and the number row of French keyboards).
- Status area: quick settings (network, Bluetooth, sound, brightness per screen, do not disturb,
  keep awake, power profiles), calendar with world clocks, notifications, clipboard history with
  search, files, phone through KDE Connect, and tray icons in grey or in colour.
- `rescue.sh` to put the standard KDE panel back, and a check at login after a Plasma update.
- `uninstall.sh`.
- Tests that drive a real Plasma in isolated sessions.
- French translation.

[Unreleased]: https://github.com/davire/kromish/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/davire/kromish/releases/tag/v0.1.0
