{
  # A development shell with what README.md's "What you need" lists: Python 3, a JDK in the
  # 17-22 range, Android SDK platform 34 with build-tools 34.0.0, ADB, and git. Nothing is
  # installed globally; `nix develop` puts them on PATH for that shell only, and with direnv
  # the .envrc next to this file loads the same shell on `cd` (after `direnv allow` once).
  description = "cleanyourtv: tools, tests and launcher build environment";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs }:
    let
      # Google ships Android build-tools for x86_64 Linux and for macOS only.
      systems = [ "x86_64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs {
        inherit system;
        config = {
          # The Android SDK is unfree, and nixpkgs builds it only once its licence is accepted.
          allowUnfree = true;
          android_sdk.accept_license = true;
        };
      }));
    in
    {
      devShells = forAllSystems (pkgs:
        let
          # The same SDK packages CI installs (.github/workflows/ci.yml): platform 34 and
          # build-tools 34.0.0, plus platform-tools for adb. The launcher and add-ons are plain
          # Java, so no emulator, system images, NDK, CMake or the long-deprecated SDK Tools.
          android = pkgs.androidenv.composeAndroidPackages {
            platformVersions = [ "34" ];
            buildToolsVersions = [ "34.0.0" ];
            toolsVersion = null;
            includeEmulator = false;
            includeSystemImages = false;
            includeNDK = false;
            includeCmake = false;
          };
          sdk = "${android.androidsdk}/libexec/android-sdk";
          # CI runs Temurin 17; Gradle 8.9 stops on JDK 23 and newer. A full JDK, with jlink.
          jdk = pkgs.jdk17;
          # CI's Python. The tools still run from tools/venv, which is created from this one.
          python = pkgs.python312;
        in
        {
          default = pkgs.mkShell {
            packages = [ jdk python android.androidsdk pkgs.git ];

            JAVA_HOME = jdk.home;
            ANDROID_HOME = sdk;
            ANDROID_SDK_ROOT = sdk;

            shellHook = ''
              # Paths below are from the repo root, whichever folder `nix develop` ran in.
              root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)

              # build-and-install.sh writes ANDROID_HOME into local.properties when that file is
              # missing, and Gradle prefers it over ANDROID_HOME. After `nix flake update` the
              # recorded store path is a stale SDK, so point any such file at this shell's SDK.
              for f in "$root"/launcher/local.properties "$root"/addons/*/local.properties; do
                [ -f "$f" ] || continue
                if grep -q '^sdk\.dir=/nix/store/' "$f" && ! grep -qxF "sdk.dir=$ANDROID_HOME" "$f"; then
                  sed -i.bak "s|^sdk\.dir=/nix/store/.*|sdk.dir=$ANDROID_HOME|" "$f" && rm -f "$f.bak"
                fi
              done

              # The scripts run tools/venv/bin/python. A venv made from an older shell's Python
              # stops working once that Python leaves the store.
              # On stderr, so `nix develop -c <command>` output stays clean.
              if ! "$root"/tools/venv/bin/python -c "" 2>/dev/null; then
                echo "tools/venv is missing or broken. From the repo root, create it with:" >&2
                echo "  rm -rf tools/venv && python3 -m venv tools/venv && tools/venv/bin/pip install -r tools/requirements.txt" >&2
              fi
              unset root f
            '';
          };
        });
    };
}
