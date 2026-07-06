local wezterm = require 'wezterm'

local config = wezterm.config_builder()

config.default_prog = { 'pwsh.exe', '-NoLogo' }

config.font = wezterm.font_with_fallback {
  { family = 'MesloLGM Nerd Font Mono', weight = 'Regular' },
  { family = 'Symbols Nerd Font Mono', weight = 'Regular' },
  { family = 'CaskaydiaCove Nerd Font Mono', weight = 'Regular' },
  { family = 'Segoe UI Emoji' },
}

config.font_size = 12.5
config.line_height = 1.0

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
      File = 'D:/Media/terminal-themes/nagatoro_dark.png',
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

config.text_background_opacity = 1.0
config.bold_brightens_ansi_colors = 'BrightAndBold'

config.status_update_interval = 500

local act = wezterm.action

local pet_bg = '#21182e'
local pet_sleep = '#bd93f9'
local pet_typing = '#6ff0df'
local pet_jump = '#f2c35b'
local pet_angry = '#ff6b86'
local pet_curious = '#f2c35b'
local pet_happy = '#9be66f'
local pet_fire = '#ff9f43'
local pet_panic = '#ff6b86'
local pet_dizzy = '#dda0ff'
local pet_wake = '#8fbcff'
local pet_clear = '#73f4e2'
local pet_guard = '#ffd166'
local pet_success = '#9be66f'
local pet_failed = '#ff6b86'
local pet_work = '#8fbcff'
local pet_magic = '#dda0ff'
local pet_scroll = '#c9c2d3'
local pet_media = '#73f4e2'

local function set_pet_mode(mode, ticks)
  wezterm.GLOBAL.dragon_pet_mode = mode
  wezterm.GLOBAL.dragon_pet_ticks = ticks or 4
end

local function set_pet_idle_mode(mode)
  wezterm.GLOBAL.dragon_pet_idle_mode = mode or 'sleep'
end

local function get_pet_idle_mode()
  return wezterm.GLOBAL.dragon_pet_idle_mode or 'sleep'
end

local function send_key_action(key, mods)
  local send_key = { key = key }

  if mods ~= nil and mods ~= 'NONE' then
    send_key.mods = mods
  end

  return act.SendKey(send_key)
end

local function pet_react_and_send(key, mods, mode, ticks)
  return wezterm.action_callback(function(window, pane)
    set_pet_mode(mode, ticks or 4)
    window:perform_action(send_key_action(key, mods), pane)
  end)
end

local function pet_react_only(mode, ticks)
  return wezterm.action_callback(function(window, pane)
    set_pet_mode(mode, ticks or 4)
  end)
end

config.keys = config.keys or {}

-- Basic shell keys.
table.insert(config.keys, {
  key = 'Enter',
  action = pet_react_and_send('Enter', nil, 'jump', 5),
})

table.insert(config.keys, {
  key = 'Backspace',
  action = pet_react_and_send('Backspace', nil, 'angry', 5),
})

table.insert(config.keys, {
  key = 'Tab',
  action = pet_react_and_send('Tab', nil, 'curious', 5),
})

table.insert(config.keys, {
  key = ' ',
  action = pet_react_and_send(' ', nil, 'typing', 4),
})

-- Editing/control keys.
table.insert(config.keys, {
  key = 'c',
  mods = 'CTRL',
  action = pet_react_and_send('c', 'CTRL', 'panic', 7),
})

table.insert(config.keys, {
  key = 'l',
  mods = 'CTRL',
  action = pet_react_and_send('l', 'CTRL', 'sneeze', 6),
})

table.insert(config.keys, {
  key = 'r',
  mods = 'CTRL',
  action = pet_react_and_send('r', 'CTRL', 'search', 5),
})

table.insert(config.keys, {
  key = 'u',
  mods = 'CTRL',
  action = pet_react_and_send('u', 'CTRL', 'erase_line', 5),
})

-- Direction keys: the dragon looks around, then the key is passed through.
table.insert(config.keys, {
  key = 'LeftArrow',
  action = pet_react_and_send('LeftArrow', nil, 'look_left', 3),
})

table.insert(config.keys, {
  key = 'RightArrow',
  action = pet_react_and_send('RightArrow', nil, 'look_right', 3),
})

table.insert(config.keys, {
  key = 'UpArrow',
  action = pet_react_and_send('UpArrow', nil, 'look_up', 3),
})

table.insert(config.keys, {
  key = 'DownArrow',
  action = pet_react_and_send('DownArrow', nil, 'look_down', 3),
})

