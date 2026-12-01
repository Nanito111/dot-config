-- Diagnóstico propio de la config: `:checkhealth config` (o :ConfigHealth). Neovim encuentra
-- este archivo por estar en lua/*/health.lua del runtimepath y llama a check().
local health = vim.health
local M = {}

-- Binarios externos de los que depende la config. required: sin ellos algo deja de andar;
-- optional: solo afectan a una función concreta (se avisan como warn, no como error).
local REQUIRED = {
  { cmd = "git", why = "git signs/blame, estado en la statusline, git del explorador" },
  { cmd = "rg", why = "buscar archivos y contenido (pickers), :Todos, reemplazo en el workspace", pkg = "ripgrep" },
}
local OPTIONAL = {
  { cmd = "sed", why = "preview acotada en los pickers" },
  { cmd = "curl", why = "descargar diccionarios de ortografía" },
  { cmd = "lazygit", why = ":Lazygit (terminal flotante)" },
  { cmd = "claude", why = ":Claude (terminal flotante)" },
  { cmd = "pkgforge", why = ":PkgforgeTui / plugin pkgforge" },
}

local function check_nvim()
  health.start("Neovim")
  if vim.fn.has("nvim-0.11") == 1 then
    health.ok("versión " .. tostring(vim.version()))
  else
    health.error("se requiere Neovim 0.11+ (los overrides de LSP usan vim.lsp.config/enable)")
  end
  if vim.loader then
    health.ok("vim.loader activo (caché de módulos Lua)")
  else
    health.warn("vim.loader no disponible: el arranque es algo más lento")
  end
end

local function check_binaries()
  health.start("Binarios externos")
  for _, e in ipairs(REQUIRED) do
    if vim.fn.executable(e.cmd) == 1 then
      health.ok(e.cmd .. " encontrado")
    else
      health.error(e.cmd .. " no está en el PATH — " .. e.why, {
        "Instalar " .. (e.pkg or e.cmd) .. " y asegurarse de que quede en el PATH",
      })
    end
  end
  for _, e in ipairs(OPTIONAL) do
    if vim.fn.executable(e.cmd) == 1 then
      health.ok(e.cmd .. " encontrado")
    else
      health.warn(e.cmd .. " no está en el PATH — opcional: " .. e.why)
    end
  end
  -- abrir en el sistema: WSL usa explorer.exe; Linux nativo, xdg-open
  if vim.fn.has("wsl") == 1 or vim.fn.executable("explorer.exe") == 1 or vim.fn.executable("xdg-open") == 1 then
    health.ok("abrir en el sistema disponible (explorer.exe / xdg-open)")
  else
    health.warn("ni explorer.exe ni xdg-open: 'Open in system' del explorador no funcionará")
  end
end

local function check_font()
  health.start("Nerd font")
  -- no hay forma fiable de detectar la fuente del terminal desde Neovim: es informativo.
  health.info("la config usa iconos nerd-font (statusline, explorador, menú contextual).")
  health.info("si se ven cuadros o '?', configurar una Nerd Font en el terminal (p. ej. en alacritty.toml).")
end

local function check_mason()
  health.start("Mason y herramientas")
  local ok, registry = pcall(require, "mason-registry")
  if not ok then
    health.warn("mason-registry no cargable aún (mason es lazy): abrir :Mason y reintentar")
    return
  end
  local installed = registry.get_installed_package_names()
  if #installed == 0 then
    health.warn("no hay paquetes instalados en Mason: sin LSP/formatters/linters (abrir :Mason)")
  else
    health.ok(#installed .. " paquetes instalados en Mason")
  end

  local okl, lsp = pcall(require, "config.lsp")
  if okl then
    local servers = lsp.installed()
    if #servers > 0 then
      health.ok("servidores LSP: " .. table.concat(servers, ", "))
    else
      health.info("sin servidores LSP instalados")
    end
  end

  local okt, tools = pcall(require, "config.tools")
  if okt then
    local fmt_rows = tools.rows("fmt")
    local lint_rows = tools.rows("lint")
    health.ok(#fmt_rows .. " lenguajes con formatter, " .. #lint_rows .. " con linter")
  end
end

local function check_settings()
  health.start("Almacén de settings")
  local ok, settings = pcall(require, "config.settings")
  if not ok then
    health.error("no se pudo cargar config.settings")
    return
  end
  local st = settings.store_status()
  health.ok(("%s: %d opciones personalizadas"):format(st.file, st.count))
  if st.corrupt_backup then
    health.warn(
      "el settings.json estaba ilegible este arranque y se reinició; respaldo en: " .. st.corrupt_backup,
      { "Revisar el respaldo y, si hace falta, recuperar valores a mano" }
    )
  end
end

function M.check()
  check_nvim()
  check_binaries()
  check_font()
  check_mason()
  check_settings()
end

return M
