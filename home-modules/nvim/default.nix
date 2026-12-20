{ config, lib, pkgs, ... }:

let
  cfg = config.my.home.nvim;
in
{
  imports = [
    ./plugins
  ];

  options = {
    my.home.nvim = {
      graphical = lib.mkEnableOption "Enable graphical clipboard tools for Neovim";
    };
  };

  config = {
    programs.neovim = {
      enable = true;
      viAlias = true;
      vimAlias = true;
      vimdiffAlias = true;
      withRuby = true;
      withPython3 = true;
      extraConfig = lib.fileContents ./init.vim;
      extraPackages = lib.optionals cfg.graphical [
        pkgs.xclip
        pkgs.wl-clipboard
      ];
    };
  };
}
