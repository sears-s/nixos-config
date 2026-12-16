{
  config,
  lib,
  osConfig,
  pkgs,
  specialArgs,
  ...
}:
lib.mkIf (specialArgs.graphical && specialArgs.laptop) {
  home.packages = with specialArgs.inputs.llm-agents.packages.${specialArgs.system}; [
    grok-bot
    grok
  ];
}