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

// 1. Left: ChromeOS Circular Launcher + Activity Switcher
shelf.addWidget("org.kromish.launcher");
shelf.addWidget("org.kromish.activities");

// 2. Center: Kromish Taskbar (auto-fills and centers between Launcher & Status Area)
shelf.addWidget("org.kromish.tasks");

// 3. Right: Kromish Status Area (Tray ^, Clipboard, Phone Hub, Notifications, Date, Quick Settings)
shelf.addWidget("org.kromish.statusarea");
