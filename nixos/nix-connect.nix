/* @menu
   displayname = "Remote management";
   icon = "network-server-symbolic";
   order = 95;
   description = "nix-connect discovery, pairing, install and update";
*/

{ config, lib, ... }:

{
  options.ci.nixConnect = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run the nix-connect daemon for LAN management and remote setup.";
    };

    cli = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install the nixconnect CLI on the server.";
    };

    gui = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Install the nixconnect GUI on the server.";
    };

    infoPort = lib.mkOption {
      type = lib.types.port;
      default = 5060;
      description = "Public signed device information port.";
    };

    controlPort = lib.mkOption {
      type = lib.types.port;
      default = 5061;
      description = "mTLS control port for paired devices.";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Open the information and control ports on ci.network.interface.";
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
        description = "Fixed discovery ranges when automatic detection is off.";
      };

      interval = lib.mkOption {
        type = lib.types.ints.positive;
        default = 60;
        description = "Seconds between discovery scans.";
      };

      timeout = lib.mkOption {
        type = lib.types.ints.positive;
        default = 2;
        description = "Probe timeout in seconds.";
      };

      workers = lib.mkOption {
        type = lib.types.ints.positive;
        default = 64;
        description = "Concurrent discovery workers.";
      };
    };

    trustedNetworks = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Networks allowed by the public-IP gate.";
    };

    publicIpUrl = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Public IP lookup URL. Empty disables the lookup.";
    };

    magicRollback = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Roll back an activation that is not confirmed.";
      };

      mode = lib.mkOption {
        type = lib.types.enum [ "automatic" "manual" ];
        default = "automatic";
        description = "Confirmation mode for magic rollback.";
      };

      automaticTimeout = lib.mkOption {
        type = lib.types.ints.positive;
        default = 60;
        description = "Automatic confirmation timeout in seconds.";
      };

      manualTimeout = lib.mkOption {
        type = lib.types.ints.positive;
        default = 600;
        description = "Manual confirmation timeout in seconds.";
      };
    };

    registration = {
      repository = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Git URL used to register this device to itself.";
      };

      branch = lib.mkOption {
        type = lib.types.str;
        default = "main";
        description = "Branch used for the registration.";
      };

      host = lib.mkOption {
        type = lib.types.str;
        default = "ci";
        description = "nixosConfigurations host attribute used for the registration.";
      };
    };

    remote = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable remote in and screen casting with Sunshine and Moonlight.";
      };

      clipboard = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Sync UTF-8 text between this device and the other end of a remote-in session.";
      };

      autoAcceptCast = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Start incoming Moonlight casts without a local approval prompt.";
      };

      idleTimeout = lib.mkOption {
        type = lib.types.ints.positive;
        default = 120;
        description = "Seconds without a connected client before a Sunshine session stops.";
      };

      capture = lib.mkOption {
        type = lib.types.enum [ "kms" "auto" "wlr" "portal" ];
        default = "kms";
        description = "Sunshine capture backend.";
      };

      output = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Optional Sunshine output name. Empty selects the only connected output automatically and opens wlr-chooser when multiple outputs are connected.";
      };
    };
  };

  config = {
    /* @option widget = "switch"; label = "Enable nix-connect"; group = "Service"; */
    ci.nixConnect.enable = true;

    /* @option widget = "switch"; label = "Install the CLI"; group = "Service"; */
    ci.nixConnect.cli = true;

    /* @option widget = "switch"; label = "Install the GUI"; group = "Service"; advanced = true; */
    ci.nixConnect.gui = false;

    /* @option widget = "spin"; label = "Information port"; group = "Network"; min = 1; max = 65535; */
    ci.nixConnect.infoPort = 5060;

    /* @option widget = "spin"; label = "Control port"; group = "Network"; min = 1; max = 65535; */
    ci.nixConnect.controlPort = 5061;

    /* @option widget = "switch"; label = "Open the firewall"; group = "Network"; description = "Opens both ports on ci.network.interface."; */
    ci.nixConnect.openFirewall = true;

    /* @option widget = "switch"; label = "Detect the LAN automatically"; group = "Discovery"; */
    ci.nixConnect.discovery.auto = true;

    /* @option widget = "list"; label = "Discovery ranges"; group = "Discovery"; itemLabel = "CIDR"; addLabel = "Add range"; visibleWhen.path = "ci.nixConnect.discovery.auto"; visibleWhen.equals = false; */
    ci.nixConnect.discovery.ranges = [ ];

    /* @option widget = "spin"; label = "Discovery interval"; group = "Discovery"; min = 10; max = 3600; unit = "s"; */
    ci.nixConnect.discovery.interval = 60;

    /* @option widget = "spin"; label = "Probe timeout"; group = "Discovery"; advanced = true; min = 1; unit = "s"; */
    ci.nixConnect.discovery.timeout = 2;

    /* @option widget = "spin"; label = "Discovery workers"; group = "Discovery"; advanced = true; min = 1; */
    ci.nixConnect.discovery.workers = 64;

    /* @option widget = "list"; label = "Trusted networks"; group = "Discovery"; advanced = true; itemLabel = "CIDR"; addLabel = "Add network"; */
    ci.nixConnect.trustedNetworks = [ ];

    /* @option widget = "text"; label = "Public IP URL"; group = "Discovery"; advanced = true; */
    ci.nixConnect.publicIpUrl = "";

    /* @option widget = "switch"; label = "Magic rollback"; group = "Rollback"; */
    ci.nixConnect.magicRollback.enable = true;

    /* @option widget = "dropdown"; choices = [ "automatic" "manual" ]; label = "Confirmation mode"; group = "Rollback"; */
    ci.nixConnect.magicRollback.mode = "automatic";

    /* @option widget = "spin"; label = "Automatic timeout"; group = "Rollback"; min = 10; unit = "s"; */
    ci.nixConnect.magicRollback.automaticTimeout = 60;

    /* @option widget = "spin"; label = "Manual timeout"; group = "Rollback"; min = 60; unit = "s"; */
    ci.nixConnect.magicRollback.manualTimeout = 600;

    /* @option widget = "text"; label = "Registration repository"; group = "Registration"; description = "Public git URL of this fork."; */
    ci.nixConnect.registration.repository = "";

    /* @option widget = "text"; label = "Registration branch"; group = "Registration"; */
    ci.nixConnect.registration.branch = "main";

    /* @option widget = "text"; label = "Registration host"; group = "Registration"; */
    ci.nixConnect.registration.host = "ciserver";

    /* @option widget = "switch"; label = "Remote sessions"; group = "Remote sessions"; description = "Allow other systems to remote into or cast to this device. Outbound remote-in and cast are always available."; */
    ci.nixConnect.remote.enable = false;

    /* @option widget = "switch"; label = "Remote clipboard"; group = "Remote sessions"; visibleWhen.path = "ci.nixConnect.remote.enable"; visibleWhen.equals = true; description = "Sync UTF-8 text between this device and the other end of a remote-in session."; */
    ci.nixConnect.remote.clipboard = true;

    /* @option widget = "switch"; label = "Auto-accept casts"; group = "Remote sessions"; visibleWhen.path = "ci.nixConnect.remote.enable"; visibleWhen.equals = true; description = "Start incoming Moonlight casts without a local approval prompt."; */
    ci.nixConnect.remote.autoAcceptCast = false;

    /* @option widget = "spin"; label = "Remote idle timeout"; group = "Remote sessions"; min = 10; max = 3600; unit = "s"; visibleWhen.path = "ci.nixConnect.remote.enable"; visibleWhen.equals = true; description = "Seconds without a connected client before a Sunshine session stops."; */
    ci.nixConnect.remote.idleTimeout = 120;

    /* @option widget = "dropdown"; label = "Remote capture"; group = "Remote sessions"; choices = [ "kms" "auto" "wlr" "portal" ]; visibleWhen.path = "ci.nixConnect.remote.enable"; visibleWhen.equals = true; description = "Sunshine capture backend. KMS captures any active display or TTY."; */
    ci.nixConnect.remote.capture = "kms";

    /* @option widget = "text"; label = "Remote display output"; group = "Remote sessions"; visibleWhen.path = "ci.nixConnect.remote.enable"; visibleWhen.equals = true; description = "Optional Sunshine output name. Empty selects the only connected output automatically and opens wlr-chooser when multiple outputs are connected."; */
    ci.nixConnect.remote.output = "";

    services.nix-connect = {
      enable = config.ci.nixConnect.enable;
      cli.enable = config.ci.nixConnect.cli;
      gui.enable = config.ci.nixConnect.gui;
      infoPort = config.ci.nixConnect.infoPort;
      controlPort = config.ci.nixConnect.controlPort;
      openFirewall = false;
      initialAccount = config.ci.adminUser;
      sshUser = config.ci.adminUser;
      sshPort = config.ci.ssh.port;
      members = [ config.ci.adminUser ];
      discovery = {
        auto = config.ci.nixConnect.discovery.auto;
        ranges = config.ci.nixConnect.discovery.ranges;
        interval = config.ci.nixConnect.discovery.interval;
        timeout = config.ci.nixConnect.discovery.timeout;
        workers = config.ci.nixConnect.discovery.workers;
      };
      trustedNetworks = config.ci.nixConnect.trustedNetworks;
      publicIpUrl = config.ci.nixConnect.publicIpUrl;
      magicRollback = {
        enable = config.ci.nixConnect.magicRollback.enable;
        mode = config.ci.nixConnect.magicRollback.mode;
        automaticTimeout = config.ci.nixConnect.magicRollback.automaticTimeout;
        manualTimeout = config.ci.nixConnect.magicRollback.manualTimeout;
      };
      registration = {
        repository = config.ci.nixConnect.registration.repository;
        branch = config.ci.nixConnect.registration.branch;
        host = config.ci.nixConnect.registration.host;
      };
      remote = {
        enable = config.ci.nixConnect.remote.enable;
        clipboard = config.ci.nixConnect.remote.clipboard;
        autoAcceptCast = config.ci.nixConnect.remote.autoAcceptCast;
        idleTimeout = config.ci.nixConnect.remote.idleTimeout;
        capture = config.ci.nixConnect.remote.capture;
        output = config.ci.nixConnect.remote.output;
      };
    };
  };
}
