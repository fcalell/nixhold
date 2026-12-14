# CLI

One bash CLI, 23 verbs. Access: bare `nixhold` post-install
(`programs.nixhold.enable`, default on) or `nix run .#nixhold --
<verb>` pre-install. No separate installer apps, no
per-subcommand flake apps.

**Fleet-root resolution — verbs work from anywhere.** Fleet
context resolves as: `$NIXHOLD_FLEET` → upward walk from `$PWD` to
the nearest `flake.nix` that calls `mkFleet` (wins inside any fleet
checkout, e.g. a second worktree; the framework checkout is a flake,
not a fleet) →
`programs.nixhold.fleetDir` (default
`<nixhold.home.repositoriesPath>/<repo-basename>`, the basename
derived from `layout.repoUrl`; the module bakes the value into the
wrapped CLI). When the resolved directory doesn't exist — a
fresh machine after an ISO install — the CLI offers to clone
`repoUrl` there, through the `identity` key either way: unwrapped
by the CLI on the installer, named by the host's ssh config on a
fleet machine (see "The clone credential is the `identity` key").

```
nixhold host add [<name>] [--install <user>@<ip>]
                                                    the walk: name, arch, profile, networks,
                                                    secrets, then "install now?"; the first host
                                                    also mints the operator identity + fleet key
nixhold host install [<name>] [--remote <user>@<ip>] [--disk <by-id>] [--yes]
                                [--repo <owner/repo> --keys <dir>]
                                                    reformat a host; the picker adds "new host…";
                                                    stages the fleet key + a fresh ssh host key;
                                                    --repo/--keys: darwin, no checkout yet
nixhold host key <name> [--remote <user>@<ip>] [--yes]
                                                    record the machine's live ssh host pubkey;
                                                    (re)install the fleet key when it differs
nixhold host remove [<name>] [--yes]
nixhold deploy [<name>…|--all] [--mode switch|boot|test] [--dry-run] [--target <addr>]
                                                    no name: this machine; --all: every host it
                                                    can activate; several: in order
nixhold update [--all]                              git pull → new pin files → baseline eval →
                                                    nix flake update → moved inputs and pins →
                                                    eval gate → commit → deploy (same host rule); a failed
                                                    gate restores the lock and the pin files
nixhold repo [status]                               every checkout on this machine: branch,
                                                    ahead/behind, dirty, missing
nixhold repo pull                                   fetch all, fast-forward; offers for the rest
nixhold repo push                                   the ones ahead, current branch, never forced
nixhold repo commit                                 walk the dirty ones: a message each, drafted
                                                    when programs.nixhold.repo.draft is set
nixhold status [<name>] [--fleet]
nixhold lint [--strict]
nixhold logs [<host>] [<service>] [--lines N] [--since <when>] [--follow]
nixhold secret list [<host>] [--fleet]              no host: the fleet inventory + the keys tree;
                                                    a host: its declared secrets by category
nixhold secret edit [<host>] [<name>]               missing: provision; present: edit; a lone
                                                    non-host argument resolves across the fleet
nixhold secret show [<host>] <name>                 print one plaintext over the operator route
                                                    (both: `network/<name>` is that tailnet's
                                                    API client, keys/networks/<name>.age)
nixhold secret rekey                                re-encrypt everything to the current
                                                    operator lines + fleet key
nixhold secret rotate                               new fleet key → rekey → "next: nixhold deploy"
nixhold operator enrol [<label>]                    a token: login key + age recipient, both
                                                    files written, rekey, commit
nixhold operator remove <line>                      the reverse: drop the lines, rekey, commit
nixhold operator check                              open the fleet key over every committed route;
                                                    the passphrase is also proved against the
                                                    `operatorPassphrase` hash it is typed for
nixhold service new <name>
nixhold iso [--flash <device> | --wsl]              the ISO, or with --wsl the WSL installer
```

Rule: each verb is a real operator action, not a flag-shaped
alias. Host listing is `status --fleet`, diffing is `deploy
--dry-run`, secret checking is `lint`, and putting a drifted
machine back on the map is `host key`. There is no `host
rotate-key`: rotating the key that decrypts is `secret rotate`,
and a machine's ssh key is replaced by reinstalling it or adopted
by `host key` — the dispatcher says so when the old name is typed.
`secret list` is the
one exception to "no listing verbs": once secrets are declared by
their consumers the operator no longer knows what exists, and the
answer is the plan `secret edit` will follow — grouping, optional
vs required, what the fleet holds. `status`'s secrets table stays
the one-glance summary, in the same three states.

**Tables.** Every listing a verb prints (`secret list`, `status`,
`repo status`) is one renderer, `nh_table`: a rounded box with
columns as wide as their widest cell, and sections as rules across
it. On a terminal, the last column, the free text, is cut with `…`
so the box fits the screen, the header is bold and state words are
colored (done green, a look yellow, a block red). Piped, every cell
is whole and no escape is written, because a pipe reads the data.
`gum table` is not the renderer: its print mode ignores the terminal
width.

**Walkthrough shape.** The operator is walked, not quizzed:

- An omitted argument opens a picker built from the fleet view when
  a terminal is attached, and is a usage error when none is (scripts
  pass the arguments). Picking is the confirmation; `--yes` stands
  in for it in scripts. `deploy` is the one verb with no picker: an
  omitted host is this machine, `--all` is every host it can
  activate, and naming is the confirmation.
- Every verb prints its plan before the first write, commits what
  it generated, and ends with the single next command. A
  *condition* is not one: `host install` reads the machine it just
  imaged (`nixhold.services.tailscale`) and closes with the steps
  that host actually needs, because whether it joins the tailnet on
  activation or by a one-time `sudo tailscale up` at its own
  keyboard is declared — `authKeySecret` set or not, and never set
  on darwin, which has no auth-key file.
- Prompts default from what is already known: the arch of the
  machine being installed, the fleet's only network, the pinned
  nixpkgs release (`lib.trivial.release`) or nix-darwin's
  `system.maxStateVersion` for `stateVersion`. A question whose
  answer the fleet cannot use — a public address in a fleet with
  no internet network — is not asked.
