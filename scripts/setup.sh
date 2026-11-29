#!/usr/bin/env bash
set -euo pipefail

default_clone_dir="${OJUNY_CLONE_DIR:-$HOME/repos/nix-flake}"

printf '\033[2J\033[H'
cat <<'EOF'
Ojuny CI server setup

Fork the template, then enter the URL of your fork.
EOF

read -rp "Git URL of your fork: " fork_url
[ -n "${fork_url:-}" ] || {
  echo "setup: no URL given, aborting" >&2
  exit 1
}

read -rp "Location to clone into [$default_clone_dir]: " answer
clone_dir="${answer:-$default_clone_dir}"
if [ -e "$clone_dir" ]; then
  echo "setup: $clone_dir already exists" >&2
  exit 1
fi

mkdir -p "$(dirname "$clone_dir")"
git clone "$fork_url" "$clone_dir"
export OJUNY_ROOT="$clone_dir"
export OJUNY_CLONE_PATH="$clone_dir"
cd "$clone_dir"

state_version="$(sed -n 's/^VERSION_ID="\([0-9][0-9]\.[0-9][0-9]\).*/\1/p' /etc/os-release 2>/dev/null || true)"
state_version="${state_version:-26.11}"

echo "==> generate-hw"
generate-hw --force

echo "==> generate-user"
generate-user --force --state-version "$state_version"

read -rp "Hostname [$(uname -n)]: " hostname
hostname="${hostname:-$(uname -n)}"

read -rp "Target disk [/dev/vda]: " disk
disk="${disk:-/dev/vda}"

echo "==> create-new-system"
create-new-system --force --state-version="$state_version" --hostname="$hostname" --disk="$disk"

python3 scripts/set-setting.py --file modules/00-system.nix --string ojuny.repoPath "$clone_dir"
host="$(python3 scripts/flake_structure.py --root "$clone_dir" current-host)"
host="${host:-ci}"
python3 scripts/set-setting.py --file nixos/nix-connect.nix --string ci.nixConnect.registration.repository "$fork_url"
python3 scripts/set-setting.py --file nixos/nix-connect.nix --string ci.nixConnect.registration.host "$host"

git add -A

echo
read -rp "Rebuild and reboot now? [y/N] " rebuild
case "$rebuild" in
[yY] | [yY][eE][sS])
  nixos-rebuild boot --flake "$clone_dir#$host" --sudo
  read -rp "Reboot now? [y/N] " reboot
  case "$reboot" in
  [yY] | [yY][eE][sS]) sudo systemctl reboot ;;
  esac
  ;;
*)
  echo "setup: done. Rebuild later with:"
  echo "  nixos-rebuild boot --flake $clone_dir#$host --sudo"
  ;;
esac
