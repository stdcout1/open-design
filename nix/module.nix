self:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.open-design;
  inherit (lib)
    mkEnableOption
    mkOption
    mkIf
    types
    ;
in
{
  options.services.open-design = {
    enable = mkEnableOption "Open Design daemon";

    package = mkOption {
      type = types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.open-design;
      description = "Open Design package.";
    };

    port = mkOption {
      type = types.port;
      default = 7456;
      description = "Loopback port the daemon listens on.";
    };

    publicOrigin = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "https://design.example.com";
      description = "Browser-visible origin behind the reverse proxy (added to OD_ALLOWED_ORIGINS / OD_PUBLIC_BASE_URL).";
    };

    environmentFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = ''
        Environment file with secrets, e.g. `CLAUDE_CODE_OAUTH_TOKEN=...`
        (from `claude setup-token`). Not copied to the Nix store.
      '';
    };

    agentPackages = mkOption {
      type = types.listOf types.package;
      default = [ self.packages.${pkgs.stdenv.hostPlatform.system}.claude-code ];
      defaultText = lib.literalExpression "[ open-design.packages.\${system}.claude-code ]";
      description = "Agent CLIs (and tools) placed on the daemon's PATH.";
    };

    extraEnvironment = mkOption {
      type = types.attrsOf types.str;
      default = { };
      description = "Extra environment variables for the daemon.";
    };
  };

  config = mkIf cfg.enable {
    users.users.open-design = {
      isSystemUser = true;
      group = "open-design";
      home = "/var/lib/open-design";
    };
    users.groups.open-design = { };

    systemd.services.open-design = {
      description = "Open Design daemon";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];

      path =
        cfg.agentPackages
        ++ (with pkgs; [
          bash
          coreutils
          findutils
          gnugrep
          gnused
          gitMinimal
          poppler-utils
          ffmpeg-headless
          ripgrep
        ]);

      environment = {
        NODE_ENV = "production";
        HOME = "/var/lib/open-design";
        OD_DATA_DIR = "/var/lib/open-design/data";
        OD_PORT = toString cfg.port;
        OD_BIND_HOST = "127.0.0.1";
        # Claude Code: no auto-updater / nonessential network chatter on a server.
        DISABLE_AUTOUPDATER = "1";
        CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1";
      }
      // lib.optionalAttrs (cfg.publicOrigin != null) {
        OD_ALLOWED_ORIGINS = cfg.publicOrigin;
        OD_PUBLIC_BASE_URL = cfg.publicOrigin;
      }
      // cfg.extraEnvironment;

      serviceConfig = {
        ExecStart = "${lib.getExe cfg.package} --no-open";
        User = "open-design";
        Group = "open-design";
        StateDirectory = "open-design";
        StateDirectoryMode = "0750";
        WorkingDirectory = "/var/lib/open-design";
        EnvironmentFile = lib.optional (cfg.environmentFile != null) "-${cfg.environmentFile}";
        Restart = "always";
        RestartSec = 5;
        KillMode = "mixed";
        TimeoutStopSec = 30;

        # Hardening (agents still need to write their project dirs + ~/.claude).
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ReadWritePaths = [ "/var/lib/open-design" ];
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictSUIDSGID = true;
        LockPersonality = true;
        MemoryMax = "3G";
      };
    };
  };
}
