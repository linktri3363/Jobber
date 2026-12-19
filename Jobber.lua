--[[
Jobber - change jobs on all your characters at once, from saved profiles.
By Linktri @ Asura. MIT License.

//jobber                  open or close the window
//jobber load <profile>   change everyone's jobs (or just //jobber <profile>)
//jobber help             all commands

Load Jobber on every character. The FFXI windows talk to each other through Windower, so they must
all be on the same PC. Each character checks its own surroundings and changes its own jobs: only
inside a Mog House or Mog Garden, or within 6 yalms of a Nomad Moogle.

The moogle and job change packets were worked out from JobChange by Sammeh and Akaden. Thank you!
]]
_addon.name = 'Jobber'
_addon.author = 'Linktri @ Asura'
_addon.version = '1.0.0'
_addon.commands = {'jobber', 'jb'}

local packets = require('packets')
local res = require('resources')
local core = require('core')
local UI = require('ui')

-- Seconds
local T = {
	gap = 0.5,        -- between one job change and the next
	resend = 2,       -- ask again if the job hasn't changed
	give_up = 5,      -- then stop trying
	moogle = 1.5,     -- wait this long for a Nomad Moogle to answer
	answer = 4,       -- a character that says nothing for this long isn't there
	finish = 30,      -- longest a character may take to finish
	refresh = 2,      -- how often the open window asks everyone how they are
	gone = 7,         -- no news for this long = not logged in
}

local function msg(s) windower.add_to_chat(207, 'Jobber: ' .. s) end

--------------------------------------------------------------------------------------------------
-- Files. Every character writes only its own file, so six windows never overwrite each other.
--   data/profiles.txt       the profiles, shared
--   data/char_<Name>.txt    that character's jobs and window settings
--------------------------------------------------------------------------------------------------
local DATA = windower.addon_path .. 'data/'

local function read_file(path)
	local f = io.open(path, 'r')
	if not f then return nil end
	local s = f:read('*a')
	f:close()
	return s
end
local function write_file(path, s)
	if not windower.dir_exists(DATA) then windower.create_dir(DATA) end
	local f = io.open(path, 'w')
	if not f then msg('Could not write ' .. path) return false end
	f:write(s)
	f:close()
	return true
end

local me                 -- this character's name, nil until logged in
local settings           -- window settings for this character
local profiles = {}
local roster = {}        -- name -> {main, sub, levels, ok, why, seen}; seen = os.clock() of the last news
local run                -- the profile being loaded from this window
local job_token = 0      -- goes up to cancel a job change in progress

local function player() return windower.ffxi.get_player() end

local function save_char()
	if not me or not settings then return end
	local r = roster[me] or {}
	write_file(DATA .. 'char_' .. me .. '.txt', core.encode_pairs({
		main = r.main or '', sub = r.sub or '', levels = core.levels_text(r.levels or {}),
		x = settings.pos.x, y = settings.pos.y, button_x = settings.button.x, button_y = settings.button.y,
		button_placed = settings.button.placed and 1 or 0, show_button = settings.show_button and 1 or 0,
		show_help = settings.show_help and 1 or 0, profile = settings.profile or '',
	}))
end

local function load_settings(t)
	local n = tonumber
	settings = {
		pos = {x = n(t.x) or 300, y = n(t.y) or 180},
		button = {x = n(t.button_x) or -9999, y = n(t.button_y) or -9999, placed = t.button_placed == '1'},
		show_button = t.show_button ~= '0', show_help = t.show_help ~= '0',
		profile = t.profile or '', font = 'Consolas', font_size = 10,
	}
	function settings:save() save_char() end
end

local function load_profiles() profiles = core.decode_profiles(read_file(DATA .. 'profiles.txt')) end

