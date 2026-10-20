# Repositories & env

The operator's working checkouts are declarations, not manual
clones. One option names them; ssh identity, the clone, the env
file and its direnv loading all follow (principle 3, the same
auto-wiring shape as identity).

```nix
nixhold.repositories.<name> = "<url>";        # or { url; path?; key?; }
nixhold.home.repositoriesDir = "~/projects";  # default; sits next to
                                              # nixhold.home.extraModules
```

A bare string is the url; the submodule adds `path`, defaulting to
`<repositoriesPath>/<name>`, and `key`, the algorithm of the outbound
key the forge takes (`ed25519`, the default, or `rsa`; see "One
outbound key, and a named exception"). Both are normalised into a
readOnly derived `{ url, path, key }` per repository — the one shape
every consumer below reads.

**One directory holds every checkout, the fleet included.**
`nixhold.home.repositoriesDir` is written the way a prompt shows it,
with a leading `~`; `nixhold.home.repositoriesPath` is the readOnly
derived absolute form (`lib/expand-home.nix` against
`users.users.<operator>.home`), and it is what a repository's `path`
default and `programs.nixhold.fleetDir` both read. The fleet
checkout is no declared repository — the CLI clones it, and
declaring it would give it an env secret and a forge block it
already has — but it is a checkout the operator works in, so it
lands beside the others rather than loose at the top of the home.
Moving `repositoriesDir` moves all of them. An operator-set `path`
keeps its own `~` expansion, against the same home.

| Derived | From |
|---|---|
| `nixhold.secrets.<name>` | fleet scope, `category = "repository"`, owner user, `required = false`, described by name + url. Colliding with a non-repository secret of the same name is an assertion |
| one HM `programs.ssh.settings."<forge host>"` per **distinct** forge host | the url's host, parsed from scp-like `user@host:path` and `ssh://user@host/path` (https urls get none), and github.com for the fleet repo itself whenever `layout.repoUrl` is set — the checkout the CLI clones is no declared repository, but its forge takes the same key, so a host that declares nothing still reaches the fleet as the fleet. `IdentityFile = "~/.ssh/<key secret>"; IdentitiesOnly = true;`, `mkDefault`, gated on that secret's `active` — and **no `User`**: the url carries it. Every repository on one forge host names the same `key` (assertion) |
| `nixhold.secrets.identity-<key>` | for every `key` a repository names other than `ed25519`: `sshKey = true`, `sshKeyType = <key>`, and `mkDefault` fleet scope, `category = "framework"`, owner user, `required = false` — the same posture as `identity` |
| `~/.config/direnv/lib/nixhold.sh` | an HM `xdg.configFile` direnv library, emitted only under `mkIf programs.direnv.enable` (the framework never enables direnv). For the directory being loaded it finds the declared repository path containing `$PWD` (longest prefix wins, `~` expanded) and `dotenv_if_exists`es that repository's decrypted age path |
| a provisioning unit per repository | `nixhold-repo-<name>`: a systemd user service (NixOS) or launchd agent (darwin), per "Provisioning". Its script (`modules/repositories/checkout.nix`, a function of the repository so a check runs the same one) clones the url to `path` when `path` is absent (an ssh url first checks that the repository's key file is readable and exits 1, a retry, when it is not), then — testing again, because the clone may have brought one — writes the managed `.envrc` when there is none, appending it to `<path>/.git/info/exclude` once unless the repository tracks a file of that name, and `direnv allow`s when direnv is available. That `.envrc`, the repository's own or the managed one, is the done marker: `ConditionPathExists=!<path>/.envrc` |

**The first clone is not TOFU.** Both baselines pin github.com's
published SSH host keys in `programs.ssh.knownHosts` (see Host-key
trust), so the activation step below authenticates the forge
against a committed key on a host that has never talked to it.
A forge the framework does not pin is the operator's to add, and an
assertion is what asks: every forge host a declared repository
reaches over ssh has a `programs.ssh.knownHosts` entry (its attribute
name or one of its `hostNames`), or the fleet does not evaluate. An
unpinned forge is otherwise a unit that fails `Host key verification
failed` every 30 s until its start limit, which is a fleet-data
mistake wearing a runtime failure's clothes.

**A declared repository is a checkout.** `nixhold.repositories` on
a host is the list of checkouts that host has: the secret, the forge
block, the direnv library and the clone unit all follow from the one
declaration, and a host that declares none gets none. No hostkind
decides it; a fleet shares one list between hosts the way it shares
any module, by importing it. A declaration without its checkout
would be dead weight: the env loads only inside the checkout, the
direnv library points at it, and the forge block serves its clone
and pushes (the fleet repo's own block comes from `layout.repoUrl`,
declared or not).

**The clone is a unit.** Each runs when the operator's user manager
starts (at login, or at boot where the operator lingers) and retries
until it succeeds (`~/.ssh/identity` may not be readable yet:
agenix on darwin decrypts asynchronously under launchd, the network
may not be up, the key may not have been minted at all; each is an
exit 1 and a retry, never a silent skip). It never pulls, and it
never touches an existing `.envrc`: the framework's write is a
comment pointing at the direnv library, and the exclude entry
keeps it out of a repo whose other contributors never asked for
it.

**One outbound key, and a named exception.** The fleet has one
outbound key, `identity`, and registers it everywhere. Per-forge
*users* never justify a second key: forges that need one already
put it in the url (CodeCommit's grant-specific user is the ssh
username); that is why the derived matchBlock deliberately omits
`User`, and why there is no `nixhold.forges`. What does justify one
is a forge that cannot take the identity's **algorithm**: AWS
CodeCommit accepts only ssh-rsa (2048 to 16384 bits), so no
registration of an ed25519 key ever works there. For that case a
repository names the algorithm, `key = "rsa"`, and the rest
follows: the framework declares `identity-rsa` — fleet-scoped,
framework-owned, `sshKeyType = "rsa"`, not required — the forge's
block names it instead of `identity` once it is provisioned, and
the clone waits for it. The key is per *algorithm*, not per
repository or forge: two forges that both need rsa share
`identity-rsa`, exactly as every ed25519 forge shares `identity`.
The manual step is the same one: `nixhold secret edit identity-rsa`
mints the key and prints the pubkey to register on that forge,
**once** (CodeCommit mints an ssh key ID on upload; that ID is the
url's user). `keys/login.pub`, commit signing and the fleet repo's
own clone stay on `identity`.

The only manual step in the whole chain is registering an outbound
pubkey on each forge — **once**, for both auth and signing, and
never again when a machine joins. The CLI prints that line when it
mints the key, and on a fleet with no login keys of its own the
`identity` line is also what `keys/login.pub` is seeded with (see
"Login keys").

**Signing is opt-in.** `signByDefault` stays off, so a plain
`git commit` writes an unsigned commit and `git commit -S` signs
with the identity key. The framework still names `format` and
`key`, so the opt-in needs no further configuration.

Signing every commit by default cost more than it proved. The
signature is made with the key that already authorized the push:
one key does auth and signing (see "No forge keys"), so possession
of it is what the transport established before the commit object
was written. What it detects is a forge-account compromise that
does not include the ssh key — a stolen token, a session, a commit
authored in a web UI — and that detection only pays out on a fleet
whose branch protection requires signed commits.

Against that, `signByDefault` gates every commit on a file that
only exists after a deploy. `identity.active` means the ciphertext
is committed, not that this machine has decrypted it, so a fresh
host, a fresh checkout, and every verb running between `secret
rekey` and the deploy that follows it have signing on and no key.
A CLI verb that commits its own generated files dies mid-way
there, which is the worst moment to fail: the files are written
and the commit is not. An opt-in has no such window, and a fleet
that wants signed history turns it on in its own HM config
alongside the branch protection that makes it mean something.

**Env is opaque.** Neither the global `env` secret nor a
repository's is a Nix-declared list of variable names: they are
`KEY=value` files, edited with `nixhold secret edit`, sourced
wholesale (`set -a`). Declaring the names in Nix would put half of
each pair in the repo in cleartext and buy nothing the file does
not already say — and a repository's env changes far more often
than its host's closure should.


