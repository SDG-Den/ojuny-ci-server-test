/*
  @menu
  displayname = "Jobs";
  icon = "view-list-symbolic";
  order = 70;
  description = "Declarative CI targets";
*/

{
  config,
  lib,
  pkgs,
  ...
}:

let
  jobsets = import ../lib/jobsets.nix {
    lib = pkgs.lib;
    ci = config.ci;
  };

  jobsetsJson = pkgs.writeText "ojuny-jobsets.json" (builtins.toJSON jobsets);

  hydraPackage = config.services.hydra.package;
  postgresqlPackage = config.services.postgresql.package;
in
{
  options.ci.jobs = {
    build = {
      enable = pkgs.lib.mkEnableOption "the build target";
    };
    checks = {
      enable = pkgs.lib.mkEnableOption "the checks target";
    };
    vmTests = {
      enable = pkgs.lib.mkEnableOption "the VM test target";
    };
    isos = {
      enable = pkgs.lib.mkEnableOption "the ISO build target";
    };
    persistentImage = {
      enable = pkgs.lib.mkEnableOption "the persistent image target";
    };
    reproducibility = {
      enable = pkgs.lib.mkEnableOption "the reproducibility target";
    };
    acceptance = {
      enable = pkgs.lib.mkEnableOption "the acceptance target";
    };
    installReport = {
      enable = pkgs.lib.mkEnableOption "the install report target";
    };

    systems = {
      x86_64 = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Create the x86_64 jobsets for every enabled target.";
        };
      };
      aarch64 = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Create the aarch64 jobsets for every enabled target and run the aarch64 builder VM.";
        };
      };
    };

    useCiTargets = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Point each target jobset at the ci/<target> flake in the repository. Turn off only for a repository that has not been migrated to the ci/ layout.";
    };

    disabledRepositories = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "ojuny-pentest-server" ];
      description = "Repository names filtered out of every target. The standard list keeps the entry, so it returns when the repository has a flake.";
    };

    extraRepositories = lib.mkOption {
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            name = lib.mkOption {
              type = lib.types.str;
              description = "Repository name used in the jobset name.";
            };

            url = lib.mkOption {
              type = lib.types.str;
              description = "Flake ref or git URL, for example github:me/ojuny-template.";
            };

            ref = lib.mkOption {
              type = lib.types.str;
              default = "";
              description = "Branch or revision. Appended to github:, gitlab: and sourcehut: refs; passed as ?ref= otherwise.";
            };

            dir = lib.mkOption {
              type = lib.types.str;
              default = "";
              description = "Subdirectory inside a monorepo flake, passed as ?dir=.";
            };

            groups = lib.mkOption {
              type = lib.types.str;
              default = "checks";
              description = "Space-separated job groups, for example \"checks vmTests\".";
            };
          };
        }
      );
      default = [ ];
      description = "Repositories outside the standard Ojuny set, for forks and revision-specific CI.";
    };
  };

  config = {
    # @option widget = "switch"; label = "x86_64 jobs"; group = "Systems"; description = "Create the x86_64 jobsets for every enabled target. Turn off to build only aarch64.";
    ci.jobs.systems.x86_64.enable = true;

    # @option widget = "switch"; label = "aarch64 jobs"; group = "Systems"; description = "Create the aarch64 jobsets and run the aarch64 builder VM. Leave off for the first generation on a host that has not run binfmt yet.";
    ci.jobs.systems.aarch64.enable = true;

    # The guest handles aarch64. Keep the host on the native and 32-bit x86 systems.
    ci.builder.systems = [ "x86_64-linux" "i686-linux" ];

    # @option widget = "switch"; label = "Build"; group = "Targets"; description = "The aggregate of every package and system toplevel.";
    ci.jobs.build.enable = true;

    # @option widget = "switch"; label = "Checks"; group = "Targets";
    ci.jobs.checks.enable = true;

    # @option widget = "switch"; label = "VM tests"; group = "Targets";
    ci.jobs.vmTests.enable = true;

    # @option widget = "switch"; label = "ISO builds"; group = "Targets"; description = "Disk-heavy. Enable only when there is enough space.";
    ci.jobs.isos.enable = false;

    # @option widget = "switch"; label = "Persistent image"; group = "Targets";
    ci.jobs.persistentImage.enable = false;

    # @option widget = "switch"; label = "Reproducibility"; group = "Targets";
    ci.jobs.reproducibility.enable = false;

    # @option widget = "switch"; label = "Acceptance"; group = "Targets"; description = "Requires KVM.";
    ci.jobs.acceptance.enable = false;

    # @option widget = "switch"; label = "Install report"; group = "Targets";
    ci.jobs.installReport.enable = true;

    # @option widget = "switch"; label = "Use ci target directories"; group = "Targets"; description = "Point standard and extra jobsets at ?dir=ci/<target>. Turn off only for a repository that has not been migrated.";
    ci.jobs.useCiTargets = true;

    # @option widget = "table-list"; label = "Disabled repositories"; columns = [ "name" ]; columnTypes = [ "str" ]; addLabel = "Disable repository"; group = "Repositories"; description = "Repository names filtered out of every target. The standard list keeps the entry, so it returns when the repository has a flake.";
    ci.jobs.disabledRepositories = [ "ojuny-pentest-server" ];

    # @option widget = "table-list"; label = "Extra repositories"; columns = [ "name" "url" "ref" "dir" "groups" ]; columnTypes = [ "str" "str" "str" "str" "str" ]; addLabel = "Add repository"; group = "Repositories"; description = "Full flake ref or git URL. The ref is appended to github:, gitlab: and sourcehut: refs and passed as ?ref= otherwise. The dir selects a subdirectory flake. Groups are space-separated targets.";
    ci.jobs.extraRepositories = [ ];

    systemd.services.ojuny-ci-jobsets = lib.mkIf config.ci.hydra.enable {
      description = "Upsert the Ojuny Hydra project and declarative jobset";
      after = [
        "hydra-init.service"
        "hydra-server.service"
        "postgresql.service"
      ];
      requires = [
        "hydra-init.service"
        "postgresql.service"
      ];
      wantedBy = [ "multi-user.target" ];
      path = [
        pkgs.coreutils
        pkgs.nix
        hydraPackage
        postgresqlPackage
      ];
      serviceConfig = {
        Type = "oneshot";
        User = "hydra";
        Group = "hydra";
      };
      script = ''
        set -eu
        admin="${config.ci.adminUser}"
        hash='${config.ci.hydra.adminPasswordHash}'

        if ! hydra-create-user "$admin" --password-hash "$hash" --role admin; then
          echo "warning: could not create or update the Hydra administrator" >&2
        fi

        psql -d hydra -v ON_ERROR_STOP=1 -c "
          INSERT INTO Projects (name, displayName, description, enabled, hidden, owner)
          VALUES ('ojuny', 'Ojuny', 'Ojuny CI', 1, 0, '$admin')
          ON CONFLICT (name) DO UPDATE SET
            displayName = EXCLUDED.displayName,
            description = EXCLUDED.description,
            enabled = 1,
            hidden = 0,
            owner = EXCLUDED.owner;
        "

        hydra-prepare-declarative-jobset ojuny ${jobsetsJson}
      '';
    };

    systemd.timers.ojuny-ci-jobsets = lib.mkIf config.ci.hydra.enable {
      description = "Refresh the Ojuny Hydra jobset daily";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "daily";
        Persistent = true;
      };
    };
  };
}
