# Rejected

Shapes turned down, with the reason. Reversing one is an
architecture change, drafted here like any other, and warranted
once its reason no longer holds.

Architecture:

- **A convergence pass after `network-online.target`** — a oneshot
  that re-runs the whole home activation once the link is up, so
  network-dependent activation steps get one run that can succeed.
  It keeps imperative, network-touching work inside activation,
  retried by re-running everything, and hides the category error
  (see "Provisioning"). A unit per declaration instead.
- **Ordering home-manager's unit after the network** — one line,
  but that unit is `before = systemd-user-sessions.service`, so
  every login on every host would wait for `wait-online` to settle
  or time out; a laptop on wifi pays it at every boot.
- **Facet system / registry / `byName` indexes** — `mkOption` is
  the publish, `config` the subscribe.
- **Two-pass fleet eval** — one-pass (principle 13).
- **`mkFleet { root }` reading config from disk** (identity/hosts
  imported by convention); `readDir` in framework eval, and any
  `pathExists` beyond principle 14's named exceptions;
  `hosts/<n>/home.nix` auto-detect — all replaced by
  explicit Nix values/options (principle 14). Distinct from the
  *adopted* layout defaults: computing default paths off
  `inputs.self` is fine; importing config by convention is not.
- **Profile-by-string with name resolution** — attr references
  only.
- **À-la-carte platform module exports** — single bundle per
  platform.
- **Heavy inputs inherited from nixhold's lock** — the first
  design: the forker declared only `inputs.nixhold` and took
  nixpkgs and the rest from the framework's lock. Reversed. A bare
  `nix flake update` re-resolves root inputs only and takes nested
  ones from the dependency's lock, so `nixhold update` moved the
  framework and left the kernel where nixhold's lock had it —
  months behind, invisibly, on every consumer. The forker now
  declares and follows all six ("Inputs: who pins what").
- **Module self-imports via flake inputs** — relative paths
  inside the framework.
- **In-tree dogfood** — out-of-tree keeps dogfooder UX = forker
  UX.
- **Host `kind`/`type`/`primary` fields** — profile is the kind;
  VPS-ness derives from declarations; no primary (principle 16).
- **`hostedBy` on the guest** — the first shape for "Guests": the
  guest's entry naming its machine. Reversed before building: it
  inverts control, the placeable thing declaring its place, so
  moving a guest edits the guest, and a machine's cargo is spread
  over every guest entry instead of read off the machine. The
  machine names its guests, the direction `disk` and `profile`
  already point.
- **The seat as a guest, and a bare "base" host under both** —
  systemd-nspawn has no seats (DRM master, input, a VT, logind), a
  VM takes the GPU from every other guest, and the seat holds
  nothing a boundary protects. A base host whose only content is a
  guests list is the machine's own entry with a second name.
- **A VM boundary for guests** — a container shares the kernel and
  so shares a GPU and a sound card at native speed; a VM shares
  neither without passthrough, which is exclusive. One kernel as the
  trust domain is accepted for a solo operator's fleet.
- **The device grant derived from the guest's hardening
  exceptions** — `DeviceAllow` speaks in nodes and classes
  (`char-alsa`), and a class is every card on the machine, the
  seat's included; a grant has to name one card. The exceptions
  are checked against the grant instead.
- **Appliances as a second roster** (`nixhold.fleet.appliances`, an
  `appliance provision` verb) — a device that is not a host
  duplicates the roster, deploy, status and address derivation, and
  reads no fleet data back. An Android device is a host of the
  third arch family ("Android hosts").
- **`fleet.defaults.{timezone,locale}`** — hosts set options
  directly.
- **`identity.autoConfigure = false`** — opinionated by design.
- **Open/freeform fleet schema** — closed; forkers declare their
  own namespaces.

Secrets:

- **Pluggable secrets backend** — agenix is the framework.
- **Filename-glob secret discovery; `ssh-*` name triggers;
  `nixhold.ssh.keys`** — names never carry behavior; the `sshKey`
  option instead.
