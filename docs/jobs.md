# Jobs

The jobset is generated from `ci.jobs.*` and the repository list. Each jobset
is one target.

## Targets

- `ci.jobs.build`: the aggregate of every package and system toplevel
- `ci.jobs.checks`: the fast and Nix checks
- `ci.jobs.vmTests`: VM tests
- `ci.jobs.isos`: ISO builds
- `ci.jobs.persistentImage`: the persistent image
- `ci.jobs.reproducibility`: reproducibility rebuilds
- `ci.jobs.acceptance`: acceptance runs
- `ci.jobs.installReport`: the install report

Defaults: build, checks, VM tests and install report on. ISO, persistent image,
reproducibility and acceptance off. The option names keep the old group names
for compatibility, but each option now maps to a target.

`ci.jobs.disabledRepositories` filters a repository out of every target. The
default disables `ojuny-pentest-server` because `main` has no flake at the
evaluated revision. The repository stays in the standard list and returns when
it has a flake.

## Target directories

`ci.jobs.useCiTargets = true` is the default. x86_64 standard jobsets point at
`<repoUrl>?dir=ci/<target>`. aarch64 standard jobsets point at
`<repoUrl>?dir=ci/aarch64/<target>`. An extra repository points at
`<repoUrl>?dir=<repo.dir>/ci/<target>`, or `?dir=ci/<target>` when `dir` is
empty; extra repositories run on x86_64 only.

Turn it off only for a repository that has not been migrated to the `ci/`
layout; that jobset then builds the repository root.

Two master switches select the architectures:

- `ci.jobs.systems.x86_64.enable` (default `true`) creates every x86_64 jobset.
- `ci.jobs.systems.aarch64.enable` (default `false`) creates every aarch64
  jobset and runs the aarch64 builder VM.

A jobspec exists only when its system switch, its target switch
(`ci.jobs.<target>.enable`) and its repository membership all hold. Turning a
system switch off hides its jobsets (`enabled = 0`, `hidden = 1`); it does not
delete them.

The x86_64 target flake exposes only x86_64:

```nix
{
  inputs.target.url = "path:../..";
  outputs = { self, target }: {
    hydraJobs.x86_64-linux.full = <target select>;
  };
}
```

The aarch64 target is a separate directory, `ci/aarch64/<target>`, with the
target input one level deeper:

```nix
{
  inputs.target.url = "path:../../..";
  outputs = { self, target }: {
    hydraJobs.aarch64-linux.full = <target select>;
  };
}
```

`build` selects the packages and system toplevels. `checks` selects the unit,
compiler and light checks. The other targets select their own jobs. Every file
under `ci/tests/` is imported by exactly one target. Only `build` and `checks`
have aarch64 targets.

## Repository list

The standard list is in `lib/jobsets.nix`. It includes the Ojuny product
repositories and `ojuny-ci-server`. The aarch64 membership lists are
`aarch64Targets.build` and `aarch64Targets.checks`.

Each jobset points at a flake and uses its `hydraJobs` output. The x86_64 jobset
name is `<target>-<repository>`; the aarch64 jobset name is
`aarch64-<target>-<repository>`.

## Full build and system contract

Hydra flake jobsets evaluate the whole `hydraJobs` output. They cannot select a
sub-attribute, which is why the systems live in separate target directories.
Each target flake exposes `full` for its own system only:

```nix
{ hydraJobs.x86_64-linux.full = <target select>; }   # ci/<target>
{ hydraJobs.aarch64-linux.full = <target select>; }  # ci/aarch64/<target>
```

Use the system toplevel for NixOS repositories, the default package for package
repositories, and a `buildEnv` when several packages must be cached. The target
name is a jobset label; it does not select a subset of jobs.

Check the generated jobsets with:

```console
$ nix build .#packages.x86_64-linux.jobsets-json
$ python3 scripts/check-hydra-jobs.py result
```

The check requires `full` on every exposed system and rejects any system
outside the two allowed ones.

## Repository overrides

Override a name without changing the list:

```nix
ci.git.repositories = {
  "ojuny-template" = {
    name = "my-template";
  };
};
```

## Upsert

`ojuny-ci-jobsets.service` runs after Hydra and PostgreSQL. It:

1. creates or updates the Hydra administrator,
2. ensures the `ojuny` project exists,
3. applies the declarative jobset with
   `hydra-prepare-declarative-jobset`.

The same service runs daily from `ojuny-ci-jobsets.timer`, so a settings
change is picked up without a reboot. The service is a oneshot that exits after
the upsert, so both the timer and `systemctl start` can run it again.

Inspect the generated jobset without a server:

```console
$ nix build .#packages.x86_64-linux.jobsets-json
$ nix store cat result
```

## Builders

The server runs one local `hydra-builder`. It uses `buildCores = 0`, so each
build gets every local core, and the queue runner uses
`DynamicWithMaxJobLimit` admission: CPU and memory PSI decide when a machine has
capacity and each builder's `maxJobs` caps its assigned jobs. `ci.builder.maxJobs
= 0` leaves the local builder effectively uncapped with a high internal ceiling;
a positive value sets its cap. The Builder page edits the cores, cap, speed, PSI
thresholds, disk floors, systems and features.

Remote Hydra builders are not configured on the server. A builder host runs
`services.hydra-builder` with `queueRunnerAddr` pointing at the queue runner
gRPC endpoint. nix-connect can install and update that host; the Hydra builder
service is still configured on the builder host.

## Extra repositories

Add a repository outside the standard list with `ci.jobs.extraRepositories`.
The Jobs page in the web GUI edits the same table. Each row names the
repository, gives its flake ref or Git URL, optionally names a branch or
revision, and lists the targets:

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

The jobset name is `<target>-<name>`. Duplicate names, an empty URL, an unknown
target or an empty target list fail evaluation. With `ci.jobs.useCiTargets =
true`, the `dir` column becomes the base for the target directory: a row with
`dir = "sub"` evaluates `sub/ci/<target>`. A row on a fork of `ojuny-template`
is the supported way to test a specific template version.

## Adding a standard repository

Add the repository name to `standardRepositories` in `lib/jobsets.nix` and make
sure the repository exposes `hydraJobs`. Rebuild the server.
