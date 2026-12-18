#!/usr/bin/env python3
"""Carry the settings of Plasma's own widgets over to Kromish when it replaces them.

Reads a copy of plasma-org.kde.plasma.desktop-appletsrc made before the layout was replaced, and
prints a Plasma script that gives the Kromish widgets what the old ones held:
- the time zones of the digital clock go to the calendar of the status area;
- the applications pinned to the task manager go to the Kromish task bar, with their activities.
Prints nothing when there is nothing to carry over.

Usage: carry-over.py APPLETSRC   then   qdbus6 org.kde.plasmashell /PlasmaShell evaluateScript "$(…)"
"""

import json
import re
import sys

CLOCKS = {"org.kde.plasma.digitalclock"}
TASK_MANAGERS = {"org.kde.plasma.icontasks", "org.kde.plasma.taskmanager"}


def unescape(value):
    """Undo KConfig's escapes of a value."""
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t", "s": " ", "\\": "\\"}.get(m.group(1), m.group(1)), value)


def read_groups(path):
    """Return {group name: {key: value}} of a KConfig file."""
    groups, current = {}, None
    with open(path, encoding="utf-8") as config:
        for line in config:
            line = line.rstrip("\n")
            if line.startswith("["):
                current = groups.setdefault(line, {})
            elif current is not None and "=" in line:
                key, value = line.split("=", 1)
                current[key] = value
    return groups


def settings_of(groups, plugins, group, key):
    """The values of a key in a group of settings of every applet of the given plugins, in order."""
    found = []
    for name, keys in groups.items():
        if keys.get("plugin") in plugins and re.fullmatch(r"\[Containments\]\[\d+\]\[Applets\]\[\d+\]", name):
            value = groups.get(name + f"[Configuration][{group}]", {}).get(key)
            if value:
                found.append(value)
    return found


def main():
    """Print the script, or nothing."""
    groups = read_groups(sys.argv[1])
    zones = []
    for value in settings_of(groups, CLOCKS, "Appearance", "selectedTimeZones"):
        zones += [zone for zone in value.split(",") if zone and zone != "Local" and zone not in zones]
    launchers = []
    for value in settings_of(groups, TASK_MANAGERS, "General", "launchers"):
        launchers += [unescape(item) for item in value.split(",") if item and unescape(item) not in launchers]

    lines = []
    if zones:
        lines.append(f"carry('org.kromish.statusarea', 'timeZones', {json.dumps(zones)})")
    if launchers:
        lines.append(f"carry('org.kromish.tasks', 'launchers', {json.dumps(launchers)})")
    if lines:
        print("function carry(plugin, key, value) {\n"
              "    panels().forEach(p => p.widgets(plugin).forEach(w => {\n"
              "        w.currentConfigGroup = ['General']\n"
              "        if (String(w.readConfig(key, '')) === '') w.writeConfig(key, value)\n"
              "    }))\n"
              "}\n" + "\n".join(lines))


if __name__ == "__main__":
    main()
