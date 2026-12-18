#!/usr/bin/env python3
"""Carry the settings of the widgets of a panel over to Kromish when it replaces that panel.

Reads a copy of plasma-org.kde.plasma.desktop-appletsrc made before the layout was replaced, and
prints a Plasma script that gives the new Kromish widgets what the old widgets held:
- the settings of the Kromish widgets themselves, when the panel was already a Kromish shelf;
- the time zones of Plasma's digital clock go to the calendar of the status area;
- the applications pinned to Plasma's task manager go to the Kromish task bar, with their activities.
Plasma's settings only fill what Kromish left empty. Prints nothing when there is nothing to carry.

Usage: carry-over.py APPLETSRC   then   qdbus6 org.kde.plasmashell /PlasmaShell evaluateScript "$(…)"
"""

import json
import pathlib
import re
import sys
import xml.etree.ElementTree as ElementTree

PLASMOIDS = pathlib.Path(__file__).resolve().parent.parent / "plasma" / "plasmoids"
CLOCKS = {"org.kde.plasma.digitalclock"}
TASK_MANAGERS = {"org.kde.plasma.icontasks", "org.kde.plasma.taskmanager"}
APPLET = re.compile(r"\[Containments\]\[\d+\]\[Applets\]\[\d+\]")


def unescape(value):
    """Undo KConfig's escapes of a value."""
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t", "s": " ", "\\": "\\"}.get(m.group(1), m.group(1)), value)


def split_list(value):
    """The items of a KConfig list: commas separate them, unless escaped."""
    return [unescape(item) for item in re.split(r"(?<!\\),", value) if item]


def read_groups(path):
    """Return {group name: {key: value}} of a KConfig file, in the order of the file."""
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


def applets(groups, plugins):
    """The group names of the applets of the given plugins, in order."""
    return [name for name, keys in groups.items() if keys.get("plugin") in plugins and APPLET.fullmatch(name)]


def settings_of(groups, plugins, group, key):
    """The values of a key in a group of settings of every applet of the given plugins, in order."""
    found = (groups.get(name + f"[Configuration][{group}]", {}).get(key) for name in applets(groups, plugins))
    return [value for value in found if value]


def kromish_types():
    """{plugin: {key: type}} of the settings each Kromish widget declares."""
    types = {}
    for schema in PLASMOIDS.glob("org.kromish.*/contents/config/main.xml"):
        entries = ElementTree.parse(schema).getroot().iter("{http://www.kde.org/standards/kcfg/1.0}entry")
        types[schema.parents[2].name] = {entry.get("name"): entry.get("type") for entry in entries}
    return types


def typed(value, kind):
    """A KConfig value as the JavaScript value of its type."""
    if kind == "StringList":
        return split_list(value)
    if kind == "Bool":
        return value.strip().lower() == "true"
    if kind == "Int":
        return int(value)
    return unescape(value)


def main():
    """Print the script, or nothing."""
    groups = read_groups(sys.argv[1])
    lines = []

    # The Kromish widgets of an older shelf, each to the new one of the same kind, in order
    for plugin, types in sorted(kromish_types().items()):
        for rank, name in enumerate(applets(groups, {plugin})):
            saved = groups.get(name + "[Configuration][General]", {})
            values = {key: typed(saved[key], kind) for key, kind in types.items() if key in saved}
            if values:
                lines.append(f"restore({json.dumps(plugin)}, {rank}, {json.dumps(values, ensure_ascii=False)})")

    # Plasma's own widgets, where Kromish has nothing yet
    zones = []
    for value in settings_of(groups, CLOCKS, "Appearance", "selectedTimeZones"):
        zones += [zone for zone in split_list(value) if zone != "Local" and zone not in zones]
    launchers = []
    for value in settings_of(groups, TASK_MANAGERS, "General", "launchers"):
        launchers += [item for item in split_list(value) if item not in launchers]
    if zones:
        lines.append(f"fill('org.kromish.statusarea', 'timeZones', {json.dumps(zones)})")
    if launchers:
        lines.append(f"fill('org.kromish.tasks', 'launchers', {json.dumps(launchers)})")

    if lines:
        print("""function widgetsOf(plugin) {
    var found = []
    panels().forEach(p => p.widgets(plugin).forEach(w => found.push(w)))
    return found
}
function restore(plugin, rank, values) {
    var widget = widgetsOf(plugin)[rank]
    if (!widget) return
    widget.currentConfigGroup = ['General']
    Object.keys(values).forEach(key => widget.writeConfig(key, values[key]))
}
function fill(plugin, key, value) {
    widgetsOf(plugin).forEach(w => {
        w.currentConfigGroup = ['General']
        if (String(w.readConfig(key, '')) === '') w.writeConfig(key, value)
    })
}
""" + "\n".join(lines))


if __name__ == "__main__":
    main()
