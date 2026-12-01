-- Vista de COMANDOS para el sidebar (comparte panel con explorador/settings/mason, <Tab>).
-- Lista todos los comandos de usuario con su descripción y un buscador en vivo en la cabecera
-- (igual que el panel de settings): / enfoca el campo, filtra al tipear, Esc lo limpia. ⏎ sobre
-- un comando lo ejecuta en la ventana de edición; si el comando pide argumentos, en vez de
-- ejecutarlo prellena la línea de comandos (:Nombre ) para que se completen a mano.
local api = vim.api
local palette = require("config.palette")
local theme = require("config.theme")
local ui = require("plugins.local.ui")

local M = {}
local ns = api.nvim_create_namespace("commands_view")

local views = {} -- [buf] = { win, rows, menu, query, searching, _busy }

local function set_hl()
  api.nvim_set_hl(0, "CommandsName", { fg = palette.fg, bold = true })
  api.nvim_set_hl(0, "CommandsDesc", { fg = palette.comment })
  api.nvim_set_hl(0, "CommandsSep", { fg = palette.comment })
  api.nvim_set_hl(0, "CommandsMarker", { fg = palette.blue, bold = true })
  api.nvim_set_hl(0, "CommandsHeader", { fg = palette.blue, bold = true })
  api.nvim_set_hl(0, "CommandsCursorLine", { bg = palette.bg_highlight, bold = true })
end
theme.register(set_hl)
set_hl()

local SEARCH_ICON = "\u{f002}" --
local RIGHT_PAD = 3

