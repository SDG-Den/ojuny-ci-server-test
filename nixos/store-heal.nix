{ config, lib, pkgs, ... }:

let
  heal = pkgs.writeShellApplication {
    name = "nix-store-heal";
    runtimeInputs = [
      pkgs.nix
      pkgs.systemd
      pkgs.gnugrep
      pkgs.coreutils
    ];
    text = ''
      set -euo pipefail

      window="''${1:--30min}"

      case "$window" in
        [0-9]*) window="-$window" ;;
      esac

      units=(hydra-evaluator hydra-queue-runner)

      mapfile -t paths < <(
        for unit in "''${units[@]}"; do
          journalctl -u "$unit" --since "$window" --no-pager 2>/dev/null || true
        done \
          | grep -E "file is empty|is corrupted|unexpected end of file" \
          | grep -oE "/nix/store/[0-9a-z]{32}-[A-Za-z0-9._+?=!-]*(\.drv)?" \
          | sort -u
      )

      if [ "''${#paths[@]}" -eq 0 ]; then
        echo "no corrupt store paths in the last ''${window}"
        exit 0
      fi

      status=0

      for path in "''${paths[@]}"; do
        echo "repairing $path"

        if ! nix-store --repair-path "$path"; then
          echo "cannot repair $path from a substituter; Hydra must rebuild it" >&2
          status=1
        fi
      done

      exit "$status"
    '';
  };
in
{
  config = lib.mkIf config.ci.hydra.enable {
    systemd.services.nix-store-heal = {
      description = "Repair corrupt Nix store paths named in CI failure logs";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${heal}/bin/nix-store-heal -30min";
        Nice = 10;
        IOSchedulingClass = "idle";
        PrivateTmp = true;
      };
    };

    systemd.timers.nix-store-heal = {
      description = "Scan CI failure logs for corrupt Nix store paths";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "10min";
        OnUnitActiveSec = "10min";
        Unit = "nix-store-heal.service";
      };
    };

    systemd.services.nix-store-verify = {
      description = "Verify and repair every Nix store path";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.nix}/bin/nix-store --verify --check-contents --repair";
        Nice = 19;
        IOSchedulingClass = "idle";
        PrivateTmp = true;
      };
    };

    systemd.timers.nix-store-verify = {
      description = "Daily full Nix store verification";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "daily";
        Persistent = true;
        RandomizedDelaySec = "1h";
        Unit = "nix-store-verify.service";
      };
    };

    systemd.services.hydra-evaluator.unitConfig.OnFailure = "nix-store-heal.service";
    systemd.services.hydra-queue-runner.unitConfig.OnFailure = "nix-store-heal.service";
  };
}
