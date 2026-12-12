{
  lib,
  ...
}:

{
  options.ci.aarch64Builder.enable = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Run the aarch64 Hydra builder VM on the x86_64 host. The VM closure is
      aarch64, so it is built through QEMU user emulation. Leave this off for
      the first generation on a host that has not run binfmt yet: that
      generation only registers the emulator, and the next one, with this
      option on, can build the VM closure.
    '';
  };
}
