local M = {}

local en = {
  veranda = "Veranda",
  starting = "Starting the local node…",
  searching = "Looking for #%s…",
  live = "Live only · no history",
  retained = "Retained · last 7 days, up to 200 messages",
  current_room = "Current room",
  room_keys = "i Write a message   x Withdraw your message   b Leave   q Close",
  owner_keys = "R Rename room   D Close room",
  messages = "Messages received on this device",
  empty_messages = "No messages received yet.",
  anonymous = "Anonymous",
  me = "You",
  room_list = "Veranda  /  Choose a room by its history policy.",
  veranda_keys = "<Enter> Join   c Create a room   q Close",
  empty_rooms = "No rooms found yet. Press c to create one.",
  active = "Recently active",
  ambiguous = "Several rooms have that name. Use a room ID instead: %s",
  not_found = "Room not found. Check the veranda, exact room name or ID, and connected peers.",
  stale_warning = "The room changed. Copy your draft or press q to discard it; it will not be sent.",
  stale_draft = "Cannot send this draft: you are no longer in its original room.",
  accept = "Confirm",
  newline = "Insert a line break",
  discard = "Discard draft",
  usage = "Usage: :Engawa [veranda] #room-name-or-ID (up to 96 bytes)",
  veranda_name = "Use public or a configured alias for the veranda.",
  missing_config = "Register the veranda's config file in g:engawa_verandas.",
  unreadable_config = "Cannot read the veranda config file. Check g:engawa_verandas.",
  busy = "Finish sending, or submit or discard your draft before navigating.",
  position = "Set g:engawa_position to left, right, or bottom.",
  close_dashboard = "Close the Engawa dashboard",
  join = "Join the selected room",
  history_prompt = "Room history (cannot be changed)",
  create_title = " Room name · Enter to create ",
  create = "Choose a history policy and create a room",
  send_title = " Message · Enter to send / Ctrl-J for a new line ",
  compose = "Write a message",
  leave = "Leave the room and return to the veranda",
  rename_title = " Rename room · Enter to confirm ",
  rename = "Rename your room",
  cancel = "Cancel",
  close = "Close room",
  close_prompt = "Close this room?",
  close_owned = "Close your room",
  retract = "Withdraw your message",
  no_command = "engawa not found. Check PATH or g:engawa_command.",
  no_curl = "curl not found on PATH.",
  handshake_length = "engawa's startup response was too long.",
  bad_handshake = "engawa did not return valid local connection details.",
  exit_hint = " Check that engawa supports --veranda and that your veranda config is valid.",
  exited = "engawa exited (code %d).%s Press q to close, then reopen the dashboard.",
  no_job = "Could not start engawa serve --stdio.",
  disconnected = "Not connected to engawa.",
  no_api = "Could not connect to the local API.",
  http = "Local API: HTTP %s",
  bad_state = "engawa did not return a valid state.",
  curl_failed = "Could not start curl.",
  command = "Open the Engawa dashboard ([veranda] #room-name-or-ID)",
  version = "engawa.nvim requires Neovim >= 0.10",
}

