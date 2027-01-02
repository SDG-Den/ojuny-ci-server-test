#!/usr/bin/env python3
"""Prepare a CI server checkout for an installer or a local deployment."""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path


def nix_string(value: str) -> str:
    return json.dumps(str(value), ensure_ascii=False)


def fail(message: str) -> int:
    print(f"prepare-repo: {message}", file=sys.stderr)
    return 1


def copy_template(template: Path, root: Path, force: bool) -> None:
    if not template.is_dir():
        raise RuntimeError(f"template not found: {template}")
    if root.exists() and any(root.iterdir()) and not force:
        raise RuntimeError(f"{root} is not empty (pass --force)")
    root.mkdir(parents=True, exist_ok=True)
    shutil.copytree(
        template,
        root,
        dirs_exist_ok=True,
        symlinks=True,
        ignore=shutil.ignore_patterns(".git"),
    )


def set_string(root: Path, relative: str, option: str, value: str) -> None:
    path = root / relative
    if not path.exists():
        raise RuntimeError(f"missing {relative}")
    subprocess.run(
        [
            sys.executable,
            str(root / "scripts" / "set-setting.py"),
            "--file",
            str(path),
            "--string",
            option,
            value,
        ],
        check=True,
    )


def write_user(
    root: Path,
    username: str,
    fullname: str,
    hashed: str,
    shell: str,
    keys: list[str],
) -> None:
    shell_line = "" if shell == "bash" else f"            shell = pkgs.{shell};\n"
    if keys:
        key_lines = "\n".join(f"              {nix_string(key)}" for key in keys)
        keys_block = f"[\n{key_lines}\n            ]"
    else:
        keys_block = "[ ]"
    text = f"""/* @menu
   displayname = "Users";
   icon = "avatar-default-symbolic";
   order = 10;
   description = "User Accounts";
   category = "01-Users";
*/

{{ ... }}:

{{
  flake.modules.nixos.users =
    {{ pkgs, ... }}:
    {{
      config = {{
        /* @option widget = "users"; label = "Accounts"; */
        users.users = {{
          {username} = {{
            isNormalUser = true;
            uid = 1000;
            description = {nix_string(fullname)};
            extraGroups = [ "wheel" ];
            hashedPassword = {nix_string(hashed)};
            openssh.authorizedKeys.keys = {keys_block};
{shell_line}          }};
        }};

        ojuny.primaryUser = {nix_string(username)};
      }};
    }};
}}
"""
    (root / "modules" / "00-user.nix").write_text(text, encoding="utf-8")


def extract_keys(root: Path) -> list[str]:
    path = root / "modules" / "00-user.nix"
    if not path.exists():
        return []
    text = path.read_text(encoding="utf-8")
    match = re.search(r"openssh\.authorizedKeys\.keys\s*=\s*\[(.*?)\];", text, re.S)
    if not match:
        return []
    return [
        key
        for key in re.findall(r'"((?:[^"\\]|\\.)*)"', match.group(1))
        if not key.startswith("#")
    ]


def detect_interface() -> str | None:
    try:
        routes = json.loads(
            subprocess.check_output(["ip", "-j", "route", "show", "default"], text=True)
        )
        for route in routes:
            if route.get("dev"):
                return route["dev"]
    except (OSError, subprocess.CalledProcessError, json.JSONDecodeError):
        pass
    try:
        links = json.loads(subprocess.check_output(["ip", "-j", "link"], text=True))
        for link in links:
            if link.get("ifname") != "lo" and link.get("operstate") == "UP":
                return link["ifname"]
    except (OSError, subprocess.CalledProcessError, json.JSONDecodeError):
        pass
    return None


def write_host(root: Path, hostname: str) -> None:
    path = root / "modules" / "00-host.nix"
    if not path.exists():
        raise RuntimeError("missing modules/00-host.nix")
    text = path.read_text(encoding="utf-8")
    if f"flake.nixosConfigurations.{hostname} =" in text:
        return
    if "mkSystem" in text:
        line = f'  flake.nixosConfigurations.{hostname} = mkSystem "x86_64-linux";\n'
    else:
        line = (
            f'  flake.nixosConfigurations.{hostname} = '
            'inputs.nixpkgs.lib.nixosSystem { system = "x86_64-linux"; '
            "modules = [ self.modules.nixos.host-imports ]; };\n"
        )
    marker = text.rstrip().rfind("}")
    if marker == -1:
        raise RuntimeError("could not find the host module body")
    path.write_text(text[:marker] + line + text[marker:], encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", required=True, help="Target repository path.")
    parser.add_argument("--template", default=None, help="Copy this template into --root first.")
    parser.add_argument("--username", required=True)
    parser.add_argument("--fullname", default=None)
    parser.add_argument("--hashed-password", default="!")
    parser.add_argument("--shell", default="bash")
    parser.add_argument("--hostname", required=True)
    parser.add_argument("--state-version", default="26.11")
    parser.add_argument("--clone-relative", default="repos/nix-flake")
    parser.add_argument(
        "--upstream-url",
        default=None,
        help="Template upstream URL written to ojuny.flakeUpstream when creating a configuration module.",
    )
    parser.add_argument("--timezone", default=None)
    parser.add_argument("--locale", default=None)
    parser.add_argument("--keymap", default=None)
    parser.add_argument("--interface", default=None)
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--non-interactive", action="store_true")
    args = parser.parse_args()

    if not re.fullmatch(r"[a-z_][a-z0-9_-]*", args.username):
        return fail(f"invalid username: {args.username}")
    if not re.fullmatch(r"[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?", args.hostname):
        return fail(f"invalid hostname: {args.hostname}")
    if not re.fullmatch(r"[a-zA-Z0-9_-]+", args.shell):
        return fail(f"invalid shell: {args.shell}")

    root = Path(args.root).resolve()
    try:
        if args.template is not None:
            copy_template(Path(args.template).resolve(), root, args.force)
        elif not root.is_dir():
            raise RuntimeError(f"repository not found: {root}")
        if not args.force and (root / "modules" / "00-user.nix").exists():
            raise RuntimeError("modules/00-user.nix exists (pass --force)")

        fullname = args.fullname or args.username
        keys = extract_keys(root)
        write_user(root, args.username, fullname, args.hashed_password, args.shell, keys)
        write_host(root, args.hostname)

        set_string(root, "nixos/settings.nix", "ci.hostName", args.hostname)
        if args.timezone:
            set_string(root, "nixos/settings.nix", "ci.timeZone", args.timezone)
        if args.locale:
            set_string(root, "nixos/settings.nix", "ci.locale", args.locale)
        if args.keymap:
            set_string(root, "nixos/settings.nix", "ci.keyMap", args.keymap)
        interface = args.interface or detect_interface()
        if interface:
            set_string(root, "nixos/network.nix", "ci.network.interface", interface)
        else:
            print("prepare-repo: could not detect the network interface", file=sys.stderr)
        set_string(root, "nixos/nix-connect.nix", "ci.nixConnect.registration.host", args.hostname)
        set_string(root, "modules/00-system.nix", "system.stateVersion", args.state_version)
        set_string(root, "modules/00-system.nix", "ojuny.repoPath", args.clone_relative)
        if args.upstream_url:
            set_string(root, "modules/00-system.nix", "ojuny.flakeUpstream", args.upstream_url)
    except (RuntimeError, subprocess.CalledProcessError) as error:
        return fail(str(error))

    print(f"prepare-repo: prepared {root}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
