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
          administrator = {
            isNormalUser = true;
            uid = 1000;
            description = "administrator";
            extraGroups = [ "wheel" ];
            hashedPassword = "$y$j9T$y3DSY0HaEwt7uP/dXK3LA0$3dhbUzEvP3I4U3EL.fu.QQSEhRpcOWRSG04u5c1ydL5";
            openssh.authorizedKeys.keys = [ ];
          };
        };

        ojuny.primaryUser = "administrator";
      };
    };
}
