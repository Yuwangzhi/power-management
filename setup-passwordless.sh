#!/bin/zsh
set -eu
PATH="/usr/bin:/bin:/usr/sbin:/sbin"

if [[ "$(/usr/bin/id -u)" -ne 0 ]]; then
  print -u2 "Run with sudo, or use Power Management.app."
  exit 1
fi

ACTION="${1:-install}"
BASE_DIR="${0:A:h}"
HELPER_DIR="/Library/PrivilegedHelperTools/com.yuwangzhi.power-management"
HELPER_PATH="$HELPER_DIR/power-management-helper.sh"
SUDOERS_DIR="/etc/sudoers.d"
SUDOERS_DST="$SUDOERS_DIR/com-yuwangzhi-power-management"

resolve_target_user() {
  local candidate=""
  local candidate_uid=""

  if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
    candidate="$SUDO_USER"
  else
    local console_uid
    console_uid="$(/usr/bin/stat -f %u /dev/console)"
    if [[ "$console_uid" != <-> ]] || (( console_uid < 500 )); then
      print -u2 "Cannot determine logged-in desktop user for passwordless switching."
      return 1
    fi
    candidate="$(/usr/bin/id -un "$console_uid")"
  fi

  if [[ ! "$candidate" =~ '^[A-Za-z0-9._-]+$' || "$candidate" == "root" ]]; then
    print -u2 "Refusing to create sudoers rule for invalid username: $candidate"
    return 1
  fi

  candidate_uid="$(/usr/bin/id -u "$candidate")"
  if [[ "$candidate_uid" != <-> ]] || (( candidate_uid < 500 )); then
    print -u2 "Refusing to create sudoers rule for system account: $candidate"
    return 1
  fi

  print -r -- "$candidate"
}

install_helper() {
  local target_user
  target_user="$(resolve_target_user)"

  /usr/bin/install -d -o root -g wheel -m 755 "$HELPER_DIR"

  local script
  for script in power-management-helper.sh install.sh restore-default-sleep.sh power-settings.sh codex-power-keepawake.sh screensaver-settings.sh; do
    if [[ ! -f "$BASE_DIR/$script" ]]; then
      print -u2 "Missing required script: $BASE_DIR/$script"
      return 1
    fi
    /usr/bin/install -o root -g wheel -m 755 "$BASE_DIR/$script" "$HELPER_DIR/$script"
  done

  /usr/bin/install -o root -g wheel -m 644 "$BASE_DIR/com.yuwangzhi.codex-power-keepawake.plist" \
    "$HELPER_DIR/com.yuwangzhi.codex-power-keepawake.plist"

  if [[ -f "$BASE_DIR/VERSION" ]]; then
    /usr/bin/install -o root -g wheel -m 644 "$BASE_DIR/VERSION" "$HELPER_DIR/VERSION"
  else
    print -u2 "Missing VERSION file: $BASE_DIR/VERSION"
    return 1
  fi

  /usr/bin/install -d -o root -g wheel -m 755 "$SUDOERS_DIR"

  local tmp_dir tmp_sudoers
  tmp_dir="$(/usr/bin/mktemp -d "$HELPER_DIR/sudoers.XXXXXX")"
  tmp_sudoers="$tmp_dir/com-yuwangzhi-power-management"
  {
    cat > "$tmp_sudoers" <<EOF
# Managed by Power Management (com.yuwangzhi.power-management).
# Strictly scoped to root-owned helper actions; safe to delete at any time.
$target_user ALL=(root) NOPASSWD: $HELPER_PATH enable, $HELPER_PATH disable, $HELPER_PATH check, $HELPER_PATH uninstall-helper
EOF

    /bin/chmod 440 "$tmp_sudoers"
    /usr/sbin/chown root:wheel "$tmp_sudoers"

    if ! /usr/sbin/visudo -cf "$tmp_sudoers" >/dev/null; then
      print -u2 "Generated sudoers rule failed visudo validation; aborting."
      return 1
    fi

    /usr/bin/install -o root -g wheel -m 440 "$tmp_sudoers" "$SUDOERS_DST"
  } always {
    /bin/rm -rf "$tmp_dir"
  }

  print "Installed passwordless helper for user $target_user."
}

remove_helper() {
  /bin/rm -f "$SUDOERS_DST"
  /bin/rm -rf "$HELPER_DIR"
  print "Removed passwordless helper and sudoers rule."
}

case "$ACTION" in
  install)
    install_helper
    ;;
  install-and-enable)
    install_helper
    /bin/zsh "$HELPER_PATH" enable
    ;;
  install-and-disable)
    install_helper
    /bin/zsh "$HELPER_PATH" disable
    ;;
  remove)
    remove_helper
    ;;
  *)
    print -u2 "Usage: setup-passwordless.sh <install|install-and-enable|install-and-disable|remove>"
    exit 2
    ;;
esac
