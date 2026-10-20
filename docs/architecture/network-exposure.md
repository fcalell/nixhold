# Network exposure

Fleet declares typed networks; services declare named endpoints;
infra modules consume the walk. Eight concerns (reachability,
transport, naming, TLS, auth, proxy routing, firewall, cross-host
routing) split across these declarations instead of one conflated
option.

**Service side** — every service module follows one pattern:

```nix
options.nixhold.services.<name> = {
  enable  = mkEnableOption ...;
  network = mkOption { type = nixhold.types.network; };  # { ports = { <name> = <port>; }; }
  expose  = mkOption { type = nixhold.types.expose;  };  # { <endpoint> = { ... }; }
};
```

Endpoint fields:

| Field | Notes |
|---|---|
| `network` | required; a declared fleet network or `localhost` |
| `protocol` | `https` (default) / `http` / `ws` / `wss`. HTTP-family only |
| `subdomain` | internet networks: vhost = `<subdomain>.<domain>`. **Ignored on tailscale networks** (see TLS). Forbidden on localhost |
| `backend` | required; names a listener the service declares — a key of `network.ports` or of `network.sockets`, never both — one endpoint = one (vhost, backend) pair |
| `pathPrefix` | endpoints sharing a vhost carve paths; caddy emits one vhost with a `redir <p> <p>/` and a `handle <p>/*` per endpoint (`uri strip_prefix` inside when `stripPrefix`), so `/tv` never claims `/tvx`; prefixes on one FQDN must not be path-segment prefixes of each other (assertion) |
| `description` | free text for status; recommended on localhost endpoints |
| `extraConfig` | raw Caddyfile lines inside the endpoint's handle block — escape hatch; the model still owns vhost/FQDN/TLS |
| `auth` | bool, default `true`: require the network's identity mechanism (tailscale → node identity, see Tailnet identity auth). `false` is the explicit opt-out. Required-explicit on `internet` endpoints, which have no mechanism yet |

