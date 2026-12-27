#!/bin/bash
#
# bundleme.sh -- builds and packages a manot release (after filey's bundleme.sh).
#
# In order:
#   1. Sorts the source: pasmembersort --sync-impl --in-place on src/*.pas
#      (class members alphabetized, method bodies gathered per class; it
#      only writes a file after checking that it holds exactly the same
#      code, merely rearranged), and formats them and manot.lpr with the
#      Jedi Code Formatter (jcf), see JCF_SETTINGS below. manot is not in git, so first every
#      *.pas, *.lpr and *.lfm is saved to ../backups/manot-src-<time>.tar.gz
#      (the 20 newest are kept). --no-sort skips this step.
#   2. Builds with lazbuild, two passes each for whole-program optimisation
#      (manot.lpi's "Linux WPO Pass1/2", "Win64 WPO Pass1/2" and, unless
#      --no-win32, "Win32 WPO Pass1/2"), each with --build-all. Pass 1
#      writes lib/<cpu>-<os>-wpo/manot.wpo, pass 2 compiles with it; the
#      programs are defined WPO, so their About box says "[WPO build]".
#      lazbuild's output goes to src/lib/lazbuild-<mode>.log; on a failure
#      its last lines are shown. --no-build packages what is already in
#      src/bin instead, with a warning for any program older than a source.
#   3. Packages, into src/releases (git-ignored, as in filey and pasmembersort):
#      * manot-<version>-x86_64.AppImage, made with linuxdeploy from a
#        fresh src/AppDir (git-ignored): usr/bin/manot, usr/share/manot/{fonts,assets}
#        (uPrint.ResourceDir looks there), manot.desktop and images/manot.png,
#        with Qt 6 and libQt6Pas bundled (the Linux build uses the qt6
#        widgetset; see "Qt 6" below);
#      * manot-<version>-win64.zip and (unless --no-win32) -win32.zip:
#        a manot folder with manot.exe, fonts/, assets/ and license.txt,
#        ready to unzip and run;
#      * manot-<version>-setup-win64.exe and (unless --no-win32)
#        -setup-win32.exe (neither with --no-installer): the Windows
#        installers, with the same files as the zips, built from
#        windows/manot-setup.iss by Inno Setup's command-line compiler
#        (ISCC.exe) running under Wine;
#      * manot-<store version>-x64.msix for the Microsoft Store (unless
#        --no-msix): the win64 manot.exe with fonts/ and assets/, unsigned
#        (the Store signs it on ingestion);
#      * manot-<version>-SHA256SUMS.txt, checked with sha256sum -c.
#   4. Puts the new file names into the download table of src/README.md.
#      A package left out (--no-win32, ...) keeps its old name there.
#
# The version is manot.lpi's (Project Options > Version Info), as
# major.minor.revision.build; each manot.exe's version resource is checked
# against it, and uMain's MANOT_VERSION (shown in About) should start with
# the same major.minor (a warning says when it does not).
#
# Tools: pasmembersort (on the PATH, ~/.local/bin), lazbuild (FPCUP_DIR, by
# default ~/fpcupdeluxe/fpcupdeluxe, else LAZBUILD, else the PATH), its
# cross-compilers for win64 and win32, libQt6Pas (QT6PAS_DIR, by default
# ~/.local/lib) and qmake6, linuxdeploy-x86_64.AppImage and
# linuxdeploy-plugin-qt-x86_64.AppImage on the PATH, unsquashfs, zip, unzip, ImageMagick (convert, identify) and makemsix
# (Microsoft's MSIX SDK, built with --pack; or set MAKEMSIX). For the
# installers, wine (or set WINE) and Inno Setup, installed in WINEPREFIX
# (default ~/.wine) as "drive_c/Program Files/Inno Setup <n>/" or in
# "Program Files (x86)"; or set ISCC to ISCC.exe itself, as a Linux path.
#
# linuxdeploy and its Qt plugin are themselves AppImages, which this script
# never runs: each is unpacked with unsquashfs into ~/.cache/manot-bundle (again only when the
# .AppImage changes) and the copy run, which avoids FUSE and
# AppImageLauncher trouble (see filey's bundleme.sh for the details).
#
# MSIX identity: read from "Windows Store Information.txt" (here in src,
# as Partner Center > Product identity shows it), else the defaults below;
# each can be overridden with MSIX_NAME, MSIX_PUBLISHER, MSIX_PUBLISHER_NAME.
# MSIX_DISPLAY_NAME must be the app name reserved in Partner Center, exactly
# ("manot (Mishloach Manot Manager)"). The
# Store wants the version's fourth number 0: the package is
# major.minor.revision.0, so raise the revision for each upload.
# MSIX_ICON is the picture the Store logos are made from (default
# images/manot-1024.png, else images/manot.png; both are made from
# images/manot-icon.svg).
#
# Usage: bash src/bundleme.sh [--no-sort] [--no-build] [--no-win32]
#                             [--no-installer] [--no-msix]
#        bash src/bundleme.sh --format-only [--dry-run]   (build nothing)
# It stops before changing anything if the version is already tagged, here
# or on GitHub (--rebuild-published builds it anyway).

set -euo pipefail
SRC="$(cd -- "$(dirname -- "$0")" && pwd)"
TOP="$(cd -- "$SRC/.." && pwd)"
OUT="$SRC/releases"
# The Jedi Code Formatter settings the sources are formatted with after
# sorting: one file for all the projects, kept in filey's repository.
# JCF_SETTINGS names another.
JCF_SETTINGS="${JCF_SETTINGS:-$SRC/../../filey/main/src/jcfsettings.jcf}"

