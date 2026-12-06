export QS_TEST_MONITORS="DP-1:1920x1080:1"

qst case "keys typed as the launcher opens all land, on a shell just started"
# alone: keys race the launcher opening, and a loaded machine moves the race
qst key super+d
qst type firefox
qst wait '.field == "firefox"'

qst case "the launcher opens within a second of its key"
# alone: it times the open against the clock
start=$(date +%s%N)
qst key super+d
qst wait '.panel == "apps" and (.layers | index("DP-1 quickshell:launcher")) != null'
took=$((($(date +%s%N) - start) / 1000000))
[ "$took" -lt 1000 ] || { echo "the launcher took $took ms to open"; exit 1; }

qst case "a click on a window on another monitor closes the launcher and gives it the keyboard"
# alone: keys race the launcher opening, and a loaded machine moves the race
# Qt, when the launcher closes while its list is still building rows.
qst expect --may 'DelegateModel::cancel: index out range'
export QS_TEST_MONITORS="DP-1:1920x1080:1 DP-2:2560x1440:1.25"
qst reset > /dev/null
qst focus DP-2
qst key super+Return
qst wait '(.windows | length) == 1' 10
qst focus DP-1
qst key super+d
qst type fire
qst wait '.panel == "apps" and .field == "fire"'
qst click left 2900 600
qst wait '.panel == ""'
[ "$(hyprctl activewindow -j | jq -r .monitor)" = 1 ] || { echo "the window on DP-2 did not get the keyboard"; exit 1; }

qst case "a click on another monitor's bare desktop closes the launcher, as one beside its card does"
export QS_TEST_MONITORS="DP-1:1920x1080:1 DP-2:2560x1440:1.25"
qst reset > /dev/null
qst focus DP-1
qst key super+d
qst wait '.panel == "apps"'
qst click left 2900 600
qst wait '.panel == ""'

qst case "a word with one letter wrong, missing, extra or swapped still finds the app, below what matches as typed"
qst key super+d
qst wait '.panel == "apps"'
for typo in lbrewolf librewlf liberwolf libreewolf; do
  qst key ctrl+a BackSpace
  qst type "$typo"
  qst wait ".field == \"$typo\" and (.results | index(\"LibreWolf\")) != null"
done
qst key ctrl+a BackSpace
qst type libre
qst wait '.field == "libre" and .results[0] == "LibreWolf"'

qst case "nixpkgs searches the package list by name first, a narrower query within the last, and Return runs the best match"
export QS_TEST_MONITORS="DP-1:1920x1080:1"
qst reset > /dev/null
qst key super+n
qst wait '.panel == "nixpkgs" and (.results | length) == 0'
qst type fire
qst wait '(.results | sort) == ["firefox", "firefox-esr", "firejail"] and .results[0] == "firefox"' 10
qst type f
qst wait '.results == ["firefox", "firefox-esr"]'
qst key BackSpace BackSpace BackSpace BackSpace BackSpace
qst wait '.field == ""'
qst type browser
qst wait '.results == ["firefox"]'
qst key Return
qst wait '.panel == ""'
qst actions | grep -q 'nixpkgs-run qs-test firefox firefox$' || { qst actions; echo "Return did not run firefox"; exit 1; }

qst case "the window switcher keeps its selection while a window retitles under it"
export QS_TEST_MONITORS="DP-1:1920x1080:1"
qst reset > /dev/null
qst spawn foot -a one sleep 600
qst spawn foot -a two sh -c 'while :; do printf "\033]2;%s\007" "$(date +%N)"; sleep 0.2; done' # sleep: the window retitles itself, as a terminal or a browser tab does
qst spawn foot -a three sleep 600
qst wait '(.windows | length) == 3' 10
qst key super+Tab
qst wait '.panel == "windows" and (.results | length) == 3'
qst key Down
picked=$(qst state .selected)
qst stays ".selected == $picked" 1.5

