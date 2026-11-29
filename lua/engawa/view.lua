local i18n = require("engawa.i18n")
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
        parts[#parts + 1] = { "   " }
      end
      parts[#parts + 1] = { item[1], "EngawaKey" }
      parts[#parts + 1] = { " " }
      parts[#parts + 1] = { item[2], "EngawaHint" }
    end
    put(parts)
  end
  local function rule()
    put({ { "  " .. string.rep("─", 28), "EngawaSeparator" } })
  end
  local function policy_group(history)
    return history and "EngawaPolicyRetained" or "EngawaPolicyLive"
  end
  put({
    { "  " },
    { "engawa", "EngawaBrand" },
    { "  /  ", "EngawaSeparator" },
    { s.scope.name or t.veranda, "EngawaScope" },
  })
  local status_text = line(s.offline or (state and i18n.status(state, t)) or t.starting)
  put({
    { "  " },
    { (s.offline and "✗ " or "● "), s.offline and "EngawaError" or "EngawaActive" },
    { status_text, s.offline and "EngawaError" or "EngawaStatus" },
  })
  if s.error then
    put({ { "  " }, { "! " .. line(s.error), "EngawaError" } })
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
        { "  /  ", "EngawaSeparator" },
        { policy(t, room.history), policy_group(room.history) },
      })
    else
      put({ { "  " }, { t.current_room, "EngawaHeader" } })
    end
    if room and room.alias then
      put({ { "  " }, { t.official:format(line(room.name)), "EngawaHint" } })
    end
    if room and room.visibility == "muted" then
      put({ { "  " }, { "⊘ " .. t.room_muted, "EngawaMuted" } })
    end
    hints(t.room_keys)
    if has_prefs and room then
      hints(t.pref_key)
    end
    if has_rules then
      hints(t.moderation_keys)
    end
    if room and room.owned == true then
      hints(t.owner_keys)
    end
    rule()
    put({ { "  " }, { t.messages, "EngawaHeader" } })
    if #state.messages == 0 then
      put({ { "  " }, { t.empty_messages, "EngawaEmpty" } })
    end
    local gutter = string.rep(" ", vim.fn.strdisplaywidth(t.me))
    for _, message in ipairs(state.messages) do
      local author = line(message.author or t.anonymous)
      local author_group = message.mine and "EngawaMine" or highlights.author(message)
      for i, part in ipairs(vim.split(message.text, "\n", { plain = true })) do
        local parts
        if i == 1 then
          parts = {
            message.mine and { t.me, "EngawaMineMark" } or { gutter },
            { " │ ", "EngawaGutter" },
            { author, author_group },
            { " │ ", "EngawaGutter" },
          }
        else
          parts = { { gutter .. " │ ", "EngawaGutter" } }
        end
        local body = line(part)
        parts[#parts + 1] = { body, "EngawaMessage" }
        put(parts, message, message.id .. ":" .. i, function(spans, text)
          highlights.mention_spans(body, #text - #body, spans)
        end)
      end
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
    rule()
    local rooms = state and (s.hidden and state.hidden_rooms or state.rooms)
    if rooms and #rooms == 0 then
      put({ { "  " }, { s.hidden and t.empty_hidden or t.empty_rooms, "EngawaEmpty" } })
    end
    for _, room in ipairs(rooms or {}) do
      local status, group
      if s.hidden then
        if room.visibility == "blocked" then
          status, group = "✗ " .. t.room_blocked, "EngawaBlocked"
        else
          status, group = "⊘ " .. t.room_muted, "EngawaMuted"
        end
      elseif room.active then
        status, group = "● " .. t.active, "EngawaActive"
      end
      local parts = {
        { "  " },
        { "#", "EngawaRoomMark" },
        { display_name(room), "EngawaRoom" },
        { "  /  ", "EngawaSeparator" },
        { room.history and t.retained_short or t.live_short, policy_group(room.history) },
      }
      if status then
        parts[#parts + 1] = { "  /  ", "EngawaSeparator" }
        parts[#parts + 1] = { status, group }
      end
      put(parts, room, room.id)
    end
  end
  return rows, targets, keys, hl
end

return M
