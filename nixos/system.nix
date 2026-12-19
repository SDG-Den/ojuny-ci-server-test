/* @menu
   displayname = "System";
   icon = "computer-symbolic";
   order = 100;
   description = "Garbage collection and store optimisation";
*/

{ config, lib, pkgs, ... }:

{
  options.ci.system = {
    gc = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Run automatic Nix garbage collection.";
      };

      dates = lib.mkOption {
        type = lib.types.str;
        default = "weekly";
        description = "systemd calendar expression for garbage collection.";
      };

      options = lib.mkOption {
        type = lib.types.str;
        default = "--delete-older-than 30d";
        description = "Arguments passed to nix-collect-garbage.";
      };
    };

    optimise = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run automatic Nix store optimisation.";
    };

  };

  config = {
    /* @option widget = "switch"; label = "Automatic garbage collection"; group = "Garbage collection"; */
    ci.system.gc.enable = true;

    /* @option widget = "text"; label = "Collection schedule"; group = "Garbage collection"; */
    ci.system.gc.dates = "weekly";

    /* @option widget = "text"; label = "Collection options"; group = "Garbage collection"; */
    ci.system.gc.options = "--delete-older-than 30d";

    /* @option widget = "switch"; label = "Optimise the store"; group = "Garbage collection"; */
    ci.system.optimise = true;

    environment.etc."ojuny/flake-path".text =
      if lib.hasPrefix "/" config.ojuny.repoPath then
        config.ojuny.repoPath
      else
        "${config.users.users.${config.ci.adminUser}.home}/${config.ojuny.repoPath}";

    users.mutableUsers = false;
    users.groups.networkmanager = { };
    environment.shells = [
      pkgs.zsh
      pkgs.fish
    ];

    services.openssh = {
      enable = true;
      ports = [ config.ci.ssh.port ];
      settings.PermitRootLogin = "no";
    };

    services.qemuGuest.enable = true;

    systemd.services.qemu-guest-agent = {
      unitConfig.ConditionPathExists = "/dev/virtio-ports/org.qemu.guest_agent.0";
      serviceConfig = {
        Restart = lib.mkForce "on-failure";
        RestartSec = lib.mkForce 5;
      };
    };

    networking.firewall = {
      enable = true;
      allowedTCPPorts = [ config.ci.ssh.port ];
    };

    nix.settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      substituters = [
        "https://cache.nixos.org/"
        "https://nix-cache.duxlabs.dev"
      ];
      trusted-substituters = [
        "https://cache.nixos.org/"
        "https://nix-cache.duxlabs.dev"
      ];
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "dux-1:lrBykuzHKu9F6WsCbK83C9/uOrfqUY1kflRZtrUcMF0="
      ];
      trusted-users = [
        "root"
        config.ci.adminUser
      ];
      max-jobs = lib.mkDefault "auto";
      cores = lib.mkDefault 0;
      netrc-file = lib.mkIf (config.ci.git.tokenFile != null) config.ci.git.tokenFile;
    };

    nix.gc = {
      automatic = config.ci.system.gc.enable;
      dates = config.ci.system.gc.dates;
      options = config.ci.system.gc.options;
    };

    nix.optimise.automatic = config.ci.system.optimise;

    environment.systemPackages = with pkgs; [
      curl
      git
      htop
      jq
      tmux
    ];
  };
}
