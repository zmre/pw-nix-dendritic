{inputs, ...}: {
  flake.nixosModules.llamacpp-gemma = {
    pkgs,
    config,
    ...
  }: let
    inherit (config.hardware) gpu;
    backend = "vulkan";
    llamacppPkg =
      if gpu != "rocm"
      then pkgs.llama-cpp
      else if backend == "vulkan"
      then pkgs.llama-cpp-vulkan-strix
      else pkgs.llama-cpp-rocm-strix;
  in {
    environment.systemPackages = [llamacppPkg];
    services.llama-cpp = {
      enable = true;
      package = llamacppPkg;
      openFirewall = false;
      settings = {
        host = "127.0.0.1";
        port = 8081; # cuz glance is on 8080
        "verbose" = true;
        "log-file" = "/tmp/llama-server.log";
        # Never co-load two models: Flash-Next alone is ~90 GB of the 128 GB
        # unified memory. Requesting another model unloads the current one.
        "models-max" = 1;
        models-preset = (pkgs.formats.ini {}).generate "models-preset.ini" {
          # note some other ways to specify models and names:
          #           hf-repo = "unsloth/Qwen3-Coder-Next-GGUF";
          #           hf-file = "Qwen3-Coder-Next-UD-Q4_K_XL.gguf";
          #           alias = "unsloth/Qwen3-Coder-Next";
          "gemma4-26b-a4b-q8" = {
            model = "/var/lib/models/gemma-4-26B-A4B-it-Q8_0.gguf";
            alias = "gemma4-26b-a4b-q8";
            "gpu-layers" = 999; # 999 = as many as possible
            "ctx-size" = 262144;
            "load-mode" = "none"; # was no-mmap (removed upstream); mmap'd pages kill ROCm perf on Strix Halo (2X+)
            "flash-attn" = "on"; # explicit; auto already enables it but be sure
            "batch-size" = 512;
            "ubatch-size" = 512;
          };
          "gemma4-26b-a4b-q4-summaries" = {
            hf-repo = "unsloth/gemma-4-26B-A4B-it-GGUF";
            hf-file = "gemma-4-26B-A4B-it-UD-Q4_K_M.gguf";
            "gpu-layers" = 999; # 999 = as many as possible
            "reasoning" = "off";
            "ctx-size" = 65536;
            "load-mode" = "none"; # was no-mmap (removed upstream); mmap'd pages kill ROCm perf on Strix Halo (2X+)
            "flash-attn" = "on"; # explicit; auto already enables it but be sure
            "batch-size" = 512;
            "ubatch-size" = 512;
            "n-predict" = 1024; # bound output; default -1 is unbounded
            "cache-type-k" = "q8_0";
            "cache-type-v" = "q8_0";
            "temp" = 0.7; # Gemma 4's baked-in default is 1.0
            "top-k" = 40;
            "top-p" = 0.95;
            "min-p" = 0.05;
            "repeat-penalty" = 1.05;
          };
          # Gemma 4 31B dense, QAT checkpoint (google/...-qat-q4_0-unquantized)
          # as Unsloth's UD-Q4_K_XL: 96.67% top-1 vs BF16 where Google's own
          # Q4_0 GGUF gets 87.91%, and it is the only quant Unsloth ships for
          # QAT (higher precisions scored worse). 17.3 GB.
          # Downloaded by hand (not managed by Nix):
          #   hf download unsloth/gemma-4-31B-it-qat-GGUF \
          #     gemma-4-31B-it-qat-UD-Q4_K_XL.gguf mtp-gemma-4-31B-it.gguf \
          #     mmproj-BF16.gguf --local-dir /var/lib/models/gemma-4-31b-qat
          # MTP drafter is the "smart Q4_0" (0.28 GB, gemma4-assistant arch);
          # it shares the target's KV cache. Unsloth suggests n-max 4.
          "gemma4-31b-qat-ud-q4" = {
            model = "/var/lib/models/gemma-4-31b-qat/gemma-4-31B-it-qat-UD-Q4_K_XL.gguf";
            mmproj = "/var/lib/models/gemma-4-31b-qat/mmproj-BF16.gguf";
            "spec-draft-model" = "/var/lib/models/gemma-4-31b-qat/mtp-gemma-4-31B-it.gguf";
            "spec-type" = "draft-mtp";
            "spec-draft-n-max" = 4;
            "gpu-layers" = 999; # 999 = as many as possible
            "ctx-size" = 262144; # model max
            "load-mode" = "none"; # was no-mmap (removed upstream); mmap'd pages kill ROCm perf on Strix Halo (2X+)
            "flash-attn" = "on"; # explicit; auto already enables it but be sure
            "batch-size" = 512;
            "ubatch-size" = 512;
            "n-predict" = 32768; # this is output-length
            # Google/Unsloth recommended sampling
            "temp" = 1.0;
            "top-p" = 0.95;
            "top-k" = 64;
          };
          "qwen36-27b-q4" = {
            model = "/var/lib/models/Qwen3.6-27B-Q4_K_M.gguf";
            "gpu-layers" = 999; # 999 = as many as possible
            "ctx-size" = 262144;
            "load-mode" = "none"; # was no-mmap (removed upstream); mmap'd pages kill ROCm perf on Strix Halo (2X+)
            "flash-attn" = "on"; # explicit; auto already enables it but be sure
            "batch-size" = 512;
            "ubatch-size" = 512;
            # Halve the 16 GiB KV cache at full context if memory gets tight:
            #"cache-type-k" = "q8_0";
            #"cache-type-v" = "q8_0";
            "presence-penalty" = 0.2;
            "n-predict" = 32768; # this is output-length
            "temp" = 0.6;
            "top-p" = 0.95;
            "top-k" = 20;
            "min-p" = 0.00;
          };
          "qwen36-35b-a3b-q4" = {
            hf-repo = "unsloth/Qwen3.6-35B-A3B-GGUF";
            hf-file = "Qwen3.6-35B-A3B-UD-Q4_K_M.gguf";
            "gpu-layers" = 999; # 999 = as many as possible
            "ctx-size" = 262144;
            "load-mode" = "none"; # was no-mmap (removed upstream); mmap'd pages kill ROCm perf on Strix Halo (2X+)
            "flash-attn" = "on"; # explicit; auto already enables it but be sure
            "batch-size" = 512;
            "ubatch-size" = 512;
            # Halve the 16 GiB KV cache at full context if memory gets tight:
            #"cache-type-k" = "q8_0";
            #"cache-type-v" = "q8_0";
            "presence-penalty" = 0.2;
            "n-predict" = 32768; # this is output-length
            "temp" = 0.6;
            "top-p" = 0.95;
            "top-k" = 20;
            "min-p" = 0.00;
          };
          "qwen38-27b-q8" = {
            hf-repo = "unsloth/Qwen3.8-27B-GGUF";
            hf-file = "Qwen3.8-27B-Q8_0.gguf";
            "gpu-layers" = 999; # 999 = as many as possible
            "ctx-size" = 262144;
            "load-mode" = "none"; # was no-mmap (removed upstream); mmap'd pages kill ROCm perf on Strix Halo (2X+)
            "flash-attn" = "on"; # explicit; auto already enables it but be sure
            "batch-size" = 512;
            "ubatch-size" = 512;
            # Halve the 16 GiB KV cache at full context if memory gets tight:
            #"cache-type-k" = "q8_0";
            #"cache-type-v" = "q8_0";
            "presence-penalty" = 0.0;
            #"repetition-penalty" = 1.0;
            "n-predict" = 32768; # this is output-length
            "temp" = 1.0;
            "top-p" = 0.95;
            "top-k" = 20;
            "min-p" = 0.00;
          };
          "qwen38-27b-q4" = {
            hf-repo = "unsloth/Qwen3.8-27B-GGUF";
            hf-file = "Qwen3.8-27B-Q4_0.gguf";
            "gpu-layers" = 999; # 999 = as many as possible
            "ctx-size" = 262144;
            "load-mode" = "none"; # was no-mmap (removed upstream); mmap'd pages kill ROCm perf on Strix Halo (2X+)
            "flash-attn" = "on"; # explicit; auto already enables it but be sure
            "batch-size" = 512;
            "ubatch-size" = 512;
            # Halve the 16 GiB KV cache at full context if memory gets tight:
            #"cache-type-k" = "q8_0";
            #"cache-type-v" = "q8_0";
            "presence-penalty" = 0.0;
            #"repetition-penalty" = 1.0;
            "n-predict" = 32768; # this is output-length
            "temp" = 1.0;
            "top-p" = 0.95;
            "top-k" = 20;
            "min-p" = 0.00;
          };
          # Qwen3.8-Flash-Next (qwen4exp arch: 512-expert MoE, Gated DeltaNet
          # hybrid attention, 51B-param n-gram "engram" table). Unsloth Dynamic
          # v3.1 (2026-11-04) UD-Q4_K_XL: 92.3% top-1 vs BF16, 111 GB on disk
          # = ~82 GB weights (shards 1-3) + 28.8 GB IQ4_NL engram (shard 4).
          # Downloaded by hand (not managed by Nix); the loader finds shards
          # 2-4 from shard 1:
          #   hf download unsloth/Qwen3.8-Flash-Next-GGUF --include "UD-Q4_K_XL/*" \
          #     --include "MTP/mtp-Qwen3.8-Flash-Next-Q8_0.gguf" \
          #     --local-dir /var/lib/models/qwen3.8-flash-next
          #
          # MTP speculative decoding: the non-"shared" Q8_0 draft head (4.1 GB,
          # carries its own embeddings + LM head). The 2.8 GB "shared" head
          # needs the unsloth fork; mainline fails with "token_embd.weight not
          # found". Needs the kpool patch in llamacpp-packages.nix or the
          # draft probe aborts at load (ggml-org/llama.cpp#30860). Strix Halo
          # Vulkan reports: ~1.5-2x decode, best at n-max 3-5; MTP hurts at
          # concurrency >= 8, so this preset is single-slot.
          # Do NOT quantize the KV cache for this arch: it flips on the
          # Hadamard-rotation path that breaks the sparse-attention (QSA) code.
          "qwen38-flash-next-ud-q4" = {
            model = "/var/lib/models/qwen3.8-flash-next/UD-Q4_K_XL/Qwen3.8-Flash-Next-UD-Q4_K_XL-00001-of-00004.gguf";
            "spec-draft-model" = "/var/lib/models/qwen3.8-flash-next/MTP/mtp-Qwen3.8-Flash-Next-Q8_0.gguf";
            "spec-type" = "draft-mtp";
            "spec-draft-n-max" = 3; # sweep 2/3/5 with ~/bench; unsloth docs say 5, their README 2
            "spec-draft-p-min" = 0.0; # always draft the full n-max
            "parallel" = 1;
            "gpu-layers" = 999; # 999 = as many as possible
            "ctx-size" = 131072; # was 262144 which worked, but the system got dangerously low on mem and killed other processes
            # hybrid DeltaNet => KV cache stays small at full ctx
            # Keep the 28.8 GB engram shard mmap'd and read on demand instead of
            # pulling it resident (Unsloth guidance). Benchmark "none" vs "mmap"
            # here if tg feels slow; community saw ~2% for "none".
            "load-mode" = "mmap";
            "lazy-mode" = "on";
            "flash-attn" = "on";
            "batch-size" = 2048;
            "ubatch-size" = 1024;
            "n-predict" = 32768; # this is output-length
            # Qwen thinking-mode sampling (unsloth docs); non-thinking is
            # temp 0.7 / top-p 0.8 / presence 1.5. reasoning_effort defaults
            # to xhigh; pass chat_template_kwargs {"reasoning_effort":"medium"}
            # per request (or set "reasoning-effort" here) to trim thinking.
            "temp" = 1.0;
            "top-p" = 0.95;
            "top-k" = 20;
            "min-p" = 0.00;
            "presence-penalty" = 0.0;
          };
          # Qwen4-35B-A3B (same qwen4exp arch family as Flash-Next: 256-expert
          # MoE, Gated DeltaNet + sparse attention, 20B-param n-gram engram
          # table, 1M native ctx). Needs llama.cpp build with
          # ggml-org/llama.cpp#33626 (merged 2026-12-03). Unsloth Dynamic v3.1 UD-Q4_K_XL: 93.2% top-1
          # vs BF16, 36 GB on disk = 24.7 GB weights (shard 1) + 11.5 GB
          # IQ4_NL engram (shard 2).
          # Downloaded by hand (not managed by Nix); re-run to pick up updates,
          # hf only re-fetches files whose hash changed:
          #   hf download unsloth/Qwen4-35B-A3B-GGUF --include "UD-Q4_K_XL/*" \
          #     --include "mmproj-BF16.gguf" --local-dir /var/lib/models/qwen4-35b-a3b
          # MTP head is embedded in every quant (no separate draft file);
          # Unsloth recommends n-max 2 (acceptance 0.68, ~1.3x decode).
          # As with Flash-Next, do NOT quantize the KV cache for this arch.
          "qwen4-35b-a3b-ud-q4" = {
            model = "/var/lib/models/qwen4-35b-a3b/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf";
            mmproj = "/var/lib/models/qwen4-35b-a3b/mmproj-BF16.gguf";
            "spec-type" = "draft-mtp";
            "spec-draft-n-max" = 2;
            "gpu-layers" = 999; # 999 = as many as possible
            "ctx-size" = 262144; # model supports 1M; hybrid attention keeps the KV cache small
            # Keep the 11.5 GB engram shard on SSD, read on demand (Unsloth guidance)
            "load-mode" = "mmap";
            "lazy-mode" = "on";
            "override-tensor" = "per_layer_token_embd=CPU";
            "flash-attn" = "on";
            "batch-size" = 2048;
            "ubatch-size" = 1024;
            "n-predict" = 32768; # this is output-length
            # Qwen thinking-mode sampling; non-thinking is temp 0.7 / top-p 0.8
            # / presence 1.5. reasoning_effort defaults to high (xhigh, high,
            # low, off); pass per request to change.
            "temp" = 1.0;
            "top-p" = 0.95;
            "top-k" = 20;
            "min-p" = 0.00;
            "presence-penalty" = 0.0;
          };
          # Inkling 2 Mini (Thinking Machines, 26B looped MoE, inkling2_loop
          # arch). Needs llama.cpp build >= 12611. The repo-root Unsloth files are the mainline
          # layout (same sha256 as Mainline_Support/). ~15.7 GB.
          "inkling2-mini-ud-iq4xs" = {
            hf-repo = "unsloth/Inkling-2-Mini-GGUF";
            hf-file = "Inkling-2-Mini-UD-IQ4_XS.gguf";
            "gpu-layers" = 999; # 999 = as many as possible
            "ctx-size" = 131072; # model supports 1M; raise after checking memory
            "load-mode" = "none";
            "flash-attn" = "on";
            "batch-size" = 512;
            "ubatch-size" = 512;
            # Bound output: Inkling can loop in thinking, and reasoning-budget
            # re-arms per thinking block (ggml-org/llama.cpp#32836).
            "n-predict" = 32768;
            # Unsloth-recommended sampling
            "temp" = 1.0;
            "top-p" = 1.0;
            "top-k" = 0;
            "min-p" = 0.00;
          };
          # Tiny embedding model so the router answers /v1/embeddings
          # (used by odysseus.nix for RAG/memory). ~300 MB, 768-dim, 2k ctx.
          "embeddinggemma-300m" = {
            hf-repo = "ggml-org/embeddinggemma-300M-GGUF";
            hf-file = "embeddinggemma-300M-Q8_0.gguf";
            "embedding" = true;
            "gpu-layers" = 999;
            "ctx-size" = 2048; # model max
            "batch-size" = 2048;
            "ubatch-size" = 2048; # must be >= ctx for non-causal embedding
            "load-mode" = "none";
          };
        };
        # Halve the 16 GiB KV cache at full context if memory gets tight:
        #"cache-type-k" = "q8_0";
        #"cache-type-v" = "q8_0";
        #"presence-penalty" = 0.2;
        #"n-predict" = 32768; # this is output-length
        #"temp" = 0.6;
        #"top-p" = 0.95;
        #"top-k" = 20;
        #"min-p" = 0.00;
      };
    };
    systemd.services.llama-cpp.environment =
      if backend == "vulkan"
      then {
        # RADV beats AMDVLK on Strix Halo, and AMDVLK's 2GB buffer limit
        # breaks 30B+ models
        AMD_VULKAN_ICD = "RADV";
      }
      else {
        # Dispatch rocBLAS GEMMs to hipBLASLt (gfx1151 kernels need ROCm 7.2+)
        ROCBLAS_USE_HIPBLASLT = "1";
        # Kernel 6.18 detects gfx1151 natively -- do NOT add
        # HSA_OVERRIDE_GFX_VERSION here. Trap: 6.19.x misdetects the GPU as
        # gfx1100 and needs HSA_OVERRIDE_GFX_VERSION=11.5.1 again.
      };
    networking.firewall.allowedTCPPorts = [8082];
    services.caddy.virtualHosts."${config.networking.hostName}.${config.networking.domain}:8082" = {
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

        reverse_proxy http://127.0.0.1:8081 {
          header_up Host {upstream_hostport}
        }
      '';
    };
  };
}
