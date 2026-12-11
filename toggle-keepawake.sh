#!/bin/zsh
set -euo pipefail

# Legacy CLI entrypoint. Daily use is the native Power Management app.
BASE_DIR="${0:A:h}"
HELPER_PATH="/Library/PrivilegedHelperTools/com.yuwangzhi.power-management/power-management-helper.sh"

if [[ -e /Library/LaunchDaemons/com.yuwangzhi.codex-power-keepawake.plist ]]; then
  HELPER_ACTION="disable"
  TARGET_SCRIPT="$BASE_DIR/restore-default-sleep.sh"
else
  HELPER_ACTION="enable"
  TARGET_SCRIPT="$BASE_DIR/install.sh"
fi

if [[ -x "$HELPER_PATH" && -e /etc/sudoers.d/com-yuwangzhi-power-management ]]; then
  if /usr/bin/sudo -n "$HELPER_PATH" "$HELPER_ACTION"; then
    exit 0
  fi
fi

TARGET_ESCAPED="$(printf '%s' "$TARGET_SCRIPT" | /usr/bin/sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')"
/usr/bin/osascript <<OSA
set targetScript to "$TARGET_ESCAPED"
do shell script "/bin/zsh " & quoted form of targetScript with administrator privileges
OSA
