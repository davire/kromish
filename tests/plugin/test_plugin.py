#!/usr/bin/env python3
"""Test the C++ plugin against fake desktop services, on the private bus of the test session."""

import calendar
import datetime
import os
import pathlib
import shutil
import subprocess
import sys

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib
from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
QML = "/usr/lib/qt6/bin/qml"
WATCHER = "org.kde.StatusNotifierWatcher"
ITEM = "org.kde.StatusNotifierItem"
PROPERTIES = "org.freedesktop.DBus.Properties"


def check(ok, label, detail=""):
    """Print one result."""
    print(("PASS " if ok else "FAIL ") + label + ("" if ok else f" ({detail})"), flush=True)


def run_probe(path):
    """Run a QML file while serving D-Bus, and return the words of each line it logs."""
    pid, _, _, stderr = GLib.spawn_async(
        [QML, str(path)],
        flags=GLib.SpawnFlags.DO_NOT_REAP_CHILD,
        standard_error=True,
    )
    loop = GLib.MainLoop()
    chunks = []

    def on_output(channel, _condition):
        data = os.read(channel, 65536)
        chunks.append(data)
        return bool(data)

    GLib.io_add_watch(stderr, GLib.IO_IN | GLib.IO_HUP, on_output)
    GLib.child_watch_add(pid, lambda *_: loop.quit())
    timeout = GLib.timeout_add_seconds(15, loop.quit)
    loop.run()
    GLib.source_remove(timeout)
    text = b"".join(chunks).decode()
    print(text, file=sys.stderr)
    return [line[5:].split(" ") for line in text.splitlines() if line.startswith("qml: ")]


class Inhibitions(dbus.service.Object):
    """Counts the inhibitions held, for one of the two services used."""

    def __init__(self, bus, interface, path):
        super().__init__(dbus.service.BusName(interface, bus), path)
        self.held, self.last, self.most = set(), 0, 0

    def hold(self):
        """Give a cookie."""
        self.last += 1
        self.held.add(self.last)
        self.most = max(self.most, len(self.held))
        return dbus.UInt32(self.last)

    @dbus.service.method("org.freedesktop.ScreenSaver", in_signature="ss", out_signature="u")
    def Inhibit(self, _application, _reason):
        """Screen saver inhibition."""
        return self.hold()

    @dbus.service.method("org.freedesktop.ScreenSaver", in_signature="u")
    def UnInhibit(self, cookie):
        """End of a screen saver inhibition."""
        self.held.discard(int(cookie))


class Watcher(dbus.service.Object):
    """Registry of the tray items."""

    def __init__(self, bus):
        super().__init__(dbus.service.BusName(WATCHER, bus), "/StatusNotifierWatcher")
        self.items = []

    @dbus.service.method(
        dbus.INTROSPECTABLE_IFACE, out_signature="s", path_keyword="object_path", connection_keyword="connection"
    )
    def Introspect(self, object_path, connection):
        """Declare the property, which dbus-python cannot do by itself and Qt requires."""
        xml = super().Introspect(object_path, connection)
        interface = f'<interface name="{WATCHER}">'
        declared = f'{interface}<property name="RegisteredStatusNotifierItems" type="as" access="read"/>'
        return xml.replace(interface, declared)

    @dbus.service.method(WATCHER, in_signature="s")
    def RegisterStatusNotifierHost(self, _service):
        """Accept any host."""

    @dbus.service.signal(WATCHER, signature="s")
    def StatusNotifierItemUnregistered(self, item):
        """An application has quit."""

    @dbus.service.method(PROPERTIES, in_signature="ss", out_signature="v")
    def Get(self, _interface, _name):
        """The only property read is the list of items."""
        return dbus.Array(self.items, signature="s")


class TrayItem(dbus.service.Object):
    """Tray icon that can be slow to answer."""

    def __init__(self, bus, path, delay=0):
        super().__init__(bus, path)
        self.title, self.delay, self.reads = path.strip("/"), delay, 0

    @dbus.service.method(PROPERTIES, in_signature="s", out_signature="a{sv}", async_callbacks=("reply", "_error"))
    def GetAll(self, _interface, reply, _error):
        """Answer after the delay."""
        self.reads += 1
        values = {"Id": self.title, "Title": self.title, "Status": "Active"}
        GLib.timeout_add(self.delay, lambda: reply(values))

    @dbus.service.signal(ITEM)
    def NewIcon(self):
        """The icon has changed."""


