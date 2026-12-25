{ writeShellApplication, python3, systemd, coreutils, sunrise ? "07:00", sunset ? "19:30", temperature ? 4000 }:
# Control the scheduled automatic night light and an immediate manual warm
# override, used by the indicators widget and Quick Settings tile.
writeShellApplication {
  name = "night-light";
  runtimeInputs = [
    python3
    systemd
    coreutils
  ];
  text = ''
    export LC_ALL=C
    export NIGHT_LIGHT_SUNRISE="${sunrise}"
    export NIGHT_LIGHT_SUNSET="${sunset}"
    export NIGHT_LIGHT_TEMP="${toString temperature}"
    exec python3 ${./night_light.py} "$@"
  '';
}
