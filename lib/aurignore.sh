# shellcheck shell=bash
# aur-ignore: lists every installed ghpkg package in pacman.conf's IgnorePkg, so AUR
# helpers such as yay leave them out of their update checks (and stop listing
# them as "Packages not in AUR"). ghpkg itself is unaffected: it installs with
# pacman -U, which doesn't read IgnorePkg.

GHPKG_PACMAN_CONF=${GHPKG_PACMAN_CONF:-/etc/pacman.conf}

# The comment that marks ghpkg's line. The IgnorePkg line follows it.
AUR_IGNORE_MARK='# Added by `ghpkg aur-ignore`: AUR helpers skip these ghpkg packages. Run it again after installing or removing one.'

omarchy_refresh_hook_dir() { echo "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/hooks/pre-refresh-pacman.d"; }

# The IgnorePkg line for the installed packages in $GHPKG_ROOT, or nothing
# when none is installed. A PKGBUILD that isn't installed has nothing for an
# AUR helper to check.
aur_ignore_line() {
  local pkg pkgs=()
  for pkg in $(all_pkgs); do
    pacman -Q "$pkg" &>/dev/null && pkgs+=("$pkg")
  done
  (( ${#pkgs[@]} == 0 )) || echo "IgnorePkg = ${pkgs[*]}"
}

# pacman.conf without ghpkg's lines, then with $1 (if any) right after [options].
aur_ignore_render() {
  awk -v mark="$AUR_IGNORE_MARK" -v line="$1" '
    skip { skip = 0; if ($0 ~ /^IgnorePkg[[:space:]]*=/) next }
    $0 == mark { skip = 1; next }
    { print }
    !done && $0 ~ /^\[options\][[:space:]]*$/ { if (line != "") { print mark; print line }; done = 1 }
  ' "$GHPKG_PACMAN_CONF"
}

# Writes the rendered pacman.conf in place when it differs, through a file
# next to it, so pacman never reads a half-written one.
aur_ignore_write() {
  local line=$1 tmp
  tmp=$(mktemp)
  aur_ignore_render "$line" >"$tmp"
  if cmp -s "$tmp" "$GHPKG_PACMAN_CONF"; then
    rm -f "$tmp"
    return 1
  fi
  require_sudo_terminal "aur-ignore${2:+ $2}"
  sudo install -m644 "$tmp" "$GHPKG_PACMAN_CONF.ghpkg-new" &&
    sudo mv -f "$GHPKG_PACMAN_CONF.ghpkg-new" "$GHPKG_PACMAN_CONF" ||
    { rm -f "$tmp"; die "couldn't write $GHPKG_PACMAN_CONF"; }
  rm -f "$tmp"
}

aur_ignore() {
  local line dir src=$GHPKG_SHARE/integrations/omarchy name=ghpkg-aur-ignore.hook
  [[ -f $GHPKG_PACMAN_CONF ]] || die "can't find $GHPKG_PACMAN_CONF"
  grep -q '^\[options\]' "$GHPKG_PACMAN_CONF" || die "$GHPKG_PACMAN_CONF has no [options] section"
  dir=$(omarchy_refresh_hook_dir)

  case ${1:-} in
    '')
      line=$(aur_ignore_line)
      if [[ -z $line ]]; then
        aur_ignore_write "" || true
        echo "No ghpkg package is installed, so $GHPKG_PACMAN_CONF ignores none."
      elif aur_ignore_write "$line"; then
        echo "Updated $GHPKG_PACMAN_CONF: ${line#IgnorePkg = }"
      else
        echo "$GHPKG_PACMAN_CONF already ignores every installed ghpkg package: ${line#IgnorePkg = }"
      fi
      # omarchy refresh pacman replaces pacman.conf; this hook writes the line again.
      if is_omarchy && [[ -f $src/$name ]] && ! cmp -s "$src/$name" "$dir/$name"; then
        mkdir -p "$dir"
        install -m755 "$src/$name" "$dir/$name"
        echo "Installed $dir/$name: 'omarchy refresh pacman' rewrites $GHPKG_PACMAN_CONF, and this puts the list back."
      fi
      ;;
    remove)
      if aur_ignore_write "" remove; then
        echo "Removed ghpkg's IgnorePkg line from $GHPKG_PACMAN_CONF."
      else
        echo "$GHPKG_PACMAN_CONF has no IgnorePkg line from ghpkg."
      fi
      [[ -f $dir/$name ]] && { rm "$dir/$name"; echo "Removed $dir/$name"; }
      return 0
      ;;
    *) die "usage: ghpkg aur-ignore [remove]" ;;
  esac
}

# After installing or uninstalling a package: if pacman.conf has ghpkg's
# line and it no longer matches the packages, say how to bring it up to date.
aur_ignore_hint() {
  [[ -r $GHPKG_PACMAN_CONF ]] && grep -qxF "$AUR_IGNORE_MARK" "$GHPKG_PACMAN_CONF" || return 0
  local want have
  want=$(aur_ignore_line)
  have=$(grep -A1 -xF "$AUR_IGNORE_MARK" "$GHPKG_PACMAN_CONF" | sed -n 2p)
  [[ $want == "$have" ]] || echo "Your AUR helper's skip list in $GHPKG_PACMAN_CONF is out of date. Update it with: ghpkg aur-ignore"
}
