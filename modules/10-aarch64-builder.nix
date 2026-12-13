{ inputs, ... }:

let
  hostPkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
in
{
  flake.modules.nixos.aarch64-builder =
    { lib, modulesPath, ... }:
    {
      imports = [ (modulesPath + "/virtualisation/qemu-vm.nix") ];

      system.stateVersion = "26.11";
      networking.hostName = "ci-aarch64-builder";

      services.hydra-builder = {
        enable = true;
        queueRunnerAddr = "http://10.0.2.2:50051";
        settings = {
          systems = [ "aarch64-linux" ];
          # The guest runs under TCG and has no KVM, so it advertises no kvm feature.
          supportedFeatures = [ ];
          maxJobs = 2;
          buildCores = 0;
        };
      };

      systemd.services.hydra-builder = {
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        serviceConfig = {
          RestartSec = lib.mkForce "10s";
          StandardOutput = lib.mkForce "journal+console";
          StandardError = lib.mkForce "journal+console";
        };
      };

      services.openssh = {
        enable = true;
        openFirewall = true;
        settings.PermitRootLogin = "prohibit-password";
      };

      users.users.root.openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA4aHtgEXDU+Hoy3jBzEx42C1stuRo2Rv2jLX4Vc6M9Z ojuny-test-temporary"
      ];

      virtualisation = {
        host.pkgs = hostPkgs;
        qemu.package = hostPkgs.qemu;
        qemu.forceAccel = false;
        memorySize = 8192;
        cores = 4;
        diskSize = 51200;
        graphics = false;
        writableStoreUseTmpfs = false;
        forwardPorts = [
          {
            from = "host";
            host.address = "127.0.0.1";
            host.port = 2222;
            guest.port = 22;
          }
        ];
      };

      nix.settings = {
        experimental-features = [
          "nix-command"
          "flakes"
        ];
      };

      nix.gc = {
        automatic = true;
        dates = "daily";
        options = "--delete-older-than 7d";
      };
    };
}
