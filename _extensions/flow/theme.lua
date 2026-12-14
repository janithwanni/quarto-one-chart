-- theme.lua — colour parsing, palettes (light + dark) and _brand.yml integration.
-- Colours inside a scene are either "#rrggbb", "none", or a theme token "@name".
-- LaTeX/Typst resolve tokens to the light value; HTML emits CSS variables so the
-- diagram follows Quarto's light/dark toggle.

local F = ...
local TH = {}

local NAMED = {
  black = "#000000", white = "#ffffff", red = "#dc2626", green = "#16a34a", blue = "#2563eb",
  yellow = "#eab308", orange = "#ea580c", purple = "#9333ea", pink = "#db2777", gray = "#6b7280",
  grey = "#6b7280", lightgray = "#e5e7eb", lightgrey = "#e5e7eb", darkgray = "#374151",
  darkgrey = "#374151", teal = "#0d9488", cyan = "#0891b2", navy = "#1e3a8a", brown = "#92400e",
  gold = "#ca8a04", lime = "#65a30d", indigo = "#4f46e5", violet = "#7c3aed", crimson = "#be123c",
  slate = "#475569", sky = "#0ea5e9", emerald = "#059669", amber = "#d97706", rose = "#e11d48",
  lightblue = "#dbeafe", lightgreen = "#dcfce7", lightyellow = "#fef9c3", lightred = "#fee2e2",
  lightpurple = "#f3e8ff", lightorange = "#ffedd5",
}

local TOKENS = { "node-fill", "node-stroke", "node-text", "edge", "edge-text", "label-bg",
  "group-fill", "group-stroke", "group-text" }
local TOKEN_SET = {}
for _, t in ipairs(TOKENS) do TOKEN_SET[t] = true end
TH.tokens = TOKENS

local function brandColor(name)
  if not (quarto and quarto.brand and quarto.brand.get_color_css) then return nil end
  local ok, c = pcall(quarto.brand.get_color_css, "light", name)
  if ok and c then return c end
  return nil
end

function TH.color(c)
  if c == nil then return nil end
  c = tostring(c):gsub("^%s+", ""):gsub("%s+$", ""):gsub("^['\"]", ""):gsub("['\"]$", "")
  local lc = c:lower()
  if lc == "none" or lc == "transparent" then return "none" end
  if c:sub(1, 1) == "@" then
    local key = c:sub(2)
    if not TOKEN_SET[key] then
      F.warn("unknown colour token '" .. c .. "'")
      return nil
    end
    return c
  end
  local bname = c:match("^brand[%.%-](.+)$")
  if bname then
    local bc = brandColor(bname)
    if not bc then
      F.warn("brand colour '" .. bname .. "' not found in _brand.yml")
      return nil
    end
    return TH.color(bc)
  end
  if c:match("^#%x%x%x$") then
    return ("#" .. c:sub(2, 2):rep(2) .. c:sub(3, 3):rep(2) .. c:sub(4, 4):rep(2)):lower()
  end
  if c:match("^#%x%x%x%x%x%x$") then return lc end
  if c:match("^#%x%x%x%x%x%x%x%x$") then return lc:sub(1, 7) end
  local r, g, b = lc:match("^rgba?%(%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
  if r then return string.format("#%02x%02x%02x", tonumber(r), tonumber(g), tonumber(b)) end
  if NAMED[lc] then return NAMED[lc] end
  F.warn("unknown colour '" .. c .. "'")
  return nil
end

function TH.rgb(hex)
  return tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16), tonumber(hex:sub(6, 7), 16)
end

function TH.mix(a, b, t)
  local r1, g1, b1 = TH.rgb(a)
  local r2, g2, b2 = TH.rgb(b)
  local function m(x, y) return math.floor(x + (y - x) * t + 0.5) end
  return string.format("#%02x%02x%02x", m(r1, r2), m(g1, g2), m(b1, b2))
end

