--[[
pdf-book.lua — adapts the web book for the PDF (Typst) version.
Runs only for Typst output; the website is untouched.

  1. (Embedded Rguroo output pages are handled in pdf-rguroo-outputs.lua.)
  2. Coloured words ([word]{.var}, {.fun}, {.dpd}, ...) keep the same colours
     and styles as the website.
  3. Emoji (🔎, ⚠️, ...) are removed; they add nothing in print and are read
     aloud oddly by screen readers.
--]]

if not quarto.doc.is_format("typst") then
  return {}
end

-- 2. Coloured words: same colours as styles.css (all pass 4.5:1 on white).
local STYLE = {
  var    = { color = "#0072B2", italic = true },
  def    = { color = "#B64584", italic = true },
  des    = { color = "#946700" },
  data   = { color = "#3B3B98", italic = true },
  dpd    = { color = "#007F5D", italic = true },
  fun    = { color = "#B65000", italic = true },
  dialog = { color = "#0072B2", bold = true },
  repo   = { color = "#007F5D", bold = true, italic = true },
  ans    = { bold = true },
  typein = { mono = true, box = true },
  button = { box = true },
  tab    = { box = true },
}

local function style_span(el)
  for class, s in pairs(STYLE) do
    if el.classes:includes(class) then
      local content = el.content
      if s.italic then content = { pandoc.Emph(content) } end
      if s.bold then content = { pandoc.Strong(content) } end
      if s.mono then content = { pandoc.Code(pandoc.utils.stringify(el.content)) } end
      local open, close = "", ""
      if s.color then
        open = open .. '#text(fill: rgb("' .. s.color .. '"))['
        close = "]" .. close
      end
      if s.box then
        open = open .. '#box(stroke: 0.5pt + rgb("#999999"), inset: (x: 2pt, y: 1pt), radius: 2pt)['
        close = "]" .. close
      end
      local out = { pandoc.RawInline("typst", open) }
      for _, c in ipairs(content) do table.insert(out, c) end
      table.insert(out, pandoc.RawInline("typst", close))
      return out
    end
  end
end

-- 3. Emoji.
local function strip_emoji(s)
  -- Lua patterns do not understand Unicode ranges; walk the code points.
  local out = {}
  for _, cp in utf8.codes(s) do
    local emoji = (cp >= 0x1F300 and cp <= 0x1FAFF) or (cp >= 0x2600 and cp <= 0x27BF) or cp == 0xFE0F
    if not emoji then table.insert(out, utf8.char(cp)) end
  end
  return table.concat(out)
end

-- 1. Rguroo output pages: handled in pdf-rguroo-outputs.lua (pre-ast).

-- 4. Formulas with \begin{cases}. Pandoc writes a cases block as a lone "{",
--    which Typst rejects when the block sits inside another construct
--    (e.g. \underbrace{\begin{cases}...\end{cases}}_{...}). Convert each row
--    ourselves and use Typst's cases(...) instead.
local function tex_to_typst(tex)
  local out = pandoc.write(pandoc.Pandoc({ pandoc.Plain({ pandoc.Math("InlineMath", tex) }) }), "typst")
  return (out:gsub("^%s*%$", ""):gsub("%$%s*$", ""))
end

local function fix_cases(el)
  if not el.text:find("\\begin{cases}", 1, true) then return nil end
  local rows_by_key, n = {}, 0
  local tex = el.text:gsub("\\begin{cases}(.-)\\end{cases}", function(body)
    n = n + 1
    local key = "CASESPH" .. n
    local rows = {}
    for row in (body .. "\\\\"):gmatch("(.-)\\\\") do
      -- "&" (alignment) is only valid inside the cases block, not in a row on its own
      row = row:gsub("&", " ")
      if row:match("%S") then table.insert(rows, tex_to_typst(row)) end
    end
    rows_by_key[key] = "cases(" .. table.concat(rows, ", ") .. ")"
    return "\\text{" .. key .. "}"
  end)
  local typ = tex_to_typst(tex)
  for key, cases in pairs(rows_by_key) do
    typ = typ:gsub('upright%("' .. key .. '"%)', function() return cases end)
  end
  if el.mathtype == "DisplayMath" then
    return pandoc.RawInline("typst", "$ " .. typ .. " $")
  end
  return pandoc.RawInline("typst", "$" .. typ .. "$")
end

function Math(el)
  -- old-style "\text{\bf X}" cannot be converted; use "\textbf{X}"
  el.text = el.text:gsub("\\text%s*{%s*\\bf%s+([^{}]-)}", "\\textbf{%1}")
  return fix_cases(el) or el
end

