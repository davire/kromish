// ChromeOS Shelf & Desktop Layout for KDE Plasma 6
var desktopsArray = desktopsForActivity(currentActivity());
for (var j = 0; j < desktopsArray.length; j++) {
    desktopsArray[j].wallpaperPlugin = "org.kde.image";
}

// Create ChromeOS Bottom Shelf
var shelf = new Panel("org.kde.panel");
shelf.location = "bottom";
shelf.height = 48;
shelf.floating = false;
shelf.hiding = "none";

// 1. Left: ChromeOS Circular Launcher
shelf.addWidget("org.chromeos.launcher");

// 2. Centering Spacer
shelf.addWidget("org.kde.plasma.panelspacer");

// 3. Center: Icon-Only Task Manager (ChromeOS Pinned & Running Apps)
var tasks = shelf.addWidget("org.kde.plasma.icontasks");
tasks.currentConfigGroup = ["General"];
tasks.writeConfig("launchers", [
    "applications:org.kde.dolphin.desktop",
    "applications:org.kde.konsole.desktop",
    "applications:systemsettings.desktop"
]);
tasks.writeConfig("groupedTaskVisualization", 2);
tasks.writeConfig("maxStripes", 1);
tasks.writeConfig("iconSpacing", 1);

// 4. Right Spacer
shelf.addWidget("org.kde.plasma.panelspacer");

// 5. Minimal System Tray (keeps Klipper clipboard manager & app tray icons active)
var tray = shelf.addWidget("org.kde.plasma.systemtray");
tray.currentConfigGroup = ["General"];
tray.writeConfig("extraItems", ["org.kde.plasma.clipboard"]);
tray.writeConfig("hiddenItems", [
    "org.kde.plasma.networkmanagement",
    "org.kde.plasma.bluetooth",
    "org.kde.plasma.volume",
    "org.kde.plasma.battery",
    "org.kde.plasma.brightness",
    "org.kde.plasma.notifications"
]);

// 6. Right: ChromeOS Status Area (Phone Hub, Notifications, Date, Quick Settings)
shelf.addWidget("org.chromeos.statusarea");