def test_lock(bus):
    """Only one inhibition may be held, and any widget can release it."""
    config = pathlib.Path(os.environ["XDG_CONFIG_HOME"], "kromish-statusarea.conf")
    config.write_text("[General]\nScreenLockInhibited=true\n", encoding="utf-8")
    service = Inhibitions(bus, "org.freedesktop.ScreenSaver", "/ScreenSaver")
    seen = {}
    original = service.held

    class Recorder(set):
        """Remembers how many inhibitions are held at each change."""

        history = []

        def add(self, item):
            super().add(item)
            self.history.append(len(self))

        def discard(self, item):
            super().discard(item)
            self.history.append(len(self))

    service.held = Recorder(original)
    for words in run_probe(HERE / "probe_lock.qml"):
        seen[words[1]] = words[2:]
    check(service.most == 1, "several widgets hold a single screen lock inhibition", f"{service.most} held")
    check(Recorder.history[:2] == [1, 0], "turning it off from one widget lets the screen lock", Recorder.history)
    check(seen.get("start") == ["true"] * 3 and seen.get("off") == ["false"] * 3 and seen.get("on") == ["true"] * 3,
          "every widget shows the same state", seen)  # fmt: skip
    check(not service.held, "nothing is held once the shell has quit", service.held)

    def lines_with_end(seconds):
        end = datetime.datetime.now() + datetime.timedelta(seconds=seconds)
        text = f"[General]\nScreenLockInhibited=true\nScreenLockInhibitedUntil={end:%Y-%m-%dT%H:%M:%S}\n"
        config.write_text(text, encoding="utf-8")
        return [" ".join(words) for words in run_probe(HERE / "probe_until.qml")]

    late, soon = lines_with_end(-60), lines_with_end(3)
    check(late == ["START false"], "an end time passed while the computer was off is respected", late)
    check(soon == ["START true", "ENDED"], "the inhibition stops by itself at its end", soon)
    config.unlink()


def test_tray(bus):
    """A closed application must not come back, and a signal must not reload every item."""
    watcher = Watcher(bus)
    steady, other = TrayItem(bus, "/Steady"), TrayItem(bus, "/Other")
    # Most applications register under a public name, yet their signals carry the unique name of the sender
    public = dbus.service.BusName("org.kde.StatusNotifierItem-4242-1", bus)
    named = TrayItem(bus, "/Named")
    closing = TrayItem(bus, "/Closing", delay=900)
    name = bus.get_unique_name()
    watcher.items = [f"{name}/Steady", f"{name}/Other", f"{name}/Closing", f"{public.get_name()}/Named"]

    def close_when_read():
        if not closing.reads:
            return True
        GLib.timeout_add(300, lambda: watcher.StatusNotifierItemUnregistered(f"{name}/Closing"))
        GLib.timeout_add(1500, steady.NewIcon)
        GLib.timeout_add(1500, named.NewIcon)
        return False

    GLib.timeout_add(30, close_when_read)
    lines = run_probe(HERE / "probe_tray.qml")
    titles = next((words[1] for words in lines if words[0] == "TITLES"), None)
    check(titles == "Named,Other,Steady", "an application closed while loading leaves no ghost icon", titles)
    check((steady.reads, other.reads) == (2, 1), "an icon change reloads that icon only", (steady.reads, other.reads))
    check(named.reads == 2, "so does the icon of an application with a public name", f"read {named.reads} time(s)")


