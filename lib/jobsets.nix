{
  lib,
  ci,
}:

let
  repoName = standard: (ci.git.repositories.${standard}.name or standard);

  repoUrl =
    standard:
    if ci.git.protocol == "ssh" then
      "git+ssh://git@${ci.git.host}/${ci.git.username}/${repoName standard}"
    else
      "git+https://${ci.git.host}/${ci.git.username}/${repoName standard}";

  standardRepositories = [
    "ojuny-ci-workflows"
    "ojuny-template"
    "ojuny-installer"
    "ojuny-cli"
    "ojuny-desktop"
    "ojuny-manual"
    "ojuny-site"
    "ojuny-patches"
    "ojuny-test-flakes"
    "nix-cache-discovery"
    "nix-builder-discovery"
    "nix-connect"
    "nix-cleaner"
    "nix-settings-gui"
    "nix-web-gui"
    "ojuny-welcome"
    "ojuny-login-splash"
    "nom-cache-discovery"
    "nix-regedit"
    "nix-shell-gui"
    "simple-nix-update-gui"
    "ojuny-ci-server"
    "ojuny-pentest-server"
    "ojuny-console-desktop"
    "ojuny-minimal-template"
    "ojuny-minimal-installer"
  ];

  targets = {
    build = lib.subtractLists [ "ojuny-patches" "ojuny-test-flakes" ] standardRepositories;
    checks = standardRepositories;
    vmTests = [
      "nix-cache-discovery"
      "nix-builder-discovery"
      "nix-connect"
      "nom-cache-discovery"
      "ojuny-installer"
      "ojuny-console-desktop"
      "ojuny-template"
      "simple-nix-update-gui"
      "ojuny-minimal-installer"
      "nix-regedit"
      "nix-shell-gui"
      "nix-web-gui"
      "ojuny-manual"
      "ojuny-welcome"
    ];
    isos = [
      "ojuny-installer"
      "ojuny-minimal-installer"
    ];
    persistentImage = [ "ojuny-installer" ];
    reproducibility = [ "ojuny-installer" ];
    acceptance = [ "ojuny-installer" ];
    installReport = [ "ojuny-installer" ];
  };

  targetNames = lib.attrNames targets;

  disabledRepositories = ci.jobs.disabledRepositories or [ ];

  targetRepositories =
    target: lib.filter (repo: !(lib.elem repo disabledRepositories)) targets.${target};

  repoTargets = repo: lib.filter (target: target != "") (lib.splitString " " repo.groups);

  useCiTargets = ci.jobs.useCiTargets or false;

  targetDir =
    repo: target: if (repo.dir or "") == "" then "ci/${target}" else "${repo.dir}/ci/${target}";

  repoFlake =
    repo: target:
    let
      base =
        if repo.ref == "" then
          repo.url
        else if
          lib.hasPrefix "github:" repo.url
          || lib.hasPrefix "gitlab:" repo.url
          || lib.hasPrefix "sourcehut:" repo.url
        then
          "${repo.url}/${repo.ref}"
        else
          "${repo.url}?ref=${repo.ref}";
      separator = if lib.hasInfix "?" base then "&" else "?";
      dir = if useCiTargets then targetDir repo target else (repo.dir or "");
    in
    if dir == "" then base else "${base}${separator}dir=${dir}";

  mkJobset = target: standard: {
    enabled = 1;
    type = 1;
    flake = if useCiTargets then "${repoUrl standard}?dir=ci/${target}" else repoUrl standard;
    description = "Ojuny CI for ${repoName standard}";
    checkinterval = 300;
    schedulingshares = 100;
    emailoverride = "";
    keepnr = 3;
  };

  mkExtraJobset = target: repo: {
    enabled = 1;
    type = 1;
    flake = repoFlake repo target;
    description = "Ojuny CI for ${repo.name}";
    checkinterval = 300;
    schedulingshares = 100;
    emailoverride = "";
    keepnr = 3;
  };

  enabledTargets = lib.filter (target: ci.jobs.${target}.enable) targetNames;

  standardJobs = lib.concatMap (
    target:
    map (repo: {
      name = "${target}-${repo}";
      value = mkJobset target repo;
    }) (targetRepositories target)
  ) enabledTargets;

  extraRepositories = lib.filter (repo: !(lib.elem repo.name disabledRepositories)) (
    ci.jobs.extraRepositories or [ ]
  );

  extraJobs = lib.concatMap (
    repo:
    map (target: {
      name = "${target}-${repo.name}";
      value = mkExtraJobset target repo;
    }) (repoTargets repo)
  ) extraRepositories;

  allJobs = standardJobs ++ extraJobs;

  extraComplete = lib.all (
    repo: repo.name != "" && repo.url != "" && repoTargets repo != [ ]
  ) extraRepositories;

  extraTargetsKnown = lib.all (
    repo: lib.all (target: lib.elem target targetNames) (repoTargets repo)
  ) extraRepositories;

  extraNamesUnique = lib.length (lib.attrNames (lib.listToAttrs allJobs)) == lib.length allJobs;
in
assert lib.assertMsg extraComplete
  "ci.jobs.extraRepositories needs a name, a url and at least one group on every entry";
assert lib.assertMsg extraTargetsKnown
  "ci.jobs.extraRepositories groups must be one of: ${lib.concatStringsSep ", " targetNames}";
assert lib.assertMsg extraNamesUnique
  "ci.jobs.extraRepositories entries collide with another jobset name";
lib.listToAttrs allJobs
