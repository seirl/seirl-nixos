{ lib, pkgs, isSway ? false, wincwd, terminal }:

let
  mod = "Mod4";
  execPrefix = if isSway then "exec " else "exec --no-startup-id ";

  pactl = lib.getExe' pkgs.pulseaudio "pactl";
  playerctl = lib.getExe pkgs.playerctl;
  pcmanfm = lib.getExe pkgs.pcmanfm;
  rofimoji = lib.getExe pkgs.rofimoji;
  i3status = lib.getExe pkgs.i3status;
in
{
  inherit mod execPrefix;

  config = {
    modifier = mod;
    defaultWorkspace = "workspace number 1";
    inherit terminal;

    bars = [
      {
        statusCommand = i3status;
        position = "top";
      }
    ];
  };

  keybindings = {
    # Workspace moves
    "${mod}+Ctrl+Left" = "move workspace to output left";
    "${mod}+Ctrl+Down" = "move workspace to output down";
    "${mod}+Ctrl+Up" = "move workspace to output up";
    "${mod}+Ctrl+Right" = "move workspace to output right";

    # Volume
    "XF86AudioRaiseVolume" = "${execPrefix}${pactl} set-sink-volume @DEFAULT_SINK@ +3% && pkill -SIGUSR1 i3status";
    "XF86AudioLowerVolume" = "${execPrefix}${pactl} set-sink-volume @DEFAULT_SINK@ -3% && pkill -SIGUSR1 i3status";
    "XF86AudioMute" = "${execPrefix}${pactl} set-sink-mute @DEFAULT_SINK@ toggle && pkill -SIGUSR1 i3status";
    "XF86AudioMicMute" = "${execPrefix}${pactl} set-source-mute @DEFAULT_SOURCE@ toggle && pkill -SIGUSR1 i3status";
    "${mod}+equal" = "${execPrefix}${pactl} set-sink-volume @DEFAULT_SINK@ +3% && pkill -SIGUSR1 i3status";
    "${mod}+minus" = "${execPrefix}${pactl} set-sink-volume @DEFAULT_SINK@ -3% && pkill -SIGUSR1 i3status";
    "${mod}+backslash" = "${execPrefix}${pactl} set-sink-mute @DEFAULT_SINK@ toggle && pkill -SIGUSR1 i3status";

    # Player control with MPRIS D-Bus
    "XF86AudioPlay" = "${execPrefix}${playerctl} play-pause";
    "XF86AudioStop" = "${execPrefix}${playerctl} stop";
    "XF86AudioPrev" = "${execPrefix}${playerctl} previous";
    "XF86AudioNext" = "${execPrefix}${playerctl} next";

    # File manager
    "${mod}+a" = "exec ${pcmanfm} \"$(${wincwd})\"";

    # Emojis
    "${mod}+semicolon" = "${execPrefix}${rofimoji}";

    # cwd terminal
    "${mod}+Shift+Return" = "exec cd \"$(${wincwd})\" && exec ${terminal}";

    # Remap to vim-like (commented out for now, might bring back later)
    # Focus
    # "${mod}+h" = "focus left";
    # "${mod}+j" = "focus down";
    # "${mod}+k" = "focus up";
    # "${mod}+l" = "focus right";

    # Move
    # "${mod}+Shift+h" = "move left";
    # "${mod}+Shift+j" = "move down";
    # "${mod}+Shift+k" = "move up";
    # "${mod}+Shift+l" = "move right";

    # Replace mod+h for horizontal split (used by focus keys)
    # "${mod}+g" = "split h";
  };

  extraConfig = ''
    for_window [class="^Steam$" title="^Friends$"] floating enable
    for_window [class="^Steam$" title="Steam - News"] floating enable
    for_window [class="^Steam$" title=".* - Chat"] floating enable
    for_window [class="^Steam$" title="^Settings$"] floating enable
    for_window [class="^Steam$" title=".* - event started"] floating enable
    for_window [class="^Steam$" title=".* CD key"] floating enable
    for_window [class="^Steam$" title="^Steam - Self Updater$"] floating enable
    for_window [class="^Steam$" title="^Screenshot Uploader$"] floating enable
    for_window [class="^Steam$" title="^Steam Guard - Computer Authorization Required$"] floating enable
    for_window [title="^Steam Keyboard$"] floating enable
  '';
}
