{
  description = "ojuny-ci-server build CI target";

  inputs.target.url = "path:../..";
  inputs.nixpkgs.follows = "target/nixpkgs";

  outputs =
    { self, target, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      mkFull =
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          lib = pkgs.lib;
          packages = lib.filterAttrs (_: lib.isDerivation) target.packages.${system};
          configurations = lib.filterAttrs (
            _: configuration:
            (configuration.pkgs.stdenv.hostPlatform.system or null) == system
            && configuration.config.system.build ? toplevel
          ) target.nixosConfigurations;
          toplevels = lib.mapAttrs' (
            name: configuration:
            lib.nameValuePair "system-${name}" configuration.config.system.build.toplevel
          ) configurations;
        in
        pkgs.linkFarm "ojuny-ci-server-build-full-${system}" (
          lib.mapAttrsToList (name: package: { inherit name; path = package; }) packages
          ++ lib.mapAttrsToList (name: toplevel: { inherit name; path = toplevel; }) toplevels
        );
    in
    {
      hydraJobs = builtins.listToAttrs (
        map (system: {
          name = system;
          value = { full = mkFull system; };
        }) systems
      );
    };
}
