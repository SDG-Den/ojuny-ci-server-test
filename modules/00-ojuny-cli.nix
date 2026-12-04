{ inputs, ... }:

{
  flake.modules.nixos.ojuny-cli =
    { pkgs, ... }:
    {
      environment.systemPackages = [
        inputs.ojuny-cli.packages.${pkgs.stdenv.hostPlatform.system}.ojuny-cli
      ];
    };
}
