# Contributing

## Before a pull request

```console
$ nix flake check --no-build
$ nix build .#checks.x86_64-linux.default
$ nix build .#nixosConfigurations.ci.config.system.build.toplevel
```

If the change touches the Hydra setup, the cache, storage, nix-connect,
nix-web-gui or the setup scripts, state the manual test you ran in the pull
request.

## Rules

- Read the docs first. The design lives in the repository documentation.
- Keep the web GUI on the trusted LAN by default. It listens on `0.0.0.0`,
  opens the port on `ci.network.interface`, and restricts login to
  `allowedGroups` (`wheel` by default). Do not expose the HTTP listener to the
  internet; use a TLS reverse proxy and set `ci.webGui.secureCookie` if it must
  cross an untrusted network.
- Do not add a graphical stack.
- Keep settings annotations in plain attribute sets or `lib.mkIf` sets. Do not
  put `@option` inside `lib.mkMerge`, a list, `map`, `forEach` or
  `lib.optionalAttrs`.
- Every file with an `@option` needs a `@menu` header. The
  `check-menu-coverage` gate in `checks/options_coverage.py` rejects a file
  that has annotations but no menu.
- Keep the five installer modules declared: `host-imports`,
  `system-configuration`, `users`, `system-hardware` and `system-bootloader`.
  The `checks.template` gate runs the Ojuny template check.
- Keep the disko module and devices in `modules/00-disk.nix`, imported by
  `system-bootloader`. The installer rewrites `00-hardware.nix`, so a disko
  import in `host-imports` breaks the installer path.
- Keep the account in the generated `modules/00-user.nix` page. `ci.adminUser`
  is derived from `ojuny.primaryUser` or that page. Do not move the account
  wiring into `host-imports`.
- Keep `nix-connect` and `nix-web-gui` enabled through their pages in
  `nixos/`. Remote setup runs through nix-connect; do not re-add custom
  provision, install or remote scripts.
- Do not commit secrets. Use the documented file-based options.
- Do not add a hardcoded organization or repository owner.
- Do not make a heavy job a required path for a default deployment.
- Update the docs and the checks with the code.

## Local checks

```console
$ nix flake check --no-build
$ nix build .#checks.x86_64-linux.default
```

The checks include `settings-eval`, `jobsets-schema`, `storage-assertions`,
`options-coverage`, `template`, `installer-ownership`, `primary-user`,
`web-gui`, `nix-connect` and `deployment-apps`. `options-coverage` also runs
the `check-menu-coverage` gate.

## Issues

Use the issue forms in this repository. Include the flake revision, the server
generation and the failing service, command or mount.

## Security

Do not open a public issue for a vulnerability. See `SECURITY.md`.
