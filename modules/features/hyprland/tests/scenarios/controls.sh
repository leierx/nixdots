export QS_TEST_MONITORS="DP-1:1920x1080:1"

open() {
  qst ipc panels open controls:DP-1 > /dev/null
  qst wait '.panel == "controls:DP-1"'
  if [ -n "${1:-}" ]; then
    qst click "ControlsPanel:menu:$1"
    qst wait ".controls.menu == \"$1\""
  fi
}

# The center, where the player's card is.
center() {
  qst ipc panels open center > /dev/null
  qst wait '.panel == "center:DP-1"'
}

# The bar's status button, the last on the bar that asks for a hand while there is no tray.
status_button() {
  qst areas 'BarWindow' | awk -F'\t' '$6 == "true" && $1 > 1500 { x = $1; y = $2 } END { print x, y }'
}

qst case "the bar's button, SUPER+A and Escape open and close the centre; the wheel is the volume's, and a right click does nothing"
read -r x y < <(status_button)
qst click left "$x" "$y"
qst wait '.panel == "controls:DP-1"'
qst key Escape
qst wait '.panel == ""'
qst key super+a
qst wait '.panel == "controls:DP-1"'
qst key super+a
qst wait '.panel == ""'
qst pointer "$x" "$y"
qst wheel -2
# Onto the 5 % marks: 64, 70, 75.
qst wait '.volume.percent == 75'
qst click right "$x" "$y"
qst stays '(.volume.muted | not) and .panel == ""' 0.5

qst case "every pill the machine has, and only those"
qst wait '[.controls.toggles[].key] == ["wired:enp8s0", "wifi", "vpn", "bluetooth", "night", "caffeine"]' 10
qst bluetooth adapter remove
qst wait '[.controls.toggles[].key] == ["wired:enp8s0", "wifi", "vpn", "night", "caffeine"]'
qst network device remove wlp5s0
qst network device remove enp8s0
qst wait '[.controls.toggles[].key] == ["vpn", "night", "caffeine"]'

qst case "without NetworkManager one dim pill says so, and the pills come back with it"
open
qst network stop
qst wait '.controls.toggles[0] == { key: "network", subtitle: "Not available", on: false, unavailable: true }' 10
qst network start
qst wait '.controls.toggles[0].key == "wired:enp8s0" and (.controls.vpns | length) == 1' 10
qst stays '.panel == "controls:DP-1"' 0.5

QS_TEST_NETWORK=none QS_TEST_BLUETOOTH=none qst case "a machine with neither NetworkManager nor BlueZ"
qst expect 'Could not find an available backend'
qst expect 'DBusObjectManagerInterface for "org\.bluez"'
open
qst wait '[.controls.toggles[].key] == ["network", "night", "caffeine"]'
qst click ControlsPanel:pill:network
qst stays '.controls.toggles[0].unavailable and .panel == "controls:DP-1"' 0.5

qst case "a saved network connects on a click, and disconnects on the next"
open wifi
qst wait '.controls.network.scanning and (.controls.network.networks | length) == 3'
qst click ControlsPanel:row:Pixel_7128
qst wait '.controls.network.connected == "Pixel_7128"'
qst click ControlsPanel:row:Pixel_7128
qst wait '.controls.network.connected == null'

qst case "a new secured network asks in its row: a wrong password asks again, the right one connects"
open wifi
qst wait '.controls.network.networks | index("Hvit_Monster")'
qst click ControlsPanel:row:Hvit_Monster
qst wait '.controls.network.asking == "Hvit_Monster"'
qst type wrong
qst key Return
qst wait '.controls.network.askError == "Wrong password" and (.controls.network.known | index("Hvit_Monster"))'
qst key ctrl+a
qst type monster
qst key Return
qst wait '.controls.network.connected == "Hvit_Monster" and .controls.network.asking == null and .controls.network.created == []'

qst case "giving up on a password that never worked takes the profile it left behind with it"
open wifi
qst wait '.controls.network.networks | index("Hvit_Monster")'
qst click ControlsPanel:row:Hvit_Monster
qst wait '.controls.network.asking == "Hvit_Monster"'
qst type wrong
qst key Return
qst wait '.controls.network.askError == "Wrong password"'
qst click ControlsPanel:row:Hvit_Monster
qst wait '.controls.network.asking == null and (.controls.network.known | index("Hvit_Monster") | not)'
qst x nmcli -t -f NAME connection show | grep -qx Hvit_Monster && { echo "the profile stayed"; exit 1; }
qst stays '.panel == "controls:DP-1"' 0.3

qst case "the centre shut while a new network's password is tried keeps the profile it connects with"
qst network delay 1500
open wifi
qst wait '.controls.network.networks | index("Hvit_Monster")'
qst click ControlsPanel:row:Hvit_Monster
qst wait '.controls.network.asking == "Hvit_Monster"'
qst type monster
qst key Return
qst key Escape Escape
qst wait '.panel == ""'
qst wait '.controls.network.connected == "Hvit_Monster" and (.controls.network.known | index("Hvit_Monster")) and .controls.network.created == []' 10

qst case "the centre shut while a wrong password is tried takes the profile with it, and the row says why"
qst network delay 1500
open wifi
qst wait '.controls.network.networks | index("Hvit_Monster")'
qst click ControlsPanel:row:Hvit_Monster
qst wait '.controls.network.asking == "Hvit_Monster"'
qst type wrong
qst key Return
qst key Escape Escape
qst wait '.panel == ""'
qst wait '.controls.network.failures.Hvit_Monster == "Wrong password" and (.controls.network.known | index("Hvit_Monster") | not) and .controls.network.created == [] and .controls.network.asking == null' 10

qst case "Left and Right in a password field move its cursor, not the keyboard's place in the centre"
open wifi
qst wait '.controls.network.networks | index("Hvit_Monster")'
qst click ControlsPanel:row:Hvit_Monster
qst wait '.controls.network.asking == "Hvit_Monster"'
qst type ab
qst key Right Left Left Left
qst type x
qst wait '.field == "xab"'

qst case "a network leaving while its password is typed keeps the row and what was typed"
open wifi
qst wait '.controls.network.networks | index("Hvit_Monster")'
qst click ControlsPanel:row:Hvit_Monster
qst wait '.controls.network.asking == "Hvit_Monster"'
qst type half
qst network wifi remove Hvit_Monster
qst wait '(.controls.network.networks | index("Hvit_Monster") | not) and .controls.network.asking == "Hvit_Monster"'
qst stays '.controls.network.asking == "Hvit_Monster"' 1

qst case "a hidden network is asked for by name: a wrong password says so with what was typed and leaves no profile, the right one connects and saves it hidden"
qst network wifi add Skjult 70 wpa2 hemmelig
qst network wifi hide Skjult
open wifi
qst wait '.controls.network.scanning and (.controls.network.networks | index("Skjult") | not)'
qst click "ControlsPanel:action:Connect to Hidden Network…"
qst wait '.controls.network.hidden == { ssid: "", error: null, busy: false }'
qst type Skjult
qst key Return
qst type feilpassord
qst key Return
qst wait '.controls.network.hidden == { ssid: "Skjult", error: "Wrong password", busy: false } and .field == "feilpassord"' 10
qst wait '(.controls.network.known | index("Skjult") | not) and .controls.network.created == []'
qst key ctrl+a
qst type hemmelig
qst key Return
qst wait '.controls.network.connected == "Skjult" and .controls.network.hidden == null and .controls.network.created == []' 10
qst network dump | jq -e '[.profiles[] | select(.ssid == "Skjult")] | length == 1 and all(.hidden and .psk == "hemmelig" and .security == "wpa2")' > /dev/null || { qst network dump; echo "the profile is not the hidden network's"; exit 1; }

