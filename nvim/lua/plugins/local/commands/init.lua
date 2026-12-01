-- Lista de comandos como VISTA del sidebar (plugins.local.sidebar): comparte la ventana lateral
-- con explorador/settings/mason (alternables con <Tab>). Registra la vista y el punto de entrada
-- (:Commands, <leader>uc). Pensada como recordatorio buscable de los comandos de la config.
local sidebar = require("plugins.local.sidebar")
local M = {}

sidebar.register({
  id = "commands",
  order = 4,
  icon = "\u{f120}", -- >_ terminal: comandos
  filetype = "commands",
  create = function()
    return require("plugins.local.commands.view").create()
  end,
  attach = function(win, buf)
    require("plugins.local.commands.view").attach(win, buf)
  end,
})

function M.open()
  sidebar.open("commands")
end

vim.api.nvim_create_user_command("Commands", M.open, { desc = "Command list (searchable, sidebar)" })

return M
