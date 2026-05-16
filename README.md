
readme_content = """# ⚔️ Napoleon War (拿破仑战争)

**A turn-based tactical wargame set in the Napoleonic era, built with [LÖVE 2D](https://love2d.org/).**  
**一款基于 LÖVE 引擎的拿破仑时代双人回合制兵棋推演游戏。**

---

## 📖 简介 / Overview

玩家轮流购买步兵、骑兵、火炮等单位，在方格战场上移动、近战与远程攻击，利用地形、掩体和协同进攻击败对手。  
游戏支持 **本地热座对战**、**BOT 对战**、**局域网联机**，并内置 **模组加载器** 与 **中/英文界面切换**。

Players take turns purchasing infantry, cavalry, artillery units, moving them on a grid-based battlefield, and engaging in melee or ranged combat. Terrain, cover, and cooperative attacks play a key role.  
Supports **local hotseat**, **bot matches**, **LAN multiplayer**, a built-in **mod loader**, and **Chinese/English language switching**.

---

## 🎮 运行方式 / How to Run

### 📦 下载打包好的游戏（推荐） / Download the Packaged Game

1. 进入 [Releases](https://github.com/sx1922/NapoleonWar/releases) 页面，下载最新的 `NapoleonWar_Release.zip`。
2. 解压到任意文件夹。
3. 双击 `NapoleonWar.exe` 即可开始游戏，无需安装 LÖVE。

> Go to [Releases](https://github.com/sx1922/NapoleonWar/releases), download the latest `NapoleonWar_Release.zip`, extract, and run `NapoleonWar.exe`. No installation required.

### 🛠️ 从源代码运行 / Run from Source

如果你安装了 LÖVE 2D 11.x，也可以直接运行源代码：

```bash
git clone https://github.com/sx1922/NapoleonWar.git
cd NapoleonWar
love .
```

---

## 🕹️ 操作说明 / Controls

| 操作 Action | 方式 How |
|-------------|----------|
| 主菜单选择 / Menu selection | 鼠标点击文字 或 键盘 ↑↓ + 回车 / Mouse click or arrow keys + Enter |
| 购买单位 / Buy unit | 点击右侧单位类型，再点击左侧/右侧出生区域 / Click unit type on right, then click deployment zone |
| 选择己方单位 / Select own unit | 点击地图上的己方单位 / Click your unit on the map |
| 移动 / Move | 点击高亮的绿色格子（移动范围自动显示） / Click highlighted green tiles (move range shown) |
| 攻击 / Attack | 切换到攻击阶段，点击己方单位，再点击敌方目标 / Switch to attack phase, click your unit, then click enemy |
| 切换阶段 / 结束回合 / Switch phase / End turn | 点击右侧面板按钮 / Click buttons on the right panel |
| 打开游戏菜单 / Open in-game menu | 购买/战斗阶段按 `ESC` / Press `ESC` during buy/battle |
| 切换语言 / Switch language | 进入"设置"菜单，点击语言区域 / Go to Settings, click the language area |

---

## 🧠 BOT 模式 / Bot Mode

主菜单中选择 **BOT模式**，玩家为玩家1，AI 自动控制玩家2，购买、移动、攻击均有 0.5 秒间隔，方便观察。

Select **Bot Game** from the main menu. You play as Player 1, the AI controls Player 2 with a 0.5-second delay between actions.

---

## 🌐 局域网与远程联机 / LAN & Remote Multiplayer

### 🏠 局域网联机 / LAN Play

1. **主机 / Host**：进入 **多人联机** → 修改玩家名 → 选择"创建房间"，记下显示的 **本机IP**。
2. **客户端 / Client**：进入 **多人联机** → 修改玩家名 → 输入主机的 IP → 选择"加入房间"。
3. 双方购买完成后，游戏自动轮流进行，所有操作实时同步。

> 1. **Host**: Go to **Multiplayer** → edit your name → choose **Create Room**, and note the shown **IP address**.
> 2. **Client**: Go to **Multiplayer** → edit your name → enter the host's IP → choose **Join Room**.
> 3. After both players finish purchasing, turns begin and all actions are synchronized in real time.

### 🌍 远程联机（使用内网穿透） / Remote Play via Port Forwarding

如果双方不在同一局域网，可以使用 **樱花映射 (Sakura Frp)**、**蓝盾 (BlueShield)** 或 **ZeroTier** 等工具实现远程联机。

**以樱花映射为例 / Example using Sakura Frp:**

1. 双方注册 [Sakura Frp](https://www.natfrp.com/) 账号，下载客户端。
2. **主机** 在樱花映射中创建一个 TCP 隧道，本地端口设为 `12345`。
3. 樱花映射会分配一个 **远程地址和端口**（例如 `example.natfrp.cc:12345`）。
4. 将远程地址和端口告诉客户端。
5. **客户端** 在游戏联机大厅中，将 IP 输入框改为远程地址（如 `example.natfrp.cc`），然后选择"加入房间"。

> 1. Both players register on [Sakura Frp](https://www.natfrp.com/) and download the client.
> 2. **Host** creates a TCP tunnel on Sakura Frp, set local port to `12345`.
> 3. Sakura Frp will provide a **remote address and port** (e.g. `example.natfrp.cc:12345`).
> 4. Share this address with the client.
> 5. **Client** enters the remote address (e.g. `example.natfrp.cc`) in the game lobby and clicks **Join Room**.

**其他工具 / Other tools:**
- **ZeroTier**：创建一个虚拟局域网，双方加入后使用虚拟 IP 直连（无需端口转发）。
- **Radmin VPN**：类似 ZeroTier，创建网络后使用虚拟 IP 联机。

---

## 🧪 核心规则 / Core Rules

- **单位购买 / Unit Purchase**：三种对战规模（小 300 / 中 800 / 大 1500 资金）  
  Three match scales: small (300), medium (800), large (1500) funds
- **移动力 / Movement**：陆地消耗 1，河流消耗 2，建筑仅步兵可进入  
  Land costs 1 MP, river costs 2, buildings only accessible by infantry
- **远程伤害衰减 / Ranged Damage Falloff**：随距离递减（如 4 磅炮 2 格 20 伤害、3 格 15、4 格 10）  
  Damage decreases with distance (e.g., 4‑pdr: 2 tiles=20, 3=15, 4=10)
- **近战反击 / Melee Counterattack**：被攻击方自动反击相同伤害（受涉水加成和掩体减免）  
  Defender automatically counterattacks with same damage (affected by water bonus and cover)
- **协同进攻 / Cooperative Attack**：相邻多个己方单位同时近战，伤害累加，反击分担  
  Multiple adjacent friendly units attack together, damage is summed, counterattack is shared
- **友军误伤 / Friendly Fire**：火炮远程攻击时，炮弹路径上的己方单位会受到同等伤害（建筑内减免 10）  
  Artillery ranged attacks hit friendly units along the projectile path (damage reduced by 10 in buildings)
- **地形效果 / Terrain Effects**：
  - 河流：移动力 +1，不可远程攻击 / River: +1 MP, no ranged attacks
  - 建筑掩体：步兵驻留伤害 -10，火炮无法攻击建筑内单位 / Building cover: -10 damage for infantry inside, artillery cannot target
  - 水域近战：近卫军涉水近战 +10 / Water melee: Guards gain +10 melee damage in river
- **攻后移动 / Move After Attack**：攻击后若仍有剩余移动力，可切回移动阶段继续移动  
  If movement points remain after attacking, you can switch back to move phase
- **可视化移动范围 / Visual Move Range**：选中单位时自动高亮可达格子  
  Highlighted tiles show the unit's reachable area when selected

---

## 📜 单位一览 / Unit Catalog

所有单位均采用 **北约风格白色方框算子**，民兵为空心方框，其余单位内部有黑色符号。  
All units use **NATO-style white box symbols**; militia is hollow, others have black symbols.

| 单位 Unit | 符号 Sym | 价格 Cost | 速度 Spd | 血量 HP | 近战 Melee | 远程(射程) Range(dmg) |
|-----------|:-------:|-----------|----------|---------|------------|-----------------------|
| 线列步兵 Line Inf | × | 20 | 3 | 50 | 20 | 10(1) / 5(2) |
| 民兵 Militia | (空心) | 10 | 2 | 40 | 15 | 5(1) |
| 近卫军 Guards | ✱ | 50 | 3 | 60 | 25 | 15(1) / 10(2) |
| 轻骑兵 Light Cav | / | 30 | 5 | 40 | 20 | - |
| 骑兵 Cavalry | // | 40 | 4 | 50 | 30 | - |
| 重骑兵 Hvy Cav | ★ | 60 | 3 | 70 | 40 | - |
| 4 磅炮 4-pdr | 4 | 100 | 2 | 30 | 10 | 20(2) / 15(3) / 10(4) |
| 8 磅炮 8-pdr | 8 | 150 | 2 | 30 | 10 | 30(2) / 20(3) / 15(4) |
| 12 磅炮 12-pdr | 12 | 200 | 1 | 30 | 10 | 40(2) / 30(3) / 20(4) |

---

## 🧩 模组与 DLC / Mods & DLC

游戏内置 **模组加载器**，会自动加载 `mods/` 和 `dlc/` 文件夹下的 `.lua` 文件。  
示例模组见 `mods/example_mod.lua`。

外部模组安装位置（游戏自动创建）：
- 存档目录：`%appdata%\\NapoleonWar\\mods\\` 和 `%appdata%\\NapoleonWar\\dlc\\`
- exe 同目录（开发环境）：`mods/` 和 `dlc/`

> The built-in **mod loader** automatically loads `.lua` files from `mods/` and `dlc/` folders.  
> See `mods/example_mod.lua` for an example.  
> External mod folders (auto-created): `%appdata%\\NapoleonWar\\mods\\` and `%appdata%\\NapoleonWar\\dlc\\`.

---

## 📄 许可证 / License

- **游戏代码 / Code**: [Creative Commons BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)  
  **允许自由分享、修改，但严禁商业用途，衍生作品需以相同协议开源。**  
  **Free to share and modify, but commercial use is prohibited, and derivatives must be open-sourced under the same license.**
- **字体 / Font**: `Source Han Sans SC` 采用 [SIL Open Font License 1.1](http://scripts.sil.org/OFL)  
  **可自由使用、嵌入和再分发 / Free to use, embed, and redistribute.**

---

## 🙏 鸣谢 / Credits

- 游戏设计 & 开发 / Design & Development：[sx1922](https://github.com/sx1922)
- 引擎 / Engine：[LÖVE](https://love2d.org/)
