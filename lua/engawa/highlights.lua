local api = vim.api
local M = {}

M.ns = api.nvim_create_namespace("engawa")

-- Every group is `default = true`, so `:hi` / `nvim_set_hl` overrides made by
-- the user or a colorscheme survive re-application.
local links = {
  EngawaBrand = "Title",
  EngawaScope = "Directory",
  EngawaHeader = "Title",
  EngawaSeparator = "NonText",
  EngawaRoom = "Function",
  EngawaRoomMark = "Special",
  EngawaPolicyLive = "Comment",
  EngawaPolicyRetained = "String",
  EngawaActive = "DiagnosticOk",
  EngawaMuted = "DiagnosticWarn",
  EngawaBlocked = "DiagnosticError",
  EngawaStatus = "DiagnosticInfo",
  EngawaError = "DiagnosticError",
  EngawaHint = "Comment",
  EngawaKey = "Special",
  EngawaMine = "DiagnosticOk",
  EngawaMineMark = "DiagnosticOk",
  EngawaOther = "Identifier",
  EngawaMessage = "Normal",
  EngawaMention = "Constant",
  EngawaTime = "Comment",
  EngawaEmpty = "Comment",
  EngawaGutter = "NonText",
  EngawaSelected = "CursorLine",
  EngawaFloatBorder = "FloatBorder",
  EngawaFloatTitle = "Title",
  EngawaFloat = "NormalFloat",
}

M.authors = {
  "EngawaAuthor1",
  "EngawaAuthor2",
  "EngawaAuthor3",
  "EngawaAuthor4",
  "EngawaAuthor5",
  "EngawaAuthor6",
}
local author_links = { "Function", "String", "Type", "Constant", "Statement", "Special" }
for i, name in ipairs(M.authors) do
  links[name] = author_links[i]
end

function M.apply()
  for name, target in pairs(links) do
    api.nvim_set_hl(0, name, { link = target, default = true })
  end
  -- Non-colour cues that must hold whatever the colorscheme does.
  api.nvim_set_hl(0, "EngawaBold", { bold = true, default = true })
end

local bold = { EngawaBrand = true, EngawaHeader = true, EngawaMention = true, EngawaMineMark = true }

local installed = false
function M.setup()
  M.apply()
  if not installed then
    installed = true
    api.nvim_create_autocmd("ColorScheme", {
      group = api.nvim_create_augroup("EngawaHighlights", { clear = true }),
      callback = M.apply,
    })
  end
end

--- Stable author colour: same key or name always maps to the same group.
function M.author(message)
  local seed = tostring(message.sender_key or message.author or "")
  local h = 5381
  for i = 1, #seed do
    h = (h * 33 + seed:byte(i)) % 4294967296
  end
  return M.authors[h % #M.authors + 1]
end

--- Spans (byte ranges) for hint text such as "i Write   x Withdraw": the
--- leading token of each three-space separated segment is the key.
function M.hint_spans(text, offset, spans)
  spans = spans or {}
  local pos = 1
  while pos <= #text do
    local stop = text:find("   ", pos, true) or (#text + 1)
    local key_end = text:find(" ", pos, true)
    if key_end and key_end < stop then
      spans[#spans + 1] = { offset + pos - 1, offset + key_end - 1, "EngawaKey" }
      spans[#spans + 1] = { offset + key_end, offset + stop - 1, "EngawaHint" }
    else
      spans[#spans + 1] = { offset + pos - 1, offset + stop - 1, "EngawaHint" }
    end
    pos = stop + 3
  end
  return spans
end

--- Byte ranges of `@word` mentions in text.
function M.mention_spans(text, offset, spans)
  local pos = 1
  while true do
    local s, e = text:find("@[%w_%-]+", pos)
    if not s then
      break
    end
    if s == 1 or not text:sub(s - 1, s - 1):match("[%w_]") then
      spans[#spans + 1] = { offset + s - 1, offset + e, "EngawaMention" }
    end
    pos = e + 1
  end
  return spans
end

--- Replace all decorations in buf. `rows[i]` is a list of {col_start, col_end, group} spans.
function M.paint(buf, rows)
  api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)
  local count = api.nvim_buf_line_count(buf)
  for i, spans in pairs(rows) do
    if i <= count then
      local len = #(api.nvim_buf_get_lines(buf, i - 1, i, false)[1] or "")
      for _, span in ipairs(spans) do
        local s, e = math.min(span[1], len), math.min(span[2], len)
        if e > s then
          api.nvim_buf_set_extmark(buf, M.ns, i - 1, s, { end_col = e, hl_group = span[3], priority = 100 })
          if bold[span[3]] then
            api.nvim_buf_set_extmark(buf, M.ns, i - 1, s, { end_col = e, hl_group = "EngawaBold", priority = 101 })
          end
        end
      end
    end
  end
end

return M
