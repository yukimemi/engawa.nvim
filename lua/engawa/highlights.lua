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
  EngawaMineBar = "DiagnosticOk",
  EngawaMineMessage = "String",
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

--- Byte ranges of mentions, using Neovim's Unicode-aware keyword classes.
function M.mention_spans(text, offset, spans)
  local pos = 0
  while true do
    local match = vim.fn.matchstrpos(text, [[\k\@<!@\%(\k\|-\)\+]], pos)
    local first, last = match[2], match[3]
    if first < 0 then
      break
    end
    spans[#spans + 1] = { offset + first, offset + last, "EngawaMention" }
    pos = last
  end
  return spans
end

local priorities = {
  EngawaMention = 110,
}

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
          local priority = span[4] or priorities[span[3]] or 100
          api.nvim_buf_set_extmark(buf, M.ns, i - 1, s, { end_col = e, hl_group = span[3], priority = priority })
          if bold[span[3]] then
            api.nvim_buf_set_extmark(buf, M.ns, i - 1, s, {
              end_col = e,
              hl_group = "EngawaBold",
              priority = priority + 1,
            })
          end
        end
      end
    end
  end
end

return M
