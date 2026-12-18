#!/usr/bin/env bash
set -euo pipefail

upstream=${1:?Expected an upstream release tag}
config=src-tauri/tauri.conf.json
current=$(jq -er '.version' "$config")
version=${upstream#ttl-v}
patch='^2\.5\.(0|[1-9][0-9]*)$'
if [[ $upstream != ttl-v* || ! $version =~ $patch || ! $current =~ $patch ]]; then
    echo '::notice::Only stable 2.5.x releases are eligible. Other versions require manual review.'
    exit 0
fi
if (( ${version##*.} <= ${current##*.} )); then
    echo "Already on $current; skipping $upstream."
    exit 0
fi

tag="$upstream-cn.1"
if git show-ref --verify --quiet "refs/tags/$tag"; then
    echo "::error::Tag $tag already exists. Check the previous release run."
    exit 1
fi
git fetch --no-tags https://github.com/TwintailTeam/TwintailLauncher.git "refs/tags/$upstream"
target=$(git rev-parse 'FETCH_HEAD^{commit}')
base=$(git merge-base HEAD "$target")
if ! git diff --quiet "$base" "$target" -- .github packaging/aur aur; then
    echo '::error::Upstream changed automation or packaging paths. Review before merging.'
    exit 1
fi

# The fork differs here only by its adjacent identifier. Do not resolve any
# other conflict or discard unrelated config changes on either side.
cn_config() {
    git show "$1:$config" | sed 's/"identifier": "twintaillauncher"/"identifier": "twintaillauncher-cn"/'
}
if ! cn_config "$base" | cmp - "$config"; then
    echo '::error::Unexpected fork-specific Tauri configuration. Review before merging.'
    exit 1
fi

git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
if ! git merge --no-ff --no-commit "$target"; then
    if [[ $(git diff --name-only --diff-filter=U) != "$config" ]]; then
        echo '::error::Upstream merge requires manual conflict resolution.'
        exit 1
    fi
    if ! git show "$target:$config" | jq -e --arg version "$current" --slurpfile base <(git show "$base:$config") \
        '(.version = $version) == $base[0]' >/dev/null; then
        echo '::error::The conflicting Tauri update changes more than the version.'
        exit 1
    fi
    cn_config "$target" > "$config"
    git add -- "$config"
fi
jq -e --arg version "$version" '.version == $version and .identifier == "twintaillauncher-cn"' "$config" >/dev/null
jq -e --arg version "$version" '.version == $version' package.json >/dev/null
git commit -m "Merge upstream $upstream into cn"
echo "tag=$tag" >> "$GITHUB_OUTPUT"
