-- src/input.lua : 输入处理（适配现代化UI布局）
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local Combat = require("src.combat")
local Move = require("src.move")
local AI = require("src.ai")
local UI = require("src.ui")
local Audio = require("src.audio")
local network = _G.network
local Input = {}

-- 无效操作反馈：错误音 + 面板底部提示
local rejectText = {
  busy        = { zh = "请等待单位移动完成", en = "Wait for movement" },
  range       = { zh = "超出射程，无法攻击", en = "Out of range" },
  river       = { zh = "河流中无法远程射击", en = "Cannot shoot from river" },
  building    = { zh = "火炮无法攻击建筑内单位", en = "Artillery cannot hit inside buildings" },
  los         = { zh = "视线被阻挡，无法攻击", en = "Line of sight blocked" },
  nodmg       = { zh = "距离过远，无伤害", en = "Too far, no damage" },
  no_attacker = { zh = "无法发起攻击", en = "Cannot attack" },
}
local function reject(game, reason)
  Audio.play("error")
  local t = rejectText[reason]
  game.logText = t and t[config.useChinese and "zh" or "en"]
      or (config.useChinese and "无效操作" or "Invalid action")
end

-- 攻击结算执行（本地点击与确认框确认后共用；联机消息在此发送）
local function executeAttack(game, attacker, target)
  local adjacent = math.abs(attacker.x - target.x) + math.abs(attacker.y - target.y) == 1
  if not adjacent then
    Combat.performAttack(attacker, target, game.units)
    game:triggerAttackHook(attacker, target, true)
    if network.connected then
      network.send(string.format("ATTACK %d %d", attacker.id, target.id), false)
    end
  else
    local coopIds = {}
    for _, u in ipairs(game.units) do
      if u.owner == game.currentPlayer and not u.hasAttacked
          and math.abs(u.x - target.x) + math.abs(u.y - target.y) == 1 then
        table.insert(coopIds, u.id)
      end
    end
    Combat.cooperativeAttack(attacker, target, game.units, game.currentPlayer)
    game:triggerAttackHook(attacker, target, false)
    if network.connected and #coopIds > 0 then
      network.send("COOP_ATTACK " .. target.id .. " " .. table.concat(coopIds, " "), false)
    end
  end

  game:cleanupDead()
  game.selectedUnit = nil
  game.movableTiles = {}
  local winner = game:checkVictory()
  if winner then
    game:setGameOver(winner)
  end
end

-- 结束回合执行（直接结束与确认框确认后共用）
local function doEndTurn(game)
  game:switchPlayer()
  if not network.connected then config:setState(config.GameState.TURN) end
  if network.connected then network.send("END_TURN", true) end
  local winner = game:checkVictory()
  if winner then
    game:setGameOver(winner)
  end
end

