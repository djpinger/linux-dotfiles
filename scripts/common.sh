#!/usr/bin/env bash
# Common setup: stow dotfiles, tmux/TPM, Claude hooks, ghostty local.config, zellij + herdr plugins, herdr-world service, npm

STOW_PACKAGES=(asdf zsh git ssh tmux vim nvim starship cli ghostty zellij claude hypr noctalia herdr herdr-app fish kitty)

# Ryoku ships and updates its own configs for these, so leave them alone there
if [[ "$TARGET" == "ryoku" ]]; then
  RYOKU_SKIP=" fish hypr kitty nvim starship ghostty noctalia "
  _keep=()
  for pkg in "${STOW_PACKAGES[@]}"; do
    [[ "$RYOKU_SKIP" == *" $pkg "* ]] || _keep+=("$pkg")
  done
  STOW_PACKAGES=("${_keep[@]}")
fi

ZELLIJ_PLUGIN_NAMES=(zellij-newtab-plus zj-status-bar room monocle)
ZELLIJ_PLUGIN_URLS=(
  "https://github.com/AlexZasorin/zellij-newtab-plus/releases/download/v0.3.0/zellij-newtab-plus.wasm"
  "https://github.com/cristiand391/zj-status-bar/releases/download/0.3.0/zj-status-bar.wasm"
  "https://github.com/rvcas/room/releases/latest/download/room.wasm"
  "https://github.com/imsnif/monocle/releases/latest/download/monocle.wasm"
)

# herdr TUI plugins, as OWNER/REPO[/SUBDIR] for `herdr plugin install`
HERDR_PLUGINS=(furkankly/zoetrope/herdr-plugin)

if [[ "$(uname)" == "Darwin" ]]; then
  ZELLIJ_PLUGIN_DIR="$HOME/Library/Application Support/org.Zellij-Contributors.Zellij/plugins"
else
  ZELLIJ_PLUGIN_DIR="$HOME/.local/share/zellij/plugins"
fi

print_step "Creating base directories"
mkdir -p "$HOME/.config"
chmod 755 "$HOME/.config"
mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"
# herdr-app writes sockets and state next to its config; real dirs make stow link
# only the tracked files instead of folding the whole dir into the repo
mkdir -p "$HOME/.config/herdr-app/"{themes,layouts,mods/my-spaces,mods/my-agents}

print_step "Stowing dotfiles"
cd "$DOTFILES_DIR"
for pkg in "${STOW_PACKAGES[@]}"; do
  # Back up conflicting real files before stowing
  stow --simulate "$pkg" 2>&1 | awk -F'existing target ' '/existing target/{split($2,a," since"); print a[1]}' | while read -r f; do
    t="$HOME/$f"
    if [ -e "$t" ] && [ ! -L "$t" ]; then
      print_warn "Backing up $t -> ${t}_original"
      mv "$t" "${t}_original"
    fi
  done
  stow "$pkg"
  print_ok "$pkg"
done

print_step "Configuring npm global prefix"
mkdir -p "$HOME/.npm-global"
npm config set prefix "$HOME/.npm-global"
print_ok "npm prefix set to ~/.npm-global"

print_step "Installing TPM"
mkdir -p "$HOME/.tmux/plugins"
if [ -d "$HOME/.tmux/plugins/tpm" ]; then
  print_ok "TPM already installed"
else
  git clone https://github.com/tmux-plugins/tpm "$HOME/.tmux/plugins/tpm"
  print_ok "Cloned TPM"
fi

print_step "Installing tmux plugins"
# Headless plugin clone. install_plugins reads @plugin lines from ~/.tmux.conf
# but resolves the plugin dir from this env var (else it fatals "not configured").
export TMUX_PLUGIN_MANAGER_PATH="$HOME/.tmux/plugins"
if [ -x "$HOME/.tmux/plugins/tpm/bin/install_plugins" ]; then
  if "$HOME/.tmux/plugins/tpm/bin/install_plugins" >/dev/null 2>&1; then
    print_ok "tmux plugins installed"
  else
    print_warn "tmux plugin install had issues; run prefix+I inside tmux"
  fi
else
  print_warn "TPM install_plugins not found; run prefix+I inside tmux"
