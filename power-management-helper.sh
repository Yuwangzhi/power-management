#!/bin/zsh
set -eu
PATH="/usr/bin:/bin:/usr/sbin:/sbin"

if [[ "$(/usr/bin/id -u)" -ne 0 ]]; then
  print -u2 "power-management-helper.sh must run as root."
  exit 1
fi

if [[ "$#" -ne 1 ]]; then
  print -u2 "Usage: power-management-helper.sh <enable|disable|check|uninstall-helper>"
  exit 2
fi

HELPER_DIR="/Library/PrivilegedHelperTools/com.yuwangzhi.power-management"
SUDOERS_DST="/etc/sudoers.d/com-yuwangzhi-power-management"
BASE_DIR="${0:A:h}"

case "$1" in
  enable)
    exec /bin/zsh "$BASE_DIR/install.sh"
    ;;
  disable)
    exec /bin/zsh "$BASE_DIR/restore-default-sleep.sh"
    ;;
  check)
    VERSION="unknown"
    if [[ -f "$BASE_DIR/VERSION" ]]; then
      VERSION="$(/bin/cat "$BASE_DIR/VERSION")"
    fi
    print -r -- "ok $VERSION"
    ;;
  uninstall-helper)
    /bin/rm -f "$SUDOERS_DST"
    if [[ "$BASE_DIR" == "${HELPER_DIR:A}" ]]; then
      /bin/rm -rf "$HELPER_DIR"
    fi
    print "Removed passwordless helper and sudoers rule."
    ;;
  *)
    print -u2 "Unsupported action: $1"
    exit 2
    ;;
esac
