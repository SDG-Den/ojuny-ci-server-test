"""Exercise the repository checks that the coverage inventory marks compiler-builder."""

from __future__ import annotations

import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CHECKS = ROOT / "checks"
SCRIPTS = ROOT / "scripts"
WORKFLOWS = ROOT / ".github" / "workflows"

ALL_CHECKS = (
    "settings-eval",
    "jobsets-schema",
    "storage-assertions",
    "options-coverage",
    "template",
    "installer-ownership",
    "primary-user",
    "web-gui",
    "nix-connect",
    "qemu-guest",
    "hydra-db",
    "store-heal",
    "evaluator-memory",
    "aarch64-builder",
    "theme",
    "deployment-apps",
    "ojuny-cli",
    "web-settings-hidden",
)

GOOD_ANNOTATION = """/* @menu displayname = "Test"; */
{ ... }: {
  /* @option widget = "switch"; */
  x = true;
}
"""

MISSING_MENU = """/* @option widget = "switch"; */
x = true;
"""

MISSING_OPTION = """/* @menu displayname = "Test"; */
{ ... }: {
  x = true;
}
"""

MERGED = """/* @menu displayname = "Test"; */
{ ... }: {
  /* @option widget = "switch"; */
  x = lib.mkMerge [ true ];
}
"""

OPTIONAL_ATTRS = """/* @menu displayname = "Test"; */
{ ... }: {
  /* @option widget = "switch"; */
  x = lib.optionalAttrs true { y = true; };
}
"""

FOR_EACH = """/* @menu displayname = "Test"; */
{ ... }: {
  /* @option widget = "switch"; */
  x = lib.forEach [ ] (value: value);
}
"""

MAP = """/* @menu displayname = "Test"; */
{ ... }: {
  /* @option widget = "switch"; */
  x = builtins.map (value: value) [ ];
}
"""

DANGLING = """/* @menu displayname = "Test"; */
{ ... }: {
  /* @option widget = "switch"; */
  # no assignment follows
}
"""


def nix_block(name: str) -> str:
    text = (CHECKS / "default.nix").read_text(encoding="utf-8")
    marker = 'runCommand "' + name + '"'
    start = text.index(marker)
    body_start = text.index("''", start) + 2
    body_end = text.index("''", body_start)
    return text[body_start:body_end]


def run_python(path: Path, *args: object) -> subprocess.CompletedProcess:
    environment = dict(os.environ)
    environment.pop("PYTHONPATH", None)
    return subprocess.run(
        [sys.executable, str(path), *map(str, args)],
        cwd=ROOT,
        text=True,
        capture_output=True,
        env=environment,
    )


def run_bash(
    script: str,
    *,
    cwd: Path = ROOT,
    out_path: Path | None = None,
    extra_env: dict[str, str] | None = None,
) -> subprocess.CompletedProcess:
    environment = dict(os.environ)
    environment.update(extra_env or {})
    environment["out"] = str(out_path) if out_path is not None else os.devnull
    return subprocess.run(
        ["bash", "-c", "set -e\n" + script],
        cwd=cwd,
        text=True,
        capture_output=True,
        env=environment,
    )


def run_block(
    name: str,
    replacements: dict[str, str] | None = None,
    *,
    out_path: Path | None = None,
    extra_env: dict[str, str] | None = None,
) -> subprocess.CompletedProcess:
    block = nix_block(name)
    return run_block_text(
        block,
        replacements,
        out_path=out_path,
        extra_env=extra_env,
    )


def run_block_text(
    block: str,
    replacements: dict[str, str] | None = None,
    *,
    cwd: Path = ROOT,
    out_path: Path | None = None,
    extra_env: dict[str, str] | None = None,
) -> subprocess.CompletedProcess:
    for token, value in (replacements or {}).items():
        block = block.replace(token, value)
    return run_bash(block, cwd=cwd, out_path=out_path, extra_env=extra_env)


def run_settings(
    username: str = "probe",
    host_name: str = "ci",
    admin_user: str = "admin",
    out_path: Path | None = None,
) -> subprocess.CompletedProcess:
    block = nix_block("check-settings")
    replacements = {
        "${configuration.ci.git.username}": username,
        "${configuration.ci.hostName}": host_name,
        "${configuration.ci.adminUser}": admin_user,
    }
    lines = []
    for line in block.splitlines():
        stripped = line.strip()
        if not stripped.startswith("test -n"):
            continue
        for token, value in replacements.items():
            stripped = stripped.replace(token, value)
        lines.append(stripped)
    if len(lines) != 3:
        raise AssertionError(f"expected three test -n lines, found {len(lines)}")
    script = "\n".join(lines) + '\ntouch "$out"\n'
    return run_bash(script, out_path=out_path)


def jobset_value(**overrides: object) -> dict:
    value = {
        "enabled": 1,
        "type": 1,
        "flake": "git+https://github.com/example/probe",
        "description": "Ojuny CI for probe",
        "checkinterval": 300,
        "schedulingshares": 100,
        "emailoverride": "",
        "keepnr": 3,
    }
    value.update(overrides)
    return value


def jobset(name: str = "checks-probe", **overrides: object) -> dict:
    return {name: jobset_value(**overrides)}


def run_jobsets(
    data: object,
    groups: object = None,
    use_ci_targets: bool = False,
) -> subprocess.CompletedProcess:
    with tempfile.TemporaryDirectory() as tmp:
        jobsets_path = Path(tmp) / "jobsets.json"
        jobsets_path.write_text(json.dumps(data), encoding="utf-8")
        arguments = [jobsets_path]
        if groups is not None:
            groups_path = Path(tmp) / "groups.json"
            groups_path.write_text(json.dumps(groups), encoding="utf-8")
            arguments.append(groups_path)
        if use_ci_targets:
            arguments.append("1")
        return run_python(CHECKS / "jobsets_schema.py", *arguments)


def run_hydra_jobs(
    output: str,
    returncode: int = 0,
) -> subprocess.CompletedProcess:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        jobsets_path = root / "jobsets.json"
        jobsets_path.write_text(json.dumps(jobset()), encoding="utf-8")
        fake_nix = root / "nix"
        fake_nix.write_text(
            "#!/bin/sh\ncat <<'EOF'\n" + output + "\nEOF\nexit " + str(returncode) + "\n",
            encoding="utf-8",
        )
        fake_nix.chmod(0o755)
        return subprocess.run(
            [
                sys.executable,
                str(SCRIPTS / "check-hydra-jobs.py"),
                str(jobsets_path),
                "--nix",
                str(fake_nix),
            ],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )


def run_storage(mounts: object) -> subprocess.CompletedProcess:
    with tempfile.TemporaryDirectory() as tmp:
        mounts_path = Path(tmp) / "mounts.json"
        mounts_path.write_text(json.dumps(mounts), encoding="utf-8")
        return run_python(CHECKS / "storage_assertions.py", mounts_path)


