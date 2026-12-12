# Pre-deployment checklist

Run this before the first deployment.

## 1. Pin the inputs

```console
$ nix flake lock
```

This updates `flake.lock`. Commit it.

## 2. Set the required settings

Open the flake in `nix-settings-gui`, or run setup and use the web GUI later:

- `ci.git.username` to your Git user or organization
- the account page: at least one real SSH key or a password. The template
  contains a comment placeholder; NixOS accepts it, but you cannot log in with
  it.
- `ci.hydra.adminPasswordHash` to an Argon2id hash. The template value is
  locked.
- `ci.network.interface` to the real interface name
- `ci.hostName` if the default is not suitable
- `ci.nixConnect.registration.repository` to the public fork URL

Optional:

- `ci.git.repositories` if a repository name differs
- `ci.jobs.extraRepositories` for forks and revision-specific CI
- `ci.jobs.disabledRepositories` for a repository that has no flake yet
- `ci.jobs.useCiTargets = false` only for a repository without the `ci/` layout
- `ci.storage.mounts` for extra local or network filesystems
- `ci.webGui` for the browser settings listener
- `ci.builder` for the local Hydra builder
- `ci.nixConnect` for LAN discovery and remote setup

`ci.adminUser` is not set here. It is derived from the account page or the
installer account.

Remote builders are not listed on the server. A builder host runs
`services.hydra-builder` and connects to the queue runner gRPC endpoint.

## 3. Evaluate the flake

```console
$ nix run .#check
$ nix flake check
```

The first command runs the Ojuny template check. If either command fails, fix
the evaluation before deployment. The likely causes are:

- a setting that points at a missing package or option
- an interface name that conflicts with the network module
- a mount that the storage assertion rejects

Check the generated Hydra jobset contract before deploying:

```console
$ nix build .#packages.x86_64-linux.jobsets-json
$ python3 scripts/check-hydra-jobs.py result
```

This needs network access and evaluates every repository `hydraJobs`. It is not
part of the sandboxed `nix flake check`.

## 4. Build the server

```console
$ nix build .#nixosConfigurations.ci.config.system.build.toplevel
```

This is the strongest local proof that the system evaluates and builds.

## 5. Install the target

For a live target, boot the nix-connect deploytarget ISO and run the install
from `nixconnect` or the nix-connect GUI. For an installed machine, run
`nix run .#setup` on the target and choose rebuild and reboot.

The installer or hardware generator owns the disk layout. Confirm the target hardware before starting.

## 6. First boot

```console
$ ssh <user>@server
$ systemctl status hydra-server hydra-queue-runner hydra-builder nix-cache-discovery ojuny-ci-jobsets nix-web-gui nix-connect
$ curl http://127.0.0.1:3000
$ curl http://127.0.0.1:5055/nix-cache-info
$ curl http://<host>:8787
```

## 7. Jobset

Check the `ojuny` project in Hydra. If the jobset is missing:

```console
$ sudo systemctl start ojuny-ci-jobsets
$ journalctl -u ojuny-ci-jobsets
```

## 8. Web GUI and remote management

Open `http://<host>:8787` and sign in with the main account. Confirm the
Settings pages include Jobs, Builder, System, Web settings and Remote
management.

On a paired administration device, confirm nix-connect sees the server on the
information port and can reach the control port.

## Known unverified paths

These are implemented but not runtime-tested:

- `hydra-create-user`, `psql` and `hydra-prepare-declarative-jobset` in
  `ojuny-ci-jobsets.service`
- the target grouping and `hydraJobs` evaluation
- the dynamic PSI scheduling of the local `hydra-builder`
- the nix-connect live install and update flow
- the nix-web-gui PAM login and settings save on the server
- the installer ISO install and the derived `ci.adminUser`
- the Proxmox image
- the aarch64 configuration
- cache discovery from a second host
- network filesystem mounts

Remote Hydra builders are not configured over SSH. The local aarch64 builder is
a VM on the server; a builder host runs `services.hydra-builder` against the
queue runner gRPC endpoint. On a server that has never run binfmt, activate one
generation with `ci.jobs.systems.aarch64.enable` at its default `false` so the emulator
is registered, then set it to `true` and rebuild for the VM.

They are not blockers for a first deployment except where the checklist above
fails.