local PALETTES = {
  default = {
    light = { "#eef4ff", "#4a6fa5", "#1e293b", "#475569", "#334155", "#ffffff", "#f8fafc", "#cbd5e1", "#475569" },
    dark = { "#1e293b", "#7aa2e3", "#e2e8f0", "#94a3b8", "#cbd5e1", "#1b1f24", "#161b22", "#334155", "#94a3b8" },
  },
  neutral = {
    light = { "#f5f5f5", "#737373", "#171717", "#525252", "#404040", "#ffffff", "#fafafa", "#d4d4d4", "#525252" },
    dark = { "#262626", "#a3a3a3", "#f5f5f5", "#a3a3a3", "#d4d4d4", "#1b1b1b", "#171717", "#404040", "#a3a3a3" },
  },
  forest = {
    light = { "#ecfdf5", "#059669", "#064e3b", "#047857", "#065f46", "#ffffff", "#f0fdf4", "#a7f3d0", "#047857" },
    dark = { "#052e22", "#34d399", "#d1fae5", "#6ee7b7", "#a7f3d0", "#111917", "#0b1f17", "#065f46", "#6ee7b7" },
  },
  sunset = {
    light = { "#fff7ed", "#ea580c", "#7c2d12", "#9a3412", "#7c2d12", "#ffffff", "#fffbeb", "#fed7aa", "#9a3412" },
    dark = { "#3b1d0e", "#fb923c", "#ffedd5", "#fdba74", "#fed7aa", "#1c1410", "#21150c", "#7c2d12", "#fdba74" },
  },
  mono = {
    light = { "#ffffff", "#000000", "#000000", "#000000", "#000000", "#ffffff", "#ffffff", "#000000", "#000000" },
    dark = { "#000000", "#ffffff", "#ffffff", "#ffffff", "#ffffff", "#000000", "#000000", "#ffffff", "#ffffff" },
  },
}

local function toMap(list)
  local m = {}
  for i, k in ipairs(TOKENS) do m[k] = list[i] end
  return m
end

-- Returns { name, light = {token → hex}, dark = {token → hex} }
function TH.palette(name, overrides)
  name = (name or "default"):lower()
  local pal
  if name == "brand" then
    local primary = TH.color(brandColor("primary") or "#2563eb") or "#2563eb"
    local secondary = TH.color(brandColor("secondary") or primary) or primary
    local fg = TH.color(brandColor("foreground") or "#1f2937") or "#1f2937"
    local bg = TH.color(brandColor("background") or "#ffffff") or "#ffffff"
    local black, white = "#000000", "#ffffff"
    pal = {
      light = toMap({ TH.mix(primary, bg, 0.88), primary, fg, TH.mix(fg, bg, 0.25), fg, bg,
        TH.mix(secondary, bg, 0.94), TH.mix(secondary, bg, 0.55), TH.mix(secondary, fg, 0.3) }),
      dark = toMap({ TH.mix(primary, black, 0.78), TH.mix(primary, white, 0.45), TH.mix(fg, white, 0.85),
        TH.mix(fg, white, 0.45), TH.mix(fg, white, 0.65), TH.mix(bg, black, 0.85),
        TH.mix(secondary, black, 0.78), TH.mix(secondary, white, 0.45), TH.mix(secondary, white, 0.5) }),
    }
  else
    local p = PALETTES[name]
    if not p then
      F.warn("unknown theme '" .. name .. "', using default")
      p = PALETTES.default
    end
    pal = { light = toMap(p.light), dark = toMap(p.dark) }
  end
  for k, v in pairs(overrides or {}) do
    local c = TH.color(v)
    if c and pal.light[k] then pal.light[k] = c end
    if c and pal.dark[k] then pal.dark[k] = c end
  end
  pal.name = name
  return pal
end

-- Resolve a scene colour to a hex string (or "none"/nil) for static backends.
function TH.hex(c, pal)
  if c == nil then return nil end
  if c:sub(1, 1) == "@" then return pal.light[c:sub(2)] end
  return c
end

return TH
