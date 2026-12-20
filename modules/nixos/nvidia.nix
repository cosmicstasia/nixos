# NVIDIA hybrid graphics (Intel iGPU + NVIDIA dGPU) with PRIME offload.
# The NVIDIA GPU renders on demand (`nvidia-offload <cmd>` / `__NV_PRIME_RENDER_OFFLOAD=1`)
# while the desktop runs on the Intel iGPU.
{ config, lib, pkgs, ... }:
{
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement.enable = true;
    powerManagement.finegrained = true;
    open = true;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable;

    prime = {
      offload = {
        enable = true;
        enableOffloadCmd = true;
      };
      intelBusId = "PCI:0:2:0";
      nvidiaBusId = "PCI:1:0:0";
    };
  };
}
