# The fleet view: `nixhold.fleet` (hosts, arch, networks, derived
# addresses) evaluated ONCE per CLI process and kept as JSON under the
# scratch root. Every roster question — which hosts exist, which
# platform a host is, how to reach it, what to offer in a picker — is
# answered from it, so no verb runs its own `nix eval` for the roster.
#
# The memo is a file, not a shell variable: command-substitution
# callers run in subshells and could not write a variable back. A verb
# that rewrites hostsFile calls nh_fleet_view_reset so the next reader
# sees the new roster.

# nh_fleet_view — the view as JSON on stdout:
#   { hosts:   { <name>: { arch, platform, networks, disk, serial, publicIp, publicFqdn,
#                          guests: { <guest>: { devices } } } },
#     network: { <name>: { type, magicDnsSuffix, domain } },
#     address: { <host>: { <network>: <addr|null> } },
#     machineOf: { <guest>: <machine> } }
# Non-zero when the fleet has no host to read it from, or the eval
# fails (the error is nix's own).
nh_fleet_view() {
	local root memo fleet json set
	root="$(nh_tmp_root)" || return 1
	memo="$root/fleet.json"
	if [ -s "$memo" ]; then
		cat "$memo"
		return 0
	fi
	fleet="$(nh_fleet_root)" || return 1
	# `profile` and `modules` are module values, not data — project the
	# host entries down to what is serialisable. `null` = the set is
	# empty; the darwin set is tried only then, so a mixed fleet costs
	# one eval.
	for set in nixosConfigurations darwinConfigurations; do
		json="$(nix eval --json --no-warn-dirty "$fleet#$set" --apply '
      cs:
      let f = (builtins.head (builtins.attrValues cs)).config.nixhold.fleet;
      in if cs == { } then null else {
        hosts = builtins.mapAttrs (n: h: {
          inherit (h) arch networks disk serial publicIp publicFqdn;
          guests = builtins.mapAttrs (_: g: { inherit (g) devices; }) h.guests;
          platform =
            if builtins.match ".*-darwin" h.arch != null then "darwin"
            else if builtins.match ".*-android" h.arch != null then "android"
            else "nixos";
        }) f.hosts;
        inherit (f) network;
        address = f.derived.address;
        machineOf = builtins.mapAttrs (_: g: g.machine) f.derived.guests;
      }')" || return 1
		if [ "$json" != "null" ]; then
			printf '%s' "$json" >"$memo" || return 1
			printf '%s' "$json"
			return 0
		fi
	done
	nh_err "fleet has no hosts yet"
	return 1
}

# Drops the fleet view AND the per-host `nixhold.secrets` memos
# (nh_host_secrets): a roster that lost a host must not keep answering
# for it — the recipient union of every fleet-scoped secret is
# computed from exactly that roster.
nh_fleet_view_reset() {
	local root
	root="$(nh_tmp_root)" || return 0
	rm -f "$root/fleet.json" "$root"/secrets.*.json
}

# nh_hosts [platform] — "<name> <platform>" per line, nixos first
# (then android, then darwin), optionally only one platform.
nh_hosts() {
	local only="${1:-}"
	nh_fleet_view | jq -r --arg p "$only" '
    .hosts | to_entries
    | map(select($p == "" or .value.platform == $p))
    | sort_by(.value.platform != "nixos", .key)[]
    | "\(.key) \(.value.platform)"'
}

# nh_all_hosts — every host name, one per line.
nh_all_hosts() {
	nh_hosts | cut -d' ' -f1
}

# nh_host_platform <host> — "nixos" | "darwin"; non-zero when the
# host is not in the fleet.
nh_host_platform() {
	local host="$1" p
	p="$(nh_fleet_view | jq -r --arg h "$host" '.hosts[$h].platform // empty')" || return 2
	[ -n "$p" ] || return 1
	printf '%s' "$p"
}

# nh_host_installed <host> <platform> — "true" once the install has
# committed keys/hosts/<host>.pub, which it does beside every required
# secret it provisions and the hardware report it writes; "false"
# before. An Android host runs no sshd and has no key: always "true".
# Non-zero when the keys directory cannot be resolved.
nh_host_installed() {
	local host="$1" platform="$2" keys_dir
	if [ "$platform" = "android" ]; then
		printf true
		return 0
	fi
	keys_dir="$(nh_worktree_keys_dir)" || return 2
	if [ -e "$keys_dir/hosts/$host.pub" ]; then printf true; else printf false; fi
}

# nh_host_arch <host> — the host's system double.
nh_host_arch() {
	nh_fleet_view | jq -r --arg h "$1" '.hosts[$h].arch // empty'
}

# nh_host_field <host> <field> — one host field from the view, raw
# (empty when null).
nh_host_field() {
	nh_fleet_view | jq -r --arg h "$1" --arg f "$2" '.hosts[$h][$f] // empty'
}

