local M = {}

function M.apply_to_config(config)
  config.window_padding = {
    left = 12,
    right = 12,
    top = 8,
    bottom = 8,
  }

  config.enable_tab_bar = true
  config.use_fancy_tab_bar = false
  config.hide_tab_bar_if_only_one_tab = false
end

return M
