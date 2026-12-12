# Layers

Concepts, not filesystem (principle 14):

- **Modules (layer 1)** declare typed options; activate nothing by
  themselves. Baseline kinds (identity, secrets, fleet, types,
  layout, home) auto-import on every host — and so does the shipped
  services' *option namespace* (`modules/services/default.nix`, the
  declarations only). `nixhold.services` is therefore part of every
  host's readable surface on both platforms, which is what lets
  `nixhold status` walk it without knowing which profile a host
  drew. The platform *implementations* stay separate, and the export
  table is keyed by platform: the value behind
  `modules.services.<platform>.<name>` (`modules.services.nixos.*`,
  `modules.services.darwin.*`) is `<service>/<platform>.nix`, which
  re-imports the same declarations and adds that platform's config.
  The import path is therefore what names the platform, so one
  service can ship an implementation on both, as tailscale does.
  Implementations are imported only by profiles or
  `hosts.<n>.modules`. `modules.infra.*` stays flat: infra is
  NixOS-only. Enabling a service whose implementation this host
  never imported is an assertion failure, not a silent no-op; infra
  modules keep the older shape (no options unless imported).
- **Profiles (layer 2)** are opinionated host-kind bundles: import
  service/infra modules, set defaults. Shipped:
  `server`, `desktopLinux`, `workstationWsl`, `workstationDarwin`,
  and for Android hosts `kiosk` and `mobile` (matching the author's
  host kinds; see
  "Android hosts"). Forkers compose their own by importing
  module values; multiple profiles compose via
  `{ imports = [ ... ]; }`. Everything profile-set is overridable
  in the host file. A profile owns the seat of its host kind and
  names no application: `desktopLinux` is the graphical seat end
  to end — graphics, pipewire + rtkit, the portal service, polkit,
  NetworkManager, the FIDO2 token's udev rules, and the
  toolkit wayland variables PAM exports (`NIXOS_OZONE_WL`, the
  GDK/Qt/SDL backends), because a variable set in a compositor
  config reaches that compositor's children and nothing else. The
  compositor, the session entry that launches it, the portal that
  goes with it, `XDG_CURRENT_DESKTOP`, the file manager, fonts and
  the tool belt are the fleet's, in the host module that carries the
  compositor; `allowUnfree` is a fleet policy, set in the fleet.
  `workstationWsl` is the same workstation with no seat, as a
  NixOS-WSL distro: it sets `wsl.enable`, and the framework does the
  rest (no hardware report, the operator as the login user, sudo
  still asking). On such a host WSL owns the link and the kernel:
  NixOS-WSL switches the firewall's unit off, so the host filters
  nothing itself, and under WSL's mirrored networking its sshd
  listens on the Windows machine's LAN addresses as well as the
  tailnet, behind Windows' firewall alone. The two share
  `profiles/workstationLinux.nix` (ssh, tailscale, store hygiene,
  nix-ld, git), which the flake does not export.
  `workstationDarwin` carries the mac equivalent: Touch ID on
  `sudo_local` (the darwin half of "Sudo asks") and zsh. `server`
  is the headless box: documentation off, fwupd off, networkd with
  the link as its online signal, and a
  console that blanks after five idle minutes (`consoleblank=300`),
  so a screen left attached powers down. What every profile
  installs is `git`, since the CLI clones, and on the Linux seat
  `libfido2`. Every scalar value is `mkDefault`, so a host
  overrides the one option rather than opting out of the profile.
  A list merges instead: any normal-priority definition, NixOS's
  own included, discards a `mkDefault` list whole, so a profile
  adds its list entries at normal priority and a host overrides an
  entry the way that list's consumer allows (the kernel takes the
  last of a repeated parameter, so `lib.mkAfter [ "consoleblank=0" ]`
  keeps a console lit).
- **Per-host modules (layer 3)** are free-form NixOS/Darwin
  modules (service enables, home fragments, host extras) —
  operator filenames, no framework path conventions. Hardware is
  not in them: the disk is roster data and the facter report sits
  at its default path (see Hardware).
- **Fleet manifest** — the `mkFleet` args attach a profile to each
  host; the manifest reads as "I have a server, a desktop, a
  workstation, a screen, a phone." A machine that carries other
  hosts as containers names them under `guests`; the guests' own
  entries do not change (see "Guests").

