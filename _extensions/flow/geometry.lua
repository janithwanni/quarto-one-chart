-- geometry.lua — vectors, path builder, node shapes, boundary clipping, arrowheads.
-- Everything is expressed as format-neutral path commands:
--   {"M",x,y} {"L",x,y} {"C",x1,y1,x2,y2,x,y} {"Z"}
-- Coordinates are in points with y pointing down.

local F = ...
local G = {}

-- ── vectors ──────────────────────────────────────────────────────────────
local function V(x, y) return { x = x, y = y } end
local function add(a, b) return V(a.x + b.x, a.y + b.y) end
local function sub(a, b) return V(a.x - b.x, a.y - b.y) end
local function mul(a, s) return V(a.x * s, a.y * s) end
local function dot(a, b) return a.x * b.x + a.y * b.y end
local function len(a) return math.sqrt(a.x * a.x + a.y * a.y) end
local function unit(a)
  local l = len(a)
  if l < 1e-9 then return V(0, 0) end
  return V(a.x / l, a.y / l)
end
local function perp(a) return V(-a.y, a.x) end
G.V, G.add, G.sub, G.mul, G.dot, G.len, G.unit, G.perp = V, add, sub, mul, dot, len, unit, perp

-- ── path builder ─────────────────────────────────────────────────────────
local Path = {}
Path.__index = Path
function G.path() return setmetatable({ cmds = {} }, Path) end
function Path:M(x, y) table.insert(self.cmds, { "M", x, y }); return self end
function Path:L(x, y) table.insert(self.cmds, { "L", x, y }); return self end
function Path:C(a, b, c, d, x, y) table.insert(self.cmds, { "C", a, b, c, d, x, y }); return self end
function Path:Z() table.insert(self.cmds, { "Z" }); return self end

local K = 0.5523 -- cubic approximation of a quarter circle

function G.ellipse(p, cx, cy, rx, ry)
  local kx, ky = rx * K, ry * K
  p:M(cx + rx, cy)
  p:C(cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry)
  p:C(cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy)
  p:C(cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry)
  p:C(cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy)
  return p:Z()
end

function G.roundRect(p, x0, y0, x1, y1, r)
  r = math.max(0, math.min(r or 0, (x1 - x0) / 2, (y1 - y0) / 2))
  if r == 0 then return p:M(x0, y0):L(x1, y0):L(x1, y1):L(x0, y1):Z() end
  local k = r * (1 - K)
  return p:M(x0 + r, y0):L(x1 - r, y0):C(x1 - k, y0, x1, y0 + k, x1, y0 + r)
      :L(x1, y1 - r):C(x1, y1 - k, x1 - k, y1, x1 - r, y1)
      :L(x0 + r, y1):C(x0 + k, y1, x0, y1 - k, x0, y1 - r)
      :L(x0, y0 + r):C(x0, y0 + k, x0 + k, y0, x0 + r, y0):Z()
end

function G.poly(p, pts, closed)
  p:M(pts[1][1], pts[1][2])
  for i = 2, #pts do p:L(pts[i][1], pts[i][2]) end
  if closed ~= false then p:Z() end
  return p
end

-- ── shapes ───────────────────────────────────────────────────────────────
-- size(tw, th, px, py) -> w, h       (tw/th: label extent, px/py: padding)
-- draw(cx, cy, w, h)  -> list of { cmds, fill = true|false|"stroke" }
-- boundary: "rect" | "ellipse" | "diamond"     dy: label offset
local S = {}
G.shapes = S

local function rectSize(tw, th, px, py) return tw + 2 * px, th + 2 * py end
local function boxDraw(r)
  return function(cx, cy, w, h)
    local p = G.path()
    G.roundRect(p, cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2, type(r) == "function" and r(w, h) or r)
    return { { p.cmds, fill = true } }
  end
end
local function polyShape(extra, ptsFn)
  return {
    boundary = "rect",
    size = function(tw, th, px, py)
      local h = th + 2 * py
      return tw + 2 * px + extra * h, h
    end,
    draw = function(cx, cy, w, h)
      local x0, y0, x1, y1 = cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2
      return { { G.poly(G.path(), ptsFn(x0, y0, x1, y1, cx, cy, w, h)).cmds, fill = true } }
    end,
  }
end

