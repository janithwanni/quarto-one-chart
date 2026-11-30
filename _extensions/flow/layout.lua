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

  -- 1. cycle breaking ------------------------------------------------------
  local adj, indeg0 = {}, {}
  for _, n in ipairs(nodes) do adj[n] = {}; indeg0[n] = 0 end
  for _, e in ipairs(edges) do
    if not e.self then
      table.insert(adj[e.u], e)
      indeg0[e.v] = indeg0[e.v] + 1
    end
  end
  local state = {}
  local function dfs(n)
    state[n] = 1
    for _, e in ipairs(adj[n]) do
      if state[e.v] == 1 then
        e.reversed = true
      elseif not state[e.v] then
        dfs(e.v)
      end
    end
    state[n] = 2
  end
  for _, n in ipairs(nodes) do if indeg0[n] == 0 and not state[n] then dfs(n) end end
  for _, n in ipairs(nodes) do if not state[n] then dfs(n) end end

  for _, e in ipairs(edges) do
    if not e.self then
      e.lu = e.reversed and e.v or e.u
      e.lv = e.reversed and e.u or e.v
      table.insert(e.lu.out, e)
      table.insert(e.lv.inn, e)
    end
  end

  -- 2. ranking -------------------------------------------------------------
  local indeg, queue, topo = {}, {}, {}
  for _, n in ipairs(nodes) do
    indeg[n] = #n.inn
    if indeg[n] == 0 then queue[#queue + 1] = n end
  end
  local qi = 1
  while qi <= #queue do
    local n = queue[qi]; qi = qi + 1
    topo[#topo + 1] = n
    for _, e in ipairs(n.out) do
      indeg[e.lv] = indeg[e.lv] - 1
      if indeg[e.lv] == 0 then queue[#queue + 1] = e.lv end
    end
  end
  for _, n in ipairs(topo) do
    local r = 0
    for _, e in ipairs(n.inn) do r = math.max(r, e.lu.rank + e.minlen) end
    n.rank = r
  end
  for i = #topo, 1, -1 do
    local n = topo[i]
    if #n.inn == 0 and #n.out > 0 then
      local m = math.huge
      for _, e in ipairs(n.out) do m = math.min(m, e.lv.rank - e.minlen) end
      n.rank = math.max(n.rank, m)
    end
  end

  -- 3. dummy nodes -----------------------------------------------------------
  local function link(a, b)
    table.insert(a.down, b)
    table.insert(b.up, a)
  end
  local dummies = {}
  for _, e in ipairs(edges) do
    if not e.self then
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

  -- 6. sibling groups must not overlap across layers: push the right one away
  for _ = 1, 8 do
    local info, list = {}, {}
    for l, layer in ipairs(layers) do
      for _, x in ipairs(layer) do
        for d, g in ipairs(x.chain) do
          local I = info[g]
          if not I then
            I = { depth = d, parent = x.chain[d - 1] or "", lo = math.huge, hi = -math.huge, rmin = l, rmax = l, members = {} }
            info[g] = I
            list[#list + 1] = I
          end
          local pad = opt.groupPad * 0.8 * (#x.chain - d + 1)
          I.lo = math.min(I.lo, x.pos - x.so / 2 - pad)
          I.hi = math.max(I.hi, x.pos + x.so / 2 + pad + (x.loopPad or 0))
          I.rmin, I.rmax = math.min(I.rmin, l), math.max(I.rmax, l)
          table.insert(I.members, x)
        end
      end
    end
    local moved = false
    for i = 1, #list do
      for j = i + 1, #list do
        local A, Bg = list[i], list[j]
        if A.depth == Bg.depth and A.parent == Bg.parent and A.rmin <= Bg.rmax and Bg.rmin <= A.rmax then
          local Lg, Rg = A, Bg
          if A.lo + A.hi > Bg.lo + Bg.hi then Lg, Rg = Bg, A end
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

  -- rank coordinates
  local r, prevMax = 0, 0
  for l, layer in ipairs(layers) do
    local m = 0
    for _, x in ipairs(layer) do m = math.max(m, x.sr) end
    if l == 1 then r = m / 2 else r = r + prevMax / 2 + opt.ranksep + m / 2 end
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
