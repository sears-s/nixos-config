{
  config,
  lib,
  specialArgs,
  ...
}:
{
  imports = [ specialArgs.inputs."disko-plankton".nixosModules.disko ];

  disko.devices = {
    disk.usb = {
      inherit (specialArgs.disk) device;
      type = "disk";
      content = {
        type = "gpt";
        partitions = {
          firmware = {
            name = "NIXOS_BOOT";
            size = "512M";
            type = "0700";
            content = {
              type = "filesystem";
              format = "vfat";
              extraArgs = [
                "-n"
                "NIXOS_BOOT"
              ];
              mountpoint = "/boot/firmware";
              mountOptions = [
                "defaults"
              ];
            };
          };
          root = {
            name = "NIXOS_ROOT";
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              extraArgs = [
                "-L"
                "NIXOS_ROOT"
              ];
              mountpoint = "/";
              mountOptions = [
                "noatime"
              ];
            };
          };
        };
      };
    };
  };

  fileSystems."/boot/firmware".neededForBoot = true;
}