![Truck-kun OutRun](truck-kun-outrun.jpg)

# Terminal9 containers

`9container` replaces the current pane with a distro container shell, in
the same model as `9vm`: the pane stays broker-registered, so the usual
`9*` commands — `9private`, `9clear`, `9save`, `9open`, `9delete`,
`9netns`, `9sandbox-net`, `9vm*` — keep working *inside* the container
via the bundled static `9cmd` helper. `9cmd` is bound at each command
name under `/usr/local/bin` in the guest, so it also runs on musl or
otherwise minimal images.

The plugin is distributed separately as the `terminal9-9container-plugin`
deb; see the plugin README for installation.

## Requirements

- `podman` (recommended — rootless, needs only `/etc/subuid` entries) or
  `docker` (daemon plus `docker` group membership). Override the detected
  engine with `T9C_ENGINE=podman|docker`.
- Terminal9 >= 3.9.4 for the `*.9help` fragment in `9help`.

## Usage

```sh
9container                 # distro menu
9container alpine          # this pane becomes an alpine shell
9container debian ~/work   # bind-mount ~/work at /work
9container --private ubi9  # private pane, then enter the container
9container --window nixos  # dedicated window: every pane is a nixos shell
9container pull            # prefetch all menu images
9container ls              # running 9container containers
```

Every argument that is not a short name is passed to the engine as an
image reference, so `9container docker.io/library/postgres:16` or
`9container ghcr.io/org/image:tag` work directly.

## How it works

- **In-pane (default)**: `docker run -it --rm` runs as a child of the
  pane's shell; `$TERMINAL9_PANE_SOCKET` is bind-mounted to
  `/run/terminal9/pane.sock` and `9cmd` is bound at every command name in
  `/usr/local/bin`. Exiting the container returns a fresh host `bash`.
- **`--window`**: sets `SHELL=9container-shell` for a new Terminal9
  window; each pane spawned there execs the container run, still a fully
  registered pane.
- **`--private`**: sends `9private on` first (in-pane) or exports
  `TERMINAL9_PANE_PRIVATE=1` (window) — see [ABI_PLUGIN.md](ABI_PLUGIN.md).

## Notes and limits

- Container traffic under **docker** is NAT'd by the root daemon — it
  does *not* pass through the pane's per-connection network gate.
  Rootless **podman** runs slirp4netns inside the pane's process tree, so
  pane gating applies naturally. See [NETWORK.md](NETWORK.md).
- `9sandbox-net` inside a container only works if the *host pane* is a
  sandbox (its `/run/net` socket is what gets mounted). See
  [SANDBOX.md](SANDBOX.md).
- Containers share the host kernel — there is no kernel isolation. For
  that use `9vm` / `9vm-kodachi`; see [VM.md](VM.md).
- There is no official Kodachi, MX Linux, or Qubes container image; those
  are VM-shaped distros.