qst case "a new search in the window switcher starts at its best match, also when it matches the same windows, and stays there as one retitles"
export QS_TEST_MONITORS="DP-1:1920x1080:1"
qst reset > /dev/null
retitle=$(mktemp -u)
qst spawn foot -a one sleep 600
qst spawn foot -a two sh -c 'printf "\033]2;before\007"; while [ ! -e "$1" ]; do sleep 0.1; done; printf "\033]2;after\007"; sleep 600' sh "$retitle" # sleep: the window retitles once it is told to
qst spawn foot -a three sleep 600
qst wait '(.windows | length) == 3' 10
qst key super+Tab
qst wait '.panel == "windows" and (.results | length) == 3 and (.results | index("before")) != null'
first=$(qst state .selected)
qst key Down
qst stays ".selected != $first" 0.2
# Every window is on DP-1, so each matches through where it is, and the rows are the same as before.
qst type dp
qst wait ".field == \"dp\" and (.results | length) == 3 and .selected == $first"
touch "$retitle"
qst wait '(.results | index("after")) != null' 10
qst stays ".selected == $first" 0.5

qst case "the clipboard searches a clip's own text, never the counts under it"
export QS_TEST_MONITORS="DP-1:1920x1080:1"
qst reset > /dev/null
echo "a clip to find" | cliphist store
qst key super+v
qst wait '.panel == "clipboard" and (.results | index("a clip to find")) != null'
# The cache pass that counts each clip's characters and lines.
qst stays '.panel == "clipboard"' 0.5
qst type character
qst stays '.panel == "clipboard" and all(.results[]; test("character"; "i"))' 0.5

qst case "only a clip's text is marked for the search, never the counts under it"
export QS_TEST_MONITORS="DP-1:1920x1080:1"
qst reset > /dev/null
echo "char dump" | cliphist store
qst key super+v
qst wait '.panel == "clipboard" and .results == ["char dump"]'
qst type char
qst wait 'any(.marked[]; test("^<b>char</b>")) and any(.marked[]; test("characters"))'
qst stays 'all(.marked[]; test("<b>char</b>acters") | not)' 0.3

qst case "a clip whose count failed is counted once cliphist decodes it again"
export QS_TEST_MONITORS="DP-1:1920x1080:1"
qst reset > /dev/null
echo "a clip" | cliphist store
qst fail cliphist exit 'decode*'
qst key super+v
qst wait '.panel == "clipboard" and .results == ["a clip"]'
for _ in $(seq 50); do qst actions | grep -q 'cliphist decode .*(failing)' && break; qst stays true 0.1; done
qst key Escape
qst wait '.panel == ""'
qst fail cliphist off
qst key super+v
qst wait '.panel == "clipboard" and .results == ["a clip"]'
qst type clip
qst wait 'any(.marked[]; . == "6&nbsp;characters,&nbsp;1&nbsp;line")'

qst case "clips deleted one after another while cliphist is slow to delete are all deleted"
export QS_TEST_MONITORS="DP-1:1920x1080:1"
qst reset > /dev/null
for clip in one two three four; do echo "clip $clip" | cliphist store; done
qst fail cliphist slow 'delete*'
qst key super+v
qst wait '.panel == "clipboard" and (.results | length) == 4'
qst key shift+Delete shift+Delete shift+Delete
qst wait '.results == ["clip one"]'
for _ in $(seq 100); do [ "$(cliphist list | wc -l)" = 1 ] && break; qst stays true 0.1; done
[ "$(cliphist list | cut -f2)" = "clip one" ] || { cliphist list; echo "not every deleted clip left the history"; exit 1; }

qst case "a clip picked while the one picked before is still decoding lands on the clipboard, after it"
export QS_TEST_MONITORS="DP-1:1920x1080:1"
qst reset > /dev/null
for clip in first second; do echo "$clip" | cliphist store; done
qst fail cliphist slow 'decode*'
qst key super+v
qst wait '.panel == "clipboard" and .results == ["second", "first"]'
qst key Return
qst wait '.panel == ""'
qst key super+v
qst wait '.panel == "clipboard" and .results == ["second", "first"]'
qst key Down Return
qst wait '.panel == ""'
for _ in $(seq 100); do [ "$(qst x wl-paste -n)" = first ] && break; qst stays true 0.1; done
[ "$(qst x wl-paste -n)" = first ] || { qst actions; echo "the clipboard holds '$(qst x wl-paste -n)', not the clip picked last"; exit 1; }

