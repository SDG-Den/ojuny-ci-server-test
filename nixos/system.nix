/* @menu
   displayname = "System";
   icon = "computer-symbolic";
   order = 100;
   description = "Garbage collection, optimise, sudo and SSH policy";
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

    passwordlessSudo = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Let wheel members run sudo without a password.";
    };

    sshPermitRootLogin = lib.mkOption {
      type = lib.types.enum [ "no" "prohibit-password" "yes" ];
      default = "no";
      description = "OpenSSH PermitRootLogin setting.";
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

    /* @option widget = "switch"; label = "Passwordless sudo"; group = "Administration"; */
    ci.system.passwordlessSudo = true;

    /* @option widget = "dropdown"; choices = [ "no" "prohibit-password" "yes" ]; label = "Root SSH login"; group = "Administration"; */
    ci.system.sshPermitRootLogin = "no";

    environment.etc."ojuny/flake-path".text = config.ojuny.repoPath;

    users.mutableUsers = false;
    users.groups.networkmanager = { };
    environment.shells = [
      pkgs.zsh
      pkgs.fish
    ];

    services.openssh = {
      enable = true;
      ports = [ config.ci.ssh.port ];
      settings.PermitRootLogin = config.ci.system.sshPermitRootLogin;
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

    security.sudo.wheelNeedsPassword = !config.ci.system.passwordlessSudo;
  };
}
