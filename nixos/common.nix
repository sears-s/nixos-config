{
  config,
  lib,
  pkgs,
  specialArgs,
  ...
}:
{
  # Use the systemd-boot EFI boot loader
  boot.loader = {
    systemd-boot.enable = true;
    efi.canTouchEfiVariables = true;
  };

  # Enable redistributable firmware
  hardware.enableRedistributableFirmware = true;

  # Networking configuration
  networking = {
    # Set hostname
    inherit (specialArgs) hostName;

    # Enable firewall
    firewall.enable = true;

    # DHCP by default
    # Conflicts with networkmanager module
    useDHCP = lib.mkDefault true;
  };

  # Nix specific
  nix = {
    # Weekly garbage collection
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };

    # Should be enabled by settings.experimental-features
    extraOptions = "experimental-features = nix-command flakes";

    # Weekly store optimization
    optimise = {
      automatic = true;
      dates = [ "weekly" ];
    };

    settings = {
      # Enable Flakes
      experimental-features = [
        "nix-command"
        "flakes"
      ];

      # Set trusted user
      trusted-users = [ specialArgs.username ];
    };
  };

  nixpkgs = {
    # Allow unfree packages
    config.allowUnfree = true;

    # Set arch like hardware configuration
    hostPlatform = specialArgs.system;
  };

  # Fish shell needs to be enabled in NixOS and Home Manager
  programs.fish.enable = true;

  services = {
    # Encrypted DNS
    dnscrypt-proxy = {
      enable = false;
      settings = {
        ignore_system_dns = false; # hopefully fixes captive portals
        require_dnssec = true;
      };
      # Defaults: https://github.com/DNSCrypt/dnscrypt-proxy/blob/master/dnscrypt-proxy/example-dnscrypt-proxy.toml
    };

    # Firmware updater
    fwupd.enable = true;

    # SSH server
    openssh = {
      enable = true;
      settings = {
        AllowUsers = [ "${specialArgs.username}" ];
        PasswordAuthentication = false;
        PermitRootLogin = "no";
      };
    };
  };

  system = {
    # System version to base persistent data off of - do not change
    inherit (specialArgs) stateVersion;

    # Update weekly from GitHub Flake
    autoUpgrade = {
      enable = true;
      allowReboot = true;
      rebootWindow = {
        lower = "02:00";
        upper = "04:00";
      };
      dates = "weekly";
      flake = "github:sears-s/nixos-config";
    };
  };

  # Skip when ~/proj/nixos-config is dirty or any local branch has unpushed commits
  # Exit 1 skips the unit and does not mark it failed
  systemd.services.nixos-upgrade.serviceConfig.ExecCondition =
    let
      user = specialArgs.username;
      repo = "/home/${user}/proj/nixos-config";
      git = lib.getExe pkgs.git;
      runuser = lib.getExe' pkgs.util-linux "runuser";
      notifySend = lib.getExe' pkgs.libnotify "notify-send";
    in
    pkgs.writeShellScript "nixos-auto-upgrade-guard" ''
      set -euo pipefail
      user=${lib.escapeShellArg user}
      repo=${lib.escapeShellArg repo}
      marker=/run/nixos-auto-upgrade-skipped

      git_ro() {
        ${runuser} -u "$user" -- ${git} -c "safe.directory=$repo" -C "$repo" "$@"
      }

      notify() {
        uid=$(id -u "$user")
        runtime="/run/user/''${uid}"
        if [ ! -S "''${runtime}/bus" ]; then
          return 0
        fi
        # Newest wayland-* socket under the user runtime dir
        wayland_display=
        wayland_mtime=0
        for sock in "''${runtime}"/wayland-*; do
          if [ -S "$sock" ]; then
            mtime=$(stat -c %Y "$sock")
            if [ "$mtime" -ge "$wayland_mtime" ]; then
              wayland_mtime=$mtime
              wayland_display=$(basename "$sock")
            fi
          fi
        done
        if [ -z "$wayland_display" ]; then
          return 0
        fi
        ${runuser} -u "$user" -- env \
          XDG_RUNTIME_DIR="$runtime" \
          DBUS_SESSION_BUS_ADDRESS="unix:path=''${runtime}/bus" \
          WAYLAND_DISPLAY="$wayland_display" \
          ${notifySend} "NixOS auto-upgrade skipped" "$1" || true
      }

      on_skip() {
        printf '%s\n' "$1" >"$marker" || true
        printf 'nixos-auto-upgrade skipped: %s\n' "$1"
        notify "$1"
        exit 1
      }

      # /run is not an impermanence bind mount, so rm works on the next run
      rm -f "$marker"

      if [ ! -e "$repo/.git" ]; then
        exit 0
      fi

      dirty=$(git_ro status --porcelain) || on_skip "could not read git status"
      if [ -n "$dirty" ]; then
        on_skip "uncommitted changes"
      fi

      # Download every origin branch so unpushed commits are visible; not a shallow fetch
      git_ro fetch --no-tags --prune origin '+refs/heads/*:refs/remotes/origin/*' || on_skip "could not fetch origin"

      unpushed=$(git_ro rev-list --branches --not --remotes --count) || on_skip "could not list unpushed commits"
      if [ "$unpushed" != 0 ]; then
        on_skip "unpushed commits"
      fi
    '';

  # Set the timezone
  # Conflicts with auto timezone
  time.timeZone = lib.mkDefault "US/Central";

  # Users configuration
  users = {
    # Disable creation of new users/groups
    mutableUsers = false;

    users = {
      # Disable root account
      root.hashedPassword = "!";

      # Create user
      ${specialArgs.username} = {
        description = "Sears Schulz";
        extraGroups = [
          "wheel"
        ]
        ++ lib.optional config.networking.networkmanager.enable "networkmanager"
        ++ lib.optionals config.virtualisation.libvirtd.enable [
          "libvirtd"
          # Required by winapps
          "libvirt"
          "kvm"
        ];
        hashedPasswordFile = "${specialArgs.persistDir}/hashedPassword";
        isNormalUser = true;
        openssh.authorizedKeys.keys = [ specialArgs.sshPublicKey ];
        shell = pkgs.fish;
      };
    };
  };

  # Enable Podman
  virtualisation = {
    containers.enable = true;
    podman = {
      enable = true;
      dockerCompat = true; # enables docker alias
      defaultNetwork.settings.dns_enabled = true; # required for podman-compose

      # Weekly prune
      autoPrune = {
        enable = true;
        dates = "weekly";
        flags = [
          "--all"
          "--volumes"
        ];
      };
    };
  };
}
