{ pkgs, ... }:
pkgs.writeShellApplication {
  name = "wifi-qr";
  runtimeInputs = with pkgs; [
    networkmanager
    qrencode
    iproute2
    coreutils
    gawk
    gnugrep
  ];
  text = ''
    interface=""
    emit_meta=false
    lookup_password=false

    usage() {
      cat <<'EOF'
    Usage:
      wifi-qr [--meta] [interface]
      wifi-qr --password [interface]
    EOF
    }

    for arg in "$@"; do
      case "$arg" in
        --meta) emit_meta=true ;;
        --password) lookup_password=true ;;
        -h|--help)
          usage
          exit 0
          ;;
        --*)
          echo "Unknown option: $arg" >&2
          exit 2
          ;;
        *) interface=$arg ;;
      esac
    done

    resolve_interface() {
      if [[ -n $interface ]]; then
        if [[ ! $interface =~ ^[A-Za-z0-9][A-Za-z0-9_.:-]*$ ]]; then
          echo "Invalid Wi-Fi interface name" >&2
          return 1
        fi
        printf '%s' "$interface"
        return 0
      fi

      local route_device=""
      route_device=$(ip route get 1.1.1.1 2>/dev/null |
        awk '{ for (i = 1; i <= NF; i++) if ($i == "dev") { print $(i + 1); exit } }' || true)
      if [[ -n $route_device && -d /sys/class/net/$route_device/wireless ]]; then
        printf '%s' "$route_device"
        return 0
      fi

      local detected=""
      detected=$(LC_ALL=C nmcli -t -f DEVICE,TYPE,STATE device status 2>/dev/null |
        awk -F: '$2 == "wifi" && $3 ~ /^connected/ { print $1; exit }' || true)
      if [[ -n $detected ]]; then
        printf '%s' "$detected"
        return 0
      fi
      return 1
    }

    iface=$(resolve_interface) || {
      echo "No active Wi-Fi connection" >&2
      exit 1
    }

    uuid=$(LC_ALL=C nmcli --get-values GENERAL.CON-UUID device show "$iface" 2>/dev/null | head -n 1 || true)
    if [[ -z $uuid || $uuid == "--" ]]; then
      echo "No active Wi-Fi connection on $iface" >&2
      exit 1
    fi

    fields=()
    mapfile -t fields < <(
      LC_ALL=C nmcli --show-secrets --escape no --get-values \
        802-11-wireless.ssid,802-11-wireless-security.key-mgmt,802-11-wireless-security.psk,802-11-wireless.hidden,802-11-wireless-security.wep-key0 \
        connection show uuid "$uuid" 2>/dev/null || true
    )

    ssid="''${fields[0]:-}"
    key_management="''${fields[1]:-}"
    password="''${fields[2]:-}"
    hidden="''${fields[3]:-no}"
    wep_key="''${fields[4]:-}"

    if [[ -z $ssid ]]; then
      echo "Could not read the Wi-Fi name from NetworkManager (permission denied or inactive connection)" >&2
      exit 1
    fi

    if [[ $key_management == *eap* || $key_management == *ieee8021x* ]]; then
      echo "Enterprise (802.1X) Wi-Fi cannot be shared with a QR code" >&2
      exit 1
    fi

    security=nopass
    if [[ -n $key_management && $key_management != "none" && $key_management != "owe" ]]; then
      if [[ -z $password ]]; then
        echo "Could not read the Wi-Fi password" >&2
        exit 1
      fi
      security=WPA
    elif [[ $key_management == "owe" ]]; then
      security=nopass
      password=""
    elif [[ -n $wep_key ]]; then
      password=$wep_key
      security=WEP
    else
      security=nopass
      password=""
    fi

    if [[ $lookup_password == true ]]; then
      printf '%s\n' "$password"
      exit 0
    fi

    escape_wifi_qr() {
      local value=$1
      value="''${value//\\/\\\\}"
      value="''${value//;/\\;}"
      value="''${value//,/\\,}"
      value="''${value//:/\\:}"
      value="''${value//\"/\\\"}"
      printf '%s' "$value"
    }

    escaped_ssid=$(escape_wifi_qr "$ssid")
    escaped_password=$(escape_wifi_qr "$password")
    payload="WIFI:T:''${security};S:''${escaped_ssid};P:''${escaped_password};"
    if [[ $hidden == "yes" ]]; then
      payload+="H:true;"
    fi
    payload+=";"

    if [[ $emit_meta == true ]]; then
      printf 'meta\t%s\t%s\t%s\n' "$iface" "$security" "$ssid"
    fi

    ascii=$(printf '%s' "$payload" | qrencode --type ASCII --margin 4 --output -)
    while IFS= read -r line; do
      row=""
      for ((column = 0; column < ''${#line}; column += 2)); do
        if [[ ''${line:column:2} == "##" ]]; then
          row+="1"
        else
          row+="0"
        fi
      done
      printf '%s\n' "$row"
    done <<<"$ascii"
  '';
}
