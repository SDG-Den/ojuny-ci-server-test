# Security

## Defaults

- Hydra is opened only on `ci.network.interface`.
- The cache port is opened only when `ci.cache.openFirewall` is on, and then
  only to private, link-local and unique-local ranges.
- nix-connect opens its information and control ports only on
  `ci.network.interface` when the Remote management page leaves the firewall
  switch on.
- The web GUI listens on `127.0.0.1:8787` by default. A non-loopback listener
  requires `allowRemote`, a non-empty allowed group list and the firewall
  switch.
- SSH is the only globally opened port.
- Root SSH login is disabled by default. The main account created by setup or
  the installer is the administrator.
- The account page owns the SSH keys and password hash.
- The Hydra administrator password is an Argon2id hash.
- `ci.adminUser` is derived from the account page or the installer account.

## Public exposure

Public Hydra and a public web GUI are out of scope. If you expose Hydra, put a
reverse proxy with TLS in front and restrict access. Do not expose the cache,
the web GUI or the nix-connect ports to the internet.

## Settings GUI

The server runs `nix-web-gui` locally. It is a privileged settings editor with
a PAM login and per-user workers. Keep it on loopback and use an SSH tunnel, or
put a TLS reverse proxy in front and set `ci.webGui.secureCookie`.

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
