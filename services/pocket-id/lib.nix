# Keep provider-specific relationships here; declarative-runtime owns the schema and JSON machinery.
{
  pkgs,
  nix-tf-schema,
}:
let
  inherit (pkgs) lib;
  genlib = import ../../modules/lib { inherit pkgs; };
  tfSchema = import ../../modules/lib/tf-schema.nix { inherit pkgs nix-tf-schema; };
  provider = import ./pkg.nix { inherit pkgs; };
  providerSource = "pocket-id/pocketid";
  runtimePrefix = "services.pocket-id.runtime";
  tokenVar = "pocketid_api_token";
  groupRef = {
    targets = [
      {
        type = "group";
        field = "id";
      }
    ];
    managedOnly = true;
  };
  generated = tfSchema.mkResourceTypes {
    inherit provider runtimePrefix;
    schema = import ./schema.nix;
    source = providerSource;
    resources = {
      group = { };
      user = {
        nameAttr = "username";
        refs.groups = groupRef;
      };
      client.refs.allowed_user_groups = groupRef;
    };
    unsupported = {
      application_config = "Server settings are already configured by services.pocket-id.settings.";
      ldap_sync = "A sync is an imperative action, not persistent desired state.";
      one_time_access_token = "Expiring sign-in links must not be persisted in state.";
      scim_service_provider = "SCIM provisioning needs separate downstream service and credential tests.";
    };
  };
  render = genlib.mkTfConfig {
    inherit (generated) resourceTypes;
    inherit runtimePrefix providerSource tokenVar;
    providerName = "pocketid";
    providerVersion = provider.version;
    providerBlock = cfg: {
      base_url = cfg.baseUrl;
      api_token = "\${var.${tokenVar}}";
    };
  };
  # v2.6 returns "" for absent name parts. OpenTofu rejects null -> "" on create.
  namePart = s: if s == null then "" else s;
  normalizeUser =
    _: user:
    user
    // {
      first_name = namePart user.first_name;
      last_name = namePart user.last_name;
    };
in
{
  inherit provider providerSource tokenVar;
  inherit (generated) checks coverage resourceTypes;
  resourceOptions = genlib.resourceOptions generated.resourceTypes;
  pocketIdTfConfig = cfg: render (cfg // { user = lib.mapAttrs normalizeUser cfg.user; });
  mkReconcileService = args: genlib.mkReconcileService (args // { inherit tokenVar; });
}
