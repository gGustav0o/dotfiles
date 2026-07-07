local palette = require 'modules.dragon_pet.palette'

return {
  sleep = {
    fg = palette.sleep,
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
    fg = palette.sleep,
    frames = {
      '~(-_-)~ 💤',
      '~(-_-)~ Z',
      '~(-_-)~ ZZ',
      '~(-_-)~ ZZZ',
      '~(-_-)~ ZZ',
    },
  },

  wake = {
    fg = palette.wake,
    frames = {
      '~(-.-)~',
      '~(o.o)~',
      '~(O.O)~ 👀',
      '~(o.o)~',
    },
  },

  typing = {
    fg = palette.typing,
    frames = {
      '~(o.o)~ ⌨',
      '~(o.o)~ .',
      '~(o.o)~ ..',
      '~(o.o)~ ...',
      '~(o.o)~ ..',
    },
  },

  jump = {
    fg = palette.jump,
    frames = {
      '~(^.^)~ ^',
      '^~(^.^)~^',
      '~(^o^)~ ✨',
      '~(^.^)~ ^',
    },
  },

  angry = {
    fg = palette.angry,
    frames = {
      '~(>.<)~ !',
      '~(ò.ó)~ !!',
      '~(>o<)~ !!!',
      '~(ò.ó)~ !!',
    },
  },

  curious = {
    fg = palette.curious,
    frames = {
      '~(?.?)~ ?',
      '~(o.?)~ ??',
      '~(?.o)~ ???',
      '~(?.?)~ 🔎',
    },
  },

  happy = {
    fg = palette.happy,
    frames = {
      '~(*.*)~ ✨',
      '~(^.^)~ **',
      '~(^o^)~ 💜',
      '~(^.^)~ **',
    },
  },

  eat = {
    fg = palette.happy,
    frames = {
      '~(o.o)~ 🍖',
      '~(o-O)~ 🍖',
      '~(^.^)~ yum',
      '~(^o^)~ ✨',
    },
  },

  fire = {
    fg = palette.fire,
    frames = {
      '~(O.O)~ =',
      '~(>.<)~ ==',
      '~(>o<)~ 🔥',
      '~(>o<)~ ===>',
      '~(>.<)~ ==',
    },
  },

  panic = {
    fg = palette.panic,
    frames = {
      '~(O_O)~ !',
      '~(x_x)~ !!',
      '~(O_O)~ 💥',
      '~(x_x)~ !!',
    },
  },

  sneeze = {
    fg = palette.clear,
    frames = {
      '~(o.o)~ .',
      '~(>.<)~ *',
      '~(>o<)~ 💨',
      '~(-.-)~',
    },
  },

  search = {
    fg = palette.curious,
    frames = {
      '~(o.o)~ 🔎',
      '~(?.?)~ ?',
      '~(O.O)~ 🔎',
      '~(?.?)~ ?',
    },
  },

  erase_line = {
    fg = palette.clear,
    frames = {
      '~(o.o)~ 🧹',
      '~(>.<)~ --',
      '~(^.^)~ clean',
      '~(o.o)~ 🧹',
    },
  },

  look_left = {
    fg = palette.curious,
    frames = {
      '~(<.<)~ <',
      '~(<.<)~ <<',
    },
  },

  look_right = {
    fg = palette.curious,
    frames = {
      '~(>.>)~ >',
      '~(>.>)~ >>',
    },
  },

  look_up = {
    fg = palette.curious,
    frames = {
      '~(^.^)~ ^',
      '~(^.^)~ ^^',
    },
  },

  look_down = {
    fg = palette.curious,
    frames = {
      '~(v.v)~ v',
      '~(v.v)~ vv',
    },
  },

  dizzy = {
    fg = palette.dizzy,
    frames = {
      '~(@.@)~ 🌀',
      '~(x.x)~ ?',
      '~(@.@)~ ??',
      '~(x.x)~ 🌀',
    },
  },

  reborn = {
    fg = palette.fire,
    frames = {
      '~(-.-)~',
      '~(*.*)~ ✨',
      '~(^.^)~ 🔥',
      '~(^o^)~ 🐉',
    },
  },

  startled = {
    fg = palette.panic,
    frames = {
      '~(O.O)~ !',
      '~(O_O)~ !!',
      '~(>.<)~ 💥',
      '~(o.o)~ !',
    },
  },

  success = {
    fg = palette.success,
    frames = {
      '~(^.^)~ ✅',
      '~(^o^)~ ✨',
      '~(^.^)~ ok',
      '~(^o^)~ ✅',
    },
  },

  failed = {
    fg = palette.failed,
    frames = {
      '~(>.<)~ ❌',
      '~(ò.ó)~ 🔥',
      '~(>o<)~ !!!',
      '~(ò.ó)~ 🔥',
    },
  },

  long = {
    fg = palette.work,
    frames = {
      '~(o_o)~ ...',
      '~(-_-)~ 💦',
      '~(o_o)~ done',
      '~(-_-)~ ...',
    },
  },

  work = {
    fg = palette.work,
    frames = {
      '~(o_o)~ ⚙',
      '~(O_O)~ ⚙⚙',
      '~(o_o)~ ###',
      '~(O_O)~ ⚙⚙',
    },
  },

  guard = {
    fg = palette.guard,
    frames = {
      '~(¬.¬)~ 🛡',
      '~(¬.¬)~ 💎',
      '~(¬.¬)~ git',
      '~(¬.¬)~ 🛡',
    },
  },

  git_action = {
    fg = palette.guard,
    frames = {
      '~(o.o)~ 🌿',
      '~(¬.¬)~ git',
      '~(^.^)~ 💎',
      '~(¬.¬)~ 🌿',
    },
  },

  forge = {
    fg = palette.fire,
    frames = {
      '~(o_o)~ 🔨',
      '~(>.<)~ 🔥',
      '~(o_o)~ clang',
      '~(>.<)~ 🔨',
    },
  },

  forge_success = {
    fg = palette.success,
    frames = {
      '~(^.^)~ 🔨',
      '~(^o^)~ ✅',
      '~(^.^)~ built',
      '~(^o^)~ ✨',
    },
  },

  forge_failed = {
    fg = palette.failed,
    frames = {
      '~(>.<)~ 🔨',
      '~(>o<)~ ❌',
      '~(ò.ó)~ 🔥',
      '~(>o<)~ !!!',
    },
  },

  test_idle = {
    fg = palette.magic,
    frames = {
      '~(o.o)~ 🧪',
      '~(?.?)~ test',
      '~(o.o)~ 🧪',
      '~(?.?)~ ?',
    },
  },

  test_pass = {
    fg = palette.success,
    frames = {
      '~(^.^)~ 🧪',
      '~(^o^)~ ✅',
      '~(^.^)~ pass',
      '~(^o^)~ ✨',
    },
  },

  test_fail = {
    fg = palette.failed,
    frames = {
      '~(>.<)~ 🧪',
      '~(>o<)~ ❌',
      '~(ò.ó)~ 🔥',
      '~(>.<)~ fail',
    },
  },

  summon = {
    fg = palette.magic,
    frames = {
      '~(o.o)~ ✦',
      '~(O.O)~ 🌀',
      '~(^.^)~ codex',
      '~(O.O)~ ✦',
    },
  },

  scroll = {
    fg = palette.scroll,
    frames = {
      '~(o.o)~ 📜',
      '~(o.o)~ read',
      '~(?.?)~ 📜',
      '~(o.o)~ nano',
    },
  },

  media = {
    fg = palette.media,
    frames = {
      '~(o.o)~ 🖼',
      '~(^.^)~ img',
      '~(o.o)~ 🎨',
      '~(^.^)~ 🖼',
    },
  },

  forbidden = {
    fg = palette.panic,
    frames = {
      '~(O.O)~ .git',
      '~(>.<)~ !',
      '~(O_O)~ no',
      '~(>.<)~ !',
    },
  },

  spark = {
    fg = palette.magic,
    frames = {
      '~(o.o)~ *',
      '~(O.O)~ ✨',
      '~(^.^)~ *',
      '~(O.O)~ ✨',
    },
  },
}
