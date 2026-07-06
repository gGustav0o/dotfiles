local wezterm = require 'wezterm'

local M = {}

function M.apply_to_config(config)
  config.font = wezterm.font_with_fallback {
    { family = 'MesloLGM Nerd Font Mono', weight = 'Regular' },
    { family = 'Symbols Nerd Font Mono', weight = 'Regular' },
    { family = 'CaskaydiaCove Nerd Font Mono', weight = 'Regular' },
    { family = 'Segoe UI Emoji' },
  }

  config.font_size = 12.5
  config.line_height = 1.0
end

return M
