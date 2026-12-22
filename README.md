# nixhold

**Run all your own machines from one Git repository.**

nixhold is an opinionated Nix framework for one person with 1 to 10
machines: servers, desktops, Macs, WSL distros and Android devices.
You declare who you are, what your network is and which hosts you
have. nixhold wires up the rest and gives you one command,
`nixhold`, to install, deploy, update and inspect them.

Status: **pre-v1.**

## What it does

- **One source of truth.** Your fleet is a small flake: an identity,
  some networks and a host list.
- **No primary machine.** The repo plus your passphrase or hardware
  token is enough to rebuild any host from nothing.
- **Guided installs.** `host add` and `host install` ask the
  questions, generate the hardware config and commit the results.
- **Secrets without bookkeeping.** Declare a secret where you use it.
  nixhold encrypts it, places it and tells you what is missing.
- **Private networking by default.** Services get HTTPS URLs on your
  tailnet, and the reverse proxy and firewall follow.

It is **not** a library of building blocks: it makes the choices for
you (agenix, Caddy, Tailscale, zsh). It is built around whole
machines, so if you only want Docker Compose on one VPS, it is the
wrong tool.

## How it works

```
your fleet repo                 nixhold                      your machines
───────────────                 ───────                      ─────────────
identity, networks,    ──▶   mkFleet builds one        ──▶   each host fetches a
hosts, modules,              system per host                 pushed commit, builds
encrypted secrets            nixhold CLI drives it           it and activates it
```

1. Your repo pins `nixhold` and calls `nixhold.lib.mkFleet`.
2. Each host gets a baseline, a **profile** (what kind of machine it
   is) and your own modules.
3. Plain NixOS options are the API. A module declares a service, a
   secret or an endpoint under `nixhold.*`, and the framework reads
   it.
4. `nixhold deploy` pushes your commit. The target host builds it
   itself, so your Mac can deploy a Linux server.

Android is the exception: the machine you run `deploy` on builds a
plan and applies it over adb.

## Features

### Hosts

| Kind | Profile | Installed with |
|---|---|---|
| Linux server | `server` | installer ISO |
| Linux desktop (Wayland) | `desktopLinux` | installer ISO |
| WSL workstation | `workstationWsl` | WSL installer image |
| Mac | `workstationDarwin` | run on the Mac |
| Android screen nobody logs into | `kiosk` | adb |
| Phone or tablet | `mobile` | adb |

- **Guests:** a host can run as a NixOS container on another host,
  with its own name, tailnet address and secrets. Moving it to real
  hardware only edits the machine entries.
- **Disks:** you pick the disk from a list. `nixhold.hardware.encrypt
  = true` puts the root partition in LUKS. Custom layouts are plain
  `disko.devices`.
- **Dual boot:** other disks are never formatted. If the disk you
  erase holds the boot loader of a Windows on another disk, the
  loader is carried over.

### Services

Shipped: OpenSSH (hardened), Tailscale, Syncthing, Vaultwarden,
Navidrome and Taskchampion. `server` and the Linux workstations
enable OpenSSH and Tailscale. Add the others in a host module:

```nix
{ inputs, ... }:
{
  imports = [ inputs.nixhold.modules.services.nixos.vaultwarden ];

  nixhold.services.vaultwarden = {
    enable = true;
    expose.web.network = "tailnet";
  };
}
```

That serves Vaultwarden at `https://<host>.<tailnet>.ts.net/vault`.
`nixhold service new <name>` scaffolds your own.

A service with a `backup.dir` gets a protected directory for its
copies, and the backup fails loudly if nothing new was written.
Getting copies off the machine is up to you, for example with
Syncthing.

### Secrets

```nix
nixhold.secrets.my-token.unit = "my-service";
```

`nixhold secret edit` creates it, and `my-service` reads it as its
environment file. One key is shared by the fleet, so adding or
removing a machine never re-encrypts anything.

The flip side: **every host can read every secret.** A stolen
unencrypted disk exposes all of them, so encrypt machines that leave
the house.

You open secrets yourself with a passphrase, a FIDO2 token, or both.

### Everything else

- **Identity:** one `identity` value sets the user, home, git author,
  SSH access and Nix trust on every host.
- **Repositories:** `nixhold.repositories.<name> = "<url>";` clones
  the checkout, sets up its SSH identity and loads its secret env
  file through direnv.
- **SSH between hosts:** generated from the host list, with host
  keys pinned.
- **Sync:** describe Syncthing folders once in `mkFleet`'s `sync`
  argument.
- **Pins:** track upstream releases that no flake input carries.
  `nixhold update` moves them.
- **Staying reachable:** under memory pressure, NixOS machines kill
  workloads before SSH and Tailscale.

## Quick start

