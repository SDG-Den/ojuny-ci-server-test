{
  description = "Ojuny CI server";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:vic/import-tree";

    nix-cache-discovery = {
      url = "github:ojuny-project/nix-cache-discovery";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-connect = {
      url = "github:ojuny-project/nix-connect";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-web-gui = {
      url = "github:ojuny-project/nix-web-gui";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-web-gui-terminald = {
      url = "github:ojuny-project/nix-web-gui";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ojuny-cli = {
      url = "github:ojuny-project/ojuny-cli";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    stylix = {
      url = "github:danth/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ self, nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      forAllSystems = nixpkgs.lib.genAttrs systems;

      hostFor = system: if system == "aarch64-linux" then "ci-aarch64" else "ci";

      mkTools =
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};

          checkSrc = pkgs.runCommand "ojuny-check-src" { } ''
            mkdir -p $out
            cp ${./scripts/check-template.py} $out/check-template.py
            cp ${./scripts/flake_structure.py} $out/flake_structure.py
          '';

          generate-hw = pkgs.writeShellApplication {
            name = "generate-hw";
            runtimeInputs = [
              pkgs.python3
              pkgs.nixos-install-tools
              pkgs.nixos-facter
              pkgs.coreutils
              pkgs.gnused
              pkgs.gnugrep
              pkgs.util-linux
              pkgs.sudo
            ];
            text = builtins.readFile ./scripts/generate-hw.sh;
          };

          generate-user = pkgs.writeShellApplication {
            name = "generate-user";
            runtimeInputs = [
              pkgs.python3
              pkgs.mkpasswd
              pkgs.coreutils
            ];
            text = builtins.readFile ./scripts/generate-user.sh;
          };

          create-new-system = pkgs.writeShellApplication {
            name = "create-new-system";
            runtimeInputs = [
              pkgs.python3
              pkgs.coreutils
            ];
            text = builtins.readFile ./scripts/create-new-system.sh;
          };

          check = pkgs.writeShellApplication {
            name = "check";
            runtimeInputs = [
              pkgs.python3
              pkgs.nix
            ];
            text = ''
              export TEMPLATE_ROOT=${./.}
              exec python3 ${checkSrc}/check-template.py --root "$TEMPLATE_ROOT" "$@"
            '';
          };

          setup = pkgs.writeShellApplication {
            name = "setup";
            runtimeInputs = [
              pkgs.python3
              pkgs.nix
              pkgs.nixos-rebuild
              pkgs.git
              pkgs.coreutils
              pkgs.systemd
              pkgs.sudo
              pkgs.gnused
              generate-hw
              generate-user
              create-new-system
            ];
            text = builtins.readFile ./scripts/setup.sh;
          };

          prepare-repo = pkgs.writeShellApplication {
            name = "prepare-repo";
            runtimeInputs = [
              pkgs.python3
              pkgs.coreutils
              pkgs.iproute2
            ];
            text = ''
              exec python3 ${./scripts/prepare-repo.py} "$@"
            '';
          };

          regenerate-hardware = pkgs.writeShellApplication {
            name = "regenerate-hardware";
            runtimeInputs = [
              pkgs.python3
              pkgs.nixos-install-tools
              pkgs.util-linux
              pkgs.coreutils
              pkgs.gnused
              pkgs.gnugrep
            ];
            text = ''
              exec python3 ${./scripts/regenerate-hardware.py} "$@"
            '';
          };
        in
        {
          inherit
            setup
            generate-hw
            generate-user
            create-new-system
            check
            prepare-repo
            regenerate-hardware
            ;
        };
    in
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        (inputs.import-tree ./modules)
        inputs.flake-parts.flakeModules.modules
      ];

      inherit systems;

      flake = {
        packages = forAllSystems (
          system:
          let
            pkgs = nixpkgs.legacyPackages.${system};
            configuration = self.nixosConfigurations.${hostFor system}.config;
            jobsets = import ./lib/jobsets.nix {
              lib = pkgs.lib;
              ci = configuration.ci;
            };

            proxmox-image = pkgs.writeShellApplication {
              name = "proxmox-image";
              runtimeInputs = [
                pkgs.coreutils
                pkgs.nix
                pkgs.nixos-generators
              ];
              text = builtins.readFile ./scripts/proxmox-image.sh;
            };

            jobsetsJson = pkgs.writeText "ojuny-jobsets.json" (builtins.toJSON jobsets);
          in
          {
            inherit proxmox-image;
            prepare-repo = (mkTools system).prepare-repo;
            regenerate-hardware = (mkTools system).regenerate-hardware;
            jobsets-json = jobsetsJson;
            default = jobsetsJson;
          }
        );

        apps = forAllSystems (
          system:
          let
            pkgs = nixpkgs.legacyPackages.${system};
            tools = mkTools system;
            proxmox-image = self.packages.${system}.proxmox-image;
          in
          {
            ci = {
              type = "app";
              program = "${
                pkgs.writeShellApplication {
                  name = "ci";
                  runtimeInputs = [ pkgs.nix ];
                  text = ''
                    exec nix flake check "$@"
                  '';
                }
              }/bin/ci";
            };
            proxmox-image = {
              type = "app";
              program = "${proxmox-image}/bin/proxmox-image";
            };
            setup = {
              type = "app";
              program = "${tools.setup}/bin/setup";
            };
            generate-hw = {
              type = "app";
              program = "${tools.generate-hw}/bin/generate-hw";
            };
            generate-user = {
              type = "app";
              program = "${tools.generate-user}/bin/generate-user";
            };
            create-new-system = {
              type = "app";
              program = "${tools.create-new-system}/bin/create-new-system";
            };
            check = {
              type = "app";
              program = "${tools.check}/bin/check";
            };
            prepare-repo = {
              type = "app";
              program = "${tools.prepare-repo}/bin/prepare-repo";
            };
            regenerate-hardware = {
              type = "app";
              program = "${tools.regenerate-hardware}/bin/regenerate-hardware";
            };
            default = {
              type = "app";
              program = "${tools.setup}/bin/setup";
            };
          }
        );

        checks = forAllSystems (
          system:
          let
            pkgs = nixpkgs.legacyPackages.${system};
            configuration = self.nixosConfigurations.${hostFor system}.config;
            jobsets = import ./lib/jobsets.nix {
              lib = pkgs.lib;
              ci = configuration.ci;
            };
            jobsetsJson = pkgs.writeText "ojuny-jobsets.json" (builtins.toJSON jobsets);
          in
          import ./checks {
            inherit pkgs configuration jobsetsJson;
            hydraJobs = self.hydraJobs;
            apps = self.apps.${system};
            root = ./.;
            inherit self nixpkgs inputs;
          }
        );

        deploy.nodes = builtins.mapAttrs (name: configuration: {
          hostname = name;
          sshUser = configuration.config.ci.adminUser;
          profiles.system = {
            user = "root";
            path =
              inputs.deploy-rs.lib.${configuration.config.nixpkgs.hostPlatform.system}.activate.nixos
                configuration;
          };
        }) self.nixosConfigurations;

        hydraJobs =
          let
            pkgs = nixpkgs.legacyPackages.x86_64-linux;
            lib = pkgs.lib;
            checks = self.checks.x86_64-linux;
            fullChecks = builtins.filter (name: name != "hydra-jobs" && name != "default") (
              builtins.attrNames checks
            );
            hydraPackages = lib.filterAttrs (_: lib.isDerivation) self.packages.x86_64-linux;
            hydraToplevels =
              lib.mapAttrs'
                (
                  name: configuration:
                  lib.nameValuePair "system-${name}" (
                    if name == "ci" then
                      self.nixosConfigurations.ci.config.system.build.toplevel
                    else
                      configuration.config.system.build.toplevel
                  )
                )
                (
                  lib.filterAttrs (
                    _: configuration:
                    (configuration.pkgs.stdenv.hostPlatform.system or null) == "x86_64-linux"
                    && configuration.config.system.build ? toplevel
                  ) self.nixosConfigurations
                );
            generatedHardware =
              builtins.match ".*fileSystems.*" (builtins.readFile ./modules/00-hardware.nix) != null;
          in
          {
            x86_64-linux =
              builtins.removeAttrs checks [
                "hydra-jobs"
                "default"
              ]
              // hydraPackages
              // hydraToplevels
              // {
                full = pkgs.buildEnv {
                  name = "ojuny-ci-server-full";
                  paths =
                    map (name: checks.${name}) fullChecks
                    ++ lib.attrValues hydraPackages
                    ++ lib.optionals generatedHardware (lib.attrValues hydraToplevels);
                };
              };
          };

        formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt);
      };
    };
}
