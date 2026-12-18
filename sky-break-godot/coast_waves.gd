extends RefCounted
## 破晓海岸 · 战斗时序（秒）

## 开始、结束、区段、指令
const BEATS := [
	[0,10,"海岸清扫","align"],
	[10,18,"诱导与换列","bait_then_tap"],
	[18,30,"镜像截击","read_crossing"],
	[30,35,"滩头回收","recover"],
	[35,51,"通道接力","enter_gap"],
	[51,57,"桥头整备","recover"],
	[57,75,"双岸破阵","gap_then_tap"],
	[75,84,"突破回报","payoff"],
	[84,88,"战前整备","rest"],
]

## 编号、入场、机型、数量、队形、航路、横坐标、偏转、攻击、射手数、补给位、角色、速度、耐久、间距
const FLIGHTS := [
	["R18F01",0.8,"mig29",3,"vee","straight",0,0,-1,0,1,"power_carrier",2.8,4.8,{"slot_pitch":2.7}],
	["R18F02",3.4,"mig29",6,"column","straight",-2.7,0,-1,0,-1,"score",5.6,2.4,{"slot_pitch":2.7}],
	["R18F03",8.5,"mig29",3,"vee","straight",0,0,100,3,-1,"ordinary",3.4,4.8,{"slot_pitch":2.7}],
	["R18F04",9.6,"f14",4,"grid2","straight",1.35,0,102,4,-1,"ordinary",2.8,7.2,{"slot_pitch":3.0}],
	["R18F05",12.2,"mig29",6,"grid","bank",0,2.6,100,5,-1,"ordinary",3.4,4.8,{"slot_pitch":2.7}],
	["R18F06",14.8,"f14",3,"vee","straight",0,0,102,3,-1,"ordinary",2.8,7.2,{"slot_pitch":3.0}],
	["R18F07",17,"mirage2000",5,"train","cross",6,-1,101,5,-1,"elite",6.2,4.8,{"slot_pitch":2.7}],
	["R18F08",18.4,"mig29",4,"grid2","straight",-1.35,0,101,4,-1,"ordinary",3.4,4.8,{"slot_pitch":2.7}],
	["R18F09",21.7,"mig29",4,"grid2","bank",1.3,-2.6,100,4,-1,"ordinary",3.4,4.8,{"slot_pitch":2.7}],
	["R18F10",24.5,"mirage2000",5,"train","cross",-6,1,101,5,-1,"elite",6.2,4.8,{"slot_pitch":2.7}],
	["R18F11",25.8,"mirage2000",5,"column","straight",2.7,0,-1,0,-1,"score",5.6,2.4,{"slot_pitch":2.7}],
	["R18F12",30,"mig29",3,"vee","straight",0,0,-1,0,1,"power_carrier",2.8,4.8,{"slot_pitch":2.7}],
	["R18F13",32,"f14",5,"column","straight",-2.7,0,-1,0,-1,"score",5.6,2.4,{"slot_pitch":3.0}],
	["R18F14",37.8,"mig29",4,"grid2","straight",-1.35,0,100,4,-1,"ordinary",3.4,4.8,{"slot_pitch":2.7}],
	["R18F15",40.5,"mirage2000",5,"train","cross",-6,1,101,5,-1,"elite",6.2,4.8,{"slot_pitch":2.7}],
	["R18F16",43.2,"mirage2000",4,"train","cross",6,-1,101,4,-1,"elite",6.2,4.8,{"slot_pitch":2.7}],
	["R18F17",47,"f14",4,"grid2","straight",1.35,0,102,4,-1,"ordinary",2.8,7.2,{"slot_pitch":3.0}],
	["R18F18",51.5,"mig29",4,"grid2","straight",1.35,0,-1,0,1,"power_carrier",2.8,4.8,{"slot_pitch":2.7}],
	["R18F19",53.5,"f14",3,"row","straight",0,0,-1,0,-1,"score",5.6,2.4,{"slot_pitch":3.0}],
	["R18F20",57.8,"mig29",6,"grid","straight",0,0,100,5,-1,"ordinary",3.4,4.8,{"slot_pitch":2.7}],
	["R18F21",59.2,"mirage2000",5,"train","cross",-6,1,101,5,-1,"elite",6.2,4.8,{"slot_pitch":2.7}],
	["R18F22",60.5,"f14",3,"column","straight",2.7,0,101,3,-1,"elite",6.2,4.8,{"slot_pitch":3.0}],
	["R18F23",63,"f14",5,"grid","straight",0,0,102,4,-1,"ordinary",2.8,7.2,{"slot_pitch":3.0}],
	["R18F24",67,"mirage2000",5,"train","cross",6,-1,101,5,-1,"elite",6.2,4.8,{"slot_pitch":2.7}],
	["R18F25",69,"mig29",6,"grid","bank",0,-2.6,102,3,-1,"ordinary",3.4,4.8,{"slot_pitch":2.7}],
	["R18F26",71,"mirage2000",4,"train","cross",-6,1,101,4,-1,"elite",6.2,4.8,{"slot_pitch":2.7}],
	["R18F27",75,"mig29",3,"vee","straight",0,0,-1,0,1,"power_carrier",2.8,4.8,{"slot_pitch":2.7}],
	["R18F28",77,"f14",6,"column","straight",-2.7,0,-1,0,-1,"score",5.6,2.4,{"slot_pitch":3.0}],
	["R18F29",78,"mig29",4,"grid2","straight",-1.35,0,-1,0,1,"power_carrier",2.8,4.8,{"slot_pitch":2.7}],
	["R18F30",81,"mirage2000",5,"column","straight",2.7,0,-1,0,-1,"score",5.6,2.4,{"slot_pitch":2.7}],
]

## 编号、入场、型号、横坐标、耐久、攻击、缺口、补给、开火时刻、节奏选项
const FIREPOINTS := [
	["R18K01",11,"su25",-3.35,24,100,0,true,[1.75,2.85]],
	["R18K02",19,"ah1z",3.35,28.8,106,0,true,[1.75,2.4,3.05,3.7]],
	["R18K03",35,"s300",3.35,24,10,-1.5,false,[2.05,3.25]],
	["R18K04",45,"t72",-3.35,24,0,0,false,[2.05,3.25]],
	["R18K05",57,"s300",-3.35,28.8,10,1.5,false,[2.05,3.25]],
	["R18K06",61,"ka52",3.35,28.8,107,0,true,[1.85,2.85,3.85],{"cadence":{"interval":1.0}}],
	["R18K07",65.5,"s300",3.35,28.8,10,-1.5,false,[2.05,3.25]],
	["R18K08",69,"su25",-3.35,24,101,0,true,[1.75,2.95]],
	["R18K09",75,"su25",-3.35,19.2,-1,0,true,[]],
	["R18K10",79,"ah1z",3.35,19.2,-1,0,true,[]],
]

const LENGTH := 88.0
