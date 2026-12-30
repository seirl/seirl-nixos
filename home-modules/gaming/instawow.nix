{ config, lib, pkgs, ... }:

let
  cfg = config.programs.instawow;
  configDir = "${config.xdg.configHome}/instawow";
  tomlFormat = pkgs.formats.toml { };

  symlinkEntryType = lib.types.submodule {
    options.symlink = lib.mkOption {
      type = lib.types.str;
      description = "Local directory path to symlink into Interface/AddOns";
    };
  };

  addonEntryType = lib.types.either lib.types.str symlinkEntryType;
  overrideValueType = lib.types.oneOf [
    lib.types.bool
    lib.types.str
    symlinkEntryType
  ];

  mkAddonsToml = name: value:
    tomlFormat.generate "instawow-${name}-addons.toml" (
      lib.optionalAttrs (value.addons != null) {
        addons = value.addons;
      } // lib.optionalAttrs (value.overrides != { }) {
        overrides = value.overrides;
      }
    );
in
{
  options = {
    programs.instawow = {
      enable = lib.mkEnableOption "instawow, WoW add-on manager";
      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.instawow;
        defaultText = lib.literalExpression "pkgs.instawow";
        description = "The {command}`instawow` package to install.";
      };
      credsPath = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        description = "Path to the JSON config where access tokens are stored";
        default = null;
      };
      profiles = lib.mkOption {
        description = "Instawow profiles";
        type = lib.types.attrsOf (lib.types.submodule {
          options = {
            gameFlavor = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              description = "Game flavor override (mainline, retail, vanilla_classic, tbc_classic, mists_classic...)";
              default = null;
            };
            addonDir = lib.mkOption {
              type = lib.types.path;
              description = "Path of the WoW Interface/AddOns directory";
            };
            addons = lib.mkOption {
              type = lib.types.nullOr (lib.types.listOf addonEntryType);
              description = "Declarative list of add-on URIs or { symlink = ...; } entries for instawow-sync";
              default = null;
            };
            overrides = lib.mkOption {
              type = lib.types.attrsOf overrideValueType;
              description = "Declarative [overrides] table for instawow-sync";
              default = { };
            };
          };
        });
      };
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];
    home.file = (lib.mapAttrs'
      (name: value: {
        name = "${configDir}/profiles/${name}/config.json";
        value.text = builtins.toJSON ({
          profile = name;
          addon_dir = value.addonDir;
        } // lib.optionalAttrs (value.gameFlavor != null) {
          flavour_override = value.gameFlavor;
        });
      })
      cfg.profiles)
    // (lib.mapAttrs'
      (name: value: {
        name = "${configDir}/plugins/instawow_sync/profiles/${name}/addons.toml";
        value.source = mkAddonsToml name value;
      })
      (lib.filterAttrs (_: value: value.addons != null || value.overrides != { }) cfg.profiles))
    // (if (cfg.credsPath != null) then {
      "${configDir}/config.json".source =
        (config.lib.file.mkOutOfStoreSymlink cfg.credsPath);
    } else { });
  };
}
