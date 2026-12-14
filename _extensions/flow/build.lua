-- build.lua — graph model → scene (format-neutral list of paths and text boxes).
-- All geometry is decided here, once, so every output format draws the same picture.

local F = ...
local geo, text, theme, layout = F.geometry, F.text, F.theme, F.layout
local V, add, sub, mul, dot, unit, len = geo.V, geo.add, geo.sub, geo.mul, geo.dot, geo.unit, geo.len

local B = {}

local function num(v, default)
  if v == nil then return default end
  local n = tonumber((tostring(v):gsub("p[tx]$", "")))
  return n or default
end

local function truthy(v)
  return v == true or v == "true" or v == "yes" or v == "1"
end

local DASH_WORDS = { dashed = "dashed", dotted = "dotted", solid = "solid", invis = "invis",
  invisible = "invis", bold = "bold", filled = "filled", rounded = "rounded" }

-- Collect style names (classes + style attr), merge: defaults < styles < own attrs.
local function resolve(G, defaults, item)
  local out = {}
  for k, v in pairs(defaults or {}) do out[k] = v end
  local names = {}
  for _, c in ipairs(item.classes or {}) do names[#names + 1] = c end
  local extra = {}
  local function collect(s)
    for name in tostring(s):gmatch("[^%s,]+") do
      if G.styles[name] then names[#names + 1] = name
      elseif DASH_WORDS[name] then extra[#extra + 1] = DASH_WORDS[name]
      else F.warn("unknown style '" .. name .. "'") end
    end
  end
  if out.style then collect(out.style) end
  if item.attrs.style then collect(item.attrs.style) end
  for _, name in ipairs(names) do
    for k, v in pairs(G.styles[name]) do out[k] = v end
  end
  for k, v in pairs(item.attrs) do out[k] = v end
  for _, w in ipairs(extra) do
    if w == "dashed" or w == "dotted" or w == "solid" then out.dash = out.dash or w
    elseif w == "invis" then out.invisible = "true"
    elseif w == "bold" then out["stroke-width"] = out["stroke-width"] or "2.2"
    elseif w == "rounded" and not item.attrs.shape then out.shape = out.shape or "rounded" end
  end
  return out
end

local function dashOf(a)
  local d = a.dash or a["stroke-dasharray"] or a["line-style"]
  if d == nil then return nil end
  d = tostring(d):lower()
  if d == "solid" or d == "none" or d == "false" then return nil end
  if d == "dotted" or d == "dot" then return "dotted" end
  return "dashed"
end

function B.build(G, opts)
  local fs = opts.fontsize
  local pal = theme.palette(opts.theme, opts.colors)
  local scale = fs / 10
  local px, py = 12 * scale, 7 * scale

  -- ── nodes ──────────────────────────────────────────────────────────────
  local nodes, byId = {}, {}
  for _, id in ipairs(G.order) do
    local raw = G.nodes[id]
    local a = resolve(G, G.nodeDefaults, raw)
    local shapeName, shape = geo.shape(a.shape)
    local labelText = a.label
    if labelText == nil then labelText = id end
    local inl = (not shape.nolabel) and text.parse(labelText) or nil
    if inl and truthy(a.bold or (a["font-weight"] == "bold" and "true")) then inl = pandoc.Inlines({ pandoc.Strong(inl) }) end
    local tw, th = text.measure(inl, fs)

    -- media: an icon or an image, above (default) or left of the label
    local media
    if a.icon and a.icon ~= "" and not shape.nolabel then
      local ic = F.icons.resolve(a.icon)
      if ic then
        local sz = num(a["icon-size"], (inl and 20 or 28) * scale)
        local ic_col = a["icon-color"]
        local color = (ic_col and ic_col:lower() == "brand") and ic.hex or nil
        if ic_col and ic_col:lower() == "brand" and not ic.hex then
          F.warn("icon '" .. a.icon .. "' has no brand colour")
        end
        color = color or theme.color(ic_col ~= "brand" and ic_col or nil) or "@node-stroke"
        media = { kind = "icon", icon = ic, w = sz, h = sz, color = color }
      end
    elseif a.image and a.image ~= "" and not shape.nolabel then
      local img = F.icons.image(a.image)
      if img then
        local iw, ih = num(a["image-width"]), num(a["image-height"])
        if not iw and not ih then iw = (inl and 56 or 72) * scale end
        iw = iw or ih / img.aspect
        ih = ih or iw * img.aspect
        media = { kind = "image", img = img, w = iw, h = ih }
      end
    end
    local mpos = tostring(a["icon-position"] or a["image-position"] or "top"):lower()
    local gap = 4 * scale
    local cw, ch = tw, th
    if media then
      if not inl then cw, ch = media.w, media.h
      elseif mpos == "left" then cw, ch = media.w + gap + tw, math.max(media.h, th)
      else cw, ch = math.max(media.w, tw), media.h + gap + th end
    end
    local w, h = shape.size(cw, ch, px, py)
    w = num(a.width, math.max(w, shape.nolabel and w or 36 * scale))
    h = num(a.height, h)
    local n = {
      id = id, w = w, h = h, shape = shapeName, shapeDef = shape, boundary = shape.boundary,
      inl = inl, tw = tw, th = th, chain = raw.chain or {},
      media = media, mpos = mpos, cw = cw, ch = ch,
      fill = theme.color(a.fill or a.background or a.bg) or "@node-fill",
      stroke = theme.color(a.stroke or a["border-color"]) or "@node-stroke",
      textColor = theme.color(a.text or a.color or a["font-color"] or a.fontcolor) or "@node-text",
      strokeWidth = num(a["stroke-width"] or a.penwidth, 1.2),
      dash = dashOf(a),
      link = a.link or a.href or a.url,
      tooltip = a.tooltip,
      label = inl and text.plain(inl) or id,
      align = tostring(a.align or a["text-align"] or ""):lower() == "left" and "left" or nil,
    }
    if shapeName == "none" then n.stroke = "none"; n.fill = "none" end
    nodes[#nodes + 1] = n
    byId[id] = n
  end

  -- ── edges ──────────────────────────────────────────────────────────────
  local dir = opts.direction
  local horiz = dir == "LR" or dir == "RL"
  local edges = {}
  for i, raw in ipairs(G.edges) do
    local a = resolve(G, G.edgeDefaults, raw)
    local head = a.head or a.arrowhead or "normal"
    local tail = a.tail or a.arrowtail or "none"
    if a.dir == "both" then head, tail = "normal", "normal"
    elseif a.dir == "back" then head, tail = "none", "normal"
    elseif a.dir == "none" then head, tail = "none", "none" end
    local inl = text.parse(a.label)
    local lw, lh = text.measure(inl, fs * 0.9)
    local e = {
      id = i, u = byId[raw.from], v = byId[raw.to], self = raw.from == raw.to,
      fromPort = (a.from or a.tailport or raw.fromPort), toPort = (a.to or a.headport or raw.toPort),
      minlen = math.max(1, math.floor(num(a.minlen, 1))),
      head = head, tail = tail, inl = inl, lw = lw, lh = lh,
      color = theme.color(a.stroke or a.color) or "@edge",
      labelColor = theme.color(a["label-color"] or a.fontcolor or a["font-color"]) or "@edge-text",
      width = num(a["stroke-width"] or a.penwidth, 1.2),
      dash = dashOf(a),
      route = a.route or a.routing or a.curve,
      animate = truthy(a.animate),
      invisible = truthy(a.invisible) or truthy(a.invis),
      label = inl and text.plain(inl) or nil,
      tooltip = a.tooltip,
    }
    if e.fromPort then e.fromPort = tostring(e.fromPort):lower() end
    if e.toPort then e.toPort = tostring(e.toPort):lower() end
    if e.fromPort and not geo.ports[e.fromPort] then e.fromPort = nil end
    if e.toPort and not geo.ports[e.toPort] then e.toPort = nil end
    -- room a label needs between two layers; layout widens only the gap it sits in
    if inl and not e.self then e.rankNeed = horiz and (lw + 30) or (lh + 26) end
    edges[#edges + 1] = e
  end

  -- ── layout ─────────────────────────────────────────────────────────────
  local groupLabelH = fs * 0.9 * 1.3 + 6
  local hasGroups = #G.groupOrder > 0
  local rankExtra = (hasGroups and not horiz) and groupLabelH or 0
  for _, e in ipairs(edges) do
    if e.self then
      local extra = e.inl and ((horiz and e.lh or e.lw) + 8) or 0
      e.u.loopPad = math.max(e.u.loopPad or 0, 34 + extra)
    end
  end
  local ranks = {}
  for _, rc in ipairs(G.ranks or {}) do
    local list = {}
    for _, id in ipairs(rc.ids) do if byId[id] then list[#list + 1] = byId[id] end end
    if #list > 0 then ranks[#ranks + 1] = { kind = rc.kind, nodes = list } end
  end
  -- an edge between nodes on one layer runs along it: leave room for its label and arrow
  for _, e in ipairs(edges) do
    if not e.self then
      e.flatPad = (e.inl and ((horiz and e.lh or e.lw) + 16) or 0) + 18
    end
  end
  local lay = layout.run(nodes, edges, {
    direction = dir, ranksep = opts.ranksep, rankExtra = rankExtra, nodesep = opts.nodesep,
    dummyWidth = 6, dummySep = 10, groupPad = opts.groupPad,
    groupLead = (hasGroups and horiz) and groupLabelH or 0, iterations = 24,
    ranks = ranks,
  })
  local rv, ov = lay.rankVec, lay.orderVec

  -- ── routing ──────────────────────────────────────────────────────────────
  -- spread parallel edges between the same pair of nodes
  local pairs_ = {}
  for _, e in ipairs(edges) do
    if not e.self then
      local k1, k2 = e.u.id, e.v.id
      local key = (k1 < k2) and (k1 .. "\0" .. k2) or (k2 .. "\0" .. k1)
      pairs_[key] = pairs_[key] or {}
      table.insert(pairs_[key], e)
    end
  end
  for _, list in pairs(pairs_) do
    if #list > 1 then
      for i, e in ipairs(list) do e.offset = (i - (#list + 1) / 2) * 14 end
    end
  end

  local function P(o, r) return add(mul(ov, o), mul(rv, r)) end
  local function halfR(x) if x.dummy then return 0 end return horiz and x.w / 2 or x.h / 2 end
  local function sgn(v) return v >= 0 and 1 or -1 end

  local function orthogonalize(pts, t0)
    local out = { pts[1] }
    local prevH = math.abs(t0.x) > math.abs(t0.y)
    for i = 2, #pts do
      local a, b = out[#out], pts[i]
      if math.abs(a.x - b.x) > 0.5 and math.abs(a.y - b.y) > 0.5 then
        local corner = prevH and V(b.x, a.y) or V(a.x, b.y)
        out[#out + 1] = corner
        prevH = not prevH
      elseif math.abs(a.x - b.x) > 0.5 then
        prevH = true
      elseif math.abs(a.y - b.y) > 0.5 then
        prevH = false
      end
      out[#out + 1] = b
    end
    -- drop duplicates and collinear points
    local clean = { out[1] }
    for i = 2, #out do
      if len(sub(out[i], clean[#clean])) > 0.5 then clean[#clean + 1] = out[i] end
    end
    local res = { clean[1] }
    for i = 2, #clean - 1 do
      local a, b, c = res[#res], clean[i], clean[i + 1]
      local cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
      if math.abs(cross) > 0.5 then res[#res + 1] = b end
    end
    res[#res + 1] = clean[#clean]
    return res
  end

  -- chain of layout points from e.u to e.v
  local function chainPts(e)
    local pts = {}
    for _, x in ipairs(e.chain) do pts[#pts + 1] = x end
    if e.reversed then
      local r = {}
      for i = #pts, 1, -1 do r[#r + 1] = pts[i] end
      pts = r
    end
    return pts
  end
  local function pos(x) return V(x.x, x.y) end

  -- half the thickness of each layer, along the rank direction
  local layerHalf = {}
  for l, layer in ipairs(lay.layers) do
    local m = 0
    for _, x in ipairs(layer) do m = math.max(m, x.sr) end
    layerHalf[l] = m / 2
  end
  -- the gap between the layers of a and b: its middle and its length (rank coordinates)
  local function gapOf(a, b)
    local s = sgn(b.r - a.r)
    local fa, fb = a.r + s * layerHalf[a.rank + 1], b.r - s * layerHalf[b.rank + 1]
    return (fa + fb) / 2, math.abs(fb - fa)
  end

  -- Where many edges meet one node, keep them apart:
  --  * spline: the ends on one side of a node are spread along that side,
  --    in the order of the points they come from, so arrowheads don't pile up;
  --  * ortho: edges into one node share one bus line in the gap before it,
  --    and each target in a gap gets its own line.
  local sides, gaps = {}, {}
  local function addEnd(n, s, e, field, o)
    local key = n.id .. "\0" .. s
    sides[key] = sides[key] or { node = n, list = {} }
    table.insert(sides[key].list, { e = e, field = field, o = o })
  end
  for _, e in ipairs(edges) do
    if not e.self and not e.flat and not e.invisible then
      local mode = e.route or opts.routing
      local pts = chainPts(e)
      local n = #pts
      if mode == "ortho" then
        local a, b = pts[n - 1], pts[n]
        local g = math.min(a.rank, b.rank)
        gaps[g] = gaps[g] or { list = {}, byNode = {} }
        local T = gaps[g]
        if not T.byNode[b] then
          T.byNode[b] = { node = b }
          table.insert(T.list, T.byNode[b])
        end
        e.track = T.byNode[b]
      elseif mode ~= "straight" then
        if not e.fromPort then
          addEnd(pts[1], sgn(pts[2].r - pts[1].r), e, "startOff", dot(pos(pts[2]), ov))
        end
        if not e.toPort then
          addEnd(pts[n], sgn(pts[n - 1].r - pts[n].r), e, "endOff", dot(pos(pts[n - 1]), ov))
        end
      end
    end
  end
  for _, S in pairs(sides) do
    local list, k = S.list, #S.list
    if k > 1 then
      table.sort(list, function(p, q)
        if math.abs(p.o - q.o) > 1e-6 then return p.o < q.o end
        local po, qo = p.e.offset or 0, q.e.offset or 0
        if po ~= qo then return po < qo end
        return p.e.id < q.e.id
      end)
      local face = horiz and S.node.h or S.node.w
      local step = math.min(14, face * 0.7 / (k - 1))
      for i, p in ipairs(list) do p.e[p.field] = (i - (k + 1) / 2) * step end
    end
  end
  for _, T in pairs(gaps) do
    table.sort(T.list, function(p, q) return dot(pos(p.node), ov) < dot(pos(q.node), ov) end)
    for i, t in ipairs(T.list) do t.i, t.k = i, #T.list end
  end

  -- point on side s (+1/-1 along the rank direction) of node n, o along the side from its centre
  local function faceAt(n, s, o)
    local hO, hR = horiz and n.h / 2 or n.w / 2, horiz and n.w / 2 or n.h / 2
    o = math.max(-0.8 * hO, math.min(0.8 * hO, o))
    local depth = hR
    if n.boundary == "ellipse" then depth = hR * math.sqrt(1 - (o / hO) ^ 2)
    elseif n.boundary == "diamond" then depth = hR * (1 - math.abs(o) / hO) end
    return add(add(V(n.x, n.y), mul(ov, o)), mul(rv, s * depth))
  end

  local function routeSelf(e)
    local n = e.u
    local hwo = horiz and n.h / 2 or n.w / 2
    local hr = horiz and n.w / 2 or n.h / 2
    local c = V(n.x, n.y)
    local A = add(add(c, mul(ov, hwo)), mul(rv, -hr * 0.45))
    local Bp = add(add(c, mul(ov, hwo)), mul(rv, hr * 0.45))
    local c1 = add(add(A, mul(ov, 30)), mul(rv, -12))
    local c2 = add(add(Bp, mul(ov, 30)), mul(rv, 12))
    local dirE = unit(sub(Bp, c2))
    local headItems, hs = geo.arrow(e.head, Bp, dirE, e.width, e.color, "@label-bg")
    local B2 = sub(Bp, mul(dirE, hs))
    local p = geo.path():M(A.x, A.y):C(c1.x, c1.y, c2.x, c2.y, B2.x, B2.y)
    local lo = e.inl and ((horiz and e.lh or e.lw) / 2) or 0
    return p.cmds, headItems, {}, add(c, mul(ov, hwo + 26 + lo))
  end

  -- Both ends on one layer: neighbours are joined side to side; otherwise the
  -- edge arcs over the nodes between them, through the gap before the layer.
  local function routeFlat(e)
    local from, to = e.u, e.v
    local mode = e.route or opts.routing
    local off = e.offset or 0
    local s = sgn(dot(sub(V(to.x, to.y), V(from.x, from.y)), ov))
    local adjacent = math.abs(e.lu.order - e.lv.order) == 1 and not e.fromPort and not e.toPort
    local S, t0, E, t1, pts
    if adjacent then
      t0 = mul(ov, s)
      S = add(geo.boundary(from, t0), mul(rv, off))
      E = add(geo.boundary(to, mul(t0, -1)), mul(rv, off))
      t1 = t0
    else
      -- go round on the side of the layer that fewer edges cross
      local lo, hi = math.min(e.lu.order, e.lv.order), math.max(e.lu.order, e.lv.order)
      local nUp, nDown = 0, 0
      for _, x in ipairs(lay.layers[e.lu.rank + 1]) do
        if x.order >= lo and x.order <= hi then nUp, nDown = nUp + #x.up, nDown + #x.down end
      end
      local side = nDown <= nUp and 1 or -1
      local out = mul(rv, side)
      t0 = e.fromPort and geo.ports[e.fromPort] or out
      local d = e.toPort and geo.ports[e.toPort] or out
      S, E, t1 = geo.boundary(from, t0), geo.boundary(to, d), mul(d, -1)
      local lift = math.max(halfR(from), halfR(to)) + 18 + math.abs(off)
      local base = dot(V(from.x, from.y), rv)
      pts = { P(dot(S, ov), base + side * lift), P(dot(E, ov), base + side * lift) }
      e.arc = pts
    end
    local headItems, hs = geo.arrow(e.head, E, t1, e.width, e.color, "@label-bg")
    local tailItems, ts = geo.arrow(e.tail, S, mul(t0, -1), e.width, e.color, "@label-bg")
    local S2, E2 = add(S, mul(t0, ts)), sub(E, mul(t1, hs))
    local p = geo.path():M(S2.x, S2.y)
    if adjacent then
      p:L(E2.x, E2.y)
    elseif mode == "ortho" or mode == "straight" then
      local R = orthogonalize({ S2, pts[1], pts[2], E2 }, t0)
      if mode == "ortho" then p = geo.roundedPolyline(R, 7)
      else for i = 2, #R do p:L(R[i].x, R[i].y) end end
    else
      p:C(pts[1].x, pts[1].y, pts[2].x, pts[2].y, E2.x, E2.y)
    end
    local mid = geo.pointAt(geo.flatten(p.cmds), 0.5)
    return p.cmds, headItems, tailItems, mid
  end

  local function route(e)
    if e.self then return routeSelf(e) end
    if e.flat then return routeFlat(e) end
    local mode = e.route or opts.routing
    local pts = chainPts(e)
    local from, to = e.u, e.v
    local n = #pts
    local off = e.offset or 0
    local tS = mul(rv, sgn(dot(sub(V(pts[2].x, pts[2].y), V(pts[1].x, pts[1].y)), rv)))
    local tE = mul(rv, sgn(dot(sub(V(pts[n].x, pts[n].y), V(pts[n - 1].x, pts[n - 1].y)), rv)))

    local S, t0, E, t1
    if e.fromPort then
      t0 = geo.ports[e.fromPort]; S = geo.boundary(from, t0)
    elseif mode == "straight" then
      t0 = unit(sub(V(pts[2].x, pts[2].y), V(from.x, from.y))); S = add(geo.boundary(from, t0), mul(ov, off))
    elseif e.startOff then
      t0 = tS; S = faceAt(from, dot(tS, rv), e.startOff)
    else
      t0 = tS; S = add(geo.boundary(from, tS), mul(ov, off))
    end
    if e.toPort then
      local d = geo.ports[e.toPort]; E = geo.boundary(to, d); t1 = mul(d, -1)
    elseif mode == "straight" then
      local d = unit(sub(V(pts[n - 1].x, pts[n - 1].y), V(to.x, to.y)))
      E = add(geo.boundary(to, d), mul(ov, off)); t1 = mul(d, -1)
    elseif e.endOff then
      E = faceAt(to, -dot(tE, rv), e.endOff); t1 = tE
    else
      E = add(geo.boundary(to, mul(tE, -1)), mul(ov, off)); t1 = tE
    end

    local headItems, hs = geo.arrow(e.head, E, t1, e.width, e.color, "@label-bg")
    local tailItems, ts = geo.arrow(e.tail, S, mul(t0, -1), e.width, e.color, "@label-bg")
    local S2, E2 = add(S, mul(t0, ts)), sub(E, mul(t1, hs))
    local inner = {}
    for i = 2, n - 1 do inner[#inner + 1] = add(V(pts[i].x, pts[i].y), mul(ov, off)) end

    local cmds
    if mode == "straight" then
      local p = geo.path():M(S2.x, S2.y)
      for _, q in ipairs(inner) do p:L(q.x, q.y) end
      p:L(E2.x, E2.y)
      cmds = p.cmds
    elseif mode == "ortho" then
      local R = { S2 }
      local startAnchor = S2
      if e.fromPort then startAnchor = add(S, mul(t0, 14)); R[#R + 1] = startAnchor end
      local endAnchor = E2
      if e.toPort then endAnchor = sub(E, mul(t1, 14)) end
      for i = 1, n - 1 do
        local a, b = pts[i], pts[i + 1]
        -- a line across the gap between the two layers: the same for every edge
        -- there, except that the last leg takes its target's own track
        local mid, glen = gapOf(a, b)
        local m = mid + off * 0.4
        local t = (i == n - 1) and e.track
        if t and t.k > 1 then
          m = mid + (t.i - (t.k + 1) / 2) * math.min(10, glen * 0.5 / (t.k - 1)) + off * 0.4
        end
        local oa = (i == 1) and dot(startAnchor, ov) or (dot(V(a.x, a.y), ov) + off)
        local ob = (i == n - 1) and dot(endAnchor, ov) or (dot(V(b.x, b.y), ov) + off)
        R[#R + 1] = P(oa, m)
        R[#R + 1] = P(ob, m)
      end
      if e.toPort then R[#R + 1] = endAnchor end
      R[#R + 1] = E2
      R = orthogonalize(R, t0)
      cmds = geo.roundedPolyline(R, 7).cmds
    else -- spline
      local Q = { S2 }
      for _, q in ipairs(inner) do Q[#Q + 1] = q end
      Q[#Q + 1] = E2
      local T = { t0 }
      for i = 2, #Q - 1 do T[i] = mul(rv, sgn(dot(sub(Q[i + 1], Q[i - 1]), rv))) end
      T[#Q] = t1
      local p = geo.path():M(Q[1].x, Q[1].y)
      for i = 1, #Q - 1 do
        local a, b = Q[i], Q[i + 1]
        local seg = sub(b, a)
        local function handle(t, isPort)
          local h = 0.5 * math.abs(dot(seg, t))
          if isPort then h = math.max(h, 0.4 * len(seg), 16) end
          return math.max(h, 3)
        end
        local c1 = add(a, mul(T[i], handle(T[i], i == 1 and e.fromPort)))
        local c2 = sub(b, mul(T[i + 1], handle(T[i + 1], i + 1 == #Q and e.toPort)))
        p:C(c1.x, c1.y, c2.x, c2.y, b.x, b.y)
      end
      cmds = p.cmds
    end
    local mid = geo.pointAt(geo.flatten(cmds), 0.5)
    return cmds, headItems, tailItems, mid
  end

  -- ── scene assembly ─────────────────────────────────────────────────────
  local scene = { elements = {}, fontsize = fs, palette = pal, direction = dir }
  local groupEls, edgeEls, nodeEls, labelEls = {}, {}, {}, {}

  local routed = {}
  for _, e in ipairs(edges) do
    if not e.invisible then
      local cmds, headItems, tailItems, mid = route(e)
      local items = { { type = "path", cmds = cmds, stroke = e.color, width = e.width, dash = e.dash, animate = e.animate } }
      for _, it in ipairs(headItems) do items[#items + 1] = it end
      for _, it in ipairs(tailItems) do items[#items + 1] = it end
      edgeEls[#edgeEls + 1] = { kind = "edge", from = e.u.id, to = e.v.id, items = items, tooltip = e.tooltip }
      if e.inl then routed[#routed + 1] = { e = e, cmds = cmds, mid = mid } end
    end
  end

  -- obstacles for label placement: {x0, y0, x1, y1}
  local obstacles = {}
  for _, n in ipairs(nodes) do
    obstacles[#obstacles + 1] = { n.x - n.w / 2 - 2, n.y - n.h / 2 - 2, n.x + n.w / 2 + 2, n.y + n.h / 2 + 2 }
  end

  for _, n in ipairs(nodes) do
    local items = {}
    for _, part in ipairs(n.shapeDef.draw(n.x, n.y, n.w, n.h)) do
      local fill
      if part.fill == "stroke" then fill = n.stroke
      elseif part.fill then fill = n.fill end
      items[#items + 1] = { type = "path", cmds = part[1], fill = fill, stroke = n.stroke, width = n.strokeWidth, dash = n.dash }
    end
    local cx, cy = n.x, n.y + (n.shapeDef.dy or 0)
    local tx, ty = cx, cy
    local m = n.media
    if m then
      local mx, my = cx, cy
      if n.inl and n.mpos == "left" then
        mx, tx = cx - n.cw / 2 + m.w / 2, cx + n.cw / 2 - n.tw / 2
      elseif n.inl then
        my, ty = cy - n.ch / 2 + m.h / 2, cy + n.ch / 2 - n.th / 2
      end
      if m.kind == "icon" then
        local cmds, sw = F.icons.place(m.icon, mx - m.w / 2, my - m.h / 2, m.w)
        if m.icon.mode == "stroke" then
          items[#items + 1] = { type = "path", cmds = cmds, stroke = m.color, width = sw, cap = "round", icon = true }
        else
          items[#items + 1] = { type = "path", cmds = cmds, fill = m.color, icon = true }
        end
      else
        items[#items + 1] = { type = "image", x = mx, y = my, w = m.w, h = m.h, img = m.img }
      end
    end
    if n.inl then
      items[#items + 1] = { type = "text", x = tx, y = ty, w = n.tw, h = n.th, align = n.align,
        inl = n.inl, color = n.textColor, size = fs }
    end
    nodeEls[#nodeEls + 1] = { kind = "node", id = n.id, items = items, link = n.link, tooltip = n.tooltip, label = n.label }
  end

  -- groups: boxes computed bottom-up around members and child groups
  local groupLabelEls = {}
  local gbox = {}
  local order = {}
  for _, gid in ipairs(G.groupOrder) do order[#order + 1] = G.groups[gid] end
  table.sort(order, function(a, b) return a.depth > b.depth end)
  for _, g in ipairs(order) do
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, id in ipairs(g.members) do
      local n = byId[id]
      x0, y0 = math.min(x0, n.x - n.w / 2), math.min(y0, n.y - n.h / 2)
      x1, y1 = math.max(x1, n.x + n.w / 2 + (n.loopPad or 0) * (horiz and 0 or 1)), math.max(y1, n.y + n.h / 2 + (n.loopPad or 0) * (horiz and 1 or 0))
    end
    -- an arc between two of the group's nodes stays inside its box
    for _, e in ipairs(edges) do
      if e.arc and not e.invisible then
        local cu, cv = false, false
        for _, gid in ipairs(e.u.chain) do if gid == g.id then cu = true end end
        for _, gid in ipairs(e.v.chain) do if gid == g.id then cv = true end end
        if cu and cv then
          for _, q in ipairs(e.arc) do
            x0, y0, x1, y1 = math.min(x0, q.x), math.min(y0, q.y), math.max(x1, q.x), math.max(y1, q.y)
          end
        end
      end
    end
    for _, cid in ipairs(g.children) do
      local b = gbox[cid]
      if b then
        x0, y0, x1, y1 = math.min(x0, b[1]), math.min(y0, b[2]), math.max(x1, b[3]), math.max(y1, b[4])
      end
    end
    if x0 < math.huge then
      local pad = opts.groupPad * 0.8
      local a = resolve(G, {}, { attrs = g.attrs })
      local inl = (g.label and g.label ~= "") and text.parse(g.label) or nil
      local lw, lh = text.measure(inl, fs * 0.9)
      local top = inl and (lh + 6) or 0
      x0, y0, x1, y1 = x0 - pad, y0 - pad - top, x1 + pad, y1 + pad
      x1 = math.max(x1, x0 + lw + 16)
      gbox[g.id] = { x0, y0, x1, y1 }
      local fill = theme.color(a.fill or a.background) or "@group-fill"
      groupEls[#groupEls + 1] = { kind = "group", id = g.id, depth = g.depth, items = { {
        type = "path", cmds = geo.roundRect(geo.path(), x0, y0, x1, y1, 8).cmds,
        fill = fill, stroke = theme.color(a.stroke or a["border-color"]) or "@group-stroke",
        width = num(a["stroke-width"], 1), dash = dashOf(a),
      } } }
      -- the group's top border is an obstacle for edge labels
      obstacles[#obstacles + 1] = { x0, y0 - 3, x1, y0 + 3 }
      if inl then
        local lx0, ly0 = x0 + 5, y0 + 2
        local bgp = geo.roundRect(geo.path(), lx0, ly0, lx0 + lw + 6, ly0 + lh + 4, 3)
        groupLabelEls[#groupLabelEls + 1] = { kind = "glabel", id = g.id, depth = g.depth, items = {
          { type = "path", cmds = bgp.cmds, fill = fill == "none" and "@label-bg" or fill },
          { type = "text", align = "left", x = lx0 + 3 + lw / 2, y = ly0 + 2 + lh / 2, w = lw, h = lh, inl = inl,
            color = theme.color(a.text or a.color) or "@group-text", size = fs * 0.9 },
        } }
        obstacles[#obstacles + 1] = { lx0, ly0, lx0 + lw + 6, ly0 + lh + 4 }
      end
    end
  end
  table.sort(groupEls, function(a, b) return a.depth < b.depth end)
  table.sort(groupLabelEls, function(a, b) return a.depth < b.depth end)

  -- edge labels: slide along the edge until the label is clear of nodes/groups/labels
  local function hits(r)
    for _, o in ipairs(obstacles) do
      if r[1] < o[3] and r[3] > o[1] and r[2] < o[4] and r[4] > o[2] then return true end
    end
    return false
  end
  local FRACS = { 0.5, 0.42, 0.58, 0.34, 0.66, 0.26, 0.74, 0.18, 0.82 }
  for _, r in ipairs(routed) do
    local e = r.e
    local bw, bh = e.lw + 8, e.lh + 2
    local pos = r.mid
    if not e.self then
      local flat = geo.flatten(r.cmds)
      for _, f in ipairs(FRACS) do
        local p = geo.pointAt(flat, f)
        if not hits({ p.x - bw / 2, p.y - bh / 2, p.x + bw / 2, p.y + bh / 2 }) then
          pos = p
          break
        end
      end
    end
    obstacles[#obstacles + 1] = { pos.x - bw / 2, pos.y - bh / 2, pos.x + bw / 2, pos.y + bh / 2 }
    local bg = geo.roundRect(geo.path(), pos.x - bw / 2, pos.y - bh / 2, pos.x + bw / 2, pos.y + bh / 2, 3)
    labelEls[#labelEls + 1] = { kind = "label", from = e.u.id, to = e.v.id, items = {
      { type = "path", cmds = bg.cmds, fill = "@label-bg" },
      { type = "text", x = pos.x, y = pos.y, w = e.lw, h = e.lh, inl = e.inl, color = e.labelColor, size = fs * 0.9 },
    } }
  end

  for _, list in ipairs({ groupEls, edgeEls, groupLabelEls, nodeEls, labelEls }) do
    for _, el in ipairs(list) do table.insert(scene.elements, el) end
  end

  -- ── bounding box & normalisation ───────────────────────────────────────
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  local function ext(x, y)
    x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y)
  end
  for _, el in ipairs(scene.elements) do
    for _, it in ipairs(el.items) do
      if it.type == "path" then
        for _, c in ipairs(it.cmds) do
          for k = 2, #c, 2 do ext(c[k], c[k + 1]) end
        end
      else
        ext(it.x - it.w / 2, it.y - it.h / 2)
        ext(it.x + it.w / 2, it.y + it.h / 2)
      end
    end
  end
  if x0 == math.huge then x0, y0, x1, y1 = 0, 0, 10, 10 end
  local m = opts.padding
  local dx, dy = m - x0, m - y0
  for _, el in ipairs(scene.elements) do
    for _, it in ipairs(el.items) do
      if it.type == "path" then
        for _, c in ipairs(it.cmds) do
          for k = 2, #c, 2 do c[k], c[k + 1] = c[k] + dx, c[k + 1] + dy end
        end
      else
        it.x, it.y = it.x + dx, it.y + dy
      end
    end
  end
  scene.width, scene.height = x1 - x0 + 2 * m, y1 - y0 + 2 * m

  -- ── accessible description ─────────────────────────────────────────────
  local dirWord = ({ TB = "top to bottom", BT = "bottom to top", LR = "left to right", RL = "right to left" })[dir]
  local parts = {}
  for _, e in ipairs(edges) do
    if not e.invisible then
      parts[#parts + 1] = e.u.label .. " → " .. e.v.label .. (e.label and (" (" .. e.label .. ")") or "")
    end
  end
  scene.description = string.format("Diagram, %s, with %d nodes and %d connections%s", dirWord, #nodes, #parts,
    #parts > 0 and (": " .. table.concat(parts, "; ") .. ".") or ".")
  scene.stats = { crossings = lay.crossings }
  return scene
end

return B
