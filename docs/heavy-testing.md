# Heavy testing

These tests need hardware, KVM or a network environment. They are not run in
the static verification pass.

1. Build the server:

```console
$ nix build .#nixosConfigurations.ci.config.system.build.toplevel
```

2. Install with `nix run .#setup` or a nix-connect target and boot it.
3. Confirm Hydra starts and the `ojuny` project exists.
4. Confirm `ojuny-ci-jobsets` creates the declarative jobset.
5. Change `ci.git.username`, rebuild, and confirm the jobset updates.
6. Run one Hydra job and confirm the build and cache.
7. Open the web GUI, save a setting, and confirm the file changes.
8. Pair the server with nix-connect and update it once.
9. Discover the cache from a second host.
10. Test local disk, GlusterFS, NFS and SMB mounts.
11. Confirm a network filesystem on `/nix` is rejected.
12. Build the Proxmox image and boot it.
13. Build `nixosConfigurations.ci-aarch64`.
14. Confirm the aarch64 builder is online before enabling aarch64 target jobs.
15. Log in as the Hydra administrator.
16. Back up and restore the Hydra database.
17. Test a remote Hydra builder host.
18. Enable the ISO, acceptance and reproducibility targets one at a time.

Record the results in the release notes and the server README.