S.box = { boundary = "rect", size = rectSize, draw = boxDraw(0) }
S.rounded = { boundary = "rect", size = rectSize, draw = boxDraw(6) }
S.stadium = {
  boundary = "rect",
  size = function(tw, th, px, py) local h = th + 2 * py; return tw + 2 * px + h * 0.5, h end,
  draw = boxDraw(function(w, h) return h / 2 end),
}
S.subroutine = {
  boundary = "rect",
  size = function(tw, th, px, py) return tw + 2 * px + 16, th + 2 * py end,
  draw = function(cx, cy, w, h)
    local x0, y0, x1, y1 = cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2
    local inner = G.path():M(x0 + 7, y0):L(x0 + 7, y1):M(x1 - 7, y0):L(x1 - 7, y1)
    return { boxDraw(0)(cx, cy, w, h)[1], { inner.cmds, fill = false } }
  end,
}
S.circle = {
  boundary = "ellipse",
  size = function(tw, th, px, py)
    local d = math.max(math.sqrt(tw * tw + th * th) + 2 * py, th + 2 * py + 6)
    return d, d
  end,
  draw = function(cx, cy, w, h)
    return { { G.ellipse(G.path(), cx, cy, w / 2, h / 2).cmds, fill = true } }
  end,
}
S.doublecircle = {
  boundary = "ellipse",
  size = function(tw, th, px, py)
    local w = S.circle.size(tw, th, px, py)
    return w + 8, w + 8
  end,
  draw = function(cx, cy, w, h)
    return {
      { G.ellipse(G.path(), cx, cy, w / 2, h / 2).cmds, fill = true },
      { G.ellipse(G.path(), cx, cy, w / 2 - 4, h / 2 - 4).cmds, fill = false },
    }
  end,
}
S.ellipse = {
  boundary = "ellipse",
  size = function(tw, th, px, py) return tw * 1.3 + 2 * px, th * 1.4 + 2 * py end,
  draw = S.circle.draw,
}
S.diamond = {
  boundary = "diamond",
  size = function(tw, th, px, py) return tw * 1.5 + 2.2 * px, th * 1.9 + 2 * py end,
  draw = function(cx, cy, w, h)
    local pts = { { cx, cy - h / 2 }, { cx + w / 2, cy }, { cx, cy + h / 2 }, { cx - w / 2, cy } }
    return { { G.poly(G.path(), pts).cmds, fill = true } }
  end,
}
S.hexagon = polyShape(0.5, function(x0, y0, x1, y1, cx, cy, w, h)
  local i = h / 4
  return { { x0 + i, y0 }, { x1 - i, y0 }, { x1, cy }, { x1 - i, y1 }, { x0 + i, y1 }, { x0, cy } }
end)
S.parallelogram = polyShape(0.35, function(x0, y0, x1, y1, cx, cy, w, h)
  local k = h * 0.35
  return { { x0 + k, y0 }, { x1, y0 }, { x1 - k, y1 }, { x0, y1 } }
end)
S["parallelogram-alt"] = polyShape(0.35, function(x0, y0, x1, y1, cx, cy, w, h)
  local k = h * 0.35
  return { { x0, y0 }, { x1 - k, y0 }, { x1, y1 }, { x0 + k, y1 } }
end)
S.trapezoid = polyShape(0.7, function(x0, y0, x1, y1, cx, cy, w, h)
  local k = h * 0.35
  return { { x0 + k, y0 }, { x1 - k, y0 }, { x1, y1 }, { x0, y1 } }
end)
S["trapezoid-alt"] = polyShape(0.7, function(x0, y0, x1, y1, cx, cy, w, h)
  local k = h * 0.35
  return { { x0, y0 }, { x1, y0 }, { x1 - k, y1 }, { x0 + k, y1 } }
end)
S.flag = polyShape(0.3, function(x0, y0, x1, y1, cx, cy, w, h)
  return { { x0, y0 }, { x1, y0 }, { x1, y1 }, { x0, y1 }, { x0 + h * 0.3, cy } }
end)
S.note = {
  boundary = "rect",
  size = function(tw, th, px, py) return tw + 2 * px + 6, th + 2 * py end,
  draw = function(cx, cy, w, h)
    local x0, y0, x1, y1, f = cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2, 9
    local body = G.poly(G.path(), { { x0, y0 }, { x1 - f, y0 }, { x1, y0 + f }, { x1, y1 }, { x0, y1 } })
    local fold = G.path():M(x1 - f, y0):L(x1 - f, y0 + f):L(x1, y0 + f)
    return { { body.cmds, fill = true }, { fold.cmds, fill = false } }
  end,
}
S.cylinder = {
  boundary = "rect",
  dy = 3,
  size = function(tw, th, px, py)
    local w = tw + 2 * px
    return w, th + 2 * py + 2 * math.min(9, math.max(4, w * 0.08))
  end,
  draw = function(cx, cy, w, h)
    local x0, y0, x1, y1 = cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2
    local rx, ry = w / 2, math.min(9, math.max(4, w * 0.08))
    local kx, ky = rx * K, ry * K
    local body = G.path():M(x0, y0 + ry):L(x0, y1 - ry)
        :C(x0, y1 - ry + ky, cx - kx, y1, cx, y1):C(cx + kx, y1, x1, y1 - ry + ky, x1, y1 - ry)
        :L(x1, y0 + ry)
        :C(x1, y0 + ry - ky, cx + kx, y0, cx, y0):C(cx - kx, y0, x0, y0 + ry - ky, x0, y0 + ry):Z()
    local lip = G.path():M(x0, y0 + ry)
        :C(x0, y0 + ry + ky, cx - kx, y0 + 2 * ry, cx, y0 + 2 * ry)
        :C(cx + kx, y0 + 2 * ry, x1, y0 + ry + ky, x1, y0 + ry)
    return { { body.cmds, fill = true }, { lip.cmds, fill = false } }
  end,
}
S.document = {
  boundary = "rect",
  dy = -3,
  size = function(tw, th, px, py) local h = th + 2 * py; return tw + 2 * px, h * 1.18 end,
  draw = function(cx, cy, w, h)
    local x0, y0, x1, y1 = cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2
    local a = h * 0.08
    local p = G.path():M(x0, y0):L(x1, y0):L(x1, y1 - a)
        :C(x1 - w * 0.3, y1 - a * 3.2, x0 + w * 0.3, y1 + a * 1.6, x0, y1 - a):Z()
    return { { p.cmds, fill = true } }
  end,
}
S.point = {
  boundary = "ellipse",
  nolabel = true,
  size = function() return 12, 12 end,
  draw = function(cx, cy, w, h)
    return { { G.ellipse(G.path(), cx, cy, w / 2, h / 2).cmds, fill = "stroke" } }
  end,
}
S.none = { boundary = "rect", size = rectSize, draw = function() return {} end }

