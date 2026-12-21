"""BlueZ for qs-test: dbusmock's bluez5 template, with devices that look like real ones.

qs-test drives it through the org.bluez.Mock methods below (`qst bluetooth`).
"""

import json
import time

import dbus
from dbus.lowlevel import MethodCallMessage, MethodReturnMessage

from dbusmock import mockobject
from dbusmock.templates.bluez5 import *  # noqa: F401,F403
from dbusmock.templates import bluez5

BEHAVIOUR = {}
AGENT_LOG = []


def load(mock, parameters):
    bluez5.load(mock, parameters)
    manager = mockobject.objects["/org/bluez"]
    manager.agents = {}
    manager.default_agent = None
    manager.fail_next = False

    def drop(key):
        entry = manager.agents.pop(key, None)
        if not entry:
            raise dbus.exceptions.DBusException("Agent does not exist", name="org.bluez.Error.DoesNotExist")
        entry.cancel()
        if manager.default_agent == key:
            manager.default_agent = next(iter(manager.agents), None)

    @dbus.service.method(bluez5.AGENT_MANAGER_IFACE, in_signature="o", out_signature="", sender_keyword="sender")
    def unregister(manager, path, sender):
        drop((sender, str(path)))

    @dbus.service.method(bluez5.AGENT_MANAGER_IFACE, in_signature="o", out_signature="", sender_keyword="sender")
    def request_default(manager, path, sender):
        key = (sender, str(path))
        if key not in manager.agents:
            raise dbus.exceptions.DBusException("Agent does not exist", name="org.bluez.Error.DoesNotExist")
        manager.default_agent = key

    @dbus.service.method(bluez5.AGENT_MANAGER_IFACE, in_signature="os", out_signature="", sender_keyword="sender")
    def register(manager, path, capability, sender):
        if manager.fail_next or any(owner == sender for owner, _ in manager.agents):
            manager.fail_next = False
            raise dbus.exceptions.DBusException("Agent already registered", name="org.bluez.Error.AlreadyExists")
        key = (sender, str(path))

        def owner_changed(owner):
            if not owner and key in manager.agents:
                drop(key)

        manager.agents[key] = manager.connection.watch_name_owner(sender, owner_changed)
        if manager.default_agent is None:
            manager.default_agent = key

    # AddMethod's wrapper drops dbus-python's sender and async callback keywords.
    manager.methods[bluez5.AGENT_MANAGER_IFACE]["RegisterAgent"] = ("os", "", "", register)
    manager.methods[bluez5.AGENT_MANAGER_IFACE]["UnregisterAgent"] = ("o", "", "", unregister)
    manager.methods[bluez5.AGENT_MANAGER_IFACE]["RequestDefaultAgent"] = ("o", "", "", request_default)
    manager.drop_agent = drop


@dbus.service.method(bluez5.BLUEZ_MOCK_IFACE, in_signature="", out_signature="s")
def GetAgentLog(self):
    return json.dumps(AGENT_LOG)


@dbus.service.method(bluez5.BLUEZ_MOCK_IFACE, in_signature="", out_signature="")
def ClearAgentLog(self):
    AGENT_LOG.clear()


def agent(method, signature, args, reply=None, error=None):
    manager = mockobject.objects["/org/bluez"]
    key = manager.default_agent
    if not key or key not in manager.agents:
        raise dbus.exceptions.DBusException("No agent", name="org.bluez.Error.AuthenticationFailed")
    sender, path = key
    call = MethodCallMessage(sender, path, "org.bluez.Agent1", method)
    if args:
        call.append(*args, signature=signature)
    entry = dict(method=method, device=args[0] if args else None, ok=None, reply=None, signature=None, error_name=None)
    AGENT_LOG.append(entry)

    def answered(message):
        values = message.get_args_list()
        ok = isinstance(message, MethodReturnMessage)
        entry.update(ok=ok, reply=values[0] if values else None, signature=message.get_signature(),
                     error_name=None if ok else message.get_error_name())
        if ok and reply:
            reply(*values)
        elif not ok and error:
            error(dbus.exceptions.DBusException(*values, name=entry["error_name"]))

    manager.connection.send_message_with_reply(call, answered, 60)


