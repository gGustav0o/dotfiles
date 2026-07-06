local M = {}

function M.apply_to_config(config)
  config.colors = {
    foreground = '#c9c2d3',
    background = '#0f0d15',

    cursor_bg = '#cdb7f6',
    cursor_fg = '#0f0d15',
    cursor_border = '#cdb7f6',

    selection_bg = '#493664',
    selection_fg = '#e6dff0',

    ansi = {
      '#0f0d15', -- black
      '#e85d75', -- red
      '#8fd86b', -- green
      '#e6b84a', -- yellow
      '#6fa8ff', -- blue
      '#c77dff', -- magenta
      '#4dd6c5', -- cyan
      '#c9c2d3', -- white, actually muted lavender-gray
    },

    brights = {
      '#6b6078', -- bright black / gray
      '#ff6f8a', -- bright red
      '#a9f47f', -- bright green
      '#ffd166', -- bright yellow
      '#8fbcff', -- bright blue
      '#dda0ff', -- bright magenta
      '#73f4e2', -- bright cyan
      '#e2dbea', -- bright white, still not pure white
    },
  }
end

return M
