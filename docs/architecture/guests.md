# Guests

A host is what the fleet addresses: a name, a tailnet node, a
profile, secrets, endpoints. A **machine** is hardware. Most hosts
are their own machine; a **guest** is a host that runs as a NixOS
container inside another host's machine. The guest's roster entry
is the same entry it would have on its own hardware: `arch`,
`profile`, `modules`, `networks`. What places it is the machine's
entry, which names it under `guests`. Nothing in a guest says where
it runs, so a guest moves to bare metal, or to another machine, by
editing the machine entries only.

| Field | On | Shape |
|---|---|---|
| `hosts.<machine>.guests` | a NixOS host | `{ <guest> = { devices? }; }`, default `{}`; each key is a roster host |
| `hosts.<machine>.guests.<guest>.devices` | the grant | list of stable device paths under `/dev` (`/dev/dri/renderD128`, `/dev/snd/by-id/usb-…`), default `[]` |

A machine's profile says what the machine is for a person:
`desktopLinux` when someone sits at it, `server` when nobody does.
A machine carries a seat and guests in any combination; neither
knows about the other. The seat is the one role that is never a
guest: a graphical session needs DRM master, the input devices, a
VT and logind's seat, which systemd-nspawn does not virtualise, and
a VM would need the GPU passed through and so taken from every
other guest. The seat also has nothing a boundary would protect:
its home is declarative and its state is files. Services, secrets
and a network identity are what a boundary protects, and those are
the guest's.

**The guest is a full host.** `mkFleet` emits the guest's
`nixosConfigurations.<guest>` exactly as before, so lint and status
read it like any host, and points the machine's
`containers.<guest>.path` at that host's own
`config.system.build.toplevel`. One eval, one closure: the machine's
closure contains the very store path the flake exports under the
guest's name, and `nixhold deploy <machine>` and a build of
`.#nixosConfigurations.<guest>` are the same derivation. The other
spelling, `containers.<guest>.config`, is not this one: nixpkgs merges
that option through `nixos/lib/eval-config.nix` where a flake host
goes through `nixpkgs.lib.nixosSystem`, and the two entrypoints
disagree, so one module list would build two systems and the machine
would run the one nothing else names. `config` is set all the same,
to the guest's `system.stateVersion` and nothing more, because
nixpkgs reads the option for every container whether or not it is
defined (an assertion asking whether the container needs a nix daemon
the machine does not run, which for a guest reaching the machine's
nix-daemon socket the defaults answer); that definition carries a
`path` of its own, which the framework's `mkForce` overrides. The guest runs its own
tailscaled and is its own tailnet node under its own name, so
`derived.address.<guest>` resolves the way it does for any host,
sshd inside the guest is pinned by `keys/hosts/<guest>.pub`, and
caddy inside the guest terminates the guest's endpoints on the
guest's FQDN with a cert `tailscale cert` issues for that node.
Nothing on the rest of the fleet, in the guest's secrets or in a
client's URL says the guest is a container.

**What the baseline skips in a guest.** Hardware is the machine's.
The guest's own eval carries the container mark
(`boot.isNspawnContainer`, set by the baseline from the roster), and
the hardware module reads the same roster fact — a condition under
`boot.*` on a `boot.*` value would be a cycle — so a guest gets no
disko layout, no boot loader, no zram, no facter report and no
facter assertion, no `disk` in the roster, and none of "Pressure"
(the module reads `boot.isContainer`, a value under `boot.*` it
does not define). Its gc and optimise
timers are off: the store is the machine's, reached through the
machine's nix-daemon socket. A guest entry carrying `disk`, `guests`
of its own, `publicIp` or `publicFqdn` is a lint error: a guest owns
no disk, nesting is not a shape, and the gateway is the host with
the public address, which a guest's veth is not (cross-host routing
on the roadmap is where a guest would serve internet endpoints
through its machine).

**The boundary is the framework's.** Three things cross it, and the
machine's configuration renders all three from the roster entry:

- **Network.** A private veth pair whose two ends are derived once
  for both sides (`derived.guests.<guest>.{hostAddress,localAddress}`,
  one `10.233.<n>.0/24` per guest with `<n>` the first 32 bits of the
  guest's name hashed into 1..254; a position in the sorted list of
  guests would renumber every guest that sorts after a newly added
  one, moving live veths and the routes through them on a deploy that
  was meant to add a host, and two guests of one machine landing on
  the same `<n>` is an eval assertion naming both and asking for a
  rename), masqueraded by the
  machine; no uplink interface is named, since a seat machine
  roams. The guest's tun device and the network capability
  tailscaled needs. A NetworkManager machine leaves `ve-*`
  unmanaged. The guest resolves through its own systemd-resolved —
  the machine's `/etc/resolv.conf` is a stub on the machine's
  loopback, which no other network namespace reaches — from
  resolved's built-in fallback until tailscaled hands it MagicDNS on
  join. The guest joins the tailnet through the machine's NAT like
  any node behind a router; the machine's own tailscaled is a
  separate node and neither sees the other's traffic.
- **The fleet key.** `/etc/nixhold/fleet.key` is bound read-only
  from the machine, so the guest decrypts every ciphertext the way
  every host does and `deploy` ensures the key once, on the
  machine. The guest's ssh host key is its own, minted at first
  start under the guest's state; the deploy that first starts a
  guest captures its pubkey into `keys/hosts/<guest>.pub` as
  `host install` does for a machine.
