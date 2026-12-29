{
  flake.darwinModules.virtualization = {pkgs, ...}: {
    environment.systemPackages = [pkgs.container]; # macos native vm
    #homebrew.casks = ["container"]; # macos native vm
  };

  flake.nixosModules.virtualization = {pkgs, ...}: {
    virtualisation.docker = {
      enable = false;
      autoPrune.enable = true;
      autoPrune.dates = "weekly";
      # Don't start on boot; but it will start on-demand
      enableOnBoot = true;
    };

    virtualisation.oci-containers.backend = "podman"; # or docker
    virtualisation.podman = {
      enable = pkgs.stdenv.hostPlatform.isLinux;
      autoPrune.enable = true;
      dockerCompat = true;
    };
    virtualisation.libvirtd = {
      enable = true;
      onBoot = "start";
      qemu.package = pkgs.qemu_kvm;
    };
  };

  flake.modules.homeManager.virtualization = {
    pkgs,
    lib,
    ...
  }: {
    home.packages = with pkgs;
      [
        stable.colima # 2026-12-27: unstable gfxstream dep fails to compile on darwin
        #docker
      ]
      ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
        podman
        toolbox
      ];
  };
}
