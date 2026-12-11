# NIC Check

Check the wired Ethernet connection between your station computer and its switch or router. Both scripts detect interfaces automatically and run as an ordinary user. They only read local system information.

## Run it

Download the script for your operating system into your Downloads folder. Open a terminal and paste the matching command.

| Operating system | Command |
| --- | --- |
| Linux | `bash "$HOME/Downloads/nic-check.sh"` |
| FreeBSD | `/bin/sh "$HOME/Downloads/nic-check-freebsd.sh"` |

Each wired port gets its own report, including disconnected ports the driver exposes. To inspect just one port, append the interface name from the report to the command.

## Read the result

- **Linux:** Look for **Negotiated speed** near the top. A reading of `1000 Mb/s` means gigabit. The optional `ethtool` section lists additional rates the equipment advertises.
- **FreeBSD:** Look for **Link status** and **Active medium**. With an active link, `1000baseT <full-duplex>` means gigabit in both directions. `100baseTX` means 100 Mb/s. The script uses tools included with FreeBSD.
- **Link history:** A port may briefly establish gigabit, lose carrier, and return at 100 Mb/s. The last section shows recent driver messages when the operating system makes them available.
- **Error counters:** Totals accumulate over time. Run the script again and compare the counts to see whether errors are increasing.

The reported speed describes the local Ethernet link. Internet and file-transfer speeds require separate measurements.
