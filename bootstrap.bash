# Sourced by juliet-bootstrap after this extension loads. extension-setup runs
# last, as the `extension` category (juliet-bootstrap --enable=extension).

# is-gentoo joined Juliet's stable helpers with Gentoo support; define it when
# running under an older Juliet that predates it.
declare -F is-gentoo > /dev/null || is-gentoo() { [ -f /etc/gentoo-release ]; }

extension-setup() {
  setup-kyle-hey
  setup-kyle-plugin-skills
  setup-kyle-sol-fork
  setup-kyle-sol
  setup-kyle-flipper-udev
  setup-kyle-zen-profile
  setup-kyle-1password-browsers
  setup-kyle-1password-group
  setup-kyle-undms
  setup-kyle-coredump-limits
  setup-kyle-crash-purge
  setup-kyle-duet-webapp
  setup-kyle-steam-flatpak
  setup-kyle-zen-desktop
  setup-kyle-orb
}

# The HEY CLI ships an agent skill, and the skill is the reason this step
# exists: `hey skill install` copies its SKILL.md to ~/.agents/skills/hey —
# the shared root that opencode and Codex read directly — and links
# ~/.claude/skills/hey for Claude Code, so one install covers all three
# harnesses. The binary is a Brewfile cask on macOS (brew also links the shell
# completions); Fedora has no repo for it, so the vendor installer drops a
# checksum- and signature-verified binary into ~/.local/bin. Nothing here is
# stowed: hey owns its own files (the skill carries a `managed by hey-cli`
# marker and is versioned, so re-running refreshes it after a `hey upgrade`).
setup-kyle-hey() {
  # Resolve first: on Fedora the vendor installer drops the binary in
  # ~/.local/bin, which fish puts on PATH (env.fish) but a bash bootstrap that
  # predates that setup may not have yet.
  local hey_bin
  hey_bin=$(command -v hey 2> /dev/null || true)
  [[ -z "$hey_bin" && -x "$HOME/.local/bin/hey" ]] && hey_bin="$HOME/.local/bin/hey"

  # macOS installs hey from the Brewfile; Fedora has no repo for it, so the
  # vendor installer supplies a checksum- and signature-verified binary (the
  # same shape as setup-poetry).
  if [[ -z "$hey_bin" ]] && ! is-macos; then
    spin "Installing hey CLI..." sh -c 'curl -fsSL https://hey.com/install-cli | bash' \
      || bootstrap_error "Failed to install hey" \
        "Retry manually: curl -fsSL https://hey.com/install-cli | bash"
    hey_bin="$HOME/.local/bin/hey"
  fi

  # A selective run that skipped the packages step (macOS) gets a hint rather
  # than a silently missing skill.
  if [[ ! -x "$hey_bin" ]]; then
    warn "hey CLI not found — skipping the HEY agent skill."
    if is-macos; then
      warn "Install it with: brew install --cask basecamp/tap/hey"
      warn "(If brew bundle printed \"Using hey\", a stale hey-desktop cask is shadowing it — brew uninstall --cask hey-desktop first.)"
    else
      warn "Install it with: juliet-bootstrap --enable=extension"
    fi
    return
  fi

  # Homebrew's cask registers the completions system-wide on macOS; the Fedora
  # installer registers them nowhere. hey only rewrites files carrying its own
  # `managed by hey-cli` marker, but compare first anyway (minus that marker
  # line, which install adds) so a current file reads as skipped, not "done". For fish the file lands in
  # Juliet's stowed completions dir, where it is gitignored (hey-cli owns it).
  local completion_file=""
  case "$(basename "${SHELL:-}")" in
    fish) completion_file="$HOME/.config/fish/completions/hey.fish" ;;
    bash) completion_file="$HOME/.local/share/bash-completion/completions/hey" ;;
  esac
  if ! is-macos && [[ -n "$completion_file" ]] \
    && [[ -f "$completion_file" ]] \
    && cmp -s <("$hey_bin" shell-completion generate "$(basename "$SHELL")" 2> /dev/null) \
      <(grep -v '^# managed by hey-cli' "$completion_file"); then
    skip "hey shell completions (up to date)"
  elif ! is-macos; then
    spin "Installing hey shell completions..." "$hey_bin" shell-completion install \
      || bootstrap_error "Failed to install hey shell completions" \
        "Run manually: hey shell-completion install"
  fi

  # `hey skill` prints the SKILL.md embedded in this binary; install copies it to
  # ~/.agents/skills/hey and links ~/.claude/skills/hey to it.
  if "$hey_bin" skill 2> /dev/null | cmp -s - "$HOME/.agents/skills/hey/SKILL.md" \
    && [[ -L "$HOME/.claude/skills/hey" ]]; then
    skip "HEY agent skill (up to date)"
    return
  fi
  spin "Installing the HEY agent skill..." "$hey_bin" skill install \
    || bootstrap_error "Failed to install the HEY agent skill" \
      "Run manually: hey skill install"
}

# True when a link target is inside either avegancafe marketplace's plugin cache.
_kyle_plugin_link_ours() {
  [[ $1 == "$2/avegancafe-marketplace/"* || $1 == "$2/avegancafe-private-marketplace/"* ]]
}

