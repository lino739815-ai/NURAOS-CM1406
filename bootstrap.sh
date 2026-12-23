#!/bin/bash
# bootstrap.sh - get the installer onto a Chromebook that has nothing but ChromeOS.
#
#   sudo bash bootstrap.sh                 use the pinned revision in this file
#   sudo bash bootstrap.sh --revision SHA  use another commit (still verified)
#   sudo bash bootstrap.sh --sha256 H      also require the archive to hash to H
#   sudo bash bootstrap.sh --from FILE     use an archive already on this machine
#   sudo bash bootstrap.sh --keep          leave the unpacked tree for inspection
#   sudo bash bootstrap.sh --              everything after -- goes to the installer
#
# This exists because of one honest gap in phase 19: the guide told the person
# holding the Chromebook to `git clone` the project if it was not already there,
# and ChromeOS does not always ship git. Requiring git to install a system that
# does not use git is not a bootstrap, it is a dependency.
#
# WHAT THIS DOES NOT DO
#   It does not trust a URL. The archive is fetched from codeload.github.com for
#   ONE commit, that commit is a constant in this file, and the unpacked tree is
#   checked before anything in it is executed:
#     * the archive must be a valid gzip tar that extracts cleanly;
#     * its single top-level directory must be named <repo>-<that commit>, which
#       is what GitHub names a commit archive -- a different commit downloaded
#       under the right name is caught here;
#     * the files the installer cannot work without must be present;
#   If any of that fails, nothing is run and the temporary directory is removed.
#
# HOW STRONG THE PINNING IS, SAID PLAINLY
#   The security boundary is HTTPS to github.com plus a commit hash: a commit
#   hash names an exact tree, and GitHub serves that tree. The archive BYTES are
#   not part of that guarantee, because GitHub has re-rolled tarball gzip output
#   before and may again. So the sha256 of the archive is printed, and enforced
#   only when you pass --sha256 or set TARKIN_ARCHIVE_SHA256 to a value you got
#   from somewhere you trust (the project's release notes, a previous run).
#   Pass it if you want it; do not let a script pretend it verified more than it
#   did.
set -uo pipefail

REPO_SLUG="lino739815-ai/NURAOS-CM1406"
REPO_NAME="NURAOS-CM1406"
# The revision installed when no --revision is given. Bump it deliberately.
PINNED_REVISION="${TARKIN_BOOTSTRAP_REVISION:-ad7658b2f4838d2019030c5442fb5deba714a2c8}"
# Overridable so the tests can point at a local file:// or a fixture server.
BOOTSTRAP_BASE="${TARKIN_BOOTSTRAP_BASE_URL:-https://codeload.github.com/$REPO_SLUG/tar.gz}"

REVISION=""
EXPECT_SHA=""
KEEP=0
INSTALLER_ARGS=()

BOOTSTRAP_FAILURE=""

say() { printf '%s\n' "$*"; }

clear_error_screen() {
  [[ -t 2 ]] || return 0
  [[ "${TERM:-dumb}" != dumb ]] || return 0
  printf '\033[2J\033[H' >&2
}

die() {
  clear_error_screen
  printf '\n[ERREUR] %s\n' "$*" >&2
  exit 1
}

usage() {
  sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --revision|-r) REVISION="${2:?missing value for $1}"; shift 2 ;;
    --sha256)      EXPECT_SHA="${2:?missing value for $1}"; shift 2 ;;
    --from)        TARKIN_BOOTSTRAP_ARCHIVE="${2:?missing value for $1}"; shift 2 ;;
    --keep)        KEEP=1; shift ;;
    -h|--help)     usage; exit 0 ;;
    --)            shift; INSTALLER_ARGS=("$@"); break ;;
    *)             die "unknown option: $1 (try --help)" ;;
  esac
done
[[ -n "$REVISION" ]] || REVISION="$PINNED_REVISION"

