# Settings

The server exposes `nix-web-gui` on `ci.network.interface:8787` by default and
also works with `nix-settings-gui` on a workstation. Both edit the same
comment-driven pages and write ordinary Nix assignments.

## Workflow

1. Open the server's web GUI, or open the fork in `nix-settings-gui`.
2. Change a page.
3. Save.
4. Let nix-connect update the device, or rebuild locally with
   `nixos-rebuild switch --flake .#ci --sudo`.

The GUI writes the annotated defaults in `nixos/` and `modules/`. The option
declarations and annotated defaults are in plain attribute sets so the controls
render. `modules/` holds the flake-parts module declarations that setup and the
installers rewrite.

The installer writes `networking.hostName`, `system.stateVersion` and
`ojuny.repoPath` into `modules/00-system.nix`. Setup writes `ojuny.repoPath` to
the clone directory. Keep `ci.hostName` equal to the installed hostname when
Hydra URLs must match it.

`ojuny.flakeUpstream` names this template's upstream repository and is
projected to `/etc/ojuny/flake-upstream` when non-empty. `prepare-repo
--upstream-url <url>` sets it; without the flag the existing assignment is
preserved. See `docs/12-flake-module-contract.md`.

Setup and the installer both write `modules/00-user.nix` before evaluation.
`ci.adminUser` is derived from `ojuny.primaryUser` in that page, with the
generated account as the installer fallback. The account page owns the username,
UID, description, groups, password hash, SSH keys and shell.

## The central setting

`ci.git.username` is the only setting needed when you fork the Ojuny
repositories under your own account or organization with the same names.

If you renamed a repository, add a row to `ci.git.repositories`:

```nix
ci.git.repositories = {
  "ojuny-template" = {
    name = "my-template";
  };
};
```

The generator uses `ci.git.repositories.<standard>.name or <standard>`.

## Extra CI repositories

`ci.jobs.extraRepositories` adds a repository outside the standard list. It is
the table on the Jobs page in the web GUI. Each row carries a name, a flake ref
or Git URL, an optional ref, and the targets:

```nix
ci.jobs.extraRepositories = [
  {
    name = "my-ojuny-template";
    url = "github:me/ojuny-template";
    ref = "my-branch";
    groups = "checks vmTests";
  }
];
```

`ref` is appended to `github:`, `gitlab:` and `sourcehut:` refs, and passed as
`?ref=` for other URLs. `groups` is a space-separated list of the target names.

`ci.jobs.disabledRepositories` removes a repository from every target. The
default is `[ "ojuny-pentest-server" ]` because that repository has no flake on
`main`. The standard list keeps the entry, so it returns when the flake exists.

`ci.jobs.useCiTargets` points each jobset at `?dir=ci/<target>`. It defaults to
`true`; turn it off only for a repository that has not been migrated.

The `build` target aggregates every package and system toplevel and defaults on.
The other target switches keep their existing names: checks, vmTests, isos,
persistentImage, reproducibility, acceptance and installReport.

## Git host and protocol

- `ci.git.host` defaults to `github.com`.
- `ci.git.protocol` is `https`. The ssh path is not supported because it has no
  key or host-key handling.
- `ci.git.tokenFile` is an optional netrc file for private repositories. It is
  set as `nix.settings.netrc-file`.

## Hydra and builder sizing

- `ci.hydra.maxOutputSize = 0` disables the per-output cap.
- `ci.hydra.minimumDiskFree` and `ci.hydra.minimumDiskFreeEvaluator` stop the
  queue runner and evaluator when the store is low.
- `ci.hydra.evaluatorMemory = 0` derives the evaluator worker count and
  per-worker memory from `MemTotal` and `max_concurrent_evals` at boot, keeping
  the combined budget across concurrent evaluations within half of `MemTotal`.
  A positive value in MiB sets `evaluator_max_memory_size` in the evaluator
  TOML and skips the derivation. The generated files are under `/run/ojuny-ci`;
  see `docs/sizing.md`.
- The Builder page sets `ci.builder.maxJobs = 0` for dynamic PSI scheduling with
  a non-binding local ceiling, or a positive local cap. The queue runner uses
  `DynamicWithMaxJobLimit` so every builder's configured `maxJobs` is enforced.
- `ci.builder.buildCores = 0` gives every build all local cores.
- `ci.jobs.systems.x86_64.enable` (default `true`) creates the x86_64 jobsets for
  every enabled target. Turn it off to build only aarch64.
- `ci.jobs.systems.aarch64.enable` enables aarch64 job capacity: it runs the
  builder VM and creates the aarch64 jobsets. While it is off the local builder
  advertises only `x86_64-linux`. It defaults to off so the first generation on
  a host without binfmt only registers QEMU user emulation; turn it on for the
  next generation, which can then build the aarch64 VM closure.
- The Builder page also sets speed, PSI thresholds, the load fallback, store and
  build-directory floors, systems and features.

## System page

- Garbage collection: enable, schedule and arguments.
- Store optimisation.

## Remote management page

nix-connect is enabled by default for LAN discovery, pairing, install and
update. The page sets the CLI and GUI packages, information and control ports,
firewall, discovery, magic rollback and the registration repository, branch and
host.

## Web settings page

- Listener address and port, remote access and allowed groups.
- Firewall switch, which opens the port on `ci.network.interface`.
- Flake path, startup page, session lifetime, session cap and secure cookie.

## Administrator

- The account page owns the system password hash and SSH keys.
- `ci.hydra.adminPasswordHash` is a Hydra Argon2id hash.
- `ci.adminUser` is derived and is the system and Hydra administrator name.

Generate a Hydra hash with the command in the Hydra help:

```console
$ nix shell nixpkgs#libargon2 -c argon2 ...
```

## Safety

- Keep the web GUI on the trusted LAN. Do not expose the HTTP listener to the
  internet; use a TLS reverse proxy and set `ci.webGui.secureCookie` if it must
  cross an untrusted network.
- Do not expose the web GUI or nix-connect to the internet.
- Every GUI edit is a normal flake change and is reviewed before deployment.
