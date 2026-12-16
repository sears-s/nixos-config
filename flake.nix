{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    disko = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    impermanence.url = "github:nix-community/impermanence";
    nixvim.url = "github:nix-community/nixvim/nixos-26.05";
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=latest";
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.0.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    winapps = {
      url = "github:winapps-org/winapps";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Plankton (Raspberry Pi router) uses NixOS 26.11 independently of sandy's 26.05 inputs.
    nixpkgs-plankton.url = "github:nixos/nixpkgs/nixos-26.11";
    home-manager-plankton = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs-plankton";
    };
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware/master";
      inputs.nixpkgs.follows = "nixpkgs-plankton";
    };
  };

  # nix.conf
  nixConfig = {
    # Add more binary caches
    extra-substituters = [
      "https://lanzaboote.cachix.org"
      "https://nix-community.cachix.org"
      "https://winapps.cachix.org"
    ];
    extra-trusted-public-keys = [
      "lanzaboote.cachix.org-1:Nt9//zGmqkg1k5iu+B3bkj3OmHKjSw9pvf3faffLLNk="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "winapps.cachix.org-1:HI82jWrXZsQRar/PChgIx1unmuEsiQMQq+zt05CD36g="
    ];
  };

  outputs =
    { self, ... }@inputs:
    let
      # Saving this if custom lib needed
      # lib = nixpkgs.lib.extend (final: prev: { custom = import ./lib.nix prev; });
      inherit (inputs.nixpkgs) lib;

      # Function to run on all systems
      forAllSystems = lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
      ];

      # Function to make a host for nixosConfigurations
      mkHost =
        { hostName, ... }@settings:
        let
          # Recursively merge default settings with host-specific settings (take precedence)
          specialArgs = lib.recursiveUpdate {
            # Include hostname and inputs
            inherit hostName inputs;

            # Set root device based on disk encryption and NVME has different naming
            disk.rootDevice =
              if settings.disk.encrypt then
                "/dev/mapper/luks"
              else if builtins.match ".*[0-9]$" settings.disk.device != null then
                "${settings.disk.device}p3"
              else
                "${settings.disk.device}3";

            # Default settings
            disk = {
              device = "/dev/vda";
              encrypt = false;
              swapSize = "4G";
              tmpfsSize = "2G";
            };
            editor = "nvim";
            extra = true;
            fontMono = "ComicShannsMono";
            graphical = false;
            hypervisor = false;
            laptop = false;
            persistDir = "/persist";
            vm = false;
            vnc = {
              enable = false;
              clientIp = "127.0.0.1";
              resolution = "1920x1080";
            };
            secureBoot = false;
            security = false;
            sshPrivateKeyName = "id_sears";
            sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII7hoEjOMGwikB/6otPk2CDrBenABNgIjlWXQDqhmn9E Sears Schulz";
            stateVersion = "24.11";
            system = "x86_64-linux";
            username = "sears";
            impermanent = true;
            router = false;
          } settings;
        in
        lib.nixosSystem {
          # Include specialArgs and system
          inherit specialArgs;
          inherit (specialArgs) system;

          # Import the NixOS modules
          modules =
            let
              ifExists = path: lib.optional (builtins.pathExists path) path;
            in
            lib.filesystem.listFilesRecursive ./nixos
            ++ ifExists ./hosts/${hostName}-nixos.nix
            ++

              # Import the Home Manager modules
              [
                inputs.home-manager.nixosModules.home-manager
                {
                  home-manager = {
                    extraSpecialArgs = specialArgs;
                    useGlobalPkgs = true;
                    useUserPackages = true;
                    users.${specialArgs.username} = {
                      imports = lib.filesystem.listFilesRecursive ./home ++ ifExists ./hosts/${hostName}-home.nix;
                    };
                  };
                }
              ];
        };

      # Raspberry Pi router host on NixOS 26.11 (does not use sandy's nixpkgs / home-manager inputs).
      mkPlanktonHost =
        { hostName, ... }@settings:
        let
          planktonLib = inputs.nixpkgs-plankton.lib;
          specialArgs = planktonLib.recursiveUpdate {
            inherit hostName;
            inputs = inputs;
            editor = "nvim";
            extra = false;
            graphical = false;
            hypervisor = false;
            impermanent = false;
            laptop = false;
            persistDir = "/persist";
            router = true;
            secureBoot = false;
            security = false;
            sshPrivateKeyName = "id_sears";
            sshPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII7hoEjOMGwikB/6otPk2CDrBenABNgIjlWXQDqhmn9E Sears Schulz";
            stateVersion = "26.11";
            system = "aarch64-linux";
            username = "sears";
            vm = false;
            vnc = {
              enable = false;
              clientIp = "127.0.0.1";
              resolution = "1920x1080";
            };
            disk = {
              device = "/dev/mmcblk0";
              encrypt = false;
              swapSize = "0";
              tmpfsSize = "0";
            };
          } settings;
          ifExists = path: planktonLib.optional (builtins.pathExists path) path;
          planktonNixosModules =
            planktonLib.filter (
              path:
              let
                name = builtins.baseNameOf path;
              in
              name != "disk.nix" && name != "persist.nix"
            ) (lib.filesystem.listFilesRecursive ./nixos);
        in
        planktonLib.nixosSystem {
          inherit specialArgs;
          inherit (specialArgs) system;
          modules =
            planktonNixosModules
            ++ ifExists ./hosts/${hostName}-nixos.nix
            ++ lib.optionals (settings.sdImage or false) [
              "${inputs.nixpkgs-plankton}/nixos/modules/installer/sd-card/sd-image-aarch64.nix"
              {
                boot.supportedFilesystems.zfs = planktonLib.mkForce false;
              }
            ]
            ++ [
              inputs.home-manager-plankton.nixosModules.home-manager
              {
                home-manager = {
                  extraSpecialArgs = specialArgs;
                  useGlobalPkgs = true;
                  useUserPackages = true;
                  backupFileExtension = "bak";
                  users.${specialArgs.username} = {
                    imports =
                      lib.filesystem.listFilesRecursive ./home
                      ++ ifExists ./hosts/${hostName}-home.nix;
                  };
                };
              }
              {
                boot.loader.grub.enable = planktonLib.mkForce false;
                boot.loader.systemd-boot.enable = planktonLib.mkForce false;
                boot.loader.generic-extlinux-compatible.enable = planktonLib.mkForce true;
              }
            ]
            ++ planktonLib.optionals (!(settings.sdImage or false)) [
              {
                fileSystems."/" = {
                  device = "/dev/mmcblk0p2";
                  fsType = "ext4";
                };
                fileSystems."/boot/firmware" = {
                  device = "/dev/mmcblk0p1";
                  fsType = "vfat";
                };
              }
            ];
        };
    in
    {
      # Pre-commit hooks
      checks = forAllSystems (system: {
        pre-commit-check = inputs.git-hooks.lib.${system}.run {
          src = ./.;
          hooks = {
            # Check for secrets
            detect-private-keys.enable = true;
            ripsecrets.enable = true;
            trufflehog.enable = true;

            # Misc
            check-added-large-files.enable = true;
            check-case-conflicts.enable = true;
            check-executables-have-shebangs.enable = true;
            check-shebang-scripts-are-executable.enable = true;
            mixed-line-endings.enable = true;
            trim-trailing-whitespace.enable = true;

            # Format and lint Nix files
            nixfmt.enable = true;
            statix.enable = true;

            # Scan Nix files for dead code
            deadnix = {
              enable = true;
              # Allow the same variables at top of each file
              settings.noLambdaPatternNames = true;
            };

            # Format Markdown and YAML files
            prettier = {
              enable = true;
              excludes = [ "flake.lock" ];
            };

            # Lint Markdown files
            markdownlint.enable = true;

            # Lint YAML files
            check-yaml.enable = true;
            yamllint = {
              enable = true;
              settings.configData = "{extends: relaxed}";
            };

            # Format and lint shell scripts
            shfmt = {
              enable = true;
              # Spaces instead of tabs
              args = [
                "-i"
                "2"
              ];
            };
            shellcheck.enable = true;

            # Lint GitHub actions
            actionlint.enable = true;

            # Check for typos
            typos = {
              enable = true;
              settings.ignored-words = [ "noice" ];
            };
          };
        };
      });

      # devShell to run pre-commit checks
      devShells = forAllSystems (system: {
        default = inputs.nixpkgs.legacyPackages.${system}.mkShell {
          inherit (self.checks.${system}.pre-commit-check) shellHook;
          buildInputs = self.checks.${system}.pre-commit-check.enabledPackages;
        };
      });

      # Create the NixOS hosts
      nixosConfigurations = {
        karen = mkHost {
          hostName = "karen";
          disk = {
            device = "/dev/vda";
            swapSize = "8G";
            tmpfsSize = "2G";
          };
          graphical = true;
          vm = true;
          vnc = {
            enable = true;
            clientIp = "10.69.10.10";
            resolution = "1550x1250";
          };
          security = true;
        };
        sandy = mkHost {
          hostName = "sandy";
          disk = {
            device = "/dev/nvme0n1";
            encrypt = true;
            swapSize = "8G";
            tmpfsSize = "4G";
          };
          graphical = true;
          hypervisor = true;
          laptop = true;
          secureBoot = true;
          security = true;
        };
        test = mkHost {
          hostName = "test";
          disk = {
            device = "/dev/vda";
            swapSize = "8G";
            tmpfsSize = "2G";
          };
          graphical = true;
          vm = true;
          vnc = {
            enable = true;
            clientIp = "192.168.122.1";
            resolution = "1920x1080";
          };
        };
        plankton = mkPlanktonHost {
          hostName = "plankton";
        };
        plankton-sd-image = mkPlanktonHost {
          hostName = "plankton";
          sdImage = true;
        };
      };
    };
}
