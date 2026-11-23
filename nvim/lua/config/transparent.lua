-- Fondo transparente del editor: limpia el fondo de los grupos base para que se vea a través
-- (p. ej. una terminal con transparencia/blur). Se reaplica en cada ColorScheme y en
-- :ReloadConfig (vía config.theme). Los flotantes y el gutter los deriva config.highlights del
-- fondo de Normal (que aquí dejamos sin fondo), por eso este módulo se registra ANTES que él.
-- La statusline tiene su propio preset "transparent" si se la quiere también sin fondo.
local M = {}
local theme = require("config.theme")

local GROUPS = {
  "Normal",
  "NormalNC",
  "EndOfBuffer",
  "NonText",
  "Whitespace",
  "SignColumn",
  "FoldColumn",
  "LineNr",
  "LineNrAbove",
  "LineNrBelow",
  "NormalFloat",
  "FloatBorder",
}

function M.enabled()
  return require("config.settings").value("ui.transparent", false) == true
end

-- Limpia el fondo de los grupos (corre ahora y en cada ColorScheme; no-op si está desactivado).
local function apply()
  if not M.enabled() then
    return
  end
  for _, g in ipairs(GROUPS) do
    local h = vim.api.nvim_get_hl(0, { name = g, link = false })
    h.bg, h.ctermbg = "NONE", "NONE"
    vim.api.nvim_set_hl(0, g, h)
  end
end

function M.setup()
  theme.register(apply)
  vim.api.nvim_create_user_command("Transparent", function()
    M.toggle()
  end, { desc = "Toggle transparent background" })
end

-- Cambia el estado y reaplica el tema (al apagar hay que restaurar el fondo del colorscheme).
function M.set(v)
  require("config.settings").record("ui.transparent", v == true, false)
  require("config.themes").setup()
end

function M.toggle()
  M.set(not M.enabled())
end

return M
