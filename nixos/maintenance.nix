{
  config,
  lib,
  pkgs,
  ...
}:

let
  maintenance = pkgs.writeShellApplication {
    name = "ojuny-ci-maintenance";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.systemd
    ];
    text = ''
      set -euo pipefail

      state_dir=/run/ojuny-ci
      state_file="$state_dir/maintenance"

      usage() {
        echo "usage: ojuny-ci-maintenance on|off|status" >&2
        exit 64
      }

      require_root() {
        if [ "$(id -u)" -ne 0 ]; then
          echo "run as root: sudo ojuny-ci-maintenance $1" >&2
          exit 1
        fi
      }

      stop_if_present() {
        local unit
        for unit in "$@"; do
          if systemctl cat "$unit" >/dev/null 2>&1; then
            systemctl stop "$unit"
          fi
        done
      }

      start_if_present() {
        local unit
        for unit in "$@"; do
          if systemctl cat "$unit" >/dev/null 2>&1; then
            systemctl start "$unit"
          fi
        done
      }

      case "''${1:-}" in
        on)
          require_root "$1"
          install -d -m 0755 "$state_dir"
          : > "$state_file"
          stop_if_present hydra-evaluator.service hydra-queue-runner.service hydra-queue-runner-rest.socket hydra-queue-runner-grpc.socket hydra-builder.service ci-aarch64-builder.service
          stop_if_present nix-gc.timer nix-gc.service nix-store-heal.timer nix-store-heal.service nix-store-verify.timer nix-store-verify.service
          echo "maintenance mode on"
          ;;
        off)
          require_root "$1"
          rm -f "$state_file"
          start_if_present hydra-queue-runner-rest.socket hydra-queue-runner-grpc.socket hydra-queue-runner.service hydra-builder.service ci-aarch64-builder.service hydra-evaluator.service
          start_if_present nix-gc.timer nix-store-heal.timer nix-store-verify.timer
          echo "maintenance mode off"
          ;;
        status)
          if [ -e "$state_file" ]; then
            echo "on"
          else
            echo "off"
          fi
          ;;
        *)
          usage
          ;;
      esac
    '';
  };
in
{
  config = lib.mkIf config.ci.hydra.enable {
    environment.systemPackages = [ maintenance ];
  };
}
