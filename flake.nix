{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    disko = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    impermanence.url = "github:nix-community/impermanence";
    nixvim.url = "github:nix-community/nixvim";
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=latest";
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
    };
    winapps = {
      url = "github:winapps-org/winapps";
      inputs.nixpkgs.follows = "nixpkgs";
    };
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
      inherit (inputs.nixpkgs) lib;

      forAllSystems = lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
      ];

      mkHost =
        { hostName, ... }@settings:
        let
          specialArgs = lib.recursiveUpdate {
            inherit hostName inputs;

            disk.rootDevice =
              if settings.disk.encrypt then
                "/dev/mapper/luks"
              else if builtins.match ".*[0-9]$" settings.disk.device != null then
                "${settings.disk.device}p3"
              else
                "${settings.disk.device}3";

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
          } settings;
        in
        lib.nixosSystem {
          inherit specialArgs;
          inherit (specialArgs) system;

          modules =
            let
              ifExists = path: lib.optional (builtins.pathExists path) path;
            in
            lib.filesystem.listFilesRecursive ./nixos
            ++ ifExists ./hosts/${hostName}-nixos.nix
            ++ [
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
    in
    {
      checks = forAllSystems (system: {
        pre-commit-check = inputs.git-hooks.lib.${system}.run {
          src = ./.;
          hooks = {
            detect-private-keys.enable = true;
            ripsecrets.enable = true;
            trufflehog.enable = true;
            check-added-large-files.enable = true;
            check-case-conflicts.enable = true;
            check-executables-have-shebangs.enable = true;
            check-shebang-scripts-are-executable.enable = true;
            mixed-line-endings.enable = true;
            trim-trailing-whitespace.enable = true;
            nixfmt.enable = true;
            statix.enable = true;
            deadnix = {
              enable = true;
              settings.noLambdaPatternNames = true;
            };
            prettier = {
              enable = true;
              excludes = [ "flake.lock" ];
            };
            markdownlint.enable = true;
            check-yaml.enable = true;
            yamllint = {
              enable = true;
              settings.configData = "{extends: relaxed}";
            };
            shfmt = {
              enable = true;
              args = [
                "-i"
                "2"
              ];
            };
            shellcheck.enable = true;
            actionlint.enable = true;
            typos = {
              enable = true;
              settings.ignored-words = [ "noice" ];
            };
          };
        };
      });

      devShells = forAllSystems (system: {
        default = inputs.nixpkgs.legacyPackages.${system}.mkShell {
          inherit (self.checks.${system}.pre-commit-check) shellHook;
          buildInputs = self.checks.${system}.pre-commit-check.enabledPackages;
        };
      });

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
      };
    };
}