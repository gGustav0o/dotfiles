local wezterm = require 'wezterm'

local frames = require 'modules.dragon_pet.frames'
local palette = require 'modules.dragon_pet.palette'

local M = {}

local function frame_width(text)
  if wezterm.column_width then
    return wezterm.column_width(text)
  end

  return #text
end

local function prepare_frame_widths(modes)
  for _, mode in pairs(modes) do
    local width = 0

    for _, frame in ipairs(mode.frames) do
      width = math.max(width, frame_width(frame))
    end

    mode.width = width
  end
end

local function hidden_pad(text, target_width)
  local pad = ''
  local width = frame_width(text)

  while width < target_width do
    pad = pad .. '.'
    width = width + 1
  end

  -- Invisible non-whitespace anchor: prevents right-side trimming.
  return pad .. '.'
end

prepare_frame_widths(frames)

function M.render_segment(state)
  if not state.is_enabled() then
    return {}
  end

  local mode = state.consume_tick()
  local pet = frames[mode] or frames.sleep
  local frame_index = state.next_frame_index(#pet.frames)
  local text = pet.frames[frame_index]
  local target_width = pet.width or frame_width(text)

  return {
    { Foreground = { Color = pet.fg } },
    { Background = { Color = palette.bg } },
    { Text = ' ' .. text },

    { Foreground = { Color = palette.bg } },
    { Background = { Color = palette.bg } },
    { Text = hidden_pad(text, target_width) },

    { Foreground = { Color = pet.fg } },
    { Background = { Color = palette.bg } },
    { Text = ' ' },
  }
end

return M
