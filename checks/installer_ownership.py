#!/usr/bin/env python3
"""Check that modules the installer rewrites own the right wiring."""

from __future__ import annotations

import sys
from pathlib import Path

def read(root: Path, relative: str) -> str:
    return (root / relative).read_text(encoding="utf-8")


def main(argv: list[str]) -> int:
    root = Path(argv[1] if len(argv) > 1 else ".").resolve()
    failures: list[str] = []

    host_imports = read(root, "modules/default.nix")
    hardware = read(root, "modules/00-hardware.nix")
    user_module = read(root, "modules/00-user.nix")

    if "../nixos/users.nix" in host_imports:
        failures.append(
            "modules/default.nix imports ../nixos/users.nix; the user page owns the account"
        )

    if "flake.modules.nixos.system-hardware" not in hardware:
        failures.append(
            "modules/00-hardware.nix must declare flake.modules.nixos.system-hardware"
        )

    if "flake.modules.nixos.system-bootloader" not in hardware:
        failures.append(
            "modules/00-hardware.nix must declare flake.modules.nixos.system-bootloader"
        )

    if "flake.modules.nixos.users" not in user_module:
        failures.append(
            "modules/00-user.nix must declare flake.modules.nixos.users"
        )

    if '@option widget = "users"' not in user_module:
        failures.append(
            "modules/00-user.nix must annotate the account list with @option widget = \"users\""
        )

    if failures:
        print("\n".join(failures), file=sys.stderr)
        return 1

    print("installer-ownership: ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
