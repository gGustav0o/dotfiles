local wezterm = require 'wezterm'

local config = wezterm.config_builder()

-- Keep module lookup local to this WezTerm configuration directory.
local config_dir = wezterm.GLOBAL.dotfiles_wezterm_config_dir or wezterm.config_dir
package.path = config_dir .. '/?.lua;' .. config_dir .. '/?/init.lua;' .. package.path

require('modules.shell').apply_to_config(config)
require('modules.fonts').apply_to_config(config)
require('modules.colors').apply_to_config(config)
require('modules.background').apply_to_config(config)
require('modules.rendering').apply_to_config(config)
local dragon_pet = require 'modules.dragon_pet'
local identity = require 'modules.identity'
local system_status = require 'modules.system_status'
dragon_pet.apply_to_config(config)
system_status.apply_to_config(config)
require('modules.ritual').apply_to_config(config)
require('modules.statusline').apply_to_config(config, {
  dragon_pet = dragon_pet,
  identity = identity,
  system_status = system_status,
})
require('modules.window').apply_to_config(config)

return config
