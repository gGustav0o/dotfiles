local paths = require 'modules.paths'

local M = {}

function M.apply_to_config(config)
  config.background = {
    {
      source = {
        Gradient = {
          colors = {
            '#09070d',
            '#120f1b',
            '#211735',
            '#111823',
          },

          orientation = {
            Linear = {
              angle = -28.0,
            },
          },
        },
      },
      width = '100%',
      height = '100%',
      opacity = 1.0,
    },

    {
      source = {
        File = paths.terminal_theme,
      },

      repeat_x = 'NoRepeat',
      repeat_y = 'NoRepeat',

      horizontal_align = 'Right',
      vertical_align = 'Middle',

      height = '100%',

      opacity = 0.6,

      hsb = {
        brightness = 0.88,
        hue = 1.0,
        saturation = 0.82,
      },
    },

    {
      source = {
        Color = '#08060d',
      },
      width = '100%',
      height = '100%',
      opacity = 0.18,
    },
  }
end

return M
