-- src/unitdefs.lua
local UnitDefs = {
    line_inf = {
        nameCN="线列步兵", nameEN="Line Inf",
        cost=20, speed=3, hp=50,
        melee=20,
        rangeDmg={[1]=10,[2]=5}, range=2,
        class="infantry", color={0.2,0.6,1}, symbol="×"
    },
    militia = {
        nameCN="民兵", nameEN="Militia",
        cost=10, speed=2, hp=40,
        melee=15,
        rangeDmg={[1]=5}, range=1,
        class="infantry", color={0.5,0.5,0.5}, symbol="□"
    },
    guard = {
        nameCN="近卫军", nameEN="Guards",
        cost=50, speed=3, hp=60,
        melee=25,
        rangeDmg={[1]=15,[2]=10}, range=2,
        class="infantry", color={0.8,0.2,0.2}, symbol="✱"
    },
    light_cav = {
        nameCN="轻骑兵", nameEN="Light Cav",
        cost=30, speed=5, hp=40,
        melee=20,
        rangeDmg={}, range=0,
        class="cavalry", color={0.9,0.7,0.2}, symbol="/"
    },
    cavalry = {
        nameCN="骑兵", nameEN="Cavalry",
        cost=40, speed=4, hp=50,
        melee=30,
        rangeDmg={}, range=0,
        class="cavalry", color={0.9,0.5,0.3}, symbol="//"
    },
    heavy_cav = {
        nameCN="重骑兵", nameEN="Hvy Cav",
        cost=60, speed=3, hp=70,
        melee=40,
        rangeDmg={}, range=0,
        class="cavalry", color={0.7,0.2,0.7}, symbol="★"
    },
    cannon_4 = {
        nameCN="4磅炮", nameEN="4-pdr",
        cost=100, speed=2, hp=30,
        melee=10,
        rangeDmg={[2]=20,[3]=15,[4]=10}, range=4,
        class="artillery", color={0.6,0.6,0.2}, symbol="4"
    },
    cannon_8 = {
        nameCN="8磅炮", nameEN="8-pdr",
        cost=150, speed=2, hp=30,
        melee=10,
        rangeDmg={[2]=30,[3]=20,[4]=15}, range=4,
        class="artillery", color={0.8,0.6,0.1}, symbol="8"
    },
    cannon_12 = {
        nameCN="12磅炮", nameEN="12-pdr",
        cost=200, speed=1, hp=30,
        melee=10,
        rangeDmg={[2]=40,[3]=30,[4]=20}, range=4,
        class="artillery", color={0.7,0.5,0.1}, symbol="12"
    },
}

return UnitDefs