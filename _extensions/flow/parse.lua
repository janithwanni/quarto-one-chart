-- parse.lua — one grammar that accepts:
--   * flow's own DSL     a -> b -> c [label="x"]      style name [fill=..]
--   * Mermaid flowchart  flowchart LR; A[Box] -->|yes| B{Decide}; subgraph … end; classDef …
--   * Graphviz-ish dot   digraph { rankdir=LR; node [shape=box]; a -> b [label="x"]; }
-- Output: a plain graph model (nodes, edges, groups, styles, defaults, attrs).

local F = ...
local P = {}

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local function unquote(s)
  s = trim(s)
  local q = s:sub(1, 1)
  if (q == '"' or q == "'") and s:sub(-1) == q and #s >= 2 then return s:sub(2, -2) end
  return s
end
P.unquote = unquote

local DIRS = { TB = "TB", TD = "TB", BT = "BT", LR = "LR", RL = "RL",
  DOWN = "TB", UP = "BT", RIGHT = "LR", LEFT = "RL" }
P.DIRS = DIRS

local GRAPH_KEYS = {
  direction = "direction", rankdir = "direction", ranksep = "ranksep", ["rank-sep"] = "ranksep",
  nodesep = "nodesep", ["node-sep"] = "nodesep", routing = "routing", edges = "routing",
  splines = "routing", theme = "theme", ["font-size"] = "font-size", fontsize = "font-size",
  label = "label", padding = "padding", interactive = "interactive",
}
P.GRAPH_KEYS = GRAPH_KEYS

-- Mermaid node shapes: open, close, shape.  Longest openers first.
local SHAPES = {
  { "(((", ")))", "doublecircle" }, { "((", "))", "circle" }, { "([", "])", "stadium" },
  { "[[", "]]", "subroutine" }, { "[(", ")]", "cylinder" }, { "{{", "}}", "hexagon" },
  { "[/", "/]", "parallelogram" }, { "[/", "\\]", "trapezoid" },
  { "[\\", "\\]", "parallelogram-alt" }, { "[\\", "/]", "trapezoid-alt" },
  { "[", "]", "box" }, { "(", ")", "rounded" }, { "{", "}", "diamond" }, { ">", "]", "flag" },
}

local PORTS = { n = 1, s = 1, e = 1, w = 1, ne = 1, nw = 1, se = 1, sw = 1,
  top = 1, bottom = 1, left = 1, right = 1 }

