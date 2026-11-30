-- backend-tikz.lua — scene → plain TikZ (no TikZ libraries needed).
-- `y=-1pt` lets us use the scene's y-down coordinates verbatim.

local F = ...
local theme, text = F.theme, F.text
local fmt = F.fmtnum

local function col(c, pal)
  local h = theme.hex(c, pal)
  if not h or h == "none" then return nil end
  local r, g, b = theme.rgb(h)
  return string.format("{rgb,255:red,%d;green,%d;blue,%d}", r, g, b)
end

local function pathSpec(cmds)
  local out = {}
  for _, c in ipairs(cmds) do
    local op = c[1]
    if op == "M" then out[#out + 1] = string.format("(%s,%s)", fmt(c[2]), fmt(c[3]))
    elseif op == "L" then out[#out + 1] = string.format("-- (%s,%s)", fmt(c[2]), fmt(c[3]))
    elseif op == "C" then
      out[#out + 1] = string.format(".. controls (%s,%s) and (%s,%s) .. (%s,%s)",
        fmt(c[2]), fmt(c[3]), fmt(c[4]), fmt(c[5]), fmt(c[6]), fmt(c[7]))
    elseif op == "Z" then out[#out + 1] = "-- cycle" end
  end
  return table.concat(out, " ")
end

local LATEX_IMAGES = { png = true, jpg = true, jpeg = true, pdf = true }

local item

-- SVG images become native TikZ paths (LaTeX cannot include SVG files)
local function svgImage(it, pal)
  local svg = F.icons.svgParts(it.img.data, it.img.src)
  if not svg or #svg.parts == 0 then return nil end
  local vb = svg.vb
  local s = math.min(it.w / vb[3], it.h / vb[4])
  local ox = it.x - vb[3] * s / 2 - vb[1] * s
  local oy = it.y - vb[4] * s / 2 - vb[2] * s
  local out = {}
  for _, p in ipairs(svg.parts) do
    local cmds = {}
    for _, c in ipairs(p.cmds) do
      local t = { c[1] }
      for k = 2, #c, 2 do t[k], t[k + 1] = c[k] * s + ox, c[k + 1] * s + oy end
      cmds[#cmds + 1] = t
    end
    local line = item({ type = "path", cmds = cmds, fill = p.fill, stroke = p.stroke, width = p.width * s }, pal)
    if line then out[#out + 1] = line end
  end
  return table.concat(out, "\n")
end

local function image(it, pal)
  local img = it.img
  if img.ext == "svg" then return svgImage(it, pal) end
  if not LATEX_IMAGES[img.ext] then
    F.warn("LaTeX cannot include ." .. img.ext .. " images ('" .. img.src .. "'); use PNG, JPEG, PDF or SVG")
    return nil
  end
  local path = F.icons.localCopy(img)
  if not path then return nil end
  return string.format("\\node[inner sep=0pt,anchor=center] at (%s,%s) {\\includegraphics[width=%spt,height=%spt]{%s}};",
    fmt(it.x), fmt(it.y), fmt(it.w), fmt(it.h), path)
end

function item(it, pal)
  if it.type == "image" then return image(it, pal) end
  if it.type == "path" then
    local o = {}
    local fill, stroke = col(it.fill, pal), col(it.stroke, pal)
    if fill then o[#o + 1] = "fill=" .. fill end
    if stroke then
      o[#o + 1] = "draw=" .. stroke
      o[#o + 1] = "line width=" .. fmt(it.width or 1) .. "pt"
      if it.cap == "round" then o[#o + 1] = "line cap=round" end
      -- `animate` is HTML-only: in PDF the edge keeps its own (solid/dashed) style
      if it.dash == "dashed" then o[#o + 1] = "dash pattern=on 4pt off 3pt"
      elseif it.dash == "dotted" then o[#o + 1] = "dash pattern=on 1pt off 2pt" end
    end
    if #o == 0 then return nil end
    return string.format("\\path[%s] %s;", table.concat(o, ","), pathSpec(it.cmds))
  else
    local size = it.size
    local font = string.format("\\fontsize{%s}{%s}\\selectfont", fmt(size), fmt(size * 1.25))
    local c = col(it.color, pal) or "black"
    local body = text.render(it.inl, "latex")
    if it.align == "left" then
      return string.format("\\node[inner sep=0pt,anchor=west,align=left,text=%s,font=%s] at (%s,%s) {%s};",
        c, font, fmt(it.x - it.w / 2), fmt(it.y), body)
    end
    return string.format("\\node[inner sep=0pt,anchor=center,align=center,text=%s,font=%s] at (%s,%s) {%s};",
      c, font, fmt(it.x), fmt(it.y), body)
  end
end

return function(scene, ctx)
  local pal = scene.palette
  local out = {
    "\\begin{tikzpicture}[x=1pt,y=-1pt,line join=round]",
    string.format("\\useasboundingbox (0,0) rectangle (%s,%s);", fmt(scene.width), fmt(scene.height)),
  }
  for _, el in ipairs(scene.elements) do
    out[#out + 1] = "% " .. el.kind .. " " .. (el.id or ((el.from or "") .. "->" .. (el.to or "")))
    for _, it in ipairs(el.items) do
      local s = item(it, pal)
      if s then out[#out + 1] = s end
    end
  end
  out[#out + 1] = "\\end{tikzpicture}"
  local pic = table.concat(out, "\n")
  -- shrink to \linewidth when wider, never enlarge
  local fit = "\\sbox{\\flowbox}{" .. pic .. "}%\n" ..
      "\\ifdim\\wd\\flowbox>\\linewidth\\resizebox{\\linewidth}{!}{\\usebox{\\flowbox}}\\else\\usebox{\\flowbox}\\fi"
  if ctx.inFigure then return fit end
  return "\\begin{center}\n" .. fit .. "\n\\end{center}"
end