# nh_host_machine <host> — the machine that runs <host> as a guest
# ("Guests"); empty when it runs on its own hardware.
nh_host_machine() {
	nh_fleet_view | jq -r --arg h "$1" '.machineOf[$h] // empty'
}

# nh_install_route <host> — how <host> comes into being, one of a
# closed set every caller reads:
#   guest    a container of another host: its machine's deploy starts it
#   android  a device converged over adb: deploy is its first contact
#   darwin   a Mac activated in place, from the Mac itself
#   wsl      a NixOS-WSL distro (`wsl.enable`): the WSL installer
#            Windows imports, turned into the host from inside
#   iso      any other NixOS host: imaged from the fleet ISO
# Non-zero when the host is not in the fleet or does not evaluate.
nh_install_route() {
	local host="$1" platform wsl
	if [ -n "$(nh_host_machine "$host")" ]; then
		printf 'guest'
		return 0
	fi
	platform="$(nh_host_platform "$host")" || return 1
	case "$platform" in
		android | darwin) printf '%s' "$platform" ;;
		nixos)
			wsl="$(nh_host_eval "$host" nixos wsl.enable)" || return 1
			if [ "$wsl" = "true" ]; then printf 'wsl'; else printf 'iso'; fi
			;;
	esac
}

# nh_wsl_installer — true inside the fleet's WSL installer: the
# installer marker both images drop (lib/run.sh), on WSL's kernel,
# which is what tells it from the ISO.
nh_wsl_installer() {
	nh_installer_env || return 1
	case "$(uname -r)" in
		*[Mm]icrosoft*) return 0 ;;
	esac
	return 1
}

# nh_install_seat <route> — where a route's install runs, as the
# operator is told it: a Mac activates itself; a WSL host installs
# inside the WSL installer, the distro that becomes it and installs
# nothing else; the ISO's runs from any other machine, in place on
# the ISO or over ssh to one.
nh_install_seat() {
	case "$1" in
		darwin) printf 'on the Mac itself' ;;
		wsl) printf "inside the WSL installer: 'nixhold iso --wsl' on a Linux machine, imported on Windows" ;;
		iso) printf 'on the fleet ISO, or with --remote root@<ip> to a booted one from any machine but the WSL installer' ;;
	esac
}

# nh_install_here <route> — whether this machine is the route's seat
# (nh_install_seat).
nh_install_here() {
	case "$1" in
		darwin) [ "$(uname -s)" = "Darwin" ] ;;
		wsl) nh_wsl_installer ;;
		iso) ! nh_wsl_installer ;;
	esac
}

# nh_host_guests <machine> — the guests <machine> names, one per line.
nh_host_guests() {
	nh_fleet_view | jq -r --arg h "$1" '.hosts[$h].guests // {} | keys[]'
}

# nh_add_guest_entry <hosts-file> <machine> <guest> — write
# `guests.<guest> = { };` as the last field of <machine>'s roster entry:
# the machine names its guests, the guest's own entry says nothing
# about where it runs. Same entry shape as nh_set_host_field.
nh_add_guest_entry() {
	local file="$1" machine="$2" guest="$3" tmp
	if ! grep -qE "^[[:space:]]+${machine}[[:space:]]*=[[:space:]]*\{" "$file"; then
		nh_err "no entry for $machine in $file — the roster is not in the shape 'host add' writes"
		return 1
	fi
	tmp="$(mktemp -t nixhold-hosts.XXXXXX)" || {
		nh_err "could not create a temp file to rewrite $file"
		return 1
	}
	if ! machine="$machine" guest="$guest" awk '
    BEGIN { inside = 0; done = 0 }
    {
      if (!inside && !done && $0 ~ ("^[[:space:]]+" ENVIRON["machine"] "[[:space:]]*=[[:space:]]*\\{")) {
        inside = 1
        indent = $0
        sub(/[^ \t].*$/, "", indent)
        close_re = "^" indent "\\};[[:space:]]*$"
        print
        next
      }
      if (inside && $0 ~ close_re) {
        print indent "  guests." ENVIRON["guest"] " = { };"
        inside = 0
        done = 1
      }
      print
    }
  ' "$file" >"$tmp" || ! mv "$tmp" "$file"; then
		rm -f "$tmp"
		nh_err "could not write guests.$guest into $file"
		return 1
	fi
}

# nh_remove_guest_entries <hosts-file> <guest> — drop every
# `guests.<guest> = …;` a machine entry carries, one line or a block
# closed by `};` at the same indentation. A host that left the roster
# is nobody's guest.
nh_remove_guest_entries() {
	local file="$1" guest="$2" tmp
	grep -qE "^[[:space:]]+guests\.${guest}[[:space:]]*=" "$file" || return 0
	tmp="$(mktemp -t nixhold-hosts.XXXXXX)" || {
		nh_err "could not create a temp file to rewrite $file"
		return 1
	}
	if ! guest="$guest" awk '
    BEGIN { skip = 0 }
    {
      if (!skip && $0 ~ ("^[[:space:]]+guests\\." ENVIRON["guest"] "[[:space:]]*=")) {
        if ($0 ~ /;[[:space:]]*$/) next
        skip = 1
        indent = $0
        sub(/[^ \t].*$/, "", indent)
        close_re = "^" indent "\\};[[:space:]]*$"
        next
      }
      if (skip && $0 ~ close_re) { skip = 0; next }
      if (!skip) print
    }
  ' "$file" >"$tmp" || ! mv "$tmp" "$file"; then
		rm -f "$tmp"
		nh_err "could not remove guests.$guest from $file"
		return 1
	fi
}

