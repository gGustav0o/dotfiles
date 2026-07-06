local wezterm = require 'wezterm'

local config = wezterm.config_builder()

-- Keep module lookup local to this WezTerm configuration directory.
package.path = wezterm.config_dir .. '/?.lua;' .. wezterm.config_dir .. '/?/init.lua;' .. package.path

require('modules.shell').apply_to_config(config)
require('modules.fonts').apply_to_config(config)
require('modules.colors').apply_to_config(config)
require('modules.background').apply_to_config(config)
require('modules.rendering').apply_to_config(config)
require('modules.dragon_pet').apply_to_config(config)
require('modules.window').apply_to_config(config)

return config
