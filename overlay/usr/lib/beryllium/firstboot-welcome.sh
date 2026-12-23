#!/usr/bin/env bash
set -euo pipefail

# One-time friendly welcome notification on first graphical login in Phosh.

STAMP="${XDG_CONFIG_HOME:-${HOME}/.config}/beryllium-welcome-done"
if [[ -f "${STAMP}" ]]; then
  exit 0
fi

mkdir -p "$(dirname "${STAMP}")"
sleep 4

if command -v notify-send >/dev/null 2>&1; then
  notify-send -u normal -a "Poco F1 Arch Linux" \
    "Welcome to Arch Linux ARM on Poco F1" \
    "Default PIN is 123456 — open Console and run 'passwd' to change it. Run 'beryllium-doctor' anytime to check hardware health. Normal Power boots Android; Vol-Up+Power boots Linux." || true
fi

touch "${STAMP}"
