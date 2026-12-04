local api = vim.api
local i18n = require("engawa.i18n")
local M, current = {}, nil
local bind, bind_rules, bind_prefs, bind_rich

local function private_buffer()
  local buf = api.nvim_create_buf(false, true)
  local bo = vim.bo[buf]
  bo.buftype, bo.bufhidden = "nofile", "wipe"
  bo.swapfile, bo.undofile, bo.modeline = false, false, false
  bo.undolevels = -1
  return buf
end

local function map(buf, mode, key, callback, desc)
  vim.keymap.set(mode, key, callback, { buffer = buf, silent = true, nowait = true, desc = desc })
end

local function policy(t, history)
  return history and t.retained or t.live
end

local function line(text)
  return (text:gsub("%c", " "))
end

local room_lists = { "rooms", "hidden_rooms" }

local function find_room(state, id)
  if id then
    for _, field in ipairs(room_lists) do
      for _, room in ipairs(state[field] or {}) do
        if room.id == id then
          return room
        end
      end
    end
  end
end

local function display_name(room)
  return line(room.alias or room.name)
end

local function render(s)
  if s ~= current then
    return
  end
  local state = s.state
  local t = i18n.get(state and state.language)
  local rules = state and state.room and state.moderation
  local has_rules = type(rules) == "table"
    and type(rules.muted) == "table"
    and type(rules.blocked) == "table"
    and type(rules.words) == "table"
  if has_rules ~= s.has_rules or t ~= s.text then
    if has_rules then
      bind_rules(s, t)
    elseif s.has_rules then
      pcall(api.nvim_buf_del_keymap, s.buf, "n", "m")
      pcall(api.nvim_buf_del_keymap, s.buf, "n", "M")
    end
    s.has_rules = has_rules
  end
  local has_prefs = state ~= nil and type(state.hidden_rooms) == "table"
  if has_prefs and (not s.has_prefs or t ~= s.text) then
    bind_prefs(s, t)
  elseif not has_prefs and s.has_prefs then
    pcall(api.nvim_buf_del_keymap, s.buf, "n", "P")
    pcall(api.nvim_buf_del_keymap, s.buf, "n", "H")
    s.hidden = false
  end
  s.has_prefs = has_prefs
  local has_rich = state ~= nil and state.rich_messages == true and state.room ~= nil
  if has_rich and (not s.has_rich or t ~= s.text) then
    bind_rich(s, t)
  elseif not has_rich and s.has_rich then
    for _, key in ipairs({ "r", "@", "p", "A", "S", "gl" }) do
      pcall(api.nvim_buf_del_keymap, s.buf, "n", key)
    end
  end
  s.has_rich = has_rich
  if t ~= s.text then
    s.text = t
    bind(s, t)
  end
  local room = state and find_room(state, state.room)
  local rows, targets, keys, hl = require("engawa.view").build(s, t, room, has_rules, has_prefs)

  local old = s.rows
  local head, tail = 0, 0
  while head < #old and head < #rows and old[head + 1] == rows[head + 1] do
    head = head + 1
  end
  while tail < #old - head and tail < #rows - head and old[#old - tail] == rows[#rows - tail] do
    tail = tail + 1
  end
  if head < #old or head < #rows then
    local cursors = {}
    for _, win in ipairs(vim.fn.win_findbuf(s.buf)) do
      local pos = api.nvim_win_get_cursor(win)
      local target = s.targets[pos[1]]
      if target and keys[target.key] then
        cursors[win] = { keys[target.key], pos[2] }
      end
    end
    vim.bo[s.buf].modifiable = true
    api.nvim_buf_set_lines(s.buf, head, #old - tail, false, vim.list_slice(rows, head + 1, #rows - tail))
    vim.bo[s.buf].modified, vim.bo[s.buf].modifiable = false, false
    for win, pos in pairs(cursors) do
      if api.nvim_win_get_cursor(win)[1] ~= pos[1] then
        api.nvim_win_set_cursor(win, pos)
      end
    end
  end
  s.rows, s.targets = rows, targets
  require("engawa.highlights").paint(s.buf, hl)
end

local function close_draft(buf)
  if api.nvim_buf_is_valid(buf) then
    if api.nvim_get_current_buf() == buf then
      vim.cmd("stopinsert")
    end
    api.nvim_buf_delete(buf, { force = true })
  end
end

local act

local function join(s, room)
  if room.visibility == "blocked" then
    s.error = s.text.blocked_hint
    render(s)
  elseif s.state.room ~= room.id then
    act(s, "join", { id = room.id })
  end
end

local function navigate(s, state)
  local route = s.route
  local id_only = #route.room == 64 and route.room:match("^%x+$")
  local matches, room = {}, id_only and find_room(state, route.room:lower())
  if not id_only then
    for _, field in ipairs(room_lists) do
      for _, entry in ipairs(state[field] or {}) do
        if entry.name == route.room or entry.alias == route.room then
          matches[#matches + 1] = entry.id
        end
      end
    end
    if #matches > 1 then
      s.route = nil
      s.error = i18n.get(state.language).ambiguous:format(table.concat(matches, ", "))
      return
    end
    -- Names are discovered asynchronously. Confirm the same unique ID on the next poll.
    local id = matches[1]
    if not id or route.candidate ~= id then
      route.candidate = id
      return
    end
    room = find_room(state, id)
  end
  if room then
    s.route = nil
    join(s, room)
  end
end

local function refresh(s)
  if current ~= s then
    return
  end
  if s.route and vim.uv.now() >= s.route.deadline then
    s.route = nil
    s.error = s.text.not_found
    render(s)
  end
  if not s.ready or s.reading or s.writing then
    return
  end
  local epoch = s.epoch
  s.reading = true
  s.client.request("state", nil, function(err, state)
    if current ~= s then
      return
    end
    s.reading = false
    if s.epoch ~= epoch then
      refresh(s)
      return
    end
    local changed = err ~= s.offline or (not err and not vim.deep_equal(s.state, state))
    s.synced, s.offline = not err, err
    if not err then
      if s.state and s.state.room ~= state.room then
        s.hidden = false
        s.epoch = s.epoch + 1
        if s.draft and api.nvim_buf_is_valid(s.draft) then
          s.stale_draft = true
          vim.notify(i18n.get(state.language).stale_warning, vim.log.levels.WARN)
        end
      end
      s.state = state
      if s.route then
        navigate(s, state)
        changed = true
      end
    end
    if changed then
      render(s)
    end
  end)
end

act = function(s, op, data, done)
  if s ~= current or s.route or not s.synced or s.writing then
    return
  end
  s.writing, s.synced, s.epoch, s.error = true, false, s.epoch + 1, nil
  s.client.request(op, data, function(err, result)
    if current ~= s then
      return
    end
    s.writing, s.error = false, err
    if not err and done then
      done(result)
    end
    render(s)
    refresh(s)
  end)
end

local function fit(text, width)
  while vim.fn.strdisplaywidth(text) > width and text ~= "" do
    text = vim.fn.strcharpart(text, 0, vim.fn.strchars(text) - 1)
  end
  return text
end

local function draft(s, title, submit, multiline, initial, completion)
  if current ~= s or s.route then
    return
  end
  if s.draft and api.nvim_buf_is_valid(s.draft) then
    local win = vim.fn.bufwinid(s.draft)
    if win ~= -1 then
      api.nvim_set_current_win(win)
    end
    return
  end
  local buf = private_buffer()
  s.draft = buf
  if initial ~= nil then
    api.nvim_buf_set_lines(buf, 0, -1, false, { initial })
  end
  local function geometry(height)
    local available = math.max(1, vim.o.lines - math.max(1, vim.o.cmdheight) - 2)
    local width = math.max(1, math.min(64, vim.o.columns - 4))
    local minimum = math.min(available, multiline and 4 or 1)
    local maximum = multiline and math.max(minimum, math.floor(available * 0.4)) or minimum
    height = math.max(minimum, math.min(maximum, height))
    return {
      relative = "editor",
      title = { { fit(title, math.max(0, width - 2)), "EngawaFloatTitle" } },
      width = width,
      height = height,
      row = math.max(0, math.floor((available - height) / 2)),
      col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)),
    }
  end
  local config = geometry(1)
  local win = api.nvim_open_win(
    buf,
    true,
    vim.tbl_extend("force", config, {
      style = "minimal",
      border = "rounded",
    })
  )
  vim.wo[win].winhighlight = "NormalFloat:EngawaFloat,FloatBorder:EngawaFloatBorder,FloatTitle:EngawaFloatTitle"
  if multiline then
    vim.wo[win].wrap, vim.wo[win].smoothscroll = true, true
  end
  local function layout()
    if not api.nvim_win_is_valid(win) or not api.nvim_buf_is_valid(buf) then
      return
    end
    local next_config = geometry(config.height)
    if not vim.deep_equal(config, next_config) then
      api.nvim_win_set_config(win, next_config)
      config = next_config
    end
    if multiline then
      next_config = geometry(api.nvim_win_text_height(win, {}).all)
      if not vim.deep_equal(config, next_config) then
        api.nvim_win_set_config(win, next_config)
        config = next_config
      end
    end
  end
  local resize = api.nvim_create_autocmd("VimResized", { callback = layout })
  api.nvim_create_autocmd("BufWipeout", {
    buffer = buf,
    once = true,
    callback = function()
      api.nvim_del_autocmd(resize)
    end,
  })
  if multiline then
    api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP" }, {
      buffer = buf,
      callback = layout,
    })
  end
  layout()
  s.stale_draft = false
  local refresh_mentions
  local function accept()
    if s.stale_draft then
      vim.notify(s.text.stale_draft, vim.log.levels.WARN)
      return
    end
    local text = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), multiline and "\n" or " ")
    if initial ~= nil or text:find("%S") then
      if refresh_mentions then
        refresh_mentions()
      end
      local tick = api.nvim_buf_get_changedtick(buf)
      local function unchanged()
        return api.nvim_buf_is_valid(buf) and api.nvim_buf_get_changedtick(buf) == tick
      end
      submit(text, function()
        if unchanged() then
          close_draft(buf)
        end
      end, unchanged)
    end
  end
  map(buf, multiline and "n" or { "n", "i" }, "<CR>", accept, multiline and s.text.send or s.text.accept)
  if completion then
    refresh_mentions = require("engawa.mentions").attach(buf, completion.messages, completion.keys, s.text)
  elseif multiline then
    map(buf, "i", "<CR>", "<CR>", s.text.newline)
  end
  map(buf, "n", "q", function()
    close_draft(buf)
  end, s.text.discard)
  vim.cmd("startinsert")
