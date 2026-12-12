/* @menu
   displayname = "Web UI settings";
   icon = "web-browser-symbolic";
   order = 90;
   description = "Browser settings editor, listener and access";
*/

{ config, lib, pkgs, ... }:

let
  repoPath = config.ojuny.repoPath;
  home = config.users.users.${config.ci.adminUser}.home;
in
{
  options.ci.webGui = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run the nix-web-gui settings service.";
    };

    withOjunyWidgets = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Build with the Ojuny desktop widgets.";
    };

    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "0.0.0.0";
      description = "HTTP listener address.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8787;
      description = "HTTP listener port.";
    };

    allowRemote = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Allow a non-loopback listener. Requires a non-empty allowed group list.";
    };

    allowedGroups = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "wheel" ];
      description = "Device groups allowed to sign in.";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Open the listener port on ci.network.interface.";
    };

    flakePath = lib.mkOption {
      type = lib.types.str;
      default =
        if lib.hasPrefix "/" repoPath then repoPath else "${home}/${repoPath}";
      description = "Flake directory offered to a signed-in browser.";
    };

    startupPage = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Regex for the first menu selected after a flake opens.";
    };

    sessionTtlSeconds = lib.mkOption {
      type = lib.types.ints.positive;
      default = 43200;
      description = "Browser session lifetime.";
    };

    maxSessions = lib.mkOption {
      type = lib.types.ints.positive;
      default = 16;
      description = "Maximum live browser sessions.";
    };

    secureCookie = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Always set the Secure flag on the session cookie. Use behind TLS.";
    };

    theme = lib.mkOption {
      type = lib.types.str;
      default = "tokyo-night-storm";
      description = "base16 scheme name from pkgs.base16-schemes, without the .yaml suffix. Stylix and the web GUI both use it.";
    };
  };

  config = {
    /* @option widget = "switch"; label = "Ojuny desktop widgets"; group = "Web settings"; advanced = true; */
    ci.webGui.withOjunyWidgets = false;

    /* @option widget = "text"; label = "Listen address"; group = "Listener"; */
    ci.webGui.listenAddress = "0.0.0.0";

    /* @option widget = "spin"; label = "Port"; group = "Listener"; min = 1; max = 65535; */
    ci.webGui.port = 8787;

    /* @option widget = "switch"; label = "Allow remote access"; group = "Access"; */
    ci.webGui.allowRemote = true;

    /* @option widget = "list"; label = "Allowed groups"; group = "Access"; itemLabel = "Group"; addLabel = "Add group"; */
    ci.webGui.allowedGroups = [ "wheel" ];

    /* @option widget = "switch"; label = "Open the firewall"; group = "Access"; description = "Opens the port on ci.network.interface."; */
    ci.webGui.openFirewall = true;

    /* @option widget = "text"; label = "Flake path"; group = "Flake"; placeholder = "Leave empty for the primary user's repo path"; */
    ci.webGui.flakePath = "";

    /* @option widget = "text"; label = "Startup page"; group = "Flake"; nullable = true; */
    ci.webGui.startupPage = null;

    /* @option widget = "spin"; label = "Session lifetime"; group = "Sessions"; min = 60; unit = "s"; */
    ci.webGui.sessionTtlSeconds = 43200;

    /* @option widget = "spin"; label = "Maximum sessions"; group = "Sessions"; min = 1; max = 128; */
    ci.webGui.maxSessions = 16;

    /* @option widget = "switch"; label = "Secure cookie"; group = "Sessions"; description = "Use behind a TLS proxy."; */
    ci.webGui.secureCookie = false;

    /* @option widget = "theme"; label = "Theme"; group = "Appearance"; description = "Base16 palette used by Stylix and the web GUI."; */
    ci.webGui.theme = "tokyo-night-storm";

    stylix.enable = true;
    stylix.enableReleaseChecks = false;
    stylix.polarity = "dark";
    stylix.autoEnable = false;
    stylix.targets.console.enable = false;

    environment.etc."nix-settings-gui/integration.json".text = builtins.toJSON {
      rebuild_command = "sudo ojuny rebuild";
      environment_reload_command = "";
      show_splash_on_reload = false;
      splash_start_command = "";
      splash_end_command = "";
    };

    services.nix-web-gui = {
      enable = config.ci.webGui.enable;
      withOjunyWidgets = config.ci.webGui.withOjunyWidgets;
      listenAddress = config.ci.webGui.listenAddress;
      port = config.ci.webGui.port;
      allowRemote = config.ci.webGui.allowRemote;
      allowedGroups = config.ci.webGui.allowedGroups;
      openFirewall = false;
      flakePath =
        if config.ci.webGui.flakePath != "" then
          config.ci.webGui.flakePath
        else if lib.hasPrefix "/" repoPath then
          repoPath
        else
          "${home}/${repoPath}";
      startupPage = config.ci.webGui.startupPage;
      sessionTtlSeconds = config.ci.webGui.sessionTtlSeconds;
      maxSessions = config.ci.webGui.maxSessions;
      secureCookie = config.ci.webGui.secureCookie;
    };
  };
}