You need [Nix](https://nixos.org/download/), a GitHub account and a
[Tailscale](https://tailscale.com) network. Building installer images
needs a Linux machine with Nix.

**1. Create your fleet.**

```sh
mkdir ~/nix && cd ~/nix
nix --extra-experimental-features 'nix-command flakes' \
  flake init -t github:fcalell/nixhold
git init
```

**2. Fill in `flake.nix`:** your `identity`, `layout.repoUrl`
(`"owner/repo"`) and your tailnet's `magicDnsSuffix`. Commit, then
push to a private GitHub repo.

**3. Add your first host.**

```sh
nix --extra-experimental-features 'nix-command flakes' \
  run github:fcalell/nixhold#nixhold -- host add
```

This creates your keys and secrets and commits them. It prints a
public SSH key: add it to GitHub so your machines can clone the
repo. Run `git push` before building an installer image, which
clones from GitHub.

**4. Install it.**

| Target | Steps |
|---|---|
| Linux | `nixhold iso --flash /dev/<usb>`, boot the target from it, run `nixhold host install` there (or `--remote root@<ip>` from another machine) |
| Mac | on the Mac itself: `nixhold host install <name>` |
| WSL | `nixhold iso --wsl` on Linux, import the image on Windows as it says, then `nixhold host install <name>` inside it |
| Android | `nixhold deploy <name>` over adb |

`nixhold` is on the `PATH` of every installed host. Elsewhere, use the
`nix run` form from step 3.

To have new hosts join the tailnet on their own, save your network's
API client with `nixhold secret edit network/<network>` and set
`nixhold.services.tailscale.authKeySecret`. Otherwise run
`sudo tailscale up` once on the host.

## Day to day

```sh
nixhold deploy          # apply your changes to this machine
nixhold deploy web      # or to another host
nixhold update --all    # update inputs and pins, check every host, deploy
nixhold status web      # what it declares, and whether it got there
nixhold logs web caddy  # read a unit's journal
```

`update` evaluates every installed host before deploying. If one no
longer evaluates, the update is rolled back.

## CLI reference

Arguments in `[brackets]` open a picker when left out. `deploy` and
`status` default to this machine.

| Command | What it does |
|---|---|
| **Hosts** | |
| `host add [<name>]` | register a host and its secrets, then offer to install; `--on <machine>` makes it a guest |
| `host install [<name>]` | **erase and reinstall** a NixOS host, or set up a Mac or WSL distro |
| `host key <name>` | record a host's current SSH key |
| `host remove [<name>]` | remove a host from the fleet |
| **Daily** | |
| `deploy [<name>…\|--all]` | build and activate; `--mode switch\|boot\|test`, `--dry-run`, `--target <addr>` |
| `update [--all]` | pull, update inputs and pins, check, deploy |
| `status [<name>] [--fleet]` | services, URLs, secrets and health |
| `logs [<host>] [<unit>]` | read a journal; `--follow`, `--since`, `--lines` |
| `lint [--strict]` | check the fleet for mistakes |
| **Repositories** | |
| `repo [status]` | branch and changes of every checkout |
| `repo pull` / `push` / `commit` | the same, across all of them |
| **Secrets** | |
| `secret list [<host>]` | what exists and what is missing; `--fleet` for all hosts |
| `secret edit [<host>] [<name>]` | create or change a secret |
| `secret show [<host>] <name>` | print a secret |
| `secret rekey` | re-encrypt to the current keys |
| `secret rotate` | new fleet key; run `deploy --all` right after |
| **Your own access** | |
| `operator enrol [<label>]` | add a FIDO2 token |
| `operator remove <line>` | retire a token or key |
| `operator check` | test that every way of opening your secrets works |
| **Building blocks** | |
| `iso [--flash <device>\|--wsl]` | build an installer image |
| `service new <name>` | scaffold a service module |

`nixhold help` lists the same, and most verbs take `--help`.

## Reference

### `mkFleet`

```nix
nixhold.lib.mkFleet {
  inherit inputs;
  identity = {
    username = "alice";
    fullName = "Alice Example";
    email = "alice@example.com";
  };
  layout.repoUrl = "alice/nix";
  networks.tailnet = {
    type = "tailscale";
    magicDnsSuffix = "tailXXXXXX.ts.net";
  };
  hosts = import ./hosts.nix { inherit nixhold; };
}
```

Your flake declares nixpkgs and the other heavy inputs and points
nixhold at them with `follows`, so **your lock file decides what every
host runs**. The [template](./template/flake.nix) has the full block.

`hosts.nix` lists the machines. `nixhold host add` writes it, and
hand edits are fine:

```nix
{ nixhold, ... }:
{
  web = {
    arch = "x86_64-linux";
    profile = nixhold.profiles.server;
    modules = [ ./hosts/web/default.nix ];
    disk = "/dev/disk/by-id/…";   # written by host install
  };
}
```

### Fleet repo layout

```
flake.nix     the mkFleet call
hosts.nix     the host list
hosts/        per-host modules and hardware reports
modules/      your shared modules
profiles/     your own profiles
secrets/      encrypted secrets
keys/         public keys and passphrase-protected keys
```

### Design

[Architecture](./docs/architecture.md) covers the details:
[fleet contract](./docs/architecture/fleet-contract.md),
[secrets](./docs/architecture/secrets.md),
[network exposure](./docs/architecture/network-exposure.md),
[CLI](./docs/architecture/cli.md),
[guests](./docs/architecture/guests.md) and
[Android](./docs/architecture/android-hosts.md).
Planned work is in the [roadmap](./docs/roadmap.md).

## Working on nixhold

```sh
nix develop       # shellcheck, shfmt, nixfmt
nix flake check   # the gate
```
