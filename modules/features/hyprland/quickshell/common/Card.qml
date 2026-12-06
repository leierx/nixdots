import QtQuick

Rectangle {
  id: root

  // Alone over the undimmed desktop (a notification banner, a tray menu): a brighter edge and a wider shadow.
  property bool popup: false
  // An on-screen display pill: flat on its own dark surface.
  property bool osd: false
  property alias shadow: shade

  radius: osd ? height / 2 : Theme.popoverRadius
  color: osd ? Theme.osdBg : Theme.popoverBg
  border.width: 1
  border.color: osd ? Theme.osdBorder : popup ? Theme.popupBorder : Theme.popoverBorder

  // A step back first, a submenu shut say: true when it took one, so Escape closes the panel only once there is none.
  property var back: null
  Keys.onEscapePressed: if (!(root.back?.() ?? false)) Panels.close()
  // A control of its own the keyboard was on can go (a row rebuilt, a menu shut): the card takes it back, so Escape and Tab still work.
  property Item lastFocus: null
  Window.onActiveFocusItemChanged: {
    const item = Window.activeFocusItem;
    const lost = !item || item === Window.contentItem;
    if (lost && root.visible && root.lastFocus !== null) root.forceActiveFocus();
    let inside = false;
    for (let at = item; at && !inside; at = at.parent) inside = at === root;
    root.lastFocus = inside && item !== root ? item : null;
    if (inside && item !== root && Panels.keyboard) root.reveal(item);
  }

  // The keyboard's item kept whole in view in every list it is in, the innermost first.
  function reveal(item: Item): void {
    for (let at = item.parent; at && at !== root; at = at.parent) {
      const list = at as Flickable;
      if (!list || list.contentHeight <= list.height) continue;
      const top = item.mapToItem(list.contentItem, 0, 0).y;
      const bottom = top + item.height;
      const lowest = list.originY + list.contentHeight - list.height;
      if (top < list.contentY) list.contentY = Math.max(list.originY, top);
      else if (bottom > list.contentY + list.height) list.contentY = Math.min(lowest, bottom - list.height);
    }
  }
  function within(item: Item, ancestor: Item): bool {
    for (let at = item; at; at = at.parent) {
      if (at === ancestor) return true;
    }
    return false;
  }

  // The ListView rows an item is in, the innermost first.
  function rowsOf(item: Item): var {
    const rows = [];
    for (let at = item; at && at !== root; at = at.parent) {
      const view = at.parent?.parent;
      if (view instanceof ListView && at.parent === view.contentItem) rows.push(at);
    }
    return rows;
  }

  function focusables(item: Item): var {
    if (!item.visible || !item.enabled) return [];
    const own = item.activeFocusOnTab ? [item] : [];
    return own.concat(...Array.from(item.children, child => root.focusables(child)));
  }

  // The first or last control in row INDEX on, made if it is out of view.
  function rowControl(view: ListView, index: int, forward: bool): Item {
    for (let i = index; i >= 0 && i < view.count; i += forward ? 1 : -1) {
      if (!view.itemAtIndex(i)) view.positionViewAtIndex(i, ListView.Contain);
      const controls = root.focusables(view.itemAtIndex(i));
      if (controls.length > 0) return controls[forward ? 0 : controls.length - 1];
    }
    return null;
  }

  // Qt's focus chain, but by index through a ListView, whose rows made while it scrolls back are last in the chain.
  function step(from: Item, forward: bool): Item {
    let next = from.nextItemInFocusChain(forward);
    for (const row of root.rowsOf(from)) {
      if (next && root.within(next, row)) return next;
      const view = row.parent.parent;
      let index = 0;
      while (index < view.count && view.itemAtIndex(index) !== row) index++;
      const near = root.rowControl(view, index + (forward ? 1 : -1), forward);
      if (near) return near;
      const start = next;
      while (next && root.within(next, view.contentItem)) {
        next = next.nextItemInFocusChain(forward);
        if (next === start) return null;
      }
    }
    const into = next ? root.rowsOf(next).filter(row => !root.within(from, row.parent.parent)).pop() : undefined;
    return into ? root.rowControl(into.parent.parent, forward ? 0 : into.parent.parent.count - 1, forward) ?? next : next;
  }

  // Tab and the arrows step through the same order, where nothing nearer takes them.
  Keys.onPressed: event => {
    const steps = { [Qt.Key_Tab]: true, [Qt.Key_Down]: true, [Qt.Key_Right]: true, [Qt.Key_Backtab]: false, [Qt.Key_Up]: false, [Qt.Key_Left]: false };
    if (!(event.key in steps)) return;
    const from = root.Window.activeFocusItem ?? root;
    // A text field passes on Left at its start and Right at its end, which are still its own.
    if (from instanceof TextInput && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) return;
    const next = root.step(from, steps[event.key]);
    Panels.keyboard = true;
    if (next) next.forceActiveFocus(Qt.TabFocusReason);
    event.accepted = true;
  }

  Shadow {
    id: shade

    visible: !root.osd
    spreadBy: root.popup ? 4 : 0
  }
}
