-- Menú contextual (click derecho / PopUp) enriquecido, plugin-free. Reemplaza el PopUp por
-- defecto de Neovim y lo RECONSTRUYE según el buffer al abrirlo (autocomando MenuPopup): en el
-- explorador sus operaciones de archivo; en el resto, edición + acciones de la config (LSP,
-- buscar/reemplazar, git, diagnósticos, pickers). mousemodel=popup_setpos posiciona el cursor en
-- el ítem clickeado antes de abrir, así la acción recae sobre lo que se clickeó.
local M = {}

-- Define una entrada del menú. `modes` es el prefijo de modo ("a"/"n"/"v"/"i"), `pri` la
-- prioridad punteada por nivel (controla el orden), `path` el nombre con el '.' como
-- separador (los espacios se escapan solos) y `rhs` la acción.
local function item(modes, pri, path, rhs)
  local name = path:gsub(" ", "\\ ")
  pcall(vim.cmd, string.format("%snoremenu %s %s %s", modes, pri, name, rhs))
end

local function sep(pri, path)
  item("a", pri, path, "<Nop>")
  item("i", pri, path, "<Nop>")
end

-- Acción basada en <Cmd> (se comporta igual en cualquier modo): se define para normal/
-- visual/select/op-pending y para inserción (saliendo a normal antes de ejecutar).
local function act(pri, path, rhs)
  item("a", pri, path, rhs)
  item("i", pri, path, "<C-\\><C-N>" .. rhs)
end

local LUA = "<Cmd>lua "

-- Iconos (nerd-font) para las entradas; se anteponen al nombre con un espacio.
local I = {
  copy = "\u{f0c5}",
  cut = "\u{f0c4}",
  paste = "\u{f0ea}",
  select = "\u{f0c9}",
  code = "\u{f121}",
  def = "\u{f0a9}",
  ref = "\u{f0c1}",
  doc = "\u{f02d}",
  rename = "\u{f044}",
  action = "\u{f0e7}",
  format = "\u{f0d0}",
  search = "\u{f002}",
  replace = "\u{f0ec}",
  file = "\u{f15b}",
  buffers = "\u{f0ca}",
  git = "\u{f1d3}",
  blame = "\u{f05a}",
  down = "\u{f063}",
  up = "\u{f062}",
  diag = "\u{f188}",
  eye = "\u{f06e}",
  list = "\u{f03a}",
  browser = "\u{f0ac}",
  inspect = "\u{f129}",
  open = "\u{f07c}",
  new = "\u{f067}",
  trash = "\u{f1f8}",
  path = "\u{f0c1}",
  terminal = "\u{f489}",
  cwd = "\u{f07b}",
  system = "\u{f08e}",
  workspace = "\u{f009}",
}

