-- text.lua — labels are Markdown. They are parsed once by Pandoc and written natively
-- for each format (LaTeX / Typst / HTML), so math, emphasis and code just work.
-- Widths are estimated from Helvetica-like metrics (deliberately a little generous).

local F = ...
local T = {}

local WIDTHS = {
  [0.222] = "ijl'|", [0.278] = " .,:;!frtI[]()/\\`", [0.333] = "-\"{}*^",
  [0.5] = "cksvxyzJ", [0.556] = "abdeghnopqu0123456789$#_?L", [0.584] = "+<>=~",
  [0.611] = "FTZ", [0.667] = "ABEKPSVXY&", [0.722] = "CDHNRUw", [0.778] = "GOQ",
  [0.833] = "mM%", [0.944] = "W@",
}
local CW = {}
for w, chars in pairs(WIDTHS) do
  for i = 1, #chars do CW[chars:sub(i, i)] = w end
end

local function strWidth(s)
  local w = 0
  for _, cp in utf8.codes(s) do
    if cp < 128 then
      w = w + (CW[string.char(cp)] or 0.6)
    elseif cp >= 0x2E80 then
      w = w + 1.0 -- CJK & wide glyphs
    else
      w = w + 0.6
    end
  end
  return w
end

local function mathWidth(tex)
  local s = tex:gsub("\\[%a]+%s*", "M"):gsub("[{}%^_]", ""):gsub("%s+", "")
  return utf8.len(s) * 0.58 + 0.2
end

-- Escape things that would turn a one-line label into a block (lists, headings…)
local function protect(s)
  s = s:gsub("^(%s*)(%d+)([%.%)])(%s)", "%1%2\\%3%4")
  s = s:gsub("^(%s*)([%-%+%*])(%s)", "%1\\%2%3") -- bullet list
  s = s:gsub("^(%s*)(#+%s)", "%1\\%2")           -- heading
  s = s:gsub("^(%s*)>", "%1\\>")                  -- block quote
  return s
end

function T.parse(label)
  if label == nil or label == "" then return nil end
  label = tostring(label)
  local inl = pandoc.Inlines({})
  local lines = {}
  -- `<br>` (Mermaid style) or a literal "\n" in a quoted string
  for part in (label:gsub("<[bB][rR]%s*/?>", "\0"):gsub("\\n%f[%A]", "\0") .. "\0"):gmatch("(.-)\0") do
    lines[#lines + 1] = part
  end
  for i, line in ipairs(lines) do
    if i > 1 then inl:insert(pandoc.LineBreak()) end
    local s = protect((line:gsub("^%s+", ""):gsub("%s+$", "")))
    if s ~= "" then
      local doc = pandoc.read(s, "markdown")
      local b = doc.blocks[1]
      if b and (b.t == "Para" or b.t == "Plain") then
        inl:extend(b.content)
      else
        inl:insert(pandoc.Str(s))
      end
    end
  end
  return inl
end

-- Returns width, height (pt) for font size fs.
function T.measure(inl, fs)
  if not inl then return 0, 0 end
  local lines = { 0 }
  local function addw(w) lines[#lines] = lines[#lines] + w end
  local function walk(list, k)
    for _, el in ipairs(list) do
      local t = el.t
      if t == "Str" then addw(strWidth(el.text) * k)
      elseif t == "Space" or t == "SoftBreak" then addw(0.278 * k)
      elseif t == "LineBreak" then lines[#lines + 1] = 0
      elseif t == "Code" then addw(utf8.len(el.text) * 0.6 * k)
      elseif t == "Math" then addw(mathWidth(el.text) * k)
      elseif t == "Strong" then walk(el.content, k * 1.08)
      elseif t == "SmallCaps" then walk(el.content, k * 1.1)
      elseif t == "Superscript" or t == "Subscript" then walk(el.content, k * 0.7)
      elseif el.content then walk(el.content, k)
      end
    end
  end
  walk(inl, 1)
  local w = 0
  for _, l in ipairs(lines) do w = math.max(w, l) end
  return w * fs * 1.06, #lines * fs * 1.28
end

-- The document's own HTML math method (mathjax, katex, ...), so label math is
-- written as TeX for the page's math library to typeset, like math in the body.
-- With pandoc's default ("plain") a label's math becomes HTML such as
-- <span class="math inline"><em>f̂</em></span>, which the page's KaTeX loader
-- cannot read: it throws and leaves every later equation on the page untypeset.
local function htmlMathMethod()
  local wo = PANDOC_WRITER_OPTIONS
  local m = wo and wo.html_math_method
  if m == nil then return nil end
  local name = type(m) == "table" and (m.method or m[1]) or m
  if name == "plain" then return nil end
  return m
end

function T.render(inl, fmt)
  if not inl then return "" end
  local doc = pandoc.Pandoc({ pandoc.Plain(inl) })
  local out
  local method = fmt == "html" and htmlMathMethod() or nil
  if method then
    local ok, res = pcall(pandoc.write, doc, fmt, { html_math_method = method })
    if ok then out = res end
  end
  out = out or pandoc.write(doc, fmt)
  return (out:gsub("%s+$", ""))
end

function T.plainLines(inl)
  local lines, cur = {}, pandoc.Inlines({})
  for _, el in ipairs(inl or {}) do
    if el.t == "LineBreak" then
      lines[#lines + 1] = pandoc.utils.stringify(cur); cur = pandoc.Inlines({})
    else
      cur:insert(el)
    end
  end
  lines[#lines + 1] = pandoc.utils.stringify(cur)
  return lines
end

function T.plain(inl)
  return table.concat(T.plainLines(inl), " ")
end

return T