G.shapeAliases = {
  rect = "box", rectangle = "box", square = "box", process = "box",
  round = "rounded", ["round-rect"] = "rounded",
  pill = "stadium", terminal = "stadium", terminator = "stadium",
  database = "cylinder", db = "cylinder", storage = "cylinder",
  rhombus = "diamond", decision = "diamond",
  oval = "ellipse",
  io = "parallelogram", data = "parallelogram", lean = "parallelogram",
  doc = "document", comment = "note",
  plain = "none", plaintext = "none", text = "none",
  start = "point", dot = "point", ["end"] = "doublecircle", stop = "doublecircle",
  asymmetric = "flag", predefined = "subroutine",
}

function G.shape(name)
  name = (name or "box"):lower()
  name = G.shapeAliases[name] or name
  return S[name] and name or "box", S[name] or S.box
end

-- ── boundary clipping ────────────────────────────────────────────────────
-- Point on the outline of `n` (fields x, y, w, h, boundary) in direction d (unit).
function G.boundary(n, d)
  local hw, hh = n.w / 2, n.h / 2
  local ax, ay = math.abs(d.x), math.abs(d.y)
  if ax < 1e-9 and ay < 1e-9 then return V(n.x, n.y) end
  local t
  if n.boundary == "ellipse" then
    t = 1 / math.sqrt((d.x / hw) ^ 2 + (d.y / hh) ^ 2)
  elseif n.boundary == "diamond" then
    t = 1 / (ax / hw + ay / hh)
  else
    t = math.min(ax > 1e-9 and hw / ax or math.huge, ay > 1e-9 and hh / ay or math.huge)
  end
  return V(n.x + d.x * t, n.y + d.y * t)
end

local r2 = math.sqrt(0.5)
G.ports = {
  n = V(0, -1), s = V(0, 1), e = V(1, 0), w = V(-1, 0),
  ne = V(r2, -r2), nw = V(-r2, -r2), se = V(r2, r2), sw = V(-r2, r2),
  top = V(0, -1), bottom = V(0, 1), right = V(1, 0), left = V(-1, 0),
}

