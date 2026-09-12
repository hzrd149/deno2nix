#!/usr/bin/env bash
set -euo pipefail

vendor_root="${1:?usage: normalize-jsr-metadata.sh VENDOR_ROOT}"
jsr_root="$vendor_root/jsr.io"

if [[ ! -d "$jsr_root" ]]; then
  exit 0
fi

while IFS= read -r -d '' meta; do
  package_dir="$(dirname "$meta")"
  mapfile -t versions < <(
    find "$package_dir" -maxdepth 1 -type f -name '*_meta.json' -printf '%f\n' \
      | sed 's/_meta\.json$//' \
      | sort -V
  )

  if (( ${#versions[@]} == 0 )); then
    echo "No immutable version metadata found next to $meta" >&2
    exit 1
  fi

  vendored_json="$(printf '%s\n' "${versions[@]}" | jq -R . | jq -s .)"
  # "sort -V" orders prereleases *after* the release they precede
  # (1.0.0 < 1.0.0-beta.2 < 1.0.0-rc.1), so ".latest" is the last vendored
  # version that carries no prerelease suffix, falling back to the last entry
  # overall when every vendored version is a prerelease.
  jq --sort-keys --argjson vendored "$vendored_json" '
    (.versions
      | to_entries
      | map(select(.key as $version | $vendored | index($version)))
      | sort_by(.key)
      | from_entries
    ) as $versions
    | ($vendored | map(select(test("-") | not))) as $releases
    | {
      scope: .scope,
      name: .name,
      latest: (
        if ($releases | length) > 0 then $releases[-1] else $vendored[-1] end
      ),
      versions: $versions
    }
  ' "$meta" > "$meta.normalized"
  mv "$meta.normalized" "$meta"
done < <(find "$jsr_root" -mindepth 3 -maxdepth 3 -type f -name meta.json -print0 | sort -z)
