# Flake checks for the light-nix inventory entries of ojuny-ci-server.
# Each entry names the coverage ID it proves in the comment above it.
{
  pkgs,
  configuration,
  self,
  nixpkgs,
  inputs,
  root,
}:
let
  inherit (pkgs) lib;

  cfg = configuration;
  arm = self.nixosConfigurations.ci-aarch64.config;

  guard =
    expression:
    let
      result = builtins.tryEval expression;
    in
    result.success && result.value;

  fails = expression: !(builtins.tryEval (builtins.deepSeq expression true)).success;

  mkSystem =
    modules:
    (nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        { nixpkgs.hostPlatform = "x86_64-linux"; }
        self.modules.nixos.host-imports
      ]
      ++ modules;
    }).config;

  force = lib.mkForce;

  readRoot = path: builtins.readFile (root + "/${path}");

  pname = package: package.pname or "";

  assertionFails = config: lib.any (assertion: !assertion.assertion) config.assertions;
  assertionsPass = config: lib.all (assertion: assertion.assertion) config.assertions;

  declaredModuleNames =
    let
      files = lib.filter (name: lib.hasSuffix ".nix" name) (
        builtins.attrNames (builtins.readDir (root + "/modules"))
      );
      namesIn =
        text:
        let
          parts = builtins.split "flake\\.modules\\.nixos\\." (lib.replaceStrings [ "\n" ] [ " " ] text);
        in
        lib.concatMap (
          part:
          if builtins.isString part then
            let
              match = builtins.match "([A-Za-z0-9_-]+).*" part;
            in
            lib.optional (match != null) (builtins.head match)
          else
            [ ]
        ) parts;
    in
    lib.unique (lib.concatMap (name: namesIn (builtins.readFile (root + "/modules/${name}"))) files);

  jobsetsFor =
    overrides:
    let
      ci = lib.recursiveUpdate cfg.ci overrides;
      defaultedRepositories = map (
        repository:
        {
          ref = "";
          dir = "";
          groups = "checks";
        }
        // repository
      ) (ci.jobs.extraRepositories or [ ]);
    in
    import (root + "/lib/jobsets.nix") {
      inherit lib;
      ci = ci // {
        jobs = ci.jobs // {
          extraRepositories = defaultedRepositories;
        };
      };
    };

  jobsDefault = jobsetsFor { };
  jobsOverride = jobsetsFor { git.repositories.ojuny-cli.name = "probe"; };
  jobsSsh = jobsetsFor { git.protocol = "ssh"; };
  jobsHost = jobsetsFor {
    git.host = "git.example.com";
    git.username = "probe";
  };
  jobsChecksOff = jobsetsFor { jobs.checks.enable = false; };
  jobsProbe = jobsetsFor {
    jobs.extraRepositories = [
      {
        name = "probe";
        url = "https://example.com/x.git";
      }
    ];
  };
  jobsProbeTwoGroups = jobsetsFor {
    jobs.extraRepositories = [
      {
        name = "probe";
        url = "https://example.com/x.git";
        groups = "checks isos";
      }
    ];
  };
  jobsProbeSpacedGroups = jobsetsFor {
    jobs.extraRepositories = [
      {
        name = "probe";
        url = "https://example.com/x.git";
        groups = "checks  isos";
      }
    ];
  };
  jobsProbeIsos = jobsetsFor {
    jobs.extraRepositories = [
      {
        name = "probe";
        url = "https://example.com/x.git";
        groups = "isos";
      }
    ];
  };
  jobsRef = jobsetsFor {
    jobs.extraRepositories = [
      {
        name = "probe";
        url = "https://example.com/x.git";
        ref = "main";
      }
    ];
  };
  jobsDir = jobsetsFor {
    jobs.extraRepositories = [
      {
        name = "probe";
        url = "https://example.com/x.git";
        dir = "sub";
      }
    ];
  };
  jobsRefDir = jobsetsFor {
    jobs.extraRepositories = [
      {
        name = "probe";
        url = "https://example.com/x.git";
        ref = "main";
        dir = "sub";
      }
    ];
  };
  jobsGithubRef = jobsetsFor {
    jobs.extraRepositories = [
      {
        name = "probe";
        url = "github:ojuny-project/x";
        ref = "main";
      }
    ];
  };
  jobsGitlabRef = jobsetsFor {
    jobs.extraRepositories = [
      {
        name = "probe";
        url = "gitlab:probe/x";
        ref = "main";
      }
    ];
  };
  jobsSourcehutRef = jobsetsFor {
    jobs.extraRepositories = [
      {
        name = "probe";
        url = "sourcehut:~probe/x";
        ref = "main";
      }
    ];
  };
  jobsCiTargets = jobsetsFor { jobs.useCiTargets = true; };
  jobsCiTargetsDir = jobsetsFor {
    jobs.useCiTargets = true;
    jobs.extraRepositories = [
      {
        name = "probe";
        url = "https://example.com/x.git";
        dir = "sub";
      }
    ];
  };
  jobsDisabled = jobsetsFor { jobs.disabledRepositories = [ "ojuny-cli" ]; };
  jobsBuildOff = jobsetsFor { jobs.build.enable = false; };
  jobsAarch64 = jobsetsFor { jobs.systems.aarch64.enable = true; };
  jobsAarch64Only = jobsetsFor {
    jobs.systems.x86_64.enable = false;
    jobs.systems.aarch64.enable = true;
  };
  jobsAllTargets = jobsetsFor {
    jobs.isos.enable = true;
    jobs.persistentImage.enable = true;
    jobs.reproducibility.enable = true;
    jobs.acceptance.enable = true;
  };

  hostProbe = mkSystem [
    {
      ci.hostName = force "probe";
      ci.domain = force "probe";
      ci.timeZone = force "probe";
      ci.locale = force "probe";
      ci.keyMap = force "probe";
    }
  ];
  primaryProbe = mkSystem [ { ojuny.primaryUser = force "probe"; } ];
  adminProbe = mkSystem [
    {
      ci.adminUser = force "probe";
      users.users.probe.isNormalUser = true;
    }
  ];
  explicitAdmin = mkSystem [
    {
      ci.adminUser = force "explicit";
      ojuny.primaryUser = force "derived";
    }
  ];
  repoPathProbe = mkSystem [ { ojuny.repoPath = force "/srv/probe"; } ];
  repoPathA = mkSystem [ { ojuny.repoPath = force "repos/a"; } ];
  repoPathB = mkSystem [ { ojuny.repoPath = force "repos/b"; } ];
  tokenFile = mkSystem [ { ci.git.tokenFile = force (root + "/README.md"); } ];
  gcOff = mkSystem [ { ci.system.gc.enable = force false; } ];
  optimiseOff = mkSystem [ { ci.system.optimise = force false; } ];
  bootGrub = mkSystem [
    {
      boot.loader.systemd-boot.enable = force false;
      boot.loader.grub.enable = force true;
    }
  ];
  sshPort1 = mkSystem [ { ci.ssh.port = force 1; } ];
  sshPort2222 = mkSystem [ { ci.ssh.port = force 2222; } ];
  sshPort65535 = mkSystem [ { ci.ssh.port = force 65535; } ];
  sshPort0 = mkSystem [ { ci.ssh.port = force 0; } ];
  sshPort65536 = mkSystem [ { ci.ssh.port = force 65536; } ];
  gitSsh = mkSystem [ { ci.git.protocol = force "ssh"; } ];
  badRepositoryName = mkSystem [ { ci.git.repositories.probe.name = force 1; } ];
  networkBogus = mkSystem [ { ci.network.mode = force "bogus"; } ];
  networkStatic = mkSystem [ { ci.network.mode = force "static"; } ];
  networkStaticProbe = mkSystem [
    {
      ci.network.mode = force "static";
      ci.network.address = force "10.0.0.5";
      ci.network.interface = force "ens3";
    }
  ];
  networkGateway = mkSystem [
    {
      ci.network.mode = force "static";
      ci.network.gateway = force "10.0.0.1";
    }
  ];
  networkDns = mkSystem [
    {
      ci.network.mode = force "static";
      ci.network.dns = force [ "9.9.9.9" ];
    }
  ];
  networkEmptyDns = mkSystem [ { ci.network.dns = force [ ]; } ];
  networkEns9 = mkSystem [ { ci.network.interface = force "ens9"; } ];
  hydraOff = mkSystem [ { ci.hydra.enable = force false; } ];
  webLoopback4 = mkSystem [ { ci.webGui.listenAddress = force "127.0.0.1"; } ];
  webLoopback6 = mkSystem [ { ci.webGui.listenAddress = force "::1"; } ];
  webFirewallOff = mkSystem [ { ci.webGui.openFirewall = force false; } ];
  connectFirewallOff = mkSystem [ { ci.nixConnect.openFirewall = force false; } ];
  builderOff = mkSystem [ { ci.builder.enable = force false; } ];
  builderCores4 = mkSystem [ { ci.builder.buildCores = force 4; } ];
  builderJobs4 = mkSystem [ { ci.builder.maxJobs = force 4; } ];
  builderCoresNegative = mkSystem [ { ci.builder.buildCores = force (-1); } ];
  builderJobsNegative = mkSystem [ { ci.builder.maxJobs = force (-1); } ];
  builderLists = mkSystem [
    {
      ci.builder.systems = force [ "x86_64-linux" ];
      ci.builder.supportedFeatures = force [ "kvm" ];
    }
  ];
  hydraMaxOutput = mkSystem [ { ci.hydra.maxOutputSize = force 123; } ];
  hydraMaxOutputNegative = mkSystem [ { ci.hydra.maxOutputSize = force (-1); } ];
  hydraEvaluatorMemory = mkSystem [ { ci.hydra.evaluatorMemory = force 8192; } ];
  hydraPort0 = mkSystem [ { ci.hydra.port = force 0; } ];
  hydraPort65536 = mkSystem [ { ci.hydra.port = force 65536; } ];
  cachePort0 = mkSystem [ { ci.cache.port = force 0; } ];
  cachePort65536 = mkSystem [ { ci.cache.port = force 65536; } ];
  cacheInterval0 = mkSystem [ { ci.cache.discovery.interval = force 0; } ];
  cacheProbe = mkSystem [
    {
      ci.cache.port = force 5056;
      ci.cache.openFirewall = force false;
    }
  ];
  cacheDiscovery = mkSystem [
    {
      ci.cache.discovery.auto = force false;
      ci.cache.discovery.ranges = force [ "10.0.0.0/24" ];
      ci.cache.discovery.interval = force 30;
    }
  ];
  cacheOff = mkSystem [ { ci.cache.enable = force false; } ];
  cacheBusyAware = mkSystem [ { ci.cache.alwaysEnabled = force false; } ];
  ncCli = mkSystem [
    {
      ci.nixConnect.cli = force false;
      ci.nixConnect.gui = force true;
    }
  ];
  ncPorts = mkSystem [
    {
      ci.nixConnect.infoPort = force 6060;
      ci.nixConnect.controlPort = force 6061;
    }
  ];
  ncDiscovery = mkSystem [
    {
      ci.nixConnect.discovery.timeout = force 5;
      ci.nixConnect.discovery.workers = force 8;
    }
  ];
  ncTrusted = mkSystem [
    {
      ci.nixConnect.trustedNetworks = force [ "10.0.0.0/8" ];
      ci.nixConnect.publicIpUrl = force "https://probe";
    }
  ];
  ncRollback = mkSystem [
    {
      ci.nixConnect.magicRollback.enable = force false;
      ci.nixConnect.magicRollback.mode = force "manual";
    }
  ];
  ncRegistration = mkSystem [
    {
      ci.nixConnect.registration.repository = force "https://example.com/probe.git";
      ci.nixConnect.registration.branch = force "probe";
      ci.nixConnect.registration.host = force "probe";
    }
  ];
  ncRollbackBogus = mkSystem [ { ci.nixConnect.magicRollback.mode = force "bogus"; } ];
  ncInterval0 = mkSystem [ { ci.nixConnect.discovery.interval = force 0; } ];
  ncPort0 = mkSystem [ { ci.nixConnect.infoPort = force 0; } ];
  ncPort65536 = mkSystem [ { ci.nixConnect.infoPort = force 65536; } ];
  wgWidgets = mkSystem [ { ci.webGui.withOjunyWidgets = force true; } ];
  wgListener = mkSystem [
    {
      ci.webGui.listenAddress = force "127.0.0.1";
      ci.webGui.port = force 9000;
    }
  ];
  wgAccess = mkSystem [
    {
      ci.webGui.allowRemote = force false;
      ci.webGui.allowedGroups = force [ "probe" ];
    }
  ];
  wgFlakePath = mkSystem [ { ci.webGui.flakePath = force "/srv/probe"; } ];
  wgSession = mkSystem [
    {
      ci.webGui.startupPage = force "probe";
      ci.webGui.sessionTtlSeconds = force 600;
      ci.webGui.maxSessions = force 4;
      ci.webGui.secureCookie = force true;
    }
  ];
  wgSessionTtl0 = mkSystem [ { ci.webGui.sessionTtlSeconds = force 0; } ];
  wgMaxSessions0 = mkSystem [ { ci.webGui.maxSessions = force 0; } ];
  wgPort0 = mkSystem [ { ci.webGui.port = force 0; } ];
  wgPort65536 = mkSystem [ { ci.webGui.port = force 65536; } ];
  artifactsProbe = mkSystem [ { ci.storage.artifactsPath = force "/srv/probe"; } ];
  jobsBadUrl = mkSystem [
    {
      ci.jobs.extraRepositories = force [
        {
          name = "probe";
          url = 1;
        }
      ];
    }
  ];
  jobsDefaults = mkSystem [
    {
      ci.jobs.extraRepositories = force [
        {
          name = "probe";
          url = "https://example.com/x.git";
        }
      ];
    }
  ];
  jobsMissingName = mkSystem [
    {
      ci.jobs.extraRepositories = force [
        { url = "https://example.com/x.git"; }
      ];
    }
  ];
  jobsMissingUrl = mkSystem [
    {
      ci.jobs.extraRepositories = force [
        { name = "probe"; }
      ];
    }
  ];
  jobsUrls = mkSystem [
    {
      ci.jobs.extraRepositories = force [
        {
          name = "probe-github";
          url = "github:ojuny-project/x";
        }
        {
          name = "probe-https";
          url = "https://example.com/x.git";
        }
      ];
    }
  ];

  mountWith =
    mount:
    mkSystem [
      {
        ci.storage.mounts = force [ mount ];
      }
    ];
  mountDefault = mountWith {
    path = "/srv/data";
    device = "/dev/sdb1";
    fsType = "ext4";
  };
  mountDisabled = mountWith {
    path = "/srv/data";
    device = "/dev/sdb1";
    fsType = "ext4";
    enable = false;
  };
  mountSoft = mountWith {
    path = "/srv/data";
    device = "/dev/sdb1";
    fsType = "ext4";
    options = "defaults  soft ";
  };
  mountCompact = mountWith {
    path = "/srv/data";
    device = "/dev/sdb1";
    fsType = "ext4";
    options = "defaults,_netdev soft";
  };
  mountEmptyOptions = mountWith {
    path = "/srv/data";
    device = "/dev/sdb1";
    fsType = "ext4";
    options = "";
  };
  mountTwo = mountWith {
    path = "/srv/a";
    device = "/dev/sda1";
    fsType = "ext4";
  };
  mountTwoMore = mkSystem [
    {
      ci.storage.mounts = force [
        {
          path = "/srv/a";
          device = "/dev/sda1";
          fsType = "ext4";
        }
        {
          path = "/srv/b";
          device = "/dev/sdb1";
          fsType = "ext4";
        }
      ];
    }
  ];
  mountNet = mountWith {
    path = "/srv/net";
    device = "nas.lan:/export/net";
    fsType = "nfs4";
  };
  mountReserved =
    fsType:
    mountWith {
      path = "/nix";
      device = "nas.lan:/export/nix";
      fsType = fsType;
    };
  mountReservedNfs = mountReserved "nfs4";
  mountReservedPostgres = mountWith {
    path = "/var/lib/postgresql";
    device = "nas.lan:/export/pg";
    fsType = "nfs4";
  };
  mountReservedHydra = mountWith {
    path = "/var/lib/hydra";
    device = "nas.lan:/export/hydra";
    fsType = "nfs4";
  };
  mountReservedLocal = mountWith {
    path = "/nix";
    device = "/dev/sdb1";
    fsType = "ext4";
  };
  mountReservedDisabled = mountWith {
    path = "/nix";
    device = "nas.lan:/export/nix";
    fsType = "nfs4";
    enable = false;
  };
  mountReservedTypes = lib.genAttrs [
    "nfs"
    "nfs4"
    "cifs"
    "smb3"
    "glusterfs"
    "ceph"
    "9p"
  ] (fsType: mountReserved fsType);
  mountType1 = mountWith {
    path = "/srv/data";
    device = "/dev/sdb1";
    fsType = 1;
  };
  mountMissingPath = mountWith {
    device = "/dev/sdb1";
    fsType = "ext4";
  };
  mountMissingDevice = mountWith {
    path = "/srv/data";
    fsType = "ext4";
  };
  mountMissingFsType = mountWith {
    path = "/srv/data";
    device = "/dev/sdb1";
  };

  legacy =
    (nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        { nixpkgs.hostPlatform = "x86_64-linux"; }
        self.modules.nixos.system-configuration
        (root + "/nixos/settings.nix")
        (root + "/nixos/connect.nix")
        inputs.nix-connect.nixosModules.default
        {
          ci.adminUser = force "probe";
          ci.connect.infoPort = force 6060;
          ci.connect.controlPort = force 6061;
          ci.connect.openFirewall = force false;
          ci.connect.discovery.ranges = force [ "10.0.0.0/24" ];
        }
      ];
    }).config;

  legacyConflict = mkSystem [ (root + "/nixos/connect.nix") ];
  glusterExample = mkSystem [ (root + "/examples/glusterfs.nix") ];
  nfsExample = mkSystem [ (root + "/examples/nfs.nix") ];
  minimalExample = mkSystem [ (root + "/examples/minimal.nix") ];
  builderHost =
    (nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        { nixpkgs.hostPlatform = "x86_64-linux"; }
        inputs.nix-connect.nixosModules.default
        (root + "/examples/remote-builders.nix")
      ];
    }).config;

  defaultCheckNames = [
    "settings-eval"
    "jobsets-schema"
    "storage-assertions"
    "options-coverage"
    "template"
    "installer-ownership"
    "primary-user"
    "web-gui"
    "nix-connect"
    "deployment-apps"
    "ojuny-cli"
    "web-settings-hidden"
    "evaluator-memory"
    "aarch64-builder"
  ];

  hardwareHasFileSystems = lib.hasInfix "fileSystems" (readRoot "modules/00-hardware.nix");

  simple = {
    # INVENTORY: flake.1.1
    "flake.1.1" = cfg.nixpkgs.hostPlatform.system == "x86_64-linux";

    # INVENTORY: flake.1.2
    "flake.1.2" = arm.nixpkgs.hostPlatform.system == "aarch64-linux";

    # INVENTORY: flake.1.4
    "flake.1.4" = lib.hasPrefix "/nix/store/" cfg.system.build.toplevel.drvPath;

    # INVENTORY: flake.1.5
    "flake.1.5" = lib.hasPrefix "/nix/store/" arm.system.build.toplevel.drvPath;

    # INVENTORY: flake.2.1
    "flake.2.1" =
      lib.attrNames self.packages == [
        "aarch64-linux"
        "x86_64-linux"
      ];

    # INVENTORY: flake.2.2
    "flake.2.2" = cfg.nixpkgs.hostPlatform.system == "x86_64-linux";

    # INVENTORY: flake.2.3
    "flake.2.3" = arm.nixpkgs.hostPlatform.system == "aarch64-linux";

    # INVENTORY: flake.2.4
    "flake.2.4" =
      lib.all
        (
          system:
          lib.hasAttr system self.packages && lib.hasAttr system self.apps && lib.hasAttr system self.checks
        )
        [
          "aarch64-linux"
          "x86_64-linux"
        ];

    # INVENTORY: flake.2.5
    "flake.2.5" = !lib.hasAttr "aarch64-darwin" self.packages;

    # INVENTORY: flake.3.3
    "flake.3.3" = lib.all (name: lib.hasAttr name self.modules.nixos) [
      "host-imports"
      "system-hardware"
      "system-bootloader"
    ];

    # INVENTORY: flake.3.4
    "flake.3.4" = lib.all (name: lib.hasAttr name self.modules.nixos) declaredModuleNames;

    # INVENTORY: flake.3.5
    "flake.3.5" = !lib.hasAttr "probe" self.modules.nixos;

    # INVENTORY: flake.4.1
    "flake.4.1" =
      lib.hasAttr "proxmox-image" self.packages.x86_64-linux
      && lib.hasAttr "proxmox-image" self.packages.aarch64-linux
      && lib.hasInfix "nixos-generate -f proxmox" (readRoot "scripts/proxmox-image.sh");

    # INVENTORY: flake.4.5
    "flake.4.5" =
      self.packages.x86_64-linux.default.drvPath == self.packages.x86_64-linux.jobsets-json.drvPath;

    # INVENTORY: flake.4.6
    "flake.4.6" = lib.hasInfix "probe" jobsOverride."checks-ojuny-cli".flake;

    # INVENTORY: flake.5.2
    "flake.5.2" =
      self.apps.x86_64-linux.proxmox-image.program
      == "${self.packages.x86_64-linux.proxmox-image}/bin/proxmox-image";

    # INVENTORY: flake.5.3
    "flake.5.3" = lib.hasSuffix "/bin/setup" self.apps.x86_64-linux.setup.program;

    # INVENTORY: flake.5.4
    "flake.5.4" = lib.hasSuffix "/bin/generate-hw" self.apps.x86_64-linux.generate-hw.program;

    # INVENTORY: flake.5.5
    "flake.5.5" = lib.hasSuffix "/bin/generate-user" self.apps.x86_64-linux.generate-user.program;

    # INVENTORY: flake.5.6
    "flake.5.6" =
      lib.hasSuffix "/bin/create-new-system" self.apps.x86_64-linux.create-new-system.program;

    # INVENTORY: flake.5.7
    "flake.5.7" = lib.hasSuffix "/bin/check" self.apps.x86_64-linux.check.program;

    # INVENTORY: flake.5.8
    "flake.5.8" =
      lib.hasSuffix "/bin/prepare-repo" self.apps.x86_64-linux.prepare-repo.program
      && lib.hasPrefix "${self.packages.x86_64-linux.prepare-repo}" self.apps.x86_64-linux.prepare-repo.program;

    # INVENTORY: flake.5.9
    "flake.5.9" =
      lib.hasSuffix "/bin/regenerate-hardware" self.apps.x86_64-linux.regenerate-hardware.program
      && lib.hasPrefix "${self.packages.x86_64-linux.regenerate-hardware}" self.apps.x86_64-linux.regenerate-hardware.program;

    # INVENTORY: flake.5.10
    "flake.5.10" = self.apps.x86_64-linux.default.program == self.apps.x86_64-linux.setup.program;

    # INVENTORY: flake.5.11
    "flake.5.11" =
      lib.all
        (
          system:
          lib.all (name: lib.hasAttr name self.apps.${system}) [
            "ci"
            "proxmox-image"
            "setup"
            "generate-hw"
            "generate-user"
            "create-new-system"
            "check"
            "prepare-repo"
            "regenerate-hardware"
            "default"
          ]
        )
        [
          "x86_64-linux"
          "aarch64-linux"
        ];

    # INVENTORY: flake.6.1
    "flake.6.1" = lib.hasAttr "x86_64-linux" self.checks && lib.hasAttr "aarch64-linux" self.checks;

    # INVENTORY: flake.6.2
    "flake.6.2" = lib.all (name: lib.hasAttr name self.checks.x86_64-linux) defaultCheckNames;

    # INVENTORY: flake.6.3
    "flake.6.3" = lib.hasAttr "default" self.checks.x86_64-linux;

    # INVENTORY: flake.6.5
    "flake.6.5" = cfg.ci.git.username != "";

    # INVENTORY: flake.7.3
    "flake.7.3" = hardwareHasFileSystems;

    # INVENTORY: flake.7.5
    "flake.7.5" = !lib.hasAttr "hydra-jobs" self.checks.x86_64-linux;

    # INVENTORY: flake.8.1
    "flake.8.1" =
      self.formatter.x86_64-linux == nixpkgs.legacyPackages.x86_64-linux.nixfmt
      && self.formatter.aarch64-linux == nixpkgs.legacyPackages.aarch64-linux.nixfmt;

    # INVENTORY: module.1.1
    "module.1.1" = lib.hasAttr "repoPath" cfg.ojuny;

    # INVENTORY: module.1.2
    "module.1.2" = lib.hasAttr "user" cfg.users.users;

    # INVENTORY: module.1.3
    "module.1.3" = lib.any (package: pname package == "ojuny-cli") cfg.environment.systemPackages;

    # INVENTORY: module.1.4
    "module.1.4" =
      lib.hasAttr "/" cfg.fileSystems
      && lib.hasAttr "/boot" cfg.fileSystems
      && cfg.boot.loader.systemd-boot.enable
      && cfg.boot.loader.efi.canTouchEfiVariables;

    # INVENTORY: module.1.5
    "module.1.5" =
      lib.all (path: lib.hasAttrByPath path cfg) [
        [
          "ci"
          "hostName"
        ]
        [
          "ci"
          "system"
        ]
        [
          "ci"
          "network"
        ]
        [
          "ci"
          "storage"
        ]
        [
          "ci"
          "cache"
        ]
        [
          "ci"
          "hydra"
        ]
        [
          "ci"
          "builder"
        ]
        [
          "ci"
          "jobs"
        ]
        [
          "ci"
          "nixConnect"
        ]
        [
          "ci"
          "webGui"
        ]
        [
          "ci"
          "ssh"
        ]
      ]
      && lib.any (rule: lib.hasPrefix "d /var/lib/ojuny-ci/artifacts " rule) cfg.systemd.tmpfiles.rules;

    # INVENTORY: module.1.6
    "module.1.6" =
      lib.hasAttr "nix-cache-discovery" cfg.services
      && lib.hasAttr "nix-connect" cfg.services
      && lib.hasAttr "nix-web-gui" cfg.services;

    # INVENTORY: module.2.1
    "module.2.1" = cfg.ojuny.repoPath == "repos/nix-flake";

    # INVENTORY: module.2.2
    "module.2.2" = cfg.ojuny.primaryUser == "";

    # INVENTORY: module.2.3
    "module.2.3" = cfg.networking.hostName == "ci" && cfg.networking.hostName == cfg.ci.hostName;

    # INVENTORY: module.2.4
    "module.2.4" = cfg.networking.domain == "lan" && cfg.networking.domain == cfg.ci.domain;

    # INVENTORY: module.2.5
    "module.2.5" = cfg.time.timeZone == "UTC" && cfg.time.timeZone == cfg.ci.timeZone;

    # INVENTORY: module.2.6
    "module.2.6" = cfg.i18n.defaultLocale == "en_US.UTF-8" && cfg.i18n.defaultLocale == cfg.ci.locale;

    # INVENTORY: module.2.7
    "module.2.7" = cfg.console.keyMap == "us" && cfg.console.keyMap == cfg.ci.keyMap;

    # INVENTORY: module.2.8
    "module.2.8" = cfg.system.stateVersion == "26.11";

    # INVENTORY: module.2.9
    "module.2.9" = guard (
      repoPathProbe.ojuny.repoPath == "/probe" || repoPathProbe.ojuny.repoPath == "/srv/probe"
    );

    # INVENTORY: module.3.1
    "module.3.1" =
      cfg.users.users.user.name == "user"
      && cfg.users.users.user.uid == 1000
      && cfg.users.users.user.isNormalUser;

    # INVENTORY: module.3.2
    "module.3.2" = lib.elem "wheel" cfg.users.users.user.extraGroups;

    # INVENTORY: module.3.3
    "module.3.3" = cfg.users.users.user.description == "Primary account";

    # INVENTORY: module.3.4
    "module.3.4" = cfg.users.users.user.hashedPassword == "!";

    # INVENTORY: module.3.5
    "module.3.5" = lib.any (
      key: lib.hasPrefix "#" key
    ) cfg.users.users.user.openssh.authorizedKeys.keys;

    # INVENTORY: module.3.6
    "module.3.6" = lib.hasSuffix "/bash" cfg.users.users.user.shell;

    # INVENTORY: module.3.7
    "module.3.7" = cfg.ojuny.primaryUser == "user";

    # INVENTORY: module.4.1
    "module.4.1" =
      cfg.fileSystems."/".device == "/dev/disk/by-label/nixos" && cfg.fileSystems."/".fsType == "ext4";

    # INVENTORY: module.4.2
    "module.4.2" =
      cfg.fileSystems."/boot".device == "/dev/disk/by-label/boot"
      && cfg.fileSystems."/boot".fsType == "vfat";

    # INVENTORY: module.4.3
    "module.4.3" = cfg.swapDevices == [ ];

    # INVENTORY: module.4.5
    "module.4.5" = lib.hasPrefix "/nix/store/" cfg.system.build.toplevel.drvPath;

    # INVENTORY: module.5.1
    "module.5.1" = cfg.boot.loader.systemd-boot.enable;

    # INVENTORY: module.5.2
    "module.5.2" = cfg.boot.loader.efi.canTouchEfiVariables;

    # INVENTORY: module.5.4
    "module.5.4" = guard (
      bootGrub.boot.loader.grub.enable && !bootGrub.boot.loader.systemd-boot.enable
    );

    # INVENTORY: module.6.2
    "module.6.2" = guard (
      let
        cli = lib.findFirst (package: pname package == "ojuny-cli") null cfg.environment.systemPackages;
        cliArm = lib.findFirst (package: pname package == "ojuny-cli") null arm.environment.systemPackages;
      in
      cli.system == cfg.nixpkgs.hostPlatform.system && cliArm.system == arm.nixpkgs.hostPlatform.system
    );

    # INVENTORY: module.7.4
    "module.7.4" =
      (import (root + "/lib/primary-user.nix") {
        inherit lib;
        text = "users.users =\n{\n  den = { };\n};";
      }) == "den";

    # INVENTORY: module.7.5
    "module.7.5" =
      (import (root + "/lib/primary-user.nix") {
        inherit lib;
        text = "users.users = {\r\n  den = { };\r\n};";
      }) == "den";

    # INVENTORY: module.7.6
    "module.7.6" =
      (import (root + "/lib/primary-user.nix") {
        inherit lib;
        text = "users.users = { first = { }; second = { }; };";
      }) == "first";

    # INVENTORY: settings.1.1
    "settings.1.1" = cfg.ci.git.username == "ojuny-project";

    # INVENTORY: settings.1.2
    "settings.1.2" = cfg.ci.git.host == "github.com";

    # INVENTORY: settings.1.3
    "settings.1.3" = cfg.ci.git.protocol == "https" && fails gitSsh.ci.git.protocol;

    # INVENTORY: settings.1.4
    "settings.1.4" = fails gitSsh.ci.git.protocol;

    # INVENTORY: settings.1.5
    "settings.1.5" = cfg.ci.git.tokenFile == null;

    # INVENTORY: settings.1.6
    "settings.1.6" = cfg.ci.git.repositories == { };

    # INVENTORY: settings.1.7
    "settings.1.7" = fails badRepositoryName.ci.git.repositories;

    # INVENTORY: settings.1.8
    "settings.1.8" = guard (tokenFile.ci.git.tokenFile == toString (root + "/README.md"));

    # INVENTORY: settings.2.1
    "settings.2.1" = cfg.ci.hostName == "ci";

    # INVENTORY: settings.2.2
    "settings.2.2" = cfg.ci.domain == "lan";

    # INVENTORY: settings.2.3
    "settings.2.3" = cfg.ci.timeZone == "UTC";

    # INVENTORY: settings.2.4
    "settings.2.4" = cfg.ci.locale == "en_US.UTF-8";

    # INVENTORY: settings.2.5
    "settings.2.5" = cfg.ci.keyMap == "us";

    # INVENTORY: settings.2.6
    "settings.2.6" = guard (
      hostProbe.ci.hostName == "probe"
      && hostProbe.ci.domain == "probe"
      && hostProbe.ci.timeZone == "probe"
      && hostProbe.ci.locale == "probe"
      && hostProbe.ci.keyMap == "probe"
    );

    # INVENTORY: settings.2.7
    "settings.2.7" = guard (
      lib.hasInfix "probe" hostProbe.services.hydra.hydraURL
      && lib.hasInfix "ci" cfg.services.hydra.hydraURL
    );

    # INVENTORY: settings.3.1
    "settings.3.1" = guard (primaryProbe.ci.adminUser == "probe");

    # INVENTORY: settings.3.2
    "settings.3.2" = cfg.ci.adminUser == "user";

    # INVENTORY: settings.3.3
    "settings.3.3" =
      (import (root + "/lib/primary-user.nix") {
        inherit lib;
        text = "{}";
      }) == "admin";

    # INVENTORY: settings.3.4
    "settings.3.4" = guard (explicitAdmin.ci.adminUser == "explicit");

    # INVENTORY: settings.3.5
    "settings.3.5" =
      (import (root + "/lib/primary-user.nix") {
        inherit lib;
        text = "users.users.alice = { };";
      }) == "alice"
      &&
        (import (root + "/lib/primary-user.nix") {
          inherit lib;
          text = "users.users.bob = { };";
        }) == "bob";

    # INVENTORY: settings.4.1
    "settings.4.1" = cfg.ci.ssh.port == 22;

    # INVENTORY: settings.4.2
    "settings.4.2" = guard (sshPort1.ci.ssh.port == 1);

    # INVENTORY: settings.4.3
    "settings.4.3" = guard (sshPort65535.ci.ssh.port == 65535);

    # INVENTORY: settings.4.4
    "settings.4.4" = fails sshPort0.ci.ssh.port;

    # INVENTORY: settings.4.5
    "settings.4.5" = fails sshPort65536.ci.ssh.port;

    # INVENTORY: settings.4.6
    "settings.4.6" = guard (
      sshPort2222.services.openssh.ports == [ 2222 ]
      && lib.elem 2222 sshPort2222.networking.firewall.allowedTCPPorts
    );

    # INVENTORY: system.1.1
    "system.1.1" = cfg.ci.system.gc.enable;

    # INVENTORY: system.1.2
    "system.1.2" = cfg.ci.system.gc.dates == "weekly";

    # INVENTORY: system.1.3
    "system.1.3" = cfg.ci.system.gc.options == "--delete-older-than 30d";

    # INVENTORY: system.1.4
    "system.1.4" = cfg.nix.gc.automatic && cfg.nix.gc.automatic == cfg.ci.system.gc.enable;

    # INVENTORY: system.1.5
    "system.1.5" = cfg.nix.gc.dates == [ cfg.ci.system.gc.dates ];

    # INVENTORY: system.1.6
    "system.1.6" =
      cfg.nix.gc.options == "--delete-older-than 30d" && cfg.nix.gc.options == cfg.ci.system.gc.options;

    # INVENTORY: system.1.7
    "system.1.7" = guard (gcOff.nix.gc.automatic == false);

    # INVENTORY: system.2.1
    "system.2.1" = cfg.ci.system.optimise;

    # INVENTORY: system.2.2
    "system.2.2" = cfg.nix.optimise.automatic && cfg.nix.optimise.automatic == cfg.ci.system.optimise;

    # INVENTORY: system.2.3
    "system.2.3" = guard (optimiseOff.nix.optimise.automatic == false);

    # INVENTORY: system.4.1
    "system.4.1" = guard (repoPathProbe.environment.etc."ojuny/flake-path".text == "/srv/probe");

    # INVENTORY: system.4.2
    "system.4.2" = cfg.environment.etc."ojuny/flake-path".text == "/home/user/repos/nix-flake";

    # INVENTORY: system.4.3
    "system.4.3" = guard (
      adminProbe.environment.etc."ojuny/flake-path".text == "/home/probe/repos/nix-flake"
    );

    # INVENTORY: system.4.4
    "system.4.4" = guard (
      repoPathA.environment.etc."ojuny/flake-path".text
      != repoPathB.environment.etc."ojuny/flake-path".text
    );

    # INVENTORY: system.4.5
    "system.4.5" = guard (
      lib.hasPrefix "/" repoPathProbe.environment.etc."ojuny/flake-path".text
      && lib.hasPrefix "/" cfg.environment.etc."ojuny/flake-path".text
    );

    # INVENTORY: system.5.1
    "system.5.1" = cfg.users.mutableUsers == false;

    # INVENTORY: system.5.2
    "system.5.2" = lib.hasAttr "networkmanager" cfg.users.groups;

    # INVENTORY: system.5.3
    "system.5.3" = lib.all (name: lib.any (shell: pname shell == name) cfg.environment.shells) [
      "zsh"
      "fish"
    ];

    # INVENTORY: system.5.4
    "system.5.4" = cfg.services.openssh.enable;

    # INVENTORY: system.5.5
    "system.5.5" = cfg.services.openssh.ports == [ cfg.ci.ssh.port ];

    # INVENTORY: system.5.6
    "system.5.6" = cfg.services.openssh.settings.PermitRootLogin == "no";

    # INVENTORY: system.5.7
    "system.5.7" = cfg.networking.firewall.enable;

    # INVENTORY: system.5.8
    "system.5.8" = lib.elem cfg.ci.ssh.port cfg.networking.firewall.allowedTCPPorts;

    # INVENTORY: system.5.9
    "system.5.9" = cfg.services.openssh.enable && cfg.services.openssh.settings.PermitRootLogin == "no";

    # INVENTORY: system.6.1
    "system.6.1" = lib.all (feature: lib.elem feature cfg.nix.settings.experimental-features) [
      "nix-command"
      "flakes"
    ];

    # INVENTORY: system.6.2
    "system.6.2" =
      lib.elem "root" cfg.nix.settings.trusted-users
      && lib.elem cfg.ci.adminUser cfg.nix.settings.trusted-users;

    # INVENTORY: system.6.3
    "system.6.3" = cfg.nix.settings.max-jobs == "auto";

    # INVENTORY: system.6.4
    "system.6.4" = cfg.nix.settings.cores == 0;

    # INVENTORY: system.6.5
    "system.6.5" = guard (tokenFile.nix.settings.netrc-file == toString (root + "/README.md"));

    # INVENTORY: system.6.6
    "system.6.6" = !lib.hasAttr "netrc-file" cfg.nix.settings;

    # INVENTORY: system.6.7
    "system.6.7" =
      lib.all (name: lib.any (package: pname package == name) cfg.environment.systemPackages)
        [
          "curl"
          "git"
          "htop"
          "jq"
          "tmux"
        ];

    # INVENTORY: system.6.8
    "system.6.8" =
      cfg.nix.gc.automatic == cfg.ci.system.gc.enable
      && cfg.nix.gc.dates == [ cfg.ci.system.gc.dates ]
      && cfg.nix.gc.options == cfg.ci.system.gc.options;

    # INVENTORY: system.6.9
    "system.6.9" = cfg.nix.optimise.automatic == cfg.ci.system.optimise;

    # INVENTORY: network.1.1
    "network.1.1" = cfg.ci.network.mode == "dhcp";

    # INVENTORY: network.1.2
    "network.1.2" = fails networkBogus.ci.network.mode;

    # INVENTORY: network.1.3
    "network.1.3" = cfg.ci.network.interface == "eth0";

    # INVENTORY: network.1.4
    "network.1.4" = cfg.ci.network.address == "192.168.1.10";

    # INVENTORY: network.1.5
    "network.1.5" = cfg.ci.network.prefixLength == 24;

    # INVENTORY: network.1.6
    "network.1.6" = cfg.ci.network.gateway == "192.168.1.1";

    # INVENTORY: network.1.7
    "network.1.7" =
      cfg.ci.network.dns == [
        "1.1.1.1"
        "8.8.8.8"
      ];

    # INVENTORY: network.1.8
    "network.1.8" = guard (networkEmptyDns.ci.network.dns == [ ]);

    # INVENTORY: network.3.1
    "network.3.1" = cfg.networking.useDHCP;

    # INVENTORY: network.3.2
    "network.3.2" = guard (networkStatic.networking.useDHCP == false);

    # INVENTORY: network.3.3
    "network.3.3" = guard (
      let
        addresses = networkStaticProbe.networking.interfaces.ens3.ipv4.addresses;
      in
      lib.length addresses == 1
      && (lib.head addresses).address == "10.0.0.5"
      && (lib.head addresses).prefixLength == 24
    );

    # INVENTORY: network.3.4
    "network.3.4" = guard (networkGateway.networking.defaultGateway == "10.0.0.1");

    # INVENTORY: network.3.5
    "network.3.5" = guard (networkDns.networking.nameservers == [ "9.9.9.9" ]);

    # INVENTORY: network.3.6
    "network.3.6" = !lib.hasAttr "eth0" cfg.networking.interfaces;

    # INVENTORY: network.3.7
    "network.3.7" = guard (
      lib.hasPrefix "/nix/store/" networkStatic.system.build.toplevel.drvPath
      && cfg.networking.useDHCP
      && !networkStatic.networking.useDHCP
    );

    # INVENTORY: network.4.1
    "network.4.1" = lib.elem 3000 cfg.networking.firewall.interfaces.eth0.allowedTCPPorts;

    # INVENTORY: network.4.2
    "network.4.2" = guard (!lib.elem 3000 hydraOff.networking.firewall.interfaces.eth0.allowedTCPPorts);

    # INVENTORY: network.4.3
    "network.4.3" = lib.elem 8787 cfg.networking.firewall.interfaces.eth0.allowedTCPPorts;

    # INVENTORY: network.4.4
    "network.4.4" = guard (
      !lib.elem 8787 webLoopback4.networking.firewall.interfaces.eth0.allowedTCPPorts
    );

    # INVENTORY: network.4.5
    "network.4.5" = guard (
      !lib.elem 8787 webLoopback6.networking.firewall.interfaces.eth0.allowedTCPPorts
    );

    # INVENTORY: network.4.6
    "network.4.6" = guard (
      !lib.elem 8787 webFirewallOff.networking.firewall.interfaces.eth0.allowedTCPPorts
    );

    # INVENTORY: network.4.7
    "network.4.7" =
      lib.elem 5060 cfg.networking.firewall.interfaces.eth0.allowedTCPPorts
      && lib.elem 5061 cfg.networking.firewall.interfaces.eth0.allowedTCPPorts;

    # INVENTORY: network.4.8
    "network.4.8" = guard (
      !lib.elem 5060 connectFirewallOff.networking.firewall.interfaces.eth0.allowedTCPPorts
      && !lib.elem 5061 connectFirewallOff.networking.firewall.interfaces.eth0.allowedTCPPorts
    );

    # INVENTORY: network.4.9
    "network.4.9" = guard (
      lib.hasAttr "ens9" networkEns9.networking.firewall.interfaces
      && lib.elem 8787 networkEns9.networking.firewall.interfaces.ens9.allowedTCPPorts
      && networkEns9.networking.firewall.allowedTCPPorts == [ 22 ]
    );

    # INVENTORY: storage.1.1
    "storage.1.1" = cfg.ci.storage.artifactsPath == "/var/lib/ojuny-ci/artifacts";

    # INVENTORY: storage.1.2
    "storage.1.2" = guard (repoPathProbe.ci.storage.artifactsPath == "/var/lib/ojuny-ci/artifacts");

    # INVENTORY: storage.1.4
    "storage.1.4" = guard (
      lib.any (rule: lib.hasPrefix "d /srv/probe " rule) artifactsProbe.systemd.tmpfiles.rules
    );

    # INVENTORY: storage.2.1
    "storage.2.1" = cfg.ci.storage.mounts == [ ];

    # INVENTORY: storage.2.2
    "storage.2.2" = fails mountType1.ci.storage.mounts;

    # INVENTORY: storage.2.3
    "storage.2.3" = guard ((lib.head mountDefault.ci.storage.mounts).options == "");

    # INVENTORY: storage.2.4
    "storage.2.4" = guard ((lib.head mountDefault.ci.storage.mounts).enable);

    # INVENTORY: storage.2.5
    "storage.2.5" = fails mountMissingPath.ci.storage.mounts;

    # INVENTORY: storage.2.6
    "storage.2.6" = fails mountMissingDevice.ci.storage.mounts;

    # INVENTORY: storage.2.7
    "storage.2.7" = fails mountMissingFsType.ci.storage.mounts;

    # INVENTORY: storage.2.8
    "storage.2.8" = guard (
      (lib.head mountCompact.ci.storage.mounts).options == "defaults,_netdev soft"
    );

    # INVENTORY: storage.3.1
    "storage.3.1" = guard (lib.hasAttr "/srv/data" mountDefault.fileSystems);

    # INVENTORY: storage.3.2
    "storage.3.2" = guard (!lib.hasAttr "/srv/data" mountDisabled.fileSystems);

    # INVENTORY: storage.3.3
    "storage.3.3" = guard (
      mountDefault.fileSystems."/srv/data".device == "/dev/sdb1"
      && mountDefault.fileSystems."/srv/data".fsType == "ext4"
    );

    # INVENTORY: storage.3.4
    "storage.3.4" = guard (
      mountSoft.fileSystems."/srv/data".options == [
        "defaults"
        "soft"
      ]
    );

    # INVENTORY: storage.3.5
    "storage.3.5" = guard (mountEmptyOptions.fileSystems."/srv/data".options == [ ]);

    # INVENTORY: storage.3.6
    "storage.3.6" = guard (
      lib.hasAttr "/srv/a" mountTwoMore.fileSystems && lib.hasAttr "/srv/b" mountTwoMore.fileSystems
    );

    # INVENTORY: storage.3.7
    "storage.3.7" = guard (mountNet.fileSystems."/srv/net".fsType == "nfs4");

    # INVENTORY: storage.4.1
    "storage.4.1" = lib.hasAttr "ojuny-ci" cfg.users.groups;

    # INVENTORY: storage.4.2
    "storage.4.2" =
      cfg.users.users.ojuny-ci.isSystemUser && cfg.users.users.ojuny-ci.group == "ojuny-ci";

    # INVENTORY: storage.4.3
    "storage.4.3" = lib.any (
      rule: lib.hasPrefix "d /var/lib/ojuny-ci/artifacts " rule
    ) cfg.systemd.tmpfiles.rules;

    # INVENTORY: storage.4.4
    "storage.4.4" = lib.any (
      rule: lib.hasPrefix "d /var/lib/ojuny-ci/artifacts " rule && lib.hasInfix " 0755 " rule
    ) cfg.systemd.tmpfiles.rules;

    # INVENTORY: storage.4.5
    "storage.4.5" = lib.any (
      rule: lib.hasPrefix "d /var/lib/ojuny-ci/artifacts " rule && lib.hasInfix " ojuny-ci ojuny-ci " rule
    ) cfg.systemd.tmpfiles.rules;

    # INVENTORY: storage.4.6
    "storage.4.6" = guard (
      lib.any (rule: lib.hasPrefix "d /srv/probe " rule) artifactsProbe.systemd.tmpfiles.rules
    );

    # INVENTORY: storage.5.1
    "storage.5.1" = guard (assertionFails mountReservedNfs);

    # INVENTORY: storage.5.2
    "storage.5.2" = guard (assertionFails mountReservedPostgres);

    # INVENTORY: storage.5.3
    "storage.5.3" = guard (assertionFails mountReservedHydra);

    # INVENTORY: storage.5.4
    "storage.5.4" = guard (
      assertionsPass mountReservedLocal && lib.hasAttr "/nix" mountReservedLocal.fileSystems
    );

    # INVENTORY: storage.5.5
    "storage.5.5" = guard (assertionsPass mountNet && lib.hasAttr "/srv/net" mountNet.fileSystems);

    # INVENTORY: storage.5.6
    "storage.5.6" = guard (
      assertionsPass mountReservedDisabled && !lib.hasAttr "/nix" mountReservedDisabled.fileSystems
    );

    # INVENTORY: storage.5.7
    "storage.5.7" =
      guard (assertionFails mountReservedNfs)
      && lib.hasInfix "local block storage" (readRoot "nixos/storage-backend.nix");

    # INVENTORY: storage.5.8
    "storage.5.8" = lib.all (fsType: guard (assertionFails mountReservedTypes.${fsType})) [
      "nfs"
      "nfs4"
      "cifs"
      "smb3"
      "glusterfs"
      "ceph"
      "9p"
    ];

    # INVENTORY: cache.1.1
    "cache.1.1" = cfg.ci.cache.enable;

    # INVENTORY: cache.1.2
    "cache.1.2" = cfg.ci.cache.port == 5055;

    # INVENTORY: cache.1.3
    "cache.1.3" = cfg.ci.cache.openFirewall;

    # INVENTORY: cache.1.4
    "cache.1.4" = cfg.ci.cache.discovery.auto;

    # INVENTORY: cache.1.5
    "cache.1.5" = cfg.ci.cache.discovery.ranges == [ ];

    # INVENTORY: cache.1.6
    "cache.1.6" = cfg.ci.cache.discovery.interval == 60;

    # INVENTORY: cache.1.7
    "cache.1.7" = fails cacheInterval0.ci.cache.discovery.interval;

    # INVENTORY: cache.1.8
    "cache.1.8" = fails cachePort0.ci.cache.port && fails cachePort65536.ci.cache.port;

    # INVENTORY: cache.1.9
    "cache.1.9" = cfg.ci.cache.alwaysEnabled;

    # INVENTORY: hydra.1.1
    "hydra.1.1" = cfg.ci.hydra.enable;

    # INVENTORY: hydra.1.2
    "hydra.1.2" = cfg.ci.hydra.port == 3000;

    # INVENTORY: hydra.1.3
    "hydra.1.3" = cfg.ci.hydra.bindAddress == "0.0.0.0";

    # INVENTORY: hydra.1.4
    "hydra.1.4" = cfg.ci.hydra.adminPasswordHash == "!";

    # INVENTORY: hydra.1.5
    "hydra.1.5" =
      cfg.ci.hydra.maxOutputSize == 0 && fails hydraMaxOutputNegative.ci.hydra.maxOutputSize;

    # INVENTORY: hydra.1.6
    "hydra.1.6" = cfg.ci.hydra.minimumDiskFree == 20;

    # INVENTORY: hydra.1.7
    "hydra.1.7" = cfg.ci.hydra.minimumDiskFreeEvaluator == 10;

    # INVENTORY: hydra.1.8
    "hydra.1.8" = cfg.ci.hydra.useSubstitutes;

    # INVENTORY: hydra.1.9
    "hydra.1.9" = fails hydraPort0.ci.hydra.port && fails hydraPort65536.ci.hydra.port;

    # INVENTORY: hydra.3.1
    "hydra.3.1" = cfg.services.hydra.enable && cfg.services.hydra.enable == cfg.ci.hydra.enable;

    # INVENTORY: hydra.3.2
    "hydra.3.2" =
      lib.hasInfix "ci" cfg.services.hydra.hydraURL && lib.hasInfix "3000" cfg.services.hydra.hydraURL;

    # INVENTORY: hydra.3.3
    "hydra.3.3" = cfg.services.hydra.notificationSender == "hydra@ci";

    # INVENTORY: hydra.3.4
    "hydra.3.4" = cfg.services.hydra.port == 3000 && cfg.services.hydra.listenHost == "0.0.0.0";

    # INVENTORY: hydra.3.5
    "hydra.3.5" = cfg.services.hydra.useSubstitutes == cfg.ci.hydra.useSubstitutes;

    # INVENTORY: hydra.3.6
    "hydra.3.6" =
      cfg.services.hydra.minimumDiskFree == 20 && cfg.services.hydra.minimumDiskFreeEvaluator == 10;

    # INVENTORY: hydra.3.7
    "hydra.3.7" = guard (hydraMaxOutput.services.hydra.queueRunner.settings.maxOutputSize == 123);

    # INVENTORY: hydra.3.8
    "hydra.3.8" = cfg.services.hydra.queueRunner.settings.machineFreeFn == "DynamicWithMaxJobLimit";

    # INVENTORY: hydra.3.9
    "hydra.3.9" = guard (
      builderJobs4.services.hydra.queueRunner.settings.machineFreeFn == "DynamicWithMaxJobLimit"
    );

    # INVENTORY: hydra.3.10
    "hydra.3.10" = cfg.services.postgresql.enable;

    # INVENTORY: hydra.5.1
    "hydra.5.1" =
      cfg.ci.hydra.evaluatorMemory == 0
      && !(cfg.services.hydra.evaluatorSettings ? evaluator_max_memory_size)
      && cfg.services.hydra.evaluatorSettings.allow_import_from_derivation == true
      && cfg.services.hydra.evaluatorSettings.max_concurrent_evals == 1
      && lib.hasAttr "ojuny-hydra-evaluator-memory" cfg.systemd.services
      && lib.elem "hydra-evaluator.service" cfg.systemd.services.ojuny-hydra-evaluator-memory.before
      && cfg.systemd.services.hydra-evaluator.environment.HYDRA_CONFIG == "/run/ojuny-ci/hydra.conf"
      && lib.hasInfix "/run/ojuny-ci/evaluator.toml" cfg.systemd.services.hydra-evaluator.serviceConfig.ExecStart
      && lib.hasInfix "evaluator_workers = " (readRoot "scripts/evaluator-memory.sh")
      && lib.hasInfix "max_concurrent_evals" (readRoot "scripts/evaluator-memory.sh")
      && lib.hasInfix "OUTPUT_EVALUATOR_TOML" (readRoot "scripts/evaluator-memory.sh");

    # INVENTORY: hydra.5.2
    "hydra.5.2" = guard (
      hydraEvaluatorMemory.services.hydra.evaluatorSettings.evaluator_max_memory_size == 8192
      && lib.hasInfix "evaluator_max_memory_size = 8192" (
        builtins.readFile hydraEvaluatorMemory.environment.etc."hydra/evaluator.toml".source
      )
      && !lib.hasInfix "evaluator_max_memory_size" hydraEvaluatorMemory.services.hydra.extraConfig
      && !lib.hasAttr "ojuny-hydra-evaluator-memory" hydraEvaluatorMemory.systemd.services
    );

    # INVENTORY: jobs.1.1
    "jobs.1.1" = cfg.ci.jobs.checks.enable;

    # INVENTORY: jobs.1.2
    "jobs.1.2" = cfg.ci.jobs.vmTests.enable;

    # INVENTORY: jobs.1.3
    "jobs.1.3" = cfg.ci.jobs.isos.enable == false;

    # INVENTORY: jobs.1.4
    "jobs.1.4" = cfg.ci.jobs.persistentImage.enable == false;

    # INVENTORY: jobs.1.5
    "jobs.1.5" = cfg.ci.jobs.reproducibility.enable == false;

    # INVENTORY: jobs.1.6
    "jobs.1.6" = cfg.ci.jobs.acceptance.enable == false;

    # INVENTORY: jobs.1.7
    "jobs.1.7" = cfg.ci.jobs.installReport.enable;

    # INVENTORY: jobs.1.8
    "jobs.1.8" =
      lib.all
        (
          group:
          lib.isBool cfg.ci.jobs.${group}.enable
          && self.nixosConfigurations.ci.options.ci.jobs.${group}.enable.default == false
        )
        [
          "checks"
          "vmTests"
          "isos"
          "persistentImage"
          "reproducibility"
          "acceptance"
          "installReport"
        ];

    # INVENTORY: jobs.2.1
    "jobs.2.1" = cfg.ci.jobs.extraRepositories == [ ];

    # INVENTORY: jobs.2.2
    "jobs.2.2" = fails jobsBadUrl.ci.jobs.extraRepositories;

    # INVENTORY: jobs.2.3
    "jobs.2.3" = guard ((lib.head jobsDefaults.ci.jobs.extraRepositories).ref == "");

    # INVENTORY: jobs.2.4
    "jobs.2.4" = guard ((lib.head jobsDefaults.ci.jobs.extraRepositories).dir == "");

    # INVENTORY: jobs.2.5
    "jobs.2.5" = guard ((lib.head jobsDefaults.ci.jobs.extraRepositories).groups == "checks");

    # INVENTORY: jobs.2.6
    "jobs.2.6" = fails jobsMissingName.ci.jobs.extraRepositories;

    # INVENTORY: jobs.2.7
    "jobs.2.7" = fails jobsMissingUrl.ci.jobs.extraRepositories;

    # INVENTORY: jobs.2.8
    "jobs.2.8" = guard (
      map (repo: repo.url) jobsUrls.ci.jobs.extraRepositories == [
        "github:ojuny-project/x"
        "https://example.com/x.git"
      ]
    );

    # INVENTORY: jobs.4.1
    "jobs.4.1" =
      lib.hasAttr "ojuny-ci-jobsets" cfg.systemd.services
      && guard (!lib.hasAttr "ojuny-ci-jobsets" hydraOff.systemd.services);

    # INVENTORY: jobs.4.2
    "jobs.4.2" =
      cfg.systemd.services.ojuny-ci-jobsets.serviceConfig.Type == "oneshot"
      && cfg.systemd.services.ojuny-ci-jobsets.serviceConfig.User == "hydra"
      && cfg.systemd.services.ojuny-ci-jobsets.serviceConfig.Group == "hydra";

    # INVENTORY: jobs.4.3
    "jobs.4.3" = lib.all (unit: lib.elem unit cfg.systemd.services.ojuny-ci-jobsets.after) [
      "hydra-init.service"
      "hydra-server.service"
      "postgresql.service"
    ];

    # INVENTORY: jobs.4.4
    "jobs.4.4" =
      lib.elem "hydra-init.service" cfg.systemd.services.ojuny-ci-jobsets.requires
      && lib.elem "postgresql.service" cfg.systemd.services.ojuny-ci-jobsets.requires;

    # INVENTORY: jobs.4.5
    "jobs.4.5" = lib.elem "multi-user.target" cfg.systemd.services.ojuny-ci-jobsets.wantedBy;

    # INVENTORY: jobs.4.6
    "jobs.4.6" = lib.all (name: lib.elem name (map pname cfg.systemd.services.ojuny-ci-jobsets.path)) [
      "coreutils"
      "nix"
      "hydra"
      "postgresql"
    ];

    # INVENTORY: jobs.4.7
    "jobs.4.7" =
      lib.hasInfix "hydra-create-user" cfg.systemd.services.ojuny-ci-jobsets.script
      && lib.hasInfix "--password-hash" cfg.systemd.services.ojuny-ci-jobsets.script;

    # INVENTORY: jobs.4.9
    "jobs.4.9" =
      lib.hasInfix "ojuny" cfg.systemd.services.ojuny-ci-jobsets.script
      && lib.hasInfix cfg.ci.adminUser cfg.systemd.services.ojuny-ci-jobsets.script;

    # INVENTORY: jobs.4.10
    "jobs.4.10" =
      lib.hasInfix "ojuny-jobsets.json" cfg.systemd.services.ojuny-ci-jobsets.script
      && lib.hasInfix "hydra-prepare-declarative-jobset" cfg.systemd.services.ojuny-ci-jobsets.script;

    # INVENTORY: jobs.5.1
    "jobs.5.1" =
      lib.hasAttr "ojuny-ci-jobsets" cfg.systemd.timers
      && guard (!lib.hasAttr "ojuny-ci-jobsets" hydraOff.systemd.timers);

    # INVENTORY: jobs.5.2
    "jobs.5.2" = lib.elem "timers.target" cfg.systemd.timers.ojuny-ci-jobsets.wantedBy;

    # INVENTORY: jobs.5.3
    "jobs.5.3" = cfg.systemd.timers.ojuny-ci-jobsets.timerConfig.OnCalendar == "daily";

    # INVENTORY: jobs.5.4
    "jobs.5.4" = cfg.systemd.timers.ojuny-ci-jobsets.timerConfig.Persistent;

    # INVENTORY: jobs.5.5
    "jobs.5.5" =
      lib.hasInfix "Ojuny Hydra jobset" cfg.systemd.timers.ojuny-ci-jobsets.description
      || lib.hasInfix "Ojuny jobset" cfg.systemd.timers.ojuny-ci-jobsets.description;

    # INVENTORY: jobs.5.6
    "jobs.5.6" =
      !lib.hasAttr "Unit" cfg.systemd.timers.ojuny-ci-jobsets.timerConfig
      && lib.hasAttr "ojuny-ci-jobsets" cfg.systemd.services;

    # INVENTORY: jobset.1.1
    "jobset.1.1" =
      lib.hasAttr "checks-ojuny-cli" jobsDefault
      && jobsDefault."checks-ojuny-cli".flake == "git+https://github.com/ojuny-project/ojuny-cli?dir=ci/checks";

    # INVENTORY: jobset.1.2
    "jobset.1.2" =
      lib.hasAttr "checks-ojuny-cli" jobsOverride
      && lib.hasInfix "probe" jobsOverride."checks-ojuny-cli".flake;

    # INVENTORY: jobset.1.3
    "jobset.1.3" =
      lib.hasPrefix "git+https://github.com/ojuny-project/"
        jobsDefault."checks-ojuny-cli".flake;

    # INVENTORY: jobset.1.4
    "jobset.1.4" = lib.hasInfix "git+https://git.example.com/probe/" jobsHost."checks-ojuny-cli".flake;

    # INVENTORY: jobset.1.5
    "jobset.1.5" = lib.hasPrefix "git+ssh://git@" jobsSsh."checks-ojuny-cli".flake;

    # INVENTORY: jobset.1.6
    "jobset.1.6" = lib.all (name: !lib.hasSuffix "/" jobsDefault.${name}.flake) (
      lib.attrNames jobsDefault
    );

    # INVENTORY: jobset.1.7
    "jobset.1.7" =
      jobsOverride."checks-ojuny-cli".flake != jobsDefault."checks-ojuny-cli".flake
      && jobsOverride."checks-ojuny-site".flake == jobsDefault."checks-ojuny-site".flake;

    # INVENTORY: jobset.2.1
    "jobset.2.1" = lib.all (name: lib.hasAttr name jobsDefault) [
      "checks-ojuny-ci-workflows"
      "checks-ojuny-template"
      "checks-ojuny-installer"
      "checks-ojuny-cli"
      "checks-ojuny-desktop"
      "checks-ojuny-manual"
      "checks-ojuny-site"
      "checks-ojuny-patches"
      "checks-nix-cache-discovery"
      "checks-nix-builder-discovery"
      "checks-nix-connect"
      "checks-nix-settings-gui"
      "checks-nix-web-gui"
      "checks-ojuny-welcome"
      "checks-ojuny-login-splash"
      "checks-nom-cache-discovery"
      "checks-nix-regedit"
      "checks-nix-shell-gui"
      "checks-simple-nix-update-gui"
      "checks-ojuny-ci-server"
      "checks-ojuny-console-desktop"
      "checks-ojuny-minimal-template"
      "checks-ojuny-minimal-installer"
      "checks-obunny-template"
      "checks-ojuny-console-template"
      "checks-ojuny-home-server-template"
      "checks-ojuny-modular-server"
      "checks-ojuny-server-modules"
      "checks-ojuny-cluster"
      "checks-ojuny-liveimg"
      "checks-ojuny-media-creator"
      "checks-ojuny-psuedoterm-desktop"
      "checks-obunny-desktop"
      "checks-ojuny-pro-desktop"
      "checks-desktop-scratchpad"
      "checks-nix-cve"
      "checks-nixpkgs-fexwrapped"
      "checks-wvkbd"
      "checks-raven"
    ];

    # INVENTORY: jobset.2.2
    "jobset.2.2" = lib.all (name: lib.hasAttr name jobsDefault) [
      "vmTests-nix-cache-discovery"
      "vmTests-nix-builder-discovery"
      "vmTests-nix-connect"
      "vmTests-nom-cache-discovery"
      "vmTests-ojuny-installer"
      "vmTests-obunny-template"
      "vmTests-ojuny-console-template"
      "vmTests-ojuny-cluster"
      "vmTests-nix-cve"
    ];

    # INVENTORY: jobset.2.3
    "jobset.2.3" = lib.hasAttr "isos-ojuny-installer" jobsAllTargets;

    # INVENTORY: jobset.2.4
    "jobset.2.4" = lib.hasAttr "persistentImage-ojuny-installer" jobsAllTargets;

    # INVENTORY: jobset.2.5
    "jobset.2.5" = lib.hasAttr "reproducibility-ojuny-installer" jobsAllTargets;

    # INVENTORY: jobset.2.6
    "jobset.2.6" = lib.hasAttr "acceptance-ojuny-installer" jobsAllTargets;

    # INVENTORY: jobset.2.7
    "jobset.2.7" = lib.hasAttr "installReport-ojuny-installer" jobsDefault;

    # INVENTORY: jobset.2.8
    "jobset.2.8" =
      lib.hasAttr "checks-ojuny-ci-workflows" jobsDefault
      && lib.hasAttr "checks-nix-cache-discovery" jobsDefault;

    # INVENTORY: jobset.3.1
    "jobset.3.1" =
      lib.hasAttr "checks-probe" jobsProbeTwoGroups && lib.hasAttr "isos-probe" jobsProbeTwoGroups;

    # INVENTORY: jobset.3.2
    "jobset.3.2" =
      !lib.hasAttr "checks-" jobsProbeSpacedGroups && !lib.hasAttr "isos-" jobsProbeSpacedGroups;

    # INVENTORY: jobset.3.3
    "jobset.3.3" = jobsProbe."checks-probe".flake == "https://example.com/x.git?dir=ci/checks";

    # INVENTORY: jobset.3.4
    "jobset.3.4" =
      jobsGithubRef."checks-probe".flake == "github:ojuny-project/x/main?dir=ci/checks";

    # INVENTORY: jobset.3.5
    "jobset.3.5" =
      lib.hasSuffix "/main?dir=ci/checks" jobsGitlabRef."checks-probe".flake
      && lib.hasSuffix "/main?dir=ci/checks" jobsSourcehutRef."checks-probe".flake;

    # INVENTORY: jobset.3.6
    "jobset.3.6" = lib.hasSuffix "?ref=main&dir=ci/checks" jobsRef."checks-probe".flake;

    # INVENTORY: jobset.3.7
    "jobset.3.7" = lib.hasSuffix "?dir=sub/ci/checks" jobsDir."checks-probe".flake;

    # INVENTORY: jobset.3.8
    "jobset.3.8" = lib.hasSuffix "&dir=sub/ci/checks" jobsRefDir."checks-probe".flake;

    # INVENTORY: jobset.3.9
    "jobset.3.9" = fails (jobsetsFor {
      jobs.extraRepositories = [
        {
          name = "probe";
          url = "https://example.com/x.git";
          groups = "";
        }
      ];
    });

    # INVENTORY: jobset.4.1
    "jobset.4.1" = jobsDefault."checks-ojuny-cli".enabled == 1;

    # INVENTORY: jobset.4.3
    "jobset.4.3" =
      jobsDefault."checks-ojuny-cli".flake == "git+https://github.com/ojuny-project/ojuny-cli?dir=ci/checks";

    # INVENTORY: jobset.4.4
    "jobset.4.4" = jobsDefault."checks-ojuny-cli".description == "Ojuny CI for ojuny-cli";

    # INVENTORY: jobset.4.5
    "jobset.4.5" =
      jobsDefault."checks-ojuny-cli".checkinterval == 300
      && jobsDefault."checks-ojuny-cli".schedulingshares == 100
      && jobsDefault."checks-ojuny-cli".emailoverride == ""
      && jobsDefault."checks-ojuny-cli".keepnr == 3;

    # INVENTORY: jobset.4.6
    "jobset.4.6" =
      lib.hasInfix "?ref=main" jobsRefDir."checks-probe".flake
      && lib.hasInfix "&dir=sub" jobsRefDir."checks-probe".flake;

    # INVENTORY: jobset.4.7
    "jobset.4.7" = jobsProbe."checks-probe".description == "Ojuny CI for probe";

    # INVENTORY: jobset.4.8
    "jobset.4.8" =
      lib.all (field: jobsProbe."checks-probe".${field} == jobsDefault."checks-ojuny-cli".${field})
        [
          "checkinterval"
          "schedulingshares"
          "emailoverride"
          "keepnr"
        ];

    # INVENTORY: jobset.5.1
    "jobset.5.1" =
      !lib.any (
        name:
        lib.hasPrefix "isos-" name
        || lib.hasPrefix "persistentImage-" name
        || lib.hasPrefix "acceptance-" name
        || lib.hasPrefix "reproducibility-" name
      ) (lib.attrNames jobsDefault);

    # INVENTORY: jobset.5.2
    "jobset.5.2" = lib.hasAttr "checks-ojuny-cli" jobsDefault;

    # INVENTORY: jobset.5.3
    "jobset.5.3" = !lib.any (name: lib.hasPrefix "checks-" name) (lib.attrNames jobsChecksOff);

    # INVENTORY: jobset.5.4
    "jobset.5.4" =
      lib.hasAttr "checks-probe" jobsProbeTwoGroups && lib.hasAttr "isos-probe" jobsProbeTwoGroups;

    # INVENTORY: jobset.5.5
    "jobset.5.5" = lib.hasAttr "checks-probe" jobsProbe;

    # INVENTORY: jobset.5.6
    "jobset.5.6" = lib.hasAttr "checks-probe" jobsProbe && lib.hasAttr "checks-ojuny-cli" jobsProbe;

    # INVENTORY: jobset.5.7
    "jobset.5.7" = lib.hasAttr "isos-probe" jobsProbeIsos;

    # INVENTORY: jobset.6.1
    "jobset.6.1" = fails (jobsetsFor {
      jobs.extraRepositories = [
        {
          name = "";
          url = "https://example.com/x.git";
        }
      ];
    });

    # INVENTORY: jobset.6.2
    "jobset.6.2" = fails (jobsetsFor {
      jobs.extraRepositories = [
        {
          name = "probe";
          url = "";
        }
      ];
    });

    # INVENTORY: jobset.6.3
    "jobset.6.3" = fails (jobsetsFor {
      jobs.extraRepositories = [
        {
          name = "probe";
          url = "https://example.com/x.git";
          groups = "";
        }
      ];
    });

    # INVENTORY: jobset.6.4
    "jobset.6.4" = fails (jobsetsFor {
      jobs.extraRepositories = [
        {
          name = "probe";
          url = "https://example.com/x.git";
          groups = "bogus";
        }
      ];
    });

    # INVENTORY: jobset.6.5
    "jobset.6.5" = fails (jobsetsFor {
      jobs.extraRepositories = [
        {
          name = "probe";
          url = "https://example.com/x.git";
        }
        {
          name = "probe";
          url = "https://example.com/y.git";
        }
      ];
    });

    # INVENTORY: jobset.6.6
    "jobset.6.6" = fails (jobsetsFor {
      jobs.extraRepositories = [
        {
          name = "ojuny-cli";
          url = "https://example.com/x.git";
        }
      ];
    });

    # INVENTORY: jobset.6.7
    "jobset.6.7" = lib.hasAttr "checks-probe" jobsProbe;

    # INVENTORY: jobset.6.8
    "jobset.6.8" =
      lib.hasAttr "checks-probe" jobsProbeTwoGroups
      && lib.hasAttr "isos-probe" jobsProbeTwoGroups
      && fails (jobsetsFor {
        jobs.extraRepositories = [
          {
            name = "probe";
            url = "https://example.com/x.git";
            groups = "checks bogus";
          }
        ];
      });

    # INVENTORY: jobset.7.1
    "jobset.7.1" = lib.hasAttr "build-ojuny-cli" jobsDefault;

    # INVENTORY: jobset.7.2
    "jobset.7.2" =
      !lib.hasAttr "checks-ojuny-pentest-server" jobsDefault
      && !lib.hasAttr "build-ojuny-pentest-server" jobsDefault;

    # INVENTORY: jobset.7.3
    "jobset.7.3" =
      jobsCiTargets."checks-ojuny-cli".flake
      == "git+https://github.com/ojuny-project/ojuny-cli?dir=ci/checks";

    # INVENTORY: jobset.7.4
    "jobset.7.4" =
      jobsCiTargetsDir."checks-probe".flake == "https://example.com/x.git?dir=sub/ci/checks";

    # INVENTORY: jobset.7.5
    "jobset.7.5" =
      !lib.hasAttr "build-ojuny-cli" jobsBuildOff
      && !lib.any (name: lib.hasPrefix "build-" name) (lib.attrNames jobsBuildOff);

    # INVENTORY: jobset.7.6
    "jobset.7.6" =
      !lib.hasAttr "checks-ojuny-cli" jobsDisabled && !lib.hasAttr "build-ojuny-cli" jobsDisabled;

    # INVENTORY: jobset.7.7
    "jobset.7.7" =
      !lib.hasAttr "aarch64-build-ojuny-cli" jobsDefault
      && !lib.any (name: lib.hasPrefix "aarch64-" name) (lib.attrNames jobsDefault);

    # INVENTORY: jobset.7.8
    "jobset.7.8" =
      jobsAarch64."aarch64-build-ojuny-cli".flake
      == "git+https://github.com/ojuny-project/ojuny-cli?dir=ci/aarch64/build"
      && lib.hasAttr "build-ojuny-cli" jobsAarch64
      && !lib.hasAttr "aarch64-vmTests-ojuny-cli" jobsAarch64;

    # INVENTORY: jobset.7.9
    "jobset.7.9" =
      !lib.any (name: lib.hasPrefix "build-" name) (lib.attrNames jobsAarch64Only)
      && !lib.hasAttr "checks-ojuny-cli" jobsAarch64Only
      && lib.hasAttr "aarch64-build-ojuny-cli" jobsAarch64Only;

    # INVENTORY: jobs.6.1
    "jobs.6.1" = cfg.ci.jobs.build.enable;

    # INVENTORY: jobs.6.2
    "jobs.6.2" = cfg.ci.jobs.disabledRepositories == [ "ojuny-pentest-server" ];

    # INVENTORY: jobs.6.3
    "jobs.6.3" = cfg.ci.jobs.useCiTargets == true;

    # INVENTORY: jobs.6.4
    "jobs.6.4" = cfg.ci.jobs.systems.x86_64.enable && !cfg.ci.jobs.systems.aarch64.enable;

    # INVENTORY: builders.1.1
    "builders.1.1" = cfg.ci.builder.enable;

    # INVENTORY: builders.1.2
    "builders.1.2" = cfg.ci.builder.buildCores == 0;

    # INVENTORY: builders.1.3
    "builders.1.3" = cfg.ci.builder.maxJobs == 0;

    # INVENTORY: builders.1.4
    "builders.1.4" = cfg.ci.builder.speedFactor == 1.0;

    # INVENTORY: builders.1.5
    "builders.1.5" = cfg.ci.builder.cpuPsiThreshold == 75.0;

    # INVENTORY: builders.1.6
    "builders.1.6" = cfg.ci.builder.memPsiThreshold == 80.0;

    # INVENTORY: builders.1.7
    "builders.1.7" = cfg.ci.builder.load1Threshold == 8.0;

    # INVENTORY: builders.1.8
    "builders.1.8" =
      cfg.ci.builder.buildDirAvailThreshold == 10.0 && cfg.ci.builder.storeAvailThreshold == 10.0;

    # INVENTORY: builders.1.9
    "builders.1.9" = cfg.ci.builder.systems == null && cfg.ci.builder.supportedFeatures == null;

    # INVENTORY: builders.1.10
    "builders.1.10" =
      fails builderCoresNegative.ci.builder.buildCores && fails builderJobsNegative.ci.builder.maxJobs;

    # INVENTORY: builders.1.11
    "builders.1.11" = guard (
      builderLists.ci.builder.systems == [ "x86_64-linux" ]
      && builderLists.ci.builder.supportedFeatures == [ "kvm" ]
    );

    # INVENTORY: builders.3.1
    "builders.3.1" =
      cfg.services.hydra-builder.enable
      && guard (!hydraOff.services.hydra-builder.enable && !builderOff.services.hydra-builder.enable);

    # INVENTORY: builders.3.2
    "builders.3.2" =
      cfg.services.hydra-builder.queueRunnerAddr
      == "http://127.0.0.1:${toString cfg.services.hydra.queueRunner.grpc.port}";

    # INVENTORY: builders.3.3
    "builders.3.3" = guard (builderCores4.services.hydra-builder.settings.buildCores == 4);

    # INVENTORY: builders.3.4
    "builders.3.4" = guard (builderJobs4.services.hydra-builder.settings.maxJobs == 4);

    # INVENTORY: builders.3.5
    "builders.3.5" =
      cfg.ci.builder.maxJobs == 0
      && cfg.services.hydra-builder.settings.maxJobs == 65535
      && cfg.services.hydra.queueRunner.settings.machineFreeFn == "DynamicWithMaxJobLimit";

    # INVENTORY: builders.3.6
    "builders.3.6" =
      cfg.services.hydra-builder.settings.speedFactor == cfg.ci.builder.speedFactor
      && cfg.services.hydra-builder.settings.cpuPsiThreshold == cfg.ci.builder.cpuPsiThreshold
      && cfg.services.hydra-builder.settings.memPsiThreshold == cfg.ci.builder.memPsiThreshold
      && cfg.services.hydra-builder.settings.load1Threshold == cfg.ci.builder.load1Threshold
      &&
        cfg.services.hydra-builder.settings.buildDirAvailThreshold == cfg.ci.builder.buildDirAvailThreshold
      && cfg.services.hydra-builder.settings.storeAvailThreshold == cfg.ci.builder.storeAvailThreshold;

    # INVENTORY: builders.3.7
    "builders.3.7" =
      cfg.services.hydra-builder.settings.systems == [ "x86_64-linux" ]
      && cfg.services.hydra-builder.settings.supportedFeatures == null
      && guard (
        builderLists.services.hydra-builder.settings.systems == [ "x86_64-linux" ]
        && builderLists.services.hydra-builder.settings.supportedFeatures == [ "kvm" ]
      );

    # INVENTORY: builders.3.8
    "builders.3.8" = guard (builderOff.services.hydra-builder.enable == false);

    # INVENTORY: builders.4.1
    "builders.4.1" = (import (root + "/nixos/builders.nix") { }) == { };

    # INVENTORY: builders.4.2
    "builders.4.2" = ((import (root + "/nixos/builders.nix") { }).options or { }) == { };

    # INVENTORY: builders.4.3
    "builders.4.3" = ((import (root + "/nixos/builders.nix") { }).services or { }) == { };

    # INVENTORY: builders.4.4
    "builders.4.4" = ((import (root + "/nixos/builders.nix") { }).nix.buildMachines or [ ]) == [ ];

    # INVENTORY: builders.5.1
    "builders.5.1" = (import (root + "/nixos/builders-backend.nix") { }) == { };

    # INVENTORY: builders.5.2
    "builders.5.2" = ((import (root + "/nixos/builders-backend.nix") { }).options or { }) == { };

    # INVENTORY: builders.5.3
    "builders.5.3" =
      ((import (root + "/nixos/builders-backend.nix") { }).environment.etc or { }) == { };

    # INVENTORY: builders.5.4
    "builders.5.4" =
      ((import (root + "/nixos/builders-backend.nix") { }).nix.distributedBuilds or false) == false;

    # INVENTORY: remote.1.1
    "remote.1.1" = cfg.ci.nixConnect.enable;

    # INVENTORY: remote.1.2
    "remote.1.2" = cfg.ci.nixConnect.cli;

    # INVENTORY: remote.1.3
    "remote.1.3" = cfg.ci.nixConnect.gui == false;

    # INVENTORY: remote.1.4
    "remote.1.4" = cfg.ci.nixConnect.infoPort == 5060 && cfg.ci.nixConnect.controlPort == 5061;

    # INVENTORY: remote.1.5
    "remote.1.5" = cfg.ci.nixConnect.openFirewall;

    # INVENTORY: remote.1.6
    "remote.1.6" =
      cfg.ci.nixConnect.discovery.auto
      && cfg.ci.nixConnect.discovery.ranges == [ ]
      && cfg.ci.nixConnect.discovery.interval == 60;

    # INVENTORY: remote.1.7
    "remote.1.7" =
      cfg.ci.nixConnect.discovery.timeout == 2 && cfg.ci.nixConnect.discovery.workers == 64;

    # INVENTORY: remote.1.8
    "remote.1.8" = cfg.ci.nixConnect.trustedNetworks == [ ] && cfg.ci.nixConnect.publicIpUrl == "";

    # INVENTORY: remote.1.9
    "remote.1.9" =
      cfg.ci.nixConnect.magicRollback.enable
      && cfg.ci.nixConnect.magicRollback.mode == "automatic"
      && cfg.ci.nixConnect.magicRollback.automaticTimeout == 60
      && cfg.ci.nixConnect.magicRollback.manualTimeout == 600;

    # INVENTORY: remote.1.10
    "remote.1.10" =
      cfg.ci.nixConnect.registration.repository == ""
      && cfg.ci.nixConnect.registration.branch == "main"
      && cfg.ci.nixConnect.registration.host == "ci";

    # INVENTORY: remote.1.11
    "remote.1.11" = fails ncRollbackBogus.ci.nixConnect.magicRollback.mode;

    # INVENTORY: remote.1.12
    "remote.1.12" = fails ncInterval0.ci.nixConnect.discovery.interval;

    # INVENTORY: remote.1.13
    "remote.1.13" = fails ncPort0.ci.nixConnect.infoPort && fails ncPort65536.ci.nixConnect.infoPort;

    # INVENTORY: remote.3.1
    "remote.3.1" = guard (lib.hasAttr "enable" legacy.ci.connect);

    # INVENTORY: remote.3.2
    "remote.3.2" = guard (
      legacy.ci.connect.enable
      && legacy.ci.connect.infoPort == 5060
      && legacy.ci.connect.controlPort == 5061
    );

    # INVENTORY: remote.3.3
    "remote.3.3" = guard (
      lib.hasAttr "auto" legacy.ci.connect.discovery
      && lib.hasAttr "ranges" legacy.ci.connect.discovery
      && lib.hasAttr "interval" legacy.ci.connect.discovery
    );

    # INVENTORY: remote.3.4
    "remote.3.4" = guard (legacy.services.nix-connect.initialAccount == "probe");

    # INVENTORY: remote.3.5
    "remote.3.5" = guard (
      legacy.services.nix-connect.infoPort == 6060
      && legacy.services.nix-connect.controlPort == 6061
      && legacy.services.nix-connect.openFirewall == false
      && legacy.services.nix-connect.discovery.ranges == [ "10.0.0.0/24" ]
    );

    # INVENTORY: remote.3.7
    "remote.3.7" = fails legacyConflict.system.build.toplevel.drvPath;

    # INVENTORY: web.1.2
    "web.1.2" = cfg.ci.webGui.withOjunyWidgets == false;

    # INVENTORY: web.1.3
    "web.1.3" = cfg.ci.webGui.listenAddress == "0.0.0.0";

    # INVENTORY: web.1.4
    "web.1.4" = cfg.ci.webGui.port == 8787;

    # INVENTORY: web.1.5
    "web.1.5" = cfg.ci.webGui.allowRemote;

    # INVENTORY: web.1.6
    "web.1.6" = cfg.ci.webGui.allowedGroups == [ "wheel" ];

    # INVENTORY: web.1.7
    "web.1.7" = cfg.ci.webGui.openFirewall;

    # INVENTORY: web.1.8
    "web.1.8" =
      self.nixosConfigurations.ci.options.ci.webGui.flakePath.default == "/home/user/repos/nix-flake";

    # INVENTORY: web.1.9
    "web.1.9" = cfg.ci.webGui.startupPage == null;

    # INVENTORY: web.1.10
    "web.1.10" = cfg.ci.webGui.sessionTtlSeconds == 43200 && cfg.ci.webGui.maxSessions == 16;

    # INVENTORY: web.1.11
    "web.1.11" = cfg.ci.webGui.secureCookie == false;

    # INVENTORY: web.1.12
    "web.1.12" =
      fails wgSessionTtl0.ci.webGui.sessionTtlSeconds && fails wgMaxSessions0.ci.webGui.maxSessions;

    # INVENTORY: web.1.13
    "web.1.13" = fails wgPort0.ci.webGui.port && fails wgPort65536.ci.webGui.port;

    # INVENTORY: deploy.1.1
    "deploy.1.1" =
      lib.attrNames self.deploy.nodes
      == lib.filter (name: name != "ci-aarch64-builder") (lib.attrNames self.nixosConfigurations);

    # INVENTORY: deploy.1.2
    "deploy.1.2" = lib.all (name: self.deploy.nodes.${name}.hostname == name) (
      lib.attrNames self.deploy.nodes
    );

    # INVENTORY: deploy.1.3
    "deploy.1.3" = lib.all (
      name: self.deploy.nodes.${name}.sshUser == self.nixosConfigurations.${name}.config.ci.adminUser
    ) (lib.attrNames self.deploy.nodes);

    # INVENTORY: deploy.1.4
    "deploy.1.4" = lib.all (name: self.deploy.nodes.${name}.profiles.system.user == "root") (
      lib.attrNames self.deploy.nodes
    );

    # INVENTORY: deploy.1.5
    "deploy.1.5" = lib.all (
      name: lib.hasPrefix "/nix/store/" self.deploy.nodes.${name}.profiles.system.path.drvPath
    ) (lib.attrNames self.deploy.nodes);

    # INVENTORY: deploy.1.6
    "deploy.1.6" =
      self.deploy.nodes.ci.profiles.system.path.system == "x86_64-linux"
      && self.deploy.nodes.ci-aarch64.profiles.system.path.system == "aarch64-linux";

    # INVENTORY: integration.1.1
    "integration.1.1" =
      cfg.services.nix-cache-discovery.enable
      && cfg.services.nix-cache-discovery.enable == cfg.ci.cache.enable;

    # INVENTORY: integration.1.2
    "integration.1.2" = guard (
      cacheProbe.services.nix-cache-discovery.port == 5056
      && cacheProbe.services.nix-cache-discovery.openFirewall == false
    );

    # INVENTORY: integration.1.3
    "integration.1.3" =
      cfg.services.nix-cache-discovery.exclusive && cfg.services.nix-cache-discovery.priority == 30;

    # INVENTORY: integration.1.4
    "integration.1.4" =
      lib.elem "https://cache.nixos.org" cfg.services.nix-cache-discovery.fallbackSubstituters
      && lib.elem "https://nix-cache.duxlabs.dev" cfg.services.nix-cache-discovery.fallbackSubstituters;

    # INVENTORY: integration.1.5
    "integration.1.5" = cfg.services.nix-cache-discovery.verifyFallbackSignatures;

    # INVENTORY: integration.1.6
    "integration.1.6" = guard (
      cacheDiscovery.services.nix-cache-discovery.discovery.auto == false
      && cacheDiscovery.services.nix-cache-discovery.discovery.ranges == [ "10.0.0.0/24" ]
      && cacheDiscovery.services.nix-cache-discovery.discovery.interval == 30
    );

    # INVENTORY: integration.1.7
    "integration.1.7" = guard (cacheOff.services.nix-cache-discovery.enable == false);

    # INVENTORY: integration.1.8
    "integration.1.8" = guard (
      cfg.services.nix-cache-discovery.always-enabled
      && cacheBusyAware.services.nix-cache-discovery.always-enabled == false
    );

    # INVENTORY: integration.2.1
    "integration.2.1" =
      cfg.services.nix-connect.enable && cfg.services.nix-connect.enable == cfg.ci.nixConnect.enable;

    # INVENTORY: integration.2.2
    "integration.2.2" = guard (
      ncCli.services.nix-connect.cli.enable == false && ncCli.services.nix-connect.gui.enable == true
    );

    # INVENTORY: integration.2.3
    "integration.2.3" = guard (
      ncPorts.services.nix-connect.infoPort == 6060 && ncPorts.services.nix-connect.controlPort == 6061
    );

    # INVENTORY: integration.2.4
    "integration.2.4" =
      cfg.ci.nixConnect.openFirewall && cfg.services.nix-connect.openFirewall == false;

    # INVENTORY: integration.2.5
    "integration.2.5" =
      cfg.services.nix-connect.initialAccount == cfg.ci.adminUser
      && cfg.services.nix-connect.sshUser == cfg.ci.adminUser;

    # INVENTORY: integration.2.6
    "integration.2.6" = guard (sshPort2222.services.nix-connect.sshPort == 2222);

    # INVENTORY: integration.2.7
    "integration.2.7" = lib.elem cfg.ci.adminUser cfg.services.nix-connect.members;

    # INVENTORY: integration.2.8
    "integration.2.8" = guard (
      ncDiscovery.services.nix-connect.discovery.timeout == 5
      && ncDiscovery.services.nix-connect.discovery.workers == 8
    );

    # INVENTORY: integration.2.9
    "integration.2.9" = guard (
      ncTrusted.services.nix-connect.trustedNetworks == [ "10.0.0.0/8" ]
      && ncTrusted.services.nix-connect.publicIpUrl == "https://probe"
    );

    # INVENTORY: integration.2.10
    "integration.2.10" = guard (
      ncRollback.services.nix-connect.magicRollback.enable == false
      && ncRollback.services.nix-connect.magicRollback.mode == "manual"
    );

    # INVENTORY: integration.2.11
    "integration.2.11" = guard (
      ncRegistration.services.nix-connect.registration.repository == "https://example.com/probe.git"
      && ncRegistration.services.nix-connect.registration.branch == "probe"
      && ncRegistration.services.nix-connect.registration.host == "probe"
    );

    # INVENTORY: integration.3.1
    "integration.3.1" =
      cfg.services.nix-web-gui.enable && cfg.services.nix-web-gui.enable == cfg.ci.webGui.enable;

    # INVENTORY: integration.3.2
    "integration.3.2" = guard (wgWidgets.services.nix-web-gui.withOjunyWidgets == true);

    # INVENTORY: integration.3.3
    "integration.3.3" = guard (
      wgListener.services.nix-web-gui.listenAddress == "127.0.0.1"
      && wgListener.services.nix-web-gui.port == 9000
    );

    # INVENTORY: integration.3.4
    "integration.3.4" = cfg.services.nix-web-gui.theme == "tokyo-night-storm";

    # INVENTORY: integration.3.5
    "integration.3.5" = guard (
      wgAccess.services.nix-web-gui.allowRemote == false
      && wgAccess.services.nix-web-gui.allowedGroups == [ "probe" ]
    );

    # INVENTORY: integration.3.6
    "integration.3.6" = cfg.ci.webGui.openFirewall && cfg.services.nix-web-gui.openFirewall == false;

    # INVENTORY: integration.3.7
    "integration.3.7" = guard (wgFlakePath.services.nix-web-gui.flakePath == "/srv/probe");

    # INVENTORY: integration.3.8
    "integration.3.8" = cfg.services.nix-web-gui.flakePath == "/home/user/repos/nix-flake";

    # INVENTORY: integration.3.9
    "integration.3.9" = guard (
      wgSession.services.nix-web-gui.startupPage == "probe"
      && wgSession.services.nix-web-gui.sessionTtlSeconds == 600
      && wgSession.services.nix-web-gui.maxSessions == 4
      && wgSession.services.nix-web-gui.secureCookie == true
    );

    # INVENTORY: integration.4.1
    "integration.4.1" = guard (
      let
        cli = lib.findFirst (package: pname package == "ojuny-cli") null cfg.environment.systemPackages;
      in
      cli != null && lib.hasInfix "ojuny-cli" cli.name && cli.system == cfg.nixpkgs.hostPlatform.system
    );

    # INVENTORY: docs.15.3
    "docs.15.3" = guard (lib.hasPrefix "/nix/store/" minimalExample.system.build.toplevel.drvPath);

    # INVENTORY: docs.16.5
    "docs.16.5" = guard (
      lib.hasPrefix "/nix/store/" glusterExample.system.build.toplevel.drvPath
      && lib.hasAttr "/var/lib/ojuny-ci/artifacts" glusterExample.fileSystems
    );

    # INVENTORY: docs.17.5
    "docs.17.5" = guard (
      lib.hasPrefix "/nix/store/" nfsExample.system.build.toplevel.drvPath
      && lib.hasAttr "/var/lib/ojuny-ci/artifacts" nfsExample.fileSystems
    );

    # INVENTORY: docs.18.4
    "docs.18.4" = guard (
      builderHost.services.hydra-builder.enable
      && builderHost.services.hydra-builder.settings.maxJobs == 4
    );
  };

  built = {
    # INVENTORY: flake.4.2
    "flake.4.2" = pkgs.runCommand "inventory-flake-4-2" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
      test -x ${self.packages.x86_64-linux.prepare-repo}/bin/prepare-repo
      grep -F 'prepare-repo.py' ${self.packages.x86_64-linux.prepare-repo}/bin/prepare-repo
      touch $out
    '';

    # INVENTORY: flake.4.3
    "flake.4.3" = pkgs.runCommand "inventory-flake-4-3" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
      test -x ${self.packages.x86_64-linux.regenerate-hardware}/bin/regenerate-hardware
      grep -F 'regenerate-hardware.py' ${self.packages.x86_64-linux.regenerate-hardware}/bin/regenerate-hardware
      touch $out
    '';

    # INVENTORY: flake.4.4
    "flake.4.4" = pkgs.runCommand "inventory-flake-4-4" { nativeBuildInputs = [ pkgs.jq ]; } ''
      jq -e 'has("checks-ojuny-cli")' ${self.packages.x86_64-linux.jobsets-json} > /dev/null
      touch $out
    '';

    # INVENTORY: flake.5.1
    "flake.5.1" = pkgs.runCommand "inventory-flake-5-1" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
      grep -F 'nix flake check "$@"' ${self.apps.x86_64-linux.ci.program}
      touch $out
    '';

    # INVENTORY: flake.9.1
    "flake.9.1" = pkgs.runCommand "inventory-flake-9-1" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
      grep -F 'nixos-facter' ${self.apps.x86_64-linux.generate-hw.program}
      touch $out
    '';

    # INVENTORY: flake.9.2
    "flake.9.2" = pkgs.runCommand "inventory-flake-9-2" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
      grep -F 'mkpasswd' ${self.apps.x86_64-linux.generate-user.program}
      touch $out
    '';

    # INVENTORY: flake.9.3
    "flake.9.3" = pkgs.runCommand "inventory-flake-9-3" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
      grep -F 'create-new-system:' ${self.apps.x86_64-linux.create-new-system.program}
      touch $out
    '';

    # INVENTORY: flake.9.4
    "flake.9.4" = pkgs.runCommand "inventory-flake-9-4" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
      grep -F 'TEMPLATE_ROOT' ${self.apps.x86_64-linux.check.program}
      grep -F 'check-template.py --root "$TEMPLATE_ROOT"' ${self.apps.x86_64-linux.check.program}
      touch $out
    '';

    # INVENTORY: flake.9.5
    "flake.9.5" = pkgs.runCommand "inventory-flake-9-5" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
      grep -E 'generate-(hw|user)|create-new-system' ${self.apps.x86_64-linux.setup.program}
      touch $out
    '';

    # INVENTORY: flake.9.6
    "flake.9.6" = pkgs.runCommand "inventory-flake-9-6" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
      grep -F 'prepare-repo.py' ${self.apps.x86_64-linux.prepare-repo.program}
      grep -F '$@' ${self.apps.x86_64-linux.prepare-repo.program}
      touch $out
    '';

    # INVENTORY: flake.9.7
    "flake.9.7" = pkgs.runCommand "inventory-flake-9-7" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
      grep -F 'regenerate-hardware.py' ${self.apps.x86_64-linux.regenerate-hardware.program}
      grep -F '$@' ${self.apps.x86_64-linux.regenerate-hardware.program}
      touch $out
    '';

    # INVENTORY: flake.9.8
    "flake.9.8" = pkgs.runCommand "inventory-flake-9-8" { nativeBuildInputs = [ pkgs.gnugrep ]; } ''
      set +e
      ${self.apps.x86_64-linux.prepare-repo.program} --definitely-unknown > output 2>&1
      status=$?
      set -e
      if [ "$status" -eq 0 ]; then
        cat output >&2
        exit 1
      fi
      grep -F 'prepare-repo.py: error:' output
      touch $out
    '';
  };

  toCheck =
    id: name: value:
    lib.nameValuePair name (if builtins.isBool value then mkCheck id (guard value) else value);

  mkCheck =
    id: ok:
    pkgs.runCommand "inventory-${lib.replaceStrings [ "." ] [ "-" ] id}" { } (
      if ok then "touch $out" else "echo 'INVENTORY ${id} failed' >&2; exit 1"
    );

  named = lib.mapAttrs' (
    id: value: toCheck id "inventory-${lib.replaceStrings [ "." ] [ "-" ] id}" value
  ) (simple // built);
in
if pkgs.system != "x86_64-linux" then { } else named
