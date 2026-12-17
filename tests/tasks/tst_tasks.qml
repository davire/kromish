import QtQuick
import QtTest
import "app" as App

// Pinned / unpinned separation, context menu and information popup of the task bar.
// kcalc has one window, kwrite one on each desktop; kcalc is the app being pinned, dragged and unpinned.
Rectangle {
    id: win
    width: 1000
    height: 44
    color: "#DDE3EA"

    property int failures: 0

    App.Main {
        id: bar
        anchors.fill: parent
    }

    function check(ok, label) {
        console.log((ok ? "PASS " : "FAIL ") + label)
        if (!ok) {
            failures++
            console.log("  order: " + order())
        }
    }

    function shortName(url) {
        return String(url).replace(/^.*[:\/]/, "").replace("org.kde.", "").replace(".desktop", "")
    }

    function isPinned(position) {
        var item = bar.items.itemAt(position)
        return Boolean(item && item.isPinned)
    }

    // "dolphin* kcalc kwrite": visual order, a star marks the pinned apps
    function order() {
        var names = []
        for (var i = 0; i < bar.visual.items.count; i++) {
            names.push(shortName(bar.visual.items.get(i).model.LauncherUrlWithoutIcon) + (isPinned(i) ? "*" : ""))
        }
        return names.join(" ")
    }

    function positionOf(name) {
        for (var i = 0; i < bar.visual.items.count; i++) {
            if (shortName(bar.visual.items.get(i).model.LauncherUrlWithoutIcon) === name) return i
        }
        return -1
    }

    function isSeparated() {
        var unpinnedSeen = false
        for (var i = 0; i < bar.visual.items.count; i++) {
            if (!isPinned(i)) unpinnedSeen = true
            else if (unpinnedSeen) return false
        }
        return true
    }

    function hasLauncher(name, activity) {
        return bar.tasks.launcherList.some(l => String(l).includes(name) && String(l).includes(activity))
    }

    TestCase {
        name: "tasks"
        when: windowShown

        function findEntry(node, label) {
            if (node.modelData && node.modelData.label === label) return node
            for (var i = 0; i < node.children.length; i++) {
                var found = findEntry(node.children[i], label)
                if (found) return found
            }
            return null
        }

        function chooseInMenu(name, label) {
            var item = bar.items.itemAt(win.positionOf(name))
            mouseClick(item, item.width / 2, item.height / 2, Qt.RightButton)
            wait(400)
            var entry = findEntry(bar.menu.mainItem, label)
            win.check(entry !== null, "the menu of " + name + " offers « " + label + " »")
            if (entry) mouseClick(entry, 40, 15)
            wait(700)
        }

        function clickOn(name) {
            var item = bar.items.itemAt(win.positionOf(name))
            mouseClick(item, item.width / 2, item.height / 2)
            wait(700)
        }

        function windowsOf(name) {
            return bar.windowsOf(bar.items.itemAt(win.positionOf(name)).modelRow)
        }

        function test_clicks() {
            win.check(windowsOf("kwrite").length === 2 && !windowsOf("kwrite")[0].onCurrentDesktop,
                "the most recent of two windows is on the other desktop")
            clickOn("kwrite")
            var windows = windowsOf("kwrite")
            win.check(windows[0].active && windows[0].onCurrentDesktop && windows[0].desktop !== "Deux",
                "a click prefers the window of the current desktop")

            clickOn("kwrite")
            win.check(bar.list.visible && bar.listContent.count === 2, "a click on an app already in front lists its windows")
            win.check(!windowsOf("kwrite").some(w => w.minimized), "it minimizes none of them")
            win.check(bar.listContent.currentIndex === 1, "the previous window is selected")
            grabImage(bar.listContent).save("windows.png")
            clickOn("kwrite")
            win.check(!bar.list.visible, "another click closes the list")

            clickOn("kwrite")
            mouseClick(bar.listContent.itemAtIndex(1), 60, 20)
            wait(900)
            windows = windowsOf("kwrite")
            win.check(!bar.list.visible && windows[0].active && windows[0].desktop === "Deux" && windows[0].onCurrentDesktop,
                "choosing a window shows it and changes desktop")

            clickOn("kcalc")
            windows = windowsOf("kcalc")
            win.check(windows[0].active && windows[0].onCurrentDesktop && windows[0].desktop !== "Deux",
                "a click on an app of another desktop changes desktop")
            clickOn("kcalc")
            win.check(windowsOf("kcalc")[0].minimized, "a click on a single window in front minimizes it")
            clickOn("kcalc")
            win.check(windowsOf("kcalc")[0].active, "the next click brings it back")
            compare(win.failures, 0)
        }

        function test_pinning() {
            var here = bar.activity.currentActivity
            var other = bar.activity.runningActivities().filter(a => a !== here)[0]
            win.check(Boolean(other), "two activities are running")

            bar.tasks.launcherList = [
                "applications:org.kde.dolphin.desktop",
                "[" + other + "]\napplications:org.kde.kwrite.desktop",
                "[" + here + "]\napplications:org.kde.konsole.desktop",
                "applications:systemsettings.desktop"
            ]
            wait(1200)
            win.check(!win.isPinned(win.positionOf("kwrite")), "an app pinned only in another activity is not pinned here")
            win.check(win.isSeparated(), "pinned apps come first at startup")

            var hovered = bar.items.itemAt(win.positionOf("kcalc"))
            mouseMove(hovered, hovered.width / 2, hovered.height / 2)
            wait(200)
            win.check(hovered.toolTip.containsMouse && hovered.toolTip.active && hovered.toolTip.mainText === "KCalc",
                "hovering an icon gives the name of its app")

            chooseInMenu("kcalc", "Épingler à l'étagère")
            win.check(win.isSeparated() && win.positionOf("kcalc") === 3, "a newly pinned app joins the end of the pinned zone")

            var item = bar.items.itemAt(win.positionOf("kcalc"))
            mousePress(item, 21, 20)
            for (var x of [5, -60, -175]) mouseMove(item, x, 20)
            mouseRelease(item, -175, 20)
            wait(700)
            win.check(win.isSeparated() && win.positionOf("kcalc") === 0, "a pinned app can be dragged to the first place")
            win.check(win.hasLauncher("kwrite", other), "dragging keeps the pins of the other activity")
            win.check(win.hasLauncher("konsole", here), "dragging keeps the activity of each pin")

            var bound = true
            for (var i = 0; i < bar.visual.items.count; i++) {
                var row = bar.tasks.index(bar.items.itemAt(i).modelRow, 0)
                if (bar.tasks.data(row, Qt.DisplayRole) !== bar.visual.items.get(i).model.display) bound = false
            }
            win.check(bound, "each icon acts on its own task after reordering")

            chooseInMenu("kcalc", "Informations")
            wait(1800)
            win.check(bar.info.visible && bar.infoContent.running, "the information popup shows the running process")
            win.check(bar.infoContent.cpuPercent >= 0, "its CPU load is measured")
            win.check(bar.infoContent.height >= bar.infoContent.implicitHeight, "it is tall enough for its content")
            bar.info.visible = false
            wait(300)

            chooseInMenu("kcalc", "Retirer de l'étagère")
            win.check(win.isSeparated() && !win.isPinned(win.positionOf("kcalc")), "an unpinned app leaves the pinned zone")

            bar.tasks.requestAddLauncher("applications:org.kde.kcalc.desktop")
            wait(600)
            chooseInMenu("kcalc", "Retirer de l'étagère")
            win.check(win.isSeparated() && !win.isPinned(win.positionOf("kcalc")), "so does an app that was pinned in every activity")

            compare(win.failures, 0)
        }
    }
}