-- Todos los comandos de usuario (globales), ordenados por nombre. `definition` guarda la
-- descripción cuando el comando se creó con `desc` (el caso de toda la config).
local function collect()
  local list = {}
  for name, e in pairs(api.nvim_get_commands({})) do
    list[#list + 1] = { name = name, desc = (type(e.definition) == "string" and e.definition) or "", nargs = e.nargs }
  end
  table.sort(list, function(a, b)
    return a.name < b.name
  end)
  return list
end

local function matches(item, q)
  return item.name:lower():find(q, 1, true) ~= nil or item.desc:lower():find(q, 1, true) ~= nil
end

-- Trunca a `avail` columnas de display, con elipsis. desc es ASCII, así que basta cortar chars.
local function truncate(s, avail)
  if avail <= 1 then
    return ""
  end
  if vim.fn.strdisplaywidth(s) <= avail then
    return s
  end
  return vim.fn.strcharpart(s, 0, avail - 1) .. "\u{2026}"
end

-- Contenido: separador superior + una línea por comando (nombre + descripción tenue, alineada
-- en columna). Devuelve líneas, filas (item|false por línea), marcas y total de coincidencias.
local function build_content(width, query)
  local q = (query and query ~= "") and query:lower() or nil
  local lines, rows, marks = {}, {}, {}
  local function push(text, row)
    lines[#lines + 1] = text
    rows[#rows + 1] = row or false
  end

  local sep = string.rep("\u{2500}", math.max(width, 1))
  push(sep, nil)
  marks[#marks + 1] = { #lines - 1, 0, { end_col = #sep, hl_group = "CommandsSep" } }

  local items = {}
  for _, it in ipairs(collect()) do
    if not q or matches(it, q) then
      items[#items + 1] = it
    end
  end

  -- columna donde arranca la descripción (alineada al nombre más largo visible)
  local namew = 0
  for _, it in ipairs(items) do
    namew = math.max(namew, vim.fn.strdisplaywidth(it.name))
  end
  local desc_col = 2 + namew + 2

  for _, it in ipairs(items) do
    local label = "  " .. it.name
    local line, dstart = label, nil
    if it.desc ~= "" then
      local pad = math.max(1, desc_col - vim.fn.strdisplaywidth(label))
      local desc = truncate(it.desc, width - RIGHT_PAD - desc_col)
      if desc ~= "" then
        line = label .. string.rep(" ", pad) .. desc
        dstart = #label + pad
      end
    end
    push(line, it)
    local row = #lines - 1
    marks[#marks + 1] = { row, 0, { end_col = #label, hl_group = "CommandsName" } }
    if dstart then
      marks[#marks + 1] = { row, dstart, { end_col = #line, hl_group = "CommandsDesc" } }
    end
  end
  return lines, rows, marks, #items
end

-- ── Render ─────────────────────────────────────────────────────────
-- La línea 0 es el campo de búsqueda (editable en vivo con /). keep_input=true no la reescribe.
local function render(buf, keep_input)
  local v = views[buf]
  if not (v and api.nvim_buf_is_valid(buf)) then
    return
  end
  set_hl()
  local width = (v.win and api.nvim_win_is_valid(v.win)) and api.nvim_win_get_width(v.win) or 30
  local clines, crows, cmarks, total = build_content(width, v.query)

  vim.bo[buf].modifiable = true
  if keep_input then
    api.nvim_buf_set_lines(buf, 1, -1, false, clines)
  else
    -- con la búsqueda enfocada y vacía se siembra 1 espacio para que el cursor tenga sitio a
    -- la derecha del icono; el término se recorta en on_type, así que ese espacio no cuenta.
    local input_line = (v.searching and (v.query == nil or v.query == "")) and " " or (v.query or "")
    local all = { input_line }
    for _, l in ipairs(clines) do
      all[#all + 1] = l
    end
    api.nvim_buf_set_lines(buf, 0, -1, false, all)
  end
  vim.bo[buf].modifiable = v.searching == true

  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local shifted = {} -- el contenido va desplazado 1 fila (línea 0 = campo de búsqueda)
  for _, m in ipairs(cmarks) do
    shifted[#shifted + 1] = { m[1] + 1, m[2], m[3] }
  end
  ui.hl.line_marks(buf, ns, shifted)

  -- campo de búsqueda (línea 0): icono + placeholder + contador. En línea vacía el virt_text
  -- "inline" no se dibuja (no hay carácter al que anclarse), así que se usa "overlay".
  local line0 = api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
  local chunks = { { " " .. SEARCH_ICON .. "  ", "CommandsHeader" } }
  if line0 == "" and not v.searching then
    chunks[#chunks + 1] = { "Search commands  (/)", "CommandsDesc" }
  end
  api.nvim_buf_set_extmark(buf, ns, 0, 0, {
    virt_text = chunks,
    virt_text_pos = (line0 == "") and "overlay" or "inline",
  })
  if v.query and v.query ~= "" then
    local tail = total == 0 and "  no matches" or ("  (" .. total .. ")")
    api.nvim_buf_set_extmark(buf, ns, 0, 0, { virt_text = { { tail, "CommandsDesc" } }, virt_text_pos = "eol" })
  end

  v.rows = { false } -- la línea 0 (búsqueda) no es seleccionable por el imán
  for _, r in ipairs(crows) do
    v.rows[#v.rows + 1] = r
  end
  v.menu.set_rows(v.rows)
end

-- ── Imantar el cursor (delegado en ui.menu) ────────────────────────
function M.on_cursor(buf)
  local v = views[buf]
  if not v or v.searching then
    return -- mientras se escribe en el campo de búsqueda no se imanta el cursor
  end
  if v.menu then
    v.menu.on_cursor()
  end
end

-- ── Ejecutar ───────────────────────────────────────────────────────
-- Ventana de edición (no el sidebar ni un flotante): para correr ahí el comando elegido.
local function editor_win()
  local sb = require("plugins.local.sidebar")
  for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
    if w ~= sb.win() and api.nvim_win_get_config(w).relative == "" and not vim.wo[w].winfixwidth then
      return w
    end
  end
end

local function activate(buf)
  local v = views[buf]
  local it = v and v.menu and v.menu.current()
  if not (it and it.name) then
    return
  end
  local w = editor_win()
  if w then
    pcall(api.nvim_set_current_win, w)
  end
  if it.nargs == "1" or it.nargs == "+" then
    api.nvim_feedkeys(":" .. it.name .. " ", "n", false) -- requiere argumentos: prellenar la línea
  else
    vim.schedule(function()
      pcall(vim.cmd, it.name)
    end)
  end
end

-- ── Búsqueda / filtro (mismo patrón que el panel de settings) ───────
local function cursor_top(buf)
  local v = views[buf]
  if v and v.win and api.nvim_win_is_valid(v.win) then
    api.nvim_win_set_cursor(v.win, { 1, 0 })
  end
  M.on_cursor(buf)
end

local function search(buf)
  local v = views[buf]
  if not (v and v.win and api.nvim_win_is_valid(v.win)) then
    return
  end
  v.searching = true
  ui.win.set_opts(v.win, { cursorline = false })
  render(buf)
  api.nvim_win_set_cursor(v.win, { 1, 0 })
  vim.cmd("startinsert!")
end

local function clear_search(buf)
  local v = views[buf]
  if v and v.query and v.query ~= "" then
    v.query = nil
    render(buf)
    cursor_top(buf)
  end
end

local function on_type(buf)
  local v = views[buf]
  if not (v and v.searching) or v._busy then
    return
  end
  v._busy = true
  local raw = api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
  local q = vim.trim(raw)
  v.query = (q ~= "") and q or nil
  if q == "" then
    if raw ~= " " then
      api.nvim_buf_set_lines(buf, 0, 1, false, { " " })
    end
    pcall(api.nvim_win_set_cursor, v.win, { 1, 1 })
  end
  render(buf, true)
  v._busy = false
end

local function end_search(buf)
  local v = views[buf]
  if not (v and v.searching) then
    return
  end
  v.searching = false
  if v.win and api.nvim_win_is_valid(v.win) then
    ui.win.set_opts(v.win, { cursorline = true })
  end
  render(buf)
  cursor_top(buf)
end

-- ── Ciclo de vida ──────────────────────────────────────────────────
local function new_menu(buf)
  return ui.menu.new({
    buf = buf,
    get_win = function()
      return views[buf].win
    end,
    marker = { text = "\u{25b8}", hl = "CommandsMarker" },
  })
end

function M.create()
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "commands"
  vim.b[buf].completion = false -- sin autocompletado en el campo de búsqueda
  views[buf] = { rows = {} }
  views[buf].menu = new_menu(buf)

  local function map(lhs, fn)
    vim.keymap.set("n", lhs, function()
      fn(buf)
    end, { buffer = buf, silent = true, nowait = true })
  end
  map("<CR>", activate)
  map("/", search)
  map("<Esc>", clear_search)
  map("<Tab>", function()
    require("plugins.local.sidebar").next()
  end)
  map("<S-Tab>", function()
    require("plugins.local.sidebar").prev()
  end)
  map("q", function()
    require("plugins.local.sidebar").close()
  end)
  -- en el campo de búsqueda (inserción): ⏎ / ↓ salen a los resultados; sin saltos de línea
  vim.keymap.set("i", "<CR>", "<Esc>", { buffer = buf, nowait = true, silent = true })
  vim.keymap.set("i", "<Down>", "<Esc>", { buffer = buf, nowait = true, silent = true })

  api.nvim_create_autocmd("CursorMoved", {
    buffer = buf,
    callback = function()
      M.on_cursor(buf)
    end,
  })
  api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
    buffer = buf,
    callback = function()
      on_type(buf)
    end,
  })
  api.nvim_create_autocmd("InsertLeave", {
    buffer = buf,
    callback = function()
      end_search(buf)
    end,
  })
  api.nvim_create_autocmd("CursorMovedI", {
    buffer = buf,
    callback = function()
      local v = views[buf]
      if v and v.searching and v.win and api.nvim_win_get_cursor(v.win)[1] > 1 then
        vim.cmd("stopinsert")
      end
    end,
  })
  return buf
end

function M.attach(win, buf)
  if not (views[buf] and views[buf].menu) then -- defensivo (create() normalmente ya corrió)
    views[buf] = { rows = {} }
    views[buf].menu = new_menu(buf)
  end
  views[buf].win = win
  ui.win.set_opts(win, {
    winhighlight = "CursorLine:CommandsCursorLine",
    cursorline = true,
    number = false,
    relativenumber = false,
    signcolumn = "no",
    list = false,
    wrap = false,
  })
  render(buf)
  api.nvim_win_set_cursor(win, { 1, 0 })
  M.on_cursor(buf)
end

return M
