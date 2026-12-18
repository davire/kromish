# Contributing to Kromish

Thank you for your interest! Bug reports, ideas, translations and code are all welcome.

## Reporting a bug

Open an [issue](https://github.com/davire/kromish/issues/new/choose) and give your Plasma, Qt and
distribution versions: Kromish uses private parts of Plasma, so most problems depend on them.
The output of `./tests/run.sh` helps a lot.

If the shelf no longer works, `./rescue.sh` puts the standard KDE panel back while you wait for a fix.

## Building and testing

Install the prerequisites listed in the [README](README.md#prerequisites), then:

```bash
./tests/run.sh             # every test, in isolated sessions: your desktop is never touched
./tests/run.sh lint plugin # only some of them; ./tests/run.sh with a wrong name lists them
./tests/run.sh -j 1        # one at a time, when the machine is short of processors
./reinstall.sh             # install your changes on your desktop and restart Plasma
```

The tests drive a real Plasma in a virtual KWin, with real key presses, clicks, drags and touches
(`tests/lib/fakeinput.py`). They need
`kwin_wayland`, `spectacle`, `wl-clipboard`, `python3-dbus`, `python3-gi` and `python3-pil`.
Each test has its own session, so up to four run at once. Rather than wait a fixed time, a test
can wait until the screen stops changing with `settle` (`tests/lib/shell.sh`): it stays right on a busy
machine. Screenshots and logs of each test are kept in `tests/.out/`.

A pull request should come with a test in `tests/` whenever the change can be tested, and
`./tests/run.sh` must pass.

## What we care about

- **Nothing fake**: a control does what it says, or it is not shown.
- **Degrade gracefully** when a tool, a service or a device is missing.
- **Never block the shell**: no slow or synchronous call in the interface thread.
- **Light and dark themes**: colours come from `Theme` in the plugin, never written in a view.
- **Text from outside** (clipboard, network names, window titles, files) is shown as plain text.
- **Plasma's own APIs** rather than parsing the output of commands.
- **No Google product name in the interface**: they are trademarks.

[DESIGN.md](DESIGN.md) records the choices already made: please discuss a change to one of them in an
issue first.

## Code

- The interface is in English, every visible text goes through `i18n()`.
- Code and comments are in English.
- One logical change per commit, with a message that says what changes and why.

## Translations

Templates are in `po/*.pot`, one per widget, and translations in `po/<language>/`.

```bash
scripts/extract-messages.sh          # update the templates and the translations after a code change
scripts/extract-messages.sh --check  # what the tests run: templates up to date, translations complete
```

To add a language, copy each template to `po/<language>/<name>.po` and translate it, for example
with Lokalize or Poedit.

## License

By contributing, you agree that your contribution is licensed under the
[GNU General Public License v3.0 or later](LICENSE), like the rest of Kromish.