-- Characters that have used Jobber before, even if they aren't logged in now
local function load_roster()
	if not windower.dir_exists(DATA) then return end
	for _, file in pairs(windower.get_dir(DATA) or {}) do
		local name = tostring(file):match('^char_(%a+)%.txt$')
		if name and not roster[name] then
			local t = core.decode_pairs(read_file(DATA .. file))
			roster[name] = {main = t.main ~= '' and t.main or nil, sub = t.sub ~= '' and t.sub or nil,
				levels = core.read_levels(t.levels), seen = nil}
		end
	end
end

--------------------------------------------------------------------------------------------------
-- This character: jobs, and whether it can change them here
--------------------------------------------------------------------------------------------------
local function nearest_nomad()
	local best, best_d
	for _, m in pairs(windower.ffxi.get_mob_array() or {}) do
		if m.name == 'Nomad Moogle' and m.valid_target and m.distance then
			local d = math.sqrt(m.distance)   -- Windower gives the distance squared
			if not best_d or d < best_d then best, best_d = m, d end
		end
	end
	return best, best_d
end

local function look_around()
	local info, p = windower.ffxi.get_info(), player()
	if not p or not info then return false, 'not ready' end
	local zone = res.zones[info.zone] and res.zones[info.zone].en
	local npc, dist
	if not info.mog_house and core.NOMAD_ZONES[zone or ''] then npc, dist = nearest_nomad() end
	local ok, why = core.where({mog_house = info.mog_house, zone = zone, status = p.status, nomad = dist})
	return ok, why, ok and why == 'nomad' and npc or nil
end

local function current_jobs()
	local p = player()
	if not p then return nil end
	local function job(j) return core.JOB_ID[j or ''] and j or nil end
	return {main = job(p.main_job), sub = job(p.sub_job)}, p.jobs or {}
end

local function update_self()
	local cur, levels = current_jobs()
	if not me or not cur then return false end
	local old, ok, why = roster[me] or {}, look_around()
	local changed = old.main ~= cur.main or old.sub ~= cur.sub
		or core.levels_text(old.levels or {}) ~= core.levels_text(levels)
	roster[me] = {main = cur.main, sub = cur.sub, levels = levels, ok = ok, why = why, seen = os.clock()}
	if changed then save_char() end
	return true
end

local function send(...) windower.send_ipc_message(core.message(...)) end

local function announce()
	if not update_self() then return end
	local r = roster[me]
	send('state', me, r.main or '', r.sub or '', r.ok and 1 or 0, r.why or '', core.levels_text(r.levels))
end

--------------------------------------------------------------------------------------------------
-- Changing this character's jobs
--------------------------------------------------------------------------------------------------
local moogle_wait = 0    -- until when the moogle's "open the Mog menu" answer is ours to hide
local moogle_answered = false

windower.register_event('incoming chunk', function(id)
	if id == 0x02E and os.clock() < moogle_wait then
		moogle_wait, moogle_answered = 0, true
		return true   -- don't pop the Mog House menu open
	end
end)

local function talk_to(npc)
	moogle_answered, moogle_wait = false, os.clock() + 3
	packets.inject(packets.new('outgoing', 0x01A, {['Target'] = npc.id, ['Target Index'] = npc.index}))
	local stop = os.clock() + T.moogle
	while not moogle_answered and os.clock() < stop do coroutine.sleep(0.1) end
	coroutine.sleep(0.2)
end

local function send_job(step)
	packets.inject(packets.new('outgoing', 0x100, {
		[step.slot == 'main' and 'Main Job' or 'Sub Job'] = core.JOB_ID[step.job]}))
end

-- Send one change and wait until the game shows it. Asks a second time if nothing happens.
local function do_step(step, token)
	local start, resent = os.clock(), false
	send_job(step)
	while os.clock() - start < T.give_up do
		coroutine.sleep(0.1)
		if token ~= job_token then return false, 'stopped' end
		local cur = current_jobs()
		if cur and cur[step.slot] == step.job then return true end
		if not resent and os.clock() - start >= T.resend then
			resent = true
			if not look_around() then return false, 'moved away' end
			send_job(step)
		end
	end
	return false, step.job .. ' didn\'t change'
