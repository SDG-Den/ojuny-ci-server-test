{ self, inputs, ... }:

{
  flake.modules.nixos.host-imports = { config, pkgs, ... }: {
    imports = [
      self.modules.nixos.system-configuration
      self.modules.nixos.users
      self.modules.nixos.ojuny-cli
      self.modules.nixos.system-hardware
      self.modules.nixos.system-bootloader
      ../nixos/settings.nix
      ../nixos/system.nix
      ../nixos/network.nix
      ../nixos/storage.nix
      ../nixos/storage-backend.nix
      ../nixos/cache.nix
      ../nixos/hydra.nix
      ../nixos/builder.nix
      ../nixos/jobsets.nix
      ../nixos/nix-connect.nix
      ../nixos/web-gui.nix
      ../nixos/store-heal.nix
      inputs.nix-cache-discovery.nixosModules.default
      inputs.nix-connect.nixosModules.default
      inputs.nix-web-gui.nixosModules.default
      inputs.stylix.nixosModules.stylix
    ];

    stylix.base16Scheme = "${inputs.stylix.inputs.tinted-schemes}/base16/${config.ci.webGui.theme}.yaml";

    services.nix-web-gui.terminald.package =
      inputs.nix-web-gui-terminald.packages.${pkgs.stdenv.hostPlatform.system}.terminald;
  };
}
