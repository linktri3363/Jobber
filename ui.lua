--------------------------------------------------------------------------------------------------
-- ui.lua - Jobber's window: a row for each character, a job picker, and how each change went.
-- Part of Jobber, by Linktri @ Asura. MIT License.
--
-- Click a Main or Sub box, then click a job. Right-click a box to leave that job alone.
--------------------------------------------------------------------------------------------------
local ui = require('linkui')   -- shared window toolkit (copy of the LinkUI library)
local core = require('core')

local UI = {}

-- Layout (pixels from the window's top-left corner)
local PAD, GAP, ROW_H = 8, 4, 22
local ROWS = 8                                  -- characters shown at once (scroll for more)
local NAME_W, NOW_W, JOB_W, STAT_W = 150, 90, 64, 262
local W = 2 * PAD + NAME_W + NOW_W + 2 * JOB_W + STAT_W + 4 * GAP
local X_NAME = PAD
local X_NOW = X_NAME + NAME_W + GAP
local X_MAIN = X_NOW + NOW_W + GAP
local X_SUB = X_MAIN + JOB_W + GAP
local X_STAT = X_SUB + JOB_W + GAP
local Y_PROF = 26
local Y_ACT = Y_PROF + ROW_H + GAP
local Y_HEAD = Y_ACT + ROW_H + GAP
local Y_ROWS = Y_HEAD + ROW_H
local Y_INFO = Y_ROWS + ROWS * (ROW_H + 2) + 2
local Y_PICK = Y_INFO + ROW_H
local PICK_COLS = 12
local PICK_W = math.floor((W - 2 * PAD - (PICK_COLS - 1) * GAP) / PICK_COLS)
local Y_HELP = Y_PICK + 2 * (ROW_H + GAP)
local HELP_H = 64

local C = ui.palette({
	armed = {255, 150, 118, 36},   -- the box you're picking a job for
	warn  = {255, 120, 52, 52},    -- delete armed
})
local WHITE, DIM, GOLD, GREEN, RED, BLUE = ui.WHITE, ui.DIM, ui.GOLD, ui.GREEN, ui.RED, ui.BLUE

local ctx, input, render
local state = {open = false, picked = nil, typing = nil, del_armed = false, top = 0}

local function S() return ctx.settings() end
local function window_h() return S().show_help and (Y_HELP + HELP_H + PAD) or (Y_HELP + PAD - GAP) end

local wheel, right_click
local win = ui.window{
	pos = function() return S().pos end,
	save = function() S():save() end,
	width = W,
	height = window_h,
	font = function() return S().font, S().font_size end,
	title_h = ROW_H,
	render = function() render() end,
	on_wheel = function(x, y, delta) return wheel(x, y, delta) end,
	on_right = function() right_click() end,
}

--------------------------------------------------------------------------------------------------
-- Data
--------------------------------------------------------------------------------------------------
local function current()
	local p, k = core.find(ctx.profiles(), S().profile)
	if p then return p, k end
	p = ctx.profiles()[1]
	if p then S().profile = p.name end
	return p, p and 1 or 0
end

-- Logged-in characters first, then A to Z. Includes anyone the profile mentions.
local function names()
	local seen, list = {}, {}
	local function put(n) if not seen[n] then seen[n] = true; list[#list + 1] = n end end
	for n in pairs(ctx.roster()) do put(n) end
	local p = current()
	if p then for n in pairs(p.jobs) do put(n) end end
	table.sort(list, function(a, b)
		local oa, ob = ctx.is_online(a), ctx.is_online(b)
		if oa ~= ob then return oa end
		return a < b
	end)
	return list
end

local function changed() ctx.save_profiles(); render() end
local function unpick() state.picked, state.del_armed = nil, false end

--------------------------------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------------------------------
local function go_profile(delta)
	local n, _, k = #ctx.profiles(), current()
	if n == 0 then return end
	S().profile = ctx.profiles()[(k - 1 + delta) % n + 1].name
	S():save()
	unpick()
	render()
end

local function unique_name(base)
	if not core.find(ctx.profiles(), base) then return base end
	for n = 2, 99 do
		local s = base:sub(1, 21) .. ' ' .. n
		if not core.find(ctx.profiles(), s) then return s end
	end
end

local function add_profile(name, jobs)
	local L = ctx.profiles()
	L[#L + 1] = {name = name, jobs = jobs or {}}
	S().profile = name
	S():save()
	unpick()
	changed()
end

local function start_typing(mode)
	if mode == 'rename' and not current() then mode = 'new' end
	unpick()
	state.typing = mode
	input:start(mode == 'rename' and current().name or '')
	render()
end

local function finish_typing(text)
	local mode = state.typing
	state.typing = nil
	input:stop()
	local name = core.clean_name(text)
	if not name then
		ctx.msg('Profile names can use letters, numbers, spaces, - and _ (24 at most).')
		render()
		return
	end
	local cur, other = current(), core.find(ctx.profiles(), name)
	if other and not (mode == 'rename' and other == cur) then
		ctx.msg('You already have a profile named "' .. other.name .. '".')
		render()
		return
	end
	if mode == 'rename' and cur then
		cur.name = name
		S().profile = name
		S():save()
		changed()
	else
		add_profile(name)
	end
end

local function cancel_typing()
	if not state.typing then return end
	input:stop()
	state.typing = nil
	render()
end

local function copy_profile()
	local p = current()
	if not p then return end
	local jobs = {}
	for who, j in pairs(p.jobs) do jobs[who] = {main = j.main, sub = j.sub} end
	add_profile(unique_name(p.name:sub(1, 19) .. ' copy'), jobs)
end

local function delete_profile()
	local p, k = current()
	if not p then return end
	if not state.del_armed then state.del_armed = true render() return end
	table.remove(ctx.profiles(), k)
	local nxt = ctx.profiles()[math.min(k, #ctx.profiles())]
	S().profile = nxt and nxt.name or ''
	S():save()
	unpick()
	ctx.msg('Deleted "' .. p.name .. '".')
	changed()
end

local function use_current()
	local p = current()
	if not p then return end
	unpick()
	ctx.copy_current(p)
	changed()
end

local function pick_box(who, slot)
	if not current() then ctx.msg('Click New to make a profile first.') return end
	state.del_armed = false
	local s = state.picked
	if s and s.who == who and s.slot == slot then state.picked = nil else state.picked = {who = who, slot = slot} end
	render()
end

local function set_job(who, slot, job)
	local p = current()
	if not p then return end
	local j = p.jobs[who] or {}
	core.set_job(j, slot, job)
	p.jobs[who] = core.has_jobs(j) and j or nil
end

-- A job was clicked (nil = Keep). After a main, move on to that character's sub.
local function pick_job(job)
	local s = state.picked
	if not s then ctx.msg('Click a Main or Sub box first, then a job.') return end
	if job then
		local r = ctx.roster()[s.who]
		if r and next(r.levels or {}) and (r.levels[job] or 0) <= 0 then
			ctx.msg(s.who .. ' hasn\'t unlocked ' .. job .. '.')
			return
		end
	end
	set_job(s.who, s.slot, job)
	state.picked = s.slot == 'main' and {who = s.who, slot = 'sub'} or nil
	changed()
end

--------------------------------------------------------------------------------------------------
-- Build
--------------------------------------------------------------------------------------------------
local built = false
local function add(...) return win:add(...) end

local function build()
	if built then return end
	built = true
	local small = S().font_size - 1
	local function typing() return state.typing ~= nil end
	local function idle() return not state.typing end
	local function has() return not state.typing and current() ~= nil end

	add('bg', 0, 0, W, 10, {color = C.window, label = false})
	add('title', 0, 0, W, ROW_H, {color = C.bar, text = WHITE .. 'Jobber' .. DIM .. '   jobs for your whole squad\\cr'})
	-- [Btn]: turns the Jobs One-Touch Button on or off (same as //jobber button)
	add('otbtn', W - 86, 2, 30, ROW_H - 4, {text = 'Btn', center = true, on_click = function() UI.button_command() end})
	add('helpbtn', W - 52, 2, 22, ROW_H - 4, {text = '?', text_dy = 1, on_click = function()
		S().show_help = not S().show_help; S():save(); render() end})
	add('close', W - 26, 2, 22, ROW_H - 4, {text = 'X', text_dy = 1, on_click = function() UI.close() end})

	-- Profile row
	add('prev', PAD, Y_PROF, 22, ROW_H, {text = '<', visible = idle, on_click = function() go_profile(-1) end})
	add('name', PAD + 24, Y_PROF, 270, ROW_H, {color = C.slot, on_click = function()
		if not state.typing then start_typing('rename') end end})
	add('next', PAD + 296, Y_PROF, 22, ROW_H, {text = '>', visible = idle, on_click = function() go_profile(1) end})
	add('new', PAD + 326, Y_PROF, 48, ROW_H, {text = 'New', visible = idle, on_click = function() start_typing('new') end})
	add('rename', PAD + 378, Y_PROF, 66, ROW_H, {text = 'Rename', visible = has, on_click = function() start_typing('rename') end})
	add('copy', PAD + 448, Y_PROF, 48, ROW_H, {text = 'Copy', visible = has, on_click = copy_profile})
	add('delete', PAD + 500, Y_PROF, 62, ROW_H, {text = 'Delete', visible = has, on_click = delete_profile})
	-- While typing a name, these take the place of the buttons above
	add('ok', PAD + 326, Y_PROF, 48, ROW_H, {color = C.go, text = 'OK', visible = typing,
		on_click = function() finish_typing(input.text or '') end})
	add('cancel', PAD + 378, Y_PROF, 66, ROW_H, {text = 'Cancel', visible = typing, on_click = cancel_typing})

	-- Action row
	add('load', PAD, Y_ACT, 110, ROW_H, {color = C.go, text = 'Load Profile', visible = has,
		on_click = function() unpick(); ctx.load_profile(current()) end})
	add('retry', PAD + 114, Y_ACT, 80, ROW_H, {color = C.warn, visible = function() return ctx.failed() > 0 end,
		on_click = function() unpick(); ctx.retry() end})
	add('current', W - PAD - 150, Y_ACT, 150, ROW_H, {text = 'Use Current Jobs', visible = has, on_click = use_current})

	-- Characters
	add('h_name', X_NAME, Y_HEAD, NAME_W, ROW_H, {color = C.window, text = DIM .. 'Character\\cr'})
	add('h_now', X_NOW, Y_HEAD, NOW_W, ROW_H, {color = C.window, text = DIM .. 'Now\\cr'})
	add('h_main', X_MAIN, Y_HEAD, JOB_W, ROW_H, {color = C.window, text = DIM .. 'Main\\cr'})
	add('h_sub', X_SUB, Y_HEAD, JOB_W, ROW_H, {color = C.window, text = DIM .. 'Sub\\cr'})
	add('h_stat', X_STAT, Y_HEAD, STAT_W, ROW_H, {color = C.window, text = DIM .. 'Status\\cr'})
	for i = 1, ROWS do
		local y = Y_ROWS + (i - 1) * (ROW_H + 2)
		local function shown() return names()[state.top + i] ~= nil end
		local function who() return names()[state.top + i] end
		add('r_name' .. i, X_NAME, y, NAME_W, ROW_H, {color = C.entry, visible = shown})
		add('r_now' .. i, X_NOW, y, NOW_W, ROW_H, {color = C.entry, visible = shown})
		for _, slot in ipairs({'main', 'sub'}) do
			add('r_' .. slot .. i, slot == 'main' and X_MAIN or X_SUB, y, JOB_W, ROW_H, {color = C.slot, visible = shown,
				on_click = function() if who() and not state.typing then pick_box(who(), slot) end end,
				on_right = function()
					if state.typing then cancel_typing() return end
					if who() and current() then state.picked = nil; set_job(who(), slot, nil); changed() end
				end})
		end
		add('r_stat' .. i, X_STAT, y, STAT_W, ROW_H, {color = C.entry, size = small, visible = shown})
	end
	add('info', PAD, Y_INFO, W - 2 * PAD, ROW_H, {color = C.window, size = small})

	-- Job picker: the 22 jobs, then Keep
	for n = 1, #core.JOBS + 1 do
		local job = core.JOBS[n]
		local col, row = (n - 1) % PICK_COLS, math.floor((n - 1) / PICK_COLS)
		add('job' .. n, PAD + col * (PICK_W + GAP), Y_PICK + row * (ROW_H + GAP), PICK_W, ROW_H,
			{text = job or 'Keep', center = true, on_click = function() if not state.typing then pick_job(job) end end})
	end

	add('help', PAD, Y_HELP, W - 2 * PAD, HELP_H, {color = C.help, size = small, visible = function() return S().show_help end, text =
		DIM .. 'Click a Main or Sub box, then a job. Right-click a box (or Keep) to leave it alone.\n' ..
		'Load Profile changes everyone. Retry tries only the ones that didn\'t change.\n' ..
		'Works in a Mog House or Mog Garden, or within 6 yalms of a Nomad Moogle.\n' ..
		'Load Jobber on every character.  //jobber <profile> works too.  [?] hides this.\\cr'})
end

--------------------------------------------------------------------------------------------------
-- Render
--------------------------------------------------------------------------------------------------
local STATUS_COLOR = {wait = DIM, work = GOLD, done = GREEN, fail = RED}

local function status_text(who)
	local run, r = ctx.run(), ctx.roster()[who]
	local s = run and run.status[who]
	if s and (not run.over or os.clock() < (run.show_until or math.huge)) then
		local label = ({done = 'Done: ', fail = 'Not changed: '})[s.state] or ''
		return STATUS_COLOR[s.state] .. ui.short(label .. s.text, 33) .. '\\cr'
	end
	if not ctx.is_online(who) then return DIM .. 'not logged in\\cr' end
	if r.ok then return GREEN .. (r.why == 'nomad' and 'ready (Nomad Moogle)' or 'ready') .. '\\cr' end
	return DIM .. ui.short(r.why or '', 33) .. '\\cr'
end

render = function()
	if not state.open then return end
	local p, k = current()
	local L, list = ctx.profiles(), names()
	state.top = math.max(0, math.min(state.top, #list - ROWS))
	-- once everyone has finished, show how it went for a while, then go back to who's ready
	local run = ctx.run()
	if run and run.over and not run.show_until then run.show_until = os.clock() + 30 end

	win:get('bg').box:size(W, window_h())
	if state.typing then
		win:set_text('name', GOLD .. (state.typing == 'new' and 'New: ' or 'Name: ') .. (input.text or '') .. '_\\cr')
	elseif p then
		win:set_text('name', ('%s%d/%d  %s%s\\cr'):format(DIM, k, #L, WHITE, p.name))
	else
		win:set_text('name', DIM .. 'No profiles yet. Click New.\\cr')
	end
	win:set_color(win:get('name'), state.typing and C.focus or win:hover_color(win:get('name'), C.slot))
	win:set_text('delete', state.del_armed and (GOLD .. 'Sure?\\cr') or 'Delete')
	win:set_color(win:get('delete'), win:hover_color(win:get('delete'), state.del_armed and C.warn or C.button))
	win:set_text('retry', 'Retry ' .. ctx.failed())
	win:set_color(win:get('retry'), win:hover_color(win:get('retry'), C.warn))
	win:set_color(win:get('load'), win:hover_color(win:get('load'), C.go))
	win:set_color(win:get('ok'), win:hover_color(win:get('ok'), C.go))

	local s = state.picked
	for i = 1, ROWS do
		local who = list[state.top + i]
		if who then
			local r, j = ctx.roster()[who] or {}, p and p.jobs[who] or {}
			local on = ctx.is_online(who)
			win:set_text('r_name' .. i, (on and (who == ctx.me() and GOLD or WHITE) or DIM) .. who .. '\\cr')
			win:set_text('r_now' .. i, (on and WHITE or DIM) .. (r.main and core.jobs_text(r) or '-') .. '\\cr')
			for _, slot in ipairs({'main', 'sub'}) do
				local id = 'r_' .. slot .. i
				local same = j[slot] and j[slot] == r[slot]
				win:set_text(id, j[slot] and ((same and GREEN or WHITE) .. j[slot] .. '\\cr') or (DIM .. 'keep\\cr'))
				local armed = s and s.who == who and s.slot == slot
				win:set_color(win:get(id), armed and C.armed or win:hover_color(win:get(id), j[slot] and C.filled or C.slot))
			end
			win:set_text('r_stat' .. i, status_text(who))
		end
	end

	local info
	if state.typing then info = GOLD .. 'Type a name, then Enter or OK. Esc, Cancel or right-click cancels.'
	elseif s then info = GOLD .. 'Pick ' .. s.who .. '\'s ' .. s.slot .. ' job:'
	elseif not p then info = DIM .. 'Click New to make your first profile.'
	elseif #list > ROWS then info = DIM .. ('Characters %d-%d of %d. Scroll to see more.'):format(state.top + 1, state.top + ROWS, #list)
	else info = DIM .. 'Click a Main or Sub box to pick a job.' end
	win:set_text('info', info .. '\\cr')

	local r = s and ctx.roster()[s.who]
	local j = s and p and p.jobs[s.who] or {}
	for n = 1, #core.JOBS + 1 do
		local id, job = 'job' .. n, core.JOBS[n]
		local locked = job and r and next(r.levels or {}) and (r.levels[job] or 0) <= 0
		win:set_text(id, ((not s or locked) and DIM or WHITE) .. (job or 'Keep') .. '\\cr')
		local base = locked and C.disabled or C.button
		if s and j[s.slot] == job then base = C.active end
		win:set_color(win:get(id), win:hover_color(win:get(id), base))
	end

	for _, id in ipairs({'helpbtn', 'close', 'prev', 'next', 'new', 'rename', 'copy', 'cancel', 'current', 'otbtn'}) do
		win:set_color(win:get(id), win:hover_color(win:get(id)))
	end
	win:set_text('otbtn', (S().show_button and GOLD or DIM) .. 'Btn\\cr')
	win:apply_visibility()
end

--------------------------------------------------------------------------------------------------
-- Open, close, input
--------------------------------------------------------------------------------------------------
local button

function UI.init(c)
	ctx = c
	input = ui.text_input{max = 24, on_enter = finish_typing,
		on_cancel = function() state.typing = nil; render() end,
		on_change = function() render() end}
	-- The "Jobs" One-Touch Button (LinkUI): same look as Hub's, snaps into the same row
	button = ui.launcher{
		name = 'Jobber', label = 'Jobs', default_x = 660,
		pos = function() return S() and S().button end,
		set_pos = function(p) S().button = p end,
		enabled = function() return S() ~= nil and S().show_button end,
		on_click = function() UI.toggle() end,
		save = function() S():save() end,
	}
end

function UI.open()
	if not S() then return end
	build()
	state.open = true
	unpick()
	ctx.opened()
	win:open()
	render()
end

function UI.close()
	state.open, state.typing = false, nil
	unpick()
	if input then input:stop() end
	win:close()
end

function UI.toggle() if state.open then UI.close() else UI.open() end end
function UI.is_open() return state.open end
function UI.render() if state.open then render() end end
function UI.win() return win end   -- for tests

function UI.build_button() button:refresh() end
function UI.hide_button() button:hide() end
function UI.button_command(sub)
	if (sub or ''):lower() == 'reset' then
		button:reset()
		ctx.msg('Button moved back to your button row.')
		return
	end
	S().show_button = not S().show_button
	S():save()
	button:refresh()
	ctx.msg('Button ' .. (S().show_button and 'shown.' or 'hidden. //jobber still opens the window; //jobber button brings it back.'))
	UI.render()
end

right_click = function()
	if state.typing then cancel_typing() return end
	unpick()
	render()
end

wheel = function(x, y, delta)
	local _, oy = win:origin()
	if state.typing then return true end
	if y >= oy + Y_PROF and y < oy + Y_PROF + ROW_H then go_profile(delta > 0 and -1 or 1) return true end
	if y >= oy + Y_HEAD and y < oy + Y_INFO then
		state.top = state.top + (delta > 0 and -1 or 1)
		render()
		return true
	end
	return false
end

function UI.mouse(kind, x, y, delta)
	if button:mouse(kind, x, y, delta) then return true end
	if not state.open then return false end
	if state.typing and kind == 1 and not win:inside(x, y) then cancel_typing() end
	return win:mouse(kind, x, y, delta)
end

function UI.keyboard(dik, down)
	if not state.open or not state.typing then return false end
	return input:key(dik, down)
end

return UI
