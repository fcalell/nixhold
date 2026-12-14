# The fleet installer ISO's own part, beside the shared lib/installer.nix
# (docs/architecture "Fleet installer images"): what a live image
# booted on a bare machine needs and a WSL distro does not. `mkFleet`
# composes the two and exposes the result as
# `packages.<arch>.installerIso`.
#
# On top of the shared bake: nixpkgs' `installation-cd-minimal`, the
# operator's login pubkeys on root, avahi, the console, and the two
# tools only a disk install runs — disko and nixos-facter.
{
  repoUrl,
  operatorAuthorizedKeys,
  diskoPackage,
}:
{
  lib,
  modulesPath,
  pkgs,
  ...
}:
{
  imports = [ "${modulesPath}/installer/cd-dvd/installation-cd-minimal.nix" ];

  # `root@nixhold-installer.local` — the address the operator reaches
  # a freshly-booted target on without knowing its DHCP lease.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    publish = {
      enable = true;
      addresses = true;
    };
  };

  # The passive `--remote` path needs zero typing on the target: the
  # operator's own login keys authorize ROOT here (an installer has no
  # operator account, and every install phase is root work anyway).
  # Password login stays closed — the installation-device profile
  # leaves root's password empty.
  services.openssh = {
    enable = true;
    settings.PermitRootLogin = "prohibit-password";
  };
  users.users.root.openssh.authorizedKeys.keys = operatorAuthorizedKeys;

  # `installation-device.nix` autologins the unprivileged `nixos`
  # user; the ISO's whole flow is root work, so take the console.
  services.getty.autologinUser = lib.mkForce "root";

  # agetty expands the escapes when it prints the prompt, so `\4`
  # picks up the DHCP lease even though the image is static. The
  # address is resolved per prompt: a lease acquired after boot shows
  # up on the next one.
  services.getty.helpLine = lib.mkForce ''

    nixhold installer — fleet ${repoUrl}

      this machine:  \4   (also root@nixhold-installer.local)

      run:  nixhold host install

    Your token (or your passphrase) unlocks the operator identity,
    which decrypts the fleet's own SSH key, which clones the fleet.
    Nothing else is needed.
  '';

  environment.systemPackages = [
    diskoPackage
    pkgs.nixos-facter
  ];
}
