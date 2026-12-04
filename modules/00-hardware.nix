# Placeholder hardware module for template evaluation. The setup app and the
# installer overwrite this file with the target hardware and bootloader.
{ self, ... }:

{
  flake.modules.nixos.system-hardware =
    { ... }:
    {
      fileSystems."/" = {
        device = "/dev/disk/by-label/nixos";
        fsType = "ext4";
      };

      fileSystems."/boot" = {
        device = "/dev/disk/by-label/boot";
        fsType = "vfat";
      };

      swapDevices = [ ];
    };

  flake.modules.nixos.system-bootloader =
    { ... }:
    {
      boot.loader.systemd-boot.enable = true;
      boot.loader.efi.canTouchEfiVariables = true;
    };
}