fi

print_step "Installing Claude Code session hooks"
# A plugin's setup runs only when its entry script is loaded by a tmux server,
# not when cloned above. Load tmux-assistant-resurrect's entry script directly
# (mirrors its justfile install-claude-hook recipe) to write the SessionStart/End
# hooks into ~/.claude/settings.json. Requires jq; the script no-ops without it.
ASSIST_TMUX="$HOME/.tmux/plugins/tmux-assistant-resurrect/tmux-assistant-resurrect.tmux"
if [ -f "$ASSIST_TMUX" ]; then
  started_server=false
  if ! tmux list-sessions >/dev/null 2>&1; then
    tmux new-session -d -s __dotfiles_setup 2>/dev/null && started_server=true
  fi
  if bash "$ASSIST_TMUX" >/dev/null 2>&1; then
    print_ok "Claude session hooks installed"
  else
    print_warn "assistant-resurrect hook install had issues"
  fi
  [ "$started_server" = true ] && tmux kill-session -t __dotfiles_setup 2>/dev/null
else
  print_warn "tmux-assistant-resurrect not found; open tmux to install Claude hooks"
fi

if [[ "$TARGET" != "ryoku" ]]; then
  print_step "Configuring Ghostty"
  mkdir -p "$HOME/.config/ghostty"
  GHOSTTY_LOCAL="$HOME/.config/ghostty/local.config"
  if [ -f "$GHOSTTY_LOCAL" ]; then
    print_ok "Ghostty local config already exists"
  else
    cat > "$GHOSTTY_LOCAL" << EOF
# Machine-specific ghostty configuration
# This file is not tracked in git

font-size = ${GHOSTTY_FONT_SIZE:-15}
EOF
    print_ok "Created Ghostty local config (font-size=${GHOSTTY_FONT_SIZE:-15})"
  fi
fi

print_step "Configuring Claude Code status line"
STATUSLINE_SH="$HOME/.claude/statusline/statusline.sh"
CLAUDE_SETTINGS="$HOME/.claude/settings.json"
chmod +x "$STATUSLINE_SH"
if [ -f "$CLAUDE_SETTINGS" ]; then
  jq --arg cmd "$STATUSLINE_SH" \
    '.statusLine = {"type": "command", "command": $cmd}' \
    "$CLAUDE_SETTINGS" > "${CLAUDE_SETTINGS}.tmp" && mv "${CLAUDE_SETTINGS}.tmp" "$CLAUDE_SETTINGS"
  print_ok "Updated statusLine in $CLAUDE_SETTINGS"
else
  mkdir -p "$(dirname "$CLAUDE_SETTINGS")"
  printf '{"statusLine":{"type":"command","command":"%s"}}\n' "$STATUSLINE_SH" > "$CLAUDE_SETTINGS"
  print_ok "Created $CLAUDE_SETTINGS with statusLine"
fi

print_step "Registering Claude session-name hook for herdr"
# Copies a session's /rename name to its herdr agent name (shown in herdr-world)
NAME_HOOK="$HOME/bin/claude-herdr-name.sh"
if cmd_exists jq; then
  jq --arg cmd "$NAME_HOOK" '
    reduce ("SessionStart", "Stop") as $ev (.;
      if any(.hooks[$ev][]?.hooks[]?; .command == $cmd) then .
      else .hooks[$ev] += [{"hooks": [{"type": "command", "command": $cmd, "timeout": 10}]}]
      end)' "$CLAUDE_SETTINGS" > "${CLAUDE_SETTINGS}.tmp" && mv "${CLAUDE_SETTINGS}.tmp" "$CLAUDE_SETTINGS"
  print_ok "claude-herdr-name.sh registered for SessionStart and Stop"
else
  print_warn "jq not found; skipping claude-herdr-name.sh hook"
fi

print_step "Downloading Zellij plugins"
mkdir -p "$ZELLIJ_PLUGIN_DIR"
for i in "${!ZELLIJ_PLUGIN_NAMES[@]}"; do
  name="${ZELLIJ_PLUGIN_NAMES[$i]}"
  url="${ZELLIJ_PLUGIN_URLS[$i]}"
  dest="$ZELLIJ_PLUGIN_DIR/${name}.wasm"
  if [ -f "$dest" ]; then
    print_ok "$name already downloaded"
  else
    curl -fsSL -o "$dest" "$url"
    print_ok "Downloaded $name"
  fi