qst case "a hidden open network connects without a password; a name past 32 bytes is refused in the prompt; one not there is not found, and the centre shut while it is tried takes the prompt and the profile"
qst network wifi add Usynlig 50 open ""
qst network wifi hide Usynlig
open wifi
qst click "ControlsPanel:action:Connect to Hidden Network…"
qst wait '.controls.network.hidden != null'
qst type "$(printf 'æ%.0s' $(seq 17))"
qst key Return Return
qst wait '.controls.network.hidden.error == "Name too long"'
qst stays '(.controls.network.known | length) == 1' 0.5
qst key ctrl+a
qst type Usynlig
qst key Return Return
qst wait '.controls.network.connected == "Usynlig" and .controls.network.hidden == null' 10
qst network delay 1500
qst click ControlsPanel:row:Usynlig
qst wait '.controls.network.connected == null'
# As the previous prompt folds away, Network Settings slides through the next click's coordinates.
qst stays '.controls.network.connected == null and .controls.network.hidden == null' 0.5
qst click "ControlsPanel:action:Connect to Hidden Network…"
qst wait '.controls.network.hidden != null'
qst type Borte
qst key Return Return
qst wait '.controls.network.hidden.error == "Not found" and (.controls.network.known | index("Borte") | not) and .controls.network.created == []' 10
qst key Return
qst wait '.controls.network.hidden.busy and (.controls.network.known | index("Borte"))'
qst key Escape Escape
qst wait '.panel == "" and .controls.network.hidden == null'
qst wait '(.controls.network.known | index("Borte") | not) and .controls.network.created == [] and .controls.network.failures.Borte == "Couldn'\''t connect"' 10

qst case "two Wi-Fi cards: each card's networks under its name, a password asked for on the row clicked, and the pill names both connections"
qst network device add wlan1 wifi
open wifi
qst wait '.controls.network.cards == ["wlp5s0", "wlan1"] and .controls.open.first == ["wlp5s0", "Pixel_7128", "Hvit_Monster", "Kaffebrenneriet Gjest", "wlan1"]'
read -r x y < <(qst areas ControlsPanel | awk -F'\t' '$3 ~ /row:Hvit_Monster$/ { n++; if (n == 2) print $1, $2 }')
qst click left "$x" "$y"
qst wait '.controls.network.asking == "Hvit_Monster" and .controls.network.askingOn == "wlan1" and .focused == "ControlsPanel/QQuickTextInput"'
qst type monster
qst key Return
qst wait '.controls.network.connected == "Hvit_Monster"' 10
qst click ControlsPanel:row:Pixel_7128
qst wait '[.controls.toggles[] | select(.key == "wifi") | .subtitle] | . == ["Pixel_7128, Hvit_Monster"] or . == ["Hvit_Monster, Pixel_7128"]' 10
qst network device remove wlp5s0
qst wait '.controls.network.cards == ["wlan1"] and .controls.open.first == ["Hvit_Monster", "Pixel_7128", "Kaffebrenneriet Gjest"]'

qst case "an open network connects at once; Wi-Fi off empties the list and turns the pill grey"
open wifi
qst wait '.controls.network.networks | index("Kaffebrenneriet Gjest")'
qst click "ControlsPanel:row:Kaffebrenneriet Gjest"
qst wait '.controls.network.connected == "Kaffebrenneriet Gjest"'
qst click ControlsPanel:pill:wifi
qst wait '(.controls.network.wifiOn | not) and .controls.network.networks == [] and (.controls.toggles | map(select(.key == "wifi"))[0].on) == false'
qst click ControlsPanel:pill:wifi
qst wait '.controls.network.wifiOn and (.controls.network.networks | length) == 3' 10

qst case "the hardware switch: the pill says so and takes no click"
open
qst network switch off
qst wait '.controls.toggles | map(select(.key == "wifi"))[0] | .unavailable and .subtitle == "Off by switch"'
qst click ControlsPanel:pill:wifi 2> /dev/null || true
qst stays '(.controls.network.wifiOn | not)' 0.5
qst network switch on
qst wait '.controls.network.wifiOn'

qst case "a captive portal: a notification and the connected row offer to sign in, which opens the browser"
qst network up Pixel_7128
qst wait '.controls.network.connected == "Pixel_7128"'
qst network connectivity portal
qst wait '.controls.network.portal and any(.history[]; .summary == "Sign In to Network")'
open wifi
qst wait '.controls.toggles | map(select(.key == "wifi"))[0].subtitle == "Sign in to network"'
qst click ControlsPanel:sign-in
qst wait '.panel == ""'
qst actions | grep -q 'xdg-open http://neverssl.com/' || { qst actions; echo "the portal was not opened"; exit 1; }
qst network connectivity full
qst wait '(.controls.network.portal | not)'
# Online again, its card goes with the portal.
qst wait 'all(.history[]; .summary != "Sign In to Network")'

qst case "a portal blocking DNS over TLS reads as no internet: Sign In takes the network's own DNS for the connection, the profile's again once online"
qst network up Pixel_7128
qst wait '.controls.network.connected == "Pixel_7128"'
qst network connectivity limited
open wifi
qst wait '.controls.network.signIn'
qst click ControlsPanel:sign-in
qst wait '.panel == "" and .controls.network.relaxed != null'
qst actions | grep -q 'nmcli device modify .* ipv4.ignore-auto-dns no .* connection.dns-over-tls no' || { qst actions; echo "the connection kept its DNS"; exit 1; }
qst actions | grep -q 'xdg-open http://neverssl.com/' || { qst actions; echo "the portal was not opened"; exit 1; }
# Resolving now, it shows as the portal it is; the browser is on it already, so no card.
qst network connectivity portal
qst stays 'all(.history[]; .summary != "Sign In to Network")' 1
qst network connectivity full
qst wait '.controls.network.relaxed == null'
qst actions | grep -q 'nmcli device reapply' || { qst actions; echo "the profile's DNS was not put back"; exit 1; }

qst case "a shell restarted mid-sign-in still puts the profile's DNS back once online"
qst network up Pixel_7128
qst wait '.controls.network.connected == "Pixel_7128"'
qst network connectivity limited
open wifi
qst wait '.controls.network.signIn'
qst click ControlsPanel:sign-in
qst wait '.panel == "" and .controls.network.relaxed != null'
qst restart > /dev/null
qst wait '.controls.network.relaxed != null'
qst actions | grep -q 'nmcli device reapply' && { qst actions; echo "put back before online"; exit 1; }
qst network connectivity full
qst wait '.controls.network.relaxed == null'
qst actions | grep -q 'nmcli device reapply' || { qst actions; echo "the profile's DNS was not put back"; exit 1; }

qst case "a VPN goes down and up on a click, and the pill takes them all"
open vpn
qst click ControlsPanel:row:wg0
qst wait '.controls.vpns == [{ name: "wg0", active: false, busy: null }]'
qst click ControlsPanel:row:wg0
qst wait '.controls.vpns == [{ name: "wg0", active: true, busy: null }]' 10
qst click ControlsPanel:pill:vpn
qst wait '.controls.vpns == [{ name: "wg0", active: false, busy: null }]'

qst case "a VPN clicked while another comes up leaves that one's nmcli running"
qst network profile vpn Office
qst network delay 1500
open vpn
qst wait '(.controls.vpns | length) == 2'
qst click ControlsPanel:row:Office
qst wait '.controls.vpns | map(select(.name == "Office"))[0].busy == "up"'
qst click ControlsPanel:row:wg0
qst wait '.controls.vpns == [{ name: "Office", active: true, busy: null }, { name: "wg0", active: false, busy: null }]' 10
[ "$(qst actions | grep -c 'connection up')" = 1 ] || { qst actions; echo "the first nmcli was started again"; exit 1; }

qst case "the pill takes two VPNs down at once"
qst network profile vpn Office
qst network up Office
open vpn
qst wait '(.controls.vpns | length) == 2 and (.controls.vpns | all(.active))'
qst click ControlsPanel:pill:vpn
qst wait '(.controls.vpns | length) == 2 and (.controls.vpns | all(.active == false and .busy == null))' 10

qst case "a VPN wanting a password asks in its row, and comes up with it"
qst network profile vpn Office
qst network vpn Office secrets
open vpn
qst wait '(.controls.vpns | length) == 2'
qst click ControlsPanel:row:Office
qst wait '.controls.vpnAsking != null' 10
qst type hunter2
qst key Return
qst wait '.controls.vpns | map(select(.name == "Office"))[0].active' 10
qst actions | grep -q 'passwd-file /dev/stdin' || { qst actions; echo "the password did not go through passwd-file"; exit 1; }

