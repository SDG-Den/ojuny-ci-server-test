/* @menu
   displayname = "Hydra";
   icon = "applications-development-symbolic";
   order = 60;
   description = "Hydra server and queue";
*/

{ config, lib, pkgs, ... }:

let
  staticEvaluatorToml = config.environment.etc."hydra/evaluator.toml".source;
  staticHydraConf = pkgs.writeText "hydra.conf" config.services.hydra.extraConfig;

  evaluatorMemoryScript = pkgs.writeShellApplication {
    name = "ojuny-hydra-evaluator-memory";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
    ];
    text = builtins.readFile ../scripts/evaluator-memory.sh;
  };

  derivedMode = config.ci.hydra.enable && config.ci.hydra.evaluatorMemory == 0;
in
{
  options.ci.hydra = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run Hydra on this host.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3000;
      description = "Hydra web port.";
    };

    bindAddress = lib.mkOption {
      type = lib.types.str;
      default = "0.0.0.0";
      description = "Address Hydra listens on.";
    };

    adminPasswordHash = lib.mkOption {
      type = lib.types.str;
      default = "!";
      description = "Argon2id password hash for the Hydra administrator. A locked value is the default.";
    };

    maxOutputSize = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 0;
      description = "Per-output NAR size limit in bytes. 0 disables the cap.";
    };

    minimumDiskFree = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 20;
      description = "Stop the queue runner when /nix/store free space drops below this many GiB.";
    };

    minimumDiskFreeEvaluator = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 10;
      description = "Stop the evaluator when /nix/store free space drops below this many GiB.";
    };

    useSubstitutes = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Allow Hydra to use substitutes.";
    };

    evaluatorMemory = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 0;
      description = "Evaluator memory per worker in MiB. 0 derives the worker count and per-worker limit from MemTotal at boot. A positive value sets evaluator_max_memory_size in the evaluator TOML and skips the derivation.";
    };
  };

  config = {
    /* @option widget = "switch"; label = "Enable Hydra"; group = "Hydra"; */
    ci.hydra.enable = true;

    /* @option widget = "spin"; label = "Port"; group = "Hydra"; min = 1; max = 65535; */
    ci.hydra.port = 3000;

    /* @option widget = "text"; label = "Bind address"; group = "Hydra"; advanced = true; */
    ci.hydra.bindAddress = "0.0.0.0";

    /* @option widget = "text"; label = "Admin password hash"; group = "Hydra"; advanced = true; description = "Argon2id hash. Use hydra-create-user to generate one."; */
    ci.hydra.adminPasswordHash = "!";

    /* @option widget = "spin"; label = "Max output size"; group = "Queue"; min = 0; unit = "bytes"; description = "0 disables the per-output cap."; */
    ci.hydra.maxOutputSize = 0;

    /* @option widget = "spin"; label = "Minimum disk free"; group = "Queue"; min = 0; unit = "GiB"; */
    ci.hydra.minimumDiskFree = 20;

    /* @option widget = "spin"; label = "Minimum disk free, evaluator"; group = "Queue"; min = 0; unit = "GiB"; */
    ci.hydra.minimumDiskFreeEvaluator = 10;

    /* @option widget = "switch"; label = "Use substitutes"; group = "Queue"; */
    ci.hydra.useSubstitutes = true;

    /* @option widget = "spin"; label = "Evaluator memory"; group = "Queue"; min = 0; unit = "MiB"; description = "Per-worker evaluator memory. 0 derives the worker count and per-worker limit from MemTotal at boot. A positive value is written to the evaluator TOML."; */
    ci.hydra.evaluatorMemory = 0;

    services.hydra = {
      enable = config.ci.hydra.enable;
      hydraURL = "http://${config.ci.hostName}:${toString config.ci.hydra.port}";
      notificationSender = "hydra@${config.ci.hostName}";
      port = config.ci.hydra.port;
      listenHost = config.ci.hydra.bindAddress;
      useSubstitutes = config.ci.hydra.useSubstitutes;
      minimumDiskFree = config.ci.hydra.minimumDiskFree;
      minimumDiskFreeEvaluator = config.ci.hydra.minimumDiskFreeEvaluator;
      maxServers = 10;
      maxSpareServers = 3;
      minSpareServers = 2;

      evaluatorSettings = {
        allow_import_from_derivation = true;
        max_concurrent_evals = 1;
      }
      // lib.optionalAttrs (config.ci.hydra.evaluatorMemory > 0) {
        evaluator_max_memory_size = config.ci.hydra.evaluatorMemory;
      };

      queueRunner = {
        grpc.address = "127.0.0.1";

        settings = {
          maxOutputSize = config.ci.hydra.maxOutputSize;
          maxSilentTime = 14400;
          maxUnsupportedTimeInS = 600;
          machineFreeFn = if config.ci.builder.maxJobs > 0 then "DynamicWithMaxJobLimit" else "Dynamic";
        };
      };
    };

    systemd.services.ojuny-hydra-evaluator-memory = lib.mkIf derivedMode {
      description = "Derive Hydra evaluator worker and memory settings from MemTotal";
      wantedBy = [ "multi-user.target" ];
      before = [ "hydra-evaluator.service" ];
      requiredBy = [ "hydra-evaluator.service" ];
      after = [ "hydra-init.service" ];
      requires = [ "hydra-init.service" ];
      restartTriggers = [
        staticEvaluatorToml
        staticHydraConf
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        RuntimeDirectory = "ojuny-ci";
        RuntimeDirectoryMode = "0755";
        RuntimeDirectoryPreserve = "yes";
        ExecStart = "${evaluatorMemoryScript}/bin/ojuny-hydra-evaluator-memory";
      };
      environment = {
        MEMINFO_FILE = "/proc/meminfo";
        STATIC_EVALUATOR_TOML = "${staticEvaluatorToml}";
        STATIC_HYDRA_CONF = "${staticHydraConf}";
        OUTPUT_EVALUATOR_TOML = "/run/ojuny-ci/evaluator.toml";
        OUTPUT_HYDRA_CONF = "/run/ojuny-ci/hydra.conf";
      };
    };

    systemd.services.hydra-evaluator = lib.mkIf derivedMode {
      environment.HYDRA_CONFIG = lib.mkForce "/run/ojuny-ci/hydra.conf";
      serviceConfig = {
        ExecStart = lib.mkForce (
          lib.escapeShellArgs [
            "@${lib.getExe config.services.hydra.evaluatorPackage}"
            "hydra-evaluator"
            "--config-path"
            "/run/ojuny-ci/evaluator.toml"
          ]
        );
        ExecStopPost = lib.mkForce (
          lib.escapeShellArgs [
            (lib.getExe config.services.hydra.evaluatorPackage)
            "--config-path"
            "/run/ojuny-ci/evaluator.toml"
            "--unlock"
          ]
        );
      };
    };

    services.postgresql.enable = config.ci.hydra.enable;
    services.postgresql.settings = lib.mkIf config.ci.hydra.enable {
      max_connections = 200;
      superuser_reserved_connections = 10;
    };
  };
}
