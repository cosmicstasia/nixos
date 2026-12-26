{ pkgs, ... }:
# Helper for the Wi-Fi menu: active link details, connectivity/captive portal
# state, Wi-Fi band pinning and per-connection DNS via NetworkManager. Runs as
# the desktop user; the user is in the networkmanager group, so no root is
# needed to modify the user's own connection profiles.
pkgs.writeShellApplication {
  name = "network-panel-ctl";
  runtimeInputs = with pkgs; [
    networkmanager
    iproute2
    iw
    curl
    xdg-utils
    coreutils
    gawk
    gnugrep
    gnused
  ];
  text = ''
    export LC_ALL=C

    usage() {
      cat <<'EOF'
    Usage:
      network-panel-ctl details
      network-panel-ctl connectivity
      network-panel-ctl band-status
      network-panel-ctl band <auto|2.4|5|6>
      network-panel-ctl dns-status
      network-panel-ctl dns <DHCP|Cloudflare|Google|Quad9|Custom> [servers...]
      network-panel-ctl portal-url
      network-panel-ctl open-portal
    EOF
    }

    nm_get() {
      nmcli -e no -g "$@" 2>/dev/null || true
    }

    # From the profile: iw prints anything outside ASCII as \\xNN, which never
    # matches the names in the scan list.
    profile_ssid() {
      nm_get 802-11-wireless.ssid connection show uuid "$1" | head -n 1
    }

    route_device() {
      ip -4 route get 1.1.1.1 2>/dev/null |
        awk '{ for (i = 1; i <= NF; i++) if ($i == "dev") { print $(i + 1); exit } }' || true
    }

    active_device() {
      local dev kind
      dev=$(route_device)
      if [[ -n $dev ]]; then
        kind=$(nmcli -t -f DEVICE,TYPE device status 2>/dev/null |
          awk -F: -v dev="$dev" '$1 == dev { print $2; exit }' || true)
        case "$kind" in
          wifi|ethernet)
            printf '%s\n' "$dev"
            return 0
            ;;
        esac
      fi
      nmcli -t -f DEVICE,TYPE,STATE device status 2>/dev/null |
        awk -F: '($2 == "wifi" || $2 == "ethernet") && $3 == "connected" { print $1; exit }' || true
    }

    device_kind() {
      local dev=$1 kind
      kind=$(nmcli -t -f DEVICE,TYPE device status 2>/dev/null |
        awk -F: -v dev="$dev" '$1 == dev { print $2; exit }' || true)
      if [[ -n $kind ]]; then
        printf '%s\n' "$kind"
      elif [[ -d /sys/class/net/$dev/wireless ]]; then
        printf 'wifi\n'
      else
        printf 'ethernet\n'
      fi
    }

    active_wifi_device() {
      local dev kind
      dev=$(active_device)
      if [[ -n $dev ]]; then
        kind=$(device_kind "$dev")
        if [[ $kind == wifi ]]; then
          printf '%s\n' "$dev"
          return 0
        fi
      fi
      nmcli -t -f DEVICE,TYPE,STATE device status 2>/dev/null |
        awk -F: '$2 == "wifi" && $3 == "connected" { print $1; exit }' || true
    }

    active_uuid() {
      nm_get GENERAL.CON-UUID device show "$1" | head -n 1
    }

    band_for_freq() {
      local mhz="''${1%%[!0-9]*}"
      [[ -n $mhz ]] || return 1
      if ((mhz >= 2400 && mhz < 2500)); then
        echo "2.4"
      elif ((mhz >= 4900 && mhz < 5925)); then
        echo "5"
      elif ((mhz >= 5925 && mhz < 7125)); then
        echo "6"
      else
        return 1
      fi
    }

    nm_band_for() {
      case "$1" in
        2.4) echo "bg" ;;
        5) echo "a" ;;
        6) echo "6GHz" ;;
        *) return 1 ;;
      esac
    }

    band_from_nm() {
      case "$1" in
        bg) echo "2.4" ;;
        a) echo "5" ;;
        6GHz) echo "6" ;;
        *) echo "auto" ;;
      esac
    }

    connectivity_state() {
      local state portal
      state=$(nmcli networking connectivity 2>/dev/null | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]' || true)
      portal=$(nmcli -t -f DEVICE,TYPE,STATE,IP4-CONNECTIVITY,IP6-CONNECTIVITY device status 2>/dev/null |
        awk -F: '$3 == "connected" && ($4 == "portal" || $5 == "portal") { print $1; exit }' || true)
      if [[ -n $portal ]]; then
        state="portal"
      fi
      printf '%s\n' "''${state:-unknown}"
    }

    emit_details() {
      local dev type ip gw uuid conn speed duplex link ssid freq bitrate band conn_state portal_iface
      dev=$(active_device)
      [[ -n $dev ]] || return 0

      type=$(device_kind "$dev")
      if [[ $type != wifi && $type != ethernet ]]; then
        type=ethernet
      fi
      ip=$(ip -4 -o addr show dev "$dev" scope global 2>/dev/null |
        awk '{ split($4, a, "/"); print a[1]; exit }' || true)
      gw=$(ip -4 route show default dev "$dev" 2>/dev/null |
        awk '{ for (i = 1; i <= NF; i++) if ($i == "via") { print $(i + 1); exit } }' || true)
      uuid=$(active_uuid "$dev")
      conn=$(nm_get GENERAL.CONNECTION device show "$dev" | head -n 1)
      [[ $conn == "--" ]] && conn=""
      conn_state=$(connectivity_state)
      portal_iface=$(nmcli -t -f DEVICE,TYPE,STATE,IP4-CONNECTIVITY,IP6-CONNECTIVITY device status 2>/dev/null |
        awk -F: '$3 == "connected" && ($4 == "portal" || $5 == "portal") { print $1; exit }' || true)

      printf 'iface\t%s\n' "$dev"
      printf 'type\t%s\n' "$type"
      printf 'ip\t%s\n' "$ip"
      printf 'gateway\t%s\n' "$gw"
      printf 'uuid\t%s\n' "$uuid"
      printf 'connection\t%s\n' "$conn"
      printf 'connectivity\t%s\n' "$conn_state"
      printf 'portal_iface\t%s\n' "$portal_iface"

      if [[ $type == wifi ]]; then
        link=$(iw dev "$dev" link 2>/dev/null || true)
        ssid=$(profile_ssid "$uuid")
        freq=$(awk '/freq:/ { print $2; exit }' <<<"$link")
        bitrate=$(awk '/tx bitrate:/ { print $3 " " $4; exit }' <<<"$link")
        band=$(band_for_freq "$freq" || true)
        printf 'ssid\t%s\n' "$ssid"
        printf 'frequency\t%s\n' "$freq"
        printf 'band\t%s\n' "$band"
        printf 'bitrate\t%s\n' "$bitrate"
      else
        if [[ -r /sys/class/net/$dev/speed ]]; then
          speed=$(cat "/sys/class/net/$dev/speed" 2>/dev/null || true)
          if [[ $speed =~ ^[0-9]+$ ]] && ((speed > 0)); then
            printf 'speed\t%s\n' "$speed"
          fi
        fi
        if [[ -r /sys/class/net/$dev/duplex ]]; then
          duplex=$(cat "/sys/class/net/$dev/duplex" 2>/dev/null || true)
          printf 'duplex\t%s\n' "$duplex"
        fi
      fi
    }

    band_status() {
      local dev uuid link ssid freq current rawband selected available band f s
      dev=$(active_wifi_device)
      [[ -n $dev ]] || return 0
      uuid=$(active_uuid "$dev")
      link=$(iw dev "$dev" link 2>/dev/null || true)
      ssid=$(profile_ssid "$uuid")
      freq=$(awk '/freq:/ { print $2; exit }' <<<"$link")
      [[ -n $ssid ]] || return 0
      current=$(band_for_freq "$freq" || true)
      rawband=""
      if [[ -n $uuid ]]; then
        rawband=$(nm_get 802-11-wireless.band connection show uuid "$uuid" | head -n 1)
      fi
      selected=$(band_from_nm "$rawband")

      available=""
      if [[ -n $current ]]; then
        available=$current
      fi
      while IFS=: read -r f s; do
        [[ $s == "$ssid" ]] || continue
        band=$(band_for_freq "$f" || true)
        [[ -n $band ]] || continue
        if [[ " $available " != *" $band "* ]]; then
          available="''${available:+$available }$band"
        fi
      done < <(nmcli -t -e no -f FREQ,SSID device wifi list ifname "$dev" --rescan no 2>/dev/null || true)
      # shellcheck disable=SC2086
      available=$(printf '%s\n' $available | sort -g | tr '\n' ' ')
      available="''${available% }"

      printf 'band\t%s\n' "$current"
      printf 'ssid\t%s\n' "$ssid"
      printf 'available\t%s\n' "$available"
      printf 'selected\t%s\n' "$selected"
      printf 'iface\t%s\n' "$dev"
    }

    set_band() {
      local target=$1 dev uuid link ssid freq current available previous desired
      case "$target" in
        auto|2.4|5|6) ;;
        *) usage >&2; exit 2 ;;
      esac
      dev=$(active_wifi_device)
      if [[ -z $dev ]]; then
        echo "No connected Wi-Fi device" >&2
        exit 1
      fi
      uuid=$(active_uuid "$dev")
      if [[ -z $uuid ]]; then
        echo "No active Wi-Fi connection profile" >&2
        exit 1
      fi

      if [[ $target == auto ]]; then
        desired=""
      else
        link=$(iw dev "$dev" link 2>/dev/null || true)
        ssid=$(profile_ssid "$uuid")
        freq=$(awk '/freq:/ { print $2; exit }' <<<"$link")
        current=$(band_for_freq "$freq" || true)
        available=""
        [[ -n $current ]] && available=$current
        while IFS=: read -r f s; do
          [[ $s == "$ssid" ]] || continue
          band=$(band_for_freq "$f" || true)
          [[ -n $band ]] || continue
          if [[ " $available " != *" $band "* ]]; then
            available="''${available:+$available }$band"
          fi
        done < <(nmcli -t -e no -f FREQ,SSID device wifi list ifname "$dev" --rescan no 2>/dev/null || true)
        if [[ " $available " != *" $target "* ]]; then
          echo "''${target} GHz is not available on this network" >&2
          exit 1
        fi
        desired=$(nm_band_for "$target")
      fi

      previous=$(nm_get 802-11-wireless.band connection show uuid "$uuid" | head -n 1)
      if [[ $previous == "$desired" ]]; then
        exit 0
      fi

      if ! nmcli connection modify "$uuid" 802-11-wireless.band "$desired" >/dev/null; then
        echo "Could not modify the Wi-Fi band setting" >&2
        exit 1
      fi

      if ! nmcli connection up "$uuid" >/dev/null 2>&1; then
        nmcli connection modify "$uuid" 802-11-wireless.band "$previous" >/dev/null 2>&1 || true
        nmcli connection up "$uuid" >/dev/null 2>&1 || true
        echo "Could not reconnect on ''${target}; reverted to the previous band" >&2
        exit 1
      fi
    }

    classify_dns() {
      local servers=$1 server kind provider="" count=0
      for server in $servers; do
        count=$((count + 1))
        case "$server" in
          1.1.1.1|1.0.0.1) kind=cloudflare ;;
          8.8.8.8|8.8.4.4) kind=google ;;
          9.9.9.9|149.112.112.112) kind=quad9 ;;
          *) kind=custom ;;
        esac
        if [[ -z $provider ]]; then
          provider=$kind
        elif [[ $provider != "$kind" ]]; then
          provider=""
          break
        fi
      done
      case "$provider" in
        cloudflare) echo "Cloudflare" ;;
        google) echo "Google" ;;
        quad9) echo "Quad9" ;;
        *) echo "Custom" ;;
      esac
    }

    dns_status() {
      local dev uuid dns ignore provider servers automatic
      dev=$(active_device)
      uuid=""
      if [[ -n $dev ]]; then
        uuid=$(active_uuid "$dev")
      fi
      if [[ -z $uuid ]]; then
        printf 'provider\tDHCP\nservers\t\nautomatic\tyes\nglobal_backup\tyes\n'
        return 0
      fi
      dns=$(nm_get ipv4.dns connection show uuid "$uuid" | tr ',' ' ' | tr '\n' ' ')
      ignore=$(nm_get ipv4.ignore-auto-dns connection show uuid "$uuid" | head -n 1)
      # shellcheck disable=SC2086
      servers=$(printf '%s\n' $dns | awk 'NF { printf "%s%s", sep, $0; sep = " " }')
      if [[ $ignore == "yes" && -n $servers ]]; then
        provider=$(classify_dns "$servers")
        automatic=no
      else
        provider=DHCP
        servers=""
        automatic=yes
      fi
      printf 'provider\t%s\n' "$provider"
      printf 'servers\t%s\n' "$servers"
      printf 'automatic\t%s\n' "$automatic"
      printf 'global_backup\tyes\n'
    }

    valid_ipv4() {
      [[ $1 =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
      awk -F. '{ for (i = 1; i <= 4; i++) if ($i < 0 || $i > 255) exit 1 }' <<<"$1"
    }

    set_dns() {
      local provider=$1 dev uuid servers="" servers6="" server raw
      shift || true
      case "$provider" in
        DHCP|Cloudflare|Google|Quad9|Custom) ;;
        *) usage >&2; exit 2 ;;
      esac
      dev=$(active_device)
      if [[ -z $dev ]]; then
        echo "No active network connection" >&2
        exit 1
      fi
      uuid=$(active_uuid "$dev")
      if [[ -z $uuid ]]; then
        echo "No active connection profile" >&2
        exit 1
      fi

      case "$provider" in
        DHCP)
          servers=""
          ;;
        Cloudflare)
          servers="1.1.1.1 1.0.0.1"
          servers6="2606:4700:4700::1111 2606:4700:4700::1001"
          ;;
        Google)
          servers="8.8.8.8 8.8.4.4"
          servers6="2001:4860:4860::8888 2001:4860:4860::8844"
          ;;
        Quad9)
          servers="9.9.9.9 149.112.112.112"
          servers6="2620:fe::fe 2620:fe::9"
          ;;
        Custom)
          raw="$*"
          raw="''${raw//,/ }"
          for server in $raw; do
            if ! valid_ipv4 "$server"; then
              echo "Invalid IPv4 DNS server: $server" >&2
              exit 1
            fi
            servers="''${servers:+$servers }$server"
          done
          if [[ -z $servers ]]; then
            echo "Enter at least one IPv4 DNS server" >&2
            exit 1
          fi
          ;;
      esac

      if [[ $provider == DHCP ]]; then
        if ! nmcli connection modify "$uuid" ipv4.ignore-auto-dns no ipv4.dns "" \
          ipv6.ignore-auto-dns no ipv6.dns "" >/dev/null; then
          echo "Could not restore automatic DNS" >&2
          exit 1
        fi
      else
        if ! nmcli connection modify "$uuid" ipv4.ignore-auto-dns yes ipv4.dns "$servers" \
          ipv6.ignore-auto-dns yes ipv6.dns "$servers6" >/dev/null; then
          echo "Could not apply DNS settings" >&2
          exit 1
        fi
      fi

      if ! nmcli device reapply "$dev" >/dev/null 2>&1; then
        if ! nmcli connection up "$uuid" >/dev/null 2>&1; then
          echo "DNS saved on the profile but could not be applied right now" >&2
          exit 1
        fi
      fi
    }

    portal_url() {
      local url
      url=$(curl -sS -D - -o /dev/null --max-time 3 http://nmcheck.gnome.org/ 2>/dev/null |
        awk 'tolower($1) == "location:" { sub(/\r$/, "", $2); print $2; exit }' || true)
      case "$url" in
        http://*|https://*) printf '%s\n' "$url" ;;
        *) printf 'http://nmcheck.gnome.org\n' ;;
      esac
    }

    command="''${1:-}"
    case "$command" in
      details) emit_details ;;
      connectivity) connectivity_state ;;
      band-status) band_status ;;
      band)
        [[ $# -eq 2 ]] || { usage >&2; exit 2; }
        set_band "$2"
        ;;
      dns-status) dns_status ;;
      dns)
        [[ $# -ge 2 ]] || { usage >&2; exit 2; }
        provider=$2
        shift 2
        set_dns "$provider" "$@"
        ;;
      portal-url) portal_url ;;
      open-portal)
        url=$(portal_url)
        xdg-open "$url" >/dev/null 2>&1 &
        ;;
      -h|--help|"") usage; [[ -n $command ]] || exit 2 ;;
      *) usage >&2; exit 2 ;;
    esac
  '';
}
