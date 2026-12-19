-- python tests/run.py tests/test_core.lua
local core = require('core')
local n = 0
local function eq(a, b, what) n = n + 1; if a ~= b then error(('%s: got %s, wanted %s'):format(what, tostring(a), tostring(b)), 2) end end

local ALL = {}
for _, j in ipairs(core.JOBS) do ALL[j] = 99 end

-- Every start and every target: each step keeps main and sub different, and it ends in the right place
for _, cm in ipairs(core.JOBS) do for _, cs in ipairs({false, unpack(core.JOBS)}) do if cm ~= cs then
	for _, wm in ipairs({false, unpack(core.JOBS)}) do for _, ws in ipairs({false, unpack(core.JOBS)}) do if not wm or wm ~= ws then
		local want = {main = wm or nil, sub = ws or nil}
		local steps, why = core.plan({main = cm, sub = cs or nil}, want, ALL)
		local tm, ts = wm or cm, ws or cs
		if tm == ts then assert(not steps and why) else
			assert(steps, why)
			local now = {main = cm, sub = cs}
			for _, st in ipairs(steps) do
				now[st.slot] = st.job
				if now.main == now.sub then error('same job twice') end
			end
			if now.main ~= tm or now.sub ~= ts then error(cm .. ' to ' .. tm) end
			assert(#steps <= 3)
			n = n + 1
		end
	end end end
end end end
eq(#core.plan({main = 'WAR', sub = 'NIN'}, {main = 'NIN', sub = 'WAR'}, ALL), 3, 'swap')
eq(#core.plan({main = 'WAR', sub = 'NIN'}, {main = 'WAR', sub = 'NIN'}, ALL), 0, 'nothing to do')
eq(select(2, core.plan({main = 'WAR'}, {main = 'RUN'}, {WAR = 99})), 'RUN not unlocked', 'locked')

-- Where
eq(core.where{mog_house = true, zone = 'Port Windurst', status = 0}, true, 'mog house')
eq(core.where{zone = 'Mog Garden', status = 0}, true, 'garden')
eq(core.where{zone = 'Norg', status = 0, nomad = 5.9}, true, 'near')
eq(core.where{zone = 'Norg', status = 0, nomad = 6}, false, 'just too far')
eq(core.where{zone = 'Norg', status = 0}, false, 'no moogle in sight')
eq(core.where{zone = "Ru'Lude Gardens", status = 0, nomad = 1}, false, 'the Ru\'Lude moogle')
eq(core.where{mog_house = true, status = 4}, false, 'in a menu')

-- Files and messages
local text = core.encode_profiles({{name = 'Sortie', jobs = {Aa = {main = 'WHM', sub = 'SCH'}, Bb = {sub = 'NIN'}, Cc = {}}}, {name = 'Empty', jobs = {}}})
local back = core.decode_profiles(text)
eq(#back, 2, 'two profiles'); eq(back[1].jobs.Aa.main, 'WHM', 'main'); eq(back[1].jobs.Bb.main, nil, 'keep'); eq(back[1].jobs.Bb.sub, 'NIN', 'sub')
eq(back[1].jobs.Cc, nil, 'nothing set'); eq(core.encode_profiles(back), text, 'round trip')
eq(#core.decode_profiles('garbage\n[Ok]\r\nAa=XXX/YYY\nBb=WAR/WAR\n'), 1, 'junk ignored')
eq(#core.decode_profiles(nil), 0, 'no file')
local o = core.read_orders(core.orders_text(back[1].jobs))
eq(o.Aa.sub, 'SCH', 'orders'); eq(o.Bb.main, nil, 'orders keep')
local kind, f = core.read_message(core.message('state', 'Aa', '', 'x|y'))
eq(kind, 'state', 'kind'); eq(f[2], '', 'empty field'); eq(f[3], 'x/y', 'bar cleaned')
eq(core.read_message('other|hi'), nil, 'not ours')
eq(core.decode_pairs(core.encode_pairs{profile = 'a b', x = 5}).profile, 'a b', 'pairs')
local j = {main = 'WHM', sub = 'NIN'}
core.set_job(j, 'main', 'NIN'); eq(j.main .. j.sub, 'NINWHM', 'trade places')
eq(core.clean_name('  a  b '), 'a b', 'name'); eq(core.clean_name('[x]'), nil, 'bad name')
print('core: ' .. n .. ' checks passed')
