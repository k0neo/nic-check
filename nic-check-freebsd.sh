#!/bin/sh
# Read-only Ethernet diagnostics for FreeBSD. Run with no arguments to
# discover wired ports, or give the name of one existing interface.
export LC_ALL=C
PATH=/bin:/sbin:/usr/bin:/usr/sbin
export PATH

usage() {
    printf 'Usage: sh nic-check-freebsd.sh [INTERFACE]\n'
}

if [ "$#" -eq 1 ]; then
    case $1 in -h|--help) usage; exit 0 ;; esac
fi
if [ "$#" -gt 1 ]; then usage >&2; exit 2; fi
if [ "$(uname -s)" != FreeBSD ]; then
    echo 'This script requires FreeBSD. On Linux, use nic-check.sh.' >&2
    exit 1
fi

# Only inspect names returned by ifconfig. Never interpret a user-supplied
# name as an ifconfig option, and never pass any configuration commands.
interfaces=$(ifconfig -l) || exit 1
set -f
found=0
for nic in $interfaces; do
    if [ "$#" -eq 1 ] && [ "$nic" != "$1" ]; then continue; fi
    case $nic in -*) continue ;; esac
    details=$(ifconfig "$nic") || continue

    # Wi-Fi reports IEEE 802.11 media. Some software interfaces also report
    # Ethernet media; exclude common clone groups and VLAN parent records.
    # Keep disconnected ports, since loss of carrier is itself a finding.
    if [ "$#" -eq 0 ]; then
        printf '%s\n' "$details" | awk '
            $1 == "media:" && $2 == "Ethernet" { ethernet=1 }
            $1 == "groups:" {
                for (i=2; i<=NF; i++)
                    if ($i ~ /^(bridge|lagg|vlan|epair|tap|tun|wlan|ng|gif|vxlan)$/) virtual=1
            }
            $1 == "vlan:" { virtual=1 }
            END { exit !(ethernet && !virtual) }
        ' || continue
    fi

    found=1
    printf '\nHost: %s\nInterface: %s\n' "$(hostname)" "$nic"
    # Parentheses contain the active medium when the driver reports it.
    # A configured medium on a disconnected port is not a negotiated rate.
    printf '%s\n' "$details" | awk '
        $1 == "media:" { sub(/^[[:space:]]*media: /, ""); media=$0 }
        $1 == "status:" { sub(/^[[:space:]]*status: /, ""); state=$0 }
        END {
            print "Link status: " (state ? state : "unknown")
            if (state == "active" && match(media, /\([^()]+\)/)) {
                active=substr(media,RSTART+1,RLENGTH-2)
                print "Active medium: " active
            }
            if (media) print "Driver media report: " media
        }
    '

    printf '\nMedia modes supported by this adapter\n'
    if modes=$(ifconfig -m "$nic"); then
        printf '%s\n' "$modes" | awk '
            $1 == "media" { print; seen=1 }
            END { if (!seen) print "Driver did not list supported modes." }
        '
    else
        echo 'Supported modes unavailable.'
    fi

    # The link-layer row holds interface totals. Reading only this row
    # avoids duplicate IP address rows on multihomed station computers.
    printf '\nCumulative interface counters\n'
    if counts=$(netstat -inW -d -I "$nic"); then
        printf '%s\n' "$counts" | awk '
            NR == 1 { print }
            $3 ~ /^<Link#/ { print; seen=1 }
            END { if (!seen) print "No link-layer counters reported." }
        '
    else
        echo 'Counters unavailable.'
    fi

    # The kernel message buffer is finite and some hosts restrict access.
    # Match the complete interface field so em1 never picks up em10 events.
    printf '\nRecent link changes in the kernel message buffer (latest 20)\n'
    if messages=$(dmesg 2>/dev/null); then
        events=$(printf '%s\n' "$messages" | awk -v nic="$nic:" '
            tolower($0) ~ /link state changed|link is (up|down)/ {
                for (i=1; i<=NF; i++) if ($i == nic) { print; break }
            }
        ' | tail -n 20)
        printf '%s\n' "${events:-No matching link changes visible.}"
    else
        echo 'Kernel messages unavailable to this user.'
    fi
done

if [ "$found" -eq 0 ]; then
    printf 'No matching interface. Interfaces FreeBSD can see: %s\n' "$interfaces" >&2
    if [ "$#" -eq 1 ]; then exit 2; fi
    echo 'To inspect one by name, run: sh nic-check-freebsd.sh INTERFACE' >&2
    exit 1
fi
