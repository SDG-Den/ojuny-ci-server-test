{
  lib,
  ...
}:

{
  options.ci.aarch64.enable = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Enable aarch64 jobs by running the aarch64 builder VM on the x86_64 host.
      While this is off the local builder advertises only x86_64-linux, so
      aarch64 jobs have no eligible machine. The VM closure itself is aarch64
      and is built through QEMU user emulation, so leave this off for the first
      generation on a host that has not run binfmt yet: that generation only
      registers the emulator, and the next one, with this option on, can build
      the VM closure.
    '';
  };
}