-- ── Menú del editor (buffers de código/texto) ─────────────────────────
local function build_editor()
  -- edición común: en normal/insert sobre la línea; en visual sobre la selección
  item("n", "500.10", "PopUp." .. I.copy .. " Copy", '"+yy')
  item("v", "500.10", "PopUp." .. I.copy .. " Copy", '"+y')
  item("i", "500.10", "PopUp." .. I.copy .. " Copy", '<C-\\><C-O>"+yy')
  item("n", "500.20", "PopUp." .. I.cut .. " Cut", '"+dd')
  item("v", "500.20", "PopUp." .. I.cut .. " Cut", '"+x')
  item("i", "500.20", "PopUp." .. I.cut .. " Cut", '<C-\\><C-O>"+dd')
  item("n", "500.30", "PopUp." .. I.paste .. " Paste", '"+gP')
  item("v", "500.30", "PopUp." .. I.paste .. " Paste", '"+P')
  item("i", "500.30", "PopUp." .. I.paste .. " Paste", "<C-R>+")
  item("n", "500.40", "PopUp." .. I.select .. " Select all", "ggVG")
  item("v", "500.40", "PopUp." .. I.select .. " Select all", "ggVG")
  item("i", "500.40", "PopUp." .. I.select .. " Select all", "<C-\\><C-N>ggVG")
  sep("500.45", "PopUp.-sep1-")

  -- Código (LSP): solo si hay un servidor adjunto al buffer
  if next(vim.lsp.get_clients({ bufnr = 0 })) ~= nil then
    local C = "PopUp." .. I.code .. " Code."
    act("500.50.10", C .. I.def .. " Go to definition", LUA .. "vim.lsp.buf.definition()<CR>")
    act("500.50.20", C .. I.ref .. " References", LUA .. "vim.lsp.buf.references()<CR>")
    act("500.50.30", C .. I.doc .. " Documentation", LUA .. "vim.lsp.buf.hover()<CR>")
    act("500.50.40", C .. I.rename .. " Rename", LUA .. "require('plugins.local.lsprename').rename()<CR>")
    act("500.50.50", C .. I.action .. " Code action", LUA .. "vim.lsp.buf.code_action()<CR>")
    act("500.50.60", C .. I.format .. " Format", LUA .. "require('config.format').format()<CR>")
  end

  -- Buscar / Reemplazar
  local S = "PopUp." .. I.search .. " Search."
  act("500.60.10", S .. I.replace .. " Replace (file)", LUA .. "require('plugins.local.replace').open(vim.fn.expand('<cword>'))<CR>")
  act("500.60.20", S .. I.replace .. " Replace (workspace)", LUA .. "require('plugins.local.wreplace').open(vim.fn.expand('<cword>'))<CR>")
  sep("500.60.30", S .. "-sep-")
  act("500.60.40", S .. I.file .. " Files", "<Cmd>Files<CR>")
  act("500.60.50", S .. I.search .. " In files (grep)", "<Cmd>Grep<CR>")
  act("500.60.60", S .. I.buffers .. " Buffers", "<Cmd>Buffers<CR>")

  -- Git
  local G = "PopUp." .. I.git .. " Git."
  act("500.70.10", G .. I.blame .. " Line blame", "<Cmd>GitBlame<CR>")
  act("500.70.20", G .. I.down .. " Next change", LUA .. "require('plugins.local.git').next_hunk()<CR>")
  act("500.70.30", G .. I.up .. " Previous change", LUA .. "require('plugins.local.git').prev_hunk()<CR>")

  -- Diagnósticos
  local D = "PopUp." .. I.diag .. " Diagnostics."
  act("500.80.10", D .. I.eye .. " Show (float)", LUA .. "vim.diagnostic.open_float()<CR>")
  act("500.80.20", D .. I.list .. " All (quickfix)", LUA .. "vim.diagnostic.setqflist()<CR>")

  sep("500.90", "PopUp.-sep2-")
  act("500.91", "PopUp." .. I.browser .. " Open in browser", LUA .. "pcall(vim.ui.open, vim.fn.expand('<cfile>'))<CR>")
  act("500.92", "PopUp." .. I.inspect .. " Inspect", "<Cmd>Inspect<CR>")
end

-- ── Menú del explorador (operaciones de archivo) ──────────────────────
local function build_explorer()
  local A = LUA .. "require('plugins.local.explorer.actions')."
  act("500.10", "PopUp." .. I.open .. " Open", A .. "on_enter()<CR>")
  sep("500.15", "PopUp.-sep1-")
  act("500.20", "PopUp." .. I.new .. " New file or folder", A .. "create()<CR>")
  act("500.30", "PopUp." .. I.rename .. " Rename", A .. "rename()<CR>")
  act("500.40", "PopUp." .. I.trash .. " Delete", A .. "delete()<CR>")
  sep("500.45", "PopUp.-sep2-")
  act("500.50", "PopUp." .. I.cut .. " Cut", A .. "cut()<CR>")
  act("500.60", "PopUp." .. I.copy .. " Copy", A .. "copy()<CR>")
  act("500.70", "PopUp." .. I.paste .. " Paste", A .. "paste()<CR>")
  sep("500.75", "PopUp.-sep3-")
  local P = "PopUp." .. I.path .. " Copy path."
  act("500.80.10", P .. "Absolute", A .. "copy_path('abs')<CR>")
  act("500.80.20", P .. "Relative", A .. "copy_path('rel')<CR>")
  act("500.80.30", P .. "Name", A .. "copy_path('name')<CR>")
  act("500.90", "PopUp." .. I.terminal .. " Open terminal here", A .. "open_terminal()<CR>")
  act("500.91", "PopUp." .. I.workspace .. " Create workspace from folder", A .. "create_workspace()<CR>")
  act("500.92", "PopUp." .. I.cwd .. " Set folder as cwd", A .. "set_cwd()<CR>")
  act("500.93", "PopUp." .. I.system .. " Open in system", A .. "open_in_system()<CR>")
end

function M.setup()
  vim.o.mousemodel = "popup_setpos" -- click derecho: posiciona el cursor y abre el PopUp
  -- Los defaults de Neovim traen un autocomando MenuPopup que habilita/deshabilita las entradas
  -- por su nombre en inglés; como reconstruimos el menú, se desactiva ese grupo.
  pcall(vim.api.nvim_clear_autocmds, { group = "nvim.popupmenu" })

  local grp = vim.api.nvim_create_augroup("ContextMenu", { clear = true })
  vim.api.nvim_create_autocmd("MenuPopup", {
    group = grp,
    desc = "Reconstruir el PopUp según el buffer",
    callback = function()
      pcall(vim.cmd, "silent! aunmenu PopUp") -- partir limpio
      if vim.bo.filetype == "explorer" then
        build_explorer()
      else
        build_editor()
      end
    end,
  })
end

M.setup()
return M
