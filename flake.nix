{
  outputs =
    inputs@{
      self,
      nixpkgs,
      home-manager,
      nixos-generators,
      nix-on-droid,
      systems,
      ...
    }:
    let
      inherit (self) outputs;
      lib' = nixpkgs.lib;
      lib = lib'.extend (_: _: home-manager.lib);
      forEachSystem = f: lib.genAttrs (import systems) (system: f pkgsFor.${system});
      pkgsFor = lib.genAttrs (import systems) (
        system:
        import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        }
      );
    in
    {
      inherit lib;
      overlays = (import ./overlays { inherit inputs outputs; });
      customPackages = forEachSystem (pkgs: import ./packages { inherit pkgs; });
      devShells = forEachSystem (pkgs: import ./shell.nix { inherit pkgs; });

      checks = forEachSystem (pkgs: {
        pi-coordinator = import ./nixos/angel/pi-coordinator-test.nix { inherit pkgs; };
        pi-coordinator-install = import ./nixos/angel/pi-coordinator-install-test.nix {
          inherit pkgs;
          workerPackage =
            inputs.pi-fixed-batch-src.packages.${pkgs.stdenv.hostPlatform.system}.pi-fixed-batch;
        };
        admin-libvirt = import ./nixos/navi/admin-libvirt-test.nix { inherit pkgs; };
        srv-backup-lock = import ./nixos/navi/backup-lock-test.nix { inherit pkgs; };
        game-saves = import ./modules/home-manager/game-saves/test.nix { inherit pkgs home-manager; };
        ssh-host-trust = import ./home-manager/bloodwolfe/modules/security/ssh-test.nix {
          inherit pkgs;
          homes = map (host: self.nixosConfigurations.${host}.config.home-manager.users.bloodwolfe) [
            "angel"
            "angelstuck"
            "navi"
          ];
        };
        mail-relay = import ./nixos/main-vps/mail-test.nix {
          inherit pkgs;
          postfix = self.nixosConfigurations.main-vps.config.services.postfix;
        };
        edit-music = import ./home-manager/bloodwolfe/angel/edit-music/test.nix { inherit pkgs; };
        backups-config = import ./modules/nixos/backups/tests/config.nix { inherit pkgs; };
        backups-vm = import ./modules/nixos/backups/tests/vm.nix { inherit pkgs; };
      });
      homeManagerModules = import ./modules/home-manager;
      nixosModules = (import ./modules/nixos) // {
        myFormats =
          {
            config,
            ...
          }:
          {
            imports = [
              nixos-generators.nixosModules.all-formats
            ];
            nixpkgs.hostPlatform = "x86_64-linux";
            formatConfigs."iso" =
              { config, modulesPath, ... }:
              {
                imports = [ "${toString modulesPath}/installer/cd-dvd/installation-cd-base.nix" ];
                formatAttr = "isoImage";
                fileExtension = ".iso";
              };
          };
      };

      nixosConfigurations = {
        angel = lib.nixosSystem {
          modules = [ ./nixos/angel ];
          specialArgs = { inherit inputs outputs; };
        };
        # Build/review target only. No alias changes or activation from ordinary Angel.
        angel-pi-h1 = lib.nixosSystem {
          modules = [
            ./nixos/angel
            ./nixos/angel/pi-coordinator-install.nix
          ];
          specialArgs = { inherit inputs outputs; };
        };
        angelstuck = lib.nixosSystem {
          modules = [
            ./nixos/angel
            {
              home-manager.users.bloodwolfe.dotfiles.mutable = lib.mkForce false;
            }
          ];
          specialArgs = { inherit inputs outputs; };
        };
        navi = lib.nixosSystem {
          modules = [ ./nixos/navi ];
          specialArgs = { inherit inputs outputs; };
        };
        main-vps = lib.nixosSystem {
          modules = [ ./nixos/main-vps ];
          specialArgs = { inherit inputs outputs; };
        };
        # iso = lib.nixosSystem {
        #   specialArgs = { inherit inputs outputs; };
        #   modules = [ ./nixos/iso ];
        # };
        # fp30x = lib.nixosSystem {
        #   specialArgs = { inherit inputs outputs; };
        #   modules = [ ./nixos/fp30x ];
        # };
      };
      homeConfigurations = {
        "bloodwolfe@angel" = lib.homeManagerConfiguration {
          modules = [ ./home-manager/bloodwolfe/angel ];
          pkgs = pkgsFor.x86_64-linux;
          extraSpecialArgs = { inherit inputs outputs lib; };
        };
        "bloodwolfe@angelstuck" = lib.homeManagerConfiguration {
          modules = [ ./home-manager/bloodwolfe/angelstuck ];
          pkgs = pkgsFor.x86_64-linux;
          extraSpecialArgs = { inherit inputs outputs lib; };
        };
        "bloodwolfe@navi" = lib.homeManagerConfiguration {
          modules = [ ./home-manager/bloodwolfe/navi ];
          pkgs = pkgsFor.x86_64-linux;
          extraSpecialArgs = { inherit inputs outputs lib; };
        };
        "bloodwolfe@fp30x" = lib.homeManagerConfiguration {
          modules = [ ./home-manager/bloodwolfe/fp30x ];
          pkgs = pkgsFor.aarch64-linux;
          extraSpecialArgs = { inherit inputs outputs lib; };
        };
      };

      nixOnDroidConfigurations.phone = nix-on-droid.lib.nixOnDroidConfiguration {
        pkgs = import nixpkgs {
          system = "aarch64-linux";
          overlays = [ nix-on-droid.overlays.default ];
        };
        home-manager-path = home-manager.outPath;
        modules = [ ./droid ];
      };
      nixOnDroidConfigurations.default = self.nixOnDroidConfigurations.phone;
    };
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    hardware.url = "github:nixos/nixos-hardware";
    systems.url = "github:nix-systems/default-linux";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    impermanence = {
      url = "github:nix-community/impermanence";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    secrets = {
      url = "git+ssh://git@gitlab.com/bloodwolfe/secrets.git?shallow=1";
      flake = false;
    };
    wolfe-pi = {
      url = "git+ssh://git@forgejo/bloodwolfe/wolfe-pi.git?ref=main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    pi-fixed-batch-src = {
      url = "git+ssh://git@forgejo/bloodwolfe/wolfe-pi.git?rev=1ae19b0a1f698a8b36f941fde4cf469ea6ee051b";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
      inputs.local-pilot-nixpkgs.follows = "wolfe-pi/local-pilot-nixpkgs";
      inputs.lzextras-personal.follows = "wolfe-pi/lzextras-personal";
    };
    pi = {
      url = "github:earendil-works/pi/v1.4.0";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-darwin-x64.follows = "nixpkgs";
    };
    srv = {
      url = "git+ssh://git@git.tinywolfe.net:2222/bloodwolfe/srv.git?shallow=1";
    };
    kaneo-cli-src = {
      url = "git+ssh://git@git.tinywolfe.net:2222/bloodwolfe/srv.git?rev=c18d36cf1f4e1e08116f03f9b5e2fc5e11c8e878&shallow=1";
      flake = false;
    };
    nixos-generators = {
      url = "github:nix-community/nixos-generators";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hydra = {
      url = "github:nixos/hydra";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-anywhere = {
      url = "github:nix-community/nixos-anywhere";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    neovim = {
      url = "github:bloodwolfepc/january-nvim";
    };
    nur = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    wl-crosshair = {
      url = "github:lelgenio/wl-crosshair";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hyprland = {
      url = "github:hyprwm/Hyprland";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    subtui = {
      url = "github:MattiaPun/SubTUI";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-on-droid = {
      url = "github:nix-community/nix-on-droid/master";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    millennium.url = "github:SteamClientHomebrew/Millennium?dir=packages/nix";
    waybar-lyric.url = "github:Nadim147c/waybar-lyric";
  };
  description = "bloodflake";
}
