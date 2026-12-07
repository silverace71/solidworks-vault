#!/usr/bin/env bash
# Sourced by both production consumers. Only public, non-prerelease prod builds.
# Caller supplies a trusted owner/repo and a private temporary work directory.
select_production_release() {
    local repo="$1" work="$2" version commit url comparison
    [[ "$repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die 'Invalid release repository'
    curl -fSsL --retry 2 --max-time 60 -H 'Accept: application/vnd.github+json' \
        "https://api.github.com/repos/$repo/releases?per_page=30" -o "$work/releases.json" || die 'Could not fetch GitHub releases'
    jq -e 'type == "array"' "$work/releases.json" >/dev/null || die 'Invalid release listing'
    jq '[.[] | select(.draft == false and .prerelease == false) | select(.tag_name | test("^v[0-9]+[.][0-9]+[.][0-9]+$")) | select(any(.assets[]?; .name == "production.json"))] | sort_by(.tag_name[1:] | split(".") | map(tonumber)) | last // {}' "$work/releases.json" > "$work/release.json" || die 'Could not select release'
    version="$(jq -r '.tag_name // ""' "$work/release.json")"
    [[ -n "$version" ]] || return 1
    version="${version#v}"
    url="$(jq -r '.assets[] | select(.name == "production.json") | .browser_download_url' "$work/release.json")"
    [[ "$url" == "https://github.com/$repo/releases/download/v$version/production.json" ]] || die 'Unexpected production manifest URL'
    curl -fSsL --retry 2 --max-time 60 "$url" -o "$work/production.json" || die 'Could not fetch production manifest'
    jq -e --arg v "$version" '.schema == 1 and .channel == "prod" and .package == "universal" and .version == $v and (.commit | test("^[0-9a-f]{40}$")) and (.serverSha256 | test("^[0-9a-f]{64}$"))' "$work/production.json" >/dev/null || die 'Invalid production manifest'
    commit="$(jq -r .commit "$work/production.json")"
    [[ "$(jq -r .target_commitish "$work/release.json")" == "$commit" ]] || die 'Release commit does not match manifest'
    # Check the actual tag and current prod ancestry (also rejects accidentally tagged main builds).
    curl -fSsL --retry 2 --max-time 60 "https://api.github.com/repos/$repo/commits/v$version" -o "$work/tag.json" || die 'Could not resolve release tag'
    [[ "$(jq -r .sha "$work/tag.json")" == "$commit" ]] || die 'Release tag moved or does not match manifest'
    curl -fSsL --retry 2 --max-time 60 "https://api.github.com/repos/$repo/compare/$commit...prod" -o "$work/compare.json" || die 'Could not verify prod ancestry'
    comparison="$(jq -r .status "$work/compare.json")"
    [[ "$comparison" == ahead || "$comparison" == identical ]] || die 'Release is not on prod'
}
