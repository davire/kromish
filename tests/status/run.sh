#!/usr/bin/env bash
# Status area: screen kept on, clipboard search, volume from the wheel.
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
start_shell

# --- Screen kept on
saved() { grep "^$1=" "$XDG_CONFIG_HOME/kromish-statusarea.conf" 2>/dev/null | cut -d= -f2-; }
ends_in_an_hour() {
    local left=$(( $(date -d "$(saved ScreenLockInhibitedUntil)" +%s) - $(date +%s) ))
    [ "$(saved ScreenLockInhibited)" = true ] && [ $left -gt 3500 ] && [ $left -le 3600 ]
}
input move:1533,868 click sleep:1.5 move:1333,796 click sleep:0.8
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
slider_is() { python3 "$KROMISH_TESTS/lib/slider.py" "$KROMISH_OUT/$1.png" 1220,643,272 "$2"; }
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

check "No QML error in the shell" eval '! grep -E "org\.kromish.*(TypeError|ReferenceError|is not|Cannot)" "$KROMISH_OUT/plasmashell.log"'
echo "DONE"
