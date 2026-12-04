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

## Logs

```console
$ journalctl -u hydra-server -u hydra-queue-runner -u hydra-builder -u ojuny-ci-jobsets
$ journalctl -u nix-cache-discovery
$ journalctl -u nix-web-gui
$ journalctl -u nix-connect
```

## Health checks

- `systemctl status hydra-server`
- `systemctl status hydra-queue-runner`
- `systemctl status hydra-builder`
- `systemctl status nix-cache-discovery`
- `systemctl status ojuny-ci-jobsets`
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
