#!/usr/bin/env python3
"""Check that this repository is a valid Ojuny template."""

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import flake_structure

VALUE_WRAPPER_RE = re.compile(
    r"^[^=\n]+=\s*(lib\.mk(?:Default|Force|Override|If)\b|config\.|osConfig\.|inputs\.)"
)


def annotated_assignment(lines, index):
    cursor = index + 1
    while cursor < len(lines):
        stripped = lines[cursor].strip()
        if not stripped or stripped.startswith(("#", "/*", "*")):
            cursor += 1
            continue
        break
    chunk = []
    while cursor < len(lines):
        chunk.append(lines[cursor])
        cursor += 1
        if ";" in chunk[-1]:
            break
    return "\n".join(chunk)


def page_wrapper_errors(root):
    errors = []
    for directory in ("nixos", "modules"):
        base = root / directory
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*.nix")):
            lines = path.read_text(encoding="utf-8").splitlines()
            for index, line in enumerate(lines):
                if re.search(r"(#|/\*)\s*@option\b", line):
                    assignment = annotated_assignment(lines, index)
                    if VALUE_WRAPPER_RE.search(assignment):
                        errors.append(
                            "{}:{}: annotated option value starts with a wrapper or expression; keep a bare attr".format(
                                path, index + 1
                            )
                        )
    return errors

REQUIRED_MODULES = (
    "host-imports",
    "system-configuration",
    "system-hardware",
    "system-bootloader",
    "users",
)

REQUIRED_FILES = (
    "flake.nix",
    "scripts/setup.sh",
    "scripts/generate-hw.sh",
    "scripts/generate-user.sh",
    "scripts/create-new-system.sh",
    "scripts/flake_structure.py",
)


def fail(message):
    print("invalid template: " + message, file=sys.stderr)
    return 1


def run_nix(root, args):
    command = [
        "nix",
        "--extra-experimental-features",
        "nix-command flakes",
        "eval",
    ] + args
    return subprocess.run(
        command,
        cwd=root,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=".", help="template repository root")
    parser.add_argument("--static", action="store_true", help="skip Nix evaluation")
    parser.add_argument(
        "--system",
        action="store_true",
        help="also evaluate the system toplevel; requires generated hardware",
    )
    args = parser.parse_args()
    root = Path(args.root).resolve()

    nix_texts = [path.read_text(encoding="utf-8") for path in root.rglob("*.nix")]
    if not any('ojuny.flakeUpstream = "https://' in text for text in nix_texts):
        return fail("no template ojuny.flakeUpstream URL assigned")
    if not any("ojuny/flake-upstream" in text for text in nix_texts):
        return fail("no /etc/ojuny/flake-upstream projection")

    for name in REQUIRED_FILES:
        if not (root / name).is_file():
            return fail("missing " + name)

    found = {
        name: flake_structure.find_modules(root, name) for name in REQUIRED_MODULES
    }
    for name, paths in found.items():
        if not paths:
            return fail("no file declares flake.modules.nixos." + name)

    hosts = flake_structure.find_hosts(root)
    if not hosts:
        return fail("no flake.nixosConfigurations host")

    wrapper_errors = page_wrapper_errors(root)
    for error in wrapper_errors:
        print(error, file=sys.stderr)
    if wrapper_errors:
        return fail("annotated page options must use bare attribute values")

    if not args.static:
        flake = json.dumps("path:" + str(root))
        result = run_nix(
            root,
            [
                "--json",
                "--impure",
                "--expr",
                "builtins.attrNames (builtins.getFlake {}).nixosConfigurations".format(
                    flake
                ),
            ],
        )
        if result.returncode != 0:
            return fail("nix evaluation failed:\n" + result.stderr.strip())
        try:
            evaluated = json.loads(result.stdout)
        except ValueError:
            return fail("nix returned an invalid host list")
        if not evaluated:
            return fail("nix evaluated no nixosConfigurations")
        host = evaluated[0]
        if args.system:
            result = run_nix(
                root,
                [
                    "--raw",
                    "--impure",
                    "--expr",
                    '(builtins.getFlake {}).nixosConfigurations.{}.config.system.build.toplevel.drvPath'.format(
                        flake, host
                    ),
                ],
            )
            if result.returncode != 0:
                return fail(
                    "system evaluation failed for {}:\n{}".format(
                        host, result.stderr.strip()
                    )
                )

    print(
        "valid template: {} host(s), {} required module(s)".format(
            len(hosts), len(REQUIRED_MODULES)
        )
    )
    for name in REQUIRED_MODULES:
        print("  {}: {}".format(name, found[name][0]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
