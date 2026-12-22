# nixhold

The framework. The personal fleet that dogfoods it is a separate repo (`~/nix/`) consuming `inputs.nixhold`; use it as the target when iterating on the framework. Design and rationale: `docs/architecture.md`.

## Standing directives

- The framework is opinionated. Fewer knobs, more "set one thing, the rest follows."
- Plain NixOS options are the API: a typed `nixhold.*` option is the publish, a `config` read is the subscribe.
- No filesystem discovery in the framework eval. `mkFleet` consumes Nix values; only the CLI writes to layout paths.
- Thin operator glue: a verb reads declared options, computes arguments, and invokes an underlying tool.
- One operator, 1 to 10 hosts target scale. No multi-operator, no per-secret ACLs, no observability stack. LUKS only as the opt-in root encryption switch.
- Architectural changes go through `docs/architecture` first. Draft the change, surface 2 to 4 decisions for the user, then edit the docs; implementation follows the agreed design.

## Layout

```
flake.nix     library + apps + templates + profiles.* + modules.* outputs
lib/          framework helpers (mkFleet, ...)
modules/      kind-organized module bundles (identity, secrets, fleet, types, layout, home, services, infra, ...)
profiles/     shipped profiles, exposed as nixhold.profiles.*
cli/          one writeShellApplication; subcommand sources
template/     scaffold for `nix flake init -t .#`
docs/         architecture, product, decisions, procedures, roadmap (unbuilt work)
```

## Verify

`nix flake check` is the gate: it builds the CLI, runs shellcheck over every verb, library and lint rule (`cli-shellcheck`; `writeShellApplication` only sees the two-line wrapper), checks that every `nh_*` a verb calls is defined in a file its process sources (`cli-symbols`), and checks `shfmt` formatting from `.editorconfig` (`cli-shfmt`). `nixfmt` formats nix. Behaviour beyond that is verified on the dogfood fleet, which needs that repo to point at this checkout and `--allow-dirty-locks`.
