--------------------------------------------------------------------------------------------------
-- core.lua - Jobber's rules: profiles, the order of job changes, and the messages between characters.
-- No Windower calls in here, so all of it can be tested outside the game.
-- Part of Jobber, by Linktri @ Asura. MIT License.
--------------------------------------------------------------------------------------------------
local core = {}

core.JOBS = {'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG',
	'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN'}
core.JOB_ID = {}
for id, job in ipairs(core.JOBS) do core.JOB_ID[job] = id end

core.RANGE = 6   -- yalms from a Nomad Moogle

-- Nomad Moogles that change jobs. (The one in Ru'Lude Gardens doesn't, so it isn't here.)
core.NOMAD_ZONES = {}
for _, z in ipairs({'Selbina', 'Mhaura', 'Rabao', 'Kazham', 'Norg', 'Tavnazian Safehold', 'Nashmau'}) do
	core.NOMAD_ZONES[z] = true
end

--------------------------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------------------------
function core.split(s, sep)
	local out = {}
	for field in (s .. sep):gmatch('(.-)' .. sep:gsub('%p', '%%%0')) do out[#out + 1] = field end
	return out
end

function core.clean_name(s)
	s = (s or ''):gsub('^%s+', ''):gsub('%s+$', ''):gsub('%s+', ' ')
	if s == '' or #s > 24 or s:find('[^%w %-_]') then return nil end
	return s
end

function core.find(profiles, name)
	name = (name or ''):lower()
	for k, p in ipairs(profiles) do if p.name:lower() == name then return p, k end end
	return nil
end

-- 'WHM/SCH', 'WHM/' or '/SCH' -> main, sub (nil = leave that one alone)
function core.parse_jobs(s)
	local a, b = (s or ''):upper():match('^%s*(%a*)%s*/%s*(%a*)%s*$')
	if not a then return nil, nil end
	return core.JOB_ID[a] and a or nil, core.JOB_ID[b] and b or nil
end
function core.jobs_text(j) return (j and j.main or '') .. '/' .. (j and j.sub or '') end
function core.has_jobs(j) return j ~= nil and (j.main ~= nil or j.sub ~= nil) end

--------------------------------------------------------------------------------------------------
-- Profiles: {{name = 'Sortie', jobs = {Linktri = {main = 'WHM', sub = 'SCH'}, ...}}, ...}
-- On disk:   [Sortie]
--            Linktri=WHM/SCH
--------------------------------------------------------------------------------------------------
function core.encode_profiles(profiles)
	local out = {'-- Jobber profiles, shared by all your characters.'}
	for _, p in ipairs(profiles) do
		out[#out + 1] = '[' .. p.name .. ']'
		local names = {}
		for name, j in pairs(p.jobs) do if core.has_jobs(j) then names[#names + 1] = name end end
		table.sort(names)
		for _, name in ipairs(names) do out[#out + 1] = name .. '=' .. core.jobs_text(p.jobs[name]) end
	end
	return table.concat(out, '\n') .. '\n'
end

function core.decode_profiles(text)
	local profiles, cur = {}, nil
	for line in (text or ''):gmatch('[^\r\n]+') do
		local head = line:match('^%s*%[(.-)%]%s*$')
		if head then
			local name = core.clean_name(head)
			cur = nil
			if name and not core.find(profiles, name) then
				cur = {name = name, jobs = {}}
				profiles[#profiles + 1] = cur
			end
		elseif cur then
			local who, jobs = line:match('^%s*(%a+)%s*=%s*(.-)%s*$')
			if who then
				local main, sub = core.parse_jobs(jobs)
				if main and main == sub then sub = nil end
				if main or sub then cur.jobs[who] = {main = main, sub = sub} end
			end
		end
	end
	return profiles
end

-- Put a job in a slot. If the other slot already has it, the two trade places.
function core.set_job(jobs, slot, job)
	local other = slot == 'main' and 'sub' or 'main'
	if job and jobs[other] == job then jobs[other] = jobs[slot] end
	jobs[slot] = job
end

--------------------------------------------------------------------------------------------------
-- The order to change jobs in. Main and sub can never be the same job, even for a moment.
-- cur, want: {main, sub} (nil in want = leave alone). levels: {WAR = 99, ...}; 0 or nil = not unlocked.
-- Returns a list of {slot = 'main' or 'sub', job = 'WHM', temp = true or nil}, or nil and the reason.
--------------------------------------------------------------------------------------------------
function core.plan(cur, want, levels)
	for _, slot in ipairs({'main', 'sub'}) do
		local job = want[slot]
		if job and (levels[job] or 0) <= 0 then return nil, job .. ' not unlocked' end
	end
	local main, sub = want.main or cur.main, want.sub or cur.sub
	if main == sub then
		return nil, main .. ' is already its ' .. (want.main and 'sub' or 'main')
	end
	local steps = {}
	local function step(slot, job, temp) steps[#steps + 1] = {slot = slot, job = job, temp = temp} end

	if main == cur.sub and main ~= cur.main then
		if sub == cur.main then
			-- trading places: park the sub on some other job first
			local spare
			for _, job in ipairs(core.JOBS) do
				if job ~= main and job ~= sub and (levels[job] or 0) > 0 then spare = job break end
			end
			if not spare then return nil, 'no spare job to swap with' end
			step('sub', spare, true)
			step('main', main)
			step('sub', sub)
		else
			step('sub', sub)     -- free the job up, then take it as main
			step('main', main)
		end
	else
		if main ~= cur.main then step('main', main) end
		if sub ~= cur.sub then step('sub', sub) end
	end
	return steps
end

--------------------------------------------------------------------------------------------------
-- Can this character change jobs where it stands?
-- w: {mog_house, zone (English name), status, nomad (distance in yalms to the nearest Nomad Moogle, or nil)}
--------------------------------------------------------------------------------------------------
function core.where(w)
	if w.status == 1 then return false, 'fighting' end
	if w.status == 2 or w.status == 3 then return false, 'KO\'d' end
	if w.status == 4 then return false, 'talking to an NPC' end
	if w.mog_house or w.zone == 'Mog Garden' then return true, 'house' end
	if not core.NOMAD_ZONES[w.zone or ''] then return false, 'no moogle here' end
	if w.nomad and w.nomad < core.RANGE then return true, 'nomad' end
	return false, 'too far from moogle'
end

--------------------------------------------------------------------------------------------------
-- Messages between characters (Windower IPC: every other FFXI window on this PC)
--------------------------------------------------------------------------------------------------
core.TAG = 'jobber1'

function core.message(...)
	local t = {core.TAG, ...}
	for k = 1, #t do t[k] = tostring(t[k]):gsub('|', '/') end
	return table.concat(t, '|')
end

function core.read_message(msg)
	local f = core.split(msg or '', '|')
	if table.remove(f, 1) ~= core.TAG then return nil end
	return table.remove(f, 1), f
end

-- {WAR = 99, ...} <-> 'WAR:99,WHM:99'
function core.levels_text(levels)
	local out = {}
	for _, job in ipairs(core.JOBS) do
		if (levels[job] or 0) > 0 then out[#out + 1] = job .. ':' .. levels[job] end
	end
	return table.concat(out, ',')
end
function core.read_levels(s)
	local t = {}
	for job, lv in (s or ''):gmatch('(%u%u%u):(%d+)') do if core.JOB_ID[job] then t[job] = tonumber(lv) end end
	return t
end

-- {Linktri = {main, sub}} <-> 'Linktri=WHM/SCH,Mule=/NIN'
function core.orders_text(jobs)
	local out = {}
	for name, j in pairs(jobs) do if core.has_jobs(j) then out[#out + 1] = name .. '=' .. core.jobs_text(j) end end
	table.sort(out)
	return table.concat(out, ',')
end
function core.read_orders(s)
	local t = {}
	for name, jobs in (s or ''):gmatch('(%a+)=([%a/]+)') do
		local main, sub = core.parse_jobs(jobs)
		if main or sub then t[name] = {main = main, sub = sub} end
	end
	return t
end

--------------------------------------------------------------------------------------------------
-- key=value files (one per character)
--------------------------------------------------------------------------------------------------
function core.encode_pairs(t)
	local keys, out = {}, {}
	for k in pairs(t) do keys[#keys + 1] = k end
	table.sort(keys)
	for _, k in ipairs(keys) do out[#out + 1] = k .. '=' .. tostring(t[k]) end
	return table.concat(out, '\n') .. '\n'
end
function core.decode_pairs(text)
	local t = {}
	for line in (text or ''):gmatch('[^\r\n]+') do
		local k, v = line:match('^([%w_]+)=(.*)$')
		if k then t[k] = v end
	end
	return t
end

return core
