#!/usr/bin/env bash
# Status area: keep awake, clipboard search, volume, brightness and dimming, do not disturb, power profiles.
set -u
source "$KROMISH_TESTS/lib/shell.sh"

# A private sound server, with a sink that plays nowhere. The "policy" profile has no hardware support:
# the default one would open the real sound card, and change its volume.
pipewire > "$KROMISH_OUT/sound.log" 2>&1 &
sleep 0.5
wireplumber -p policy >> "$KROMISH_OUT/sound.log" 2>&1 &
pipewire-pulse >> "$KROMISH_OUT/sound.log" 2>&1 &
sleep 2
pactl load-module module-null-sink sink_name=test >/dev/null
pactl set-default-sink test
pactl set-sink-volume test 50%
[ "$(pactl list short sinks | cut -f2)" = test ] || { echo "FAIL The sound server is not isolated"; exit 1; }
# A microphone, and an application playing sound
pactl load-module module-null-sink sink_name=testmic media.class=Audio/Source/Virtual >/dev/null
pactl set-default-source testmic
python3 -c "import wave; w = wave.open('$KROMISH_SESSION/silence.wav', 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000); w.writeframes(bytes(8000 * 2 * 600))" # longer than the test, even on a busy machine
paplay --client-name="Test player" -d test "$KROMISH_SESSION/silence.wav" &
python3 "$KROMISH_TESTS/status/fake_screens.py" > "$KROMISH_OUT/screens.log" 2>&1 &
python3 "$KROMISH_TESTS/status/fake_power.py" > "$KROMISH_OUT/power.log" 2>&1 &
POWER=$!
export PATH="$KROMISH_TESTS/status/bin:$PATH" # a fake kscreen-doctor
sleep 0.5
start_shell

# --- Screen kept on
saved() { grep "^$1=" "$XDG_CONFIG_HOME/kromish-statusarea.conf" 2>/dev/null | cut -d= -f2-; }
ends_in_an_hour() {
    local left=$(( $(date -d "$(saved ScreenLockInhibitedUntil)" +%s) - $(date +%s) ))
    [ "$(saved ScreenLockInhibited)" = true ] && [ $left -gt 3500 ] && [ $left -le 3600 ]
}
input move:1533,868 click sleep:0.5 move:800,300
settle 10 1190,380,410,470 # the first opening builds the panel: slow on a busy machine
input move:1333,796 click sleep:0.8
shot awake_choices
input move:1254,748 click sleep:0.8
shot awake_on
check "The screen can be kept on for an hour" ends_in_an_hour
input key:1 sleep:0.8 move:1397,868 sleep:1.5
shot awake_pill
input move:1398,867 click sleep:1
check "The cup on the shelf stops it" test "$(saved ScreenLockInhibited)" = false

# --- Clipboard search
for text in "Bonjour" "Bonjour" "Café du matin" "Reçu 42"; do wl-copy "$text"; sleep 1; done
C=key:46 A=key:16 F=key:33 E=key:18 # on an AZERTY keyboard
input $META_V sleep:1.2 $C $A $F $E sleep:0.5
shot search
input key:28 sleep:0.8
check "Typing finds an entry, without its accent" test "$(clipboard)" = "Café du matin"
input $META_V sleep:1.2 $F $F $F sleep:0.5
shot search_none
input key:1 sleep:0.4 key:108 sleep:0.2 key:28 sleep:0.8
check "Escape clears the search and keeps the list open" test "$(clipboard)" = "Reçu 42"

# --- Volume
volume() { pactl get-sink-volume test | grep -oE '[0-9]+%' | head -1 | tr -d %; }
volume_is() { local got; got="$(volume)"; [ "$got" = "$1" ] || { echo "  active: volume $got, expected $1"; false; }; }
input move:1531,866 wheel:2 sleep:0.6
shot volume
check "The wheel raises the volume by steps of 5 %" volume_is 60
input move:1533,868 wheel:-3 sleep:0.6
check "And lowers it" volume_is 45
pactl set-sink-volume test 98%
sleep 0.5
input move:1531,866 wheel:2 sleep:0.6
check "It stops at 100 %" volume_is 100