die() { printf '%s\n' "$@" >&2; exit 1; }
note() { printf 'NOTE: %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }

# Puts the names of the release files $2... into README $1, each in place
# of the same file's name from an earlier version (NAME-1.2.3.0-win64.zip).
# Only file names are touched, so version numbers in ordinary
# text, such as "before 1.0.10", stay as they are. Prints the changed
# lines.
update_readme() {
    local readme="$1" new f suffix ver='[0-9]+(\.[0-9]+)+'
    local -a edits=()
    shift
    [[ -f "$readme" ]] || { warn "$readme not found -- no version numbers updated."; return 0; }
    for f in "$@"; do
        suffix="$(sed -E "s/^manot-$ver(\+$ver)?//" <<< "$f")"
        edits+=(-e "s/manot-$ver(\+$ver)?${suffix//./\\.}/$f/g")
    done
    grep -qE "manot-$ver" -- "$readme" \
        || warn "$readme names no release files -- nothing to update there."
    new="$(mktemp)"
    sed -E "${edits[@]}" -- "$readme" > "$new" || { rm -f -- "$new"; die "Could not update $readme."; }
    if cmp -s -- "$readme" "$new"; then
        echo "$readme already names these files."
    else
        diff -- "$readme" "$new" | grep '^>' | cut -c1-110 || true
        # Copied over, not moved: that keeps the file's permissions.
        cat -- "$new" > "$readme"
    fi
    rm -f -- "$new"
}

# Warns about each release file README $1 names that is not in folder $2.
check_readme() {
    local f
    [[ -f "$1" ]] || return 0
    while IFS= read -r f; do
        [[ -f "$2/$f" ]] || warn "$1 names $f, which is not in $2."
    done < <(grep -oE 'manot-[0-9]+(\.[0-9]+)+[-+A-Za-z0-9_.]*[A-Za-z0-9]' -- "$1" | sort -u)
}

SORT=1
BUILD=1
NO_WIN32=0
NO_INSTALLER=0
NO_MSIX=0
FORMAT_ONLY=0
REBUILD=0
CHECK_VERSION=0
DRY=0
for ARG in "$@"; do
    case "$ARG" in
        --no-sort) SORT=0 ;;
        --no-build) BUILD=0 ;;
        --no-win32) NO_WIN32=1 ;;
        --no-installer) NO_INSTALLER=1 ;;
        --no-msix) NO_MSIX=1 ;;
        --format-only) FORMAT_ONLY=1 ;;
        --rebuild-published) REBUILD=1 ;;
        --check-version) CHECK_VERSION=1 ;;
        --dry-run) DRY=1 ;;
        -h|--help)
            echo "Usage: bash $0 [--no-sort] [--no-build] [--no-win32] [--no-installer] [--no-msix]"
            echo "       bash $0 --format-only [--dry-run]"
            echo "  --no-sort   don't sort and format the source with pasmembersort first"
            echo "  --no-build  package the programs already in src/bin, don't build them"
            echo "  --no-win32  no 32-bit Windows build, zip or installer"
            echo "  --no-installer  no Windows installers (Inno Setup under Wine)"
            echo "  --no-msix   no Microsoft Store MSIX package"
            echo "  --format-only only sort and format the sources, in place; build nothing"
            echo "  --dry-run   with --format-only: show what would change, change nothing"
            echo "  --rebuild-published build even if this version is already tagged"
            echo "  --check-version print the version and whether it is tagged, and stop"
            exit 0 ;;
        *) die "Unknown option: $ARG (try --help)" ;;
    esac
done
if (( DRY && ! FORMAT_ONLY )); then die "--dry-run only goes with --format-only."; fi

# ---- Helpers (from filey's bundleme.sh) -------------------------------------

# The FileVersion in a Windows program's VS_FIXEDFILEINFO block, as
# major.minor.release.build.
pe_version() {
    local off
    off=$(LC_ALL=C grep -obUaP '\xBD\x04\xEF\xFE\x00\x00\x01\x00' "$1" 2>/dev/null \
          | head -n1 | cut -d: -f1)
    [[ -n "$off" ]] || return 1
    od -An -tu2 -j $((off + 8)) -N 8 "$1" | awk '{print $2"."$1"."$4"."$3}'
}

# A Windows program's PE machine type: 8664 (x86-64) or 014c (i386).
pe_machine() {
    local pe
    pe=$(od -An -tu4 -j 60 -N 4 "$1" 2>/dev/null | tr -d ' ')
    [[ -n "$pe" ]] || return 1
    [[ "$(od -An -c -j "$pe" -N 2 "$1" | tr -d ' ')" == 'PE' ]] || return 1
    od -An -tx2 -j $((pe + 4)) -N 2 "$1" | tr -d ' '
}

# The width and height of PNG $1 ("WxH").
png_size() {
    local sig w h
    sig="$(od -An -tx1 -N 8 -- "$1" | tr -d ' \n')"
    [[ "$sig" == '89504e470d0a1a0a' ]] || return 1
    w=$(od -An -tu1 -j 16 -N 4 -- "$1" | awk '{print $1*16777216 + $2*65536 + $3*256 + $4}')
    h=$(od -An -tu1 -j 20 -N 4 -- "$1" | awk '{print $1*16777216 + $2*65536 + $3*256 + $4}')
    printf '%sx%s\n' "$w" "$h"
}