# The avegancafe-marketplace and avegancafe-private-marketplace plugins
# (enabled in claude/settings.json) ship skills that only Claude Code sees: it
# loads them from the plugin cache, which other harnesses (Raycast AI, opencode,
# Codex) never look in. This step links
# each skill of every enabled, installed avegancafe plugin into
# ~/.agents/skills, the shared root those harnesses read. Not ~/.claude/skills:
# Claude Code already loads these as plugin skills (`avegancafe:slurp`), so a
# second copy there would list every one twice.
#
# Links point at the installed version's cache dir, so a plugin update leaves
# them on the old version (still on disk) until the next run re-points them.
# Only links into those two marketplaces' caches count as this step's: a real
# skill folder with the same name is left alone with a warning, and links whose
# skill or plugin has gone are removed. Claude Code installs enabled plugins
# on its first launch, so a fresh machine needs it opened once, then a re-run.
setup-kyle-plugin-skills() {
  local settings="$HOME/.claude/settings.json"
  local installed="$HOME/.claude/plugins/installed_plugins.json"
  local cache_root="$HOME/.claude/plugins/cache"
  local dest="$HOME/.agents/skills"

  if ! command -v jq > /dev/null 2>&1; then
    warn "jq not found — skipping avegancafe plugin skills."
    return
  fi
  if [[ ! -f "$settings" || ! -f "$installed" ]]; then
    skip "avegancafe plugin skills (open Claude Code once to install its plugins, then run juliet-bootstrap --enable=extension)"
    return
  fi

  # One "name<TAB>dir" line per skill to link.
  local wanted="" plugin path skill
  while IFS=$'\t' read -r plugin path; do
    if [[ -z "$path" || ! -d "$path" ]]; then
      warn "$plugin is enabled but not installed — open Claude Code, then run juliet-bootstrap --enable=extension"
      continue
    fi
    for skill in "$path"/skills/*/; do
      [[ -f "$skill/SKILL.md" ]] || continue
      skill="${skill%/}"
      wanted+="$(basename "$skill")"$'\t'"$skill"$'\n'
    done
  done < <(jq -r --slurpfile inst "$installed" '
    (.enabledPlugins // {}) | to_entries[]
    | select(.value == true and (.key | endswith("@avegancafe-marketplace") or endswith("@avegancafe-private-marketplace")))
    | "\(.key)\t\((($inst[0].plugins[.key] // [])[0].installPath) // "")"' "$settings")

  mkdir -p "$dest"
  local changed=0 name target link
  while IFS=$'\t' read -r name target; do
    [[ -n "$name" ]] || continue
    link="$dest/$name"
    if [[ -L "$link" && "$(readlink "$link")" == "$target" ]]; then
      continue
    elif [[ -L "$link" ]] && _kyle_plugin_link_ours "$(readlink "$link")" "$cache_root" || [[ ! -e "$link" && ! -L "$link" ]]; then
      ln -sfn "$target" "$link" && changed=$((changed + 1))
    else
      warn "$link already exists and isn't an avegancafe plugin link — leaving it; remove it to link the plugin's $name skill."
    fi
  done <<< "$wanted"

  # Drop this step's links whose skill is no longer wanted (or no longer exists).
  for link in "$dest"/*; do
    [[ -L "$link" ]] && _kyle_plugin_link_ours "$(readlink "$link")" "$cache_root" || continue
    if ! grep -q "^$(basename "$link")"$'\t' <<< "$wanted"; then
      rm "$link" && changed=$((changed + 1))
    fi
  done

  if ((changed)); then
    notice "Linked avegancafe plugin skills into $dest ($changed changed)"
  else
    skip "avegancafe plugin skills (up to date)"
  fi
}

# Sol is installed by setup-kyle-sol-fork below. Its portable settings
# live in ~/.config/sol/config.json (runtime state is in state.json beside it),
# but Sol rewrites config.json atomically on every settings change, which would
# replace a stow symlink — so this step merges a tracked seed into it instead.
# The seed's shortcuts map is complete, because Sol uses it in place of its
# defaults rather than on top of them. Its `theme` ("bamboo", a preset in the
# fork; upstream Sol ignores and keeps it) is only a default: a preset name
# already there, picked in Sol's Settings > Theme (including "system"), wins.
# A theme object is replaced, since only an older seed wrote one. Sol reads config.json
# only at launch and rewrites it while running, so when the merge would change
# something and Sol is running, the step quits Sol, merges against its final
# save, and relaunches it. It runs after setup-kyle-sol-fork so it merges against
# the installed app. SOL_CONFIG_DIR overrides the dir (for testing against a
# copy; it also skips the quit/relaunch).
setup-kyle-sol() {
  if ! is-macos; then
    return
  fi
  local dir="${SOL_CONFIG_DIR:-$HOME/.config/sol}"
  local seed="$EXTENSION_DIR/sol/config.seed.json"
  if ! command -v jq > /dev/null 2>&1; then
    warn "jq not found — skipping Sol settings."
    return
  fi

  mkdir -p "$dir"
  [[ -f "$dir/config.json" ]] || echo '{}' > "$dir/config.json"
  local out
  if ! out=$(kyle-sol-merge "$dir/config.json" "$seed"); then
    return
  fi
  if [[ "$out" == "$(jq . "$dir/config.json")" ]]; then
    skip "Sol settings (up to date)"
    return
  fi

  substep "Configuring Sol..."
  local relaunch=0
  if [[ -z "${SOL_CONFIG_DIR:-}" ]] && pgrep -x sol > /dev/null 2>&1; then
    osascript -e "tell application id \"$KYLE_SOL_BUNDLE_ID\" to quit" &> /dev/null
    local _
    for _ in $(seq 1 20); do
      pgrep -x sol > /dev/null 2>&1 || break
      sleep 0.5
    done
    if pgrep -x sol > /dev/null 2>&1; then
      warn "Sol didn't quit — skipping Sol settings; quit it and run juliet-bootstrap --enable=extension"
      return
    fi
    relaunch=1
    # Re-merge against whatever Sol saved on its way out.
    if ! out=$(kyle-sol-merge "$dir/config.json" "$seed"); then
      open -g /Applications/Sol.app
      return
    fi
  fi
  printf '%s\n' "$out" > "$dir/config.json"
  notice "Updated Sol settings"
  if ((relaunch)); then
    open -g /Applications/Sol.app
  fi
}

# Prints config.json with the seed merged in (shallow), or reports and fails.
# A theme preset name already in config.json (picked in Sol) is kept.
kyle-sol-merge() {
  if ! jq --slurpfile seed "$2" \
    '(.theme | if type == "string" then . else null end) as $picked
     | . + $seed[0] | if $picked then .theme = $picked else . end' "$1"; then
    bootstrap_error "Failed to update Sol settings" "Check $1 is valid JSON, then re-run juliet-bootstrap --enable=extension"
    return 1
  fi
}

# Sol: Kyle's fork (avegancafe/sol, which adds theme support) on the Macs
# kyle-sol-fork-host picks (named juliet or noelle, or containing kyle,
# ignoring case); any other Mac gets the upstream `sol` cask. Each fork release
# is built and published by hand on a Mac (scripts/fork-release-local.sh in
# the fork; GitHub's macOS runners don't pick up its jobs), as Sol.zip on the
# latest release, and this step installs that. It converges on the release
# tag: a rerun skips while KYLE_SOL_STAMP matches the latest tag and the
# installed app is the fork's. Stays here rather than in Juliet while the fork
# is Kyle's taste (juliet-7hh.4).
#
# The release is built and signed by hand (avegancafe/sol
# scripts/fork-release-local.sh) with a self-signed certificate (no Developer
# ID, not notarized). Its designated requirement is the bundle id plus that
# certificate's leaf hash, so Sol's Accessibility/Calendar grants survive
# updates. Older releases were ad-hoc, whose identity is the code hash, so the
# first certificate-signed install needs those grants re-added once in
# System Settings > Privacy & Security.
KYLE_SOL_REPO="avegancafe/sol"
KYLE_SOL_BUNDLE_ID="com.ospfranco.sol"
# CN of the fork's signing certificate (avegancafe/sol: AGENTS.md,
# scripts/fork-release-local.sh setup-cert).
KYLE_SOL_CERT_CN="Sol Fork Signing (avegancafe)"
KYLE_SOL_STAMP="${XDG_STATE_HOME:-$HOME/.local/state}/juliet/sol-fork-release"

# Pass a name to test it instead of this Mac's. bash 3.2-safe (no ${x,,}).
kyle-sol-fork-host() {
  local name=${1:-$(scutil --get ComputerName 2> /dev/null)}
  name=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
  case "$name" in
    juliet | noelle | *kyle*) return 0 ;;
    *) return 1 ;;
  esac
}

# The latest release's tag, from the /releases/latest redirect (no API token,
# no rate limit, no jq).
kyle-sol-latest-tag() {
  curl -fsSI "https://github.com/$KYLE_SOL_REPO/releases/latest" \
    | tr -d '\r' | sed -n 's|^[Ll]ocation: .*/releases/tag/||p' | tail -1
}

