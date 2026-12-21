pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Networking
import qs.common
import qs.nix
import "devices.js" as Devices
import "names.js" as Names
import "../common/keep.js" as Keep

Rectangle {
  id: menuBox

  // A row that grew, for the panel to keep whole in view as it scrolls.
  signal wantsInView(Item item)

  // The order rows first came in, per list, kept while the menu is open: a row clicked (a network connecting, a device chosen) never sorts away from the pointer; a new one comes in last. Plain, as reading it must not rebuild the rows.
  readonly property var order: ({})

  function stable(name: string, list: var): var {
    const seen = new Map((menuBox.order[name] ?? []).map((key, i) => [key, i]));
    const kept = list.filter(row => seen.has(row.key)).sort((a, b) => seen.get(a.key) - seen.get(b.key));
    const result = [...kept, ...list.filter(row => !seen.has(row.key))];
    menuBox.order[name] = result.map(row => row.key);
    return result;
  }

  function rows(key: string): var {
    if (key === "wifi") {
      // GNOME's: with several cards, each card's networks under its name.
      const several = Net.wifis.length > 1;
      const rank = network => network.connected ? 3 : (network.name !== "" && network.name === Net.asking) || network.stateChanging ? 2 : network.known ? 1 : 0;
      // By the steps the glyph shows, not the strength itself, so a rescan moves a row only when its glyph changes.
      const steps = network => [0.05, 0.25, 0.5, 0.75].filter(step => network.signalStrength > step).length;
      const list = [];
      for (const card of Net.wifis) {
        const sorted = Net.networks.filter(network => network.device === card).sort((a, b) => rank(b) - rank(a) || steps(b) - steps(a) || a.name.localeCompare(b.name, undefined, { numeric: true }));
        const rows = sorted.map(network => {
          const ssid = network.name;
          const asking = ssid !== "" && ssid === Net.asking && (!several || card.name === Net.askingOn);
          const failure = Net.failures.get(ssid) ?? "";
          const state = network.state === ConnectionState.Connecting ? "Connecting…" : network.state === ConnectionState.Disconnecting ? "Disconnecting…" : network.connected ? "" : Net.enterprise(network) && !network.known ? "Enterprise" : network.known ? "Saved" : "";
          return { key: several ? `net:${card.name}/${ssid}` : `net:${ssid}`, ssid, glyph: Net.signalGlyph(network.signalStrength), title: Net.name(network) || "Hidden Network", lock: Net.secured(network), current: network.connected, note: failure || (asking ? Net.askError : "") || state, bad: failure !== "" || asking && Net.askError !== "", asking, action: network.connected && Net.signInOffered ? "Sign In" : "", target: network };
        });
        if (several) list.push({ key: `heading:${card.name}`, heading: true, title: Names.clean(card.name), gap: list.length > 0 });
        list.push(...menuBox.stable(`wifi:${card.name}`, rows));
      }
      // Gone while its password is typed: kept, saying so, with what was typed.
      if (Net.asking !== "" && !list.some(row => row.asking)) list.push({ key: `gone:${Net.asking}`, ssid: Net.asking, glyph: Symbols.wifi0, title: Names.clean(Net.asking), lock: true, note: "Out of range", bad: true, asking: true, target: null });
      const hidden = Net.hidden;
      if (hidden) list.push({ key: "prompt:hidden", ssid: hidden.ssid, glyph: Symbols.visibilityOff, title: "Hidden Network", note: hidden.error || (hidden.busy ? "Connecting…" : ""), bad: hidden.error !== "", asking: true, hidden: true, target: null });
      return list;
    }
    if (key === "vpn") return Net.vpns.map(vpn => {
      const busy = Net.busy(vpn.uuid);
      const asking = Net.vpnAsking === vpn.uuid;
      return { key: vpn.uuid, glyph: Symbols.vpn, title: Names.clean(vpn.name), toggle: vpn.active, note: busy === "up" || vpn.state === "activating" ? "Connecting…" : busy === "down" ? "Disconnecting…" : asking ? Net.vpnError || "Password needed" : "", bad: asking && Net.vpnError !== "", asking, target: vpn };
    });
    if (key === "bluetooth") {
      const request = BluetoothDevices.pairingRequest;
      const rows = BluetoothDevices.devices.map(device => {
        const asking = device.dbusPath === request?.devicePath;
        return {
          key: device.dbusPath,
          request: asking ? request : null,
          glyph: BluetoothDevices.glyph(device),
          title: BluetoothDevices.name(device),
          current: device.connected,
          tick: false,
          busy: BluetoothDevices.busy(device),
          note: asking ? device.address : BluetoothDevices.note(device),
          bad: !asking && (BluetoothDevices.failures[device.dbusPath] ?? "") !== "",
          asking,
          battery: device.connected && device.batteryAvailable ? device.battery : -1,
          link: device.connected ? "connected" : device.paired ? "paired" : "",
          target: device
        };
      });
      if (request && !rows.some(row => row.asking)) rows.push({ key: request.devicePath, request, glyph: Symbols.bluetooth, title: request.deviceAddress, asking: true });
      return menuBox.stable("bluetooth", rows);
    }
    if (key === "sound") {
      const devices = (backend, side, other) => backend.devices.map(device => {
        const kind = Devices.kind(device.props, side === "input", other.hardware.has(device.props?.["device.id"]));
        return { key: `${side}:${device.id}`, side, kind, glyph: Volume.kindGlyph(kind), title: device.name, current: device.current, target: device.index };
      });
      const first = list => [...list.filter(device => device.current), ...list.filter(device => !device.current)];
      const outputs = menuBox.stable("output", first(devices(Volume, "output", Microphone)));
      const inputs = Microphone.present ? menuBox.stable("input", first(devices(Microphone, "input", Volume))) : [];
      const heading = (side, title, gap) => [{ key: `heading:${side}`, heading: true, title, gap }];
      return [...(outputs.length > 0 ? heading("output", "Output", false) : []), ...outputs, ...(inputs.length > 0 ? heading("input", "Input", outputs.length > 0) : []), ...inputs];
    }
    return [];
  }

  function choose(key: string, row: var): void {
    if (key === "wifi") {
      if (row.asking) Net.cancel();
      else if (row.target) Net.choose(row.target);
    } else if (key === "vpn") {
      // Asking, a click takes the question back rather than trying again without the password.
      if (row.asking) Net.vpnAsking = "";
      else Net.toggleVpn(row.key);
    } else if (key === "bluetooth") {
      if (!row.asking) BluetoothDevices.choose(row.target);
    } else if (row.side && !row.current) {
      (row.side === "output" ? Volume : Microphone).choose(row.target);
    }
  }


  required property string key
  // The most it may take; the list scrolls within.
  property real limit: 1e6
  readonly property int rowHeight: Theme.menuRowHeight
  readonly property int headingHeight: 28
  // A row asking for a password: its own row and the field under it.
  readonly property int askingHeight: 2 * rowHeight + 12
  readonly property int tallPromptHeight: askingHeight + rowHeight + Theme.basePadding
  // Night light's menu is its strength rather than a list.
  readonly property bool tint: key === "night"
  readonly property var all: key === "wifi" ? settled : tint ? [] : Keep.keep(menuBox.kept, menuBox.rows(key), "key")
  // The rows as last built, for Keep.
  readonly property var kept: ({})
  // Wi-Fi's rows, built every 150 ms while it is open: a binding would rebuild them for each of the hundreds of changes a scan makes.
  property var settled: []
  readonly property int count: all.filter(row => !row.heading && !row.hidden).length
  readonly property bool filtering: count > 20
  readonly property var shown: {
    if (!filtering || filter.text === "") return all;
    const text = filter.text.toLowerCase();
    const kept = all.filter(row => row.asking || row.heading || row.title.toLowerCase().includes(text));
    // A heading only over rows that matched.
    return kept.filter((row, i) => !row.heading || (kept[i + 1] && !kept[i + 1].heading));
  }
  readonly property int pairingIndex: key === "bluetooth" ? shown.findIndex(row => row.asking) : -1

  function showPairing(): void {
    if (pairingIndex < 0) return;
    list.positionViewAtIndex(pairingIndex, ListView.Contain);
    const row = list.itemAtIndex(pairingIndex);
    if (row) menuBox.reveal(row);
  }

  onPairingIndexChanged: {
    Qt.callLater(menuBox.showPairing);
    if (pairingIndex >= 0) settledPairing.restart();
  }

  // A short screen's outer scroller only reaches its full range after the slot unfolds.
  Timer {
    id: settledPairing

    interval: Theme.menuTime + Theme.popupTime
    onTriggered: menuBox.showPairing()
  }

  readonly property string title: ({ wifi: "Wi-Fi", vpn: "VPN", bluetooth: "Bluetooth", sound: "Sound", night: "Night Light" })[key] ?? key
  readonly property var toggle: Controls.toggles.find(toggle => toggle.key === key) ?? null
  readonly property string glyph: toggle?.glyph ?? (Volume.present ? Volume.glyph : Symbols.volumeOff)
  readonly property bool on: toggle?.on ?? true
  readonly property var footer: key === "wifi" ? [...(Net.wifiOn ? ["Connect to Hidden Network…"] : []), "Network Settings"] : key === "vpn" ? ["Network Settings"] : key === "bluetooth" ? ["Bluetooth Settings"] : key === "sound" ? ["Audio Settings"] : []
  // Said in place of a list with nothing in it.
  readonly property string empty: {
    if (key === "wifi") return !Net.wifiOn ? "Wi-Fi is off" : "Looking for networks…";
    if (key === "bluetooth") return !BluetoothDevices.on ? "Bluetooth is off" : "Looking for devices…";
    if (key === "sound") return "No outputs";
    return "";
  }
  readonly property real chrome: heading.height + (filter.visible ? filter.height + Theme.basePadding : 0) + (foot.visible ? foot.height + 2 * Theme.basePadding + 1 : 0) + Theme.padding + Theme.basePadding

  function act(name: string): void {
    if (name === "Connect to Hidden Network…") Net.askHidden();
    else if (name === "Network Settings") Net.settings([]);
    else if (name === "Audio Settings") Volume.settings();
    else BluetoothDevices.settings();
  }

  // Held in a QML property so Qt clears it if the delegate is destroyed before Qt.callLater runs.
  property Item pendingReveal: null

  function flushReveal(): void {
    const item = menuBox.pendingReveal;
    menuBox.pendingReveal = null;
    if (item) menuBox.wantsInView(item);
  }

  // An asking row grows; it is kept whole in view.
  function reveal(item: Item): void {
    const bottom = item.y + item.height;
    if (bottom > list.contentY + list.height) list.contentY = Math.min(bottom - list.height, list.contentHeight - list.height);
    if (item.y < list.contentY) list.contentY = item.y;
    menuBox.pendingReveal = item;
    Qt.callLater(menuBox.flushReveal);
  }

  // Once a frame has shown it: the rows it opens with are there at once, at its full height, so the slot eases to that rather than chasing it.
  property bool drawn: false

  // Counted on the GUI thread, as frameSwapped comes from the render thread; the list lays its first rows out in the frame after the first.
  FrameAnimation {
    running: !menuBox.drawn
    onTriggered: if (currentFrame >= 2) menuBox.drawn = true
  }

  implicitHeight: chrome + (tint ? rowHeight : Math.max(list.contentHeight, rowHeight))
  height: Math.min(implicitHeight, Math.max(chrome + 4 * rowHeight + (all.some(row => row.hidden || row.request) ? tallPromptHeight : all.some(row => row.asking) ? askingHeight : rowHeight), limit))

  // Its viewport follows its rows, so the footer under them moves rather than jumps.
  Behavior on height {
    enabled: menuBox.drawn

    NumberAnimation {
      duration: Theme.popupTime
      easing.type: Easing.OutQuad
    }
  }
  radius: Theme.toggleMenuRadius
  color: Theme.cardBg

  Timer {
    interval: 150
    repeat: true
    running: menuBox.key === "wifi"
    triggeredOnStart: true
    onTriggered: menuBox.settle()
  }

  // Only when something shows differently: a scan touches every network many times over.
  property string settledText: ""

  function settle(): void {
    const rows = menuBox.rows("wifi");
    const text = JSON.stringify(rows, (name, value) => name === "target" ? undefined : value);
    if (text === menuBox.settledText && rows.every((row, i) => row.target === menuBox.settled[i]?.target)) return;
    menuBox.settledText = text;
    menuBox.settled = Keep.keep(menuBox.kept, rows, "key");
  }

  Connections {
    target: Net
    enabled: menuBox.key === "wifi"

    function onAskingChanged(): void {
      menuBox.settle();
    }

    function onAskErrorChanged(): void {
      menuBox.settle();
    }

    function onHiddenChanged(): void {
      menuBox.settle();
    }
  }

  Column {
    x: Theme.basePadding
    y: Theme.padding
    width: parent.width - 2 * Theme.basePadding

    Item {
      id: heading

      width: parent.width
      height: 32 + Theme.padding

      // 16 px in a 32 px disc, the accent while on (ours: Shell's 24 in 42 outweighed the rows in MDI's filled symbols).
      Rectangle {
        id: chip

        x: Theme.basePadding
        width: 32
        height: 32
        radius: height / 2
        color: menuBox.on ? Theme.accentBg : Theme.headerIconBg

        Behavior on color {
          ColorAnimation {
            duration: Theme.quickTime
            easing.type: Easing.OutQuad
          }
        }

        Glyph {
          anchors.centerIn: parent
          path: menuBox.glyph
          size: 16
          color: menuBox.on ? Theme.accentFg : Theme.fg
        }
      }

      Text {
        anchors.left: chip.right
        anchors.leftMargin: Theme.padding
        anchors.verticalCenter: chip.verticalCenter
        text: menuBox.title
        textFormat: Text.PlainText
        color: Theme.fg
        font: Theme.title4
      }

      Text {
        anchors.right: parent.right
        anchors.rightMargin: Theme.padding
        anchors.verticalCenter: chip.verticalCenter
        visible: menuBox.filtering || menuBox.tint
        text: menuBox.tint ? Theme.unit(NightLight.temperature, "K") : `${menuBox.count}`
        color: Theme.fgDim
        font: Theme.caption
      }
    }

    TextField {
      id: filter

      visible: menuBox.filtering
      width: parent.width
      placeholder: "Filter"
    }

    Item {
      width: 1
      height: filter.visible ? Theme.basePadding : 0
    }

    Item {
      width: parent.width
      height: menuBox.height - menuBox.chrome

      EmptyLine {
        x: 16 + Theme.basePadding
        width: parent.width - x
        height: menuBox.rowHeight
        visible: menuBox.shown.length === 0 && !menuBox.tint
        // Once the last rows have gone, rather than over them as they go.
        opacity: list.contentHeight < 1 ? 1 : 0

        Behavior on opacity {
          NumberAnimation {
            duration: Theme.quickTime
            easing.type: Easing.OutQuad
          }
        }
        text: menuBox.all.length === 0 ? menuBox.empty : "No results"
      }

      Slider {
        objectName: "slider:night"
        x: Theme.padding
        width: parent.width - 2 * Theme.padding
        height: menuBox.rowHeight
        visible: menuBox.tint
        value: NightLight.strength
        dim: !NightLight.on
        onMoved: value => NightLight.setStrength(value)
        onStepped: notches => NightLight.setStrength(NightLight.strength + notches * 0.05)
      }

      // Only the rows in view exist, so a thousand cost what a dozen do.
      ListView {
        id: list

        anchors.fill: parent
        visible: !menuBox.tint
        interactive: contentHeight > height
        // A scan can drop rows while Qt still incubates them offscreen (QTBUG-86578).
        cacheBuffer: 0
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        // No current row: one would take the keyboard from a password field as the rows move.
        currentIndex: -1
        keyNavigationEnabled: false
        model: ScriptModel {
          values: menuBox.shown
          objectProp: "key"
        }

        // No transitions: Qt drops a row's new place while a displaced one runs, so a row above growing to ask left it underneath. A row comes and goes by its own height instead, so those below move with it rather than snap under it.
        delegate: Rectangle {
          id: row

          required property var modelData
          readonly property bool asking: row.modelData.asking ?? false
          readonly property string askAgain: row.asking ? (row.modelData.note ?? "") : ""
          readonly property bool pairing: menuBox.key === "bluetooth" && row.asking
          readonly property bool networkPrompt: row.asking && !row.pairing
          property bool hadFocus: false
          readonly property bool sound: menuBox.key === "sound"
          readonly property bool heading: row.modelData.heading ?? false
          readonly property bool hidden: row.modelData.hidden ?? false

          // Its own height, eased as it asks and stops; and how far it has come in, height first, then the fade.
          property real natural: row.heading ? menuBox.headingHeight + (row.modelData.gap ? Theme.basePadding : 0) : row.hidden || row.pairing ? menuBox.tallPromptHeight : row.asking ? menuBox.askingHeight : menuBox.rowHeight
          property real grown: 1

          Behavior on natural {
            NumberAnimation {
              duration: Theme.popupTime
              easing.type: Easing.OutQuad
            }
          }

          ListView.onAdd: if (menuBox.drawn) arriving.start()
          ListView.onRemove: leaving.start()

          SequentialAnimation {
            id: arriving

            PropertyAction {
              target: row
              properties: "grown,opacity"
              value: 0
            }

            NumberAnimation {
              target: row
              property: "grown"
              to: 1
              duration: Theme.popupTime
              easing.type: Easing.OutQuad
            }

            NumberAnimation {
              target: row
              property: "opacity"
              to: 1
              duration: Theme.quickTime
              easing.type: Easing.OutQuad
            }
          }

          SequentialAnimation {
            id: leaving

            PropertyAction {
              target: row
              property: "ListView.delayRemove"
              value: true
            }

            NumberAnimation {
              target: row
              property: "opacity"
              to: 0
              duration: Theme.quickTime
              easing.type: Easing.OutQuad
            }

            NumberAnimation {
              target: row
              property: "grown"
              to: 0
              duration: Theme.popupTime
              easing.type: Easing.OutQuad
            }

            PropertyAction {
              target: row
              property: "ListView.delayRemove"
              value: false
            }
          }

          width: ListView.view.width
          height: row.natural * row.grown
          clip: true
          radius: Theme.menuItemRadius
          color: row.asking ? Theme.menuHoverBg : "transparent"
          onPairingChanged: {
            if (!row.pairing && row.hadFocus) {
              row.hadFocus = false;
              Qt.callLater(() => {
                if (Controls.open && Controls.menu === "bluetooth" && row?.modelData?.target && !BluetoothDevices.pairingRequest) deviceRow.forceActiveFocus();
              });
            }
          }
          onHeightChanged: if (row.asking) Qt.callLater(menuBox.reveal, row)
          onNetworkPromptChanged: if (row.networkPrompt) (row.hidden ? networkName : password).input.forceActiveFocus()
          // Asked again after a wrong one, the field at fault takes the keyboard back for the next try.
          onAskAgainChanged: if (row.networkPrompt) (row.hidden && row.askAgain === "Name too long" ? networkName : password).input.forceActiveFocus()
          Component.onCompleted: if (row.networkPrompt) (row.hidden ? networkName : password).input.forceActiveFocus()

          Text {
            x: Theme.padding
            y: parent.height - height
            height: menuBox.headingHeight
            visible: row.heading
            verticalAlignment: Text.AlignVCenter
            text: row.modelData.title
            textFormat: Text.PlainText
            color: Theme.fgDim
            font: Theme.captionHeading
          }

          ListRow {
            id: deviceRow

            visible: !row.heading
            width: parent.width
            areaName: `row:${row.modelData.title}`
            glyph: row.modelData.glyph ?? ""
            title: row.modelData.title
            strong: row.modelData.current === true
            // An asking row is filled already; a hover on top would sink its note below 3:1.
            acts: !(row.sound && row.modelData.current) && !row.asking && !row.modelData.busy
            onClicked: menuBox.choose(menuBox.key, row.modelData)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(implicitWidth, row.width * (row.modelData.bad ? 0.55 : 0.4))
              visible: (row.modelData.note ?? "") !== "" && !signIn.visible
              text: row.modelData.note ?? ""
              textFormat: Text.PlainText
              elide: Text.ElideRight
              color: row.modelData.bad ? Theme.destructive : Theme.fgDim
              font: Theme.caption
            }

            // Something else than the row's own click: the captive portal's sign-in.
            Button {
              id: signIn

              objectName: "sign-in"
              anchors.verticalCenter: parent.verticalCenter
              implicitHeight: 28
              padding: Theme.padding
              pill: true
              visible: (row.modelData.action ?? "") !== ""
              text: row.modelData.action ?? ""
              onClicked: Net.signIn()
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              visible: (row.modelData.battery ?? -1) >= 0
              text: Theme.unit(Math.round((row.modelData.battery ?? 0) * 100), "%")
              textFormat: Text.PlainText
              color: Theme.fgDim
              font: Theme.caption
            }

            BatteryGlyph {
              anchors.verticalCenter: parent.verticalCenter
              visible: (row.modelData.battery ?? -1) >= 0
              size: 16
              level: row.modelData.battery ?? 0
            }

            Glyph {
              anchors.verticalCenter: parent.verticalCenter
              visible: row.modelData.lock ?? false
              path: Symbols.lock
              size: 16
              color: Theme.fgDim
            }

            Glyph {
              anchors.verticalCenter: parent.verticalCenter
              visible: (row.modelData.link ?? "") !== ""
              path: row.modelData.link === "connected" ? Symbols.bluetoothConnected : Symbols.bluetooth
              size: 16
              color: row.modelData.link === "connected" ? Theme.accentBg : Theme.fgFaint
            }

            Glyph {
              anchors.verticalCenter: parent.verticalCenter
              visible: row.modelData.current === true && row.modelData.toggle === undefined && row.modelData.tick !== false
              path: Symbols.check
              size: 16
              color: Theme.accentBg
            }

            Switch {
              anchors.verticalCenter: parent.verticalCenter
              visible: row.modelData.toggle !== undefined
              checked: row.modelData.toggle ?? false
              onClicked: menuBox.choose(menuBox.key, row.modelData)
            }
          }

          TextField {
            id: networkName

            visible: row.hidden
            x: Theme.padding
            y: menuBox.rowHeight + Theme.baseMargin
            width: parent.width - 2 * Theme.padding
            placeholder: "Network name"
            onAccepted: password.input.forceActiveFocus()
          }

          Loader {
            active: row.pairing
            onActiveFocusChanged: if (row.pairing && row.modelData.request?.active) row.hadFocus = activeFocus
            x: Theme.padding
            y: menuBox.rowHeight + Theme.baseMargin
            width: parent.width - 2 * Theme.padding
            sourceComponent: Pairing {
              request: row.modelData.request ?? null
              onReveal: menuBox.reveal(row)
            }
          }

          Row {
            visible: row.networkPrompt
            x: Theme.padding
            y: menuBox.rowHeight + Theme.baseMargin + (row.hidden ? networkName.height + Theme.basePadding : 0)
            width: parent.width - 2 * Theme.padding
            spacing: Theme.basePadding

            TextField {
              id: password

              width: parent.width - connect.width - parent.spacing
              password: true
              placeholder: row.hidden ? "Password, if any" : "Password"
              onAccepted: if (connect.enabled) connect.clicked(Qt.LeftButton)
            }

            Button {
              id: connect

              implicitHeight: 36
              text: "Connect"
              suggested: true
              enabled: row.hidden ? networkName.text !== "" && !Net.hidden?.busy : password.text !== "" && (menuBox.key !== "wifi" || row.modelData.target !== null)
              onClicked: {
                if (row.hidden) Net.connectHidden(networkName.text, password.text);
                else if (menuBox.key === "wifi") Net.submit(row.modelData.ssid, password.text);
                else Net.vpnPassword(row.modelData.key, password.text);
              }
            }
          }
        }
      }
    }

    Item {
      width: 1
      height: foot.visible ? Theme.basePadding : 0
    }

    Rectangle {
      visible: foot.visible
      width: parent.width
      height: 1
      color: Theme.separator
    }

    Item {
      width: 1
      height: foot.visible ? Theme.basePadding : 0
    }

    Column {
      id: foot

      visible: menuBox.footer.length > 0
      width: parent.width

      Repeater {
        model: menuBox.footer

        ListRow {
          required property string modelData

          width: foot.width
          areaName: `action:${modelData}`
          glyph: modelData.endsWith("…") ? Symbols.visibilityOff : Symbols.settings
          title: modelData
          onClicked: menuBox.act(modelData)
        }
      }
    }
  }
}
