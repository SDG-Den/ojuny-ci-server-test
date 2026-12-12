{
  description = "ojuny-ci-server checks CI target";

  inputs.target.url = "path:../..";
  inputs.nixpkgs.follows = "target/nixpkgs";

  outputs =
    { self, target, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      hostFor = system: if system == "aarch64-linux" then "ci-aarch64" else "ci";

      mkFull =
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          lib = pkgs.lib;
          configuration = target.nixosConfigurations.${hostFor system}.config;
          lightChecks =
            if system == "x86_64-linux" then
              import ../../tests/light-nix/checks.nix {
                inherit pkgs configuration nixpkgs;
                self = target;
                inputs = target.inputs;
                root = ../..;
              }
            else
              { };
          checks = target.checks.${system} // lightChecks;
        in
        pkgs.linkFarm "ojuny-ci-server-checks-full-${system}" (
          lib.mapAttrsToList (name: check: { inherit name; path = check; }) checks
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
