{ ... }:

{
  users.users.anastasia = {
    isNormalUser = true;
    description = "Anastasia";
    extraGroups = [ "wheel" "networkmanager" ];
  };
}
