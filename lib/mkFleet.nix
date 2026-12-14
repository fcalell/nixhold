# mkFleet — single forker-facing entrypoint.
#
# Signature locked in docs/architecture "Fleet contract — mkFleet":
#   { inputs, identity, networks, hosts, sync ? { }, layout ? { } }
#
# Reads no files from disk (principle 14). Dispatches per arch
# family — separate builders for NixOS, Darwin and Android, no
# `isDarwin` branching inside one builder. Per-host module list:
#
#   1. inputs.nixhold.<platform>Modules.nixhold  -- baseline bundle
#   2. host.profile                              -- the profile attached in `hosts.<n>`
#   3. baseline name host                        -- hostname + nixhold.{identity,layout,fleet}
#   4. host.modules                              -- operator's per-host modules
{
  inputs,
  identity,
  networks,
  hosts,
  sync ? { },
  layout ? { },
}:
let
  inherit (inputs.nixhold.inputs) nixpkgs nix-darwin;
  lib = nixpkgs.lib;

  # Every layout field is a computed subpath of the forker's own
  # flake root — values off `inputs.self`, never directory walking
  # (principle 14). `repoUrl` is the one field nothing can derive.
  # Merge is per-field: an operator who overrides one path keeps
  # the defaults for the rest.
  layoutDefaults = {
    secrets = inputs.self + "/secrets";
    hostsFile = inputs.self + "/hosts.nix";
    hostsDir = inputs.self + "/hosts";
    modulesDir = inputs.self + "/modules";
    profilesDir = inputs.self + "/profiles";
    keysDir = inputs.self + "/keys";
    ageRecipient = inputs.self + "/keys/operator.pub";
    # The one default that is conditional: a fleet whose only route
    # to its own secrets is a hardware token commits no wrapped
    # identity, and pointing at a file that is not there would turn
    # "no passphrase route" into a missing-path eval error. Same
    # named principle-14 exception as `nixhold.layout`'s own default
    # — the path is computed off `self`, `pathExists` only says
    # whether that computed path is populated.
    ageIdentityWrapped =
      let
        p = inputs.self + "/keys/operator.age";
      in
      if builtins.pathExists p then p else null;
    repoUrl = null;
  };
  resolvedLayout = layoutDefaults // layout;

  fleetView = {
    inherit hosts sync;
    network = networks;
  };

  isLinux = arch: lib.hasSuffix "-linux" arch;
  isDarwin = arch: lib.hasSuffix "-darwin" arch;
  isAndroid = arch: lib.hasSuffix "-android" arch;

  linuxHosts = lib.filterAttrs (_: h: isLinux h.arch) hosts;
  darwinHosts = lib.filterAttrs (_: h: isDarwin h.arch) hosts;
  androidHosts = lib.filterAttrs (_: h: isAndroid h.arch) hosts;

  baseline = name: host: [
    (
      { lib, ... }:
      {
        # The OS hostname only *defaults* to the fleet key — a host
        # may be renamed (MDM, corporate naming) without changing
        # which fleet entry it is. `nixhold.fleet.selfName` carries
        # that identity, so secrets, recipients and `derived.self`
        # stay put when the OS name moves.
        networking.hostName = lib.mkDefault name;
        nixhold = {
          inherit identity;
          layout = resolvedLayout;
          fleet = fleetView // {
            selfName = name;
          };
        };
      }
    )
  ];

  # The system the host builds for: a nixpkgs concern, so it sits
  # beside the two builders that have one and not in the baseline an
  # Android host shares.
  hostPlatform = host: { lib, ... }: { nixpkgs.hostPlatform = lib.mkDefault host.arch; };

  # The commit a generation was built from, read back by `nixhold
  # status` ("Where a host is built"). A clean checkout at a commit is
  # the only source a verb builds, so the attribute is always there
  # on a deployed host; a dirty in-tree eval leaves it unset.
  revision = { lib, ... }: {
    system.configurationRevision = lib.mkIf (inputs.self ? rev) inputs.self.rev;
  };

  nixosSpecialArgs = name: {
    inherit inputs identity;
    fleet = fleetView;
    hostname = name;
  };
  nixosModules =
    name: host:
    [
      inputs.nixhold.nixosModules.nixhold
      (hostPlatform host)
      revision
    ]
    ++ [ host.profile ]
    ++ baseline name host
    ++ host.modules;

  # A guest ("Guests") is a host of the roster like any other, and its
  # machine's `containers.<guest>.path` is the toplevel of the guest's
  # own `nixosConfigurations.<guest>`: the very store path the flake
  # exports, so machine and guest are one system built once.
  # `containers.<guest>.config` is the other spelling and not this one,
  # because nixpkgs merges that option through
  # `nixos/lib/eval-config.nix` while a flake host goes through
  # `nixpkgs.lib.nixosSystem`, and the two entrypoints do not agree
  # (`nixosSystem` adds `nixpkgs.flake.source`), so the machine would
  # carry a second, different system under the guest's name.
  #
  # `config` is defined all the same, because nixpkgs reads it for
  # every container whether or not it is set: `cfg.config.nix.enable &&
  # cfg.config.nix.daemon.enable` in nixos-containers.nix's assertions,
  # asking whether the container needs a nix daemon the machine does
  # not run. The defaults answer that correctly for a guest, which runs
  # no daemon of its own and reaches the machine's nix-daemon socket,
  # so what is set is only the stateVersion nixpkgs would otherwise
  # warn about once per eval. The guest's module list here would be
  # exactly the second eval `path` exists to avoid. That definition
  # carries a `path` of its own, hence the mkForce; `specialArgs`, which
  # feeds nothing but the second eval, is left off.
  #
  # Everything else about the boundary (the veth, the tun device, the
  # fleet key, the device grant) is rendered by
  # modules/guests/machine.nix from the roster, not here: this is the
  # one thing that needs the guest's own eval, which only mkFleet holds.
  # A name under `guests` that is no roster host renders nothing, so
  # the fleet still evaluates and lint rule 15 is what reports it.
  guestContainers =
    host:
    lib.mapAttrsToList (guest: _: {
      containers.${guest} = {
        path = lib.mkForce nixosConfigurations.${guest}.config.system.build.toplevel;
        config.system.stateVersion = nixosConfigurations.${guest}.config.system.stateVersion;
      };
    }) (lib.filterAttrs (guest: _: hosts ? ${guest}) (host.guests or { }));

  mkNixosHost =
    name: host:
    nixpkgs.lib.nixosSystem {
      system = host.arch;
      specialArgs = nixosSpecialArgs name;
      modules = nixosModules name host ++ guestContainers host;
    };

  nixosConfigurations = lib.mapAttrs mkNixosHost linuxHosts;

  # The ISO authorizes the operator's login keys on root. It needs
  # exactly one derived value, so evaluate exactly the modules that
  # derive it — the same `nixhold.fleet` namespace every host carries,
  # with no platform, no profile and no operator modules attached.
  # Reading it off a host instead would couple the image to that
  # host's whole eval: an unrelated error anywhere in the
  # alphabetically-first Linux host would surface as an ISO failure.
  fleetNamespace = lib.evalModules {
    modules = [
      ../modules/layout
      ../modules/fleet
      ../modules/fleet/derived.nix
      {
        nixhold.layout = resolvedLayout;
        nixhold.fleet = fleetView;
      }
    ];
  };

  operatorAuthorizedKeys =
    let
      keys = fleetNamespace.config.nixhold.fleet.derived.operatorAuthorizedKeys;
    in
    if keys == [ ] then
      throw "nixhold installer ISO: `keys/login.pub` is missing or empty — the image would boot with root unreachable. Commit one login pubkey per line there (the public halves of your hardware-token login keys), or run `nixhold secret edit identity`, which writes the fleet key's own pubkey to that file when it is absent"
    else
      keys;

  # One image of each kind per Linux arch the fleet actually has a
  # host on — the installers exist to install *this* fleet's hosts.
  installerArches = lib.unique (lib.mapAttrsToList (_: h: h.arch) linuxHosts);

  # The installers' clone credential: the fleet's own `identity` ssh key,
  # already registered on the forge for authentication. A deploy key
  # of its own would be a second credential to mint, register and
  # revoke for a journey the fleet key already makes.
  cloneKey = resolvedLayout.secrets + "/identity.age";

  # Every operator route committed in `ageRecipient` — one recipient
  # per line, see lib/pubkey-lines.nix. An installer needs the list to
  # assert that at least ONE of them is a route it can actually offer
  # its operator: a token line, or the wrapped identity it bakes.
  ageRecipients =
    if builtins.pathExists resolvedLayout.ageRecipient then
      import ./pubkey-lines.nix resolvedLayout.ageRecipient
    else
      [ ];

  # The two installer images: the shared bake (lib/installer.nix) and
  # each image's own part, which names the account the operator
  # installs from.
  installer =
    user:
    import ./installer.nix {
      inherit cloneKey ageRecipients user;
      repoUrl = resolvedLayout.repoUrl;
      ageIdentityWrapped = resolvedLayout.ageIdentityWrapped;
    };

  mkInstallerIso =
    arch:
    (nixpkgs.lib.nixosSystem {
      system = arch;
      modules = [
        (installer "root")
        (import ./installer-iso.nix {
          inherit operatorAuthorizedKeys;
          repoUrl = resolvedLayout.repoUrl;
          diskoPackage = inputs.nixhold.inputs.disko.packages.${arch}.disko;
        })
      ];
    }).config.system.build.isoImage;

  # NixOS-WSL ships the image as a builder script that must run as
  # root, not as a derivation: `nixhold iso --wsl` runs it.
  mkInstallerWsl =
    arch:
    (nixpkgs.lib.nixosSystem {
      system = arch;
      modules = [
        inputs.nixhold.inputs.nixos-wsl.nixosModules.default
        (installer identity.username)
        (import ./installer-wsl.nix { inherit (identity) username; })
      ];
    }).config.system.build.tarballBuilder;

  # The attrs exist only for a fleet the images can actually be built
  # for: a repo to clone, the `identity` ciphertext on disk to clone it
  # with, and a route the operator can unlock that with — a FIDO2
  # token recipient (the plugin is on the image, the private half is
  # on the operator's keyring) or a committed passphrase-wrapped
  # identity. Emitting them unconditionally would make `nix flake
  # check` / `nix flake show` fail on every fleet that has not reached
  # `nixhold iso` yet, since both force the attributes. `nixhold iso`
  # is the verb that explains what is missing, and lint warns about
  # the absent clone key — neither needs the package to exist to do
  # that. The shared installer module re-checks the route as an
  # assertion, for the same reason its THIN check is an assertion: to
  # hold for a module used outside mkFleet.
  installersBakeable =
    resolvedLayout.repoUrl != null
    && (
      resolvedLayout.ageIdentityWrapped != null || lib.any (lib.hasPrefix "age1fido2-hmac1") ageRecipients
    )
    && builtins.pathExists cloneKey;

  installerPackages = lib.optionalAttrs installersBakeable (
    lib.genAttrs installerArches (arch: {
      installerIso = mkInstallerIso arch;
      installerWsl = mkInstallerWsl arch;
    })
  );

  mkDarwinHost =
    name: host:
    nix-darwin.lib.darwinSystem {
      system = host.arch;
      specialArgs = {
        inherit inputs identity;
        fleet = fleetView;
        hostname = name;
      };
      modules = [
        inputs.nixhold.darwinModules.nixhold
        (hostPlatform host)
        revision
      ]
      ++ [ host.profile ]
      ++ baseline name host
      ++ host.modules;
    };

  # An Android host builds nothing for itself: its product is a plan
  # (APKs and one JSON) the seat running `nixhold deploy` builds and
  # applies over adb. So the eval is keyed by that seat's system —
  # `pkgs` is the seat's, and there is one eval per system the CLI is
  # packaged for — where the other two families are keyed by nothing.
  # Same module order as theirs; `lib.evalModules`, since neither
  # nixpkgs nor nix-darwin has a module tree for the device.
  seatSystems = builtins.attrNames inputs.nixhold.packages;

  mkAndroidHost =
    system: name: host:
    lib.evalModules {
      specialArgs = {
        inherit inputs identity;
        fleet = fleetView;
        hostname = name;
        pkgs = nixpkgs.legacyPackages.${system};
      };
      modules = [
        inputs.nixhold.androidModules.nixhold
      ]
      ++ [ host.profile ]
      ++ baseline name host
      ++ host.modules;
    };
in
{
  inherit nixosConfigurations;
  darwinConfigurations = lib.mapAttrs mkDarwinHost darwinHosts;
  androidConfigurations = lib.genAttrs seatSystems (
    system: lib.mapAttrs (mkAndroidHost system) androidHosts
  );

  # Re-export the framework's per-system CLI surface so a forker's
  # flake can `nix run .#nixhold -- <verb>` and `nix fmt` from the
  # fleet repo, not just against `github:fcalell/nixhold`. The
  # fleet's own installers merge into that surface — they are
  # fleet-specific (repo URL, operator keys), so they can't come from
  # the framework's re-exported packages, and must not clobber them.
  packages = lib.recursiveUpdate inputs.nixhold.packages installerPackages;
  inherit (inputs.nixhold) apps formatter;
}
