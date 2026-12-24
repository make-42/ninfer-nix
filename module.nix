self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.ninfer;
  swap = config.services.llama-swap;

  release = lib.importJSON ./release.json;

  serveCommand =
    host: port:
    lib.concatStringsSep " " (
      [
        (lib.getExe' cfg.package "ninfer-serve")
        "${cfg.modelDir}/${release.model.file}"
        "--ngram-table ${cfg.modelDir}/${release.tables.${cfg.ngramTable}.file}"
        "--host ${host}"
        "--port ${toString port}"
        "--model-id ${cfg.modelName}"
        "--max-context ${toString cfg.contextSize}"
        "--kv-dtype int8"
        # Defaults only: values sent in a request take precedence.
        "--temperature 1.0"
        "--top-p 0.95"
        "--top-k 20"
        "--min-p 0.0"
        "--presence-penalty 0.0"
      ]
      ++ cfg.extraArgs
    );
in
{
  options.services.ninfer = {
    enable = lib.mkEnableOption "NInfer serving Qwen4-35B-A3B";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.ninfer;
      defaultText = lib.literalExpression "ninfer from this flake";
      description = "NInfer package.";
    };

    modelDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/llama-cpp/ninfer";
      description = "Directory holding the .ninfer files. Keep it on an SSD.";
    };

    ngramTable = lib.mkOption {
      type = lib.types.enum (lib.attrNames release.tables);
      default = "iq4_nl";
      description = "n-gram table format. bf16 is recommended by NInfer-all but is 38 GiB.";
    };

    modelName = lib.mkOption {
      type = lib.types.str;
      default = "qwen4-35B-ninfer";
      description = "Model ID reported by NInfer and used as the llama-swap key.";
    };

    contextSize = lib.mkOption {
      type = lib.types.ints.positive;
      default = 131072;
      description = "Maximum tokens per request (input plus output).";
    };

    extraArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional ninfer-serve arguments.";
    };

    llamaSwap = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Register the model with services.llama-swap (loaded on demand).";
      };
      upstreamPort = lib.mkOption {
        type = lib.types.port;
        default = 8992;
        description = "Loopback port llama-swap starts NInfer on.";
      };
    };

    standalone = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Define ninfer.service, which is started and stopped by hand.";
      };
      port = lib.mkOption {
        type = lib.types.port;
        default = 8991;
        description = "Port of the standalone service (loopback only).";
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        environment.systemPackages = [
          cfg.package
          (self.packages.${pkgs.stdenv.hostPlatform.system}.download-qwen4.override {
            inherit (cfg) modelDir ngramTable;
          })
        ];
      }

      (lib.mkIf cfg.llamaSwap.enable {
        services.llama-swap.settings.models.${cfg.modelName} = {
          cmd = serveCommand "127.0.0.1" cfg.llamaSwap.upstreamPort;
          proxy = "http://127.0.0.1:${toString cfg.llamaSwap.upstreamPort}";
          ttl = 1800;
          aliases = [ "qwen4-ninfer" ];
          # NInfer rejects requests whose model name differs from --model-id.
          useModelName = cfg.modelName;
        };
        # NInfer pins host memory for the n-gram reads and KV cache.
        systemd.services.llama-swap.serviceConfig.LimitMEMLOCK = "infinity";
      })

      (lib.mkIf cfg.standalone.enable {
        systemd.services.ninfer = {
          description = "NInfer server (Qwen4-35B-A3B)";
          after = [ "network.target" ];
          # No wantedBy: it only runs after `systemctl start ninfer`.
          serviceConfig = {
            # Free the GPU first if llama-swap has a model loaded. Failure is ignored.
            ExecStartPre = lib.optional swap.enable "-${lib.getExe pkgs.curl} -fsS --max-time 60 http://127.0.0.1:${toString swap.port}/unload";
            ExecStart = serveCommand "127.0.0.1" cfg.standalone.port;
            Restart = "on-failure";
            RestartSec = 5;
            DynamicUser = true;
            # Same dynamic user as llama-swap, so the shared state directory keeps one owner.
            User = "llama-swap";
            StateDirectory = "llama-cpp";
            CacheDirectory = "ninfer";
            PrivateDevices = false;
            LimitMEMLOCK = "infinity";
          };
          environment.XDG_CACHE_HOME = "/var/cache/ninfer";
        };
      })
    ]
  );
}