- One fleet-view eval per process: `nixhold.fleet` (hosts, arch,
  networks, derived addresses) is read once from any host into the
  scratch root; pickers, platform dispatch and address resolution
  read it. No per-verb roster probes. A verb that rewrites
  `hostsFile` drops the memo.
- Identity on first need (see "Operator routes"); required
  secrets on first deploy or install (see `secret edit`). A verb
  that must *read* a ciphertext opens the route the fleet has; one
  that only writes new ones never asks.

Notable shapes:

- **Install is local-first.** No `--remote` means install *this*
  machine — guarded by the installer-environment marker both
  installer images set: outside them, local mode asks for the
  address of the booted
  installer (or refuses without a terminal), so a fleet machine
  can't be formatted by accident. No hostname auto-detection — the
  guard is the environment marker.
- **The installing CLI is the fleet's.** A bare machine is reached
  by a CLI that came from somewhere other than this fleet's lock:
  the one baked into an installer image (the fleet's pin *when the image was
  written*) or the one an operator types a url for on a fresh Mac
  (`nix run github:…#nixhold`, whatever HEAD is that day). Either
  can be older or newer than the framework modules the host is
  about to be built from. So a verb that **cloned a checkout in
  this process** re-runs itself at that checkout's pin —
  `nix run <checkout>#nixhold`, which resolves because
  `mkFleet` re-exports the framework's `apps`. The checkout goes in
  as a plain flake ref, not `path:<checkout>`: a work tree is a git
  flake, and `path:` would copy all of it (`.git`, every `result`
  symlink) into the store a second time. The image's copy is
  a bootstrap: route, clone, hand over.
  - For an install, only after a clone this process made; for
    `update` and `deploy`, after every checkout sync (below). Either
    way only when the store paths differ. The gate compares
    `$NIXHOLD_SELF` with the checkout's own
    `packages.<system>.nixhold`, so it measures the
    derivation, not the revision. A fleet follows its own nixpkgs
    into the framework, which makes the fleet's CLI a different
    build from `nix run github:fcalell/nixhold#nixhold` even at the
    same framework rev: a Mac bootstrap always hands over. The ISO
    is the case that matches and continues in place, since its CLI is
    built under the fleet's own pkgs (`lib/installer-iso.nix`), so
    an image written from the pin the checkout still holds is that
    same store path. Sources run directly export no
    `$NIXHOLD_SELF` at all and never hand over: a dev run out of a
    framework checkout must not be silently swapped for the
    fleet's.
  - The clone is recorded as a file under the process scratch root,
    not a shell variable: `nh_clone_fleet` runs inside
    `$(nh_fleet_root)`, whose assignments a subshell throws away.
  - As a **child**, not `exec`: the dispatcher's EXIT trap owns the
    scratch root, and `exec` would leave the plaintext it holds on
    disk. The child's exit status is the run's.
  - `$NIXHOLD_REEXEC` marks the child. No guard is needed against a
    loop: the child is the pinned path, so its own check finds
    nothing to hand over, and a pin the run itself moves (`update`
    moving the framework input) still hands its deploy over.
    `$NIXHOLD_BOOTSTRAPPED` carries "this checkout was cloned into the framework's default
    directory" across the handover, so the child still relocates it
    to the host's `fleetDir`.
  - The operator's route opens once per process, so the handover
    costs one more touch (or passphrase) right after the clone.
  - `update` and `deploy` hand over too, right after their checkout
    sync: a pull that moves the pin moves the fleet's CLI, while the
    one installed on the machine moves only when a deploy succeeds,
    so a fix to either verb would otherwise never reach the machine
    whose deploy needs it. The check costs one evaluation (about 2
    s). `update` passes the HEAD it found before its pull as
    `$NIXHOLD_UPDATE_HEAD_BEFORE`, so the child still sees what the
    pull brought; the deploy that `update` ends with checks again,
    because the update may have moved the framework input itself.
- **Both install paths build into the target store.** The ISO's
  `/nix/store` is an overlay whose writable layer is an *unsized*
  tmpfs (`iso-image.nix`: `options = [ "mode=0755" ]`), so it is
  half of RAM no matter how large the disk being installed is, and
  the root the build scratch would land on is another one. A
  closure built there is capped by memory, and a graphical host —
  more so one whose roster entry carries a guest, whose toplevel
  is part of it — does not fit. So both paths build with
  `--store /mnt` once disko has mounted the target: the chroot
  store `nixos-install` builds into for its own `--flake` form.
  `nixos-install --system` then sets the
  profile with `--store /mnt` too, finds the closure already
  there, and copies nothing. `--extra-substituters
  auto?trusted=1` keeps the installer's own store a source, so
  what it already realised is reused rather than re-fetched, and
  `TMPDIR` under `/mnt` moves build scratch off the RAM-backed
  root. The ceiling is the target disk; RAM only holds the
  evaluator.
- **`host add` ends in the install question; `host install` is the
  reformat.** The install picker lists every host whose install route
  this machine can run (a NixOS host's ISO route anywhere but the WSL
  installer, a WSL host inside it, a darwin host on that Mac) plus "new
  host…", which hands off to `host add` — whose own last step is the
  install question. `host install` reads the route from the host
  (a guest of a machine, an Android device, darwin, `wsl.enable`, or
  the ISO) and refuses a guest and an Android host, which install
  nothing, and a route this machine cannot run.
