pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs.common
import qs.nix
import "names.js" as Names

Singleton {
  id: root

  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property bool present: adapter !== null
  readonly property bool on: adapter?.enabled ?? false
  // While someone looks at the list: discovery keeps the radio busy.
  property bool scanning: false
  // Nameless devices nearby are only addresses, which nobody picks from a list.
  readonly property var devices: (adapter?.devices.values ?? []).filter(device => device.paired || device.connected || Names.clean(device.deviceName) !== "").sort((a, b) => rank(b) - rank(a) || Names.clean(a.name).localeCompare(Names.clean(b.name), undefined, { numeric: true }))
  readonly property var connected: devices.filter(device => device.connected)
  // What went wrong with each, by D-Bus path, until it is tried again.
  property var failures: ({})
  // Paired here and to be connected once it is.
  property var pairing: []
  // Seen connecting, so going back to disconnected is a failure.
  property var connecting: []
  readonly property var paths: (adapter?.devices.values ?? []).map(device => device.dbusPath)

  // One gone mid-way and back is no longer ours: another tool may pair it.
  onPathsChanged: {
    root.pairing = root.pairing.filter(path => root.paths.includes(path));
    root.connecting = root.connecting.filter(path => root.paths.includes(path));
    for (const path of Object.keys(root.failures)) {
      if (!root.paths.includes(path)) root.setFailure(path, "");
    }
  }

  readonly property alias pairingRequest: agent.activeRequest
  readonly property bool registered: agent.registered
  property alias requestTimeout: agent.requestTimeout

  BluetoothAgent {
    id: agent

    enabled: root.present && root.on
    capability: BluetoothAgentCapability.KeyboardDisplay
    defaultAgent: true
  }

  function current(request: var): bool {
    return !!request?.active && request === root.pairingRequest;
  }

  function submitPairing(request: var, code: string): void {
    if (!root.current(request)) return;
    if (request.kind === BluetoothPairingKind.PinCode) request.submitPin(code);
    else if (request.kind === BluetoothPairingKind.Passkey) request.submitPasskey(Number(code));
  }

  function acceptPairing(request: var): void {
    if (root.current(request)) request.accept();
  }

  function rejectPairing(request: var): void {
    if (root.current(request)) request.reject();
  }

  function cancelPairing(request: var): void {
    if (!root.current(request)) return;
    const device = request.device;
    root.pairing = root.pairing.filter(path => path !== request.devicePath);
    if (device?.pairing && !device.paired) device.cancelPair();
    if (request.display) request.dismiss();
    else request.cancel();
  }

  function abandonPairing(): void {
    root.cancelPairing(root.pairingRequest);
    const attempts = root.pairing;
    root.pairing = [];
    for (const device of root.adapter?.devices.values ?? []) {
      if (device.pairing && !device.paired && attempts.includes(device.dbusPath)) device.cancelPair();
    }
  }

  function rank(device: var): int {
    return device.connected ? 2 : device.paired ? 1 : 0;
  }

  function name(device: var): string {
    return Names.clean(device.name) || device.address;
  }

  function toggle(): void {
    if (root.on) root.abandonPairing();
    if (root.adapter) root.adapter.enabled = !root.adapter.enabled;
  }

  function setFailure(path: string, message: string): void {
    const next = Object.assign({}, root.failures);
    if (message) next[path] = message;
    else delete next[path];
    root.failures = next;
  }

  // What a click on its row does: nothing while it connects or disconnects, which Quickshell cannot cancel.
  function busy(device: var): bool {
    return device.state === BluetoothDeviceState.Connecting || device.state === BluetoothDeviceState.Disconnecting;
  }

  function choose(device: var): void {
    if (root.busy(device)) return;
    root.setFailure(device.dbusPath, "");
    if (device.pairing && !device.paired) {
      root.pairing = root.pairing.filter(path => path !== device.dbusPath);
      device.cancelPair();
    } else if (device.connected) {
      device.disconnect();
    } else if (device.paired) {
      device.connect();
    } else {
      root.pairing = [...root.pairing.filter(path => path !== device.dbusPath), device.dbusPath];
      device.pair();
    }
  }

  function settings(): void {
    Panels.close();
    Detached.run(["wezterm", "start", "--", "bluetui"], "");
  }

  // Material Design Icons by the freedesktop icon BlueZ names the device with.
  function glyph(device: var): string {
    const icon = device.icon ?? "";
    if (/headset|headphone/.test(icon)) return Symbols.headphones;
    if (/keyboard/.test(icon)) return Symbols.keyboard;
    if (/mouse|tablet/.test(icon)) return Symbols.mouse;
    if (/phone/.test(icon)) return Symbols.phone;
    if (/audio|speaker|card/.test(icon)) return Symbols.speaker;
    return Symbols.devices;
  }

  // What a row says beside the name while something is under way or went wrong; the charge and the link are drawn.
  function note(device: var): string {
    if (root.failures[device.dbusPath]) return root.failures[device.dbusPath];
    if (device.pairing) return "Pairing…";
    if (device.state === BluetoothDeviceState.Connecting) return "Connecting…";
    if (device.state === BluetoothDeviceState.Disconnecting) return "Disconnecting…";
    return "";
  }

  Binding {
    target: root.adapter
    property: "discovering"
    value: root.scanning && root.on
    when: root.adapter !== null && root.on
  }

  Instantiator {
    model: ScriptModel {
      values: root.adapter?.devices.values ?? []
    }

    Connections {
      id: watch

      required property var modelData

      target: watch.modelData

      function onPairedChanged(): void {
        if (!watch.modelData.paired || !root.pairing.includes(watch.modelData.dbusPath)) return;
        root.pairing = root.pairing.filter(path => path !== watch.modelData.dbusPath);
        // So it comes back by itself next time, as any pairing dialog does.
        watch.modelData.trusted = true;
        // A classic device brings its link up while it pairs.
        if (!watch.modelData.connected && watch.modelData.state !== BluetoothDeviceState.Connecting) watch.modelData.connect();
      }

      function onPairingChanged(): void {
        if (watch.modelData.pairing || watch.modelData.paired || !root.pairing.includes(watch.modelData.dbusPath)) return;
        root.pairing = root.pairing.filter(path => path !== watch.modelData.dbusPath);
        root.setFailure(watch.modelData.dbusPath, "Pairing failed");
      }

      function onStateChanged(): void {
        const path = watch.modelData.dbusPath;
        const was = root.connecting.includes(path);
        if (watch.modelData.state === BluetoothDeviceState.Connected) root.setFailure(path, "");
        if (watch.modelData.state === BluetoothDeviceState.Connecting) {
          if (!was) root.connecting = [...root.connecting, path];
        } else if (was && (watch.modelData.state === BluetoothDeviceState.Connected || watch.modelData.state === BluetoothDeviceState.Disconnected)) {
          root.connecting = root.connecting.filter(other => other !== path);
          if (watch.modelData.state === BluetoothDeviceState.Disconnected) root.setFailure(path, "Couldn't connect");
        }
      }
    }
  }
}
