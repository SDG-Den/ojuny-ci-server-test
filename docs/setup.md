# Setup

## Prerequisites

- Nix with `nix-command` and `flakes`.
- A target machine with sudo, or a live target booted from a nix-connect
  deploytarget ISO or an ojuny-installer ISO.
- `nix-settings-gui` on a workstation, or `nix-web-gui` after setup.

## Setup app

Fork the repository, then run the setup app on the target:

```console
$ nix run .#setup
```

Pass the branch of your fork with `--branch NAME`, `-b NAME` or `OJUNY_BRANCH`:

```console
$ OJUNY_BRANCH=my-fork-branch nix run .#setup
```

Without one, the app lists the branches in the fork and prompts. An unreachable
URL lists nothing and the prompt still accepts a branch typed by hand:

```console

Branches in your fork:
  main
  my-fork-branch
Branch of your fork [repository default]:
```

Enter a listed name or any other branch name; empty keeps the repository's
default branch, and an invalid branch name aborts with exit status 2.

The app clones that branch to `repos/nix-flake`, generates the hardware module,
writes the account page with the password hash and SSH keys, sets the hostname
and repository path, writes the clone's current branch as
`ci.nixConnect.registration.branch` alongside the fork URL and host, and offers a
rebuild and reboot. `ci.adminUser` is derived from the account page.

## Deployment applets

Installers use the repository's own applets. They call them with `nix run` and
the fixed flags:

- `nix run .#prepare-repo -- --root <repo> --username <name> --hostname <host> ...`
  writes the user page, host registration, `ci.hostName`, `ci.timeZone`,
  `ci.locale`, `ci.keyMap`, `ojuny.repoPath` and `system.stateVersion`.
- `nix run .#regenerate-hardware -- --root <repo> --target-root <mount> --firmware efi|bios --boot-device <disk>`
  writes the hardware and bootloader modules for the target.

The functions are CI-specific. The names and flags are the contract; the
standard ISO fallback only matches a template with the same shape. See
`ojuny-template/docs/12-flake-module-contract.md`.

## Pin the inputs

The repository tracks `flake.lock`. Update it on a fork with:

```console
$ nix flake update
```

## Edit the settings

Open the flake in `nix-settings-gui` on the workstation, or use the server's web
GUI at `http://<host>:8787`. The pages come from the `@menu` and `@option`
comments in `nixos/` and `modules/`.

At minimum set:

- `ci.git.username`
- `ci.hydra.adminPasswordHash`
- `ci.hostName` and `ci.network.interface`

The account page owns the username, UID, groups, password hash, SSH keys and
shell. `ci.adminUser` is derived from it.

See [settings.md](settings.md).

## Remote install with nix-connect

Boot the target from the nix-connect deploytarget ISO. The target appears in
`nixconnect` or the nix-connect GUI. Pair it, choose the fork URL, branch and
host, and run the install. nix-connect prepares the hardware, user and host
modules, writes the flake to `ojuny.repoPath` on the target, and carries the
device identity and registration through the reboot.

The information and control ports are opened on `ci.network.interface` when the
Remote management page leaves the firewall switch on. Root SSH stays disabled;
nix-connect uses the main account and the consent gate.

## Existing NixOS or Ojuny device

Run the setup app on the device. The setup app offers a rebuild and reboot.
For a fork that is already checked out, run:

```console
$ nixos-rebuild boot --flake .#ci --sudo
```

## Proxmox image

```console
$ nix run .#proxmox-image -- --output result
```

Import the image into Proxmox and boot it. The image uses the same disk layout
and settings. The QEMU guest agent is enabled on the image and on installed
hosts, so Proxmox can report the guest IP and request a clean shutdown.

## Web GUI

`nix-web-gui` listens on `0.0.0.0:8787` and opens port `8787` on
`ci.network.interface` by default. Open `http://<host>:8787` and sign in with
the main account. Login is limited to `allowedGroups`, `wheel` by default. The
default transport is plain HTTP on the trusted LAN.

For loopback-only access, set `ci.webGui.listenAddress = "127.0.0.1"`,
`ci.webGui.allowRemote = false` and `ci.webGui.openFirewall = false`, then use
an SSH tunnel:

```console
$ ssh -L 8787:127.0.0.1:8787 <user>@<host>
```

Do not expose the HTTP listener to the internet. Put a TLS reverse proxy in
front and set `ci.webGui.secureCookie` if it must cross an untrusted network.

## First boot

1. SSH in with the configured key as the main account.
2. Check `systemctl status hydra-server hydra-queue-runner hydra-builder` and
   `systemctl status nix-cache-discovery`.
3. Check `systemctl status nix-web-gui` and `systemctl status nix-connect`.
4. Open `http://<host>:3000` from the LAN.
5. Check `systemctl status ojuny-ci-jobsets`.
6. Confirm the `ojuny` project and its jobset exist in Hydra.
7. Check `ojuny --version` and `sudo ojuny --dry-run rebuild`.

## Upgrades and rollback

Update with nix-connect from a paired administration device, or run the setup
app again. For a local checkout:

```console
$ nix flake update
$ nixos-rebuild switch --flake .#ci --sudo
```

Rollback uses the NixOS generation list at boot. See
[operations.md](operations.md).
