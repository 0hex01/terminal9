![Truck-kun OutRun](truck-kun-outrun.jpg)

# Terminal9 plugins — latest versions

Current release of every published plugin. All install from the apt repo:

```sh
curl -fsSL https://0hex01.github.io/0hex01-apt-repo/install.sh | sudo bash
sudo apt install <deb-package>
apt search 0hex01   # find terminal9 and the plugin packages
```

| Plugin | Latest | deb package | Repo |
|---|---|---|---|
| 9lab | 1.7.14 | `terminal9-9lab-plugin` | [9lab-1.7.14](https://github.com/0hex01/9lab-1.7.14) |
| 9container | 1.16 | `terminal9-9container-plugin` | [9container-1.16-plugin](https://github.com/0hex01/9container-1.16-plugin) |
| 9eval | 1.2.9 | `terminal9-9eval-plugin` | [9eval-1.2.9](https://github.com/0hex01/9eval-1.2.9) |
| 9vm-kodachi | 1.7.1 | `terminal9-kodachi-plugin` | [9vm-kodachi-1.7.1-plugin](https://github.com/0hex01/9vm-kodachi-1.7.1-plugin) |
| clientweb | 2.16 | `terminal9-clientweb-plugin` | [clientweb_terminal9_plugin-2.16](https://github.com/0hex01/clientweb_terminal9_plugin-2.16) |
| putty | 1.12 | `terminal9-putty-plugin` | [putty-terminal9-plugin-1.12](https://github.com/0hex01/putty-terminal9-plugin-1.12) |
| ssh | 1.11 | `terminal9-ssh-plugin` | [ssh-terminal9-plugin-1.11](https://github.com/0hex01/ssh-terminal9-plugin-1.11) |

## 9lab — script security and testing laboratory

Analyzes, tests and safely executes scripts you don't trust. Static
analysis runs as ordinary Python; dynamic tests reuse Terminal9's own
bubblewrap sandbox recipe — the script runs in a disposable namespace (no
host home, no network, read-only system) while every syscall attempt is
captured for the report. Works inside a Terminal9 pane and inside the
Kodachi guest — Python 3 standard library only, `strace` used when
available, everything else degrades cleanly.

Command groups: **analysis & security** (`9malware`, `9intent`,
`9obfuscation`, `9deobfuscate`, `9privilege`, `9persistence`,
`9credentials`, `9exfiltration`, `9destructive`, `9depscan`, `9payload`,
`9permissions`), **testing** (`9syntax`, `9logic`, `9loop`, `9deadcode`,
`9depcheck`, `9distrotest`, `9envtest`, `9profile`, `9race`, `9memleak`,
`9errors`, `9fuzz`, `9debug`, `9trace`), **unique features** (`9ghost`,
`9timetravel`, `9explore`, `9canary`, `9fingerprint`, `9chaos`,
`9impact`, `9compare`, `9sandboxgen`, `9simnet`), **reports** (`9scan`,
`9report`, `9test` GTK monitor dashboard, `9full`).

Ships `9lab-report.so` (GTK report window) alongside the loader; built
by `make`.

## 9container — distro container panes

Replaces a pane with a rootless `podman`/`docker` distro shell — the
pane stays broker-registered so `9*` commands work inside the container
via the bundled static `9cmd` helper. See [CONTAINERS.md](CONTAINERS.md)
for the full 41-image distro menu, usage, and limits (docker NAT bypasses
pane gating; no kernel isolation — use `9vm` for that).

Commands: `9container [image]`, `--private`, `--window`, `9container
pull`, `9container ls`.

## 9eval — evaluation engine in panes

Bundles the 9eval evaluation engine into Terminal9 panes. `9eval` runs
the full CLI (`scan` `security` `test` `run` `compare` `benchmark`
`report` `history`); `9score` prints a five-axis project score +
findings; `9lint` is static analysis only; `9eview` opens the native ABI
report window (score bars + findings table, `--scan` for static only,
`--no-test-relax` to score fixtures at full severity); `9evcomp`
evaluates two files side by side; `9evhist` shows recent evaluations.

History in `~/.local/share/eval/history.db`; ships the
`9eval-report.so` native module; `make sync` refreshes the bundled
engine snapshot.

## 9vm-kodachi — Kodachi XFCE guest

Native ABI v1 plugin that boots the Kodachi XFCE live ISO in QEMU inside
a pane (`9vm-kodachi`) or a desktop window (`9vm-kodachi gui`). Kodachi
OS by Warith Al Maawali. The launcher auto-finds a `kodachi*.iso` in
`~/Downloads`/`~/Desktop`/`~/Documents`/`~`, verifies it against the
published SHA-512, and copies it into the ISO folder.

VM commands: `9save`/`9vmsave` keeps a named workspace (24 GiB
LUKS-encrypted QCOW2, AES-GCM paused state), `9vmpause`/`9pause` freezes
RAM/device state and returns to the host, `9vmopen` resumes,
`9vmdelete` removes. KVM when available, software emulation otherwise.

## clientweb — CEF terminal/browser workspace

Desktop terminal/browser workspace built around Chromium 156 via CEF —
the embedded Blink engine renders CSS, images, JavaScript, forms, media
and responsive layouts without launching an external browser. Ships as a
native plugin plus a standalone `clientweb-app`; the deb fetches the CEF
runtime from the repo's `cef-runtime` release.

Commands: `clientweb <url|search>`, `clientweb --search`, `clientweb
hash --algorithm sha256 <file>`, `clientweb help`.

## putty — real PuTTY embedded via XEmbed

Embeds the real `putty` program inside Terminal9 panes via XEmbed —
native plugin (`putty-terminal9.so`) and standalone app
(`putty-terminal9-app`) from one source. Each PuTTY window gets its own
notebook tab labeled with the host; the Configuration box respawns in
the first tab and keystrokes are forwarded to the embedded plug. Uses a
patched `putty` binary (`putty9`) that calls `t9_request_plug()` for a
`GtkSocket` XID per top-level window.

## ssh — PuTTY-style multi-protocol terminal

A PuTTY-style multi-protocol terminal implemented as a native plugin
(`ssh-terminal.so`) and standalone app (`ssh-terminal-app`) from one
source. The session configuration mirrors the PuTTY 0.83 config box —
category tree (Session, Terminal, Window, Connection with
Data/Proxy/Telnet/Rlogin/SSH/Serial/SUPDUP) with every option delegating
to the equivalent real backend (`ssh -o`, `nc -X`/`socat` proxying,
`ControlMaster` sharing, etc.). Bundles a `telehack` session preset;
installs `inetutils-telnet` when `/usr/bin/telnet` is missing.