- **Generated files are committed by the verb that generated
  them, on every machine.** Roster entry and its `disk`, host
  pubkeys, the operator identity, the fleet key, `keys/login.pub`,
  ciphertexts,
  facter report: each verb `git add`s and commits exactly the paths
  it wrote, never a blanket commit, and hand-edited files stay the
  operator's. A generated header is a Conventional Commit of at
  most 60 characters (`host(<name>): pubkey`, `keys: fleet key`,
  `secrets: rekey to fleet key`); a batch whose names overflow the
  ceiling commits as a count. A verb pushes in two cases: on either
  installer image it pushes what it committed, since the ISO's
  checkout is gone at the reboot and the WSL installer's becomes the
  host's; and before a machine builds the fleet it pushes HEAD,
  since the machine fetches the pushed sha — every install route's
  commit, and `deploy` when the forge is behind. Everywhere else the
  push is the operator's. The
  scaffolded NixOS host module is the `stateVersion` line alone:
  hostname, platform, disko and the facter pointer are all
  framework-set.
- **Darwin install is fresh-machine complete.** Preflight before
  anything is written: the login account is `identity.username`
  (home, HM attachment and agenix ownership all key off it),
  Command Line Tools are present (`xcode-select -p`), and the Nix
  is vanilla (nix-darwin refuses activation when
  `/usr/local/bin/determinate-nixd` exists and `nix.enable` is on).
  The first switch's "Unexpected files in /etc" refusal is handled
  in place: the files nix-darwin names are moved to
  `<file>.before-nix-darwin`, the switch is retried once. After
  activation the verb waits (bounded) for `/run/agenix` to hold
  every active secret — agenix on darwin decrypts asynchronously
  under launchd — kickstarts `system/activate-agenix` once if it
  does not, then switches a second time so home-manager derives the
  `.pub` files. It writes `/etc/nixhold/fleet.key` + `fleet.pub`
  with sudo before the first switch, and records the Mac's live ssh
  host pubkey as `keys/hosts/<mac>.pub` — a Mac's key is the
  machine's own, never one the framework mints. On a machine with
  no fleet checkout, `--repo
  <owner/repo> --keys <dir>` — the directory holding
  `identity.age`, and `operator.age` when the fleet keeps one —
  clones with the `identity` key before any of that, the same
  ciphertexts the ISO bakes, read through the same
  `$NIXHOLD_IDENTITY_FILE` / `$NIXHOLD_CLONE_KEY_FILE` path. The
  clone lands in the framework's checkout directory
  (`lib/defaults.nix`, baked into the CLI package as
  `$NIXHOLD_REPOSITORIES_DIR` beside `$NIXHOLD_LOCK`), because a Mac
  with no fleet has nothing to evaluate. `programs.nixhold.fleetDir`
  is readable the moment the checkout exists, so the verb then moves
  it there — a fleet that overrides `nixhold.home.repositoriesDir`
  ends with one checkout rather than two.
- The CLI reads config via `nix eval --json
  .#<platform>Configurations.<host>.config.nixhold.<path>`; data
  is shaped in Nix, rendered by the CLI. Per-option docs =
  `nixos-option`; no doc generator.
- Eval cost: nix's eval cache is the cache; no CLI caching layer,
  no `--fast`.

Implementation: bash + gum, one `writeShellApplication`, one
dispatcher sourcing per-verb scripts (`cli/<verb>.sh`, shared
helpers in `cli/lib/`). Lint rules are per-file scripts under
`cli/lint/rules/` discovered by the lint runner (allowed: the CLI
reading its own rule dir is not framework eval). Exit codes: 0
ok, 1 user error, 2 framework error, 3 lint violation. Output:
plain text, `--json` passthrough where structured; gum only where
a TTY exists.

### `nixhold status` — declarations, plus one live line

Declaration-side (works with hosts down): enabled services,
their expose endpoints, and each declared secret with its category,
scope, and ciphertext present or missing; `--fleet` = one line per
host, a guest's marked `guest of <machine>`, and declaration-only.
An Android host shows its plan: packages with versions, removals,
settings, launcher, owner. One live line, `provisioning:`, for a
single NixOS or darwin host: the state of its `nixhold-*` units
(see "Provisioning"), read on this machine when the host is this
machine (the same test `deploy` makes, so both verbs answer it the
same way) and otherwise over the connection `deploy` uses
(`systemctl --user` and `systemctl` for the system-scope checks on
NixOS, `launchctl list` on this Mac):
`ok`, the failed and retrying units by name, `unreachable`, or what
the read said when it failed for any other reason; a
host being down never fails the verb. This is the one live probe,
and it exists because a provisioning unit's failure is otherwise a
line in a boot-time journal nobody reads: the point of
provisioning-as-units is that a verb can answer "did the machine
reach what it declares", and a `nixhold.checks` unit is the same
answer for what the fleet asserts about its services (see
"Provisioning"). Anything richer is `nix eval` / `nixos-option` /
`nixhold logs`. Never a dashboard.

### Where a host is built

**A host builds itself from a pushed commit, and the operator's
machine never instantiates another machine's system.** The flake
reference every activation evaluates is the fleet repo at the
forge, at one commit:
`git+ssh://git@github.com/<layout.repoUrl>?ref=refs/heads/<branch>&rev=<sha>`,
where the sha is the operator checkout's HEAD. Before a verb touches
a target it syncs the checkout with the forge (below), pushes HEAD
when the forge is behind it, and prints its plan line `<host> @
<sha>`, so what the target builds is what the forge holds and what
the operator can check out again. `system.configurationRevision` carries the same
sha into the generation, and `nixhold status <host>` reads it back
(`nixos-version --configuration-revision`; `darwin-version` on a
Mac). Nothing but commands crosses the operator's ssh connection:
the target fetches the fleet over its own copy of the `identity`
key (every host's baseline renders the `github.com` block on it,
see "Repositories & env"), fetches its inputs by the lock from
their forges, substitutes from the caches, and evaluates with its
own eval cache.

