/* Interactive tactical sandbox for the landing page. */
(function () {
  "use strict";

  var root = document.querySelector("[data-sim]");
  if (!root) return;

  var boardEl = root.querySelector("[data-sim-board]");
  var infoEl = root.querySelector("[data-sim-info]");
  var statusEl = root.querySelector("[data-sim-status]");
  var turnEl = root.querySelector("[data-sim-turn]");
  var resetButton = root.querySelector("[data-sim-reset]");
  var autoButton = root.querySelector("[data-sim-auto]");
  if (!boardEl) return;

  var COLS = 10;
  var ROWS = 6;
  var terrain = [
    "0000000000",
    "0011000000",
    "0000002000",
    "0000200000",
    "0000000000",
    "0000011000"
  ];

  var baseUnits = [
    { id: "f1", side: "fr", type: "inf", name: "线列步兵", en: "Line Infantry", symbol: "×", x: 1, y: 2, hp: 50, maxHp: 50, speed: 3, range: 2, dmg: 10, color: "#3f73a3" },
    { id: "f2", side: "fr", type: "cav", name: "轻骑兵", en: "Light Cavalry", symbol: "//", x: 2, y: 4, hp: 40, maxHp: 40, speed: 5, range: 0, dmg: 20, color: "#c39a46" },
    { id: "f3", side: "fr", type: "art", name: "8 磅炮", en: "8-pdr", symbol: "8", x: 1, y: 1, hp: 30, maxHp: 30, speed: 2, range: 4, dmg: 20, color: "#a8863f" },
    { id: "e1", side: "en", type: "inf", name: "线列步兵", en: "Line Infantry", symbol: "×", x: 8, y: 2, hp: 50, maxHp: 50, speed: 3, range: 2, dmg: 10, color: "#9b473b" },
    { id: "e2", side: "en", type: "guard", name: "近卫军", en: "Guards", symbol: "✱", x: 8, y: 4, hp: 60, maxHp: 60, speed: 3, range: 2, dmg: 15, color: "#8e3b32" },
    { id: "e3", side: "en", type: "art", name: "8 磅炮", en: "8-pdr", symbol: "8", x: 9, y: 1, hp: 30, maxHp: 30, speed: 2, range: 4, dmg: 20, color: "#8a5b35" }
  ];

  var units = [];
  var selectedId = null;
  var moveSet = {};
  var attackSet = {};
  var cells = {};
  var timers = [];

  function key(x, y) {
    return x + "," + y;
  }

  function terrainAt(x, y) {
    if (x < 0 || x >= COLS || y < 0 || y >= ROWS) return "1";
    return terrain[y].charAt(x);
  }

  function terrainName(x, y) {
    var t = terrainAt(x, y);
    if (t === "1") return "河流";
    if (t === "2") return "建筑";
    return "草地";
  }

  function unitAt(x, y) {
    for (var i = 0; i < units.length; i++) {
      if (units[i].x === x && units[i].y === y) return units[i];
    }
    return null;
  }

  function selectedUnit() {
    if (!selectedId) return null;
    for (var i = 0; i < units.length; i++) {
      if (units[i].id === selectedId) return units[i];
    }
    return null;
  }

  function unitName(unit) {
    return unit.side === "fr" ? "法军" : "联军";
  }

  function terrainCost(unit, x, y) {
    var t = terrainAt(x, y);
    if (t === "1") return unit.type === "inf" ? 2 : Infinity;
    if (t === "2") return unit.type === "inf" ? 1 : Infinity;
    return 1;
  }

  function reachable(unit) {
    var dist = {};
    var queue = [{ x: unit.x, y: unit.y, d: 0 }];
    dist[key(unit.x, unit.y)] = 0;
    while (queue.length) {
      var cur = queue.shift();
      var dirs = [[1, 0], [-1, 0], [0, 1], [0, -1]];
      for (var i = 0; i < dirs.length; i++) {
        var nx = cur.x + dirs[i][0];
        var ny = cur.y + dirs[i][1];
        if (nx < 0 || nx >= COLS || ny < 0 || ny >= ROWS) continue;
        var blocker = unitAt(nx, ny);
        if (blocker && blocker.id !== unit.id) continue;
        var cost = terrainCost(unit, nx, ny);
        if (!isFinite(cost)) continue;
        var nd = cur.d + cost;
        if (nd > unit.speed) continue;
        var k = key(nx, ny);
        if (dist[k] === undefined || nd < dist[k]) {
          dist[k] = nd;
          queue.push({ x: nx, y: ny, d: nd });
        }
      }
    }
    delete dist[key(unit.x, unit.y)];
    return dist;
  }

  function attackable(unit) {
    var out = {};
    var maxRange = unit.range === 0 ? 1 : unit.range;
    for (var i = 0; i < units.length; i++) {
      var other = units[i];
      if (other.side === unit.side) continue;
      var d = Math.abs(other.x - unit.x) + Math.abs(other.y - unit.y);
      if (d <= maxRange) out[key(other.x, other.y)] = true;
    }
    return out;
  }

  function clearTimers() {
    timers.forEach(function (timer) { window.clearTimeout(timer); });
    timers = [];
  }

  function later(fn, delay) {
    timers.push(window.setTimeout(fn, delay));
  }

  function setStatus(text) {
    if (statusEl) statusEl.textContent = text;
  }

  function renderInfo() {
    var unit = selectedUnit();
    if (!infoEl) return;
    if (!unit) {
      infoEl.innerHTML = '<p class="sim-placeholder">选择一支法军单位开始推演。</p>';
      return;
    }
    infoEl.innerHTML =
      '<div class="sim-unit-top"><span>' + unitName(unit) + ' · ' + (unit.type === "inf" ? "步兵" : unit.type === "cav" ? "骑兵" : "火炮") + '</span><span>' + unit.hp + ' / ' + unit.maxHp + ' HP</span></div>' +
      '<h3>' + unit.name + '<small>' + unit.en + '</small></h3>' +
      '<dl class="sim-unit-stats">' +
      '<div><dt>移动</dt><dd>' + unit.speed + '</dd></div>' +
      '<div><dt>射程</dt><dd>' + (unit.range === 0 ? "近战" : unit.range) + '</dd></div>' +
      '<div><dt>伤害</dt><dd>' + unit.dmg + '</dd></div>' +
      '</dl>';
  }

  function render() {
    for (var y = 0; y < ROWS; y++) {
      for (var x = 0; x < COLS; x++) {
        var cell = cells[key(x, y)];
        if (!cell) continue;
        var t = terrainAt(x, y);
        cell.setAttribute("data-terrain", t);
        var classes = "sim-cell" + ((x + y) % 2 ? " is-alt" : "");
        if (selectedId && moveSet[key(x, y)]) classes += " is-move";
        if (selectedId && attackSet[key(x, y)]) classes += " is-attack";
        var unit = unitAt(x, y);
        if (unit && unit.id === selectedId) classes += " is-selected";
        cell.className = classes;

        var label = "第 " + (y + 1) + " 行第 " + (x + 1) + " 列，" + terrainName(x, y);
        if (unit) label += "，" + unitName(unit) + unit.name + "，HP " + unit.hp;
        cell.setAttribute("aria-label", label);

        var old = cell.querySelector(".sim-token");
        if (old) old.remove();
        if (unit) {
          var token = document.createElement("span");
          token.className = "sim-token";
          token.style.setProperty("--token-color", unit.color);
          token.style.setProperty("--hp", Math.max(0, Math.round(unit.hp / unit.maxHp * 100)) + "%");
          token.innerHTML = '<span aria-hidden="true">' + unit.symbol + '</span><span class="sim-token-hp"><i></i></span>';
          cell.appendChild(token);
        }
      }
    }
    renderInfo();
  }

  function refreshRanges() {
    var unit = selectedUnit();
    moveSet = {};
    attackSet = {};
    if (unit && unit.side === "fr" && !unit.hasAttacked) {
      if (!unit.hasMoved) moveSet = reachable(unit);
      if (!unit.hasAttacked) attackSet = attackable(unit);
    }
    render();
  }

  function select(unit) {
    selectedId = unit.id;
    setStatus(unit.name + "已就位。金色菱形为可移动范围，红色菱形为可攻击目标。");
    refreshRanges();
  }

  function deselect() {
    selectedId = null;
    moveSet = {};
    attackSet = {};
    render();
  }

  function move(unit, x, y) {
    unit.x = x;
    unit.y = y;
    unit.hasMoved = true;
    setStatus(unit.name + "移动到 (" + (x + 1) + ", " + (y + 1) + ")。选择红色目标发起攻击。");
    unit.highlight = true;
    refreshRanges();
    var token = cells[key(x, y)].querySelector(".sim-token");
    if (token) {
      token.classList.add("is-hit");
      later(function () { token.classList.remove("is-hit"); }, 420);
    }
  }

  function attack(unit, target) {
    var damage = unit.dmg;
    target.hp = Math.max(0, target.hp - damage);
    unit.hasAttacked = true;
    setStatus(unit.name + "攻击" + target.name + "，造成 " + damage + " 点伤害" + (target.hp <= 0 ? "，目标被击溃。" : "，目标剩余 " + target.hp + " HP。"));
    refreshRanges();

    var cell = cells[key(target.x, target.y)];
    var token = cell && cell.querySelector(".sim-token");
    if (token) {
      token.classList.add("is-hit");
      var float = document.createElement("span");
      float.className = "damage-float";
      float.textContent = "−" + damage;
      cell.appendChild(float);
      later(function () {
        if (token) token.classList.remove("is-hit");
        if (float.parentNode) float.parentNode.removeChild(float);
      }, 720);
    }

    if (target.hp <= 0) {
      later(function () {
        units = units.filter(function (u) { return u.id !== target.id; });
        refreshRanges();
      }, 420);
    }

    later(function () {
      if (selectedId === unit.id) deselect();
      if (units.some(function (u) { return u.side === "en"; })) {
        setStatus("推演继续：你已击伤一支敌军。点击其它法军单位，尝试不同的进攻路线。");
      } else {
        setStatus("全部敌军已被击溃。点击「重置推演」再来一次。");
      }
    }, 900);
  }

  function onCellClick(x, y) {
    var unit = unitAt(x, y);
    if (unit && unit.side === "fr" && !unit.hasAttacked) {
      select(unit);
      return;
    }
    var selected = selectedUnit();
    if (!selected) return;
    var k = key(x, y);
    if (moveSet[k]) {
      move(selected, x, y);
      return;
    }
    if (attackSet[k] && unit && unit.side === "en") {
      attack(selected, unit);
      return;
    }
    if (!unit) {
      deselect();
      setStatus("已取消选择。点击蓝色单位重新开始。");
    }
  }

  function buildBoard() {
    boardEl.innerHTML = "";
    for (var y = 0; y < ROWS; y++) {
      for (var x = 0; x < COLS; x++) {
        var cell = document.createElement("button");
        cell.type = "button";
        cell.className = "sim-cell";
        cell.setAttribute("role", "gridcell");
        cell.setAttribute("data-x", x);
        cell.setAttribute("data-y", y);
        cell.addEventListener("click", (function (cx, cy) {
          return function () { onCellClick(cx, cy); };
        })(x, y));
        cells[key(x, y)] = cell;
        boardEl.appendChild(cell);
      }
    }
  }

  function reset() {
    clearTimers();
    units = baseUnits.map(function (unit) {
      return Object.assign({}, unit, { hasMoved: false, hasAttacked: false });
    });
    selectedId = null;
    moveSet = {};
    attackSet = {};
    if (turnEl) turnEl.textContent = "第 1 回合";
    setStatus("点击左侧蓝色单位，查看它的移动与攻击范围。");
    render();
  }

  function autoDemo() {
    reset();
    later(function () {
      var cav = units.filter(function (u) { return u.id === "f2"; })[0];
      if (!cav) return;
      select(cav);
      setStatus("自动演示：轻骑兵正在寻找侧翼。");
    }, 300);
    later(function () {
      var cav = units.filter(function (u) { return u.id === "f2"; })[0];
      if (cav) move(cav, 7, 4);
      setStatus("轻骑兵已绕到近卫军侧翼，进入冲锋距离。");
    }, 1100);
    later(function () {
      var cav = units.filter(function (u) { return u.id === "f2"; })[0];
      var guard = units.filter(function (u) { return u.id === "e2"; })[0];
      if (cav && guard) attack(cav, guard);
    }, 2100);
  }

  if (resetButton) resetButton.addEventListener("click", reset);
  if (autoButton) autoButton.addEventListener("click", autoDemo);

  buildBoard();
  reset();
})();
