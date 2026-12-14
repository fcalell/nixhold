# Fleet contract — `mkFleet`

Single forker-facing entrypoint: `nixhold.lib.mkFleet { inputs,
identity, networks, hosts, layout? }`. All Nix values; no files
read from disk. A minimal fork passes only `inputs`, `identity`,
`networks`, `hosts` — `layout` is fully defaulted.

| Parameter | Purpose |
|---|---|
| `inputs` | the forker's flake-call attrset; heavy deps resolved from `inputs.nixhold.inputs.*`; `inputs.self` roots the layout defaults |
| `identity` | `{ username, fullName, email }` |
| `layout` (optional) | CLI filesystem contract; every field defaults from `inputs.self`: `secrets` → `/secrets`, `hostsFile` → `/hosts.nix`, `modulesDir` → `/modules`, `profilesDir` → `/profiles`, `hostsDir` → `/hosts`, `keysDir` → `/keys`, `ageRecipient` → `/keys/operator.pub` (the operator recipient *list*, one age recipient per line), `ageIdentityWrapped` → `/keys/operator.age` when that file exists and `null` when it does not (`nullOr path`; see "Operator routes"). `repoUrl` is the one non-derivable field — a bare `owner/repo` slug (github.com assumed, cloned over SSH with the fleet's `identity` key), typed to reject URL schemes and a `.git` suffix since both the remote and `programs.nixhold.fleetDir` are built out of it; required to build the installer images, unused otherwise. Defaulting is computed values off `self`, not filesystem discovery (principle 14 intact) |
| `networks` | `{ <name> = { type, magicDnsSuffix?, domain? }; }` |
| `hosts` | `{ <name> = { arch, profile, modules, networks?, disk?, serial?, publicIp?, publicFqdn?, guests? }; }`; `arch` names the family the builder dispatches on, `aarch64-android` included (see "Android hosts"); `guests` names the hosts this machine runs as containers (see "Guests") |
| `sync` (optional) | `{ <folder> = { <host> = { path, type?, versioning? }; }; }`: the syncthing topology, a folder's path and role on every host that carries it (see "Syncthing: identity and topology are fleet data"). Cross-host by nature, so it sits here beside `networks` and not on a host |

Rules:

- The forker owns the heavy inputs. The template declares every
  root input nixhold declares (nixpkgs, home-manager, nix-darwin,
  agenix, disko, nixos-hardware, nixos-wsl) and rebinds each
  with `inputs.nixhold.inputs.<x>.follows`, so the fleet's lock is
  the only lock that builds anything: nixhold's own `flake.lock`
  feeds its checks and devShell and nothing else. `nixhold update`
  therefore moves everything, and moves it from the fleet (see
  "Inputs: who pins what").
- Per-host module list, in order: platform baseline bundle
  (`nixosModules.nixhold` / `darwinModules.nixhold`) →
  `host.profile` → framework baseline (hostname, platform,
  `nixhold.{identity,layout,fleet}`) → `host.modules`.
  `specialArgs` = `{ inputs, identity, fleet, hostname }`.
- Dispatch is per arch family: separate NixOS, Darwin and Android
  builders, no `isDarwin` branching inside one builder. Android is
  the third family (see "Android hosts"); a fourth (BSD) is one more
  builder + output namespace. WSL is no family: a NixOS-WSL distro is
  a NixOS host, built by the NixOS builder. The NixOS baseline imports
  NixOS-WSL's module on every NixOS host, inert until `wsl.enable`,
  which the `workstationWsl` profile sets.
- Outputs: `nixosConfigurations`, `darwinConfigurations`,
  `androidConfigurations.<system>` (keyed by the seat that builds
  the plan, see "Android hosts"), plus
  re-exported `packages`/`apps` (the `nixhold` CLI), `formatter`
  (nixfmt), and the two installer images per Linux arch with ≥1
  host, `packages.<arch>.installerIso` and
  `packages.<arch>.installerWsl` (the WSL installer's builder, see
  "Fleet installer images") — emitted only once the images are
  actually buildable: `layout.repoUrl` set, the `identity`
  ciphertext present (an installer clones with it), *and* the fleet
  holding at least one operator route (a token recipient line in
  `layout.ageRecipient`, or a non-null `layout.ageIdentityWrapped`).
  A fleet that hasn't reached `nixhold iso` yet simply has no such
  attributes, so `nix flake show` stays green;
  `nixhold iso` is the one place that explains what is missing, and
  lint warns when `repoUrl` is set with no `identity` ciphertext
  to clone with.
- **Lint is not a flake check.** It shells out to `nix eval` and
  can't run inside a pure flake-check sandbox. Build-blocking
  invariants are module assertions instead.
- `profile` is a Nix value (attr reference), never a string. Typos
  fail at eval. No name-resolution layer anywhere.
- Platform module bundles are single exports
  (`nixosModules.nixhold`), not à-la-carte — partial imports would
  trip on asserted-co-present inter-module deps. Forkers customize
  via options.
- Module-internal imports use relative paths; only forkers consume
  `inputs.nixhold.*`.
- Pre-fleet CLI access: `nix run github:fcalell/nixhold#nixhold --
  <verb>` works without a fleet; fleet-context verbs error cleanly
  when no `mkFleet` flake is found.
- Versioning: the fleet's own `flake.lock` is the pin, for nixhold
  and for every heavy input alike. The template writes the inputs
  unpinned (`github:fcalell/nixhold`, `nixos-unstable`, …) and the
  first `nix flake lock` nails them to revisions; `nixhold update`
  is what moves them. No tags, no ref in the url — a ref would be a
  second pin to keep in step with the lock.
- Dogfood is out-of-tree from day 1: the author's fleet consumes
  `inputs.nixhold` like any forker.

Framework flake outputs: `lib.mkFleet`, `nixosModules.nixhold`,
`darwinModules.nixhold`, `androidModules.nixhold`,
`profiles.{server,desktopLinux,workstationWsl,workstationDarwin,kiosk,mobile}`,
`modules.services.<platform>.*`, `modules.infra.*`,
`apps.<sys>.nixhold`, `templates.default`, `formatter`, `checks`.

`templates.default` is the fork scaffold: `nix flake init -t` writes
`flake.nix` (a placeholder `mkFleet` call), `hosts.nix`,
`.gitignore`, and empty `secrets/`, `keys/`, `profiles/`, `modules/`
directories.


