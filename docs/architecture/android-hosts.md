# Android hosts

An Android device is a host: a fleet entry with `arch =
"aarch64-android"`, a profile, modules and a place on the tailnet,
the same manifest line as a server or a Mac. What differs is what a
build produces and where it runs. A NixOS or Darwin host builds its
own closure and activates it; an Android device runs a stock system
nobody reflashes, so its "system" is a **plan**: what adb puts on
the device, built on the operator's seat and applied over adb by
`nixhold deploy`. Android is the third arch family the mkFleet
contract dispatches on: its own builder, its own output namespace,
no branching in the other two. `aarch64-android` is not a Nix
system; it is the family tag, and nothing is ever built for the
device itself.

**The eval.** `androidConfigurations.<system>.<name>` is
`lib.evalModules` over the android baseline
(`androidModules.nixhold`), the profile, the framework baseline
every host gets (`networking.hostName`,
`nixhold.{identity,layout,fleet}`, the `nixhold.secrets`
declarations) and `hosts.<name>.modules`, in the order the other
two families use, with the same four `specialArgs`. The namespace
is keyed by system where the other two are not: everything an
android host is built from (its APKs, the plan file) is fetched
and written by the machine running deploy, so `pkgs` is that
machine's nixpkgs and a fleet with an android host carries one
eval per system the CLI is packaged for. The CLI knows its own
system at build time and evaluates that one.

**The option surface.** The android module tree stands where
nixpkgs' NixOS modules stand for the other platforms, and its names
follow one rule: a NixOS name where the concept is the same, an
`android.*` name where Android has no NixOS counterpart.

| Option | On the device | Read (what deploy converges against) |
|---|---|---|
| `networking.hostName` (defaults to the fleet name, like every host) | `settings put global device_name` | `settings get global device_name` |
| `environment.systemPackages` — a list of APK derivations, `pkgs.fetchurl` from a release URL by hash | `adb install -r <store path>` | `pm path <id>` and `sha256sum` on the device against the store file. The package id and `versionName` are read out of the APK at build time (a pure-Python manifest parser, so every seat system), never typed a second time |
| `android.removedPackages` — package ids | `pm uninstall -k --user 0` | `pm list packages` |
| `android.settings.{global,secure,system}.<key>` — strings | `settings put` | `settings get` |
| `android.launcher` — an activity | `cmd package set-home-activity` | the resolved `HOME` activity |
| `android.deviceOwner` — an admin receiver; needs a device with no account | `dpm set-device-owner` | `dumpsys device_policy` |

`system.build.plan` is one derivation: the JSON of all of it, with
the APK store paths, so building it fetches the APKs. Nothing
else: no `nixhold.services`, no `home`, no ssh matchBlock, no login
keys, no secret placed on the device. `disk`, `publicIp` and
`publicFqdn` are `null` on an android host by assertion.

**Reaching the device.** Address is fleet data like any host's: an
android host is on every tailscale network by default, the
Tailscale app is on it (the `kiosk` profile installs it; a phone
has it from Play), and `derived.address.<name>.<tailnet>` is what
deploy connects to (`adb connect <addr>:5555`, network debugging
on). A device adb reaches over USB carries `serial` instead, a host
field the CLI writes on first contact the way `host install` writes
`disk`: the picker's output, never the operator's input. When
neither answers, or the host has neither yet (a Shield before
Tailscale is on it, Tailscale being one of the APKs deploy
installs), deploy lists what adb sees right now (`adb devices -l`
for USB, `adb mdns services` for the LAN, which a device with
network debugging on advertises) and the operator picks by model
and serial. A USB pick is written back as `serial`; a network pick
is not, an `ip:port` being a lease rather than an identity.

**One key.** The `adb` secret is fleet scope, declared by the
android baseline on every android host: RSA-2048 as PKCS#8, the
shape adbd pairs with, minted by its generator. Deploy decrypts it
over one operator route into the scratch root and hands it to adb
as `ADB_VENDOR_KEYS`; a NixOS host that drives a device itself
imports the same declaration (`modules.infra.adbKey`) and reads
the placed file.
One consent per device covers every driver, and the consent is the
first connection: adbd puts the key's fingerprint on the screen,
`adb devices` says `unauthorized`, and deploy waits and says so.

**Converge, not switch.** Deploy on an android host reads each
surface before writing it and applies only the difference, one
line per change; a run with nothing to change prints nothing and
touches nothing. `--dry-run` prints the difference and stops;
`--mode` is a usage error. It is N adb calls, not an atomic
activation: a failure midway leaves the device between two plans
and the next run continues from there, nothing rolls back. No
daemon, no timer, no drift watch: the device is what the last
deploy left, until the next.

**Profiles are by use, not by device.** `kiosk` is a screen nobody
logs into and the fleet owns end to end: Webview Kiosk as the
launcher and the device owner, Tailscale, network debugging assumed
on. `mobile` is a person's phone or tablet: accounts stay, no
owner, no launcher, nothing installed by default (Play keeps the
apps); it declares nothing past the baseline and exists so the
manifest names the kind. What a screen shows or plays is the host
module's (the dogfood puts Jellyfin for Android TV on its Shields).

**Out of adb's reach**, so never declared: accounts, the Play
Store, in-app sign-ins (Tailscale, a media server), the consent
itself. They are the device's manual steps. An APK version moves by
editing its URL and hash, as any pinned artifact does; `nixhold
update` moves inputs and an APK is not one.


