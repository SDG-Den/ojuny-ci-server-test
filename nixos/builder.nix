/* @menu
   displayname = "Builder";
   icon = "cpu-symbolic";
   order = 80;
   description = "Local Hydra builder and its admission thresholds";
*/

{ config, lib, ... }:

{
  options.ci.builder = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run the local Hydra builder.";
    };

    buildCores = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 0;
      description = "Cores made available to each build. 0 uses all local cores.";
    };

    maxJobs = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 0;
      description = "Optional concurrent job cap. 0 uses dynamic PSI scheduling.";
    };

    speedFactor = lib.mkOption {
      type = lib.types.float;
      default = 1.0;
      description = "Relative builder speed.";
    };

    cpuPsiThreshold = lib.mkOption {
      type = lib.types.float;
      default = 75.0;
      description = "CPU PSI over the last 10 seconds at which jobs stop being admitted.";
    };

    memPsiThreshold = lib.mkOption {
      type = lib.types.float;
      default = 80.0;
      description = "Memory PSI over the last 10 seconds at which jobs stop being admitted.";
    };

    load1Threshold = lib.mkOption {
      type = lib.types.float;
      default = 8.0;
      description = "Load1 fallback threshold when PSI is unavailable.";
    };

    buildDirAvailThreshold = lib.mkOption {
      type = lib.types.float;
      default = 10.0;
      description = "Free percentage of the build directory below which jobs stop being admitted.";
    };

    storeAvailThreshold = lib.mkOption {
      type = lib.types.float;
      default = 10.0;
      description = "Free percentage of the Nix store below which jobs stop being admitted.";
    };

    systems = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.str);
      default = null;
      description = "Systems this builder advertises. Null reads them from Nix.";
    };

    supportedFeatures = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.str);
      default = null;
      description = "Features this builder advertises. Null reads them from Nix.";
    };
  };

  config = {
    /* @option widget = "switch"; label = "Enable the local builder"; group = "Builder"; */
    ci.builder.enable = true;

    /* @option widget = "spin"; label = "Cores per build"; group = "Builder"; min = 0; max = 1024; description = "0 uses every local core."; */
    ci.builder.buildCores = 0;

    /* @option widget = "spin"; label = "Concurrent job cap"; group = "Builder"; min = 0; max = 1024; description = "0 uses dynamic PSI scheduling."; */
    ci.builder.maxJobs = 0;

    /* @option widget = "spin"; label = "Speed factor"; group = "Builder"; min = 0; step = 0.1; */
    ci.builder.speedFactor = 1.0;

    /* @option widget = "spin"; label = "CPU pressure threshold"; group = "Admission"; min = 0; max = 100; unit = "%"; */
    ci.builder.cpuPsiThreshold = 75.0;

    /* @option widget = "spin"; label = "Memory pressure threshold"; group = "Admission"; min = 0; max = 100; unit = "%"; */
    ci.builder.memPsiThreshold = 80.0;

    /* @option widget = "spin"; label = "Load1 fallback"; group = "Admission"; min = 0; step = 0.1; description = "Used only when PSI is unavailable."; */
    ci.builder.load1Threshold = 8.0;

    /* @option widget = "spin"; label = "Build directory free floor"; group = "Admission"; min = 0; max = 100; unit = "%"; */
    ci.builder.buildDirAvailThreshold = 10.0;

    /* @option widget = "spin"; label = "Store free floor"; group = "Admission"; min = 0; max = 100; unit = "%"; */
    ci.builder.storeAvailThreshold = 10.0;

    /* @option widget = "list"; label = "Systems"; group = "Builder"; nullable = true; itemLabel = "System"; addLabel = "Add system"; description = "Empty reads the systems from Nix."; */
    ci.builder.systems = null;

    /* @option widget = "list"; label = "Features"; group = "Builder"; nullable = true; itemLabel = "Feature"; addLabel = "Add feature"; description = "Empty reads the features from Nix."; */
    ci.builder.supportedFeatures = null;

    services.hydra-builder = {
      enable = config.ci.hydra.enable && config.ci.builder.enable;
      queueRunnerAddr = "http://127.0.0.1:${toString config.services.hydra.queueRunner.grpc.port}";

      settings = {
        buildCores = config.ci.builder.buildCores;
        maxJobs =
          if config.ci.builder.maxJobs > 0 then
            config.ci.builder.maxJobs
          else
            65535;
        speedFactor = config.ci.builder.speedFactor;
        cpuPsiThreshold = config.ci.builder.cpuPsiThreshold;
        memPsiThreshold = config.ci.builder.memPsiThreshold;
        load1Threshold = config.ci.builder.load1Threshold;
        buildDirAvailThreshold = config.ci.builder.buildDirAvailThreshold;
        storeAvailThreshold = config.ci.builder.storeAvailThreshold;
        systems =
          if config.ci.jobs.systems.aarch64.enable then
            config.ci.builder.systems
          else
            [ "x86_64-linux" ];
        supportedFeatures = config.ci.builder.supportedFeatures;
      };
    };
  };
}
