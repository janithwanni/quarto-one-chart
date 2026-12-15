-- flow.lua — Quarto filter: draw flowcharts & diagrams natively in every format.
--
--   ```{flow}                       (needs `engine: markdown` or `engine: knitr`)
--   ```{.flow}                      (works with any engine)
--   #| label: fig-pipeline
--   #| fig-cap: "The pipeline"
--   raw -> clean -> model
--   ```
--
-- LaTeX → TikZ, Typst → native Typst, HTML → inline SVG, others → SVG image.
-- Pure Lua: no Chrome, Node, Graphviz, or network access required.

local F = {}

function F.fmtnum(v)
  local s = string.format("%.2f", v)
  s = s:gsub("0+$", ""):gsub("%.$", "")
  if s == "-0" then s = "0" end
  return s
end

F.warnings = {}
function F.warn(msg)
  if not F.seen then F.seen = {} end
  if F.seen[msg] then return end
  F.seen[msg] = true
  if quarto and quarto.log then quarto.log.warning("[flow] " .. msg) else io.stderr:write("[flow] " .. msg .. "\n") end
end

-- the extension's folder, captured at load time (later calls to resolve_path
-- would resolve relative to whichever script is running then)
F.dir = pandoc.path.directory(quarto.utils.resolve_path("flow.lua"))
function F.resolve(rel) return pandoc.path.join({ F.dir, rel }) end

local function use(name)
  local path = quarto.utils.resolve_path(name .. ".lua")
  local chunk = assert(loadfile(path))
  return chunk(F)
end
F.geometry = use("geometry")
F.text = use("text")
F.theme = use("theme")
F.parse = use("parse")
F.layout = use("layout")
F.icons = use("icons")
F.build = use("build")
F.backends = { latex = use("backend-tikz"), typst = use("backend-typst"), svg = use("backend-svg") }

-- ── options ────────────────────────────────────────────────────────────────
local DEFAULTS = {
  direction = "TB", theme = "default", ["font-size"] = "10", ranksep = "44", nodesep = "26",
  routing = "spline", padding = "6", interactive = "true", toolbar = "true", ["group-padding"] = "14",
}
local ALIASES = {
  rankdir = "direction", ["rank-sep"] = "ranksep", ["node-sep"] = "nodesep",
  edges = "routing", splines = "routing", fontsize = "font-size",
}
local ROUTING = {
  spline = "spline", splines = "spline", curved = "spline", curve = "spline", ["true"] = "spline",
  ortho = "ortho", orthogonal = "ortho", step = "ortho", elbow = "ortho", manhattan = "ortho",
  straight = "straight", line = "straight", polyline = "straight", ["false"] = "straight", direct = "straight",
}

local docOptions, docColors = {}, nil
local counter = 0

local function normKey(k)
  k = tostring(k):lower():gsub("^flow%-", "")
  return ALIASES[k] or k
end

local function readMeta(meta)
  local m = meta.flow
  if type(m) ~= "table" then return end
  for k, v in pairs(m) do
    if k == "colors" and type(v) == "table" then
      docColors = {}
      for ck, cv in pairs(v) do docColors[ck] = pandoc.utils.stringify(cv) end
    else
      docOptions[normKey(k)] = pandoc.utils.stringify(v)
    end
  end
end

local function splitOptions(src)
  local opts, body, header = {}, {}, true
  -- a value spread over several `#|` lines: a YAML block scalar (`>`, `>-`,
  -- `|`, `|-`, ...) or a plain scalar continued on more-indented lines
  local cur  -- { key, style ("folded" | "literal" | "plain"), indent, lines }
  local function finish()
    if not cur then return end
    local sep = cur.style == "literal" and "\n" or " "
    local v = table.concat(cur.lines, sep):gsub("^%s+", ""):gsub("%s+$", "")
    opts[cur.key] = F.parse.unquote(v)
    cur = nil
  end
  for line in (src .. "\n"):gmatch("(.-)\r?\n") do
    if header and line:match("^%s*#|") then
      local rest = line:match("^%s*#|(.*)$")
      local ind = #(rest:match("^(%s*)"))
      if cur and (rest:match("^%s*$") or ind > cur.indent) then
        cur.lines[#cur.lines + 1] = (rest:gsub("^%s+", ""):gsub("%s+$", ""))
      else
        finish()
        local k, v = rest:match("^%s*([%w%-_]+)%s*:%s*(.-)%s*$")
        if k then
          if v:match("^[>|][%-+]?%d*$") then
            cur = { key = k, indent = ind, lines = {},
                    style = v:sub(1, 1) == "|" and "literal" or "folded" }
          else
            opts[k] = F.parse.unquote(v)
            cur = { key = k, indent = ind, lines = { v }, style = "plain" }
          end
        end
      end
    else
      finish()
      if header and line:match("%S") then header = false end
      if not header then body[#body + 1] = line end
    end
  end
  finish()
  return opts, table.concat(body, "\n")
end

local function isFlow(el)
  for _, c in ipairs(el.classes) do
    if c == "flow" or c == "{flow}" then return true end
  end
  return false
end

local function fileText(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("a")
  f:close()
  return s
end

-- ── per-format assets ──────────────────────────────────────────────────────
local included = {}
local function ensureAssets(fmt)
  if included[fmt] then return end
  included[fmt] = true
  if fmt == "html" then
    -- interactivity is HTML-only: styles and script ship as a normal Quarto
    -- dependency (copied once into site_libs/ on websites)
    quarto.doc.add_html_dependency({
      name = "quarto-flow",
      version = "0.2.0",
      stylesheets = { "assets/flow.css" },
      scripts = { { path = "assets/flow.js", afterBody = true } },
    })
  elseif fmt == "latex" then
    quarto.doc.include_text("in-header", "\\usepackage{tikz}\n\\newsavebox{\\flowbox}")
  end
end

local function outputFormat()
  if quarto.doc.is_format("latex") then return "latex" end
  if quarto.doc.is_format("typst") then return "typst" end
  if quarto.doc.is_format("html") then return "html" end
  return "other"
end

-- ── knitr recovery ─────────────────────────────────────────────────────────
-- knitr has no `flow` engine: it strips the `#|` options of a ```{flow} chunk and,
-- with `echo: false`, drops the chunk entirely, leaving an empty `::: {.cell}`.
-- We re-read the original .qmd, list its executable chunks in order, align them
-- with the `.cell` Divs knitr produced, and put the full flow source back.
-- (Jupyter and the markdown engine pass ```{flow} through untouched.)

local function readSource(path, depth)
  local s = fileText(path)
  if not s or (depth or 0) > 5 then return s end
  local dir = pandoc.path.directory(path)
  return (s:gsub("{{<%s*include%s+[\"']?([^%s>\"']+)[\"']?%s*>}}", function(p)
    return readSource(pandoc.path.join({ dir, p }), (depth or 0) + 1)
  end))
end

-- executable chunks: ```{lang ...}  (not ```{.class} or ```lang), honouring nested fences
local function scanChunks(src)
  local chunks, fence, cur = {}, nil, nil
  for line in (src .. "\n"):gmatch("(.-)\r?\n") do
    if not fence then
      local ticks, info = line:match("^%s*(```+)%s*(.-)%s*$")
      if not ticks then ticks, info = line:match("^%s*(~~~+)%s*(.-)%s*$") end
      if ticks then
        fence = ticks
        local lang, header = info:match("^{([%a][%w_%-]*)(.-)}$")
        cur = lang and { lang = lang:lower(), header = header, lines = {} } or nil
      end
    else
      local close = line:match("^%s*([`~]+)%s*$")
      if close and close:sub(1, 1) == fence:sub(1, 1) and #close >= #fence then
        if cur then
          cur.text = table.concat(cur.lines, "\n")
          -- chunks that produce no `.cell` Div: include: false, and output: asis
          local t, h = cur.text, cur.header
          local inc = t:match("#|%s*include:%s*(%a+)") or h:match("include%s*=%s*(%a+)")
          local out = t:match("#|%s*output:%s*[\"']?(%a+)") or t:match("#|%s*results:%s*[\"']?(%a+)")
              or h:match("results%s*=%s*[\"'](%a+)")
          cur.excluded = (inc and inc:lower() == "false") or (out and out:lower() == "asis") or false
          chunks[#chunks + 1] = cur
        end
        fence, cur = nil, nil
      elseif cur then
        table.insert(cur.lines, line)
      end
    end
  end
  return chunks
end

local function stripOptions(text)
  local _, body = splitOptions(text)
  return (body:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function isCell(d) return d.classes:includes("cell") end

-- What knitr leaves for a flow chunk: nothing, or echoed code blocks classed only
-- `flow` / `cell-code` (no `.r`, `.python`, … and no output Divs).
local function looksLikeFlowCell(d)
  for _, b in ipairs(d.content) do
    if b.t ~= "CodeBlock" then return false end
    for _, c in ipairs(b.classes) do
      if c ~= "flow" and c ~= "cell-code" then return false end
    end
  end
  return true
end
local function hasEchoedFlow(d)
  for _, b in ipairs(d.content) do
    if b.t == "CodeBlock" and isFlow(b) and b.classes:includes("cell-code") then return true end
  end
  return false
end

-- Executable chunks of one source file, minus those that leave no `.cell` Div
local function sourceChunks(path)
  local src = readSource(path)
  if not src then return {}, {} end
  local exec, flows = {}, {}
  for _, c in ipairs(scanChunks(src)) do
    if not c.excluded then
      exec[#exec + 1] = c
      if c.lang == "flow" then flows[#flows + 1] = c end
    end
  end
  return exec, flows
end

-- In a book, formats that produce one file (pdf, typst, docx, epub) are rendered
-- as a single document built from every chapter, but `quarto.doc.input_file` is
-- only the first chapter (usually index.qmd). The chapter list in the book
-- metadata gives the other source files, in the order their cells appear.
local function bookSourceFiles(meta)
  local book = meta and meta.book
  if type(book) ~= "table" then return nil end
  local stringify = pandoc.utils.stringify
  local files = {}
  local function addFile(f)
    f = stringify(f)
    local ext = f:lower():match("%.(%w+)$")
    if ext == "qmd" or ext == "rmd" then files[#files + 1] = f end
  end
  local function addList(list)
    if type(list) ~= "table" then return end
    for _, item in ipairs(list) do
      if type(item) == "table" and item.chapters ~= nil then
        -- `- part: file.qmd` (or a title) with its own chapters
        if item.part ~= nil then addFile(item.part) end
        addList(item.chapters)
      elseif type(item) == "table" and item.file ~= nil then
        addFile(item.file)  -- `- text: ... file: ...`
      else
        addFile(item)
      end
    end
  end
  addList(book.chapters)
  addList(book.appendices)
  if #files == 0 then return nil end
  local dir = quarto.project and quarto.project.directory
  if not dir or dir == "" then dir = pandoc.path.directory(quarto.doc.input_file) end
  for k, f in ipairs(files) do
    if not pandoc.path.is_absolute(f) then files[k] = pandoc.path.join({ dir, f }) end
  end
  return files
end

local function bookChunks(meta)
  local files = bookSourceFiles(meta)
  if not files then return nil end
  local exec, flows = {}, {}
  for _, f in ipairs(files) do
    local e, fl = sourceChunks(f)
    for _, c in ipairs(e) do exec[#exec + 1] = c end
    for _, c in ipairs(fl) do flows[#flows + 1] = c end
  end
  return exec, flows
end

-- Do the cell Divs line up one-to-one with these source chunks?
local function alignsWith(cells, exec)
  if #cells ~= #exec then return false end
  for k, c in ipairs(exec) do
    local ok
    if c.lang == "flow" then ok = looksLikeFlowCell(cells[k]) else ok = not hasEchoedFlow(cells[k]) end
    if not ok then return false end
  end
  return true
end

function F.recoverKnitrCells(doc)
  local input = quarto.doc.input_file
  if not input then return nil end

  -- Jupyter and `engine: markdown` pass ```{flow} through intact (class "{flow}")
  local intact = 0
  doc:walk({ CodeBlock = function(b) if b.classes:includes("{flow}") then intact = intact + 1 end end })
  if intact > 0 then return nil end

  -- ① collect cell Divs in document order
  local cells = {}
  doc:walk({ Div = function(d) if isCell(d) then cells[#cells + 1] = d end end })

  -- ② the chunks these cells came from: the input file's or, when the cells
  --    are a whole book's, every chapter's in book order
  local exec, flows = sourceChunks(input)
  local aligned = alignsWith(cells, exec)
  if not aligned and #cells > #exec then
    local bexec, bflows = bookChunks(doc.meta)
    if bexec and #bflows > 0 then
      if alignsWith(cells, bexec) then
        exec, flows, aligned = bexec, bflows, true
      elseif #flows == 0 then
        exec, flows = bexec, bflows  -- for the fallback and its warning
      end
    end
  end
  if #flows == 0 or #cells == 0 then return nil end

  local i, restored = 0, 0
  if aligned then
    doc = doc:walk({ Div = function(d)
      if not isCell(d) then return nil end
      i = i + 1
      local c = exec[i]
      if c and c.lang == "flow" then
        restored = restored + 1
        d.content = { pandoc.CodeBlock(c.text, pandoc.Attr("", { "flow" })) }
        return d
      end
    end })
    return doc
  end

  -- ③ fallback: match echoed chunks by their (option-stripped) code
  local used = {}
  doc = doc:walk({ CodeBlock = function(b)
    if not isFlow(b) then return nil end
    local body = stripOptions(b.text)
    for k, c in ipairs(flows) do
      if not used[k] and stripOptions(c.text) == body then
        used[k] = true
        restored = restored + 1
        b.text = c.text
        return b
      end
    end
  end })
  local missing = #flows - restored
  if missing > 0 then
    F.warn(string.format("%d ```{flow} chunk(s) were dropped by knitr and could not be placed. " ..
      "Use a plain ```flow fence (no braces), which every engine leaves untouched.", missing))
  end
  return doc
end

-- ── main ────────────────────────────────────────────────────────────────
local function render(el)
  local cellOpts, src = splitOptions(el.text)
  for k, v in pairs(el.attributes) do cellOpts[k] = v end
  if cellOpts.file then
    local s = fileText(cellOpts.file)
    if not s then error("cannot read file '" .. cellOpts.file .. "'") end
    src = s
  end

  local G = F.parse.parse(src)

  -- options: defaults < document `flow:` < diagram body < cell `#|`
  local o = {}
  for k, v in pairs(DEFAULTS) do o[k] = v end
  for k, v in pairs(docOptions) do o[k] = v end
  for k, v in pairs(G.attrs) do o[normKey(k)] = v end
  for k, v in pairs(cellOpts) do o[normKey(k)] = v end

  local dir = F.parse.DIRS[tostring(o.direction):upper()]
  if not dir then
    F.warn("unknown direction '" .. tostring(o.direction) .. "', using TB")
    dir = "TB"
  end
  local routing = ROUTING[tostring(o.routing):lower()]
  if not routing then
    F.warn("unknown routing '" .. tostring(o.routing) .. "', using spline")
    routing = "spline"
  end
  local fs = tonumber(o["font-size"]) or 10

  local scene = F.build.build(G, {
    direction = dir, theme = o.theme, colors = docColors, fontsize = fs,
    ranksep = tonumber(o.ranksep) or 44, nodesep = tonumber(o.nodesep) or 26,
    routing = routing, padding = tonumber(o.padding) or 6,
    groupPad = tonumber(o["group-padding"]) or 14,
  })

  counter = counter + 1
  local label = cellOpts.label or (el.identifier ~= "" and el.identifier or nil)
  local cap = cellOpts["fig-cap"] or cellOpts.caption
  if cap and not label then label = "fig-flow-" .. counter end
  local isFig = label and label:match("^fig%-") ~= nil
  local alt = cellOpts["fig-alt"] or cellOpts.alt
  local capInl = pandoc.Inlines({})
  if cap then
    local d = pandoc.read(cap, "markdown")
    if d.blocks[1] then capInl = d.blocks[1].content end
  end

  -- `#| flow-export: path.svg` also saves a standalone SVG (e.g. for a GitHub README)
  local exportPath = cellOpts["flow-export"]
  if exportPath then
    local svg = F.backends.svg(scene, { standalone = true, id = "flow-export-" .. counter, alt = alt,
      title = cap and pandoc.utils.stringify(capInl) or "Diagram" })
    local dir = pandoc.path.directory(exportPath)
    if dir ~= "" and dir ~= "." then pandoc.system.make_directory(dir, true) end
    local f = io.open(exportPath, "w")
    if f then
      f:write(svg)
      f:close()
    else
      F.warn("cannot write export file '" .. exportPath .. "'")
    end
  end

  local fmt = outputFormat()
  local ctx = { inFigure = isFig, id = "flow-" .. counter, alt = alt,
    title = cap and pandoc.utils.stringify(capInl) or "Diagram",
    interactive = o.interactive ~= "false",
    toolbar = o.interactive ~= "false" and o.toolbar ~= "false" }
  local block
  if fmt == "latex" then
    ensureAssets("latex")
    block = pandoc.RawBlock("latex", F.backends.latex(scene, ctx))
  elseif fmt == "typst" then
    block = pandoc.RawBlock("typst", F.backends.typst(scene, ctx))
  elseif fmt == "html" then
    ensureAssets("html")
    block = pandoc.RawBlock("html", F.backends.svg(scene, ctx))
    if src:find("%$") and not included.math then
      -- labels with math live inside raw HTML; a hidden Math node makes Quarto load
      -- MathJax/KaTeX. It must not be empty: pandoc's KaTeX loader reads
      -- `span.math.firstChild.data` without a null check, so an empty span throws
      -- and stops every later equation on the page from being typeset.
      included.math = true
      block = pandoc.Div({ block, pandoc.Plain({ pandoc.Span({ pandoc.Math("InlineMath", "{}") },
        pandoc.Attr("", {}, { { "style", "display:none" } })) }) })
    end
  else
    ctx.standalone = true
    local svg = F.backends.svg(scene, ctx)
    local name = string.format("flow-%d-%s.svg", counter, pandoc.utils.sha1(svg):sub(1, 8))
    pandoc.mediabag.insert(name, "image/svg+xml", svg)
    local img = pandoc.Image(isFig and {} or capInl, name, "", pandoc.Attr("", {}, { { "alt", alt or scene.description } }))
    block = pandoc.Para({ img })
  end

  local out = pandoc.Blocks({})
  local echo = cellOpts.echo
  if echo == "true" then
    out:insert(pandoc.CodeBlock(src, pandoc.Attr("", { "text" })))
  elseif echo == "fenced" then
    local shown = el.text:gsub("[^\n]*#|%s*flow%-export:[^\n]*\n?", "")
    out:insert(pandoc.CodeBlock("```{flow}\n" .. shown .. "\n```", pandoc.Attr("", { "markdown" })))
  end

  if isFig and quarto.FloatRefTarget then
    -- a real Quarto float: numbering, @fig- cross-references, caption placement
    local float = quarto.FloatRefTarget({
      identifier = label,
      type = "Figure",
      attributes = { ["fig-alt"] = alt or scene.description },
      content = pandoc.Blocks({ block }),
      caption_long = pandoc.Blocks({ pandoc.Plain(capInl) }),
    })
    out:insert(float)
  elseif isFig then
    local content = { block }
    if #capInl > 0 then content[#content + 1] = pandoc.Para(capInl) end
    out:insert(pandoc.Div(content, pandoc.Attr(label, {}, {})))
  elseif label then
    out:insert(pandoc.Div({ block }, pandoc.Attr(label, {}, {})))
  else
    out:insert(block)
  end
  return out
end

return {
  { Meta = function(meta) readMeta(meta) end },
  { Pandoc = function(doc) return F.recoverKnitrCells(doc) end },
  {
    CodeBlock = function(el)
      if not isFlow(el) then return nil end
      local ok, res = pcall(render, el)
      if ok then return res end
      F.warn("failed to render diagram: " .. tostring(res))
      return pandoc.CodeBlock("flow error: " .. tostring(res) .. "\n\n" .. el.text, pandoc.Attr("", { "text" }))
    end,
  },
}
