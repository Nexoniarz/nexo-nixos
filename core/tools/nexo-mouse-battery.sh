# nexo-mouse-battery: the wireless Logitech mouse's battery, as the kernel
# reports it (hid-logitech-hidpp). No other app or root needed.
#
#   nexo-mouse-battery                print it, e.g. "G502 X PLUS: 65% (Charging)"
#   nexo-mouse-battery watch          popups: low, critical, charging again, full
set -euo pipefail

LOW=20
CRITICAL=10
INTERVAL=${NEXO_BATTERY_INTERVAL:-60}
SYSFS=${NEXO_BATTERY_SYSFS:-/sys/class/power_supply}

# Sets model, percent and status; fails when no mouse is connected.
read_battery() {
  local dir mice
  for dir in "$SYSFS"/hidpp_battery_*; do
    mice=("$dir"/device/input/input*/mouse*)   # skip Logitech keyboards
    [ -e "${mice[0]}" ] || continue
    { read -r percent < "$dir/capacity" && read -r status < "$dir/status" &&
      read -r model < "$dir/model_name"; } 2>/dev/null || continue
    [[ $percent =~ ^[0-9]+$ ]] && return 0
  done
  return 1
}

popup() { # urgency icon title text
  notify-send -a "Mouse battery" -u "$1" -i "$2" "$3" "$4" || true
}

watch() {
  local level=ok full="" now_full
  while true; do
    if read_battery; then
      now_full=false
      if [ "$status" = Full ] || { [ "$status" = Charging ] && [ "$percent" -ge 100 ]; }; then now_full=true; fi
      case $status in
        Charging|Full)
          [ "$level" = ok ] || popup normal battery-good-charging "$model is charging" "$percent%"
          level=ok ;;
        Discharging)
          if [ "$percent" -le "$CRITICAL" ]; then
            [ "$level" = critical ] || popup critical battery-empty "$model battery is almost empty" "$percent% left. Charge it now."
            level=critical
          elif [ "$percent" -le "$LOW" ]; then
            [ "$level" != ok ] || popup normal battery-low "$model battery is low" "$percent% left"
            [ "$level" != ok ] || level=low
          elif [ "$percent" -gt $((LOW + 5)) ]; then
            level=ok
          fi ;;
      esac
      # Once per charge, and not for a mouse that is already full at login.
      if $now_full; then
        [ "$full" != false ] || popup low battery-full-charged "$model is fully charged" "$percent%"
        full=true
      elif [ -z "$full" ] || [ "$percent" -lt 90 ]; then
        full=false
      fi
    fi
    sleep "$INTERVAL"
  done
}

case ${1:-} in
  "") if read_battery; then echo "$model: $percent% ($status)"; else echo "No wireless mouse found." >&2; exit 1; fi ;;
  watch) watch ;;
  *) echo "Usage: nexo-mouse-battery [watch]" >&2; exit 2 ;;
esac
