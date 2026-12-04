-- src/network.lua : 联机模块（局域网对战 + 房间/聊天/准备/延迟测量/配置持久化）
local config = require("src.config")
local socket = require("socket")
local Network = {}

Network.mode = nil
Network.peer = nil
Network.server = nil
Network.connected = false
Network.myName = ""
Network.remoteName = ""
Network.myPlayerId = nil
Network.players = {}
Network.messageQueue = {}
Network.recvBuffer = ""
Network.state = "idle"

-- 心跳
Network.lastRx = 0
Network.heartbeat = 0
Network.HB_INT = 3.0
Network.TO = 10.0

-- 消息可靠性
Network.seq = 0
Network.rseq = 0
Network.pendAck = {}
Network.outbox = {}
Network.ACK_WAIT = 1.5
Network.ACK_RETRY = 4
Network.connectElapsed = 0
Network.CONNECT_TIMEOUT = 8.0

-- 协议与安全上限（v2：握手携带协议版本；异常超长/过快堆积直接断线，避免内存被撑爆）
Network.PROTOCOL = 2
Network.remoteProtocol = nil
Network.HANDSHAKE_TIMEOUT = 8.0
Network.handshakeElapsed = 0
Network.MAX_LINE = 65536
Network.MAX_OUTBOX = 256
Network.CHAT_MAX = 200

-- 重连
Network.retries = 0
Network.MAX_RETRY = 3
Network.RECONNECT_MAX = 3          -- 自动重连次数上限
Network.RECONNECT_DELAY = 2.0      -- 每次重连间隔（秒）
Network.reconnecting = false       -- 客户端正在自动重连
Network.reconnectCount = 0
Network.reconnectTimer = 0
Network.userStopped = false        -- 玩家主动退出（不触发自动重连）
Network.sessionToken = nil         -- 客户端持有的房间令牌（重连凭证）
Network.clientToken = nil          -- 房主为客户端分配的令牌
Network.DEFAULT_PORT = 26000       -- 默认端口（避开 Windows 常见保留端口段）
Network.lastIP = ""
Network.lastPort = Network.DEFAULT_PORT

-- 房间信息同步
Network.modSignature = nil         -- 本机"影响对局"的模组签名
Network.peerSignature = nil        -- 对方模组签名
Network.modMismatch = false        -- 双方模组不一致（房主禁止开局）
Network.modChecked = false         -- 是否已完成一次签名交换
Network.lobbyMapChoice = nil       -- 房间内显示的地图标识
Network.lobbyMapName = nil         -- 房间内显示的地图名称
Network.pendingMap = nil           -- 客户端收到的地图网格（开局时应用）
Network.pendingMapChoice = nil
Network.pendingMapName = nil
Network.pendingDeploy = nil        -- 客户端收到的部署区 { [1]={x1,x2}, [2]={x1,x2} }
Network.testLatency = nil          -- 最近一次连接测试耗时（毫秒）

-- 统计（联机诊断面板）
Network.stats = { sent = 0, recv = 0, retries = 0, acks = 0, drops = 0 }

-- 房间 / 聊天 / 延迟
Network.ping = 0
Network.pingTimer = 0
Network.ready = {}              -- [playerId] = true/false
Network.gameStarted = false
Network.handshakeComplete = false
Network.chatLog = {}            -- { {name=, text=, me=bool, system=bool} }
Network.chatInput = ""
Network.chatOpen = false

-- 最近一次失败的稳定错误码与原始信息（用于展示与反馈）
Network.lastErrCode = nil
Network.lastErrDetail = nil

-- 将 socket 错误映射为稳定错误码（便于用户反馈与排查）
local function failCode(err)
  local e = tostring(err or ""):lower()
  if e == "" or e == "nil" then return "E_UNKNOWN" end
  if e:find("refused") then return "E_CONN_REFUSED" end
  if e:find("timeout") or e:find("timed out") then return "E_TIMEOUT" end
  if e:find("no route") then return "E_NO_ROUTE" end
  if e:find("unreachable") then return "E_UNREACHABLE" end
  if e:find("in use") or e:find("address already") then return "E_PORT_BUSY" end
  if e:find("permission denied") or e:find("access denied") then return "E_NO_PERMISSION" end
  if e:find("already in progress") then return "E_PENDING" end
  if e:find("closed") then return "E_CONN_LOST" end
  return "E_UNKNOWN"
end

local function recordFail(detail)
  Network.lastErrCode = failCode(detail)
  Network.lastErrDetail = tostring(detail or "")
  return Network.lastErrCode
end

-- 组装带错误码的提示文本（供界面直接展示）
function Network.failText(prefix, detail)
  local code = recordFail(detail)
  local d = tostring(detail or "")
  return prefix .. "[" .. code .. "] " .. (d == "" and code or d)