- **State.** The guest's root is the machine's
  `/var/lib/nixos-containers/<guest>`. A backup copy a guest's
  service publishes lands under the guest's own root and leaves
  over the guest's transport, so "Backups" is unchanged. That path is
  the CLI's too: `deploy` reads the guest's first ssh host key out of
  it, and `host remove <guest>` prints it as the state the repo does
  not own and does not delete. So a machine with guests asserts
  `system.stateVersion >= 22.05`, below which nixpkgs drops the
  `nixos-` from the directory's name.

**Devices are granted, then disclaimed.** Hardware is the machine's
to hand out, so the grant is on the machine's entry: `devices`
names each node by a stable path. A path under `/dev/dri` is a
render node, bound as it is and shareable, since the kernel
time-slices a GPU between every process on the machine, guest or
not. A path under `/dev/snd/by-id` is a sound card: the machine's
`/dev/snd` is visible in the guest — a device directory is bound or
not — and the device cgroup is what lets the guest open that card's
control and PCM nodes and no other. Which nodes those are is
runtime knowledge (a by-id link resolves to a card index the kernel
assigns), so a oneshot on the machine resolves the grant before the
container starts and sets the unit's `DeviceAllow`, and a udev rule
runs it again, live, when a card appears; a card that is unplugged
is a warning, not a guest that will not start. The machine's
wireplumber, when the seat has one, disables the granted card by
its bus id — the string the by-id link is named from — so the
guest's pipewire is its only owner; `/run/udev` is bound read-only
into a guest with any grant, since a container has no udev and
libudev reads the database there. The unit of a grant is the card,
never a jack: a card with several outputs is one owner's, and the
other side reaches an output through a pipewire socket the owner
exposes, the same shape as the assistant's socket door to caddy. A
guest's own unit that names a device in its hardening exceptions
(`DeviceAllow`) that the grant does not hold is a lint finding, so
a guest cannot silently want what its machine never gave.

**The container unit starts and changes on the framework's terms.**
nixpkgs' `container@<guest>` is `Type=notify` and raises the machine's
end of the veth in its post-start, which runs only once the guest
signals ready, and a guest that runs networkd's wait-online and
tailscaled cannot reach ready until that end is up. On a machine whose
network manager leaves `ve-*` alone, which every `desktopLinux` seat
is, that is a deadlock the unit cuts at its start timeout, on repeat.
So the unit is `Type=simple`, started the moment nspawn is, and its
post-start waits for the veth to exist before nixpkgs' script raises
it. What the operator loses is the unit as a readiness signal, which
`deploy` buys back below.

What restarts the unit is the boundary: the bind mounts, the device
grant, the tun device, the veth addresses and the nspawn flags, hashed
into the one `restartTriggers` entry the framework forces, since half
of them reach the unit only through `/etc/nixos-containers/<guest>.conf`
and would otherwise change nothing the unit file shows. What reloads
it is the guest's closure, as the one `reloadTriggers` entry: a changed
`X-Reload-Triggers` over an otherwise unchanged unit file is
switch-to-configuration's reload case, and the unit's `ExecReload`
runs the new system's switch-to-configuration inside the running
guest, restarting only the guest units that changed. Every deploy
moves the closure, so a shared trigger list would halt and boot the
guest on each one; `reloadIfChanged` is the same mistake from the
other side, turning a boundary change into a reload inside the old
nspawn instance.

**A machine with guests never sleeps.** Suspend and hibernate are
off and the lid and power key do nothing, set from the roster
(`mkDefault`, principle 4) the moment `guests` is non-empty. A seat
keeps its idle policy for the screen only.

**CLI.** `deploy <guest>` deploys the guest's machine and prints
the resolution in its plan line; `--all` deploys machines, and their
guests come with them. `host install <guest>` is a usage error
naming the machine, and the install picker does not offer a guest.
`host add` asks where a NixOS host runs when the roster has a NixOS
machine of its arch to run it on — its own hardware, or that
machine as a container (`--on <machine>` answers it) — writes the
machine's `guests` entry, asks it no public address and ends with
the machine's deploy rather than the install question. After a
machine activates, `deploy` asks each of its guests what it reached
(`systemctl is-system-running --machine <guest> --wait`, capped at
120 s and preceded by a wait for the machine transport, which a guest
started seconds ago does not answer on yet) and prints the word;
`running` and `degraded` pass, anything else fails the deploy and
prints the guest's own errors. That is what a `Type=simple` unit no
longer says on its own. `host remove` drops the guest from every
machine that named it, and names
`/var/lib/nixos-containers/<guest>` as the operator's to keep or
wipe. `status` reads the guest's declaration side as any
host's and marks it `guest of <machine>` in `--fleet`. Lint rule
`15-guests`: a guest is named by at most one machine, its `arch` is
its machine's, the machine is NixOS, the guest carries no `disk`,
`guests`, `publicIp` or `publicFqdn`, every granted path is under
`/dev`, no path is a DRM card node (a card node carries DRM master;
the render node beside it is what a guest takes), no sound card is
granted to two guests of one machine, no NixOS host is left with
neither a machine that names it nor a disk of its own (what `host
remove <machine>` leaves of its guests), and every `DeviceAllow` node
in a guest's own units is within the grant (warn dev / error strict).

**Performance is native.** A container shares the machine's
kernel: a guest process opens the same device node through the
same driver as a machine process would, so a transcode or a speech
model on a granted render node runs at bare-metal speed, and a
granted sound card carries audio with no resampling or relay
between the two pipewires. What is shared is time on the GPU, which
is the same sharing two applications on the seat already do.

