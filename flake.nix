{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    colmena = {
      url = "github:zhaofengli/colmena";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pyproject-nix = {
      url = "github:pyproject-nix/pyproject.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    uv2nix = {
      url = "github:pyproject-nix/uv2nix";
      inputs.pyproject-nix.follows = "pyproject-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pyproject-build-systems = {
      url = "github:pyproject-nix/build-system-pkgs";
      inputs.pyproject-nix.follows = "pyproject-nix";
      inputs.uv2nix.follows = "uv2nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nur = {
      url = "github:nix-community/NUR";
    };
  };
  outputs = { self, nixpkgs, ... } @ inputs:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      mkDns = system: nixpkgs.legacyPackages.${system}.callPackage ./infra/dns.nix { inherit (self) fleet; };
    in
    rec {
      overlays.default = final: prev: import ./pkgs {
        pkgs = prev;
        inherit (inputs) uv2nix pyproject-nix pyproject-build-systems;
      };

      # Custom packages
      packages = forAllSystems (system:
        import ./pkgs {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs) uv2nix pyproject-nix pyproject-build-systems;
        }
      );

      fleet = import ./infra/fleet.nix;

      # Colmena hive output
      colmena =
        let
          machines = import ./machines;
          overlays = [
            self.overlays.default
            inputs.nur.overlays.default
          ];
          mkPkgs = { config ? { }, ... }@args: import nixpkgs ({
            inherit overlays;
          } // args // {
            config = { allowUnfree = true; } // config;
          });
          defaultPkgs = mkPkgs { system = "x86_64-linux"; };
        in
        {
          meta = {
            nixpkgs = defaultPkgs;
            specialArgs = {
              inherit (self) fleet;
              inherit nixpkgs mkPkgs;
            };
          };
          defaults = { pkgs, name, fleet, ... }: {
            deployment.targetHost = fleet.hosts.${name}.publicHost or name;

            imports = [
              inputs.home-manager.nixosModules.home-manager
              inputs.sops-nix.nixosModules.sops
              ./common
              ./roles
            ];
            home-manager.sharedModules = [
              inputs.sops-nix.homeManagerModules.sops
              ./home-modules
              {
                config = {
                  news.display = "silent";
                  news.json = pkgs.lib.mkForce { };
                  news.entries = pkgs.lib.mkForce [ ];
                };
              }
            ];

            # deployment.replaceUnknownProfiles = true;
            deployment.allowLocalDeployment = true;

            home-manager.useUserPackages = true;
            home-manager.useGlobalPkgs = true;

            # Reuse defaultPkgs directly instead of letting Colmena's nixpkgsModule
            # re-instantiate nixpkgs per node. Machines needing a different platform
            # or config can override `nixpkgs.pkgs = mkPkgs { ... };`.
            nixpkgs.pkgs = nixpkgs.lib.mkDefault defaultPkgs;
            nixpkgs.config = nixpkgs.lib.mkForce { };
            nixpkgs.overlays = nixpkgs.lib.mkForce [ ];
          };
        } // machines;

      colmenaHive = inputs.colmena.lib.makeHive self.colmena;
      nixosConfigurations = self.colmenaHive.nodes;

      images = builtins.mapAttrs
        (name: value: value.config.system.build.sdImage)
        (nixpkgs.lib.attrsets.filterAttrs (n: v: v ? config.system.build.sdImage)
          nixosConfigurations);

      homeConfigurations =
        let
          mkHome = profile: inputs.home-manager.lib.homeManagerConfiguration {
            pkgs = nixpkgs.legacyPackages.x86_64-linux;
            modules = [
              inputs.sops-nix.homeManagerModules.sops
              ./home-modules
              profile
            ];
          };
        in
        rec {
          seirlcorp = mkHome ./home-profiles/corplaptop.nix;
          "seirl@seirl.roam.corp.google.com" = seirlcorp;

          seirlworkstation = mkHome ./home-profiles/corpworkstation.nix;
          "seirl@seirl02.zrh.corp.google.com" = seirlworkstation;

          seirlcloudtop = mkHome ./home-profiles/corpcloudtop.nix;
          "seirl@seirl.c.googlers.com" = seirlcloudtop;
        };

      apps = forAllSystems (system: {
        dns = {
          type = "app";
          program = "${(mkDns system).dns}/bin/dns";
        };
      });

      checks = forAllSystems (system: {
        dns-config = (mkDns system).checkedDnsConfig;
      });

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixpkgs-fmt);
      devShells = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.colmena
              pkgs.dnscontrol
              (mkDns system).dns
              pkgs.ssh-to-age
              pkgs.home-manager
              pkgs.sops
              (pkgs.writeShellApplication {
                name = "setup-age-private-key";
                runtimeInputs = [ pkgs.ssh-to-age pkgs.coreutils ];
                text = ''
                  umask 077
                  dir="$HOME/.config/sops/age"
                  mkdir -p "$dir"
                  chmod 700 "$dir"

                  read -r -s -p "SSH passphrase: " SSH_TO_AGE_PASSPHRASE
                  echo
                  export SSH_TO_AGE_PASSPHRASE

                  tmp="$(mktemp "$dir/keys.txt.XXXXXX")"
                  trap 'rm -f "$tmp"' EXIT
                  ssh-to-age -private-key -i "$HOME/.ssh/id_ed25519" > "$tmp"
                  chmod 600 "$tmp"
                  mv "$tmp" "$dir/keys.txt"
                '';
              })
            ];
          };
        }
      );
    };
}
