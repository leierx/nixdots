pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Bluetooth
import qs.common

Column {
  id: root

  required property var request
  signal reveal()

  objectName: "pair-prompt"
  enabled: BluetoothDevices.current(request)
  readonly property var services: ({
    "1101": "Serial Port", "1105": "Object Push", "1108": "Headset",
    "110a": "Audio Source", "110b": "Audio Sink", "110c": "A/V Remote Control Target",
    "110e": "A/V Remote Control", "1115": "PAN User", "1116": "PAN Network Access Point",
    "111e": "Handsfree", "111f": "Handsfree Audio Gateway", "1124": "Human Interface Device",
    "112f": "Phonebook Access", "1200": "PnP Information"
  })
  readonly property int kind: request?.kind ?? -1
  readonly property bool pin: kind === BluetoothPairingKind.PinCode
  readonly property bool input: pin || kind === BluetoothPairingKind.Passkey
  readonly property bool display: request?.display ?? false
  readonly property bool service: kind === BluetoothPairingKind.ServiceAuthorization
  readonly property bool confirm: kind === BluetoothPairingKind.Confirmation
  readonly property string code: request?.pinCode || String(request?.passkey ?? 0).padStart(6, "0")

  spacing: Theme.basePadding
  function focusPrompt(): void {
    if (!root.enabled) return;
    (root.input ? field.input : dismiss).forceActiveFocus();
    root.reveal();
  }

  onRequestChanged: {
    field.text = "";
    Qt.callLater(root.focusPrompt);
  }
  Component.onCompleted: Qt.callLater(root.focusPrompt)

  TextField {
    id: field

    objectName: "pair-input"
    visible: root.input
    width: parent.width
    password: root.pin
    placeholder: root.pin ? "PIN" : "Six-digit passkey"
    input.maximumLength: root.pin ? 16 : 6
    input.validator: RegularExpressionValidator {
      regularExpression: root.pin ? /.+/ : /[0-9]{6}/
    }
    onAccepted: if (allow.enabled) BluetoothDevices.submitPairing(root.request, text)
  }

  Text {
    objectName: "pair-message"
    visible: !root.input
    width: parent.width
    height: Theme.menuRowHeight
    verticalAlignment: Text.AlignVCenter
    wrapMode: Text.WrapAnywhere
    maximumLineCount: 2
    elide: Text.ElideRight
    text: {
      if (root.service) {
        const uuid = root.request?.uuid ?? "";
        const match = /^0000([0-9a-f]{4})-0000-1000-8000-00805f9b34fb$/.exec(uuid.toLowerCase());
        return `Allow ${(match && root.services[match[1]]) || uuid}?`;
      }
      if (root.confirm) return `Do the codes match?  ${root.code}`;
      if (!root.display) return "Incoming pairing request";
      const entered = root.request?.entered ?? 0;
      return `Type on the device:  ${root.code}` + (entered > 0 ? `  (${entered}/6)` : "");
    }
    textFormat: Text.PlainText
    font: root.service ? Theme.caption : Theme.numericHeading
    color: Theme.fg
  }

  Row {
    anchors.right: parent.right
    spacing: Theme.basePadding

    Button {
      id: dismiss

      objectName: "pair-dismiss"
      text: root.display && !root.request?.device?.pairing ? "Dismiss" : root.input || root.display ? "Cancel" : "Reject"
      onClicked: {
        if (root.input || root.display) BluetoothDevices.cancelPairing(root.request);
        else BluetoothDevices.rejectPairing(root.request);
      }
    }

    Button {
      id: allow

      objectName: "pair-allow"
      visible: !root.display
      suggested: true
      enabled: !root.input || field.input.acceptableInput && (!root.pin || Net.bytes(field.text) <= 16)
      text: root.input ? "Pair" : root.confirm ? "Confirm" : root.service ? "Allow Service" : "Allow Pairing"
      onClicked: {
        if (root.input) BluetoothDevices.submitPairing(root.request, field.text);
        else BluetoothDevices.acceptPairing(root.request);
      }
    }
  }
}