# True when the app at $1 is the fork rather than upstream's Developer ID build:
# signed with the fork's self-signed certificate (releases since that change),
# or ad-hoc (older releases). The certificate is untrusted, so codesign -dv
# prints no Authority; match its CN with a requirement instead. Matching the
# CN rather than the hash survives a certificate rotation; this only decides
# whether to reinstall, and the download itself is checked against its sha256.
kyle-sol-is-fork() {
  [[ -d "$1" ]] || return 1
  codesign --verify -R="certificate leaf[subject.CN] = \"$KYLE_SOL_CERT_CN\"" "$1" 2> /dev/null \
    || codesign -dv "$1" 2>&1 | grep -q '^Signature=adhoc'
}

setup-kyle-sol-fork() {
  is-macos || return 0

  if ! kyle-sol-fork-host; then
    if brew list --cask sol &> /dev/null; then
      skip "Sol (upstream cask installed)"
    else
      spin "Installing Sol..." brew install -q --cask sol \
        || bootstrap_error "Failed to install Sol" "Retry manually: brew install --cask sol"
    fi
    return
  fi

  substep "Checking Sol fork..."
  local app=/Applications/Sol.app tag
  tag=$(kyle-sol-latest-tag)
  if [[ -z "$tag" ]]; then
    if kyle-sol-is-fork "$app"; then
      warn "Couldn't look up the latest $KYLE_SOL_REPO release; keeping the installed Sol."
    else
      bootstrap_error "Couldn't look up the latest $KYLE_SOL_REPO release" \
        "Check https://github.com/$KYLE_SOL_REPO/releases, then rerun: juliet-bootstrap --enable=extension"
    fi
    return
  fi
  if kyle-sol-is-fork "$app" && [[ "$(cat "$KYLE_SOL_STAMP" 2> /dev/null)" == "$tag" ]]; then
    skip "Sol fork (release $tag)"
    return
  fi

  local tmp
  tmp=$(mktemp -d) || return
  local base="https://github.com/$KYLE_SOL_REPO/releases/download/$tag"
  if ! spin "Downloading Sol $tag..." curl -fsSL -o "$tmp/Sol.zip" "$base/Sol.zip" \
    || ! curl -fsSL -o "$tmp/Sol.zip.sha256" "$base/Sol.zip.sha256" \
    || ! (cd "$tmp" && shasum -a 256 -c -s Sol.zip.sha256) \
    || ! ditto -x -k "$tmp/Sol.zip" "$tmp/out"; then
    bootstrap_error "Failed to download Sol $tag" "Release: https://github.com/$KYLE_SOL_REPO/releases/tag/$tag" \
      "Then rerun: juliet-bootstrap --enable=extension"
    rm -rf "$tmp"
    return
  fi
  local new="$tmp/out/Sol.app"
  if [[ "$(defaults read "$new/Contents/Info" CFBundleIdentifier 2> /dev/null)" != "$KYLE_SOL_BUNDLE_ID" ]] \
    || ! codesign --verify --deep --strict "$new" 2> /dev/null; then
    bootstrap_error "Sol $tag isn't a validly signed $KYLE_SOL_BUNDLE_ID app" \
      "Release: https://github.com/$KYLE_SOL_REPO/releases/tag/$tag"
    rm -rf "$tmp"
    return
  fi
  # curl doesn't set the quarantine flag, but clear it in case anything did:
  # Gatekeeper refuses to open a quarantined app that isn't notarized.
  xattr -dr com.apple.quarantine "$new" 2> /dev/null

  # The upstream cask and Sparkle would both replace the fork with upstream.
  if brew list --cask sol &> /dev/null; then
    substep "Removing the upstream sol cask..."
    brew uninstall -q --cask sol \
      || warn "Couldn't uninstall the sol cask; run: brew uninstall --cask sol"
  fi
  defaults write "$KYLE_SOL_BUNDLE_ID" SUEnableAutomaticChecks -bool false
  defaults write "$KYLE_SOL_BUNDLE_ID" SUAutomaticallyUpdate -bool false

  substep "Installing Sol $tag..."
  osascript -e "tell application id \"$KYLE_SOL_BUNDLE_ID\" to quit" &> /dev/null
  if ! { rm -rf "$app" && ditto "$new" "$app"; }; then
    bootstrap_error "Failed to install Sol into /Applications" \
      "Copy it manually: ditto '$new' '$app'"
    return
  fi
  rm -rf "$tmp"
  mkdir -p "$(dirname "$KYLE_SOL_STAMP")" && printf '%s\n' "$tag" > "$KYLE_SOL_STAMP"
  notice "Installed Sol $tag (re-grant its Accessibility/Calendar access if macOS asks)"
  open -g "$app"
}

