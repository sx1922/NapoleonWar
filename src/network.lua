-- src/network.lua : 安全联机模块（已修复 PING/ACK 序号、心跳、断线检测）
local config = require("src.config")
local socket = require("socket")
local Network = {}

Network.mode = nil          -- "host" 或 "client"
Network.peer = nil
Network.connected = false
Network.myName = ""
Network.remoteName = ""
Network.myPlayerId = nil    -- 1 或 2
Network.messageQueue = {}
Network.players = {}        -- 房间内玩家列表 { [id] = { name, side } }

-- 心跳相关
Network.lastReceiveTime = 0
Network.heartbeatTimer = 0
Network.HEARTBEAT_INTERVAL = 2.0   -- 每2秒发送PING
Network.TIMEOUT = 5.0              -- 5秒无消息断开

-- 消息序号（用于关键消息确认）
Network.sendSeq = 0
Network.recvSeq = 0
Network.pendingAck = {}     -- 等待确认的消息 { seq = { msg, timer, retries } }

---------------------------------------------------------------------
-- 工具：序列化玩家列表
---------------------------------------------------------------------
function Network:serializePlayerList()
    local str = ""
    for id, player in pairs(self.players) do
        str = str .. " " .. id .. " " .. player.name .. " " .. player.side
    end
    return str
end

---------------------------------------------------------------------
-- 发送消息（自动加序号，支持需要确认的消息）
---------------------------------------------------------------------
function Network.send(msg, needAck)
    if not Network.peer then return end
    Network.sendSeq = Network.sendSeq + 1
    local fullMsg = Network.sendSeq .. " " .. msg
    if needAck then
        Network.pendingAck[Network.sendSeq] = {
            msg = fullMsg,
            timer = 0,
            retries = 0
        }
    end
    Network.peer:send(fullMsg .. "\n")
end

---------------------------------------------------------------------
-- 解析接收到的消息（处理 PING/ACK/普通命令）
---------------------------------------------------------------------
function Network.processMessage(line)
    -- 格式: <序号> <命令> <参数...>
    local seq, cmd, rest = line:match("^(%d+)%s+(%S+)%s*(.*)")
    if not seq or not cmd then return end
    seq = tonumber(seq)

    -- 处理 ACK（对方发来的确认）
    if cmd == "ACK" then
        local ackSeq = tonumber(rest)
        Network.pendingAck[ackSeq] = nil   -- 移除已确认的消息
        return
    end

    -- 处理 PING（心跳包，仅更新接收时间）
    if cmd == "PING" then
        Network.lastReceiveTime = love.timer.getTime()
        return
    end

    -- 更新接收序号，确保不处理旧消息
    if seq <= Network.recvSeq then
        -- 已处理过的消息，如果是需要确认的消息，仍然回复 ACK（防止 ACK 丢失导致对方死锁）
        if cmd == "BUY_DONE" or cmd == "END_TURN" or cmd == "SWITCH_PHASE" or cmd == "START_GAME" then
            Network.send("ACK " .. seq, false)
        end
        return
    end
    Network.recvSeq = seq

    -- 对于需要确认的消息，立即回复 ACK
    local ackNeeded = false
    if cmd == "BUY_DONE" or cmd == "END_TURN" or cmd == "SWITCH_PHASE" or cmd == "START_GAME" then
        ackNeeded = true
    end
    if ackNeeded then
        Network.send("ACK " .. seq, false)   -- 使用 send 加序号，保证 ACK 不丢
    end

    -- 将消息放入队列（不含序号）
    table.insert(Network.messageQueue, cmd .. " " .. rest)
end

---------------------------------------------------------------------
-- 主机模式：创建服务器并监听
---------------------------------------------------------------------
function Network.host(port)
    if Network.server then
        Network.server:close()
        Network.server = nil
    end
    local server = socket.tcp()
    server:setoption("reuseaddr", true)
    server:settimeout(0)
    local ok, err = server:bind("*", port)
    if not ok then
        server:close()
        return false, "端口被占用（address already in use），请稍后重试或重启游戏"
    end
    ok, err = server:listen(1)
    if not ok then
        server:close()
        return false, err
    end
    Network.mode = "host"
    Network.server = server
    Network.myPlayerId = 1
    Network.players = { [1] = { name = Network.myName, side = 1 } }
    Network.lastReceiveTime = love.timer.getTime()
    return true
