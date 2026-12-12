#!/usr/bin/env python3
"""Validate the generated Ojuny Hydra jobset JSON against Hydra's schema."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

FLAKE_PREFIXES = (
    "git+",
    "github:",
    "gitlab:",
    "sourcehut:",
    "path:",
    "file:",
    "http://",
    "https://",
)

ALLOWED_KEYS = {
    "enabled",
    "hidden",
    "type",
    "flake",
    "description",
    "nixexprinput",
    "nixexprpath",
    "checkinterval",
    "schedulingshares",
    "enableemail",
    "enable_dynamic_run_command",
    "emailoverride",
    "keepnr",
}

FLAG_KEYS = {"hidden", "enableemail", "enable_dynamic_run_command"}
NAME_PATTERN = re.compile(r"^[A-Za-z_][A-Za-z0-9-_.]*$")


def integer(value) -> bool:
    return type(value) is int


def query_parameter(reference: str, name: str) -> str | None:
    values = parse_qs(urlsplit(reference).query).get(name, [])
    return values[0] if values else None


def main(argv: list[str]) -> int:
    path = Path(argv[1])
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not data:
        print("jobsets must be a non-empty object", file=sys.stderr)
        return 1

    groups = None
    if len(argv) > 2:
        groups = set(json.loads(Path(argv[2]).read_text(encoding="utf-8")))

    use_ci_targets = len(argv) > 3 and argv[3] == "1"

    failures = []
    for name, jobset in data.items():
        if not isinstance(jobset, dict):
            failures.append(f"{name}: not an object")
            continue
        if not name or not NAME_PATTERN.fullmatch(name):
            failures.append(f"{name}: invalid jobset name")

        unknown = set(jobset) - ALLOWED_KEYS
        if unknown:
            failures.append(
                f"{name}: unsupported keys: {', '.join(sorted(unknown))}"
            )
        for key in ("job", "system", "extraParameters"):
            if key in jobset:
                failures.append(f"{name}: {key} is not a flake jobset field")

        if not integer(jobset.get("type")) or jobset.get("type") != 1:
            failures.append(f"{name}: type must be the integer 1 for a flake jobset")
        if jobset.get("type") == 1:
            for key in ("nixexprinput", "nixexprpath"):
                if key in jobset:
                    failures.append(f"{name}: {key} is not valid for a flake jobset")

        flake = jobset.get("flake")
        if (
            not isinstance(flake, str)
            or not flake
            or any(character.isspace() for character in flake)
            or "#" in flake
            or not flake.startswith(FLAKE_PREFIXES)
        ):
            failures.append(
                f"{name}: flake must be a whitespace-free flake ref or git URL without a fragment"
            )
        elif use_ci_targets:
            directory = query_parameter(flake, "dir")
            components = directory.split("/") if directory else []
            target = None
            aarch64 = False
            if len(components) >= 3 and components[-3] == "ci" and components[-2] == "aarch64":
                aarch64 = True
                target = components[-1]
            elif len(components) >= 2 and components[-2] == "ci":
                target = components[-1]
            if target is None:
                failures.append(
                    f"{name}: flake must include ?dir=ci/<target> or ?dir=ci/aarch64/<target>"
                )
            else:
                if groups is not None and target not in groups:
                    failures.append(
                        f"{name}: dir target must be one of: {', '.join(sorted(groups))}"
                    )
                prefix = f"aarch64-{target}-" if aarch64 else f"{target}-"
                if not name.startswith(prefix):
                    failures.append(
                        f"{name}: dir target {target} does not match the jobset name"
                    )

        enabled = jobset.get("enabled")
        if not integer(enabled) or enabled not in (0, 1):
            failures.append(f"{name}: enabled must be the integer 0 or 1")

        checkinterval = jobset.get("checkinterval")
        if not integer(checkinterval) or checkinterval < 0:
            failures.append(f"{name}: checkinterval must be a non-negative integer")

        shares = jobset.get("schedulingshares")
        if not integer(shares) or shares <= 0:
            failures.append(f"{name}: schedulingshares must be a positive integer")

        keepnr = jobset.get("keepnr")
        if not integer(keepnr) or keepnr < 0:
            failures.append(f"{name}: keepnr must be a non-negative integer")

        if not isinstance(jobset.get("description"), str):
            failures.append(f"{name}: description must be a string")
        if "emailoverride" in jobset and not isinstance(jobset["emailoverride"], str):
            failures.append(f"{name}: emailoverride must be a string")
        for key in FLAG_KEYS:
            if key in jobset and type(jobset[key]) is not bool:
                failures.append(f"{name}: {key} must be a boolean")

        if groups is not None and not any(
            name.startswith(group + "-") or name.startswith("aarch64-" + group + "-")
            for group in groups
        ):
            failures.append(
                f"{name}: name must start with one of: {', '.join(sorted(groups))}"
            )

    if failures:
        print("\n".join(failures), file=sys.stderr)
        return 1
    print(f"jobsets-schema: {len(data)} jobset(s) ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