# nh_set_host_field <hosts-file> <name> <field> <value> — write
# `<field> = "<value>";` into <name>'s roster entry: in place when the
# entry already has one, else as its last field. The fields the CLI
# writes are its own outputs — `disk` from the install picker, `serial`
# from deploy's device picker. The entry is found the way `host remove`
# finds it (opening line to the closing `};` at the same indentation).
nh_set_host_field() {
	local file="$1" name="$2" field="$3" value="$4" tmp
	if ! grep -qE "^[[:space:]]+${name}[[:space:]]*=[[:space:]]*\{" "$file"; then
		nh_err "no entry for $name in $file — the roster is not in the shape 'host add' writes"
		return 1
	fi
	tmp="$(mktemp -t nixhold-hosts.XXXXXX)" || {
		nh_err "could not create a temp file to rewrite $file"
		return 1
	}
	if ! name="$name" field="$field" value="$value" awk '
    BEGIN { inside = 0; done = 0; replaced = 0 }
    {
      if (!inside && !done && $0 ~ ("^[[:space:]]+" ENVIRON["name"] "[[:space:]]*=[[:space:]]*\\{")) {
        inside = 1
        indent = $0
        sub(/[^ \t].*$/, "", indent)
        close_re = "^" indent "\\};[[:space:]]*$"
        print
        next
      }
      if (inside) {
        line = indent "  " ENVIRON["field"] " = \"" ENVIRON["value"] "\";"
        if ($0 ~ ("^[[:space:]]+" ENVIRON["field"] "[[:space:]]*=")) { print line; replaced = 1; next }
        if ($0 ~ close_re) {
          if (!replaced) print line
          inside = 0
          done = 1
        }
      }
      print
    }
  ' "$file" >"$tmp" || ! mv "$tmp" "$file"; then
		rm -f "$tmp"
		nh_err "could not write $field into $file"
		return 1
	fi
}

# nh_deploy_self — the fleet host this machine is; non-zero when it is
# none of them. Match by hostname, and on a Mac fall back to the
# fleet's only darwin host — the fleet name and the macOS/MDM hostname
# routinely differ (especially before the first switch).
#
# Here rather than in a verb: the dispatcher sources one verb plus
# every library, and `deploy`, `status` and anything else that asks
# "am I this host?" all need it.
nh_deploy_self() {
	local here macs
	here="$(nh_hostname)"
	if nh_all_hosts | grep -qx -- "$here"; then
		printf '%s' "$here"
		return 0
	fi
	[ "$(uname -s)" = "Darwin" ] || return 1
	macs="$(nh_hosts darwin | cut -d' ' -f1)"
	case "$macs" in
		"" | *$'\n'*) return 1 ;;
	esac
	printf '%s' "$macs"
}

# nh_deploy_addr <host> — how the CLI reaches <host>: its address on
# the tailscale-typed network when that resolves, else the first
# non-null address on any other network. Empty when nothing resolves.
nh_deploy_addr() {
	nh_fleet_view | jq -r --arg h "$1" '
    ((.network | to_entries | map(select(.value.type == "tailscale")) | .[0].key) // "") as $ts
    | .address[$h] // {}
    | (.[$ts] // (to_entries | map(select(.value != null)) | .[0].value)) // empty'
}

# nh_layout <key> — nixhold.layout.<key> as JSON, read through any
# host (mkFleet sets layout uniformly).
nh_layout() {
	local key="$1" first platform
	first="$(nh_hosts 2>/dev/null | head -n1)" || first=""
	if [ -z "$first" ]; then
		nh_err "fleet has no hosts yet — layout cannot be probed"
		return 1
	fi
	platform="${first##* }"
	nh_host_eval "${first%% *}" "$platform" "nixhold.layout.$key"
}

# nh_tty — true when the operator can be asked something.
nh_tty() {
	[ -t 0 ] && [ -t 2 ]
}

# nh_pick_host <header> [platform] — one host from the roster (gum).
# Prints the name; non-zero on cancel or an empty roster. Callers
# check nh_tty first and print their usage line when there is nobody
# to ask.
nh_pick_host() {
	local header="$1" only="${2:-}" rows
	rows="$(nh_hosts "$only" | awk '{ printf "%-16s %s\n", $1, $2 }')" || return 1
	[ -n "$rows" ] || {
		nh_err "no ${only:+$only }host in the fleet"
		return 1
	}
	printf '%s\n' "$rows" | gum choose --header "$header" | awk '{ print $1 }'
}