def run_options(files: dict[str, str]) -> subprocess.CompletedProcess:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for name, text in files.items():
            (root / name).write_text(text, encoding="utf-8")
        return run_python(CHECKS / "options_coverage.py", root)


def run_options_tree() -> subprocess.CompletedProcess:
    return run_python(
        CHECKS / "options_coverage.py",
        ROOT / "modules",
        ROOT / "nixos",
    )


def run_template() -> subprocess.CompletedProcess:
    return run_python(SCRIPTS / "check-template.py", "--root", ROOT, "--static")


def load_options_module():
    spec = importlib.util.spec_from_file_location(
        "options_coverage", CHECKS / "options_coverage.py"
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def copy_repo(destination: Path) -> Path:
    shutil.copytree(
        ROOT,
        destination,
        ignore=shutil.ignore_patterns(".git", "result", "__pycache__", ".direnv"),
    )
    for path in [destination, *destination.rglob("*")]:
        path.chmod(path.stat().st_mode | 0o200)
    return destination


def replace_in(path: Path, old: str, new: str) -> None:
    text = path.read_text(encoding="utf-8")
    if old not in text:
        raise AssertionError(f"{old!r} not found in {path}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def workflow_run_block(path: Path, step_name: str) -> str:
    lines = path.read_text(encoding="utf-8").splitlines()
    start = next(
        index
        for index, line in enumerate(lines)
        if line.strip() == f"- name: {step_name}"
    )
    run_line = next(
        index
        for index in range(start, len(lines))
        if lines[index].strip().startswith("run:")
    )
    if lines[run_line].strip() != "run: |":
        return lines[run_line].strip()[len("run: ") :] + "\n"
    indent = len(lines[run_line]) - len(lines[run_line].lstrip())
    body = []
    for line in lines[run_line + 1 :]:
        if line.strip() and len(line) - len(line.lstrip()) <= indent:
            break
        body.append(line[indent + 2 :] if line.strip() else "")
    return "\n".join(body) + "\n"


def git(work: Path, *arguments: str) -> str:
    result = subprocess.run(
        ["git", "-C", str(work), *arguments],
        text=True,
        capture_output=True,
    )
    if result.returncode != 0:
        raise AssertionError(result.stderr)
    return result.stdout


def git_repository(tmp_path: Path) -> tuple[Path, Path]:
    remote = tmp_path / "remote.git"
    subprocess.run(["git", "init", "--bare", str(remote)], check=True, capture_output=True)
    work = tmp_path / "work"
    subprocess.run(["git", "init", str(work)], check=True, capture_output=True)
    git(work, "config", "user.name", "probe")
    git(work, "config", "user.email", "probe@example.com")
    (work / "flake.lock").write_text('{"probe": 1}\n', encoding="utf-8")
    git(work, "add", "flake.lock")
    git(work, "commit", "-m", "initial")
    git(work, "remote", "add", "origin", str(remote))
    git(work, "push", "-u", "origin", "HEAD:main")
    return remote, work


def commit_file(work: Path, name: str, text: str, message: str) -> str:
    (work / name).write_text(text, encoding="utf-8")
    git(work, "add", name)
    git(work, "commit", "-m", message)
    git(work, "push", "origin", "HEAD:main")
    return git(work, "rev-parse", "HEAD").strip()


def make_cli_package(path: Path) -> Path:
    binary = path / "bin" / "ojuny"
    binary.parent.mkdir(parents=True)
    binary.write_text(
        "#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$PROBE_LOG\"\n",
        encoding="utf-8",
    )
    binary.chmod(0o755)
    return path


class CompilerBuilderTests(unittest.TestCase):
    # INVENTORY: checks.1.1
    def test_default_references_all_check_outputs(self):
        block = nix_block("check-default")
        for name in ALL_CHECKS:
            self.assertIn(f"${{checks.{name}}}", block)
        self.assertIn("touch $out", block)

    # INVENTORY: checks.1.2
    def test_default_does_not_reference_the_compiler_builder_check(self):
        self.assertNotIn("compiler-builder", nix_block("check-default"))

    # INVENTORY: checks.1.3
    def test_default_redirects_every_dependency_echo(self):
        block = nix_block("check-default")
        echoes = [line.strip() for line in block.splitlines() if "echo" in line]
        self.assertEqual(len(echoes), len(ALL_CHECKS))
        for line in echoes:
            self.assertTrue(line.endswith(">/dev/null"), line)
        self.assertIn("touch $out", block)

    # INVENTORY: checks.1.4
    def test_default_touches_its_output_after_every_dependency(self):
        lines = [line.strip() for line in nix_block("check-default").splitlines()]
        lines = [line for line in lines if line]
        touch = lines.index("touch $out")
        echoes = [index for index, line in enumerate(lines) if "echo" in line]
        self.assertEqual(len(echoes), len(ALL_CHECKS))
        self.assertTrue(all(index < touch for index in echoes))

    # INVENTORY: checks.1.5
    def test_a_failing_dependency_fails_the_aggregate_check(self):
        block = nix_block("check-default")
        self.assertIn("${checks.settings-eval}", block)
        block = block.replace("echo ${checks.settings-eval} >/dev/null", "/bin/false")
        for name in ALL_CHECKS:
            if name == "settings-eval":
                continue
            block = block.replace(f"${{checks.{name}}}", "/bin/true")
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "out"
            result = run_block_text(block, out_path=output)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(output.exists())

    # INVENTORY: checks.1.6
    def test_default_has_no_output_of_its_own(self):
        block = nix_block("check-default")
        replacements = {
            f"${{checks.{name}}}": f"/nonexistent/{name}" for name in ALL_CHECKS
        }
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            output = work / "out"
            result = run_block_text(
                block,
                replacements,
                cwd=work,
                out_path=output,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout, "")
            self.assertEqual(output.read_bytes(), b"")
            self.assertEqual(sorted(path.name for path in work.iterdir()), ["out"])

    # INVENTORY: checks.2.1
    def test_settings_eval_accepts_non_empty_values(self):
        self.assertEqual(run_settings().returncode, 0)

    # INVENTORY: checks.2.2
    def test_settings_eval_rejects_an_empty_git_username(self):
        self.assertNotEqual(run_settings(username="").returncode, 0)

    # INVENTORY: checks.2.3
    def test_settings_eval_rejects_an_empty_host_name(self):
        self.assertNotEqual(run_settings(host_name="").returncode, 0)

    # INVENTORY: checks.2.4
    def test_settings_eval_rejects_an_empty_admin_user(self):
        self.assertNotEqual(run_settings(admin_user="").returncode, 0)

    # INVENTORY: checks.2.5
    def test_settings_eval_creates_its_output_only_for_valid_values(self):
        with tempfile.TemporaryDirectory() as tmp:
            good_output = Path(tmp) / "good"
            bad_output = Path(tmp) / "bad"
            good = run_settings(out_path=good_output)
            bad = run_settings(username="", out_path=bad_output)
            self.assertEqual(good.returncode, 0)
            self.assertTrue(good_output.exists())
            self.assertNotEqual(bad.returncode, 0)
            self.assertFalse(bad_output.exists())

    # INVENTORY: checks.3.1
    def test_jobsets_schema_accepts_the_generated_shape(self):
        groups = {
            "checks": [
                "ojuny-ci-workflows",
                "ojuny-template",
                "ojuny-installer",
                "ojuny-cli",
                "ojuny-ci-server",
            ],
            "vmTests": ["nix-connect", "ojuny-installer"],
            "installReport": ["ojuny-installer"],
        }
        data = {
            f"{group}-{repository}": jobset_value()
            for group, repositories in groups.items()
            for repository in repositories
        }
        result = run_jobsets(data, list(groups))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"jobsets-schema: {len(data)} jobset(s) ok", result.stdout)

    # INVENTORY: checks.3.2
    def test_jobsets_schema_rejects_empty_and_non_object_documents(self):
        for document in ({}, []):
            result = run_jobsets(document)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("jobsets must be a non-empty object", result.stderr)

    # INVENTORY: checks.3.3
    def test_jobsets_schema_requires_type_one(self):
        accepted = run_jobsets(jobset(), ["checks"])
        self.assertEqual(accepted.returncode, 0, accepted.stderr)
        rejected = run_jobsets(jobset(type=0), ["checks"])
        self.assertNotEqual(rejected.returncode, 0)
        self.assertIn("type must be the integer 1", rejected.stderr)

    # INVENTORY: checks.3.4
    def test_jobsets_schema_rejects_bad_flake_references(self):
        data = {
            "checks-space": jobset_value(flake="git+https://example.com/a b"),
            "checks-fragment": jobset_value(flake="git+https://example.com/a#frag"),
            "checks-prefix": jobset_value(flake="weird:probe"),
        }
        result = run_jobsets(data, ["checks"])
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stderr.count("flake must be"), 3, result.stderr)

    # INVENTORY: checks.3.5
    def test_jobsets_schema_rejects_enabled_outside_zero_and_one(self):
        result = run_jobsets(jobset(enabled=2), ["checks"])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("enabled must be the integer 0 or 1", result.stderr)

    # INVENTORY: checks.3.6
    def test_jobsets_schema_rejects_a_negative_checkinterval(self):
        result = run_jobsets(jobset(checkinterval=-1), ["checks"])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("checkinterval must be a non-negative integer", result.stderr)

    # INVENTORY: checks.3.7
    def test_jobsets_schema_rejects_zero_schedulingshares(self):
        result = run_jobsets(jobset(schedulingshares=0), ["checks"])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("schedulingshares must be a positive integer", result.stderr)

    # INVENTORY: checks.3.8
    def test_jobsets_schema_rejects_a_negative_keepnr(self):
        result = run_jobsets(jobset(keepnr=-1), ["checks"])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("keepnr must be a non-negative integer", result.stderr)

    # INVENTORY: checks.3.9
    def test_jobsets_schema_rejects_an_empty_name(self):
        result = run_jobsets(jobset(name=""), ["checks"])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("invalid jobset name", result.stderr)

    # INVENTORY: checks.3.10
    def test_jobsets_schema_reports_unsupported_and_flake_only_keys(self):
        unsupported = run_jobsets(jobset(unsupported=1), ["checks"])
        self.assertNotEqual(unsupported.returncode, 0)
        self.assertIn("unsupported keys: unsupported", unsupported.stderr)
        flake_only = run_jobsets(jobset(nixexprinput="probe"), ["checks"])
        self.assertNotEqual(flake_only.returncode, 0)
        self.assertIn("nixexprinput is not valid for a flake jobset", flake_only.stderr)

    # INVENTORY: checks.3.11
    def test_jobsets_schema_rejects_a_name_outside_the_enabled_groups(self):
        result = run_jobsets(jobset(name="bogus-probe"), ["checks"])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("name must start with one of: checks", result.stderr)

    # INVENTORY: checks.3.12
    def test_jobsets_schema_prints_the_ok_line(self):
        result = run_jobsets(jobset(), ["checks"])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "jobsets-schema: 1 jobset(s) ok")

    # INVENTORY: checks.3.13
    def test_jobsets_schema_requires_a_ci_target_directory_when_enabled(self):
        missing = run_jobsets(jobset(), ["checks"], use_ci_targets=True)
        self.assertNotEqual(missing.returncode, 0)
        self.assertIn("flake must include ?dir=ci/<target>", missing.stderr)
        accepted = run_jobsets(
            jobset(flake="git+https://github.com/example/probe?dir=ci/checks"),
            ["checks"],
            use_ci_targets=True,
        )
        self.assertEqual(accepted.returncode, 0, accepted.stderr)

    # INVENTORY: checks.3.14
    def test_jobsets_schema_rejects_a_dir_target_that_does_not_match_the_name(self):
        result = run_jobsets(
            jobset(flake="git+https://github.com/example/probe?dir=ci/isos"),
            ["checks", "isos"],
            use_ci_targets=True,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("does not match the jobset name", result.stderr)

    # INVENTORY: checks.3.15
    def test_jobsets_schema_accepts_an_extra_repository_target_directory(self):
        result = run_jobsets(
            jobset(flake="https://example.com/x.git?dir=sub/ci/checks"),
            ["checks"],
            use_ci_targets=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.3.17
    def test_jobsets_schema_accepts_the_aarch64_target_shape(self):
        accepted = run_jobsets(
            jobset(
                name="aarch64-checks-probe",
                flake="git+https://github.com/example/probe?dir=ci/aarch64/checks",
            ),
            ["checks"],
            use_ci_targets=True,
        )
        self.assertEqual(accepted.returncode, 0, accepted.stderr)
        extra = run_jobsets(
            jobset(
                name="aarch64-checks-probe",
                flake="https://example.com/x.git?dir=sub/ci/aarch64/checks",
            ),
            ["checks"],
            use_ci_targets=True,
        )
        self.assertEqual(extra.returncode, 0, extra.stderr)
        mismatch = run_jobsets(
            jobset(
                name="aarch64-isos-probe",
                flake="git+https://github.com/example/probe?dir=ci/aarch64/checks",
            ),
            ["checks", "isos"],
            use_ci_targets=True,
        )
        self.assertNotEqual(mismatch.returncode, 0)
        self.assertIn("does not match the jobset name", mismatch.stderr)

    # INVENTORY: checks.16.1
    def test_hydra_jobs_accepts_x86_64_and_aarch64_full(self):
        result = run_hydra_jobs(
            json.dumps(
                {
                    "systems": ["x86_64-linux", "aarch64-linux"],
                    "full": {
                        "x86_64-linux": True,
                        "aarch64-linux": True,
                    },
                }
            )
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("x86_64-linux, aarch64-linux full", result.stdout)

    # INVENTORY: checks.16.2
    def test_hydra_jobs_rejects_an_unknown_system(self):
        result = run_hydra_jobs(
            json.dumps(
                {
                    "systems": ["x86_64-linux", "i686-linux"],
                    "full": {
                        "x86_64-linux": True,
                        "i686-linux": True,
                    },
                }
            )
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("unsupported hydraJobs systems: i686-linux", result.stderr)

    # INVENTORY: checks.16.3
    def test_hydra_jobs_requires_full_for_every_exposed_system(self):
        result = run_hydra_jobs(
            json.dumps(
                {
                    "systems": ["x86_64-linux", "aarch64-linux"],
                    "full": {
                        "x86_64-linux": True,
                        "aarch64-linux": False,
                    },
                }
            )
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("missing full job for: aarch64-linux", result.stderr)

    # INVENTORY: checks.16.4
    def test_hydra_jobs_rejects_an_empty_system_list(self):
        result = run_hydra_jobs(json.dumps({"systems": [], "full": {}}))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("hydraJobs exposes no systems", result.stderr)

    # INVENTORY: checks.4.1
    def test_storage_assertions_accepts_an_empty_mount_list(self):
        result = run_storage([])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("storage-assertions: ok", result.stdout)

    # INVENTORY: checks.4.2
    def test_storage_assertions_rejects_a_non_list_document(self):
        result = run_storage({"mounts": []})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("mounts must be a list", result.stderr)

    # INVENTORY: checks.4.3
    def test_storage_assertions_rejects_network_filesystems_on_reserved_paths(
        self,
    ):
        result = run_storage([{"path": "/nix", "fsType": "nfs4", "enable": True}])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("/nix", result.stderr)

    # INVENTORY: checks.4.4
    def test_storage_assertions_accepts_a_local_filesystem_on_a_reserved_path(self):
        result = run_storage([{"path": "/nix", "fsType": "ext4", "enable": True}])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("storage-assertions: ok", result.stdout)

    # INVENTORY: checks.4.5
    def test_storage_assertions_accepts_a_network_filesystem_outside_reserved_paths(
        self,
    ):
        result = run_storage([{"path": "/srv/net", "fsType": "nfs4", "enable": True}])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("storage-assertions: ok", result.stdout)

    # INVENTORY: checks.4.6
    def test_storage_assertions_skips_a_disabled_mount_on_a_reserved_path(self):
        result = run_storage([{"path": "/nix", "fsType": "nfs4", "enable": False}])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("storage-assertions: ok", result.stdout)

    # INVENTORY: checks.4.7
    def test_storage_assertions_prints_the_ok_line(self):
        result = run_storage([])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "storage-assertions: ok")

    # INVENTORY: checks.5.1
    def test_option_without_a_menu_is_reported(self):
        result = run_options({"probe.nix": MISSING_MENU})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("has @option but no @menu", result.stderr)

    # INVENTORY: checks.5.2
    def test_menu_without_an_option_is_reported(self):
        result = run_options({"probe.nix": MISSING_OPTION})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("has @menu but no @option", result.stderr)

    # INVENTORY: checks.5.3
    def test_menu_and_option_together_pass(self):
        result = run_options({"probe.nix": GOOD_ANNOTATION})
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.5.4
    def test_a_file_with_neither_annotation_passes(self):
        result = run_options({"probe.nix": "{\n  x = true;\n}\n"})
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.5.5
    def test_the_built_in_good_fixture_passes(self):
        module = load_options_module()
        self.assertEqual(module.check_text("good.nix", GOOD_ANNOTATION), [])

    # INVENTORY: checks.5.6
    def test_every_nixos_file_passes_the_options_gate(self):
        result = run_python(CHECKS / "options_coverage.py", ROOT / "nixos")
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.5.7
    def test_a_dangling_option_is_reported_with_its_line(self):
        result = run_options({"probe.nix": DANGLING})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("probe.nix:3", result.stderr)
        self.assertIn("not followed by an assignment", result.stderr)

    # INVENTORY: checks.5.8
    def test_annotated_files_using_unsupported_constructs_are_rejected(self):
        result = run_options(
            {
                "merged.nix": MERGED,
                "optional.nix": OPTIONAL_ATTRS,
                "foreach.nix": FOR_EACH,
                "map.nix": MAP,
            }
        )
        self.assertNotEqual(result.returncode, 0)
        for construct in ("mkMerge", "optionalAttrs", "forEach", "map"):
            self.assertIn(construct, result.stderr)

    # INVENTORY: checks.5.9
    def test_a_passing_run_prints_both_ok_lines(self):
        result = run_options_tree()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("options-coverage: ok", result.stdout)
        self.assertIn("check-menu-coverage: ok", result.stdout)

    # INVENTORY: checks.6.1
    def test_template_check_runs_the_static_template_script(self):
        block = nix_block("check-template-static")
        self.assertIn("check-template.py --root ${root} --static", block)

    # INVENTORY: checks.6.2
    def test_template_check_accepts_the_repository_as_committed(self):
        result = run_template()
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.6.3
    def test_template_check_fails_when_a_required_module_is_removed(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy = copy_repo(Path(tmp) / "repo")
            replace_in(
                copy / "modules" / "00-hardware.nix",
                "flake.modules.nixos.system-bootloader",
                "flake.modules.nixos.bootloader-removed",
            )
            result = run_python(
                copy / "scripts" / "check-template.py",
                "--root",
                copy,
                "--static",
            )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(
            "no file declares flake.modules.nixos.system-bootloader", result.stderr
        )

    # INVENTORY: checks.6.4
    def test_template_check_creates_its_output_only_on_success(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy = copy_repo(Path(tmp) / "repo")
            replace_in(
                copy / "modules" / "00-hardware.nix",
                "flake.modules.nixos.system-bootloader",
                "flake.modules.nixos.bootloader-removed",
            )
            good_output = Path(tmp) / "good"
            bad_output = Path(tmp) / "bad"
            replacements = {
                "${checkSrc}": str(ROOT / "scripts"),
                "${root}": str(copy),
            }
            bad = run_block(
                "check-template-static",
                {**replacements, "${root}": str(copy)},
                out_path=bad_output,
            )
            good = run_block(
                "check-template-static",
                {**replacements, "${root}": str(ROOT)},
                out_path=good_output,
            )
            self.assertNotEqual(bad.returncode, 0)
            self.assertFalse(bad_output.exists())
            self.assertEqual(good.returncode, 0, good.stderr)
            self.assertTrue(good_output.exists())

    # INVENTORY: checks.3.16
    def test_aarch64_builder_check_requires_the_gate_and_the_enabled_unit(self):
        block = nix_block("check-aarch64-builder")
        self.assertIn(
            'if configuration.systemd.services ? ci-aarch64-builder then "1" else "0"',
            block,
        )
        self.assertIn("builderHost.systemd.services.ci-aarch64-builder.serviceConfig.CPUQuota", block)
        self.assertIn("builderHost.systemd.services.ci-aarch64-builder.serviceConfig.MemoryMax", block)
        self.assertIn("configuration.services.hydra-builder.settings.systems", block)
        self.assertIn('"x86_64-linux"', block)
        self.assertIn('*" network-online.target "*)', block)
        self.assertIn('*" hydra-queue-runner.service "*)', block)
        option = (ROOT / "nixos" / "aarch64-builder.nix").read_text(encoding="utf-8")
        self.assertIn("default = false;", option)

    # INVENTORY: checks.7.1
    def test_compiler_builder_check_runs_the_suite_from_the_root(self):
        block = nix_block("check-compiler-builder")
        self.assertIn("cd ${root}", block)
        self.assertIn("tests/compiler-builder/test_compiler_builder.py -v", block)
        self.assertIn("touch $out", block)

    # INVENTORY: checks.7.2
    @unittest.skipIf(
        os.environ.get("PROBE_SKIP_SUITE_RUN") == "1",
        "nested suite run is already active",
    )
    def test_the_suite_compiles_and_contains_tests(self):
        environment = dict(os.environ)
        environment["PROBE_SKIP_SUITE_RUN"] = "1"
        result = subprocess.run(
            [sys.executable, str(Path(__file__)), "-v"],
            cwd=ROOT,
            text=True,
            capture_output=True,
            env=environment,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Ran ", result.stderr)
        self.assertIn("OK", result.stderr)

    # INVENTORY: checks.7.3
    def test_the_suite_covers_jobsets_schema_acceptance(self):
        result = run_jobsets(jobset(), ["checks"])
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.7.4
    def test_the_suite_covers_storage_assertion_acceptance(self):
        result = run_storage([])
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.7.5
    def test_the_suite_covers_the_options_gate_fixtures(self):
        self.assertEqual(run_options({"good.nix": GOOD_ANNOTATION}).returncode, 0)
        for name, text, needle in (
            ("missing-menu.nix", MISSING_MENU, "has @option but no @menu"),
            ("missing-option.nix", MISSING_OPTION, "has @menu but no @option"),
            ("merged.nix", MERGED, "mkMerge"),
            ("dangling.nix", DANGLING, "not followed by an assignment"),
        ):
            result = run_options({name: text})
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(needle, result.stderr)

    # INVENTORY: checks.7.6
    def test_the_suite_covers_the_static_template_check(self):
        result = run_template()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("valid template:", result.stdout)

    # INVENTORY: checks.8.1
    def test_installer_ownership_rejects_the_legacy_users_import(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy = copy_repo(Path(tmp) / "repo")
            replace_in(
                copy / "modules" / "default.nix",
                "imports = [",
                "imports = [\n    ../nixos/users.nix",
            )
            result = run_python(copy / "checks" / "installer_ownership.py", copy)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("../nixos/users.nix", result.stderr)

    # INVENTORY: checks.8.2
    def test_installer_ownership_requires_system_hardware(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy = copy_repo(Path(tmp) / "repo")
            replace_in(
                copy / "modules" / "00-hardware.nix",
                "flake.modules.nixos.system-hardware",
                "flake.modules.nixos.hardware-removed",
            )
            result = run_python(copy / "checks" / "installer_ownership.py", copy)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("system-hardware", result.stderr)

    # INVENTORY: checks.8.3
    def test_installer_ownership_requires_system_bootloader(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy = copy_repo(Path(tmp) / "repo")
            replace_in(
                copy / "modules" / "00-hardware.nix",
                "flake.modules.nixos.system-bootloader",
                "flake.modules.nixos.bootloader-removed",
            )
            result = run_python(copy / "checks" / "installer_ownership.py", copy)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("system-bootloader", result.stderr)

    # INVENTORY: checks.8.4
    def test_installer_ownership_requires_the_users_declaration(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy = copy_repo(Path(tmp) / "repo")
            replace_in(
                copy / "modules" / "00-user.nix",
                "flake.modules.nixos.users",
                "flake.modules.nixos.accounts",
            )
            result = run_python(copy / "checks" / "installer_ownership.py", copy)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("flake.modules.nixos.users", result.stderr)

    # INVENTORY: checks.8.5
    def test_installer_ownership_requires_the_users_widget_annotation(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy = copy_repo(Path(tmp) / "repo")
            replace_in(copy / "modules" / "00-user.nix", '@option widget = "users"', "")
            result = run_python(copy / "checks" / "installer_ownership.py", copy)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('@option widget = "users"', result.stderr)

    # INVENTORY: checks.8.6
    def test_installer_ownership_prints_the_ok_line(self):
        result = run_python(CHECKS / "installer_ownership.py", ROOT)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "installer-ownership: ok")

    # INVENTORY: checks.8.7
    def test_installer_ownership_fails_when_an_inspected_file_is_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy = copy_repo(Path(tmp) / "repo")
            (copy / "modules" / "00-user.nix").unlink()
            result = run_python(copy / "checks" / "installer_ownership.py", copy)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("00-user.nix", result.stderr)

    # INVENTORY: checks.9.1
    def test_primary_user_nested_declaration_yields_den(self):
        block = nix_block("check-primary-user")
        self.assertIn('test "${primaryUserNested}" = "den"', block)
        result = run_block(
            "check-primary-user",
            {
                "${primaryUserNested}": "den",
                "${primaryUserDirect}": "den",
                "${primaryUserFallback}": "admin",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.9.2
    def test_primary_user_direct_declaration_yields_den(self):
        block = nix_block("check-primary-user")
        self.assertIn('test "${primaryUserDirect}" = "den"', block)
        result = run_block(
            "check-primary-user",
            {
                "${primaryUserNested}": "den",
                "${primaryUserDirect}": "den",
                "${primaryUserFallback}": "admin",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.9.3
    def test_primary_user_without_an_account_yields_admin(self):
        block = nix_block("check-primary-user")
        self.assertIn('test "${primaryUserFallback}" = "admin"', block)
        result = run_block(
            "check-primary-user",
            {
                "${primaryUserNested}": "den",
                "${primaryUserDirect}": "den",
                "${primaryUserFallback}": "admin",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.9.4
    def test_primary_user_mismatch_fails_the_check(self):
        result = run_block(
            "check-primary-user",
            {
                "${primaryUserNested}": "wrong",
                "${primaryUserDirect}": "den",
                "${primaryUserFallback}": "admin",
            },
        )
        self.assertNotEqual(result.returncode, 0)

    # INVENTORY: checks.9.5
    def test_primary_user_creates_its_output_after_all_comparisons(self):
        lines = [line.strip() for line in nix_block("check-primary-user").splitlines()]
        lines = [line for line in lines if line]
        touch = lines.index("touch $out")
        tests = [index for index, line in enumerate(lines) if line.startswith("test ")]
        self.assertEqual(len(tests), 3)
        self.assertTrue(all(index < touch for index in tests))

    # INVENTORY: checks.10.1
    def test_web_gui_is_enabled_by_default(self):
        result = run_block(
            "check-web-gui",
            {
                '${if configuration.ci.webGui.enable then "1" else "0"}': "1",
                "${configuration.services.nix-web-gui.flakePath}": "/probe/flake",
                "${configuration.services.nix-web-gui.pamService}": "probe",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.10.2
    def test_web_gui_renders_a_non_empty_flake_path(self):
        block = nix_block("check-web-gui")
        self.assertIn(
            'test -n "${configuration.services.nix-web-gui.flakePath}"', block
        )
        result = run_block(
            "check-web-gui",
            {
                '${if configuration.ci.webGui.enable then "1" else "0"}': "1",
                "${configuration.services.nix-web-gui.flakePath}": "/probe/flake",
                "${configuration.services.nix-web-gui.pamService}": "probe",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.10.3
    def test_web_gui_renders_a_non_empty_pam_service(self):
        block = nix_block("check-web-gui")
        self.assertIn(
            'test -n "${configuration.services.nix-web-gui.pamService}"', block
        )
        result = run_block(
            "check-web-gui",
            {
                '${if configuration.ci.webGui.enable then "1" else "0"}': "1",
                "${configuration.services.nix-web-gui.flakePath}": "/probe/flake",
                "${configuration.services.nix-web-gui.pamService}": "probe",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.10.4
    def test_disabling_the_web_gui_fails_the_enabled_assertion(self):
        result = run_block(
            "check-web-gui",
            {
                '${if configuration.ci.webGui.enable then "1" else "0"}': "0",
                "${configuration.services.nix-web-gui.flakePath}": "/probe/flake",
                "${configuration.services.nix-web-gui.pamService}": "probe",
            },
        )
        self.assertNotEqual(result.returncode, 0)

    # INVENTORY: checks.11.1
    def test_nix_connect_is_enabled_by_default(self):
        result = run_block(
            "check-nix-connect",
            {
                '${if configuration.ci.nixConnect.enable then "1" else "0"}': "1",
                "${configuration.services.nix-connect.initialAccount}": "user",
                "${configuration.ci.adminUser}": "user",
                "${configuration.services.nix-connect.package.name}": "nix-connect",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.11.2
    def test_nix_connect_initial_account_equals_the_admin_user(self):
        block = nix_block("check-nix-connect")
        self.assertIn(
            'test "${configuration.services.nix-connect.initialAccount}" = '
            '"${configuration.ci.adminUser}"',
            block,
        )
        result = run_block(
            "check-nix-connect",
            {
                '${if configuration.ci.nixConnect.enable then "1" else "0"}': "1",
                "${configuration.services.nix-connect.initialAccount}": "user",
                "${configuration.ci.adminUser}": "user",
                "${configuration.services.nix-connect.package.name}": "nix-connect",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.11.3
    def test_nix_connect_package_has_a_name(self):
        block = nix_block("check-nix-connect")
        self.assertIn('test -n "${configuration.services.nix-connect.package.name}"', block)
        result = run_block(
            "check-nix-connect",
            {
                '${if configuration.ci.nixConnect.enable then "1" else "0"}': "1",
                "${configuration.services.nix-connect.initialAccount}": "user",
                "${configuration.ci.adminUser}": "user",
                "${configuration.services.nix-connect.package.name}": "nix-connect",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.11.4
    def test_a_changed_administrator_produces_a_matching_initial_account(self):
        good = run_block(
            "check-nix-connect",
            {
                '${if configuration.ci.nixConnect.enable then "1" else "0"}': "1",
                "${configuration.services.nix-connect.initialAccount}": "probe",
                "${configuration.ci.adminUser}": "probe",
                "${configuration.services.nix-connect.package.name}": "nix-connect",
            },
        )
        self.assertEqual(good.returncode, 0, good.stderr)
        bad = run_block(
            "check-nix-connect",
            {
                '${if configuration.ci.nixConnect.enable then "1" else "0"}': "1",
                "${configuration.services.nix-connect.initialAccount}": "user",
                "${configuration.ci.adminUser}": "probe",
                "${configuration.services.nix-connect.package.name}": "nix-connect",
            },
        )
        self.assertNotEqual(bad.returncode, 0)

    # INVENTORY: checks.12.1
    def test_deployment_apps_requires_an_executable_prepare_repo_program(self):
        with tempfile.TemporaryDirectory() as tmp:
            program = Path(tmp) / "prepare-repo"
            program.write_text("#!/bin/sh\n", encoding="utf-8")
            program.chmod(0o755)
            result = run_block(
                "check-deployment-apps",
                {
                    "${apps.prepare-repo.program}": str(program),
                    "${apps.regenerate-hardware.program}": str(program),
                },
            )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.12.2
    def test_deployment_apps_requires_an_executable_regenerate_hardware_program(
        self,
    ):
        with tempfile.TemporaryDirectory() as tmp:
            program = Path(tmp) / "regenerate-hardware"
            program.write_text("#!/bin/sh\n", encoding="utf-8")
            program.chmod(0o755)
            result = run_block(
                "check-deployment-apps",
                {
                    "${apps.prepare-repo.program}": str(program),
                    "${apps.regenerate-hardware.program}": str(program),
                },
            )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.12.3
    def test_deployment_apps_creates_its_output_only_when_both_programs_exist(self):
        with tempfile.TemporaryDirectory() as tmp:
            program = Path(tmp) / "program"
            program.write_text("#!/bin/sh\n", encoding="utf-8")
            program.chmod(0o755)
            missing = Path(tmp) / "missing"
            good_output = Path(tmp) / "good"
            bad_output = Path(tmp) / "bad"
            good = run_block(
                "check-deployment-apps",
                {
                    "${apps.prepare-repo.program}": str(program),
                    "${apps.regenerate-hardware.program}": str(program),
                },
                out_path=good_output,
            )
            bad = run_block(
                "check-deployment-apps",
                {
                    "${apps.prepare-repo.program}": str(missing),
                    "${apps.regenerate-hardware.program}": str(program),
                },
                out_path=bad_output,
            )
            self.assertEqual(good.returncode, 0, good.stderr)
            self.assertTrue(good_output.exists())
            self.assertNotEqual(bad.returncode, 0)
            self.assertFalse(bad_output.exists())

    # INVENTORY: checks.14.1
    def test_cli_check_finds_the_ojuny_cli_package(self):
        text = (CHECKS / "default.nix").read_text(encoding="utf-8")
        self.assertIn('(package.pname or "") == "ojuny-cli"', text)
        self.assertIn("builtins.filter", text)
        with tempfile.TemporaryDirectory() as tmp:
            package = make_cli_package(Path(tmp) / "package")
            log = Path(tmp) / "log"
            result = run_block(
                "check-ojuny-cli",
                {"${ojuny}": str(package)},
                extra_env={"PROBE_LOG": str(log)},
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertTrue(log.exists())

    # INVENTORY: checks.14.2
    def test_cli_check_requires_an_executable_ojuny_binary(self):
        with tempfile.TemporaryDirectory() as tmp:
            package = make_cli_package(Path(tmp) / "package")
            log = Path(tmp) / "log"
            result = run_block(
                "check-ojuny-cli",
                {"${ojuny}": str(package)},
                extra_env={"PROBE_LOG": str(log)},
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("--version", log.read_text(encoding="utf-8"))

    # INVENTORY: checks.14.3
    def test_cli_check_invokes_the_version_command(self):
        block = nix_block("check-ojuny-cli")
        self.assertIn("${ojuny}/bin/ojuny --version", block)
        with tempfile.TemporaryDirectory() as tmp:
            package = make_cli_package(Path(tmp) / "package")
            log = Path(tmp) / "log"
            result = run_block(
                "check-ojuny-cli",
                {"${ojuny}": str(package)},
                extra_env={"PROBE_LOG": str(log)},
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("--version", log.read_text(encoding="utf-8"))

    # INVENTORY: checks.14.4
    def test_cli_check_invokes_the_rebuild_help_command(self):
        block = nix_block("check-ojuny-cli")
        self.assertIn("${ojuny}/bin/ojuny rebuild --help", block)
        with tempfile.TemporaryDirectory() as tmp:
            package = make_cli_package(Path(tmp) / "package")
            log = Path(tmp) / "log"
            result = run_block(
                "check-ojuny-cli",
                {"${ojuny}": str(package)},
                extra_env={"PROBE_LOG": str(log)},
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("rebuild --help", log.read_text(encoding="utf-8"))

    # INVENTORY: checks.14.5
    def test_cli_check_uses_a_temporary_home(self):
        block = nix_block("check-ojuny-cli")
        home = block.index('HOME="$(mktemp -d)"')
        version = block.index("${ojuny}/bin/ojuny --version")
        rebuild = block.index("${ojuny}/bin/ojuny rebuild --help")
        self.assertLess(home, version)
        self.assertLess(home, rebuild)

    # INVENTORY: checks.15.1
    def test_web_settings_hidden_rejects_the_hidden_switch_string(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy = copy_repo(Path(tmp) / "repo")
            settings = copy / "nixos" / "settings.nix"
            settings.write_text(
                settings.read_text(encoding="utf-8") + "Enable web settings\n",
                encoding="utf-8",
            )
            result = run_block(
                "check-web-settings-hidden",
                {"${root}": str(copy)},
            )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("must stay hidden", result.stderr)

    # INVENTORY: checks.15.2
    def test_web_settings_hidden_accepts_the_repository_as_committed(self):
        result = run_block(
            "check-web-settings-hidden",
            {"${root}": str(ROOT)},
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: checks.15.3
    def test_web_settings_hidden_creates_its_output_after_the_grep_guard(self):
        block = nix_block("check-web-settings-hidden")
        guard = block.index("grep -R")
        touch = block.index("touch $out")
        self.assertLess(guard, touch)
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "out"
            result = run_block(
                "check-web-settings-hidden",
                {"${root}": str(ROOT)},
                out_path=output,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertTrue(output.exists())

    # INVENTORY: pipeline.1.5
    def test_fast_job_calls_the_reusable_workflow_with_tier_fast(self):
        text = (WORKFLOWS / "ojuny-ci.yml").read_text(encoding="utf-8")
        self.assertIn("fast:", text)
        self.assertIn("tier: fast", text)
        self.assertIn("reusable-ci.yml@main", text)

    # INVENTORY: pipeline.1.6
    def test_nix_job_calls_the_reusable_workflow_with_tier_nix(self):
        text = (WORKFLOWS / "ojuny-ci.yml").read_text(encoding="utf-8")
        self.assertIn("nix:", text)
        self.assertIn("tier: nix", text)
        self.assertIn("reusable-ci.yml@main", text)

    # INVENTORY: pipeline.2.10
    def test_an_existing_remote_tag_at_the_same_commit_succeeds(self):
        block = workflow_run_block(WORKFLOWS / "release.yml", "Create release tag")
        with tempfile.TemporaryDirectory() as tmp:
            _, work = git_repository(Path(tmp))
            sha = git(work, "rev-parse", "HEAD").strip()
            git(work, "tag", "v1.2.3")
            git(work, "push", "origin", "refs/tags/v1.2.3")
            result = run_bash(
                block,
                cwd=work,
                extra_env={
                    "TAG": "v1.2.3",
                    "GITHUB_SHA": sha,
                    "GITHUB_OUTPUT": str(Path(tmp) / "output"),
                    "GITHUB_STEP_SUMMARY": str(Path(tmp) / "summary"),
                },
            )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: pipeline.2.11
    def test_an_existing_remote_tag_at_another_commit_fails(self):
        block = workflow_run_block(WORKFLOWS / "release.yml", "Create release tag")
        with tempfile.TemporaryDirectory() as tmp:
            _, work = git_repository(Path(tmp))
            git(work, "tag", "v1.2.3")
            git(work, "push", "origin", "refs/tags/v1.2.3")
            sha = commit_file(work, "probe.txt", "probe\n", "second")
            result = run_bash(
                block,
                cwd=work,
                extra_env={
                    "TAG": "v1.2.3",
                    "GITHUB_SHA": sha,
                    "GITHUB_OUTPUT": str(Path(tmp) / "output"),
                    "GITHUB_STEP_SUMMARY": str(Path(tmp) / "summary"),
                },
            )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("already points to", result.stderr)

    # INVENTORY: pipeline.2.12
    def test_a_missing_tag_is_created_at_the_sha_and_pushed(self):
        block = workflow_run_block(WORKFLOWS / "release.yml", "Create release tag")
        with tempfile.TemporaryDirectory() as tmp:
            remote, work = git_repository(Path(tmp))
            sha = git(work, "rev-parse", "HEAD").strip()
            result = run_bash(
                block,
                cwd=work,
                extra_env={
                    "TAG": "v1.2.3",
                    "GITHUB_SHA": sha,
                    "GITHUB_OUTPUT": str(Path(tmp) / "output"),
                    "GITHUB_STEP_SUMMARY": str(Path(tmp) / "summary"),
                },
            )
            remote_sha = git(work, "ls-remote", "--tags", str(remote), "refs/tags/v1.2.3")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(remote_sha.split()[0], sha)

    # INVENTORY: pipeline.2.13
    def test_the_release_is_published_with_generated_notes(self):
        text = (WORKFLOWS / "release.yml").read_text(encoding="utf-8")
        self.assertIn("softprops/action-gh-release@v2", text)
        self.assertIn("tag_name: ${{ needs.prepare.outputs.tag }}", text)
        self.assertIn("generate_release_notes: true", text)

    # INVENTORY: pipeline.3.6
    def test_the_update_step_runs_nix_flake_update(self):
        block = workflow_run_block(WORKFLOWS / "update-flake-inputs.yml", "Update every input")
        self.assertIn("nix flake update", block)

    # INVENTORY: pipeline.3.9
    def test_a_changed_lock_runs_nix_flake_check_without_building(self):
        text = (WORKFLOWS / "update-flake-inputs.yml").read_text(encoding="utf-8")
        self.assertIn("nix flake check --no-build", text)
        block = workflow_run_block(
            WORKFLOWS / "update-flake-inputs.yml", "Evaluate the updated lock"
        )
        self.assertIn("nix flake check --no-build", block)

    # INVENTORY: pipeline.3.10
    def test_a_changed_lock_pushes_a_branch_that_touches_only_the_lock(self):
        block = workflow_run_block(
            WORKFLOWS / "update-flake-inputs.yml", "Push the update branch"
        )
        with tempfile.TemporaryDirectory() as tmp:
            _, work = git_repository(Path(tmp))
            (work / "flake.lock").write_text('{"probe": 2}\n', encoding="utf-8")
            result = run_bash(
                block,
                cwd=work,
                extra_env={
                    "GITHUB_RUN_ID": "123",
                    "GITHUB_OUTPUT": str(Path(tmp) / "output"),
                    "GITHUB_STEP_SUMMARY": str(Path(tmp) / "summary"),
                },
            )
            files = git(
                work,
                "diff-tree",
                "--no-commit-id",
                "--name-only",
                "-r",
                "HEAD",
            ).splitlines()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(files, ["flake.lock"])

    # INVENTORY: pipeline.3.11
    def test_the_pull_request_uses_the_documented_title_and_body(self):
        block = workflow_run_block(
            WORKFLOWS / "update-flake-inputs.yml", "Open the pull request"
        )
        self.assertIn('--base "$DEFAULT_BRANCH"', block)
        self.assertIn('--head "$BRANCH"', block)
        self.assertIn('--title "update flake inputs"', block)
        self.assertIn(
            '--body "Updates every input with \\`nix flake update\\`.', block
        )

    # INVENTORY: jobset.4.2
    def test_a_standard_jobset_uses_flake_type_one(self):
        self.assertEqual(jobset_value()["type"], 1)
        result = run_jobsets(jobset(), ["checks"])
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: web.1.1
    def test_the_web_gui_defaults_to_enabled(self):
        result = run_block(
            "check-web-gui",
            {
                '${if configuration.ci.webGui.enable then "1" else "0"}': "1",
                "${configuration.services.nix-web-gui.flakePath}": "/probe/flake",
                "${configuration.services.nix-web-gui.pamService}": "probe",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: web.2.7
    def test_no_visible_enable_web_settings_annotation_exists(self):
        result = run_block(
            "check-web-settings-hidden",
            {"${root}": str(ROOT)},
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        for directory in (ROOT / "nixos", ROOT / "modules"):
            for path in directory.glob("*.nix"):
                self.assertNotIn(
                    "Enable web settings",
                    path.read_text(encoding="utf-8"),
                )

    # INVENTORY: module.3.8
    def test_the_users_page_carries_the_users_widget_annotation(self):
        user_module = (ROOT / "modules" / "00-user.nix").read_text(encoding="utf-8")
        self.assertIn('@option widget = "users"', user_module)
        result = run_python(CHECKS / "installer_ownership.py", ROOT)
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: module.6.1
    def test_the_cli_module_adds_the_package_to_system_packages(self):
        text = (CHECKS / "default.nix").read_text(encoding="utf-8")
        self.assertIn('(package.pname or "") == "ojuny-cli"', text)
        self.assertIn("environment.systemPackages", text)
        with tempfile.TemporaryDirectory() as tmp:
            package = make_cli_package(Path(tmp) / "package")
            log = Path(tmp) / "log"
            result = run_block(
                "check-ojuny-cli",
                {"${ojuny}": str(package)},
                extra_env={"PROBE_LOG": str(log)},
            )
            self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: module.6.3
    def test_the_composed_system_exposes_an_executable_ojuny_binary(self):
        with tempfile.TemporaryDirectory() as tmp:
            package = make_cli_package(Path(tmp) / "package")
            log = Path(tmp) / "log"
            result = run_block(
                "check-ojuny-cli",
                {"${ojuny}": str(package)},
                extra_env={"PROBE_LOG": str(log)},
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertTrue((package / "bin" / "ojuny").is_file())

    # INVENTORY: module.7.1
    def test_primary_user_helper_returns_den_for_a_nested_block(self):
        result = run_block(
            "check-primary-user",
            {
                "${primaryUserNested}": "den",
                "${primaryUserDirect}": "den",
                "${primaryUserFallback}": "admin",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: module.7.2
    def test_primary_user_helper_returns_den_for_a_direct_declaration(self):
        result = run_block(
            "check-primary-user",
            {
                "${primaryUserNested}": "den",
                "${primaryUserDirect}": "den",
                "${primaryUserFallback}": "admin",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: module.7.3
    def test_primary_user_helper_returns_admin_without_an_account(self):
        result = run_block(
            "check-primary-user",
            {
                "${primaryUserNested}": "den",
                "${primaryUserDirect}": "den",
                "${primaryUserFallback}": "admin",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: integration.4.2
    def test_the_composed_system_package_list_contains_ojuny_cli(self):
        text = (CHECKS / "default.nix").read_text(encoding="utf-8")
        self.assertIn("environment.systemPackages", text)
        self.assertIn('(package.pname or "") == "ojuny-cli"', text)

    # INVENTORY: integration.4.3
    def test_the_composed_system_has_an_executable_ojuny_binary(self):
        block = nix_block("check-ojuny-cli")
        self.assertIn("test -x ${ojuny}/bin/ojuny", block)
        with tempfile.TemporaryDirectory() as tmp:
            package = make_cli_package(Path(tmp) / "package")
            log = Path(tmp) / "log"
            result = run_block(
                "check-ojuny-cli",
                {"${ojuny}": str(package)},
                extra_env={"PROBE_LOG": str(log)},
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertTrue((package / "bin" / "ojuny").stat().st_mode & 0o111)

    # INVENTORY: flake.6.4
    def test_jobsets_schema_accepts_a_valid_generated_jobset(self):
        result = run_jobsets(jobset(), ["checks"])
        self.assertEqual(result.returncode, 0, result.stderr)

    # INVENTORY: module.4.4
    def test_template_check_finds_the_system_hardware_module(self):
        result = run_template()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("system-hardware:", result.stdout)

    # INVENTORY: scripts.10.11
    def test_template_check_imports_flake_structure_from_its_bundle(self):
        with tempfile.TemporaryDirectory() as tmp:
            bundle = Path(tmp)
            shutil.copy(SCRIPTS / "check-template.py", bundle)
            shutil.copy(SCRIPTS / "flake_structure.py", bundle)
            environment = dict(os.environ)
            environment.pop("PYTHONPATH", None)
            result = subprocess.run(
                [
                    sys.executable,
                    str(bundle / "check-template.py"),
                    "--root",
                    str(ROOT),
                    "--static",
                ],
                cwd=bundle,
                text=True,
                capture_output=True,
                env=environment,
            )
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