done

print_step "Installing herdr plugins"
if cmd_exists herdr; then
  installed_plugins=$(herdr plugin list 2>/dev/null)
  for plugin in "${HERDR_PLUGINS[@]}"; do
    if [[ "$installed_plugins" == *"[github:$plugin@"* ]]; then
      print_ok "$plugin already installed"
    elif herdr plugin install -y "$plugin" >/dev/null 2>&1; then
      print_ok "Installed $plugin"
    else
      print_warn "herdr plugin install failed for $plugin"
    fi
  done
else
  print_warn "herdr not found; skipping herdr plugins"
fi

print_step "Configuring herdr-world"
if cmd_exists herdr-world; then
  # Service managers start World with a bare PATH, so it can't find gh without this
  WORLD_PATH="${HOMEBREW_PREFIX:+$HOMEBREW_PREFIX/bin:}$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
  world_changed=false
  if [[ "$(uname)" == "Darwin" ]]; then
    WORLD_UNIT="$HOME/Library/LaunchAgents/dev.herdr-world.plist"
    WORLD_HERDR_UNIT="$HOME/Library/LaunchAgents/dev.herdr-world.herdr.plist"
  else
    WORLD_UNIT="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/herdr-world.service"
    WORLD_HERDR_UNIT="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/herdr-world-herdr.service"
  fi
  if [ ! -f "$WORLD_UNIT" ]; then
    herdr-world service install && print_ok "herdr-world service installed"
  fi
  if [ "$(herdr-world config get HOST 2>/dev/null)" != "127.0.0.1" ]; then
    herdr-world config set HOST=127.0.0.1 >/dev/null && world_changed=true
    print_ok "herdr-world limited to localhost"
  fi
  if [[ "$(uname)" == "Darwin" ]]; then
    if ! /usr/libexec/PlistBuddy -c "Print :EnvironmentVariables:PATH" "$WORLD_UNIT" >/dev/null 2>&1; then
      /usr/libexec/PlistBuddy -c "Add :EnvironmentVariables dict" "$WORLD_UNIT" 2>/dev/null
      /usr/libexec/PlistBuddy -c "Add :EnvironmentVariables:PATH string $WORLD_PATH" "$WORLD_UNIT"
      world_changed=true
      print_ok "Added PATH to $WORLD_UNIT"
    fi
  else
    WORLD_DROPIN="${WORLD_UNIT}.d/path.conf"
    if [ ! -f "$WORLD_DROPIN" ]; then
      mkdir -p "$(dirname "$WORLD_DROPIN")"
      printf '[Service]\nEnvironment=PATH=%s\n' "$WORLD_PATH" > "$WORLD_DROPIN"
      systemctl --user daemon-reload
      world_changed=true
      print_ok "Added PATH drop-in $WORLD_DROPIN"
    fi
  fi
  # World's own herdr server would compete with the one the herdr TUI starts
  if [ -f "$WORLD_HERDR_UNIT" ]; then
    if [[ "$(uname)" == "Darwin" ]]; then
      launchctl bootout "gui/$(id -u)" "$WORLD_HERDR_UNIT" 2>/dev/null
      mkdir -p "$HOME/.config/herdr-world/disabled-launchagents"
      mv "$WORLD_HERDR_UNIT" "$HOME/.config/herdr-world/disabled-launchagents/"
    else
      systemctl --user disable --now herdr-world-herdr.service 2>/dev/null
      mkdir -p "$HOME/.config/herdr-world/disabled-units"
      mv "$WORLD_HERDR_UNIT" "$HOME/.config/herdr-world/disabled-units/"
      systemctl --user daemon-reload
    fi
    print_ok "Disabled herdr-world's separate herdr server"
  fi
  if [ "$world_changed" = true ]; then
    herdr-world service reload >/dev/null && print_ok "herdr-world service reloaded"
  else
    print_ok "herdr-world already configured"
  fi
else
  print_warn "herdr-world not found; skipping herdr-world setup"
fi