# Flipper Zero serial access for ufbt / qFlipper (Fedora). /dev/ttyACM* is
# root:dialout 0660 and kyle isn't in dialout; a uaccess udev rule grants the
# active seat user an ACL instead, scoped to just the Flipper (serial + DFU).
# macOS needs nothing. Reloading + triggering applies it to a plugged-in
# Flipper; a replug also works.
setup-kyle-flipper-udev() {
  is-macos && return 0

  local src="$EXTENSION_DIR/etc/udev/42-flipperzero.rules"
  local dest=/etc/udev/rules.d/42-flipperzero.rules
  if cmp -s "$src" "$dest"; then
    skip "Flipper Zero udev rule (up to date)"
    return
  fi

  substep "Installing Flipper Zero udev rule..."
  if ! sudo install -D -m 644 "$src" "$dest"; then
    bootstrap_error "Failed to install $dest" \
      "Copy it manually: sudo install -D -m 644 $src $dest"
    return
  fi
  if sudo udevadm control --reload-rules \
    && sudo udevadm trigger --subsystem-match=tty --subsystem-match=usb; then
    notice "Replug the Flipper if it still can't be opened"
  else
    bootstrap_error "Failed to reload udev rules" \
      "Run: sudo udevadm control --reload-rules, then replug the Flipper"
  fi
}

