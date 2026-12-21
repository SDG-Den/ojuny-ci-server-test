# Operations

## Upgrade

Update the device with nix-connect from a paired administration device, or
rebuild locally:

```console
$ nix flake update
$ sudo nixos-rebuild switch --flake .#ci
```

Or use the Ojuny CLI, which reads the absolute `/etc/ojuny/flake-path`:

```console
$ sudo ojuny rebuild
```

The server is a rolling flake. The lock is the snapshot.

## Rollback

NixOS generations are complete bootable systems. Select an older generation at
the bootloader, or:

```console
$ sudo nixos-rebuild switch --rollback
```

Or:

```console
$ sudo ojuny rebuild rollback <generation>
```

nix-connect uses deploy-rs magic rollback for remote updates.

## Backups

Back up:

- the flake repository and its lock
- the Hydra PostgreSQL database
- the artifacts path, if it is not already on redundant storage

Do not back up the Nix store. It is reproducible from the flake.

Example database backup:

```console
$ sudo -u postgres pg_dump hydra > hydra-$(date +%F).sql
```

Restore into an empty database before starting Hydra.

## Garbage collection

`nix.gc` runs on the schedule set by the System page and deletes generations
older than 30 days by default. Change the schedule and arguments there.

## Store health

Automatic repair is targeted, so it never hashes or locks the whole store.

- `nix-store-heal.service` scans the `hydra-evaluator` and
  `hydra-queue-runner` journals and recent Hydra `EvaluationErrors` rows for
  `file is empty`, `is corrupted` and `unexpected end of file`. It also scans
  the store directly for zero-length top-level files. It runs every ten minutes
  and when either Hydra unit fails. A path that no substituter has is repaired;
  when the path is a derivation, its referrer `.drv` files are deleted with it
  in one `nix-store --delete --ignore-liveness` call, after the matching Hydra
  gc roots are removed. The next Hydra evaluation recreates and rebuilds it. A
  corrupt output that is not a derivation is reported.
- When a path is still alive, the service logs its roots and referrers and exits
  with status 2, so the journal shows the cause instead of the same retry.
- `nix-store-verify.service` runs `nix-store --verify` daily. It checks the
  registration and path presence only. It does not hash contents and does not
  take the store lock for a long scan.

Inspect them with:

```console
$ systemctl status nix-store-heal.timer nix-store-verify.timer
$ journalctl -u nix-store-heal -u nix-store-verify
```

Run a repair on demand:

```console
$ sudo ojuny-store-heal -24h
```

A full content check still exists, but it is manual because it hashes every path
and blocks the store:

```console
$ sudo ojuny-store-verify
```

Run it during maintenance, not during an activation.

## Maintenance mode

`ojuny-ci-maintenance` stops the evaluator, queue runner and its socket units,
local builder, aarch64 builder VM, automatic Nix GC, and the store heal and
verify timers so store work can run without builds, evaluations, garbage
collection or overlapping store checks:

```console
$ sudo ojuny-ci-maintenance on
$ sudo ojuny-store-verify
$ sudo ojuny-ci-maintenance off
```

Check the current state with `ojuny-ci-maintenance status`. The marker lives in
`/run/ojuny-ci/maintenance`, so a reboot returns the server to normal
operation. The Hydra web interface stays up while maintenance mode is on.

## Queue maintenance

`ojuny-hydra-queue-reaper.timer` runs hourly. It cancels builds that have been
queued for more than six hours in evaluations older than the latest evaluation
of the same jobset, then forces a new evaluation of the affected jobsets. The
queue reaper runs as the `hydra` user against the local database, so it does not
need an authenticated Hydra session.

Force an evaluation after a push:

```console
$ curl -X POST -b 'hydra_session=<session>' \
    'http://<host>:3000/api/push?jobsets=ojuny:checks-ojuny-template&force=1'
```

The API requires an authenticated session. On the server, the same update is
available without a session:

```console
$ sudo -u hydra ojuny-hydra-force-eval checks-ojuny-template
```

Re-evaluate every `ojuny` jobset and re-queue every current failed build for a
rebuild:

```console
$ sudo -u hydra ojuny-hydra-force-all
```

Run the reaper by hand to clear a stale queue:

```console
$ sudo -u hydra ojuny-hydra-queue-reaper 6
```

Report stale queued builds without changing them:

```console
$ sudo -u hydra ojuny-hydra-queue-health 6
```

The health check exits non-zero and prints the build, jobset and evaluation when
a build has been queued past the threshold in an older evaluation.

Inspect the timer and its journal:

```console
$ systemctl status ojuny-hydra-queue-reaper.timer
$ journalctl -u ojuny-hydra-queue-reaper
```

## aarch64 builder VM

`ci-aarch64-builder` is an aarch64 NixOS guest on the x86_64 server. It runs
`services.hydra-builder` and advertises `aarch64-linux` and no features to the
queue runner. Because it runs under TCG it has no KVM, so it does not advertise
`kvm`. It is not a deploy-rs target and is excluded from `deploy.nodes`.

Inspect and control it with:

