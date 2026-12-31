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
    "obunny-template"
    "ojuny-console-template"
    "ojuny-home-server-template"
    "ojuny-modular-server"
    "ojuny-server-modules"
    "ojuny-cluster"
    "ojuny-liveimg"
    "ojuny-media-creator"
    "ojuny-psuedoterm-desktop"
    "obunny-desktop"
    "ojuny-pro-desktop"
    "desktop-scratchpad"
    "nix-cve"
    "nixpkgs-fexwrapped"
    "wvkbd"
    "raven"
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
      "obunny-template"
      "ojuny-console-template"
      "ojuny-cluster"
      "nix-cve"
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

  aarch64Targets = {
    build = [
      "nix-connect"
      "nix-regedit"
      "ojuny-console-desktop"
      "nix-cache-discovery"
      "simple-nix-update-gui"
      "nix-shell-gui"
      "ojuny-desktop"
      "ojuny-manual"
      "ojuny-minimal-template"
      "nix-builder-discovery"
      "nom-cache-discovery"
      "nix-settings-gui"
      "nix-web-gui"
      "ojuny-site"
      "nix-cleaner"
      "ojuny-welcome"
      "ojuny-ci-workflows"
      "ojuny-cli"
      "ojuny-ci-server"
    ];
    checks = [
      "nix-connect"
      "nix-regedit"
      "ojuny-console-desktop"
      "nix-cache-discovery"
      "simple-nix-update-gui"
      "nix-shell-gui"
      "ojuny-desktop"
      "ojuny-manual"
      "ojuny-minimal-template"
      "nix-builder-discovery"
      "nom-cache-discovery"
      "nix-settings-gui"
      "nix-web-gui"
      "ojuny-site"
      "nix-cleaner"
      "ojuny-welcome"
      "ojuny-ci-workflows"
      "ojuny-cli"
      "ojuny-ci-server"
      "ojuny-login-splash"
      "ojuny-patches"
    ];
  };

  targetNames = lib.attrNames targets;

  disabledRepositories = ci.jobs.disabledRepositories or [ ];

  targetRepositories =
    target: lib.filter (repo: !(lib.elem repo disabledRepositories)) targets.${target};

  aarch64TargetRepositories =
    target: lib.filter (repo: !(lib.elem repo disabledRepositories)) (aarch64Targets.${target} or [ ]);

  repoTargets = repo: lib.filter (target: target != "") (lib.splitString " " repo.groups);

  useCiTargets = ci.jobs.useCiTargets or false;

  systemEnabled = {
    x86_64 = ci.jobs.systems.x86_64.enable or true;
    aarch64 = ci.jobs.systems.aarch64.enable or false;
  };

  targetDir =
    repo: target: if (repo.dir or "") == "" then "ci/${target}" else "${repo.dir}/ci/${target}";

  aarch64TargetDir =
    repo: target:
    if (repo.dir or "") == "" then "ci/aarch64/${target}" else "${repo.dir}/ci/aarch64/${target}";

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

  mkAarch64Jobset = target: standard: {
    enabled = 1;
    type = 1;
    flake = "${repoUrl standard}?dir=ci/aarch64/${target}";
    description = "Ojuny CI for ${repoName standard} (aarch64)";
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

  x86Jobs = lib.optionals systemEnabled.x86_64 (
    lib.concatMap (
      target:
      map (repo: {
        name = "${target}-${repo}";
        value = mkJobset target repo;
      }) (targetRepositories target)
    ) enabledTargets
  );

  aarch64Jobs = lib.optionals (systemEnabled.aarch64 && useCiTargets) (
    lib.concatMap (
      target:
      map (repo: {
        name = "aarch64-${target}-${repo}";
        value = mkAarch64Jobset target repo;
      }) (aarch64TargetRepositories target)
    ) enabledTargets
  );

  extraRepositories = lib.filter (repo: !(lib.elem repo.name disabledRepositories)) (
    ci.jobs.extraRepositories or [ ]
  );

  extraJobs = lib.optionals systemEnabled.x86_64 (
    lib.concatMap (
      repo:
      map (target: {
        name = "${target}-${repo.name}";
        value = mkExtraJobset target repo;
      }) (repoTargets repo)
    ) extraRepositories
  );

  allJobs = x86Jobs ++ aarch64Jobs ++ extraJobs;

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
assert lib.assertMsg (!systemEnabled.aarch64 || useCiTargets)
  "ci.jobs.systems.aarch64.enable requires ci.jobs.useCiTargets";
assert lib.assertMsg (systemEnabled.x86_64 || systemEnabled.aarch64)
  "at least one of ci.jobs.systems.x86_64.enable and ci.jobs.systems.aarch64.enable must be on";
lib.listToAttrs allJobs