qst case "the package list at its real size is read without holding the keys, and cut short or binary it still opens"
export QS_TEST_MONITORS="DP-1:1920x1080:1"
qst reset > /dev/null
list=$(qst state .cache | jq -r .)/nixpkgs.tsv
mkdir -p "$(dirname "$list")"
# Its first line names the fake's own list, which it then leaves as it is.
{ printf 'qs-test\tqs-test\n'; awk 'BEGIN { for (i = 0; i < 130000; i++) printf "pkg%d\tprog%d\t1.%d\t\tthe description of package number %d\n", i, i, i, i }'; } > "$list"
qst key super+n
qst wait '.panel == "nixpkgs"'
qst type pkg12345
qst wait '.field == "pkg12345"'
qst wait '.results[0] == "pkg12345"' 15
qst key Escape
qst wait '.panel == ""'
# Cut short mid-line, then noise: a list fetched in half, or a disk that lost it.
{ printf 'qs-test\tqs-test\n'; awk 'BEGIN { for (i = 0; i < 1000; i++) printf "pkg%d\tprog%d\t1.%d\t\tdescribed\n", i, i, i }'; printf 'pkg-half\tpro'; } > "$list"
# A list once read stays a minute after the launcher closes: a fresh shell reads this one.
qst restart > /dev/null
qst key super+n
qst wait '.panel == "nixpkgs"'
qst type pkg99
qst wait '.results[0] == "pkg99"' 10
qst key Escape
{ printf 'qs-test\tqs-test\n'; head -c 5000000 /dev/urandom; } > "$list"
qst restart > /dev/null
qst key super+n
qst wait '.panel == "nixpkgs"'
qst type zz
qst stays '.panel == "nixpkgs" and .field == "zz"' 1

qst case "Return pressed twice on a row launches it once"
export QS_TEST_MONITORS="DP-1:1920x1080:1"
qst reset > /dev/null
# Qt, when the launcher closes while its list is still building rows (QTBUG-86578).
qst expect --may 'DelegateModel::cancel: index out range'
# Logged, not started: a real app in the session would only cost the case its time.
: > "$QS_TEST_DIR/no-launch"
qst key super+d
qst type librewolf
qst wait '.results[0] == "LibreWolf"'
qst key Return Return
qst wait '.panel == ""'
qst stays '.panel == ""' 0.5
[ "$(qst actions | grep -c '^systemd-run .*librewolf')" = 1 ] || { qst actions; echo "two Returns launched it twice"; exit 1; }
qst key super+n
qst wait '.panel == "nixpkgs"'
qst type fire
qst wait '.results[0] == "firefox"' 10
qst key Return Return
qst wait '.panel == ""'
qst stays '.panel == ""' 0.5
[ "$(qst actions | grep -c '^systemd-run .*nixpkgs-run')" = 1 ] || { qst actions; echo "two Returns ran the package twice"; exit 1; }

qst case "a launch counts in the app's rank, and ids unused for over a year leave the file"
export QS_TEST_MONITORS="DP-1:1920x1080:1"
qst reset > /dev/null
# Qt, when the launcher closes while its list is still building rows (QTBUG-86578).
qst expect --may 'DelegateModel::cancel: index out range'
: > "$QS_TEST_DIR/no-launch"
state=$(dirname "$(qst state .historyFile | jq -r .)")
mkdir -p "$state"
week=$((7 * 24 * 3600))
now=$(($(date +%s) / week))
echo "{\"ranks\":{\"gone.desktop\":$((now - 60)),\"nixpkgs:gone\":$((now - 60)),\"kept.desktop\":$((now - 2))}}" > "$state/launcher.json"
qst restart > /dev/null
qst key super+d
qst type librewolf
qst wait '.results[0] == "LibreWolf"'
qst key Return
qst wait '.panel == ""'
for _ in $(seq 50); do jq -e '.ranks | keys | any(test("librewolf"))' "$state/launcher.json" > /dev/null 2>&1 && break; qst stays true 0.1; done
jq -e '.ranks | keys | length == 2 and any(test("librewolf")) and index("kept.desktop") != null' "$state/launcher.json" > /dev/null || { cat "$state/launcher.json"; echo "the ranks are not the launch and the recent one"; exit 1; }