qst case "a VPN that fails flips back and says why"
qst network profile vpn Broken
qst network vpn Broken fail
open vpn
qst wait '(.controls.vpns | length) == 2'
qst click ControlsPanel:row:Broken
qst wait 'any(.history[]; .summary == "Broken Failed to Connect")' 10
qst wait '.controls.vpns | map(select(.name == "Broken"))[0] | .active == false and .busy == null'

qst case "a VPN action whose nmcli cannot start fails instead of staying Connecting…"
qst network profile vpn Office
open vpn
qst wait '(.controls.vpns | map(select(.name == "Office")) | length) == 1'
qst fail nmcli missing
qst expect 'Process failed to start, likely because the binary could not be found'
qst click ControlsPanel:row:Office
qst wait 'any(.history[]; .summary == "Office Failed to Connect")' 10
qst wait '(.controls.vpns | map(select(.name == "Office"))[0].busy) == null'
qst fail nmcli off

qst case "a profile list cut short shows no VPN made of the record before it"
qst fail nmcli "say=$(printf '00000000-0000-4000-8000-00000000000a:vpn:no::Listed\n00000000-0000-4000-8000-000000000003:wireguard:yes:activated:wg0\n00000000-0000-4000-8000-000000000009:vpn:no')" '*UUID,TYPE,ACTIVE,STATE,NAME*'
# Any change has the shell list the profiles again.
qst network profile vpn Office
qst wait 'any(.controls.vpns[]; .name == "Listed")'
qst stays '.controls.vpns == [{ name: "Listed", active: false, busy: null }, { name: "wg0", active: true, busy: null }]' 2

qst case "a profile list that hangs is stopped, and the VPNs listed before it stay"
open vpn
qst wait '.controls.vpns == [{ name: "wg0", active: true, busy: null }]'
qst fail nmcli hang '*UUID,TYPE,ACTIVE,STATE,NAME*'
qst network profile vpn Office
# Past its 10 s deadline.
qst stays '.controls.vpns == [{ name: "wg0", active: true, busy: null }] and .controls.network.running' 12
qst fail nmcli off
qst network profile vpn Home
qst wait '[.controls.vpns[].name] == ["Home", "Office", "wg0"]'

qst case "a network dropped mid-sign-in and joined again is signed in to afresh: its portal gets a card, and Sign In takes its own DNS again"
qst network up Pixel_7128
qst wait '.controls.network.connected == "Pixel_7128"'
qst network connectivity limited
open wifi
qst wait '.controls.network.signIn'
qst click ControlsPanel:sign-in
qst wait '.panel == "" and .controls.network.relaxed != null'
qst network switch off
qst wait '.controls.network.connected == null and .controls.network.relaxed == null' 10
qst network switch on
qst network up Pixel_7128
qst wait '.controls.network.connected == "Pixel_7128"' 10
qst network connectivity portal
qst wait 'any(.history[]; .summary == "Sign In to Network")'
qst network connectivity limited
open wifi
qst wait '.controls.network.signIn'
qst click ControlsPanel:sign-in
qst wait '.panel == "" and .controls.network.relaxed != null'
[ "$(qst actions | grep -c 'nmcli device modify')" = 2 ] || { qst actions; echo "the rejoined connection kept its DNS"; exit 1; }

qst case "a WPA password NetworkManager would refuse is refused in the row, new or saved, and leaves no profile; a wrong one long enough is a wrong password"
qst network wifi add Kafe 60 wpa2 kaffekopp
open wifi
qst wait '.controls.network.networks | index("Kafe")'
qst click ControlsPanel:row:Kafe
qst wait '.controls.network.asking == "Kafe"'
qst type kaffe
qst key Return
qst wait '.controls.network.askError == "Password too short" and .field == "kaffe" and .controls.network.created == []'
qst stays '.controls.network.known | index("Kafe") | not' 0.5
qst key ctrl+a
qst type feilpassord
qst key Return
qst wait '.controls.network.askError == "Wrong password" and (.controls.network.known | index("Kafe"))'
# Saved now: NetworkManager's Update would refuse these.
qst key ctrl+a
qst type kaffe
qst key Return
qst wait '.controls.network.askError == "Password too short"'
qst key ctrl+a
qst type "$(printf 'k%.0s' $(seq 64))"
qst key Return
qst wait '.controls.network.askError == "Password too long"'
qst key ctrl+a
qst type kaffekopp
qst key Return
qst wait '.controls.network.connected == "Kafe" and .controls.network.asking == null and .controls.network.created == []'

qst case "a hidden network's password NetworkManager would refuse is refused in the prompt before any profile is made"
qst network wifi add Skjult 70 wpa2 hemmelig
qst network wifi hide Skjult
open wifi
qst click "ControlsPanel:action:Connect to Hidden Network…"
qst wait '.controls.network.hidden == { ssid: "", error: null, busy: false }'
qst type Skjult
qst key Return
qst type feil
qst key Return
qst wait '.controls.network.hidden == { ssid: "Skjult", error: "Password too short", busy: false } and .field == "feil"'
qst stays '(.controls.network.known | index("Skjult") | not) and .controls.network.created == []' 0.5
qst x nmcli -t -f NAME connection show | grep -qx Skjult && { echo "a profile was made"; exit 1; }
qst key ctrl+a
qst type hemmelig
qst key Return
qst wait '.controls.network.connected == "Skjult" and .controls.network.hidden == null' 10

qst case "a hidden network named as one in view joins once NetworkManager offers its new profile, however late"
qst network lag 1000
open wifi
qst wait '.controls.network.networks | index("Kaffebrenneriet Gjest")'
qst click "ControlsPanel:action:Connect to Hidden Network…"
qst wait '.controls.network.hidden != null'
qst type "Kaffebrenneriet Gjest"
qst key Return Return
qst wait '.controls.network.connected == "Kaffebrenneriet Gjest" and .controls.network.hidden == null' 10

qst case "the hidden network's prompt keeps what was typed as a network named hidden leaves"
qst network wifi add hidden 10 open ""
open wifi
qst wait '.controls.network.networks | index("hidden")'
qst click "ControlsPanel:action:Connect to Hidden Network…"
qst wait '.controls.network.hidden != null'
qst type Skjult
qst wait '.field == "Skjult"'
qst network wifi remove hidden
qst wait '.controls.network.networks | index("hidden") | not'
qst stays '.field == "Skjult" and .controls.network.hidden != null' 1

qst case "a WEP network goes to Network Settings, as the row can only ask for WPA's key"
qst network wifi add Gammel 50 wep ""
open wifi
qst wait '.controls.network.networks | index("Gammel")'
qst click ControlsPanel:row:Gammel
qst wait '.panel == "" and .controls.network.asking == null'
for _ in $(seq 20); do qst actions | grep -q 'nm-connection-editor --create --type=802-11-wireless' && break; sleep 0.1; done # sleep: the launch is logged by a process the shell detached
qst actions | grep -q 'nm-connection-editor --create --type=802-11-wireless' || { qst actions; echo "Network Settings was not opened"; exit 1; }

qst case "a new headset pairs, is trusted and connects in one click; a Bluetooth PIN can be retried after a wrong answer"
qst bluetooth add 11:22:33:44:55:01 "WH-1000XM4" audio-headset ok
qst bluetooth add 11:22:33:44:55:02 "Keychron K3" input-keyboard pin
qst bluetooth add 11:22:33:44:55:03 ""
qst expect 'Failed to pair'
open bluetooth
qst wait '.controls.bluetooth.scanning and (.controls.bluetooth.devices | length) == 2'
qst click ControlsPanel:row:WH-1000XM4
qst wait '.controls.bluetooth.devices | map(select(.name == "WH-1000XM4"))[0] | .paired and .trusted and .connected'
qst click "ControlsPanel:row:Keychron K3"
qst wait '.controls.bluetooth.request.address == "11:22:33:44:55:02" and .controls.bluetooth.request.focused and .field == ""'
qst type 4321
qst key Return
qst wait '.controls.bluetooth | .request == null and any(.devices[]; .name == "Keychron K3" and .note == "Pairing failed" and (.paired | not))'
qst click "ControlsPanel:row:Keychron K3"
qst wait '.controls.bluetooth.request.focused and .field == ""'
qst type 1234
qst click ControlsPanel:pair-allow
qst wait '.controls.bluetooth | .request == null and any(.devices[]; .name == "Keychron K3" and .paired and .trusted and .connected)'
qst click ControlsPanel:row:WH-1000XM4
qst wait '(.controls.bluetooth.devices | map(select(.name == "WH-1000XM4"))[0].connected) == false'
qst ipc panels close > /dev/null
qst wait '(.controls.bluetooth.scanning | not)'

