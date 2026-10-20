# Provisioning

Three rules for anything a host has to *do* to reach its declared
state beyond what the closure already is: activation is pure,
provisioning is a unit, the closure over the network.

**Activation is pure.** NixOS, nix-darwin and home-manager
activation link files, set permissions and environment, and write
generated files. It runs offline, at boot, before the network and
before any login (home-manager's NixOS unit is ordered `before
systemd-user-sessions.service` and after nothing but the nix
daemon), and it runs on every boot. Nothing in it may reach the
network, wait for a secret that decrypts later, or fetch anything.
An activation step that "warns and lets the next activation retry"
retries at the next boot, under the same conditions, and so never
succeeds on a host that boots without a link.

**Provisioning is a unit.** Work that needs the network, a decrypted
secret, or a logged-in session is a systemd user service on NixOS
and a launchd agent on darwin, rendered from the declaration that
needs it, at the home-manager layer. What a unit has that an
activation step cannot:

- *Retry as the dependency.* The user manager has no
  `network-online.target` (systemd ships none in the user instance),
  so "wait for the network" is `Restart=on-failure` with
  `RestartSec=30`: the unit runs at login, fails while the link, the
  key or the forge is not there, and is re-run every 30 s until it
  exits 0, after which `on-failure` never restarts it. On NixOS the
  retry is bounded by the unit's start limit (`StartLimitBurst=60`
  in `StartLimitIntervalSec=1h`: thirty minutes, then `failed` for as
  long as the user manager lives — nothing re-triggers it but the
  next login or the next deploy, which resets and starts the
  `nixhold-*` units for exactly that reason); launchd retries unbounded
  (`KeepAlive.SuccessfulExit = false`, `ThrottleInterval = 30`).
  `KeepAlive.NetworkState` is not used: Apple documents it as no
  longer implemented.
- *Idempotence as a condition.* `ConditionPathExists=!<done marker>`
  skips the unit (does not fail it) once its work exists, so later
  logins cost one condition check. launchd has no start condition,
  so the script tests the same marker first.
- *`Type=exec`, not `oneshot`.* Both take `Restart=on-failure`, but
  home-manager's activation starts newly wanted units through
  sd-switch and waits for their start jobs. A oneshot's job lasts
  the whole clone (and aborts activation past 120 s); an exec's
  completes when the process is forked.
- *A state the verbs can read.* `failed` and `activating
  (auto-restart)` are what `nixhold deploy` reports after activation
  and what `nixhold status <host>` shows (see both), instead of a
  warning in a boot-time journal.

One renderer, `lib/provisioning.nix`, turns `{ description;
script; done?; after?; scope; }` (the unit's name is the attribute
the caller keys it under) into the systemd unit (exec, on-failure
every 30 s, the bounded start limit, `ConditionPathExists=!done`
when a marker is named) and the launchd agent
(`KeepAlive.SuccessfulExit = false`, `ThrottleInterval = 30`, the
script gating on the marker), so its two consumers cannot drift on
the retry shape. `nixhold.repositories` (next section) renders
user-scope units through it, one per checkout.

**Checks are units too.** `nixhold.checks.<name> = { script;
after?; }` is the second consumer: a system-scope unit
`nixhold-check-<name>` (a launchd daemon on darwin) that runs the
script after the units it names, retries on the same shape, has no
done marker because a check is re-run by every deploy, and stays
inactive once it passes. It is where "verify once after deploy"
belongs: the evidence a check reads (a socket's group, a row in a
database, what a daemon logged at start) is on the host, so the
check runs there, under root or the `user` it names, inside the
framework hardening set (`systemd.services.nixhold-check-<name>`
is the escape hatch), and its state is what `deploy` prints after
activation and what `status`'s live line shows. Nothing is read
over the network that the unit read already, and nothing is a
dashboard (see "`nixhold status`"). Starting a system-scope unit
needs root, so on a remote NixOS host a deploy that finds check
units asks sudo once more (once per CLI process: `nixos-rebuild`
owns its own prompt and its answer cannot be reused), and a fleet
with no checks is never asked; on a Mac `status` reads the daemons
with `sudo -n` and prints `checks: needs sudo` when refused.
A fleet's checks are its own: the framework renders the unit and
reads its state, the script is the fleet's assertion about its
services.

**A check reads a log by invocation, never by boot.** The hardening
set's `ProcSubset = "pid"` hides `/proc/sys/kernel/random/boot_id`,
so `journalctl -b` under it dies of `Failed to get boot ID` and the
check fails on evidence it never read. What a check names instead is
the run of the service it asserts about — `journalctl
_SYSTEMD_INVOCATION_ID="$(systemctl show -P InvocationID
<unit>.service)"` — which needs no boot ID and reads that run alone
rather than every run since boot.

**The closure over the network.** A thing that can be a store path
is one. A binary fetched at activation time is the wrong answer
when a fixed-output fetch of the same release exists: then it
arrives with the install and needs no boot-time network at all. The
runtime fetch is for what cannot be pinned by hash, and it is then
a unit.

Two shapes were turned down for this: a convergence pass that
re-runs the whole activation after `network-online.target`, and
ordering home-manager's unit after the network (see "Rejected").