end

local function cleanup(s)
  if current ~= s then
    return
  end
  current = nil
  if s.client then
    s.client.close()
  end
  if s.timer then
    vim.fn.timer_stop(s.timer)
  end
  if s.draft then
    -- BufWipeout disallows switching buffers inside its handler.
    vim.schedule(function()
      close_draft(s.draft)
    end)
  end
  api.nvim_del_augroup_by_id(s.group)
end

local splits = { bottom = "botright split", left = "topleft vsplit", right = "botright vsplit" }

local function destination(args, t)
  if type(args) ~= "string" or args:find("%c") then
    return nil, nil, t.usage
  end
  args = vim.trim(args)
  if args == "" then
    return current and current.scope or {}
  end
  local name, room
  if args:sub(1, 1) == "#" then
    room = args:sub(2)
  else
    name, room = args:match("^(%S+)%s+#(.+)$")
  end
  if not room or room == "" or #room > 96 or room:match("^[%s#]") then
    return nil, nil, t.usage
  end
  if name and name:find("[/:\\|]") then
    return nil, nil, t.veranda_name
  end
  if not name then
    return current and current.scope or {}, room
  elseif name == "public" then
    return { name = name }, room
  end
  local verandas = vim.g.engawa_verandas
  local config = type(verandas) == "table" and verandas[name]
  if type(config) ~= "string" or config == "" or config:find("%c") or config:find("://", 1, true) then
    return nil, nil, t.missing_config
  end
  config = vim.fn.fnamemodify(vim.fs.normalize(config), ":p")
  if vim.fn.filereadable(config) ~= 1 then
    return nil, nil, t.unreadable_config
  end
  return { name = name, config = config }, room
