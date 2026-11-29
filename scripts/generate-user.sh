#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="${OJUNY_ROOT:-$PWD}"
HELPER="$REPO_ROOT/scripts/flake_structure.py"
OUT="$(python3 "$HELPER" --root "$REPO_ROOT" --non-interactive path --module users --fallback modules/00-user.nix)"

force=0
while [ "$#" -gt 0 ]; do
  case "$1" in
  --force) force=1 ;;
  --state-version)
    shift
    ;;
  --state-version=*) ;;
  --home-manager | --no-home-manager) ;;
  *)
    echo "generate-user: unknown argument: $1" >&2
    exit 2
    ;;
  esac
  shift
done

if [ -e "$OUT" ] && [ "$force" -ne 1 ]; then
  echo "generate-user: refusing to overwrite $OUT (pass --force)" >&2
  exit 1
fi

read -rp "Username [user]: " username
username="${username:-user}"
if [[ ! "$username" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*$ ]]; then
  echo "generate-user: invalid username: $username" >&2
  exit 2
fi

read -rp "Description (full name) [Primary account]: " description
description="${description:-Primary account}"

read -rp "Extra groups [wheel]: " groups
groups="${groups:-wheel}"

read -rp "Login shell [bash]: " shell
shell="${shell:-bash}"
if [[ ! "$shell" =~ ^[a-zA-Z0-9_-]+$ ]]; then
  echo "generate-user: invalid shell: $shell" >&2
  exit 2
fi

read -rsp "Password (empty to leave locked): " password
echo

hashed="!"
if [ -n "$password" ]; then
  if command -v mkpasswd >/dev/null 2>&1; then
    hashed="$(mkpasswd -m yescrypt "$password" 2>/dev/null || mkpasswd -m sha-512 "$password")"
  else
    echo "generate-user: mkpasswd not found" >&2
    exit 1
  fi
fi

read -ra group_names <<<"$groups"
group_list=""
for group in "${group_names[@]}"; do
  group_list+="\"$group\" "
done
group_list="${group_list% }"

key_list=""
while true; do
  read -rp "SSH public key (empty to finish): " key
  [ -z "$key" ] && break
  key_list+="            \"$key\""$'\n'
done
if [ -z "$key_list" ]; then
  keys_block="[ ]"
else
  keys_block="$(printf '[\n%s          ]' "$key_list")"
fi

if [ "$hashed" = "!" ] && [ "$keys_block" = "[ ]" ]; then
  echo "generate-user: warning: no password and no SSH key; set one before rebuilding" >&2
fi

mkdir -p "$(dirname "$OUT")"
cat >"$OUT" <<EOF
/* @menu
   displayname = "Users";
   icon = "avatar-default-symbolic";
   order = 10;
   description = "User Accounts";
   category = "01-Users";
*/

{ ... }:

{
  flake.modules.nixos.users =
    { pkgs, ... }:
    {
      config = {
        /* @option widget = "users"; label = "Accounts"; */
        users.users = {
          $username = {
            isNormalUser = true;
            uid = 1000;
            description = "$description";
            extraGroups = [ $group_list ];
            hashedPassword = "$hashed";
            openssh.authorizedKeys.keys = $keys_block;
            shell = pkgs.$shell;
          };
        };

        ojuny.primaryUser = "$username";
      };
    };
}
EOF

python3 "$HELPER" --root "$REPO_ROOT" --non-interactive ensure-imports --name users
echo "generate-user: wrote $OUT"
