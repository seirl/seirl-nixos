{ config, lib, pkgs, ... }:

let
  cfg = config.my.roles.graphical;
in
{
  options = {
    my.roles.graphical.enable = lib.mkEnableOption "Graphical computer";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      i3
      rxvt-unicode
      pavucontrol
      xkill
      xev

      pcmanfm
      lxmenu-data
      shared-mime-info
      adwaita-icon-theme
      tumbler

      google-chrome
      firefox
      mpv
      vlc
      feh
      evince
      rofi
      rofimoji
      escrotum
      slurp
      wl-clipboard
      imgurbash2
      transmission_4-qt
      virt-manager

      aegisub
      # broken https://github.com/NixOS/nixpkgs/issues/578298
      # audacity
      gimp-with-plugins

      (vscode-with-extensions.override {
        vscodeExtensions = with vscode-extensions; [
          bbenoist.nix
          ms-python.python
          rust-lang.rust-analyzer
          vscodevim.vim
        ];
      })
      antigravity-ide
    ];

    services.xserver.enable = true;

    services.displayManager.sddm = {
      enable = true;
      autoNumlock = true;
    };

    services.xserver.windowManager.i3.enable = true;
    programs.i3lock.enable = true;
    security.pam.services.swaylock = { };

    hardware.graphics.enable = true;

    # Configure keymap in X11
    services.xserver.xkb.layout = "us";
    services.xserver.xkb.variant = "altgr-intl";
    services.xserver.xkb.options = "compose:menu,caps:swapescape";

    # dconf for programs that use GSettings.
    programs.dconf.enable = true;

    # Enable CUPS to print documents.
    services.printing.enable = true;

    # Enable sound.
    security.rtkit.enable = true;
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };

    # Enable NetworkManager applet
    programs.nm-applet.enable = true;

    # GVFS to mount MTP devices
    services.gvfs.enable = true;

    # Enable autorandr.
    services.autorandr.enable = true;
    # Upstream autorandr sets StartLimitBurst=1 / StartLimitIntervalSec=5 as a
    # crude debounce, which marks the unit failed (start-limit-hit) on normal
    # bursts of DRM udev events.
    systemd.services.autorandr = {
      startLimitIntervalSec = lib.mkForce 10;
      startLimitBurst = lib.mkForce 10;
    };

    # Wayland-capable GTK SSH askpass (replaces X11-only x11-ssh-askpass).
    programs.ssh.askPassword = "${pkgs.openssh-askpass}/libexec/gtk-ssh-askpass";
  };
}