-- Manual pet actions; these do not send anything to the shell.
table.insert(config.keys, {
  key = 'p',
  mods = 'ALT',
  action = pet_react_only('happy', 7),
})

table.insert(config.keys, {
  key = 'f',
  mods = 'ALT',
  action = pet_react_only('eat', 8),
})

table.insert(config.keys, {
  key = 'd',
  mods = 'ALT',
  action = pet_react_only('fire', 8),
})

local dragon_pet = {
  sleep = {
    fg = pet_sleep,
    frames = {
      '~(-.-)~ 💤',
      '~(-.-)~ z',
      '~(-.-)~ zz',
      '~(-.-)~ zzz',
      '~(-.-)~ zz',
      '~(-.-)~ z',
    },
  },

  sleep_deep = {
    fg = pet_sleep,
    frames = {
      '~(-_-)~ 💤',
      '~(-_-)~ Z',
      '~(-_-)~ ZZ',
      '~(-_-)~ ZZZ',
      '~(-_-)~ ZZ',
    },
  },

  wake = {
    fg = pet_wake,
    frames = {
      '~(-.-)~',
      '~(o.o)~',
      '~(O.O)~ 👀',
      '~(o.o)~',
    },
  },

  typing = {
    fg = pet_typing,
    frames = {
      '~(o.o)~ ⌨',
      '~(o.o)~ .',
      '~(o.o)~ ..',
      '~(o.o)~ ...',
      '~(o.o)~ ..',
    },
  },

  jump = {
    fg = pet_jump,
    frames = {
      '~(^.^)~ ^',
      '^~(^.^)~^',
      '~(^o^)~ ✨',
      '~(^.^)~ ^',
    },
  },

  angry = {
    fg = pet_angry,
    frames = {
      '~(>.<)~ !',
      '~(ò.ó)~ !!',
      '~(>o<)~ !!!',
      '~(ò.ó)~ !!',
    },
  },

  curious = {
    fg = pet_curious,
    frames = {
      '~(?.?)~ ?',
      '~(o.?)~ ??',
      '~(?.o)~ ???',
      '~(?.?)~ 🔎',
    },
  },

  happy = {
    fg = pet_happy,
    frames = {
      '~(*.*)~ ✨',
      '~(^.^)~ **',
      '~(^o^)~ 💜',
      '~(^.^)~ **',
    },
  },

  eat = {
    fg = pet_happy,
    frames = {
      '~(o.o)~ 🍖',
      '~(o-O)~ 🍖',
      '~(^.^)~ yum',
      '~(^o^)~ ✨',
    },
  },

  fire = {
    fg = pet_fire,
    frames = {
      '~(O.O)~ =',
      '~(>.<)~ ==',
      '~(>o<)~ 🔥',
      '~(>o<)~ ===>',
      '~(>.<)~ ==',
    },
  },

  panic = {
    fg = pet_panic,
    frames = {
      '~(O_O)~ !',
      '~(x_x)~ !!',
      '~(O_O)~ 💥',
      '~(x_x)~ !!',
    },
  },

  sneeze = {
    fg = pet_clear,
    frames = {
      '~(o.o)~ .',
      '~(>.<)~ *',
      '~(>o<)~ 💨',
      '~(-.-)~',
    },
  },

  search = {
    fg = pet_curious,
    frames = {
      '~(o.o)~ 🔎',
      '~(?.?)~ ?',
      '~(O.O)~ 🔎',
      '~(?.?)~ ?',
    },
  },

  erase_line = {
    fg = pet_clear,
    frames = {
      '~(o.o)~ 🧹',
      '~(>.<)~ --',
      '~(^.^)~ clean',
      '~(o.o)~ 🧹',
    },
  },

  look_left = {
    fg = pet_curious,
    frames = {
      '~(<.<)~ <',
      '~(<.<)~ <<',
    },
  },

  look_right = {
    fg = pet_curious,
    frames = {
      '~(>.>)~ >',
      '~(>.>)~ >>',
    },
  },

  look_up = {
    fg = pet_curious,
    frames = {
      '~(^.^)~ ^',
      '~(^.^)~ ^^',
    },
  },

  look_down = {
    fg = pet_curious,
    frames = {
      '~(v.v)~ v',
      '~(v.v)~ vv',
    },
  },

  dizzy = {
    fg = pet_dizzy,
    frames = {
      '~(@.@)~ 🌀',
      '~(x.x)~ ?',
      '~(@.@)~ ??',
      '~(x.x)~ 🌀',
    },
  },

  reborn = {
    fg = pet_fire,
    frames = {
      '~(-.-)~',
      '~(*.*)~ ✨',
      '~(^.^)~ 🔥',
      '~(^o^)~ 🐉',
    },
  },

  startled = {
    fg = pet_panic,
    frames = {
      '~(O.O)~ !',
      '~(O_O)~ !!',
      '~(>.<)~ 💥',
      '~(o.o)~ !',
    },
  },

  success = {
    fg = pet_success,
    frames = {
      '~(^.^)~ ✅',
      '~(^o^)~ ✨',
      '~(^.^)~ ok',
      '~(^o^)~ ✅',
    },
  },

  failed = {
    fg = pet_failed,
    frames = {
      '~(>.<)~ ❌',
      '~(ò.ó)~ 🔥',
      '~(>o<)~ !!!',
      '~(ò.ó)~ 🔥',
    },
  },

  long = {
    fg = pet_work,
    frames = {
      '~(o_o)~ ...',
      '~(-_-)~ 💦',
      '~(o_o)~ done',
      '~(-_-)~ ...',
    },
  },

  work = {
    fg = pet_work,
    frames = {
      '~(o_o)~ ⚙',
      '~(O_O)~ ⚙⚙',
      '~(o_o)~ ###',
      '~(O_O)~ ⚙⚙',
    },
  },

  guard = {
    fg = pet_guard,
    frames = {
      '~(¬.¬)~ 🛡',
      '~(¬.¬)~ 💎',
      '~(¬.¬)~ git',
      '~(¬.¬)~ 🛡',
    },
  },

  git_action = {
    fg = pet_guard,
    frames = {
      '~(o.o)~ 🌿',
      '~(¬.¬)~ git',
      '~(^.^)~ 💎',
      '~(¬.¬)~ 🌿',
    },
  },

  forge = {
    fg = pet_fire,
    frames = {
      '~(o_o)~ 🔨',
      '~(>.<)~ 🔥',
      '~(o_o)~ clang',
      '~(>.<)~ 🔨',
    },
  },

  forge_success = {
    fg = pet_success,
    frames = {
      '~(^.^)~ 🔨',
      '~(^o^)~ ✅',
      '~(^.^)~ built',
      '~(^o^)~ ✨',
    },
  },

  forge_failed = {
    fg = pet_failed,
    frames = {
      '~(>.<)~ 🔨',
      '~(>o<)~ ❌',
      '~(ò.ó)~ 🔥',
      '~(>o<)~ !!!',
    },
  },

  test_idle = {
    fg = pet_magic,
    frames = {
      '~(o.o)~ 🧪',
      '~(?.?)~ test',
      '~(o.o)~ 🧪',
      '~(?.?)~ ?',
    },
  },

  test_pass = {
    fg = pet_success,
    frames = {
      '~(^.^)~ 🧪',
      '~(^o^)~ ✅',
      '~(^.^)~ pass',
      '~(^o^)~ ✨',
    },
  },

  test_fail = {
    fg = pet_failed,
    frames = {
      '~(>.<)~ 🧪',
      '~(>o<)~ ❌',
      '~(ò.ó)~ 🔥',
      '~(>.<)~ fail',
    },
  },

  summon = {
    fg = pet_magic,
    frames = {
      '~(o.o)~ ✦',
      '~(O.O)~ 🌀',
      '~(^.^)~ codex',
      '~(O.O)~ ✦',
    },
  },

  scroll = {
    fg = pet_scroll,
    frames = {
      '~(o.o)~ 📜',
      '~(o.o)~ read',
      '~(?.?)~ 📜',
      '~(o.o)~ nano',
    },
  },

  media = {
    fg = pet_media,
    frames = {
      '~(o.o)~ 🖼',
      '~(^.^)~ img',
      '~(o.o)~ 🎨',
      '~(^.^)~ 🖼',
    },
  },

  forbidden = {
    fg = pet_panic,
    frames = {
      '~(O.O)~ .git',
      '~(>.<)~ !',
      '~(O_O)~ no',
      '~(>.<)~ !',
    },
  },

  spark = {
    fg = pet_magic,
    frames = {
      '~(o.o)~ *',
      '~(O.O)~ ✨',
      '~(^.^)~ *',
      '~(O.O)~ ✨',
    },
  },
}