- **An `sshIdentity` option (≤1 per host, marks the outbound
  key)** — the framework declares that key itself as `identity`,
  so the option only ever had one true setter and needed an
  assertion to keep it that way.
- **Per-forge ssh keys / `nixhold.forges`** — one identity key for
  the fleet, registered on each forge. Per-forge keys exist to
  carry per-forge users, and a forge that needs one puts it in the
  url (CodeCommit's grant user is the ssh username), which is why
  the derived matchBlock sets no `User`.
- **Per-host `identity` keys (and a per-host console password)** —
  fleet scope for both. Per-host keys buy per-host revocation, but
  for a solo operator at 1–10 hosts revocation is fleet-wide
  anyway: a machine compromised badly enough to leak its key has
  leaked the operator's session with it, and rotating one key on
  every forge is the same act either way. What per-host keys cost
  is paid every time: a manual forge registration in front of each
  new machine (the one step `host add` cannot automate), N pubkeys
  in `authorized_keys` on every host, and N ciphertexts to rotate.
  Fleet scope makes onboarding a machine `host add` and nothing
  else. The same reasoning gives one console password: it is what
  the operator types at a keyboard, and one per machine is a
  password manager entry per machine for no security the login key
  does not already provide.
- **Declaring env variable names in Nix** — env files are opaque
  `KEY=value` blobs sourced wholesale. Naming the keys in the
  module would commit half of every pair in cleartext, and the
  values change on a different clock than the closure.
- **`mkAgeSecret` builder function** — the options API derives
  name/host from context.
- **Per-host recipient sets (a host's ssh key as the decryption
  key, the fleet-scope `.recipients` sidecar, widen on join,
  shrink on remove)** — what it bought: a compromised host could
  not open another host's service secrets. What it cost, every
  day: a recipient union no single host's eval could compute
  (principle 13), a committed sidecar to record that union and a
  lint rule to keep it honest, a rekey of every shared ciphertext
  on `host add`, `host install` and `host remove`, and a route
  prompt in verbs that otherwise only write. The property was
  thinner than it looked — `identity`, `password` and `env` are
  fleet-scoped and reach every host by construction, so a
  compromised machine already held the fleet's outbound ssh key
  and console password. One operator, 1–10 machines they own: the
  fleet is the boundary, and one fleet key draws it. The accepted
  trade-off is stated where it belongs, under "One fleet key" —
  **any host can read every secret**.
- **Host-key escrow (`keys/hosts/<h>/host.key.age`, the ephemeral
  host-key cache, `host rotate-key`, the reconciliation decision
  procedure in `host key`)** — it bought a reinstall that
  reproduced the machine's previous ssh identity, which mattered
  only because that key was also the decryption key: losing it
  meant losing the host's secrets. Once the fleet key decrypts,
  an ssh host key is just an identifier, and reproducing it buys
  nothing a one-line `keys/hosts/<h>.pub` rewrite does not. The
  cost was a private key committed per host, a single-writer
  invariant spanning four verbs, a plaintext cache with its own
  deletion discipline, a rotation window with `.prev` files on
  both sides, and two lint rules. `host install` now mints a fresh
  key and commits its pubkey; `host key` adopts a live one.
- **A repo deploy key (`keys/repo.key.age`,
  `$NIXHOLD_REPO_KEY_FILE`)** — it bought the ISO a way to clone
  and push a private fleet repo from an operator route alone,
  keeping the passphrase route a complete seat. The fleet already
  owned exactly such a credential: `identity`, registered on the
  forge for auth and signing. A second ssh key meant a second
  registration on the forge, a second thing to mint, escrow,
  rotate and lint, and a deploy key with write access sitting
  beside the one the operator already trusts. The ISO bakes
  `secrets/identity.age` and exports `$NIXHOLD_CLONE_KEY_FILE`
  instead.
- **An operator-identity `mode` option (passphrase / token /
  both), and a flag choosing the decrypt route** — the committed
  files already answer both questions: a recipient line per route,
  a wrapped identity when there is one, a token in the port or
  not. A mode would be a third thing to keep in step with the two
  that decide anyway, and a flag would only let the operator ask
  for a route that is not there.
- **A separate operator recipient list for login keys** —
  `keys/login.pub` is ssh, `keys/operator.pub` is age; the same
  hardware token backs both but the credentials are unrelated, and
  merging them would mean deriving one from the other.
- **A per-host login-key field (`hosts.<h>.loginPubkey`, and a
  `mkFleet { loginPubkeys }` argument overriding it)** — two ways
  to say one thing, one of them defaulting from a committed file
  the other could contradict. `keys/login.pub` is the single
  answer, read at eval like every other committed pubkey; a fleet
  that wants a machine to authorize something else writes it in
  that host's own module.
- **Multi-operator / per-secret ACLs** — solo framework.

Network:

- **`addressOf` auto-picking a shared network** — callers name
  the network; implicit resolution was a debuggability hazard.
- **Address helper function instead of typed option** —
  options give introspection for free (principle 10).
- **`derived.fqdn` endpoint mirror** — endpoint FQDNs live on the
  service; cross-host wiring uses `derived.address`.
- **`expose.<x>.routes` per-path backend map** — multiple
  endpoints share a vhost via `pathPrefix`.
- **`auth` mode / allow-list on expose** — auth is derived from
  the network type (Tailnet identity auth); the endpoint field is
  a bool opt-out only. An allow-list would restate Tailscale ACLs;
  a mode would restate the network type.
- **DNS provider abstraction layer** — pattern-match on a type
  enum; add branches per provider.
- **Automated DNS provisioning** — DNS is operator-managed; the
  framework declares, providers push later.
- **Headscale control plane** — shifts work from one-time SaaS
  signup to an operated service; WireGuard is E2E regardless.
  Foundation kept: a future `controlServer` field →
  `--login-server`. Revisit on sovereignty demand / 100+ devices
  / free-tier changes.
- **The API client turning MagicDNS and HTTPS certificates on**:
  once per tailnet, and the `dns` scope widens a credential that
  already mints tailnet access, for a switch the operator flips
  once. `host install` does not set it.
- **Seats joining by a minted key**: a key from an OAuth client
  tags the node, and a tagged node carries no login, so the seat
  would be refused by the identity gate it exists to pass. The
  one-time `sudo tailscale up` is what makes a seat the operator.
- **The API client as a `secrets/` entry**: every ciphertext there
  is written to the fleet key, and this one must not be.
- **Checks read over the network by `status`** (a
  `nixhold.status.checks` list the verb runs over ssh): a second
  live probe that re-reads what a unit on the host already knows,
  against "one live line". A check is a unit and the line reports
  it.

Install & deploy:

- **Instantiating on the operator's machine and copying the
  derivation closure** — `nixos-rebuild --build-host` for deploy,
  `nix build --eval-store auto --store ssh-ng://` (nixos-anywhere's
  `--build-on remote`) for install. Both evaluate a foreign host
  here and then `nix copy` every derivation and every source it
  references to the target, one round trip per path; after an
  `update` moves the inputs that is the whole of nixpkgs in small
  pieces over the operator's uplink. The target builds from the
  forge instead ("Where a host is built").
- **`nix copy` of the fleet source as the transport** — one
  content-addressed path, fast, and the shape between the two
  above. Turned down because the path names a snapshot of a
  working tree: a dirty checkout deploys, and nothing on the host
  or in the repo says which commit it was.
- **nixos-anywhere for `host install --remote`** — it brought
  kexec (a VPS into an installer) and the install phase. Its kexec
  image ships no git, so it cannot clone; and its install phase is
  the instantiate-and-copy shape above. The fleet ISO is the
  target, and the install's own phases run there over ssh.
- **dropbear-initrd** (unlocking an encrypted disk over ssh at
  boot) — an encrypting host is a machine someone sits at; a
  server that reboots unattended is not encrypted, so nothing
  waits at the initrd for a remote passphrase.
- **A separate disk passphrase** — a second string to keep safe
  and to type, for no reach the fleet passphrase does not already
  have: whoever holds it opens the fleet key, which is what the
  disk protects.
- **Sub-disk install choices in the wizard** (dual-boot /
  install-into-free-space / root-size prompt) — disko formats the
  whole declared disk; adopting
  existing partitions is unsupported territory. One shape,
  whole disk; a second OS on the same disk is hand-partitioned
  outside the framework, custom layouts are a `disko.devices`
  declaration. A second OS on its own disk needs none of this —
  the framework formats only the declared disk.
- **A framework option for the second OS's boot entry** — the EFI
  device handle systemd-boot needs is readable only from the UEFI
  shell; `boot.loader.systemd-boot.windows` in the host module is
  the whole answer, and the picker prints it. When the loader is
  carried onto the framework's own ESP no option is needed at all.
- **Carrying every foreign loader across a format** — only
  Windows' is carried, and only with a Windows found on another
  disk: systemd-boot shows no other loader, and no other loader
  says where its OS lives, so a carried one would as likely be a
  dead entry for the OS just erased.
- **Re-creating the firmware's "Windows Boot Manager" entry** — it
  points at the erased partition and goes stale; systemd-boot's
  menu is the framework's boot entry, and writing NVRAM entries is
  not thin glue.
- **`--disko-from`** — a custom layout is a declaration, not a
  file copied into place; the placeholder `disko.nix` it replaced
  went with it.
- **VPS provisioning/lifecycle verbs** — provider tools do it.
- **`recover` verb** — DR is existing verbs + judgment,
  documented.
- **`CHANGE_ME` markers in generated files; facter stubs;
  placeholder disko files** — hardware is data: the disk in the
  roster, the report at its default path, both install-time
  outputs.
- **Prompt-to-commit; ISO-only auto-commit** — every verb commits
  exactly the files it generated, on every machine; `--amend` to
  override. Only the push is ISO-specific.
- **Hostname auto-detection for install; unguarded local install
  on fleet machines** — local install is the default *on the ISO*,
  guarded by the installer-environment marker; every other machine
  is driven with `--remote`.
- **`--here` / `--install-here` as explicit flags** — superseded
  by local-as-default + the environment guard + the no-name host
  picker; the flags added surface without adding meaning.
- **`gh` device-flow auth on the ISO** — the operator-encrypted
  `identity` key covers clone + push from an
  operator route alone: no second device, no `gh` in the tool belt.
- **Boot-to-wizard auto-launch on the ISO console** — the ISO
  boots to a root shell with a banner naming the one command; a
  live shell is the more predictable default.
- **Merging `init` into `host install`** — per-fork vs per-host
  steps stay distinct.
- **linux-builder on the Mac; framework remote builders;
  `deploy --build-host`** — each machine builds its own closure;
  raw `nixos-rebuild` is the escape.
- **Remote darwin deploy** — local-only; refuses clearly.
- **Separate `diff` verb** — `deploy --dry-run`.

CLI:

- **Compiled (Go/Rust) or Python CLI** — bash + gum is the home
  turf; structured data belongs in Nix.
- **Many flake apps pretending to be one binary;
  per-subcommand apps** — one dispatcher.
- **`dialog`/`whiptail`; bashly codegen; rich output theming** —
  gum; readable bash; plain text.
- **CLI as separate repo/flake** — ships with the framework.
- **`nixhold.cli.enable`** — `programs.nixhold.enable`.
- **Extra verbs (`init`, `identity init`, `secret bootstrap`,
  `host escrow`, `host install-key`, `profile new`)** — identity on
  first need; provision-or-edit in `secret edit`; one adopting
  `host key`; profiles are copied, not scaffolded.
- **Eval caching / `--fast`** — nix's eval cache is the cache.
- **Doc generator** — option descriptions + `nixos-option`.
- **Stability tags in descriptions** — only with enforcement
  machinery.
- **Web dashboard / UI; runtime status over SSH** — status stays
  declaration-side; CLI is enough.

Observability:

- **Shipped monitoring/alerting/log-aggregation stack, Grafana
  dashboards, alerting integrations, `nixhold.observability.*`
  reservation** — forker-composed; namespace reserved when a
  consumer lands.

Platform breadth:

- **Cloud-provider abstractions; container orchestration** — out
  of scope for personal infra.