**The checkout meets the forge before a verb commits or builds.**
Every seat holds its own clone, and nothing moves one when another
pushes, so a verb that trusted its HEAD would build a checkout that
fell behind, and its push check, read off a tracking ref nobody
fetched, would agree. `deploy` and `host install` sync once, before
they read the roster: a dirty checkout is refused, the branch is
fetched, HEAD fast-forwards when the forge is ahead, and a checkout
that has diverged from the forge is refused with the commits on
each side named. An unreachable forge stops the verb on every
platform. The verb's own commits then land on the forge's tip and
push as a fast-forward. `update` runs the same sync on a tree it
lets be dirty, since a fast-forward only touches files the operator
has not edited and git refuses the rest. On a terminal a refusal
comes with the offer `nixhold repo pull` makes (commit the dirty
work, rebase the diverged branch; see `nixhold repo`); declined, or
with nobody to ask, the refusal stands. No verb rebases, merges or
commits the operator's work unasked.

**Build as the operator, activate as root** — one shape on every
platform, local or remote. `nix build --no-link --print-out-paths
<ref>#nixosConfigurations.<host>.config.system.build.toplevel`
(darwin: `darwinConfigurations.<host>.system`) runs as the operator
user, whose ssh config names the key; the out path it prints is
then activated under the one sudo the verb already holds:
`nix-env -p /nix/var/nix/profiles/system --set <out>` (not on
`test`) and `<out>/bin/switch-to-configuration <mode>` under
`systemd-run`, so a dropped ssh connection does not kill the switch
(the invocation nixos-rebuild uses); on darwin, `<out>/activate`.
`nixos-rebuild` and `darwin-rebuild` are not on the CLI's path:
each is a wrapper over exactly these two steps, and both re-evaluate
as root, which on this shape is a fetch with no key. Local and
remote differ in transport alone: the same two steps over `sh`, or
over `nh_ssh` for the build and `nh_ssh_sudo` for the activation.
`--dry-run` is `nix build --dry-run` of the same attribute.

**An installer has no identity of its own, so it gets a clone.**
`host install` is the one verb whose target cannot fetch: the fleet
ISO holds `identity.age`, not its plaintext, and the operator route
that opens it is on the operator's seat. So the install ships the
plaintext `identity` key into the installer's RAM (`/root/.ssh`, a
tmpfs, the same boundary the ISO's own unwrapped identity lives in)
and clones the fleet there at the same sha, and the disko and
build that evaluate it there fetch a private input with the same
key; every build on an
installer is `<clone>#…`, a clean checkout at the pushed commit, so
`self.rev` is the sha a running host would see. The ISO path is the
same sequence with the clone the CLI already made, and a Mac's first
switch builds from the clone `--repo/--keys` made, for the same
reason (no ssh config yet). Order, on every install path: hardware
report → commit and push (roster `disk`, `facter.json`,
`keys/hosts/<host>.pub`, any minted secret) → the clone at that sha
→ disko → keys staged into `/mnt/etc` → `nix build --store /mnt` →
`nixos-install --system` → reboot. The report comes first so the
build reads a committed tree. The `--remote` target is the fleet
installer ISO booted on the machine: it carries git, nix, disko and
nixos-facter and pins the forge's host keys. nixos-anywhere and its
kexec image are not used: that image ships no git,
and a target that cannot clone cannot build here.

**A WSL host is installed inside the distro it becomes.** A host
with NixOS-WSL's `wsl.enable` (the `workstationWsl` profile sets it)
has no disk to image: Windows imports a distro from a file. That file
is the fleet's WSL installer (see "Fleet installer images"), generic
like the ISO and as thin, and `host install` of the host runs inside
it, which the CLI tells from the ISO by the installer marker on WSL's
kernel; the WSL installer installs nothing else, and no other machine
installs a WSL host. The clone is the ISO's: the image points the CLI
at a directory under the framework's checkout directory in the
operator's home, the CLI clones there over the baked `identity` key,
and since the distro keeps that checkout, it moves to the host's
`programs.nixhold.fleetDir` first when that names another place.
Order: the steps the ISO route takes before it writes a machine, in
the same code (the tailnet re-mint → the required-secret walk → host
key and fleet key staged → commit and push of `keys/hosts/<host>.pub`
and any minted secret) → the staged tree extracted over the running
root → `nix build` of the host's toplevel from the checkout as the
operator → the system profile set and `switch-to-configuration boot`
as root. `boot`, not `switch`: WSL sets the running hostname from
`/etc/wsl.conf` when the distro starts and a switch only rewrites
`/etc/hostname`, so the host's services, its tailnet join among
them, would start under the installer's name. NixOS-WSL activates
the profile's generation before it starts systemd, which sets the
hostname from `/etc/hostname`, so the operator's restart of the
distro from Windows, which the verb prints, starts it as the host;
the user is the fleet identity's in both systems, so one restart is
enough. The distro joins the tailnet on that start and is reached by
ssh there. From then on it is a NixOS host like any other: `deploy`
runs `nix build` on the distro, over ssh (in place when run on it),
from the forge at the pushed sha.

**Android** is built on the seat on every deploy, not only the
first: a Shield runs no Nix, so its plan is built where the operator
is and converged over adb (see "Android hosts").

Turned down for this (see "Rejected"): `nixos-rebuild
--build-host`, `nix build --eval-store auto --store ssh-ng://`, and
`nix copy` of the fleet source. The first two instantiate on the
operator's machine and copy the derivation closure — every
derivation and every source it references, one ssh round trip per
path, thousands of them after an `update`. The third moves one
path, but what it names is a snapshot of a working tree, not a
commit anyone can check out again.

### `nixhold deploy`

