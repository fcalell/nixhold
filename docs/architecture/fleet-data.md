# Fleet data — `nixhold.fleet.*`

Typed option tree on every host: `hosts` + `network` (raw
topology, forker-set via mkFleet), `derived.*` (framework-computed
readOnly views), `nixhold._internal.*` (not for consumers).
Schema is **closed** (strict submodules, no freeform); forkers
needing custom per-host data declare their own `options.myorg.*`.

Host fields: `arch`, `profile` (deferredModule), `networks`
(default: every tailscale-typed network the fleet declares — the
name `tailnet` is the forker's, never the framework's), `disk?`
(the install target as a `/dev/disk/by-id` path, written by `host
install`; see Hardware), `serial?` (an Android host's USB serial,
written by `deploy`'s device picker; see "Android hosts"),
`publicIp?`, `publicFqdn?` (the name an
A record exists for — DNS is operator-managed; defaults to
`<host>.<domain>` when the host is on exactly one internet-typed
network that declares a `domain`, which is also the record the
DNS declaration contract will emit). There is no per-host login
key field: who may log in is one fleet-wide list, `keys/login.pub`
(see "Login keys").

Network fields: `type` (enum `tailscale` | `internet`),
`magicDnsSuffix?` (tailscale), `domain?` (internet).
`localhost` is a built-in pseudo-network, never declared.

Derived views (additions land with their consumer):

| Option | Content |
|---|---|
| `derived.self` | this host's own `fleet.hosts` entry |
| `derived.publicHosts` | hosts with non-null `publicIp`; lint asserts length ≤ 1 (single gateway) |
| `derived.hostsByNetwork` | `{ <net> = [ hosts ]; }` |
| `derived.address.<host>.<network>` | FQDN/IP for reaching host over network, or `null` (visible, not pruned). tailscale → `<host>.<magicDnsSuffix>`; internet → `publicFqdn` else `publicIp`. **No `addressOf` shortcut** — callers spell out the network; null-handling is the consumer's assertion. |
| `derived.operatorAuthorizedKeys` | the lines of the committed `keys/login.pub`, and `[ ]` when that file is absent. Authorized on every host's operator account (root stays closed) |

**Login keys.** `keys/login.pub` is the whole answer to "who may
log in": one committed file, one ssh pubkey line each, `#`
comments and blank lines ignored, read at eval as a layout-path
exception (principle 14) into `derived.operatorAuthorizedKeys`.
Every host authorizes exactly those keys and the installer ISO
bakes the same list for root, so the seat the ISO offers is the
seat the fleet authorizes. An empty or missing file authorizes
nobody — lint says so, because an ISO built from it boots
unreachable.

The file is separable from the outbound key on purpose. By default
the fleet's one `identity` key does both jobs, and the CLI seeds
`login.pub` with its pubkey line the first time it mints the
secret — so a fleet that never thinks about this keeps the "one
key does everything" posture. The reason to list something else is
hardware: a resident FIDO2 credential (`ssh-keygen -t ed25519-sk
-O resident -O verify-required` is the recommended shape) is a
login key the repo cannot hold and a stolen checkout cannot use,
which is the one property the `identity` key can never have. Such
a fleet appends the sk line to `login.pub` and deploys; whether it
also keeps the `identity` line there is its own call. Adding a
line is an edit and a deploy, never a rekey — login keys are ssh,
and no age recipient set moves with them.

The fleet-peer matchBlocks need no switch for any of this: they
set `IdentityFile ~/.ssh/identity` whenever the `identity` secret
is active and never set `IdentitiesOnly`, so an agent-held token
key is offered alongside the file-backed one and whichever the
host authorizes wins. Recovering a resident handle onto a new
machine (`ssh-keygen -K`) is a runbook line on the fleet side, not
framework work — the handle is a file only the token can produce.

**The framework owns the `Host *` block too**, for the same
reason: `IdentitiesOnly` there applies to every named block under
it, so a fleet setting it globally would restore exactly the
lockout the peer blocks avoid, and it would do so invisibly —
nothing in the generated file says which block decided. The
framework therefore declares the client defaults itself
(`enableDefaultConfig = false` plus a `settings."*"` of
`AddKeysToAgent yes`, no agent forwarding, no compression, no
connection multiplexing, `known_hosts` unhashed at its usual
path), each directive `mkDefault` so a fleet overrides one line
without restating the block. The accepted cost is the other half
of the trade: with no `IdentitiesOnly` at the top, ssh offers
every agent-held key to every host it connects to, so an unrelated
server learns which pubkeys the operator holds. Forge blocks pin
themselves regardless, so what widens is fleet peers and ad-hoc
hosts. A fleet that would rather have the tighter posture sets
`IdentitiesOnly` itself and accepts that its token then needs a
file at a default identity name on every machine — an artifact the
repo cannot hold, which is why it is not the default.

Framework auto-derivations from topology: ssh `matchBlocks` for
every fleet peer (HostName from `derived.address`, User =
operator, IdentityFile = `~/.ssh/identity`, the fleet's one
outbound key); `programs.ssh.knownHosts` from committed host
pubkeys; cross-host authorized keys; public-interface
identification for the firewall.

Validation lives at three layers: option types (shape), module
assertions (build-blocking invariants: endpoint resolution and
routing, secret declaration invariants, service enabled without its
implementation imported, facter report missing), and `nixhold
lint` (pre-build conventions; see CLI). Single-host fleets degrade
gracefully (empty derived views, no special-casing).

VPS-ness has **no `kind` field** — it's implicit from `publicIp` +
internet-network membership; all branching behavior derives from
declarations.


