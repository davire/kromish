#!/usr/bin/env python3
"""Turn the task bar plasmoid into a plain QML item that QtTest can click on.

Usage: standalone.py SOURCE_DIR OUTPUT_DIR
Only the plasmoid shell is replaced; the code under test is unchanged.
"""

import pathlib
import re
import shutil
import sys

REPLACEMENTS = [
    ("import org.kde.plasma.plasmoid\n", ""),
    ("    preferredRepresentation: fullRepresentation\n", ""),
    ('    Plasmoid.backgroundHints: "NoBackground"\n', ""),
    (
        "PlasmoidItem {\n    id: root\n",
        """Item {
    id: root
    property var cfg: QtObject { property var launchers: [] }
    property alias tasks: tasksModel
    property alias visual: visualModel
    property alias items: taskRepeater
    property alias activity: activityInfo
    property alias menu: ctxDialog
    property alias info: infoDialog
    property alias infoContent: infoView
    property alias list: windowsDialog
    property alias listContent: windowsView
""",
    ),
    (
        "    fullRepresentation: Item {\n        id: tasksContainer\n",
        "    Item {\n        id: tasksContainer\n        anchors.fill: parent\n",
    ),
]


def main():
    """Copy the plasmoid UI and rewrite its entry point as Main.qml."""
    source, output = map(pathlib.Path, sys.argv[1:3])
    shutil.copytree(source, output)
    entry = output / "main.qml"
    text = entry.read_text(encoding="utf-8")
    for old, new in REPLACEMENTS:
        if text.count(old) != 1:
            raise SystemExit(f"main.qml has changed, update standalone.py: {old.strip()!r}")
        text = text.replace(old, new)
    text = text.replace("Plasmoid.configuration", "root.cfg")
    if "Plasmoid" in re.sub(r"//.*", "", text):
        raise SystemExit("main.qml uses a plasmoid API unknown to standalone.py")
    entry.unlink()
    (output / "Main.qml").write_text(text, encoding="utf-8")


if __name__ == "__main__":
    main()