Daily verb, on the shape of "Where a host is built": the target
fetches the fleet at HEAD's sha from the forge, builds as the
operator and activates as root. **This machine** is the fleet host
whose name is the local hostname (reliable: the framework owns host
naming), or on a Mac the fleet's only darwin host when the hostname
matches none (the fleet name and the macOS/MDM hostname routinely
differ). Local iff `<name>` is this machine; local and remote run
the same two steps, over `sh` or over the operator's ssh (`nh_ssh`
for the build, `nh_ssh_sudo` for the activation — one password
prompt per CLI process, see "Sudo asks"; a deploy with no terminal
is a usage error rather than a hang). Remote darwin: refused
(deploy Macs locally). Android: a converge over adb from whichever
machine runs the verb (see "Android hosts"). The address comes from
`derived.address.<name>`: the tailnet entry when it resolves,
otherwise the first non-null address of any other network;
`--target <addr>` overrides (single host only). Modes: switch
(default) / boot / test, a usage error on an Android host or a Mac.
Zero, one or several hosts: none means this machine (a usage error
on a machine that is not a fleet host); `--all` means every host
this machine can activate (every NixOS host and every Android host;
a darwin host only when this Mac is it); explicit names deploy
exactly those. A guest's name resolves to its machine (see
"Guests"). No picker and no confirmation: the name, or `--all`, is
the intent, and the verb prints its plan line, `<host> @ <sha>`,
before the first host. Several deploy in order, continuing past a
failure and reporting at the end.

