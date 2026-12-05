<p align="center">
  <img src="assets/icon.png" width="96" alt="Napoleon War">
</p>

# ⚔️ Napoleon War (拿破仑战争)

**一款基于 [LÖVE](https://love2d.org/) 引擎的拿破仑时代双人回合制兵棋推演游戏。**

---

## 🌐 语言 / Language

- [🇨🇳 中文版](#中文版)
- [🇬🇧 English Version](#english-version)

## 📚 文档导航 / Documentation

| 文档 Doc | 内容 Description |
|---|---|
| [docs/README.md](docs/README.md) | 文档中心：阅读路径与维护约定 / Docs hub |
| [docs/GDD.md](docs/GDD.md) | 游戏设计文档（现有系统）/ Game design |
| [docs/CAMPAIGN_DESIGN.md](docs/CAMPAIGN_DESIGN.md) | 战役模式设计（未来规划）/ Campaign mode design |
| [docs/ROADMAP.md](docs/ROADMAP.md) | 开发路线图 / Development roadmap |
| [docs/MODDING_GUIDE.md](docs/MODDING_GUIDE.md) | 模组开发指南 / Modding guide |
| [CHANGELOG.md](CHANGELOG.md) | 更新日志与更新公告 / Changelog & release notes |

---

# 🇨🇳 中文版

## 简介

玩家轮流购买步兵、骑兵、火炮等单位，在方格战场上移动、近战与远程攻击，利用地形、掩体和协同进攻击败对手。
游戏支持 **本地热座对战**、**BOT 对战**、**局域网联机**，并内置 **模组加载器** 与 **中/英文界面切换**。
Windows 版以 **独立 EXE 安装包 / 便携版** 发布，Android 版以 **APK** 发布；玩家无需安装 LÖVE。触屏设备自动启用触屏操作模式，支持双指缩放与平移。
启动时播放约 2.5 秒的**开屏动画**（游戏图标 / 标题 / 开发者署名），点击或任意按键即可跳过。

## 运行方式

### 下载打包好的游戏（推荐）

1. 进入 [Releases](https://github.com/sx1922/NapoleonWar/releases) 页面，下载最新的 `NapoleonWar_Setup_1.9.0.exe` 安装包。
2. 双击安装包，按向导完成安装（默认安装到当前用户目录，无需管理员权限）。
3. 从开始菜单或桌面快捷方式启动，也可以选择便携版 `NapoleonWar-Windows-Portable.zip` 解压即玩。
4. 安装包已内置运行库，**无需安装 LÖVE**；触屏设备会自动启用触屏操作模式。
5. **Android**：在 Releases 下载 `NapoleonWar-Android-1.9.0.apk`，允许"安装未知来源应用"后直接安装（Android 4.1+，横屏，触屏模式自动开启）。

### 从源代码运行

如果你安装了 LÖVE 2D 11.x，也可以直接运行源代码：

```bash
git clone https://github.com/sx1922/NapoleonWar.git
cd NapoleonWar
love .
```

### 构建 Android APK

需要 JDK 17、Android SDK 34、NDK `25.2.9519653`、CMake 3.22.1，以及 love-android `11.5a`（LÖVE 11.5）：

```powershell
git clone --branch 11.5a --recurse-submodules https://github.com/love2d/love-android C:\love-android-11.5a
powershell -ExecutionPolicy Bypass -File tools/build-android.ps1 -LoveAndroidPath C:\love-android-11.5a
```

脚本会自动生成 `game.love`、应用图标并固定横屏，产出 `dist/android/NapoleonWar-Android-<版本>-debug.apk`；release 包需另行用 `apksigner` 与固定 keystore 签名。详细说明见 [docs/MOBILE_UI.md](docs/MOBILE_UI.md)。

## 操作说明

| 操作 | 方式 |
|------|------|
| 主菜单选择 | 鼠标点击文字 或 键盘 ↑↓ + 回车 |
| 购买单位 | 点击右侧单位类型，再点击左侧/右侧出生区域 |
| 选择己方单位 | 点击地图上的己方单位 |
| 移动 | 点击高亮的绿色格子（移动范围自动显示） |
| 攻击 | 切换到攻击阶段，点击己方单位，再点击敌方目标 |
| 战斗预览 | 悬停敌方单位显示预计伤害 / 反击 / 击溃标记（与实战数值一致） |
| 攻击确认 | 点击敌方目标后弹确认框：回车/空格确认，ESC 或点击框外取消 |
| 键盘光标 | 方向键 / `WASD` 移动地图光标（金色四角括号），`空格` 等同点击该格（选中/移动/攻击）；长按连续移动；鼠标一移动即退出键盘模式 |
| 结束回合保护 | 仍有单位可行动时会先弹确认，防误点 |
| 切换阶段 / 结束回合 | 点击右侧面板按钮 |
| 打开游戏菜单 | 购买/战斗阶段按 `ESC`（逐级：撤销移动 → 取消选中 → 退出键盘光标 → 打开菜单），可**保存游戏** |
| 切换语言 | 进入"设置"菜单，点击语言区域 |
| 切换对战规模 | 设置菜单选择 小/中/大（也可按 `1/2/3`） |
| 显示开关 | 设置菜单点击开关，或按 `G` 网格 / `M` 移动范围 / `A` 攻击范围 / `F` FPS / `V` 垂直同步 |
| BOT 速度 | 设置菜单选择 快/中/慢 |
| 联机聊天 | 房间或对战中按 `回车` 打开聊天，`回车` 发送，`ESC` 关闭 |
| 模组管理 | `空格` 启用/禁用，`E/D` 全部启用/禁用，`R` 重新加载 |
| 移动端手势 | 双指捏合缩放 / 双指拖动平移地图；地图右上角「- / + / 适配」复位；系统返回键等同 `ESC` |

## BOT 模式

主菜单中选择 **BOT模式**，玩家为玩家1，AI 自动控制玩家2，购买、移动、攻击均有 0.5 秒间隔（可在设置中改为 快/中/慢），方便观察。

## 战役模式

主菜单选择 **战役模式**，即可游玩单人历史战役（当前内置 **9 章**：**意大利战役 1796** —— 蒙特诺特、洛迪、阿尔科莱、里沃利；**埃及远征 1798** —— 金字塔、塔博尔山、阿布基尔；**马伦哥 1800** —— 蒙特贝洛、马伦哥会战；**帝国巅峰 1805** —— 奥斯特里茨、弗里德兰、瓦格拉姆；**普鲁士的黄昏 1806** —— 耶拿、奥尔施泰特；**民族会战 1813** —— 德累斯顿、莱比锡；**远征俄国 1812** —— 斯摩棱斯克、博罗季诺；**法兰西保卫战 1814** —— 六日战役；**百日王朝 1815** —— 利尼、滑铁卢）：

- **章节**：意大利章 4 关（军费 260-380）；埃及远征章 3 关（**补给匮乏**：军费 200-260、结余结转上限 25%，敌军援军接连不断）；马伦哥章 2 关（军费 380-420，**绝境翻盘**：先守住阵线、坚持到援军抵达）；**帝国巅峰章 3 关**（军费 460-500，奥斯特里茨 32×20 / 瓦格拉姆 28×18 等大地图，攻守转换）；**普鲁士的黄昏章 2 关**（军费 440，双线作战：先耶拿后奥尔施泰特）；**民族会战章 2 关**（军费 480-500，补给紧张结转 25%，德累斯顿 24×16 与莱比锡 32×20）；**远征俄国章 2 关**（军费 420-520，补给匮乏结转 25%，博罗季诺 36×22）；**法兰西保卫战章 1 关**（军费 400，六日战役连续作战）；**百日王朝章 2 关**（军费 420-520，利尼 / 滑铁卢 32×20 大地图）——各章**独立存档与核心部队**，互不影响
- **战役地图**：节点列表显示关卡状态（已完成 ✓ / 可出击 ▶ / 未解锁）；军费余额在战役内结转（封顶为关卡拨款的 50%）
- **战役序章**：首次进入某章时先播「战役序章」页（章节引言 + 历史名言），确认后才进入战役地图；重开该章会再次播放
- **关卡简报**：**历史背景 / 战场态势 / 本次任务** 三段叙事 + 历史名言（注明出处）+ 主/奖励目标 + 敌军情报（含**援军抵达回合**）+ 本关可用军费
- **出击**：用关卡军费购买并放置你的部队（左侧部署区，至少一支）；点击「购买完成」直接开战，敌军为预设部署并由 AI 指挥
- **核心部队**：每章自带核心单位（意大利章：「老近卫连」「伦巴第志愿兵」；埃及章：「远征军近卫连」「第 32 半旅」；马伦哥章：「执政官卫队」「里沃利炮兵连」；帝国巅峰章：「老近卫军」「帝国炮兵连」；普鲁士的黄昏章：「老近卫军」「第 40 战列团」「近卫炮兵」；民族会战章：「老近卫军」「第 13 战列团」「帝国炮兵连」；远征俄国章：「近卫军」「第 1 掷弹兵团」「第三炮兵连」；法兰西保卫战章：「老近卫军」「国民自卫军」「第三炮兵连」；百日王朝章：「老近卫军」「第 105 半旅」「帝国炮兵连」——**炮兵**也能作为核心单位随队继承），不花军费、自动随队出征并**跨关继承**——HP、经验与等级都会带走
- **老兵等级**：存活过关 +30 经验、每次击杀 +20、完成奖励目标 +20；100 经验晋升「老兵」（HP+5 / 近战+3），250 经验晋升「精锐」（HP+10 / 近战+5 / 远程+3）
- **部队整备**：战役地图 →「部队整备」按缺失 HP 花军费补员（每点 2% 单位成本），也可把单位设为「待命」（随队数量受关卡上限约束）
- **阵亡永久损失**：核心单位阵亡即从名册移除（结算页高亮）；战败或放弃战斗不损失任何养成进度，可无损重打
- **战后评级**：每关按「完成目标 + 回合数 + 损失」评为 金 / 银 / 铜（军费倍率 1.0 / 0.8 / 0.6）；已通关卡可再次出击**重打刷评级**（重打只刷新评级，不给军费与经验，防刷），地图节点显示最佳评级
- **募兵转正**：首通结算后，幸存的临时部队会出现在「部队整备」页，可按单位成本的 50% 花军费**转正为核心单位**（保留当前 HP），从此跨关继承
- **目标**：主目标完成即获胜（不必歼灭残敌）；例如洛迪需要**夺取桥头并驻守 1 个回合**，阿尔科莱需要**夺桥并坚守至第 8 回合**，里沃利需要**歼灭全部敌军（含第 4、6 回合援军）**，塔博尔山需要**坚守山丘至第 7 回合**，马伦哥会战需要**坚持至第 7 回合（援军抵达）**，奥斯特里茨需要**夺取普拉岑高地村落**，博罗季诺需要**攻克拉耶夫斯基棱堡**，瓦格拉姆需要**坚守村庄至第 10 回合**，滑铁卢需要**拿下圣让山岗农庄群**；战斗左侧悬浮条实时显示目标进度
- **战后结算**：逐条目标 ✓/✗、战利军费、奖励目标奖金与结转，并显示一行**史实结果**（这场战役在历史上如何收场）；**全章首次通关额外获得章节通关奖励 +150 军费**（每章一次性）；胜利后解锁下一关
- **战场提示**：回合开始时地图上方弹出「第 N 回合 · 法兰西 / 联军」横幅；敌军援军抵达时弹出提示并写入日志；鼠标悬停任意单位可在右侧面板底部查看其 HP / 近战 / 移动 / 射程与掩体状态
- **将领**：每章有一位历史将领（拿破仑 / 达武 / 内伊 / 缪拉等），进入关卡自动部署在出生区，带金色外环标记；相邻友军每回合回复少量 HP（光环），右侧面板「将领技能」每场可发动一次（全军回复 HP）；将领不占核心名额、阵亡不会永久损失（下关重新出现），也不改变任何单位基础数值
- **进度保存**：每关结算自动保存（`campaign_save_<战役id>.txt`，各章独立），退出游戏后可从「继续战役」接着打；战斗中可随时按 `ESC` → **放弃战斗** 回到战役地图（进度不受影响，可无损重打）
- **模组战役**：模组声明 `campaign` 字段（或文件放入 `campaigns/` 目录）即可新增一部战役，与内置章节共用目标 / 评级 / 名册 / 存档；随包示例：`campaigns/example_campaign.lua`（「模组示例战役」两关，可在模组管理禁用）。写法见 [docs/MODDING_GUIDE.md](docs/MODDING_GUIDE.md)「战役模组」

## 设置

主菜单选择 **设置**（对局中 `ESC` → 设置 也可进入），所有选项自动保存，下次启动恢复：

- **语言**：中文 / English 一键切换
- **对战规模**：小（300 资金）/ 中（800）/ 大（1500），也可按 `1/2/3`
- **显示选项**：
  - 网格：地图格线开关
  - 移动范围：选中单位时绿色可达格高亮
  - 攻击范围：红色射程高亮
  - FPS 显示：右上角帧率
  - 垂直同步：切换后立即生效
  - 确认攻击：攻击前弹出确认框（显示预计伤害 / 反击 / 剩余 HP），关闭后点击即攻击
  - 触屏模式：放大面板与设置页的触控目标并显示触屏按钮（移动端自动开启；桌面触屏设备可手动打开）；对局中可**双指捏合缩放 / 双指拖动平移**地图，或点地图右上角「- / + / 适配」
- **BOT 速度**：快 / 中 / 慢，控制 AI 每个动作的间隔秒数

快捷键：`G` 网格 · `M` 移动范围 · `A` 攻击范围 · `F` FPS · `V` 垂直同步

## 存档

热座或 BOT 对局中按 `ESC` 打开游戏菜单选择 **保存游戏**；主菜单出现 **继续游戏** 即可读档恢复（双方资金、单位、回合状态、所选地图都会还原）。联机对局不支持存档。

## 地图

开始本地热座或 BOT 对局前可选择地图：内置 **10 张**战场（5 张标准图 + 5 张史实图）+ 模组提供的自定义地图（见下方模组格式）。

| 内置地图 | 尺寸 | 战场特点 |
|---|---|---|
| 经典战场 Classic Battlefield | 20×14 | 纵贯河道 + 两座建筑，攻守均衡的老图 |
| 河谷渡口 River Crossing | 20×14 | 中部横向河带，仅两座桥 — 桥头争夺 |
| 村落争夺 Village Ground | 16×12 | 中央双列河道 + 东西两片村舍，步兵掩体战 |
| 沙漠旷野 Desert Expanse | 20×14 | 中央干涸河谷两桥、四角绿洲，开阔利于骑兵 |
| 双堡对峙 Twin Forts | 16×12 | 东西各一座堡垒 + 护城河，各有一桥（对称攻坚） |
| 奥斯特里茨 1805 Austerlitz | 32×20 | 戈尔巴赫溪三桥分割战场 + 普拉岑高地村落群（史实大地图） |
| 滑铁卢 1815 Waterloo | 32×20 | 中部沼泽水道两桥 + 圣让山岗、乌古蒙 / 拉艾圣特农庄（史实大地图） |
| 波罗底诺 1812 Borodino | 36×22 | 科洛恰河两桥 + 拉耶夫斯基棱堡与巴格拉季昂凸角堡（史实大地图） |
| 耶拿 1806 Jena | 20×14 | 溪流两桥 + 耶拿村与林地农舍（史实图） |
| 莱比锡 1813 Leipzig | 32×20 | 埃尔斯特河两桥 + 莱比锡城区与东侧村庄（史实大地图） |

大地图默认整图适配显示（缩放 <1），可用滚轮 / 中键拖动（桌面）或双指捏合 / 拖动（触屏）查看局部；地图右上角「- / + / 适配」控件随时复位。20×14 及更小的地图在桌面端保持原有等比例显示。

联机对战由房主在房间内选择地图（内置图或模组地图均可），开局时会把实际地形与部署区同步给客户端。

## 局域网与远程联机

### 联机大厅

进入 **多人联机** 后可看到 **连接设置** 与 **网络信息** 两个面板：

- **连接设置**：玩家名、IP 地址、端口（默认 `26000`，可自定义；端口被占用或落在系统保留区时会自动改用可用端口）
- **创建房间**：房主创建房间，等待对方加入
- **加入服务器**：输入对方 IP 与端口后加入
- **测试连接**：异步检测对方 IP:端口 是否可达，并显示往返耗时
- **网络信息**：一键 **复制 IP**、**最近连接** 历史（点击直接填入）、联机步骤提示
- 玩家名 / IP / 端口 / 最近连接会自动保存，下次启动自动恢复
- **失败错误码**：连接/掉线失败时弹窗会给出**可复制**的错误码（如 `E_CONN_REFUSED`、`E_TIMEOUT`、`E_HANDSHAKE`、`E_PROTOCOL`），便于反馈问题

### 联机房间

双方进入房间后：

- **玩家卡片**：显示双方名称、阵营、房主标记、**准备状态（✓/○）**
- **换图**：房主点击房间顶部「换图」（或按 M）选择内置/模组地图，客户端实时同步
- **模组校验**：显示双方单位/规则/钩子签名是否一致；不一致时禁止开局（地图模组不计入）
- **准备**：双方都点击「准备」后**自动开始游戏**
- **交换阵营 / 踢出玩家 / 开始游戏**：房主专属操作
- **内置聊天**：输入框或回车打开，回车发送，延迟（ping）实时显示
- **联机诊断**：显示协议版本、累计收/发消息数、丢线次数、延迟与最近错误码
- 房间地址（IP:端口）一键复制，方便分享

### 断线重连

- 客户端断线后每 2 秒自动重连，最多 3 次；房主在对局中保留房间与令牌
- 重连成功后房主推送完整状态快照（回合 / 阶段 / 资金 / 地图 / 全部单位），对局从断点继续
- 主动退出 / 被踢出不会触发自动重连

### 局内聊天

对战过程中按 **回车** 打开左下角聊天框，再按回车发送，`ESC` 关闭；对方回合时也可以聊天。

### 局域网联机步骤

1. **主机**：进入 **多人联机** → 修改玩家名 → 选择"创建房间"，记下显示的 **本机IP** 与端口。
2. **客户端**：进入 **多人联机** → 修改玩家名 → 输入主机的 IP 与端口 → 选择"加入房间"。
3. 房间内双方点「准备」后自动开始，所有操作实时同步。

### 远程联机（使用内网穿透）

如果双方不在同一局域网，可以使用 **樱花映射 (Sakura Frp)**、**蓝盾 (BlueShield)** 或 **ZeroTier** 等工具实现远程联机。

**以樱花映射为例：**

1. 双方注册 [Sakura Frp](https://www.natfrp.com/) 账号，下载客户端。
2. **主机** 在樱花映射中创建一个 TCP 隧道，本地端口设为 `26000`。
3. 樱花映射会分配一个 **远程地址和端口**（例如 `example.natfrp.cc:26000`）。
4. 将远程地址和端口告诉客户端。
5. **客户端** 在游戏联机大厅中，将 IP 输入框改为远程地址（如 `example.natfrp.cc`），然后选择"加入房间"。

**其他工具：**

- **ZeroTier**：创建一个虚拟局域网，双方加入后使用虚拟 IP 直连（无需端口转发）。
- **Radmin VPN**：类似 ZeroTier，创建网络后使用虚拟 IP 联机。

## 核心规则

- **单位购买**：三种对战规模（小 300 / 中 800 / 大 1500 资金）
- **移动力**：陆地消耗 1，河流消耗 2，建筑仅步兵可进入
- **远程伤害衰减**：随距离递减（如 4 磅炮 2 格 20 伤害、3 格 15、4 格 10）
- **近战反击**：被攻击方自动反击相同伤害（受涉水加成和掩体减免）
- **协同进攻**：相邻多个己方单位同时近战，伤害累加，反击分担
- **友军误伤**：火炮远程攻击时，炮弹路径上的己方单位会受到同等伤害（建筑内减免 10）
- **地形效果**：
  - 河流：移动力 +1，不可远程攻击
  - 建筑掩体：步兵驻留伤害 -10，火炮无法攻击建筑内单位
  - 水域近战：近卫军涉水近战 +10
- **攻后移动**：攻击后若仍有剩余移动力，可切回移动阶段继续移动
- **可视化移动范围**：选中单位时自动高亮可达格子

## 单位一览

所有单位均采用 **北约风格白色方框算子**，民兵为空心方框，其余单位内部有黑色符号。

| 单位 | 符号 | 价格 | 速度 | 血量 | 近战 | 远程(射程) |
|------|:----:|------|------|------|------|------------|
| 线列步兵 | × | 20 | 3 | 50 | 20 | 10(1) / 5(2) |
| 民兵 | (空心) | 10 | 2 | 40 | 15 | 5(1) |
| 近卫军 | ✱ | 50 | 3 | 60 | 25 | 15(1) / 10(2) |
| 轻骑兵 | / | 30 | 5 | 40 | 20 | - |
| 骑兵 | // | 40 | 4 | 50 | 30 | - |
| 重骑兵 | ★ | 60 | 3 | 70 | 40 | - |
| 4 磅炮 | 4 | 100 | 2 | 30 | 10 | 20(2) / 15(3) / 10(4) |
| 8 磅炮 | 8 | 150 | 2 | 30 | 10 | 30(2) / 20(3) / 15(4) |
| 12 磅炮 | 12 | 200 | 1 | 30 | 10 | 40(2) / 30(3) / 20(4) |

## 模组与 DLC

游戏内置 **模组加载器**，会自动加载 `mods/`、`dlc/` 与 `campaigns/` 文件夹下的 `.lua` 文件。
示例模组见 `mods/example_mod.lua`；战役模组示例见 `campaigns/example_campaign.lua`（新增战役的写法）。

### 模组管理

主菜单选择 **模组管理** 即可管理所有模组：

- **启用 / 禁用**：每个模组可单独开关（点击左侧勾选框或按空格），状态自动保存，重启后保留
- **全部启用 / 全部禁用 / 重新加载**：批量操作与热重载（无需重启游戏）
- **详情面板**：显示模组名称、版本、作者、描述、提供单位与战役数量
- **打开文件夹**：一键打开模组目录（exe 目录）与存档目录
- **错误提示**：加载失败的模组会标记出来并显示错误原因，不影响其他模组
- **冲突检测**：多个模组提供同名单位时给出覆盖警告

### 模组格式

推荐格式（直接 return 一个表），完整示例见 `mods/example_mod.lua`：

```lua
return {
    name = "模组名称",              -- 显示名
    version = "1.0.0",              -- 版本号
    author = "作者",                -- 作者
    description = "描述",           -- 描述
    requires = {},                  -- 依赖的其他模组文件名（可选，缺失/未启用则本模组不加载）

    units = {                       -- 新增/覆盖单位定义（可选）
        my_unit = {
            nameCN = "单位中文名", nameEN = "Unit EN",
            cost = 30, speed = 3, hp = 50,
            melee = 20, rangeDmg = { [1] = 10 }, range = 1,
            class = "infantry", color = { 0.8, 0.5, 0.2 }, symbol = "U",
        },
    },

    rules = {                       -- 规则覆盖（可选，对所有对战生效，模组间按启用顺序叠加）
        startFunds = 400,           -- 开局资金（不写则用对战规模默认）
        incomePerTurn = 20,         -- 每回合收入（默认 0）
        maxUnits = 10,              -- 每方最大单位数（默认不限制）
        buildingCover = 10,         -- 建筑掩体减伤（默认 10）
        guardRiverBonus = 10,       -- 近卫军涉水近战加成（默认 10）
        lineOfSight = true,         -- 远程攻击需视线无遮挡（默认 true）
        riverBlocksRanged = true,   -- 河流阻挡远程攻击（默认 true）
        riverCost = 2,              -- 河流移动力消耗（默认 2）
    },

    maps = {                        -- 自定义地图（可选，地图选择界面可选）
        narrow = {
            name = "Narrow Pass", cols = 12, rows = 8,
            data = {                -- 字符串行数组：0=空地 1=河流 2=建筑
                "000000000000",
                "000111000000",
                "000100000200",
                "000000000000",
            },
        },
        -- 或动态生成：generate = function(cols, rows) return grid end
    },

    hooks = {                       -- 生命周期钩子（可选）
        onLoad = function() end,        -- 启用加载时调用
        onUnload = function() end,      -- 卸载时调用
        onGameStart = function(game) end, -- 每次对局开始时（game 为对局对象）
        onTurnStart = function(game) end, -- 每方回合开始时
        onTurnEnd = function(game) end,   -- 每方回合结束时
        onBuy = function(game, defKey, x, y) end, -- 购买单位时
        onUnitKilled = function(game, unit) end,  -- 单位被消灭时
    },

    -- ai = { update = function(game) end },  -- 自定义 AI（可选，覆盖内置 BOT）
}
```

战役模组（可选）：在返回表中加入 `campaign = { id = "...", scenarios = {...} }` 即注册一部战役（战役选择界面可见），字段与内置章节一致，详见 [docs/MODDING_GUIDE.md](docs/MODDING_GUIDE.md)「战役模组」。

外部模组安装位置（游戏自动创建）：
- 存档目录：`%appdata%\\NapoleonWar\\mods\\`、`%appdata%\\NapoleonWar\\dlc\\` 和 `%appdata%\\NapoleonWar\\campaigns\\`
- exe 同目录（开发环境）：`mods/`、`dlc/` 和 `campaigns/`

## 许可证

- **游戏代码**：[Creative Commons BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)
  **允许自由分享、修改，但严禁商业用途，衍生作品需以相同协议开源。**
- **字体**：`Source Han Sans SC` 采用 [SIL Open Font License 1.1](http://scripts.sil.org/OFL)
  **可自由使用、嵌入和再分发。**

## 鸣谢

- 游戏设计 & 开发：[sx1922](https://github.com/sx1922)
- 引擎：[LÖVE](https://love2d.org/)

---

# 🇬🇧 English Version

## Overview

Players take turns purchasing infantry, cavalry, and artillery units, moving them on a grid-based battlefield, and engaging in melee or ranged combat. Terrain, cover, and cooperative attacks play a key role.
Supports **local hotseat**, **bot matches**, **LAN multiplayer**, a built-in **mod loader**, and **Chinese/English language switching**.
A ~2.5s splash animation (icon / title / developer credit) plays at launch; click or press any key to skip.

## How to Run

### Download the Packaged Game (Recommended)

1. Go to the [Releases](https://github.com/sx1922/NapoleonWar/releases) page and download the latest `NapoleonWar_Release.zip`.
2. Extract it to any folder.
3. Double-click `NapoleonWar.exe` to play. No LÖVE installation required.

### Run from Source

If you have LÖVE 2D 11.x installed, you can run the source directly:

```bash
git clone https://github.com/sx1922/NapoleonWar.git
cd NapoleonWar
love .
```

## Controls

| Action | How |
|--------|-----|
| Menu selection | Mouse click or arrow keys + Enter |
| Buy unit | Click unit type on the right, then click the deployment zone |
| Select own unit | Click your unit on the map |
| Move | Click highlighted green tiles (move range is shown automatically) |
| Attack | Switch to attack phase, click your unit, then click the enemy target |
| Combat preview | Hover an enemy to see estimated damage / counter / kill marker (matches actual combat) |
| Attack confirm | Clicking an enemy opens a confirm dialog: Enter/Space confirms, ESC or click outside cancels |
| Keyboard cursor | Arrow keys / `WASD` move the map cursor (gold corner brackets), `Space` acts like a click on that tile (select/move/attack); hold to repeat; moving the mouse exits keyboard mode |
| End turn guard | Confirms first when units can still act, preventing misclicks |
| Switch phase / End turn | Click buttons on the right panel |
| Open in-game menu | Press `ESC` during buy/battle (undo move → clear selection → exit keyboard cursor → open menu), supports **Save Game** |
| Switch language | Go to Settings, click the language area |
| Match scale | Select Small/Medium/Large in Settings, or press `1/2/3` |
| Display toggles | Click toggles in Settings, or press `G` grid / `M` move range / `A` attack range / `F` FPS / `V` VSync |
| Bot speed | Choose Fast/Med/Slow in Settings |
| Net chat | Press `Enter` in room or battle to open chat, `Enter` to send, `ESC` to close |
| Mod Manager | `Space` toggle, `E/D` enable/disable all, `R` reload |

## Bot Mode

Select **Bot Game** from the main menu. You play as Player 1, the AI controls Player 2 with a delay between actions (adjustable to Fast/Med/Slow in Settings).

## Campaign Mode

Pick **Campaign** from the main menu to play the single-player historical campaign (**six chapters** are built in: the **Italian Campaign 1796** — Montenotte, Lodi, Arcole, Rivoli; the **Egyptian Expedition 1798** — Pyramids, Mount Tabor, Aboukir; **Marengo 1800** — Montebello, Marengo; **Zenith of the Empire 1805** — Austerlitz, Friedland, Wagram; the **Russian Campaign 1812** — Smolensk, Borodino; and the **Hundred Days 1815** — Ligny, Waterloo):

- **Chapters**: Italy has 4 battles (funds 260-380); Egypt has 3 (supply-starved: funds 200-260, carry-over capped at 25%, and enemy reinforcements keep arriving); Marengo has 2 (funds 380-420, last-stand theme); **Empire 1805** has 3 (funds 460-500, large historical maps such as Austerlitz 32×20 and Wagram 28×18); **Russia 1812** has 2 (funds 420-520, carry-over capped at 25%, Borodino 36×22); **Hundred Days 1815** has 2 (funds 420-520, Ligny and Waterloo 32×20) — each chapter has its **own save and core troops**, fully independent
- **Campaign map**: node list with status (Done ✓ / Ready ▶ / Locked); campaign funds carry over between battles (capped at 50% of the level budget)
- **Prologue**: the first time you enter a chapter, a **prologue page** (chapter introduction + historical quote) is shown before the campaign map; restarting the chapter plays it again
- **Briefing**: **Background / Situation / Mission** narrative plus a historical quote with attribution, primary/bonus objectives, enemy intel (including reinforcement turns) and funds available for this battle
- **Deploy**: spend the level budget on your troops and place them in the left deployment zone; click **Finish** to start — the enemy is preset and AI-controlled
- **Core troops**: each chapter starts with core units (Italy: "Old Guard Company", "Lombard Volunteers"; Egypt: "Expedition Guards", "32nd Demi-Brigade"; Marengo: "Consular Guard", "Rivoli Battery"; Empire: "Old Guard", "Imperial Battery"; Russia: "Imperial Guard", "1st Grenadiers", "3rd Battery"; Hundred Days: "Old Guard", "105th Demi-Brigade", "Imperial Battery" — yes, **artillery** can be a core unit too); they deploy for free and **carry over between battles** — HP, XP and rank included
- **Ranks**: surviving a battle grants +30 XP, each kill +20, each completed bonus objective +20; at 100 XP a unit becomes **Veteran** (HP+5 / melee+3), at 250 XP **Elite** (HP+10 / melee+5 / ranged+3)
- **Troops screen**: from the campaign map open **Troops** to refit units with funds (2% of unit cost per HP) or set them to **Reserve** (how many you may bring is capped per battle)
- **Permanent loss**: a fallen core unit is removed from the roster (highlighted in the aftermath); losing or abandoning a battle never costs you progress — replay it freely
- **Battle rating**: each battle is rated Gold / Silver / Bronze from objectives, turns used and losses (funds multiplier 1.0 / 0.8 / 0.6); completed battles can be **replayed to improve the rating** (replays only refresh the rating — no funds or XP, to prevent farming); the map shows your best rating per battle
- **Promotion**: after a first clear, surviving auxiliaries appear on the **Troops** screen and can be promoted to core units for 50% of unit cost (current HP kept) — they then carry over between battles
- **Objectives**: complete the primary objectives to win (no need to wipe out every enemy); e.g. Lodi requires **taking the bridgehead and holding it for 1 turn**, Arcole requires **holding the bridge through turn 8**, Mount Tabor requires **holding the hill until turn 7**, Marengo requires **holding out until turn 7 when relief arrives**, Austerlitz requires **seizing the Pratzen Heights village**, Borodino requires **storming the Raevsky redoubt**, Wagram requires **holding the village through turn 10**, and Waterloo requires **taking the Mont-Saint-Jean farms**; an on-screen strip tracks objective progress
- **Aftermath**: per-objective ✓/✗, reward funds, bonus objectives, carry-over and a line of **historical outcome**; a **chapter completion bonus of +150 funds** is granted once when a chapter is first fully cleared; winning unlocks the next battle
- **Battle cues**: a "Turn N · France / Coalition" banner slides in at each turn start, a notice appears when enemy reinforcements arrive, and hovering any unit shows its HP, melee, movement, range and cover status at the bottom of the right panel
- **Generals**: each chapter fields one historical general (Napoleon, Davout, Ney, Murat, ...), deployed automatically with a gold ring marker. Adjacent friendly units heal a little each turn (aura), and a once-per-battle **General skill** button heals the whole army. Generals take no core slot, are never permanently lost, and never change base unit stats
- **Progress**: saved automatically after each battle (`campaign_save_<chapter-id>.txt`, one per chapter) — resume later from the Campaign screen via **Continue Campaign**; during a battle press `ESC` → **Abandon Battle** to return to the campaign map (progress is kept, the battle can be replayed at no cost)

## Settings

Open **Settings** from the main menu (or `ESC` → Settings during a match). All options are saved automatically and restored on next launch:

- **Language**: Chinese / English
- **Match scale**: Small (300 funds) / Medium (800) / Large (1500), also `1/2/3`
- **Display options**:
  - Grid: map grid lines on/off
  - Move range: green reachable-tile highlight
  - Attack range: red range highlight
  - Show FPS: frame rate in the top-right corner
  - VSync: applies immediately
  - Confirm attack: shows a confirm dialog with estimated damage / counter / remaining HP before each attack; disable to attack instantly
  - Touch mode: enlarges touch targets on the battle panel and settings page and shows on-screen touch buttons (auto-enabled on mobile; can be turned on manually on touch-screen desktops)
- **Bot speed**: Fast / Med / Slow, the delay between AI actions

Hotkeys: `G` grid · `M` move range · `A` attack range · `F` FPS · `V` VSync

## Save Game

Press `ESC` during a hotseat or bot match and choose **Save Game**; the main menu then shows **Continue** to resume (funds, units, turn state, and the chosen map are all restored). Online matches cannot be saved.

## Maps

Before starting a hotseat or bot match you can pick a map: **10 built-in battlefields** (5 standard + 5 historical) plus any custom maps provided by mods (see Mod Format below).

| Built-in map | Size | Character |
|---|---|---|
| Classic Battlefield | 20×14 | Vertical river + two buildings — the balanced classic |
| River Crossing | 20×14 | A wide river band with only two bridges — bridgehead fights |
| Village Ground | 16×12 | Central two-wide river with hamlets on both banks — infantry cover play |
| Desert Expanse | 20×14 | Dry wadi with two bridges and four oases — open ground for cavalry |
| Twin Forts | 16×12 | Symmetric forts with moats and one bridge each |
| Austerlitz 1805 | 32×20 | Goldbach brook with three bridges + Pratzen Heights villages (historical large map) |
| Waterloo 1815 | 32×20 | Marshy valley with two bridges + Mont-Saint-Jean, Hougoumont and La Haye Sainte (historical large map) |
| Borodino 1812 | 36×22 | Kolocha river with two bridges + Raevsky redoubt and Bagration flèches (historical large map) |
| Jena 1806 | 20×14 | Stream with two bridges, the village of Jena and woodland farms (historical map) |
| Leipzig 1813 | 32×20 | Elster with two bridges, the city of Leipzig and eastern villages (historical large map) |

Large maps open at a fit-to-view zoom (<1). Use the mouse wheel / middle-drag (desktop) or pinch / two-finger drag (touch) to inspect them, and the "- / + / Fit" controls at the map's top-right to reset. Standard 20×14 and smaller maps keep their original desktop rendering.

Online matches always use the Classic map. The chosen map (and its terrain) is stored in save files.

## LAN & Remote Multiplayer

### Lobby

Enter **Multiplayer** to see the **Connection** and **Network Info** panels:

- **Connection**: player name, IP address, port (default `26000`, customizable; if the port is busy or reserved, a free port is chosen automatically)
- **Host**: create a room and wait for the opponent
- **Join**: enter the opponent's IP and port to join
- **Test**: asynchronously check whether an IP:port is reachable, with round-trip time
- **Network Info**: one-click **copy IP**, **recent connections** history (click to fill), setup tips
- Name / IP / port / recent connections are saved automatically
- **Error codes**: failed connections/drops show a **copyable** error code (e.g. `E_CONN_REFUSED`, `E_TIMEOUT`, `E_HANDSHAKE`, `E_PROTOCOL`) for easier reporting

### Game Room

- **Player cards**: names, sides, host marker, **ready state (✓/○)**
- **Map picker**: the host cycles built-in/mod maps from the room header (or press M); clients see the host's choice live
- **Mod check**: compares unit/rules/hook signatures; starting is blocked on mismatch (map-only mods are not counted)
- **Ready**: the game **starts automatically** when both players are ready
- **Switch sides / Kick / Start game**: host-only actions
- **Built-in chat**: type in the box or press Enter, with live ping display
- **Diagnostics**: protocol version, rx/tx counters, drops, ping and last error code
- Room address (IP:port) is copyable for sharing

### Reconnect

- A disconnected client retries every 2 seconds (up to 3 attempts); the host keeps the room and session token during a match
- On success the host pushes a full snapshot (turn / phase / funds / map / units), so the match resumes from the breakpoint
- Manual leave / kick does not trigger auto-reconnect

### In-Game Chat

Press **Enter** during a match to open the chat box in the bottom-left, Enter to send, `ESC` to close. Chatting works even during the opponent's turn.

### LAN Play Steps

1. **Host**: Multiplayer → edit your name → **Create Room**, note the displayed **local IP** and port.
2. **Client**: Multiplayer → edit your name → enter the host's **IP and port** → **Join Room**.
3. Both click **Ready** in the room and the game starts automatically; all actions sync in real time.

### Remote Play via Port Forwarding

If the two players are not on the same LAN, use tools such as **Sakura Frp**, **BlueShield**, or **ZeroTier**.

**Example with Sakura Frp:**

1. Both players register on [Sakura Frp](https://www.natfrp.com/) and download the client.
2. **Host** creates a TCP tunnel on Sakura Frp with local port `26000`.
3. Sakura Frp provides a **remote address and port** (e.g. `example.natfrp.cc:26000`).
4. Share the remote address and port with the client.
5. **Client** enters the remote address (e.g. `example.natfrp.cc`) as the IP in the lobby and clicks **Join Room**.

**Other tools:**

- **ZeroTier**: creates a virtual LAN; join the network and connect via virtual IP (no port forwarding needed).
- **Radmin VPN**: similar to ZeroTier; join a network and play over the virtual IP.

## Core Rules

- **Unit Purchase**: three match scales (small 300 / medium 800 / large 1500 funds)
- **Movement**: land costs 1 MP, river costs 2, buildings only accessible by infantry
- **Ranged Damage Falloff**: damage decreases with distance (e.g., 4-pdr: 2 tiles=20, 3=15, 4=10)
- **Melee Counterattack**: the defender automatically counterattacks with the same damage (affected by water bonus and cover)
- **Cooperative Attack**: multiple adjacent friendly units attack together; damage is summed, counterattack is shared
- **Friendly Fire**: artillery ranged attacks hit friendly units along the projectile path (damage reduced by 10 in buildings)
- **Terrain Effects**:
  - River: +1 MP, no ranged attacks
  - Building cover: -10 damage for infantry inside; artillery cannot target units inside buildings
  - Water melee: Guards gain +10 melee damage in river
- **Move After Attack**: if movement points remain after attacking, you can switch back to move phase
- **Visual Move Range**: reachable tiles are highlighted when a unit is selected

## Unit Catalog

All units use **NATO-style white box symbols**; militia is hollow, others have black symbols.

| Unit | Sym | Cost | Spd | HP | Melee | Range(dmg) |
|------|:---:|------|-----|----|-------|------------|
| Line Inf | × | 20 | 3 | 50 | 20 | 10(1) / 5(2) |
| Militia | (hollow) | 10 | 2 | 40 | 15 | 5(1) |
| Guards | ✱ | 50 | 3 | 60 | 25 | 15(1) / 10(2) |
| Light Cav | / | 30 | 5 | 40 | 20 | - |
| Cavalry | // | 40 | 4 | 50 | 30 | - |
| Hvy Cav | ★ | 60 | 3 | 70 | 40 | - |
| 4-pdr | 4 | 100 | 2 | 30 | 10 | 20(2) / 15(3) / 10(4) |
| 8-pdr | 8 | 150 | 2 | 30 | 10 | 30(2) / 20(3) / 15(4) |
| 12-pdr | 12 | 200 | 1 | 30 | 10 | 40(2) / 30(3) / 20(4) |

## Mods & DLC

The built-in **mod loader** automatically loads `.lua` files from the `mods/` and `dlc/` folders.
See `mods/example_mod.lua` for a complete example.

### Mod Manager

Select **Mod Manager** from the main menu:

- **Enable / Disable**: toggle each mod individually (click the checkbox or press Space); the state is saved and persists across restarts
- **Enable All / Disable All / Reload**: batch operations and hot-reload (no restart needed)
- **Detail panel**: mod name, version, author, description, number of provided units
- **Open folders**: one-click access to the mod folder and the save folder
- **Error reporting**: failed mods are flagged with the error reason without affecting other mods
- **Conflict detection**: warns when multiple mods provide units with the same name

### Mod Format

Recommended format (return a table directly):

```lua
return {
    name = "Mod Name",
    version = "1.0.0",
    author = "Author",
    description = "Description",
    requires = {},                  -- dependency mod file names (optional; skipped if missing/disabled)

    units = {                       -- add/override unit definitions (optional)
        my_unit = {
            nameCN = "单位中文名", nameEN = "Unit EN",
            cost = 30, speed = 3, hp = 50,
            melee = 20, rangeDmg = { [1] = 10 }, range = 1,
            class = "infantry", color = { 0.8, 0.5, 0.2 }, symbol = "U",
        },
    },

    rules = {                       -- rule overrides (optional; apply to all matches, stacked by enable order)
        startFunds = 400,           -- starting funds (defaults to match scale)
        incomePerTurn = 20,         -- income per turn (default 0)
        maxUnits = 10,              -- max units per side (default: unlimited)
        buildingCover = 10,         -- building cover reduction (default 10)
        guardRiverBonus = 10,       -- guards river melee bonus (default 10)
        lineOfSight = true,         -- ranged attacks need clear line of sight (default true)
        riverBlocksRanged = true,   -- rivers block ranged attacks (default true)
        riverCost = 2,              -- river movement cost (default 2)
    },

    maps = {                        -- custom maps (optional; selectable on the map screen)
        narrow = {
            name = "Narrow Pass", cols = 12, rows = 8,
            data = {                -- string rows: 0=land 1=river 2=building
                "000000000000",
                "000111000000",
                "000100000200",
                "000000000000",
            },
        },
        -- or generate dynamically: generate = function(cols, rows) return grid end
    },

    hooks = {                       -- lifecycle hooks (optional)
        onLoad = function() end,        -- called when loaded
        onUnload = function() end,      -- called when unloaded
        onGameStart = function(game) end, -- called at match start (game = match object)
        onTurnStart = function(game) end, -- called when a side's turn begins
        onTurnEnd = function(game) end,   -- called when a side's turn ends
        onBuy = function(game, defKey, x, y) end, -- called when a unit is bought
        onUnitKilled = function(game, unit) end,  -- called when a unit is destroyed
    },

    -- ai = { update = function(game) end },  -- custom AI (optional; overrides the built-in bot)
}
```

External mod installation locations (auto-created by the game):
- Save directory: `%appdata%\\NapoleonWar\\mods\\` and `%appdata%\\NapoleonWar\\dlc\\`
- Next to the exe (dev environment): `mods/` and `dlc/`

## License

- **Code**: [Creative Commons BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/) — free to share and modify, but commercial use is prohibited, and derivatives must be open-sourced under the same license.
- **Font**: `Source Han Sans SC` under the [SIL Open Font License 1.1](http://scripts.sil.org/OFL) — free to use, embed, and redistribute.

## Credits

- Design & Development: [sx1922](https://github.com/sx1922)
- Engine: [LÖVE](https://love2d.org/)
