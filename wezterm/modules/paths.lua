local wezterm = require 'wezterm'

local M = {}

local path_separator = package.config:sub(1, 1)

local function normalize_separators(path)
  return (path:gsub('[\\/]+', path_separator))
end

function M.join(...)
  local parts = { ... }
  local path = ''

  for _, part in ipairs(parts) do
    if part ~= nil and part ~= '' then
      part = tostring(part)

      if path == '' then
        path = part
      else
        path = path:gsub('[\\/]+$', '') .. path_separator .. part:gsub('^[\\/]+', '')
      end
    end
  end

  return normalize_separators(path)
end

function M.dirname(path)
  local normalized = normalize_separators(path):gsub('[\\/]+$', '')
  local index = normalized:match('^.*()[\\/]')

  if index == nil then
    return '.'
  end

  return normalized:sub(1, index - 1)
end

local function trim(value)
  return (value:gsub('^%s+', ''):gsub('%s+$', ''))
end

local function read_file(path)
  local file, error_message = io.open(path, 'r')

  if file == nil then
    error('Unable to read dotfiles path contract: ' .. path .. ' (' .. tostring(error_message) .. ')')
  end

  local content = file:read('*a')
  file:close()

  return content
end

local function parse_path_contract(content, path)
  local contract = {}
  local section = nil
  local line_number = 0

  for line in (content .. '\n'):gmatch('([^\r\n]*)\r?\n') do
    line_number = line_number + 1

    local trimmed = trim(line)

    if trimmed ~= '' and not trimmed:match('^[#;]') then
      local section_name = trimmed:match('^%[([%a][%w_-]*)%]$')

      if section_name ~= nil then
        section = section_name
        contract[section] = contract[section] or {}
      else
        if section == nil then
          error('Invalid dotfiles path contract line ' .. line_number .. ' in ' .. path .. ': value appears before a section')
        end

        local key, value = trimmed:match('^([%a][%w_]*)%s*=%s*(.+)$')

        if key == nil then
          error('Invalid dotfiles path contract line ' .. line_number .. ' in ' .. path .. ': ' .. line)
        end

        contract[section][key] = trim(value)
      end
    end
  end

  return contract
end

local function require_source_path(source, key)
  local relative_path = source[key]

  if relative_path == nil or relative_path == '' then
    error('Dotfiles path contract is missing source path ' .. key)
  end

  if relative_path:match('^%a:[\\/]') or relative_path:match('^[\\/]') then
    error('Dotfiles source path contract must use relative paths: ' .. relative_path)
  end

  return M.join(M.root, relative_path)
end

local config_wezterm = normalize_separators(wezterm.GLOBAL.dotfiles_wezterm_config_dir or wezterm.config_dir)
M.root = M.dirname(config_wezterm)

local contract_path = M.join(M.root, 'dotfiles.paths')
local contract = parse_path_contract(read_file(contract_path), contract_path)
local source = contract.source

if source == nil then
  error('Dotfiles path contract does not contain a [source] section: ' .. contract_path)
end

M.powershell = require_source_path(source, 'PowerShell')
M.powershell_profile = require_source_path(source, 'PowerShellProfile')
M.powershell_modules = require_source_path(source, 'PowerShellModules')
M.scripts = require_source_path(source, 'Scripts')
M.wezterm = require_source_path(source, 'WezTerm')
M.wezterm_config = require_source_path(source, 'WezTermConfig')
M.oh_my_posh = require_source_path(source, 'OhMyPosh')
M.oh_my_posh_config = require_source_path(source, 'OhMyPoshConfig')
M.media = require_source_path(source, 'Media')
M.terminal_theme = require_source_path(source, 'TerminalTheme')
M.cpu_temperature_probe = require_source_path(source, 'CpuTemperatureProbe')

return M
