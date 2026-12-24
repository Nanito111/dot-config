-- Componentes de la statusline. Cada uno es  ctx -> segmento | nil.
-- Para añadir uno nuevo: define la función aquí y agrégalo al LAYOUT en init.lua.
local api = vim.api
local icons = require("config.icons")
local cfg = require("plugins.local.statusline.config")

local M = {}

-- Nombres legibles de cada modo
local modes = {
  n = "NORMAL",
  no = "OP-PENDING",
  v = "VISUAL",
  V = "V-LINE",
  ["\22"] = "V-BLOCK", -- <C-v>
  s = "SELECT",
  S = "S-LINE",
  ["\19"] = "S-BLOCK", -- <C-s>
  i = "INSERT",
  ic = "INSERT",
  R = "REPLACE",
  Rv = "V-REPLACE",
  c = "COMMAND",
  cv = "EX",
  r = "PROMPT",
  rm = "MORE",
  ["r?"] = "CONFIRM",
  ["!"] = "SHELL",
  t = "TERMINAL",
}

-- Ancho fijo del cuadro de modo = etiqueta más larga (para que no cambie de tamaño)
local MODE_W = 0
for _, name in pairs(modes) do
  MODE_W = math.max(MODE_W, #name)
end

-- Grupo de resaltado según el modo (también lo usa el % de la derecha)
local function mode_color(m)
  local c = m:sub(1, 1)
  if c == "i" then
    return "StInsert"
  elseif c == "v" or c == "V" or c == "\22" or c == "s" or c == "S" or c == "\19" then
    return "StVisual"
  elseif c == "R" then
    return "StReplace"
  elseif c == "c" or c == "!" then
    return "StCommand"
  elseif c == "t" then
    return "StTerminal"
  end
  return "StNormal"
end

-- Contexto compartido, calculado una vez por render (lo recibe cada componente)
function M.context()
  local m = api.nvim_get_mode().mode
  return { mode = m, color = mode_color(m) }
end

-- Handlers de clic del componente `indent` (dos botones). Globales porque la
-- statusline los referencia como v:lua.<nombre>. Reciben (minwid, clicks, botón, mods).
-- Botón 1 (tipo): alterna espacios <-> tabs en el buffer actual.
function _G.statusline_indent_type_click()
  vim.bo.expandtab = not vim.bo.expandtab
  vim.cmd("redrawstatus")
end
-- Botón 2 (cantidad): cicla el ancho 2 -> 4 -> 8 (clic derecho, al revés).
function _G.statusline_indent_amount_click(_, _, button)
  local steps = { 2, 4, 8 }
  local cur = vim.bo.shiftwidth
  if cur <= 0 then
    cur = vim.bo.tabstop
  end
  local idx = 1
  for i, v in ipairs(steps) do
    if v == cur then
      idx = i
    end
  end
  local dir = (button == "r") and -1 or 1
  local w = steps[((idx - 1 + dir) % #steps) + 1]
  vim.bo.shiftwidth = w
  vim.bo.tabstop = w
  vim.cmd("redrawstatus")
end

-- Botón del componente `envcloak`: oculta/muestra los valores de los archivos dotenv.
function _G.statusline_envcloak_click()
  require("plugins.local.envcloak").toggle()
end

-- ── Componentes ────────────────────────────────────────────────────
-- Frame actual del spinner del linter. El índice lo avanza un timer en init.lua mientras
-- nvim-lint esté analizando; aquí solo se lee para pintar el frame vigente.
M.spinner_index = 1
function M.spinner_frame()
  local s = cfg.spinner
  return s[(M.spinner_index - 1) % #s + 1]
end

M.components = {
  -- cuadro de modo (centro), coloreado según el modo
  mode = function(ctx)
    return { text = modes[ctx.mode] or ctx.mode:upper(), hl = ctx.color, width = MODE_W, align = "c" }
  end,

  -- rama de git del workspace (cwd de la tab; la cachea init en vim.t.gitbranch);
  -- muestra ahead/behind vs upstream. vim.t.gitbranch: nil = aún sin calcular (se oculta),
  -- "" = el cwd no es un repo (icono atenuado), "<rama>" = repo.
  git = function()
    local b = vim.t.gitbranch
    if b == nil then
      return nil
    end
    if b == "" then
      return { raw = "%#StGitOff#" .. cfg.icons.no_repo .. " not found", hl = "StGit", align = "l" }
    end
    local text = cfg.icons.branch .. " " .. b
    local ahead, behind = vim.t.gitahead or 0, vim.t.gitbehind or 0
    if ahead > 0 then
      text = text .. " " .. cfg.icons.ahead .. ahead
    end
    if behind > 0 then
      text = text .. " " .. cfg.icons.behind .. behind
    end
    return { text = text, hl = "StGit", align = "l", min_width = 14 }
  end,

  -- contador de cambios sin stagear del archivo actual: +añadidas ~cambiadas -quitadas,
  -- cada una con su color (verde/amarillo/rojo sobre el fondo de la píldora de git). Siempre
  -- visible (aunque sea 0); solo se oculta si el archivo no está rastreado por git.
  gitdiff = function()
    local s = require("plugins.local.git").summary(0)
    if not s then
      return nil
    end
    local raw = "%#StGitAdd#+"
      .. (s.added or 0)
      .. " %#StGitChange#~"
      .. (s.changed or 0)
      .. " %#StGitDelete#-"
      .. (s.removed or 0)
    -- ancho mínimo para que crecer de 1 a 2 dígitos no desplace a los vecinos
    return { raw = raw, hl = "StGit", min_width = 14, align = "l" }
  end,

  -- etiqueta solo para buffers especiales (terminal/explorador) y [No Name];
  -- los archivos con nombre muestran su ruta en el winbar (breadcrumbs)
  label = function()
    local ft = vim.bo.filetype
    local text
    if ft == "explorer" then
      text = "explorador"
    elseif ft == "dashboard" then
      return nil
    elseif vim.bo.buftype == "terminal" then
      return nil -- el nombre de la terminal ya no va aquí (lo muestra el winbar)
    else
      local name = api.nvim_buf_get_name(0)
      if name == "" then
        text = "[No Name]"
      else
        return nil -- archivo con nombre: lo muestra el winbar
      end
    end
    return { text = text, hl = "StFile", align = "l", min_width = 12 }
  end,

  -- filetype: icono + extensión corta (o term/files para buffers especiales)
  filetype = function()
    local ft
    if vim.bo.buftype == "terminal" then
      ft = cfg.icons.terminal .. " term"
    elseif vim.bo.filetype == "explorer" then
      ft = cfg.icons.files .. " files"
    else
      local fname = api.nvim_buf_get_name(0)
      local short = icons.ext(fname) or (vim.bo.filetype ~= "" and vim.bo.filetype) or "—"
      ft = icons.icon(fname) .. " " .. short
    end
    return { text = ft, hl = "StInfo", width = cfg.width.filetype, align = "c" }
  end,

  -- servidor(es) LSP conectados al buffer; se oculta si no hay ninguno
  lsp = function()
    local names = {}
    for _, c in ipairs(vim.lsp.get_clients({ bufnr = 0 })) do
      names[#names + 1] = c.name
    end
    if #names == 0 then
      return nil
    end
    return { text = cfg.icons.lsp .. " " .. table.concat(names, ","), hl = "StInfo", align = "l", min_width = 10 }
  end,

  -- Indicador del linter (nvim-lint): mientras analiza el buffer muestra un spinner con los
  -- linters en marcha (en azul, "en progreso"); en reposo, el icono + los linters del
  -- filetype. Se oculta si nvim-lint no está cargado o no hay linter para ese filetype.
  linter = function()
    if not package.loaded["lint"] then
      return nil
    end
    local lint = require("lint")
    local running = lint.get_running and lint.get_running(0) or {}
    if #running > 0 then
      return {
        text = M.spinner_frame() .. " " .. table.concat(running, ","),
        hl = "StDiagInfo",
        align = "l",
        min_width = 8,
      }
    end
    local names = lint.linters_by_ft and lint.linters_by_ft[vim.bo.filetype]
    if not names or #names == 0 then
      return nil
    end
    return { text = cfg.icons.linter .. " " .. table.concat(names, ","), hl = "StInfo", align = "l", min_width = 8 }
  end,

  -- formatter(s) de conform para el filetype del buffer + modo [A]/[M] pegado (automático al
  -- guardar / manual, según editor.format_on_save); oculto si no hay formatter para el filetype
  formatter = function()
    if not package.loaded["conform"] then
      return nil
    end
    local by_ft = require("conform").formatters_by_ft
    local names = by_ft and by_ft[vim.bo.filetype]
    if type(names) ~= "table" or #names == 0 then
      return nil
    end
    local mode = require("config.format").on_save_enabled() and "[A]" or "[M]"
    return {
      text = cfg.icons.formatter .. " " .. table.concat(names, ",") .. " " .. mode,
      hl = "StInfo",
      align = "l",
      min_width = 10,
    }
  end,

  -- conteo de diagnósticos del buffer (errores/avisos/info/pistas). Siempre visible
  -- (aunque sean 0). Una sola píldora con cada conteo en el color de su severidad.
  diagnostics = function()
    local sev = vim.diagnostic.severity
    local c = vim.diagnostic.count(0)
    local e, w, i, h = c[sev.ERROR] or 0, c[sev.WARN] or 0, c[sev.INFO] or 0, c[sev.HINT] or 0
    local raw = "%#StDiagError#"
      .. cfg.icons.diag_error
      .. " "
      .. e
      .. " %#StDiagWarn#"
      .. cfg.icons.diag_warn
      .. " "
      .. w
      .. " %#StDiagInfo#"
      .. cfg.icons.diag_info
      .. " "
      .. i
      .. " %#StDiagHint#"
      .. cfg.icons.diag_hint
      .. " "
      .. h
    -- ancho mínimo para que los conteos (1↔2 dígitos) no desplacen a los vecinos
    return { raw = raw, hl = "StInfo", min_width = 22, align = "l" }
  end,

  -- tipo de indentación del buffer: espacios o tabs + su ancho. Con expandtab se
  -- usan espacios y el ancho efectivo es shiftwidth (o tabstop si sw=0); sin
  -- expandtab son tabs de ancho tabstop. Se oculta en buffers sin archivo real.
  -- DOS botones: el tipo (icono+espacios/tabs) alterna espacios<->tabs; la cantidad
  -- cicla 2/4/8. (ver statusline_indent_type_click / statusline_indent_amount_click)
  indent = function()
    if vim.bo.buftype ~= "" or vim.bo.filetype == "dashboard" or vim.bo.filetype == "explorer" then
      return nil
    end
    local kind = vim.bo.expandtab and "spaces" or "tabs"
    local sw = vim.bo.shiftwidth
    local width = (sw > 0) and sw or vim.bo.tabstop
    return {
      hl = "StInfo",
      align = "l",
      min_width = 10, -- "spaces 2" / "tabs 4" no cambian de ancho al alternar
      parts = {
        { text = cfg.icons.indent .. " " .. kind, click = "v:lua.statusline_indent_type_click" },
        { text = " " }, -- separador (sin click)
        { text = tostring(width), click = "v:lua.statusline_indent_amount_click" },
      },
    }
  end,

  -- botón de ocultamiento de valores: solo aparece en archivos dotenv. Con los valores a
  -- la vista se pinta en color de aviso. Clic en cualquier parte de la píldora = alternar.
  envcloak = function()
    local cloak = require("plugins.local.envcloak")
    if not cloak.is_env(api.nvim_get_current_buf()) then
      return nil
    end
    local raw = cloak.is_enabled() and (cfg.icons.cloak_on .. " hidden")
      or ("%#StDiagWarn#" .. cfg.icons.cloak_off .. " visible")
    return {
      raw = raw,
      hl = "StInfo",
      align = "l",
      min_width = 9, -- "hidden" / "visible" no cambian de ancho al alternar
      click = "v:lua.statusline_envcloak_click",
    }
  end,

  -- posición línea:columna (formato compacto, resto de presets)
  position = function()
    local cur = api.nvim_win_get_cursor(0)
    return { text = cur[1] .. ":" .. (cur[2] + 1), hl = "StInfo", width = cfg.width.position, align = "r" }
  end,

  -- posición estilo VSCode: "Ln n, Col n" (solo lo usan los presets vscode)
  -- min_width para que al moverse el cursor (más dígitos) no desplace a filetype
  position_lncol = function()
    local cur = api.nvim_win_get_cursor(0)
    return { text = "Ln " .. cur[1] .. ", Col " .. (cur[2] + 1), hl = "StInfo", align = "r", min_width = 18 }
  end,

  -- porcentaje de avance en el archivo, coloreado según el modo
  percent = function(ctx)
    local cur = api.nvim_win_get_cursor(0)
    local total = api.nvim_buf_line_count(0)
    local pct = (total > 1) and math.floor((cur[1] - 1) / (total - 1) * 100) or 0
    return { text = pct .. "%", hl = ctx.color, width = cfg.width.percent, align = "r" }
  end,
}

return M
