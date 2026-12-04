#!/usr/bin/env bats
# Working out each package's state, and reading versions from tags.

load helpers

setup() {
  setup_ghpkg
  load_lib
}

@test "a newer release means 'release'" {
  make_pkgbuild app-gh me/app 1.0
  installed app-gh 1.0-1
  serve_release me/app v1.1
  plan app-gh
  [[ $STATE == release && $LATEST == 1.1 && $INSTALLED == 1.0-1 ]]
}

@test "the same release, installed, means 'ok'" {
  make_pkgbuild app-gh me/app 1.0
  installed app-gh 1.0-1
  serve_release me/app v1.0
  plan app-gh
  [[ $STATE == ok ]]
}

@test "the same release, not installed, means 'missing'" {
  make_pkgbuild app-gh me/app 1.0
  serve_release me/app v1.0
  plan app-gh
  [[ $STATE == missing && -z $INSTALLED ]]
}

@test "a PKGBUILD newer than the installed version means 'install'" {
  make_pkgbuild app-gh me/app 1.1
  installed app-gh 1.0-1
  serve_release me/app v1.1
  plan app-gh
  [[ $STATE == install && $CURRENT == 1.1-1 ]]
}

@test "a tag without a leading v works too" {
  make_pkgbuild app-gh me/app 0.5.3
  installed app-gh 0.5.3-1
  serve_release me/app 0.5.4
  plan app-gh
  [[ $STATE == release && $LATEST == 0.5.4 ]]
}

@test "tags become versions, and unusable tags are refused" {
  [[ $(tag_to_pkgver v2.6.3) == 2.6.3 ]]
  [[ $(tag_to_pkgver 0.5.4) == 0.5.4 ]]
  [[ $(tag_to_pkgver v1.0.0+build.2) == 1.0.0+build.2 ]]
  run tag_to_pkgver 1.0-beta
  [[ $status -ne 0 ]]
  run tag_to_pkgver v
  [[ $status -ne 0 ]]
}

@test "an unusable tag is reported, not used" {
  make_pkgbuild app-gh me/app 1.0
  serve_release me/app v1.1-rc1
  run plan app-gh
  [[ $status -ne 0 ]]
  plan app-gh || true
  [[ $PLAN_ERROR == *"tagged 'v1.1-rc1'"* ]]
}

@test "a PKGBUILD without _ghrepo or _latest_url is reported" {
  make_pkgbuild app-gh me/app 1.0
  sed -i '/^_ghrepo=/d' "$GHPKG_ROOT/app-gh/PKGBUILD"
  plan app-gh || true
  [[ $PLAN_ERROR == *"sets neither _ghrepo nor _latest_url"* ]]
}

# --- Packages found through a redirect ---------------------------------------