# Where the squashfs payload of a type-2 AppImage starts.
appimage_offset() {
    local shoff shentsize shnum off
    [[ "$(od -An -c -j 0 -N 4 "$1" | tr -d ' ')" == '177ELF' ]] || return 1
    shoff=$(od -An -tu8 -j 40 -N 8 "$1" | tr -d ' ')
    shentsize=$(od -An -tu2 -j 58 -N 2 "$1" | tr -d ' ')
    shnum=$(od -An -tu2 -j 60 -N 2 "$1" | tr -d ' ')
    off=$((shoff + shentsize * shnum))
    [[ "$(od -An -c -j "$off" -N 4 "$1" | tr -d ' ')" == 'hsqs' ]] || return 1
    printf '%s\n' "$off"
}

# Unpacks AppImage $1 into the new folder $2 without running it.
unpack_appimage() {
    local off img
    off="$(appimage_offset "$1")" || { echo "$1 is not a type-2 AppImage." >&2; return 1; }
    img="$(mktemp -- "$CACHE/payload.XXXXXX")"
    tail -c +"$((off + 1))" -- "$1" > "$img" || { rm -f -- "$img"; return 1; }
    if ! unsquashfs -n -d "$2" "$img" >/dev/null; then rm -f -- "$img"; return 1; fi
    rm -f -- "$img"
}

# Linux path $1 (which must exist) as Wine sees it on its Z: drive.
winpath() {
    local p
    p="$(readlink -f -- "$1")" || return 1
    printf 'Z:%s\n' "${p//\//\\}"
}

# ISCC.exe in $WINEPREFIX: $ISCC if set, else the newest "Inno Setup <n>".
find_iscc() {
    local d f found=""
    if [[ -n "${ISCC:-}" ]]; then
        [[ -f "$ISCC" ]] || return 1
        printf '%s\n' "$ISCC"; return 0
    fi
    for d in "$WINEPREFIX/drive_c/Program Files (x86)" \
             "$WINEPREFIX/drive_c/Program Files"; do
        for f in "$d"/Inno\ Setup\ */ISCC.exe; do
            if [[ -f "$f" ]]; then found="$f"; fi
        done
        if [[ -n "$found" ]]; then printf '%s\n' "$found"; return 0; fi
    done
    return 1
}

xml_escape() {
    local s="$1"
    s="${s//&/&amp;}"; s="${s//</&lt;}"; s="${s//>/&gt;}"
    s="${s//\"/&quot;}"; s="${s//\'/&apos;}"
    printf '%s\n' "$s"
}

# The value of <$1 Value="..."/> in manot.lpi's VersionInfo, or 0.
lpi_number() {
    local v
    v="$(sed -n '/<VersionInfo>/,/<\/VersionInfo>/p' "$SRC/manot.lpi" \
         | grep -o "<$1 Value=\"[0-9]*\"" | grep -o '[0-9]*' | head -n1 || true)"
    printf '%s\n' "${v:-0}"
}

# The line after the line "$1" in the Partner Center identity file.
identity_value() {
    [[ -f "$IDENTITY" ]] || return 0
    tr -d '\r' < "$IDENTITY" | awk -v k="$1" 'f {sub(/[ \t]+$/, ""); print; exit} $0 ~ "^"k"[ \t]*$" {f=1}'
}

# Warns when program $1 is older than any source.
check_fresh() {
    local newer
    newer="$(find "$SRC" -maxdepth 1 -type f \
             \( -name '*.pas' -o -name '*.lfm' -o -name '*.lpr' -o -name '*.lpi' \) \
             -newer "$1" -print -quit 2>/dev/null || true)"
    [[ -z "$newer" ]] || warn "$1 is older than $newer -- rebuild it, or drop --no-build."
}

LB=()
find_lazbuild() {
    local fpcup="${FPCUP_DIR:-$HOME/fpcupdeluxe/fpcupdeluxe}"
    if [[ -n "${LAZBUILD:-}" ]]; then
        read -r -a LB <<< "$LAZBUILD"
    elif [[ -x "$fpcup/lazarus/lazbuild" ]]; then
        # Long options only: a short one breaks lazbuild's argument parsing.
        LB=("$fpcup/lazarus/lazbuild" "--lazarusdir=$fpcup/lazarus" "--pcp=$fpcup/config_lazarus")
    elif command -v lazbuild >/dev/null 2>&1; then
        LB=(lazbuild)
    else
        die "lazbuild not found (set FPCUP_DIR or LAZBUILD, or use --no-build)."
    fi
}

lazbuild_mode() {
    local log="$SRC/lib/lazbuild-${1// /_}.log"
    echo "== lazbuild $1"
    mkdir -p -- "$SRC/lib"
    "${LB[@]}" "--bm=$1" --build-all "$SRC/manot.lpi" > "$log" 2>&1 \
        || { tail -30 "$log" >&2; die "lazbuild \"$1\" failed (see $log)."; }
}

SKIP_HINT=", or use --no-sort"

# ---- Formatting and published versions ------------------------------------------
# The functions from here to "end of the shared part" are the same in the
# bundleme.sh of filey, manot, myfi, OpenWP and pasmembersort.