Source-tree layout inside the framework: kind-first
(`modules/<kind>/`), with `nixos.nix`/`darwin.nix` platform
siblings beside each kind's `default.nix`. Nothing self-gates on
`pkgs.stdenv`: the platform baseline names the sibling it wants
(`modules/baseline-darwin.nix` imports `identity/darwin.nix` and its
peers, `baseline-nixos.nix` the `nixos.nix` ones), and a service's
sibling is named by the profile that imports it through the
platform-keyed export table. A module that ends up on a host is one
some module list asked for by path, never one a conditional selected.
The registry is the explicit index + flake output table — no
`readDir`, and no `pathExists` beyond principle 14's named path
exceptions (`facter.json`, `/etc/nixhold/fleet.key`, `flake.nix`,
the `.age` extension, committed pubkeys under `layout.keysDir`).

**Infra activates from data, no `enable` knob.** Every infra
module is in the server-side bundle and guards on the data it
consumes (`mkIf (httpEndpoints != [])`). A host with no HTTP
endpoints runs no caddy. Replacing caddy = writing a parallel
consumer of the same `expose` data, not flipping a flag.

**No service runs as the operator uid.** A service module that
needs a uid gets a dedicated one: `DynamicUser` when the unit owns
nothing but a `StateDirectory`, a static user when file ownership
has to stay stable across restarts. Groups exist per data flow —
one group per "these units share this directory" — never a shared
`services` group, and the operator's primary group `users` is not
a sharing mechanism. The operator's uid is the seat a browser, an
editor plugin, a self-updating binary and the assistant all run
under; a service borrowing it hands every one of them the
service's data and its ability to write the service's state. Not
an assertion: the framework can't tell a deliberate
`User = <operator>` in a host module from an accident, so the rule
is lint rule `10-service-user` (see `nixhold lint`).

**One hardening set.** `inputs.nixhold.lib.hardening` is the
`serviceConfig` every framework or fleet unit starts from: no new
privileges, a read-only system and no home, the kernel and other
processes hidden, no namespaces, an empty capability set, unix and
inet sockets only, the system-service syscall set, a 0077 umask. A
unit merges it and names each exception as the systemd key set to
its permissive value beside the reason: `PrivateDevices = false`
with a `DeviceAllow` for a GPU, `MemoryDenyWriteExecute = false` for
a JIT, `ReadWritePaths` for a directory written outside the state
directory, `CAP_DAC_READ_SEARCH` in the bounding set for a copier
reading a directory closed to root's own uid. The framework's own
oneshots (`tailscale-caddy-cert`, `caddy-tls-reload`,
`backup-taskchampion`) take it; nixpkgs-owned units keep nixpkgs'
hardening. A unit whose sandbox is a second copy of the block is the
failure the set exists to end, and lint rule `14-service-hardening`
reports every unit defined outside nixpkgs that runs a command and
carries no `NoNewPrivileges`.

