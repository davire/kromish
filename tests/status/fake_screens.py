#!/usr/bin/env python3
"""Fake brightness service with two screens. Prints "name value" at each change asked for."""

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

SERVICE = "org.kde.ScreenBrightness"
PATH = "/org/kde/ScreenBrightness"
DISPLAY = "org.kde.ScreenBrightness.Display"
PROPERTIES = "org.freedesktop.DBus.Properties"


class Screen(dbus.service.Object):
    """One screen."""

    def __init__(self, bus, name, label, internal, brightness, highest):
        super().__init__(bus, f"{PATH}/{name}")
        self.name = name
        self.values = {"Label": label, "IsInternal": internal}
        self.values |= {"Brightness": dbus.Int32(brightness), "MaxBrightness": dbus.Int32(highest)}

    @dbus.service.method(PROPERTIES, in_signature="s", out_signature="a{sv}")
    def GetAll(self, _interface):
        """Current state."""
        return self.values

    @dbus.service.method(DISPLAY, in_signature="ius")
    def SetBrightnessWithContext(self, brightness, _flags, _context):
        """Change it."""
        self.values["Brightness"] = dbus.Int32(brightness)
        print(self.name, round(100 * brightness / self.values["MaxBrightness"]), flush=True)


class Control(dbus.service.Object):
    """List of the screens."""

    @dbus.service.method(PROPERTIES, in_signature="ss", out_signature="v")
    def Get(self, _interface, _name):
        """The only property read is the list of names."""
        return dbus.Array(["inside", "outside"], signature="s")


def main():
    """Serve until killed."""
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    _name = dbus.service.BusName(SERVICE, bus)
    _objects = [Control(bus, PATH), Screen(bus, "inside", "Built-in Screen", True, 8000, 10000), Screen(bus, "outside", "Dell U2720Q", False, 40, 100)]
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