# A revision is a commit hash, not a branch and not a tag. A branch name would
# be code that changes under the same URL, which is the thing pinning prevents.
validate_revision() {
  local rev="$1"
  [[ "$rev" =~ ^[0-9a-f]{7,40}$ ]] || return 1
  # A short hash is ambiguous in principle; GitHub resolves the full one. Accept
  # the short form only because the archive's top-level directory is checked
  # against it below.
  return 0
}

# The download tool, chosen before anything else, because a Chromebook without
# either of them cannot be bootstrapped and should be told so immediately.
pick_downloader() {
  if command -v curl >/dev/null 2>&1; then printf 'curl'
  elif command -v wget >/dev/null 2>&1; then printf 'wget'
  else return 1
  fi
}

# download <url> <dest>: one tool, one file, no retries hidden from the caller.
download() {
  local url="$1" dest="$2" tool
  tool="$(pick_downloader)" || return 2
  case "$tool" in
    curl) curl --fail --silent --show-error --location \
               --connect-timeout 20 --retry 2 --retry-delay 2 \
               --speed-time 60 --speed-limit 1000 \
               -o "$dest" "$url" ;;
    wget) wget --https-only --timeout=20 --tries=2 --output-document="$dest" "$url" 2>&1 ;;
  esac
}

# The unpacked directory must be exactly one, and named for the revision.
check_layout() {
  local dir="$1" rev="$2"
  local tops
  tops="$(cd "$dir" && find . -maxdepth 1 -mindepth 1 | sed 's|^\./||' | sort)"
  BOOTSTRAP_FAILURE=""
  [[ -n "$tops" ]] || { BOOTSTRAP_FAILURE="the archive extracted to nothing"; return 1; }
  if [[ "$(printf '%s\n' "$tops" | wc -l)" -ne 1 ]]; then
    BOOTSTRAP_FAILURE="archive has more than one top-level entry: $(printf '%s ' $tops)"
    return 1
  fi
  case "$tops" in
    "$REPO_NAME"*) ;;
    *) BOOTSTRAP_FAILURE="archive folder '$tops' belongs to another repository; expected '$REPO_NAME-<revision>'"; return 1 ;;
  esac
  # GitHub names a commit archive <repo>-<full sha>; the requested revision must
  # appear in it, otherwise the server answered with a different commit.
  case "$tops" in
    *"$rev"*) return 0 ;;
    *) BOOTSTRAP_FAILURE="asked for revision $rev but archive folder is '$tops' (different commit)"; return 1 ;;
  esac
}

