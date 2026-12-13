#!/bin/sh
# Decide whether this CI run publishes a release, and the version to build.
#
#   tools/release-version.sh
#
# Prints (and appends to $GITHUB_OUTPUT when set):
#   release=true|false   publish a GitHub release from this run
#   version=X.Y.Z        version for the .ipk (a dev version when not releasing)
#   apk_version=...      the same for the .apk (apk allows no free text)
#   tag=vX.Y.Z           the release's tag (when releasing)
#
# When it releases:
#   - A pushed version tag (v1.2.3): always, as that version.
#   - A push to main (a merged pull request): only if the package changed since
#     the last release (files/, pkg/ or the package build scripts). The version
#     is the last release's with the patch number raised, or the minor or major
#     number when the merged pull request has the label release:minor or
#     release:major. The label release:skip publishes nothing.
#   - Anything else (pull requests, other branches): never.
#
# Uses GITHUB_REF_TYPE, GITHUB_REF, GITHUB_EVENT_NAME, GITHUB_SHA and
# GITHUB_REPOSITORY, and `gh` for the merged pull request's labels.
# TSD_LABELS="release:minor ..." stands in for the labels (testing).
set -eu

# what goes into the package: a change here means a new release
PACKAGE_PATHS="files pkg tools/build-ipk.py tools/build-apk.sh"

out() {
	echo "$1"
	[ -z "${GITHUB_OUTPUT:-}" ] || echo "$1" >> "$GITHUB_OUTPUT"
}
note() { echo "release-version: $*" >&2; }

sha=${GITHUB_SHA:-$(git rev-parse HEAD)}
release=false
version=

if [ "${GITHUB_REF_TYPE:-}" = tag ]; then
	version=${GITHUB_REF#refs/tags/v}
	release=true
	note "tag push: releasing $version"
elif [ "${GITHUB_EVENT_NAME:-}" = push ] && [ "${GITHUB_REF:-}" = refs/heads/main ]; then
	# the last release: the highest vX.Y.Z tag
	last=$(git tag -l 'v[0-9]*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1 || true)
	if [ -n "$last" ] && git diff --quiet "$last" "$sha" -- $PACKAGE_PATHS; then
		note "the package is unchanged since $last: no release"
	else
		if [ -n "${TSD_LABELS+set}" ]; then
			labels=$TSD_LABELS
		else
			labels=$(gh api "repos/$GITHUB_REPOSITORY/commits/$sha/pulls" --jq '.[0].labels[].name' 2>/dev/null || true)
		fi
		case " $(echo $labels) " in
			*" release:skip "*) bump=skip ;;
			*" release:major "*) bump=major ;;
			*" release:minor "*) bump=minor ;;
			*) bump=patch ;;
		esac
		# no release yet: start from 0.0.0
		v=${last#v}
		v=${v:-0.0.0}
		major=${v%%.*} rest=${v#*.}
		minor=${rest%%.*} patch=${rest#*.}
		case $bump in
			major) version=$((major + 1)).0.0 ;;
			minor) version=$major.$((minor + 1)).0 ;;
			patch) version=$major.$minor.$((patch + 1)) ;;
		esac
		if [ $bump = skip ]; then
			note "labelled release:skip: no release"
		elif git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then
			echo "release-version: tag v$version already exists" >&2
			exit 1
		else
			release=true
			note "package changed since ${last:-the start}: releasing $version ($bump)"
		fi
	fi
fi

if [ $release = true ]; then
	echo "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || {
		echo "release-version: bad version '$version' (needs X.Y.Z)" >&2
		exit 1
	}
	out "release=true"
	out "version=$version"
	out "apk_version=$version"
	out "tag=v$version"
else
	# a build to test, not to publish
	out "release=false"
	out "version=0.0.0-dev.$(git rev-parse --short "$sha")"
	# apk versions allow no free text: 0.0.0_git<commit time>
	out "apk_version=0.0.0_git$(git log -1 --format=%ct "$sha")"
	out "tag="
fi