qst case "Bluetooth passkeys take six digits and Return; closing the centre cancels an unanswered request"
qst bluetooth add 11:22:33:44:55:04 Keyboard input-keyboard passkey
open bluetooth
qst expect 'Failed to pair.*Pairing cancelled'
qst click ControlsPanel:row:Keyboard
qst wait '.controls.bluetooth.request.focused and .field == ""'
qst type 123
qst ipc panels close > /dev/null
qst wait '.panel == "" and .controls.bluetooth.request == null and .controls.bluetooth.devices[0].note == null'
open bluetooth
qst click ControlsPanel:row:Keyboard
qst wait '.controls.bluetooth.request.focused and .field == ""'
qst type 00a004
qst key Return
qst wait '.field == "00004" and .controls.bluetooth.request.focused'
qst type 2
qst key Return
qst wait '.controls.bluetooth | .request == null and (.devices[0] | .connected and .paired and .trusted)'
qst bluetooth agent-log wait '.[-1] | .method == "RequestPasskey" and .signature == "u" and .reply == 42 and .ok'

qst case "Bluetooth authorization never accepts a stray Space or Return"
qst wait '.controls.bluetooth.registered'
for key in space Return; do
  qst bluetooth incoming 11:22:33:44:55:08 authorize
  qst wait '.controls.bluetooth.request.dismissFocused'
  qst key "$key"
  qst wait '.controls.bluetooth.request == null'
done
qst bluetooth incoming 11:22:33:44:55:08 service
qst wait '.controls.bluetooth.request.dismissFocused'
qst key Return
qst bluetooth agent-log wait 'map(.method) == ["RequestAuthorization", "RequestAuthorization", "AuthorizeService"] and all(.error_name == "org.bluez.Error.Rejected")'

qst case "Bluetooth confirmation can be rejected or accepted"
qst bluetooth add 11:22:33:44:55:05 Phone phone confirm
open bluetooth
qst expect 'Failed to pair.*Rejected'
qst click ControlsPanel:row:Phone
qst wait '.controls.bluetooth.request.passkey == 482910 and .controls.bluetooth.request.shown'
qst wait '.controls.bluetooth.request.dismissFocused'
qst key Return
qst wait '.controls.bluetooth | .request == null and .devices[0].note == "Pairing failed"'
qst click ControlsPanel:row:Phone
qst wait '.controls.bluetooth.request.passkey == 482910 and .controls.bluetooth.request.shown'
qst click ControlsPanel:pair-allow
qst wait '.controls.bluetooth | .request == null and (.devices[0] | .connected and .paired and .trusted)'

qst case "Bluetooth displays a PIN or a changing passkey count until cancelled"
qst bluetooth add 11:22:33:44:55:06 Keyboard input-keyboard display
qst bluetooth add 11:22:33:44:55:07 Keypad input-keyboard progress
open bluetooth
qst expect 'Failed to pair.*Pairing cancelled'
qst click ControlsPanel:row:Keyboard
qst wait '.controls.bluetooth.request.pin == "0042" and .controls.bluetooth.request.shown'
qst click ControlsPanel:pair-dismiss
qst wait '.controls.bluetooth | .request == null and .devices[0].note == null'
qst click ControlsPanel:row:Keypad
qst wait '.controls.bluetooth.request | .passkey == 42 and .shown'
qst key Escape
qst wait '.controls.bluetooth | .request == null and .devices[1].note == null'

qst case "Bluetooth display pairing succeeds without Cancel and passkey progress keeps the same prompt"
qst bluetooth add 11:22:33:44:55:06 Keyboard input-keyboard display
qst bluetooth add 11:22:33:44:55:07 Keypad input-keyboard progress
open bluetooth
qst click ControlsPanel:row:Keyboard
qst wait '.controls.bluetooth.request.pin == "0042" and .controls.bluetooth.request.shown'
qst bluetooth complete 11:22:33:44:55:06
qst wait '.controls.bluetooth | .request == null and .devices[0].connected'
qst click ControlsPanel:row:Keypad
qst wait '.controls.bluetooth.request | .entered == 0 and .shown and (.message | contains("000042"))'
request=$(qst state '.controls.bluetooth.request.id')
for n in 2 5; do
  qst bluetooth incoming 11:22:33:44:55:07 "entered:$n"
  qst wait ".controls.bluetooth.request | .entered == $n and (.message | contains(\"000042  ($n/6)\"))"
  [ "$(qst state '.controls.bluetooth.request.id')" = "$request" ] || exit 1
done
qst bluetooth complete 11:22:33:44:55:07
qst wait '.controls.bluetooth | .request == null and all(.devices[]; .connected and .trusted)'
qst bluetooth agent-log wait 'length == 4 and all(.ok and .signature == "")'

qst case "Bluetooth dismissed progress cannot interrupt another device's PIN"
qst wait '.controls.bluetooth.registered'
qst bluetooth incoming 11:22:33:44:55:09 entered:0
qst wait '.controls.bluetooth.request.shown'
qst click ControlsPanel:pair-dismiss
qst wait '.controls.bluetooth.request == null'
qst bluetooth incoming 11:22:33:44:55:10 pin
qst wait '.controls.bluetooth.request.focused'
qst type 12
qst wait '.field == "12"'
qst bluetooth incoming 11:22:33:44:55:09 entered:4
qst bluetooth agent-log wait 'length == 3 and .[2].method == "DisplayPasskey" and .[2].ok'
qst wait '.controls.bluetooth.request.focused and .controls.bluetooth.request.address == "11:22:33:44:55:10" and .field == "12"'
qst type 34
qst key Return
qst bluetooth agent-log wait '.[1].reply == "1234"'
qst bluetooth incoming 11:22:33:44:55:09 display
qst wait '.controls.bluetooth.request.pin == "0042"'

qst case "incoming Bluetooth pairing opens the menu even for an unnamed device and service authorization can be declined"
qst bluetooth add 11:22:33:44:55:08 ""
qst wait '.controls.bluetooth.registered'
qst bluetooth incoming 11:22:33:44:55:08 authorize
qst wait '.panel == "controls:DP-1" and .controls.menu == "bluetooth" and .controls.open.first == ["11:22:33:44:55:08"] and .controls.bluetooth.request.shown'
qst click ControlsPanel:pair-allow
qst wait '.controls.bluetooth | .request == null and .devices[0].paired'
qst bluetooth incoming 11:22:33:44:55:08 service
qst wait '.controls.bluetooth.request | .message == "Allow Audio Sink?" and .shown'
qst click ControlsPanel:pair-dismiss
qst wait '.controls.bluetooth.request == null'
qst bluetooth incoming 11:22:33:44:55:08 service
qst wait '.controls.bluetooth.request.shown'
qst click ControlsPanel:pair-allow
qst wait '.controls.bluetooth.request == null'
qst bluetooth agent-log wait '[.[] | select(.method == "AuthorizeService")] | length == 2 and .[0].error_name == "org.bluez.Error.Rejected" and .[1].ok'

qst case "Bluetooth pairing deadline cancels an unanswered request"
qst bluetooth add 11:22:33:44:55:09 Keyboard input-keyboard pin
qst ipc probe pairingTimeout 0 > /dev/null
qst wait '.controls.bluetooth.timeout == 100'
qst ipc probe pairingTimeout 60000 > /dev/null
qst wait '.controls.bluetooth.timeout == 55000'
qst ipc probe pairingTimeout 1500 > /dev/null
open bluetooth
qst expect 'Failed to pair.*Canceled'
qst click ControlsPanel:row:Keyboard
qst wait '.controls.bluetooth.request.focused'
qst wait '.controls.bluetooth | .request == null and .devices[0].note == "Pairing failed"'
qst bluetooth agent-log wait 'length == 1 and .[0].error_name == "org.bluez.Error.Canceled"'