end

---------------------------------------------------------------------
-- 客户端模式：非阻塞连接（修复判定逻辑）
---------------------------------------------------------------------
function Network.connect(ip, port)
    local client = socket.tcp()
    client:settimeout(0)
    local ok, err = client:connect(ip, port)
    if ok then
        Network.peer = client
        Network.connected = true
        Network.mode = "client"
        Network.myPlayerId = 2
        Network.lastReceiveTime = love.timer.getTime()
        Network.send("HELO " .. Network.myName, false)
        return true
    end

    -- 非阻塞连接进行中
    if err == "timeout" or err == "Operation already in progress" then
        local _, writable = socket.select(nil, {client}, 0.1)
        if writable and #writable > 0 then
            -- 检查 socket 是否真的连接成功（使用 getpeername 而非 getsockname）
            local peer_ok, _ = client:getpeername()
            if peer_ok then
                Network.peer = client
                Network.connected = true
                Network.mode = "client"
                Network.myPlayerId = 2
                Network.lastReceiveTime = love.timer.getTime()
                Network.send("HELO " .. Network.myName, false)
                return true
            end
        end
    end

    client:close()
    return false, err or "无法连接到主机"
end

---------------------------------------------------------------------
-- 接收数据 + 心跳检测
---------------------------------------------------------------------
function Network.receive()
    -- 主机接受客户端连接
    if Network.mode == "host" and not Network.connected then
        local client = Network.server:accept()
        if client then
            client:settimeout(0)
            Network.peer = client
            Network.connected = true
            Network.lastReceiveTime = love.timer.getTime()
            Network.send("HELO " .. Network.myName, false)
        end
    end

    if not Network.peer then return end
    Network.peer:settimeout(0)

    -- 读取所有可用行
    local line, err = Network.peer:receive("*l")
    while line do
        Network.lastReceiveTime = love.timer.getTime()
        Network.processMessage(line)
        line, err = Network.peer:receive("*l")
    end

    -- 处理等待确认的消息（超时重发）
    for seq, pend in pairs(Network.pendingAck) do
        pend.timer = pend.timer + love.timer.getDelta()
        if pend.timer > 1.0 then
            pend.timer = 0
            pend.retries = pend.retries + 1
            if pend.retries > 3 then
                Network.pendingAck[seq] = nil
            else
                Network.peer:send(pend.msg .. "\n")
            end
        end
    end

    -- 心跳发送（通过 send 自动加序号）
    Network.heartbeatTimer = Network.heartbeatTimer + love.timer.getDelta()
    if Network.heartbeatTimer > Network.HEARTBEAT_INTERVAL then
        Network.heartbeatTimer = 0
        Network.send("PING", false)   -- 序号+PING，对方会忽略并更新时间
    end

    -- 断线检测
    if love.timer.getTime() - Network.lastReceiveTime > Network.TIMEOUT then
        Network.stop()
        local Menu = require("src.menu")
        Menu.errorMsg = "连接已断开（超时）"
    end
end

---------------------------------------------------------------------
-- 断开连接并清理
---------------------------------------------------------------------
function Network.stop()
    if Network.peer then Network.peer:close(); Network.peer = nil end
    if Network.server then Network.server:close(); Network.server = nil end
    Network.connected = false
    Network.mode = nil
    Network.myPlayerId = nil
    Network.remoteName = ""
    Network.players = {}
    Network.pendingAck = {}
    Network.sendSeq = 0
    Network.recvSeq = 0
end

---------------------------------------------------------------------
-- 房间管理（房主操作）
---------------------------------------------------------------------
function Network.kickPlayer(playerId)
    if Network.mode == "host" and Network.peer then
        Network.send("KICK " .. playerId, false)
        Network.stop()
    end
end

function Network.switchSide()
    if Network.mode == "host" then
        Network.send("SWITCH_SIDE", true)
        if Network.myPlayerId == 1 then Network.myPlayerId = 2
        else Network.myPlayerId = 1 end
        if Network.players then
            for _, p in pairs(Network.players) do
                p.side = p.side == 1 and 2 or 1
            end
        end
    end
end

return Network
