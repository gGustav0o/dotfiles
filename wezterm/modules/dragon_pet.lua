local events = require 'modules.dragon_pet.events'
local render = require 'modules.dragon_pet.render'
local state = require 'modules.dragon_pet.state'

local M = {}

function M.apply_to_config(config)
  state.init()
  events.register(state)
end

function M.render_segment(window, pane)
  return render.render_segment(state, window, pane)
end

return M
