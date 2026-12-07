# wsl-loopback-fix

[![CI](https://github.com/fr1pp/wsl-loopback-fix/actions/workflows/ci.yml/badge.svg)](https://github.com/fr1pp/wsl-loopback-fix/actions/workflows/ci.yml)

On WSL 2 with `networkingMode=mirrored`, Windows can corrupt the TCP packets it sends to WSL over `127.0.0.1`. Connecting from WSL to a local port that nothing listens on then hangs until it times out instead of failing at once ([microsoft/WSL#10855](https://github.com/microsoft/WSL/issues/10855)). Programs that probe a local port before starting their own server, such as `adb` and `sccache`, get stuck on this. On some machines, connections between Windows and WSL over `127.0.0.1` fail altogether ([#41137](https://github.com/microsoft/WSL/issues/41137), [#40343](https://github.com/microsoft/WSL/issues/40343)).

wsl-loopback-fix stops Windows from corrupting them.

## Check whether you have it

In WSL, connect to a port that nothing uses:

```sh
curl --noproxy '*' -m 5 http://127.0.0.1:23456
```

With the bug, this times out after 5 seconds. Without it, or with the fix installed, it fails at once.

## Install

In an elevated PowerShell on Windows:

```powershell
irm https://github.com/fr1pp/wsl-loopback-fix/releases/latest/download/wsl-loopback-fix.ps1 | iex
```

It adds two Windows Filtering Platform filters, which take effect at once and stay in place across restarts. The [script](wsl-loopback-fix.ps1) is short, so you can read it first.

## Remove

```powershell
& ([scriptblock]::Create((irm https://github.com/fr1pp/wsl-loopback-fix/releases/latest/download/wsl-loopback-fix.ps1))) -Remove
```

## How it works

Windows sends `127.0.0.1` traffic for WSL through its loopback path to WSL's `loopback0` interface. On that path it can skip computing a packet's TCP checksum and leave it for the virtual switch, with a note of where the TCP header starts.

That note counts from the start of the IP header. The switch counts from the start of the Ethernet frame, 14 bytes earlier, so it writes the checksum 14 bytes too early, on top of the TCP destination port:

```
byte   0          14         34         36         38      50
       +----------+----------+----------+----------+--...--+----------+
       | Ethernet | IP       | src port | dst port |       | checksum |
       +----------+----------+----------+----------+--...--+----------+
                                        ^                  ^
                                        written here       belongs here
```

The packet arrives in WSL addressed to a port nobody is using, and Linux ignores it. The misplaced checksum was first identified in [#41137](https://github.com/microsoft/WSL/issues/41137); Microsoft hasn't confirmed the cause.

With Windows' default settings, only the resets that refuse a connection are sent this way. The refusal never arrives, so the program in WSL waits until it times out.

Two things send whole connections this way, and they then fail: a QoS policy, which an organisation's Group Policy often sets, and a disabled Network Data Usage service (`Ndu`), which is often the result of "debloat" or gaming tweaks.

Windows only leaves loopback checksums for later while certain filtering layers are empty. The fix adds one filter to each of the outbound transport layers for IPv4 and IPv6. Their condition is a network interface that doesn't exist, so they never match a packet and neither block nor allow anything, but with them present Windows computes loopback checksums itself.

A running Wireshark or Npcap loopback capture puts filters of its own in those layers, which is why the bug can vanish while you are debugging it.

On one machine, requests that open a new loopback connection were about 1% slower with the filters, and bulk transfers showed no measurable change.

## Limits

- The fix has been verified against the bug on two machines: x86_64 with Windows 11 build 26200, and ARM64 with build 28000 ([report](https://github.com/microsoft/WSL/issues/41137#issuecomment-7436669537)). The script is also tested on Windows Server 2025, but not against the bug there.
- Connections from Windows to WSL over `[::1]` fail with or without the fix. Linux discards `::1` packets that arrive on `loopback0`.
- A Windows update could stop the filters from helping. They would do no harm, and the hang would return.
- Once Microsoft fixes the bug, the filters do nothing and can be removed.

## Licence

[MIT](LICENSE)
