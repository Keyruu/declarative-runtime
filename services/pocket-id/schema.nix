# Memoise the provider dump across NixOS evaluations.
builtins.fromJSON (builtins.readFile ./provider-schema.json)