# Finds pasmembersort (as SORTER) and checks that it can format: without
# jcf or its settings it would only sort, so that stops the script.
need_formatter() {
    SORTER="${PASMEMBERSORT:-$(command -v pasmembersort || true)}"
    if [[ -z "$SORTER" && -x "$HOME/.local/bin/pasmembersort" ]]; then
        SORTER="$HOME/.local/bin/pasmembersort"
    fi
    [[ -n "$SORTER" && -x "$SORTER" ]] \
        || die "pasmembersort not found (put it in ~/.local/bin, or set PASMEMBERSORT)$SKIP_HINT."
    SORTER="$(readlink -f -- "$SORTER")"
    command -v jcf >/dev/null 2>&1 \
        || die "The Jedi Code Formatter (jcf) is not on the PATH, so the sources can't be formatted$SKIP_HINT."
    [[ -f "$JCF_SETTINGS" ]] \
        || die "No JCF settings file $JCF_SETTINGS (set JCF_SETTINGS)$SKIP_HINT."
    JCF_SETTINGS="$(readlink -f -- "$JCF_SETTINGS")"
}

# Reads tags or versions, one a line, and drops a leading v and trailing
# .0 parts, so that v1.0.13 and 1.0.13.0 compare as the same version.
plain_version() { sed -E 's/^v//; s/(\.0+)+$//'; }

# Prints whether version $2 is tagged in git repository $1 or on one of its
# remotes: "tagged", "untagged", or "unknown" if a remote didn't answer.
tag_status() {
    local want remote out answer=untagged
    want="$(plain_version <<< "$2")"
    out="$(git -C "$1" tag 2>/dev/null)" || answer=unknown
    if plain_version <<< "$out" | grep -xF -- "$want" >/dev/null; then echo tagged; return 0; fi
    for remote in $(git -C "$1" remote 2>/dev/null || true); do
        if out="$(GIT_TERMINAL_PROMPT=0 timeout 15 git -C "$1" ls-remote --tags --refs "$remote" 2>/dev/null)"; then
            if sed 's#.*refs/tags/##' <<< "$out" | plain_version | grep -xF -- "$want" >/dev/null; then
                echo tagged; return 0
            fi
        else
            answer=unknown
        fi
    done
    echo "$answer"
}

# Stops if version $2 is tagged in repository $1: its files are published,
# and new ones under the same names would not match them.
refuse_published() {
    if (( REBUILD )); then return 0; fi
    case "$(tag_status "$1" "$2")" in
        tagged) die "Version $2 is already tagged, so its files are published. Nothing was built." \
            "Raise the version first, or add --rebuild-published to overwrite the local files." ;;
        unknown) echo "WARNING: could not check every remote for a tag of version $2." >&2 ;;
    esac
}

# ---- end of the shared part ----

# ---- Version -----------------------------------------------------------------

VERSION="$(lpi_number MajorVersionNr).$(lpi_number MinorVersionNr).$(lpi_number RevisionNr).$(lpi_number BuildNr)"
MANOT_VERSION="$(grep -o "MANOT_VERSION = '[^']*'" "$SRC/uMain.pas" | sed "s/.*= '//; s/'$//" || true)"
IFS=. read -r V_MAJ V_MIN _ _ <<< "$VERSION"
if [[ "$MANOT_VERSION" != "$V_MAJ.$V_MIN"* ]]; then
    warn "manot.lpi's version is $VERSION, but uMain's MANOT_VERSION (the About box) is" \
         "\"$MANOT_VERSION\" -- make them agree."
fi
if (( CHECK_VERSION )); then echo "$VERSION $(tag_status "$SRC" "$VERSION")"; exit 0; fi
echo "===== manot $VERSION ====="
echo

# ---- 1. Sort the source --------------------------------------------------------

# Sorts and formats the sources in place, after saving them; with
# --dry-run, only reports.
format_sources() {
    local mode=--in-place
    need_formatter
    if (( DRY )); then
        mode=--dry-run
        echo "===== Sorting and formatting with pasmembersort ====="
    else
        BACKUPS="$TOP/backups"
        mkdir -p -- "$BACKUPS"
        STAMP="$(date +%Y-%m-%d_%H%M%S)"
        BACKUP="$BACKUPS/manot-src-$STAMP.tar.gz"
        ( cd -- "$SRC" && tar czf "$BACKUP" -- *.pas *.lpr *.lfm ) \
            || die "Could not save the sources to $BACKUP -- nothing sorted."
        # The 20 newest backups are kept.
        ls -1t -- "$BACKUPS"/manot-src-*.tar.gz 2>/dev/null | tail -n +21 | while read -r F; do rm -f -- "$F"; done
        echo "===== Sorting and formatting with pasmembersort (sources saved in $BACKUP) ====="
    fi
    ( cd -- "$SRC" && "$SORTER" --sync-impl "$mode" "--jcf-settings=$JCF_SETTINGS" *.pas *.lpr ) \
        || die "pasmembersort failed (see its messages above)${BACKUP:+; the sources are in $BACKUP}."
    echo
}

if (( FORMAT_ONLY )); then format_sources; exit 0; fi
refuse_published "$SRC" "$VERSION"
if (( SORT )); then format_sources; fi

# ---- 2. Build ------------------------------------------------------------------

LINEXE="$SRC/bin/x86_64-linux/manot"
WINEXE="$SRC/bin/x86_64-win64/manot.exe"
WINEXE32="$SRC/bin/i386-win32/manot.exe"

