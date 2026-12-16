# Local notes

- keys.json, settings.json, themes/catppuccin-mocha.json, layouts/my-main.json,
  mods/my-spaces/{main.js,mod.json}, mods/my-agents/{main.js,mod.json} and this
  file are symlinks into the `herdr-app` stow package of the linux-dotfiles repo.
  Edit them in place; keep them symlinks (don't replace them with copies).
- Ported from the herdr TUI (`~/.config/herdr/config.toml`), which uses a
  ctrl+a prefix. keys.json has no prefix chords, so the TUI's prefix keys
  map to cmd shortcuts:
  - split right: cmd-d or cmd-shift-\ (TUI prefix+|)
  - split down: cmd-shift-d or cmd-shift-- (TUI prefix+minus)
  - pane focus: cmd-alt-arrows (TUI prefix+arrows)
  - space select: ctrl-1..9 (TUI prefix+shift+1..9)
  - lazygit side panel: cmd-shift-g (TUI prefix+shift+g)
  - yazi side panel: cmd-y (TUI prefix+y), with YAZI_CONFIG_HOME from the
    herdr TUI package (~/.config/herdr/yazi)
- Theme matches Ghostty's catppuccin-mocha (same palette file values).
- Sidebar: the window uses `my-main`, a clone of the 0.1.18 `main` layout that
  shows `my-spaces` and `my-agents` instead of the shipped `sheet-side`.
  - my-spaces: the git branch and ahead/behind on a second line under each
    space, as in the TUI.
  - my-agents: the agent's title on a second line under its space.
  - Clones don't get Herdr's updates. Diff them against the shipped `spaces`
    and `agents` mods after an upgrade.
