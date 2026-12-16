# Pocket ID runtime configuration

This NixOS module pairs Pocket ID 2.19.x with the `pocket-id/pocketid` 2.6.0
OpenTofu provider. It manages users, groups and OIDC clients after Pocket ID
starts. It does not replace the NixOS server module or need a browser login.

## Installation

Import `declarative-runtime.nixosModules.pocket-id` in a NixOS configuration. The
pairing uses the shared schema generator, renderer and run-once reconciler.
Provider installation is offline. Use any secret manager that supplies files
at service start.

## Configuration

Start a private instance with an administrator. Provide separate, random
server encryption and API keys. Use the final public hostname before enrolling
any passkeys. Do not expose an unprovisioned instance.

```nix
{
  services.pocket-id = {
    enable = true;
    settings = {
      APP_URL = "https://id.example.org";
      HOST = "127.0.0.1";
      UI_CONFIG_DISABLED = true;
      AUTO_CREATE_OIDC_CLIENT_SECRET = false;
      ALLOW_USER_SIGNUPS = "disabled";
    };
    credentials = {
      ENCRYPTION_KEY = "/run/secrets/pocket-id-encryption";
      STATIC_API_KEY = "/run/secrets/pocket-id-api";
    };
    runtime = {
      enable = true;
      group.readers.friendly_name = "Readers";
      user.alice = {
        display_name = "Alice";
        email = "alice@example.org";
        is_admin = true;
        groups = [ "readers" ];
      };
    };
  };
}
```

Add a confidential client for the same group. `readers` is the group key,
not a UUID. A typo fails evaluation. Omitting restrictions or supplying an
empty list allows **all users**. For a public client use `is_public = true`
without a secret.

```nix
{
  services.pocket-id.runtime.client.books = {
    name = "Books";
    client_id = "books";
    client_secretFile = "/run/secrets/books-client-secret";
    callback_urls = [ "https://books.example.org/callback" ];
    launch_url = "https://books.example.org";
    allowed_user_groups = [ "readers" ];
    pkce_enabled = true;
  };
}
```

## Module options

| `services.pocket-id.runtime` | Default                                         | Meaning                                                                          |
| ---------------------------- | ----------------------------------------------- | -------------------------------------------------------------------------------- |
| `enable`                     | `false`                                         | Requires the NixOS Pocket ID server.                                             |
| `baseUrl`                    | `http://127.0.0.1:<PORT>`                       | Local API for provider and authenticated readiness, default port 1411.           |
| `tokenFile`                  | `services.pocket-id.credentials.STATIC_API_KEY` | Runtime file containing an admin token.                                          |
| `preventDestroy`             | `true`                                          | Reject the entire plan on delete or replacement, including omitted declarations. |

## Resources

| Collection | Provider resource | Key and references                                                                     |
| ---------- | ----------------- | -------------------------------------------------------------------------------------- |
| `group`    | `pocketid_group`  | Key defaults `name`; set `friendly_name`.                                              |
| `user`     | `pocketid_user`   | Key defaults `username`; `groups` references group keys.                               |
| `client`   | `pocketid_client` | Key defaults `name`, **not** `client_id`; `allowed_user_groups` references group keys. |

Use stable Terraform identifiers as keys. Set `username` or `name` explicitly
if the actual name is not a valid identifier. The pairing fills missing first
and last names with empty strings to match the provider's read-back values.
For offboarding keep the user and set `disabled = true`, `is_admin = false`
and `groups = []`. Removing a declaration is not the same as disabling it.
The guard does not prevent in-place changes such as removing a group grant.

Server configuration stays in `services.pocket-id.settings`. LDAP sync and
one-time links are actions, not persistent resources. SCIM is not covered.
The `pocket-id-options-doc` and `pocket-id-schema-coverage` checks list the
exact resource options and exclusions.

## Provider updates and checks

Update `rev`, `hash` and `vendorHash` in `pkg.nix` together. Build
`pocket-id-provider-schema` and refresh `provider-schema.json` from that
normalized output. Review schema and fixture diffs, then run:

```sh
nix build --no-link --print-out-paths \
  '.#pocket-id-rendered-fixtures' \
  '.#checks.x86_64-linux.pocket-id-schema-current' \
  '.#checks.x86_64-linux.pocket-id-schema-coverage' \
  '.#checks.x86_64-linux.pocket-id-options-doc' \
  '.#checks.x86_64-linux.pocket-id'
```

The VM verifies that an authenticated read precedes parallel creation of 15
groups on a fresh database. It also checks membership, client restrictions,
a supplied secret, a second apply, disabling a user and refusing a destructive plan.

## Security and operations

- Pocket ID creates its static API user on the first authenticated request.
  The reconciler checks `GET /api/user-groups` before starting OpenTofu so
  concurrent writes cannot race that initialization. A 401 stops the unit
  before any resources are applied.
- Use `client_secretFile`, not a literal. The module passes files through
  `LoadCredential=` into sensitive variables. Generated JSON still contains
  declared account metadata, including email addresses, in the Nix store.
- The service account owns `<dataDir>/declarative-terraform` (0700). State
  and previous state contain **unencrypted client secrets**. Back up this
  directory with the database, restrict access and restore both together.
  The temporary saved plan also contains the API token; it stays under `/run`.
- Configuration changes trigger the unit, but changing a file's contents at
  the same path does not. Arrange restarts for the service and reconciler on
  API-key rotation, and for the reconciler on client-secret rotation. The
  provider can revoke the previous client secret immediately.
- Check `systemctl status declarative-pocket-id.service` after activation.
  Failure does not roll back earlier API calls or stop Pocket ID. Inspect the
  live service and restore missing declarations before retrying. Do not turn
  off the destruction guard just to clear a failed unit.
