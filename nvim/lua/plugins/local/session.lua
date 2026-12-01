-- Sesión por workspace: recuerda los archivos abiertos (y la línea del cursor) de cada
-- workspace, indexados por su cwd, y los reabre al volver a ese workspace. NO guarda el layout
-- de ventanas (el sidebar/dashboard se recrean solos): solo los buffers de archivo, que es lo
-- que de verdad se pierde al cerrar. Se guarda al salir de Neovim y se restaura al crear un
-- workspace (<leader>sn, :Workspace, "create workspace from folder") y al arrancar sin argumentos.
local api = vim.api
local workspaces = require("config.workspaces")
local M = {}

local FILE = vim.fn.stdpath("data") .. "/workspace-sessions.json"

function M.enabled()
  return require("config.settings").value("workspace.restore_session", true)
end
function M.set(v)
  require("config.settings").record("workspace.restore_session", v, true)
end

-- ── Almacén en disco (json { [cwd] = { name, files = {{path, line}}, active } }) ──
local function read_store()
  if vim.fn.filereadable(FILE) ~= 1 then
    return {}
  end
  local ok, lines = pcall(vim.fn.readfile, FILE)
  local raw = (ok and lines) and table.concat(lines, "\n") or ""
  if raw == "" then
    return {}
  end
  local dok, tbl = pcall(vim.json.decode, raw)
  return (dok and type(tbl) == "table") and tbl or {}
end

local function write_store(store)
  local ok, enc = pcall(vim.json.encode, store)
  if ok then
    pcall(vim.fn.writefile, { enc }, FILE)
  end
end

-- Línea del cursor de un buffer: la de la ventana que lo muestra, o la marca `"` si está oculto.
local function cursor_line(buf)
  for _, w in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_get_buf(w) == buf then
      return api.nvim_win_get_cursor(w)[1]
    end
  end
  local m = api.nvim_buf_get_mark(buf, '"')
  return (m and m[1] > 0) and m[1] or 1
end

-- Ventana de edición normal (no el sidebar ni un flotante) de la tab actual.
local function editor_win()
  local sb = require("plugins.local.sidebar")
  for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
    if w ~= sb.win() and api.nvim_win_get_config(w).relative == "" and not vim.wo[w].winfixwidth then
      return w
    end
  end
  return api.nvim_get_current_win()
end

-- ── Guardar / restaurar ────────────────────────────────────────────
-- Guarda la sesión de todos los workspaces abiertos (fusiona con lo ya guardado: no borra las
-- sesiones de workspaces que no estén abiertos ahora). Un workspace sin archivos se olvida.
function M.save_all()
  if not M.enabled() then
    return
  end
  local store = read_store()
  local active = api.nvim_get_current_buf()
  for _, snap in ipairs(require("plugins.local.workspace").snapshot_tabs()) do
    if snap.cwd and snap.cwd ~= "" then
      local files, active_path = {}, nil
      for _, buf in ipairs(snap.files) do
        local name = api.nvim_buf_get_name(buf)
        if name ~= "" and vim.fn.filereadable(name) == 1 then
          local path = vim.fn.fnamemodify(name, ":p")
          files[#files + 1] = { path = path, line = cursor_line(buf) }
          if buf == active then
            active_path = path
          end
        end
      end
      local key = workspaces.norm(snap.cwd)
      store[key] = (#files > 0) and { name = snap.name, files = files, active = active_path } or nil
    end
  end
  write_store(store)
end

-- Reabre, en la ventana de edición de la tab actual, los archivos guardados para `dir`.
-- Devuelve true si abrió al menos uno. No hace nada si la restauración está desactivada.
function M.restore_into_current(dir)
  if not M.enabled() or not dir or dir == "" then
    return false
  end
  local entry = read_store()[workspaces.norm(dir)]
  if not (entry and type(entry.files) == "table" and #entry.files > 0) then
    return false
  end
  local win = editor_win()
  api.nvim_set_current_win(win)
  local opened = {}
  for _, f in ipairs(entry.files) do
    if type(f) == "table" and f.path and vim.fn.filereadable(f.path) == 1 then
      local ok = pcall(vim.cmd, "edit " .. vim.fn.fnameescape(f.path))
      if ok then
        local buf = api.nvim_get_current_buf()
        if f.line then
          pcall(api.nvim_win_set_cursor, win, { math.min(f.line, api.nvim_buf_line_count(buf)), 0 })
        end
        opened[f.path] = buf
      end
    end
  end
  -- dejar visible el archivo que estaba activo (si no, queda el último abierto)
  local target = entry.active and opened[entry.active]
  if target and api.nvim_buf_is_valid(target) then
    pcall(api.nvim_win_set_buf, win, target)
  end
  return next(opened) ~= nil
end

-- Olvida la sesión guardada del workspace actual (cwd de la tab).
function M.clear_current()
  local store = read_store()
  local key = workspaces.norm(vim.fn.getcwd())
  if store[key] then
    store[key] = nil
    write_store(store)
    vim.notify("Saved session for this workspace cleared", vim.log.levels.INFO, { title = "Workspace" })
  else
    vim.notify("No saved session for this workspace", vim.log.levels.WARN, { title = "Workspace" })
  end
end

-- ── Enganches ──────────────────────────────────────────────────────
local group = api.nvim_create_augroup("WorkspaceSession", { clear = true })

api.nvim_create_autocmd("VimLeavePre", {
  group = group,
  desc = "Save each workspace's open files on exit",
  callback = function()
    pcall(M.save_all) -- nunca bloquear la salida de Neovim
  end,
})

-- Al arrancar sin argumentos, restaurar la sesión del workspace inicial (cwd de lanzamiento).
api.nvim_create_autocmd("VimEnter", {
  group = group,
  once = true,
  desc = "Restore the initial workspace session on launch",
  callback = function()
    if vim.fn.argc() > 0 or not M.enabled() then
      return -- se abrieron archivos explícitos, o la restauración está desactivada
    end
    vim.schedule(function()
      pcall(M.restore_into_current, vim.fn.getcwd())
    end)
  end,
})

return M
