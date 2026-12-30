#!/bin/bash
#
# publish-release.sh -- publishes a manot release on GitHub: creates the
# tag v<version> on the commit you have checked out, and a GitHub Release
# for it with the release files attached as downloads.
#
# Run it after bundleme.sh, once the files are in releases/ and the
# commit the release was built from is pushed:
#
#   ./publish-release.sh                 # the newest version in releases/
#   ./publish-release.sh 1.0.14          # a given version
#   ./publish-release.sh --draft         # a draft, to check on GitHub first
#   ./publish-release.sh --dry-run       # check everything, publish nothing
#
# Options:
#   --notes FILE   the release notes (Markdown). Without it,
#                  release-notes/manot-<version>-notes.md is used if it
#                  exists (commit it before publishing: the check for
#                  uncommitted files counts it), then
#                  releases/manot-<version>-notes.md; otherwise the
#                  Release gets a one-line note you can edit on GitHub
#                  afterwards.
#   --title TEXT   the Release's title (default: "manot <version>").
#   --draft        make it a draft: nothing is public until you press
#                  "Publish release" on GitHub. A draft creates its tag only
#                  when it is published.
#   --dry-run      do every check and show what would be published, but
#                  create nothing.
#   --allow-dirty  publish even with uncommitted or untracked files (it
#                  still lists them). Only for when you are sure the release
#                  files were built from the commit alone.
#
# What is published: the files listed in
# releases/manot-<version>.0-SHA256SUMS.txt (written by bundleme.sh: the
# AppImage, the win64 and win32 zips and setup .exe installers, and the
# .msix), and the SHA256SUMS file itself. The .msix is unsigned (the
# Microsoft Store signs it), as the release notes say. GitHub adds the
# source code archives of the tagged commit by itself.
#
# Versions: the tag is v<major.minor.revision>, as in uMain's MANOT_VERSION;
# the files' names add the build number, always 0 (the Store wants that).
# 1.0.14 and 1.0.14.0 both name the same release.
#
# It stops, without publishing anything, if:
#   * a listed file is missing, or doesn't match its checksum;
#   * MANOT_VERSION in uMain.pas or the version in manot.lpi, in the
#     commit being tagged, isn't the version being published;
#   * the tag or the Release already exists (a published version's tag is
#     never moved: it must match the files people downloaded);
#   * there is no GitHub remote called origin, or the commit checked out
#     isn't on it yet (push it first);
#   * there are uncommitted changes or untracked files (files .gitignore or
#     .git/info/exclude leave out don't count): the release files may then
#     have been built from sources that aren't in the commit being tagged,
#     so its tag and source download wouldn't match them. Commit them, or
#     delete them, then rerun bundleme.sh. --allow-dirty overrides this.
# It warns if a release file is older than the commit (so it can't have
# been built from it). It always lists what it is about to publish and
# waits for you to type the tag (v<version>): anything else, a "y"
# included, cancels.
#
# Needs gh (GitHub's command-line tool), logged in: gh auth login.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RELEASES="$ROOT/releases"

VERSION=""
NOTES=""
TITLE=""
DRAFT=0
DRY_RUN=0
ALLOW_DIRTY=0

die() { echo "publish-release: $*" >&2; exit 1; }
warn() { echo "publish-release: warning: $*" >&2; }

while [ $# -gt 0 ]; do
  case "$1" in
    --notes) [ $# -ge 2 ] || die "--notes needs a file"; NOTES="$2"; shift 2 ;;
    --title) [ $# -ge 2 ] || die "--title needs a text"; TITLE="$2"; shift 2 ;;
    --draft) DRAFT=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --allow-dirty) ALLOW_DIRTY=1; shift ;;
    -h|--help) sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "unknown option $1 (see --help)" ;;
    *) [ -z "$VERSION" ] || die "only one version, please"; VERSION="$1"; shift ;;
  esac
done