# The slider shows the real volume, sets it, and keeps following it afterwards
slider_is() { python3 "$KROMISH_TESTS/lib/slider.py" "$KROMISH_OUT/$1.png" 1220,643,272 "$2"; } # the microphone button follows the slider
pactl set-sink-volume test 80%
input move:1533,868 click sleep:1.5
shot slider_80
check "The volume slider shows the real volume" slider_is slider_80 80
input move:1288,643 click sleep:0.8
check "It sets the volume" volume_is 25
pactl set-sink-volume test 60%
sleep 0.8
shot slider_60
check "It still follows the volume afterwards" slider_is slider_60 60
input key:1 sleep:0.5

# --- Brightness: a built-in screen at 80 %, another at 40 %
screen_is() { local got; got="$(grep "^$1 " "$KROMISH_OUT/screens.log" | tail -1 | cut -d' ' -f2)"; [ "$got" -ge $(($2 - 2)) ] 2>/dev/null && [ "$got" -le $(($2 + 2)) ] || { echo "  active: $1 at '$got', expected $2"; false; }; }
brightness_slider_is() { python3 "$KROMISH_TESTS/lib/slider.py" "$KROMISH_OUT/$1.png" 1220,691,272 "$2"; }
input move:1533,868 click sleep:1.5
shot brightness
check "The brightness slider shows the average of the screens" brightness_slider_is brightness 60
input move:1356,691 click sleep:0.8
check "It moves every screen, and keeps their difference" eval 'screen_is inside 70 && screen_is outside 30'
input move:1222,691 move:1260,691 click sleep:0.8
check "No screen goes black" eval 'screen_is outside 5'
input move:1553,692 click sleep:1
shot brightness_screens
input move:1480,596 click sleep:0.8
shot brightness_one
check "The display page sets one screen only" eval 'screen_is inside 75 && screen_is outside 5'
input key:1 sleep:0.8

# --- Do not disturb
server_inhibited() { gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.DBus.Properties.Get org.freedesktop.Notifications Inhibited | grep -q "$1"; }
toast() { # urgency (1 normal, 2 critical), name of the screenshot
    gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify \
        test 0 dialog-information "Message" "Corps" '[]' "{'urgency': <byte $1>}" 2000 >/dev/null
    sleep 1
    shot "$2"
    sleep 5
}
toast_shown() { python3 "$KROMISH_TESTS/lib/changed.py" "$KROMISH_OUT/no_toast.png" "$KROMISH_OUT/$1.png" 1230,765,350,60; }
shot no_toast
toast 1 toast_normal
check "A notification shows up" toast_shown toast_normal
# The tiles go two by two: the VPN tile (a connection of the real system) and the cast tile (avahi-browse)
# add a row only together
if command -v avahi-browse >/dev/null && { ip link show cscotun0 >/dev/null 2>&1 || nmcli -t -f TYPE con show --active 2>/dev/null | grep -qiE '^(vpn|tun)$'; }; then
    DND_Y=378
else
    DND_Y=443
fi
input move:1533,868 click sleep:1.5 move:1512,"$DND_Y" click sleep:0.8
shot dnd_choices
input move:1254,748 click sleep:0.8
shot dnd_on
input key:1 sleep:1
check "Do not disturb is applied, and applications can know it" server_inhibited true
dnd_ends_in_an_hour() {
    local until left
    until="$(grep -A3 '^\[DoNotDisturb\]' "$XDG_CONFIG_HOME/plasmanotifyrc" | sed -n 's/^Until=//p')"
    left=$(( $(date -d "$(echo "$until" | awk -F, '{printf "%s-%s-%s %s:%s:%s", $1, $2, $3, $4, $5, $6}')" +%s) - $(date +%s) ))
    [ $left -gt 3500 ] && [ $left -le 3600 ] || { echo "  active: ends in $left s ($until)"; false; }
}
check "It lasts the chosen hour" dnd_ends_in_an_hour
toast 1 toast_dnd
check "Notifications no longer show up" eval '! toast_shown toast_dnd'
toast 2 toast_critical
check "Critical ones still do" toast_shown toast_critical
shot dnd_pill
input move:1373,867 click sleep:1
shot dnd_off
check "The pill on the shelf stops it" server_inhibited false

