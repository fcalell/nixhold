# Operator lifecycle

Prereq: Nix on whatever machine you start from. Once a fleet
exists, either fleet installer image is itself a sufficient operator
seat.

| Event | Flow |
|---|---|
| L1 fork | `nix flake init -t github:fcalell/nixhold` → fill identity (+ `layout.repoUrl`) → `nixhold host add`. The operator identity is generated on first need (see "Operator routes"); there is no init step. A fleet that wants the token route commits its `age1fido2-hmac1…` line into `keys/operator.pub` before that first `host add`, and then nothing is generated — the fleet already has a route |
| L2 first host | `nixhold host add [<name>]` — the walk: name, profile, arch (defaulted from the machine when it is the target), networks only when the fleet declares more than one, public address only when an internet network exists, stateVersion defaulted from the pinned inputs; entry written to `layout.hostsFile`, then the fleet's one-time artifacts: the operator identity when `keys/operator.pub` is empty, the fleet key when `keys/fleet.key.age` is missing, and the framework secrets minted (`identity` — its pubkey printed with every forge the fleet's repositories name, and seeded into `keys/login.pub` — and `password`, the hash of the passphrase the identity was wrapped with a moment before, from the same prompt) alongside any required-missing one. Everything generated is committed, then "install now?" — this machine (on the ISO, a Mac, or the WSL installer), over ssh to an address, or later |
| L2b later host | The same walk, and that is all of it: nothing is minted and nothing is rekeyed. `identity` and `password` are fleet-scoped and already provisioned, the fleet key already opens every ciphertext, and the new machine gets that key at install. A host joins with no forge step, no new password and no route prompt |
| L3 NixOS host | On-prem: boot the fleet ISO on the target, `nixhold host install` → the operator route → "new host…" runs the add walk and installs in place. From another machine: boot the fleet ISO on the target, then `nixhold host add <name>` and answer "over ssh" with its address (scripted: `--install root@<ip>`); the target is the fleet ISO, which carries git, nix and disko and pins the forge, so it clones and builds the fleet itself (see "Where a host is built") |
| L3d darwin host | On the Mac itself: name the account after `identity.username`, install Command Line Tools and vanilla multi-user Nix, then `nix run github:fcalell/nixhold#nixhold -- host install <mac>`. With no fleet checkout yet, `--repo <owner/repo> --keys <dir>` — the directory holding `identity.age`, and `operator.age` when the fleet keeps one, copied from any checkout or the safekeeping copy — clones with the `identity` key first, so a wiped Mac needs one operator route and nothing else; the run then continues on the CLI that checkout pins, so the typed `github:` url bootstraps rather than decides the version (see "The installing CLI is the fleet's"). Preflight, `/etc/nixhold/fleet.key` written, the Mac's live ssh host pubkey recorded, first switch, secrets verified — one command (see CLI) |
| L4 add service | edit host/profile module → `nixhold deploy <name>` (provisions missing required secrets first) |
| L5 new service module | `nixhold service new <name>` → edit |
| L6 update inputs and pins | `nixhold update` (from any directory): pull → pins with no file yet written → baseline eval of every host → flake update → pins resolved → what moved: inputs from the lock diff, pins by version → the eval gate (every host evaluates; the warnings and spine-version deltas; a kernel move says "reboot required") → the lock and the pin files committed (`flake: update <what>`) → `deploy` this machine (`--all`: every host this machine can activate), which pushes and builds from that commit. A gate failure restores the lock and the pin files and stops |
| L7 reinstall/reformat | Boot the ISO, `nixhold host install` → the operator route → pick the host (or `host install <name> --remote root@<ip>` from a fleet machine; the picker there asks for the address). The fleet key is installed from `keys/fleet.key.age` (the route is already open, the clone needed it) → a fresh ssh host key is minted and its pubkey rewritten at `keys/hosts/<name>.pub` → secrets still decrypt, because the recipient set never mentioned the machine → nothing else generated |
| L8 rename | manual: `git mv secrets/<old> secrets/<new>`, `git mv keys/hosts/<old>.pub keys/hosts/<new>.pub`, edit hostsFile, reinstall. No rekey — the recipients do not know the host's name |
| L9 remove | `nixhold host remove [<name>]` — deletes the fleet entry, `hosts/<n>`, `secrets/<n>/` and `keys/hosts/<n>.pub`. No rekey: nothing was encrypted to that machine. It still *holds* the fleet key, though, so the verb ends by naming the consequence — if the hardware is not being wiped, `nixhold secret rotate` — and decommissioning the machine is the operator's job |
| L10 recover | host died → L7. All operator machines lost → clone + any operator route anywhere (or the ISO) is a complete seat. Every route lost — the passphrase forgotten on a passphrase fleet, every enrolled token gone on a token-only one → catastrophic, regenerate everything (documented, no CLI). Which is the argument for two tokens on a token-only fleet, and for keeping the passphrase route alongside the token on every other |

