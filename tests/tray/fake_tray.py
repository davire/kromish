#!/usr/bin/env python3
"""Tray registry with two applications, under public names like most real ones.

SIGUSR1: both icons turn red, and the second application asks for attention. SIGUSR2: back to green.
"""

import signal

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

WATCHER = "org.kde.StatusNotifierWatcher"
ITEM = "org.kde.StatusNotifierItem"
PROPERTIES = "org.freedesktop.DBus.Properties"
SIZE = 32


def disc(red, green, blue):
    """A white mark on a coloured disc, in the ARGB format of tray icons."""
    data = bytearray()
    for y in range(SIZE):
        for x in range(SIZE):
            distance = (x - 15.5) ** 2 + (y - 15.5) ** 2
            if distance > 15**2:
                data += bytes(4)
            elif abs(x - 15.5) < 2 and abs(y - 15.5) < 8:
                data += bytes((255, 255, 255, 255))
            else:
                data += bytes((255, red, green, blue))
    return dbus.Array([dbus.Struct((SIZE, SIZE, dbus.ByteArray(bytes(data))))], signature="(iiay)")


GREEN, RED = disc(20, 170, 60), disc(225, 30, 30)


class Item(dbus.service.Object):
    """One tray icon."""

    def __init__(self, bus, name, title, can_alert):
        self.name = dbus.service.BusName(name, bus)
        super().__init__(bus, f"/{title}")
        self.address = f"{name}/{title}"
        self.title, self.can_alert, self.red = title, can_alert, False

    @dbus.service.method(PROPERTIES, in_signature="s", out_signature="a{sv}")
    def GetAll(self, _interface):
        """Current state."""
        status = "NeedsAttention" if self.red and self.can_alert else "Active"
        return {"Id": self.title, "Title": self.title, "Status": status, "IconPixmap": RED if self.red else GREEN}

    @dbus.service.signal(ITEM)
    def NewIcon(self):
        """The icon has changed."""

    @dbus.service.signal(ITEM, signature="s")
    def NewStatus(self, status):
        """The status has changed."""

    def turn(self, red):
        """Change state, and say so."""
        self.red = red
        self.NewIcon()
        self.NewStatus("NeedsAttention" if red and self.can_alert else "Active")


class Watcher(dbus.service.Object):
    """Registry of the tray items."""

    def __init__(self, bus, items):
        super().__init__(dbus.service.BusName(WATCHER, bus), "/StatusNotifierWatcher")
        self.items = items

    @dbus.service.method(
        dbus.INTROSPECTABLE_IFACE, out_signature="s", path_keyword="object_path", connection_keyword="connection"
    )
    def Introspect(self, object_path, connection):
        """Declare the property, which dbus-python cannot do by itself and Qt requires."""
        interface = f'<interface name="{WATCHER}">'
        declared = f'{interface}<property name="RegisteredStatusNotifierItems" type="as" access="read"/>'
        return super().Introspect(object_path, connection).replace(interface, declared)

    @dbus.service.method(WATCHER, in_signature="s")
    def RegisterStatusNotifierHost(self, _service):
        """Accept any host."""

    @dbus.service.method(PROPERTIES, in_signature="ss", out_signature="v")
    def Get(self, _interface, _name):
        """The only property read is the list of items."""
        return dbus.Array([item.address for item in self.items], signature="s")


def main():
    """Serve until killed."""
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    items = [
        Item(bus, "org.kde.StatusNotifierItem-4242-1", "tableau", False),
        Item(bus, "org.kde.StatusNotifierItem-4243-1", "alarme", True),
    ]
    watcher = Watcher(bus, items)
    for number, red in ((signal.SIGUSR1, True), (signal.SIGUSR2, False)):
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, number, lambda red: [i.turn(red) for i in watcher.items] or True, red)
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
