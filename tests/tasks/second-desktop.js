// Moves the active window to the second desktop, and comes back to the first one
// Without a second desktop, KWin would crash on a null one: the test then fails instead
if (workspace.desktops.length > 1) {
    workspace.activeWindow.desktops = [workspace.desktops[1]];
}
workspace.currentDesktop = workspace.desktops[0];
