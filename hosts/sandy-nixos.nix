{
  config,
  lib,
  pkgs,
  specialArgs,
  ...
}:
{
  # Kernel modules and update microcode from hardware scan
  boot = {
    initrd.availableKernelModules = [
      "xhci_pci"
      "nvme"
      "usb_storage"
      "usbhid"
      "sd_mod"
      "i915" # ensure external monitor used in boot process
    ];
    kernelModules = [ "kvm-intel" ];
  };
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

  # Intel UHD Graphics 620 (Kaby Lake R): VA-API via intel-media-driver (iHD)
  hardware.graphics.extraPackages = with pkgs; [ intel-media-driver ];
  environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";

  # Tailscale client
  services.tailscale.enable = true;
}
