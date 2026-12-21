# Sizing

## Minimum

- 4 CPU cores
- 16 GiB RAM
- 256 GiB local SSD
- wired LAN

This is enough for the fast and Nix checks and a small VM test set.

## Recommended

- 8 or more CPU cores
- 32 GiB RAM or more
- 1 TiB NVMe local storage
- wired LAN with a local cache peer

The ISO jobs are the disk-heavy part. The offline ISOs are several gigabytes
each and the build also needs store space for the closure.

## VM tests and acceptance

VM tests need KVM and enough RAM for the guest or guests. Acceptance runs a
graphical VM and is the heaviest single job.

## Network

- Hydra and the cache are LAN-only by default.
- A remote builder needs SSH from the server.
- A public Hydra needs a reverse proxy and TLS, which are out of scope.

## Evaluator memory

`ci.hydra.evaluatorMemory = 0` is the default and derives the per-worker limit
from `MemTotal` and `max_concurrent_evals`:

```
totalBudget = MemTotal / 2
workers     = clamp(1, 4, floor(MemTotal / 16 GiB))
perWorker   = min(64 GiB, totalBudget / (workers * max_concurrent_evals))
```

`max_concurrent_evals` is read from the static evaluator TOML. The derived
budget accounts for every evaluation that can run at once, so
`workers * max_concurrent_evals * perWorker` stays within `totalBudget`. This
server pins `max_concurrent_evals = 1` in `evaluatorSettings` so one evaluation
can use the full derived budget instead of splitting it across concurrent
evaluations.

Examples with `max_concurrent_evals = 4`: 8 GiB gives 1 worker at 1 GiB; 96 GiB
gives 4 workers at 3 GiB each; 2 TiB gives 4 workers at the 64 GiB cap. With
`max_concurrent_evals = 1`, 96 GiB gives 4 workers at 12 GiB each and a 48 GiB
per-evaluation budget.

The settings are computed at boot by `ojuny-hydra-evaluator-memory.service`,
which runs before `hydra-evaluator.service`. It writes
`/run/ojuny-ci/evaluator.toml` from the static evaluator TOML with
`evaluator_workers` and `evaluator_max_memory_size`, and copies the static Hydra
configuration to `/run/ojuny-ci/hydra.conf` without those keys.
`hydra-evaluator` reads the generated evaluator TOML through `--config-path`
and passes `evaluator_workers` and `evaluator_max_memory_size` to
`nix-eval-jobs` as `--workers` and `--max-memory-size`. Hydra no longer reads
those settings from `hydra.conf`; values left there are inert and Hydra warns
about them. The evaluator's Perl children read the generated Hydra
configuration through `HYDRA_CONFIG`.

A positive `evaluatorMemory` sets `evaluator_max_memory_size` in the static
evaluator TOML and skips the generator, so a host can pin a value instead of
deriving one.

## aarch64 builder

The host `ci` runs an aarch64 guest named `ci-aarch64-builder`. The
configuration is `nixosConfigurations.ci-aarch64-builder`.
`systemd.services.ci-aarch64-builder` starts `config.system.build.vm`, the
generated NixOS VM runner. The runner uses
`virtualisation.host.pkgs = nixpkgs.legacyPackages.x86_64-linux`, so it runs on
the x86_64 host and boots `qemu-system-aarch64` with
`-machine virt,gic-version=max -cpu max`.

The guest advertises `aarch64-linux` and no features. It runs under TCG, so it
has no KVM and does not advertise the `kvm` feature; advertising `kvm` would
let Hydra schedule KVM-only jobs that the guest cannot run. The local x86_64
builder stays enabled.

### Bootstrap

