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
      networking = {
        hostName = "ci-aarch64-builder";
        useDHCP = false;
        interfaces.eth0 = {
          useDHCP = false;
          ipv4.addresses = [
            {
              address = "10.0.2.15";
              prefixLength = 24;
            }
          ];
        };
        defaultGateway = {
          address = "10.0.2.2";
          interface = "eth0";
        };
        nameservers = [ "10.0.2.3" ];
      };

      # The guest's udev device units are missing, so do not wait for the
      # eth0 device unit before applying the static address.
      systemd.services."network-addresses-eth0" = {
        bindsTo = lib.mkForce [ ];
        after = lib.mkForce [ "network-pre.target" ];
        before = lib.mkForce [ "network-online.target" ];
        wantedBy = lib.mkForce [ "network-online.target" ];
      };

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


      virtualisation = {
        host.pkgs = hostPkgs;
        qemu.package = hostPkgs.qemu;
        qemu.forceAccel = false;
        qemu.options = [
          "-device"
          "i6300esb"
          "-watchdog-action"
          "reset"
        ];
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
        require-sigs = false;
      };

      boot.kernelModules = [ "i6300esb" ];
      boot.kernelParams = [ "panic=10" ];
      boot.kernel.sysctl."fs.file-max" = 2097152;
      systemd.settings.Manager.DefaultLimitNOFILE = 524288;
      systemd.settings.Manager.RuntimeWatchdogSec = "1min";

      nix.gc = {
        automatic = true;
        dates = "daily";
        options = "--delete-older-than 7d";
      };
    };
}
