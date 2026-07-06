local M = {}

function M.apply_to_config(config)
  config.default_prog = { 'pwsh.exe', '-NoLogo' }
end

return M