end

local function encodeField(value)
  return tostring(value or ""):gsub("([^%w%-%._~])", function(c)
    return string.format("%%%02X", string.byte(c))
  end)
end

local function decodeField(value)
  return tostring(value or ""):gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end)
end

Network.encodeField = encodeField
Network.decodeField = decodeField

-- 非阻塞 socket 可能只接受一部分数据；把剩余内容留到下一帧继续发送。
local function flushSend()
  if not Network.peer or not Network.connected then return false end
  while #Network.outbox > 0 do
    local item = Network.outbox[1]
    local start = item.offset or 1
    local sent, err, partial = Network.peer:send(item.data, start)

    if sent == true then
      table.remove(Network.outbox, 1)
    elseif type(sent) == "number" then
      if sent <= 0 then return true end
      item.offset = start + sent
      if item.offset > #item.data then table.remove(Network.outbox, 1) end
    elseif err == "timeout" or err == "wantwrite" then
      -- LuaSocket 在 timeout 时通过第三个返回值报告已写入字节数。
      local written = tonumber(partial) or 0
      if written > 0 then
        item.offset = start + written
        if item.offset > #item.data then table.remove(Network.outbox, 1) end
      end
      return true
    else
      Network:onDrop("send")
      return false
    end
  end
  return true
end

-- ========== 发送 ==========