if (( BUILD )); then
    echo "===== Building (whole-program optimisation, two passes each) ====="
    find_lazbuild
    lazbuild_mode "Linux WPO Pass1"
    lazbuild_mode "Linux WPO Pass2"
    lazbuild_mode "Win64 WPO Pass1"
    lazbuild_mode "Win64 WPO Pass2"
    if (( ! NO_WIN32 )); then
        lazbuild_mode "Win32 WPO Pass1"
        lazbuild_mode "Win32 WPO Pass2"
    fi
    echo
else
    for F in "$LINEXE" "$WINEXE"; do
        if [[ -f "$F" ]]; then check_fresh "$F"; fi
    done
    if (( ! NO_WIN32 )) && [[ -f "$WINEXE32" ]]; then check_fresh "$WINEXE32"; fi
fi

[[ -x "$LINEXE" ]] || die "There is no Linux build at $LINEXE."
readelf -d -- "$LINEXE" 2>/dev/null | grep -q 'libQt6Pas' \
    || die "$LINEXE is not a Qt 6 build (the AppImage needs one): build \"Linux WPO Pass1/2\"."
for D in fonts assets; do
    [[ -d "$SRC/$D" ]] || die "src/$D is missing; manot needs it beside the program."
done

# Each manot.exe: the right CPU, and the version manot.lpi says.
check_exe() {
    local exe="$1" machine="$2" what="$3" m v
    m="$(pe_machine "$exe" || true)"
    [[ "$m" == "$machine" ]] || die "$exe is not a $what program (PE machine \"$m\")."
    v="$(pe_version "$exe" || true)"
    [[ "$v" == "$VERSION" ]] || warn "$exe is version $v, manot.lpi says $VERSION -- rebuild it."
}
HAVE_WIN64=0
HAVE_WIN32=0
if [[ -f "$WINEXE" ]]; then check_exe "$WINEXE" 8664 "64-bit Windows"; HAVE_WIN64=1
else note "no $WINEXE -- no win64 zip, installer or MSIX."; fi
if (( ! NO_WIN32 )); then
    if [[ -f "$WINEXE32" ]]; then check_exe "$WINEXE32" 014c "32-bit Windows"; HAVE_WIN32=1
    else note "no $WINEXE32 -- no win32 zip or installer."; fi
fi

mkdir -p -- "$OUT"
OUTPUTS=()

# ---- 3a. AppImage --------------------------------------------------------------

command -v unsquashfs >/dev/null 2>&1 \
    || die "unsquashfs is not installed (sudo apt install squashfs-tools)."
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/manot-bundle"

# Unpacks tool AppImage $1 (found on the PATH) into $CACHE/$2, again only
# when the .AppImage changes; dies with $3 (where to get it) if missing.
unpack_tool() {
    local ai dir stamp tmp
    ai="$(command -v "$1" || true)"
    [[ -n "$ai" ]] || die "$1 is not on the PATH ($3; chmod +x it)."
    ai="$(readlink -f -- "$ai")"
    dir="$CACHE/$2"
    stamp="$dir/.extracted-from"
    if [[ ! -x "$dir/AppRun" || ! -f "$stamp" || "$(cat -- "$stamp")" != "$ai" || "$ai" -nt "$stamp" ]]; then
        echo "===== Unpacking $ai (one time) ====="
        mkdir -p -- "$CACHE"
        rm -rf -- "$dir"
        tmp="$(mktemp -d -- "$CACHE/extract.XXXXXX")"
        unpack_appimage "$ai" "$tmp/root" || { rm -rf -- "$tmp"; die "Could not unpack $ai."; }
        mv -- "$tmp/root" "$dir"
        rmdir -- "$tmp"
        printf '%s' "$ai" > "$stamp"
    fi
}
unpack_tool linuxdeploy-x86_64.AppImage linuxdeploy \
    "https://github.com/linuxdeploy/linuxdeploy/releases"
unpack_tool linuxdeploy-plugin-qt-x86_64.AppImage linuxdeploy-plugin-qt \
    "https://github.com/linuxdeploy/linuxdeploy-plugin-qt/releases"
LD_DIR="$CACHE/linuxdeploy"
# linuxdeploy finds its Qt plugin as "linuxdeploy-plugin-qt" on the PATH.
mkdir -p -- "$CACHE/bin"
ln -sfn -- "$CACHE/linuxdeploy-plugin-qt/AppRun" "$CACHE/bin/linuxdeploy-plugin-qt"

# The Qt 6 build needs libQt6Pas, Lazarus's bridge to Qt, made from
# lazarus/lcl/interfaces/qt6/cbindings (qmake6 && make) and kept in
# QT6PAS_DIR (default ~/.local/lib); it goes into the AppImage with Qt.
QT6PAS_DIR="${QT6PAS_DIR:-$HOME/.local/lib}"
[[ -f "$QT6PAS_DIR/libQt6Pas.so.6" ]] || die "No libQt6Pas.so.6 in $QT6PAS_DIR: build it from" \
    "lazarus/lcl/interfaces/qt6/cbindings (qmake6 Qt6Pas.pro && make), copy libQt6Pas.so* there."
QMAKE="${QMAKE:-$(command -v qmake6 || true)}"
[[ -n "$QMAKE" ]] || die "qmake6 not found (sudo apt install qt6-base-dev-tools, or set QMAKE)."
export APPIMAGE_EXTRACT_AND_RUN=1

