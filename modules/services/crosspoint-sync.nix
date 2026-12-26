{inputs, ...}: {
  # Self-hosted CrossPoint Sync: KOSync-compatible reading progress server for
  # e-readers, with a connector that syncs positions with Audiobookshelf.
  #
  # Reader sync server URL: https://192.168.37.10:8094 (server type CrossPoint)
  # Web app (link Audiobookshelf here): https://avalon.<tailnet>:8094/app/
  #   Audiobookshelf server URL to enter there: http://127.0.0.1:7999
  flake-file.inputs.crosspoint-sync = {
    url = "github:crosspoint-reader/crosspoint-sync";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.flake-utils.follows = "flake-utils";
  };

  flake.nixosModules.crosspoint-sync = {
    config,
    pkgs,
    ...
  }: let
    internalPort = 7094;
    remotePort = 8094;
    # See opds-abs.nix: readers connect by IP, not by tailnet name.
    lanAddress = "192.168.37.10";

    keyDir = "/var/lib/crosspoint-sync-key";
    keyFile = "${keyDir}/token-enc-key";

    # Upstream's nix package leaves out the web app, which is where services
    # such as Audiobookshelf get linked. Mirrors the "web" Dockerfile stage.
    webApp = pkgs.buildNpmPackage {
      pname = "crosspoint-sync-web";
      version = inputs.crosspoint-sync.shortRev or "git";
      src = "${inputs.crosspoint-sync}/app";
      npmDeps = pkgs.importNpmLock {
        npmRoot = "${inputs.crosspoint-sync}/app";
        # The lock file says git+ssh, which needs an SSH key at eval time and
        # so breaks `sudo nixos-rebuild`.
        fetcherOpts."node_modules/@sosweetham/tauri-plugin-system-components-api".url = "https://github.com/itsthisjustin/tauri-plugin-system-components.git";
      };
      npmConfigHook = pkgs.importNpmLock.npmConfigHook;
      npmFlags = ["--ignore-scripts"];
      # That git dependency compiles itself in an npm "prepare" script, which
      # doesn't run here (and is linked read-only from the store), so copy it
      # and transpile its single source file instead.
      preBuild = ''
        dep=node_modules/@sosweetham/tauri-plugin-system-components-api
        cp -rL --no-preserve=mode $dep dep-copy && rm -r $dep && mv dep-copy $dep
        node_modules/.bin/esbuild $dep/guest-js/index.ts --outfile=$dep/dist-js/index.js
      '';
      installPhase = ''
        runHook preInstall
        cp -r dist $out
        runHook postInstall
      '';
    };

    proxyConfig = ''
      encode {
        zstd
        gzip
        minimum_length 1024
      }
      reverse_proxy http://127.0.0.1:${toString internalPort}
    '';
  in {
    imports = [inputs.crosspoint-sync.nixosModules.crosspoint-sync];

    services.crosspoint-sync = {
      enable = true;
      port = internalPort;
      # Needed to create accounts. Set to false once everyone has signed up.
      registration = false;
      tokenEncryptionKeyFile = keyFile;
    };

    systemd.services.crosspoint-sync = {
      requires = ["crosspoint-sync-key.service"];
      after = ["crosspoint-sync-key.service" "network.target"];
      environment = {
        # Loopback only, so Caddy is the sole way in and TRUST_PROXY is safe.
        LISTEN_ADDRESS = "127.0.0.1";
        TRUST_PROXY = "true";
        WEB_APP_DIR = "${webApp}";
      };
    };

    # Encrypts saved service logins. Generated once; if it is lost or changed,
    # linked services have to be linked again.
    systemd.services.crosspoint-sync-key = {
      description = "Generate the CrossPoint Sync encryption key";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        StateDirectory = "crosspoint-sync-key";
        StateDirectoryMode = "0700";
        UMask = "0077";
      };
      script = ''
        if [ ! -s ${keyFile} ]; then
          ${pkgs.openssl}/bin/openssl rand -hex 32 > ${keyFile}.tmp
          mv ${keyFile}.tmp ${keyFile}
        fi
      '';
    };

    networking.firewall.allowedTCPPorts = [remotePort];
    services.caddy.virtualHosts = {
      "${config.networking.hostName}.${config.networking.domain}:${toString remotePort}" = {
        listenAddresses = ["0.0.0.0"];
        extraConfig = ''
          tls {
            get_certificate tailscale
          }
          ${proxyConfig}
        '';
      };
      # Self-signed: CrossPoint firmware encrypts but doesn't verify certs.
      "https://${lanAddress}:${toString remotePort}" = {
        listenAddresses = ["0.0.0.0"];
        extraConfig = ''
          tls internal
          ${proxyConfig}
        '';
      };
    };
  };
}
