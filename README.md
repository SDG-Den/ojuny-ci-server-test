# ojuny-ci-server

A self-hostable, headless CI server for Ojuny. It runs Hydra,
`nix-cache-discovery`, `nix-web-gui` and `nix-connect` on one NixOS host.
Configure it in the browser with `nix-web-gui`, manage it over the LAN with
`nix-connect`, or edit the flake with `nix-settings-gui`.

## What it provides

- Hydra with a declarative jobset generated from the flake settings
- A local Hydra builder with dynamic PSI scheduling
- `nix-web-gui` for browser-based flake settings
- `nix-connect` for LAN discovery, pairing, install and update
- `prepare-repo` and `regenerate-hardware` deployment applets for installers
- The `ojuny` CLI for `ojuny rebuild` and system checks
- `nix-cache-discovery` for the server store and LAN peers
- PostgreSQL for Hydra
- Optional extra filesystems for artifacts, release staging and archival
- Local setup, installer ISO and Proxmox paths

## Deploy methods

This repository follows the Ojuny template shape, so the standard install and
deploy surfaces work for it.

- `nix run .#setup` on the target clones a fork, generates the hardware, user
  and host modules, and offers a rebuild.
- `nix-connect` discovers the target, pairs it, installs the fork and updates it
  over the LAN.
- `nix run .#prepare-repo -- ...` and `nix run .#regenerate-hardware -- ...` are
  the installer-facing applets. They implement the CI server shape.
- An ojuny-installer ISO can install the template.
- `nix run .#proxmox-image -- --output result` builds a Proxmox image.
- `nix run .#check` runs the template check.

The custom `provision`, `install`, `remote-setup`, `remote-install` and
`prepare-remote-repository` scripts were removed. Remote setup is handled by
nix-connect.

The Calamares installer and the CLI installer find the configuration through
`flake.modules.nixos.system-configuration`, `users`, `host-imports`,
`system-hardware` and `system-bootloader`, so either installer ISO can install
this template.

## CI repositories

The standard jobset list is in `lib/jobsets.nix`. Set `ci.git.username` to your
own account or organization to test forks of the standard repositories, or add
a row to `ci.jobs.extraRepositories` to test any other repository and revision.

## Quickstart

1. Install `nix-settings-gui` on the workstation, or use `nix-web-gui` on the
   server after setup.
2. Open this flake and set `ci.git.username` to your Git user or organization.
3. Set `ci.hydra.adminPasswordHash` to an Argon2id hash.
4. Optionally add `ci.jobs.extraRepositories` rows for forks and test branches,
   or edit them later on the Web settings page.
5. Save the flake.
6. Run `nix run .#setup` on the target. It writes the main account page, the
   hardware module, the host wiring and the nix-connect registration, then
   offers a rebuild.

After reboot, open `http://<host>:8787`. The web GUI edits custom repositories,
Hydra, the builder, the cache, storage, network and nix-connect. It is
reachable on `ci.network.interface` and should stay on the trusted LAN.

Root login stays disabled. The main account is the account written by setup or
the installer.

## Requirements

- Nix with flakes enabled.
- A trusted LAN. Hydra and the web GUI are limited to `ci.network.interface`;
  the cache and nix-connect are limited to the ranges and interface they open.
- PSI support (`/proc/pressure`) for the dynamic builder scheduler.
- KVM on the server for VM tests.
- Enough disk for the ISO jobs if they are enabled.

## Documentation

- [docs/pre-deployment.md](docs/pre-deployment.md): the checklist before the first deployment
- [docs/setup.md](docs/setup.md): local setup, nix-connect and Proxmox
- [docs/settings.md](docs/settings.md): the workstation settings workflow
- [docs/jobs.md](docs/jobs.md): job targets, repo overrides and the jobset
- [docs/cache.md](docs/cache.md): cache URL, discovery and trust
- [docs/storage.md](docs/storage.md): local, GlusterFS, NFS and SMB
- [docs/operations.md](docs/operations.md): upgrades, backups and restore
- [docs/sizing.md](docs/sizing.md): hardware guidance
- [docs/security.md](docs/security.md): firewall, admin and public exposure
- [docs/troubleshooting.md](docs/troubleshooting.md): common failures
- [docs/heavy-testing.md](docs/heavy-testing.md): tests that need hardware

## Support

- Issues: <https://github.com/ojuny-project/ojuny-ci-server/issues>
- Contributing: [CONTRIBUTING.md](CONTRIBUTING.md)
- Security: [SECURITY.md](SECURITY.md)