DESKTOP_SRC="$SRC/manot.desktop"
ICON_SRC="$SRC/images/manot.png"
[[ -f "$DESKTOP_SRC" ]] || die "$DESKTOP_SRC is missing (the AppImage's desktop entry)."
[[ -f "$ICON_SRC" ]] || die "$ICON_SRC is missing (the AppImage's icon)."
ICON_SIZE="$(png_size "$ICON_SRC")" || die "$ICON_SRC is not a PNG file."
case "$ICON_SIZE" in
    16x16|32x32|48x48|64x64|128x128|256x256|512x512) ;;
    *) die "$ICON_SRC is $ICON_SIZE; linuxdeploy needs a square 16-512 pixel icon (256x256 is best)." ;;
esac

APPDIR="$SRC/AppDir"
APPIMAGE="manot-$VERSION-x86_64.AppImage"
echo "===== Packaging $LINEXE as $APPIMAGE ====="
# Made afresh every time, so nothing stale is ever bundled.
rm -rf -- "$APPDIR"
mkdir -p -- "$APPDIR/usr/bin" "$APPDIR/usr/share/manot" "$APPDIR/usr/share/applications" \
    "$APPDIR/usr/share/icons/hicolor/$ICON_SIZE/apps" "$APPDIR/usr/share/doc/manot"
