import QtQuick

// Two fingers moved sideways on a touchpad: the item of the list under the pointer is swiped, through
// the SwipeHandler it exposes as `swipe`. Put it in an item around the list, not in the list:
// the list scrolls first, and leaves to this the sideways moves it cannot use.
WheelHandler {
    id: wheel

    required property ListView list

    orientation: Qt.Horizontal
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    target: null

    onWheel: function(event) {
        var at = list.mapFromItem(wheel.parent, wheel.point.position.x, wheel.point.position.y)
        var item = list.itemAt(at.x + list.contentX, at.y + list.contentY)
        var swipe = swipeOf(item)
        if (swipe) swipe.scrollBy(event)
    }

    // The delegate's own property, unknown to the type of the list's items
    function swipeOf(delegate) {
        return delegate ? delegate.swipe : null
    }
}