-- ── arrowheads ───────────────────────────────────────────────────────────
-- Returns list of path items and how much the edge line must be shortened.
G.arrowAliases = {
  arrow = "normal", triangle = "normal", [">"] = "normal", filled = "normal",
  vee = "open", ["open-arrow"] = "open",
  onormal = "empty", hollow = "empty", ["open-triangle"] = "empty", inheritance = "empty",
  o = "circle", odot = "circle", ["empty-circle"] = "circle",
  x = "cross", bar = "tee", diamondfilled = "diamond", ["open-diamond"] = "odiamond",
}
function G.arrow(kind, tip, dir, sw, color, bg)
  kind = G.arrowAliases[kind or "none"] or kind or "none"
  if kind == "none" then return {}, 0 end
  local s = 1 + (sw - 1) * 0.45
  local pp = perp(dir)
  local function pt(along, side) return add(add(tip, mul(dir, -along * s)), mul(pp, side * s)) end
  local function fillPoly(pts, fill, w)
    local p = G.path()
    p:M(pts[1].x, pts[1].y)
    for i = 2, #pts do p:L(pts[i].x, pts[i].y) end
    p:Z()
    return { type = "path", cmds = p.cmds, fill = fill, stroke = color, width = w or 0.8 }
  end
  if kind == "normal" then
    return { fillPoly({ tip, pt(9, 3.6), pt(9, -3.6) }, color) }, 8 * s
  elseif kind == "empty" then
    -- hollow triangle (UML inheritance): the line stops at its base
    return { fillPoly({ tip, pt(10, 5), pt(10, -5) }, bg, sw) }, 10 * s
  elseif kind == "open" then
    local a, b = pt(8, 4), pt(8, -4)
    local p = G.path():M(a.x, a.y):L(tip.x, tip.y):L(b.x, b.y)
    return { { type = "path", cmds = p.cmds, stroke = color, width = sw } }, 0.6
  elseif kind == "circle" or kind == "dot" then
    local r = 3.6 * s
    local c = add(tip, mul(dir, -r))
    return { { type = "path", cmds = G.ellipse(G.path(), c.x, c.y, r, r).cmds,
      fill = kind == "dot" and color or bg, stroke = color, width = sw } }, 2 * r
  elseif kind == "diamond" or kind == "odiamond" then
    return { fillPoly({ tip, pt(6, 4), pt(12, 0), pt(6, -4) }, kind == "diamond" and color or bg) }, 12 * s
  elseif kind == "cross" then
    local c = add(tip, mul(dir, -4 * s))
    local d1, d2 = mul(add(dir, pp), 3.2 * s), mul(sub(dir, pp), 3.2 * s)
    local p = G.path():M(c.x - d1.x, c.y - d1.y):L(c.x + d1.x, c.y + d1.y)
        :M(c.x - d2.x, c.y - d2.y):L(c.x + d2.x, c.y + d2.y)
    return { { type = "path", cmds = p.cmds, stroke = color, width = sw * 1.2 } }, 0
  elseif kind == "tee" then
    local a, b = pt(0, 5), pt(0, -5)
    local p = G.path():M(a.x, a.y):L(b.x, b.y)
    return { { type = "path", cmds = p.cmds, stroke = color, width = sw * 1.4 } }, 0
  end
  return {}, 0
end

-- ── flattening & measurement along a path ────────────────────────────────
function G.flatten(cmds)
  local pts, cur = {}, nil
  for _, c in ipairs(cmds) do
    if c[1] == "M" or c[1] == "L" then
      cur = V(c[2], c[3]); pts[#pts + 1] = cur
    elseif c[1] == "C" and cur then
      local p0, p1, p2, p3 = cur, V(c[2], c[3]), V(c[4], c[5]), V(c[6], c[7])
      for i = 1, 16 do
        local t = i / 16
        local u = 1 - t
        pts[#pts + 1] = V(u ^ 3 * p0.x + 3 * u * u * t * p1.x + 3 * u * t * t * p2.x + t ^ 3 * p3.x,
          u ^ 3 * p0.y + 3 * u * u * t * p1.y + 3 * u * t * t * p2.y + t ^ 3 * p3.y)
      end
      cur = p3
    end
  end
  return pts
end

function G.pointAt(pts, frac)
  local total = 0
  for i = 2, #pts do total = total + len(sub(pts[i], pts[i - 1])) end
  local target, acc = total * frac, 0
  for i = 2, #pts do
    local l = len(sub(pts[i], pts[i - 1]))
    if acc + l >= target and l > 0 then
      return add(pts[i - 1], mul(sub(pts[i], pts[i - 1]), (target - acc) / l))
    end
    acc = acc + l
  end
  return pts[#pts] or V(0, 0)
end

-- Polyline with rounded corners of radius r.
function G.roundedPolyline(pts, r)
  local p = G.path():M(pts[1].x, pts[1].y)
  for i = 2, #pts - 1 do
    local a, b, c = pts[i - 1], pts[i], pts[i + 1]
    local rr = math.min(r, len(sub(a, b)) / 2, len(sub(c, b)) / 2)
    local p1 = add(b, mul(unit(sub(a, b)), rr))
    local p2 = add(b, mul(unit(sub(c, b)), rr))
    p:L(p1.x, p1.y)
    local c1, c2 = add(p1, mul(sub(b, p1), 0.55)), add(p2, mul(sub(b, p2), 0.55))
    p:C(c1.x, c1.y, c2.x, c2.y, p2.x, p2.y)
  end
  p:L(pts[#pts].x, pts[#pts].y)
  return p
end

return G
