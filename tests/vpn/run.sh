#!/usr/bin/env bash
# VPN page of the quick settings, with a fake Cisco AnyConnect client: the real tunnel is never reached.
# Connecting opens Cisco's own window, which asks for the password; disconnecting stops the tunnel.
set -u
source "$KROMISH_TESTS/lib/shell.sh"

CISCO="$KROMISH_CISCO_DIR"
cp -r "$KROMISH_TESTS/vpn/cisco/." "$CISCO"
export PATH="$KROMISH_TESTS/vpn/bin:$PATH" # no connection of NetworkManager, a cast tile on every machine
start_shell

called() { grep -qx "$1" "$CISCO/calls" 2>/dev/null || { echo "  calls: $(tr '\n' ' ' < "$CISCO/calls" 2>/dev/null)"; false; }; }
changed() { python3 "$KROMISH_TESTS/lib/changed.py" "$KROMISH_OUT/$1.png" "$KROMISH_OUT/$2.png" "${@:3}"; }
VPN_TILE=1222,645,165,55
PANEL=1190,380,410,450

input move:1533,868 click sleep:0.5 move:800,300
settle 10 "$PANEL"
shot tiles
check "The state is read without starting Cisco's client, which fills the journal" test ! -e "$CISCO/calls"
input move:1300,672 click sleep:1 move:800,300 sleep:0.3
shot page # Cisco AnyConnect, Disconnected · vpn.example.org, Connect

input move:1395,513 click sleep:1.5 move:800,300 sleep:0.5
shot closed
check "Connect opens Cisco's window, which asks for the password" called window
check "The panel closes, to show it" changed page closed "$PANEL"

# Cisco's window has connected: its interface is up (IFF_UP in the kernel's flags)
mkdir -p "$CISCO/net/cscotun0"
echo 0x1091 > "$CISCO/net/cscotun0/flags"
input move:1533,868 click sleep:4 move:800,300 sleep:0.3
shot tiles_connected
check "The VPN tile shows the tunnel" changed tiles tiles_connected "$VPN_TILE"
input move:1300,672 click sleep:1 move:800,300 sleep:0.3
shot page_connected # Connected · vpn.example.org, Disconnect
input move:1395,513 click sleep:2.5 move:800,300 sleep:0.3
shot page_disconnected
check "Disconnect stops the tunnel" called disconnect
check "The row shows it" changed page_connected page_disconnected 1222,490,345,50 0.02
input key:1 sleep:0.5
echo DONE
