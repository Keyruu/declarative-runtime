# Extend the stock Pocket ID module; static API keys work even on an empty database.
{
  config,
  lib,
  pkgs,
  nix-tf-schema,
  ...
}:
let
  inherit (lib) mkOption types;
  server = config.services.pocket-id;
  cfg = server.runtime;
  tflib = import ./lib.nix { inherit pkgs nix-tf-schema; };
  tf = tflib.pocketIdTfConfig cfg;
  tofu = pkgs.opentofu.withPlugins (_: [ tflib.provider ]);
  # prevent_destroy in a resource disappears when that resource leaves the config.
  # Check the saved plan instead, and never re-plan between the check and apply.
  guarded = pkgs.writeShellScriptBin "tofu" ''
    set -euo pipefail
    if [[ $1 != apply ]]; then
      exec ${tofu}/bin/tofu "$@"
    fi
    plan=$(mktemp "$RUNTIME_DIRECTORY/plan.XXXXXXXX")
    trap 'rm -f "$plan"' EXIT
    ${tofu}/bin/tofu plan -no-color -input=false -out="$plan" >/dev/null
    if ! ${tofu}/bin/tofu show -json "$plan" | ${pkgs.jq}/bin/jq -e '
      .resource_changes | all(.[]; .change.actions | index("delete") == null)
    ' >/dev/null; then
      echo 'Pocket ID: refusing a destructive or unreadable plan; disable users instead of removing them.' >&2
      exit 1
    fi
    ${tofu}/bin/tofu apply -no-color -input=false "$plan"
  '';
in
{
  options.services.pocket-id.runtime = {
    enable = lib.mkEnableOption "OpenTofu reconciliation of Pocket ID groups, users and OIDC clients";
    baseUrl = mkOption {
      type = types.str;
      default = "http://127.0.0.1:${toString (server.settings.PORT or 1411)}";
      defaultText = lib.literalExpression ''"http://127.0.0.1:''${toString (config.services.pocket-id.settings.PORT or 1411)}"'';
      description = "Local Pocket ID API base URL, without a trailing slash.";
    };
    tokenFile = mkOption {
      type = types.externalPath;
      default = server.credentials.STATIC_API_KEY;
      defaultText = lib.literalExpression "config.services.pocket-id.credentials.STATIC_API_KEY";
      description = "Host file containing the admin API token, loaded via systemd credentials.";
    };
    preventDestroy = mkOption {
      type = types.bool;
      default = true;
      description = "Fail the entire reconciliation if the plan includes any deletion or replacement.";
    };
  }
  // tflib.resourceOptions;

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = server.enable;
        message = "services.pocket-id.runtime requires services.pocket-id.enable.";
      }
      {
        assertion = lib.all (c: c.client_secret == null) (lib.attrValues cfg.client);
        message = "Use client_secretFile, never a literal Pocket ID client_secret in the Nix store.";
      }
      {
        assertion = lib.all types.externalPath.check (lib.attrValues tf.credentials);
        message = "Pocket ID credential files must be absolute runtime paths outside the Nix store.";
      }
    ];
    systemd.services.declarative-pocket-id = lib.mkMerge [
      (tflib.mkReconcileService {
        name = "declarative-pocket-id";
        tfConfig = tf.config;
        inherit (tf) credentials;
        inherit (cfg) tokenFile;
        inherit (server) user group;
        stateDir = server.dataDir;
        afterUnits = [ "pocket-id.service" ];
        healthUrl = null;
        executor = if cfg.preventDestroy then guarded else tofu;
      })
      {
        # Pocket ID creates its static API user on first use. Authenticate once
        # before parallel provider requests can race to create that same user.
        preStart = ''
          curl -fsS --retry 60 --retry-delay 2 --retry-connrefused --max-time 10 \
            -o /dev/null -H @- ${lib.escapeShellArg "${cfg.baseUrl}/api/user-groups"} \
            <<<"X-API-Key: $(<"$CREDENTIALS_DIRECTORY/${tflib.tokenVar}")"
        '';

        # A saved plan contains input variables, including the admin token.
        serviceConfig.RuntimeDirectory = "declarative-pocket-id";
        serviceConfig.RuntimeDirectoryMode = "0700";
        # Also reapply when the service comes back after a backup.
        wantedBy = [ "pocket-id.service" ];
        partOf = [ "pocket-id.service" ];
      }
    ];
  };
}