qst case "Bluetooth gives up on switching menus even before the request arrives and leaves a Wi-Fi password alone"
qst bluetooth add 11:22:33:44:55:09 Keyboard input-keyboard delayed
qst bluetooth add 11:22:33:44:55:10 Phone phone confirm
open bluetooth
qst expect 'Failed to pair.*Pairing cancelled'
qst click ControlsPanel:row:Phone
qst wait '.controls.bluetooth.request.shown'
qst click ControlsPanel:menu:wifi
qst wait '.controls.menu == "wifi" and .controls.bluetooth.request == null'
qst click ControlsPanel:menu:bluetooth
qst wait '.controls.menu == "bluetooth" and .controls.readyRows[0] == "Keyboard"'
qst click ControlsPanel:row:Keyboard
qst wait '.controls.bluetooth.devices[0].note == "Pairing…"'
qst click ControlsPanel:menu:wifi
qst wait '.controls.menu == "wifi" and .controls.bluetooth.devices[0].note == null'
qst bluetooth deliver 11:22:33:44:55:09
qst wait '.controls.menu == "wifi" and .controls.bluetooth.request == null and (.controls.readyRows | index("Hvit_Monster") != null)'
qst click ControlsPanel:row:Hvit_Monster
qst wait '.controls.network.asking == "Hvit_Monster" and .focused == "ControlsPanel/QQuickTextInput"'
qst type keep
qst wait '.field == "keep"'
qst bluetooth incoming 11:22:33:44:55:09 authorize
qst bluetooth agent-log wait 'length == 2 and all(.error_name == "org.bluez.Error.Canceled")'
qst wait '.controls.menu == "wifi" and .field == "keep" and .controls.bluetooth.request == null'

qst case "a paired device that fails to connect says so, though discovery finds another meanwhile"
qst bluetooth add 11:22:33:44:55:04 "JBL Flip" audio-speaker crowded paired
qst expect 'Failed to connect'
open bluetooth
qst wait '.controls.bluetooth.devices | map(select(.name == "JBL Flip"))[0].paired'
qst click "ControlsPanel:row:JBL Flip"
qst wait '(.controls.bluetooth.devices | map(.name) | index("Soundcore 2")) and (.controls.bluetooth.devices | map(select(.name == "JBL Flip"))[0].note == "Couldn'"'"'t connect")'

qst case "clicks on a device still connecting do nothing, as Quickshell cannot cancel one, and it connects"
# alone: both clicks must arrive before the fake finishes connecting after 1.5 s
qst bluetooth add 11:22:33:44:55:05 "Slow Speaker" audio-speaker slow paired
open bluetooth
qst wait '.controls.bluetooth.devices | map(select(.name == "Slow Speaker"))[0].paired'
qst click "ControlsPanel:row:Slow Speaker"
qst wait '.controls.bluetooth.devices | map(select(.name == "Slow Speaker"))[0].note == "Connecting…"'
qst click "ControlsPanel:row:Slow Speaker"
qst click "ControlsPanel:row:Slow Speaker"
qst wait '.controls.bluetooth.devices | map(select(.name == "Slow Speaker"))[0].connected' 10

qst case "Bluetooth off says so in its menu, and Bluetooth Settings opens bluetui"
open bluetooth
qst click ControlsPanel:pill:bluetooth
qst wait '(.controls.bluetooth.on | not)'
qst click "ControlsPanel:action:Bluetooth Settings"
qst wait '.panel == ""'
qst actions | grep -q 'systemd-run.*bluetui' || { qst actions; echo "bluetui was not opened"; exit 1; }

qst case "night light: hyprsunset gets the strength, and the shell keeps it through a restart"
open
qst click ControlsPanel:pill:night
qst wait '.controls.night.on'
qst wait '.controls.night.present'
[ "$(qst x hyprctl hyprsunset temperature)" = 4000 ] || { echo "hyprsunset is at $(qst x hyprctl hyprsunset temperature)"; exit 1; }
qst restart > /dev/null
qst wait '.controls.night.on and .controls.night.temperature == 4000'
qst x hyprctl hyprsunset identity > /dev/null
qst x hyprctl hyprsunset temperature 6000 > /dev/null
# hyprsunset started again reads its own default; the shell looks every ten seconds.
for _ in $(seq 120); do [ "$(qst x hyprctl hyprsunset temperature)" = 4000 ] && break; sleep 0.1; done # sleep: hyprsunset is outside the probe
[ "$(qst x hyprctl hyprsunset temperature)" = 4000 ] || { echo "the tint was not put back"; exit 1; }
open
qst click ControlsPanel:pill:night
qst wait '(.controls.night.on | not)'

qst case "night light's strength is in its pill's menu, and moving it turns night light on"
open night
qst wait '.controls.night.present and (.controls.night.on | not)'
qst click ControlsPanel:slider:night 80 0
qst wait '.controls.night.on and .controls.night.temperature < 4000'
for _ in $(seq 50); do [ "$(qst x hyprctl hyprsunset temperature)" -lt 4000 ] && break; sleep 0.1; done # sleep: hyprsunset is outside the probe
[ "$(qst x hyprctl hyprsunset temperature)" -lt 4000 ] || { echo "hyprsunset is at $(qst x hyprctl hyprsunset temperature)"; exit 1; }
qst click ControlsPanel:menu:night
qst wait '.controls.menu == ""'

qst case "a backlight gets a slider, set through brightnessctl, and the OSD shows the level it sets"
qst backlight intel_backlight 600 1000
open
qst wait '.brightness.intel_backlight.brightness == 600'
read -r x y < <(qst areas 'ControlsPanel' | awk -F'\t' '{ print $1, $2 }' | sort -n -k2 | awk '{ count[$2]++; if (!($2 in x)) x[$2] = $1 } END { for (y in count) if (count[y] == 2) print x[y], y }' | sort -n -k2 | head -1)
qst click left $((x + 40)) "$y"
qst wait '.brightness.intel_backlight.brightness < 600'
qst wait '.osd.kind == "brightness" and .osd.level < 0.6'
qst actions | grep -q 'brightnessctl --quiet --device intel_backlight set' || { qst actions; echo "brightnessctl was not run"; exit 1; }

qst case "the centre's volume, and the microphone muted from elsewhere, show the OSD with what they set"
open
qst wait '.osdSettling == false'
qst click ControlsPanel:slider:output -60 0
qst wait '.osd.kind == "volume" and .osd.level < 0.6 and .osd.screen == "DP-1"'
wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 1
qst wait '.osd.kind == "microphone" and .osd.muted and .microphone.muted'
wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 0
qst wait '.osd.kind == "microphone" and .osd.muted == false'

qst case "the sound menu heads its outputs and inputs alike, a symbol for each device and no mute, and Audio Settings opens pwvucontrol"
open
qst ipc controls menu sound > /dev/null
qst wait '.controls.menu == "sound" and (.controls.open.sound | length) == 8'
qst wait '.controls.open.sound[0:2] == ["# Output", "Speakers (speaker)"] and .controls.open.sound[4:6] == ["# Input", "Microphone (microphone)"]'
qst wait '(.controls.open.sound | sort) == (["# Output", "Speakers (speaker)", "Headphones (headphones)", "HDMI / DisplayPort (display)", "# Input", "Microphone (microphone)", "Headset Microphone (headset)", "Noise Cancelling (virtual)"] | sort)'
areas=$(qst areas 'ControlsPanel')
grep -q 'row:Microphone' <<< "$areas" && ! grep -q 'mute:input' <<< "$areas" || { echo "$areas"; echo "the sound menu lists no microphone, or still mutes it"; exit 1; }
qst click 'ControlsPanel:action:Audio Settings'
qst wait '.panel == ""'
for _ in $(seq 20); do qst actions | grep -q 'systemd-run --user --scope --quiet pwvucontrol' && break; sleep 0.1; done # sleep: the launch is logged by a process the shell detached
qst actions | grep -q 'systemd-run --user --scope --quiet pwvucontrol' || { qst actions; echo "pwvucontrol was not run"; exit 1; }

qst case "the sound menu's rows are a row apart under their headings, the last as far over the separator as the footer under it"
open sound
qst wait '(.controls.open.sound | length) == 8'
y() { qst area "ControlsPanel:row:$1" | cut -d' ' -f2; }
[ $(($(y Headphones) - $(y Speakers))) -eq 36 ] || { echo "rows overlap: Speakers at $(y Speakers), Headphones at $(y Headphones)"; exit 1; }
footer=$(qst area 'ControlsPanel:action:Audio Settings' | cut -d' ' -f2)
[ $((footer - $(y 'Noise Cancelling'))) -eq 49 ] || { echo "the last row is $((footer - $(y 'Noise Cancelling'))) px over the footer, not 49"; exit 1; }

