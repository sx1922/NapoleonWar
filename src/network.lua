-- src/network.lua : 网络模块（修复非阻塞连接，避免界面卡死）
local socket = require("socket")
local Network = {}

-- 连接模式：host（主机）或 client（客户端）
Network.mode = nil
-- 与对方建立的 socket 连接对象
Network.peer = nil
-- 是否已成功建立连接
Network.connected = false
-- 本机玩家名（联机大厅输入）
Network.myName = ""
-- 对方玩家名（通过 HELO 消息获取）
Network.remoteName = ""
-- 自己的玩家ID：主机为 1，客户端为 2
Network.myPlayerId = nil
-- 接收到的消息队列，每帧由 game.lua 处理
Network.messageQueue = {}

---------------------------------------------------------------------
-- 主机模式：创建服务器并监听
-- @param port 监听的端口号
-- @return bool 是否成功, string 错误信息
---------------------------------------------------------------------
function Network.host(port)
    local server = socket.tcp()
    server:setoption("reuseaddr", true)   -- 允许端口重用，避免重启后等待
    server:settimeout(0)                  -- 非阻塞模式

    -- 绑定端口
    local ok, err = server:bind("*", port)
    if not ok then return false, err end

    -- 开始监听，允许 1 个客户端排队
    ok, err = server:listen(1)
    if not ok then return false, err end

    -- 标记为主机，等待客户端连接
    Network.mode = "host"
    Network.server = server
    Network.myPlayerId = 1
    return true
end

---------------------------------------------------------------------
-- 客户端模式：非阻塞连接，快速返回结果（不会卡死界面）
-- 使用 socket.select 做极短等待，然后立即返回错误
-- @param ip   主机的 IP 地址或域名
-- @param port 主机的端口号
-- @return bool 是否成功, string 错误信息
---------------------------------------------------------------------
function Network.connect(ip, port)
    local client = socket.tcp()
    client:settimeout(0)   -- 完全非阻塞模式

    -- 发起连接（非阻塞，立即返回）
    local ok, err = client:connect(ip, port)

    -- 如果立即连接成功
    if ok then
        Network.peer = client
        Network.connected = true
        Network.mode = "client"
        Network.myPlayerId = 2
        Network.send("HELO " .. Network.myName)
        return true
    end

    -- 若未立即连接，但错误为“超时”或“操作进行中”，等待极短时间
    if err == "timeout" or err == "Operation already in progress" then
        -- 使用 socket.select 快速检查 socket 是否可写（连接完成）
        -- 最长只等待 0.1 秒，避免长时间阻塞主线程
        local _, writable = socket.select(nil, {client}, nil, 0.1)
        if writable and writable[1] == client then
            -- 检查 socket 状态，确认是否真的连接成功
            local _, status = client:getsockname()
            if status == nil then
                -- 连接成功
                Network.peer = client
                Network.connected = true
                Network.mode = "client"
                Network.myPlayerId = 2
                Network.send("HELO " .. Network.myName)
                return true
            end
        end
    end

    -- 连接失败（超时或其它错误）
    client:close()
    return false, err or "无法连接到主机，请检查IP和网络"
end

---------------------------------------------------------------------
-- 发送消息（自动追加换行符）
-- @param msg 要发送的字符串
---------------------------------------------------------------------
function Network.send(msg)
    if Network.peer then
        Network.peer:send(msg .. "\n")
    end
end

---------------------------------------------------------------------
-- 接收消息：每帧由 game.lua 调用
-- 主机还会在此过程中接受客户端连接
---------------------------------------------------------------------
function Network.receive()
    -- 主机尚未连接时，尝试接受新的客户端连接
    if Network.mode == "host" and not Network.connected then
        local client = Network.server:accept()
        if client then
            client:settimeout(0)
            Network.peer = client
            Network.connected = true
            -- 发送自己的名字
            Network.send("HELO " .. Network.myName)
        end
    end

    -- 如果没有活跃连接，直接返回
    if not Network.peer then return end

    -- 读取所有可用的行，存入消息队列
    Network.peer:settimeout(0)
    local line, err = Network.peer:receive("*l")
    while line do
        table.insert(Network.messageQueue, line)
        line, err = Network.peer:receive("*l")
    end
end

---------------------------------------------------------------------
-- 断开连接并清理所有资源
---------------------------------------------------------------------
function Network.stop()
    if Network.peer then
        Network.peer:close()
        Network.peer = nil
    end
    if Network.server then
        Network.server:close()
        Network.server = nil
    end
    Network.connected = false
    Network.mode = nil
    Network.myPlayerId = nil
    Network.remoteName = ""
end

return Network