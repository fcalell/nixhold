# Fleet installer images

The no-other-machine install/reformat path. Two **thin** images, one
of each per Linux arch the fleet has a host on, both from the fleet
flake and both built by `nixhold iso`:

- **the ISO**, `packages.<arch>.installerIso`: a live image booted on
  a bare machine (nixpkgs `installation-cd-minimal` + the framework's
  modules), built, or flashed with `nixhold iso --flash <device>`;
- **the WSL installer**, a NixOS-WSL distro Windows imports.
  NixOS-WSL ships the image as a builder script that must run as
  root, `packages.<arch>.installerWsl`; `nixhold iso --wsl` builds
  it, runs it under sudo and adds the image to the store as
  `nixhold-installer.wsl`, printing its path and the Windows command
  that imports it.

One module holds what both bake (`lib/installer.nix`); each image
adds its own part (`lib/installer-iso.nix`, `lib/installer-wsl.nix`).
Baked into both — nothing *unencrypted* is secret; image + a route
equals repo + a route, the same boundary as principle 16:

- the `nixhold` CLI + tool belt (git, gum, age, jq); no `gh`.
  `age-plugin-fido2-hmac` and libfido2's udev rules are baked
  **always**, whether or not this fleet owns a token: an image that
  cannot see a token is an image that cannot install, and the
  operator finds that out at the wiped disk;
- the ciphertexts: `secrets/identity.age` — the clone credential,
  exported as `$NIXHOLD_CLONE_KEY_FILE` — always, and
  `keys/operator.age` (wrapped operator identity) **only when
  the fleet commits one** — a token-only fleet bakes no identity
  file, because there is none to bake. Whichever route the operator
  brings unlocks clone, push, the fleet key and every secret. The
  fleet key itself is not baked: it is one `age -d` away in the
  checkout the image is about to clone. Each ciphertext
  is re-added *by content* (`builtins.path`) rather than coerced
  out of the fleet checkout, which would put the whole checkout —
  hosts, every ciphertext, the fleet key — in the image. The shared
  module asserts it: every `/etc/nixhold/keys/*` entry must be a
  store path of its own. A second
  assertion refuses the build outright when the fleet holds
  neither a token recipient line nor a wrapped identity: that image
  would start to a seat with no way in;
- `layout.repoUrl` (required to build either image), plus
  `$NIXHOLD_CLONE_KEY_FILE` and — when an identity was baked —
  `$NIXHOLD_IDENTITY_FILE` pointing the CLI at the ciphertexts,
  `$NIXHOLD_FLEET_DEFAULT` naming where the clone lands (the
  framework's checkout directory in the installing account's home,
  as `programs.nixhold.fleetDir` defaults), and github.com's
  published SSH host keys — the same set both baselines pin — so the
  first clone needs no fingerprint prompt;
- the `/etc/nixhold-installer` marker, without which `host install`
  refuses to install the machine it runs on.

The ISO's own part: disko and nixos-facter; the fleet's login
pubkeys (`derived.operatorAuthorizedKeys`, the lines of
`keys/login.pub`, so a fleet that lists sk keys bakes those)
authorized for root — the passive `--remote` path needs zero
target-side typing, and an empty list fails the build: that image
boots to a seat nobody can reach; a console banner printing the
DHCP address + the one command to run; avahi
(`root@nixhold-installer.local`).

The WSL installer's own part: NixOS-WSL with the fleet identity's
username as its default user, so the account the operator installs
from is the one the host logs in as. It has no root sshd, no
avahi, no console and no disk tools: the operator reaches it from
Windows, and it installs only itself. A FIDO2 token reaches it only
through usbip, so a fleet whose only operator seat is a token
installs a WSL host that way or not at all.

Not baked: repo contents, plaintext secrets, the fleet key, host
keys, build closures. The CLI an image carries is a **bootstrap**:
it opens the operator route and clones, and then hands the run to
the CLI the clone pins (see "The installing CLI is the fleet's"), so
a verb fixed after the image was written still reaches the target.
An image therefore goes stale only when the repo location, the
operator recipients, or the `identity` key change (and, for the ISO,
the login keys; for the WSL installer, the identity's username) —
build once, reuse for years. Installs need network
(private repo clone + closure downloads).

Target-driven flow — the ISO boots to a root shell with the banner,
the WSL installer opens a shell as the operator; either way the
operator runs one command:

```
nixhold host install          # operator route (passphrase, or a touch)
                              # → decrypt the identity key → clone repoUrl
                              # → host picker
```

On the ISO, with no `<name>`, a gum picker offers every fleet host
the ISO can install (reformat) plus "new host…" (runs the `host add`
TUI, then installs). Local mode then runs the remote path's phases
in place: disk pick → disko → stage the fleet key into
`/mnt/etc/nixhold` and a fresh ssh host key into `/mnt/etc/ssh` →
closure build into the target store → `nixos-install` → facter
written into the checkout. A reformat commits + pushes the host's new
`keys/hosts/<n>.pub`; a new host also pushes its hosts-file entry
with its `disk` and its `facter.json`, over the same `identity`-key
remote.

Inside the WSL installer the picker offers the fleet's WSL hosts,
and the install turns the distro itself into the host (see "Where a
host is built"). Darwin is untouched: neither image installs a Mac.
