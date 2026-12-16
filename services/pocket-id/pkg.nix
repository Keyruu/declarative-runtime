# nixpkgs still packages Trozz/pocketid 2.5.0 under the old registry address.
{ pkgs }:
pkgs.terraform-providers.mkProvider {
  owner = "pocket-id";
  repo = "terraform-provider-pocketid";
  rev = "v2.6.0";
  spdx = "MIT";
  hash = "sha256-9U8qTDNHooJUbRcYj1/nLyQJcShiEGAk86cBM3KECxI=";
  vendorHash = "sha256-Xro8lh5wNsAyYQrM8zIbzcPPTIGE1x99jA3ZMXZXwyk=";
  homepage = "https://registry.terraform.io/providers/pocket-id/pocketid";
}
