// Kromish Shelf & Desktop Layout for KDE Plasma 6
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
shelf.addWidget("org.kromish.launcher");

// 2. Centering Spacer
shelf.addWidget("org.kde.plasma.panelspacer");

// 3. Center: Kromish Taskbar (white circular icons + virtual desktop badges)
shelf.addWidget("org.kromish.tasks");

// 4. Right Spacer
shelf.addWidget("org.kde.plasma.panelspacer");

// 5. Right: Kromish Status Area (Tray ^, Clipboard, Phone Hub, Notifications, Date, Quick Settings)
shelf.addWidget("org.kromish.statusarea");