**What the set means at uid 0.** `CapabilityBoundingSet` bounds the
effective and permitted sets too (systemd.exec(5)), so a unit at uid
0 that takes the set holds no capability: it reads and writes only
what any user could, which is what the owner and mode bits of
another uid's files say. A copier or fetcher therefore either runs
as the owning user (`tailscale-caddy-cert` is `User = caddy`, and
tailscaled issues the node cert to that uid through
`services.tailscale.permitCertUid`) or names the capabilities it
needs, each with its reason (`backup-taskchampion` reads a
`DynamicUser`'s state directory with `CAP_DAC_READ_SEARCH` and
`CAP_DAC_OVERRIDE`, and hands the `-shm` sqlite creates back to the
database's owner with `CAP_CHOWN`). Capabilities are not the whole
grant: `SystemCallFilter` drops `@privileged`, and a filtered
syscall is SIGSYS rather than EPERM, so a unit that keeps a
capability out of that group adds the group back (`@chown` beside
`CAP_CHOWN`). Both halves are runtime facts an eval cannot see,.

**Per-host home-manager**: `nixhold.home.extraModules` (list of
deferred modules), wired into
`home-manager.users.<operator>.imports`. An option, not a
sibling-file convention.

**Identity auto-wiring (principle 3).** What one `identity` sets,
all `mkDefault` unless named:

| Surface | Wiring |
|---|---|
| system user | name, home, gecos = `fullName`, uid 1000, shell zsh (named exception: normal priority) |
| groups | `wheel` at normal priority (a fleet's own list merges rather than replaces), plus `networkmanager` whenever NetworkManager is enabled |
| nix | `trusted-users`; `nix-command` + `flakes` enabled in the baseline, since every verb needs them on every host |
| home-manager | the user's HM module; `home.stateVersion` tied to the system's on NixOS; git author `name = username`, `email = email`, gated on `programs.git.enable` |
| console password | `nixhold.secrets.password` declared by the NixOS identity module, `required = true` there (it is the way in when ssh is not), **fleet scope** — one password for every NixOS host (see Secrets) |
| outbound ssh | `nixhold.secrets.identity` — the fleet's single outbound key, **fleet scope**. `IdentityFile ~/.ssh/identity` on every fleet-peer matchBlock, gated on the secret being `active`. A peer's block answers to its fleet name and every address, the names its known_hosts pin covers, because ssh matches the destination as typed and the CLI types the address; never `IdentitiesOnly`, there or in the framework-owned `Host *` block, so an agent-held token key is offered alongside it (see "Login keys") |
| git signing | `programs.git.signing = { format = "ssh"; key = "~/.ssh/identity.pub"; }`, gated on `identity.active` + `programs.git.enable`. Named, never automatic: `signByDefault` stays off, so `git commit -S` signs and a plain commit does not (see "Signing is opt-in") |
| global env | `nixhold.secrets.env` (fleet scope) sourced into every login shell of the operator, both platforms, gated on `env.active` (see Repositories & env) |
| forge ssh | one matchBlock per distinct forge host derived from `nixhold.repositories.*.url`, plus github.com for the fleet repo itself whenever `layout.repoUrl` is set — `IdentityFile ~/.ssh/identity`, `IdentitiesOnly`, no `User`, `ConnectTimeout 10` and `ServerAliveInterval 15`. The two timeouts make a forge that stops answering fail a fetch or push in under a minute. Without them the connection waits out the kernel's SYN retries, or forever once connected, and the CLI's background fetches show nothing while they wait. The installer's clone command carries the same two |
| sudo | `security.sudo.wheelNeedsPassword = true`, stated so no imported module's default (NixOS-WSL's is off) can lower it. `wheel` membership is the whole grant; the framework writes no `security.sudo.extraRules`, so sudo asks for the operator's password (see "Sudo asks") |
| store hygiene | every shipped profile runs weekly `nix.gc` (`--delete-older-than 14d`) and `nix.optimise`; on darwin with the explicit launchd interval `nix.gc.automatic` needs |

**Sudo asks.** The login key activates closures; a password on
sudo is what separates *code running as the operator uid* — the
browser, editor plugins, self-updating binaries, the assistant —
from root. That separation is worth one prompt, so there is no
`NOPASSWD` rule and no `SETENV`. Three consequences, all of them
the framework's job rather than the operator's:

- **The `password` secret is `required = true` on NixOS** — though
  for a reason that outlives any sudo posture: it is the way in
  when ssh is not. A host with no console password is unreachable
  the moment the network is (an unjoined tailnet, a broken
  interface, a reformat at the machine's own keyboard), with a
  locked account and no way to log in and fix it. Requiring it
  costs nothing past the first host: `password` is fleet-scoped,
  and the first `host add` mints the one ciphertext before any host
  is installed, so every later host finds it already provisioned.
- **Every remote verb that elevates asks on the operator's
  terminal, once per process.** The CLI's own escalations (`host
  key --remote`, `logs`, the fleet-key install) prompt once, cache
  the password for the process, and feed it to the target's `sudo
  --stdin` (see "Remote privilege escalation" in `cli/lib/ssh.sh`).
  `deploy` hands activation to `nixos-rebuild --elevate=sudo
  --ask-elevate-password`, whose prompt is its own `getpass` and
  cannot take the cached password, so anything nixhold reads before
  it must not escalate: `/etc/nixhold/fleet.pub` is `0444` and is
  read over plain ssh. One prompt per host per routine deploy is the
  accepted cost; a deploy that also installs the fleet key prompts
  twice, and a verb that touches several hosts prompts per host.
- **The console password is the recovery path.** It is what the
  operator types at the machine's own keyboard when the tailnet
  has not joined and ssh is scoped to it (see "sshd exposure
  follows the topology" under Network exposure).


