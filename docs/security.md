# Security

## Defaults

- Hydra is opened only on `ci.network.interface`.
- The cache port is opened only when `ci.cache.openFirewall` is on, and then
  only to private, link-local and unique-local ranges.
- nix-connect opens its information and control ports only on
  `ci.network.interface` when the Remote management page leaves the firewall
  switch on.
- The web GUI listens on `0.0.0.0:8787` and opens port `8787` on
  `ci.network.interface` by default. Login is limited to `allowedGroups`,
  `wheel` by default. The default transport is plain HTTP on the trusted LAN.
- SSH is the only globally opened port.
- Root SSH login is disabled by default. The main account created by setup or
  the installer is the administrator.
- The account page owns the SSH keys and password hash.
- The Hydra administrator password is an Argon2id hash.
- `ci.adminUser` is derived from the account page or the installer account.

## Public exposure

Hydra and the web GUI are LAN services by default. If you expose either to the
internet, put a TLS reverse proxy in front, restrict access, and set
`ci.webGui.secureCookie` for the web GUI. Do not expose the cache or the
nix-connect ports to the internet.

## Settings GUI

The server runs `nix-web-gui` as a LAN settings editor with a PAM login and
per-user workers. It is reachable on `ci.network.interface` over HTTP by
default. Do not expose it to the internet. If it must cross an untrusted
network, put a TLS reverse proxy in front and set `ci.webGui.secureCookie`.
For loopback-only access, set `ci.webGui.listenAddress = "127.0.0.1"`,
`ci.webGui.allowRemote = false` and `ci.webGui.openFirewall = false`.

`nix-settings-gui` on a workstation edits the same flake.

## Secrets

- Git token: `ci.git.tokenFile` is a netrc file set as `nix.settings.netrc-file`.
- SSH keys: the account page.
- Hydra admin: `ci.hydra.adminPasswordHash`.
- nix-connect administration key: the daemon writes
  `/var/lib/nix-connect/admin_ssh.pub`; the module authorizes it for the main
  account when the file exists.
- Builder authentication: remote Hydra builders use the queue runner gRPC
  endpoint with the builder `authorizationFile` or mTLS.

Do not commit plaintext secrets. Use files with restrictive permissions.

## nix-connect trust

nix-connect pairs administration devices by comparing a short code derived from
both device identities. The control plane uses mTLS pinned to the device
identity. The public information plane is signed but unauthenticated. A device
without a local frontend needs the deploytarget ISO or a local pairing step.

## Cache trust

The cache is LAN-only and unsigned by default. Trust comes from network
membership. Do not route it over an untrusted network.

## Updates

Update with nix-connect or `nixos-rebuild`, and roll back with NixOS
generations. There is no auto-update.
