#!/usr/bin/env bash
# Common setup: stow dotfiles, tmux/TPM, ghostty local.config, zellij plugins, npm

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
# herdr-app writes sockets and state next to its config; a real dir makes stow link
# only the tracked files instead of folding the whole dir into the repo
mkdir -p "$HOME/.config/herdr-app"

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