local function frame_width(text)
  if wezterm.column_width then
    return wezterm.column_width(text)
  end

  return #text
end

local function prepare_pet_widths(modes)
  for _, mode in pairs(modes) do
    local width = 0

    for _, frame in ipairs(mode.frames) do
      width = math.max(width, frame_width(frame))
    end

    mode.width = width
  end
end

prepare_pet_widths(dragon_pet)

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

local dragon_event_modes = {
  success = 'success',
  failed = 'failed',
  long = 'long',
  git = 'guard',
  git_action = 'git_action',
  build_success = 'forge_success',
  build_failed = 'forge_failed',
  test_success = 'test_pass',
  test_failed = 'test_fail',
  cmake = 'forge',
  codex = 'summon',
  summon = 'summon',
  nano = 'scroll',
  scroll = 'scroll',
}

local dragon_event_ticks = {
  success = 6,
  failed = 9,
  long = 8,
  git = 6,
  git_action = 7,
  build_success = 8,
  build_failed = 10,
  test_success = 8,
  test_failed = 10,
  cmake = 8,
  codex = 8,
  summon = 8,
  nano = 6,
  scroll = 6,
}

local dragon_context_modes = {
  default = 'sleep',
  git = 'guard',
  git_internals = 'forbidden',
  build = 'forge',
  test = 'test_idle',
  media = 'media',
}

