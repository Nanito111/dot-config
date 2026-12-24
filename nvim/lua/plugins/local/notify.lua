-- Notificaciones como toast (plugin-free): sobrescribe vim.notify para mostrar
-- ventanas flotantes apilables y auto-cerrables, con color e icono por nivel. La posición
-- se elige en el panel de configuración (ui.notify_position). Guarda historial y lo expone
-- con :Notifications.
local api = vim.api
local palette = require("config.palette")
local theme = require("config.theme")
local levels = vim.log.levels

local M = {}

-- ── Colores por nivel ──────────────────────────────────────────────
local function set_hl()
  local hl = api.nvim_set_hl
  hl(0, "NotifyInfo", { fg = palette.blue })
  hl(0, "NotifyWarn", { fg = palette.yellow })
  hl(0, "NotifyError", { fg = palette.red })
  hl(0, "NotifyDebug", { fg = palette.comment })
end
theme.register(set_hl)

-- nivel -> { grupo de color, icono, duración (ms) }
local LEVELS = {
  [levels.TRACE] = { hl = "NotifyDebug", icon = "\u{f0e7}", timeout = 3000 },
  [levels.DEBUG] = { hl = "NotifyDebug", icon = "\u{f188}", timeout = 3000 },
  [levels.INFO] = { hl = "NotifyInfo", icon = "\u{f05a}", timeout = 3000 },
  [levels.WARN] = { hl = "NotifyWarn", icon = "\u{f071}", timeout = 4000 },
  [levels.ERROR] = { hl = "NotifyError", icon = "\u{f057}", timeout = 5000 },
}

local MAX_W = 60 -- ancho máximo del toast
local active = {} -- toasts en pantalla (del borde hacia el centro)
local history = {} -- { { msg, level, time, hl, icon } }, máx 100

