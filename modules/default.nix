{ self, inputs, ... }:

{
  flake.modules.nixos.host-imports = { config, pkgs, ... }: {
    nixpkgs.overlays = [
      (
        final: prev: {
          amf-headers = prev.amf-headers.overrideAttrs (
            old:
            if old.version == "1.5.3" then
              {
                src = prev.fetchFromGitHub {
                  owner = "GPUOpen-LibrariesAndSDKs";
                  repo = "AMF";
                  tag = "v${old.version}";
                  hash = "sha256-A2zO8XE8ndMzjSlbM1QWOvrhFOzfO6x9JTjMVtW2h/g=";
                  sparseCheckout = [ "amf/public/include" ];
                };
              }
            else
              { }
          );
        }
      )
    ];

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
      ../nixos/hydra-queue.nix
      ../nixos/builder.nix
      ../nixos/jobsets.nix
      ../nixos/nix-connect.nix
      ../nixos/web-gui.nix
      ../nixos/store-heal.nix
      ../nixos/maintenance.nix
      inputs.nix-cache-discovery.nixosModules.default
      inputs.nix-connect.nixosModules.default
      inputs.nix-web-gui.nixosModules.default
      inputs.stylix.nixosModules.stylix
    ];

    stylix.base16Scheme = "${inputs.stylix.inputs.tinted-schemes}/base16/${config.ci.webGui.theme}.yaml";
  };
}