wezterm.on('user-var-changed', function(window, pane, name, value)
  if name ~= 'dragon_pet_enabled' then
    return
  end

  local normalized = string.lower(value or '')

  if normalized == 'off' or normalized == 'false' or normalized == '0' then
    wezterm.GLOBAL.dragon_pet_enabled = false
    window:set_right_status('')
    return
  end

  wezterm.GLOBAL.dragon_pet_enabled = true

  if set_pet_mode then
    set_pet_mode('wake', 4)
  end
end)

wezterm.on('window-focus-changed', function(window, pane)
  if window:is_focused() then
    set_pet_mode('wake', 5)
  else
    set_pet_idle_mode('sleep_deep')
    set_pet_mode('sleep_deep', 8)
  end
end)

wezterm.on('window-resized', function(window, pane)
  set_pet_mode('dizzy', 6)
end)

wezterm.on('window-config-reloaded', function(window, pane)
  set_pet_mode('reborn', 8)
end)

wezterm.on('bell', function(window, pane)
  set_pet_mode('startled', 6)
end)

wezterm.on('user-var-changed', function(window, pane, name, value)
  if name == 'dragon_event' then
    local event = value:match('^([^|]+)') or value
    local mode = dragon_event_modes[event] or 'spark'
    local ticks = dragon_event_ticks[event] or 6

    set_pet_mode(mode, ticks)
    return
  end

  if name == 'dragon_context' then
    local context = value:match('^([^|]+)') or value
    local idle_mode = dragon_context_modes[context] or dragon_context_modes.default

    set_pet_idle_mode(idle_mode)

    if (wezterm.GLOBAL.dragon_pet_ticks or 0) <= 0 then
      wezterm.GLOBAL.dragon_pet_mode = idle_mode
    end
  end
end)

wezterm.on('update-status', function(window, pane)
  if wezterm.GLOBAL.dragon_pet_enabled == false then
    window:set_right_status('')
    return
  end
  wezterm.GLOBAL.dragon_pet_frame = (wezterm.GLOBAL.dragon_pet_frame or 0) + 1

  local mode = wezterm.GLOBAL.dragon_pet_mode or get_pet_idle_mode()
  local ticks = wezterm.GLOBAL.dragon_pet_ticks or 0

  if ticks <= 0 then
    mode = get_pet_idle_mode()
    wezterm.GLOBAL.dragon_pet_mode = mode
  else
    wezterm.GLOBAL.dragon_pet_ticks = ticks - 1
  end

  local pet = dragon_pet[mode] or dragon_pet.sleep
  local frame_index = ((wezterm.GLOBAL.dragon_pet_frame - 1) % #pet.frames) + 1
  local text = pet.frames[frame_index]
  local target_width = pet.width or frame_width(text)

  window:set_right_status(wezterm.format {
    { Foreground = { Color = pet.fg } },
    { Background = { Color = pet_bg } },
    { Text = ' ' .. text },

    { Foreground = { Color = pet_bg } },
    { Background = { Color = pet_bg } },
    { Text = hidden_pad(text, target_width) },

    { Foreground = { Color = pet.fg } },
    { Background = { Color = pet_bg } },
    { Text = ' ' },
  })
end)

config.window_padding = {
  left = 12,
  right = 12,
  top = 8,
  bottom = 8,
}

config.enable_tab_bar = true
config.use_fancy_tab_bar = true
config.hide_tab_bar_if_only_one_tab = false

return config
