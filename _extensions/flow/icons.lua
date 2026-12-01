-- icons.lua — vector icons and raster/vector images for nodes.
--
-- Icons are SVG path data converted to flow's own path commands, so they are drawn
-- as real vector paths in TikZ, Typst and SVG alike (no fonts, no image files).
--   icon=database            Lucide (ISC licence), the default set
--   icon=lucide:database     same, explicit
--   icon=si:python           Simple Icons brand logos (CC0; trademarks belong to their owners)
--   icon=path/to/file.svg    any single-colour SVG icon file
-- Images (`image=`) are embedded files: PNG/JPEG everywhere, plus SVG/GIF/WebP where
-- the format supports them.

local F = ...
local I = {}

-- ── SVG path data → absolute M/L/C/Z ──────────────────────────────────────
local function arcToCubics(out, x1, y1, rx, ry, phiDeg, large, sweep, x2, y2)
  if (x1 == x2 and y1 == y2) then return end
  rx, ry = math.abs(rx), math.abs(ry)
  if rx == 0 or ry == 0 then
    out[#out + 1] = { "L", x2, y2 }
    return
  end
  local phi = math.rad(phiDeg or 0)
  local cp, sp = math.cos(phi), math.sin(phi)
  local dx2, dy2 = (x1 - x2) / 2, (y1 - y2) / 2
  local x1p, y1p = cp * dx2 + sp * dy2, -sp * dx2 + cp * dy2
  local lam = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
  if lam > 1 then
    local s = math.sqrt(lam)
    rx, ry = rx * s, ry * s
  end
  local num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
  local den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
  local coef = den == 0 and 0 or math.sqrt(math.max(0, num / den))
  if large == sweep then coef = -coef end
  local cxp, cyp = coef * rx * y1p / ry, -coef * ry * x1p / rx
  local cx = cp * cxp - sp * cyp + (x1 + x2) / 2
  local cy = sp * cxp + cp * cyp + (y1 + y2) / 2
  local function ang(ux, uy, vx, vy) return math.atan(ux * vy - uy * vx, ux * vx + uy * vy) end
  local ux, uy = (x1p - cxp) / rx, (y1p - cyp) / ry
  local vx, vy = (-x1p - cxp) / rx, (-y1p - cyp) / ry
  local th1 = ang(1, 0, ux, uy)
  local dth = ang(ux, uy, vx, vy)
  if not sweep and dth > 0 then dth = dth - 2 * math.pi
  elseif sweep and dth < 0 then dth = dth + 2 * math.pi end
  local segs = math.max(1, math.ceil(math.abs(dth) / (math.pi / 2) - 1e-9))
  local delta = dth / segs
  local t = 4 / 3 * math.tan(delta / 4)
  local function map(px, py)
    local X, Y = rx * px, ry * py
    return cp * X - sp * Y + cx, sp * X + cp * Y + cy
  end
  for i = 0, segs - 1 do
    local a1, a2 = th1 + i * delta, th1 + (i + 1) * delta
    local c1, s1, c2, s2 = math.cos(a1), math.sin(a1), math.cos(a2), math.sin(a2)
    local q1x, q1y = map(c1 - t * s1, s1 + t * c1)
    local q2x, q2y = map(c2 + t * s2, s2 - t * c2)
    local ex, ey = map(c2, s2)
    if i == segs - 1 then ex, ey = x2, y2 end
    out[#out + 1] = { "C", q1x, q1y, q2x, q2y, ex, ey }
  end
end

function I.parsePath(d)
  local out, pos, n = {}, 1, #d
  local function skip()
    while pos <= n and d:sub(pos, pos):match("[%s,]") do pos = pos + 1 end
  end
  local function num()
    skip()
    local s = d:match("^[%+%-]?%d*%.?%d+[eE][%+%-]?%d+", pos)
        or d:match("^[%+%-]?%d*%.?%d+", pos)
        or d:match("^[%+%-]?%d+%.?", pos)
    if not s then return nil end
    pos = pos + #s
    return tonumber(s)
  end
  local function flag()
    skip()
    local c = d:sub(pos, pos)
    if c == "0" or c == "1" then
      pos = pos + 1
      return c == "1"
    end
    return nil
  end
  local cx, cy, sx, sy = 0, 0, 0, 0
  local lcx, lcy, lqx, lqy -- last cubic / quadratic control point
  local cmd, prev = nil, ""
  while true do
    skip()
    if pos > n then break end
    local c = d:sub(pos, pos)
    if c:match("%a") then
      cmd = c
      pos = pos + 1
    elseif not cmd then
      break
    end
    local rel, C = cmd:match("%l") ~= nil, cmd:upper()
    local ox, oy = rel and cx or 0, rel and cy or 0
    if C == "Z" then
      out[#out + 1] = { "Z" }
      cx, cy = sx, sy
      cmd = nil
    elseif C == "M" then
      local x, y = num(), num()
      if not y then break end
      cx, cy = x + ox, y + oy
      sx, sy = cx, cy
      out[#out + 1] = { "M", cx, cy }
      cmd = rel and "l" or "L"
    elseif C == "L" then
      local x, y = num(), num()
      if not y then break end
      cx, cy = x + ox, y + oy
      out[#out + 1] = { "L", cx, cy }
    elseif C == "H" then
      local x = num()
      if not x then break end
      cx = x + ox
      out[#out + 1] = { "L", cx, cy }
    elseif C == "V" then
      local y = num()
      if not y then break end
      cy = y + oy
      out[#out + 1] = { "L", cx, cy }
    elseif C == "C" then
      local x1, y1, x2, y2, x, y = num(), num(), num(), num(), num(), num()
      if not y then break end
      x1, y1, x2, y2, x, y = x1 + ox, y1 + oy, x2 + ox, y2 + oy, x + ox, y + oy
      out[#out + 1] = { "C", x1, y1, x2, y2, x, y }
      lcx, lcy, cx, cy = x2, y2, x, y
    elseif C == "S" then
      local x2, y2, x, y = num(), num(), num(), num()
      if not y then break end
      x2, y2, x, y = x2 + ox, y2 + oy, x + ox, y + oy
      local x1, y1 = cx, cy
      if prev == "C" or prev == "S" then x1, y1 = 2 * cx - lcx, 2 * cy - lcy end
      out[#out + 1] = { "C", x1, y1, x2, y2, x, y }
      lcx, lcy, cx, cy = x2, y2, x, y
    elseif C == "Q" or C == "T" then
      local qx, qy, x, y
      if C == "Q" then
        qx, qy, x, y = num(), num(), num(), num()
        if not y then break end
        qx, qy = qx + ox, qy + oy
      else
        x, y = num(), num()
        if not y then break end
        qx, qy = cx, cy
        if prev == "Q" or prev == "T" then qx, qy = 2 * cx - lqx, 2 * cy - lqy end
      end
      x, y = x + ox, y + oy
      out[#out + 1] = { "C", cx + 2 / 3 * (qx - cx), cy + 2 / 3 * (qy - cy),
        x + 2 / 3 * (qx - x), y + 2 / 3 * (qy - y), x, y }
      lqx, lqy, cx, cy = qx, qy, x, y
    elseif C == "A" then
      local rx, ry, rot = num(), num(), num()
      local large, sweep = flag(), flag()
      local x, y = num(), num()
      if y == nil or large == nil or sweep == nil then break end
      x, y = x + ox, y + oy
      arcToCubics(out, cx, cy, rx, ry, rot, large, sweep, x, y)
      cx, cy = x, y
    else
      break
    end
    prev = C
  end
  return out
end

-- ── icon sets ──────────────────────────────────────────────────────────────
local SETS = {
  lucide = { file = "icons/lucide.tsv", mode = "stroke", strokeWidth = 2, vb = { 0, 0, 24, 24 } },
  si = { file = "icons/simple-icons.tsv", mode = "fill", vb = { 0, 0, 24, 24 }, brand = true },
}
local SET_ALIASES = { ["simple-icons"] = "si", simpleicons = "si", brand = "si", brands = "si", lu = "lucide" }
local loaded, cache = {}, {}

local function loadSet(name)
  if loaded[name] then return loaded[name] end
  local set = SETS[name]
  local tbl = {}
  local f = io.open(F.resolve(set.file), "r")
  if f then
    for line in f:lines() do
      if set.brand then
        local k, hex, d = line:match("^([^\t]+)\t([^\t]*)\t(.+)$")
        if k then tbl[k] = { d = d, hex = hex ~= "" and hex or nil } end
      else
        local k, d = line:match("^([^\t]+)\t(.+)$")
        if k then tbl[k] = { d = d } end
      end
    end
    f:close()
  else
    F.warn("icon set '" .. name .. "' is missing (" .. set.file .. ")")
  end
  loaded[name] = tbl
  return tbl
end

local function readFile(path, mode)
  local f = io.open(path, mode or "r")
  if not f then return nil end
  local s = f:read("a")
  f:close()
  return s
end

-- Paths from separate <path> elements are joined into one d string, so a
-- leading relative moveto would start from the previous path's end point.
-- Make it absolute; pairs that follow it are relative linetos, so they get an
-- explicit `l` (after `M` they would read as absolute).
local function absoluteStart(d)
  local rest = d:match("^%s*m(.*)$")
  if not rest then return d end
  local pos = 1
  for _ = 1, 2 do
    local _, e = rest:find("^[,%s]*[%+%-]?%d*%.?%d+", pos)
    if not e then return "M" .. rest end
    local _, ex = rest:find("^[eE][%+%-]?%d+", e + 1)
    pos = (ex or e) + 1
  end
  local head, tail = rest:sub(1, pos - 1), rest:sub(pos)
  if tail:find("^[,%s]*[%+%-%.%d]") then tail = " l" .. tail:gsub("^[,%s]*", "") end
  return "M" .. head .. tail
end

-- A single-colour SVG icon file: paths and basic shapes, no transforms.
local function svgFileIcon(path)
  local s = readFile(path)
  if not s then
    F.warn("cannot read icon file '" .. path .. "'")
    return nil
  end
  local root = s:match("<svg[^>]*>") or ""
  local vb = {}
  local v = root:match('viewBox%s*=%s*"([^"]+)"')
  if v then for x in v:gmatch("[%-%d%.eE]+") do vb[#vb + 1] = tonumber(x) end end
  if #vb ~= 4 then
    local w = tonumber((root:match('width%s*=%s*"([%d%.]+)')))
    local h = tonumber((root:match('height%s*=%s*"([%d%.]+)')))
    vb = { 0, 0, w or 24, h or 24 }
  end
  if s:find("transform%s*=") then
    F.warn("icon '" .. path .. "' uses transforms, which are ignored; it may look wrong")
  end
  local function attr(tag, k) return tonumber((tag:match("[%s]" .. k .. '%s*=%s*"([^"]+)"'))) or 0 end
  local parts = {}
  for tag in s:gmatch("<(%a+[^>]*)>") do
    local name = tag:match("^(%a+)")
    if name == "path" then
      local d = tag:match('[%s]d%s*=%s*"([^"]+)"')
      if d then parts[#parts + 1] = absoluteStart(d) end
    elseif name == "circle" or name == "ellipse" then
      local cx, cy = attr(tag, "cx"), attr(tag, "cy")
      local rx = name == "circle" and attr(tag, "r") or attr(tag, "rx")
      local ry = name == "circle" and attr(tag, "r") or attr(tag, "ry")
      parts[#parts + 1] = string.format("M%g %gA%g %g 0 1 0 %g %gA%g %g 0 1 0 %g %gZ",
        cx - rx, cy, rx, ry, cx + rx, cy, rx, ry, cx - rx, cy)
    elseif name == "rect" then
      local x, y, w, h = attr(tag, "x"), attr(tag, "y"), attr(tag, "width"), attr(tag, "height")
      parts[#parts + 1] = string.format("M%g %gH%gV%gH%gZ", x, y, x + w, y + h, x)
    elseif name == "line" then
      parts[#parts + 1] = string.format("M%g %gL%g %g", attr(tag, "x1"), attr(tag, "y1"), attr(tag, "x2"), attr(tag, "y2"))
    elseif name == "polyline" or name == "polygon" then
      local pts = tag:match('points%s*=%s*"([^"]+)"')
      if pts then parts[#parts + 1] = "M" .. pts .. (name == "polygon" and "Z" or "") end
    end
  end
  local stroke = root:find('fill%s*=%s*"none"') ~= nil
  local sw = tonumber((root:match('stroke%-width%s*=%s*"([%d%.]+)"'))) or 2
  return { d = table.concat(parts, " "), mode = stroke and "stroke" or "fill", strokeWidth = sw,
    vb = { vb[1], vb[2], vb[3], vb[4] } }
end

-- Resolve an `icon=` value → { cmds, vb, mode, strokeWidth, hex } or nil.
function I.resolve(spec)
  spec = tostring(spec):gsub("^%s+", ""):gsub("%s+$", "")
  if cache[spec] ~= nil then return cache[spec] or nil end
  local icon
  if spec:lower():match("%.svg$") then
    icon = svgFileIcon(spec)
  else
    local set, name = spec:match("^([%w%-]+):(.+)$")
    set = set and (SET_ALIASES[set:lower()] or set:lower()) or "lucide"
    name = (name or spec):lower()
    if not SETS[set] then
      F.warn("unknown icon set '" .. set .. "' (use lucide: or si:)")
    else
      local e = loadSet(set)[name]
      if not e then
        F.warn("icon '" .. name .. "' not found in " .. set .. (set == "lucide"
          and " (browse names at https://lucide.dev/icons)" or ""))
      else
        local s = SETS[set]
        icon = { d = e.d, hex = e.hex, mode = s.mode, strokeWidth = s.strokeWidth, vb = s.vb }
      end
    end
  end
  if icon then icon.cmds = I.parsePath(icon.d) end
  cache[spec] = icon or false
  return icon
end

-- Icon commands scaled to a size×size box whose top-left corner is (x0, y0).
function I.place(icon, x0, y0, size)
  local vb = icon.vb
  local s = size / math.max(vb[3], vb[4])
  local ox = x0 + (size - vb[3] * s) / 2 - vb[1] * s
  local oy = y0 + (size - vb[4] * s) / 2 - vb[2] * s
  local out = {}
  for _, c in ipairs(icon.cmds) do
    local t = { c[1] }
    for k = 2, #c, 2 do
      t[k], t[k + 1] = c[k] * s + ox, c[k + 1] * s + oy
    end
    out[#out + 1] = t
  end
  return out, (icon.strokeWidth or 2) * s
end

-- ── images ───────────────────────────────────────────────────────────────
local MIME = { png = "image/png", jpg = "image/jpeg", jpeg = "image/jpeg", gif = "image/gif",
  svg = "image/svg+xml", webp = "image/webp", pdf = "application/pdf" }

local function be(s, i, n)
  local v = 0
  for k = 0, n - 1 do v = v * 256 + s:byte(i + k) end
  return v
end

-- Intrinsic size (any unit; only the aspect ratio matters) of an image file.
local function imageSize(data, ext)
  if not data then return nil end
  if data:sub(1, 8) == "\137PNG\r\n\26\n" then return be(data, 17, 4), be(data, 21, 4) end
  if data:sub(1, 4) == "GIF8" then return data:byte(7) + 256 * data:byte(8), data:byte(9) + 256 * data:byte(10) end
  if data:sub(1, 2) == "\255\216" then
    local pos = 3
    while pos + 8 <= #data do
      if data:byte(pos) ~= 255 then return nil end
      local m = data:byte(pos + 1)
      if (m >= 0xC0 and m <= 0xCF) and m ~= 0xC4 and m ~= 0xC8 and m ~= 0xCC then
        return be(data, pos + 7, 2), be(data, pos + 5, 2)
      end
      pos = pos + 2 + be(data, pos + 2, 2)
    end
    return nil
  end
  if ext == "svg" then
    local root = data:match("<svg[^>]*>") or ""
    local v = root:match('viewBox%s*=%s*"([^"]+)"')
    if v then
      local t = {}
      for x in v:gmatch("[%-%d%.eE]+") do t[#t + 1] = tonumber(x) end
      if #t == 4 then return t[3], t[4] end
    end
    local w = tonumber((root:match('width%s*=%s*"([%d%.]+)')))
    local h = tonumber((root:match('height%s*=%s*"([%d%.]+)')))
    if w and h then return w, h end
  end
  if ext == "pdf" then
    local a, b, c, d = data:match("/MediaBox%s*%[%s*([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)")
    if a then return tonumber(c) - tonumber(a), tonumber(d) - tonumber(b) end
  end
  return nil
end

-- Resolve an `image=` value → { src, ext, mime, data, aspect, url } or nil.
function I.image(src)
  src = tostring(src):gsub("^%s+", ""):gsub("%s+$", "")
  local ext = (src:match("%.(%w+)$") or ""):lower()
  local url = src:match("^https?://") ~= nil
  local data
  if url then
    local ok, mt, contents = pcall(pandoc.mediabag.fetch, src)
    if ok and contents then
      data = contents
      if ext == "" or not MIME[ext] then
        for e, m in pairs(MIME) do if mt and mt:find(m, 1, true) then ext = e end end
      end
    end
  else
    data = readFile(src, "rb")
    if not data then
      F.warn("cannot read image '" .. src .. "'")
      return nil
    end
  end
  local w, h = imageSize(data, ext)
  return { src = src, ext = ext, mime = MIME[ext], data = data, url = url,
    aspect = (w and h and w > 0) and (h / w) or 1 }
end

-- A multi-colour SVG image as vector parts, for LaTeX (which cannot include SVG):
-- { vb = {x, y, w, h}, parts = { {cmds, fill, stroke, width}, ... } }.
-- Handles paths and basic shapes with fill/stroke attributes or styles; gradients,
-- text, transforms and CSS classes are not supported.
function I.svgParts(data, src)
  if not data then return nil end
  local root = data:match("<svg[^>]*>") or ""
  local vb = {}
  local v = root:match('viewBox%s*=%s*"([^"]+)"')
  if v then for x in v:gmatch("[%-%d%.eE]+") do vb[#vb + 1] = tonumber(x) end end
  if #vb ~= 4 then
    vb = { 0, 0, tonumber((root:match('width%s*=%s*"([%d%.]+)'))) or 100,
      tonumber((root:match('height%s*=%s*"([%d%.]+)'))) or 100 }
  end
  local unsupported = {}
  if data:find("transform%s*=") then unsupported[#unsupported + 1] = "transforms" end
  if data:find("<text") then unsupported[#unsupported + 1] = "text" end
  if data:find("url%(#") then unsupported[#unsupported + 1] = "gradients/patterns" end
  if #unsupported > 0 then
    F.warn("SVG image '" .. src .. "' uses " .. table.concat(unsupported, ", ") ..
      ", which LaTeX output cannot reproduce; use a PNG/PDF version for exact results")
  end
  local function prop(tag, k)
    local st = tag:match('style%s*=%s*"([^"]*)"')
    local val = st and st:match(k .. "%s*:%s*([^;]+)")
    return val or tag:match("[%s]" .. k .. '%s*=%s*"([^"]+)"')
  end
  local function attr(tag, k) return tonumber((tag:match("[%s]" .. k .. '%s*=%s*"([^"]+)"'))) or 0 end
  local function color(c)
    if not c then return nil end
    c = c:gsub("^%s+", ""):gsub("%s+$", "")
    if c == "none" or c:find("^url") then return c == "none" and "none" or "#9ca3af" end
    if c == "currentColor" then return "#000000" end
    return F.theme.color(c)
  end
  local parts = {}
  for tag in data:gmatch("<(%a+[^>]*)>") do
    local name = tag:match("^(%a+)")
    local dd
    if name == "path" then
      dd = tag:match('[%s]d%s*=%s*"([^"]+)"')
    elseif name == "circle" or name == "ellipse" then
      local cx, cy = attr(tag, "cx"), attr(tag, "cy")
      local rx = name == "circle" and attr(tag, "r") or attr(tag, "rx")
      local ry = name == "circle" and attr(tag, "r") or attr(tag, "ry")
      dd = string.format("M%g %gA%g %g 0 1 0 %g %gA%g %g 0 1 0 %g %gZ", cx - rx, cy, rx, ry, cx + rx, cy, rx, ry, cx - rx, cy)
    elseif name == "rect" then
      local x, y, w, h = attr(tag, "x"), attr(tag, "y"), attr(tag, "width"), attr(tag, "height")
      local rx = math.min(attr(tag, "rx") > 0 and attr(tag, "rx") or attr(tag, "ry"), w / 2, h / 2)
      if rx > 0 then
        dd = string.format("M%g %gH%gA%g %g 0 0 1 %g %gV%gA%g %g 0 0 1 %g %gH%gA%g %g 0 0 1 %g %gV%gA%g %g 0 0 1 %g %gZ",
          x + rx, y, x + w - rx, rx, rx, x + w, y + rx, y + h - rx, rx, rx, x + w - rx, y + h,
          x + rx, rx, rx, x, y + h - rx, y + rx, rx, rx, x + rx, y)
      else
        dd = string.format("M%g %gH%gV%gH%gZ", x, y, x + w, y + h, x)
      end
    elseif name == "line" then
      dd = string.format("M%g %gL%g %g", attr(tag, "x1"), attr(tag, "y1"), attr(tag, "x2"), attr(tag, "y2"))
    elseif name == "polyline" or name == "polygon" then
      local pts = tag:match('points%s*=%s*"([^"]+)"')
      if pts then dd = "M" .. pts .. (name == "polygon" and "Z" or "") end
    end
    if dd then
      local fill = color(prop(tag, "fill"))
      if fill == nil then fill = (name == "line" or name == "polyline") and "none" or "#000000" end
      local stroke = color(prop(tag, "stroke"))
      local sw = tonumber((prop(tag, "stroke%-width") or ""):match("[%d%.]+")) or 1
      parts[#parts + 1] = { cmds = I.parsePath(dd), fill = fill, stroke = stroke, width = sw }
    end
  end
  return { vb = vb, parts = parts }
end

-- A local copy of a remote image for LaTeX/Typst, which cannot fetch URLs.
function I.localCopy(img)
  if not img.url then return img.src end
  if not img.data then return nil end
  local dir = ".flow-cache"
  pandoc.system.make_directory(dir, true)
  local path = dir .. "/" .. pandoc.utils.sha1(img.src):sub(1, 16) .. "." .. (img.ext ~= "" and img.ext or "png")
  local f = io.open(path, "wb")
  if not f then return nil end
  f:write(img.data)
  f:close()
  return path
end

function I.dataUri(img)
  if not img.data or not img.mime then return img.src end
  if pandoc.mediabag.make_data_uri then return pandoc.mediabag.make_data_uri(img.mime, img.data) end
  return img.src
end

return I
