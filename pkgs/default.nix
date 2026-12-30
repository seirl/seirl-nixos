{ pkgs, uv2nix, pyproject-nix, pyproject-build-systems, ... }:

rec {
  badeconomics-ri-notify-bot = pkgs.callPackage ./badeconomics-ri-notify-bot.nix { };
  crowdbar = pkgs.callPackage ./crowdbar.nix { };
  epiquote = pkgs.callPackage ./epiquote.nix {
    inherit uv2nix pyproject-nix pyproject-build-systems;
  };
  instawow = pkgs.callPackage ./instawow { };
  instawowPlugins = {
    megazygor = pkgs.callPackage ./instawow/plugins/megazygor.nix {
      inherit instawow;
    };
    sync = pkgs.callPackage ./instawow/plugins/sync.nix { inherit instawow; };
    tsm = pkgs.callPackage ./instawow/plugins/tsm.nix { inherit instawow; };
  };
  moonlight-web-stream-bin = pkgs.callPackage ./moonlight-web-stream-bin.nix { };
  opensteuerauszug = pkgs.callPackage ./opensteuerauszug.nix {
    inherit uv2nix pyproject-nix pyproject-build-systems;
  };
  ytkara = pkgs.callPackage ./ytkara.nix { };
}
