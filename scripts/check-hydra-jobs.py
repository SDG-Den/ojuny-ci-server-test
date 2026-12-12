#!/usr/bin/env python3
"""Check that every Hydra jobset exposes a full job for allowed systems."""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

ALLOWED_SYSTEMS = {
    "x86_64-linux",
    "aarch64-linux",
}
SELECT = (
    "jobs: { systems = builtins.attrNames jobs; "
    "full = builtins.mapAttrs (system: value: value ? full) jobs; }"
)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "jobsets",
        help="Path to the generated jobsets JSON, for example result.",
    )
    parser.add_argument(
        "--nix",
        default="nix",
        help="Nix executable to use.",
    )
    args = parser.parse_args()

    jobsets = json.loads(Path(args.jobsets).read_text(encoding="utf-8"))
    if not isinstance(jobsets, dict) or not jobsets:
        print("check-hydra-jobs: jobsets JSON must be a non-empty object", file=sys.stderr)
        return 1

    failures = []
    for name, jobset in sorted(jobsets.items()):
        flake = jobset.get("flake") if isinstance(jobset, dict) else None
        if not isinstance(flake, str) or not flake:
            failures.append(f"{name}: missing flake reference")
            continue
        reference = f"{flake}#hydraJobs"
        command = [
            args.nix,
            "eval",
            "--json",
            "--refresh",
            reference,
            "--apply",
            SELECT,
        ]
        result = subprocess.run(
            command,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        if result.returncode != 0:
            failures.append(f"{name}: evaluation failed: {result.stderr.strip()}")
            continue
        try:
            evaluated = json.loads(result.stdout)
        except ValueError:
            failures.append(f"{name}: nix returned invalid JSON")
            continue
        systems = evaluated.get("systems")
        full = evaluated.get("full")
        if not isinstance(systems, list) or not systems:
            failures.append(f"{name}: hydraJobs exposes no systems")
            continue
        unknown = sorted(set(systems) - ALLOWED_SYSTEMS)
        if unknown:
            failures.append(
                f"{name}: unsupported hydraJobs systems: {', '.join(unknown)}"
            )
        if not isinstance(full, dict):
            failures.append(f"{name}: nix returned no full-job map")
            continue
        missing = [system for system in systems if full.get(system) is not True]
        if missing:
            failures.append(
                f"{name}: missing full job for: {', '.join(missing)}"
            )
            continue
        if not unknown:
            print(f"{name}: {', '.join(systems)} full")

    if failures:
        print("\n".join(failures), file=sys.stderr)
        return 1
    print(f"check-hydra-jobs: {len(jobsets)} jobset(s) ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
