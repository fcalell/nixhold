# nixhold.profiles.workstationWsl — a NixOS-WSL distro as a headless
# workstation.
#
# Hostkind shape: the operator's Linux workstation with no seat,
# running as a WSL 2 distro on a Windows machine. NixOS-WSL's module
# (imported on every NixOS host by modules/hardware, inert until this
# switch) hands the kernel, the boot, the link, /etc/hosts and
# /etc/resolv.conf to WSL; the distro still joins the tailnet itself
# and takes ssh there like any host. What follows from the switch is
# the framework's: no hardware report (modules/hardware), the operator
# as the login user and sudo asking (modules/identity), and an install
# run inside the fleet's WSL installer, the distro that becomes the
# host (docs/architecture "Where a host is built").
{ ... }:
{
  imports = [ ./workstationLinux.nix ];

  wsl.enable = true;
}
