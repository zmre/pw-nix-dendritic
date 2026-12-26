{inputs, ...}: let
  # Tailscale identity allowed to log in to avalon's Rex login server as pwalsh.
  tailscaleLogin = "tailscale:zmre@github";
in {
  # Rex (superlogical.com/rex): native terminal + multiplexer with persistent
  # server-side sessions. Remote access is over Tailscale only -- no sshd needed.
  #
  # The flake ships a prebuilt (unfree) CLI for linux + aarch64-darwin and
  # allows its own unfree license internally. Channel URL resolves to an
  # immutable per-release URL in flake.lock; bump with `nix flake update rex`.
  flake-file.inputs.rex = {
    url = "https://pkgs.superlogical.com/rex/nix/preview.tar.gz";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # CLI, xterm-rex terminfo in ~/.terminfo, and the ssh guard (a Match block
  # included from ~/.ssh/config that stops TERM=xterm-rex leaking to remote
  # hosts). The guard rides on programs.ssh.enable from network.nix.
  # services.rex (personal user server) is Linux-only and stays off: the Mac
  # app runs its own server, and avalon uses the system login server below.
  flake.modules.homeManager.rex = {
    config,
    lib,
    ...
  }: {
    imports = [inputs.rex.homeManagerModules.default];
    programs.rex.enable = true;
    # Keybindings + floating popup presets (lazygit, nvim, tuicr, yazi, btop).
    programs.rex.config = ../../dotfiles/rex/init.lua;

    # Push a changed init.lua into the running server on switch. onChange only
    # fires when the file's contents differ from the previous generation.
    # --autostart=false: never spawn a server from activation just to reload
    # it. Failure is non-fatal -- no local server (avalon's per-account login
    # servers, a Mac with Rex quit) just means it reads the file at next start.
    xdg.configFile."rex/init.lua".onChange = lib.mkIf (config.programs.rex.package != null) ''
      ${config.programs.rex.package}/bin/rex --autostart=false --timeout 5s config reload >/dev/null 2>&1 \
        && echo "rex: reloaded init.lua" \
        || echo "rex: no running server to reload; init.lua applies at next start"
    '';
  };

  # The Mac GUI app isn't in the flake (the App Store listing is the iPad
  # build), so package the signed DMG directly. The bundle must stay
  # byte-identical or its code signature breaks, hence dontFixup.
  #
  # Tailscale on the Mac: Rex.app > Settings > Server > "Serve over Tailscale".
  # The app embeds its own tsnet node, so nothing to configure here.
  #
  # To update: grab the new versioned URL that
  # https://blob.superlogical.com/download/rex-app/preview/latest.dmg redirects
  # to, then `nix store prefetch-file <url>` for the hash.
  flake.darwinModules.rex = {
    pkgs,
    lib,
    ...
  }: let
    rex-app = pkgs.stdenvNoCC.mkDerivation rec {
      pname = "rex-app";
      version = "1.0.2-2512";
      src = pkgs.fetchurl {
        url = "https://dl.superlogical.com/public/rex-app/preview/Rex-${version}.dmg";
        #hash = lib.fakeHash;
        hash = "sha256-Y67ClBuszkh9XfJTiH6ZuEDyJC2UDlITWSDtx5mK8ig=";
      };
      # HFS+ dmg; 7zz unpacks it without hdiutil (unavailable in the sandbox).
      # -snld: the dmg carries an Applications -> /Applications symlink.
      nativeBuildInputs = [pkgs._7zz];
      unpackPhase = ''
        runHook preUnpack
        7zz x -snld "$src"
        runHook postUnpack
      '';
      sourceRoot = "Rex";
      dontConfigure = true;
      dontBuild = true;
      dontFixup = true;
      installPhase = ''
        runHook preInstall
        mkdir -p "$out/Applications"
        cp -R Rex.app "$out/Applications/"
        runHook postInstall
      '';
      meta = {
        description = "Rex terminal and multiplexer (macOS app)";
        homepage = "https://www.superlogical.com/rex";
        license = pkgs.lib.licenses.unfree;
        sourceProvenance = [pkgs.lib.sourceTypes.binaryNativeCode];
        platforms = ["aarch64-darwin"];
      };
    };
  in {
    environment.systemPackages = [rex-app];
    # Sparkle self-update can't write into the read-only store copy; updates
    # come from bumping the derivation above.
    system.defaults.CustomUserPreferences."com.superlogical.rex".SUEnableAutomaticChecks = false;
  };

  # Login server: one root process identifies callers via the host's
  # tailscaled, maps them to OS accounts, and runs a per-account Rex server as
  # that account. Exposed through Tailscale Serve on avalon's own MagicDNS name
  # (HTTPS port 7297, so Caddy keeps 443). Connect with:
  #   rex -S avalon ls      (or Rex.app > Add Remote Host... > avalon)
  flake.nixosModules.rex = {
    imports = [inputs.rex.nixosModules.default];
    services.rex.loginServer = {
      enable = true;
      socketActivation = true;
      accounts.pwalsh.principals = [tailscaleLogin];
      defaults.${tailscaleLogin} = "pwalsh";
      tailscaleServe.enable = true;
    };
  };
}