@dbus.service.method(bluez5.BLUEZ_MOCK_IFACE, in_signature="", out_signature="")
def ReleaseAgent(self):
    manager = mockobject.objects["/org/bluez"]
    key = manager.default_agent
    agent("Release", "", [])
    manager.drop_agent(key)


@dbus.service.method(bluez5.BLUEZ_MOCK_IFACE, in_signature="", out_signature="")
def FailRegistration(self):
    mockobject.objects["/org/bluez"].fail_next = True


@dbus.service.method(bluez5.DEVICE_IFACE, in_signature="", out_signature="", async_callbacks=("reply", "error"))
def pair(device, reply, error):
    behaviour = BEHAVIOUR[device.path]

    def finish(answer=None, failure=None):
        if device.finish is not finish:
            return
        device.finish = None
        if failure:
            error(failure)
        elif (behaviour == "pin" and answer != "1234") or (behaviour == "passkey" and answer != 42):
            error(dbus.exceptions.DBusException("Authentication Failed", name="org.bluez.Error.AuthenticationFailed"))
        else:
            try:
                bluez5.Pair(device)
            except Exception as exc:
                error(exc)
                return
            reply()

    def fail(exc):
        finish(failure=exc)

    if device.finish:
        error(dbus.exceptions.DBusException("Pairing in progress", name="org.bluez.Error.InProgress"))
        return
    device.finish = finish

    def dispatch():
        if device.finish is not finish:
            return
        try:
            if behaviour in ("pin", "delayed"):
                agent("RequestPinCode", "o", [device.path], finish, fail)
            elif behaviour == "passkey":
                agent("RequestPasskey", "o", [device.path], finish, fail)
            elif behaviour == "confirm":
                agent("RequestConfirmation", "ou", [device.path, 482910], finish, fail)
            elif behaviour == "display":
                agent("DisplayPinCode", "os", [device.path, "0042"], error=fail)
            elif behaviour == "progress":
                agent("DisplayPasskey", "ouq", [device.path, 42, 0], error=fail)
            else:
                finish()
        except Exception as exc:
            fail(exc)

    if behaviour == "delayed":
        device.deliver = dispatch
    else:
        dispatch()


@dbus.service.method(bluez5.BLUEZ_MOCK_IFACE, in_signature="s", out_signature="")
def DeliverPair(self, address):
    device = mockobject.objects["/org/bluez/hci0/dev_" + address.replace(":", "_").upper()]
    deliver = device.deliver
    device.deliver = None
    deliver()


def cancel(device):
    if device.finish:
        device.finish(failure=dbus.exceptions.DBusException("Pairing cancelled", name="org.bluez.Error.AuthenticationCanceled"))


@dbus.service.method(bluez5.BLUEZ_MOCK_IFACE, in_signature="s", out_signature="")
def CompletePair(self, address):
    device = mockobject.objects["/org/bluez/hci0/dev_" + address.replace(":", "_").upper()]
    if not device.finish or BEHAVIOUR[device.path] not in ("display", "progress"):
        raise ValueError("No display pairing")
    device.finish()


@dbus.service.method(bluez5.BLUEZ_MOCK_IFACE, in_signature="ss", out_signature="")
def Incoming(self, address, kind):
    path = "/org/bluez/hci0/dev_" + address.replace(":", "_").upper()

    device = mockobject.objects.get(path)

    def accepted(pin="1234"):
        current = mockobject.objects.get(path)
        if pin == "1234" and current and (device is None or current is device) and not current.paired:
            bluez5.Pair(current)

    if kind == "authorize":
        agent("RequestAuthorization", "o", [path], accepted, None)
    elif kind == "service":
        agent("AuthorizeService", "os", [path, "0000110b-0000-1000-8000-00805f9b34fb"])
    elif kind == "pin":
        agent("RequestPinCode", "o", [path], accepted)
    elif kind == "display":
        agent("DisplayPinCode", "os", [path, "0042"])
    elif kind.startswith("entered:"):
        agent("DisplayPasskey", "ouq", [path, 42, int(kind.split(":")[1])])
    else:
        raise ValueError(kind)


