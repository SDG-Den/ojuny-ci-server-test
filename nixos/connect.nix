# Legacy compatibility module for the old ci.connect options.
# It is not a settings page; the settings page is nixos/nix-connect.nix.

{ config, lib, ... }:

{
  options.ci.connect = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run the nix-connect daemon on this host.";
    };

    infoPort = lib.mkOption {
      type = lib.types.port;
      default = 5060;
      description = "Public, signed device information port.";
    };

    controlPort = lib.mkOption {
      type = lib.types.port;
      default = 5061;
      description = "mTLS control port for paired devices.";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Open the information and control ports on the LAN.";
    };

    discovery = {
      auto = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Use the connected subnet for discovery.";
      };

      ranges = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Explicit discovery ranges when automatic mode is off.";
      };

      interval = lib.mkOption {
        type = lib.types.ints.positive;
        default = 60;
        description = "Seconds between discovery scans.";
      };
    };
  };

  config = {
    ci.connect.enable = true;
    ci.connect.infoPort = 5060;
    ci.connect.controlPort = 5061;
    ci.connect.openFirewall = true;
    ci.connect.discovery.auto = true;
    ci.connect.discovery.ranges = [ ];
    ci.connect.discovery.interval = 60;

    services.nix-connect = {
      enable = config.ci.connect.enable;
      initialAccount = config.ci.adminUser;
      infoPort = config.ci.connect.infoPort;
      controlPort = config.ci.connect.controlPort;
      openFirewall = config.ci.connect.openFirewall;
      discovery = {
        auto = config.ci.connect.discovery.auto;
        ranges = config.ci.connect.discovery.ranges;
        interval = config.ci.connect.discovery.interval;
      };
    };
  };
}
