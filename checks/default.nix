{
  pkgs,
  configuration,
  jobsetsJson,
  hydraJobs,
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
          python3 ${./jobsets_schema.py} ${jobsetsJson} ${pkgs.writeText "groups.json" (builtins.toJSON groupNames)}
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
      test "${configuration.systemd.timers.nix-store-heal.timerConfig.OnCalendar}" = "*:0/10"
      test "${
        if configuration.systemd.timers.nix-store-heal.timerConfig.Persistent or false then "1" else "0"
      }" = "0"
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

    hydra-jobs = pkgs.runCommand "check-hydra-jobs" { } ''
      test "${builtins.concatStringsSep "," (builtins.attrNames hydraJobs)}" = "x86_64-linux"
      test "${if hydraJobs.x86_64-linux ? full then "1" else "0"}" = "1"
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
// import ../tests/light-nix/checks.nix {
  inherit
    pkgs
    configuration
    self
    nixpkgs
    inputs
    hydraJobs
    root
    ;
}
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
    echo ${checks.theme} >/dev/null
    echo ${checks.deployment-apps} >/dev/null
    echo ${checks.hydra-jobs} >/dev/null
    echo ${checks.ojuny-cli} >/dev/null
    echo ${checks.web-settings-hidden} >/dev/null
    touch $out
  '';
}