# Files that must be there before anything is executed.
check_required_files() {
  local root="$1" f miss=()
  for f in install-usb.sh install/install-usb.sh scripts/lib-usb-select.sh \
           packages/manifest.sh scripts/lib-desktop.sh; do
    [[ -e "$root/$f" ]] || miss+=("$f")
  done
  if (( ${#miss[@]} )); then
    BOOTSTRAP_FAILURE="archive is incomplete; missing: ${miss[*]}"
    return 1
  fi
  return 0
}

sha256_of() {
  sha256sum "$1" 2>/dev/null | awk '{print tolower($1)}'
}

main() {
  local tool tmp archive dir rc
  validate_revision "$REVISION" \
    || die "--revision '$REVISION' is not a commit hash. Use the full or short SHA of a commit, not a branch or a tag."

  if ! tool="$(pick_downloader)"; then
    die "Neither curl nor wget is available. Download the NURAOS-CM1406 source archive in Chrome and retry with: sudo bash bootstrap.sh --from ~/Downloads/NURAOS-CM1406-main.tar.gz"
  fi

  tmp="$(mktemp -d /tmp/tarkin-bootstrap.XXXXXX)" || die "cannot create a temporary directory"
  # Cleanup on every exit path, including Ctrl-C: a half-unpacked tree left in
  # /tmp on a Chromebook with a small stateful partition is exactly the kind of
  # mess that fills it up later.
  cleanup() {
    if (( KEEP )); then
      say "[i] kept: $tmp"
    else
      rm -rf "$tmp"
    fi
  }
  trap cleanup EXIT INT TERM

  archive="$tmp/archive.tar.gz"
  if [[ -n "${TARKIN_BOOTSTRAP_ARCHIVE:-}" ]]; then
    # A local archive: the offline path. It is still checked exactly as a
    # downloaded one, so a stale or edited copy cannot skip the checks.
    cp "${TARKIN_BOOTSTRAP_ARCHIVE}" "$archive" || die "cannot read ${TARKIN_BOOTSTRAP_ARCHIVE}"
    say "== using the local archive ${TARKIN_BOOTSTRAP_ARCHIVE}"
  else
    local url="$BOOTSTRAP_BASE/$REVISION"
    say "== fetching revision $REVISION with $tool"
    say "   $url"
    rc=0
    download "$url" "$archive" || rc=$?
    if (( rc != 0 )) || [[ ! -s "$archive" ]]; then
      die "the download failed (exit $rc). Check network access to github.com and the pinned revision $REVISION. Nothing was extracted or run."
    fi
  fi

  say "== checking the archive"
  local got want
  got="$(sha256_of "$archive")"
  [[ -n "$got" ]] || die "cannot compute the archive's sha256"
  want="${EXPECT_SHA:-${TARKIN_ARCHIVE_SHA256:-}}"
  if [[ -n "$want" ]]; then
    want="$(printf '%s' "$want" | tr 'A-F' 'a-f')"
    [[ "$got" == "$want" ]] || die "the archive does not match the expected sha256.
    expected: $want
    got:      $got
    Nothing was extracted and nothing was run."
    say "   sha256 matches the expected $want"
  else
    say "   sha256: $got"
    say "   (not compared against a published value: pass --sha256 to enforce one)"
  fi

  # gzip integrity, then tar. A truncated download is the common failure and it
  # must be caught before extraction, not during it.
  gzip -t "$archive" 2>/dev/null || die "the archive is not a valid gzip file (truncated download?)"
  tar -tzf "$archive" >/dev/null 2>&1 || die "the archive is not a readable tar file"

  deflate_dir="$tmp/src"
  mkdir -p "$deflate_dir"
  tar -xzf "$archive" -C "$deflate_dir" || die "extracting the archive failed"
  dir="$deflate_dir/$(cd "$deflate_dir" && find . -maxdepth 1 -mindepth 1 | sed 's|^\./||' | head -1)"

  check_layout "$deflate_dir" "$REVISION" || die "${BOOTSTRAP_FAILURE:-archive validation failed}. Nothing was run; download the ZIP from github.com/lino739815-ai/NURAOS-CM1406 and retry."
  # TARKIN_BOOTSTRAP_ENTRY exists for the tests, which point it at a stub so
  # they can assert what the bootstrap does around the installer. It is
  # unset on a real run, where the entry point is install/install-usb.sh.
  ENTRY="${TARKIN_BOOTSTRAP_ENTRY:-install/install-usb.sh}"
  check_required_files "$dir" || die "${BOOTSTRAP_FAILURE:-archive is incomplete}. Nothing was run; download the ZIP from github.com/lino739815-ai/NURAOS-CM1406 and retry."

  # The entry point in the archive is install-usb.sh at the top, and
  # install/install-usb.sh is the real one it forwards to. check_required_files
  # guarantees both, so $dir/install/install-usb.sh exists here. Run it directly
  # rather than through the forwarder: one less process to explain a failure,
  # and its $0-based paths stay inside $dir. It is started with $dir as the
  # working directory, which is what the forwarder would have done.
  say "== running the installer from $dir"
  # exec would skip the cleanup trap. Run it, keep its status, clean up, exit.
  ( cd "$dir" && bash "./$ENTRY" ${INSTALLER_ARGS[@]+"${INSTALLER_ARGS[@]}"} )
  rc=$?
  exit $rc
}

# Sourced by the tests, which drive the functions above directly.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
