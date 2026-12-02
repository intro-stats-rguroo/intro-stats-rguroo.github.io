--[[
pdf-rguroo-outputs.lua — PDF (Typst) only; runs at pre-ast.

On the website, Rguroo outputs are separate HTML pages embedded with
<iframe src="Rguroo_html_output/...">. A PDF cannot embed web pages, so this
filter reads each output's HTML file and inserts its content (tables, notes
and graphs, with their alt text) in place of the iframe. The result is real,
accessible tables in the PDF instead of a blank box.
--]]

if not quarto.doc.is_format("typst") then
  return {}
end

local function read_file(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("a"); f:close(); return s
end

local function rguroo_output(src)
  src = src:gsub("%%20", " ")
  local dir = src:match("^(.*)/[^/]*$") or "."
  local html = read_file(src)
  if not html then
    quarto.log.warning("pdf-rguroo-outputs.lua: Rguroo output not found: " .. src)
    return nil
  end
  local doc = pandoc.read(html, "html")
  doc = doc:walk({
    -- headings inside an output would clutter the book outline
    Header = function(h) return pandoc.Para({ pandoc.Strong(h.content) }) end,
    Image = function(img)
      if not img.src:match("^%a+:") and not img.src:match("^/") then
        img.src = dir .. "/" .. img.src
      end
      return img
    end,
    -- drop the output page's own wrapper attributes (tabindex, classes)
    Div = function(d) return d.content end,
  })
  return doc.blocks
end

-- The iframe arrives as inline raw HTML ("<iframe src=...>") inside a
-- paragraph, usually wrapped in <div class="rg-iframe-wrapper">.
local function iframe_src(blocks)
  local src
  pandoc.Blocks(blocks):walk({
    RawInline = function(r)
      if r.format:match("html") then
        src = src or r.text:match('<iframe[^>]-src=["\']([^"\']+)["\']')
      end
    end,
    RawBlock = function(r)
      if r.format:match("html") then
        src = src or r.text:match('<iframe[^>]-src=["\']([^"\']+)["\']')
      end
    end,
  })
  return src
end

local function replace(blocks)
  local src = iframe_src(blocks)
  if src and src:match("Rguroo_html_output") then
    return rguroo_output(src) or {}
  end
end

return {
  {
    Div = function(d)
      if d.classes:includes("rg-iframe-wrapper") then return replace(d.content) end
    end,
    Para = function(p) return replace({ p }) end,
    RawBlock = function(r) return replace({ r }) end,
  },
}
