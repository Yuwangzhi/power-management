#!/bin/zsh
set -eu

# Keep this Mac awake for remote SSH / long-running tasks.
# Applies to AC power and (on laptops) battery power, writing only when drift occurs.

CURRENT_SYSTEM="$(/usr/bin/pmset -g)"
CURRENT_CUSTOM="$(/usr/bin/pmset -g custom)"

SLEEP_DISABLED="$(print -r -- "$CURRENT_SYSTEM" | /usr/bin/awk '$1 == "SleepDisabled" { print $2; exit }')"
if [[ "$SLEEP_DISABLED" != "1" ]]; then
  /usr/bin/pmset -a disablesleep 1
fi

needs_ac_update() {
  print -r -- "$CURRENT_CUSTOM" | /usr/bin/awk '
    /^AC Power:/ { section = 1; next }
    /^[^[:space:]].*:$/ { section = 0; next }
    section && NF == 2 { vals[$1] = $2 }
    END {
      if (vals["displaysleep"] != "0" || vals["sleep"] != "0" || vals["disksleep"] != "0" ||
          vals["womp"] != "1" || vals["tcpkeepalive"] != "1" || vals["powernap"] != "1" ||
          vals["ttyskeepawake"] != "1") exit 0
      exit 1
    }
  '
}

needs_battery_update() {
  print -r -- "$CURRENT_CUSTOM" | /usr/bin/awk '
    /^Battery Power:/ { found = 1; section = 1; next }
    /^[^[:space:]].*:$/ { section = 0; next }
    section && NF == 2 { vals[$1] = $2 }
    END {
      if (!found) exit 1
      if (vals["displaysleep"] != "0" || vals["sleep"] != "0" || vals["disksleep"] != "0" ||
          vals["tcpkeepalive"] != "1" || vals["powernap"] != "1" || vals["ttyskeepawake"] != "1") exit 0
      exit 1
    }
  '
}

# AC power: keep display, system, and disk awake.
if needs_ac_update; then
  /usr/bin/pmset -c displaysleep 0 sleep 0 disksleep 0 womp 1 tcpkeepalive 1 powernap 1 ttyskeepawake 1
fi

# Battery power (laptops only): keep display, system, and disk awake as well.
if needs_battery_update; then
  /usr/bin/pmset -b displaysleep 0 sleep 0 disksleep 0 tcpkeepalive 1 powernap 1 ttyskeepawake 1
fi

# Turning display sleep off does not stop the separate animated screen saver.
/bin/zsh "${0:A:h}/screensaver-settings.sh" 0
