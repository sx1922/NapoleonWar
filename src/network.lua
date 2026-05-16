-- 网络模块：负责建立 P2P 连接、收发消息
local socket = require("socket")
local Network = {}

Network.mode = nil          -- "host" 或 "client"
Network.peer = nil          -- 连接成功后保存的 socket 对象
Network.connected = false   -- 是否已建立连接
Network.myName = ""         -- 本机玩家名
Network.remoteName = ""     -- 远程玩家名
Network.myPlayerId = nil    -- 1 或 2，主机是 1，客户端是 2
Network.messageQueue = {}   -- 接收到的消息队列

-- 主机模式：创建服务器
function Network.host(port)
    local server = socket.tcp()
    server:settimeout(0)
    local ok, err = server:bind("*", port)
    if not ok then return false, err end
    ok, err = server:listen(1)
    if not ok then return false, err end
    Network.mode = "host"
    Network.server = server
    Network.myPlayerId = 1
    return true
end

-- 客户端模式：连接到主机
function Network.connect(ip, port)
    local client = socket.tcp()
    client:settimeout(5)   -- 连接超时 5 秒
    local ok, err = client:connect(ip, port)
    if not ok then return false, err end
    client:settimeout(0)
    Network.peer = client
    Network.connected = true
    Network.mode = "client"
    Network.myPlayerId = 2
    -- 连接成功后立即发送自己的名字
    Network.send("HELO " .. Network.myName)
    return true
end

-- 发送一条消息（自动加换行符）
function Network.send(msg)
    if Network.peer then
        Network.peer:send(msg .. "\n")
    end
end

-- 接收消息：需要在主循环中不断调用
function Network.receive()
    -- 主机需要先接受客户端的连接请求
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
    if not Network.peer then return end
    Network.peer:settimeout(0)
    local line, err = Network.peer:receive("*l")
    while line do
        table.insert(Network.messageQueue, line)
        line, err = Network.peer:receive("*l")
    end
end

-- 断开连接并清理资源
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