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
    # that has no aarch64 emulation yet.
    boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
  };

  builderVmUnit =
    { config, lib, ... }:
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
