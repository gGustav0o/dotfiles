local M = {}

function M.apply_to_config(config)
  config.text_background_opacity = 1.0
  config.bold_brightens_ansi_colors = 'BrightAndBold'
end

return M