Before the roster is read: the checkout meets the forge (see "Where
a host is built"). Before the first target: HEAD is pushed when the
forge is behind it. Per host: required secrets with
no ciphertext are provisioned before the build; then the target's
fleet key is ensured — read `/etc/nixhold/fleet.pub` over plain ssh
(it is `0444`), and when it is missing or differs from
`keys/fleet.pub`, decrypt `keys/fleet.key.age` over one operator
route and install it. No rekey, ever: a host added to the fleet
inherits `env` and every shared repository env because it holds the
key those ciphertexts were already written to, so declaring the
repository and deploying is the whole flow. A guest deployed for the
first time (its state directory absent on the machine) gets its
tailnet auth key re-minted first when the network's API client is
committed (see "The tailnet's API client"): the guest has no install
step, so this is its install. After activation, on a NixOS host, the
verb resets and starts the `nixhold-*` units, user scope and the
system-scope checks alike — sd-switch starts only what the closure
changed, so the deploy that fixes a unit's cause is what has to run
it again, and a unit that is done skips on its condition. A launchd
agent needs no such kick: its `KeepAlive` retries unbounded. Then
the verb reads those units and prints them (the read `status`
makes), `failed` and `retrying` as warnings and a unit still running
as a line of its own: activation succeeding says the closure is in
place, not that the checkouts it declares exist. Tradeoffs
accepted: a tiny VPS builds its own closure (substituters cover
most), and every target fetches the fleet and its inputs itself, so
it needs the forge and the caches reachable.

### `nixhold update`

The checkout meets the forge, dirty allowed (see "Where a host is
built"; skipped without an upstream), the pins that have no file yet (see "Pins"), a baseline
eval of every host, `nix flake update`, every pin resolved against
its `latest`, then what moved: inputs from the lock diff, `<input>:
<old rev> → <new rev>`, and pins by manifest, `<pin>: <old> → <new>`.
Then the eval gate, and a hand-off to `deploy` under its host rule:
this machine, or every eligible host with `--all`. A run where
neither the checkout, an input nor a pin moved stops after the
baseline. The lock and the pin files are committed by the verb,
subject `flake: update <what>` naming what moved (inputs, pins, or
both): they are generated files, and `deploy` builds from a pushed
commit, so the hand-off finds a clean HEAD and pushes it.

**The eval gate.** One `nix eval` per host per side, the hosts of a
side in parallel: as many at once as the machine has cores and as
its free memory holds at one full evaluation's measured peak each
(`update.sh`). Each reads three
things off the configuration: `system.build.toplevel.drvPath`,
`config.warnings`, and the spine versions (NixOS: kernel, systemd,
glibc, openssh; darwin: openssh, nix — the list is data at the top
of `update.sh`). Evaluating instantiates without building, so the
gate covers every host from any machine: a linux host's toplevel
evaluates on a Mac in seconds. A NixOS or darwin host with no
committed `keys/hosts/<host>.pub` is not installed yet: the install
commits that key beside what the host needs to instantiate (its
tailnet key, and on the ISO route its hardware report), so until
then the host cannot instantiate anywhere. The gate reads its
warnings and spine, skips its toplevel, and says so. What it catches
is what is visible before boot — removed or renamed options, failed assertions, type
errors — and what it reports is the standard upstream signal for a
breaking change: the warnings that appeared, the spine versions that
moved. A kernel move ends the report with "reboot required", because
`deploy` activates with `switch` and a switched userland on the old
kernel is the one state a deploy cannot see.

- The **baseline** runs after the pull and before the lock is
  touched. A host that fails there is broken by the checkout, not by
  an input, and the verb stops with that finding — restoring a lock
  that never moved would report a fix that fixed nothing.
- A host that fails **after** the update fails the gate: the lock
  and the pin files are restored from their pre-update copies, what
  moved is printed beside the error, and the verb exits non-zero
  before `deploy`. The fleet never carries a combination
  that does not evaluate. All inputs move or none: the verb has no
  per-input flag, because a held input is the diverged state lint
  flags on every later run (see "Inputs: who pins what").

Not caught: a combination that evaluates, builds, boots and then
misbehaves. That is `deploy --mode boot` and the previous
generation, as before.

### `nixhold repo`

**Every checkout on the machine, as one set.** `status`, `pull`,
`push` and `commit` act on the fleet checkout (the resolved fleet
root) and on each `nixhold.repositories` entry, in that order. The
list is the declaration: `programs.nixhold` bakes the host's
repository names and expanded paths into the wrapped CLI, so there
is no directory scan and no second registry. Run in-tree, where no
module baked a list, the verb knows the fleet checkout alone. A
declared checkout not on disk is listed `missing`: cloning it is its
unit's job (see "Repositories & env"), never the verb's. Each
repository gets one line, a failure in one never stops the others,
and the verb exits non-zero when any failed.

- **status** fetches every checkout in parallel, after one line
  naming how many (`pull` and `push` fetch the same way), then prints one line
  each: branch, ahead/behind its upstream, the dirty count, or why
  there is nothing to compare (`missing`, `detached`, `no upstream`,
  `unreachable`).
- **pull** runs the sync every verb runs (see "Where a host is
  built") on each checkout, dirty allowed: the ones behind
  fast-forward, and the ones it refuses get the offers below.
- **push** pushes the current branch to its upstream when it is
  ahead and not behind. A diverged branch is refused (pull first) and
  never forced; other branches are not touched.
- **commit** walks the dirty checkouts. For each it shows the short
  status and asks. A yes commits the whole tree (`git add -A`), so
  every checkout the walk commits ends clean, and the draft sees
  exactly what commits. A partial commit is plain `git commit`. The
  message opens in `$EDITOR`, drafted when a draft hook is set. An
  empty message skips the checkout and puts the index back as it
  was.

**Offers, on a terminal.** Where the sync stops, an interactive run
offers the next step, per checkout. `deploy`, `host install` and
`update` sync the fleet checkout the same way, so they make the same
offers:

| Stop | Offer |
|---|---|
| dirty (`deploy`, `host install`) | commit it: the walk above, for that checkout |
| diverged | rebase HEAD's commits onto the upstream (`--autostash` where dirty is allowed) |
| a fast-forward refused because it touches an edited file | commit, then rebase |
| a rebase stopped on a conflict | the resolve hook when one is set, then the state is read again |

Declined, with no terminal, or under `host install --yes`, the
refusal stands as the sync writes it. An offer is only ever the
operator's yes: nothing is pushed by it, and a verb that pushes
(`deploy`) pushes the rebased HEAD as a fast-forward. A rebase the
resolve session leaves unfinished is aborted, so the checkout is
back where it was, and the refusal stands.

**Two hooks, no vendor.** The framework drafts nothing and resolves
nothing itself. A fleet names the tools:

```nix
programs.nixhold.repo.draft = null;    # executable: the change on stdin, a message on stdout
programs.nixhold.repo.resolve = null;  # executable: a brief as $1, run in the checkout, on the terminal
```

The draft reads `git status --short` and `git diff --cached`, which
is exactly what the commit will hold. Its output is the editor's
starting text, and the operator commits only what they save. A draft
that fails or prints nothing leaves the editor empty, with a warning.
The resolve hook runs with the checkout mid-rebase as its working
directory. Its brief names the repository, the branch, the upstream,
the commits on each side and the conflicted files. When it exits,
the verb reads the state: a finished rebase continues the verb, and
one still in progress is aborted. Both are null by default, and a
null hook takes its step out of the flow: the editor starts empty,
and a conflict is aborted and reported. Which assistant runs behind
them, if any, is the fleet's choice, the same way its editor is.

### Inputs: who pins what

Nested inputs are the trap this section exists for. A bare `nix
flake update` re-resolves the root inputs of the flake it runs in
and takes every nested input from the dependency's own lock; the
fleet cannot see that nixhold's nixpkgs is months old, because
nothing it runs ever asks. So the fleet declares what it builds
with: the template carries nixhold's seven root inputs and rebinds
each with `inputs.nixhold.inputs.<x>.follows`, and nixhold's lock
stops governing any fleet.

The two locks then diverge, and the direction decides what it
means:

| Fleet relative to nixhold's lock | Arises from | Guarded by |
|---|---|---|
| ahead | the normal state: `nixhold update` moves nixpkgs past what the framework last tested | the eval gate; the fix is a nixhold change, never a fleet workaround |
| behind | a partial update or a hand-edited lock: nixhold moved, an input did not | lint: no followed input locked older than nixhold's own lock for the same input |

Lint reads nixhold's lock from `$NIXHOLD_LOCK`, which the CLI
package exports next to `NIXHOLD_LIB_ROOT` (in-tree, the checkout's
own). For each of nixhold's root inputs: not declared by the fleet
means the fleet silently inherits nixhold's pin and no `update` ever
moves it (warn dev / error strict); declared and not followed is two
copies of one input in the closure (error in both modes); followed
and older than nixhold's pin is framework code on a base it was not
written for (warn dev / error strict).

### Pins

A **pin** is an upstream artifact the fleet builds from that no
flake input carries: a vendor release published outside any
Nix-readable channel. Its state is one committed JSON file, written
by the CLI and read by Nix, the way `flake.lock` is state the
operator moves and never authors. A module declares the pin where it
consumes it, as it declares a secret:

```nix
nixhold.pins.claude-code = {
  file = ./release.json;
  latest = "https://downloads.claude.ai/claude-code-releases/latest";
  manifest = "https://downloads.claude.ai/claude-code-releases/\${version}/manifest.json";
};
```

`file` is the pin file, a path inside the fleet checkout. `latest` is
a URL whose body is the current version string. `manifest` is the URL
of the release manifest at a version, `${version}` substituted; its
body is JSON with a `.version` field and is committed verbatim as
`file`. `value` is derived on the option, the file parsed, so the
declaring module reads `pin.value.version` and whatever else the
manifest carries, and holds no version and no hash of its own. A
declared pin whose file is absent throws when `value` is forced,
naming `nixhold update`; the declaration itself evaluates, which is
what lets `update` read it before the file exists.

The option exists in the NixOS, darwin, Android and home-manager
module sets. The framework's home wiring lifts the operator's
home-manager declarations into the host's `nixhold.pins`, so the CLI
reads one option per host and unions the declarations by name. A
name declared on two hosts with different fields is a lint violation,
as is a declared file that is missing, or one that parses with no
`.version`. The file's store path is re-rooted to the worktree by the
mechanism layout paths use, and a file outside the checkout is
refused for the same reason.

Kinds are a closed list of one: the manifest kind above.

`nixhold update` moves pins in the same run as the lock. A declared
pin with no file yet is written before the baseline, and staged
(`git add --intent-to-add`), because the baseline evaluates the
checkout as a git flake and a git flake does not see an untracked
file: there is no earlier state to gate against, and a checkout that
declares a pin without its file does not build. After `nix flake
update`, each pin is resolved again, `latest` then the manifest at
that version, and when the fetched manifest differs from the file's
— canonicalised, so an upstream that re-cuts a release under the same
version still counts as a move — the file is rewritten and
the move reported beside the lock diff, `<pin>: <old> → <new>`. Pin
files are snapshotted with the lock and restored with it when the
gate fails. A run where only a pin moved still goes through the gate
and hands off to `deploy`. No per-pin flag: all move or none, the
rule inputs already have. What the gate cannot see is a manifest
whose checksum does not match its binary; that surfaces as a
fixed-output mismatch at the deploy build, and it is the vendor's
inconsistency.

### `nixhold secret list`

Two answers, chosen by the argument. With a `<host>`: what that
host wants and what it has got — every secret it declares, grouped
by `category` (framework / services / repositories / operator),
one row each: name, scope, status, description. Status is
`provisioned` (ciphertext present), `missing (required)` — the
only state that blocks a build — or `optional`, which is a
standing invitation, not a defect. There is no recipients column
any more: every ciphertext reaches every host, so the column had
one value.

With no host, the **fleet inventory**: one row per ciphertext
under `secrets/` — name, scope, the hosts that declare it, status,
description — in a section per category, in the host view's order,
so an orphan and a declared-but-missing secret are both visible in
one list. Under it, the keys table: the fleet key and its recipient
line, the login keys, the committed host pubkeys, and which operator
routes the fleet holds. `--fleet`
is the per-host walk over every host. Declaration-side like
`status`; no host is contacted.

### `nixhold secret edit`

Provision-or-edit, decided by whether the ciphertext exists. Missing:
run `generator` (non-interactive) / open `$EDITOR` prefilled with
`template` / open an empty editor, encrypt to the one recipient
set — every operator line plus `keys/fleet.pub` — and
stage the ciphertext. Provisioning is encrypt-only, so it opens no
route and prompts for nothing. An `sshKey` secret has the
keygen generator by default; on a terminal the walk asks generate
or paste, so an existing key registered elsewhere is adopted rather
than replaced. Present: decrypt over the operator route (see "Identity
resolution"), edit, re-encrypt to the current recipients.

**Arguments resolve, they are not positions.** `secret edit` with
one argument that names a host is that host's walk; one that does
not is a *secret* name resolved across the fleet — a fleet-scoped
name goes straight to `secrets/<name>.age`, a host-scoped one
declared on exactly one host goes to that host, and several
declaring hosts open a picker. Editing `env` or a repository's
secret is `nixhold secret edit env`, with no host to pick, because
there is nothing per-host about it.

No name at all: the grouped walk, printed like `secret list` before the
first editor opens. It prompts only for **required and missing**
secrets; an optional one is listed with the command that would
provision it (`nixhold secret edit <host> <name>`) and never
opens an editor unasked — the fleet is full of optional secrets
now (`identity`, `env`, every repository's), and prompting for
each would make provisioning one a chore of skipping the rest. The
named form works for anything declared, optional included. When
nothing is required-missing, the existing secrets are offered to
edit.

A write to the `identity` secret seeds `keys/login.pub` from its
derived pubkey when that file is missing or empty — so a fleet
that never thinks about login keys still authorizes the one key it
has. A fleet that already lists keys there is left alone; the line
is appended by hand, and deployed. A secret with a `public` field
gets the same treatment generically: after the mint or the paste
the plaintext goes through the field's command and the result is
written under `keys/`, staged with the ciphertext, so the public
half is never a step the operator remembers. A `tailscaleAuthKey`
secret whose network has a committed API client is minted through
that client instead of a generator, and the verb opens the operator
route for it, since the client is encrypted to the operator lines
alone; the mint deletes no node, only `host install` and a guest's
first deploy do. The client itself is written by `secret edit
network/<name>` (a `client_id=` / `client_secret=` template in the
editor, encrypted to the operator lines alone, the recipient set
the fleet key uses), read back by `secret show network/<name>`,
listed in `secret list`'s keys tree and re-encrypted by `secret
rekey` beside the fleet key. Lint checks that each
`keys/networks/<n>.age` names a declared tailscale network and is
tracked; its recipient set is not readable from the file (age
stanzas carry no fingerprint), so `operator check` is the proof.

An `operatorPassphrase` secret has no editor, missing or present:
the verb prompts for the fleet passphrase, re-wraps the operator
identity with it when the fleet commits one, then writes the hash
(see "One passphrase"); a present one is re-minted, not opened,
since the string is what changes. The commit carries the ciphertext
and the wrap, and "next" is a deploy of every host that declares
the secret, since the hash is live on each of them.

### `nixhold secret show`

One plaintext to stdout over the operator route, nothing logged and
nothing written: the way to read a credential the framework minted
and a human types somewhere else, such as the syncthing GUI
password. The arguments resolve as `secret edit`'s do.

Scope changes only the path (`secrets/<name>.age` for fleet,
`secrets/<host>/<name>.age` for host). The recipient set is the
same both ways and on every host, so nothing about editing a
secret depends on which hosts declare it.

The missing-required walk is what `deploy` and `host install` run
before building. `password` is required, so the walk alone covers
it; `host add` adds one thing on top: `identity` is minted there
too, optional though it is — it belongs to registering the FIRST
machine, not to running a service, and it is the fleet's clone
credential and login pubkey. Both are fleet-scoped, so a later
`host add` finds their ciphertexts already there, mints nothing
and rekeys nothing. Other fleet-scoped optional secrets
(`env`, every repository's) stay on demand: they are provisioned
once from any host. At ISO install time
the operator route is already open, so a new host first-boots with
every required secret decryptable, and a reformat picks up secrets
declared since the last deploy (generators run non-interactively;
templates open `$EDITOR` on the console).

### `nixhold secret rekey` and `secret rotate`

`rekey` is the same write over every ciphertext under `secrets/`,
plus `keys/fleet.key.age` back to the current operator lines. It
mints the fleet key first when `keys/fleet.key.age` is missing —
which is what makes it the migration path for a fleet laid out for
per-host recipients — and seeds `keys/login.pub` from the
`identity` pubkey when that file is absent. It is the verb an
operator-recipient change ends with, and `nixhold operator
enrol|remove` is that change with the rekey inside it (see "Three
fleets, one code path"). Nothing else calls for it — not a host
joining, not one leaving.

`rotate` is rekey with a new fleet key in front: generate,
re-encrypt everything to it, and end with the one next command,
`nixhold deploy`, which is what carries the new key to each
machine. It is the answer to a host that left the fleet with the
old key still on its disk, and to any suspicion about the key
itself. `host rotate-key` was folded into it — the ssh host key it
used to rotate no longer decrypts anything.

Both are bulk callers, so on a fleet holding both routes they ask
for the passphrase one first: a whole-fleet rekey is one prompt
that way and one touch per ciphertext the other (see "Identity
resolution").

### `nixhold lint`

Dev mode warns; `--strict` is the CI gate (exit 3). Rules, one
script each under `cli/lint/rules/`:

- every host's `profile` resolves (a host eval smoke test)
- `derived.publicHosts` length ≤ 1 (single-gateway invariant)
- every `expose.<name>.backend` references a listener declared in
  the same service's `network.ports` or `network.sockets`
- `layout.ageRecipient` is tracked and non-empty, the fleet
  holds at least one operator route (a token recipient line, or a
  wrapped identity at `layout.ageIdentityWrapped`), and
  `keys/fleet.pub` and `keys/fleet.key.age` are both present.
  Recipients with no route is a fleet nobody can read; one half of
  the fleet-key pair without the other is a fleet whose hosts
  cannot be given a key that matches its ciphertexts
- no orphan `.age` file: every `secrets/<host>/<name>.age`
  has a matching host-scoped `nixhold.secrets.<name>` on that
  host, and every `secrets/<name>.age` is declared fleet-scoped by
  at least one host. A `.recipients` file, a `secrets/shared/` or a
  `secrets/hosts/` directory is the pre-fleet-key layout — an
  error pointing at docs/procedures/migrate-fleet-key.md
- every `required` secret has ciphertext committed, except on a
  NixOS or darwin host not installed yet (no committed
  `keys/hosts/<host>.pub`): its install provisions every required
  secret, so before it they are missing by design. An Android host
  has no host key and is always checked
- secret declaration invariants: `homePath` and `sshKey` only with
  `owner = "user"`; `unit` only on NixOS and never together with
  `homePath`/`sshKey`
- every roster host has a tracked `keys/hosts/<host>.pub` (warn
  dev / error strict — an unpinned host is reachable only
  trust-on-first-use), and a tracked `.pub` for a host the roster
  does not name is an error. A NixOS or darwin host without one is
  read as not installed yet, by the update gate and the
  required-secret rule
- `keys/login.pub` is tracked and non-empty (warn dev / error
  strict): an empty list means no host authorizes anyone and an
  ISO built from it boots unreachable. A fleet mid-bootstrap, with
  no `identity` minted yet, is the one state where it is legitimately
  absent
- `10-service-user`: no `systemd.services.<unit>.serviceConfig.User`
  on a NixOS host equals `identity.username` — a service sharing the
  operator's uid (warn in both modes). Lint rather than an
  assertion: the framework cannot tell a deliberate one from an
  accident, and the rule is an opinion about module design (see
  "No service runs as the operator uid"), not an invariant the
  build depends on
- `14-service-hardening`: every `systemd.services.<unit>` on a NixOS
  host that nixhold's or the fleet's own files define and nixpkgs
  does not (read from `definitionsWithLocations`, so a nixpkgs unit
  nixhold decorates is nixpkgs') and that runs a command carries
  `NoNewPrivileges = true`, the mark of the hardening set (warn dev
  / error strict). Exemptions are a closed list in the rule
- `15-guests`: a guest is named by at most one machine, shares its
  machine's `arch`, its machine is NixOS, and it carries no `disk`,
  `guests`, `publicIp` or `publicFqdn`; every granted device path
  is under `/dev`; every `DeviceAllow` node in a guest's own units
  is within its grant (warn dev / error strict; see "Guests")
- `16-pins`: a `nixhold.pins.<name>` declared on two hosts agrees
  field for field; every declared pin file is inside the checkout,
  exists in the worktree, is tracked by git (an untracked file is
  invisible to eval) and parses with a `.version` (a missing file
  names `nixhold update`). See "Pins"
- every layout path (defaulted or overridden) exists in the
  worktree — a null `layout.ageIdentityWrapped` is not a path and
  is not checked; `layout.repoUrl` set with `secrets/identity.age`
  missing is a warning ("the ISO cannot clone")
- `13-input-floor`: every root input nixhold declares is declared
  by the fleet (warn dev / error strict), followed
  (`inputs.nixhold.inputs.<x>.follows`; error in both modes), and
  locked no older than nixhold's own lock for that input (warn dev /
  error strict). See "Inputs: who pins what"

Enforced as assertions rather than lint (they block the build):
unknown network on an endpoint, a network missing the field its
type needs, a backend naming no declared listener or one declared
as both a port and a socket, `subdomain` where
the network type forbids or requires it, malformed `pathPrefix`,
overlapping path prefixes on one FQDN, two prefix-less endpoints
on one FQDN, one FQDN reached over two network types, `auth = true`
on an internet endpoint, authenticated tailnet endpoints without
`nixhold.services.tailscale.enable`.

Not lintable: a service binding a port it never declared — no
uniform NixOS "bound ports" property; the declarative side is
linted, the binding side is trusted.

### Logs & observability posture

NixOS defaults; no shipped observability stack at 1–10 host
scale. `nixhold logs` = ~30 lines of ssh + `journalctl -u` with
passthrough flags, over `ssh -t` so the sudo prompt it elevates
through lands on the operator's terminal (see "Sudo asks").
Metrics/alerting/aggregation/dashboards are forker-composed from
standard NixOS modules. Foundation kept
cheap for later: `expose` already declares ports (future scrape
discovery); the services namespace accepts new option types;
journald is uniform; no namespace reserved before a consumer.