# --- Microphone, and the volume of each application
mic_muted() { pactl get-source-mute testmic | grep -q "$1"; }
input move:1533,868 click sleep:1.5 move:1515,643 click sleep:0.6
shot mic_off
check "The microphone button turns it off" mic_muted yes
input move:1516,644 sleep:0.2 move:1515,643 click sleep:0.6
check "And on again" mic_muted no
input move:1563,643 click sleep:1 move:800,300 sleep:0.4
shot audio_page
APP_SLIDER=1314,757 # a quarter of the slider of the only application
app_volume() { pactl list sink-inputs | grep -E '^\s+Volume:' | head -1 | grep -oE '[0-9]+%' | head -1 | tr -d %; }
input move:"$APP_SLIDER" click sleep:0.8
check "An application's own volume can be set" eval '[ "$(app_volume)" -le 30 ] || { echo "  active: volume $(app_volume)"; false; }'
input key:1 sleep:0.8

# --- A screen dimmed by the system
echo 40 > "$KROMISH_SESSION/dimming-eDP-1"
input move:1533,868 click sleep:1 move:800,300
settle 10 1190,380,410,470 # the panel grows when the dimming is read
shot dimmed
input move:1535,695 click sleep:4
shot undimmed
check "The built-in screen dimmed by the system is restored" grep -q '^DIMMING eDP-1 100' "$KROMISH_SESSION/kscreen-doctor.log"
check "Only that screen" eval '! grep -q "DP-2" "$KROMISH_SESSION/kscreen-doctor.log"'
input key:1 sleep:0.8
# --- Dark theme, through KDE's own switch between the paired look-and-feel
look() { kreadconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage; }
input move:1533,868 click sleep:1.5 move:1553,690 click sleep:1.5 move:1483,511 click sleep:4 move:800,300 sleep:0.4
shot theme_dark
check "The dark theme switch goes to Kromish Dark" eval '[ "$(look)" = org.kromish.dark ] || { echo "  active: $(look)"; false; }'
check "In dark colours" python3 "$KROMISH_TESTS/lib/tone.py" "$KROMISH_OUT/theme_dark.png" 1250,850 dark
check "The shelf stays in place" grep -q '^plugin=org.kromish.statusarea' "$XDG_CONFIG_HOME/plasma-org.kde.plasma.desktop-appletsrc"
input move:1483,512 click sleep:4 move:800,300 sleep:0.4
shot theme_light
check "And back to Kromish Light" eval '[ "$(look)" = org.kromish.light ] || { echo "  active: $(look)"; false; }'
check "In light colours" python3 "$KROMISH_TESTS/lib/tone.py" "$KROMISH_OUT/theme_light.png" 1250,850 light
input key:1 sleep:0.8

# --- Power profiles, from PowerDevil
input move:1533,868 click sleep:1.5 move:1511,735 click sleep:0.8 move:800,300 sleep:0.3
shot power_chosen
check "A power profile is chosen through PowerDevil" grep -q '^SET performance' "$KROMISH_OUT/power.log"
kill -USR1 $POWER
sleep 1
shot power_held
# The line naming it pushes the panel up: the change shows it is there
check "An application holding a profile is named" python3 "$KROMISH_TESTS/lib/changed.py" "$KROMISH_OUT/power_chosen.png" "$KROMISH_OUT/power_held.png" 1220,420,350,300 0.2
input key:1 sleep:0.8

kill $POWER

