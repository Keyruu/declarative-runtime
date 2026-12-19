# Prove provisioning through the real Pocket ID API, not the OpenTofu state.
{ pkgs, self }:
let
  fixtures = import ./fixtures.nix;
in
{
  pocket-id = pkgs.testers.runNixOSTest {
    name = "declarative-pocket-id";
    nodes.machine = { lib, ... }: {
      imports = [ self.nixosModules.default ];
      virtualisation = {
        cores = 4;
        memorySize = 2048;
      };

      # Synthetic credentials only. Real deployments supply runtime files.
      environment.etc = {
        "pocket-id-api".text = "hackme-hackme-hackme-api";
        "pocket-id-encryption".text = "SUeAyRRFZ1uf03ClOE+o++BVENSE/Ptb9YFRF2Sk+zM=";
        "books-client-secret".text = "hackme-hackme-hackme-client";
      };
      services.pocket-id = {
        enable = true;
        credentials = {
          STATIC_API_KEY = "/etc/pocket-id-api";
          ENCRYPTION_KEY = "/etc/pocket-id-encryption";
        };
        settings = {
          APP_URL = "http://localhost:1411";
          HOST = "127.0.0.1";
          UI_CONFIG_DISABLED = true;
          AUTO_CREATE_OIDC_CLIENT_SECRET = false;
          ANALYTICS_DISABLED = true;
          VERSION_CHECK_DISABLED = true;
        };
        runtime = {
          enable = true;
        }
        // fixtures.main;
      };

      specialisation.disabled.configuration.services.pocket-id.runtime.user.alice = {
        disabled = true;
        groups = lib.mkForce [ ];
      };
      specialisation.removed.configuration.services.pocket-id.runtime = {
        user = lib.mkForce { };
        group.readers.friendly_name = lib.mkForce "Must not apply";
      };
    };

    testScript = ''
      import json

      unit = "declarative-pocket-id.service"
      base = "http://127.0.0.1:1411/api"
      switch = "/run/booted-system/specialisation/{}/bin/switch-to-configuration test"

      def api(path):
          return json.loads(machine.succeed(
              f"curl -fsS -H 'X-API-Key: hackme-hackme-hackme-api' {base}/{path}"
          ))

      machine.wait_for_unit(unit)
      # A lucky scheduler can let every POST succeed even without the bootstrap read.
      first = machine.succeed("journalctl -b -u pocket-id.service -o cat | grep -m1 'path=/api/user-groups '")
      assert "method=GET" in first and "status=200" in first, first
      names = {g["name"] for g in api("user-groups")["data"]}
      assert names == {"readers"} | {f"team_{i}" for i in range(14)}, names
      alice = next(u for u in api("users")["data"] if u["username"] == "alice")
      user_path = "users/" + alice["id"]
      groups = api(user_path)["userGroups"]
      assert [g["name"] for g in groups] == ["readers"]
      client = api("oidc/clients/books")
      assert client["isGroupRestricted"]
      assert [g["id"] for g in client["allowedUserGroups"]] == [groups[0]["id"]]
      secrets = api("oidc/clients/books/secrets")
      assert len(secrets) == 1
      work = "/var/lib/pocket-id/declarative-terraform"
      machine.succeed(f"test $(stat -c %a {work}) = 700 && test $(stat -c %a {work}/terraform.tfstate) = 600")
      machine.succeed(f"test -s {work}/main.tf.json")
      machine.fail(f"grep -q hackme {work}/main.tf.json")
      machine.fail(f"grep -q hackme-api {work}/terraform.tfstate")

      def authenticate(secret):
          response = machine.succeed(
              f"curl -sS -u books:{secret} -d grant_type=authorization_code -d code=invalid "
              f"-d redirect_uri=https://books.example.test/callback {base}/oidc/token"
          )
          return json.loads(response)["error"]

      assert authenticate("hackme-hackme-hackme-client") == "invalid_grant"
      assert authenticate("wrong") == "invalid_client"
      # A previous Nix build can leave a checksum for the same provider version.
      machine.succeed(f"sed -i 's|h1:[^\"]*|h1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=|' {work}/.terraform.lock.hcl")
      machine.succeed(f"systemctl restart {unit}")
      machine.succeed(f"test -d /run/declarative-pocket-id/tofu/providers && test ! -e {work}/.terraform")
      machine.fail(f"grep -q 'h1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=' {work}/.terraform.lock.hcl")
      machine.succeed(f"journalctl -u {unit} | grep '0 added, 0 changed, 0 destroyed'")
      assert api("oidc/clients/books/secrets")[0]["id"] == secrets[0]["id"]

      machine.succeed(switch.format("disabled"))
      machine.wait_for_unit(unit)
      user = api(user_path)
      assert user["disabled"] and not user["userGroups"]

      machine.fail(switch.format("removed"))
      machine.succeed(f"systemctl is-failed {unit}")
      machine.succeed(f"journalctl -u {unit} | grep 'refusing a destructive'")
      assert api(user_path)["disabled"]
      assert api("user-groups/" + groups[0]["id"])["friendlyName"] == "Readers"
    '';
  };
}
