#!/usr/bin/env bats
# aur-ignore: ghpkg's IgnorePkg line in a temporary pacman.conf.

load helpers

setup() {
  setup_ghpkg
  export GHPKG_TEST_SUDO=ok
  export HOME=$BATS_TEST_TMPDIR/home XDG_CONFIG_HOME=$BATS_TEST_TMPDIR/home/.config
  mkdir -p "$XDG_CONFIG_HOME/omarchy"
  hook=$XDG_CONFIG_HOME/omarchy/hooks/pre-refresh-pacman.d/ghpkg-aur-ignore.hook
  cat >"$GHPKG_PACMAN_CONF" <<'CONF'
[options]
HoldPkg = pacman glibc
IgnorePkg = mine

[core]
Include = /etc/pacman.d/mirrorlist
CONF
  cp "$GHPKG_PACMAN_CONF" "$BATS_TEST_TMPDIR/original"
}

ignored() { grep -x 'IgnorePkg = .*' "$GHPKG_PACMAN_CONF" | grep -v '^IgnorePkg = mine$'; }

@test "lists every installed ghpkg package once, under [options], and keeps the user's own lines" {
  make_pkgbuild b-gh me/b 1.0
  make_pkgbuild a-gh me/a 1.0
  make_pkgbuild not-installed-gh me/n 1.0
  installed a-gh 1.0-1
  installed b-gh 1.0-1
  run ghpkg aur-ignore
  [[ $status -eq 0 ]]
  [[ $output == *"Updated $GHPKG_PACMAN_CONF: a-gh b-gh"* ]]
  [[ $(sed -n 3p "$GHPKG_PACMAN_CONF") == 'IgnorePkg = a-gh b-gh' ]]
  grep -qx 'IgnorePkg = mine' "$GHPKG_PACMAN_CONF"
  grep -qx 'HoldPkg = pacman glibc' "$GHPKG_PACMAN_CONF"
  grep -q "sudo mv -f $GHPKG_PACMAN_CONF.ghpkg-new $GHPKG_PACMAN_CONF" "$GHPKG_TEST_LOG/sudo"
}

@test "running it again rewrites the same line, and needs no sudo when nothing changed" {
  make_pkgbuild a-gh me/a 1.0
  installed a-gh 1.0-1
  ghpkg aur-ignore
  make_pkgbuild c-ghpkg me/c 1.0
  installed c-ghpkg 1.0-1
  ghpkg aur-ignore
  [[ $(ignored) == 'IgnorePkg = a-gh c-ghpkg' ]]
  [[ $(grep -c 'ghpkg aur-ignore' "$GHPKG_PACMAN_CONF") -eq 1 ]]

  : >"$GHPKG_TEST_LOG/sudo"
  run ghpkg aur-ignore </dev/null
  [[ $status -eq 0 && $output == *"already ignores every installed ghpkg package: a-gh c-ghpkg"* ]]
  [[ ! -s $GHPKG_TEST_LOG/sudo ]]
}

@test "remove leaves pacman.conf as it was, and takes the Omarchy hook out" {
  make_pkgbuild a-gh me/a 1.0
  installed a-gh 1.0-1
  ghpkg aur-ignore
  [[ -x $hook ]]
  run ghpkg aur-ignore remove
  [[ $status -eq 0 ]]
  cmp "$GHPKG_PACMAN_CONF" "$BATS_TEST_TMPDIR/original"
  [[ ! -e $hook ]]
  run ghpkg aur-ignore remove
  [[ $output == *"has no IgnorePkg line from ghpkg"* ]]
}

@test "with no package installed, the line goes" {
  make_pkgbuild a-gh me/a 1.0
  installed a-gh 1.0-1
  ghpkg aur-ignore
  : >"$GHPKG_TEST_DB/installed"
  run ghpkg aur-ignore
  [[ $status -eq 0 && $output == *"No ghpkg package is installed"* ]]
  cmp "$GHPKG_PACMAN_CONF" "$BATS_TEST_TMPDIR/original"
}

@test "a change without sudo or a terminal stops before writing" {
  make_pkgbuild a-gh me/a 1.0
  installed a-gh 1.0-1
  unset GHPKG_TEST_SUDO
  run ghpkg aur-ignore </dev/null
  [[ $status -eq 1 && $output == *"Run 'ghpkg aur-ignore' in a terminal"* ]]
  cmp "$GHPKG_PACMAN_CONF" "$BATS_TEST_TMPDIR/original"
}

@test "on Omarchy it installs the hook that writes the line again after omarchy refresh pacman" {
  make_pkgbuild a-gh me/a 1.0
  installed a-gh 1.0-1
  run ghpkg aur-ignore
  cmp "$hook" "$REPO_DIR/integrations/omarchy/ghpkg-aur-ignore.hook"
  [[ $output == *"Installed $hook"* ]]
  grep -qx 'ghpkg aur-ignore' "$hook"

  # omarchy refresh pacman puts its own pacman.conf back; the hook restores the line.
  cp "$BATS_TEST_TMPDIR/original" "$GHPKG_PACMAN_CONF"
  PATH=$REPO_DIR/bin:$PATH run bash "$hook"
  [[ $status -eq 0 && $(ignored) == 'IgnorePkg = a-gh' ]]
  [[ $output != *"Installed"* ]]
}

@test "update says when the list is out of date" {
  make_pkgbuild a-gh me/a 1.0
  installed a-gh 1.0-1
  ghpkg aur-ignore
  make_pkgbuild app-gh me/app 1.0
  serve_release me/app v1.0 app-gh-1.0.pkg.tar.zst cafe01
  run ghpkg update app-gh
  [[ $status -eq 0 && $output == *"out of date. Update it with: ghpkg aur-ignore"* ]]

  ghpkg aur-ignore
  installed app-gh 1.0-1
  serve_release me/app v1.1 app-gh-1.1.pkg.tar.zst cafe02
  run ghpkg update app-gh
  [[ $status -eq 0 && $output != *"ghpkg aur-ignore"* ]]
}

@test "uninstalling with remove, even keeping the PKGBUILD, says the list is out of date" {
  make_pkgbuild a-gh me/a 1.0
  make_pkgbuild b-gh me/b 1.0
  installed a-gh 1.0-1
  installed b-gh 1.0-1
  ghpkg aur-ignore
  run ghpkg remove b-gh </dev/null
  [[ $status -eq 0 && $output == *"Kept"* && $output == *"Update it with: ghpkg aur-ignore"* ]]
  ghpkg aur-ignore
  [[ $(ignored) == 'IgnorePkg = a-gh' ]]
}

@test "anything else is refused with the usage line" {
  run ghpkg aur-ignore list
  [[ $status -eq 1 && $output == *"usage: ghpkg aur-ignore [remove]"* ]]
}
