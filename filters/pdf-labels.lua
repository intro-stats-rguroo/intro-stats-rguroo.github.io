--[[
pdf-labels.lua — makes labels work in the single-document PDF (Typst only).
Runs before Quarto's own processing (at: pre-ast). The website is untouched.

For the PDF, Quarto combines all chapters into one document. Two things that
are fine on the website (one page per chapter) then break:

  1. Labels used in more than one chapter (e.g. "code-book-class",
     "tbl-Class") would occur twice. Each chapter's copy gets the chapter's
     name appended ("code-book-class--statistical-basics"), and references
     and links to it are updated, including links from other chapters
     ("mean inference.qmd#code-book-x").

  2. Links to boxes (code books, Rguroo steps, solutions) need a target.
     Typst keeps labels only for numbered items, so each box with an id gets
     an invisible marker carrying that label.

Chapters are found by their top-level headings, which appear in the same
order as the chapter files listed in _quarto.yml.
--]]

if not quarto.doc.is_format("typst") then
  return {}
end

local function key_for(path)
  local stem = path:gsub("%%20", " "):gsub("^.*/", ""):gsub("%.%w+$", "")
  return (stem:lower():gsub("[^%w]+", "-"):gsub("^-+", ""):gsub("-+$", ""))
end

local function chapter_files()
  local files = {}
  local f = io.open("_quarto.yml", "r")
  if not f then return files end
  for line in f:lines() do
    local name = line:match("^%s*%-%s*\"?([^\"#]-%.qmd)\"?%s*$")
      or line:match("^%s*%-%s*\"?([^\"#]-%.qmd)\"?%s+#")
    if name then table.insert(files, (name:gsub("%s+$", ""))) end
  end
  f:close()
  return files
end

local FILES = chapter_files()

-- Labels defined in more than one chapter file.
local SHARED = {}
do
  local seen = {}
  for _, file in ipairs(FILES) do
    local f = io.open(file, "r")
    if f then
      local s = f:read("a"); f:close()
      local ids = {}
      for id in s:gmatch("{#([%a][%w%.:_%-]*)") do ids[id] = true end
      for id in s:gmatch("\n%s*#|%s*label:%s*([%w%.:_%-]+)") do ids[id] = true end
      for id in pairs(ids) do seen[id] = (seen[id] or 0) + 1 end
    end
  end
  for id, n in pairs(seen) do if n > 1 then SHARED[id] = true end end
end

local NUMBERED = { "^exm%-", "^fig%-", "^tbl%-", "^sec%-", "^eq%-", "^thm%-", "^lst%-", "^def%-" }
local function numbered(id)
  for _, p in ipairs(NUMBERED) do if id:match(p) then return true end end
  return false
end

local function make_filter(key)
  local function rename(id, k)
    if id and SHARED[id] then return id .. "--" .. (k or key) end
  end
  local function fix_id(el)
    local new = rename(el.identifier)
    if new then el.identifier = new; return el end
  end
  return {
    Span = fix_id, Header = fix_id, Table = fix_id, Figure = fix_id,
    CodeBlock = fix_id, Image = fix_id,

    Div = function(el)
      local new = rename(el.identifier)
      if new then el.identifier = new end
      local id = el.identifier
      -- marker for boxes and other un-numbered divs that links point to
      if id ~= "" and not numbered(id) and id:match("^[%w%-_.:]+$") then
        local pos = (el.content[1] and el.content[1].t == "Header") and 2 or 1
        el.content:insert(pos, pandoc.RawBlock("typst", "#metadata(none) <" .. id .. ">"))
        el.identifier = ""
        return el
      end
      if new then return el end
    end,

    Cite = function(c)
      local changed = false
      for _, cit in ipairs(c.citations) do
        local new = rename(cit.id)
        if new then cit.id = new; changed = true end
      end
      if changed then return c end
    end,

    Link = function(l)
      local file, frag = l.target:match("^(.-)#(.+)$")
      if not frag then return nil end
      local k = (file ~= "") and key_for(file) or nil
      local new = rename(frag, k)
      if new then l.target = file .. "#" .. new; return l end
    end,
  }
end

return {
  {
    Pandoc = function(doc)
      local chapter = 0
      local key = "front"
      local out = pandoc.Blocks({})
      for _, b in ipairs(doc.blocks) do
        if b.t == "Header" and b.level == 1 then
          chapter = chapter + 1
          key = FILES[chapter] and key_for(FILES[chapter]) or ("chapter-" .. chapter)
        end
        local walked = pandoc.Pandoc({ b }):walk(make_filter(key)).blocks
        out:extend(walked)
      end
      doc.blocks = out
      return doc
    end,
  },
}