latest() { serve_redirect https://dl.example.com/latest/app.deb "https://cdn.example.com/builds/$1/app.deb?name=app.deb"; }

@test "a redirect to a newer version means 'release', at pkgrel 1" {
  make_redirect_pkgbuild app-ghpkg 1.0
  installed app-ghpkg 1.0-1
  latest '1.1%2Bgbbb222'
  plan app-ghpkg
  [[ $STATE == release && $LATEST == 1.1 && $LATEST_BUILD == gbbb222 && $NEXT == 1.1-1 ]]
  ! grep -q api.github.com "$GHPKG_TEST_LOG/curl"
}

@test "a new build of the same version means 'release', with pkgrel raised" {
  make_redirect_pkgbuild app-ghpkg 1.0 gaaa111
  sed -i 's/^pkgrel=1/pkgrel=2/' "$GHPKG_ROOT/app-ghpkg/PKGBUILD"
  installed app-ghpkg 1.0-2
  latest '1.0%2Bgbbb222'
  plan app-ghpkg
  [[ $STATE == release && $NEXT == 1.0-3 ]]
}

@test "a redirect to the same version and build means 'ok'" {
  make_redirect_pkgbuild app-ghpkg 1.0 gaaa111
  installed app-ghpkg 1.0-1
  latest '1.0%2Bgaaa111'
  plan app-ghpkg
  [[ $STATE == ok ]]
}

@test "a redirect that doesn't match _latest_match is reported" {
  make_redirect_pkgbuild app-ghpkg 1.0
  serve_redirect https://dl.example.com/latest/app.deb https://cdn.example.com/other/app.deb
  run plan app-ghpkg
  [[ $status -ne 0 ]]
  plan app-ghpkg || true
  [[ $PLAN_ERROR == *"https://cdn.example.com/other/app.deb, doesn't match _latest_match"* ]]
}

@test "a link that serves a file instead of redirecting is reported" {
  make_redirect_pkgbuild app-ghpkg 1.0
  head -c 20000 /dev/zero | serve https://dl.example.com/latest/app.deb 200
  plan app-ghpkg || true
  [[ $PLAN_ERROR == *"https://dl.example.com/latest/app.deb serves a file, not a redirect or a version page"* ]]
}

@test "a link that answers with an error is reported" {
  make_redirect_pkgbuild app-ghpkg 1.0
  serve https://dl.example.com/latest/app.deb 404 </dev/null
  plan app-ghpkg || true
  [[ $PLAN_ERROR == *"didn't redirect to a file (HTTP 404)"* ]]
}

# --- Packages found through a version page -------------------------------------

page() { printf 'version=%s\ntimestamp=1794538360\n' "$1" | serve https://dl.example.com/latest/METADATA; }

@test "a version page with a newer version means 'release', at pkgrel 1" {
  make_page_pkgbuild app-ghpkg 1.0
  installed app-ghpkg 1.0-1
  page 1.1
  plan app-ghpkg
  [[ $STATE == release && $LATEST == 1.1 && -z $LATEST_BUILD && $NEXT == 1.1-1 ]]
  ! grep -q api.github.com "$GHPKG_TEST_LOG/curl"
}

@test "a version page at the installed version means 'ok'" {
  make_page_pkgbuild app-ghpkg 1.0
  installed app-ghpkg 1.0-1
  page 1.0
  plan app-ghpkg
  [[ $STATE == ok ]]
}

@test "a version page that doesn't match _latest_match is reported" {
  make_page_pkgbuild app-ghpkg 1.0
  echo 'nothing here' | serve https://dl.example.com/latest/METADATA
  plan app-ghpkg || true
  [[ $PLAN_ERROR == *"the page at https://dl.example.com/latest/METADATA doesn't match _latest_match"* ]]
}

@test "a version on a page that isn't plain version text is refused" {
  make_page_pkgbuild app-ghpkg 1.0
  sed -i "s|^_latest_match=.*|_latest_match='version=([^[:space:]]+)'|" "$GHPKG_ROOT/app-ghpkg/PKGBUILD"
  # shellcheck disable=SC2016
  page '1.1$(id)'
  plan app-ghpkg || true
  [[ $PLAN_ERROR == *"the page at https://dl.example.com/latest/METADATA has no usable version in it"* ]]
}

@test "a redirect to plain http is refused" {
  make_redirect_pkgbuild app-ghpkg 1.0
  serve_redirect https://dl.example.com/latest/app.deb 'http://cdn.example.com/builds/1.1%2Bgbbb222/app.deb'
  plan app-ghpkg || true
  [[ $PLAN_ERROR == *"isn't https"* ]]
}

@test "a build that isn't plain version text is refused, so it can't reach the PKGBUILD" {
  make_redirect_pkgbuild app-ghpkg 1.0
  sed -i "s|^_latest_match=.*|_latest_match='/builds/([0-9.]+)%2B([^/]+)/'|" "$GHPKG_ROOT/app-ghpkg/PKGBUILD"
  latest '1.1%2Bg$(id)'
  plan app-ghpkg || true
  [[ $PLAN_ERROR == *"has no usable version in it"* ]]
}

@test "no network is reported with the host" {
  make_redirect_pkgbuild app-ghpkg 1.0
  GHPKG_TEST_OFFLINE=1 plan app-ghpkg || true
  [[ $PLAN_ERROR == *"couldn't reach dl.example.com"* ]]
}
