# Troubleshooting

## Hydra does not start

```console
$ systemctl status hydra-server
$ journalctl -u hydra-server -u postgresql
```

Check that PostgreSQL is running and that the Hydra database exists.

## Hydra reports no PostgreSQL connection slots

If `hydra-server` logs `remaining connection slots are reserved for roles with
the SUPERUSER attribute`, inspect `pg_stat_activity` and restart `postgresql`
and `hydra-server` if connections have leaked. The server raises
`max_connections` to 200 with 10 superuser-reserved slots and limits the Hydra
web server to 10 workers.

## Builds stay queued

```console
$ systemctl status hydra-builder
$ journalctl -u hydra-builder -u hydra-queue-runner
```

The new Hydra architecture builds only through a builder agent. The server runs
one local builder. It admits jobs while CPU and memory PSI are below the builder
thresholds. If PSI is unavailable, it falls back to `load1Threshold`.

## The jobset does not appear

```console
$ systemctl status ojuny-ci-jobsets
$ journalctl -u ojuny-ci-jobsets
```

The service creates the admin user, the `ojuny` project and the declarative
jobset. A failing `hydra-create-user` is a warning; a failing `psql` or
`hydra-prepare-declarative-jobset` is an error.

## The jobset is stale

The timer runs daily. Trigger it manually:

```console
$ sudo systemctl start ojuny-ci-jobsets
```

## Cache is not discovered

- Check `ci.cache.port` is the same on every host.
- Check the hosts are on the same subnet or in `ci.cache.discovery.ranges`.
- Check `ci.cache.openFirewall` is on; the cache port is opened only by
  `nix-cache-discovery`, not by the network module.
- `curl http://<host>:5055/nix-cache-info` from a peer.

## A mount fails

- Check `device`, `fsType` and `options`.
- Network filesystems need `_netdev`.
- The module rejects network filesystems on `/nix` and PostgreSQL.

## Settings do not appear in the GUI

The `@option` comment must sit above an assignment in a plain attribute set or a
`lib.mkIf` set. It cannot be inside `lib.mkMerge`, a list, `map` or `forEach`.
The `options-coverage` check catches this.

## The web GUI does not answer

```console
$ systemctl status nix-web-gui
$ journalctl -u nix-web-gui
```

The listener is `0.0.0.0:8787` and the port opens on `ci.network.interface` by
default. If it does not answer, check `ci.network.interface` and the Web
settings page. For loopback-only access, set `listenAddress = "127.0.0.1"`,
`allowRemote = false` and `openFirewall = false`, then use an SSH tunnel. PAM
login uses the main account password; a locked password hash cannot sign in.

## nix-connect does not see the target

```console
$ systemctl status nix-connect
$ journalctl -u nix-connect
```

Check the information and control ports are open on `ci.network.interface`,
the discovery ranges match the LAN, and both devices are paired. The target must
run the daemon; a live target boots it from the deploytarget ISO.

## nix-connect install fails

- Check the target is discovered and paired.
- Check the public fork URL and branch are reachable from the target.
- Check the selected disk and host attribute.
- Check the target has a wheel account or the live account has passwordless
  sudo for the consent gate.
