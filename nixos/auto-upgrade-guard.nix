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
    home = "/home/${specialArgs.username}";
    skipMarker = "${home}/.local/state/nixos-auto-upgrade-skipped";
    guard = pkgs.writeShellScript "nixos-auto-upgrade-guard" ''
      set -eu
      REPO=${lib.escapeShellArg repo}
      HOME=${lib.escapeShellArg home}
      USER=${lib.escapeShellArg specialArgs.username}
      MARKER=${lib.escapeShellArg skipMarker}
      SKIP=0
      REASON=""

      log() {
        echo "nixos-auto-upgrade-guard: $*"
        ${lib.getExe' pkgs.systemd "logger"} -t nixos-auto-upgrade-guard -- "$*"
      }

      write_skip_marker() {
        ${pkgs.coreutils}/bin/mkdir -p "$(dirname "$MARKER")"
        {
          echo "$( ${pkgs.coreutils}/bin/date -Iseconds)"
          echo "$1"
        } > "$MARKER"
        ${pkgs.coreutils}/bin/chown "$USER:$USER" "$MARKER"
        ${pkgs.coreutils}/bin/chmod 0644 "$MARKER"
      }

      clear_skip_marker() {
        if [ -f "$MARKER" ]; then
          ${pkgs.coreutils}/bin/rm -f "$MARKER"
        fi
      }

      notify_user() {
        local msg="$1"
        local uid runtime
        uid="$(${pkgs.coreutils}/bin/id -u "$USER")"
        runtime="/run/user/$uid"
        if [ ! -S "$runtime/bus" ]; then
          return 0
        fi
        local wayland=""
        for entry in "$runtime"/wayland-*; do
          [ -e "$entry" ] || continue
          wayland="$(basename "$entry")"
          break
        done
        if [ -n "$wayland" ]; then
          ${pkgs.sudo}/bin/sudo -u "$USER" \
            XDG_RUNTIME_DIR="$runtime" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus" \
            WAYLAND_DISPLAY="$wayland" \
            ${lib.getExe pkgs.libnotify}/bin/notify-send \
            -u critical -t 0 "NixOS auto-upgrade skipped" "$msg" 2>/dev/null || true
        else
          ${pkgs.sudo}/bin/sudo -u "$USER" \
            XDG_RUNTIME_DIR="$runtime" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus" \
            ${lib.getExe pkgs.libnotify}/bin/notify-send \
            -u critical -t 0 "NixOS auto-upgrade skipped" "$msg" 2>/dev/null || true
        fi
      }

      on_skip() {
        log "$1"
        write_skip_marker "$1"
        notify_user "$1"
        exit 1
      }

      if [ ! -d "$REPO/.git" ]; then
        on_skip "missing git checkout at $REPO"
      fi

      cd "$REPO"

      if [ -n "$(${pkgs.git}/bin/git status --porcelain)" ]; then
        on_skip "uncommitted, unstaged, or untracked changes in $REPO"
      fi

      REMOTE_SHA="$(${pkgs.git}/bin/git ls-remote origin refs/heads/main 2>/dev/null | ${pkgs.coreutils}/bin/awk '{print ''$1}' || true)"
      if [ -z "$REMOTE_SHA" ]; then
        on_skip "could not compare local checkout to origin/main on GitHub"
      fi

      LOCAL_SHA="$(${pkgs.git}/bin/git rev-parse HEAD)"
      LOCAL_BRANCH="$(${pkgs.git}/bin/git symbolic-ref -q --short HEAD 2>/dev/null || true)"

      if [ "$LOCAL_BRANCH" != "main" ]; then
        on_skip "checkout is not on branch main (on: ''${LOCAL_BRANCH:-detached HEAD})"
      fi

      if [ "$LOCAL_SHA" = "$REMOTE_SHA" ]; then
        clear_skip_marker
        log "local nixos-config on origin/main; continuing auto-upgrade"
        exit 0
      fi

      if ${pkgs.git}/bin/git merge-base --is-ancestor "$LOCAL_SHA" "$REMOTE_SHA"; then
        clear_skip_marker
        log "local checkout is behind origin/main; continuing auto-upgrade"
        exit 0
      fi

      on_skip "local checkout is not at or behind origin/main"
    '';
  in
  {
    systemd.services.nixos-upgrade.serviceConfig.ExecCondition = guard;
  }
)