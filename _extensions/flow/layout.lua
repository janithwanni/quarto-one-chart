-- layout.lua — a compact Sugiyama-style layered layout (the idea behind Graphviz `dot`):
--   1. break cycles (DFS back edges are reversed)
--   2. rank nodes (longest path, sources pulled toward their successors)
--   3. insert dummy nodes on long edges
--   4. order each layer (barycenter sweeps + transposition), keeping groups contiguous
--   5. assign coordinates along the layer (weighted isotonic regression → straight edges)
-- Works in an abstract (order, rank) space, then maps to the requested direction.

local F = ...
local L = {}

local function commonLen(a, b)
  local i = 0
  while a[i + 1] ~= nil and a[i + 1] == b[i + 1] do i = i + 1 end
  return i
end
L.commonLen = commonLen

function L.run(nodes, edges, opt)
  local dir = opt.direction
  local horiz = dir == "LR" or dir == "RL"

  for i, n in ipairs(nodes) do
    n.idx = i
    n.so = horiz and n.h or n.w
    n.sr = horiz and n.w or n.h
    n.out, n.inn, n.up, n.down = {}, {}, {}, {}
  end

  -- 0. rank constraints → units ---------------------------------------------
  -- Ranking works on units: a node, or every node pinned to one layer by a
  -- `same` constraint. min/source nodes share one unit kept on the first layer,
  -- max/sink nodes one kept on the last.
  local parent = {}
  for _, n in ipairs(nodes) do parent[n] = n end
  local function find(n)
    while parent[n] ~= n do parent[n] = parent[parent[n]]; n = parent[n] end
    return n
  end
  local function union(a, b) a, b = find(a), find(b); if a ~= b then parent[b] = a end end
  local top, bottom, topStrict, bottomStrict
  for _, rc in ipairs(opt.ranks or {}) do
    local k, list = rc.kind, rc.nodes
    if k == "min" or k == "source" then
      for _, n in ipairs(list) do top = top or n; union(top, n) end
      topStrict = topStrict or k == "source"
    elseif k == "max" or k == "sink" then
      for _, n in ipairs(list) do bottom = bottom or n; union(bottom, n) end
      bottomStrict = bottomStrict or k == "sink"
    else
      for i = 2, #list do union(list[1], list[i]) end
    end
  end
  if top and bottom and find(top) == find(bottom) then
    F.warn("a node is pinned to both the first and the last layer; ignoring its last-layer rank")
    bottom = nil
  end
  local rankUnits, unitOf = {}, {}
  for _, n in ipairs(nodes) do
    local r = find(n)
    if not unitOf[r] then
      unitOf[r] = { members = {}, out = {}, inn = {} }
      rankUnits[#rankUnits + 1] = unitOf[r]
    end
    unitOf[n] = unitOf[r]
    table.insert(unitOf[r].members, n)
  end
  local topU, botU = top and unitOf[top], bottom and unitOf[bottom]

  -- 1. cycle breaking ------------------------------------------------------
  -- Edges inside a unit are flat (same layer). Edges into the top unit or out
  -- of the bottom unit are turned around; no cycle can pass through those two,
  -- so the DFS skips them.
  local adj, indeg0 = {}, {}
  for _, U in ipairs(rankUnits) do adj[U] = {}; indeg0[U] = 0 end
  for _, e in ipairs(edges) do
    if not e.self then
      local A, Bu = unitOf[e.u], unitOf[e.v]
      if A == Bu then
        e.flat = true
      elseif Bu == topU or A == botU then
        e.reversed = true
        e.pinned = true
      else
        table.insert(adj[A], e)
        indeg0[Bu] = indeg0[Bu] + 1
      end
    end
  end
  local state = {}
  local function dfs(U)
    state[U] = 1
    for _, e in ipairs(adj[U]) do
      local W = unitOf[e.v]
      if state[W] == 1 then
        e.reversed = true
      elseif not state[W] then
        dfs(W)
      end
    end
    state[U] = 2
  end
  for _, U in ipairs(rankUnits) do if indeg0[U] == 0 and not state[U] then dfs(U) end end
  for _, U in ipairs(rankUnits) do if not state[U] then dfs(U) end end

  for _, e in ipairs(edges) do
    if not e.self then
      e.lu = e.reversed and e.v or e.u
      e.lv = e.reversed and e.u or e.v
      if not e.flat then
        table.insert(e.lu.out, e)
        table.insert(e.lv.inn, e)
        local c = { from = unitOf[e.lu], to = unitOf[e.lv], minlen = e.minlen }
        table.insert(c.from.out, c)
        table.insert(c.to.inn, c)
      end
    end
  end
  -- keep everything at or below the top unit and at or above the bottom unit
  local realIn, realOut = {}, {}
  for _, U in ipairs(rankUnits) do realIn[U], realOut[U] = #U.inn, #U.out end
  for _, U in ipairs(rankUnits) do
    if topU and U ~= topU and realIn[U] == 0 then
      local c = { from = topU, to = U, minlen = topStrict and 1 or 0 }
      table.insert(topU.out, c); table.insert(U.inn, c)
    end
    if botU and U ~= botU and realOut[U] == 0 then
      local c = { from = U, to = botU, minlen = bottomStrict and 1 or 0 }
      table.insert(U.out, c); table.insert(botU.inn, c)
    end
  end

  -- 2. ranking -------------------------------------------------------------
  local indeg, queue, topo = {}, {}, {}
  for _, U in ipairs(rankUnits) do
    indeg[U] = #U.inn
    if indeg[U] == 0 then queue[#queue + 1] = U end
  end
  local qi = 1
  while qi <= #queue do
    local U = queue[qi]; qi = qi + 1
    topo[#topo + 1] = U
    for _, c in ipairs(U.out) do
      indeg[c.to] = indeg[c.to] - 1
      if indeg[c.to] == 0 then queue[#queue + 1] = c.to end
    end
  end
  for _, U in ipairs(topo) do
    local r = 0
    for _, c in ipairs(U.inn) do r = math.max(r, c.from.rank + c.minlen) end
    U.rank = r
  end
  -- sources (no real in-edges) are pulled toward their successors
  for i = #topo, 1, -1 do
    local U = topo[i]
    if realIn[U] == 0 and #U.out > 0 and U ~= topU then
      local m = math.huge
      for _, c in ipairs(U.out) do m = math.min(m, c.to.rank - c.minlen) end
      U.rank = math.max(U.rank, m)
    end
  end
  for _, U in ipairs(rankUnits) do
    for _, n in ipairs(U.members) do n.rank = U.rank end
  end

  -- 3. dummy nodes -----------------------------------------------------------
  local function link(a, b)
    table.insert(a.down, b)
    table.insert(b.up, a)
  end
  local dummies = {}
  local flats, flatPad = {}, {}
  for _, e in ipairs(edges) do
    if e.flat then
      e.chain = { e.lu, e.lv }
      flats[#flats + 1] = e
      local a, b = e.lu, e.lv
      flatPad[a] = flatPad[a] or {}
      flatPad[b] = flatPad[b] or {}
      local p = math.max(flatPad[a][b] or 0, e.flatPad or 0)
      flatPad[a][b], flatPad[b][a] = p, p
      a.flatNb = a.flatNb or {}
      b.flatNb = b.flatNb or {}
      table.insert(a.flatNb, { node = b, tail = true })
      table.insert(b.flatNb, { node = a, tail = false })
    elseif not e.self then
      e.chain = { e.lu }
      local prev = e.lu
      local gc = {}
      local c = commonLen(e.u.chain, e.v.chain)
      for k = 1, c do gc[k] = e.u.chain[k] end
      for r = e.lu.rank + 1, e.lv.rank - 1 do
        local d = { dummy = true, rank = r, so = opt.dummyWidth, sr = 0, up = {}, down = {}, chain = gc, edge = e }
        dummies[#dummies + 1] = d
        link(prev, d)
        table.insert(e.chain, d)
        prev = d
      end
      link(prev, e.lv)
      table.insert(e.chain, e.lv)
    end
  end

  -- initial order: DFS from roots in declaration order
  local layers, seen = {}, {}
  local function put(x)
    layers[x.rank + 1] = layers[x.rank + 1] or {}
    table.insert(layers[x.rank + 1], x)
  end
  local function visit(x)
    if seen[x] then return end
    seen[x] = true
    put(x)
    for _, y in ipairs(x.down) do visit(y) end
  end
  for _, n in ipairs(nodes) do if #n.up == 0 then visit(n) end end
  for _, n in ipairs(nodes) do visit(n) end
  local nl = 0
  for r in pairs(layers) do nl = math.max(nl, r) end
  for r = 1, nl do layers[r] = layers[r] or {} end
  local function renumber(layer) for i, x in ipairs(layer) do x.order = i end end
  for _, layer in ipairs(layers) do renumber(layer) end

  -- 4. ordering ----------------------------------------------------------------
  local function arrange(list, depth)
    local units, byGroup = {}, {}
    for _, x in ipairs(list) do
      local g = x.chain[depth]
      if g then
        local u = byGroup[g]
        if not u then
          u = { items = {}, sum = 0, n = 0 }
          byGroup[g] = u
          units[#units + 1] = u
        end
        table.insert(u.items, x)
        u.sum, u.n = u.sum + x.bary, u.n + 1
      else
        units[#units + 1] = { single = x, sum = x.bary, n = 1 }
      end
    end
    for i, u in ipairs(units) do u.key, u.i = u.sum / u.n, i end
    table.sort(units, function(a, b)
      if math.abs(a.key - b.key) > 1e-9 then return a.key < b.key end
      return a.i < b.i
    end)
    local out = {}
    for _, u in ipairs(units) do
      if u.single then
        out[#out + 1] = u.single
      else
        for _, x in ipairs(arrange(u.items, depth + 1)) do out[#out + 1] = x end
      end
    end
    return out
  end

  local function sweep(l, useUp)
    local layer = layers[l]
    for _, x in ipairs(layer) do
      local nb = useUp and x.up or x.down
      if #nb > 0 then
        local s = 0
        for _, y in ipairs(nb) do s = s + y.order end
        x.bary = s / #nb
      else
        x.bary = x.order
      end
    end
    layers[l] = arrange(layer, 1)
    renumber(layers[l])
  end

  local function crossings()
    local total = 0
    for l = 1, #layers - 1 do
      local segs = {}
      for _, x in ipairs(layers[l]) do
        for _, y in ipairs(x.down) do segs[#segs + 1] = { x.order, y.order } end
      end
      for i = 1, #segs do
        for j = i + 1, #segs do
          if (segs[i][1] - segs[j][1]) * (segs[i][2] - segs[j][2]) < 0 then total = total + 1 end
        end
      end
    end
    -- a flat edge should join neighbours, left to right
    for _, e in ipairs(flats) do
      local d = e.lv.order - e.lu.order
      total = total + math.abs(d) - 1 + (d < 0 and 1 or 0)
    end
    return total
  end

  local function snapshot()
    local s = {}
    for l, layer in ipairs(layers) do
      s[l] = {}
      for i, x in ipairs(layer) do s[l][i] = x end
    end
    return s
  end
  local function restore(s)
    for l = 1, #s do
      layers[l] = {}
      for i, x in ipairs(s[l]) do layers[l][i] = x end
      renumber(layers[l])
    end
  end

  local function sameChain(a, b)
    if #a.chain ~= #b.chain then return false end
    return commonLen(a.chain, b.chain) == #a.chain
  end
  local function pairCross(x, y)
    local c = 0
    for _, side in ipairs({ "up", "down" }) do
      for _, a in ipairs(x[side]) do
        for _, b in ipairs(y[side]) do
          if a.order > b.order then c = c + 1 end
        end
      end
    end
    -- flat edges, with x just left of y
    local lo, hi = math.min(x.order, y.order), math.max(x.order, y.order)
    for _, f in ipairs(x.flatNb or {}) do
      if f.node == y then
        if not f.tail then c = c + 1 end
      elseif f.node.order > hi then
        c = c + 1
      end
    end
    for _, f in ipairs(y.flatNb or {}) do
      if f.node ~= x and f.node.order < lo then c = c + 1 end
    end
    return c
  end
  local function transpose()
    for _ = 1, 8 do
      local improved = false
      for _, layer in ipairs(layers) do
        for i = 1, #layer - 1 do
          local x, y = layer[i], layer[i + 1]
          if sameChain(x, y) and pairCross(x, y) > pairCross(y, x) then
            layer[i], layer[i + 1] = y, x
            x.order, y.order = i + 1, i
            improved = true
          end
        end
      end
      if not improved then break end
    end
  end

  local best, bestC = snapshot(), crossings()
  for it = 1, opt.iterations do
    if it % 2 == 1 then
      for l = 2, #layers do sweep(l, true) end
    else
      for l = #layers - 1, 1, -1 do sweep(l, false) end
    end
    transpose()
    local c = crossings()
    if c < bestC then best, bestC = snapshot(), c end
    if bestC == 0 then break end
  end
  restore(best)

  -- 5. coordinates -------------------------------------------------------------
  local function gap(a, b)
    local s
    if a.dummy and b.dummy then s = opt.dummySep
    elseif a.dummy or b.dummy then s = opt.nodesep * 0.6
    else s = opt.nodesep end
    local c = commonLen(a.chain, b.chain)
    s = s + opt.groupPad * ((#a.chain - c) + (#b.chain - c)) + opt.groupLead * (#b.chain - c)
    local fp = flatPad[a] and flatPad[a][b]
    if fp then s = math.max(s, fp) end
    return a.so / 2 + b.so / 2 + s + (a.loopPad or 0)
  end

  for _, layer in ipairs(layers) do
    local p = 0
    for i, x in ipairs(layer) do
      if i > 1 then p = p + gap(layer[i - 1], x) end
      x.pos = p
    end
    for _, x in ipairs(layer) do x.pos = x.pos - p / 2 end
  end

  local function place(layer, useUp, useDown)
    local n = #layer
    if n == 0 then return end
    local d, w = {}, {}
    for i, x in ipairs(layer) do
      local s, ws = 0, 0
      local function acc(list)
        for _, y in ipairs(list) do
          local wt = (x.dummy and y.dummy) and 8 or ((x.dummy or y.dummy) and 2 or 1)
          s, ws = s + y.pos * wt, ws + wt
        end
      end
      if useUp then acc(x.up) end
      if useDown then acc(x.down) end
      d[i] = ws > 0 and s / ws or x.pos
      w[i] = ws > 0 and (x.dummy and 4 or 1) or 0.05
    end
    local c = { 0 }
    for i = 2, n do c[i] = c[i - 1] + gap(layer[i - 1], layer[i]) end
    local blocks = {}
    for i = 1, n do
      blocks[#blocks + 1] = { s = (d[i] - c[i]) * w[i], w = w[i], n = 1 }
      while #blocks > 1 and blocks[#blocks - 1].s / blocks[#blocks - 1].w > blocks[#blocks].s / blocks[#blocks].w do
        local b = table.remove(blocks)
        local a = blocks[#blocks]
        a.s, a.w, a.n = a.s + b.s, a.w + b.w, a.n + b.n
      end
    end
    local i = 1
    for _, b in ipairs(blocks) do
      local m = b.s / b.w
      for _ = 1, b.n do
        layer[i].pos = m + c[i]
        i = i + 1
      end
    end
  end

  for _ = 1, 10 do
    for l = 2, #layers do place(layers[l], true, false) end
    for l = #layers - 1, 1, -1 do place(layers[l], false, true) end
  end
  for _ = 1, 3 do
    for l = 1, #layers do place(layers[l], true, true) end
  end

  -- 6. sibling boxes must not overlap across layers: push the right one away.
  -- A box is a group, or a node that is not in it but sits beside it (same
  -- parent group): a group's box spans all its layers, so a node on one layer
  -- can be clear of the members there and still be inside the border.
  for _ = 1, 8 do
    local info, list = {}, {}
    for l, layer in ipairs(layers) do
      for _, x in ipairs(layer) do
        for d, g in ipairs(x.chain) do
          local I = info[g]
          if not I then
            I = { depth = d, parent = x.chain[d - 1] or "", lo = math.huge, hi = -math.huge, rmin = l, rmax = l,
              members = {}, ord = {} }
            info[g] = I
            list[#list + 1] = I
          end
          local levels = #x.chain - d + 1
          local pad = opt.groupPad * 0.8 * levels
          I.lo = math.min(I.lo, x.pos - x.so / 2 - pad - opt.groupLead * levels)
          I.hi = math.max(I.hi, x.pos + x.so / 2 + pad + (x.loopPad or 0))
          I.rmin, I.rmax = math.min(I.rmin, l), math.max(I.rmax, l)
          I.ord[l] = math.min(I.ord[l] or math.huge, x.order)
          table.insert(I.members, x)
        end
        if not x.dummy then
          local d = #x.chain + 1
          list[#list + 1] = { node = true, depth = d, parent = x.chain[d - 1] or "",
            lo = x.pos - x.so / 2, hi = x.pos + x.so / 2 + (x.loopPad or 0), rmin = l, rmax = l,
            members = { x }, ord = { [l] = x.order } }
        end
      end
    end
    local moved = false
    for i = 1, #list do
      for j = i + 1, #list do
        local A, Bg = list[i], list[j]
        if not (A.node and Bg.node) and A.depth == Bg.depth and A.parent == Bg.parent
            and A.rmin <= Bg.rmax and Bg.rmin <= A.rmax then
          -- which is on the left: their order on a layer they share, else their centres
          local Lg, Rg
          for l = math.max(A.rmin, Bg.rmin), math.min(A.rmax, Bg.rmax) do
            if A.ord[l] and Bg.ord[l] then
              if A.ord[l] < Bg.ord[l] then Lg, Rg = A, Bg else Lg, Rg = Bg, A end
              break
            end
          end
          if not Lg then
            Lg, Rg = A, Bg
            if A.lo + A.hi > Bg.lo + Bg.hi then Lg, Rg = Bg, A end
          end
          local overlap = Lg.hi + opt.nodesep * 0.5 - Rg.lo
          if overlap > 0.5 then
            local from = {}
            for _, x in ipairs(Rg.members) do
              from[x.rank + 1] = math.min(from[x.rank + 1] or math.huge, x.order)
            end
            for l, minOrd in pairs(from) do
              for _, x in ipairs(layers[l]) do
                if x.order >= minOrd then x.pos = x.pos + overlap end
              end
            end
            moved = true
          end
        end
      end
    end
    if not moved then break end
  end

  -- rank coordinates. A labelled edge widens only the gap its label sits in:
  -- need[l] is the room wanted between layer l - 1 and layer l.
  local need = {}
  local function want(l, v) if v > (need[l] or 0) then need[l] = v end end
  for _, e in ipairs(edges) do
    if e.rankNeed and not e.flat and not e.self then
      local lo, hi = math.min(e.u.rank, e.v.rank), math.max(e.u.rank, e.v.rank)
      local span = hi - lo
      if span % 2 == 1 then
        want(lo + (span - 1) / 2 + 2, e.rankNeed)
      elseif span > 0 then
        -- the midpoint is on a layer: share the room between the gaps either side
        local mid = lo + span / 2 + 1
        want(mid, e.rankNeed / 2 + 10)
        want(mid + 1, e.rankNeed / 2 + 10)
      end
    end
  end
  local r, prevMax = 0, 0
  for l, layer in ipairs(layers) do
    local m = 0
    for _, x in ipairs(layer) do m = math.max(m, x.sr) end
    local sep = math.max(opt.ranksep, need[l] or 0) + (opt.rankExtra or 0)
    if l == 1 then r = m / 2 else r = r + prevMax / 2 + sep + m / 2 end
    for _, x in ipairs(layer) do x.r = r end
    prevMax = m
  end

  -- map (order, rank) → (x, y)
  local function map(x)
    if dir == "TB" then x.x, x.y = x.pos, x.r
    elseif dir == "BT" then x.x, x.y = x.pos, -x.r
    elseif dir == "LR" then x.x, x.y = x.r, x.pos
    else x.x, x.y = -x.r, x.pos end
  end
  for _, layer in ipairs(layers) do for _, x in ipairs(layer) do map(x) end end

  local rv = ({ TB = { x = 0, y = 1 }, BT = { x = 0, y = -1 }, LR = { x = 1, y = 0 }, RL = { x = -1, y = 0 } })[dir]
  local ov = horiz and { x = 0, y = 1 } or { x = 1, y = 0 }
  return { rankVec = rv, orderVec = ov, horiz = horiz, layers = layers, crossings = bestC }
end

return L