-- 攻击确认框文案（数值来自与实战共用的只读测算 Combat.resolveAttack）
local function attackDialogLines(attacker, target, plan)
  local an = config.useChinese and attacker.def.nameCN or attacker.def.nameEN
  local tn = config.useChinese and target.def.nameCN or target.def.nameEN
  local lines = { an .. " → " .. tn }
  if plan.ranged then
    lines[#lines + 1] = string.format(config.useChinese and "预计伤害 %d（无反击）" or "Damage %d (no counter)", plan.dmg)
  else
    lines[#lines + 1] = string.format(config.useChinese and "预计伤害 %d · 反击 %d" or "Damage %d · Counter %d", plan.dmg, plan.counter)
    if plan.coop and #plan.coop > 1 then
      lines[#lines + 1] = string.format(config.useChinese and "协同攻击 ×%d" or "Coop attack x%d", #plan.coop)
    end
  end
  local remain = target.hp - plan.dmg
  if remain <= 0 then
    lines[#lines + 1] = config.useChinese and "目标将被击溃" or "Target will be destroyed"
  else
    lines[#lines + 1] = string.format("HP %d → %d", target.hp, remain)
    if not plan.ranged and plan.counter >= attacker.hp then
      lines[#lines + 1] = config.useChinese and "⚠ 我方单位可能阵亡" or "Warning: your unit may die"
    end
  end
  return lines
end

local function screenToTile(mx, my)
  -- 相机逆变换（单一来源：config 的 camZoom/camX/camY，与 ui.lua 绘制端一致），
  -- 再扣除地图左边距得到逻辑格（绘制端同样以 mapOffsetX/Y 为格阵起点）
  local dx, dy = config:screenToMap(mx / config.SCALE, my / config.SCALE)
  return math.floor((dx - (config.mapOffsetX or 0)) / 40) + 1,
         math.floor((dy - (config.mapOffsetY or 0)) / 40) + 1
end

function Input.mousepressed(game, mx, my, button)
  if button ~= 1 then return end
  local dx, dy = mx / config.SCALE, my / config.SCALE

  -- 右侧面板点击
  if dx > 800 then
    Input.handleUI(game, dx, dy)
    return
  end

  -- 触屏缩放控件（Phase 3）：仅触屏模式存在；命中即消费，不落到地图格
  local zoomId = UI.hitZoomButton(dx, dy)
  if zoomId then
    if UI.zoomButtonEnabled(zoomId) then
      local cx, cy = config.CAM_VIEW_W / 2, config.CAM_VIEW_H / 2
      if zoomId == "zoom_in" then
        config:zoomAround(cx, cy, 4 / 3)
      elseif zoomId == "zoom_out" then
        config:zoomAround(cx, cy, 3 / 4)
      else
        config:resetCamera()
      end
      Audio.play("click")
    else
      Audio.play("error")
    end
    return
  end

  local gx, gy = screenToTile(mx, my)
  if gx < 1 or gx > config.MAP_W or gy < 1 or gy > config.MAP_H then
    reject(game)
    return
  end
  local clicked = game:getUnitAt(gx, gy)

  -- 购买阶段
  if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
    if game.selectedDef then
      if not Map.isStartZone(gx, gy, game.currentPlayer) then
        reject(game)
      elseif not game:buyUnit(game.selectedDef, gx, gy) then
        reject(game)
      end
      game.selectedDef = nil
    elseif clicked and clicked.owner == game.currentPlayer then
      game.selectedUnit = clicked
    elseif clicked then
      reject(game)
    end
    return
  end

  -- 回合阶段
  if game.state == config.GameState.TURN then
    if game.winner then return end
    -- 动画进行中禁止操作
    if #game.moveAnimations > 0 then
      reject(game, "busy")
      return
    end
    if clicked and clicked.owner == game.currentPlayer then
      if clicked:canMove() then
        game.selectedUnit = clicked
        game.movableTiles, game.moveCosts = Move.calcMovableTiles(clicked, game.units, game.turnPhase, game.currentPlayer)
      elseif not clicked.hasAttacked then
        game.selectedUnit = clicked
        game.movableTiles = {}
      else
        -- 本单位本回合已行动完毕
        reject(game)
      end
    elseif game.selectedUnit then
      if game.selectedUnit.owner == game.currentPlayer then
        if game.movableTiles[gy] and game.movableTiles[gy][gx] then
          local cost = game.moveCosts[gy][gx]
          if game:requestMove(game.selectedUnit, gx, gy, cost) then
            if network.connected then
              network.send(string.format("MOVE %d %d %d %d", game.selectedUnit.id, gx, gy, cost), false)
            end
            game.selectedUnit = nil
            game.movableTiles = {}
          end
        elseif clicked and clicked.owner ~= game.currentPlayer and not game.selectedUnit.hasAttacked then
          local attacker = game.selectedUnit
          local plan = Combat.resolveAttack(attacker, clicked, game.units, game.currentPlayer)
          if not plan.ok then
            -- 无法攻击：给出原因反馈，保留选中以便换目标
            reject(game, plan.reason)
          elseif config.confirmAttack then
            game:openConfirm({
              kind = "attack",
              title = config.useChinese and "攻击确认" or "Confirm Attack",
              lines = attackDialogLines(attacker, clicked, plan),
              onConfirm = function() executeAttack(game, attacker, clicked) end,
            })
          else
            executeAttack(game, attacker, clicked)
          end
        elseif clicked and clicked.owner ~= game.currentPlayer then
          -- 选中单位本回合已攻击
          reject(game)
        else
          -- 点击不可达地面
          reject(game)
        end
      end
    elseif clicked then
      -- 未选中单位时点击敌方单位
      reject(game)
    else
      -- 未选中单位时点击空地
      reject(game)
    end
  end
end

function Input.handleUI(game, dx, dy)
  local buttons = UI.getPanelButtons(game)

  -- 购买阶段
  if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
    for _, btn in ipairs(buttons) do
      if dx >= btn.x and dx <= btn.x + btn.w and dy >= btn.y and dy <= btn.y + btn.h then
        if btn.name:match("^unit_") then
          local key = btn.name:match("^unit_(.+)$")
          if key then
            game.selectedDef = key
            Audio.play("click")
          end
          return
        elseif btn.name == "finish" then
          Audio.play("click")
          -- 战役：敌军为预设部署，玩家购买完成即直接进入回合阶段
          if config.campaignMode then
            local mine = 0
            for _, u in ipairs(game.units) do
              if u.owner == 1 then mine = mine + 1 end
            end
            if mine == 0 then
              Audio.play("error")
              game.logText = config.useChinese and "请至少部署一支单位" or "Deploy at least one unit"
              return
            end
            game.state = config.GameState.TURN
            game.currentPlayer = 1
            game.turnPhase = config.TurnPhase.MOVE
            game.selectedUnit = nil
            game.selectedDef = nil
            game.logText = config.useChinese and "玩家1 回合，移动阶段" or "Player 1 turn, Move phase"
            config:setState(config.GameState.TURN)
            return
          end
          if game.state == config.GameState.BUY_P1 then
            game.state = config.GameState.BUY_P2
            game.currentPlayer = 2
            game.selectedUnit = nil
            game.selectedDef = nil
            game.logText = config.useChinese and "玩家2 购买阶段" or "Player 2 Buy Phase"
            if not network.connected then config:setState(config.GameState.BUY_P2) end
            if config.isBotGame then
              AI.buy(game)
              game.state = config.GameState.TURN
              game.currentPlayer = 1
              game.turnPhase = config.TurnPhase.MOVE
              game.logText = config.useChinese and "玩家1 回合，移动阶段" or "Player 1 turn, Move phase"
              config:setState(config.GameState.TURN)
            end
            if network.connected then network.send("BUY_DONE", true) end
          else
            game.state = config.GameState.TURN
            game.currentPlayer = 1
            game.turnPhase = config.TurnPhase.MOVE
            game.selectedUnit = nil
            game.selectedDef = nil
            game.logText = config.useChinese and "玩家1 回合，移动阶段" or "Player 1 turn, Move phase"
            if not network.connected then config:setState(config.GameState.TURN) end
            if network.connected then network.send("BUY_DONE", true) end
          end
          return
        end
      end
    end
    return
  end

  -- 回合阶段
  if game.state == config.GameState.TURN then
    -- 触屏「撤销移动」优先处理：动画进行中也可用（正是用于取消动画中的移动）
    for _, btn in ipairs(buttons) do
      if btn.name == "undo" and dx >= btn.x and dx <= btn.x + btn.w and dy >= btn.y and dy <= btn.y + btn.h then
        if not game:tryUndo() then reject(game) end
        return
      end
    end
    if #game.moveAnimations > 0 then
      reject(game, "busy")
      return
    end
    for _, btn in ipairs(buttons) do
      if dx >= btn.x and dx <= btn.x + btn.w and dy >= btn.y and dy <= btn.y + btn.h then
        if btn.name == "end_turn" then
          Audio.play("click")
          -- 结束回合保护：仍有可行动单位时先确认
          local pending = 0
          for _, u in ipairs(game.units) do
            if u.owner == game.currentPlayer and (u:canMove() or not u.hasAttacked) then
              pending = pending + 1
            end
          end
          if pending > 0 then
            game:openConfirm({
              kind = "endTurn",
              title = config.useChinese and "结束回合" or "End Turn",
              lines = {
                string.format(config.useChinese and "还有 %d 个单位可以行动" or "%d units can still act", pending),
                config.useChinese and "确定要结束回合吗？" or "End the turn anyway?",
              },
              onConfirm = function() doEndTurn(game) end,
            })
          else
            doEndTurn(game)
          end
          return
        elseif btn.name == "general_skill" then
          -- 将领技能（每场一次）：回复全军 HP；无效时播放错误音
          if not game:useGeneralSkill() then reject(game) end
          return
        elseif btn.name == "switch_phase" then
          Audio.play("click")
          game.turnPhase = config.TurnPhase.ATTACK
          game.movableTiles = {}
          game.selectedUnit = nil
          if network.connected then network.send("SWITCH_PHASE", true) end
          return
        end
      end
    end
  end
end

-- 返回主菜单（R 键 / 触屏结算按钮共用）
function Input.quitToMenu(game)
  if network.connected then network.send("LEAVE", false) end
  -- 房主在对手掉线等待重连时 connected 为 false，但监听 socket 仍在；
  -- 主动返回主菜单必须一并关闭，避免端口被长期占用。
  if network.mode or network.server then network.stop() end
  -- 战役对局：先结束战斗态（恢复规则与标志；进度以战役存档为准）
  if config.campaignMode and game.campaign then
    require("src.scenario").finish(game)
    game.objectives = nil
  end
  game.winner = nil
  game.confirmDialog = nil
  game:clearKeyboardCursor()
  game.state = config.GameState.MENU
  config:setState(config.GameState.MENU)
  local Menu = require("src.menu")
  Menu.init()
end

-- ========== 键盘光标（方向键 / WASD 移动，空格确认） ==========

-- 光标仅在可操作地图的对局阶段生效（结算/菜单不显示）
local function cursorAllowed(game)
  return game.state == config.GameState.BUY_P1
      or game.state == config.GameState.BUY_P2
      or game.state == config.GameState.TURN
end

-- 移动键盘光标；光标不存在时先定位（选中单位 → 己方首个单位 → 地图中心）再位移
-- silent: 长按连发时不再播放悬停音效
function Input.cursorMove(game, dx, dy, silent)
  if not cursorAllowed(game) or game.winner then return end
  local c = game.cursor
  if not c then
    local base = game.selectedUnit
    if not base then
      for _, u in ipairs(game.units) do
        if u.owner == game.currentPlayer then base = u; break end
      end
    end
    c = {
      x = base and base.x or math.floor(config.MAP_W / 2) + 1,
      y = base and base.y or math.floor(config.MAP_H / 2) + 1,
    }
    game.cursor = c
  end
  c.x = math.max(1, math.min(config.MAP_W, c.x + dx))
  c.y = math.max(1, math.min(config.MAP_H, c.y + dy))
  if not game.keyboardMode then
    game.keyboardMode = true
    game.logText = config.useChinese and "键盘光标：方向键移动，空格确认"
        or "Keyboard cursor: arrows move, Space confirms"
  end
  game.hoveredTile = nil   -- 键盘/鼠标焦点互斥
  if not silent then Audio.play("hover") end
  game:updateFocusPreview()
  -- 相机激活且有缩放时：光标跟随，保证键盘光标不被移出视口
  config:ensureVisible((config.mapOffsetX or 0) + (c.x - 1) * 40 + 20,
                       (config.mapOffsetY or 0) + (c.y - 1) * 40 + 20)
end

-- 空格：把光标所在的逻辑格换算为虚拟屏幕坐标，复用整条鼠标点击链
function Input.cursorConfirm(game)
  if not cursorAllowed(game) or game.winner then return end
  local c = game.cursor
  if not c then return end
  -- 相机正变换：逻辑格 → 地图空间 → 逻辑屏幕（与鼠标链共用同一变换）
  local sx, sy = config:mapToScreen((config.mapOffsetX or 0) + (c.x - 1) * 40 + 20,
                                    (config.mapOffsetY or 0) + (c.y - 1) * 40 + 20)
  Input.mousepressed(game, sx * config.SCALE, sy * config.SCALE, 1)
end

-- 方向键 / WASD（长按连发在 Game:pollCursorRepeat，避免全局 key repeat 副作用）
local cursorDirs = {
  up = {0, -1}, down = {0, 1}, left = {-1, 0}, right = {1, 0},
  w = {0, -1}, s = {0, 1}, a = {-1, 0}, d = {1, 0},
}

function Input.keypressed(game, key)
  local dir = cursorDirs[key]
  if dir then
    Input.cursorMove(game, dir[1], dir[2])
    return
  end
  if key == "space" then
    Input.cursorConfirm(game)
    return
  end
  if key == "r" then
      if game.state == config.GameState.BUY_P1 or
       game.state == config.GameState.BUY_P2 or
       game.state == config.GameState.TURN or
       game.state == config.GameState.GAMEOVER then
       Input.quitToMenu(game)
    end
  end
  if key == "1" then config:setGameScale("small") end
  if key == "2" then config:setGameScale("medium") end
  if key == "3" then config:setGameScale("large") end
end

return Input