# A notes file given relative to where the script was started from.
if [ -n "$NOTES" ] && [[ "$NOTES" != /* ]]; then NOTES="$PWD/$NOTES"; fi

command -v gh >/dev/null || die "gh is not installed (https://cli.github.com/)"
[ -d "$RELEASES" ] || die "no release folder: $RELEASES - run bundleme.sh first"
cd "$ROOT"

# --- Which version -----------------------------------------------------------
if [ -z "$VERSION" ]; then
  VERSION="$(ls "$RELEASES" | sed -n 's/^manot-\(.*\)-SHA256SUMS\.txt$/\1/p' |
    sort -V | tail -1)"
  [ -n "$VERSION" ] || die "no manot-<version>-SHA256SUMS.txt in $RELEASES - run bundleme.sh first"
fi
[[ "$VERSION" =~ ^([0-9]+\.[0-9]+\.[0-9]+)(\.0)?$ ]] ||
  die "not a version number like 1.0.14: $VERSION"
VERSION="${BASH_REMATCH[1]}"
TAG="v$VERSION"
[ -n "$TITLE" ] || TITLE="manot $VERSION"
SUMS="manot-$VERSION.0-SHA256SUMS.txt"
[ -f "$RELEASES/$SUMS" ] || die "no $SUMS in $RELEASES - run bundleme.sh first"

# --- Which files -------------------------------------------------------------
ASSETS=()
while read -r _ name; do
  [ -n "${name:-}" ] || continue
  name="${name#\*}" # sha256sum's binary-mode marker
  case "$name" in
    */*) die "$SUMS names a file outside releases/: $name" ;;
  esac
  [ -f "$RELEASES/$name" ] || die "listed in $SUMS but missing: $name"
  ASSETS+=("$name")
done < "$RELEASES/$SUMS"
[ ${#ASSETS[@]} -gt 0 ] || die "$SUMS lists no files to publish"
ASSETS+=("$SUMS")

echo "Checking checksums..."
(cd "$RELEASES" && sha256sum --quiet -c "$SUMS") ||
  die "a file doesn't match $SUMS - rebuild with bundleme.sh"

# --- Release notes -----------------------------------------------------------
for f in "$ROOT/release-notes/manot-$VERSION-notes.md" "$RELEASES/manot-$VERSION-notes.md"; do
  if [ -z "$NOTES" ] && [ -f "$f" ]; then NOTES="$f"; fi
done
if [ -n "$NOTES" ]; then
  [ -f "$NOTES" ] || die "no such notes file: $NOTES"
  NOTES_ARGS=(--notes-file "$NOTES")
else
  NOTES_ARGS=(--notes "manot $VERSION.")
fi

# --- Which repository and commit ---------------------------------------------
ORIGIN_URL="$(git remote get-url origin 2>/dev/null)" ||
  die "this repository has no remote called origin - add the GitHub repository first (git remote add origin ...)"
REPO="$(echo "$ORIGIN_URL" |
  sed -E 's#^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)##; s#\.git$##; s#/$##')"
[[ "$REPO" =~ ^[^/]+/[^/]+$ ]] || die "origin isn't a GitHub repository: $ORIGIN_URL"
COMMIT="$(git rev-parse HEAD)"

# The version the commit itself carries: the tag must name what's in it.
COMMIT_VERSION="$(git show "$COMMIT:uMain.pas" 2>/dev/null |
  sed -n "s/^ *MANOT_VERSION *= *'\([^']*\)'.*/\1/p" | head -1)"
[ -n "$COMMIT_VERSION" ] || die "couldn't read MANOT_VERSION from uMain.pas in commit ${COMMIT:0:7}"
[ "$COMMIT_VERSION" = "$VERSION" ] ||
  die "commit ${COMMIT:0:7} is version $COMMIT_VERSION (MANOT_VERSION), not $VERSION"
# manot.lpi leaves a number out when it is 0.
LPI="$(git show "$COMMIT:manot.lpi")" || die "no manot.lpi in commit ${COMMIT:0:7}"
lpi_number() {
  local n
  n="$(echo "$LPI" | sed -n "s/.*<$1 Value=\"\([0-9]*\)\".*/\1/p" | head -1)"
  echo "${n:-0}"
}
LPI_VERSION="$(lpi_number MajorVersionNr).$(lpi_number MinorVersionNr).$(lpi_number RevisionNr).$(lpi_number BuildNr)"
[ "$LPI_VERSION" = "$VERSION.0" ] ||
  die "commit ${COMMIT:0:7} is version $LPI_VERSION in manot.lpi, not $VERSION.0"

