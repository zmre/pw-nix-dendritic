{
  # Tuned llama.cpp builds for the Strix Halo iGPU (Radeon 8060S, gfx1151).
  #
  # nixpkgs builds llama-cpp-rocm without rocWMMA flash-attention and without
  # hipBLASLt -- the two biggest prompt-processing accelerators on gfx1151.
  # Community benchmarks (https://llm-tracker.info/_TOORG/Strix-Halo): plain
  # HIP pp512 ~349 t/s vs ~986 t/s with rocWMMA+FA+hipBLASLt (Vulkan+FA ~884).
  #
  # Restricting rocmGpuTargets to gfx1151 plus these flags only rebuilds
  # llama.cpp itself (~minutes); all rocmPackages remain binary-cache hits.
  #
  # Fallback if this override ever breaks with a nixpkgs bump:
  # github:hellas-ai/nix-strix-halo maintains a pkgs.llamacpp-rocm.gfx1151
  # overlay with the same optimizations.
  # Benchmarks on avalon (Qwen3.6-27B Q4_K_M, 2026-07-06, llama.cpp b9842):
  #   rocm-strix:  pp512 290 t/s | pp4096 259 t/s | tg128 11.8 t/s
  #   vulkan-radv: pp512 313 t/s | pp4096 286 t/s | tg128 12.7 t/s  <- winner
  #
  # Source comes from nixpkgs (>= 1.2.0 / b13368, which has everything the
  # router's models need). If nixpkgs lags behind a new model arch again, see
  # this file's git history before 2026-12-26 for how to pin an upstream tag.
  flake.nixosModules.llamacpp-packages = _: let
    # Laid out like shaderc's utils/git-sync-deps would.
    shadercSources = pkgs:
      pkgs.runCommand "llama-cpp-shaderc-sources" {} ''
        cp -r --no-preserve=mode ${pkgs.shaderc.src} $out
        ln -s ${pkgs.glslang.src} $out/third_party/glslang
        ln -s ${pkgs.spirv-tools.src} $out/third_party/spirv-tools
        ln -s ${pkgs.spirv-headers.src} $out/third_party/spirv-headers
      '';
  in {
    nixpkgs.overlays = [
      (final: prev: {
        # Pure Vulkan build. Needed because avalon sets
        # nixpkgs.config.rocmSupport = true (hardware-options.nix), which
        # leaks into pkgs.llama-cpp-vulkan and compiles the HIP backend in
        # too -- llama.cpp then sees the same iGPU as two devices. Disabling
        # rocmSupport also matches Hydra's cached llama-cpp-vulkan build.
        llama-cpp-vulkan-strix =
          (prev.llama-cpp.override {
            vulkanSupport = true;
            rocmSupport = false;
          }).overrideAttrs (old: {
            # llama.cpp 1.2.0 builds shaderc itself and tries to download the
            # sources, which the sandbox blocks (NixOS/nixpkgs#607336). Same
            # fix as NixOS/nixpkgs#605331; drop nativeBuildInputs, cmakeFlags
            # and shadercSources once that is in our nixpkgs.
            nativeBuildInputs = (old.nativeBuildInputs or []) ++ [final.python3];
            cmakeFlags =
              (old.cmakeFlags or [])
              ++ ["-DGGML_VULKAN_SHADERC_SOURCE_DIR=${shadercSources final}"];
            # Qwen3.8-Flash-Next (qwen4exp) MTP speculative decoding aborts at
            # load (ggml-org/llama.cpp#30860, open as of 2026-12-26 / 1.2.0;
            # patch still applies). Remove once upstream has the fix.
            patches = (old.patches or []) ++ [./patches/llamacpp-qwen4exp-mtp-kpool.patch];
          });

        # Note: pkgs.llama-cpp-rocm is a thin wrapper whose .override only
        # accepts `llama-cpp`, so override the base package directly.
        llama-cpp-rocm-strix =
          (prev.llama-cpp.override {
            rocmSupport = true;
            rocmGpuTargets = ["gfx1151"];
          }).overrideAttrs (old: {
            cmakeFlags =
              (old.cmakeFlags or [])
              ++ [
                # rocWMMA-accelerated flash attention (large prompt-processing win)
                "-DGGML_HIP_ROCWMMA_FATTN=ON"
                # The raw HIP compiler (CMAKE_HIP_COMPILER=hipClang) bypasses the
                # cc-wrapper, so buildInputs include paths don't reach it; point
                # it at the rocWMMA headers directly. No spaces allowed here:
                # cmakeFlags is whitespace-split by the generic builder.
                "-DCMAKE_HIP_FLAGS=-I${final.rocmPackages.rocwmma}/include"
              ];
            buildInputs =
              (old.buildInputs or [])
              ++ [
                final.rocmPackages.rocwmma
                # rocBLAS can dispatch GEMMs to hipBLASLt at runtime when
                # ROCBLAS_USE_HIPBLASLT=1 is set (see llamacpp-qwen36.nix)
                final.rocmPackages.hipblaslt
              ];
          });
      })
    ];
  };
}
