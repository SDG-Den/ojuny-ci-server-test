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
            openssh.authorizedKeys.keys = [ "# replace with your SSH public key" ];
            shell = pkgs.bash;
          };
        };

        ojuny.primaryUser = "user";
      };
    };
}