function Network.send(msg, needAck)
  if not Network.peer or not Network.connected then return false end
  -- 背压保护：对端长时间不读数据时，队列会无限增长；超过阈值直接判掉线。
  if #Network.outbox >= Network.MAX_OUTBOX then
    Network:onDrop("backpressure")
    return false
  end
  Network.seq = Network.seq + 1
  local full = Network.seq .. " " .. msg
  if needAck then
    full = full .. " _c=1"
    Network.pendAck[Network.seq] = { msg = full .. "\n", t = 0, n = 0 }
  end
  Network.outbox[#Network.outbox + 1] = { data = full .. "\n", offset = 1 }
  Network.stats.sent = (Network.stats.sent or 0) + 1
  return flushSend()
end

-- 统一构造 HELO（v2 携带协议版本；客户端重连时附带房间令牌）
function Network:sendHello()
  if not Network.connected then return false end
  local msg = "HELO " .. Network.PROTOCOL .. " " .. encodeField(Network.myName)
  if self.mode == "client" and self.sessionToken and self.sessionToken ~= "" then
    msg = msg .. " " .. encodeField(self.sessionToken)
  end
  return self.send(msg, false)
end

-- ========== 聊天 ==========

function Network:trimChat()
  if #self.chatLog > 50 then
    for i = 1, #self.chatLog - 50 do table.remove(self.chatLog, 1) end
  end
end

function Network:addSystem(msg)
  table.insert(self.chatLog, { name = "", text = tostring(msg), system = true })
  self:trimChat()
end

-- 按 UTF-8 字符边界截断，避免中文被截成半个字节
local function truncateUtf8(text, maxChars)
  if #text <= maxChars then return text end
  local i = maxChars
  while i > 0 do
    local b = text:byte(i + 1)
    if not b or b < 0x80 or b >= 0xC0 then break end
    i = i - 1
  end
  return text:sub(1, i)
end

function Network.sendChat(text)
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then return end
  text = truncateUtf8(text, Network.CHAT_MAX)
  Network.send("CHAT " .. encodeField(text), false)
  table.insert(Network.chatLog, { name = Network.myName, text = text, me = true })
  Network:trimChat()
end

function Network.setReady(ready)
  if not Network.connected or not Network.handshakeComplete or not Network.myPlayerId then return false end
  Network.ready[Network.myPlayerId] = ready
  Network.send("READY " .. (Network.myPlayerId or 2) .. " " .. (ready and "1" or "0"), false)
  return true
end

-- ========== 接收解析 ==========

local ackCmds = { BUY_DONE = true, END_TURN = true, SWITCH_PHASE = true, START_GAME = true, GAME_SETTINGS = true }

function Network.processMessage(line)
  if not line or #line > Network.MAX_LINE then
    Network:onDrop("overflow")
    return
  end
  local seq, cmd, rest = line:match("^(%d+)%s+(%S+)%s*(.*)")
  if not seq or not cmd then return end
  seq = tonumber(seq)

  if cmd == "ACK" then
    local a = tonumber(rest:match("^(%d+)"))
    if a and Network.pendAck[a] then
      Network.pendAck[a] = nil
      Network.stats.acks = (Network.stats.acks or 0) + 1
    end
    return
  end

  local crit = rest:find("_c=1") or ackCmds[cmd]

  if seq <= Network.rseq then
    if crit then Network.send("ACK " .. seq, false) end
    return
  end
  Network.rseq = seq
  Network.stats.recv = (Network.stats.recv or 0) + 1

  -- 心跳也占用序号：先推进 rseq，再单独处理，避免后续消息被误判为乱序。
  if cmd == "PING" then Network.lastRx = love.timer.getTime(); return end

  if crit then Network.send("ACK " .. seq, false) end

  -- 净化消息（去掉内部标记参数）
  local clean = rest:gsub("%s*_c=%d+%s*", " "):gsub("^%s+", ""):gsub("%s+$", "")
  table.insert(Network.messageQueue, cmd .. " " .. clean)
end

-- ========== 主机 ==========

function Network.host(port)
  Network:reset()
  port = tonumber(port) or Network.DEFAULT_PORT
  local srv = socket.tcp()
  srv:setoption("reuseaddr", true)
  srv:settimeout(0)
  local ok, err = srv:bind("0.0.0.0", port)
  if not ok then
    srv:close()
    local code = recordFail(err)
    local msg
    if code == "E_PORT_BUSY" then
      msg = config.useChinese and "端口被占用，请换一个端口" or "Port already in use; try another port"
    elseif code == "E_NO_PERMISSION" then
      msg = config.useChinese and "没有权限监听该端口（可尝试 1024 以上端口）"
          or "No permission to listen on this port (try a port above 1024)"
    else
      msg = tostring(err or code)
    end
    return false, "[" .. code .. "] " .. msg
  end
  ok, err = srv:listen(1)
  if not ok then
    srv:close()
    recordFail(err)
    return false, "[" .. Network.lastErrCode .. "] " .. tostring(err)
  end
  Network.server = srv
  Network.mode = "host"
  Network.myPlayerId = 1
  Network.lastPort = port
  Network.players = { [1] = { name = Network.myName, side = 1, host = true } }
  Network.chatLog = {}
  Network.lastRx = love.timer.getTime()
  Network.state = "hosting"
  Network.userStopped = false
  Network.handshakeElapsed = 0
  Network:addSystem(config.useChinese and "房间已创建，等待玩家加入..." or "Room created, waiting for players...")
  return true
end

-- ========== 客户端连接 ==========

-- IPv4 校验：只接受数字地址（如 192.168.1.10）。
-- 主机名会触发 LuaSocket 的阻塞式 DNS 解析，卡住主线程（窗口「未响应」），因此直接拒绝。
function Network.isIPAddress(ip)
  ip = tostring(ip or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local a, b, c, d = ip:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
  if not a then return false end
  for _, v in ipairs({ a, b, c, d }) do
    local n = tonumber(v)
    if not n or n < 0 or n > 255 then return false end
  end
  return true
end

function Network.connect(ip, port)
  Network:reset()
  port = tonumber(port) or Network.DEFAULT_PORT
  ip = tostring(ip or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if ip:lower() == "localhost" then ip = "127.0.0.1" end
  if not Network.isIPAddress(ip) then
    recordFail("IP 地址格式无效")
    return false, config.useChinese and "IP 地址格式无效（示例：192.168.1.10；本机测试可填 localhost）"
                                or "Invalid IP address (e.g. 192.168.1.10; use localhost for local testing)"
  end
  local cli = socket.tcp()
  cli:settimeout(0)
  Network.mode = "client"
  Network.myPlayerId = 2
  Network.players = { [2] = { name = Network.myName, side = 2 } }
  Network.chatLog = {}
  Network.userStopped = false
  Network.handshakeElapsed = 0
  Network.reconnecting = false
  Network.reconnectCount = 0
  Network.reconnectTimer = 0
  Network.sessionToken = nil
  local ok, err = cli:connect(ip, port)
  if ok then
    Network.peer = cli
    Network.connected = true
    Network.lastRx = love.timer.getTime()
    Network.state = "connected"
    Network.lastIP = ip; Network.lastPort = port
    Network:sendHello()
    Network:addSystem(config.useChinese and "已连接服务器" or "Connected to server")
    return true
  end
  if err == "timeout" or err == "Operation already in progress" then
    Network.lastIP = ip; Network.lastPort = port
    Network.connectElapsed = 0
    Network.state = "connecting"
    Network.peer = cli
    return true
  end
  cli:close()
  local code = recordFail(err)
  return false, "[" .. code .. "] " .. tostring(err)
end

-- ========== 接收循环 ==========

function Network.receive(dt)
  dt = tonumber(dt) or 0
  Network.pollTest(dt)

  -- 自动重连：等待间隔到达后发起下一次连接
  if Network.state == "reconnect_wait" then
    Network:beginReconnect(dt)
  end
  if Network.state == "idle" then return end

  -- 主机接受客户端
  if Network.mode == "host" and Network.server then
    local cli = Network.server:accept()
    if cli then
      if Network.connected then
        -- 房间已有对手：礼貌拒绝第二个连接，避免旧客户端占用监听队列
        pcall(function()
          cli:settimeout(0.15)
          cli:send("1 BUSY " .. Network.PROTOCOL .. "\n")
        end)
        pcall(cli.close, cli)
      else
        cli:settimeout(0)
        Network.peer = cli
        Network.connected = true
        Network.state = "connected"
        Network.handshakeComplete = false
        Network.handshakeElapsed = 0
        Network.lastRx = love.timer.getTime()
        Network:sendHello()
      end
    end
  end

  -- 非阻塞连接完成
  if Network.state == "connecting" and Network.peer then
    Network.connectElapsed = Network.connectElapsed + dt
    local _, w = socket.select(nil, { Network.peer }, 0)
    if w and #w > 0 then
      local peer = Network.peer:getpeername()
      if peer then
        Network.connected = true
        Network.state = "connected"
        Network.connectElapsed = 0
        Network.handshakeComplete = false
        Network.handshakeElapsed = 0
        Network.lastRx = love.timer.getTime()
        Network:sendHello()
      else
        Network:onDrop("refuse"); return
      end
    elseif Network.connectElapsed >= Network.CONNECT_TIMEOUT then
      Network:onDrop("timeout"); return
    end
  end

  if not Network.peer or not Network.connected then return end
  if not flushSend() then return end
  Network.peer:settimeout(0)

  -- 握手超时：连上后迟迟收不到对方 HELO（版本不一致 / 非本游戏端口 / 半开连接）
  if not Network.handshakeComplete then
    Network.handshakeElapsed = Network.handshakeElapsed + dt
    if Network.handshakeElapsed > Network.HANDSHAKE_TIMEOUT then
      Network:onDrop("handshake"); return
    end
  else
    Network.handshakeElapsed = 0
  end

  -- 读数据
  local line, err, partial = Network.peer:receive("*l", Network.recvBuffer)
  Network.recvBuffer = ""
  while line do
    Network.lastRx = love.timer.getTime()
    Network.processMessage(line)
    -- 处理 LEAVE/KICK 时，消息处理器可能已经关闭当前 socket。
    -- 不要在下一次循环中继续对 nil 调用 receive。
    if not Network.peer or not Network.connected then return end
    line, err, partial = Network.peer:receive("*l")
  end

  if partial and #partial > 0 then
    if #partial > Network.MAX_LINE then
      Network:onDrop("overflow"); return
    end
    Network.recvBuffer = partial
  end

  if err and err ~= "timeout" and err ~= "wantread" then
    Network:onDrop("read"); return
  end

  -- ACK 重试
  for s, p in pairs(Network.pendAck) do
    p.t = p.t + dt
    if p.t > Network.ACK_WAIT then
      p.t = 0; p.n = p.n + 1
      if p.n > Network.ACK_RETRY then
        Network.pendAck[s] = nil
        Network:onDrop("ack_timeout"); return
      else
        Network.stats.retries = (Network.stats.retries or 0) + 1
        Network.outbox[#Network.outbox + 1] = { data = p.msg, offset = 1 }
      end
    end
  end

  if not flushSend() then return end

  -- 心跳
  Network.heartbeat = Network.heartbeat + dt
  if Network.heartbeat > Network.HB_INT then
    Network.heartbeat = 0
    Network.send("PING", false)
  end

  -- 延迟测量（双向 PING_ECHO / PONG）
  Network.pingTimer = Network.pingTimer + dt
  if Network.pingTimer > 2 then
    Network.pingTimer = 0
    Network.send("PING_ECHO " .. love.timer.getTime(), false)
  end

  -- 超时
  if love.timer.getTime() - Network.lastRx > Network.TO then
    Network:onDrop("timeout")
  end
end

-- 客户端自动重连：按间隔重试，成功后重新发送带令牌的 HELO。
function Network:beginReconnect(dt)
  self.reconnectTimer = (self.reconnectTimer or 0) + (dt or 0)
  if self.reconnectTimer < self.RECONNECT_DELAY then return end
  self.reconnectTimer = 0

  if self.reconnectCount >= self.RECONNECT_MAX or self.lastIP == "" then
    self:finishReconnectFail()
    return
  end
  self.reconnectCount = self.reconnectCount + 1

  local s = socket.tcp()
  s:settimeout(0)
  local ok, err = s:connect(self.lastIP, self.lastPort)
  if ok then
    self.peer = s
    self.connected = true
    self.state = "connected"
    self.handshakeComplete = false
    self.handshakeElapsed = 0
    self.lastRx = love.timer.getTime()
    self:sendHello()
    self:addSystem(string.format(
      config.useChinese and "正在重连 (%d/%d)..." or "Reconnecting (%d/%d)...",
      self.reconnectCount, self.RECONNECT_MAX))
    return
  end
  if err == "timeout" or err == "Operation already in progress" then
    self.peer = s
    self.state = "connecting"
    self.connectElapsed = 0
    self:addSystem(string.format(
      config.useChinese and "正在重连 (%d/%d)..." or "Reconnecting (%d/%d)...",
      self.reconnectCount, self.RECONNECT_MAX))
    return
  end
  pcall(s.close, s)
  -- 本轮失败：保持 reconnect_wait，下一帧继续等待间隔后重试
  self.state = "reconnect_wait"
  if self.reconnectCount >= self.RECONNECT_MAX then
    self:finishReconnectFail()
  end
end

function Network:finishReconnectFail()
  self.reconnecting = false
  self.reconnectCount = 0
  self.state = "idle"
  self.mode = nil
  self.connected = false
  if self.peer then pcall(self.peer.close, self.peer); self.peer = nil end
  if self.server then pcall(self.server.close, self.server); self.server = nil end
  self.lastErrCode = "E_RECONNECT_FAIL"
  self.lastErrDetail = "reconnect failed"
  self:addSystem(config.useChinese and "自动重连失败，已返回主菜单" or "Reconnect failed")
  local Menu = require("src.menu")
  Menu.errorMsg = config.useChinese
    and ("自动重连失败 [E_RECONNECT_FAIL] 请确认房主仍在房间内")
    or "Auto-reconnect failed [E_RECONNECT_FAIL]"
  Menu.inRoom = false
end

-- 握手完成 / 重连成功后调用：清理重连计数并提示
function Network:markReconnected()
  if not self.reconnecting then return end
  self.reconnecting = false
  self.reconnectCount = 0
  self.reconnectTimer = 0
  self:addSystem(config.useChinese and "重连成功，已恢复对局" or "Reconnected; game restored")
end

-- ========== 断线 ==========

function Network:onDrop(reason)
  local wasHost = Network.mode == "host"
  local wasClient = Network.mode == "client"
  local st = config.currentState
  local keepRoom = wasHost and
      (st == config.GameState.NET_LOBBY or
       st == config.GameState.NET_WAIT or
       st == config.GameState.NET_PLAY)

  Network.connected = false
  Network.ping = 0
  if Network.peer then pcall(Network.peer.close, Network.peer); Network.peer = nil end
  Network.stats.drops = (Network.stats.drops or 0) + 1

  -- 每条 TCP 连接都从独立的序号空间开始，避免房主接入新客户端后
  -- 将新客户端从 1 开始的消息误判为旧消息。
  Network.recvBuffer = ""
  Network.messageQueue = {}
  Network.outbox = {}
  Network.pendAck = {}
  Network.seq = 0
  Network.rseq = 0
  Network.heartbeat = 0
  Network.pingTimer = 0
  Network.connectElapsed = 0
  Network.handshakeElapsed = 0
  Network.modChecked = false
  -- 重连过程中本轮尝试又失败：保留房间信息，等待下一轮自动重连。
  if Network.reconnecting and wasClient then
    Network.state = "reconnect_wait"
    Network.reconnectTimer = 0
    return
  end

  -- 房主：保留监听 socket 与房间，等待对手重连（大厅 / 等待 / 对局中均适用）。
  if keepRoom and Network.server then
    Network.state = "hosting"
    Network.remoteName = ""
    Network.ready = {}
    Network.handshakeComplete = false
    -- 未开局时允许新玩家加入（作废旧令牌）；开局后保留令牌用于断线重连。
    if not Network.gameStarted then Network.clientToken = nil end
    -- 对局中断线时保留 gameStarted 与客户端令牌，重连后据此下发状态快照。
    local hostSlot = Network.myPlayerId == 2 and 2 or 1
    Network.players = {
      [hostSlot] = { name = Network.myName, side = hostSlot, host = true }
    }
    Network:addSystem(config.useChinese and "对方已断开，等待重新连接..." or "Opponent disconnected; waiting to reconnect...")
    return
  end

  -- 客户端：非主动退出时自动重连（最多 RECONNECT_MAX 次）
  local noRetry = (reason == "kicked" or reason == "left" or reason == "protocol" or Network.userStopped)
  if wasClient and not noRetry and Network.lastIP ~= "" then
    Network.state = "reconnect_wait"
    Network.reconnecting = true
    Network.reconnectCount = 0
    Network.reconnectTimer = 0
    Network.handshakeComplete = false
    Network:addSystem(config.useChinese and "连接中断，正在自动重连..." or "Connection lost; auto-reconnecting...")
    return
  end

  if Network.server then pcall(Network.server.close, Network.server); Network.server = nil end
  Network.state = "idle"
  Network.mode = nil
  Network.myPlayerId = nil
  Network.remoteName = ""
  Network.players = {}
  Network.ready = {}
  Network.gameStarted = false
  Network.handshakeComplete = false
  Network.reconnecting = false
  Network.reconnectCount = 0
  Network:addSystem(config.useChinese and "连接已断开" or "Connection lost")

  local code
  if reason == "timeout" then code = "E_TIMEOUT"
  elseif reason == "refuse" then code = "E_CONN_REFUSED"
  elseif reason == "send" then code = "E_SEND_FAIL"
  elseif reason == "ack_timeout" then code = "E_NO_RESPONSE"
  elseif reason == "read" then code = "E_CONN_LOST"
  elseif reason == "handshake" then code = "E_HANDSHAKE"
  elseif reason == "overflow" then code = "E_OVERFLOW"
  elseif reason == "backpressure" then code = "E_BACKPRESSURE"
  elseif reason == "protocol" then code = "E_PROTOCOL"
  else code = "E_UNKNOWN" end
  Network.lastErrCode = code
  Network.lastErrDetail = tostring(reason or "")

  local Menu = require("src.menu")
  if reason == "timeout" then
    Menu.errorMsg = config.useChinese and ("连接超时 [" .. code .. "] (timeout)") or ("Connection timed out [" .. code .. "]")
  elseif reason == "refuse" then
    Menu.errorMsg = config.useChinese and ("连接被拒绝 [" .. code .. "] (refused)") or ("Connection refused [" .. code .. "]")
  elseif reason == "handshake" then
    Menu.errorMsg = config.useChinese
      and ("握手超时 [E_HANDSHAKE] 对方未响应，请确认双方游戏版本一致")
      or "Handshake timed out [E_HANDSHAKE]; make sure both sides run the same version"
  elseif reason == "protocol" then
    Menu.errorMsg = config.useChinese
      and ("协议版本不一致 [E_PROTOCOL] 请使用相同版本的游戏")
      or "Protocol mismatch [E_PROTOCOL]; use the same game version"
  elseif reason == "overflow" or reason == "backpressure" then
    Menu.errorMsg = config.useChinese
      and ("数据量异常 [" .. code .. "] 连接已重置")
      or ("Protocol data overflow [" .. code .. "] connection reset")
  else
    Menu.errorMsg = config.useChinese and ("连接已断开 [" .. code .. "]") or ("Connection lost [" .. code .. "]")
  end
  Menu.inRoom = false
end

-- ========== 清理 ==========

function Network.stop()
  Network.userStopped = true
  Network:reset()
end

function Network:reset()
  Network.state = "idle"
  Network.mode = nil
  Network.connected = false
  Network.myPlayerId = nil
  Network.remoteName = ""
  Network.players = {}
  Network.messageQueue = {}
  Network.outbox = {}
  Network.recvBuffer = ""
  Network.pendAck = {}
  Network.seq = 0
  Network.rseq = 0
  Network.heartbeat = 0
  Network.pingTimer = 0
  Network.ping = 0
  Network.connectElapsed = 0
  Network.retries = 0
  Network.lastIP = ""
  Network.ready = {}
  Network.handshakeComplete = false
  Network.gameStarted = false
  Network.chatLog = {}
  Network.handshakeElapsed = 0
  Network.remoteProtocol = nil
  Network.reconnecting = false
  Network.reconnectCount = 0
  Network.reconnectTimer = 0
  Network.sessionToken = nil
  Network.clientToken = nil
  Network.peerSignature = nil
  Network.modMismatch = false
  Network.modChecked = false
  Network.lobbyMapChoice = nil
  Network.lobbyMapName = nil
  Network.pendingMap = nil
  Network.pendingMapChoice = nil
  Network.pendingMapName = nil
  Network.pendingDeploy = nil
  Network.stats = { sent = 0, recv = 0, retries = 0, acks = 0, drops = 0 }
  if Network.testing then
    pcall(Network.testing.sock.close, Network.testing.sock)
    Network.testing = nil
  end
  Network.testDone = nil
  Network.testResult = nil
  Network.testErr = nil
  Network.testLatency = nil
  if Network.peer then pcall(Network.peer.close, Network.peer); Network.peer = nil end
  if Network.server then pcall(Network.server.close, Network.server); Network.server = nil end
end

-- 只断开当前对等端，保留房主监听 socket 和房间身份。
-- 新连接必须从新的消息序号空间开始，否则对方的首条 seq=1 会被丢弃。
function Network:clearPeer()
  if self.peer then pcall(self.peer.close, self.peer); self.peer = nil end
  self.connected = false
  self.recvBuffer = ""
  self.messageQueue = {}
  self.outbox = {}
  self.pendAck = {}
  self.seq = 0
  self.rseq = 0
  self.heartbeat = 0
  self.pingTimer = 0
  self.connectElapsed = 0
  self.handshakeElapsed = 0
  self.ping = 0
  self.remoteName = ""
  self.ready = {}
  self.handshakeComplete = false
  self.gameStarted = false
  self.reconnecting = false
  self.reconnectCount = 0
  self.modChecked = false
  -- 主动踢人 / 对方主动离开：作废令牌，防止旧客户端凭令牌直接重连。
  self.clientToken = nil
  self.sessionToken = nil
  if self.mode == "host" and self.server then
    self.state = "hosting"
    local hostSlot = self.myPlayerId == 2 and 2 or 1
    self.players = {
      [hostSlot] = { name = self.myName, side = hostSlot, host = true }
    }
  else
    self.state = "idle"
    self.mode = nil
    self.myPlayerId = nil
    self.players = {}
    self.gameStarted = false
    self.handshakeComplete = false
  end
end

-- 只关闭当前连接但保留房间与客户端令牌（用于拒绝已开局房间的新连接）
function Network:dropPeerKeepRoom()
  if self.peer then pcall(self.peer.close, self.peer); self.peer = nil end
  self.connected = false
  self.recvBuffer = ""
  self.messageQueue = {}
  self.outbox = {}
  self.pendAck = {}
  self.seq = 0
  self.rseq = 0
  self.heartbeat = 0
  self.pingTimer = 0
  self.connectElapsed = 0
  self.handshakeElapsed = 0
  self.ping = 0
  self.remoteName = ""
  self.handshakeComplete = false
  if self.mode == "host" and self.server then
    self.state = "hosting"
  else
    self.state = "idle"
  end
end

-- ========== 玩家列表 ==========

function Network:serializePlayerList()
  local parts = {}
  for id = 1, 2 do
    local p = self.players[id]
    if p then
      parts[#parts+1] = id .. "|" .. encodeField(p.name) .. "|" .. p.side .. "|" .. (p.host and 1 or 0)
    end
  end
  return table.concat(parts, ",")
end

function Network:getPeerPlayerId()
  return self.myPlayerId == 1 and 2 or 1
end

-- ========== 房主操作 ==========

function Network.kickPlayer(playerId)
  if Network.mode == "host" and Network.peer then
    if playerId == Network.myPlayerId then return end
    Network.send("KICK " .. tostring(playerId), false)
    -- 踢出客户端，但保留房主监听 socket 和房间状态。
    Network:clearPeer()
  end
end

function Network.switchSide()
  if Network.mode ~= "host" then return end
  -- 先在房主端翻转
  if Network.myPlayerId == 1 then Network.myPlayerId = 2
  else Network.myPlayerId = 1 end
  if Network.players[1] and Network.players[2] then
    Network.players[1], Network.players[2] = Network.players[2], Network.players[1]
    Network.players[1].side = 1
    Network.players[2].side = 2
  else
    for _, p in pairs(Network.players) do p.side = p.side == 1 and 2 or 1 end
  end
  Network.ready = {}
  -- 发送包含完整玩家列表的 SWITCH_SIDE，客户端直接应用，避免后续 PLAYER_LIST 覆盖
  Network.send("SWITCH_SIDE " .. Network:serializePlayerList(), true)
  Network:addSystem(config.useChinese and "阵营已交换，准备状态已重置" or "Sides swapped, ready state reset")
end

-- ========== 配置持久化（玩家名/IP/端口/最近连接） ==========

function Network.saveProfile(name, ip, port, history)
  -- 只保存合法 IPv4，避免把端口等误输入持久化成「IP」后再次触发 DNS 卡顿
  local safeIP = Network.isIPAddress(ip) and tostring(ip) or ""
  local lines = { name or "Player", safeIP, tostring(port or Network.DEFAULT_PORT) }
  if history and #history > 0 then lines[4] = table.concat(history, "|") end
  return pcall(love.filesystem.write, "net_profile.txt", table.concat(lines, "\n"))
end

function Network.loadProfile()
  local name, ip, port, hist = "Player", "", Network.DEFAULT_PORT, {}
  local ok, data = pcall(love.filesystem.read, "net_profile.txt")
  if ok and data then
    local parts = {}
    for line in data:gmatch("[^\n]+") do parts[#parts + 1] = line end
    if parts[1] and parts[1] ~= "" then name = parts[1] end
    if parts[2] and Network.isIPAddress(parts[2]) then ip = parts[2] end
    if parts[3] and tonumber(parts[3]) then port = tonumber(parts[3]) end
    if parts[4] then
      for h in parts[4]:gmatch("[^|]+") do
        if #hist < 5 then table.insert(hist, h) end
      end
    end
  end
  return { name = name, ip = ip, port = port, history = hist }
end

-- 从 start 开始寻找可监听的端口（跳过 Windows 保留端口 / 已占用端口）
function Network.findFreePort(start, tries)
  start = tonumber(start) or Network.DEFAULT_PORT
  tries = tonumber(tries) or 20
  for i = 0, tries - 1 do
    local p = start + i
    if p > 65535 then p = p - 65535 end
    local s = socket.tcp()
    s:setoption("reuseaddr", true)
    s:settimeout(0)
    local ok = s:bind("0.0.0.0", p)
    local listenOk = false
    if ok then listenOk = s:listen(1) and true or false end
    pcall(s.close, s)
    if listenOk then return p end
  end
  return nil
end

-- 连接测试（异步非阻塞：发起探测后由 receive 轮询完成，不卡 UI）
Network.testing = nil          -- { sock =, t = } 进行中的探测
Network.testDone = nil         -- 结果是否已出炉
Network.testResult = nil       -- true/false
Network.testErr = nil          -- 失败原因

function Network.testConnection(ip, port)
  ip = tostring(ip or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if ip == "" then return false, "IP为空" end
  if ip:lower() == "localhost" then ip = "127.0.0.1" end
  if not Network.isIPAddress(ip) then return false, "IP 地址格式无效" end
  if Network.testing then pcall(Network.testing.sock.close, Network.testing.sock); Network.testing = nil end
  Network.testDone = nil
  Network.testResult = nil
  Network.testErr = nil
  Network.testLatency = nil
  local ok, s = pcall(socket.tcp)
  if not ok then return false, "socket 不可用" end
  s:settimeout(0)
  local startedAt = love.timer.getTime()
  local ok2, err = s:connect(ip, tonumber(port) or Network.DEFAULT_PORT)
  if ok2 then
    pcall(s.close, s)
    Network.testResult = true
    Network.testDone = true
    Network.testLatency = math.max(1, math.floor((love.timer.getTime() - startedAt) * 1000))
    return true
  end
  if err == "timeout" or err == "Operation already in progress" then
    Network.testing = { sock = s, t = 0, start = startedAt }
    return nil  -- 进行中，结果稍后由 pollTest 给出
  end
  pcall(s.close, s)
  Network.testResult = false
  Network.testDone = true
  recordFail(err)
  return false, "[" .. Network.lastErrCode .. "] " .. tostring(err)
end

-- 每帧轮询异步探测结果（在 receive 中调用）
function Network.pollTest(dt)
  if not Network.testing then return end
  Network.testing.t = Network.testing.t + (dt or 0)
  local _, w = socket.select(nil, { Network.testing.sock }, 0)
  if w and #w > 0 then
    local connected = Network.testing.sock:getpeername()
    local err
    if not connected then
      local _, e = Network.testing.sock:getpeername()
      err = tostring(e or "连接失败")
    end
    local startedAt = Network.testing.start or love.timer.getTime()
    pcall(Network.testing.sock.close, Network.testing.sock)
    Network.testing = nil
    Network.testResult = connected and true or false
    Network.testErr = err
    if connected then
      Network.testLatency = math.max(1, math.floor((love.timer.getTime() - startedAt) * 1000))
    else
      recordFail(err)
    end
    Network.testDone = true
  elseif Network.testing.t > 3 then
    pcall(Network.testing.sock.close, Network.testing.sock)
    Network.testing = nil
    Network.testResult = false
    Network.testErr = "超时"
    recordFail("timeout")
    Network.testDone = true
  end
end

-- 主动中止当前连接（协议不兼容等不可重试错误）
function Network:abort(reason)
  self:onDrop(reason or "protocol")
end

function Network:isReconnecting()
  return self.reconnecting == true
end

-- 联机诊断信息（房间面板 / 问题反馈用）
function Network:diagnostics()
  return {
    state = self.state or "idle",
    connected = self.connected and true or false,
    mode = self.mode,
    protocol = self.PROTOCOL,
    remoteProtocol = self.remoteProtocol,
    ping = self.ping or 0,
    retries = self.reconnectCount or 0,
    reconnecting = self.reconnecting and true or false,
    sent = self.stats and self.stats.sent or 0,
    recv = self.stats and self.stats.recv or 0,
    acked = self.stats and self.stats.acks or 0,
    drops = self.stats and self.stats.drops or 0,
    lastErrCode = self.lastErrCode,
    modMismatch = self.modMismatch and true or false,
    mapChoice = self.lobbyMapChoice,
  }
end

return Network