def test_calendar():
    """Every day of every month must be shown, in full weeks starting on Monday."""
    folder = pathlib.Path(os.environ["KROMISH_SESSION"], "calendar")
    folder.mkdir()
    ui = pathlib.Path(os.environ["KROMISH_REPO"], "plasma/plasmoids/org.kromish.statusarea/contents/ui")
    shutil.copy(ui / "calendar.js", folder)
    shutil.copy(HERE / "probe_calendar.qml", folder)
    lines = run_probe(folder / "probe_calendar.qml")
    months = [words[1:] for words in lines if words[0] == "MONTH"]
    weeks = {words[1]: int(words[2]) for words in lines if words[0] == "WEEK"}
    wrong_weeks = [day for day, week in weeks.items() if datetime.date(*map(int, day.split("-"))).isocalendar()[1] != week]
    check(len(weeks) > 3600 and not wrong_weeks, "the week numbers follow ISO 8601 over ten years", wrong_weeks[:5] or len(weeks))
    wrong = []
    for name, weeks, days, weekday, _today in months:
        year, month = map(int, name.split("-"))
        expected = (len(calendar.monthcalendar(year, month)), calendar.monthrange(year, month)[1], 1)
        if (int(weeks), int(days), int(weekday)) != expected:
            wrong.append(name)
    check(len(months) == 120 and not wrong, "the calendar shows every day of 120 months", wrong or len(months))
    today = [name for name, *_, count in months if count == "1"]
    check("2027-8" in today, "the last day of a six-week month can be today", today)


def test_theme():
    """Every text colour must be readable on its backgrounds (WCAG AA), in both themes."""
    ratios = [words[1:] for words in run_probe(HERE / "probe_theme.qml") if words[0] == "CONTRAST"]
    poor = [" ".join(words) for words in ratios if float(words[3]) < 4.5]
    check(len(ratios) > 40 and not poor, "texts are readable in the light and dark themes", poor or len(ratios))


def test_task_icon():
    """Generic fallback icons (such as xorg for XWayland) resolve to the running process's .desktop Icon."""
    session = pathlib.Path(os.environ["KROMISH_SESSION"])
    bindir = session / "bin"
    bindir.mkdir(exist_ok=True)
    link = bindir / "kromish-fake-app"
    link.symlink_to(shutil.which("sleep"))

    apps = pathlib.Path(os.environ["XDG_DATA_HOME"]) / "applications"
    apps.mkdir(parents=True, exist_ok=True)
    desktop = apps / "kromish-fake-app.desktop"
    desktop.write_text(
        "[Desktop Entry]\nType=Application\nName=Fake\nExec=kromish-fake-app %U\nIcon=proton-mail\n"
    )

    proc = subprocess.Popen([str(link), "30"])
    try:
        old_path = os.environ["PATH"]
        os.environ["PATH"] = f"{bindir}:{old_path}"
        pid, _, _, stderr = GLib.spawn_async(
            [QML, str(HERE / "probe_task_icon.qml"), "--", str(proc.pid)],
            flags=GLib.SpawnFlags.DO_NOT_REAP_CHILD,
            standard_error=True,
        )
        loop = GLib.MainLoop()
        chunks = []
        GLib.io_add_watch(stderr, GLib.IO_IN | GLib.IO_HUP, lambda ch, _: (chunks.append(os.read(ch, 65536)), bool(chunks[-1]))[1])
        GLib.child_watch_add(pid, lambda *_: loop.quit())
        timeout = GLib.timeout_add_seconds(15, loop.quit)
        loop.run()
        GLib.source_remove(timeout)
        os.environ["PATH"] = old_path
        lines = [line[5:].split(" ") for line in b"".join(chunks).decode().splitlines() if line.startswith("qml: ")]
        got = {words[0]: " ".join(words[1:]) for words in lines}
        check(got.get("FALLBACK") == "proton-mail", "a generic xorg icon resolves via the process desktop file", got)
        check(got.get("REAL") == "firefox", "a real icon is kept as-is", got)
        check(got.get("EMPTY") == "application-x-executable", "an empty icon with no process falls back to executable", got)
    finally:
        proc.terminate()
        proc.wait()
        desktop.unlink(missing_ok=True)