-- ── Utilidades ─────────────────────────────────────────────────────
-- Parte un texto en líneas y envuelve las que pasen de `w` columnas
local function to_lines(msg, w)
  local out = {}
  for line in (msg .. "\n"):gmatch("(.-)\n") do
    if line == "" then
      out[#out + 1] = ""
    else
      while vim.fn.strdisplaywidth(line) > w do
        out[#out + 1] = vim.fn.strcharpart(line, 0, w)
        line = vim.fn.strcharpart(line, w)
      end
      out[#out + 1] = line
    end
  end
  return out
end

-- ── Posición ───────────────────────────────────────────────────────
local POSITIONS = { "top-left", "top-center", "top-right", "bottom-left", "bottom-center", "bottom-right" }
local settings = require("config.settings")
local DEFAULT_POSITION = settings.DEFAULTS["ui.notify_position"]

local function valid_position(pos)
  return vim.tbl_contains(POSITIONS, pos) and pos or DEFAULT_POSITION
end
local position = valid_position(settings.value("ui.notify_position", DEFAULT_POSITION))

-- Config de ventana de un toast separado `offset` filas del borde (superior o inferior)
local function placement(width, height, offset)
  local bottom = vim.startswith(position, "bottom")
  local anchor, col = "W", 1
  if vim.endswith(position, "right") then
    anchor, col = "E", vim.o.columns - 1
  elseif vim.endswith(position, "center") then
    col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)) -- 2 = bordes laterales
  end
  return {
    relative = "editor",
    anchor = (bottom and "S" or "N") .. anchor,
    -- abajo: por encima de la statusline y de la línea de comandos
    row = bottom and (vim.o.lines - vim.o.cmdheight - 1 - offset) or (1 + offset),
    col = col,
    width = width,
    height = height,
  }
end

-- Recoloca todos los toasts activos, apilados desde el borde elegido
local function reflow()
  local offset = 0
  for _, t in ipairs(active) do
    if t.win and api.nvim_win_is_valid(t.win) then
      api.nvim_win_set_config(t.win, placement(t.width, t.height, offset))
      offset = offset + t.height + 2 -- alto + bordes
    end
  end
end

local function dismiss(toast)
  if toast.dismissed then
    return -- evitar doble cierre (timer + cierre manual)
  end
  toast.dismissed = true
  if toast.timer then
    pcall(function()
      toast.timer:stop()
      toast.timer:close()
    end)
  end
  for i, t in ipairs(active) do
    if t == toast then
      table.remove(active, i)
      break
    end
  end
  if toast.win and api.nvim_win_is_valid(toast.win) then
    pcall(api.nvim_win_close, toast.win, true)
  end
  reflow()
end

-- Descarta TODOS los toasts visibles ahora mismo (el historial se conserva)
function M.dismiss_all()
  local copy = {}
  for i, t in ipairs(active) do
    copy[i] = t
  end
  for _, t in ipairs(copy) do
    dismiss(t)
  end
end

-- ── Mostrar un toast ───────────────────────────────────────────────
local function show(msg, level, opts)
  opts = opts or {}
  level = level or levels.INFO
  local L = LEVELS[level] or LEVELS[levels.INFO]

  -- historial
  -- ephemeral = do not save in history
  if not opts.ephemeral then
    history[#history + 1] = { msg = msg, level = level, time = os.date("%H:%M:%S"), hl = L.hl, icon = L.icon }
    if #history > 100 then
      table.remove(history, 1)
    end
  end

  local lines = to_lines(msg, MAX_W)
  local body = {}
  local width = 1
  for _, l in ipairs(lines) do
    body[#body + 1] = " " .. l
    width = math.max(width, vim.fn.strdisplaywidth(l) + 1)
  end

  local title = string.format(" %s %s ", L.icon, opts.title or "")
  width = math.min(MAX_W + 2, math.max(width + 1, vim.fn.strdisplaywidth(title)))

  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(buf, 0, -1, false, body)
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"

  local config = vim.tbl_extend("error", placement(width, #body, 0), {
    style = "minimal",
    title = title,
    title_pos = "left",
    focusable = false,
    noautocmd = true,
    zindex = 200,
  })
  local win = api.nvim_open_win(buf, false, config)
  require("plugins.local.ui.win").set_opts(win, {
    winhighlight = "NormalFloat:NormalFloat,FloatBorder:" .. L.hl .. ",FloatTitle:" .. L.hl,
    wrap = false,
  })

  local toast = { win = win, height = #body, width = width }
  active[#active + 1] = toast
  reflow()

  toast.timer = vim.defer_fn(function()
    dismiss(toast)
  end, opts.timeout or L.timeout)
  return toast
end

-- ── Posición: API para el panel de configuración ───────────────────
function M.positions()
  return vim.deepcopy(POSITIONS)
end

function M.get_position()
  return position
end

-- Mueve los toasts y muestra uno de ejemplo en la nueva posición (vista previa, sin guardar)
local sample
function M.apply_position(pos)
  position = valid_position(pos)
  if sample then
    dismiss(sample)
  end
  reflow()
  sample = show("Notifications appear here", levels.INFO, { title = "Preview", ephemeral = true, timeout = 2000 })
end

function M.set_position(pos)
  M.apply_position(pos)
  settings.record("ui.notify_position", position)
end

-- ── Override de vim.notify ─────────────────────────────────────────
-- Se ejecuta en vim.schedule para ser seguro desde contextos async/fast.
vim.notify = function(msg, level, opts) ---@diagnostic disable-line
  if type(msg) == "table" then
    msg = table.concat(msg, "\n")
  end
  msg = tostring(msg)
  vim.schedule(function()
    show(msg, level, opts)
  end)
end

-- ── Historial (:Notifications) ─────────────────────────────────────
function M.show_history()
  if #history == 0 then
    vim.notify("No notifications yet", nil, { ephemeral = true })
    return
  end
  local lines, hls = {}, {}
  for i = #history, 1, -1 do -- más reciente arriba
    local h = history[i]
    local first = true
    for _, l in ipairs(to_lines(tostring(h.msg), MAX_W)) do
      if first then
        lines[#lines + 1] = string.format(" %s %s  %s", h.time, h.icon, l)
        first = false
      else
        lines[#lines + 1] = "            " .. l
      end
      hls[#hls + 1] = h.hl
    end
  end

  local width = 1
  for _, l in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(l))
  end
  width = math.min(width + 1, math.floor(vim.o.columns * 0.8))
  local height = math.min(#lines, math.floor(vim.o.lines * 0.6))

  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  local ns = api.nvim_create_namespace("notify_history")
  for i, hl in ipairs(hls) do
    api.nvim_buf_set_extmark(buf, ns, i - 1, 0, {
      end_row = i,
      end_col = 0,
      hl_group = hl,
    })
  end
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"

  require("plugins.local.ui").float.open({
    buf = buf,
    enter = true,
    width = width,
    height = height,
    title = " Notifications ",
    title_pos = "center",
    wo = { cursorline = true },
    close_keys = { "q", "<Esc>" },
  })
end

-- Vacía el historial (no afecta los toasts en pantalla)
function M.clear_history()
  history = {}
end

api.nvim_create_user_command("Notifications", M.show_history, {
  desc = "View the notification history",
})

api.nvim_create_user_command("NotificationsClear", function(o)
  M.dismiss_all() -- cerrar los toasts visibles
  if o.bang then
    M.clear_history() -- :NotificationsClear! también borra el historial
  end
end, {
  bang = true,
  desc = "Close visible toasts (with ! also clears the history)",
})

-- Recolocar al redimensionar (cambian los bordes y el centro)
api.nvim_create_autocmd("VimResized", {
  group = api.nvim_create_augroup("Notify", { clear = true }),
  callback = reflow,
})

return M
