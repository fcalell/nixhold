# The NixOS workstation without a seat: what `desktopLinux` and
# `workstationWsl` share, imported by both and exported by neither (a
# host draws one of the two).
#
# Pulls in openssh + tailscale so the workstation is reachable from
# the rest of the fleet, but no caddy/firewall (a workstation doesn't
# terminate fleet HTTP).
#
# Every scalar here is `mkDefault`: a host overrides the one option
# rather than opting out of the profile. Lists merge at normal
# priority (docs/architecture "Profiles").
{
  inputs,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    inputs.nixhold.modules.services.nixos.openssh
    inputs.nixhold.modules.services.nixos.tailscale
  ];

  nixhold.services.openssh.enable = lib.mkDefault true;
  nixhold.services.tailscale.enable = lib.mkDefault true;

  # Store hygiene: weekly gc + optimise on every shipped profile.
  nix.gc = {
    automatic = lib.mkDefault true;
    dates = lib.mkDefault "weekly";
    options = lib.mkDefault "--delete-older-than 14d";
  };
  nix.optimise = {
    automatic = lib.mkDefault true;
    dates = lib.mkDefault [ "weekly" ];
  };

  # FHS dynamic linker so downloaded binaries (editor servers, IDE
  # tooling, vendored toolchain libs) can load their .so deps — a
  # workstation runs software it did not build.
  programs.nix-ld = {
    enable = lib.mkDefault true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib
      zlib
      openssl
      curl
      libxml2
      libxslt
      icu
      glib
      nss
      nspr
    ];
  };

  # `git`: the CLI clones the operator's repositories.
  environment.systemPackages = [ pkgs.git ];

  system.stateVersion = lib.mkDefault "24.11";
}