# Zen moved from the Flathub Flatpak to the COPR build (see DNFfile). The
# Flatpak kept its profiles in ~/.var/app/app.zen_browser.zen/.zen, and the
# native build reads ~/.zen, so copy them over once. Copy, never move: the
# Flatpak's data stays until it's uninstalled by hand. Zen must be closed so
# the copy isn't taken mid-write.
setup-kyle-zen-profile() {
  is-fedora || return 0

  local src="$HOME/.var/app/app.zen_browser.zen/.zen"
  local dest="$HOME/.zen"
  if [[ -e "$dest" ]]; then
    skip "Zen profile (~/.zen exists)"
    return
  fi
  if [[ ! -d "$src" ]]; then
    skip "Zen profile (no Flatpak profile to copy)"
    return
  fi
  if pgrep -x zen >/dev/null || pgrep -x zen-bin >/dev/null; then
    warn "Zen is running: quit it, then re-run juliet-bootstrap --enable=extension to copy its Flatpak profile to ~/.zen"
    return
  fi

  substep "Copying Zen's Flatpak profile to ~/.zen..."
  if ! cp -a "$src" "$dest"; then
    rm -rf "$dest"
    bootstrap_error "Failed to copy $src to $dest" \
      "Quit Zen and copy it manually: cp -a $src $dest"
    return
  fi
  notice "If Zen opens a blank profile, pick your old one in about:profiles"
}

# 1Password for Linux only lets its browser extension use the desktop app
# (unlock with fingerprint/system auth) from browsers it recognizes; Zen isn't
# one, so it goes in this allowlist. 1Password wants the file owned by root,
# and checks it each time a browser connects (no restart needed).
setup-kyle-1password-browsers() {
  is-macos && return 0

  local src="$EXTENSION_DIR/etc/1password/custom_allowed_browsers"
  local dest=/etc/1password/custom_allowed_browsers
  if cmp -s "$src" "$dest" \
    && [[ "$(stat -c '%U:%G %a' "$dest")" == "root:root 755" ]]; then
    skip "1Password browser allowlist (up to date)"
    return
  fi

  substep "Installing 1Password browser allowlist..."
  if ! sudo install -D -o root -g root -m 755 "$src" "$dest"; then
    bootstrap_error "Failed to install $dest" \
      "Copy it manually: sudo install -D -o root -g root -m 755 $src $dest"
    return
  fi
  notice "Restart Zen if its 1Password extension still asks for your password"
}

# ::guru's 1password ebuild gates browser integration, CLI unlock (`op`
# through the app) and the SSH agent on the onepassword group: its polkit
# policy names that group as owner, and 1Password-BrowserSupport is setgid
# to it. Fedora's RPM writes your user into the policy itself, so this is
# Gentoo-only. The unlock prompt is polkit auth_self (your own password,
# through Juliet's polkit agent), not an admin action, so the wheel rule
# doesn't come into it.
setup-kyle-1password-group() {
  is-gentoo || return 0
  local user
  user=$(id -un)
  if ! getent group onepassword > /dev/null; then
    skip "1Password group (1Password not installed yet)"
    return
  fi
  if id -nG "$user" | tr ' ' '\n' | grep -qx onepassword; then
    skip "1Password group (already a member)"
    return
  fi
  substep "Adding $user to the onepassword group..."
  if ! sudo usermod -aG onepassword "$user"; then
    bootstrap_error "Failed to add $user to the onepassword group" \
      "Run: sudo usermod -aG onepassword $user"
    return
  fi
  notice "Log out and back in so 1Password's browser integration and CLI unlock see the new group"
}