end

local function explicit_split(placement)
  if type(placement) ~= "table" then
    return nil
  end
  local mods = { vertical = placement.vertical == true, horizontal = placement.horizontal == true }
  if type(placement.split) == "string" and placement.split ~= "" then
    mods.split = placement.split
  end
  if mods.split or mods.vertical or mods.horizontal then
    return mods
  end
end

function M.open(args, placement)
  local t = i18n.get(current and current.state and current.state.language)
  local scope, room, err = destination(args == nil and "" or args, t)
  if not scope then
    vim.notify(err, vim.log.levels.ERROR)
    return
  end
  local route = room and { room = room, deadline = vim.uv.now() + 10000 }
  local win, previous
  if current then
    win = vim.fn.win_findbuf(current.buf)[1]
    if route and (current.writing or (current.draft and api.nvim_buf_is_valid(current.draft))) then
      vim.notify(t.busy, vim.log.levels.WARN)
      return
    end
    if win then
      api.nvim_set_current_win(win)
    end
    if vim.deep_equal(current.scope, scope) then
      if route and current.client then
        current.epoch = current.epoch + 1
        current.route, current.error = route, nil
        render(current)
        refresh(current)
      end
      return
    end
    previous = current.buf
  end
  if not win then
    local mods = explicit_split(placement)
    if mods then
      api.nvim_cmd({ cmd = "split", mods = mods }, {})
    else
      local position = vim.g.engawa_position
      local split = splits[position == nil and "bottom" or position]
      if not split then
        vim.notify(t.position, vim.log.levels.ERROR)
        return
      end
      vim.cmd(split)
    end
  end
  local buf = private_buffer()
  api.nvim_win_set_buf(0, buf)
  if previous and api.nvim_buf_is_valid(previous) then
    api.nvim_buf_delete(previous, { force = true })
  end
  require("engawa.highlights").setup()
  vim.bo[buf].formatlistpat = [[^  │ ]]
  local wo = vim.wo
  wo.winhighlight = "CursorLine:EngawaSelected"
  wo.number, wo.relativenumber, wo.spell = false, false, false
  wo.wrap, wo.linebreak, wo.breakindent, wo.cursorline = true, true, true, true
  wo.breakindentopt = "list:-1,min:12"
  wo.showbreak = "NONE"
  wo.signcolumn, wo.foldmethod, wo.foldenable = "no", "manual", false
  local s = {
    scope = scope,
    route = route,
    buf = buf,
    rows = { "" },
    targets = {},
    epoch = 0,
    group = api.nvim_create_augroup("EngawaSession", { clear = true }),
  }
  current = s
  api.nvim_create_autocmd("BufWipeout", {
    group = s.group,
    buffer = buf,
    callback = function()
      cleanup(s)
    end,
  })
  api.nvim_create_autocmd("VimLeavePre", {
    group = s.group,
    callback = function()
      cleanup(s)
    end,
  })
  render(s)
  local function failure(err)
    if current == s then
      s.synced, s.ready, s.offline, s.route = false, false, err, nil
      s.fetching = false
      s.client = nil
      if s.timer then
        vim.fn.timer_stop(s.timer)
        s.timer = nil
      end
      render(s)
    end
  end
  local client, err = require("engawa.client").start(scope, function()
    s.ready = true
    vim.schedule(function()
      refresh(s)
    end)
  end, failure)
  s.client = client
  if err then
    failure(err)
  else
    s.timer = vim.fn.timer_start(1500, function()
      refresh(s)
    end, { ["repeat"] = -1 })
  end