cp -- "$LINEXE" "$APPDIR/usr/bin/manot"
cp -r -- "$SRC/fonts" "$SRC/assets" "$APPDIR/usr/share/manot/"
if [[ -f "$SRC/license.txt" ]]; then cp -- "$SRC/license.txt" "$APPDIR/usr/share/doc/manot/"; fi
DESKTOP_DEST="$APPDIR/usr/share/applications/manot.desktop"
grep -v '^X-AppImage-Version=' -- "$DESKTOP_SRC" > "$DESKTOP_DEST" || true
[[ -z "$(tail -c 1 -- "$DESKTOP_DEST")" ]] || echo >> "$DESKTOP_DEST"
printf 'X-AppImage-Version=%s\n' "$VERSION" >> "$DESKTOP_DEST"
if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "$DESKTOP_DEST" || die "$DESKTOP_SRC does not pass desktop-file-validate."
fi
ICON_DEST="$APPDIR/usr/share/icons/hicolor/$ICON_SIZE/apps/manot.png"
cp -- "$ICON_SRC" "$ICON_DEST"
rm -f -- "$OUT/$APPIMAGE"
unset UPDATE_INFORMATION LDAI_UPDATE_INFORMATION
# Qt 6 and libQt6Pas are bundled (the Qt plugin adds Qt's own plugins and
# a qt.conf, so the bundled Qt never loads the system's). The Linux build
# is Qt 6, not GTK2: a bundled GTK2 loads the desktop's GTK theme engines
# and modules, which bring the system's libgdk in beside the bundled one,
# and manot hangs at start.
( cd -- "$OUT" && PATH="$CACHE/bin:$PATH" QMAKE="$QMAKE" \
    LD_LIBRARY_PATH="$QT6PAS_DIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    LINUXDEPLOY_OUTPUT_VERSION="$VERSION" ARCH=x86_64 "$LD_DIR/AppRun" \
    --appdir "$APPDIR" --executable "$APPDIR/usr/bin/manot" \
    --library "$QT6PAS_DIR/libQt6Pas.so.6" --plugin qt \
    --desktop-file "$DESKTOP_DEST" --icon-file "$ICON_DEST" --output appimage ) \
    > "$SRC/lib/linuxdeploy.log" 2>&1 \
    || { tail -30 "$SRC/lib/linuxdeploy.log" >&2; die "linuxdeploy failed (see src/lib/linuxdeploy.log)."; }
[[ -f "$OUT/$APPIMAGE" ]] || die "linuxdeploy finished, but $APPIMAGE was not made (see src/lib/linuxdeploy.log)."
# The Linux WPO build links with an rpath to ~/.local/lib, so the bare
# binary finds libQt6Pas there; linuxdeploy should have replaced it with
# $ORIGIN/../lib. The AppImage is packed from the AppDir, so check that copy:
# a leftover home path would make the image load a stray libQt6Pas.
RUNPATHS="$(readelf -d -- "$APPDIR/usr/bin/manot" | sed -n 's/.*(\(RPATH\|RUNPATH\)).*\[\(.*\)\]$/\1 \2/p')"
if [[ "$RUNPATHS" != 'RUNPATH $ORIGIN/../lib' ]]; then
    rm -f -- "$OUT/$APPIMAGE"
    die "AppDir/usr/bin/manot should have only RUNPATH \$ORIGIN/../lib, but has:" \
        "${RUNPATHS:-(none)}" "$APPIMAGE was removed."
fi
OUTPUTS+=("$APPIMAGE")
echo

# ---- 3b. Windows zips -----------------------------------------------------------

command -v zip >/dev/null 2>&1 || die "zip is not installed (sudo apt install zip)."
make_zip() {
    local exe="$1" arch="$2" stage zipname
    zipname="manot-$VERSION-$arch.zip"
    echo "===== Packaging $exe as $zipname ====="
    stage="$(mktemp -d)"
    mkdir -p -- "$stage/manot"
    cp -- "$exe" "$stage/manot/manot.exe"
    cp -r -- "$SRC/fonts" "$SRC/assets" "$stage/manot/"
    if [[ -f "$SRC/license.txt" ]]; then cp -- "$SRC/license.txt" "$stage/manot/"; fi
    rm -f -- "$OUT/$zipname"
    ( cd -- "$stage" && zip -q -9 -r "$OUT/$zipname" manot ) || { rm -rf -- "$stage"; die "zip failed."; }
    rm -rf -- "$stage"
    OUTPUTS+=("$zipname")
}
if (( HAVE_WIN64 )); then make_zip "$WINEXE" win64; fi
if (( HAVE_WIN32 )); then make_zip "$WINEXE32" win32; fi
echo

# ---- 3c. Windows installers (Inno Setup under Wine) -------------------------------

make_installer() {
    local exe="$1" arch="$2" base log
    base="manot-$VERSION-setup-$arch"
    log="$SRC/lib/iscc-$arch.log"
    echo "===== Building $base.exe with $(basename -- "$(dirname -- "$ISCC_EXE")") (Wine) ====="
    mkdir -p -- "$SRC/lib"
    rm -f -- "$OUT/$base.exe"
    # /Q: errors only. WINEDEBUG=-all hides Wine's chatter; the DLL
    # overrides stop a first run from offering Wine Mono and Gecko. Output
    # goes to a log file, not straight to the terminal: a wineserver that
    # wine starts stays running and keeps whatever it was given open, so
    # "bundleme.sh | tail" would never finish.
    WINEDEBUG=-all WINEDLLOVERRIDES='mscoree,mshtml=' \
        "$WINE" "$ISCC_EXE" /Q "/O$(winpath "$OUT")" "/F$base" \
        "/DManotVersion=$VERSION" "/DManotArch=$arch" \
        "/DManotBin=$(winpath "$(dirname -- "$exe")")" \
        "/DManotRoot=$(winpath "$SRC")" \
        "$(winpath "$SRC/windows/manot-setup.iss")" < /dev/null > "$log" 2>&1 \
        || { cat -- "$log" >&2; die "Inno Setup could not build $base.exe (see src/lib/iscc-$arch.log)."; }
    cat -- "$log"
    [[ -f "$OUT/$base.exe" ]] || die "Inno Setup finished, but $base.exe is missing."
    OUTPUTS+=("$base.exe")
}
if (( NO_INSTALLER )); then
    note "--no-installer -- no Windows installers."
elif (( HAVE_WIN64 || HAVE_WIN32 )); then
    WINE="${WINE:-wine}"
    command -v "$WINE" >/dev/null 2>&1 \
        || die "$WINE is not installed (Inno Setup needs it); set WINE, or use --no-installer."
    export WINEPREFIX="${WINEPREFIX:-$HOME/.wine}"
    [[ -d "$WINEPREFIX/drive_c" ]] || die "$WINEPREFIX is not a Wine prefix (no drive_c)."
    [[ "$(readlink -- "$WINEPREFIX/dosdevices/z:" 2>/dev/null || true)" == "/" ]] \
        || die "Drive Z: in $WINEPREFIX does not map to / -- ISCC.exe could not reach the files." \
               "Add it back with winecfg (Drives tab, Autodetect)."
    ISCC_EXE="$(find_iscc)" \
        || die "Inno Setup's ISCC.exe was not found in $WINEPREFIX; set WINEPREFIX or ISCC," \
               "or use --no-installer."
    if (( HAVE_WIN64 )); then make_installer "$WINEXE" win64; fi
    if (( HAVE_WIN32 )); then make_installer "$WINEXE32" win32; fi
fi
echo

# ---- 3d. MSIX for the Microsoft Store --------------------------------------------

if (( NO_MSIX )); then
    note "--no-msix -- no MSIX package."
elif (( ! HAVE_WIN64 )); then
    note "no win64 manot.exe -- no MSIX package."
else
    MAKEMSIX="${MAKEMSIX:-$(command -v makemsix || true)}"
    [[ -n "$MAKEMSIX" && -x "$MAKEMSIX" ]] || die "makemsix not found (set MAKEMSIX, or use --no-msix)."
    if command -v magick >/dev/null 2>&1; then IM_CONVERT=(magick); IM_IDENTIFY=(magick identify)
    else IM_CONVERT=(convert); IM_IDENTIFY=(identify); fi
    command -v "${IM_CONVERT[0]}" >/dev/null 2>&1 \
        || die "ImageMagick is not installed (sudo apt install imagemagick), or use --no-msix."

    IDENTITY="$SRC/Windows Store Information.txt"
    [[ -f "$IDENTITY" ]] || IDENTITY="$TOP/Windows Store Information.txt"
    ID_NAME="$(identity_value 'Package/Identity/Name')"
    ID_PUBLISHER="$(identity_value 'Package/Identity/Publisher')"
    ID_PUBLISHER_NAME="$(identity_value 'Package/Properties/PublisherDisplayName')"
    MSIX_NAME="${MSIX_NAME:-${ID_NAME:-28112MarkAPaleySoftware.manotMishloachManotManager}}"
    MSIX_PUBLISHER="${MSIX_PUBLISHER:-${ID_PUBLISHER:-CN=C2D6BF2F-AF54-4772-A100-2AFC9AF9495D}}"
    MSIX_PUBLISHER_NAME="${MSIX_PUBLISHER_NAME:-${ID_PUBLISHER_NAME:-Mark A Paley Software}}"
    # The app name reserved in Partner Center, exactly (the product page's
    # heading); Name above is made from it, spaces and punctuation dropped.
    MSIX_DISPLAY_NAME="${MSIX_DISPLAY_NAME:-manot (Mishloach Manot Manager)}"
    MSIX_DESCRIPTION="Run a synagogue's Mishloach Manot (Purim gift) fundraiser"

    IFS=. read -r A B C _ <<< "$VERSION"
    MSIX_VERSION="$((10#$A)).$((10#$B)).$((10#$C)).0"

    MSIX_ICON_SPEC="${MSIX_ICON:-}"
    if [[ -z "$MSIX_ICON_SPEC" ]]; then
        if [[ -f "$SRC/images/manot-1024.png" ]]; then MSIX_ICON_SPEC="$SRC/images/manot-1024.png"
        else MSIX_ICON_SPEC="$ICON_SRC"; fi
    fi
    [[ -f "$MSIX_ICON_SPEC" ]] || die "The MSIX logo picture $MSIX_ICON_SPEC does not exist."

    MSIX_FILE="manot-$MSIX_VERSION-x64.msix"
    echo "===== Packaging $WINEXE as $MSIX_FILE ====="
    MSIX_STAGE="$(mktemp -d)"
    trap 'rm -rf -- "$MSIX_STAGE"' EXIT
    mkdir -p -- "$MSIX_STAGE/Assets"
    cp -- "$WINEXE" "$MSIX_STAGE/manot.exe"
    cp -r -- "$SRC/fonts" "$SRC/assets" "$MSIX_STAGE/"
    for LOGO in StoreLogo:50 Square44x44Logo:44 Square150x150Logo:150; do
        SIZE="${LOGO#*:}"
        "${IM_CONVERT[@]}" "$MSIX_ICON_SPEC" -background none -resize "${SIZE}x${SIZE}" \
            -gravity center -extent "${SIZE}x${SIZE}" "PNG32:$MSIX_STAGE/Assets/${LOGO%%:*}.png" \
            || die "ImageMagick could not make Assets/${LOGO%%:*}.png."
    done
    # A full-trust desktop app; Windows 10 1809 (17763) is the oldest with
    # MSIX. internetClient: the Census geocoder and the map tiles.
    cat > "$MSIX_STAGE/AppxManifest.xml" <<MANIFEST
<?xml version="1.0" encoding="utf-8"?>
<Package
  xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
  xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
  xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"
  IgnorableNamespaces="uap rescap">
  <Identity Name="$(xml_escape "$MSIX_NAME")"
            Publisher="$(xml_escape "$MSIX_PUBLISHER")"
            Version="$MSIX_VERSION"
            ProcessorArchitecture="x64" />
  <Properties>
    <DisplayName>$(xml_escape "$MSIX_DISPLAY_NAME")</DisplayName>
    <PublisherDisplayName>$(xml_escape "$MSIX_PUBLISHER_NAME")</PublisherDisplayName>
    <Logo>Assets\StoreLogo.png</Logo>
  </Properties>
  <Dependencies>
    <TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.17763.0"
                        MaxVersionTested="10.0.26100.0" />
  </Dependencies>
  <Resources>
    <Resource Language="en-us" />
  </Resources>
  <Applications>
    <Application Id="manot" Executable="manot.exe"
                 EntryPoint="Windows.FullTrustApplication">
      <uap:VisualElements DisplayName="$(xml_escape "$MSIX_DISPLAY_NAME")"
                          Description="$(xml_escape "$MSIX_DESCRIPTION")"
                          BackgroundColor="transparent"
                          Square150x150Logo="Assets\Square150x150Logo.png"
                          Square44x44Logo="Assets\Square44x44Logo.png" />
    </Application>
  </Applications>
  <Capabilities>
    <Capability Name="internetClient" />
    <rescap:Capability Name="runFullTrust" />
  </Capabilities>
</Package>
MANIFEST
    rm -f -- "$OUT/$MSIX_FILE"
    "$MAKEMSIX" pack -d "$MSIX_STAGE" -p "$OUT/$MSIX_FILE" > "$SRC/lib/makemsix.log" 2>&1 \
        || { cat "$SRC/lib/makemsix.log" >&2; die "makemsix could not build $MSIX_FILE."; }
    MSIX_LIST="$(unzip -Z1 -- "$OUT/$MSIX_FILE" 2>/dev/null)" || die "$MSIX_FILE cannot be read back."
    for F in AppxManifest.xml AppxBlockMap.xml '[Content_Types].xml' manot.exe \
             Assets/Square150x150Logo.png fonts/manot-fonts.css; do
        grep -qxF -- "$F" <<< "$MSIX_LIST" || die "$MSIX_FILE is missing $F."
    done
    rm -rf -- "$MSIX_STAGE"
    trap - EXIT
    OUTPUTS+=("$MSIX_FILE")
    echo
fi

# ---- Checksums -------------------------------------------------------------------

SUMS="manot-$VERSION-SHA256SUMS.txt"
( cd -- "$OUT" && sha256sum -- "${OUTPUTS[@]}" > "$SUMS" && sha256sum --quiet -c -- "$SUMS" ) \
    || die "Checksums failed in $OUT."
echo "===== Created in $OUT ====="
for F in "${OUTPUTS[@]}" "$SUMS"; do
    printf '  %-45s %s\n' "$F" "$(du -h -- "$OUT/$F" | cut -f1)"
done
echo

# ---- README ----------------------------------------------------------------------

echo "===== Updating $SRC/README.md ====="
update_readme "$SRC/README.md" "${OUTPUTS[@]}" "$SUMS"
check_readme "$SRC/README.md" "$OUT"
