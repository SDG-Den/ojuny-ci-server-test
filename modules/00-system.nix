{ ... }:

{
  flake.modules.nixos.system-configuration =
    { config, lib, ... }:
    {
      options.ojuny.repoPath = lib.mkOption {
        type = lib.types.str;
        default = "repos/nix-flake";
        description = "Path to the installed flake, relative to the primary user's home or absolute.";
      };

      options.ojuny.flakeUpstream = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Upstream repository URL declared by this template. Projected to /etc/ojuny/flake-upstream when non-empty; every template sets its own value in its generated configuration module.";
      };

      options.ojuny.primaryUser = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Primary interactive user name. Empty detects the account in the generated user module.";
      };

      config = {
        networking.hostName = lib.mkDefault config.ci.hostName;
        networking.domain = lib.mkDefault config.ci.domain;
        time.timeZone = lib.mkDefault config.ci.timeZone;
        i18n.defaultLocale = lib.mkDefault config.ci.locale;
        console.keyMap = lib.mkDefault config.ci.keyMap;
        system.stateVersion = "26.11";
        ojuny.repoPath = lib.mkDefault "repos/nix-flake";
        ojuny.flakeUpstream = "https://github.com/ojuny-project/ojuny-ci-server";

        environment.etc."ojuny/flake-upstream" = lib.mkIf (config.ojuny.flakeUpstream != "") {
          text = config.ojuny.flakeUpstream + "\n";
          mode = "0644";
        };
      };
    };
}
