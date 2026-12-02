# shellcheck shell=bash disable=SC2034 # sets LOCATION and REDIRECT_ERROR for its callers
# Apps that aren't on GitHub but have a stable link that redirects to their
# newest file, such as Epic's launcher. The PKGBUILD names the link and a
# pattern for the file it points to:
#
#   _latest_url=https://example.com/download/app.deb
#   _latest_match='/builds/([0-9.]+)\+(g[0-9a-f]+)/'
#
# The pattern's first group is the version. An optional second group is the
# build, for an upstream that ships new files under the same version; the
# PKGBUILD keeps it in _build.

# Asks where URL redirects to, without following it. On success sets LOCATION
# (without its query string); on failure sets REDIRECT_ERROR and returns 1.
fetch_redirect() {
  local url=$1 out code
  LOCATION='' REDIRECT_ERROR=''
  if ! out=$(curl -sS -I --connect-timeout 10 --max-time 30 --retry 2 --retry-delay 1 \
    -o /dev/null -w '%{http_code}\n%{redirect_url}' "$url" 2>/dev/null); then
    REDIRECT_ERROR="couldn't reach ${url#*://}"
    REDIRECT_ERROR=${REDIRECT_ERROR%%/*}
    return 1
  fi
  code=${out%%$'\n'*}
  LOCATION=${out#*$'\n'}
  LOCATION=${LOCATION%%\?*}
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
  local pkg=$1 match
  match=$(pkgvar "$pkg" _latest_match)
  fetch_redirect "$(pkgvar "$pkg" _latest_url)" || return 1
  if [[ -z $match ]] || ! [[ $LOCATION =~ $match ]]; then
    REDIRECT_ERROR="the newest file, $LOCATION, doesn't match _latest_match"
    return 1
  fi
  LATEST_BUILD=${BASH_REMATCH[2]:-}
  if ! LATEST=$(tag_to_pkgver "${BASH_REMATCH[1]:-}") ||
    [[ -n $LATEST_BUILD && ! $LATEST_BUILD =~ ^[A-Za-z0-9._+]+$ ]]; then
    REDIRECT_ERROR="the newest file, $LOCATION, has no usable version in it"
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
