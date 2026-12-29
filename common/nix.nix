{ nixpkgs, ... }:

{
  nix.settings.trusted-users = [ "root" "@wheel" ];
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Set default nixpkgs to the pinned flake-installed version.
  environment.etc.nixpkgs.source = nixpkgs.outPath;
  nix.nixPath = [ "nixpkgs=/etc/nixpkgs" ];

  documentation.nixos.enable = false;

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
}
