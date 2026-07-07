local events = require 'modules.dragon_pet.events'
local keybindings = require 'modules.dragon_pet.keybindings'
local render = require 'modules.dragon_pet.render'
local state = require 'modules.dragon_pet.state'

local M = {}

function M.apply_to_config(config)
  state.init()
  keybindings.apply_to_config(config, state)
  events.register(state)
end

function M.render_segment(window, pane)
  return render.render_segment(state, window, pane)
end

return M