qst case "without a battery the header shows the machine, and a battery takes its place back"
qst battery remove
open
qst wait '.machine.header == true and .machine.hostname != "" and .machine.icon and (.machine.uptime | startswith("Up "))'
qst battery 40 discharging 1800
qst wait '.machine.header == false'

qst case "a paused player hands the card to one playing, after a moment; stopped, it goes"
# alone: removing a playing player races Quickshell polling its position, and a loaded machine widens the race
# The race can lose the poll's reply as the player leaves the bus.
qst expect --may 'Error updating property org.mpris.MediaPlayer2.firefox'
qst expect --may 'Message recipient disconnected from message bus without replying'
qst player add spotify Spotify Playing
qst player add firefox Firefox Paused
center
qst wait '.controls.media.identity == "Spotify" and .controls.media.playing'
qst player status spotify Paused
qst player status firefox Playing
qst wait '.controls.media.identity == "Firefox"'
qst player remove firefox
qst wait '.controls.media.identity == "Spotify"'
qst player status spotify Stopped
qst wait '.controls.media == null'

qst case "the sound menus: the output picked from the list, the one in use first"
open
qst ipc controls menu sound > /dev/null
qst wait '.controls.menu == "sound"'
qst click ControlsPanel:row:Headphones
qst wait '.volume.output == "Headphones"'
qst stays '.panel == "controls:DP-1" and .controls.menu == "sound"' 0.5

qst case "a microphone without an output keeps the volume row, dim, whose arrow still opens Sound for it"
for node in test-speakers test-headphones test-hdmi; do qst x pw-cli destroy "$node" > /dev/null; done
qst wait '.volume.output == null and .microphone.input == "Microphone"'
open
qst areas ControlsPanel | grep -q $'slider:output\tfalse'
qst click ControlsPanel:menu:sound
qst wait '.controls.menu == "sound" and .controls.open == { count: 3, rows: 4, first: ["Input", "Microphone", "Headset Microphone", "Noise Cancelling"], sound: ["# Input", "Microphone (microphone)", "Headset Microphone (headset)", "Noise Cancelling (virtual)"] }'
qst click ControlsPanel:row:Headset
qst wait '.microphone.input == "Headset Microphone"'

qst case "PipeWire gone: one dim line where the sliders were, and back when it is"
open
qst pipewire stop
qst wait '.volume.output == null'
qst pipewire start
qst wait '.volume.output == "Speakers"' 15

qst case "the status button: what records first, the bell while notifications wait, Do Not Disturb struck through, the battery last"
qst wait '.status[0].glyphs == ["vpn", "network", "volume"] and .status[0].battery == 76'
notify-send -a Chat "hello"
qst wait '.status[0].glyphs[0] == "bell"'
qst spawn pw-record -P "{ application.name=Recorder }" /dev/null
qst wait '.status[0].glyphs[0:2] == ["Microphone", "bell"]'
qst ipc notifications setDnd true > /dev/null
qst wait '.status[0].glyphs[0:2] == ["Microphone", "dnd"]'
qst battery remove
qst wait '.status[0].battery == null'

qst case "the header: a screenshot and the lock close the centre first, power opens the power menu"
open
qst click ControlsPanel:header:screenshot
qst wait '.panel == ""'
for _ in $(seq 30); do qst actions | grep -q 'freeze-region copy' && break; sleep 0.1; done # sleep: the screenshot waits out the centre's fade, which the probe does not see
qst actions | grep -qx 'systemd-run --user --scope --quiet freeze-region copy'
open
qst click ControlsPanel:header:lock
qst wait '.panel == ""'
qst actions | grep -qx 'loginctl lock-session'
open
qst click ControlsPanel:header:power
qst wait '.panel == "power"'

qst case "what records gets an In use pill naming the app, which raises its window"
qst spawn foot
qst wait '.windows | length == 1'
qst spawn pw-record -P "{ application.name=foot }" /dev/null
qst wait '.privacy.mic == ["foot"]'
open
for _ in $(seq 30); do qst areas 'ControlsPanel' | grep -q "pill:inuse:Microphone	true" && break; sleep 0.1; done # sleep: the window list reaches the pill through wlr-foreign-toplevel, outside the probe
qst click ControlsPanel:pill:inuse:Microphone
qst wait '.panel == ""'

qst case "a Bluetooth device's charge and link are drawn in its row"
qst bluetooth add 11:22:33:44:55:01 Headset audio-headset ok paired connected 70
qst wait '.controls.bluetooth.devices[0].battery == 70'
open bluetooth
qst area ControlsPanel:row:Headset > /dev/null

qst case "a player playing for a moment elsewhere, a hover preview, leaves the card on the one playing"
qst player add spotify Spotify Playing
qst player add firefox Firefox Paused
center
qst wait '.controls.media.identity == "Spotify"'
qst player status firefox Playing
qst player status firefox Paused
qst player status firefox Playing
qst player status firefox Paused
qst stays '.controls.media.identity == "Spotify"' 2.5

qst case "the last player to start takes the card once it has played a moment; paused, the card goes back to the one still playing"
qst player add spotify Spotify Playing
qst player add firefox Firefox Paused
center
qst wait '.controls.media.identity == "Spotify"'
qst player status firefox Playing
qst wait '.controls.media.identity == "Firefox"'
qst player status firefox Paused
qst wait '.controls.media.identity == "Spotify"'
qst player status firefox Playing
qst wait '.controls.media.identity == "Firefox"'
qst player status spotify Paused
qst player status spotify Playing
qst wait '.controls.media.identity == "Spotify"'

qst case "two or three players get a button each, in the order they came, and a click pins one; a fourth takes the buttons and the pin away"
qst player add spotify Spotify Playing
qst player add firefox Firefox Paused
center
qst wait '.controls.media.identity == "Spotify" and .controls.media.switcher == ["Spotify", "Firefox"]'
qst click NotificationCenter:media:player:Firefox
qst wait '.controls.media.identity == "Firefox" and .controls.media.pinned == "Firefox"'
qst player status firefox Playing
qst player status spotify Paused
qst player status spotify Playing
qst stays '.controls.media.identity == "Firefox" and .controls.media.switcher == ["Spotify", "Firefox"]' 1
qst click NotificationCenter:media:player:Firefox
qst wait '.controls.media.pinned == null'
qst click NotificationCenter:media:player:Spotify
qst wait '.controls.media.identity == "Spotify" and .controls.media.pinned == "Spotify"'
qst player add mpv mpv Paused
qst wait '.controls.media.switcher == ["Spotify", "Firefox", "mpv"]'
qst player add vlc VLC Paused
qst wait '.controls.media.switcher == [] and .controls.media.pinned == null'
qst stays '.controls.media.identity == "Spotify"' 0.5

qst case "a pinned player that stops playing hands the card back to the one still playing, or to the next to start; alone, it keeps it"
qst player add spotify Spotify Playing
qst player add firefox Firefox Playing
center
qst wait '.controls.media.switcher == ["Spotify", "Firefox"]'
qst click NotificationCenter:media:player:Firefox
qst wait '.controls.media.identity == "Firefox" and .controls.media.pinned == "Firefox"'
qst player status firefox Paused
qst stays '.controls.media.identity == "Firefox"' 1.5
qst wait '.controls.media.identity == "Spotify" and .controls.media.pinned == null'
qst click NotificationCenter:media:player:Firefox
qst wait '.controls.media.identity == "Firefox" and .controls.media.pinned == "Firefox"'
qst player status spotify Paused
qst stays '.controls.media.identity == "Firefox" and .controls.media.pinned == "Firefox"' 2.5
qst player status firefox Paused
qst player status spotify Playing
qst wait '.controls.media.identity == "Spotify" and .controls.media.pinned == null'

qst case "a player stopping between tracks keeps the card through the moment it is stopped"
qst player add b B Playing
qst player add a A Playing
center
qst wait '.controls.media.identity == "A"'
qst player status a Stopped
qst player status a Playing
qst stays '.controls.media.identity == "A"' 2.5

