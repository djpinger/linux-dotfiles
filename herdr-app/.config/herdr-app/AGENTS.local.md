# Local notes

- keys.json, settings.json, themes/catppuccin-mocha.json, layouts/my-herdr.json,
  the mods/my-sheet-side folder and this file are symlinks into the `herdr-app` stow package of the linux-dotfiles repo.
  Edit them in place; keep them symlinks (don't replace them with copies).
- Ported from the herdr TUI (`~/.config/herdr/config.toml`), which uses a
  ctrl+a prefix. keys.json has no prefix chords, so the TUI's prefix keys
  map to cmd shortcuts:
  - split right: cmd-d or cmd-shift-\ (TUI prefix+|)
  - split down: cmd-shift-d or cmd-shift-- (TUI prefix+minus)
  - pane focus: cmd-shift-arrows (added) or the default cmd-alt-arrows (TUI prefix+arrows)
  - space select: ctrl-1..9 (TUI prefix+shift+1..9)
  - lazygit side panel: cmd-shift-g (TUI prefix+shift+g)
  - yazi side panel: cmd-y (TUI prefix+y), with YAZI_CONFIG_HOME from the
    herdr TUI package (~/.config/herdr/yazi)
- Theme matches Ghostty's catppuccin-mocha (same palette file values).
- Sidebar: the window uses `my-herdr`, a clone of the 0.1.21 `main` layout whose
  sidebar is `my-sheet-side` (a clone of the shipped `sheet-side`). Changes:
  - spaces.js `row`: just the space's name; no repo/branch (`gitTail` unused),
    plus a marker on the right for the space's most urgent agent (agents.js
    `mark`: "!" needs you, dot done, spinner working; idle shows none).
    A branch subtitle and the stock inline branch were both tried and dropped.
  - agents.js `row`: in Priority sort and for pinned agents, the space on the
    first line and the agent's tab/title on a second.
  - feed.js + a `feed` block under Agents in `my-herdr`: a third section drawn
    from whatever `<herdr home>/sidebar-feed` prints (JSON: title, items with
    status/label/detail and an optional `open` tab to start on click), polled
    every 15s. That executable is per machine and untracked; without it the block
    hides itself.
  - `mods/my-sheet-side` is stowed as one folder symlink: herdr-app refuses
    per-file symlinks for a mod's imported modules ("resolves outside the
    application directory"). Its gpui-kit.d.ts/jsconfig.json are gitignored.
    Because of the symlink, saving a file doesn't hot-reload the sidebar: switch
    layouts away and back (`herdr-app do layout.switch --name main`, then
    `--name my-herdr`) to load the new code.
- Clones don't get Herdr's updates. After an upgrade, diff them against the
  shipped `sheet-side` and `main`.
