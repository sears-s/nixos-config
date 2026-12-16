{ specialArgs, ... }:
{
  home.packages = [ ];

  programs = {
    fish.enable = true;
    home-manager.enable = true;
  };

  home.stateVersion = specialArgs.stateVersion;
}