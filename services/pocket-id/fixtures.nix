# Exercise the same group references and secret files in the rendered fixture and VM.
{
  main = {
    group.readers.friendly_name = "Readers";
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
