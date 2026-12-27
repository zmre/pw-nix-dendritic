{
  flake.modules.homeManager.calibre-web = {
    programs.calibre.enable = true;
  };
  flake.nixosModules.calibre-web = {config, ...}: let
    internalPort = 7082;
    remotePort = 8083;
  in {
    nixpkgs.overlays = [
      (final: _prev: {
        # calibre-web's python deps keep breaking on unstable (as of
        # 2026-12-26: flask-dance, flask-principal, comicapi), so take it from
        # stable. TODO: try unstable again on a later update.
        inherit (final.stable) calibre-web;
        # Pin the desktop calibre (used by programs.calibre AND by the
        # calibre-web service's book-conversion pre-start) to the stable
        # branch.  Unstable calibre 9.11 pulls piper-tts -> torch, and on
        # avalon (nixpkgs.config.rocmSupport = true) that torch is ROCm-enabled,
        # forcing a from-source build of aotriton (huge, hangs the rebuild).
        # pkgs.stable is imported without rocmSupport, so its torch is CPU-only
        # and Hydra-cached -> no aotriton build.  final.stable is used (not prev)
        # so it resolves regardless of overlay ordering.
        # TODO: drop once nixpkgs no longer defaults calibre to ROCm torch.
        inherit (final.stable) calibre;
      })
    ];

    services.calibre-web = {
      enable = true;
      listen.port = internalPort;
      # allow local net devices without tailscale to connect
      listen.ip = "0.0.0.0";
      options = {
        # calibreLibrary = "/var/lib/calibre-web/db";
        enableBookConversion = true;
        enableBookUploading = true;
      };
    };
    networking.firewall.allowedTCPPorts = [remotePort];
    services.caddy.virtualHosts."${config.networking.hostName}.${config.networking.domain}:${builtins.toString remotePort}" = {
      listenAddresses = ["0.0.0.0"];
      extraConfig = ''
        tls {
          get_certificate tailscale
        }
        encode {
          zstd
          gzip
          minimum_length 1024
        }
        reverse_proxy http://127.0.0.1:${builtins.toString internalPort} {
          header_up Host {http.request.host}

          transport http {
            versions 1.1
          }
        }
        request_body {
          max_size 10GB
        }
      '';
    };
  };
}
