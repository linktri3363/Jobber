-- Six pretend FFXI windows, each running the real Jobber.lua, talking over a pretend IPC.
-- python tests/run.py tests/test_squad.lua
os.execute('rm -rf tests/tmp && mkdir -p tests/tmp')
dofile('tests/harness.lua')
local core = require('core')
local NAMES = {'Aaa', 'Bbb', 'Ccc', 'Ddd', 'Eee', 'Fff'}
local now, tasks, clients = 1000, {}, {}
os.clock = function() return now end
local real_schedule, real_sleep = coroutine.schedule, coroutine.sleep
local function spawn(fn, d) tasks[#tasks + 1] = {at = now + (d or 0), co = coroutine.create(fn)} end
local sleep = function(d) coroutine.yield(d) end
local function advance(sec)
	local stop = now + sec
	while now < stop do
		now = now + 0.05
		local due = {}
		for k = #tasks, 1, -1 do if tasks[k].at <= now then table.insert(due, 1, table.remove(tasks, k)) end end
		for _, t in ipairs(due) do
			local ok, d = coroutine.resume(t.co)
			if not ok then error(debug.traceback(t.co, d)) end
			if coroutine.status(t.co) ~= 'dead' then t.at = now + d; tasks[#tasks + 1] = t end
		end
		for _, c in ipairs(clients) do if c.on then c.events.prerender() end end
	end
end

local function client(name, o)
	local c = {name = name, events = {}, chat = {}, sent = {}, pokes = 0, hidden = 0, on = true,
		main = o.main, sub = o.sub, zone = o.zone or 252, house = o.house, dist = o.dist, status = 0, answer = o.answer ~= false, jobs = {}}
	for _, j in ipairs(core.JOBS) do c.jobs[j] = 99 end
	for _, j in ipairs(o.locked or {}) do c.jobs[j] = 0 end
	local env = setmetatable({}, {__index = _G})
	env._G = env
	env._addon = {}
	env.coroutine = setmetatable({schedule = spawn, sleep = sleep}, {__index = coroutine})
	env.windower = {
		addon_path = 'tests/tmp/',
		register_event = function(n, fn)
			local old = c.events[n]
			c.events[n] = old and function(...) local r = old(...); return fn(...) or r end or fn
		end,
		add_to_chat = function(_, s) c.chat[#c.chat + 1] = s end,
		dir_exists = function() return os.execute('test -d tests/tmp/data') == 0 end,
		create_dir = function() os.execute('mkdir -p tests/tmp/data') end,
		get_dir = function() os.execute('ls tests/tmp/data > tests/tmp/ls'); local t = {}; for f in io.lines('tests/tmp/ls') do t[#t + 1] = f end; return t end,
		get_windower_settings = function() return {ui_x_res = 1920, ui_y_res = 1080} end,
		send_ipc_message = function(m)
			for _, other in ipairs(clients) do if other ~= c and other.on then spawn(function() other.events['ipc message'](m) end, 0.02) end end
		end,
		ffxi = {
			get_info = function() return {logged_in = true, zone = c.zone, mog_house = c.house or false} end,
			get_player = function() return {name = name, main_job = c.main, sub_job = c.sub, jobs = c.jobs, status = c.status} end,
			get_mob_array = function() return c.dist and {{name = 'Nomad Moogle', id = 5, index = 6, valid_target = true, distance = c.dist ^ 2}} or {} end,
		},
	}
	local mods = {
		resources = {zones = {[252] = {en = 'Norg'}, [243] = {en = "Ru'Lude Gardens"}, [280] = {en = 'Mog Garden'}, [1] = {en = 'Port Windurst'}}},
		packets = {
			new = function(_, id, f) return {id = id, f = f} end,
			inject = function(p)
				if p.id == 0x01A then
					c.pokes = c.pokes + 1
					spawn(function() if c.events['incoming chunk'](0x02E) then c.hidden = c.hidden + 1 end end, 0.3)
				else
					local m, s = core.JOBS[p.f['Main Job'] or 0], core.JOBS[p.f['Sub Job'] or 0]
					c.sent[#c.sent + 1] = (m or '') .. '/' .. (s or '')
					if c.answer then spawn(function()
						local nm, ns = m or c.main, s or c.sub
						assert(nm ~= ns, name .. ' tried the same job twice')
						assert(c.house or c.zone == 280 or (c.dist and c.dist < 6), name .. ' changed away from a moogle')
						c.main, c.sub = nm, ns
						if c.events['job change'] then c.events['job change']() end
					end, 0.4) end
				end
			end,
		},
	}
	local loaded = {}
	env.require = function(m)
		if mods[m] then return mods[m] end
		if m == 'texts' or m == 'images' then return require(m) end
		if not loaded[m] then loaded[m] = setfenv(assert(loadfile(m .. '.lua')), env)() end
		return loaded[m]
	end
	setfenv(assert(loadfile('Jobber.lua')), env)()
	c.ui = loaded.ui
	clients[#clients + 1] = c
	c.events.load()
	function c:cmd(...) self.events['addon command'](...) end
	function c:click(id)
		local w = self.ui.win():get(id)
		assert(self.ui.win():is_shown(w), id .. ' is hidden')
		local x, y = self.ui.win():center(id)
		self.events.mouse(0, x, y, 0, false); self.events.mouse(1, x, y, 0, false); self.events.mouse(2, x, y, 0, false)
	end
	function c:text(id) return (self.ui.win():get(id).label:text():gsub('\\cs%b()', ''):gsub('\\cr', '')) end
	function c:type(s) for ch in s:gmatch('.') do
		for dik, k in pairs(loaded.linkui.KEYS) do if k[1] == ch and dik < 70 then self.events.keyboard(dik, true, 0, false); self.events.keyboard(dik, false, 0, false) break end end
	end; self.events.keyboard(28, true, 0, false) end
	return c
end
local n = 0
local function eq(a, b, what) n = n + 1; if a ~= b then error(('%s: got %s, wanted %s'):format(what, tostring(a), tostring(b)), 2) end end

local A = client('Aaa', {main = 'WAR', sub = 'NIN', dist = 3})
local B = client('Bbb', {main = 'WHM', sub = 'SCH', house = true, zone = 1})
local Cc = client('Ccc', {main = 'BRD', sub = 'WHM', zone = 280})
local D = client('Ddd', {main = 'COR', sub = 'NIN', dist = 12})
local E = client('Eee', {main = 'GEO', sub = 'RDM', dist = 3, answer = false})
local F = client('Fff', {main = 'RUN', sub = 'BLU', dist = 5.5, locked = {'PUP'}})
advance(3)

-- Build a profile by clicking
A:cmd()
advance(1)
for i, name in ipairs(NAMES) do eq(A:text('r_name' .. i), name, 'row ' .. i) end
eq(A:text('r_stat4'), 'too far from moogle', 'D too far')
eq(A:text('r_stat1'), 'ready (Nomad Moogle)', 'A ready')
A:click('new'); A:type('sortie')
eq(A:text('name'), '1/1  sortie', 'new profile')
A:click('r_main1'); A:click('job13'); A:click('job1')     -- NIN/WAR: the reverse of now
A:click('r_main2'); A:click('job4'); A:click('job5')      -- BLM/RDM
A:click('r_sub3'); A:click('job13')                       -- keep/NIN
A:click('r_main4'); A:click('job1'); A:click('job14')     -- WAR/DRG
A:click('r_main5'); A:click('job20')                      -- SCH/keep
A:click('r_main6'); A:click('job18')                      -- PUP: locked
assert(A.chat[#A.chat]:find('unlocked PUP')); A:click('job22'); A:click('job3')   -- RUN/WHM
eq(A:text('r_main1') .. A:text('r_sub1') .. A:text('r_main3') .. A:text('r_main6'), 'NINWARkeepRUN', 'boxes')

-- Load it from another character's chat: profiles are shared
advance(1)
B:cmd('load', 'Sortie')
advance(12)
eq(A.main .. A.sub, 'NINWAR', 'A'); eq(#A.sent, 3, 'A swapped through a spare job')
eq(A.pokes, 1, 'A spoke to the moogle once'); eq(A.hidden, 1, 'the Mog menu stayed hidden')
eq(B.main .. B.sub, 'BLMRDM', 'B'); eq(B.pokes, 0, 'no poke in a Mog House')
eq(Cc.main .. Cc.sub, 'BRDNIN', 'C'); eq(#Cc.sent, 1, 'C sub only')
eq(#D.sent, 0, 'D sent nothing'); eq(D.main, 'COR', 'D unchanged')
eq(#E.sent, 2, 'E asked twice'); eq(F.main .. F.sub, 'RUNWHM', 'F')
local line = B.chat[#B.chat]
assert(line:find('4 done') and line:find('Ddd %(too far from moogle%)') and line:find("Eee %(SCH didn't change%)"), line)

-- Retry only touches the two that failed
D.dist, E.answer = 2, true
B:cmd('retry'); advance(12)
eq(D.main .. D.sub, 'WARDRG', 'D'); eq(E.main .. E.sub, 'SCHRDM', 'E'); eq(#A.sent, 3, 'A left alone')
assert(B.chat[#B.chat]:find('loaded on 2'), B.chat[#B.chat])

-- Already set: nothing is sent
local before = #A.sent
A:click('load'); advance(6)
eq(#A.sent, before, 'nothing to send'); eq(A:text('r_stat1'), 'Done: already set', 'already set')

-- Someone logs off: says so, the rest still work
F.events.unload(); F.on = false
advance(35)
eq(A:text('r_stat6'), 'not logged in', 'F gone')
A:click('load'); advance(6)
assert(A:text('r_stat6'):find('not responding'), A:text('r_stat6'))
eq(A:text('retry'), 'Retry 1', 'retry button')

-- Walk off in the middle of a swap
A:cmd('save', 'Now'); advance(2)
B:cmd('load', 'Now'); advance(6)
A.main, A.sub = 'WAR', 'NIN'
A:cmd('sortie'); advance(1.5); A.dist = 20; advance(8)
assert(A:text('r_stat1'):find('too far'), A:text('r_stat1'))
A.dist = 3

-- Stop
A.main, A.sub, A.answer = 'WAR', 'NIN', false
A:cmd('sortie'); advance(1); A:cmd('stop'); advance(6)
assert(A:text('r_stat1'):find('stopped'), A:text('r_stat1'))
A.answer = true

-- Every label fits in its box
local linkui = require('linkui')
for _, w in ipairs(A.ui.win():widgets()) do if w.label and A.ui.win():is_shown(w) then
	for l in (w.label:text() .. '\n'):gmatch('(.-)\n') do
		local len, room = linkui.visible_len(l), linkui.chars(w.w, w.size or 10)
		if not w.center and len > room then error(w.id .. ' is too long: ' .. len .. ' > ' .. room .. ': ' .. l) end
	end
end end
if DUMP then DUMP(A.ui.win()) end

-- Window extras
A:click('copy'); eq(A:text('name'), '3/3  sortie copy', 'copy')
A:click('rename'); A:type('x'); eq(A:text('name'), '3/3  sortie copyx', 'rename')
A:click('delete'); A:click('delete'); eq(A:text('name'), '2/2  Now', 'delete')
A:click('current'); A:click('helpbtn'); A:click('helpbtn')
A:cmd('forget', 'fff'); advance(1); eq(A.ui.win():is_shown(A.ui.win():get('r_name6')), false, 'forgotten')
advance(1); A:cmd('list'); A:cmd('help'); A:cmd('button'); A:cmd('button'); A:cmd('button', 'reset')
A:click('close'); eq(A.ui.is_open(), false, 'closed')

-- A fresh start reads it all back
A.events.unload(); A.on = false
table.remove(clients, 1)
local A2 = client('Aaa', {main = 'WAR', sub = 'NIN', dist = 3})
advance(1); A2:cmd(); advance(1)
assert(A2:text('name'):find('/2  '), A2:text('name'))
os.execute('rm -rf tests/tmp'); os.remove('tests/linkui_buttons.txt')
print('squad: ' .. n .. ' checks passed')
