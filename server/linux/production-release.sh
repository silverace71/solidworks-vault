#!/usr/bin/env bash
# Sourced by both consumers. Generate private working metadata from GitHub API.
# No JSON release assets or credentials required. Fail closed on missing digests.
select_production_release() {
    local repo="$1" work="$2" version commit comparison
    [[ "$repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die 'Invalid release repository'
    curl -fSsL --retry 2 --max-time 60 -H 'Accept: application/vnd.github+json' \
        "https://api.github.com/repos/$repo/releases?per_page=30" -o "$work/releases.json" || die 'Could not fetch GitHub releases'
    jq -e 'type == "array"' "$work/releases.json" >/dev/null || die 'Invalid release listing'
    # Older team-branded releases are not eligible. Older universal releases may
    # still contain JSON assets; ignore them and use the API metadata instead.
    jq '[.[] | select(.draft == false and .prerelease == false) |
        select(.tag_name | test("^v(0|[1-9][0-9]*)[.](0|[1-9][0-9]*)[.](0|[1-9][0-9]*)$")) |
        ("SwVault-Universal-" + .tag_name[1:]) as $stem |
        select(any(.assets[]?; .name == ($stem + ".zip")) or any(.assets[]?; .name == ($stem + "-Setup.exe")))] |
        sort_by(.tag_name[1:] | split(".") | map(tonumber)) | last // {}' \
        "$work/releases.json" > "$work/release.json" || die 'Could not select release'
    version="$(jq -r '.tag_name // ""' "$work/release.json")"
    [[ -n "$version" ]] || return 1
    version="${version#v}"
    commit="$(jq -r '.target_commitish // ""' "$work/release.json")"
    [[ "$commit" =~ ^[0-9a-f]{40}$ ]] || die 'Release must target an exact commit SHA'
    # Validate exactly one of each required asset, canonical URL, byte count and
    # GitHub-calculated SHA-256. Never substitute a locally computed expected hash.
    jq -e --arg v "$version" --arg repo "$repo" --arg commit "$commit" '
        def asset($name):
            [.assets[]? | select(.name == $name)] |
            if length != 1 then error("Missing/duplicate asset: " + $name) else .[0] end |
            if .state == "uploaded" and
               .browser_download_url == ("https://github.com/" + $repo + "/releases/download/v" + $v + "/" + $name) and
               (.size | type == "number" and . > 0 and . == floor) and
               (.digest | type == "string" and test("^sha256:[0-9a-f]{64}$"))
            then {file: .name, size: .size, sha256: .digest[7:]}
            else error("Invalid asset metadata: " + $name) end;
        ("SwVault-Universal-" + $v) as $stem |
        {schema:1, version:$v, zip:asset($stem + ".zip"), setup:asset($stem + "-Setup.exe"), server:asset("swvault-server.tar.gz"), commit:$commit}' \
        "$work/release.json" > "$work/verified-assets.json" || die 'Missing or invalid GitHub asset checksums/metadata'
    curl -fSsL --retry 2 --max-time 60 "https://api.github.com/repos/$repo/commits/v$version" -o "$work/tag.json" || die 'Could not resolve release tag'
    [[ "$(jq -r .sha "$work/tag.json")" == "$commit" ]] || die 'Release tag does not match target commit'
    curl -fSsL --retry 2 --max-time 60 "https://api.github.com/repos/$repo/compare/$commit...prod" -o "$work/compare.json" || die 'Could not verify prod ancestry'
    comparison="$(jq -r .status "$work/compare.json")"
    [[ "$comparison" == ahead || "$comparison" == identical ]] || die 'Release is not on prod'
    # Preserve internal manifest schema for R2 Worker and Windows metadata.
    jq '{schema,version,zip,setup}' "$work/verified-assets.json" > "$work/manifest.json" || die 'Could not generate installer manifest'
    jq '{schema,channel:"prod",package:"universal",version,commit,serverSha256:.server.sha256,serverSize:.server.size}' \
        "$work/verified-assets.json" > "$work/production.json" || die 'Could not generate server metadata'
}
