#!/bin/bash
# Returns the preferred IP address for tmux status bar
# Priority: VPN interface -> default-route interface -> any other usable link
#
# Interfaces are DISCOVERED AT RUNTIME, not hardcoded. A fixed name list has to
# be edited every time the machine, NIC or VPN changes (see git history: tun0 ->
# enp7s0 -> eth0 -> wlan0, none of which match this host's wlp192s0). Matching
# on the default route instead means predictable NIC names just work.

# Global-scope IPv4 for an interface, first one only
ip_of() {
    ip -o -4 addr show dev "$1" scope global 2>/dev/null |
        awk '{print $4}' | cut -d/ -f1 | head -1
}

# Interfaces that should never represent "my address"
is_excluded() {
    case "$1" in
        lo|virbr*|docker*|br-*|veth*|vmnet*|vboxnet*|cni*|flannel*|podman*) return 0 ;;
    esac
    return 1
}

# VPN link patterns in PRIORITY ORDER. Explicit order (rather than whichever
# link the kernel happens to list first) keeps the status bar identical across
# machines when more than one tunnel is up.
VPN_PATTERNS=(
    'tun*'          # OpenVPN - lab/VPN access
    'ovpn*'
    'wg*'           # WireGuard
    'nordlynx*'
    'proton*'
    'ipsec*'        # strongSwan / IKEv2
    'ppp*'
    'tap*'
    'zt*'           # ZeroTier
    'tailscale*'    # mesh, lowest priority: usually up alongside a real VPN
)

up_links() {
    ip -o link show up 2>/dev/null | awk -F': ' '{print $2}' | cut -d@ -f1
}

report() {
    echo "$1: $2"
    exit 0
}

# 1) VPN first, honouring VPN_PATTERNS order
for pattern in "${VPN_PATTERNS[@]}"; do
    while read -r iface; do
        # shellcheck disable=SC2254
        [[ $iface == $pattern ]] || continue
        addr=$(ip_of "$iface")
        [[ -n $addr ]] && report "$iface" "$addr"
    done < <(up_links)
done

# 2) Whatever carries the default route (lowest metric wins, hence head -1)
iface=$(ip -4 route show default 2>/dev/null |
    awk '{for (i = 1; i < NF; i++) if ($i == "dev") {print $(i + 1); exit}}')
if [[ -n $iface ]] && ! is_excluded "$iface"; then
    addr=$(ip_of "$iface")
    [[ -n $addr ]] && report "$iface" "$addr"
fi

# 3) Last resort: first up link with a global address that isn't a bridge/container
while read -r iface; do
    is_excluded "$iface" && continue
    addr=$(ip_of "$iface")
    [[ -n $addr ]] && report "$iface" "$addr"
done < <(up_links)

echo "No IP"