-- 5. Images referenced without an extension (e.g. "Rguroo_outputs/x/plot"):
--    the web build finds the .png, but for the PDF Quarto looks for .svg.
--    Point to whichever file actually exists.
local function exists(p)
  local f = io.open(p, "rb"); if f then f:close(); return true end; return false
end

function Image(img)
  local src = img.src
  if src:match("^%a+:") then return nil end
  -- Rguroo toolbar icons sit inside sentences ("click the preview icon ...");
  -- keep them at text height, as on the website.
  if src:match("Rguroo_Icons/") and not img.attributes.width and not img.attributes.height then
    img.attributes.height = "1.1em"
    return img
  end
  local plain = src:gsub("%%20", " ")
  if exists(plain) then return nil end
  -- Quarto has already added its default ".svg"; try the other extensions
  local base = plain:gsub("%.svg$", "")
  for _, ext in ipairs({ ".png", ".jpg", ".jpeg", ".svg", ".pdf" }) do
    if exists(base .. ext) then img.src = base .. ext; return img end
  end
  return nil
end


function Span(el)
  return style_span(el)
end

-- (Link targets for boxes are added in pdf-labels.lua.)

-- 7. Print wording. On the website boxes are closed until clicked, so the
--    text says "Click to expand the box below to see ...". In the PDF every
--    box is printed open, so reword those phrases. The chapter files (and
--    the website) keep their wording. A capital letter at the start of a
--    sentence is kept. Clicks inside Rguroo itself are not affected.
local REWORD = {
  { "click to expand the box below to see",                 "the box below shows" },
  { "click to expand the box below see",                    "the box below shows" },
  { "click to expand the box below to review",              "use the box below to review" },
  { "click on the box below to expand the directions for",  "the box below gives the directions for" },
  { "click the box below to expand the code book for",      "the box below gives the code book for" },
  { "click to see rguroo instructions for",                 "the box below gives Rguroo instructions for" },
  { "click to open the box below",                          "see the box below" },
  { "(click to open the box)",                              "" },
}
for _, r in ipairs(REWORD) do
  local words = {}
  for w in r[1]:gmatch("%S+") do table.insert(words, w) end
  r.from = words
end

local function is_gap(el) return el.t == "Space" or el.t == "SoftBreak" end

-- Try to match rule words starting at inlines[i]; return end index and any
-- punctuation that trailed the last word (e.g. "box):" leaves ":").
local function match_at(inlines, i, words)
  local k, j, suffix = 1, i, ""
  while k <= #words do
    local el = inlines[j]
    if not el or el.t ~= "Str" then return nil end
    local text = el.text:lower()
    if k < #words then
      if text ~= words[k] then return nil end
    else
      if text:sub(1, #words[k]) ~= words[k] then return nil end
      suffix = el.text:sub(#words[k] + 1)
      if suffix:match("[^%p]") then return nil end
    end
    k = k + 1
    if k <= #words then
      j = j + 1
      if not (inlines[j] and is_gap(inlines[j])) then return nil end
      j = j + 1
    end
  end
  return j, suffix
end

function Inlines(inlines)
  local out = pandoc.Inlines({})
  local i, changed = 1, false
  while i <= #inlines do
    local el, done = inlines[i], false
    if el.t == "Str" then
      for _, r in ipairs(REWORD) do
        local j, suffix = match_at(inlines, i, r.from)
        if j then
          local repl = r[2]
          if repl == "" then
            -- drop the phrase and the space before it; keep trailing punctuation
            if #out > 0 and is_gap(out[#out]) then out:remove(#out) end
            if suffix ~= "" and #out > 0 and out[#out].t == "Str" then
              out[#out] = pandoc.Str(out[#out].text .. suffix)
            elseif suffix ~= "" then
              out:insert(pandoc.Str(suffix))
            end
          else
            if el.text:match("^%u") then repl = repl:gsub("^%l", string.upper) end
            local first = true
            for w in repl:gmatch("%S+") do
              if not first then out:insert(pandoc.Space()) end
              out:insert(pandoc.Str(w)); first = false
            end
            if suffix ~= "" then out[#out] = pandoc.Str(out[#out].text .. suffix) end
          end
          i, done, changed = j + 1, true, true
          break
        end
      end
    end
    if not done then out:insert(el); i = i + 1 end
  end
  if changed then return out end
end

function Str(el)
  -- lead bytes of 4-byte (U+1Fxxx) and 3-byte (U+2xxx, U+FExx) UTF-8 sequences
  if el.text:find("[\xF0\xE2\xEF]") then
    local t = strip_emoji(el.text)
    if t ~= el.text then return pandoc.Str(t) end
  end
end
