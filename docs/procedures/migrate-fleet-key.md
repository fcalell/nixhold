# Migrate a pre-fleet-key fleet

A fleet laid out for per-host recipients moves in four steps, once:

1. `git mv secrets/shared/<n>.age secrets/<n>.age` and
   `git mv secrets/hosts/<h> secrets/<h>`; `git rm` the
   `.recipients` sidecars, `keys/hosts/*/host.key.age`,
   `keys/repo.key.age` and `keys/identity.pub`;
   `git mv keys/hosts/<h>/host.pub keys/hosts/<h>.pub`.
2. `nixhold secret rekey` — it mints `keys/fleet.key.age` +
   `keys/fleet.pub` when they are missing, opens every ciphertext
   over one operator route, re-encrypts each to the operator lines
   + `fleet.pub`, and seeds `keys/login.pub` from the `identity`
   pubkey when that file is absent. Commit.
3. `nixhold deploy <host>` per host: deploy installs
   `/etc/nixhold/fleet.key` before it switches. Between steps 2
   and 3 a host cannot decrypt — its ssh key is no longer a
   recipient — so do not reboot one in that window.
4. `nixhold iso --flash` to rebuild the image around the clone
   credential, then delete the forge's deploy key.

Lint names the old layout: a `.recipients` file, a `secrets/shared/` or a `secrets/hosts/` directory is an error pointing here.
