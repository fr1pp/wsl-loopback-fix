# wsl-loopback-fix

[![CI](https://github.com/fr1pp/wsl-loopback-fix/actions/workflows/ci.yml/badge.svg)](https://github.com/fr1pp/wsl-loopback-fix/actions/workflows/ci.yml)

On WSL 2 with `networkingMode=mirrored`, Windows can corrupt the TCP packets it sends to WSL over `127.0.0.1`. Connecting from WSL to a local port that nothing listens on then hangs until it times out instead of failing at once ([microsoft/WSL#10855](https://github.com/microsoft/WSL/issues/10855)). Programs that probe a local port before starting their own server, such as `adb` and `sccache`, get stuck on this. On some machines, connections between Windows and WSL over `127.0.0.1` fail altogether ([#41137](https://github.com/microsoft/WSL/issues/41137), [#40343](https://github.com/microsoft/WSL/issues/40343)). wsl-loopback-fix stops Windows from corrupting them.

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

Windows sends `127.0.0.1` traffic for WSL through its loopback path to WSL's `loopback0` interface. On that path it can leave a packet's TCP checksum for the virtual switch to fill in, recording where the TCP header starts counted from the IP header. The switch counts from the start of the Ethernet frame, 14 bytes earlier, so the checksum lands on the TCP destination port, or on the IP header's length field for packets sent on Windows' fastest path. Linux can't use either packet. With Windows' default settings only the resets that refuse a connection are sent this way, which causes the hang. Two things send whole connections this way, and they then fail: a QoS policy, which an organisation's Group Policy often sets, and a disabled Network Data Usage service (`Ndu`), which is often the result of "debloat" or gaming tweaks. The misplaced checksum was first identified in [#41137](https://github.com/microsoft/WSL/issues/41137); Microsoft hasn't confirmed the cause.

Windows only leaves loopback checksums for later while certain filtering layers are empty. A running Wireshark or Npcap loopback capture puts filters of its own there, which is why the bug can vanish while you are debugging it. The two filters sit in the outbound transport layers for IPv4 and IPv6. Their condition is a network interface that doesn't exist, so they never match a packet and neither block nor allow anything, but with them present Windows computes loopback checksums itself. On one machine, requests that open a new loopback connection were about 1% slower with the filters, and bulk transfers showed no measurable change.

## Limits

- The fix has been verified against the bug on one x86_64 machine running Windows 11 build 26200. The script is also tested on Windows Server 2025 and Windows 11 on ARM, but not against the bug there.
- A Windows update could stop the filters from helping. They would do no harm, and the hang would return.
- Once Microsoft fixes the bug, the filters do nothing and can be removed.

## Licence

[MIT](LICENSE)
