{
  config,
  lib,
  specialArgs,
  ...
}:
let
  diskDevice = specialArgs.disk.device;
in
{
  imports = [ specialArgs.inputs."disko-plankton".nixosModules.disko ];

  assertions = [
    {
      assertion = lib.hasPrefix "/dev/disk/by-id/" diskDevice;
      message = ''
        plankton requires disk.device to be a stable USB sysfs path, e.g.
        /dev/disk/by-id/usb-Samsung_Flash_Drive-0:0. Set it in the plankton host
        stanza in flake.nix (mkPlanktonHost) before running disko. Do not use /dev/sda.
      '';
    }
    {
      assertion = !lib.hasInfix "REPLACE" diskDevice;
      message = ''
        Replace the plankton disk.device placeholder with your USB SSD by-id path
        (ls -l /dev/disk/by-id/usb-*).
      '';
    }
  ];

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