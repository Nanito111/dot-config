-- Perfilado del arranque: envuelve `require` durante la carga de init.lua para medir el tiempo
-- PROPIO de cada módulo (descontando el de sus hijos) y los totales. :StartupTime muestra el
-- total de init.lua, el tiempo hasta VimEnter y los módulos más lentos. Útil para ver si algún
-- require pesa de más. Solo mide los call-sites que usan el `require` global (toda la config).
local api = vim.api
local uv = vim.uv or vim.loop
local unpack = table.unpack or unpack
local M = {}

local records = {} -- name -> ns propios acumulados
local count = 0
local stack = {} -- acumulado de tiempo de los hijos, por nivel
local orig_require = nil
local t0, t_init, t_vimenter = nil, nil, nil

-- Envuelve require para cronometrar. start() es idempotente (no re-envuelve).
function M.start()
  if orig_require then
    return
  end
  t0 = uv.hrtime()
  orig_require = require
  _G.require = function(name)
    if package.loaded[name] ~= nil then
      return orig_require(name) -- ya cargado: sin coste que atribuir
    end
    local depth = #stack + 1
    stack[depth] = 0
    local started = uv.hrtime()
    local packed = { pcall(orig_require, name) }
    local elapsed = uv.hrtime() - started
    local child = stack[depth] or 0
    stack[depth] = nil
    if depth > 1 then
      stack[depth - 1] = (stack[depth - 1] or 0) + elapsed -- sumar al padre como "hijo"
    end
    if records[name] == nil then
      records[name] = 0
      count = count + 1
    end
    records[name] = records[name] + (elapsed - child)
    if not packed[1] then
      error(packed[2], 0) -- re-lanzar el error original (sin añadir posición)
    end
    return unpack(packed, 2, #packed)
  end
  -- tiempo hasta VimEnter (arranque completo, incluidos los plugins que cargan al inicio)
  api.nvim_create_autocmd("VimEnter", {
    once = true,
    callback = function()
      t_vimenter = uv.hrtime()
    end,
  })
end

-- Restaura el require original. Se llama al final de init.lua.
function M.stop()
  if not orig_require then
    return
  end
  _G.require = orig_require
  orig_require = nil
  t_init = uv.hrtime()
end

local function ms(ns)
  return ns and (ns / 1e6) or nil
end

-- ── Reporte (:StartupTime) ─────────────────────────────────────────
local TOP = 25

function M.report()
  if not t0 then
    vim.notify("Startup profiling did not run", vim.log.levels.WARN, { title = "StartupTime" })
    return
  end
  local items = {}
  for name, ns in pairs(records) do
    items[#items + 1] = { name = name, ns = ns }
  end
  table.sort(items, function(a, b)
    return a.ns > b.ns
  end)

  local lines, hl = {}, {} -- hl = { {row, "grupo"} } para resaltar cabeceras
  local function add(s)
    lines[#lines + 1] = s
  end
  local total_init = t_init and (t_init - t0) or (uv.hrtime() - t0)
  add(("  init.lua      %8.1f ms"):format(ms(total_init)))
  if t_vimenter then
    add(("  to VimEnter   %8.1f ms"):format(ms(t_vimenter - t0)))
  end
  add(("  modules       %8d"):format(count))
  add("")
  hl[#hl + 1] = { #lines, "Title" }
  add("  Slowest modules (self time)")

  local shown = math.min(TOP, #items)
  for i = 1, shown do
    local it = items[i]
    add(("  %5.1f ms  %s"):format(ms(it.ns), it.name))
  end
  if #items > shown then
    add(("  … and %d more"):format(#items - shown))
  end

  -- ancho = la línea más larga (acotado), alto = nº de líneas (acotado al editor)
  local width = 0
  for _, l in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(l))
  end
  width = math.min(width + 2, vim.o.columns - 4)
  local height = math.min(#lines, vim.o.lines - 6)

  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].filetype = "startuptime"
  local ns = api.nvim_create_namespace("startuptime")
  for _, h in ipairs(hl) do
    pcall(api.nvim_buf_set_extmark, buf, ns, h[1], 0, { line_hl_group = h[2] })
  end

  require("plugins.local.ui.float").open({
    buf = buf,
    width = width,
    height = height,
    enter = true,
    title = " Startup ",
    title_pos = "center",
    backdrop = true,
    close_keys = { "q", "<Esc>" },
    wo = { cursorline = true, wrap = false },
  })
end

return M
