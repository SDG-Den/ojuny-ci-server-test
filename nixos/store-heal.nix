{
  config,
  lib,
  pkgs,
  ...
}:

let
  substituters = lib.concatStringsSep " " (
    config.services.nix-cache-discovery.fallbackSubstituters or [ "https://cache.nixos.org" ]
  );

  heal = pkgs.writeShellApplication {
    name = "nix-store-heal";
    runtimeInputs = [
      pkgs.nix
      pkgs.systemd
      pkgs.findutils
      pkgs.gnugrep
      pkgs.coreutils
      pkgs.postgresql
      pkgs.util-linux
    ];
    text = ''
      set -euo pipefail

      window="''${1:--24h}"
      substituters="''${2:-}"

      case "$window" in
        [0-9]*) window="-$window" ;;
      esac

      repair=(nix-store --repair-path)

      if [ -n "$substituters" ]; then
        repair+=(--option substituters "$substituters")
      fi

      units=(hydra-evaluator hydra-queue-runner)

      mapfile -t journal_paths < <(
        for unit in "''${units[@]}"; do
          journalctl -u "$unit" --since "$window" --no-pager 2>/dev/null || true
        done \
          | grep -E "file is empty|is corrupted|unexpected end of file" \
          | grep -oE "/nix/store/[0-9a-z]{32}-[A-Za-z0-9._+?=!-]*(\.drv)?" \
          | sort -u
      )

      mapfile -t eval_paths < <(
        runuser -u hydra -- psql -At -d hydra -c \
          "SELECT errorMsg FROM EvaluationErrors WHERE errorMsg ~ 'file is empty|is corrupted|unexpected end of file' AND errorTime >= extract(epoch FROM now())::bigint - 7 * 86400" \
          2>/dev/null \
          | grep -E "file is empty|is corrupted|unexpected end of file" \
          | grep -oE "/nix/store/[0-9a-z]{32}-[A-Za-z0-9._+?=!-]*(\.drv)?" \
          | sort -u || true
      )

      mapfile -t empty_paths < <(find /nix/store -maxdepth 1 -type f -size 0)

      paths=()
      for path in "''${journal_paths[@]}" "''${eval_paths[@]}" "''${empty_paths[@]}"; do
        if [ -n "$path" ]; then
          paths+=("$path")
        fi
      done

      if [ "''${#paths[@]}" -eq 0 ]; then
        echo "no corrupt store paths in the last ''${window#-}"
        exit 0
      fi

      mapfile -t paths < <(printf '%s\n' "''${paths[@]}" | sort -u)

      clean_roots() {
        local root
        local target
        local wanted
        for root in /nix/var/nix/gcroots/hydra/*; do
          [ -L "$root" ] || continue
          target=$(readlink -f "$root" 2>/dev/null || true)
          for wanted in "$@"; do
            if [ "$target" = "$wanted" ]; then
              echo "removing stale Hydra gc root $root -> $wanted" >&2
              rm -f "$root"
            fi
          done
        done
      }

      status=0
      deleted=0

      for path in "''${paths[@]}"; do
        if [ ! -e "$path" ] && [ ! -L "$path" ]; then
          echo "$path is already gone"
          continue
        fi

        echo "repairing $path"

        if "''${repair[@]}" "$path"; then
          continue
        fi

        echo "no substituter has $path" >&2

        delete_paths=()
        if [ "''${path##*.}" = "drv" ]; then
          while IFS= read -r referrer; do
            [ -n "$referrer" ] || continue
            case "$referrer" in
              *.drv) delete_paths+=("$referrer") ;;
            esac
          done < <(nix-store --query --referrers "$path" 2>/dev/null || true)
          delete_paths+=("$path")
          clean_roots "''${delete_paths[@]}"
          delete=(--ignore-liveness)
        else
          delete_paths=("$path")
          clean_roots "''${delete_paths[@]}"
          delete=()
        fi

        if nix-store --delete "''${delete[@]}" "''${delete_paths[@]}"; then
          echo "deleted ''${delete_paths[*]}; Hydra will rebuild them on the next evaluation"
          deleted=1
        else
          echo "cannot delete $path; it is still alive" >&2
          echo "roots:" >&2
          timeout 30 nix-store --query --roots "$path" >&2 || true
          echo "referrers:" >&2
          nix-store --query --referrers "$path" >&2 || true
          status=2
        fi
      done

      if [ "$deleted" -eq 1 ]; then
        echo "a derivation was removed; the next Hydra evaluation recreates and rebuilds it"
      fi

      exit "$status"
    '';
  };

  heal-now = pkgs.writeShellApplication {
    name = "ojuny-store-heal";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      if [ "$(id -u)" -ne 0 ]; then
        echo "run as root: sudo ojuny-store-heal [window]" >&2
        exit 1
      fi

      exec ${heal}/bin/nix-store-heal "''${1:--24h}" ${lib.escapeShellArg substituters}
    '';
  };

  verify-now = pkgs.writeShellApplication {
    name = "ojuny-store-verify";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      if [ "$(id -u)" -ne 0 ]; then
        echo "run as root: sudo ojuny-store-verify" >&2
        exit 1
      fi

      exec ${pkgs.nix}/bin/nix-store --verify --check-contents --repair --option substituters ${lib.escapeShellArg substituters}
    '';
  };
in
{
  config = lib.mkIf config.ci.hydra.enable {
    environment.systemPackages = [
      heal-now
      verify-now
    ];

    systemd.services.nix-store-heal = {
      description = "Repair corrupt Nix store paths named in CI failure logs";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${heal}/bin/nix-store-heal -24h ${lib.escapeShellArg substituters}";
        Nice = 10;
        IOSchedulingClass = "idle";
        PrivateTmp = true;
      };
    };

    systemd.timers.nix-store-heal = {
      description = "Scan CI failure logs for corrupt Nix store paths";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "*:0/10";
        Persistent = false;
        AccuracySec = "1min";
        Unit = "nix-store-heal.service";
      };
    };

    systemd.services.nix-store-verify = {
      description = "Check the Nix store registration without hashing contents";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.nix}/bin/nix-store --verify";
        Nice = 19;
        IOSchedulingClass = "idle";
        PrivateTmp = true;
      };
    };

    systemd.timers.nix-store-verify = {
      description = "Daily Nix store registration check";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "daily";
        Persistent = false;
        RandomizedDelaySec = "1h";
        AccuracySec = "5min";
        Unit = "nix-store-verify.service";
      };
    };

    systemd.services.hydra-evaluator.unitConfig.OnFailure = "nix-store-heal.service";
    systemd.services.hydra-queue-runner.unitConfig.OnFailure = "nix-store-heal.service";
  };
}
