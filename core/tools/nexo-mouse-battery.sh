# nexo-mouse-battery: the wireless Logitech mouse's battery, as the kernel
# reports it (hid-logitech-hidpp). No other app or root needed.
#
#   nexo-mouse-battery                print it, e.g. "G502 X PLUS: 65% (Charging)"
#   nexo-mouse-battery panel          output for Xfce's Generic Monitor plugin
#   nexo-mouse-battery watch          popups: low, critical, charging again, full
#   nexo-mouse-battery add-to-panel   put it next to the panel's tray icons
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

panel() {
  read_battery || { echo "<txt></txt><tool>No wireless mouse found</tool>"; return 0; }
  local text="$percent%"
  case $status in
    Charging) text="<span foreground='#a6e3a1'>$percent%+</span>" ;;
    Full) text="<span foreground='#a6e3a1'>$percent%</span>" ;;
    *) if [ "$percent" -le "$CRITICAL" ]; then text="<span foreground='#f38ba8' weight='bold'>$percent%</span>"
       elif [ "$percent" -le "$LOW" ]; then text="<span foreground='#f9e2af'>$percent%</span>"; fi ;;
  esac
  echo "<icon>input-mouse-symbolic</icon><txt>$text</txt><tool>$model: $percent% ($status)</tool>"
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

add_to_panel() {
  local all tray prop ids id new=() args=()
  q() { LC_ALL=C xfconf-query -c xfce4-panel "$@"; }
  all=$(q -l -v)
  if grep -q 'nexo-mouse-battery' <<< "$all"; then echo "Already in the panel."; return 0; fi
  tray=$(awk '$2 == "systray" && $1 ~ /^\/plugins\/plugin-[0-9]+$/ {sub(/.*-/, "", $1); print $1; exit}' <<< "$all")
  [ -n "$tray" ] || { echo "No panel with tray icons found." >&2; return 1; }
  id=$(($(grep -oE '^/plugins/plugin-[0-9]+' <<< "$all" | grep -oE '[0-9]+$' | sort -n | tail -n 1) + 1))
  for prop in $(grep -oE '^/panels/panel-[0-9]+/plugin-ids' <<< "$all"); do
    ids=$(q -p "$prop" | grep -E '^[0-9]+$' || true)
    grep -qx "$tray" <<< "$ids" || continue
    for i in $ids; do
      new+=("$i")
      [ "$i" != "$tray" ] || new+=("$id")
    done
    for i in "${new[@]}"; do args+=(-t int -s "$i"); done
    q -p "/plugins/plugin-$id" -n -t string -s genmon
    q -p "/plugins/plugin-$id/command" -n -t string -s "nexo-mouse-battery panel"
    q -p "/plugins/plugin-$id/use-label" -n -t bool -s false
    q -p "/plugins/plugin-$id/update-period" -n -t int -s 30000
    q -p "$prop" -a "${args[@]}"
    xfce4-panel -r
    echo "Added to the panel."
    return 0
  done
  echo "No panel with tray icons found." >&2
  return 1
}

case ${1:-} in
  "") if read_battery; then echo "$model: $percent% ($status)"; else echo "No wireless mouse found." >&2; exit 1; fi ;;
  panel) panel ;;
  watch) watch ;;
  add-to-panel) add_to_panel ;;
  *) echo "Usage: nexo-mouse-battery [panel|watch|add-to-panel]" >&2; exit 2 ;;
esac
