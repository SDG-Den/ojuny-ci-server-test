{
  pkgs,
  configuration,
  builderHost,
  jobsetsJson,
  apps,
  root,
  self,
  nixpkgs,
  inputs,
}:

let
  checkSrc = pkgs.runCommand "ojuny-check-src" { } ''
    mkdir -p $out
    cp ${root}/scripts/check-template.py $out/check-template.py
    cp ${root}/scripts/flake_structure.py $out/flake_structure.py
  '';

  primaryUserNested = import ../lib/primary-user.nix {
    lib = pkgs.lib;
    text = "users.users = { den = { }; };";
  };

  primaryUserDirect = import ../lib/primary-user.nix {
    lib = pkgs.lib;
    text = "users.users.den = { };";
  };

  primaryUserFallback = import ../lib/primary-user.nix {
    lib = pkgs.lib;
    text = "{ imports = [ ../nixos/users.nix ]; }";
  };

  groupNames = builtins.filter (
    name: builtins.isAttrs configuration.ci.jobs.${name} && (configuration.ci.jobs.${name} ? enable)
  ) (builtins.attrNames configuration.ci.jobs);

  builder = self.nixosConfigurations.ci-aarch64-builder.config;

  evaluatorMemoryHost =
    (self.nixosConfigurations.ci.extendModules {
      modules = [ { ci.hydra.evaluatorMemory = nixpkgs.lib.mkForce 8192; } ];
    }).config;

  checks = {
    settings-eval = pkgs.runCommand "check-settings" { } ''
      test -n "${configuration.ci.git.username}"
      test -n "${configuration.ci.hostName}"
      test -n "${configuration.ci.adminUser}"
      touch $out
    '';

    jobsets-schema =
      pkgs.runCommand "check-jobsets-schema"
        {
          nativeBuildInputs = [ pkgs.python3 ];
        }
        ''
          python3 ${./jobsets_schema.py} ${jobsetsJson} ${pkgs.writeText "groups.json" (builtins.toJSON groupNames)} "${
            if configuration.ci.jobs.useCiTargets then "1" else "0"
          }"
          touch $out
        '';

    storage-assertions =
      pkgs.runCommand "check-storage-assertions"
        {
          nativeBuildInputs = [ pkgs.python3 ];
        }
        ''
          python3 ${./storage_assertions.py} ${pkgs.writeText "mounts.json" (builtins.toJSON configuration.ci.storage.mounts)}
          touch $out
        '';

    options-coverage =
      pkgs.runCommand "check-options-coverage"
        {
          nativeBuildInputs = [ pkgs.python3 ];
        }
        ''
          python3 ${./options_coverage.py} ${../modules} ${../nixos}
          touch $out
        '';

    template =
      pkgs.runCommand "check-template-static"
        {
          nativeBuildInputs = [ pkgs.python3 ];
        }
        ''
          python3 ${checkSrc}/check-template.py --root ${root} --static
          touch $out
        '';

    compiler-builder =
      pkgs.runCommand "check-compiler-builder"
        {
          nativeBuildInputs = [
            pkgs.python3
            pkgs.bash
            pkgs.coreutils
            pkgs.git
          ];
        }
        ''
          cd ${root}
          python3 tests/compiler-builder/test_compiler_builder.py -v
          touch $out
        '';

    installer-ownership =
      pkgs.runCommand "check-installer-ownership"
        {
          nativeBuildInputs = [ pkgs.python3 ];
        }
        ''
          python3 ${./installer_ownership.py} ${root}
          touch $out
        '';

    primary-user = pkgs.runCommand "check-primary-user" { } ''
      test "${primaryUserNested}" = "den"
      test "${primaryUserDirect}" = "den"
      test "${primaryUserFallback}" = "admin"
      touch $out
    '';

    web-gui = pkgs.runCommand "check-web-gui" { } ''
      test "${if configuration.ci.webGui.enable then "1" else "0"}" = "1"
      test -n "${configuration.services.nix-web-gui.flakePath}"
      test -n "${configuration.services.nix-web-gui.pamService}"
      touch $out
    '';

    web-gui-terminald =
      assert builtins.elem "nix-web-gui-terminald.service"
        configuration.systemd.services.nix-web-gui.wants;
      assert builtins.elem "nix-web-gui-terminald.service"
        configuration.systemd.services.nix-web-gui.after;
      pkgs.runCommand "check-web-gui-terminald" { } ''
        test "${if configuration.services.nix-web-gui.terminald.enable then "1" else "0"}" = "1"
        test -n "${configuration.systemd.services.nix-web-gui-terminald.serviceConfig.ExecStart}"
        grep -Fq -- "--terminald-socket ${configuration.services.nix-web-gui.terminald.socket}" ${pkgs.writeText "web-gui-exec" configuration.systemd.services.nix-web-gui.serviceConfig.ExecStart}
        touch $out
      '';

    nix-connect = pkgs.runCommand "check-nix-connect" { } ''
      test "${if configuration.ci.nixConnect.enable then "1" else "0"}" = "1"
      test "${configuration.services.nix-connect.initialAccount}" = "${configuration.ci.adminUser}"
      test -n "${configuration.services.nix-connect.package.name}"
      touch $out
    '';

    qemu-guest = pkgs.runCommand "check-qemu-guest" { } ''
      test "${if configuration.services.qemuGuest.enable then "1" else "0"}" = "1"
      test "${configuration.systemd.services.qemu-guest-agent.unitConfig.ConditionPathExists}" = "/dev/virtio-ports/org.qemu.guest_agent.0"
      touch $out
    '';

    hydra-db = pkgs.runCommand "check-hydra-db" { } ''
      test "${toString configuration.services.postgresql.settings.max_connections}" = "200"
      test "${toString configuration.services.hydra.maxServers}" = "10"
      touch $out
    '';

    store-heal = pkgs.runCommand "check-store-heal" { } ''
      test -n "${configuration.systemd.services.nix-store-heal.serviceConfig.ExecStart}"
      case "${configuration.systemd.services.nix-store-heal.serviceConfig.ExecStart}" in
        *"-24h"*) ;;
        *) echo "store heal must default to a 24 hour journal window" >&2; exit 1 ;;
      esac
      test "${configuration.systemd.timers.nix-store-heal.timerConfig.OnCalendar}" = "*:0/10"
      test "${
        if builtins.elem "timers.target" configuration.systemd.timers.nix-store-heal.wantedBy then
          "1"
        else
          "0"
      }" = "1"
      test "${
        if configuration.systemd.timers.nix-store-heal.timerConfig.Persistent or false then "1" else "0"
      }" = "0"
      ${pkgs.gnugrep}/bin/grep -Fq -- "find /nix/store -maxdepth 1 -type f -size 0" ${root}/nixos/store-heal.nix
      ${pkgs.gnugrep}/bin/grep -Fq -- "EvaluationErrors" ${root}/nixos/store-heal.nix
      ${pkgs.gnugrep}/bin/grep -Fq -- "nix-store --query --roots" ${root}/nixos/store-heal.nix
      ${pkgs.gnugrep}/bin/grep -Fq -- "status=2" ${root}/nixos/store-heal.nix
      test "${configuration.systemd.timers.nix-store-verify.timerConfig.OnCalendar}" = "daily"
      test "${
        if configuration.systemd.timers.nix-store-verify.timerConfig.Persistent or false then "1" else "0"
      }" = "0"
      case "${configuration.systemd.services.nix-store-verify.serviceConfig.ExecStart}" in
        *"--check-contents"*) echo "the daily verify must not hash the store" >&2; exit 1 ;;
        *"--verify"*) ;;
        *) echo "verify unit is missing --verify" >&2; exit 1 ;;
      esac
      test "${configuration.systemd.services.hydra-evaluator.unitConfig.OnFailure}" = "nix-store-heal.service"
      test "${configuration.systemd.services.hydra-queue-runner.unitConfig.OnFailure}" = "nix-store-heal.service"
      touch $out
    '';

    evaluator-memory =
      pkgs.runCommand "check-evaluator-memory"
        {
          nativeBuildInputs = [
            pkgs.coreutils
            pkgs.gnugrep
          ];
        }
        ''
          test "${configuration.systemd.services.ojuny-hydra-evaluator-memory.serviceConfig.Type}" = "oneshot"
          test "${toString configuration.systemd.services.ojuny-hydra-evaluator-memory.serviceConfig.RemainAfterExit}" = "1"
          test "${builtins.concatStringsSep " " configuration.systemd.services.ojuny-hydra-evaluator-memory.before}" = "hydra-evaluator.service"
          test "${configuration.systemd.services.ojuny-hydra-evaluator-memory.environment.OUTPUT_EVALUATOR_TOML}" = "/run/ojuny-ci/evaluator.toml"
          test "${configuration.systemd.services.ojuny-hydra-evaluator-memory.environment.OUTPUT_HYDRA_CONF}" = "/run/ojuny-ci/hydra.conf"
          test "${configuration.systemd.services.hydra-evaluator.environment.HYDRA_CONFIG}" = "/run/ojuny-ci/hydra.conf"
          case "${configuration.systemd.services.hydra-evaluator.serviceConfig.ExecStart}" in
            *"--config-path /run/ojuny-ci/evaluator.toml"*) ;;
            *) echo "hydra-evaluator must read /run/ojuny-ci/evaluator.toml" >&2; exit 1 ;;
          esac
          case "${configuration.systemd.services.hydra-evaluator.serviceConfig.ExecStopPost}" in
            *"/run/ojuny-ci/evaluator.toml"*) ;;
            *) echo "hydra-evaluator ExecStopPost must read /run/ojuny-ci/evaluator.toml" >&2; exit 1 ;;
          esac

          grep -Fq 'max_concurrent_evals' ${root}/scripts/evaluator-memory.sh

          generated=$(mktemp -d)
          printf 'MemTotal: %s kB\n' $((96 * 1024 * 1024)) > "$generated/meminfo"
          MEMINFO_FILE="$generated/meminfo" \
            STATIC_EVALUATOR_TOML=${configuration.environment.etc."hydra/evaluator.toml".source} \
            STATIC_HYDRA_CONF=${pkgs.writeText "hydra.conf" configuration.services.hydra.extraConfig} \
            OUTPUT_EVALUATOR_TOML="$generated/evaluator.toml" \
            OUTPUT_HYDRA_CONF="$generated/hydra.conf" \
            ${configuration.systemd.services.ojuny-hydra-evaluator-memory.serviceConfig.ExecStart}
          grep -qx 'evaluator_workers = 4' "$generated/evaluator.toml"
          grep -qx 'evaluator_max_memory_size = 12288' "$generated/evaluator.toml"
          grep -qx 'allow_import_from_derivation = true' "$generated/evaluator.toml"
          grep -qx 'max_concurrent_evals = 1' "$generated/evaluator.toml"
          if grep -qE '^[[:space:]]*(evaluator_workers|evaluator_max_memory_size)[[:space:]]*=' "$generated/hydra.conf"; then
            echo "derived evaluator settings must be in evaluator.toml, not hydra.conf" >&2
            exit 1
          fi

          test "${toString evaluatorMemoryHost.services.hydra.evaluatorSettings.evaluator_max_memory_size}" = "8192"
          grep -qx 'evaluator_max_memory_size = 8192' ${
            evaluatorMemoryHost.environment.etc."hydra/evaluator.toml".source
          }
          test "${
            if evaluatorMemoryHost.systemd.services ? ojuny-hydra-evaluator-memory then "1" else "0"
          }" = "0"
          touch $out
        '';

    queue-reaper =
      let
        scripts = builtins.filter (
          package:
          builtins.elem package.name [
            "ojuny-hydra-queue-reaper"
            "ojuny-hydra-force-eval"
            "ojuny-hydra-force-all"
            "ojuny-hydra-queue-health"
          ]
        ) configuration.environment.systemPackages;
        forceEval = builtins.head (
          builtins.filter (package: package.name == "ojuny-hydra-force-eval") scripts
        );
      in
      pkgs.runCommand "check-queue-reaper" { } ''
        test -n "${configuration.systemd.services.ojuny-hydra-queue-reaper.serviceConfig.ExecStart}"
        test "${configuration.systemd.timers.ojuny-hydra-queue-reaper.timerConfig.OnCalendar}" = "hourly"
        test "${
          if builtins.elem "timers.target" configuration.systemd.timers.ojuny-hydra-queue-reaper.wantedBy then
            "1"
          else
            "0"
        }" = "1"
        echo ${builtins.concatStringsSep " " scripts} >/dev/null
        force_eval_status=0
        ${forceEval}/bin/ojuny-hydra-force-eval >usage.txt 2>&1 || force_eval_status=$?
        if [ "$force_eval_status" -ne 1 ]; then
          echo "force-eval without a jobset must exit 1, got $force_eval_status" >&2
          exit 1
        fi
        ${pkgs.gnugrep}/bin/grep -Fq -- "usage: ojuny-hydra-force-eval" usage.txt
        ${pkgs.gnugrep}/bin/grep -Fq -- "finished = 0" ${root}/nixos/hydra-queue.nix
        ${pkgs.gnugrep}/bin/grep -Fq -- "isCurrent = 0" ${root}/nixos/hydra-queue.nix
        ${pkgs.gnugrep}/bin/grep -Fq -- "buildStatus = 4" ${root}/nixos/hydra-queue.nix
        ${pkgs.gnugrep}/bin/grep -Fq -- "forceEval = true" ${root}/nixos/hydra-queue.nix
        ${pkgs.gnugrep}/bin/grep -Fq -- "ojuny-hydra-force-all" ${root}/nixos/hydra-queue.nix
        ${pkgs.gnugrep}/bin/grep -Fq -- "isCachedBuild = 0" ${root}/nixos/hydra-queue.nix
        ${pkgs.gnugrep}/bin/grep -Fq -- "FailedPaths" ${root}/nixos/hydra-queue.nix
        ${pkgs.gnugrep}/bin/grep -Fq -- "* 3600" ${root}/nixos/hydra-queue.nix
        ${pkgs.gnugrep}/bin/grep -Fq -- "stale queued builds" ${root}/nixos/hydra-queue.nix
        touch $out
      '';

    aarch64-builder =
      if pkgs.stdenv.hostPlatform.isx86_64 then
        pkgs.runCommand "check-aarch64-builder" { } ''
          test "${builder.nixpkgs.hostPlatform.system}" = "aarch64-linux"
          test "${if builder.services.hydra-builder.enable then "1" else "0"}" = "1"
          test "${builtins.concatStringsSep " " builder.services.hydra-builder.settings.systems}" = "aarch64-linux"
          test "${builtins.concatStringsSep " " builder.services.hydra-builder.settings.supportedFeatures}" = ""
          test "${
            if builtins.elem "kvm" builder.services.hydra-builder.settings.supportedFeatures then "1" else "0"
          }" = "0"
          test "${builder.services.hydra-builder.queueRunnerAddr}" = "http://10.0.2.2:50051"
          test "${if builder.networking.useDHCP then "1" else "0"}" = "0"
          test "${builder.networking.interfaces.eth0.name}" = "eth0"
          test "${(builtins.head builder.networking.interfaces.eth0.ipv4.addresses).address}" = "10.0.2.15"
          test "${toString (builtins.head builder.networking.interfaces.eth0.ipv4.addresses).prefixLength}" = "24"
          test "${builder.networking.defaultGateway.address}" = "10.0.2.2"
          test "${builder.networking.defaultGateway.interface}" = "eth0"
          test "${builtins.concatStringsSep " " builder.networking.nameservers}" = "10.0.2.3"
          test "${builtins.concatStringsSep " " builder.systemd.services."network-addresses-eth0".bindsTo}" = ""
          test "${builtins.concatStringsSep " " builder.systemd.services."network-addresses-eth0".after}" = "network-pre.target"
          test "${builtins.concatStringsSep " " builder.systemd.services."network-addresses-eth0".before}" = "network-online.target"
          test "${builtins.concatStringsSep " " builder.systemd.services."network-addresses-eth0".wantedBy}" = "network-online.target"
          test "${builder.virtualisation.host.pkgs.stdenv.hostPlatform.system}" = "x86_64-linux"
          test "${if builder.virtualisation.writableStoreUseTmpfs then "1" else "0"}" = "0"
          test "${builder.systemd.settings.Manager.RuntimeWatchdogSec}" = "1min"
          test "${if builtins.elem "-device" builder.virtualisation.qemu.options then "1" else "0"}" = "1"
          test "${if builtins.elem "i6300esb" builder.virtualisation.qemu.options then "1" else "0"}" = "1"
          test "${if builtins.elem "-watchdog-action" builder.virtualisation.qemu.options then "1" else "0"}" = "1"
          test "${if builtins.elem "reset" builder.virtualisation.qemu.options then "1" else "0"}" = "1"
          test "${if builtins.elem "i6300esb" builder.boot.kernelModules then "1" else "0"}" = "1"
          test -n "${builtins.unsafeDiscardStringContext builder.system.build.vm.drvPath}"
          test "${configuration.services.hydra.queueRunner.grpc.address}" = "127.0.0.1"
          test "${configuration.services.hydra-builder.queueRunnerAddr}" = "http://127.0.0.1:50051"
          test "${builtins.concatStringsSep " " configuration.services.hydra-builder.settings.systems}" = "x86_64-linux"
          test "${builtins.concatStringsSep " " builderHost.services.hydra-builder.settings.systems}" = "x86_64-linux"
          test "${builtins.concatStringsSep " " configuration.boot.binfmt.emulatedSystems}" = "aarch64-linux"
          test "${
            if builtins.hasAttr "aarch64-linux" configuration.boot.binfmt.registrations then "1" else "0"
          }" = "1"
          test "${
            if builtins.elem "aarch64-linux" configuration.nix.settings.extra-platforms then "1" else "0"
          }" = "1"
          test "${if configuration.systemd.services ? ci-aarch64-builder then "1" else "0"}" = "0"
          test "${
            if builtins.elem "multi-user.target" builderHost.systemd.services.ci-aarch64-builder.wantedBy then
              "1"
            else
              "0"
          }" = "1"
          test "${builtins.concatStringsSep " " builderHost.systemd.services.ci-aarch64-builder.wants}" = "network-online.target"
          case " ${builtins.concatStringsSep " " builderHost.systemd.services.ci-aarch64-builder.after} " in
            *" network-online.target "*) ;;
            *) echo "the aarch64 builder unit must start after the network" >&2; exit 1 ;;
          esac
          case " ${builtins.concatStringsSep " " builderHost.systemd.services.ci-aarch64-builder.after} " in
            *" hydra-queue-runner.service "*) ;;
            *) echo "the aarch64 builder unit must start after the queue runner" >&2; exit 1 ;;
          esac
          test "${builderHost.systemd.services.ci-aarch64-builder.serviceConfig.User}" = "ci-aarch64-builder"
          test "${builderHost.systemd.services.ci-aarch64-builder.serviceConfig.Group}" = "ci-aarch64-builder"
          test "${builderHost.systemd.services.ci-aarch64-builder.serviceConfig.StateDirectory}" = "ci-aarch64-builder"
          test "${builderHost.systemd.services.ci-aarch64-builder.serviceConfig.StateDirectoryMode}" = "0750"
          test "${builderHost.systemd.services.ci-aarch64-builder.serviceConfig.Restart}" = "always"
          test "${builtins.concatStringsSep " " builderHost.systemd.services.ci-aarch64-builder.serviceConfig.Environment}" = "NIX_DISK_IMAGE=/var/lib/ci-aarch64-builder/nixos.qcow2"
          test "${builderHost.systemd.services.ci-aarch64-builder.serviceConfig.CPUQuota}" = "400%"
          test "${builderHost.systemd.services.ci-aarch64-builder.serviceConfig.MemoryMax}" = "9216M"
          test "${toString builderHost.systemd.services.ci-aarch64-builder.serviceConfig.Nice}" = "10"
          case "${builtins.unsafeDiscardStringContext builderHost.systemd.services.ci-aarch64-builder.serviceConfig.ExecStart}" in
            *"/bin/run-ci-aarch64-builder-vm") ;;
            *) echo "the aarch64 builder systemd unit does not run the generated VM" >&2; exit 1 ;;
          esac
          test -n "${builderHost.systemd.services.ojuny-aarch64-builder-health.serviceConfig.ExecStart}"
          test "${builderHost.systemd.timers.ojuny-aarch64-builder-health.timerConfig.OnUnitActiveSec}" = "5min"
          test "${
            if builtins.elem "timers.target" builderHost.systemd.timers.ojuny-aarch64-builder-health.wantedBy then
              "1"
            else
              "0"
          }" = "1"
          touch $out
        ''
      else
        pkgs.runCommand "check-aarch64-builder-unavailable" { } ''
          touch $out
        '';

    theme =
      assert
        builtins.match ".*sudo ojuny rebuild.*"
          configuration.environment.etc."nix-settings-gui/integration.json".text != null;
      assert
        builtins.match ".*ojuny-login-splash.*"
          configuration.environment.etc."nix-settings-gui/integration.json".text == null;
      pkgs.runCommand "check-theme" { } ''
        test "${configuration.ci.webGui.theme}" = "tokyo-night-storm"
        test "${configuration.services.nix-web-gui.theme}" = "${configuration.ci.webGui.theme}"
        case "${configuration.stylix.base16Scheme}" in
          *"/base16/${configuration.ci.webGui.theme}.yaml") ;;
          *) echo "stylix palette does not match the web theme" >&2; exit 1 ;;
        esac
        touch $out
      '';

    deployment-apps = pkgs.runCommand "check-deployment-apps" { } ''
      test -x ${apps.prepare-repo.program}
      test -x ${apps.regenerate-hardware.program}
      touch $out
    '';

    ojuny-cli =
      let
        ojuny = builtins.head (
          builtins.filter (
            package: (package.pname or "") == "ojuny-cli"
          ) configuration.environment.systemPackages
        );
      in
      pkgs.runCommand "check-ojuny-cli" { } ''
        export HOME="$(mktemp -d)"
        test -x ${ojuny}/bin/ojuny
        ${ojuny}/bin/ojuny --version
        ${ojuny}/bin/ojuny rebuild --help
        touch $out
      '';

    web-settings-hidden = pkgs.runCommand "check-web-settings-hidden" { } ''
      if grep -R "Enable web settings" ${root}/nixos ${root}/modules; then
        echo "the web settings enable switch must stay hidden" >&2
        exit 1
      fi
      touch $out
    '';
  };
in
checks
// {
  default = pkgs.runCommand "check-default" { } ''
    echo ${checks.settings-eval} >/dev/null
    echo ${checks.jobsets-schema} >/dev/null
    echo ${checks.storage-assertions} >/dev/null
    echo ${checks.options-coverage} >/dev/null
    echo ${checks.template} >/dev/null
    echo ${checks.installer-ownership} >/dev/null
    echo ${checks.primary-user} >/dev/null
    echo ${checks.web-gui} >/dev/null
    echo ${checks.nix-connect} >/dev/null
    echo ${checks.qemu-guest} >/dev/null
    echo ${checks.hydra-db} >/dev/null
    echo ${checks.store-heal} >/dev/null
    echo ${checks.evaluator-memory} >/dev/null
    echo ${checks.aarch64-builder} >/dev/null
    echo ${checks.theme} >/dev/null
    echo ${checks.deployment-apps} >/dev/null
    echo ${checks.ojuny-cli} >/dev/null
    echo ${checks.web-settings-hidden} >/dev/null
    touch $out
  '';
}
