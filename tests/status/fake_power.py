#!/usr/bin/env python3
"""Fake power profiles of PowerDevil, on the session bus of the test.

Prints "SET <profile>" when a profile is chosen.
SIGUSR1: an application holds the power saver profile. SIGUSR2: performance is degraded by heat.
"""

import signal

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

SERVICE = "org.kde.Solid.PowerManagement"
PATH = "/org/kde/Solid/PowerManagement/Actions/PowerProfile"
IFACE = "org.kde.Solid.PowerManagement.Actions.PowerProfile"


class Profiles(dbus.service.Object):
    """The PowerProfile action of PowerDevil."""

    def __init__(self, bus):
        super().__init__(bus, PATH)
        self.current = "balanced"
        self.degraded = ""
        self.holds = dbus.Array([], signature="a{sv}")

    @dbus.service.method(IFACE, out_signature="as")
    def profileChoices(self):
        """Profiles offered."""
        return ["power-saver", "balanced", "performance"]

    @dbus.service.method(IFACE, out_signature="s")
    def currentProfile(self):
        """Profile in use."""
        return self.current

    @dbus.service.method(IFACE, out_signature="s")
    def configuredProfile(self):
        """Profile chosen by the user."""
        return self.current

    @dbus.service.method(IFACE, out_signature="s")
    def performanceDegradedReason(self):
        """Why performance is reduced."""
        return self.degraded

    @dbus.service.method(IFACE, out_signature="s")
    def performanceInhibitedReason(self):
        """Why performance is refused."""
        return ""

    @dbus.service.method(IFACE, out_signature="aa{sv}")
    def profileHolds(self):
        """Applications holding a profile."""
        return self.holds

    @dbus.service.method(IFACE, in_signature="s")
    def setProfile(self, profile):
        """Choose a profile."""
        print("SET", profile, flush=True)
        self.current = profile
        self.currentProfileChanged(profile)
        self.configuredProfileChanged(profile)

    @dbus.service.signal(IFACE, signature="s")
    def currentProfileChanged(self, profile):
        """The profile in use changed."""

    @dbus.service.signal(IFACE, signature="s")
    def configuredProfileChanged(self, profile):
        """The chosen profile changed."""

    @dbus.service.signal(IFACE, signature="s")
    def performanceDegradedReasonChanged(self, reason):
        """Performance is reduced, or no longer."""

    @dbus.service.signal(IFACE, signature="aa{sv}")
    def profileHoldsChanged(self, holds):
        """The holds changed."""

    def hold(self):
        """An application asks for the power saver profile."""
        self.current = "power-saver"
        self.holds = dbus.Array([{"ApplicationId": "org.kde.dolphin", "Reason": "Copying files", "Profile": "power-saver"}], signature="a{sv}")
        self.currentProfileChanged(self.current)
        self.profileHoldsChanged(self.holds)
        return True

    def heat(self):
        """Performance is reduced by heat."""
        self.holds = dbus.Array([], signature="a{sv}")
        self.current = "performance"
        self.degraded = "high-operating-temperature"
        self.profileHoldsChanged(self.holds)
        self.currentProfileChanged(self.current)
        self.performanceDegradedReasonChanged(self.degraded)
        return True


def main():
    """Serve until killed."""
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    _name = dbus.service.BusName(SERVICE, bus)
    profiles = Profiles(bus)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, profiles.hold)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR2, profiles.heat)
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