end

local function moderation_menu(s, t, sender)
  local room, epoch = s.state.room, s.epoch
  local function active()
    return current == s and s.synced and not s.route and s.has_rules and s.state.room == room
  end
  local function available()
    return active() and s.epoch == epoch and not (s.draft and api.nvim_buf_is_valid(s.draft))
  end
  local function submit(action, value, accepted)
    if active() then
      act(s, "moderate", { room = room, action = action, value = value }, accepted)
    end
  end
  if not available() then
    return
  end
  if sender then
    vim.ui.select({ t.mute, t.block }, { prompt = t.sender_prompt:format(sender) }, function(choice)
      if not available() then
        return
      elseif choice == t.mute then
        submit("mute", sender)
      elseif choice == t.block then
        vim.ui.select({ t.cancel, t.block }, { prompt = t.block_prompt:format(sender) }, function(confirmed)
          if confirmed == t.block and available() then
            submit("block", sender)
          end
        end)
      end
    end)
    return
  end
  local items = { { label = t.add_word } }
  for _, group in ipairs({ "muted", "blocked", "words" }) do
    for _, value in ipairs(s.state.moderation[group]) do
      items[#items + 1] = { group = group, value = value, label = t[group]:format(line(value)) }
    end
  end
  vim.ui.select(items, {
    prompt = t.rules_prompt,
    format_item = function(item)
      return item.label
    end,
  }, function(item)
    if not item or not available() then
      return
    elseif not item.group then
      draft(s, t.word_title, function(word, accepted)
        submit("add_word", word, accepted)
      end, false)
    elseif vim.tbl_contains(s.state.moderation[item.group], item.value) then
      submit(item.group == "words" and "remove_word" or "allow", item.value)
    end
  end)
end

bind_rules = function(s, t)
  map(s.buf, "n", "m", function()
    local target = s.targets[api.nvim_win_get_cursor(0)[1]]
    local key = target and not target.item.mine and target.item.sender_key
    if type(key) == "string" and #key == 64 and key:match("^[0-9a-f]+$") then
      moderation_menu(s, t, key)
    end
  end, t.sender_rules)
  map(s.buf, "n", "M", function()
    moderation_menu(s, t)
  end, t.rules_prompt)
end

bind_prefs = function(s, t)
  map(s.buf, "n", "H", function()
    if s.synced and not s.state.room and not s.route and not (s.draft and api.nvim_buf_is_valid(s.draft)) then
      s.hidden, s.error, s.epoch = not s.hidden, nil, s.epoch + 1
      render(s)
    end
  end, t.toggle_hidden)
  map(s.buf, "n", "P", function()
    local selected = s.state.room
    if not selected then
      local target = s.targets[api.nvim_win_get_cursor(0)[1]]
      selected = target and target.item and target.item.id
    end
    local room = find_room(s.state, selected)
    if not room then
      return
    end
    local epoch = s.epoch
    local function available()
      local entry = find_room(s.state, room.id)
      return s == current
        and s.synced
        and not s.route
        and s.epoch == epoch
        and entry
        and entry.name == room.name
        and entry.alias == room.alias
        and entry.visibility == room.visibility
        and not (s.draft and api.nvim_buf_is_valid(s.draft))
    end
    if not available() then
      return
    end
    local actions = { t.set_alias }
    if room.visibility == "normal" then
      actions[#actions + 1] = t.mute_room
    else
      actions[#actions + 1] = t.show_room
    end
    if room.visibility ~= "blocked" then
      actions[#actions + 1] = t.block_room
    end
    local prompt = t.pref_prompt:format(display_name(room), line(room.name), room.id)
    vim.ui.select(actions, { prompt = prompt }, function(choice)
      if not choice or not available() then
        return
      end
      if choice == t.set_alias then
        draft(s, t.alias_title, function(value, accepted)
          local entry = find_room(s.state, room.id)
          if entry and entry.alias == room.alias and entry.visibility == room.visibility then
            act(s, "room-pref", { id = room.id, action = "alias", value = vim.trim(value) }, accepted)
          else
            vim.notify(t.stale_pref, vim.log.levels.WARN)
          end
        end, false, room.alias or "")
      elseif choice == t.block_room then
        vim.ui.select({ t.cancel, t.block_room }, {
          prompt = t.confirm_block:format(display_name(room)),
        }, function(confirmed)
          if confirmed == t.block_room and available() then
            act(s, "room-pref", { id = room.id, action = "block" })
          end
        end)
      elseif choice == t.show_room or choice == t.mute_room then
        act(s, "room-pref", { id = room.id, action = choice == t.show_room and "show" or "mute" })
      end
    end)
  end, t.personal)
end

local function compose(s, title, rich, allow_empty)
  if not s.synced or not s.state.room then
    return
  end
  local room = s.state.room
  local keys = rich and rich.mentions or {}
  local completion = s.has_rich
      and {
        keys = keys,
        messages = function()
          if
            s == current
            and s.synced
            and s.has_rich
            and not s.stale_draft
            and not s.route
            and s.state.room == room
          then
            return s.state.messages
          end
        end,
      }
    or nil
  draft(s, title, function(text, accepted)
    if s.state.room == room and (not rich and #keys == 0 or s.has_rich) then
      local metadata = rich
      if #keys > 0 then
        metadata = vim.tbl_extend("force", rich or {}, { mentions = keys })
      end
      act(s, "send", { text = text, rich = metadata }, accepted)
    end
  end, true, allow_empty and "" or nil, completion)
end

bind_rich = function(s, t)
  local function available()
    return s == current and s.synced and s.has_rich and not s.route and not s.writing
  end
  local function selected()
    if available() then
      return s.targets[api.nvim_win_get_cursor(0)[1]]
    end
  end
  map(s.buf, "n", "r", function()
    local target = selected()
    if target then
      compose(s, t.reply_title:format(line(target.item.author or t.anonymous)), { reply_to = target.item.id })
    end
  end, t.reply)
  map(s.buf, "n", "@", function()
    local target = selected()
    local key = target and target.item.sender_key
    if type(key) == "string" and #key == 64 and key:match("^[0-9a-f]+$") then
      compose(s, t.mention_title:format(key:sub(1, 12)), { mentions = { key } })
    end
  end, t.mention)
  map(s.buf, "n", "p", function()
    local target = selected()
    if target then
      compose(s, t.repost_title:format(line(target.item.author or t.anonymous)), { repost_of = target.item.id }, true)
    end
  end, t.repost)
  map(s.buf, "n", "A", function()
    if not available() then
      return
    end
    local room = s.state.room
    draft(s, t.image_path, function(path, accepted)
      if not available() or s.state.room ~= room then
        return
      end
      local image = require("engawa.image").load(path)
      if not image then
        vim.notify(t.invalid_image, vim.log.levels.WARN)
        return
      end
      accepted()
      -- Closing the path prompt from Insert mode leaves a pending stopinsert that would
      -- swallow the caption composer's startinsert; open it once that has taken effect.
      vim.schedule(function()
        if available() and s.state.room == room then
          compose(s, t.image_title, { image = image }, true)
        end
      end)
    end, false)
  end, t.attach_image)
  map(s.buf, "n", "S", function()
    local target = selected()
    local image = target and target.item.rich and target.item.rich.image
    if not image then
      return
    end
    local room, id = s.state.room, target.item.id
    draft(s, t.save_path, function(path, accepted, unchanged)
      if available() and s.state.room == room and not s.fetching then
        s.fetching, s.error = true, nil
        render(s)
        s.client.request("image", { id = id }, function(err, result)
          if s ~= current then
            return
          end
          s.fetching = false
          if unchanged() and not s.stale_draft and s.state.room == room then
            if err then
              s.error = err
              vim.notify(err, vim.log.levels.WARN)
            elseif require("engawa.image").save(path, result) then
              accepted()
            else
              vim.notify(t.save_failed, vim.log.levels.WARN)
            end
          end
          render(s)
        end)
      end
    end, false)
  end, t.save_image)
  map(s.buf, "n", "gl", function()
    local target = selected()
    if not target or not target.key:match(":%d+$") then
      return
    end
    local row, col = unpack(api.nvim_win_get_cursor(0))
    local text = s.rows[row]
    local lower, start = text:lower(), 1
    while true do
      local first, last = lower:find("https?://[^%s<>\"'`]+", start)
      if not first then
        return
      end
      local url = text:sub(first, last):gsub("[.,;:!?%)%]%}]+$", "")
      if col + 1 >= first and col + 1 < first + #url then
        vim.ui.open(url)
        return
      end
      start = last + 1
    end
  end, t.open_link)
end

bind = function(s, t)
  local buf = s.buf
  map(buf, "n", "q", function()
    local ok = pcall(api.nvim_win_close, 0, false)
    if not ok then
      api.nvim_buf_delete(buf, { force = true })
    end
  end, t.close_dashboard)
  map(buf, "n", "<CR>", function()
    local target = s.targets[api.nvim_win_get_cursor(0)[1]]
    if target and not s.state.room and s.synced and not s.route then
      join(s, target.item)
    end
  end, t.join)
  map(buf, "n", "c", function()
    if not s.synced or s.state.room or s.hidden then
      return
    end
    local epoch = s.epoch
    vim.ui.select({ false, true }, {
      prompt = t.history_prompt,
      format_item = function(history)
        return policy(t, history)
      end,
    }, function(history)
      if history == nil or current ~= s or s.epoch ~= epoch or s.route or s.state.room or s.hidden then
        return
      end
      draft(s, t.create_title, function(name, accepted)
        if not s.state.room then
          act(s, "rooms", { name = vim.trim(name), history = history }, accepted)
        end
      end, false)
    end)
  end, t.create)
  map(buf, "n", "i", function()
    compose(s, t.send_title)
  end, t.compose)
  map(buf, "n", "b", function()
    if s.state and s.state.room then
      act(s, "leave", vim.empty_dict())
    end
  end, t.leave)
  local function owned_room()
    if s ~= current or not s.synced or s.route then
      return
    end
    local room = find_room(s.state, s.state.room)
    if room and room.owned == true then
      return room.id
    end
  end
  map(buf, "n", "R", function()
    local id = owned_room()
    if id then
      draft(s, t.rename_title, function(name, accepted)
        if owned_room() == id then
          act(s, "rename", { id = id, name = vim.trim(name) }, accepted)
        end
      end, false)
    end
  end, t.rename)
  map(buf, "n", "D", function()
    local id = owned_room()
    local epoch = s.epoch
    if not id or (s.draft and api.nvim_buf_is_valid(s.draft)) then
      return
    end
    vim.ui.select({ t.cancel, t.close }, { prompt = t.close_prompt }, function(choice)
      if
        choice == t.close
        and s.epoch == epoch
        and owned_room() == id
        and not (s.draft and api.nvim_buf_is_valid(s.draft))
      then
        act(s, "close", { id = id })
      end
    end)
  end, t.close_owned)
  map(buf, "n", "x", function()
    local target = s.targets[api.nvim_win_get_cursor(0)[1]]
    if target and s.state.room and target.item.mine and target.item.retractable ~= false then
      act(s, "retract", { id = target.item.id })
    end
  end, t.retract)
end

return M