qst case "a pin goes with the choice: one player left, it is dropped"
qst player add spotify Spotify Playing
qst player add firefox Firefox Paused
center
qst wait '.controls.media.switcher == ["Spotify", "Firefox"]'
qst click NotificationCenter:media:player:Firefox
qst wait '.controls.media.pinned == "Firefox"'
qst player remove spotify
qst wait '.controls.media.identity == "Firefox" and .controls.media.pinned == null and .controls.media.switcher == []'

qst case "a video's 16:9 thumbnail shows whole, the art as wide as it; square art is square, tall art cropped square"
printf '%s' '<svg xmlns="http://www.w3.org/2000/svg" width="336" height="188"><rect width="336" height="188" fill="#d6311d"/></svg>' > "$QS_TEST_DIR/video.svg"
printf '%s' '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300"><rect width="300" height="300" fill="#1d6fd6"/></svg>' > "$QS_TEST_DIR/square.svg"
printf '%s' '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="400"><rect width="200" height="400" fill="#1dd66f"/></svg>' > "$QS_TEST_DIR/tall.svg"
qst player add firefox Firefox Playing "$QS_TEST_DIR/video.svg"
center
qst wait '.controls.media.art == 149'
qst player remove firefox
qst player add spotify Spotify Playing "$QS_TEST_DIR/square.svg"
qst wait '.controls.media.identity == "Spotify" and .controls.media.art == 84'
qst player remove spotify
qst player add tall Tall Playing "$QS_TEST_DIR/tall.svg"
qst wait '.controls.media.identity == "Tall" and .controls.media.art == 84 and .controls.media.tint != null'

qst case "a list that fits holds still: dragging the player down neither moves nor bounces it"
qst player add spotify Spotify Playing
center
qst wait '.controls.media.artY != null'
top=$(qst state .controls.media.artY)
read -r x y < <(qst area NotificationCenter:slider:media)
qst drag "$x" $((y - 40)) 0 200 800 &
qst stays ".controls.media.artY == $top" 1.2
wait

qst case "the wheel on the card steps through two or three players, pinning each, round and back; with one it does nothing, and on the seek bar it seeks"
qst player add spotify Spotify Playing
qst player add firefox Firefox Paused
qst player add mpv mpv Paused
center
qst wait '.controls.media.identity == "Spotify" and .controls.media.switcher == ["Spotify", "Firefox", "mpv"]'
read -r x y < <(qst area NotificationCenter:media:wheel)
# Over the art, clear of the seek bar's own wheel.
qst pointer $((x - 230)) "$y"
qst wheel 1
qst wait '.controls.media.identity == "Firefox" and .controls.media.pinned == "Firefox"'
qst wheel 1
qst wait '.controls.media.identity == "mpv"'
qst wheel 1
qst wait '.controls.media.identity == "Spotify" and .controls.media.pinned == "Spotify"'
qst wheel -1
qst wait '.controls.media.identity == "mpv"'
qst player remove firefox
qst player remove mpv
qst wait '.controls.media.identity == "Spotify" and .controls.media.switcher == []'
qst wheel 2
qst stays '.controls.media.identity == "Spotify" and .controls.media.pinned == null and .panel == "center:DP-1"' 0.5
# The seek bar's wheel seeks, under the list's own.
qst player status spotify Paused
read -r sx sy < <(qst area NotificationCenter:slider:media)
qst pointer "$sx" "$sy"
before=$(qst state .controls.media.position)
qst wheel -4
qst wait ".controls.media.position >= $((before + 15))"

qst case "a title or artist cut short slides to its end and back while the pointer is on the card, and rests cut short"
qst player add spotify Spotify Playing
qst player track spotify "Everything In Its Right Place (Live From the Basement, Remastered 2025, Extended Version)" "Radiohead, Thom Yorke, Jonny Greenwood, Colin Greenwood, Ed O'Brien, Philip Selway"
center
qst wait '.controls.media.titleLine.overflow > 0 and .controls.media.artistLine.overflow > 0 and .controls.media.titleLine.rolling == false'
read -r x y < <(qst area NotificationCenter:media:wheel)
qst pointer $((x - 230)) "$y"
qst wait '.controls.media.titleLine.rolling and .controls.media.artistLine.rolling'
qst wait '.controls.media.titleLine.x < -40 and .controls.media.artistLine.x < -40' 8
qst pointer 1900 1000
qst wait '.controls.media.titleLine.rolling == false and .controls.media.titleLine.x == 0 and .controls.media.artistLine.x == 0'
qst player track spotify "Airbag" "Radiohead"
qst pointer $((x - 230)) "$y"
qst stays '.controls.media.titleLine.overflow == 0 and .controls.media.titleLine.rolling == false and .controls.media.titleLine.x == 0' 1.5

qst case "odd art: broken, see-through, huge, a panorama and a single pixel each leave a card that reads"
# A PNG of one colour, WIDTH HEIGHT R G B A.
png() {
  python3 -c 'import struct, sys, zlib
w, h, *rgba = map(int, sys.argv[2:])
row = b"\0" + bytes(rgba) * w
chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(row * h, 9)) + chunk(b"IEND", b""))' "$@"
}
art=$QS_TEST_DIR/odd
mkdir -p "$art"
head -c 4096 /dev/urandom > "$art/broken.png"
png "$art/clear.png" 64 64 0 0 0 0
png "$art/huge.png" 6000 6000 214 49 29 255
png "$art/panorama.png" 2000 200 29 111 214 255
png "$art/pixel.png" 1 1 29 214 111 255
qst expect 'Failed to load image'
qst expect --may 'Error decoding'
qst player add broken Broken Playing "$art/broken.png"
center
qst wait '.controls.media.identity == "Broken" and .controls.media.art == 84'
qst stays '.controls.media.tint == null' 0.5
qst player remove broken
qst player add clear Clear Playing "$art/clear.png"
qst wait '.controls.media.identity == "Clear" and .controls.media.art == 84'
qst stays '.controls.media.tint == null' 0.5
qst player remove clear
qst player add huge Huge Playing "$art/huge.png"
qst wait '.controls.media.identity == "Huge" and .controls.media.art == 84 and .controls.media.tint.accent != null and .controls.media.tint.accent != ""' 10
qst player remove huge
qst player add panorama Panorama Playing "$art/panorama.png"
qst wait '.controls.media.identity == "Panorama" and .controls.media.art == 149 and .controls.media.tint.accent != ""'
qst player remove panorama
qst player add pixel Pixel Playing "$art/pixel.png"
qst wait '.controls.media.identity == "Pixel" and .controls.media.art == 84 and .controls.media.tint.accent != ""'

qst case "remote art is downloaded once, in the background, and kept for the next time it shows"
mkdir -p "$QS_TEST_DIR/art"
printf '%s' '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300"><rect width="300" height="300" fill="#1d6fd6"/></svg>' > "$QS_TEST_DIR/art/cover.svg"
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
qst spawn python3 -m http.server "$port" --bind 127.0.0.1 --directory "$QS_TEST_DIR/art"
for _ in $(seq 50); do (: > "/dev/tcp/127.0.0.1/$port") 2> /dev/null && break; sleep 0.1; done # sleep: the server is outside the probe
url=http://127.0.0.1:$port/cover.svg
fetches() { qst actions | grep -c "curl .*$url" || true; }
qst player add web Web Playing "$url"
# Before the center ever opens.
qst wait '.controls.media.identity == "Web" and .controls.media.tint.accent != null and .controls.media.tint.accent != ""'
center
qst ipc panels close > /dev/null
qst wait '.panel == ""'
center
qst player remove web
qst wait '.controls.media == null'
qst player add web Web Playing "$url"
qst wait '.controls.media.identity == "Web" and .controls.media.tint.accent != ""'
[ "$(fetches)" = 1 ] || { echo "the art was fetched $(fetches) times"; exit 1; }

