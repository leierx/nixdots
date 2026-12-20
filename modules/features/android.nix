{
  flake.modules.homeManager.android =
    { config, pkgs, ... }:
    let
      # Android 11 (API 30), as on the SHIELD TV; Google ships API 30 TV images for x86 only
      sdk =
        ((pkgs.androidenv.override { licenseAccepted = true; }).composeAndroidPackages {
          platformVersions = [ "30" ];
          includeEmulator = true;
          includeSystemImages = true;
          systemImageTypes = [ "android-tv" ];
          abiVersions = [ "x86" ];
        }).androidsdk;
      sdkRoot = "${sdk}/libexec/android-sdk";
      dataDir = "${config.xdg.dataHome}/android";

      # Gradle builds want a writable SDK to fetch their platforms, build tools and NDK into
      androidFhs = pkgs.buildFHSEnv {
        name = "android-fhs";
        targetPkgs =
          p: with p; [
            jdk21
            zlib
            ncurses
            stdenv.cc.cc.lib
            git
            which
            unzip
            zip
            file
            procps
          ];
        profile = ''
          export JAVA_HOME=${pkgs.jdk21}/lib/openjdk
          export ANDROID_HOME="${dataDir}/sdk"
          mkdir -p "$ANDROID_HOME/licenses"
          install -m 644 ${sdkRoot}/licenses/* "$ANDROID_HOME/licenses/"
        '';
        runScript = "bash";
      };

      atvEmulator = pkgs.writeShellApplication {
        name = "atv-emulator";
        runtimeInputs = [
          sdk
          pkgs.gnused
        ];
        text = ''
          export ANDROID_HOME="${sdkRoot}" ANDROID_SDK_ROOT="${sdkRoot}" ANDROID_AVD_HOME="${dataDir}/avd"
          avd=atv30
          if [ ! -e "$ANDROID_AVD_HOME/$avd.ini" ]; then
            mkdir -p "$ANDROID_AVD_HOME"
            echo no | avdmanager create avd -n "$avd" -k "system-images;android-30;android-tv;x86" -d tv_1080p
            sed -i \
              -e '/^disk.dataPartition.path=/d' \
              -e 's/^hw.ramSize=.*/hw.ramSize=4096/' \
              -e 's/^hw.keyboard=no/hw.keyboard=yes/' \
              -e 's/^hw.gpu.enabled=no/hw.gpu.enabled=yes/' \
              "$ANDROID_AVD_HOME/$avd.avd/config.ini"
          fi
          # headless, off the desktop session: no display, no audio server, no host GPU
          exec env -u DISPLAY -u WAYLAND_DISPLAY emulator -avd "$avd" -no-boot-anim \
            -no-window -no-audio -gpu swiftshader_indirect "$@"
        '';
      };

      atv = pkgs.writeShellApplication {
        name = "atv";
        runtimeInputs = [ sdk ];
        text = ''
          usage() {
            echo "usage: atv wait | key KEY... | shot FILE.png | text STRING" >&2
            echo "device: \$ANDROID_SERIAL, else the only one adb sees" >&2
            exit 2
          }
          [ $# -ge 1 ] || usage
          cmd=$1
          shift
          case $cmd in
            wait)
              adb wait-for-device
              until [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ]; do sleep 2; done
              ;;
            key)
              [ $# -ge 1 ] || usage
              for k in "$@"; do
                k=''${k//\'/\'\\\'\'}
                adb shell "input keyevent '$k'"
                # a remote's pace: faster presses land before focus has moved
                sleep 0.35
              done
              ;;
            shot)
              [ $# -eq 1 ] || usage
              adb exec-out screencap -p >"$1"
              ;;
            text)
              [ $# -eq 1 ] || usage
              s=''${1// /%s}
              s=''${s//\'/\'\\\'\'}
              adb shell "input text '$s'"
              ;;
            *) usage ;;
          esac
        '';
      };
    in
    {
      home.packages = [
        sdk
        androidFhs
        atvEmulator
        atv
      ];
    };
}
