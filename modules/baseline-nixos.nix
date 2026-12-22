{ lib, ... }:
{
  imports = [
    ./identity
    ./identity/nix.nix
    ./identity/nixos.nix
    ./layout
    ./types
    ./fleet
    ./fleet/derived.nix
    ./fleet/known-hosts.nix
    # Option namespace only (see ./services/default.nix). The NixOS
    # implementations stay profile-attached; what the baseline
    # guarantees is that `nixhold.services` is readable on every host,
    # whatever its profile imports.
    ./services
    # The infra modules: their data is a service's, not a host kind's.
    # A desktop that enables a service with an endpoint serves it the
    # way a server does, and one with a `backup.dir` publishes the
    # copies the same way. Each activates from that data, so a host
    # without one renders nothing.
    ./infra/caddy.nix
    ./infra/firewall.nix
    ./infra/backups.nix
    ./secrets
    ./secrets/env.nix
    ./secrets/nixos.nix
    ./pins
    # Operator checkouts as fleet data: the env secret, the forge
    # ssh wiring, the direnv library and the clone step all follow
    # from one `nixhold.repositories` entry.
    ./repositories
    # What the fleet asserts about its own services, one system unit
    # each ("Provisioning": Checks are units too). Both baselines
    # carry it, so `nixhold.checks` exists on every host.
    ./checks
    ./checks/nixos.nix
    ./hardware
    # The pressure floor: the recovery path's memory, oomd's triggers,
    # builds as background work. Every machine, whatever its profile.
    ./pressure
    # Both sides of "Guests": what a host sets when it is a container
    # of another host's machine, and what a machine renders for the
    # guests its roster entry names. Each gates itself on the roster.
    ./guests/guest.nix
    ./guests/machine.nix
    ./cli
    ./home
    ./home/nixos.nix
  ];

  # The framework owns the loader, so it owns how many generations the
  # boot menu carries. Two is enough to roll back the deploy that just
  # broke, and keeps /boot from filling on the small ESP the shipped
  # disko layout creates.
  boot.loader.systemd-boot.configurationLimit = lib.mkDefault 2;

  boot.tmp = {
    useTmpfs = lib.mkDefault false;
    cleanOnBoot = lib.mkDefault true;
  };
}
