# Minimal overrides
#
# Copy the settings you need into a module imported by modules/default.nix.
# The account page in modules/00-user.nix owns the SSH keys and password hash.
{ ... }:

{
  ci.git.username = "your-name";
  ci.hostName = "ojuny-ci";
}
