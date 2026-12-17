#!/usr/bin/env python3
"""Send a notification and report what happens to it.

Usage: notify.py DESKTOP_ENTRY [default]   With "default", the notification has a default action.
Prints "invoked NAME" or "closed" as they happen, for five seconds.
"""

import sys

import dbus
import dbus.mainloop.glib
from gi.repository import GLib

NAME = "org.freedesktop.Notifications"


def main():
    """Send it and listen."""
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    bus.add_signal_receiver(lambda _id, name: print("invoked", name, flush=True), "ActionInvoked", NAME)
    bus.add_signal_receiver(lambda _id, _reason: print("closed", flush=True), "NotificationClosed", NAME)
    actions = ["default", "Ouvrir"] if "default" in sys.argv[2:] else []
    service = dbus.Interface(bus.get_object(NAME, "/org/freedesktop/Notifications"), NAME)
    hints = {"desktop-entry": sys.argv[1]}
    service.Notify("Test", 0, "", f"Message de {sys.argv[1]}", "Corps", dbus.Array(actions, "s"), hints, 4000)
    loop = GLib.MainLoop()
    GLib.timeout_add_seconds(5, loop.quit)
    loop.run()


if __name__ == "__main__":
    main()
