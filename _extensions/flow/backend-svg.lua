-- backend-svg.lua — scene → inline SVG for HTML (and a standalone SVG fallback
-- for formats like docx).  HTML labels use <foreignObject> so Markdown, MathJax
-- and the page's own fonts apply; colours are CSS variables for light/dark mode.

local F = ...
local theme, text = F.theme, F.text
local fmt = F.fmtnum

local function esc(s)
  return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function d(cmds)
  local out = {}
  for _, c in ipairs(cmds) do
    if c[1] == "M" or c[1] == "L" then out[#out + 1] = c[1] .. fmt(c[2]) .. " " .. fmt(c[3])
    elseif c[1] == "C" then
      out[#out + 1] = "C" .. fmt(c[2]) .. " " .. fmt(c[3]) .. " " .. fmt(c[4]) .. " " .. fmt(c[5]) .. " " .. fmt(c[6]) .. " " .. fmt(c[7])
    else out[#out + 1] = "Z" end
  end
  return table.concat(out, " ")
end

return function(scene, ctx)
  local pal = scene.palette
  local standalone = ctx.standalone
  local function col(c)
    if c == nil or c == "none" then return "none" end
    if c:sub(1, 1) == "@" then
      if standalone then return pal.light[c:sub(2)] end
      return "var(--flow-" .. c:sub(2) .. ")"
    end
    return c
  end

  local function item(it)
    if it.type == "path" then
      local st = { "fill:" .. col(it.fill) }
      if it.stroke and it.stroke ~= "none" then
        st[#st + 1] = "stroke:" .. col(it.stroke)
        st[#st + 1] = "stroke-width:" .. fmt(it.width or 1)
        st[#st + 1] = "stroke-linejoin:round"
        if it.dash == "dashed" then st[#st + 1] = "stroke-dasharray:4 3"
        elseif it.dash == "dotted" then st[#st + 1] = "stroke-dasharray:1 2.5;stroke-linecap:round" end
      end
      local cls = it.animate and ' class="flow-animate"' or ""
      return string.format('<path%s d="%s" style="%s"/>', cls, d(it.cmds), table.concat(st, ";"))
    end
    if standalone then
      local lines = text.plainLines(it.inl)
      local lh = it.size * 1.25
      local y0 = it.y - (#lines - 1) * lh / 2
      local anchor, x = "middle", it.x
      if it.align == "left" then anchor, x = "start", it.x - it.w / 2 end
      local out = { string.format('<text x="%s" text-anchor="%s" font-family="Helvetica, Arial, sans-serif" font-size="%s" fill="%s">',
        fmt(x), anchor, fmt(it.size), col(it.color)) }
      for i, l in ipairs(lines) do
        out[#out + 1] = string.format('<tspan x="%s" y="%s" dominant-baseline="central">%s</tspan>', fmt(x), fmt(y0 + (i - 1) * lh), esc(l))
      end
      out[#out + 1] = "</text>"
      return table.concat(out)
    end
    local slack = 40
    local bw = it.w + slack
    local x = it.align == "left" and (it.x - it.w / 2) or (it.x - bw / 2)
    local justify = it.align == "left" and "flex-start" or "center"
    return string.format('<foreignObject x="%s" y="%s" width="%s" height="%s"><div xmlns="http://www.w3.org/1999/xhtml" class="flow-label" style="justify-content:%s;font-size:%spx;color:%s"><span>%s</span></div></foreignObject>',
      fmt(x), fmt(it.y - it.h / 2 - 2), fmt(bw), fmt(it.h + 4), justify, fmt(it.size), col(it.color), text.render(it.inl, "html"))
  end

  local id = ctx.id
  local out = {}
  out[#out + 1] = string.format(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %s %s" width="%s" height="%s" role="img" aria-labelledby="%s-t %s-d"%s>',
    fmt(scene.width), fmt(scene.height), fmt(scene.width * 4 / 3), fmt(scene.height * 4 / 3), id, id,
    standalone and "" or ' class="flow-svg"')
  out[#out + 1] = string.format('<title id="%s-t">%s</title><desc id="%s-d">%s</desc>', id, esc(ctx.title or "Diagram"), id, esc(ctx.alt or scene.description))
  if standalone then
    -- opaque card so the picture stays readable on dark backgrounds (e.g. GitHub dark mode)
    out[#out + 1] = string.format('<rect width="%s" height="%s" rx="6" fill="%s"/>', fmt(scene.width), fmt(scene.height), pal.light["label-bg"])
  end
  for _, el in ipairs(scene.elements) do
    local body = {}
    for _, it in ipairs(el.items) do body[#body + 1] = item(it) end
    local inner = table.concat(body)
    if el.kind == "node" then
      local tip = el.tooltip and ("<title>" .. esc(el.tooltip) .. "</title>") or ""
      local g = string.format('<g class="flow-node" data-id="%s">%s%s</g>', esc(el.id), tip, inner)
      if el.link and not standalone then
        g = string.format('<a href="%s" target="_top">%s</a>', esc(el.link), g)
      end
      out[#out + 1] = g
    elseif el.kind == "edge" or el.kind == "label" then
      out[#out + 1] = string.format('<g class="flow-%s" data-from="%s" data-to="%s">%s</g>',
        el.kind == "edge" and "edge" or "edge flow-edge-label", esc(el.from), esc(el.to), inner)
    else
      out[#out + 1] = string.format('<g class="flow-%s" data-id="%s">%s</g>', el.kind == "group" and "group" or "group-label", esc(el.id), inner)
    end
  end
  out[#out + 1] = "</svg>"
  local svg = table.concat(out, "\n")
  if standalone then
    return '<?xml version="1.0" encoding="UTF-8"?>\n' .. svg
  end

  local vars, dark = {}, {}
  for _, k in ipairs(theme.tokens) do
    vars[#vars + 1] = "--flow-" .. k .. ":" .. pal.light[k]
    dark[#dark + 1] = "--flow-" .. k .. ":" .. pal.dark[k]
  end
  local cls = "flow-diagram" .. (ctx.interactive and " flow-interactive" or "")
  -- both palettes live in the stylesheet (an inline style would beat the dark rule)
  return string.format('<style>#%s{%s}body.quarto-dark #%s{%s}</style>\n<div id="%s" class="%s">\n%s\n</div>',
    id, table.concat(vars, ";"), id, table.concat(dark, ";"), id, cls, svg)
end