local ja = {
  veranda = "縁側",
  starting = "ローカルノードを起動中…",
  searching = "#%s を探しています…",
  live = "その場だけ · 履歴なし",
  retained = "あとから読める · 直近7日・最大200件",
  current_room = "現在の部屋",
  room_keys = "i 発言を書く   x 自分の発言を取り消す   b 退室   q 閉じる",
  owner_keys = "R 部屋名を変更   D 部屋を閉じる",
  messages = "この端末に届いた発言",
  empty_messages = "まだ発言は届いていません。",
  anonymous = "名無しさん",
  me = "自分",
  room_list = "縁側  /  履歴の設定を見て部屋を選んでください。",
  veranda_keys = "<Enter> 入室   c 部屋を作る   q 閉じる",
  empty_rooms = "まだ部屋は見つかっていません。c で新しく作れます。",
  active = "最近活動あり",
  ambiguous = "同名の部屋があります。部屋名の代わりに #ID を指定してください: %s",
  not_found = "部屋が見つかりませんでした。縁側、正確な部屋名・ID、接続中のピアを確認してください。",
  stale_warning = "部屋が変わりました。下書きは送信せず、コピーするか q で破棄してください。",
  stale_draft = "元の部屋ではないため、この下書きは送信できません。",
  accept = "確定する",
  newline = "改行する",
  discard = "下書きを捨てる",
  usage = "使い方: :Engawa [縁側] #部屋名またはID (96バイト以内)",
  veranda_name = "縁側には public または設定に登録した別名を指定してください。",
  missing_config = "g:engawa_verandas に縁側の設定ファイルを登録してください。",
  unreadable_config = "縁側の設定ファイルを読み取れません。g:engawa_verandas を確認してください。",
  busy = "送信・下書きの確定または破棄が終わってから移動してください。",
  position = "g:engawa_position は left、right、bottom のいずれかを指定してください。",
  close_dashboard = "縁側を閉じる",
  join = "選んだ部屋に入る",
  history_prompt = "部屋の履歴（変更不可）",
  create_title = " 部屋の名前 · Enter 作成 ",
  create = "履歴設定を選んで部屋を作る",
  send_title = " 発言 · Enter 送信 / Ctrl-J 改行 ",
  compose = "発言を書く",
  leave = "退室して縁側に戻る",
  rename_title = " 部屋名を変更 · Enter 確定 ",
  rename = "自分の部屋の名前を変更する",
  cancel = "キャンセル",
  close = "部屋を閉じる",
  close_prompt = "この部屋を閉じますか？",
  close_owned = "自分の部屋を閉じる",
  retract = "自分の発言を取り消す",
  no_command = "engawa が見つかりません。PATH または g:engawa_command を確認してください。",
  no_curl = "curl が PATH に見つかりません。",
  handshake_length = "engawa の起動情報が長すぎます。",
  bad_handshake = "engawa が有効なローカル接続情報を返しませんでした。",
  exit_hint = " --veranda 対応版の engawa と縁側設定を確認してください。",
  exited = "engawa が終了しました (exit %d)。%s q で閉じて開き直してください。",
  no_job = "engawa serve --stdio を起動できませんでした。",
  disconnected = "engawa に接続していません。",
  no_api = "ローカル API に接続できませんでした。",
  http = "ローカル API: HTTP %s",
  bad_state = "engawa が有効な状態を返しませんでした。",
  curl_failed = "curl を起動できませんでした。",
  command = "縁側のダッシュボードを開く ([縁側] #部屋名またはID)",
  version = "engawa.nvim には Neovim 0.10 以上が必要です。",
}

function M.get(language)
  local override = vim.g.engawa_language
  if override ~= nil then
    language = override
  end
  return language == "ja" and ja or en
end

-- Only older nodes need a compatibility translation. Never rewrite a modern
-- node's localized status or run substitutions over arbitrary diagnostics.
local legacy = {
  ["ロビーで参加者を探しています"] = "Looking for participants on the veranda",
  ["公開の縁側に接続しました"] = "Connected to the public veranda",
  ["公開の縁側に接続中（公開ピア探索は利用できません。再試行中）"] = "Connected to the public veranda; retrying public peer discovery",
  ["接続中のピアはいません。公開ピア探索は利用できません。再試行中です（招待で参加できます）"] = "No peers connected. Retrying public peer discovery; you can join by invitation.",
  ["接続中のピアはいません。他の参加者を待っています"] = "No peers connected. Waiting for other participants.",
  ["DHT探索を利用できません（公開ピア探索と招待で参加できます）"] = "DHT discovery unavailable. Use public peer discovery or an invitation.",
  ["招待用リレーに接続"] = "Connected to the invitation relay",
  ["招待用リレーに接続中"] = "Connecting to the invitation relay",
  ["公開ロビーのピアを探索中"] = "Looking for peers on the public veranda",
  ["非公開ロビーのピアを探索中"] = "Looking for peers on the private veranda",
  ["公開ロビーに接続"] = "Connected to the public veranda",
  ["非公開ロビーに接続"] = "Connected to the private veranda",
  ["公開ロビーに接続できません（招待で参加できます）"] = "Cannot connect to the public veranda. You can join by invitation.",
  ["非公開ロビーに接続できません（招待で参加できます）"] = "Cannot connect to the private veranda. You can join by invitation.",
}

function M.status(state, t)
  local status = state.status
  if not status or state.language ~= nil then
    return status
  end
  if legacy[status] then
    return t == ja and status:gsub("公開ロビー", "公開の縁側"):gsub("ロビー", "縁側") or legacy[status]
  end
  local detail = status:match("^招待用リレーに接続できません: (.+)$")
  if detail and t == en then
    return "Cannot connect to the invitation relay: " .. detail
  end
  return status
end

return M
