#!/usr/bin/env bash
# Inspect a local Linux Ethernet link. All operations are read-only.
# Usage: bash nic-check.sh [INTERFACE]
# With no argument, check every physical wired Ethernet port, including unplugged ports.
# Exit 0 means the report ran, even when the link is down. Exit 1 indicates
# unavailable sysfs or no automatically detected ports; exit 2 indicates an invalid argument or interface.

export LC_ALL=C
PATH="$PATH:/usr/sbin:/sbin"
net=/sys/class/net

usage() {
    printf 'Usage: bash nic-check.sh [INTERFACE]\n'
    printf "Run without arguments to check all detected wired Ethernet ports.\n"
}

if [[ $# == 1 && ( $1 == --help || $1 == -h ) ]]; then
    usage
    exit 0
fi
if (( $# > 1 )); then
    usage >&2
    exit 2
fi
if [[ ! -d $net ]]; then
    printf 'Linux network sysfs is unavailable at %s\n' "$net" >&2
    exit 1
fi

# Some drivers expose an attribute but reject reads when the link is down.
# Preserve the difference between an unavailable reading and a measured zero.
read_field() {
    local value
    if { IFS= read -r value < "$1"; } 2>/dev/null && [[ -n $value ]]; then
        printf '%s' "$value"
    else
        printf 'unknown'
    fi
}


report_port() {
    local iface=$1 dev=$net/$1
    local carrier link speed counter events

    # Carrier is the driver's current link indication. Speed is meaningful only
    # with carrier present; some drivers return -1 for an unknown speed.
    carrier=$(read_field "$dev/carrier")
    case $carrier in
        1) link=up ;;
        0) link=down ;;
        *) link=unknown ;;
    esac
    printf 'Host: %s\nInterface: %s\nCarrier: %s\n' "$(hostname)" "$iface" "$link"
    if [[ $link == up ]]; then
        speed=$(read_field "$dev/speed")
        if [[ $speed =~ ^[1-9][0-9]*$ ]]; then
            printf 'Negotiated speed: %s Mb/s\n' "$speed"
        else
            printf 'Negotiated speed: unknown\n'
        fi
        printf 'Duplex: %s\n' "$(read_field "$dev/duplex")"
    fi

    # Keep ethtool's multiline output intact. Supported and advertised modes
    # describe capabilities; the Speed field reports the current operating rate.
    printf '\nEthernet negotiation (ethtool)\n'
    if command -v ethtool >/dev/null; then
        ethtool "$iface" || printf 'Some ethtool information is unavailable.\n'
    else
        printf 'ethtool is not installed.\n'
    fi

    # These totals cover the lifetime of the driver counters. A single snapshot
    # cannot tell when an error occurred. Compare two runs to see what changed.
    printf '\nCumulative interface counters\n'
    for counter in rx_errors tx_errors rx_dropped tx_dropped; do
        printf '  %-12s %s\n' "$counter" "$(read_field "$dev/statistics/$counter")"
    done

    # Kernel messages can catch a short-lived gigabit link between polling
    # samples. Match the interface name literally and show current-boot events.
    printf '\nRecent kernel link events (seconds since boot, latest 20)\n'
    if command -v journalctl >/dev/null; then
        set -o pipefail
        if events=$(journalctl -k -b -o short-monotonic --no-pager |
            awk -v nic="$iface" 'index($0, " " nic ":") && tolower($0) ~ /link (is )?(up|down)/' |
            tail -n 20); then
            printf '%s\n' "${events:-No matching events visible in the current boot journal.}"
        else
            printf 'Kernel journal unavailable to this session.\n'
        fi
    else
        printf 'journalctl is not installed.\n'
    fi
}

# An explicit interface is still useful for VMs or unusual drivers.
if (( $# == 1 )); then
    iface=$1
    if [[ -z $iface || $iface == */* || $iface == -* || $iface == . || $iface == .. || ! -d $net/$iface ]]; then
        printf 'Invalid interface: %s\n' "$iface" >&2
        exit 2
    fi
    report_port "$iface"
    exit 0
fi

# Linux gives Ethernet and Wi-Fi the same hardware type (1). Require a
# backing device and skip wireless entries. Carrier is deliberately ignored
# during discovery so a disconnected cable can still be diagnosed.
ports=()
for dev in "$net"/*; do
    [[ -d $dev/device && ! -d $dev/wireless && ! -e $dev/phy80211 ]] || continue
    [[ $(read_field "$dev/type") == 1 ]] || continue
    ports+=("${dev##*/}")
done

if (( ${#ports[@]} == 0 )); then
    printf 'No wired Ethernet port was detected automatically.\n'
    printf 'If you use a USB Ethernet adapter, check that it is plugged in.\n'
    printf 'Interfaces Linux can see:'
    for dev in "$net"/*; do
        [[ -d $dev ]] && printf ' %s' "${dev##*/}"
    done
    printf '\nTo check one by name, run: bash nic-check.sh INTERFACE\n'
    exit 1
fi

printf 'Wired Ethernet ports found: %s\n' "${ports[*]}"
for iface in "${ports[@]}"; do
    printf '\nChecking wired port %s\n' "$iface"
    report_port "$iface"
done
exit 0