end

-- tell(state, text): state is 'work', 'done' or 'fail'
local function change_jobs(want, tell)
	job_token = job_token + 1
	local token = job_token
	local cur, levels = current_jobs()
	if not cur then return tell('fail', 'not ready') end
	local steps, why = core.plan(cur, want, levels)
	if not steps then return tell('fail', why) end
	if #steps == 0 then return tell('done', 'already set') end
	local ok, reason, npc = look_around()
	if not ok then return tell('fail', reason) end
	tell('work', 'changing')
	if npc then talk_to(npc) end
	for k, step in ipairs(steps) do
		if token ~= job_token then return tell('fail', 'stopped') end
		-- check again before every change: the character may have walked off
		local still, r = look_around()
		if not still then return tell('fail', r) end
		local good, err = do_step(step, token)
		if not good then return tell('fail', err) end
		if k < #steps then coroutine.sleep(T.gap) end
	end
	tell('done', core.jobs_text(current_jobs()))
	announce()
end

--------------------------------------------------------------------------------------------------
-- Loading a profile for everyone
--------------------------------------------------------------------------------------------------
local finish_check

local function set_status(id, name, state, text)
	if not run or run.id ~= id or not run.status[name] then return end
	local s = run.status[name]
	if s.state == 'done' or s.state == 'fail' then return end
	s.state, s.text = state, text
	finish_check()
end

