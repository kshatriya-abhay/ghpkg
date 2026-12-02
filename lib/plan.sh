# shellcheck shell=bash disable=SC2034 # plan sets globals that its callers read
# Working out what a package needs.

# Sets, for one package:
#   REPO       owner/repo from the PKGBUILD
#   PKGVER     the PKGBUILD's pkgver, and CURRENT, its pkgver-pkgrel
#   INSTALLED  the installed version, or empty
#   LATEST     the latest release's version
#   LATEST_BUILD  the latest build, for a redirect package that has one
#   NEXT       the pkgver-pkgrel an update would build
#   STATE      one of:
#     release  upstream has a newer version than the PKGBUILD, or a new
#              build of the same version
#     install  the PKGBUILD is newer than what's installed (a build that didn't finish)
#     missing  not installed
#     ok       nothing to do
# Returns 1 with PLAN_ERROR set when the latest release can't be read.
plan() {
  local pkg=$1 tag build
  PLAN_ERROR='' LATEST_BUILD=''
  REPO=$(pkgvar "$pkg" _ghrepo)
  PKGVER=$(pkgvar "$pkg" pkgver)
  CURRENT=$PKGVER-$(pkgvar "$pkg" pkgrel)
  INSTALLED=$(pacman -Q "$pkg" 2>/dev/null | awk '{print $2}') || INSTALLED=

  if [[ -n $REPO ]]; then
    if ! fetch_release "$REPO"; then
      PLAN_ERROR="couldn't read the latest release of $REPO: $GH_ERROR"
      return 1
    fi
    tag=$(jq -r '.tag_name // empty' <<<"$RELEASE")
    if ! LATEST=$(tag_to_pkgver "$tag"); then
      PLAN_ERROR="the latest release of $REPO is tagged '$tag', which isn't usable as a version"
      return 1
    fi
  elif [[ -n $(pkgvar "$pkg" _latest_url) ]]; then
    if ! fetch_latest_redirect "$pkg"; then
      PLAN_ERROR="couldn't find the latest version: $REDIRECT_ERROR"
      return 1
    fi
  else
    PLAN_ERROR="its PKGBUILD sets neither _ghrepo nor _latest_url"
    return 1
  fi

  build=$(pkgvar "$pkg" _build)
  if (( $(vercmp "$LATEST" "$PKGVER") > 0 )); then
    STATE=release NEXT=$LATEST-1
  elif [[ $LATEST == "$PKGVER" && $LATEST_BUILD != "$build" ]]; then
    # The same version from a new build: pkgrel goes up, so pacman sees it as newer.
    STATE=release NEXT=$PKGVER-$(( $(pkgvar "$pkg" pkgrel) + 1 ))
  elif [[ -z $INSTALLED ]]; then
    STATE=missing
  elif (( $(vercmp "$CURRENT" "$INSTALLED") > 0 )); then
    STATE=install
  else
    STATE=ok
  fi
}

# NEXT for people: just the version for a new release, pkgver-pkgrel for a
# new build of the same version.
next_label() { [[ $NEXT == "$LATEST-1" ]] && echo "$LATEST" || echo "$NEXT"; }
