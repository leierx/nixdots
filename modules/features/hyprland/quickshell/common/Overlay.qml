import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
  id: root

  required property string name
  // A click anywhere but on it closes the panel.
  property Item card: null
  // Centred panels dim the screen at 60 %; Popover softens it to 35 % below the bar, or 88 % for a full-screen backdrop.
  property color dimColor: Theme.modalDim
  property real dimTop: 0
  property real dimOpacity: 1

  // Without a screen set, Hyprland opens it on the focused monitor.
  color: "transparent"
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  // Cover the bar rather than being pushed aside by it.
  exclusionMode: ExclusionMode.Ignore

  // Exclusive only until it has the keyboard: held, it kept the keyboard from a window clicked on another monitor.
  property bool focused: false
  readonly property int keyboard: focused ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive

  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: keyboard

  // Hyprland closes it with its monitor; still open in Panels, the next toggle would only close it.
  onClosed: if (Panels.active === root.name) Panels.close()

  // The keyboard gone to a window elsewhere is a click outside it.
  Item {
    Window.onActiveChanged: {
      if (Window.active) {
        root.focused = true;
        return;
      }
      if (root.focused && Panels.active === root.name) Panels.close();
      // Reopened as it fades, it has to ask for the keyboard again.
      root.focused = false;
    }
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.ArrowCursor
    onClicked: mouse => {
      if (!root.card?.contains(mapToItem(root.card, mouse.x, mouse.y))) Panels.close();
    }
  }

  Rectangle {
    y: root.dimTop
    width: parent.width
    height: parent.height - y
    z: -1
    visible: root.card !== null || root.dimColor === Theme.backdrop
    color: root.dimColor
    opacity: root.dimOpacity
  }
}