def test_thumbnail():
    """A thumbnail in a list loads, though QML completes the list before the registrar."""
    picture = pathlib.Path(os.environ["KROMISH_SESSION"], "picture.png")
    Image.new("RGB", (32, 24), (40, 120, 200)).save(picture)
    pid, _, _, stderr = GLib.spawn_async(
        [QML, str(HERE / "probe_thumbnail.qml"), "--", picture.as_uri()],
        flags=GLib.SpawnFlags.DO_NOT_REAP_CHILD,
        standard_error=True,
    )
    loop, chunks = GLib.MainLoop(), []
    GLib.io_add_watch(stderr, GLib.IO_IN | GLib.IO_HUP, lambda ch, _: (chunks.append(os.read(ch, 65536)), bool(chunks[-1]))[1])
    GLib.child_watch_add(pid, lambda *_: loop.quit())
    timeout = GLib.timeout_add_seconds(15, loop.quit)
    loop.run()
    GLib.source_remove(timeout)
    text = b"".join(chunks).decode()
    result = next((line.split()[-1] for line in text.splitlines() if "THUMB" in line), None)
    check(result == "ready" and "Invalid image provider" not in text, "a thumbnail in a list loads", result)
    kinds = next((line.split()[-3:] for line in text.splitlines() if "KINDS" in line), None)
    check(kinds == ["true", "false", "false"], "thumbnails are asked only for files that can have one", kinds)


class FakePhoneStorage(dbus.service.Object):
    """The storage of a phone as KDE Connect shares it: already mounted on a local folder."""

    INTERFACE = "org.kde.kdeconnect.device.sftp"

    def __init__(self, bus, device, folder):
        self.name = dbus.service.BusName("org.kde.kdeconnect", bus)
        super().__init__(self.name, f"/modules/kdeconnect/devices/{device}/sftp")
        self.folder = folder

    @dbus.service.method(INTERFACE, out_signature="b")
    def isMounted(self):
        return True

    @dbus.service.method(INTERFACE, out_signature="s")
    def mountPoint(self):
        return str(self.folder)

    @dbus.service.method(INTERFACE, out_signature="a{sv}")
    def getDirectories(self):
        return dbus.Dictionary({}, signature="sv")


def run_phone_probe(device):
    """Run the phone probe for a device, and return its steps."""
    pid, _, _, stderr = GLib.spawn_async(
        [QML, str(HERE / "probe_phone.qml"), "--", device],
        flags=GLib.SpawnFlags.DO_NOT_REAP_CHILD,
        standard_error=True,
    )
    loop, chunks = GLib.MainLoop(), []
    GLib.io_add_watch(stderr, GLib.IO_IN | GLib.IO_HUP, lambda ch, _: (chunks.append(os.read(ch, 65536)), bool(chunks[-1]))[1])
    GLib.child_watch_add(pid, lambda *_: loop.quit())
    timeout = GLib.timeout_add_seconds(15, loop.quit)
    loop.run()
    GLib.source_remove(timeout)
    text = b"".join(chunks).decode()
    print(text, file=sys.stderr)
    return [line.split("STEP ")[1].split() for line in text.splitlines() if "STEP " in line]


def test_phone(bus):
    """The refresh of the phone's recent files says when it is under way, and when it ends."""
    # Served first: a call to a missing KDE Connect would start the real one in the test session
    folder = pathlib.Path(os.environ["KROMISH_SESSION"], "phone")
    (folder / "DCIM" / "Camera").mkdir(parents=True)
    Image.new("RGB", (32, 24), (200, 120, 40)).save(folder / "DCIM" / "Camera" / "photo.jpg")
    storage = FakePhoneStorage(bus, "phone1", folder)

    steps = run_phone_probe("nophone")
    check(steps[:1] == [["idle", "true", "0"]] and steps[-1:] == [["unavailable", "false", "0"]],
          "a refresh is under way until the phone is found unreachable", steps)
    steps = run_phone_probe("phone1")
    check(steps[:1] == [["idle", "true", "0"]] and steps[-1:] == [["ready", "false", "1"]],
          "and until its recent files are read", steps)
    storage.remove_from_connection()
    del storage.name


def main():
    """Run every test."""
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    test_lock(bus)
    test_tray(bus)
    test_calendar()
    test_theme()
    test_thumbnail()
    test_phone(bus)
    test_task_icon()
    print("DONE", flush=True)


if __name__ == "__main__":
    main()