finish_check = function()
	UI.render()
	if not run or run.over then return end
	local good, bad = 0, {}
	for name, s in pairs(run.status) do
		if s.state == 'done' then good = good + 1
		elseif s.state == 'fail' then bad[#bad + 1] = name .. ' (' .. s.text .. ')'
		else return end
	end
	run.over = true
	table.sort(bad)
	if #bad == 0 then msg(('"%s" loaded on %d character%s.'):format(run.name, good, good == 1 and '' or 's'))
	else msg(('"%s": %d done. Not changed: %s. //jobber retry tries them again.'):format(run.name, good, table.concat(bad, ', '))) end
end

local function start_run(name, jobs)
	local orders, count = {}, 0
	for who, j in pairs(jobs) do
		if core.has_jobs(j) then orders[who] = {main = j.main, sub = j.sub}; count = count + 1 end
	end
	if count == 0 then msg('"' .. name .. '" has no jobs set yet.') return end
	local id = me .. os.time() .. math.random(1000, 9999)
	run = {id = id, name = name, jobs = orders, status = {}, over = false}
	for who in pairs(orders) do run.status[who] = {state = 'wait', text = 'asking'} end
	msg(('Loading "%s" on %d character%s.'):format(name, count, count == 1 and '' or 's'))
	send('go', id, me, core.orders_text(orders))
	if orders[me] then
		coroutine.schedule(function()
			change_jobs(orders[me], function(state, text) set_status(id, me, state, text) end)
		end, 0)
	end
	local function expire(only_waiting, text)
		if not run or run.id ~= id then return end
		for _, s in pairs(run.status) do
			if s.state == 'wait' or (not only_waiting and s.state == 'work') then s.state, s.text = 'fail', text end
		end
		finish_check()
	end
	coroutine.schedule(function() expire(true, 'not responding') end, T.answer)
	coroutine.schedule(function() expire(false, 'took too long') end, T.finish)
	UI.render()
end

local function load_profile(p)
	if not p then return end
	settings.profile = p.name
	save_char()
	start_run(p.name, p.jobs)
end

local function failed_jobs()
	local jobs, n = {}, 0
	if run and run.over then
		for who, s in pairs(run.status) do if s.state == 'fail' then jobs[who] = run.jobs[who]; n = n + 1 end end
	end
	return jobs, n
end

local function retry()
	local jobs, n = failed_jobs()
	if n == 0 then msg('Nothing to retry.') return end
	start_run(run.name, jobs)
end

local function stop_all()
	job_token = job_token + 1
	send('stop')
	msg('Stopped.')
end

--------------------------------------------------------------------------------------------------
-- Messages from the other characters
--------------------------------------------------------------------------------------------------
local handlers = {}

function handlers.hello() announce() end

function handlers.state(f)
	local name = f[1]
	if not name or name == '' or name == me then return end
	roster[name] = {main = f[2] ~= '' and f[2] or nil, sub = f[3] ~= '' and f[3] or nil,
		ok = f[4] == '1', why = f[5], levels = core.read_levels(f[6]), seen = os.clock()}
	UI.render()
end

function handlers.bye(f)
	if roster[f[1]] then roster[f[1]].seen = nil end
	UI.render()
end

function handlers.profiles() load_profiles(); UI.render() end

function handlers.forget(f)
	if f[1] ~= me then roster[f[1]] = nil end
	load_profiles()
	UI.render()
end

function handlers.go(f)
	local id, want = f[1], core.read_orders(f[3])[me]
	if not want then return end
	send('status', id, me, 'work', 'got it')
	coroutine.schedule(function()
		change_jobs(want, function(state, text) send('status', id, me, state, text) end)
	end, 0)
end

function handlers.status(f) set_status(f[1], f[2], f[3], f[4]) end

function handlers.stop() job_token = job_token + 1 end

windower.register_event('ipc message', function(text)
	if not me then return end
	local kind, f = core.read_message(text)
	if kind and handlers[kind] then handlers[kind](f) end
end)

--------------------------------------------------------------------------------------------------
-- What the window uses
--------------------------------------------------------------------------------------------------
local function save_profiles()
	if write_file(DATA .. 'profiles.txt', core.encode_profiles(profiles)) then send('profiles') end
end

local function is_online(name)
	local r = roster[name]
	return r ~= nil and r.seen ~= nil and (name == me or os.clock() - r.seen < T.gone)
end

-- Copy everyone's jobs, as they are right now, into a profile
local function copy_current(p)
	update_self()
	local n = 0
	for name, r in pairs(roster) do
		if is_online(name) and r.main then p.jobs[name] = {main = r.main, sub = r.sub}; n = n + 1 end
	end
	return n
end

local function forget(name)
	name = (name or ''):lower()
	for who in pairs(roster) do
		if who:lower() == name then
			if is_online(who) then msg(who .. ' is logged in. Log out or unload Jobber there first.') return end
			roster[who] = nil
			os.remove(DATA .. 'char_' .. who .. '.txt')
			for _, p in ipairs(profiles) do p.jobs[who] = nil end
			write_file(DATA .. 'profiles.txt', core.encode_profiles(profiles))
			send('forget', who)
			msg('Forgot ' .. who .. '.')
			UI.render()
			return
		end
	end
	msg('No character by that name.')
end

local ctx = {
	msg = msg,
	settings = function() return settings end,
	me = function() return me end,
	profiles = function() return profiles end,
	roster = function() return roster end,
	run = function() return run end,
	is_online = is_online,
	save_profiles = save_profiles,
	copy_current = copy_current,
	load_profile = load_profile,
	failed = function() local _, n = failed_jobs(); return n end,
	retry = retry,
	opened = function() load_profiles(); load_roster(); update_self(); send('hello') end,
}

--------------------------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------------------------
local function start(tries)
	local p = player()
	if not p or not p.name or not p.main_job then   -- still logging in
		if (tries or 0) < 30 then coroutine.schedule(function() start((tries or 0) + 1) end, 1) end
		return
	end
	if me == p.name then return end
	me = p.name
	load_settings(core.decode_pairs(read_file(DATA .. 'char_' .. me .. '.txt')))
	load_profiles()
	load_roster()
	roster[me] = nil   -- so the first look always saves this character's file
	announce()
	send('hello')
	UI.build_button()
end

local function goodbye()
	job_token = job_token + 1
	if me then send('bye', me) end
	UI.close()
	UI.hide_button()
	me, run, roster = nil, nil, {}
end

windower.register_event('load', function()
	math.randomseed(os.time())
	UI.init(ctx)
	if windower.ffxi.get_info().logged_in then start() end
end)
windower.register_event('login', function() coroutine.schedule(start, 2) end)
windower.register_event('logout', goodbye)
windower.register_event('unload', goodbye)
windower.register_event('job change', function()
	coroutine.schedule(function() announce(); UI.render() end, 0.5)
end)
windower.register_event('zone change', function() job_token = job_token + 1 end)

-- While the window is open, keep the list fresh (who's on, who's by a moogle)
local next_refresh = 0
windower.register_event('prerender', function()
	if not me or not UI.is_open() then return end
	local now = os.clock()
	if now < next_refresh then return end
	next_refresh = now + T.refresh
	update_self()
	send('hello')
	UI.render()
end)

windower.register_event('mouse', function(kind, x, y, delta, blocked)
	if blocked or not me then return end
	return UI.mouse(kind, x, y, delta)
end)
windower.register_event('keyboard', function(dik, down, flags, blocked)
	if blocked or not me then return end
	return UI.keyboard(dik, down)
end)

--------------------------------------------------------------------------------------------------
-- Commands
--------------------------------------------------------------------------------------------------
local HELP = {
	'//jobber  --Open or close the window.',
	'//jobber load <profile>  --Change everyone\'s jobs. (//jobber <profile> works too.)',
	'//jobber retry  --Try again on the characters that didn\'t change.',
	'//jobber stop  --Stop changing jobs on every character.',
	'//jobber save <name>  --Save everyone\'s jobs right now as a profile.',
	'//jobber list  --List your profiles.',
	'//jobber forget <character>  --Remove a character you no longer use.',
	'//jobber button [reset]  --Show or hide the Jobs button, or move it back.',
}

windower.register_event('addon command', function(...)
	if not me then msg('Log in first.') return end
	local args = {...}
	local cmd = (args[1] or ''):lower()
	local rest = table.concat(args, ' ', 2)
	if cmd == '' then UI.toggle()
	elseif cmd == 'help' then for _, l in ipairs(HELP) do windower.add_to_chat(207, l) end
	elseif cmd == 'retry' then retry()
	elseif cmd == 'stop' then stop_all()
	elseif cmd == 'forget' then forget(rest)
	elseif cmd == 'button' then UI.button_command(args[2])
	elseif cmd == 'list' then
		msg(#profiles == 0 and 'No profiles yet.' or 'Your profiles:')
		for _, p in ipairs(profiles) do
			windower.add_to_chat(207, '  ' .. p.name .. ': ' .. core.orders_text(p.jobs):gsub('=', ' '):gsub(',', ', '))
		end
	elseif cmd == 'save' then
		local name = core.clean_name(rest)
		if not name then msg('Give it a name: //jobber save <name> (letters, numbers, spaces, - and _; 24 at most).') return end
		local p = core.find(profiles, name)
		if not p then p = {name = name, jobs = {}}; profiles[#profiles + 1] = p end
		-- ask everyone first, so this works with the window closed
		send('hello')
		coroutine.schedule(function()
			local n = copy_current(p)
			settings.profile = p.name
			save_profiles(); save_char()
			msg(('Saved "%s" with %d character%s.'):format(p.name, n, n == 1 and '' or 's'))
			UI.render()
		end, 1)
	else
		local name = cmd == 'load' and rest or table.concat(args, ' ')
		local p = core.find(profiles, name)
		if p then load_profile(p) else msg('No profile named "' .. name .. '". //jobber list shows them.') end
	end
end)
