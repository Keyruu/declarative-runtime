# Exercise the same group references and secret files in the rendered fixture and VM.
{
  main = {
    # Independent groups let OpenTofu issue concurrent writes on an empty database.
    group = {
      readers.friendly_name = "Readers";
    }
    // builtins.listToAttrs (
      builtins.genList (i: {
        name = "team_${toString i}";
        value.friendly_name = "Team ${toString i}";
      }) 14
    );
    user.alice = {
      email = "alice@example.test";
      display_name = "Alice";
      groups = [ "readers" ];
    };
    client.books = {
      name = "Books";
      client_id = "books";
      callback_urls = [ "https://books.example.test/callback" ];
      allowed_user_groups = [ "readers" ];
      client_secretFile = "/etc/books-client-secret";
      pkce_enabled = false;
    };
  };
}
