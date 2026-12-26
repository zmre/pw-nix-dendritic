{inputs, ...}: {
  # OPDS catalog in front of Audiobookshelf (which has no OPDS support itself),
  # so e-readers can browse and download the ebooks in the ABS library. Log in
  # with ordinary Audiobookshelf credentials.
  #
  # Reader URL: https://192.168.37.10:8093/opds
  #
  # Upstream only ships a Docker image; it is a small Python app, so run it
  # straight from source against nixpkgs' python packages.
  flake-file.inputs.opds-abs-src = {
    url = "github:Jacob-Lasky/OPDS-ABS";
    flake = false;
  };

  flake.nixosModules.opds-abs = {
    config,
    pkgs,
    ...
  }: let
    internalPort = 7093;
    remotePort = 8093;
    # E-readers can't join the tailnet or resolve its names, so they connect by
    # IP. Works on the LAN and, via avalon's advertised subnet route, from
    # behind a travel router running Tailscale.
    lanAddress = "192.168.37.10";
    absUrl = "http://127.0.0.1:${toString config.services.audiobookshelf.port}";

    python = pkgs.python3.withPackages (ps: with ps; [aiohttp fastapi jinja2 lxml uvicorn]);

    # Upstream's run.py hardcodes 0.0.0.0:8000; same settings, loopback only.
    launcher = pkgs.writeText "opds-abs-run.py" ''
      import uvicorn
      from opds_abs.utils.logging_utils import configure_logging

      configure_logging()
      uvicorn.run(
          "opds_abs.main:app",
          host="127.0.0.1",
          port=${toString internalPort},
          proxy_headers=False,
          access_log=False,
          log_config=None,
      )
    '';

    proxyConfig = ''
      encode {
        zstd
        gzip
        minimum_length 1024
      }
      # Feeds link covers at the ABS API; expose only those images here.
      @images path_regexp ^/api/(items/[^/]+/cover|authors/[^/]+/image)$
      reverse_proxy @images ${absUrl}
      reverse_proxy http://127.0.0.1:${toString internalPort}
    '';
  in {
    systemd.services.opds-abs = {
      description = "OPDS catalog for Audiobookshelf";
      wantedBy = ["multi-user.target"];
      after = ["network.target" "audiobookshelf.service"];
      wants = ["audiobookshelf.service"];
      environment = {
        PYTHONPATH = "${inputs.opds-abs-src}";
        PYTHONDONTWRITEBYTECODE = "1";
        PYTHONUNBUFFERED = "1";
        AUDIOBOOKSHELF_INTERNAL_URL = absUrl;
        AUDIOBOOKSHELF_EXTERNAL_URL = "https://${lanAddress}:${toString remotePort}";
        API_KEY_AUTH_ENABLED = "false";
        CACHE_FILE_PATH = "/var/cache/opds-abs/cache.pkl";
        FORWARDED_ALLOW_IPS = "127.0.0.1";
        OPDS_LOG_FORMAT = "plain";
      };
      serviceConfig = {
        ExecStart = "${python}/bin/python ${launcher}";
        # static/ and templates/ are looked up relative to the source root
        WorkingDirectory = "${inputs.opds-abs-src}";
        Restart = "on-failure";
        DynamicUser = true;
        CacheDirectory = "opds-abs";
        CacheDirectoryMode = "0700";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
        CapabilityBoundingSet = "";
      };
    };

    networking.firewall.allowedTCPPorts = [remotePort];
    services.caddy = {
      # Don't try to add Caddy's internal CA to the system trust store.
      globalConfig = "skip_install_trust";
      virtualHosts."${config.networking.hostName}.${config.networking.domain}:${toString remotePort}" = {
        listenAddresses = ["0.0.0.0"];
        extraConfig = ''
          tls {
            get_certificate tailscale
          }
          ${proxyConfig}
        '';
      };
      # Self-signed: CrossPoint firmware encrypts but doesn't verify certs.
      virtualHosts."https://${lanAddress}:${toString remotePort}" = {
        listenAddresses = ["0.0.0.0"];
        extraConfig = ''
          tls internal
          ${proxyConfig}
        '';
      };
    };
  };
}
