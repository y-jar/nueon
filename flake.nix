{
  description = "nueon — conlang editor and creation app";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";

  outputs = {
    self,
    nixpkgs,
  }: let
    system = "x86_64-linux";
    pkgs = import nixpkgs {inherit system;};

    # The published release that `nueon-bin` fetches (version, url, hash).
    # Refreshed by `nix run .#update -- hash`; see docs/RELEASING.md.
    release = import ./nix/release.nix;

    tauriLibs = with pkgs; [
      webkitgtk_4_1
      gtk3
      libsoup_3
      librsvg
      gdk-pixbuf
      glib
      cairo
      pango
      harfbuzz
      openssl
    ];
    guiLibs = with pkgs; [
      libGL
      libxkbcommon
      wayland
      libx11
      libxcursor
      libxi
      libxrandr
      fontconfig
      freetype
    ];
    runtimeLibs = tauriLibs ++ guiLibs;

    # The Vite/Svelte frontend, built with a lockfile-pinned npm closure.
    frontend = pkgs.buildNpmPackage {
      pname = "nueon-frontend";
      version = "26.10.16";
      src = ./.;
      # Node 22 to match the dev shell and CI (the nixpkgs default drifts).
      nodejs = pkgs.nodejs_22;
      npmDepsHash = "sha256-6tQaahX4BSeBjp1nrfstv2zjqrI0ajIuhmJiXYrfktI=";
      npmBuildScript = "build";
      installPhase = ''
        runHook preInstall
        mkdir -p $out
        cp -r dist/. $out/
        runHook postInstall
      '';
    };
  in {
    packages.${system} = {
      default = pkgs.rustPlatform.buildRustPackage {
        pname = "nueon";
        version = "26.10.16";
        src = ./.;
        cargoLock.lockFile = ./Cargo.lock;

        # Build the Tauri app with the production `custom-protocol` feature so
        # `generate_context!` embeds the built frontend instead of pointing at
        # the Vite dev server (http://localhost:1420).
        cargoBuildFlags = [
          "-p"
          "nueon-tauri"
          "--features"
          "custom-protocol"
        ];

        nativeBuildInputs = with pkgs; [
          pkg-config
          wrapGAppsHook3
          autoPatchelfHook
        ];
        buildInputs = runtimeLibs;

        doCheck = false;

        # Tauri embeds the built frontend from `../dist` at compile time.
        preBuild = ''
          cp -r ${frontend} dist
        '';

        installPhase = ''
          runHook preInstall
          install -Dm755 \
            "$(find target -type f -name nueon -path '*/release/nueon' -print -quit)" \
            $out/bin/nueon

          install -Dm644 ${./packaging/nueon.desktop} \
            $out/share/applications/nueon.desktop

          install -Dm644 src-tauri/icons/32x32.png \
            $out/share/icons/hicolor/32x32/apps/nueon.png
          install -Dm644 src-tauri/icons/48x48.png \
            $out/share/icons/hicolor/48x48/apps/nueon.png
          install -Dm644 src-tauri/icons/64x64.png \
            $out/share/icons/hicolor/64x64/apps/nueon.png
          install -Dm644 src-tauri/icons/128x128.png \
            $out/share/icons/hicolor/128x128/apps/nueon.png
          install -Dm644 src-tauri/icons/icon.png \
            $out/share/icons/hicolor/256x256/apps/nueon.png

          runHook postInstall
        '';

        # Bake Wayland-safe WebKit flags into the wrapper.
        preFixup = ''
          gappsWrapperArgs+=(
            --set WEBKIT_DISABLE_DMABUF_RENDERER 1
            --set WEBKIT_DISABLE_COMPOSITING_MODE 1
          )
        '';
      };

      # Precompiled binary fetched from a GitHub release .deb and patched for
      # Nix. Its version, URL and hash live in nix/release.nix, which
      # `nix run .#update -- hash` rewrites after a release is published (so
      # remote users of this flake never hit a hash mismatch). That file may
      # trail the source version until the next release is published.
      #
      # `npmDepsHash` (frontend, further up) is separate: it only changes when
      # package-lock.json does — take the SRI hash the failing build prints.
      nueon-bin = pkgs.stdenv.mkDerivation {
        pname = "nueon-bin";
        inherit (release) version;
        src = pkgs.fetchurl {
          inherit (release) url hash;
        };
        nativeBuildInputs = with pkgs; [
          dpkg
          wrapGAppsHook3
          autoPatchelfHook
          makeWrapper
        ];
        buildInputs = runtimeLibs;
        unpackPhase = ''
          runHook preUnpack
          dpkg-deb -x $src .
          runHook postUnpack
        '';
        installPhase = ''
          runHook preInstall
          mkdir -p $out
          cp -r usr/. $out/
          # Same Wayland-safe WebKit flags as the source build.
          wrapProgram $out/bin/nueon \
            --set WEBKIT_DISABLE_DMABUF_RENDERER 1 \
            --set WEBKIT_DISABLE_COMPOSITING_MODE 1
          runHook postInstall
        '';
      };
    };

    # `nix run .#update -- tag|hash|help` — release helpers (tag bumps the
    # version files, hash refreshes nix/release.nix). `nix run .#help` prints
    # the guide. Neither commits, tags or pushes.
    apps.${system} = let
      runtimeInputs = with pkgs; [curl nix coreutils gnused gawk gnugrep git];
      helpText = pkgs.writeText "nueon-help.txt" (builtins.readFile ./nix/help.txt);
      update = pkgs.writeShellApplication {
        name = "update";
        inherit runtimeInputs;
        text = ''
          export UPDATE_TAG_SCRIPT=${./nix/update-tag.sh}
          export UPDATE_HASH_SCRIPT=${./nix/update-hash.sh}
          export HELP_TEXT=${helpText}
          ${builtins.readFile ./nix/update.sh}
        '';
      };
      help = pkgs.writeShellApplication {
        name = "help";
        text = "cat ${helpText}";
      };
    in {
      update = {
        type = "app";
        program = "${update}/bin/update";
      };
      help = {
        type = "app";
        program = "${help}/bin/help";
      };
    };

    # Single source of truth: shell.nix defines the dev environment, tools,
    # and `loom-*` commands (also reachable through short aliases in-shell).
    devShells.${system}.default = import ./shell.nix {inherit pkgs;};
  };
}
