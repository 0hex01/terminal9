![Guvf vf n cebqhpgvba ol 5urk56 jvgu pbcljevgr orybatvat gb Zvpunry ZpPyher. Vg snyyf haqre gur ZVG Yvprafr. Hfr bs guvf cebwrpg be nal cneg gurer-va fubhyq or perqvgrq gb Zvpunry ZpPyher be fvzcyl 5urk56.](https://img.shields.io/badge/-Guvf_vf_n_cebqhpgvba_ol_5urk56_jvgu_pbcljevgr_orybatvat_gb_Zvpunry_ZpPyher%2E_Vg_snyyf_haqre_gur_ZVG_Yvprafr%2E_Hfr_bs_guvf_cebwrpg_be_nal_cneg_gurer--va_fubhyq_or_perqvgrq_gb_Zvpunry_ZpPyher_be_fvzcyl_5urk56%2E-red?style=for-the-badge)

## 3.9.39

- Move every pane command off PATH: only `terminal9` stays on PATH.
  `terminal9 9cmd` dispatcher inside the binary; `9help`, `9ram`,
  `9gui`, `9paste` and `terminal9-networkctl` are C++ subcommands;
  `9history` and `9signed-*` moved to /usr/libexec/terminal9/ — all
  reached through bash functions the pane rcfile defines, so nothing
  `9*` resolves from a bare shell.
- The bundled `example` reference plugin is no longer installed by
  default: the deb stages its loader, .9help fragment and native .so
  dormant at /usr/share/terminal9/example/ (outside every scanned dir).
  Convention: plugins arrive only through the two gated paths — apt or
  `plugin` — so opt in with
  `plugin /usr/share/terminal9/example/example.bash` (sudo-gated like
  every plugin install). Convention: installed is not loaded — a
  plugin's own name typed bare is the activator (`example`, `9eval`,
  `9lab`): it registers the plugin's 9help sections and flips its
  loaded flag; other commands refuse with "Run <name> first" until
  then. 9py inside its windows (a window's pane counts as loaded);
  the loader's `9pyfiglet` spawns the window. Older packages' copies
  are dropped by the postinst.
- Wipe-before-install convention: `plugin` and the pane-side payload
  sync now clear ALL of a plugin's old files before installing — the
  previous manifest and the new sibling `<loader>.manifest` run at
  upgrade scope (user `data`/`homefile` survive), which also sweeps
  strays no manifest registered (a stale `native-example-test.so` in
  the user dir out-sorted and shadowed the shipped `.so`). `plugin`
  installs the manifest sidecar too; the example payload ships one.
- Removal convention documented: `delete plugins` runs the same
  manifest at full scope — file/dir/glob plus the data/homefile state
  upgrade scope preserves — after confirming the printed path list,
  then removes loader + manifest and offers to purge the owning apt
  package. Install wipes at upgrade scope; delete at full scope.
- example plugin: fixed renders silently producing nothing — helper
  children inherited the launching pane's cwd, and `python -m
  pyfiglet` resolves cwd first on sys.path, so a stray ~/pkg_resources.py
  or ~/logging.py shadowed stdlib and every render exited 1 with no
  output. Helpers now spawn from the plugin data dir (a controlled cwd)
  and stderr is captured: a failed render shows its traceback in the
  view instead of a blank buffer. Also drains buffered output on HUP so
  long renders (the 400+ font list) can't truncate.
- `9passwordx status` (also `-status`/`--status`) reports whether the
  credential window is armed, how much time is left, and whether the
  sudo ticket is still live or has lapsed to a prompt.



## 3.9.38

- ABI: documented the plugin-window keybinding contract end to end —
  terminal9-native-plugin.h "Keyboard shortcuts in plugin windows —
  REQUIRED", README section, abi.html KEYBOARD + pane-env articles, and
  plugins/terminal9-window-controls.h shipped as the shared helper.
- plugins/native-example.cpp rebuilt into the sectioned reference
  implementation: brokered 12-row pane on top, pane env contract
  (TERMINAL9_RESOURCE_ROOT/SOURCE_ROOT/LAUNCHER/RAM_LAUNCHER — fixes
  9help's set -u crash), root+VTE key-press-event shortcut dispatch via
  t9_shortcut_for_event, pyfiglet app widget (font + size combos,
  mirror/flip toggles, copy/save), per-window control socket + shared
  dispatch, title from descriptor name.
- plugins/example.bash rewritten as the heavily-commented loader
  reference: fig/figfont/figfonts/figinfo mirror into the widget
  (text -> entry, font -> combo) inside example windows, 9py widget
  commands over the socket, window-gated 9help section via
  TERMINAL9_9HELP_SECTIONS; example.9help documents the full fig surface.

## 3.9.35

- Batch window launches (9full opens a window per report) no longer prompt
  for the sudo password once per file: background/plugin-spawned launches
  now ride the shared sudo timestamp instead of `sudo -k` invalidating it,
  so a batch prompts at most once. Interactive pane launches still
  re-authenticate every time.

## 3.9.34

- Added the Truck-kun OutRun thumbnail to Terminal9 and plugin documentation.

## 3.9.33

- 9history: `-u`/`--unlock` flag jumps straight to the sudo unlock
  prompt even from a locked pane — no need to land in the locked browser
  first. Locked-view `u` unchanged.

# Changelog

## 3.9.32

- Pane hyperlinks (OSC 8): allow_hyperlink is now on and Ctrl+Click opens
  the target URI through the desktop's default handler — file:// targets
  land in the file manager. Plugins like 9container can print a clickable
  host path by wrapping it in the standard \e]8;;file://path\e\ OSC 8
  sequence.
- 9history: when the pane's history session is active but the entry unlock
  prompt is declined or fails, the browser now opens in the locked view
  instead of exiting — the "u unlock (sudo password)" option is always
  reachable, never hidden behind an entry prompt.

## 3.9.31

- New application icon (round 0hex01 logo): replaces
  /usr/share/icons/hicolor/512x512/apps/terminal9.png and the About
  dialog now sets logo-icon-name so it shows the same icon. The startup
  splash artwork is unchanged.
- 9history: the locked-mode "u unlock" key was unreachable — the
  locked-state guard consumed every key before the u handler ran. The u
  branch now sits above the guard, so pressing u in the locked browser
  runs the sudo unlock flow as the menu advertises.

## 3.9.30

- New /usr/libexec/terminal9-plugin-maint: the shared maintainer-script
  body for every terminal9-*-plugin deb. Plugin packages now ship only
  their payload plus metadata (files.list / seeds.list / stale-loaders /
  <loader>.bash.manifest) and their postinst/postrm exec this helper —
  install/upgrade wipes superseded files first (old versioned loaders like
  clientweb-2.15-terminal9.bash, prior manifests, manifest-registered
  cruft, whole replaced payload dirs), remove/purge runs manifests at full
  scope so the plugin vanishes from `list plugins` and `delete plugins`
  with no leftovers. Fixes a postrm ordering bug where the manifest was
  deleted before its data/homefile/glob entries could run.
- Pane-side payload reconciliation: the plugin directory watcher now also
  stamps /usr/lib/terminal9-plugins and converges user copies — missing or
  changed payload files install, stale loaders named by a payload's
  stale-loaders list are cleaned via their manifest, and loaders+manifests
  no payload provides (deb removed, or files left by old packages) are
  wiped at full scope. Manual `plugin`-installed files have no manifest
  and are never touched.
- 9history: works from a locked pane — opens with "History is locked",
  and `u` authenticates with the sudo password to unlock and edit the
  history there (the pane's shell history stays locked until it is
  re-authenticated). Previously it just errored "Authenticate first".

## 3.9.29

- ticket-watch now refreshes the shared sudo record (`sudo -n -v`) while
  a 9passwordx deadline is armed — sudo's timestamp_timeout (~15min) is
  shorter than typical deadlines, so the ticket used to lapse mid-window
  and armed launches/pane sudos prompted anyway.
- Launch gate honors the armed 9passwordx deadline: armed launches ride
  the shared ticket (`sudo -v` stays silent while it lives and prompts
  only if it lapsed); unarmed launches always re-authenticate via
  `sudo -k` + `sudo -v`. Concurrent launches
  (9full opens a window per report) are serialized on a per-user flock
  so sudo prompts arrive one at a time instead of stacking on the same
  pane tty and racing for the password line.
- History unlock rides an armed 9passwordx ticket instead of wiping it:
  the unconditional `sudo -K` destroyed the armed record at every pane
  spawn, so each later in-pane sudo prompted anyway (9passwordx looked
  dead). An armed pane now refreshes/rides the ticket — silent while it
  lives, prompting if it lapsed — and unarmed panes keep the -K + NOPASSWD
  probe + prompt path.
- The pane approval monitor now ignores SIGHUP: the pane's process group
  is orphaned (GUI parent lives in another session), so a member stopping
  — e.g. SIGTTIN when a caller's sudo gate steals tty foreground — makes
  the kernel HUP the whole group, killing the monitor, closing the broker
  control socket, and getting the pane's whole cgroup SIGKILLed mid-
  prompt. Also logs monitor crashes and broker exit reasons (lease-eof /
  control-eof / exception) to broker.log.
- Launch gate no longer steals tty foreground for backgrounded callers
  (plugin window launches): pane process groups are orphaned — the GUI
  parent lives in another session — so a fg swap made the kernel HUP the
  whole group once a member stopped on SIGTTIN. That storm killed the
  pane's history-unlock sudo mid-read (sudo EIO / "conversation failed"),
  killed the monitor, and the broker then SIGKILLed the pane's cgroup.
  Backgrounded launches now prompt through the GUI askpass instead, which
  also stops the storm eating armed 9passwordx tickets between windows.
- The memory-only notice now points at a real escape hatch: `9history` in a
  locked pane re-runs the spawn unlock in-shell (a child process can't
  inject history into its parent), then falls through to the browser.

## 3.9.28

- History unlock now flushes the tty input queue with tcflush(TCIFLUSH)
  instead of a non-blocking read: canonically-buffered input without a
  newline (a lone Esc or arrow key) is invisible to read/select, so it
  survived the 3.9.27 drain and still fired VINTR the moment sudo
  switched the tty to raw mode — the prompt appeared to skip on every
  pane, not just Kodachi.

## 3.9.27

- History unlock drains tty input queued before the sudo prompt: a
  buffered Enter or Esc could skip the "press Esc to cancel" prompt on
  panes that start a shell after other work (e.g. the Kodachi host
  shell while QEMU boots).
- Pane broker no longer kills the pane's cgroup when a reattach
  handshake races the watcher's connect timeout (a BrokenPipe/early
  close on the reply previously triggered `cgroup.kill` and destroyed
  every window during heavy I/O like plugin removal).

## 3.9.26

- Launch gate re-authenticates on every window spawn again: `sudo -k`
  runs before `sudo -v` so a live cached ticket no longer skips the
  prompt on ctrl+alt+t. An unexpired `9passwordx` deadline opts out and
  rides the armed ticket silently.


## 3.9.25

- Native plugin ABI: `display_backend()` host call reports the GDK
  backend (x11/wayland/broadway/quartz/win32) so graphical plugins can
  adapt; takeover windows run on every GDK backend.


## 3.9.24

- Republish so the npm package README carries the apt-repo install
  instructions (no functional changes from 3.9.23).


## 3.9.23

- README: document the apt repo as the preferred install method.



## 3.9.22

- README gains a fenced ASCII-art banner

## 3.9.20

- The launch gate no longer uses `sudo -k`: a live cached ticket
  (9passwordx) now covers window launches — plugin-spawned windows like
  the 9lab dashboard and 9eval report no longer prompt per spawn, and
  launches no longer invalidate the shared ticket for other panes. A
  fresh password is still required when no ticket is valid.

## 3.9.19

- Plugin windows now get working standard menus instead of a stripped
  bar: File gains a real Print item (prints the plugin's text view,
  paginated through GtkPrintOperation), Edit gains Copy / Paste /
  Select All routed to the focused widget (text view or editable,
  with the VTE path as fallback) plus Preferences, and View gains the
  zoom trio alongside Fullscreen.

## 3.9.18

- The launch gate now claims the tty foreground itself before sudo
  prompts and hands it back after: a `terminal9 … &` launch (e.g. from a
  plugin function that still backgrounds the call) no longer leaves the
  sudo prompt SIGTTIN-stopped and invisible — the password prompt shows
  in the pane either way.

## 3.9.17

- Always-on sudo ticket watcher (`terminal9-ticket-watch`, a
  globally-enabled systemd --user service with a bashrc fallback spawn):
  the shared `timestamp_type=global` record is now killed whenever NO
  terminal9 window process exists — including records minted by plain
  `sudo` in other terminals while terminal9 is closed.
- Fix: `sudo -nK` is a usage error that silently does nothing — the old
  `9passwordx` enforcer's record kill never actually ran, so neither the
  deadline nor the last-window-close enforcement ever fired. The watcher
  uses standalone `sudo -K`, which is a silent no-op on a missing record.
- `9passwordx` no longer spawns a per-invocation enforcer; it just arms
  the deadline file the watcher reads. `9passwordo` no longer kills the
  watcher — it guards records for the whole session.

## 3.9.16

- The launch gate now probes the controlling terminal (`/dev/tty`)
  instead of `isatty(stdin)`: plugin-spawned windows (9lab dashboard,
  9eval reports, 9container windows, ClientWeb) keep the pane's session
  until the gate passes, so the sudo prompt lands in the calling pane —
  no GUI helper, and no silent SIGTTIN stop for backgrounded launches.
  The askpass helper is now only for truly tty-less launches (desktop
  icon, post-RAM-session reopen).
- 9eval 1.2.3 / 9container 1.4 / clientweb 2.14 / 9lab 1.7.5 ship the
  matching spawn-side fixes: no more `&`-detached or `setsid` window
  launches (a backgrounded launcher's sudo prompt stopped unseen — this
  is why `9eview` printed `[2] <pid>` and nothing else).

## 3.9.15

- `9passwordx` prints a scope warning: sudo timestamp records are
  per-user, so every process under the account — not just terminal9 —
  can sudo without a prompt while the credential window is open.
- Fix: the last-window-death check counted `terminal9 --history-session`
  coprocesses as windows (comm match), so a lingering history session
  kept the sudo record alive after the last window closed. The enforcer
  now matches the full command line and only counts real window
  processes (`terminal9` / `terminal9 --ram-instance`).

## 3.9.14

- All password entry now happens on the pane's own terminal — the GTK
  askpass helper is no longer used by the session gate (`9ram`/`9vm`/
  `9sandbox`), the VM-disk unlock, or the sandbox network approval.
  When no cached sudo ticket exists, sudo prompts directly on the
  pane's tty, so `9passwordx` and sudo's shared timestamp record cover
  every gate the same way. The network approval hands the tty's
  foreground process group to the sudo prompt (and restores it after)
  so a sandboxed app can't swallow the password; Ctrl+C cancels it.
- The `askpass` helper remains installed solely for launching
  `terminal9` without a terminal (desktop icon / launcher), where no
  tty exists to prompt on.

## 3.9.13

- `9passwordx` now dies when the last terminal9 window closes: the
  detached enforcer polls for any terminal9 process and removes the
  shared sudo record when none remain — a credential window no longer
  survives an app restart. Deadline enforcement still caps the window at
  N minutes even if sudo activity elsewhere refreshes the record

## 3.9.12


## 3.9.12

- fix upgrades killing the running window: postinst restarted
  terminal9-network.socket, and every pane shell lives inside a
  per-connection broker service cgroup bound to that socket — the restart
  stopped every broker and closed every pane. postinst now uses `start`,
  which is a no-op when the socket is already active

## 3.9.11


## 3.9.11

- new `9passwordo` command: turns a `9passwordx` window off — kills the
  deadline enforcer and removes the shared sudo record immediately so
  sudo prompts again
- silence the `setsid` job-completion notice `9passwordx` printed (the whole
  enforcer script dumped to the pane): `disown` the launch and let the
  detached enforcer record its own pid, so re-runs no longer spawn
  duplicate enforcers

## 3.9.10


## 3.9.10

- fix `9passwordx` never caching credentials: `sudo -k -v` prompts but does
  not store a timestamp record (the -k "ignore cached credentials" rule
  also suppresses the timestamp write). Now runs a bare `sudo -k` to
  invalidate any existing record — still always prompts — followed by
  `sudo -v`, which actually records the timestamp

## 3.9.9

- the package now ships `/etc/sudoers.d/terminal9-tickets`
  (`Defaults timestamp_type=global`): one sudo timestamp record per user
  covers every pane, helper and plugin process — a `9passwordx` window
  applies system-wide instead of per-pane. postinst validates the drop-in
  with `visudo -c` and removes it if it fails
- `9passwordx` deadline is now enforced by a detached process that removes
  the sudo record at expiry, so the window cannot be extended past N
  minutes by sudo activity in other panes; an idle pane still lapses via
  sudo's own timestamp_timeout since the prompt-hook refresh only runs on
  activity

## 3.9.8

- `terminal9` now requires a fresh sudo password at launch before the
  window loads (deliberately ignores cached credentials; askpass GUI
  used when there is no tty)
- new `9passwordx <minutes>` pane function: validates the sudo password
  once, then a prompt hook refreshes the pane's sudo ticket until the
  deadline (the ticket is then removed). Works with sudo's default
  ppid-keyed timestamps — covers sudo, plugin commands, and
  terminal9-networkctl disable/enable in that pane
- `terminal9-networkctl` is also a pane function that runs the privileged
  re-exec through the shell so it shares the pane's sudo ticket
- cached sudo credentials are now honored everywhere they were previously
  invalidated: `terminal9-networkctl disable/enable`, network approval
  (`launch.py`), sandbox/VM/RAM session auth (`session-auth.py`), VM key
  export (`vm-session.py`), and `9signed-on`/`9signed-off` — each falls
  back to its normal prompt when no valid timestamp exists. The Bash
  history unlock (`history.bash`, `9history`) still requires fresh
  verification

## 3.9.6

- terminal9-networkctl disable/enable now prompts for the sudo password in
  the terminal instead of the askpass GUI window
- plugin deb removal (apt remove) now also runs the plugin cleanup manifest,
  deleting the seeded ~/.config plugin files like `delete plugins` does

## 3.9.5

- 9help no longer hardcodes the 9container command list: plugin help now
  appends only while the plugin is loaded in the pane, via the
  TERMINAL9_9HELP_SECTIONS dispatcher convention documented in
  ABI_PLUGIN.md (the same mechanism 9lab, ssh, putty and clientweb use).

## 3.9.4

- 9help documents the 9container plugin commands and now prints *.9help
  fragments shipped beside plugin loaders, so plugins can extend help
  output without patching the core script. Files that had never been
  scanned by 9eval (extensionless helpers: 9apt, 9install, pane-command,
  history-helper, the 9* shell scripts) got their first hardening pass:
  set -u added to the POSIX-sh helpers and per-item loop work annotated.

## 3.9.3

- Performance + error-handling hardening pass (9eval): per-iteration
  os.path/stat calls hoisted or batched in the network helpers, literal
  membership tests moved to frozensets, plugin-loader loops no longer
  spawn awk/grep per row, and vm-session.py split under the 800-line
  threshold. Error guards added to the remaining unguarded own scripts.

## 3.9.2

- Shell hardening pass (9eval): all privileged calls in the plugin loader
  route through a single audited _t9_sudo helper; recursive deletes now
  guard against empty/root paths; intentional glob expansions and the
  elevated-call boundary are annotated.

## 3.9.1

- Rebuilt as 3.9.1 so installs that already received 3.9 upgrade cleanly via
  apt (the deb content is unchanged: original splash, new app icon).

## 3.9

- App icon: the desktop entry now ships its own icon (new Terminal9 mark,
  hicolor 512x512) instead of the generic utilities-terminal system icon.

## 3.8

- Pane commands and shell helpers that take arguments now print real-world
  usage examples alongside the usage line (9private, 9sandbox-net, 9netns,
  9vm, 9gui, 9paste).

## 3.7

- plugin <file> now adopts the matching apt package automatically instead of
  prompting, so plugins installed through the plugin command are managed by
  apt upgrade by default. A failed apt install (offline, repo missing) still
  falls back to the plain file copy.

## 3.6

- plugin <file> now recognizes loaders provided by packaged plugins (via the
  new /usr/share/terminal9/plugin-packages registry) and offers to install
  the apt package instead of copying the file, so plugins installed through
  the plugin command are managed by dpkg and kept current by apt upgrade.
  The file itself is still installed either way; the apt step only adds
  package tracking. `adopt plugins` scans the user plugin dir and installs
  the matching packages so plugins installed by file on older releases
  become managed too.

## 3.5

- delete plugins now unregisters the plugin from the pane loaded and seen
  registries, so list plugins no longer shows deleted plugins as
  [removed] and a later reinstall auto-loads again.

## 3.4

- Pane network mode (terminal9-networkctl enable/disable) is persisted in
  the pane dir and restored on broker re-attach, so a pane keeps its
  approval setting across terminal9 reinstalls instead of resetting to
  gated.

## 3.3

- `delete plugins` now retries failed removals with `sudo` (root-owned
  artifacts left by package postinsts, e.g. fetched runtimes), listing the
  exact paths and falling back to a printed manual command.

## 3.2

- `delete plugins` now offers to `apt purge` the owning plugin package
  (resolved through `/usr/lib/terminal9-plugins/` ownership) so a deleted
  plugin no longer shows as still installed to apt. It also lists orphaned
  plugin packages whose loader was already removed (purge-only rows), removes
  plugin data from both `~/.config/terminal9/plugin-data/` and
  `${XDG_DATA_HOME:-~/.local/share}/terminal9/`, and understands two new
  cleanup-manifest kinds: `glob` (patterns inside the plugin dir, e.g.
  versioned sidecars) and `homefile` (one file relative to `$HOME`, e.g.
  `.putty/sessions/localdemo`).
- The plugin framework file is watched alongside the plugins directory:
  upgrades to `plugin`, `delete`, `reload`, and the watcher itself reach
  already-open panes automatically (and via `reload plugins`), without
  re-running plugin loaders' side effects.
- Keep pane networking alive across a `terminal9-network` broker restart (for
  example while `apt install --reinstall terminal9` runs inside a pane):
  per-pane nft queues now carry the `bypass` verdict flag so outbound traffic
  flows unfiltered while the broker is down instead of stalling forever, and
  each cgroup pane spawns a reattach watcher that re-registers its gate with
  the new broker over a new `A` handshake (verified by cgroup membership) and
  respawns the approval monitor. Pane shells no longer need to be closed or
  dropped out of their cgroup after a reinstall.

## 3.1

- Blink `Loading`, `Opening`, `Saving`, and `Pausing` at the terminal cursor without adding text to scrollback.
- Restore the original host shell and its history session after a VM or sandbox exits or a VM pauses.
- Blink `Saving` during workspace saves and `Pausing` until the VM pauses or reports a failure.
- Blink `Loading` during quiet intervals in VM startup and resume. Remove it when the prompt is ready.
- Place Kodachi QEMU beside Terminal9 on X11 and disable the unused graphical serial login.
- Add `vmpause` and `9vm-pause` as aliases for `9pause` on the host and in newly provisioned guests.
- Reload deleted launchers on reinstall and let bundles opt into authenticated reinstallation when their launcher is unchanged. This repairs missing Kodachi VM files in an active pane.
- Add the optional `9vm-kodachi` console and `9vm-kodachi gui` desktop through the existing ABI v1 agreement module and new pane requests `K` and `J`.
- Keep a protected host prompt available during a Kodachi desktop session. Save, pause, resume and delete through the shared VM manager.
- Create 24 GiB Kodachi persistence disks from an in-memory seed and verify LUKS encryption at launch and reopen. Encrypt paused RAM and device state with AES-GCM.
- Accept `9vm gui` as an alias for `9vm-gui` and support guest reboots in Kodachi desktop mode.
- Fix protected pane startup and sandbox status reporting on Kodachi.
- Fix VM pause after renaming a running guest and deliver the desktop installer on the seed CD.
- Close expired password dialogs and improve repository downloads with 9apt.

## 3.0

- `terminal9 --version` prints the installed version without starting a window
- The deb now vendors `pasta`, `genisoimage` + `libmagic`, and the
  `netfilterqueue` Python module under `/usr/libexec/terminal9/vendor/`, so
  installs work on systems without Debian repos (e.g. Kodachi) — the distro
  packages moved from `Depends` to `Suggests` and are still preferred when
  present
- `9help` documents `9gui` with a usage example and `terminal9 --version`
- User-definable keyboard shortcuts: Help → Keyboard Shortcuts lists the
  effective bindings; clicking one captures a new combo that overrides the
  default, Save persists to `~/.config/terminal9/shortcuts.conf`, and
  Delete restores the defaults. `9help` shows the user's own keys
- Network approval popups defer while a pane's history-unlock password
  prompt is pending, surfacing after the password or Esc resolves it
- New `terminal9-plugin-shell.bash` gives plugin-embedded shells the
  pane history contract: vault prompt at start, Esc for a memory-only
  session, `HISTFILE` pinned to `/dev/null`
- Carries the 2.8.20 feature set: `9vm-gui` desktop guests with Terminal9
  preinstalled, `9vmpause`/`9pause` name-then-snapshot flow, `(paused)`
  labels, and full `9*` command parity inside guest shells

## 2.8.20

- `9vmpause` prompts to name the workspace, saves it, then snapshots
  the live VM; paused VMs show `(paused)` in the `9open`/`9vmopen` lists
- Guests get the full `9help` command set; `9vm-gui` guests ship with
  Terminal9 installed from the bundled deb (no apt-repo dependency)

## 2.8.19

- `9vm-gui` starts the Debian VM with a graphical QEMU display window
  alongside the serial console in the pane.
- `9vmpause` is now a host-side pane command too, and no longer needs a
  prior `9save` — unsaved VMs are kept under their generated name. Paused
  VMs are marked `(paused)` in the `9open`/`9vmopen` pickers.
- Bump the prepared Debian guest base to v4 so newly provisioned guests
  gain the `9vm-gui` host-control command alongside the existing set.
- Auto-login `terminal9` on the guest's virtual console (`tty1`) so the
  `9vm-gui` display window lands on a shell instead of an unusable login
  prompt — matching the serial console. `root` also gets password `toor`
  for direct console login, printed to the pane when a GUI VM starts.
- Persist each VM's display preference (`gui` flag in the workspace conf):
  `9vmpause` closes the GTK window with QEMU, and `9vmopen` reopens a
  GUI VM's display instead of resuming headless.
- `9vm-gui` provisions a separate desktop base (v1): XFCE + LightDM
  auto-login plus the Terminal9 package installed from the maintainer
  APT repository, while `9vm` keeps the lean headless base (v5).
- Provision `9help` inside every guest with a VM-accurate command
  reference.
- Attach a USB tablet to GUI VMs so the QEMU GTK window tracks the
  pointer absolutely (mouse and trackpad) — the default relative PS/2
  mouse is unusable there.
- Bump the desktop base to v2: explicit graphical.target + lightdm
  enablement so GUI guests boot straight into the XFCE desktop, and
  virtio-vga for proper display resolution.
- Add virtio-tablet/virtio-keyboard input devices and GTK grab-on-hover,
  and pin xserver-xorg-input-libinput in desktop guests — pointer input
  now works in X sessions regardless of the guest's USB stack state.
- Pass an opt/terminal9.gui fw_cfg flag to GUI launches; a provisioned
  terminal9-desktop-setup service reads it and auto-installs the
  XFCE/LightDM/Terminal9 desktop stack on any guest that lacks one —
  headless guests self-convert on their first 9vm-gui boot. Bases
  bump to headless-v6 / desktop-v3.
- Desktop v4: install xserver-xorg-video-all — Xorg was dying with
  "no screens found" because no video driver claimed virtio-gpu
  (vesa refuses kernel-bound devices). The self-upgrade check now
  runs per-package so partially-provisioned guests heal too.
- Install linux-image-amd64 in GUI guests and purge the cloud kernel —
  Debian's cloud kernel ships zero DRM/GPU drivers, so X could never
  find a screen. Self-upgrading guests reboot automatically after the
  swap (9vm-gui VMs no longer pass -no-reboot).
- Bump the desktop base to v5 — v4 provisioned before the kernel swap
  landed and would keep booting the driverless cloud kernel.

## 2.8.18

- Window title mirrors the focused pane's header — pane id included —
  refreshing on pane focus, workspace page switches, and leaf title
  changes (plugin/clientweb-embed windows keep their own titles).
- Pane ids are sequential — pane-00000001 and up, reusing the lowest free
  number and resetting when all panes close — the same id the approval
  popups quote. Titles show the canonical pane-XXXXXXXX form (cgroup
  leaves use pane_XXXXXXXX).
- pane_id_poll waits up to 40s for the brokered cgroup join.
- Review pass: fixed dangling GLib timers in plugin teardown (see
  putty-terminal9 1.4 / ssh-terminal9 1.4 releases).


## 2.8.17

- Pane headers now show the pane id (`terminal9 · pane-xxxxx`) once the
  brokered launch lands the shell in its cgroup — same identifier the
  gate, broker, and `terminal9-networkctl` use. Plugin windows put it in
  the title bar via the module (clientweb/putty/ssh reference impls).
- Carries the updated plugin ABI guide (self-owned plugin windows,
  TERMINAL9_PANE_HANDOFF contract).

## 2.8.16

- Carries the reviewed 2.8.15 changes end-to-end: context-menu hook
  fixes (declined populator propagates, GList leak, show_all before
  popup, destroy-on-deactivate for plugin and host context menus),
  the corrected native-example signal wiring, and plugin panes opening
  gated like regular panes (explicit TERMINAL9_PANE_GATE=off opts out).

## 2.8.15

- Plugin panes now open gated like regular panes: the plugin-window
  ungated default from 2.8.12 is removed. A plugin opts out explicitly
  with TERMINAL9_PANE_GATE=off; TERMINAL9_PANE_PRIVATE=1 still implies
  ungated. Closes the bypass where a gated pane could spawn a plugin
  window that escaped approval entirely.
- Native plugin ABI: append-only extension adds
  `set_context_menu_populator` to `Terminal9NativeHostV1`. A takeover
  module registers a populate callback; on secondary click the host hands
  it a fresh GtkMenu + pointer coords and pops the menu up when the
  callback returns TRUE. ABI stays version 1 — older modules keep working
  and the field is absent (NULL) for modules built before it; check before
  calling. See ABI_PLUGIN.md.
- ABI_PLUGIN.md documents the context-menu hook and title-bar menu merging.

## 2.8.14

- Broker: merge pane-posture declarations across every holder of the
  lease pipe write end instead of reading only the first holder found.
  Fork inheritance can leave a marker-less parent holding a dup, and
  /proc iteration order made the declared private/gate posture racy.

## 2.8.13

- Plugin-declared pane posture: a plugin window can carry
  TERMINAL9_PANE_GATE=on|off and TERMINAL9_PANE_PRIVATE=1 in its exec
  environ (the pane lease writer), and the broker opens the pane with
  that posture — gate override or a private pane. Any plugin may choose
  any posture; see the "Plugin pane posture" section of NETWORK.md.
- Private panes leave no trail: the broker suppresses its per-pane log
  lines for a private pane, the pane opens ungated, and the mode socket
  gains a `posture` action reporting "private" (also exposed as
  `terminal9-networkctl posture`).
- Privacy propagates: a pane env carrying TERMINAL9_PANE_PRIVATE=1 marks
  every plugin window spawned inside it (loaders inherit it, and
  sandbox workspaces restored with `private=on` export it), so child
  panes and nested plugin windows stay private.

## 2.8.12

- Add a `join` action to the cgroup-pane mode socket: a pane can hand its
  network gate to another process tree (e.g. a plugin window taking
  control over from the pane that spawned it). Clients pass pidfds over
  SCM_RIGHTS; the broker moves same-uid processes into the pane cgroup.
- Gate handoff in plugin panes: the CLIentWeb window's browser
  connections now share the embedded pane's gate instead of escaping to
  the parent's cgroup.
- Plugin-window panes start with per-connection approval disabled; the
  broker detects them via the pane lease's writer carrying
  TERMINAL9_WINDOW_PLUGIN in its exec environ (plugin panes blank it in
  their shell env, so a fabricated lease cannot mint an ungated pane) —
  standalone plugin app binaries are matched by exe basename. Plugin
  panes print a pointer to `terminal9-networkctl enable`; regular panes
  are unchanged.

## 2.8.11

- Tell the user at pane start when per-connection network approval is on, and
  that `terminal9-networkctl disable` turns it off.

## 2.8.10

- Ship the npm package under the scoped @0hex01/terminal9 name only; the
  unscoped terminal9 package is retired.
- Fix history sync skipping commands added between prompts: a multi-line paste
  or function now sends every new entry to the encrypted session, so
  secret-looking commands are filtered and deleted from recall as intended.
- Ask for confirmation before running a command line that looks like it
  contains a secret: the first Enter shows a warning, and a second Enter on the
  unchanged buffer runs it anyway. It still will not be saved to history.
  Disable the prompt with TERMINAL9_CONFIRM_SECRETS=0.

## 2.8.9

- Show a "Created by 0hex01" credit line at the top of every interactive
  Terminal9 pane, above the history authentication prompts.

## 2.8.8

- Reload a confirmed update to an active persistent Bash plugin in the current
  pane.
- Add cleanup manifests so `delete plugins` removes registered native modules,
  helpers, directories, and plugin-specific configuration data. Reject unsafe
  manifest paths and allow cleanup of orphaned manifests.
- Stop bundling the legacy WebKit ClientWeb launcher and remove its installed
  copy when Terminal9 is upgraded.

## 2.8.7

- Closing a window plugin now closes its takeover window and returns control to
  the parent Terminal9 pane without opening another Terminal9 window.

## 2.8.6

- Merge native plugin actions into Terminal9's File/Edit/Terminal/View/Help menus.
- Return to a regular Terminal9 session when a window plugin is closed.

## 2.8.5

- Add a versioned in-process GTK native plugin ABI for full-window takeover,
  preserving Terminal9 window chrome while integrating plugin menus and
  accelerators.
- Load trusted native modules from system, build-tree, optional, and user
  plugin directories while preserving the existing Bash plugin API.
- Add a native plugin example and ABI compatibility checks.

## 2.8.3

- Load trusted Bash plugins from build-tree, installed, optional extra, and
  per-user plugin directories.
- Add `plugin <file.bash>` to persist and load a plugin immediately, plus
  `list plugins` and interactive `delete plugins` management commands.
- Document the shell plugin interface and include a small example plugin.

## 2.8.2

- Broaden history secret filtering to cover short and quoted credential
  assignments, common cloud/provider token formats, URL credentials,
  user/password CLI arguments, and bearer/basic authorization headers.
- Keep matching commands out of encrypted history and the authenticated pane's
  in-memory recall list; add regression coverage for saved and recalled entries.
- Document the limits of pattern-based filtering: it cannot detect every
  arbitrary secret or command output.
- Keep `9sandbox` on its offline bubblewrap implementation and expose the
  virtual-disk session separately as `9vm`. The VM runs headlessly with a
  serial console, QEMU NAT networking, and no graphical display.
- Check for the Debian VM cloud image at regular Terminal9 startup and begin
  its verified download in the background when it is missing.
- Require fresh host `sudo` password verification before entering or reopening
  `9ram`, `9vm`, or `9sandbox`; reject passwordless checks and clear the sudo
  timestamp immediately after VM disk-key release.
- Prepare the Debian VM with explicit DHCP, standard Trixie APT sources, an
  initialized package index, visible home folders, and a full-path shell prompt.
- Send Ctrl+C through the VM serial console so it interrupts guest programs
  without terminating QEMU.
- Request ACPI guest shutdown over a private QMP socket when the VM pane is
  closed, isolating QEMU from terminal hangup signals.
- Add `9vmpause` for saved VMs, persisting authenticated encrypted RAM/device
  state and returning to a regular pane; `9vmopen` resumes it.
- Encrypt VM qcow2 overlays with a sudo-released per-user key; preserve legacy
  plaintext disks as backups when creating encrypted copies.
- Bump the prepared Debian guest base so new VM workspaces receive the
  `9vmpause` command symlink.

## 2.8.1

- Add `9ram` to restart the current window in a volatile bubblewrap session.
  The host filesystem is read-only and the user's home/config/cache live on
  tmpfs. Exiting the RAM window opens a regular Terminal9 window again.
- Verify systemd's socket-activated broker correctly from RAM mode's rootless
  user namespace, where host-root credentials are presented as overflow IDs.
- Start RAM panes directly in non-persistent Bash history mode, without trying
  to invoke sudo for history authentication.
- Preserve safe custom `PATH` directories read-only in RAM sessions.
- Default regular RAM panes to network on, without destination approval prompts.
- Give regular RAM panes namespace-root privileges and private writable layers
  for normal APT/dpkg installs. Package databases, downloads, installed programs,
  and maintainer-script writes are disposable; host files remain read-only.
  Require bubblewrap 0.12 and rootless overlayfs for RAM package support.
- Keep the RAM session's limitations explicit: tmpfs may be swapped, and
  network or desktop-service side effects are not rolled back.

## 2.8

- Create `/work/share/apt` when a sandbox starts, for both temporary sandboxes
  and saved workspaces, so `9apt` has its download destination immediately.
- When the sandbox shell exits, restore a regular shell in the same pane;
  unsaved sandbox workspaces are still discarded.

## 2.7

- Add `9history`, an interactive browser for saved encrypted command history.
  Mark individual entries for deletion, review changes, then explicitly save.
  Concurrently appended commands are preserved; unexpected history changes
  abort the deletion instead of risking the wrong entries.
- When browsing command history with Up/Down, show a display-only
  `# history line N` annotation at the right side of the input line. It never
  becomes part of the command buffer. Authenticated panes use the same
  legacy-then-encrypted order as `9history`.
- `9history` now includes legacy Bash history. Saving explicitly migrates
  remaining non-secret entries to the encrypted vault before truncating the
  unchanged plaintext source. On Esc, memory-only sessions load safe legacy
  entries into RAM without unlocking the encrypted vault or saving new
  commands. Open a new pane after edits to refresh its line numbers.
- Keep Bash `HISTCONTROL`/`HISTIGNORE` filters from collapsing or hiding stored
  entries during startup, so scroll indices match the `9history` list. Add a
  confirmed clear-all action to `9history`.

## 2.6

- Startup splash: the Terminal9 logo is shown centered over the first pane for five seconds when a window opens. Input passes through it. The image ships as /usr/share/terminal9/terminal9_shell_logo.png; if it is missing the splash is skipped.
- `9gui <cmd>` runs a program in a transient systemd user scope outside the
  pane's network cgroup, so GUI apps and the local servers they spawn can
  accept inbound connections like normal desktop programs.
- Pane listeners now accept connections arriving on loopback: the cgroup
  firewall's inbound chain exempts `iifname "lo"`, so a server started
  inside a pane remains reachable by other host-local processes. External
  inbound stays dropped.

## 2.5

### Added

- **Sandbox save/open.** Every sandbox is backed by a workspace directory
  under `~/.local/share/terminal9/sandboxes/` that bind-mounts `/work`,
  `/work/share`, `/usr/local`, `/opt`, and `/srv`, so files and installs
  persist on the host. `9save` names and keeps the current workspace;
  `9open` shows a picker of saved sandboxes and swaps the pane into one.
  `sandbox.conf` inside each workspace records name, creation time, and
  pane state (`net`, `private`) so reopened sandboxes restore their
  configuration. Unsaved workspaces are still deleted when the pane
  closes.
- `9delete` inside a sandbox pane permanently deletes a saved sandbox
  chosen from a picker (the live workspace is never listed).
- The package ships a bundled **example** saved sandbox — seeded into
  each user's sandboxes folder on install — containing a small `sysmon`
  system monitor at `/work/sysmon`.
- Sandbox panes get writable install prefixes backed by the workspace —
  `/usr/local`, `/opt`, `/srv` — plus disposable `/etc`/`/var` tmpfs, so
  source installers and `make install`-style commands have real paths.
- `9install file.deb` inside a sandbox extracts a package payload into
  `/work` without needing root (`dpkg -i` cannot run sandboxed) and lists
  the executables it contains.
- `9apt pkg [pkg...]` inside a sandbox downloads `.deb` packages and their
  dependencies into `/work/share/apt` via `apt-get --download-only`,
  using the host's apt lists bound read-only. Nothing is installed;
  extract results with `9install`. Requires sandbox network
  (`9sandbox-net on`).
- GUI lifecycle logging to `~/.local/state/terminal9/gui.log` for pane
  actions, mode swaps, spawns, and close decisions.
- Broker lifecycle logging to `/run/terminal9-network/broker.log` and the
  journal for pane/broker debugging.

### Fixed

- Multiline paste no longer collapses line breaks: VTE's paste API rewrites
  every LF to CR, which mangled pasted text for apps that distinguish them.
  Terminal9 now feeds multiline pastes itself — real LF wrapped in
  bracketed-paste markers for raw-mode readers (shells, editors), plain LF
  for canonical line readers — while single-line pastes keep the VTE path.
- A pane spawn could kill its lease write end when a previous pane's term
  was destroyed: VTE closes the passed `fd_array` entries after spawning,
  freeing the fd number for reuse by a later pane's `pipe2()`, after which
  the older pane's destroy handler closed the new pane's lease — the
  broker exited before `enter` could join and the window died. The lease
  read end is now handed to VTE as a disposable duplicate.
- Broker mode-control socket names are now pane-unique instead of keyed by
  network-namespace inode, removing a collision when an inode is reused
  across pane swaps.
- `enter` retries the broker `join` connect briefly on ENOENT/ECONNREFUSED
  instead of failing instantly on startup races.
- Running `terminal9` inside a sandbox now prints a clear explanation
  instead of GTK's raw "cannot open display" warning.

## 2.4

### Added — network isolation and approval

- **Per-pane network approval gate.** Every new outbound destination (protocol,
  numeric IP, port) from a pane requires an explicit decision before packets
  are released. Decline or **Esc** blocks the destination; the first packets
  wait for the decision rather than failing.
- **Three pane network modes:**
  - *Regular panes* stay on the host network. Each pane's processes are placed
    in a dedicated cgroup v2 and an nftables `socket cgroupv2` match scopes the
    approval gate to that pane only. Host loopback keeps working; inbound
    connections to pane listeners are dropped.
  - `9netns` moves the pane's shell into its own Linux network namespace via
    pasta. `127.0.0.1` becomes pane-local; the host loopback is unreachable.
  - `9sandbox` adds a bubblewrap filesystem sandbox on top of the namespace —
    private PID/mount/user namespaces, empty `/work` home, no host home,
    display, session bus, or SSH agent. Network starts off, including
    loopback; `9sandbox-net on` requests access through a host-side sudo
    dialog the sandbox cannot approve itself. Each sandbox gets a private
    host share directory (shown in the pane header) bind-mounted at
    `/work/share` for moving files in and out.
- **Pane-scoped grants.** An approval covers one exact destination in one pane
  — not a hostname, not other panes. Closing the pane revokes its permissions
  even if a background process survives.
- **`terminal9-networkctl`** — per-pane `status` (no password), `disable`, and
  `enable`. Enable/disable require fresh sudo authentication; disabling clears
  state and enabling starts with an empty destination list.
- **Root broker architecture.** A systemd socket-activated broker
  (`terminal9-network.socket` / `terminal9-network@.service`) owns nftables
  rules, namespace lifecycle, and approval state. Panes never hold privileges;
  the small `enter` helper is the only setcap binary and drops all
  capabilities (including the bounding set) before exec.
- **Fail-closed design.** Unrecognized protocols, fragments, and extension
  headers are dropped. Broker failure kills the pane cgroup rather than
  falling back to unfiltered network. Unanswered requests expire after 45
  seconds; declined destinations are suppressed for 5 seconds.

### Added — history, privacy, and input safety

- **Encrypted Bash history at rest.** Commands are stored AES-256-GCM in
  `~/.local/state/terminal9/history.enc` (16 MiB rolling vault, atomic writes,
  per-pane locking). Encryption/decryption happens only in the root-owned,
  hash-verified `history-helper`; keys live root-only at
  `/var/lib/terminal9/history-keys/<uid>` with 90-day rotation and archival of
  retired keys. Unlock requires fresh sudo authentication per pane; **Esc**
  gives a memory-only session.
- **Signed-artifact enforcement.** The helper verifies its own SHA-256 against
  `/usr/libexec/terminal9-network/manifest.sha256` before unlocking.
  `9signed-on` / `9signed-off` / `9signed-status` control the policy (off
  requires sudo and is intended for emergency recovery only).
- **Secret-pattern filtering.** Commands that look like credentials (tokens,
  password assignments, bearer headers, private key blocks, secret-related
  CLI flags) still run but are never persisted; Terminal9 prints a warning.
- **History suggestions.** Gray inline completion from Bash history; Right
  Arrow accepts one character at a time, typing re-searches, Enter runs the
  line. Integrated with ble.sh when present.
- **`9private on|off|status`** — disables scrollback in the pane and marks the
  header private. Turning privacy off asks for confirmation before re-enabling
  buffering; existing scrollback is only discarded after confirmation.
- **`9clear`** — clears the visible screen and scrollback in the pane.
- **Multiline paste confirmation.** Multiline pastes prompt by default;
  `9paste on|off|status` controls the preference across instances. Paste is
  rejected entirely if the clipboard contains escape/control or
  bidirectional-formatting characters.

### Added — interface

- Tabs, nested split panes (side-by-side and top/bottom), per-pane zoom,
  fullscreen (F11), roll-up title bar (F12).
- Window management hotkeys: close windows spawned from this window
  (Ctrl+Shift+B) and close all other Terminal9 windows (Ctrl+Shift+N), both
  matched by exact process name.
- Appearance preferences (font, colors, background) persist across restarts.
- Context menu exposes copy/paste, layout, network-mode moves, sandbox
  replacement, privacy, and clear actions.
- Debian package helpers: `wrap` word-wraps piped output; `apt`, `apt-cache`,
  and interactive `dpkg -l/--list` output is formatted.
- `9help` prints the full shortcut and command reference.

### Changed — packaging

- **Self-contained `.deb`.** The package now ships the entire network stack
  (`/usr/libexec/terminal9-network/`), systemd units
  (`/etc/systemd/system/terminal9-network.*`), `terminal9-networkctl`, and
  declares real dependencies (`python3`, `python3-gi`, `python3-netfilterqueue`,
  `nftables`, `iproute2`, `passt`, `bubblewrap`, `sudo`, `libcap2-bin`,
  `systemd`). `postinst` grants the `enter` file capability and enables the
  broker socket; `postrm` disables it. A single `dpkg -i`/`apt install`
  fully activates the terminal — no source checkout or `make install-network`
  required.
- `make install-network` remains for source-tree installs.

### Fixed

- Pane accept loop could spin at 100% CPU when the pane-service fd was closed
  before VTE's asynchronous spawn consumed it; lease fds now live until pane
  destroy.
- Esc (SIGINT via `stty intr`) and Ctrl+C at the shell no longer kill the pane:
  the approval monitor and history session ignore terminal-generated signals,
  so they can't trigger broker teardown.
- `9netns`, `9netns off`, and `9sandbox` pane swaps no longer cascade into
  closing the whole window.
- `terminal9-networkctl disable` now reaches the broker — the mode socket path
  survives sudo's environment reset.
- `enter` drops `CAP_SYS_ADMIN` and `CAP_SETPCAP` from the capability bounding
  set before exec, and carries `cap_sys_admin,cap_setpcap=ep`.
- Clean pane exit no longer runs `cgroup.kill`, so programs launched from a
  pane (editors, dev servers, IDEs) are not terminated when a tab closes or a
  mode swap occurs; the kill remains for abnormal broker exits (fail-closed).
- Approval dialogs: closing a dialog reliably denies the request (blocking
  send, bounded wait, broker-side 45 s expiry as backstop).
- Privacy toggle preserves the pane-mode label (`· netns`, `· sandbox`).
- `9netns on` accepted; usage strings and About version corrected.
- Debug output gated behind `TERMINAL9_DEBUG`; turning privacy off requires
  confirmation.

<div align="center">
<pre>
  +-+-+-+-+-+-+-+-+ +-+-+-+-+-+-+
© |M|I|C|H|A|E|L| |M|c|C|L|U|R|E|
  +-+-+-+-+-+-+-+-+ +-+-+-+-+-+-+
</pre>
</div>

![Guvf vf n cebqhpgvba ol 5urk56 jvgu pbcljevgr orybatvat gb Zvpunry ZpPyher. Vg snyyf haqre gur ZVG Yvprafr. Hfr bs guvf cebwrpg be nal cneg gurer-va fubhyq or perqvgrq gb Zvpunry ZpPyher be fvzcyl 5urk56.](https://img.shields.io/badge/-Guvf_vf_n_cebqhpgvba_ol_5urk56_jvgu_pbcljevgr_orybatvat_gb_Zvpunry_ZpPyher%2E_Vg_snyyf_haqre_gur_ZVG_Yvprafr%2E_Hfr_bs_guvf_cebwrpg_be_nal_cneg_gurer--va_fubhyq_or_perqvgrq_gb_Zvpunry_ZpPyher_be_fvzcyl_5urk56%2E-red?style=for-the-badge)
