{ ... }:

{
  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;
  services.displayManager.defaultSession = "gnome";

  # Enable touchpad support (enabled by default in most desktop managers).
  services.libinput.enable = true;
}
