# shellcheck shell=bash disable=SC2034 # sets LOCATION, PAGE and REDIRECT_ERROR for its callers
# Apps that aren't on GitHub. The PKGBUILD names a link and a pattern:
#
#   _latest_url=https://example.com/download/app.deb
#   _latest_match='/builds/([0-9.]+)\+(g[0-9a-f]+)/'
#
# The link is one of two kinds, and ghpkg tells them apart by its answer:
#   - a redirect to the newest file, such as Epic's launcher: the pattern is
#     matched against where it points;
#   - a small page that holds the version, such as Android CLI's METADATA
#     (`version=1.1.16919734`): the pattern is matched against the page.
#
# The pattern's first group is the version. An optional second group is the
# build, for an upstream that ships new files under the same version; the
# PKGBUILD keeps it in _build.

# The most a version page may hold. A link that serves more is serving a file.
PAGE_MAX_BYTES=4096

# Asks what URL answers, without following a redirect. On success sets either
# LOCATION (a redirect, without its query string) or PAGE (a version page's
# text); on failure sets REDIRECT_ERROR and returns 1.
fetch_redirect() {
  local url=$1 out code status=0
  LOCATION='' PAGE='' REDIRECT_ERROR=''
  if ! out=$(curl -sS -I --connect-timeout 10 --max-time 30 --retry 2 --retry-delay 1 \
    -o /dev/null -w '%{http_code}\n%{redirect_url}' "$url" 2>/dev/null); then
    REDIRECT_ERROR="couldn't reach ${url#*://}"
    REDIRECT_ERROR=${REDIRECT_ERROR%%/*}
    return 1
  fi
  code=${out%%$'\n'*}
  LOCATION=${out#*$'\n'}
  LOCATION=${LOCATION%%\?*}
  if [[ $code == 200 ]]; then
    LOCATION=''
    PAGE=$(curl -fsS --connect-timeout 10 --max-time 30 --retry 2 --retry-delay 1 \
      --max-filesize "$PAGE_MAX_BYTES" "$url" 2>/dev/null) || status=$?
    if (( status == 63 )); then
      REDIRECT_ERROR="$url serves a file, not a redirect or a version page"
      return 1
    elif (( status )); then
      REDIRECT_ERROR="couldn't read the page at $url"
      return 1
    fi
    return 0
  fi
  if [[ $code != 30[12378] || -z $LOCATION ]]; then
    REDIRECT_ERROR="$url didn't redirect to a file (HTTP $code)"
    return 1
  fi
  if [[ $LOCATION != https://* ]]; then
    REDIRECT_ERROR="$url redirected to a link that isn't https: $LOCATION"
    return 1
  fi
}

# The latest version behind a package's _latest_url, in LATEST, and its build
# in LATEST_BUILD (empty when the pattern has no second group). Both end up in
# the PKGBUILD, so both must be plain version text.
fetch_latest_redirect() {
  local pkg=$1 url match subject what
  url=$(pkgvar "$pkg" _latest_url)
  match=$(pkgvar "$pkg" _latest_match)
  fetch_redirect "$url" || return 1
  if [[ -n $LOCATION ]]; then
    subject=$LOCATION what="the newest file, $LOCATION,"
  else
    subject=$PAGE what="the page at $url"
  fi
  if [[ -z $match ]] || ! [[ $subject =~ $match ]]; then
    REDIRECT_ERROR="$what doesn't match _latest_match"
    return 1
  fi
  LATEST_BUILD=${BASH_REMATCH[2]:-}
  if ! LATEST=$(tag_to_pkgver "${BASH_REMATCH[1]:-}") ||
    [[ -n $LATEST_BUILD && ! $LATEST_BUILD =~ ^[A-Za-z0-9._+]+$ ]]; then
    REDIRECT_ERROR="$what has no usable version in it"
    return 1
  fi
}

# Where a package comes from, for people: owner/repo, or the redirect's host.
pkg_origin() {
  local repo url
  repo=$(pkgvar "$1" _ghrepo)
  if [[ -n $repo ]]; then
    echo "$repo"
  else
    url=$(pkgvar "$1" _latest_url)
    url=${url#*://}
    echo "${url%%/*}"
  fi
}