The VM closure is aarch64, so the x86_64 host cannot build it natively. The host
sets `boot.binfmt.emulatedSystems = [ "aarch64-linux" ]` unconditionally. This
registers QEMU user emulation and adds `aarch64-linux` to
`nix.settings.extra-platforms`. `ci.jobs.systems.aarch64.enable` controls aarch64 capacity:
while it is off the local `hydra-builder` advertises only `x86_64-linux`, so
aarch64 jobs have no eligible machine and Hydra marks them unsupported after
`ci.hydra.queueRunner.settings.maxUnsupportedTimeInS` (120 seconds by default).
While it is on, the `ci-aarch64-builder` unit runs. On a host without binfmt,
build and activate a generation with the option off so the emulator is
registered; the next generation, with the option on, builds the aarch64 closure
once under emulation. An emulated build is much slower than a native one, expect
an order of magnitude or more for CPU-bound work. Later rebuilds reuse the store
paths until the aarch64 configuration changes.

The enabled extra platform is host-wide. With the option on, the local
`hydra-builder` also advertises `aarch64-linux` and can take an aarch64 job under
user-mode emulation. The guest remains the intended aarch64 builder. Pin
`ci.builder.systems` to `[ "x86_64-linux" ]` if the host must not take aarch64
jobs.

The VM closure is part of the host closure, so the option must stay off for the
first generation and come on only after binfmt is active. Alternatively, build
that one closure on an aarch64 remote builder.

### Network path

The guest uses QEMU user mode networking (SLiRP) with static networking. DHCP
is disabled; the guest address is `10.0.2.15/24`, the host alias and gateway
is `10.0.2.2`, and the nameserver is `10.0.2.3`. SLiRP maps `10.0.2.2` to
the host loopback interface. The queue runner gRPC listener is bound to
`127.0.0.1:50051`, the guest connects to `http://10.0.2.2:50051`, and the local
x86_64 builder connects to `http://127.0.0.1:50051`. No gRPC port is opened on
the LAN and the firewall rules are unchanged.

### Execution mode

An x86_64 host cannot run an aarch64 KVM guest. The VM runner requests
`accel=kvm:tcg`; QEMU therefore uses TCG on `ciserver`. TCG is much slower than
native execution, expect an order of magnitude or more for CPU-bound builds.
If the server itself is a QEMU guest, nested KVM may also be unavailable. TCG
remains the fallback in both cases.

### Resource caps

- guest: 4 vCPU, 8192 MiB RAM, 50 GiB disk image
- builder: `maxJobs = 2`, `buildCores = 0` (all guest cores)
- host unit: `CPUQuota = 400%`, `MemoryMax = 9216M`, `Nice = 10`

The guest store is an overlay of the host store with the writable upper layer
on the guest disk image, not in tmpfs. Daily Nix GC removes paths older than
seven days. The disk image is `/var/lib/ci-aarch64-builder/nixos.qcow2`.

The guest services the QEMU `i6300esb` watchdog with `RuntimeWatchdogSec = 1min`
and reboots on a panic. The host `ojuny-aarch64-builder-health.timer` restarts
the VM unit when Hydra reports the builder missing, its last ping older than two
minutes, or more running jobs than its max, after a five minute startup grace
period and ten minutes in the failing state.

Do not enable aarch64 target jobs until the builder is online. Each job name
includes the system, so x86_64 and aarch64 are separate jobs.

## Disk reserve

Keep at least 20 percent free on the local disk. Hydra, PostgreSQL and the Nix
store all grow. `ci.hydra.minimumDiskFree` stops the queue runner and
`ci.hydra.minimumDiskFreeEvaluator` stops the evaluator when the store is low.
The builder also has percentage store and build-dir thresholds.

## Dynamic sizing

The builder is not sized for one machine. `ci.builder.buildCores = 0` gives each
build every local core, `nix.settings.max-jobs = "auto"` and `cores = 0` use the
local core count, and `machineFreeFn = DynamicWithMaxJobLimit` admits jobs from
CPU and memory PSI while enforcing each builder's `maxJobs`. `ci.builder.maxJobs
= 0` keeps the local builder effectively uncapped; the aarch64 guest keeps its
`maxJobs = 2` cap. `ci.hydra.maxOutputSize = 0` disables the per-output cap. The
Builder page in the web GUI edits the cap, speed, thresholds, systems and
features. The same
closure works on a small host and on a large one without a rebuild.

PSI must be available (`/proc/pressure`). Without it, the builder falls back to
`load1Threshold`, which does not scale with core count.
