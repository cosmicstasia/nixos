# Boot chain and service for Easy Anti-Cheat Linux v2 games, which only start
# on a kernel signed by a vendor Epic trusts. CachyOS's signed files are used
# byte for byte: signing or patching them again would void them. Versions and
# hashes live in sources.json; refresh them with scripts/update-eac-pins.sh.
# Packaging adapted from github.com/albertbogusz/eac-flake (MIT).
{ lib, stdenv, stdenvNoCC, fetchurl, linuxPackagesFor, linux, kmod, zstd }:
let
  sources = lib.importJSON ./sources.json;
  fetch = name: fetchurl { inherit (sources.${name}) urls sha256; };
  modDirVersion = "${sources.kernel.version}-cachyos-eac";
  modulesDir = "lib/modules/${modDirVersion}";

  kernel = stdenvNoCC.mkDerivation (final: {
    pname = "linux-cachyos-eac";
    inherit (sources.kernel) version;
    outputs = [ "out" "dev" "modules" ];
    nativeBuildInputs = [ kmod zstd ];
    buildCommand = ''
      mkdir -p $out $modules/lib $dev/lib
      tar --zstd -xf ${fetch "kernel"} -C $modules/lib --strip-components=2 usr/lib/modules
      tar --zstd -xf ${fetch "headers"} -C $dev/lib --strip-components=2 usr/lib/modules
      mv $modules/${modulesDir}/vmlinuz $out/bzImage
      ln -s $dev/${modulesDir}/build/vmlinux $dev/vmlinux
      rm -f $modules/${modulesDir}/pkgbase
      # NixOS expects this file when it merges module packages.
      touch $modules/${modulesDir}/modules.cer
      depmod -b $modules ${modDirVersion}
    '';
    passthru = {
      inherit modDirVersion stdenv;
      inherit (linux) config features;
      configfile = "${final.finalPackage.dev}/${modulesDir}/build/.config";
      target = "bzImage";
      buildDTBs = false;
      kernelOlder = lib.versionOlder sources.kernel.version;
      kernelAtLeast = lib.versionAtLeast sources.kernel.version;
    };
    meta = {
      description = "Linux kernel signed with the CachyOS EAC key";
      homepage = "https://wiki.cachyos.org/configuration/easy_anti_cheat/";
      license = lib.licenses.gpl2Only;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      platforms = [ "x86_64-linux" ];
    };
  });

  overridable = kernel // { override = _: overridable; };

  unpack = name: script: stdenvNoCC.mkDerivation {
    pname = "cachyos-eac-${name}";
    inherit (sources.${name}) version;
    nativeBuildInputs = [ zstd ];
    buildCommand = ''
      tar --zstd -xf ${fetch name}
      ${script}
    '';
  };
in
{
  inherit kernel;
  # linuxPackagesFor passes options a prebuilt kernel has no use for.
  linuxPackages = linuxPackagesFor overridable;

  # The driver version these modules need from NVIDIA's userspace.
  nvidiaPins = sources.nvidiaDriver;
  nvidiaModules = unpack "nvidiaModules" ''
    mkdir -p $out/${modulesDir}
    cp -r usr/${modulesDir}/extramodules $out/${modulesDir}/
    # NixOS collects a certificate per module; these are signed with the key
    # already inside CachyOS's kernel.
    for module in $out/${modulesDir}/extramodules/*.ko*; do
      touch "''${module%.ko*}.ko.cer"
    done
  '';

  systemdBoot = unpack "systemdBoot" ''
    install -Dm644 usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed $out/systemd-bootx64.efi
  '';

  signingKey = unpack "signingKey" ''
    install -Dm644 -t $out usr/share/cachyos-eac/cachyos-eac-ca.{crt,der}
  '';

  # Not patched, in case the service checks itself.
  service = stdenvNoCC.mkDerivation {
    pname = "easyanticheat-eos";
    inherit (sources.service) version;
    buildCommand = "install -Dm755 ${fetch "service"} $out/bin/easyanticheat_eos";
    meta = {
      description = "Easy Anti-Cheat (Epic Online Services) service";
      homepage = "https://easy.ac";
      license = lib.licenses.unfree;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      platforms = [ "x86_64-linux" ];
      mainProgram = "easyanticheat_eos";
    };
  };
}
