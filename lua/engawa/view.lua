local highlights = require("engawa.highlights")
local M = {}

local function policy(t, history)
  return history and t.retained or t.live
end

local function line(text)
  return (text:gsub("%c", " "))
end

local function display_name(room)
  return line(room.alias or room.name)
end

local function same_sender(prev, curr)
  if not prev then
    return false
  end
  if (prev.mine == true) ~= (curr.mine == true) then
    return false
  end
  return curr.sender_key ~= nil and prev.sender_key == curr.sender_key and (prev.author or "") == (curr.author or "")
end

function M.build(s, t, room, has_rules, has_prefs)
  local rows, targets, keys = {}, {}, {}
  local function add(text, target, key)
    rows[#rows + 1] = text
    if target then
      targets[#rows] = { item = target, key = key }
      keys[key] = #rows
    end
  end
  local state = s.state
  local hl = {}
  -- parts: list of { text, group }; returns joined text and byte spans.
  local function compose(parts)
    local out, spans, col = {}, {}, 0
    for _, part in ipairs(parts) do
      out[#out + 1] = part[1]
      if part[2] and #part[1] > 0 then
        spans[#spans + 1] = { col, col + #part[1], part[2] }
      end
      col = col + #part[1]
    end
    return table.concat(out), spans
  end
  local function put(parts, target, key, extra)
    local text, spans = compose(parts)
    add(text, target, key)
    if extra then
      extra(spans, text)
    end
    hl[#rows] = spans
  end
  local function hints(items)
    local parts = { { "  " } }
    for i, item in ipairs(items) do
      if i > 1 then
        parts[#parts + 1] = { " · ", "EngawaSeparator" }
      end
      parts[#parts + 1] = { item[1], "EngawaKey" }
      parts[#parts + 1] = { " " }
      parts[#parts + 1] = { item[2], "EngawaHint" }
    end
    put(parts)
  end
  local function policy_group(history)
    return history and "EngawaPolicyRetained" or "EngawaPolicyLive"
  end
  put({
    { "  " },
    { "engawa", "EngawaBrand" },
    { " · ", "EngawaSeparator" },
    { s.scope.name or t.veranda, "EngawaScope" },
  })
  local status_text = line(s.offline or (state and state.status) or t.starting)
  put({
    { "  " },
    { (s.offline and "✗ " or "● "), s.offline and "EngawaError" or "EngawaActive" },
    { status_text, s.offline and "EngawaError" or "EngawaStatus" },
  })
  if s.error then
    put({ { "  " }, { "! " .. line(s.error), "EngawaError" } })
  end
  if s.fetching then
    put({ { "  " }, { "… " .. t.fetching_image, "EngawaStatus" } })
  end
  if s.route then
    put({ { "  " }, { "… " .. t.searching:format(s.route.room), "EngawaStatus" } })
  end
  add("")
  if state and state.room then
    if room then
      put({
        { "  " },
        { "#", "EngawaRoomMark" },
        { display_name(room), "EngawaRoom" },
      })
      put({
        { "    " },
        { policy(t, room.history), policy_group(room.history) },
      })
    else
      put({ { "  " }, { t.current_room, "EngawaHeader" } })
    end
    if room and room.alias then
      put({ { "    " }, { t.official:format(line(room.name)), "EngawaHint" } })
    end
    if room and room.visibility == "muted" then
      put({ { "    " }, { "⊘ " .. t.room_muted, "EngawaMuted" } })
    end
    hints(t.room_keys)
    if state.rich_messages == true then
      hints(t.rich_keys)
    end
    local extra = {}
    if has_prefs and room then
      vim.list_extend(extra, t.pref_key)
    end
    if has_rules then
      vim.list_extend(extra, t.moderation_keys)
    end
    if room and room.owned == true then
      vim.list_extend(extra, t.owner_keys)
    end
    if #extra > 0 then
      hints(extra)
    end
    add("")
    put({ { "  " }, { t.messages, "EngawaHeader" } })
    if #state.messages == 0 then
      put({ { "  " }, { t.empty_messages, "EngawaEmpty" } })
    end
    local self_prefix = "  │ "
    local other_prefix = string.rep(" ", vim.fn.strdisplaywidth(self_prefix))
    local prev
    local visible = {}
    if state.rich_messages == true then
      for _, message in ipairs(state.messages) do
        visible[message.id] = message
      end
    end
    local function reference(id)
      local original = visible[id]
      if not original then
        return t.unavailable_message
      end
      local snippet = vim.fn.strcharpart(line(original.text), 0, 64)
      return line(original.author or t.anonymous)
        .. " · #"
        .. id:sub(1, 8)
        .. (snippet ~= "" and " · " .. snippet or "")
    end
    for _, message in ipairs(state.messages) do
      add("")
      if not same_sender(prev, message) then
        local author = line(message.author or t.anonymous)
        if message.mine then
          put({
            { "  " },
            { "│", "EngawaMineBar" },
            { " " },
            { t.me, "EngawaMineMark" },
            { " · ", "EngawaSeparator" },
            { author, "EngawaMine" },
          }, message, message.id .. ":author")
        else
          put({
            { "  " },
            { author, highlights.author(message) },
          }, message, message.id .. ":author")
        end
      else
        keys[message.id .. ":author"] = #rows + 1
      end
      local body_group = message.mine and "EngawaMineMessage" or "EngawaMessage"
      local rich = message.rich
      if rich or message.mentioned then
        local function detail(label, key, group)
          local parts = message.mine and { { "  " }, { "│", "EngawaMineBar" }, { " " } } or { { other_prefix } }
          parts[#parts + 1] = { label, group or "EngawaHint" }
          put(parts, message, message.id .. ":" .. key)
        end
        if rich then
          if rich.reply_to then
            detail(t.reply_ref:format(reference(rich.reply_to)), "reply")
          end
          if rich.repost_of then
            detail(t.repost_ref:format(reference(rich.repost_of)), "repost")
          end
          if rich.mentions and #rich.mentions > 0 then
            local keys = {}
            for _, key in ipairs(rich.mentions) do
              keys[#keys + 1] = key:sub(1, 12)
            end
            detail(t.mention_ref:format(table.concat(keys, ", ")), "mentions", "EngawaMention")
          end
          if rich.image then
            detail(t.image_ref:format(rich.image.mime, rich.image.size), "image")
          end
        end
        if message.mentioned then
          detail(t.mentioned_you, "mentioned", "EngawaMention")
        end
      end
      for i, part in ipairs(vim.split(message.text, "\n", { plain = true })) do
        local body = line(part)
        local parts
        if message.mine then
          if body == "" then
            parts = { { "  " }, { "│", "EngawaMineBar" } }
          else
            parts = { { "  " }, { "│", "EngawaMineBar" }, { " " }, { body, body_group } }
          end
        else
          if body == "" then
            parts = {}
          else
            parts = { { other_prefix }, { body, body_group } }
          end
        end
        put(parts, message, message.id .. ":" .. i, function(spans, text)
          if body ~= "" then
            highlights.mention_spans(body, #text - #body, spans)
          end
        end)
      end
      prev = message
    end
  else
    put({ { "  " }, { s.hidden and t.hidden_rooms or t.room_list, "EngawaHeader" } })
    hints(s.hidden and t.hidden_keys or t.veranda_keys)
    if has_prefs then
      local items = vim.list_extend({}, t.pref_key)
      if not s.hidden then
        vim.list_extend(items, t.hidden_key)
      end
      hints(items)
    end
    add("")
    local rooms = state and (s.hidden and state.hidden_rooms or state.rooms)
    if rooms then
      if #rooms == 0 then
        put({ { "  " }, { s.hidden and t.empty_hidden or t.empty_rooms, "EngawaEmpty" } })
      end
    end
    for idx, entry in ipairs(rooms or {}) do
      if idx > 1 then
        add("")
      end
      local status, group
      if s.hidden then
        if entry.visibility == "blocked" then
          status, group = "✗ " .. t.room_blocked, "EngawaBlocked"
        else
          status, group = "⊘ " .. t.room_muted, "EngawaMuted"
        end
      elseif entry.active then
        status, group = "● " .. t.active, "EngawaActive"
      end
      put({
        { "  " },
        { "#", "EngawaRoomMark" },
        { display_name(entry), "EngawaRoom" },
      }, entry, entry.id)
      local detail = {
        { "    " },
        { entry.history and t.retained_short or t.live_short, policy_group(entry.history) },
      }
      if status then
        detail[#detail + 1] = { " · ", "EngawaSeparator" }
        detail[#detail + 1] = { status, group }
      end
      put(detail, entry, entry.id .. ":detail")
    end
  end
  return rows, targets, keys, hl
end

return M
