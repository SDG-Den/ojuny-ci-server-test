{ self, inputs, ... }:

let
  mkSystemWith =
    system: extraModules:
    inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        { nixpkgs.hostPlatform = system; }
        self.modules.nixos.host-imports
      ] ++ extraModules;
    };

  mkSystem = system: mkSystemWith system [ ];

  aarch64Builder = inputs.nixpkgs.lib.nixosSystem {
    system = "aarch64-linux";
    modules = [
      { nixpkgs.hostPlatform = "aarch64-linux"; }
      self.modules.nixos.aarch64-builder
    ];
  };

  builderVm = aarch64Builder.config.system.build.vm;

  builderBinfmt = {
    # Registers QEMU user emulation and adds aarch64-linux to extra-platforms.
    # This is always on so the first generation can be built on an x86_64 host
    # that has no aarch64 emulation yet. The local builder stays x86_64 only so
    # aarch64 jobs go to the guest builder instead of running under emulation.
    boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
    ci.builder.systems = inputs.nixpkgs.lib.mkForce [ "x86_64-linux" ];
  };

  builderVmUnit =
    { config, lib, pkgs, ... }:
    let
      aarch64BuilderHealth = pkgs.writeShellApplication {
        name = "ojuny-aarch64-builder-health";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
          pkgs.jq
          pkgs.systemd
        ];
        text = ''
          set -euo pipefail

          if ! systemctl is-active --quiet ci-aarch64-builder.service; then
            exit 0
          fi

          uptime_s="$(< /proc/uptime)"
          uptime_s="''${uptime_s%%.*}"
          active_us="$(systemctl show -p ActiveEnterTimestampMonotonic --value ci-aarch64-builder.service)"
          if [[ "$active_us" =~ ^[0-9]+$ ]]; then
            active_s=$((active_us / 1000000))
            if (( uptime_s - active_s < 300 )); then
              exit 0
            fi
          fi

          if ! machines="$(curl -fsS --max-time 10 -H 'Accept: application/json' "http://127.0.0.1:${toString config.ci.hydra.port}/machines")"; then
            exit 0
          fi

          state_dir="''${RUNTIME_DIRECTORY:-/run/ojuny-aarch64-builder-health}"
          fail_file="$state_dir/failing-since"

          if jq -e '
            ."ci-aarch64-builder" != null
            and (."ci-aarch64-builder".stats.sinceLastPing <= 120)
            and (."ci-aarch64-builder".stats.currentJobs <= ."ci-aarch64-builder".maxJobs)
          ' >/dev/null <<<"$machines"; then
            rm -f "$fail_file"
            exit 0
          fi

          now="$(date +%s)"
          if [[ ! -f "$fail_file" ]]; then
            printf '%s\n' "$now" > "$fail_file"
            echo "aarch64 builder is not healthy in Hydra; waiting before restart"
            exit 0
          fi

          since="$(<"$fail_file")"
          if (( now - since < 600 )); then
            echo "aarch64 builder is still not healthy in Hydra"
            exit 0
          fi

          systemctl restart ci-aarch64-builder.service
          rm -f "$fail_file"
          echo "restarted ci-aarch64-builder.service because its Hydra machine was stale or over capacity"
        '';
      };
    in
    {
      systemd.services.ci-aarch64-builder = lib.mkIf config.ci.jobs.systems.aarch64.enable {
        description = "aarch64 Hydra builder VM";
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [
          "network-online.target"
          "hydra-queue-runner.service"
        ];
        restartTriggers = [ builderVm ];
        serviceConfig = {
          Type = "simple";
          User = "ci-aarch64-builder";
          Group = "ci-aarch64-builder";
          WorkingDirectory = "/var/lib/ci-aarch64-builder";
          StateDirectory = "ci-aarch64-builder";
          StateDirectoryMode = "0750";
          Environment = [ "NIX_DISK_IMAGE=/var/lib/ci-aarch64-builder/nixos.qcow2" ];
          ExecStart = lib.getExe builderVm;
          Restart = "always";
          RestartSec = 10;
          Nice = 10;
          CPUQuota = "${toString (aarch64Builder.config.virtualisation.cores * 100)}%";
          MemoryMax = "${toString (aarch64Builder.config.virtualisation.memorySize + 1024)}M";
        };
      };

      users.groups.ci-aarch64-builder = lib.mkIf config.ci.jobs.systems.aarch64.enable { };
      users.groups.kvm = lib.mkIf config.ci.jobs.systems.aarch64.enable { };

      users.users.ci-aarch64-builder = lib.mkIf config.ci.jobs.systems.aarch64.enable {
        isSystemUser = true;
        group = "ci-aarch64-builder";
        extraGroups = [ "kvm" ];
        home = "/var/lib/ci-aarch64-builder";
      };

      systemd.services.ojuny-aarch64-builder-health = lib.mkIf config.ci.jobs.systems.aarch64.enable {
        description = "Restart the aarch64 builder VM when Hydra has no aarch64 machine";
        after = [
          "hydra-queue-runner.service"
          "ci-aarch64-builder.service"
        ];
        serviceConfig = {
          Type = "oneshot";
          RuntimeDirectory = "ojuny-aarch64-builder-health";
          RuntimeDirectoryPreserve = "yes";
          ExecStart = "${aarch64BuilderHealth}/bin/ojuny-aarch64-builder-health";
        };
      };

      systemd.timers.ojuny-aarch64-builder-health = lib.mkIf config.ci.jobs.systems.aarch64.enable {
        description = "Check that the aarch64 builder VM is registered with Hydra";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "5min";
          OnUnitActiveSec = "5min";
          AccuracySec = "1min";
          Persistent = false;
          Unit = "ojuny-aarch64-builder-health.service";
        };
      };
    };
in
{
  flake.nixosConfigurations.ciserver = mkSystemWith "x86_64-linux" [
    builderBinfmt
    builderVmUnit
  ];
  flake.nixosConfigurations.ci-aarch64 = mkSystem "aarch64-linux";
  flake.nixosConfigurations.ci-aarch64-builder = aarch64Builder;
}