-- `k=v, k2="v 2"; flag` or CSS-ish `fill:#f9f,stroke:#333`
function P.attrs(s)
  local out, i = {}, 1
  s = s or ""
  while i <= #s do
    local ws = s:match("^[%s,;]+", i)
    if ws then i = i + #ws end
    if i > #s then break end
    local key = s:match("^[%w_%-%.]+", i)
    if not key then break end
    i = i + #key
    local sep = s:match("^%s*[=:]%s*", i)
    if sep then
      i = i + #sep
      local q = s:sub(i, i)
      if q == '"' or q == "'" then
        local j, buf = i + 1, {}
        while j <= #s and s:sub(j, j) ~= q do
          if s:sub(j, j) == "\\" and s:sub(j + 1, j + 1) == q then
            buf[#buf + 1] = q; j = j + 2
          else
            buf[#buf + 1] = s:sub(j, j); j = j + 1
          end
        end
        out[key:lower()] = table.concat(buf)
        i = j + 1
      else
        local v = s:match("^[^,;]*", i)
        out[key:lower()] = trim(v)
        i = i + #v
      end
    else
      out[key:lower()] = "true"
    end
  end
  return out
end

local function merge(dst, src)
  for k, v in pairs(src or {}) do dst[k] = v end
  return dst
end
P.merge = merge

-- Split a line into statements on `;`, opening `{` and closing `}`,
-- while respecting quotes, |pipe labels| and shape brackets like a{Decide}.
local function splitStatements(line)
  local out, buf = {}, {}
  local depth, quote = 0, nil
  local function flush()
    local s = trim(table.concat(buf))
    if s ~= "" then out[#out + 1] = s end
    buf = {}
  end
  for i = 1, #line do
    local c = line:sub(i, i)
    if quote then
      buf[#buf + 1] = c
      if c == quote then quote = nil end
    elseif c == '"' or c == "|" then
      quote = c; buf[#buf + 1] = c
    elseif c == "[" or c == "(" then
      depth = depth + 1; buf[#buf + 1] = c
    elseif c == "]" or c == ")" then
      depth = math.max(0, depth - 1); buf[#buf + 1] = c
    elseif c == "{" then
      local prev = line:sub(i - 1, i - 1)
      if depth > 0 or prev:match("[%w_{]") then
        depth = depth + 1; buf[#buf + 1] = c
      else
        buf[#buf + 1] = c; flush()
      end
    elseif c == "}" then
      if depth > 0 then
        depth = depth - 1; buf[#buf + 1] = c
      else
        flush(); out[#out + 1] = "}"
      end
    elseif c == ";" and depth == 0 then
      flush()
    else
      buf[#buf + 1] = c
    end
  end
  flush()
  return out
end

local function parseRef(s, i)
  i = s:find("%S", i)
  if not i then return nil end
  local ref = { classes = {} }
  if s:sub(i, i) == '"' then
    local j = s:find('"', i + 1, true)
    if not j then return nil end
    ref.id = s:sub(i + 1, j - 1); ref.quoted = true
    i = j + 1
  else
    local id = s:match("^[%w_][%w_]*", i)
    if not id then return nil end
    ref.id = id
    i = i + #id
  end
  for _, sh in ipairs(SHAPES) do
    local o = sh[1]
    if s:sub(i, i + #o - 1) == o then
      local j, best = i + #o, nil
      if s:sub(j, j) == '"' then
        local k = s:find('"', j + 1, true)
        if k then
          for _, s2 in ipairs(SHAPES) do
            if s2[1] == o and s:sub(k + 1, k + #s2[2]) == s2[2] then
              best = { lab = s:sub(j + 1, k - 1), shape = s2[3], nexti = k + 1 + #s2[2] }
              break
            end
          end
        end
      end
      if not best then
        for _, s2 in ipairs(SHAPES) do
          if s2[1] == o then
            local k = s:find(s2[2], j, true)
            if k and (not best or k < best.k) then
              best = { k = k, lab = s:sub(j, k - 1), shape = s2[3], nexti = k + #s2[2] }
            end
          end
        end
      end
      if best then
        ref.label, ref.shape, i = trim(best.lab), best.shape, best.nexti
        break
      end
    end
  end
  while true do
    local cls = s:match("^:::([%w_%-]+)", i)
    if not cls then break end
    table.insert(ref.classes, cls)
    i = i + 3 + #cls
  end
  local pm = s:match("^:(%a+)", i)
  if pm and PORTS[pm:lower()] then
    ref.port = pm:lower()
    i = i + 1 + #pm
  end
  return ref, i
end

local function parseRefList(s, i)
  local r, j = parseRef(s, i)
  if not r then return nil end
  local refs = { r }
  while true do
    local _, e = s:find("^%s*&%s*", j)
    if not e then break end
    local r2, j2 = parseRef(s, e + 1)
    if not r2 then break end
    refs[#refs + 1] = r2
    j = j2
  end
  return refs, j
end

local TEXT_OPS = {
  "^(<?)(%-%-)%s+(.-)%s+(%-%-%-*)([>ox]?)",
  "^(<?)(==)%s+(.-)%s+(===*)([>ox]?)",
  "^(<?)(%-%.)%s+(.-)%s+(%.%-+)([>ox]?)",
}

local function parseOp(s, i)
  local j = s:find("%S", i)
  if not j then return nil end
  local rest = s:sub(j)
  local tail, body, head, label, en
  for _, pat in ipairs(TEXT_OPS) do
    local st, e, a, b, t, c, h = rest:find(pat)
    if st and (#c >= 3 or h ~= "" or b ~= "--") then
      tail, body, head, label, en = a, b .. c, h, t, e
      break
    end
  end
  if not en then
    local st, e, a, b, h = rest:find("^(<?)([%-=%.]+)([>ox]?)")
    if not st then return nil end
    if (h == "o" or h == "x") and not rest:sub(e + 1, e + 1):match("^[%s|]?$") then
      h = ""; e = e - 1
    end
    if #b < 2 and a == "" and h == "" then return nil end
    tail, body, head, en = a, b, h, e
    local pipe = rest:match("^%s*|([^|]*)|", en + 1)
    if pipe then
      label = pipe
      en = rest:find("|", rest:find("|", en + 1, true) + 1, true)
    end
  end
  local op = {
    tail = tail == "<" and "normal" or "none",
    head = (head == ">" and "normal") or (head == "o" and "circle") or (head == "x" and "cross") or "none",
    dash = body:find("%.") and "dashed" or nil,
    thick = body:find("=") ~= nil,
    label = label and trim(label) or nil,
  }
  return op, j + en
end

-- Rank constraints: `same` puts nodes on one layer, `min`/`max` on the first/last
-- layer, `source`/`sink` on a first/last layer of their own.
local RANK_KINDS = { same = true, min = true, max = true, source = true, sink = true }
P.RANK_KINDS = RANK_KINDS

function P.parse(src)
  local G = { attrs = {}, nodes = {}, order = {}, edges = {}, groups = {}, groupOrder = {},
    styles = {}, nodeDefaults = {}, edgeDefaults = {}, ranks = {} }
  local stack, anon = {}, 0
  local rankBlocks = {} -- stack depth → rank set opened by a `rank=…` inside that block
  local graphDepth      -- depth of a `digraph { … }` body, where `rank=` means nothing

  local function curGroup()
    for i = #stack, 1, -1 do if stack[i] then return stack[i] end end
  end
  local function addToRank(set, id)
    if not set.has[id] then
      set.has[id] = true
      table.insert(set.ids, id)
    end
  end
  local function node(id, explicit)
    local n = G.nodes[id]
    if not n then
      n = { id = id, attrs = {}, classes = {} }
      G.nodes[id] = n
      table.insert(G.order, id)
    end
    local g = curGroup()
    if g and (explicit or not n.group) then n.group = g.id end
    for d = #stack, 1, -1 do
      if rankBlocks[d] then addToRank(rankBlocks[d], id); break end
    end
    return n
  end
  local function newRank(kind)
    local set = { kind = kind, ids = {}, has = {} }
    table.insert(G.ranks, set)
    return set
  end
  local function applyRef(ref, explicit)
    local n = node(ref.id, explicit)
    if ref.label and not ref.quoted then n.attrs.label = ref.label end
    -- `a[text]` is the plain box, which is already the default: it sets no shape,
    -- so `node [shape=…]` still applies
    if ref.shape and ref.shape ~= "box" then n.attrs.shape = ref.shape end
    for _, c in ipairs(ref.classes) do table.insert(n.classes, c) end
    return n
  end

  local function openGroup(rest)
    local id, label, attrs
    rest = trim(rest)
    local a = rest:match("%[([^%]]*[=:][^%]]*)%]%s*$")
    if a then
      attrs = P.attrs(a)
      rest = trim((rest:gsub("%[[^%]]*[=:][^%]]*%]%s*$", "")))
    end
    if rest:sub(1, 1) == '"' then
      label = rest:match('^"(.-)"')
    elseif rest ~= "" then
      local r2
      id, r2 = rest:match("^([%w_%-]+)%s*(.*)$")
      if id then
        if r2:match('^"') then label = r2:match('^"(.-)"')
        elseif r2:match("^%[") then label = unquote(r2:match("^%[(.-)%]") or "")
        elseif r2 ~= "" then label, id = rest, nil
        end
      else
        label = rest
      end
    end
    anon = anon + 1
    id = id or ("group-" .. anon)
    local g = G.groups[id]
    if not g then
      local parent = curGroup()
      g = { id = id, attrs = {}, parent = parent and parent.id }
      G.groups[id] = g
      table.insert(G.groupOrder, id)
    end
    if label then g.label = label
    elseif g.label == nil then g.label = id:match("^cluster") and "" or id end
    merge(g.attrs, attrs)
    if g.attrs.label then g.label = g.attrs.label end
    table.insert(stack, g)
  end

  local function chain(st)
    local attrs = {}
    local body, a = st:match("^(.-)%s+%[([^%[%]]*)%]%s*$")
    if body then
      if a:find("[=:]") then attrs = P.attrs(a) else attrs = { label = unquote(a) } end
    else
      body = st
    end
    local refs, i = parseRefList(body, 1)
    if not refs then
      F.warn("could not parse: " .. st)
      return
    end
    local segs, ops = { refs }, {}
    while true do
      local op, j = parseOp(body, i)
      if not op then break end
      local nxt, k = parseRefList(body, j)
      if not nxt then
        F.warn("edge without target in: " .. st)
        break
      end
      ops[#ops + 1] = op
      segs[#segs + 1] = nxt
      i = k
    end
    if body:find("%S", i) then F.warn("ignoring trailing text '" .. trim(body:sub(i)) .. "' in: " .. st) end
    local explicit = #ops == 0
    for _, seg in ipairs(segs) do
      for _, ref in ipairs(seg) do
        local n = applyRef(ref, explicit)
        if ref.quoted and n.attrs.label == nil then n.attrs.label = ref.id end
        if explicit then merge(n.attrs, attrs) end
      end
    end
    for k, op in ipairs(ops) do
      for _, ra in ipairs(segs[k]) do
        for _, rb in ipairs(segs[k + 1]) do
          -- a plain `->` implies only the defaults (head=normal, tail=none): leave those
          -- out so `edge [head=…, tail=…]` can still apply
          local ea = { dash = op.dash, label = op.label }
          if op.head ~= "normal" then ea.head = op.head end
          if op.tail ~= "none" then ea.tail = op.tail end
          if op.thick then ea["stroke-width"] = "2.2" end
          merge(ea, attrs)
          table.insert(G.edges, { from = ra.id, to = rb.id, fromPort = ra.port, toPort = rb.port, attrs = ea })
        end
      end
    end
  end

  local function statement(st)
    if st == "}" or st == "end" then
      if #stack > 0 then
        rankBlocks[#stack] = nil
        table.remove(stack)
      end
      return
    end
    local opens = false
    if st:sub(-1) == "{" then
      opens = true
      st = trim(st:sub(1, -2))
    end
    local kw, rest = st:match("^([%a][%w]*)%s*(.*)$")
    local k = kw and kw:lower()
    if k == "flowchart" or (k == "graph" and DIRS[(rest or ""):upper()]) then
      if rest ~= "" then G.attrs.direction = rest end
      return
    end
    if k == "digraph" or k == "graph" or k == "strict" then
      if opens then
        table.insert(stack, false)
        graphDepth = #stack
      end
      return
    end
    if k == "subgraph" or k == "group" or k == "cluster" then
      openGroup(rest)
      return
    end
    if opens and st == "" then
      table.insert(stack, false)
      return
    end
    -- `rank same a b c` (flow) or `{ rank=same; a; b }` (Graphviz)
    if k == "rank" and not opens then
      local kind, ids = rest:match('^[:=]?%s*"?(%a+)"?%s*(.-)$')
      kind = kind and kind:lower()
      if kind and RANK_KINDS[kind] then
        if ids ~= "" then
          local set = newRank(kind)
          local i = 1
          while true do
            i = ids:match("^[,%s]*()", i)
            if i > #ids then break end
            local id
            if ids:sub(i, i) == '"' then
              local j = ids:find('"', i + 1, true) or (#ids + 1)
              id, i = ids:sub(i + 1, j - 1), j + 1
            else
              id = ids:match("^[^,%s]+", i)
              i = i + #id
            end
            node(id)
            addToRank(set, id)
          end
        elseif #stack > 0 and #stack ~= graphDepth then
          rankBlocks[#stack] = newRank(kind)
        else
          F.warn("'rank " .. kind .. "' needs node names, or must sit inside { … }")
        end
        return
      elseif rest:match("^[:=]") or (kind and not rest:find("[%-=<>]")) then
        F.warn("unknown rank '" .. (kind or rest) .. "' (use same, min, max, source or sink)")
        return
      end
    end
    if k == "direction" then
      if not curGroup() then G.attrs.direction = trim((rest:gsub("^[:=]%s*", ""))) end
      return
    end
    if k == "classdef" then
      local name, css = rest:match("^([%w_%-]+)%s+(.*)$")
      if name then G.styles[name] = merge(G.styles[name] or {}, P.attrs(css)) end
      return
    end
    if k == "class" then
      local ids, name = rest:match("^(.-)%s+([%w_%-]+)$")
      if ids then
        for id in ids:gmatch("[^,%s]+") do table.insert(node(id).classes, name) end
      end
      return
    end
    if k == "style" then
      local name, br = rest:match("^([%w_%-]+)%s*%[(.*)%]$")
      if name then
        G.styles[name] = merge(G.styles[name] or {}, P.attrs(br))
        return
      end
      local id, css = rest:match("^([%w_]+)%s+(.*)$")
      if id then merge(node(id).attrs, P.attrs(css)) end
      return
    end
    if k == "click" then
      local id, r = rest:match("^([%w_]+)%s+(.*)$")
      if id then
        local qs = {}
        for q in r:gmatch('"([^"]*)"') do qs[#qs + 1] = q end
        local n = node(id)
        if qs[1] then n.attrs.link = qs[1] end
        if qs[2] then n.attrs.tooltip = qs[2] end
      end
      return
    end
    if k == "linkstyle" then return end
    if (k == "node" or k == "edge") and rest:match("^%[.*%]$") then
      merge(k == "node" and G.nodeDefaults or G.edgeDefaults, P.attrs(rest:sub(2, -2)))
      return
    end
    local key, val = st:match("^([%a][%w%-_]*)%s*[:=]%s*(.-)$")
    if key and GRAPH_KEYS[key:lower()] and not val:find("%-%-") and not val:find("%->") then
      local norm = GRAPH_KEYS[key:lower()]
      local g = curGroup()
      if g and norm == "label" then g.label = unquote(val)
      elseif g and norm ~= "label" then g.attrs[norm] = unquote(val)
      else G.attrs[norm] = unquote(val) end
      return
    end
    chain(st)
    if opens then table.insert(stack, false) end
  end

  -- a statement continues onto the next line while an attribute list `[` is open
  local function openBrackets(s)
    local depth, quote = 0, nil
    for i = 1, #s do
      local c = s:sub(i, i)
      if quote then
        if c == quote then quote = nil end
      elseif c == '"' then quote = c
      elseif c == "[" then depth = depth + 1
      elseif c == "]" then depth = depth - 1 end
    end
    return depth > 0
  end
  local pending
  for line in (src .. "\n"):gmatch("(.-)\r?\n") do
    local l = trim(line)
    if pending then
      l = pending .. " " .. l
      pending = nil
    end
    if l ~= "" and not l:match("^%%%%") and not l:match("^//") and not l:match("^#") then
      if openBrackets(l) then
        pending = l
      else
        for _, st in ipairs(splitStatements(l)) do statement(st) end
      end
    end
  end
  if pending then
    F.warn("unclosed '[' in: " .. pending)
    for _, st in ipairs(splitStatements(pending)) do statement(st) end
  end

  -- group membership & nesting chains (outer → inner)
  for _, gid in ipairs(G.groupOrder) do
    local g = G.groups[gid]
    g.members, g.children = {}, {}
    local depth, p = 0, g.parent
    while p do depth = depth + 1; p = G.groups[p] and G.groups[p].parent end
    g.depth = depth
  end
  for _, gid in ipairs(G.groupOrder) do
    local g = G.groups[gid]
    if g.parent and G.groups[g.parent] then table.insert(G.groups[g.parent].children, gid) end
  end
  for _, id in ipairs(G.order) do
    local n = G.nodes[id]
    local chainList, g = {}, n.group
    while g do
      table.insert(chainList, 1, g)
      g = G.groups[g] and G.groups[g].parent
    end
    n.chain = chainList
    if n.group then table.insert(G.groups[n.group].members, id) end
  end
  return G
end

return P
