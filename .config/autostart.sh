#!/usr/bin/env bash
set -euo pipefail

# Simple, explicit autostart for AwesomeWM.
# Notes:
# - This runs once per Awesome start (rc.lua), not per terminal.
# - We gate each program with pgrep so it works for daemons (picom/fcitx5/etc).

run() {
  # Run a command in background, fully detached.
  "$@" >/dev/null 2>&1 &
}

run_once() {
  # Usage: run_once <pgrep-pattern> -- <command...>
  local pat="$1"
  shift
  if [[ "${1:-}" == "--" ]]; then
    shift
  fi

  # Avoid the pgrep-matches-itself issue by not using -f with the literal pattern present.
  # We use -x when possible; fall back to -f with the [p]attern trick.
  if pgrep -u "${USER}" -x "${pat}" >/dev/null 2>&1; then
    return 0
  fi
  if pgrep -u "${USER}" -f "[${pat:0:1}]${pat:1}" >/dev/null 2>&1; then
    return 0
  fi

  run "$@"
}

if pgrep -u "${USER}" -x "niri" >/dev/null 2>&1; then
  SESSION="niri"
elif pgrep -u "${USER}" -x "awesome" >/dev/null 2>&1; then
  SESSION="awesome"
else
  SESSION="unknown"
fi

if [ "$SESSION" = "awesome" ]; then
  # Import env vars into systemd user session
  systemctl --user import-environment \
    XDG_SESSION_DESKTOP \
    XDG_CURRENT_DESKTOP \
    XDG_MENU_PREFIX \
    KDE_FULL_SESSION \
    KDE_SESSION_VERSION \
    QT_QPA_PLATFORM \
    QT_QPA_PLATFORMTHEME \
    QT_QPA_PLATFORMTHEME_QT6 \
    QT_IM_MODULE \
    QT_IM_MODULES \
    ELECTRON_OZONE_PLATFORM_HINT

  # Restart portals so they pick up the new environment
  systemctl --user restart plasma-xdg-desktop-portal-kde.service
  systemctl --user restart xdg-desktop-portal.service

  run waw

  # run_once picom -- picom -b
  # run_once albert -- albert
fi

# Daemons / services
run_once kded6 -- kded6
run_once kwalletd6 -- kwalletd6
run_once fcitx5 -- fcitx5 -d --replace
run_once insync -- insync start
# run_once betterbird -- betterbird

# Chrome: process name is usually 'chrome', but start command is google-chrome-stable
# Gate on 'chrome' to avoid spawning multiple.
run_once chrome -- google-chrome-stable --password-store=kwallet --no-startup-window
#run_once chrome -- google-chrome-stable --password-store=gnome --no-startup-window