# DankMaterialShell (dms) was this machine's niri shell before noctalia, and it
# does not step aside quietly: its user unit is enabled independently of niri's
# spawn-at-startup, and it claims the org.freedesktop.Notifications bus name, so
# leaving it installed means two bars and dms owning notifications. Retire it
# once noctalia (Juliet's shell) is installed.
setup-kyle-undms() {
  is-fedora || return 0

  if ! rpm -q dms &> /dev/null \
    && ! compgen -G "$HOME/.config/systemd/user/*.wants/dms.service" > /dev/null; then
    skip "dms already removed"
    return
  fi

  # Never retire the old shell unless the replacement is actually installed,
  # or a half-bootstrapped machine logs in to a bare compositor.
  if ! rpm -q noctalia &> /dev/null; then
    warn "Keeping dms: noctalia is not installed yet (run the packages step first)."
    return
  fi

  # The unit was enabled by hand via `systemctl --user add-wants niri.service
  # dms.service`, which drops a symlink into niri.service.wants, not the
  # graphical-session.target.wants that [Install] declares. Clear the wants
  # dirs explicitly rather than relying on `disable` to find it.
  if [[ "$(systemctl --user is-enabled dms.service 2> /dev/null)" == enabled ]]; then
    substep "Disabling the dms user service (noctalia is the niri shell)..."
    systemctl --user disable dms.service &> /dev/null \
      || warn "Could not disable dms.service: check systemctl --user status dms.service"
  fi
  rm -f "$HOME"/.config/systemd/user/*.wants/dms.service
  systemctl --user daemon-reload &> /dev/null || true

  if rpm -q dms &> /dev/null; then
    substep "Removing dms (DankMaterialShell)..."
    # cava came in as a dms dependency, but Juliet's DNFfile declares it
    # (noctalia's audio visualizer), so dnf keeps it.
    sudo dnf remove -y dms \
      || bootstrap_error "Failed to remove dms" \
        "Inspect the transaction manually: sudo dnf remove --assumeno dms"
  fi

  if pgrep -x dms &> /dev/null; then
    notice "dms is still running in this session; it goes away at logout (or: systemctl --user stop dms.service)."
  fi
  if [[ -d "$HOME/.config/DankMaterialShell" ]]; then
    notice "Leftover dms config at ~/.config/DankMaterialShell: remove it by hand if you're done with dms."
  fi
}

# Cap how much disk systemd-coredump may use. The drkonqi crash loop (left
# over from the KDE spin) wrote 4.1GB of cores over ten days without anything
# noticing; the stock default (10% of the filesystem) is far too generous to
# act as a warning sign. The caps are in etc/coredump/kyle.conf.
setup-kyle-coredump-limits() {
  is-macos && return 0

  local src="$EXTENSION_DIR/etc/coredump/kyle.conf"
  local dest=/etc/systemd/coredump.conf.d/kyle.conf
  # Juliet used to install the same caps under its own name.
  local old=/etc/systemd/coredump.conf.d/juliet.conf
  if cmp -s "$src" "$dest" && [[ ! -e "$old" ]]; then
    skip "systemd-coredump caps (up to date)"
    return
  fi

  substep "Capping systemd-coredump disk usage..."
  if ! sudo install -D -m 644 "$src" "$dest"; then
    bootstrap_error "Failed to install $dest" \
      "Copy it manually: sudo install -D -m 644 $src $dest"
    return
  fi
  if [[ -e "$old" ]]; then
    sudo rm -f "$old" || warn "Could not remove the old $old"
  fi
}

# How long crash evidence is worth keeping: long enough to debug something
# from "the other day", short enough that a crash loop can't hoard disk
# between bootstrap runs.
KYLE_CRASH_RETENTION_DAYS=7

# Age-based purge of crash data. setup-kyle-coredump-limits caps
# systemd-coredump's size, but nothing bounded abrt's spool: the drkonqi loop
# left 45 stale reports there. A retention window rather than a one-shot wipe,
# so it stays idempotent.
setup-kyle-crash-purge() {
  is-macos && return 0

  local stale=0 cores=0
  if [[ -d /var/spool/abrt ]]; then
    stale=$(sudo find /var/spool/abrt -mindepth 1 -maxdepth 1 -type d \
      -mtime +"$KYLE_CRASH_RETENTION_DAYS" 2> /dev/null | wc -l)
  fi
  if [[ -d /var/lib/systemd/coredump ]]; then
    cores=$(find /var/lib/systemd/coredump -type f \
      -mtime +"$KYLE_CRASH_RETENTION_DAYS" 2> /dev/null | wc -l)
  fi
  if (( stale == 0 && cores == 0 )); then
    skip "no crash data older than ${KYLE_CRASH_RETENTION_DAYS}d"
    return
  fi

  if (( stale > 0 )); then
    substep "Purging $stale abrt report(s) older than ${KYLE_CRASH_RETENTION_DAYS}d..."
    sudo find /var/spool/abrt -mindepth 1 -maxdepth 1 -type d \
      -mtime +"$KYLE_CRASH_RETENTION_DAYS" -exec rm -rf {} + \
      || bootstrap_error "Failed to purge the stale abrt spool" \
        "Inspect it manually: sudo du -sh /var/spool/abrt/*"
  fi
  # coredumpctl has no age-based vacuum of its own, so go by the files.
  if (( cores > 0 )); then
    substep "Purging $cores core dump(s) older than ${KYLE_CRASH_RETENTION_DAYS}d..."
    sudo find /var/lib/systemd/coredump -type f \
      -mtime +"$KYLE_CRASH_RETENTION_DAYS" -delete \
      || bootstrap_error "Failed to purge old core dumps" \
        "Inspect them manually: coredumpctl list"
  fi
}

# Claude Duet has no Linux app, so it runs as a GNOME Web (Epiphany Flatpak)
# web app: its own window, and links to other sites open in the default
# browser (Zen). GNOME Web's "Install Site as Web Application" fails on niri
# (the portal install step errors), so this step builds the same thing by
# hand: a profile dir with the `.app` web-app marker and icon, plus the
# launcher in the folder the portal would have written to, which is also
# where GNOME Web looks for it. Sign in to claude.ai once in the new window.
setup-kyle-duet-webapp() {
  is-macos && return 0

  local id=org.gnome.Epiphany.WebApp_claudeduet
  local profile="$HOME/.var/app/org.gnome.Epiphany/data/$id"
  local launcher="$HOME/.local/share/xdg-desktop-portal/applications/$id.desktop"
  local icon="$EXTENSION_DIR/etc/claude-duet/icon.png"
  # The portal folder isn't on XDG_DATA_DIRS under niri, so app launchers
  # (fuzzel) only find the web app through this link.
  local menu_link="$HOME/.local/share/applications/$id.desktop"
  local old_link="$HOME/.local/share/applications/claude-duet.desktop"
  # Inside its sandbox GNOME Web is the only http handler, so it opens other
  # sites' links itself. Hiding that association sends them through the
  # portal to the system default browser (Zen).
  local sandbox_mimeapps="$HOME/.var/app/org.gnome.Epiphany/config/mimeapps.list"
  local wanted_mimeapps="[Removed Associations]
x-scheme-handler/http=org.gnome.Epiphany.desktop;
x-scheme-handler/https=org.gnome.Epiphany.desktop;
text/html=org.gnome.Epiphany.desktop;"
  # Duet opens links through JavaScript, which GNOME Web keeps in the app;
  # this script turns them into plain link clicks, which it sends to Zen.
  local user_js="$EXTENSION_DIR/etc/claude-duet/user-javascript.js"
  local js_schema="org.gnome.Epiphany.web:/org/gnome/epiphany/web-apps/$id/web/"
  # Hides GNOME Web's whole top bar (navigation, menus, window buttons), so
  # the Duet window is just the page. Other GTK apps are untouched.
  local gtk_css="$EXTENSION_DIR/etc/claude-duet/gtk.css"
  local sandbox_gtk_css="$HOME/.var/app/org.gnome.Epiphany/config/gtk-4.0/gtk.css"
  local wanted
  wanted="[Desktop Entry]
Type=Application
Name=Claude Duet
Comment=Claude Duet as a GNOME Web app (links to other sites open in the default browser)
Exec=flatpak run --command=epiphany org.gnome.Epiphany --application-mode --profile=$profile https://claude.ai/duet
Icon=$profile/app-icon.png
StartupNotify=true
StartupWMClass=$id
Categories=Network;Chat;
X-Flatpak=org.gnome.Epiphany"

  if [[ -f "$profile/.app" ]] && cmp -s "$icon" "$profile/app-icon.png" \
    && [[ "$(cat "$launcher" 2>/dev/null)" == "$wanted" ]] \
    && [[ "$(readlink "$menu_link")" == "$launcher" ]] \
    && [[ "$(cat "$sandbox_mimeapps" 2>/dev/null)" == "$wanted_mimeapps" ]] \
    && cmp -s "$user_js" "$profile/user-javascript.js" \
    && cmp -s "$gtk_css" "$sandbox_gtk_css" \
    && [[ "$(flatpak run --command=gsettings org.gnome.Epiphany get "$js_schema" enable-user-js 2>/dev/null)" == true ]] \
    && ! [[ -L "$old_link" && ! -e "$old_link" ]]; then
    skip "Claude Duet web app (up to date)"
    return
  fi

  substep "Setting up the Claude Duet web app..."
  if ! { mkdir -p "$profile" "$(dirname "$launcher")" \
    && touch "$profile/.app" \
    && cp "$icon" "$profile/app-icon.png" \
    && printf '%s\n' "$wanted" > "$launcher" \
    && mkdir -p "$(dirname "$menu_link")" \
    && ln -sfn "$launcher" "$menu_link" \
    && mkdir -p "$(dirname "$sandbox_mimeapps")" \
    && printf '%s\n' "$wanted_mimeapps" > "$sandbox_mimeapps" \
    && cp "$user_js" "$profile/user-javascript.js" \
    && flatpak run --command=gsettings org.gnome.Epiphany set "$js_schema" enable-user-js true \
    && mkdir -p "$(dirname "$sandbox_gtk_css")" \
    && cp "$gtk_css" "$sandbox_gtk_css"; }; then
    bootstrap_error "Failed to set up the Claude Duet web app" \
      "Check $profile and $launcher"
  fi
  # Remove the old Chromium launcher's link once its target is gone.
  if [[ -L "$old_link" && ! -e "$old_link" ]]; then
    rm -f "$old_link"
  fi
}

# Claude Orb (the avegancafe/tap/claude-orb cask in this Brewfile) only shows
# sessions once its orb-hook plugin feeds it Claude Code events. claude/settings.json
# declares the `orb` marketplace (GitHub avegancafe/claude-orb) and enables
# orb-hook@orb, but extraKnownMarketplaces never re-points a marketplace name
# that's already registered, and Claude Code doesn't install a plugin until it's
# opened. So this step makes the real registration match: it (re)adds `orb` from
# GitHub when it's missing or comes from somewhere else (a local dev checkout,
# say; re-link one afterwards with `claude plugin marketplace remove orb &&
# claude plugin marketplace add ~/workspace/claude-orb`, until the next run),
# then installs orb-hook@orb. Enabling is left to the generated settings.
# macOS only, like the app.
setup-kyle-orb() {
  is-macos || return 0

  if ! command -v claude > /dev/null 2>&1 || ! command -v jq > /dev/null 2>&1; then
    warn "claude or jq not found — skipping the Claude Orb hook plugin."
    return
  fi

  local repo=avegancafe/claude-orb plugin=orb-hook@orb
  local market plugins changed=0
  market=$(claude plugin marketplace list --json 2>/dev/null | jq -c '.[] | select(.name == "orb")')

  if [[ -n "$market" && "$(jq -r '"\(.source):\(.repo // .path // .url // "")"' <<< "$market")" != "github:$repo" ]]; then
    warn "Claude Orb's 'orb' marketplace comes from $(jq -r '.path // .url // .repo // .source' <<< "$market"); re-pointing it at GitHub $repo."
    spin "Removing the old orb marketplace..." claude plugin marketplace remove orb \
      || { bootstrap_error "Failed to remove the orb marketplace" "Run: claude plugin marketplace remove orb && claude plugin marketplace add $repo"; return; }
    market=""
  fi
  if [[ -z "$market" ]]; then
    spin "Adding the orb marketplace..." claude plugin marketplace add "$repo" \
      || { bootstrap_error "Failed to add the orb marketplace" "Run: claude plugin marketplace add $repo"; return; }
    changed=1
    # `marketplace add` rewrites the entry in ~/.claude/settings.json without
    # the layer's autoUpdate, which the next bootstrap flags as a hand edit.
    # Put it back so the file matches what Juliet generated.
    local settings="$HOME/.claude/settings.json" tmp
    if [[ -f "$settings" && ! -L "$settings" ]] \
      && jq -e '.extraKnownMarketplaces.orb and (.extraKnownMarketplaces.orb.autoUpdate != true)' "$settings" > /dev/null; then
      tmp=$(mktemp) && jq '.extraKnownMarketplaces.orb.autoUpdate = true' "$settings" > "$tmp" && mv "$tmp" "$settings"
    fi
  fi

  plugins=$(claude plugin list --json 2>/dev/null)
  if ! jq -e --arg p "$plugin" 'any(.[]; .id == $p and (.readFromFolder // "") == "")' <<< "$plugins" > /dev/null; then
    spin "Installing $plugin..." claude plugin install "$plugin" \
      || { bootstrap_error "Failed to install $plugin" "Run: claude plugin install $plugin"; return; }
    changed=1
  fi

  if ((changed)); then
    notice "Claude Orb hook plugin installed from GitHub (restart Claude Code sessions to load it)"
  else
    skip "Claude Orb hook plugin (up to date)"
  fi
}

# Steam on Gentoo comes from Flathub, not steam-overlay's steam-launcher. The
# launcher is a 32-bit client, so the ebuild needs abi_x86_32 on roughly sixty
# libraries (mesa, llvm, gtk, pipewire, ...), and each of those then builds
# from source instead of coming from the binhost. Fedora keeps the DNFfile's
# steam (RPM Fusion). The `steam` shim keeps niri-extension.kdl's autostart and
# muscle memory working on both.
setup-kyle-steam-flatpak() {
  is-gentoo || return 0
  local app=com.valvesoftware.Steam shim="$HOME/.local/bin/steam"
  local wanted="#!/bin/sh
# Written by juliet-kyle (setup-kyle-steam-flatpak): Steam is a Flatpak on Gentoo.
exec flatpak run $app \"\$@\""

  if ! command -v flatpak > /dev/null 2>&1; then
    warn "flatpak not found — skipping Steam. Run: juliet-bootstrap --enable=packages"
    return
  fi
  if flatpak info "$app" > /dev/null 2>&1 && [[ "$(cat "$shim" 2> /dev/null)" == "$wanted" ]]; then
    skip "Steam Flatpak (installed)"
    return
  fi
  # Through sudo, like Juliet's setup-flatpak on Gentoo: polkit's prompt would
  # be hidden under the spinner, and over SSH there's no agent to answer it.
  if ! flatpak info "$app" > /dev/null 2>&1; then
    if ! sudo -v; then
      bootstrap_error "sudo not authenticated — Steam not installed" \
        "Re-run: juliet-bootstrap --enable=extension"
      return
    fi
    spin "Installing Steam (Flatpak)..." sudo -n flatpak install -y flathub "$app" \
      || { bootstrap_error "Failed to install the Steam Flatpak" \
        "Retry manually: sudo flatpak install flathub $app"; return; }
  fi
  mkdir -p "$(dirname "$shim")" \
    && printf '%s\n' "$wanted" > "$shim" \
    && chmod 755 "$shim" \
    || bootstrap_error "Failed to write $shim"
}

# mimeapps.list (config/mimeapps.list) names zen-browser.desktop, the launcher
# Fedora's COPR build ships. ::guru's zen-bin installs /usr/bin/zen with a
# launcher under another name, so give Gentoo a zen-browser.desktop of its own
# for the default-browser associations to resolve to. NoDisplay keeps it out
# of fuzzel and app menus, where the package's own zen-zen-bin.desktop shows.
setup-kyle-zen-desktop() {
  is-gentoo || return 0
  local file="$HOME/.local/share/applications/zen-browser.desktop"
  local wanted="[Desktop Entry]
Type=Application
Name=Zen Browser
Exec=zen %u
Icon=zen
Terminal=false
StartupWMClass=zen
Categories=Network;WebBrowser;
MimeType=text/html;application/xhtml+xml;x-scheme-handler/http;x-scheme-handler/https;
NoDisplay=true"

  if ! command -v zen > /dev/null 2>&1; then
    skip "Zen launcher (zen-bin not installed yet)"
    return
  fi
  if [[ "$(cat "$file" 2> /dev/null)" == "$wanted" ]]; then
    skip "Zen launcher (up to date)"
    return
  fi
  if [[ -e "$file" ]]; then
    substep "Updating the zen-browser.desktop launcher..."
  else
    substep "Writing the zen-browser.desktop launcher..."
  fi
  mkdir -p "$(dirname "$file")" && printf '%s\n' "$wanted" > "$file" \
    || bootstrap_error "Failed to write $file"
}
