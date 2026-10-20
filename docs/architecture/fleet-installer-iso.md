# Fleet installer ISO

The no-other-machine install/reformat path. **Thin** live image:
`packages.<arch>.installerIso` from the fleet flake (nixpkgs
`installation-cd-minimal` + a small framework module); built or
flashed via `nixhold iso [--flash <device>]`.

Baked in — nothing *unencrypted* is secret; stick + a route
equals repo + a route, the same boundary as principle 16:

- the `nixhold` CLI + tool belt (git, gum, age, jq, disko,
  nixos-facter); no `gh`. `age-plugin-fido2-hmac` and libfido2's
  udev rules are baked **always**, whether or not this fleet owns a
  token: an image that cannot see a token is an image that cannot
  install, and the operator finds that out at the wiped disk;
- the fleet's login pubkeys (`derived.operatorAuthorizedKeys`, the
  lines of `keys/login.pub`, so a fleet that lists sk keys bakes
  those) authorized for root — the passive `--remote`
  path needs zero target-side typing. An empty list fails the
  build: that image boots to a seat nobody can reach;
- the ciphertexts: `secrets/identity.age` — the clone credential,
  exported as `$NIXHOLD_CLONE_KEY_FILE` — always, and
  `keys/operator.age` (wrapped operator identity) **only when
  the fleet commits one** — a token-only fleet bakes no identity
  file, because there is none to bake. Whichever route the operator
  brings unlocks clone, push, the fleet key and every secret. The
  fleet key itself is not baked: it is one `age -d` away in the
  checkout the ISO is about to clone. Each ciphertext
  is re-added *by content* (`builtins.path`) rather than coerced
  out of the fleet checkout, which would put the whole checkout —
  hosts, every ciphertext, the fleet key — in the squashfs. The ISO module
  asserts it: every `/etc/nixhold/keys/*` entry must be a store
  path of its own. A second
  assertion refuses the build outright when the fleet holds
  neither a token recipient line nor a wrapped identity: that image
  would boot to a seat with no way in;
- `layout.repoUrl` (required to build the ISO), plus
  `$NIXHOLD_CLONE_KEY_FILE` and — when an identity was baked —
  `$NIXHOLD_IDENTITY_FILE` pointing the CLI at the ciphertexts,
  and github.com's published SSH
  host keys — the same set both baselines pin — so the first clone
  needs no fingerprint prompt;
- a console banner printing the DHCP address + the one command to
  run; avahi (`root@nixhold-installer.local`).

Not baked: repo contents, plaintext secrets, the fleet key, host
keys, build closures. The CLI it carries is a **bootstrap**: it
opens the operator route and clones, and then hands the run to the
CLI the clone pins (see "The installing CLI is the fleet's"), so a
verb fixed after the stick was written still reaches the target.
The ISO therefore goes stale only when the repo
location, login keys, operator recipients, or the `identity` key
change — flash once, reuse for years. Installs need network
(private repo clone + closure downloads).

Target-driven flow — the ISO boots to a root shell with the
banner; the operator runs one command:

```
nixhold host install          # operator route (passphrase, or a touch)
                              # → decrypt the identity key → clone repoUrl
                              # → host picker
```

With no `<name>`, a gum picker offers every fleet host (reformat)
plus "new host…" (runs the `host add` TUI, then installs). Local
mode then runs the remote path's phases in place: disk pick →
disko → stage the fleet key into `/mnt/etc/nixhold` and a fresh
ssh host key into `/mnt/etc/ssh` → closure build into the target
store → `nixos-install` → facter written into the checkout. A reformat
commits + pushes the host's new `keys/hosts/<n>.pub`; a new host
also pushes its hosts-file entry with its `disk` and its
`facter.json`, over the same `identity`-key remote. Darwin is
untouched (ISO is NixOS-only).


