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
      # v1.0.0 sets boot.bootspec.enable, which nixos-unstable rejects
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    winapps = {
      url = "github:winapps-org/winapps";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Sandy only; stable hosts keep the release-26.05 home-manager and nixvim
    home-manager-unstable = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # Nixvim's own nixpkgs rev. Floating nixos-unstable makes it warn and rebuild plugins.
    nixvim-unstable = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.url = "github:NixOS/nixpkgs/7687e73ff4391c39d61e37f5628756e47bfb0cdf";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # Own nixpkgs pin so nixos-26.05 is not followed and the numtide cache still hits
    llm-agents.url = "github:numtide/llm-agents.nix";
  };

  # nix.conf
  nixConfig = {
    # Add more binary caches
    extra-substituters = [
      "https://lanzaboote.cachix.org"
      "https://nix-community.cachix.org"
      "https://winapps.cachix.org"
      "https://cache.numtide.com"
    ];
    extra-trusted-public-keys = [
      "lanzaboote.cachix.org-1:Nt9//zGmqkg1k5iu+B3bkj3OmHKjSw9pvf3faffLLNk="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "winapps.cachix.org-1:HI82jWrXZsQRar/PChgIx1unmuEsiQMQq+zt05CD36g="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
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
          # Sandy uses nixos-unstable; other hosts stay on inputs.nixpkgs
          unstable = settings.unstable or false;
          nixpkgs = if unstable then inputs.nixpkgs-unstable else inputs.nixpkgs;
          home-manager = if unstable then inputs.home-manager-unstable else inputs.home-manager;
          nixvim = if unstable then inputs.nixvim-unstable else inputs.nixvim;

          # Recursively merge default settings with host-specific settings (take precedence)
          specialArgs = lib.recursiveUpdate {
            # Include hostname and inputs
            inherit hostName;
            inputs = inputs // {
              inherit nixvim;
            };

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
            # nixos-unstable nixpkgs, home-manager, and nixvim
            unstable = false;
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
          } settings;
        in
        nixpkgs.lib.nixosSystem {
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
                home-manager.nixosModules.home-manager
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
              # sops MAC breaks if prettier reflows the encrypted file
              excludes = [
                "flake.lock"
                "secrets/.*"
              ];
            };

            # Lint Markdown files
            # MD013 is off because AGENTS.md on main is already past 80 columns
            markdownlint = {
              enable = true;
              settings.configuration.MD013 = false;
            };

            # Lint YAML files
            check-yaml.enable = true;
            yamllint = {
              enable = true;
              settings.configData = ''
                extends: relaxed
                ignore: |
                  secrets/
                  .github/workflows/ci.yml
              '';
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
              # Age recipients and ciphertext are not prose
              settings.exclude = [
                ".sops.yaml"
                "secrets/*"
              ];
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
          unstable = true;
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
        # Headless VM of test for CI. nixpkgs already exposes system.build.vm;
        # this only turns off the display so serial logs are on stdio.
        # The installed test host is unchanged.
        test-vm = self.nixosConfigurations.test.extendModules {
          modules = [
            {
              virtualisation.vmVariant.virtualisation = {
                graphics = false;
                memorySize = 2048;
                diskSize = 4096;
              };
            }
          ];
        };
      };
    };
}