# --- Settings: pills hidden, battery percentage, step of the wheel
shelf_changed() { python3 "$KROMISH_TESTS/lib/changed.py" "$KROMISH_OUT/$1.png" "$KROMISH_OUT/$2.png" 1190,850,410,36 0.05; }
input move:800,300 sleep:0.3
shot shelf_default
configure org.kromish.statusarea showClipboardPill false
configure org.kromish.statusarea showPhonePill false
shot shelf_fewer
# The pills are thin icons on a light shelf: a few percent of the pixels move, left of the clock
check "Pills can be hidden" python3 "$KROMISH_TESTS/lib/changed.py" "$KROMISH_OUT/shelf_default.png" "$KROMISH_OUT/shelf_fewer.png" 1190,850,230,36 0.02
configure org.kromish.statusarea showClipboardPill true
configure org.kromish.statusarea showPhonePill true
configure org.kromish.statusarea showBatteryPercent true
shot shelf_percent
check "The battery percentage can sit next to the clock" shelf_changed shelf_default shelf_percent
configure org.kromish.statusarea showBatteryPercent false
pactl set-sink-volume test 40%
configure org.kromish.statusarea volumeStep 10
input move:1531,866 wheel:1 sleep:0.6
check "The step of the wheel can be chosen" volume_is 50

# --- Calendar: the wheel scrolls the weeks; the title follows the month shown
input move:1450,867 click sleep:2 move:1390,700 sleep:0.4
shot calendar_month
# The popup takes the wheel once the pointer has moved over it
input move:1392,702 sleep:0.3 move:1390,700 sleep:0.3 wheel:-6 sleep:1.5
shot calendar_next
check "The wheel scrolls the calendar to the next month" python3 "$KROMISH_TESTS/lib/changed.py" "$KROMISH_OUT/calendar_month.png" "$KROMISH_OUT/calendar_next.png" 1220,478,140,30 0.1 # its title
# The wheel accelerates: the today button brings the month back exactly
input move:1488,501 click sleep:1.5 move:1390,700 sleep:0.5
shot calendar_back
check "The today button brings it back" python3 "$KROMISH_TESTS/lib/same.py" "$KROMISH_OUT/calendar_month.png" "$KROMISH_OUT/calendar_back.png" 1210,600,380,200
input key:1 sleep:0.8


# --- What install.sh --apply carries over from the panel it replaces
setting() { gdbus call --session --dest org.kde.plasmashell --object-path /PlasmaShell --method org.kde.PlasmaShell.evaluateScript \
    "panels().forEach(p => p.widgets('$1').forEach(w => { w.currentConfigGroup = ['General']; print(w.readConfig('$2')) }))"; }
configure org.kromish.tasks launchers "['applications:org.kde.dolphin.desktop']"
# As install.sh does: gdbus would read the escapes of the script as its own
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript \
    "$(python3 "$KROMISH_REPO/scripts/carry-over.py" "$KROMISH_TESTS/status/old-panel-appletsrc")" >/dev/null
check "The time zones of the replaced clock come to the calendar" eval 'setting org.kromish.statusarea timeZones | grep -q "Europe/Lisbon,Asia/Ho_Chi_Minh" || { echo "  active: $(setting org.kromish.statusarea timeZones)"; false; }'
check "Applications already pinned to Kromish are kept" eval 'setting org.kromish.tasks launchers | grep -q "(.applications:org.kde.dolphin.desktop.,)" || { echo "  active: $(setting org.kromish.tasks launchers)"; false; }'
# A shelf that was already Kromish: its widgets keep their settings
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript \
    "$(python3 "$KROMISH_REPO/scripts/carry-over.py" "$KROMISH_TESTS/status/old-shelf-appletsrc")" >/dev/null
check "The settings of a former Kromish shelf come back" eval 'setting org.kromish.statusarea timeZones | grep -q "Europe/Rome|Florence,Asia/Tokyo" && setting org.kromish.statusarea showPhonePill | grep -q false && setting org.kromish.statusarea volumeStep | grep -q 10 || { echo "  active: $(setting org.kromish.statusarea timeZones) $(setting org.kromish.statusarea showPhonePill) $(setting org.kromish.statusarea volumeStep)"; false; }'

check "No QML error in the shell" eval '! grep -E "org\.kromish.*(TypeError|ReferenceError|is not|Cannot)" "$KROMISH_OUT/plasmashell.log"'
echo "DONE"
