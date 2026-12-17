print("WINDOWS " + workspace.windowList().filter(w => w.normalWindow).map(w => w.resourceClass).join(" "));
