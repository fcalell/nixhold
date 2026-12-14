# nixhold — architecture

The framework as implemented. Decisions are stated once, in the page that owns them; shapes turned down are in [decisions/rejected.md](./decisions/rejected.md). The implementation in `modules/`, `lib/` and `cli/` is the reference for exact code.

Pages:

- [Android hosts](./architecture/android-hosts.md)
- [CLI](./architecture/cli.md)
- [Fleet contract — `mkFleet`](./architecture/fleet-contract.md)
- [Fleet data — `nixhold.fleet.*`](./architecture/fleet-data.md)
- [Fleet installer images](./architecture/fleet-installer-images.md)
- [Guests](./architecture/guests.md)
- [Hardware](./architecture/hardware.md)
- [Layers](./architecture/layers.md)
- [Network exposure](./architecture/network-exposure.md)
- [Operator lifecycle](./architecture/operator-lifecycle.md)
- [Pressure](./architecture/pressure.md)
- [Provisioning](./architecture/provisioning.md)
- [Repositories & env](./architecture/repositories.md)
- [Secrets](./architecture/secrets.md)

## Principles

1. **Two layers: framework + personal config.** Framework consumed
   via flake outputs; the author's fleet is the canonical example,
   in a separate repo.
2. **Identity is the central contract** — a Nix value passed to
   `mkFleet`, not a file read from disk.
3. **Auto-wiring, Catppuccin-style.** Set identity once; user,
   home dir, git author, agenix owner, nix trust follow via
   `mkDefault`.
4. **`mkDefault` discipline + named exceptions.** Everything
   auto-wired is overridable; hard requirements (zsh) are named.
5. **Magic over explicit, opinionated over flexible.** Removing a
   knob needs less justification than adding one.
6. **README principles carry over**: the recipient list is the
   security boundary; composition over inheritance;
   hardware-is-data; no platform branching in modules. That
   boundary is drawn once, around the fleet: every ciphertext is
   encrypted to the operator recipients plus the single fleet key
   every host holds. A secret's `scope` picks the path the
   ciphertext lives at, never who can open it (see "One fleet
   key").
7. **Unified framework, not a backend toolkit.** Agenix is the
   secrets system, Caddy the reverse proxy, Tailscale the mesh.
   Consumers who want sops/nginx/headscale fork harder.
8. **Convention over configuration; declaration is the registry.**
   Predictable file shapes at declared paths; explicit indexes
   (`modules/<kind>/default.nix`, `nixhold.secrets.<name>`); lint
   enforces file ↔ declaration in both directions.
9. **Foundations over features.** Framework ships namespaces,
   introspection, lint; stacks (monitoring, backup) are consumers
   of the same namespace.
10. **Plain NixOS options are the API.** `mkOption` is the
    publish, `config` read is the subscribe. No facet vocabulary,
    no registry indirection.
11. **One operator CLI: `nixhold`.** Thin verbs over existing
    tools; unique value is status/lint/scaffolds reading
    `config.nixhold.*`.
12. **Total declarability of network presence.** Every endpoint a
    service exposes is declared in `expose`; the framework answers
    "what runs where, bound how, reachable how" from config alone.
13. **One-pass eval.** Each host evaluates independently, seeing
    its own services + `config.nixhold.fleet`. Cross-host concerns
    are explicit topology, never re-evaluation with a global view.
14. **No filesystem discovery in framework eval.** `mkFleet`
    consumes Nix values; the framework never walks directories.
    Layout defaults are computed subpaths of `inputs.self` —
    values, not discovery. The CLI may *write* to layout paths.
    Named path exceptions: `facter.json`, `/etc/nixhold/fleet.key`,
    `flake.nix`, the `.age` extension, committed pubkeys under
    `layout.keysDir` (read at eval to compute recipients,
    authorized keys and known_hosts).
15. **Thin operator glue.** Every verb = reading declared options
    + computing arguments + invoking an underlying tool. Logic
    beyond that needs justification in the verb's docstring.
16. **Repo + an operator route reconstructs the fleet.** No
    machine is special. Every artifact needed to
    rebuild/reinstall/reformat any host is committed (encrypted to
    the operator when private: secret ciphertexts, the fleet key
    at `keys/fleet.key.age`, and the wrapped operator identity
    when the fleet keeps one). The only state outside git is the
    operator's own route to the age identity: a passphrase, a
    FIDO2 hardware token, or both (see "Operator routes"). A
    host's own ssh key is deliberately *not* in that set: it is
    random per install, pins `known_hosts` and decrypts nothing,
    so a lost one costs a single line in `keys/hosts/<host>.pub`.
    What every host needs to read its secrets is the fleet key,
    and the repo is the only place it survives. Plaintext key
    material lives in a verb's scratch root for the span of that
    verb and never at rest. Any host can be installed or recovered
    from a fleet installer image + a route.


