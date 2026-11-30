-- backend-typst.lua — scene → native Typst using only built-ins (curve, place, box).
-- No @preview packages, so documents compile offline.

local F = ...
local theme, text = F.theme, F.text
local fmt = F.fmtnum

local function col(c, pal)
  local h = theme.hex(c, pal)
  if not h or h == "none" then return nil end
  return 'rgb("' .. h .. '")'
end

local function pt(x, y) return string.format("(%spt, %spt)", fmt(x), fmt(y)) end

local function curveArgs(cmds)
  local out = {}
  for _, c in ipairs(cmds) do
    local op = c[1]
    if op == "M" then out[#out + 1] = "curve.move(" .. pt(c[2], c[3]) .. ")"
    elseif op == "L" then out[#out + 1] = "curve.line(" .. pt(c[2], c[3]) .. ")"
    elseif op == "C" then
      out[#out + 1] = "curve.cubic(" .. pt(c[2], c[3]) .. ", " .. pt(c[4], c[5]) .. ", " .. pt(c[6], c[7]) .. ")"
    elseif op == "Z" then out[#out + 1] = "curve.close()" end
  end
  return table.concat(out, ", ")
end

local function item(it, pal)
  if it.type == "path" then
    local fill, stroke = col(it.fill, pal), col(it.stroke, pal)
    if not fill and not stroke then return nil end
    local s = "none"
    if stroke then
      local dash = ""
      if it.dash == "dashed" or it.animate then dash = ', dash: (4pt, 3pt)'
      elseif it.dash == "dotted" then dash = ', dash: (1pt, 2pt)' end
      s = string.format('(paint: %s, thickness: %spt, join: "round"%s)', stroke, fmt(it.width or 1), dash)
    end
    return string.format("place(top + left, curve(fill: %s, stroke: %s, %s))", fill or "none", s, curveArgs(it.cmds))
  else
    local body = text.render(it.inl, "typst")
    local c = col(it.color, pal) or "black"
    local slack = 40 -- room so a slightly under-estimated label never wraps
    local bw = it.w + slack
    local dx = it.align == "left" and (it.x - it.w / 2) or (it.x - bw / 2)
    local al = it.align == "left" and "left + horizon" or "center + horizon"
    return string.format("place(top + left, dx: %spt, dy: %spt, box(width: %spt, height: %spt, align(%s, text(size: %spt, fill: %s)[%s])))",
      fmt(dx), fmt(it.y - it.h / 2), fmt(bw), fmt(it.h), al, fmt(it.size), c, body)
  end
end

return function(scene, ctx)
  local pal = scene.palette
  local out = {
    "#align(center, layout(size => {",
    string.format("  let natural = %spt", fmt(scene.width)),
    "  let s = if size.width < natural { size.width / natural } else { 1.0 }",
    string.format("  let body = block(width: %spt, height: %spt, breakable: false, inset: 0pt, {", fmt(scene.width), fmt(scene.height)),
    "    set par(justify: false, first-line-indent: 0pt, leading: 0.55em, spacing: 0pt)",
    "    set text(hyphenate: false, top-edge: \"cap-height\", bottom-edge: \"baseline\")",
  }
  for _, el in ipairs(scene.elements) do
    for _, it in ipairs(el.items) do
      local s = item(it, pal)
      if s then out[#out + 1] = "    " .. s end
    end
  end
  out[#out + 1] = "  })"
  out[#out + 1] = "  scale(s * 100%, reflow: true, body)"
  out[#out + 1] = "}))"
  return table.concat(out, "\n")
end
