{inputs, ...}: {
  # build123d isn't in nixpkgs, so build it from the lockfile in dotfiles/build123d.
  # To upgrade: nix run nixpkgs#uv -- lock --upgrade --project dotfiles/build123d
  flake-file.inputs = {
    pyproject-nix = {
      url = "github:pyproject-nix/pyproject.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    uv2nix = {
      url = "github:pyproject-nix/uv2nix";
      inputs.pyproject-nix.follows = "pyproject-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  flake.darwinModules."3dprint" = {
    homebrew.casks = [
      "autodesk-fusion" # parametric CAD; installs itself into ~/Applications
      "snapmaker-luban" # slicer/laser/CNC for Snapmaker Original, A-series, Artisan, J1
      "snapmaker-orca" # Snapmaker's OrcaSlicer fork
    ];
  };

  flake.modules.homeManager."3dprint" = {
    pkgs,
    lib,
    ...
  }: let
    workspace = inputs.uv2nix.lib.workspace.loadWorkspace {
      workspaceRoot = ../../../dotfiles/build123d;
    };
    pythonSet =
      (pkgs.callPackage inputs.pyproject-nix.build.packages {
        python = pkgs.python313;
      })
      .overrideScope (workspace.mkPyprojectOverlay {sourcePreference = "wheel";});
    build123dEnv = pythonSet.mkVirtualEnv "build123d-env" {build123d = [];};

    # Python with build123d available, under its own name so it doesn't shadow python3.
    build123d-python = pkgs.writeShellScriptBin "build123d-python" ''
      unset PYTHONPATH PYTHONHOME
      exec ${lib.getExe' build123dEnv "python"} "$@"
    '';
  in {
    home.packages = with pkgs; [
      # Code-driven CAD. The last stable release is 2021.01 and its brew cask is
      # disabled; unstable has the much faster Manifold renderer.
      openscad-unstable
      openscad-lsp # language server for .scad files
      build123d-python # python CAD with fillets and STEP export
      stable.f3d # fast viewer for stl, 3mf, step, etc.; 2026-12-27: unstable vtk deps fail to build on darwin
      meshlab # inspect and repair meshes
    ];
  };
}
