local M = {}

local colors = {
  background = '#21182e',
  title = '#bd93f9',
  name = '#c9c2d3',
}

function M.render_segment()
  return {
    { Foreground = { Color = colors.title } },
    { Background = { Color = colors.background } },
    { Text = ' 至尊' },
    { Foreground = { Color = colors.name } },
    { Background = { Color = colors.background } },
    { Text = ' Gustavo ' },
  }
end

return M
