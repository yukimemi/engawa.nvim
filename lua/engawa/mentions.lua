local api = vim.api
local M = {}
local drafts = {}
local max_mentions = 8
local completeopt = "menu,menuone,noselect"

local function participants(messages, anonymous)
  local entries, by_key, names, prefixes = {}, {}, {}, {}
  -- The most recent visible post supplies the name for each posting key.
  for i = #messages, 1, -1 do
    local message = messages[i]
    local key = message.sender_key
    if type(key) == "string" and #key == 64 and key:match("^[0-9a-f]+$") and not by_key[key] then
      local name = vim.trim((message.author or ""):gsub("%c", " "))
      local unnamed = name == ""
      name = unnamed and anonymous or name
      local lower = vim.fn.tolower(name)
      local entry = { key = key, name = name, lower = lower, unnamed = unnamed }
      entries[#entries + 1], by_key[key] = entry, entry
      names[lower] = (names[lower] or 0) + 1
      local prefix = key:sub(1, 12)
      prefixes[prefix] = (prefixes[prefix] or 0) + 1
    end
  end
  for _, entry in ipairs(entries) do
    local prefix = entry.key:sub(1, 12)
    -- In the unlikely event of colliding prefixes, display the whole key.
    entry.prefix = prefixes[prefix] == 1 and prefix or entry.key
    entry.label = entry.name
    if entry.unnamed or names[entry.lower] > 1 then
      entry.label = entry.label .. " (" .. entry.prefix .. ")"
    end
  end
  return entries, by_key
end

local function token()
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local before = api.nvim_get_current_line():sub(1, col)
  local start, query = before:match("()@([^%s@]*)$")
  if start and (start == 1 or before:sub(start - 1, start - 1):match("%s")) then
    return start, query, row
  end
end

function M.complete(findstart, base)
  local draft = drafts[api.nvim_get_current_buf()]
  local messages = draft and draft.messages()
  if findstart == 1 then
    local start = messages and token()
    return start and start - 1 or -3
  end
  if not messages or base:sub(1, 1) ~= "@" then
    return {}
  end
  local query = vim.fn.tolower(base:sub(2))
  local matches = {}
  draft.offered = {}
  for _, entry in ipairs(draft.participants(messages)) do
    if
      (vim.tbl_contains(draft.keys, entry.key) or #draft.keys < max_mentions)
      and (entry.lower:find(query, 1, true) or entry.key:sub(1, #query) == query)
    then
      local item = {
        word = "@" .. entry.label,
        menu = entry.prefix,
        equal = 1,
        dup = 1,
        user_data = "engawa:" .. entry.key,
      }
      draft.offered[item.user_data] = item.word
      matches[#matches + 1] = item
    end
  end
  return { words = matches, refresh = "always" }
end

function M.attach(buf, messages, keys, text)
  local previous_messages, entries, by_key
  local function current_participants(visible)
    if visible ~= previous_messages then
      entries, by_key = participants(visible, text.anonymous)
      previous_messages = visible
    end
    return entries, by_key
  end
  local draft = { messages = messages, keys = keys, participants = current_participants, offered = {} }
  drafts[buf] = draft
  vim.bo[buf].completefunc = "v:lua.require'engawa.mentions'.complete"
  if vim.fn.exists("+autocomplete") == 1 then
    vim.bo[buf].autocomplete = false
  end
  if api.nvim_get_option_info2("completeopt", {}).scope == "buf" then
    vim.bo[buf].completeopt = completeopt
  else
    -- In Neovim 0.10 completeopt is global. Restore it as soon as the
    -- scratch composer stops being the current buffer.
    local saved
    local function enter()
      saved = vim.o.completeopt
      vim.o.completeopt = completeopt
    end
    local function leave()
      if saved and vim.o.completeopt == completeopt then
        vim.o.completeopt = saved
      end
      saved = nil
    end
    enter()
    api.nvim_create_autocmd("BufEnter", { buffer = buf, callback = enter })
    api.nvim_create_autocmd({ "BufLeave", "BufWipeout" }, { buffer = buf, callback = leave })
  end
  local last
  local function signature()
    local start, query, row = token()
    return start and (row .. ":" .. start .. ":" .. query)
  end
  api.nvim_create_autocmd({ "TextChangedI", "CursorMovedI" }, {
    buffer = buf,
    callback = function()
      if not messages() or vim.fn.complete_info({ "mode" }).mode ~= "" then
        return
      end
      local next_token = signature()
      if next_token and next_token ~= last then
        last = next_token
        api.nvim_feedkeys(api.nvim_replace_termcodes("<C-x><C-u>", true, false, true), "in", false)
      else
        last = next_token
      end
    end,
  })
  api.nvim_create_autocmd("CompleteDone", {
    buffer = buf,
    callback = function()
      local item = vim.v.completed_item
      local data = item.user_data
      local visible = messages()
      if vim.v.event.reason == "accept" and visible and type(data) == "string" and draft.offered[data] == item.word then
        local key = data:sub(8)
        local _, current = current_participants(visible)
        if current[key] and #keys < max_mentions and not vim.tbl_contains(keys, key) then
          keys[#keys + 1] = key
        end
      end
      draft.offered = {}
      last = signature()
    end,
  })
  api.nvim_create_autocmd("BufWipeout", {
    buffer = buf,
    callback = function()
      drafts[buf] = nil
    end,
  })
  vim.keymap.set("i", "<CR>", function()
    if vim.fn.pumvisible() == 1 and vim.fn.complete_info({ "selected" }).selected >= 0 then
      return "<C-y>"
    end
    return "<CR>"
  end, { buffer = buf, expr = true, silent = true, desc = text.newline_mention })
end

return M
