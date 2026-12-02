/* @menu
   displayname = "Users";
   icon = "avatar-default-symbolic";
   order = 10;
   description = "User Accounts";
   category = "01-Users";
*/

{ ... }:

{
  flake.modules.nixos.users =
    { pkgs, ... }:
    {
      config = {
        /* @option widget = "users"; label = "Accounts"; */
        users.users = {
          user = {
            isNormalUser = true;
            uid = 1000;
            description = "Primary account";
            extraGroups = [ "wheel" ];
            hashedPassword = "!";
            openssh.authorizedKeys.keys = [
              "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA4aHtgEXDU+Hoy3jBzEx42C1stuRo2Rv2jLX4Vc6M9Z ojuny-test-temporary"
            ];
            shell = pkgs.bash;
          };
        };

        ojuny.primaryUser = "user";
      };
    };
}