**Tailnet TLS.** `tailscale cert` only issues for the node's own
MagicDNS name, so on tailscale networks the vhost is always
`<host>.<magicDnsSuffix>` and services differentiate by
`pathPrefix`; one node cert covers everything. Cert provisioning
lives in the caddy infra module, emitted only when tailscale HTTP
endpoints exist: a oneshot (`tailscale cert` into
`/var/lib/caddy/tls` after tailscaled is up), a weekly persistent
renewal timer (90-day certs), and a path unit reloading caddy. The
oneshot runs as the caddy user, staging the pair in a 0700 directory
of its own and moving the key in last: the directory it fills is
caddy's, and the hardening set leaves a root unit without the
capabilities to write into it or hand anything over (see "One
hardening set"). `services.tailscale.permitCertUid` is that same
uid, since tailscaled checks the peer of the socket the cert is
asked for on.
caddy's own start carries `ConditionPathExists=<key>`: before the
first fetch has landed (a node not yet on the tailnet, a fresh
install) the start is skipped rather than failed, so a deploy in
that state reports nothing broken, and the path unit's
reload-or-restart is what brings caddy up when the key appears.
Tailnet vhosts use `tls <cert> <key>` + `auto_https
disable_redirects`; internet vhosts use caddy ACME. Apps that can't
live under a subpath set their own base-path option or expose on an
internet network.

**Tailnet identity auth.** A tailnet connection arrives already
authenticated: tailscaled knows the node key and the login behind
every source address, exactly as sshd knows the key behind a
session. The caddy infra module turns that into HTTP auth without a
credential of its own. Every endpoint on a `tailscale`-typed network
gets a `forward_auth` to tailscale's `nginx-auth` daemon
(`services.tailscaleAuth`, unix socket; caddy joins its group),
sending `Remote-Addr`/`Remote-Port`/`Original-URI` and
`Expected-Tailnet: <magicDnsSuffix>`. Non-tailnet sources get 401;
tagged nodes, sharee nodes and nodes of another tailnet get 403; on
success the `Tailscale-User`/`-Login`/`-Name`/`-Tailnet`/
`-Profile-Picture` headers are copied to the backend. They are
trustworthy because caddy deletes **every** client-supplied
`Tailscale-*` header on the way in, on every endpoint and before
`forward_auth` runs — so the set a backend sees is exactly what the
daemon returned, and an opted-out endpoint (which runs no daemon)
passes none at all. Stripping ahead of the auth call rather than
overwriting after it is what makes the guarantee independent of
which headers the daemon happens to emit: a header it stops
returning stops arriving, instead of falling through from the
client. The daemon activates from data, like caddy:
any authenticated endpoint on the host enables it, and an assertion
requires `nixhold.services.tailscale.enable` (the nixpkgs module
would otherwise force-enable tailscaled behind the framework's
back). Nothing is declared — the mechanism is a property of the
network type, so there is no mode, no allow-list, no network knob;
the endpoint carries one field, `auth`, whose only use is the
explicit opt-out. `internet` networks have no identity mechanism, so
an endpoint there must set `auth = false` explicitly (assertion):
app-level auth is that endpoint's own business. Trust boundary =
tailnet membership: on a single-user tailnet that is exactly "a
device the operator enrolled"; multi-user tailnets restrict with
Tailscale ACLs, which are operator-managed like DNS. Backends keep
binding 127.0.0.1 or a unix socket, so the only ways in are caddy or
the box itself.
whois needs a live tailscaled, so only the emitted config is verifiable offline; the runtime proof is one request from a tailnet
device and one from outside. Authentication, not authorization: any
non-tagged node of the tailnet passes; which devices may reach the
host is the Tailscale ACL's decision, per-user gating beyond that is
the backend's (the identity headers exist for it).

**Socket backends.** A backend is a loopback port or a unix
socket: `network.sockets.<name> = <absolute path>` sits beside
`network.ports`, `backend` names either, and caddy dials
`unix/<path>` instead of `http://127.0.0.1:<port>`. Nothing else in
the model — vhost, prefix, auth, firewall, `infra.url` — can tell the
two apart. The socket is the service's own listener exactly as a
port is: the module creates it (a `systemd.sockets` unit, or the
daemon itself) and the framework trusts the binding side as it does
for ports. What the module must do is make it admit the proxy and
nobody it does not mean: owned by the service's uid, group
`config.services.caddy.group`, mode `0660`, in a directory the
caddy uid can traverse (a `RuntimeDirectory` at its default mode
is one). No new group carries that flow — caddy's own primary group
already names exactly one uid, and the socket's owner holds the
other side. The reason a socket exists at all is what a loopback
port cannot do: 127.0.0.1 answers every local uid, so a host
carrying an untrusted local login (a kiosk session) can drive a
loopback backend without passing caddy's auth, and the backend has
only a kernel table to guess the caller from. A 0660 socket answers
the service, caddy and nobody else, and the backend reads the
calling uid off the connection (`SO_PEERCRED`). A service that
wants a second door for a local peer declares a second socket with
that peer's group — one socket per calling party, one group per
flow — rather than widening the proxy's.

**Exposure invariants.** caddy's listener is not per-interface: one
`:443` on every address serves every vhost, and what keeps a tailnet
vhost tailnet-only is the interface-scoped firewall rule. An
internet endpoint opens 80/443 everywhere, so a host serving
internet endpoints may not also serve tailnet endpoints that opted
out of auth (assertion) — authenticated ones fail closed on a
non-tailnet source, opted-out ones would be world-reachable under a
valid tailnet cert. The caddy admin API lives on an owner-only unix
socket (`/run/caddy/admin.sock`), never on localhost:2019, where any
local uid could `POST /load` a config without the auth gate;
nixpkgs' reload reads the address from the config, so reloads keep
working. The tailnet cert oneshot retries on failure
(`Restart=on-failure`) so a first boot that precedes the tailnet
join converges, writes cert and key into a staging dir and moves
them into place, and the path unit watches the half moved last;
caddy is revived by that reload-or-restart, not by its own restart
policy.

**Infra consumers** (NixOS baseline, like `backups`: each activates
from a service's data, so a host with no endpoint renders nothing and
a desktop that enables a service with one serves it the way a server
does): caddy (HTTP endpoints →
vhosts, TLS strategy from network type) and firewall (80/443 tcp+udp
on every interface for internet-network endpoints; 443 tcp+udp
scoped to the tailscale interface for tailnet endpoints — the LAN
stays closed). Both read one derived list,
`nixhold.infra.endpoints` (internal): every non-localhost endpoint
annotated with its resolved backend (port or socket path), network
type and FQDN. Nothing is filtered silently — an unknown network, a
network lacking the field its type needs, a backend the service does
not declare (or declares as both a port and a socket), a
`subdomain` where the type forbids or requires it, a malformed
`pathPrefix` are assertions, so a typo cannot yield a service the
operator believes exposed that is simply not served. Multi-network
exposure works by declaring endpoints on different networks.

**Shipped HTTP services.** `vaultwarden` (Bitwarden backend, sqlite,
`/vault`), `taskchampion` (taskwarrior 3.x replication, `/task`),
`syncthing` (GUI at `/sync`, sync protocol on the tailscale
interface) and `navidrome` (music server and Subsonic API, `/music`)
ship as `nixhold.modules.services.nixos.*` beside openssh and
tailscale, imported by the host that enables them. The four of them
and openssh are NixOS-only; tailscale is the one shipped service
with both platform implementations. Each one declares its endpoint
**whole except for `network`**: the backend port, the path prefix,
whether the prefix is stripped and the encoding are facts about the
application and belong to the module — vaultwarden 404s under a
stripped prefix, and that is not knowledge to hand an operator —
while the network is fleet data, so the host names it:

```nix
nixhold.services.vaultwarden = {
  enable = true;
  expose.web.network = "tailnet";
  backup.dir = "/var/lib/backups/vaultwarden";
};
```

A host that enables one and names no network gets "option ... is
used but not defined", which is the honest failure: `network` is
required on the endpoint type, and auto-picking a shared network was
rejected (see Rejected, "addressOf").

**Backups: publishing is infra.** A service that keeps a copy of
its state declares `backup` (`nixhold.types.backup`): `dir` is the
operator's, where the copies land; `unit` and `user` are the
implementation's, the oneshot whose run ends with the copy in place
(null when the daemon itself writes the copies on its own schedule)
and the uid that writes them. `modules/infra/backups.nix` activates
from that data like caddy from endpoints and owns the directory: the
`backups` group (the one group of this data flow), the directory
itself setgid `2750` under the writer's uid so nothing outside the
group reads a copy, an execute-only ACL on the parent for a writer
that is not root (the consumer owns the parent, typically closed to
a group the writer is not in, and putting the writer in `backups`
was rejected: group membership is per user, so a network-facing
daemon would gain read on every other service's copies for a bit
only the oneshot needs), a default ACL granting the group read for a
writer that is the daemon itself, and on a named unit a 0027 umask
plus a post-run chmod for a copier that preserves the 0600 modes of
what it copies (that chmod walks a setgid tree, so the same unit
gets `RestrictSUIDSGID = false`: a symbolic chmod preserving the bit
is a chmod setting it). The directory line lives under tmpfiles
`10-<name>` with its fields forced, because nixpkgs' vaultwarden
creates the same directory under that name. The module is imported
by the NixOS baseline, as caddy and the firewall are — the data is a
service's, so a `desktopLinux` host that sets `backup.dir` publishes
the same way a server does. The producer, its timer and the
transport off the box stay the service's: vaultwarden's producer is
nixpkgs' `backup-vaultwarden`, taskchampion's is its own oneshot
(sqlite `.backup`, the rest `cp -r`), Navidrome's is its scheduler.
A fleet-local service publishes the same record, which is the
plugin seam in use.

**A backup that did not happen is a failed unit.** A named oneshot's
second `ExecStartPost` fails the unit unless something under `dir`
was written in the last ten minutes, because the failure mode of
every producer here is exiting 0 with nothing copied: a source
directory that is not there yet, a guard that swallowed an EACCES,
a database the daemon has not created. The signal is the unit's
failed state, which the box keeps until someone reads it
(`systemctl --failed`, `nixhold logs <host> backup-<name>`);
`nixhold status` shows a host's *provisioning* units and not this
one. Nothing here alerts — an observability stack is out of scope at
this scale (see "Logs & observability posture").

**Retention belongs to the receiver.** Every producer but Navidrome
overwrites one copy per night, and none of them rotates: keeping
older generations is the same decision as keeping them off the box,
and both are the transport's. The transport here is syncthing, and
the policy is the `versioning` field of the receiving host's entry
in `mkFleet { sync }` (below). A producer that grew its own
rotation would be a second retention policy for the receiver to
disagree with.

**Syncthing: identity and topology are fleet data.** A host's
eval cannot see which other hosts enable syncthing (principle 13),
so what peers with what is declared once, on `mkFleet`:

```nix
sync.backups = {
  homelab = { path = "/var/lib/backups"; type = "sendonly"; };
  desktop = { path = "/srv/sync/backups"; type = "receiveonly";
              versioning = { type = "staggered"; params.maxAge = "31536000"; }; };
  mac     = { path = "/Users/op/Sync/backups"; type = "receiveonly";
              versioning = { type = "staggered"; params.maxAge = "31536000"; }; };
};
```

Each host's module reads its own entries: its folders are the ones
naming it, its devices the union of the other hosts across those
folders, each device's ID the committed `keys/syncthing/<peer>.id`
and its address `tcp://<derived.address.<peer>.<tailnet>>:22000`,
since discovery stays off and the sync ports open on the tailscale
interface alone. `overrideDevices` and `overrideFolders` are true:
the GUI browses and shows folder state, and a device or folder
added there is reverted at the next restart. A host named in
`sync` whose `nixhold.services.syncthing.enable` is false fails an
assertion naming the folder; a peer with no committed `.id` fails
one naming the file and the verb that writes it. `type` defaults to
`sendreceive`, `versioning` to none.

The identity behind the device ID is the `syncthing-identity`
secret (see "Framework-declared secrets"): the key and certificate
syncthing minted, one PEM file, split into `configDir` by a step
before `syncthing-init` copies its config in. A host key is a
per-install mint because it only identifies; this one is a secret
because every peer's folder config pins it, so a guest whose state
was wiped comes back as the same device and every peer resumes.
`secret edit` writes the device ID beside the ciphertext through
the secret's `public` field, and a peer's eval reads it there.

The NixOS implementation runs the daemon as its service uid with
folders under `/srv/sync` (above). The darwin implementation is a
home-manager launchd agent under the operator's uid, folders under
the operator's home, GUI on localhost only: a Mac is a seat, its
syncthing holds the operator's own copies, and no service uid
exists to hold them for the operator. Both implementations read
the same `sync` data, and the folder path is the one place the two
differ, which is why the path is per host in the declaration.

**vaultwarden's signups follow its database.** `SIGNUPS_ALLOWED`
is a start-time setting with no runtime toggle, so the module
decides it at start: an `ExecStartPre` counts `users` in the sqlite
database (no database is zero) and writes `SIGNUPS_ALLOWED=true`
or `false` to `$RUNTIME_DIRECTORY/first-run.env`, appended as the
last `EnvironmentFile` so it overrides the config. Signups are open
while the vault has no account and closed from the first restart
after one exists, which the fleet's own deploy is. The window is
gated by tailnet identity like every request to the vhost; a
second account registered inside it is a tailnet member's, and the
restart after registering is the runbook's one line.

**An app that has to know its own origin** reads
`nixhold.infra.url.<service>.<endpoint>` — the resolved
`https://<fqdn><pathPrefix>` of one endpoint, derived in
`modules/infra/endpoints.nix` beside the endpoint list itself.
Vaultwarden's `DOMAIN` is the first consumer: with a path in DOMAIN
it mounts every route under it and generates absolute links from it,
so a service module that recomputed the FQDN from the network's
fields would be the second derivation of the answer caddy already
has — which is exactly how caddy and the firewall drifted before
`endpoints.nix` owned resolution. Unlike `endpoints` this option is
not internal, and its scope is narrow by construction: a module
reads back the URL of an endpoint it declared. Endpoints on
`localhost`, and any that fail to resolve, are absent — those are
assertions, not empty strings.

**Navidrome takes its users from the tailnet.** It is the first
shipped service whose identity is the network's rather than its own:
caddy's copied `Tailscale-Login` (the login without its domain) is
Navidrome's user header, users are created from it on first visit
and the first one is admin, so the web UI has no login page and no
password to keep. That trust is only sound if nothing but caddy can
reach the listener, which is what the socket-backend shape is for:
Navidrome binds a unix socket in a directory owned by its uid, group
caddy, setgid and traverse-only (`2710`), so the socket inherits
caddy's group from the directory and Navidrome's own chmod opens it
`0660`; its trusted-source list is `@`, its name for the socket's
peer. A loopback port would have made the header forgeable by any
local uid. The directory is bound into nixpkgs' private root for the
unit by path, since that root is `/run/navidrome` itself and is
recreated on every start. `BaseUrl` is the endpoint's own
`pathPrefix`, read back rather than restated, and the prefix passes
through unstripped. The Subsonic API at `<prefix>/rest` ignores the
header by design — Subsonic clients carry a Navidrome user's
credentials, which an admin sets in the UI on a user the header
created — and stays behind the same node-identity gate as every
tailnet endpoint. `musicDir` is the consumer's directory, read-only
to the service; `backup.dir` is written by Navidrome's own
scheduler (23:00, seven kept) under nixpkgs' `0066` umask, which is
the case the default ACL in "Backups" exists for.

**Tailnet membership on the Mac is declarative too.**
`nixhold.services.tailscale` has a darwin implementation beside the
NixOS one, and `workstationDarwin` enables it by default, so a Mac
joins the fleet through the framework rather than through the
Tailscale app. It sets nix-darwin's `services.tailscale`, which runs
the open-source tailscaled as a root launchd daemon and writes
`/etc/resolver/ts.net` so MagicDNS names resolve; the Mac's own DNS
is left alone (`overrideLocalDns` stays false). That variant has no
GUI and no auth-key file, so joining is a one-time
`sudo tailscale up` and `authKeySecret` is asserted null on darwin.
No firewall knob either: the option the NixOS side sets is a NixOS
option, and macOS opens nothing for a client.

**The tailnet's API client.** A headless host joins with a
pre-auth key, and the framework mints that key itself when the
fleet commits the network's OAuth client at
`keys/networks/<network>.age` (scopes `auth_keys` and
`devices:core`, the tag `tag:nixhold` it may issue keys under,
which is the one `tagOwners` line the operator writes in the
tailnet policy once). The file's presence decides the flow, the
way the operator-route files do: with it, `host install <name>`
and the first deploy of a guest whose state directory is absent
delete the tailnet node named `<name>` when one exists (the name
must be free, since the vhost, the cert and the deploy address all
key on it), mint a single-use, pre-authorized, one-hour, tagged
key, and write it as the host's `<authKeySecret>` ciphertext like
any secret; `secret edit <host> <name>` re-mints on demand.
Without it, the secret is pasted from the admin console as before.
The key never passes through a browser or a clipboard, its life is
the hour the install takes, and the committed ciphertext holds a
spent key from then on, so nothing is revoked by hand. The
credential is encrypted to the operator lines alone (see "The
committed files"): it mints tailnet access, and the fleet key's
"any host reads every secret" trade-off stops short of that.

A key minted by an OAuth client tags the node, and a tagged node is
the right shape for a server: its node key never expires, MagicDNS,
`tailscale cert` and sshd work as for any node, and the identity
gate treats it as a server, not a source. The seats stay on a
one-time `sudo tailscale up`: their tailnet identity is the
operator's login, which is what the identity gate admits, and a
tagged seat would be refused by it. Turning MagicDNS and HTTPS
certificates on by API is not part of this (see Rejected).

**sshd exposure follows the topology.**
`nixhold.services.openssh` (the hardened preset: key-only,
no password or keyboard-interactive auth, `prohibit-password` for
root) opens port 22 on every interface only when the host is on an
`internet`-typed network. Otherwise 22 is scoped to the tailscale
interface, the same interface rule tailnet HTTP endpoints get: a
box on a LAN and a tailnet is reachable over the tailnet and not
from the LAN. The scoping is `mkDefault` — a host that wants LAN
ssh opens 22 in its own module. fail2ban follows the same signal
rather than the profile: it is enabled whenever the fleet puts the
host on an internet network, so a desktop that acquires a public
address gets it and a server that never had one does not carry it
for nothing. **The recovery path is the console**, not the LAN:
if the tailnet join has not happened, the operator's password logs
in at the machine's own keyboard (which is why `password` is a
required secret). A headless host installed over a LAN is
installed by the ISO, whose sshd is its own.

**Single-gateway**: public services run on the host that has the
public IP; lint asserts at most one host declares a `publicIp`.