```console
$ systemctl status ci-aarch64-builder
$ journalctl -u ci-aarch64-builder
$ systemctl restart ci-aarch64-builder
$ pgrep -af qemu-system-aarch64
```

The unit runs `config.system.build.vm` from
`nixosConfigurations.ci-aarch64-builder`. The disk image is
`/var/lib/ci-aarch64-builder/nixos.qcow2` and is created on first start.

Network path:

- the guest uses QEMU user mode networking with static networking; DHCP is disabled
- `eth0` is `10.0.2.15/24`, the gateway is `10.0.2.2`, and the nameserver is `10.0.2.3`
- SLiRP maps the host alias `10.0.2.2` to the host loopback interface
- the queue runner gRPC listener is `127.0.0.1:50051`
- the guest connects to `http://10.0.2.2:50051`
- the local x86_64 builder connects to `http://127.0.0.1:50051`
- the gRPC port is not opened on the LAN; the firewall is unchanged

The gRPC binding is loopback only. Do not change it to a LAN address to debug
the guest; use the journal and the guest console instead.

The guest runs under TCG on this x86_64 host. Cross-architecture KVM is not
available, and nested KVM may also be unavailable because the server is itself
a guest. Builds are therefore much slower than the x86_64 builder. The systemd
unit caps the VM at four CPUs, 9 GiB of memory and `Nice = 10` so Hydra and the
x86_64 builder keep the rest of the host.

The guest loads the QEMU `i6300esb` watchdog and services it with systemd
`RuntimeWatchdogSec = 1min`, so a hung guest kernel or systemd reboots the VM.
The host also runs `ojuny-aarch64-builder-health.timer`; it checks the Hydra
`/machines` JSON after a five minute startup grace period and restarts
`ci-aarch64-builder.service` if the builder is missing, its ping is older than
two minutes, or it reports more running jobs than its configured max for ten
minutes.

The x86_64 host builds the aarch64 VM closure once through QEMU user emulation.
`boot.binfmt.emulatedSystems = [ "aarch64-linux" ]` is always configured, and it
registers the emulator and adds the extra platform to Nix. `ci.jobs.systems.aarch64.enable`
controls aarch64 capacity: while it is off the local `hydra-builder` advertises
only `x86_64-linux`, so aarch64 jobs have no eligible machine; while it is on the
`ci-aarch64-builder` unit runs. On a host that has not run binfmt yet, build and
activate a generation with the option off first; that generation only registers
the emulator. Then set `ci.jobs.systems.aarch64.enable = true` and rebuild: binfmt is already
active, so the VM closure builds under emulation. The one-time build is much
slower than a native build, expect an order of magnitude or more for CPU-bound
work. The extra platform also makes the local `hydra-builder` advertise
`aarch64-linux` when the option is on; pin `ci.builder.systems` to
`[ "x86_64-linux" ]` to keep aarch64 work on the guest.

To recreate the guest disk after a failed upgrade, stop the unit, remove
`/var/lib/ci-aarch64-builder/nixos.qcow2`, and start it again. The image is
recreated from the flake on the next start.

If aarch64 jobs stay queued, check that `hydra-queue-runner` is running, that
`ss -ltn '( sport = :50051 )'` shows `127.0.0.1:50051`, and that the guest
journal reports a connection to `10.0.2.2:50051`. The guest uses the host
store read-only plus a writable overlay.

The queue runner gRPC listener is a socket-activated unit. If a generation
changes `ci.hydra`'s gRPC listen address, systemd closes the old socket at
activation and marks `hydra-queue-runner-grpc.socket` as not functional until it
is restarted. The queue runner then starts with only the REST descriptor and
fails with `No listenfd TCP or Unix listener at index 1 for gRPC`; the builder
follows with `Connection refused`. After such a switch, run:

```console
$ sudo systemctl restart hydra-queue-runner-grpc.socket hydra-queue-runner-rest.socket
$ sudo systemctl restart hydra-queue-runner.service hydra-builder.service
```

Later switches do not change the address, so the socket stays healthy.

## Logs

```console
$ journalctl -u hydra-server -u hydra-queue-runner -u hydra-builder -u ojuny-ci-jobsets
$ journalctl -u nix-cache-discovery
$ journalctl -u ojuny-hydra-queue-reaper
$ journalctl -u nix-web-gui
$ journalctl -u nix-connect
```

## Health checks

- `systemctl status hydra-server`
- `systemctl status hydra-queue-runner`
- `systemctl status hydra-builder`
- `systemctl status ci-aarch64-builder`
- `systemctl status ojuny-aarch64-builder-health.timer`
- `systemctl status nix-cache-discovery`
- `systemctl status ojuny-ci-jobsets`
- `systemctl status ojuny-hydra-queue-reaper.timer`
- `systemctl status nix-web-gui`
- `systemctl status nix-connect`
- `curl http://<host>:3000`
- `curl http://<host>:5055/nix-cache-info`
- `curl http://<host>:8787`

## Restore

1. Reinstall the same flake.
2. Restore the Hydra database.
3. Restore the artifacts path.
4. Rebuild and reboot.

The jobset is regenerated from the flake on boot.
