// ChromeOS Shelf & Desktop Layout for KDE Plasma 6
var desktopsArray = desktopsForActivity(currentActivity());
for (var j = 0; j < desktopsArray.length; j++) {
    desktopsArray[j].wallpaperPlugin = "org.kde.image";
}

// Create ChromeOS Bottom Shelf
var shelf = new Panel("org.kde.panel");
shelf.location = "bottom";
shelf.height = 48;
shelf.floating = true;
shelf.hiding = "none";

// 1. Left: ChromeOS Circular Launcher
shelf.addWidget("org.chromeos.launcher");

// 2. Centering Spacer
shelf.addWidget("org.kde.plasma.panelspacer");

// 3. Center: ChromeOS Taskbar (white circular icons + virtual desktop badges)
shelf.addWidget("org.chromeos.tasks");

// 4. Right Spacer
shelf.addWidget("org.kde.plasma.panelspacer");

// 5. Right: ChromeOS Status Area (Tray ^, Clipboard, Phone Hub, Notifications, Date, Quick Settings)
shelf.addWidget("org.chromeos.statusarea");