def connect(device):
    behaviour = BEHAVIOUR.get(device.path)
    if behaviour == "slow":
        # The reply held back, as a real link takes a moment: the shell shows it connecting meanwhile.
        time.sleep(1.5)
    if behaviour == "crowded":
        # Announced before the error goes back, as discovery finds one while a connect is under way.
        bluez5.AddDevice(mockobject.objects["/"], device.path.split("/")[3], "11:22:33:44:55:EE", "Soundcore 2")
    if behaviour in ("fail", "crowded"):
        raise dbus.exceptions.DBusException("Page Timeout", name="org.bluez.Error.Failed")
    bluez5.Connect(device)


@dbus.service.method(bluez5.BLUEZ_MOCK_IFACE, in_signature="sssssbbi", out_signature="s")
def AddFullDevice(self, adapter, address, name, icon, behaviour, paired, connected, battery):
    adapter_path = f"/org/bluez/{adapter}"
    if adapter_path not in mockobject.objects:
        raise dbus.exceptions.DBusException(f"Adapter {adapter} does not exist", name=bluez5.BLUEZ_MOCK_IFACE + ".Error")
    path = f"{adapter_path}/dev_" + address.replace(":", "_").upper()
    if path in mockobject.objects:
        raise dbus.exceptions.DBusException(f"Device {address} already exists on adapter {adapter}", name=bluez5.BLUEZ_MOCK_IFACE + ".Error")
    BEHAVIOUR[path] = str(behaviour)
    alias = str(name) if name else str(address).replace(":", "-")
    props = {
        "UUIDs": dbus.Array([], signature="s"),
        "Blocked": dbus.Boolean(False),
        "Connected": dbus.Boolean(bool(connected)),
        "LegacyPairing": dbus.Boolean(False),
        "Paired": dbus.Boolean(bool(paired)),
        "Trusted": dbus.Boolean(False),
        "RSSI": dbus.Int16(-79),
        "Adapter": dbus.ObjectPath(adapter_path),
        "Address": dbus.String(address),
        "Alias": dbus.String(alias),
        "Name": dbus.String(name),
        "Icon": dbus.String(icon),
        "Class": dbus.UInt32(0),
        "Modalias": dbus.String(""),
    }
    self.AddObject(path, bluez5.DEVICE_IFACE, props, [
        ("CancelPairing", "", "", cancel),
        ("Connect", "", "", connect),
        ("ConnectProfile", "s", "", ""),
        ("Disconnect", "", "", bluez5.Disconnect),
        ("DisconnectProfile", "s", "", ""),
    ])
    device = mockobject.objects[path]
    device.finish = None
    device.methods[bluez5.DEVICE_IFACE]["Pair"] = ("", "", "", pair)
    device.paired = bool(paired)
    device.connected = bool(connected)
    if battery >= 0:
        device.AddProperties("org.bluez.Battery1", {"Percentage": dbus.Byte(battery)})
    # One InterfacesAdded with the final state avoids a PropertiesChanged race before clients add a match rule.
    self.object_manager_emit_added(path)
    return path


@dbus.service.method(bluez5.BLUEZ_MOCK_IFACE, in_signature="ss", out_signature="")
def RemoveFullDevice(self, adapter, address):
    path = f"/org/bluez/{adapter}/dev_" + address.replace(":", "_").upper()
    cancel(mockobject.objects[path])
    BEHAVIOUR.pop(path, None)
    bluez5.RemoveDevice(mockobject.objects[f"/org/bluez/{adapter}"], path)


# The stock template's discovery needs a filter set first; BlueZ's does not.
def discovery(adapter, on):
    adapter.props[bluez5.ADAPTER_IFACE]["Discovering"] = dbus.Boolean(on)
    adapter.EmitSignal(dbus.PROPERTIES_IFACE, "PropertiesChanged", "sa{sv}as", [bluez5.ADAPTER_IFACE, dbus.Dictionary({"Discovering": dbus.Boolean(on)}, signature="sv"), dbus.Array([], signature="s")])


@dbus.service.method(bluez5.BLUEZ_MOCK_IFACE, in_signature="ss", out_signature="s")
def AddAdapter(self, device_name, system_name):
    path = bluez5.AddAdapter(self, device_name, system_name)
    adapter = mockobject.objects[path]
    adapter.AddMethods(bluez5.ADAPTER_IFACE, [
        ("StartDiscovery", "", "", lambda adapter: discovery(adapter, True)),
        ("StopDiscovery", "", "", lambda adapter: discovery(adapter, False)),
    ])
    return path