qst case "remote art that is not a picture, a captive portal's page, is not kept, and the card stays plain"
mkdir -p "$QS_TEST_DIR/art"
printf '%s' '<html><body>Sign in to the network</body></html>' > "$QS_TEST_DIR/art/portal.html"
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
qst spawn python3 -m http.server "$port" --bind 127.0.0.1 --directory "$QS_TEST_DIR/art"
for _ in $(seq 50); do (: > "/dev/tcp/127.0.0.1/$port") 2> /dev/null && break; sleep 0.1; done # sleep: the server is outside the probe
qst expect 'Cover art: not a picture: text/html'
qst player add web Web Playing "http://127.0.0.1:$port/portal.html"
qst wait '.controls.media.identity == "Web"'
for _ in $(seq 50); do qst actions | grep -q "curl .*portal.html" && break; sleep 0.1; done # sleep: the download is a process the shell runs
qst stays '.controls.media.tint == null' 1

qst case "a cover's colour fills the card at a lightness white reads on, a black cover with a bright centre too; a grey one keeps white controls"
# A black cover with a small bright centre: the picture today's wash took to black.
printf '%s' '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300"><rect width="300" height="300" fill="#08080d"/><circle cx="150" cy="150" r="58" fill="#ff3fa4"/></svg>' > "$QS_TEST_DIR/cover-night.svg"
printf '%s' '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300"><rect width="300" height="300" fill="#eeeae1"/><rect x="30" y="40" width="200" height="4" fill="#1b1b1b"/></svg>' > "$QS_TEST_DIR/cover-paper.svg"
qst player add spotify Spotify Playing "$QS_TEST_DIR/cover-night.svg"
center
qst wait '.controls.media.tint.card != null and .controls.media.tint.accent != ""'
# Pink at OKLab 0.40, not the black around it.
qst wait '(.controls.media.tint.card[1:3] | ascii_downcase) > (.controls.media.tint.card[5:7] | ascii_downcase)'
qst player remove spotify
qst player add paper Paper Playing "$QS_TEST_DIR/cover-paper.svg"
paper='.controls.media.identity == "Paper" and .controls.media.tint.card != null and .controls.media.tint.accent == ""'
qst wait "$paper"
# Quickshell asks for Position again 100 ms after playback starts; tearing the player down then loses the reply.
qst stays "$paper" 0.2
qst player remove paper
qst player add radio Radio Playing
qst wait '.controls.media.identity == "Radio" and .controls.media.tint == null'

qst case "the player's progress shows where the track is as the center opens, and seeks where it is clicked"
qst player add spotify Spotify
center
qst wait '.controls.media.position >= 96 and .controls.media.position < 110 and .controls.media.length == 251'
qst click NotificationCenter:slider:media
qst wait '.controls.media.position > 115 and .controls.media.position < 140'

qst case "a length the player drops from a new track's metadata as it plays stays on the card, as Firefox drops it on YouTube"
qst player add spotify Spotify
center
qst wait '.controls.media.length == 251'
dbus-send --session --print-reply --dest=org.mpris.MediaPlayer2.spotify /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2.Player.Next > /dev/null
qst wait '.controls.media.title == "Kid A"'
qst stays '.controls.media.length == 284' 1
qst area NotificationCenter:slider:media > /dev/null

qst case "a cover that is a FIFO nobody writes holds nothing up: the shell answers, and the next player's cover shows"
rm -f "$QS_TEST_DIR/cover.fifo"
mkfifo "$QS_TEST_DIR/cover.fifo"
printf '%s' '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300"><rect width="300" height="300" fill="#1d6fd6"/></svg>' > "$QS_TEST_DIR/square.svg"
qst player add stuck Stuck Playing "$QS_TEST_DIR/cover.fifo"
center
qst wait '.controls.media.identity == "Stuck"'
qst player add spotify Spotify Playing "$QS_TEST_DIR/square.svg"
qst wait '.controls.media.identity == "Spotify" and .controls.media.art == 84 and .controls.media.tint.accent != null and .controls.media.tint.accent != ""' 10

qst case "past 100 % the output's slider reaches as far as the level, marks 100 %, and a click sets a share of that range"
wpctl set-volume @DEFAULT_AUDIO_SINK@ 1.3
qst wait '.volume.percent == 130'
open
qst wait '(.sliders | map(select(.name == "slider:output"))[0].span * 100 | round) == 130'
qst click ControlsPanel:slider:output
qst wait '.volume.percent == 65'
qst stays '.volume.percent == 65' 0.5

qst case "Escape mid-drag puts the level back where the drag began and keeps the centre open; Escape after closes it"
wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.4
open
qst wait '.volume.percent == 40'
at=$(qst area ControlsPanel:slider:output)
read -r x y <<< "$at"
qst drag $((x - 60)) "$y" 180 0 2500 &
qst wait '.volume.percent > 50'
qst key Escape
wait
qst wait '.volume.percent == 40'
qst stays '.panel == "controls:DP-1" and .volume.percent == 40' 0.6
qst key Escape
qst wait '.panel == ""'

qst case "the keyboard reaches every control in the centre: Tab and the arrows move a ring, Space toggles a pill, Return opens its menu, the arrows step a slider, Escape shuts the menu before the centre"
open
qst stays '.ring == false' 0.3
qst key Tab
qst wait '.focused == "ControlsPanel/IconButton:header:screenshot" and .ring'
qst key Down Down Down Down
qst wait '.focused == "ControlsPanel/Slider:slider:output"'
qst key Right Right
qst wait '.volume.percent == 75'
qst key Left
qst wait '.volume.percent == 70'
# On to the first pill, Wired, past the volume's arrow.
qst key Tab Tab
qst wait '.focused == "ControlsPanel/Pill"'
qst key space
qst wait '.controls.toggles[0].on == false'
qst key Tab
qst key Return
qst wait '.controls.menu == "wifi"'
qst key Escape
qst wait '.controls.menu == "" and .panel == "controls:DP-1"'
qst key Escape
qst wait '.panel == ""'

qst case "Return on a sound output makes it current and keeps the keyboard there, with no warning as the row stops taking clicks"
qst ipc panels open controls:DP-1 > /dev/null
qst wait '.panel == "controls:DP-1"'
qst ipc controls menu sound > /dev/null
qst stays '.controls.menu == "sound"' 0.6
# The header's three, the mute, the slider and the menu's arrow, then the first output that is not current.
qst key Tab Tab Tab Tab Tab Tab Tab
qst wait '.focused == "ControlsPanel/ListRow" and .volume.output == "Speakers"'
qst key Return
qst wait '.volume.output == "Headphones"'
qst stays '.focused == "ControlsPanel/ListRow" and .panel == "controls:DP-1"' 0.5

qst case "PipeWire absent as the shell starts comes in when it does"
qst pipewire stop
qst restart > /dev/null
qst expect --may 'Failed to connect pipewire context'
open
qst stays '.panel == "controls:DP-1"' 1
qst pipewire start
qst wait '(.microphone.inputs | length) == 3 and .volume.output == "Speakers"' 15
qst stays '.osd == null' 1

qst case "the session manager dying alone leaves PipeWire's devices, and its coming back shows nothing"
open sound
qst wait '.volume.output == "Speakers"'
shown=$(qst state .osdShown)
qst wireplumber stop
qst stays '.panel == "controls:DP-1"' 2
qst wireplumber start
qst wait '.volume.output == "Speakers" and (.microphone.inputs | length) == 3' 15
qst stays ".osdShown == $shown and .panel == \"controls:DP-1\"" 1

qst case "players that are barely players: no metadata, no length, a position past the end, art that is not there, seeking refused"
qst player add bare "" Playing "" '{"metadata": false, "identity": ""}'
qst wait '.controls.media != null' 10
center
qst stays '.panel == "center:DP-1"' 1
qst player remove bare
qst player add odd Odd Playing "" '{"tracks": [["A track", "Someone", 0]], "position": 999000000, "seek": false, "art": "file:///nonexistent/cover.png"}'
qst wait '.controls.media.identity == "Odd"' 10
qst stays '.panel == "center:DP-1" and .controls.media.length == 0' 1
qst expect --may 'Cover art: '
qst player add moving Moving Playing "" '{"artEvery": 200}'
qst wait '.controls.media.identity == "Moving"' 10
qst stays '.panel == "center:DP-1"' 3
# One download at a time, each cover asked for once: never a pile of curls behind the addresses.
qst actions | awk '/^curl / && match($0, /127\.0\.0\.1:9\/cover-[0-9]+\.png/) {
  url = substr($0, RSTART, RLENGTH)
  if (seen[url]++) { print "cover requested twice: " url; exit 1 }
}'