Properties: one CLI; verb-first; an omitted argument opens a
picker; darwin auto-dispatch from arch; idempotent; repo + an
operator route is the whole source of truth; two install entry points
(local on the ISO by default, `--remote` from a fleet machine), one
phase sequence.


**Host-key trust.** The fleet commits every host's ssh pubkey as
`keys/hosts/<host>.pub`, so nothing that talks to a fleet host
over ssh accepts a key on first use when a committed one exists.
Every host renders `programs.ssh.knownHosts.<peer>` (bare name +
every derived address) from the committed pubkeys, and the framework
peer matchBlocks set `StrictHostKeyChecking yes` for pinned peers.
The CLI pins the same way (`nh_ssh … --host <name>`: a scratch
known_hosts under the process scratch root, strict checking).
Trust-on-first-use
survives only where there is nothing to pin to: a host the fleet
has never seen, and the installer ISO, whose key is random per boot
(`host install --remote` connects to it keeping no record —
install over a LAN you control). A machine running a key the fleet
does not know is unreachable from the CLI by design; the fix is
`host key <name>`, which records the live pubkey after the
operator has checked the fingerprint out of band — the repo has no
copy of the private half to put back, and does not need one.

**The forge is pinned too.** Both baselines pin github.com's
published SSH host keys in `programs.ssh.knownHosts` — the same
keys both installer images bake — so the repositories module's first
clone on a fresh host is a check against a committed key, not a
trust-on-first-use accept. Other forges are the operator's to pin.

**Plaintext staging.** Plaintext key material the CLI stages —
an unwrapped operator identity, the decrypted clone key, the fleet
key on its way to `/etc/nixhold`, a freshly minted ssh host key on
its way to `/mnt/etc/ssh` — lives only under the one 0700 scratch
root wiped on EXIT/INT/TERM/HUP; per-subshell traps are not used for
cleanup, since bash resets them inside `( … )`. The root is
`nixhold-$$`, keyed on the pid so every subshell agrees on it, under
the first of these that is usable (`nh_scratch_base`):

1. `$XDG_RUNTIME_DIR`, a per-user tmpfs gone at logout.
2. `/dev/shm`, a tmpfs on every Linux: a `sudo` session, a bare `su`.
3. `${TMPDIR:-/tmp}`: a Mac, which has neither. There the 0700 mode,
   the ownership check and the wipe are the whole guarantee.

So on Linux no staged key reaches a disk, whatever `/tmp` is. A
secret's `generator` and `public.command` run with `TMPDIR` set to a
directory under that root, so a plain `mktemp` in one of them is
covered. The fleet key sent to a remote host is staged by the same
rule on that host.

`/tmp` therefore holds no keys, and the NixOS baseline keeps it on the
disk, emptied at boot (`boot.tmp`, both `mkDefault`): agents and build
tools fill it with scratch that would otherwise occupy memory.

The token route stages nothing of its own: the
private half never leaves the device, so the only plaintext a
token-route verb handles is the secret it was asked to open.


