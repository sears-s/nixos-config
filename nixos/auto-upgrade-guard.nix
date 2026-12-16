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
    skipMarker = "${home}/.local/state/nixos-auto-upgrade/skipped";
    guard = pkgs.writeShellScript "nixos-auto-upgrade-guard" ''
      set -eu
      REPO=${lib.escapeShellArg repo}
      HOME=${lib.escapeShellArg home}
      USER=${lib.escapeShellArg specialArgs.username}
      MARKER=${lib.escapeShellArg skipMarker}

      log() {
        echo "nixos-auto-upgrade-guard: $*"
        ${lib.getExe' pkgs.systemd "logger"} -t nixos-auto-upgrade-guard -- "$*"
      }

      write_skip_marker() {
        ${pkgs.sudo}/bin/sudo -u "$USER" -H \
          ${pkgs.coreutils}/bin/mkdir -p "$(dirname "$MARKER")"
        {
          echo "$(${pkgs.coreutils}/bin/date -Iseconds)"
          echo "$1"
        } | ${pkgs.sudo}/bin/sudo -u "$USER" -H \
          ${pkgs.coreutils}/bin/tee "$MARKER" >/dev/null
        ${pkgs.sudo}/bin/sudo -u "$USER" -H \
          ${pkgs.coreutils}/bin/chmod 0644 "$MARKER"
      }

      clear_skip_marker() {
        ${pkgs.sudo}/bin/sudo -u "$USER" -H \
          ${pkgs.coreutils}/bin/rm -f "$MARKER"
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
            ${lib.getExe' pkgs.libnotify "notify-send"} \
            -u critical -t 0 "NixOS auto-upgrade skipped" "$msg" 2>/dev/null || true
        else
          ${pkgs.sudo}/bin/sudo -u "$USER" \
            XDG_RUNTIME_DIR="$runtime" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus" \
            ${lib.getExe' pkgs.libnotify "notify-send"} \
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

      # Read-only git as the checkout owner. Root hits safe.directory on a
      # user-owned repo; -c does not write the repo config.
      git_ro() {
        ${pkgs.sudo}/bin/sudo -u "$USER" -H \
          ${pkgs.git}/bin/git -c "safe.directory=$REPO" -C "$REPO" "$@"
      }

      if ! status_out="$(git_ro status --porcelain)"; then
        on_skip "could not read git status in $REPO"
      fi
      if [ -n "$status_out" ]; then
        on_skip "uncommitted, unstaged, or untracked changes in $REPO"
      fi

      if ! remote_line="$(git_ro ls-remote origin refs/heads/main)"; then
        on_skip "could not compare local checkout to origin/main on GitHub"
      fi
      REMOTE_SHA="$(printf '%s\n' "$remote_line" | ${pkgs.coreutils}/bin/awk '{print ''$1}' || true)"
      if [ -z "$REMOTE_SHA" ]; then
        on_skip "could not compare local checkout to origin/main on GitHub"
      fi

      if ! LOCAL_SHA="$(git_ro rev-parse HEAD)"; then
        on_skip "could not read HEAD in $REPO"
      fi
      LOCAL_BRANCH="$(git_ro symbolic-ref -q --short HEAD 2>/dev/null || true)"

      if [ "$LOCAL_BRANCH" != "main" ]; then
        on_skip "checkout is not on branch main (on: ''${LOCAL_BRANCH:-detached HEAD})"
      fi

      if [ "$LOCAL_SHA" = "$REMOTE_SHA" ]; then
        clear_skip_marker
        log "local nixos-config on origin/main; continuing auto-upgrade"
        exit 0
      fi

      # Download objects into the remote-tracking ref only. Does not touch
      # the worktree, index, or current branch. merge-base needs those objects.
      if ! git_ro fetch --no-tags origin "+refs/heads/main:refs/remotes/origin/main"; then
        on_skip "could not compare local checkout to origin/main on GitHub"
      fi

      if git_ro merge-base --is-ancestor "$LOCAL_SHA" "$REMOTE_SHA"; then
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