# The fleet's WSL installer's own part, beside the shared
# lib/installer.nix (docs/architecture "Fleet installer images"): a
# NixOS-WSL distro Windows imports, inside which `nixhold host install`
# turns the distro itself into a WSL host of the fleet. `mkFleet`
# composes the two with NixOS-WSL's module and exposes the distro's
# `system.build.tarballBuilder` as `packages.<arch>.installerWsl`,
# which `nixhold iso --wsl` runs.
#
# The default user is the fleet identity's: the account the operator
# installs from is the one the host logs in as, so the user never
# changes when the distro becomes the host — which NixOS-WSL can only
# apply across restarts (its docs, "How to change the username").
# NixOS-WSL creates that user with no password and leaves sudo asking
# for none, which is what lets the install escalate; the host's
# activation sets both (modules/identity).
{ username }:
{ lib, ... }:
{
  wsl = {
    enable = true;
    defaultUser = username;
  };

  # The release the image is built from, as the ISO's installation-cd
  # profile sets it: the distro's state starts here, and the host it
  # becomes states its own.
  system.stateVersion = lib.trivial.release;
}