echo "Checking GitHub..."
git fetch --quiet origin || die "couldn't reach origin ($ORIGIN_URL)"
if [ -z "$(git branch -r --contains "$COMMIT" | grep '^ *origin/' || true)" ]; then
  die "commit ${COMMIT:0:7} isn't on GitHub yet - push it first"
fi
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null ||
   [ -n "$(git ls-remote --tags origin "refs/tags/$TAG")" ]; then
  die "tag $TAG already exists - a published version is never re-tagged"
fi
if gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
  die "a Release $TAG already exists on $REPO"
fi

# Untracked files count too: a new unit the build used but that was never
# added leaves a tag whose source doesn't build.
DIRTY="$(git status --porcelain --untracked-files=all)"
if [ -n "$DIRTY" ] && [ $ALLOW_DIRTY -eq 0 ]; then
  echo "publish-release: there are uncommitted or untracked files, so the release" >&2
  echo "files may not have been built from commit ${COMMIT:0:7}:" >&2
  echo "$DIRTY" | sed 's/^/    /' | head -20 >&2
  [ "$(echo "$DIRTY" | wc -l)" -le 20 ] || echo "    ..." >&2
  die "commit or delete them (or list them in .git/info/exclude), rerun bundleme.sh, and try again; --allow-dirty overrides"
fi

# Release files older than the commit can't have been built from it.
COMMIT_TIME="$(git log -1 --format=%ct "$COMMIT")"
STALE=()
for f in "${ASSETS[@]}"; do
  [ "$(date -r "$RELEASES/$f" +%s)" -ge "$COMMIT_TIME" ] || STALE+=("$f")
done

# --- Confirm -----------------------------------------------------------------
echo
echo "Repository: $REPO"
echo "Tag:        $TAG, on commit ${COMMIT:0:7} ($(git log -1 --format=%s "$COMMIT"))"
echo "Title:      $TITLE"
echo "Notes:      ${NOTES:-(one line - edit on GitHub afterwards)}"
[ $DRAFT -eq 1 ] && echo "Draft:      yes - publish it on GitHub when it looks right"
echo "Files:"
for f in "${ASSETS[@]}"; do
  printf '  %-45s %8s\n' "$f" "$(du -h "$RELEASES/$f" | cut -f1)"
done
if [ -n "$DIRTY" ]; then
  echo
  warn "--allow-dirty: there are uncommitted or untracked files; files built from them won't match commit ${COMMIT:0:7}:"
  echo "$DIRTY" | sed 's/^/    /' | head -20
fi
if [ ${#STALE[@]} -gt 0 ]; then
  echo
  warn "older than commit ${COMMIT:0:7}, so not built from it - rerun bundleme.sh:"
  printf '    %s\n' "${STALE[@]}"
fi
echo

if [ $DRY_RUN -eq 1 ]; then
  echo "Dry run: nothing published."
  exit 0
fi

# Typing the tag, not just "y": a reflex can't publish, and it makes you
# read the version (the newest in releases/ unless you named one).
read -r -p "Type $TAG to publish these ${#ASSETS[@]} files on $REPO (anything else cancels): " answer
[ "$answer" = "$TAG" ] || { echo "Nothing published."; exit 1; }

# --- Publish -----------------------------------------------------------------
DRAFT_ARGS=()
[ $DRAFT -eq 1 ] && DRAFT_ARGS=(--draft)
PATHS=()
for f in "${ASSETS[@]}"; do PATHS+=("$RELEASES/$f"); done

# --target takes the full commit id. gh creates the tag on GitHub; it is
# fetched afterwards so the local repository has it too.
gh release create "$TAG" "${PATHS[@]}" -R "$REPO" --target "$COMMIT" \
  --title "$TITLE" "${NOTES_ARGS[@]}" ${DRAFT_ARGS[@]+"${DRAFT_ARGS[@]}"}
[ $DRAFT -eq 1 ] || git fetch --quiet origin "refs/tags/$TAG:refs/tags/$TAG" || true

echo
echo "Done: https://github.com/$REPO/releases/tag/$TAG"
[ $DRAFT -eq 1 ] && echo "(A draft: open https://github.com/$REPO/releases to review and publish it.)"
exit 0
