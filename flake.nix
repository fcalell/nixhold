{
  description = "nixhold — opinionated Nix-native personal-infrastructure framework";

  # Inputs follow nixpkgs uniformly so the framework's lock file
  # is consistent. Forkers who need a newer nixpkgs declare it in
  # their own flake and rebind `inputs.nixhold.inputs.nixpkgs.follows`.
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-hardware.url = "github:NixOS/nixos-hardware/master";

    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { self, nixpkgs, ... }@inputs:
    let
      forAllSystems = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      # Baseline module bundles. mkFleet auto-imports these into
      # every host's module list. Forkers can reach them as
      # `inputs.nixhold.nixosModules.nixhold` etc. but the
      # recommended path is `mkFleet`.
      nixosBaseline = import ./modules/baseline-nixos.nix;
      darwinBaseline = import ./modules/baseline-darwin.nix;
      androidBaseline = import ./modules/baseline-android.nix;
    in
    {
      lib.mkFleet = import ./lib/mkFleet.nix;
      lib.hardening = import ./lib/hardening.nix;

      # No `homeManagerModules`: home-manager is wired by the platform
      # baselines (modules/home/), which need `nixhold.identity` and
      # `nixhold.secrets` from the system config. Standalone
      # home-manager is not a shape this framework serves.
      nixosModules.nixhold = nixosBaseline;
      darwinModules.nixhold = darwinBaseline;
      androidModules.nixhold = androidBaseline;

      # Per-service / per-infra modules surfaced individually so
      # profiles (and forker-authored profiles) can compose them
      # without pulling in the whole catalogue.
      modules = {
        # Services are keyed by platform: a service can carry an
        # implementation on more than one, and the import path is
        # what names the platform a profile is asking for. Infra is
        # NixOS-only, so it stays flat.
        services = {
          nixos = {
            navidrome = ./modules/services/navidrome/nixos.nix;
            openssh = ./modules/services/openssh/nixos.nix;
            syncthing = ./modules/services/syncthing/nixos.nix;
            taskchampion = ./modules/services/taskchampion/nixos.nix;
            tailscale = ./modules/services/tailscale/nixos.nix;
            vaultwarden = ./modules/services/vaultwarden/nixos.nix;
          };
          darwin = {
            syncthing = ./modules/services/syncthing/darwin.nix;
            tailscale = ./modules/services/tailscale/darwin.nix;
          };
        };
        infra = {
          caddy = ./modules/infra/caddy.nix;
          firewall = ./modules/infra/firewall.nix;
          backups = ./modules/infra/backups.nix;
          # The adb key's declaration, for a NixOS host that drives an
          # Android device itself (every Android host has it already).
          adbKey = ./modules/android/adb-key.nix;
        };
      };

      # Framework-shipped profiles — populated below.
      profiles = {
        server = ./profiles/server.nix;
        workstationDarwin = ./profiles/workstationDarwin.nix;
        desktopLinux = ./profiles/desktopLinux.nix;
        workstationWsl = ./profiles/workstationWsl.nix;
        # Android hosts, by use rather than by device: a screen the
        # fleet owns, and a person's phone or tablet.
        kiosk = ./profiles/kiosk.nix;
        mobile = ./profiles/mobile.nix;
      };

      # `nix flake init -t github:fcalell/nixhold` scaffolds a
      # fresh fleet from `./template`.
      templates.default = {
        path = ./template;
        description = "A new nixhold-managed fleet.";
      };

      # The `nixhold` CLI, packaged as a single writeShellApplication.
      # Forkers reach it as `nix run github:fcalell/nixhold#nixhold --`
      # pre-install, and via `programs.nixhold.enable` post-install.
      packages = forAllSystems (system: {
        nixhold = import ./cli {
          pkgs = nixpkgs.legacyPackages.${system};
        };
      });

      apps = forAllSystems (system: {
        nixhold = {
          type = "app";
          program = "${self.packages.${system}.nixhold}/bin/nixhold";
        };
        default = self.apps.${system}.nixhold;
      });

      checks = forAllSystems (system: {
        # The CLI itself, and shellcheck over every verb and library
        # it sources. writeShellApplication only checks the two-line
        # wrapper in cli/default.nix; the sourced files are copied
        # into the store unread, so this is the gate that reads them.
        nixhold = self.packages.${system}.nixhold;
        cli-shellcheck =
          let
            pkgs = nixpkgs.legacyPackages.${system};
          in
          pkgs.runCommand "nixhold-cli-shellcheck" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
            cd ${./cli}
            # SC1090: the dispatcher and the lint runner source by
            # computed name; every file they can reach is checked here
            # directly. The locale is for shellcheck's own output —
            # the sources carry UTF-8 in their messages.
            export LC_ALL=C.UTF-8
            shellcheck -x -s bash -e SC1090 ./*.sh lib/*.sh lint/rules/*.sh
            touch $out
          '';

        # The CLI's formatting, from the repo's .editorconfig, the file
        # shfmt and the editor both read.
        cli-shfmt =
          let
            pkgs = nixpkgs.legacyPackages.${system};
            src = nixpkgs.lib.fileset.toSource {
              root = ./.;
              fileset = nixpkgs.lib.fileset.unions [
                ./.editorconfig
                ./cli
              ];
            };
          in
          pkgs.runCommand "nixhold-cli-shfmt" { nativeBuildInputs = [ pkgs.shfmt ]; } ''
            cd ${src}
            shfmt -d cli
            touch $out
          '';

        # What shellcheck cannot see: the dispatcher sources ONE verb
        # plus every lib/, so a verb calling a function another verb
        # defines finds nothing at runtime — and `|| true` swallows
        # the "command not found" that would say so.
        cli-symbols =
          let
            pkgs = nixpkgs.legacyPackages.${system};
          in
          pkgs.runCommand "nixhold-cli-symbols" { } ''
            cd ${./cli}
            # "No match" is an answer here, not a failure; stdenv
            # builds under pipefail, where grep's 1 would end this one.
            match() { grep "$@" || true; }
            defs() { match -hoE '^nh_[a-z0-9_]+\(\)' "$@" | tr -d '()'; }
            # The libraries are the ones the dispatcher sources, by
            # name — a lib/*.sh it does not name defines nothing at
            # runtime, so the glob is not the list.
            libs=$(match -oE '\$NIXHOLD_LIB_ROOT/lib/[a-z-]+\.sh' nixhold.sh | sed 's|.*/|lib/|' | sort -u)
            for l in lib/*.sh; do
              printf '%s\n' "$libs" | grep -qx "$l" ||
                { echo "$l is not sourced by nixhold.sh" >&2; exit 1; }
            done
            rc=0
            for f in ./*.sh; do
              # A verb that sources a sibling verb gets its functions too.
              siblings=$(match -oE '\$NIXHOLD_LIB_ROOT/[a-z-]+\.sh' "$f" | sed 's|.*/||' | sort -u)
              known=$(defs "$f" $libs $siblings | sort -u)
              for call in $(match -ohE '\bnh_[a-z0-9_]+' "$f" | sort -u); do
                printf '%s\n' "$known" | grep -qx "$call" ||
                  { echo "$f calls $call, which neither it nor anything it sources defines" >&2; rc=1; }
              done
            done
            [ "$rc" -eq 0 ] || exit 1
            touch $out
          '';

      });

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt);

      # The tools behind the gate's own steps, run by hand before
      # `nix flake check`: shellcheck and shfmt as `cli-shellcheck` and
      # `cli-shfmt` call them, and the formatter.
      devShells = forAllSystems (system: {
        default =
          let
            pkgs = nixpkgs.legacyPackages.${system};
          in
          pkgs.mkShell {
            packages = [
              pkgs.shellcheck
              pkgs.shfmt
              pkgs.nixfmt
            ];
          };
      });
    };
}
