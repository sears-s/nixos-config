{
  config,
  lib,
  pkgs,
  specialArgs,
  ...
}:
lib.mkIf (specialArgs.laptop && config.system.autoUpgrade.enable) (
  let
    repo = "/home/${specialArgs.username}/proj/nixos-config";
    guard = pkgs.writeShellScript "nixos-auto-upgrade-guard" ''
      set -eu
      REPO=${lib.escapeShellArg repo}
      USER=${lib.escapeShellArg specialArgs.username}
      SKIP=0
      REASON=""

      log() {
        echo "nixos-auto-upgrade-guard: $*"
        ${lib.getExe' pkgs.systemd "logger"} -t nixos-auto-upgrade-guard -- "$*"
      }

      notify() {
        ${pkgs.sudo}/bin/sudo -u "$USER" \
          ${lib.getExe pkgs.libnotify}/bin/notify-send \
          -u critical -t 0 "NixOS auto-upgrade skipped" "$1" 2>/dev/null || true
      }

      skip() {
        SKIP=1
        REASON="$1"
      }

      if [ ! -d "$REPO/.git" ]; then
        skip "missing git checkout at $REPO"
      fi

      if [ "$SKIP" = 0 ]; then
        cd "$REPO"
        if [ -n "$(${pkgs.git}/bin/git status --porcelain)" ]; then
          skip "uncommitted, unstaged, or untracked changes in $REPO"
        fi
      fi

      if [ "$SKIP" = 0 ]; then
        cd "$REPO"
        REMOTE_SHA="$(${pkgs.git}/bin/git ls-remote origin refs/heads/main 2>/dev/null | ${pkgs.coreutils}/bin/awk '{print ''$1}' || true)"
        if [ -z "$REMOTE_SHA" ]; then
          skip "could not compare local checkout to origin/main on GitHub"
        else
          LOCAL_SHA="$(${pkgs.git}/bin/git rev-parse HEAD)"
          if [ "$LOCAL_SHA" != "$REMOTE_SHA" ]; then
            AHEAD="$(${pkgs.git}/bin/git rev-list --count "''${REMOTE_SHA}..''${LOCAL_SHA}" 2>/dev/null || echo "1")"
            if [ "$AHEAD" != "0" ]; then
              skip "local commits not on origin/main in $REPO"
            fi
          fi
        fi
      fi

      if [ "$SKIP" = 1 ]; then
        log "$REASON"
        notify "$REASON"
        exit 1
      fi

      log "local nixos-config checkout clean; continuing auto-upgrade"
    '';
  in
  {
    systemd.services.nixos-upgrade.preStart = lib.mkBefore ''
      ${guard}
    '';
  }
)
