# Vision

**An opinionated, Nix-native personal-infrastructure framework.**
Single operator, single fleet, 1–10 machines they own. A forker
stands up a workstation + server pair in an afternoon; host files
read as declarations of intent, not plumbing.

Product pillars:

1. **Easy install / configure / reformat of whole systems** — one
   CLI, generated hardware config, no hand-authored boilerplate.
2. **No primary machine** — repo + an operator route reconstructs
   the entire fleet (principle 16). The operator may have access to
   no existing machine at a given moment; a fleet installer image
   (the bootable ISO, or the WSL installer on a Windows machine)
   plus the passphrase, or the hardware token, must suffice.
3. **Easy secrets management** — one declaration pattern, one
   manifest, agenix as part of the framework.
4. **Sync between systems** — fleet-wide identity, ssh wiring, and
   shared services from one source of truth.

Audience: people managing whole machines (workstation + homelab +
maybe a VPS) who want reproducible builds, atomic activation, and
everything declared together. Non-audience: module-library authors
wanting building blocks (the framework ships opinions), and people
who just want docker-compose on one VPS (tell them so — the
framework's unit is the machine, not the container; NixOS
containers can still implement any `nixhold.services.*` module).


