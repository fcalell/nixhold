# Rule: every `required = true` secret has ciphertext committed where
# its scope puts it — `secrets/<host>/<name>.age` for a host secret,
# the one `secrets/<name>.age` for a fleet one.
# Replaces the dropped `secret check` verb; the fix is
# `nixhold secret edit <host>`.
#
# A host not installed yet (nh_host_installed) is skipped: its install
# provisions every required secret, so before it they are missing by
# design, and rule 08 reports its missing key.

sdir="$(nh_worktree_secrets_dir)" || exit 2
worst=0
while IFS= read -r line; do
	h="${line%% *}"
	platform="${line##* }"
	[ -n "$h" ] || continue
	installed="$(nh_host_installed "$h" "$platform")" || exit 2
	[ "$installed" = true ] || continue
	json="$(nh_host_secrets "$h" "$platform" 2>/dev/null)" || {
		echo "ERROR: could not evaluate nixhold.secrets for $h — required-secret check skipped"
		[ "$worst" -lt 2 ] && worst=2
		continue
	}
	while IFS=$'\t' read -r n scope; do
		[ -n "$n" ] || continue
		if [ ! -e "$(nh_secret_file "$sdir" "$h" "$n" "$scope")" ]; then
			echo "VIOLATION: $h/$n is required but has no ciphertext (run 'nixhold secret edit $h')"
			worst=3
		fi
	done < <(printf '%s' "$json" | jq -r '
    to_entries[] | select(.value.required)
    | [ .key, (.value.scope // "host") ] | @tsv')
done < <(nh_hosts)

[ "$worst" -eq 0 ] && echo "OK: every installed host has its required secrets provisioned"
exit "$worst"
