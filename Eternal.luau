local VERSION = "1.0"
local floor, max, min = math.floor, math.max, math.min
local clamp = math.clamp
local tof = typeof or type
local function safe(fn, ...)
local ok, a, b, c, d = pcall(fn, ...)
if ok then return a, b, c, d end
return nil
end
local function norm_shot(a, b, c)
if type(a) == "table" then
	return { id = a.id, target = a.target, reason = a.reason, hitbox = a.hitbox, hc = a.hitchance, inacc = a.inaccuracy or a.inacc }
end
return { target = a, reason = c or b }
end
local function to_slot(v)
if type(v) == "number" then return v end
if v == nil then return nil end
return safe(entity.get_player_slot, v)
end
local function on_tick(fn)
if events and events.on_tick then
	events.on_tick(fn)
else
	game:GetService("RunService").Heartbeat:Connect(fn)
end
end
local function now() return (safe(globals.curtime) or os.clock()) end
local function norm180(a) return ((a + 180) % 360) - 180 end
local function clamp_off(v) return math.clamp(math.floor(v + 0.5), -86, 86) end
local LOGGED = {}
local function guard_call(fn, ...)
local ok, err = pcall(fn, ...)
if not ok and not LOGGED[fn] then
	LOGGED[fn] = true
	safe(client.log, "[HVH] " .. tostring(err))
end
end
local tab = menu.new_tab("Eternal", "rbxassetid://10734975692")
local aa_sec  = tab:new_section("Anti-Aim", "Left")
local rs_sec  = tab:new_section("Resolver", "Left")
local oc_sec  = tab:new_section("Occlusion", "Left")
local ad_sec  = tab:new_section("Anti-DT", "Left")
local pr_sec  = tab:new_section("Presets", "Right")
local mx_sec  = tab:new_section("Hitbox Matrix", "Right")
local el = {}
el.aa_enabled   = aa_sec:new_toggle("Enable Anti-Aim", true)
el.aa_mode      = aa_sec:new_combobox("AA Mode", { "Static", "Backwards", "Spin", "Jitter", "Off" }, "Static")
el.aa_side      = aa_sec:new_combobox("Static Side", { "Right", "Left" }, "Right")
el.aa_fake_pit  = aa_sec:new_combobox("Static Fake Pitch", { "Down", "Up", "Zero" }, "Down")
el.aa_pitch     = aa_sec:new_combobox("Pitch", { "Down", "Up", "Zero", "Random", "Off" }, "Down")
el.aa_yaw_angle = aa_sec:new_slider("Yaw", 0, 180, 180, 0, " deg")
el.aa_jitter    = aa_sec:new_slider("Jitter Range", 0, 180, 45, 0, " deg")
el.aa_spin      = aa_sec:new_slider("Spin Speed", 10, 720, 180, 0, " deg/s")
el.aa_desync_on = aa_sec:new_toggle("Enable Desync", true)
el.aa_desync    = aa_sec:new_slider("Desync", 0, 86, 25, 0, " deg")
el.aa_fl        = aa_sec:new_slider("Fake Lag", 0, 14, 12, 0, "t")
el.aa_fl_var    = aa_sec:new_slider("Fake Lag Variability", 0, 100, 25, 0, "%")
el.aa_burst_key = aa_sec:new_textbox("Burst Key", "key", "c")
el.aa_show_fake = aa_sec:new_toggle("Show Fake Ghost", true)
el.aa_freez_dt  = aa_sec:new_toggle("No Angle Change While DT", true)
el.rs_source = rs_sec:new_combobox("Resolver", { "Combined", "Lua", "Engine + Extras", "Engine" }, "Combined")
el.rs_emode  = rs_sec:new_combobox("Engine Mode", { "Adaptive", "Brute-force", "Freestanding" }, "Adaptive")
el.rs_mode   = rs_sec:new_combobox("Lua Mode", { "Mixed", "Adaptive", "Brute", "Freestanding", "LBY", "Desync", "Track" }, "Mixed")
el.rs_emiss  = rs_sec:new_slider("Engine Miss Limit", 1, 5, 2, 0, " miss")
el.rs_miss   = rs_sec:new_slider("Lua Switch After", 1, 6, 2, 0, " miss")
el.rs_baim   = rs_sec:new_slider("BAim After Misses", 0, 5, 3, 0, " miss")
el.rs_safe   = rs_sec:new_toggle("Force Safe Point", false)
el.rs_take   = rs_sec:new_toggle("Takeover Only When Sure", true)
el.rs_conf   = rs_sec:new_slider("Lock Confidence", 1, 8, 3, 0, " pts")
el.rs_hist   = rs_sec:new_toggle("Use Hit History", true)
el.rs_pred   = rs_sec:new_toggle("Predict / Interp / Extrap", true)
el.rs_lead   = rs_sec:new_slider("Predict Lead", -100, 200, 100, 0, " % ping")
el.rs_sure   = rs_sec:new_slider("Side Confidence", 0, 90, 10, 0, " %")
el.rs_clus   = rs_sec:new_toggle("Angle Clusters (k-means)", true)
el.rs_phase  = rs_sec:new_toggle("Jitter Phase (Autocorr)", true)
el.rs_aaa    = rs_sec:new_toggle("Head-Width Step After Miss", true)
el.rs_calib  = rs_sec:new_toggle("Hit Calibration", true)
el.rs_wdog   = rs_sec:new_toggle("Watchdog", true)
el.rs_dbg    = rs_sec:new_toggle("Log Side Evidence", false)
el.rs_dsign  = rs_sec:new_toggle("Invert Resolver Side", false)
el.rs_fp     = rs_sec:new_toggle("Fake Pitch: Body Aim", true)
el.rs_fp0    = rs_sec:new_toggle("Fake Pitch: Force Pitch 0", false)
el.oc_enabled = oc_sec:new_toggle("Occlusion Guard", true)
el.oc_server  = oc_sec:new_toggle("Use Server Position", true)
el.oc_hyst    = oc_sec:new_slider("Hysteresis", 0, 400, 90, 0, " ms")
el.oc_block   = oc_sec:new_toggle("Whitelist Block", true)
el.oc_log     = oc_sec:new_toggle("Log Occlusion", false)
el.ad_enabled = ad_sec:new_toggle("Anti-DT", true)
el.ad_block   = ad_sec:new_slider("Block Window", 60, 600, 220, 0, " ms")
el.ad_body    = ad_sec:new_slider("Body Aim After", 100, 1200, 600, 0, " ms")
el.ad_jump    = ad_sec:new_slider("Jump Threshold", 1, 20, 3, 0, " studs")
el.ad_flush   = ad_sec:new_toggle("Unchoke On Shift", true)
el.ad_prio    = ad_sec:new_toggle("High Priority", true)
el.ad_log     = ad_sec:new_toggle("Log Shifts", false)
el.afd_on   = ad_sec:new_toggle("Anti Fake Duck", true)
el.afd_win  = ad_sec:new_slider("Duck Body Window", 100, 1200, 450, 0, " ms")
el.afd_thr  = ad_sec:new_slider("Duck Step", 5, 50, 20, 0, " %")
el.afd_log  = ad_sec:new_toggle("Log Duck", false)
local PRESET_NAMES = {
"Static", "Static Left", "Static Zero", "Jitter 45", "Jitter 90",
"Spin Slow", "Spin Fast", "Backwards", "Desync Max", "Desync Low", "Custom",
}
local PRESETS = {
["Static"] = { mode = "Static", side = "Right", fake_pitch = "Down", pitch = "Down",
	yaw = 180, desync_on = true, desync = 25, jitter = 45, spin = 180, fl = 12, fl_var = 25 },
["Static Left"] = { mode = "Static", side = "Left", fake_pitch = "Down", pitch = "Down",
	yaw = 180, desync_on = true, desync = 25, jitter = 45, spin = 180, fl = 12, fl_var = 25 },
["Static Zero"] = { mode = "Static", side = "Right", fake_pitch = "Zero", pitch = "Zero",
	yaw = 180, desync_on = true, desync = 30, jitter = 45, spin = 180, fl = 10, fl_var = 20 },
["Jitter 45"] = { mode = "Jitter", side = "Right", fake_pitch = "Down", pitch = "Down",
	yaw = 180, desync_on = true, desync = 45, jitter = 45, spin = 180, fl = 12, fl_var = 30 },
["Jitter 90"] = { mode = "Jitter", side = "Right", fake_pitch = "Down", pitch = "Down",
	yaw = 180, desync_on = true, desync = 60, jitter = 90, spin = 180, fl = 10, fl_var = 45 },
["Spin Slow"] = { mode = "Spin", side = "Right", fake_pitch = "Down", pitch = "Down",
	yaw = 180, desync_on = true, desync = 58, jitter = 45, spin = 90, fl = 12, fl_var = 15 },
["Spin Fast"] = { mode = "Spin", side = "Right", fake_pitch = "Down", pitch = "Down",
	yaw = 180, desync_on = true, desync = 86, jitter = 45, spin = 360, fl = 12, fl_var = 10 },
["Backwards"] = { mode = "Backwards", side = "Right", fake_pitch = "Down", pitch = "Down",
	yaw = 180, desync_on = true, desync = 58, jitter = 60, spin = 180, fl = 11, fl_var = 35 },
["Desync Max"] = { mode = "Static", side = "Right", fake_pitch = "Down", pitch = "Down",
	yaw = 180, desync_on = true, desync = 86, jitter = 45, spin = 180, fl = 14, fl_var = 25 },
["Desync Low"] = { mode = "Static", side = "Right", fake_pitch = "Down", pitch = "Down",
	yaw = 180, desync_on = true, desync = 12, jitter = 45, spin = 180, fl = 8, fl_var = 15 },
}
local function set_el(e, v)
if e and v ~= nil then safe(function() e:set(v, true) end) end
end
local function set_from(p)
if not p then return end
set_el(el.aa_mode, p.mode)
set_el(el.aa_side, p.side)
set_el(el.aa_fake_pit, p.fake_pitch)
set_el(el.aa_pitch, p.pitch)
set_el(el.aa_yaw_angle, p.yaw)
set_el(el.aa_desync_on, p.desync_on)
set_el(el.aa_desync, p.desync)
set_el(el.aa_jitter, p.jitter)
set_el(el.aa_spin, p.spin)
set_el(el.aa_fl, p.fl)
set_el(el.aa_fl_var, p.fl_var)
set_el(el.aa_freez_dt, p.freez_dt)
set_el(el.aa_show_fake, p.show_fake)
safe(aa.reset)
end
local function apply_preset(name)
if name == "Custom" then
	local c = safe(database.read, "hvh_custom_preset")
	if type(c) ~= "table" then
		notify("Presets", "No custom preset saved yet", 2, false)
		return
	end
	set_from(c)
else
	set_from(PRESETS[name])
end
notify("Presets", string.format("Applied: %s", tostring(name)), 2, false)
end
el.preset = pr_sec:new_combobox("Preset", PRESET_NAMES, "Static")
el.preset_apply = pr_sec:new_button("Apply Preset", function()
apply_preset(el.preset:get())
end)
el.preset_save = pr_sec:new_button("Save Current as Custom", function()
safe(database.write, "hvh_custom_preset", {
	mode = el.aa_mode:get(), side = el.aa_side:get(),
	fake_pitch = el.aa_fake_pit:get(), pitch = el.aa_pitch:get(),
	yaw = el.aa_yaw_angle:get(), desync_on = el.aa_desync_on:get(),
	desync = el.aa_desync:get(), jitter = el.aa_jitter:get(),
	spin = el.aa_spin:get(), fl = el.aa_fl:get(), fl_var = el.aa_fl_var:get(),
})
safe(database.flush)
notify("Presets", "Custom preset saved", 2, false)
end)
el.preset:set_callback(function(v) apply_preset(v) end)
el.aa_mode:set_callback(function(v)
safe(function() el.aa_side:set_visible(v == "Static") end)
safe(function() el.aa_fake_pit:set_visible(v == "Static") end)
end)
-- ===================== Clan Tag =====================
local ct_sec = tab:new_section("Clan Tag", "Right")
el.ct_on = ct_sec:new_toggle("Enable Clantag", true)
el.ct_anim = ct_sec:new_combobox("Animation", { "Marquee", "Static", "Typewriter" }, "Marquee")
el.ct_speed = ct_sec:new_slider("Anim Speed", 5, 100, 30, 0, " x0.01s")
local ct_tb_ok, ct_tb = pcall(function() return ct_sec:new_textbox("Clan Tag", "text", "Eternal") end)
el.ct_tag = (ct_tb_ok and ct_tb) or nil
if el.ct_tag == nil then
	ct_tb_ok, ct_tb = pcall(function() return ct_sec:new_textbox("Clan Tag", "key", "Eternal") end)
	el.ct_tag = (ct_tb_ok and ct_tb) or nil
end
local CT_TAG = "Eternal"
local CT = { last = nil }
local function ct_reset()
	CT.last = nil
	local r = (clantag and clantag.reset) or client.reset_clantag or reset_clantag
	if type(r) == "function" then pcall(r) end
end
local function ct_apply()
	if not el.ct_on:get() then
		if CT.last ~= nil then ct_reset() end
		return
	end
	local anim = el.ct_anim:get()
	local speed = (el.ct_speed:get() or 30) / 100
	local tag = CT_TAG
	if el.ct_tag ~= nil then
		local okv, v = pcall(function() return el.ct_tag:get() end)
		if okv and type(v) == "string" then
			v = v:gsub("^%s+", ""):gsub("%s+$", "")
			if #v > 0 then tag = v end
		end
	end
	if #tag > 48 then tag = tag:sub(1, 48) end
	local key = tag .. "|" .. tostring(anim) .. "|" .. tostring(speed)
	if key == CT.last then return end
	CT.last = key
	local set = (clantag and clantag.set) or client.set_clantag or set_clantag
	if type(set) ~= "function" then return end
	if anim == "Marquee" then
		pcall(set, tag, "marquee", speed)
	elseif anim == "Typewriter" then
		pcall(set, tag, "typewriter", speed)
	else
		pcall(set, tag)
	end
end
el.rs_mx       = mx_sec:new_toggle("Enable Hitbox Matrix", true)
el.rs_mx_parts = mx_sec:new_slider("Parts Tested", 1, 5, 3, 0, "")
el.rs_mx_mindmg = mx_sec:new_slider("Min Damage", 1, 100, 70, 0, "")
el.rs_mx_smart = mx_sec:new_toggle("Smart Min Damage", true)
el.rs_mx_vis   = mx_sec:new_toggle("Only Visible Parts", false)
el.rs_mx_walls = mx_sec:new_slider("Max Walls", 0, 3, 1, 0, "")
el.rs_mx_wbdmg = mx_sec:new_slider("Wallbang Min Dmg", 1, 100, 10, 0, "")
el.rs_mx_wbhc  = mx_sec:new_slider("Wallbang Min HC", 0, 100, 15, 0, "%")
el.rs_mx_low   = mx_sec:new_toggle("Low HP Finisher", true)
el.rs_mx_lowhp = mx_sec:new_slider("Finisher HP", 1, 100, 40, 0, "")
el.rs_mx_dt    = mx_sec:new_toggle("DT Head Priority", true)
el.rs_mx_hz    = mx_sec:new_slider("Matrix Rate", 2, 32, 10, 0, " Hz")
local aa_was_on = false
local aa_invert = false
local aa_side_timer = 0
local function fake_pitch_of(v)
if v == "Down" then return -70 end
if v == "Up" then return 70 end
return 0
end
local function dt_active()
return safe(rage.is_double_tap_shifting) == true
	or safe(rage.is_double_tap_active) == true
end
local MOD = { jitter = 45, speed = 180 }
local function mod_back() return math.random(-MOD.jitter, MOD.jitter) end
local function mod_spin(t) return (t * MOD.speed) % 360 end
local function mod_jit() return math.random() < 0.5 and -MOD.jitter or MOD.jitter end
local function apply_aa()
if not el.aa_enabled:get() then
	if aa_was_on then
		safe(aa.reset)
		aa_was_on = false
	end
	return
end
aa_was_on = true
local real = el.aa_pitch:get()
if real == "Off" then
	aa.override_pitch(nil)
	aa.override_fake_pitch(nil)
else
	if real == "Random" then
		aa.override_pitch(math.random(-89, 89))
	elseif real == "Down" then
		aa.override_pitch(-89)
	elseif real == "Up" then
		aa.override_pitch(89)
	else
		aa.override_pitch(0)
	end
	aa.override_fake_pitch(fake_pitch_of(el.aa_fake_pit:get()))
end
local mode = el.aa_mode:get()
local angle = el.aa_yaw_angle:get()
local jitter = el.aa_jitter:get()
MOD.jitter = jitter
if mode == "Off" then
	aa.override_yaw(nil)
	aa.override_yaw_modifier("Disabled")
elseif mode == "Static" then
	aa.override_yaw(angle, "camera")
	aa.override_yaw_modifier("Center")
elseif mode == "Backwards" then
	aa.override_yaw(angle, "camera")
	aa.override_yaw_modifier(mod_back)
elseif mode == "Spin" then
	aa.override_yaw(angle, "camera")
	MOD.speed = el.aa_spin:get()
	aa.override_yaw_modifier(mod_spin)
elseif mode == "Jitter" then
	aa.override_yaw(angle, "camera")
	aa.override_yaw_modifier(mod_jit)
end
local ti = safe(globals.tickinterval) or 0.015625
if el.aa_desync_on:get() then
	local limit = el.aa_desync:get()
	local inverted
	if mode == "Static" then
		inverted = el.aa_side:get() == "Right"
	else
		aa_side_timer = aa_side_timer + ti
		if aa_side_timer >= 0.75 then
			aa_side_timer = 0
			aa_invert = not aa_invert
		end
		inverted = aa_invert
	end
	aa.override_body_yaw(true)
	aa.override_inverter(inverted)
	aa.override_desync_limits(limit, limit)
	aa.override_show_fake(el.aa_show_fake:get())
else
	aa.override_body_yaw(false)
end
aa.override_fake_lag(true)
aa.override_fake_lag_limit(el.aa_fl:get())
aa.override_fake_lag_variability(el.aa_fl_var:get())
local key = el.aa_burst_key:get()
if key and #key > 0 and safe(input.is_key_down, key) then
	safe(aa.unchoke)
end
end
local HB_HEAD = { "head" }
local HB_ALL = { "head", "chest", "pelvis" }
local HB_BODY = { "chest", "pelvis" }
local HB_KEY = {}
HB_KEY[HB_HEAD] = "head"
HB_KEY[HB_ALL] = "head,chest,pelvis"
HB_KEY[HB_BODY] = "chest,pelvis"
local G = { state = {}, hits = 0, misses = 0, blocked = 0 }
local function get_g(slot)
local st = G.state[slot]
if not st then
	st = { name = nil, vis = false, head = false, body = false,
		pending = nil, pending_at = 0, blocked = false, hb_key = "", log_at = 0, occl = 0,
		last_pos = nil, last_t = 0, dt_until = 0, dt_at = 0, dt_count = 0, dt_log_at = 0,
		last_duck = nil, afd_until = 0, afd_at = 0, afd_flips = 0, afd_log_at = 0 }
	G.state[slot] = st
end
return st
end
local function server_eye()
local info = safe(aa.get_info)
if el.oc_server:get() and info and info.server_head_pos then
	return info.server_head_pos, info
end
return safe(client.eye_position), info
end
local function vis_of(origin, enemy, hb)
local pos = entity.get_player_hitbox_position(enemy, hb)
if not pos then return nil end
local frac = trace.line(origin, pos)
if frac == nil then return true end
return frac >= 0.995
end
local function update_guard(st, enemy, t, origin, info)
local choked = (info and info.choked_ticks) or 0
local head = vis_of(origin, enemy, "head")
local chest = vis_of(origin, enemy, "chest")
local pelvis = nil
if chest ~= true then pelvis = vis_of(origin, enemy, "pelvis") end
st.head = (head == true)
st.body = (chest == true) or (pelvis == true)
st.vis = st.head or st.body
local block = not st.vis
if block ~= st.pending then
	st.pending = block
	st.pending_at = t
end
local hyst = (el.oc_hyst:get() or 90) / 1000
if st.pending ~= nil and t - st.pending_at >= hyst and st.blocked ~= st.pending then
	st.blocked = st.pending
	if st.blocked then G.blocked = G.blocked + 1 end
end
if el.oc_log:get() and t >= (st.log_at or 0) then
	st.log_at = t + 1
	client.log(string.format("[OC] %s head=%s body=%s choke=%d -> %s",
		tostring(st.name), tostring(head), tostring(chest or pelvis),
		choked, st.blocked and "BLOCK" or "OK"))
end
return st.blocked
end
local function update_antidt(st, enemy, t)
local pos = safe(entity.get_player_position, enemy)
if not pos then return false, false end
local seen = false
if st.last_pos and st.last_t > 0 then
	local dt = t - st.last_t
	if dt > 0 and dt < 0.25 then
		local speed = safe(entity.get_player_speed, enemy) or 0
		local jump = (pos - st.last_pos).Magnitude
		local need = math.max(el.ad_jump:get() or 3, speed * dt * 2.5 + 1)
		if jump >= need then
			seen = true
			st.dt_count = st.dt_count + 1
			st.dt_at = t
			st.dt_until = t + (el.ad_block:get() or 220) / 1000
			if el.ad_flush:get() then safe(aa.unchoke) end
		end
	end
end
st.last_pos = pos
st.last_t = t
if seen and el.ad_log:get() and t >= (st.dt_log_at or 0) then
	st.dt_log_at = t + 1
	client.log(string.format("[ADT] %s shift #%d", tostring(st.name), st.dt_count))
end
local blocking = (st.dt_until or 0) > t
local recent = (t - (st.dt_at or 0)) < ((el.ad_body:get() or 600) / 1000)
return blocking, recent
end
local function update_afd(st, enemy, t)
local duck = safe(movement.get_duck_amount, enemy)
if type(duck) ~= "number" then return false end
if st.last_duck ~= nil then
	local step = math.abs(duck - st.last_duck)
	if step >= (el.afd_thr:get() or 20) / 100 then
		st.afd_flips = st.afd_flips + 1
		st.afd_at = t
		st.afd_until = t + (el.afd_win:get() or 450) / 1000
		if el.afd_log:get() and t >= (st.afd_log_at or 0) then
			st.afd_log_at = t + 1
			client.log(string.format("[AFD] %s duck %.2f step %.2f #%d",
				tostring(st.name), duck, step, st.afd_flips))
		end
	end
end
st.last_duck = duck
return (st.afd_until or 0) > t
end
local function hitbox_list(st)
if st.head and st.body then return HB_ALL end
if st.head then return HB_HEAD end
if st.body then return HB_BODY end
return HB_ALL
end
local function apply_hitboxes(enemy, st, hb)
local key = HB_KEY[hb] or table.concat(hb, ",")
if st.hb_key == key then return end
st.hb_key = key
if key == "head,chest,pelvis" then
	safe(plist.set, enemy, "Override hitboxes", nil)
else
	safe(plist.set, enemy, "Override hitboxes", hb)
end
end
local PC = {}
local function pc_slot(slot, t)
local c = PC[slot]
if not c then
	c = { v = {}, ts = t }
	PC[slot] = c
elseif t - c.ts >= 0.5 or t < c.ts then
	c.v = {}
	c.ts = t
end
return c.v
end
local function pset(cv, enemy, key, value)
if cv[key] == value then return end
cv[key] = value
safe(plist.set, enemy, key, value)
end
local PITCH0 = {}
local function plist_reset_all()
safe(plist.reset_all)
for slot, en in pairs(PITCH0) do
	safe(rage.reset_player_pitch, en)
	PITCH0[slot] = nil
end
PC = {}
end
local SAMPLE_MAX = 32
local BRUTE_RING = { 58, -58, 0, 86, -86, 30, -30, 45, -45, 70, -70, 15, -15, 20, -20, 6, -6 }
local MODE_EST = {
Mixed = { "eye", "side", "lby", "torso", "feet", "twist", "spin" },
Adaptive = { "eye", "side", "lby", "torso", "feet", "twist", "spin" },
Brute = { "brute" },
Freestanding = { "brute" },
LBY = { "lby", "feet", "eye", "side" },
Desync = { "side", "twist", "eye" },
Track = { "spin", "feet", "eye", "side" },
}
local R = { state = {}, shots = {}, ring = BRUTE_RING }
local ENEMIES = {}
local HIST_KEY = "hvh_hit_history_v1"
local HIST_MAX = 250
local HIST = { entries = {} }
local hist_dirty = false
local hist_last_save = 0
do
local d = safe(database.read, HIST_KEY)
if type(d) == "table" and type(d.entries) == "table" then
	HIST = d
end
if type(HIST.entries) ~= "table" then HIST.entries = {} end
end
local RX = {
	pol = { vis = 0.65, dsn = 0.65 },
	rel = {},
	eng_ok_n = 0, eng_bad_n = 0, eng_ok = false,
	dp = 0, dn = 0, dsn_signed = false,
}
local RX_W = { feet = 0.60, torso = 0.45, twist = 0.50, dsign = 0.55, eng = 0.70, clus = 0.70, phase = 0.90 }
local function rx_load()
	local r = HIST.rx
	if type(r) ~= "table" then return end
	if type(r.pol) == "table" then
		for k, v in pairs(r.pol) do
			if type(v) == "number" and RX.pol[k] ~= nil and not (k == "dsn" and r.v ~= 2) then RX.pol[k] = clamp(v, 0.08, 0.92) end
		end
	end
	if type(r.rel) == "table" then
		for k, v in pairs(r.rel) do
			if type(v) == "number" then RX.rel[k] = clamp(v, 0.2, 2.5) end
		end
	end
end
local function rx_store()
	HIST.rx = { v = 2, pol = RX.pol, rel = RX.rel }
end
rx_load()
local function hist_key(enemy)
local n = safe(entity.get_player_name, enemy)
if type(n) ~= "string" or #n == 0 then return nil end
return string.lower(n)
end
local function hist_rec(key)
local r = HIST.entries[key]
if not r then
	r = { hits = 0, byname = {}, byoff = {}, last = 0 }
	HIST.entries[key] = r
end
if type(r.byname) ~= "table" then r.byname = {} end
if type(r.byoff) ~= "table" then r.byoff = {} end
return r
end
local function hist_top_name(rec)
local best, name = 0, nil
for n, v in pairs(rec.byname) do
	if type(v) == "number" and v > best then best, name = v, n end
end
return name, best
end
local function hist_top_off(rec)
local best, off = 0, nil
for k, v in pairs(rec.byoff) do
	if type(v) == "number" and v > best then best, off = v, tonumber(k) end
end
return off, best
end
local function hist_add(enemy, est, off)
if not el.rs_hist:get() then return end
local key = hist_key(enemy)
if not key or type(est) ~= "string" then return end
local rec = hist_rec(key)
rec.hits = (rec.hits or 0) + 1
rec.byname[est] = (rec.byname[est] or 0) + 1
if type(off) == "number" then
	local bucket = tostring(math.floor(off / 5) * 5)
	rec.byoff[bucket] = (rec.byoff[bucket] or 0) + 1
	local n = 0
	for _ in pairs(rec.byoff) do n = n + 1 end
	if n > 24 then
		local low, lowv = nil, math.huge
		for k, v in pairs(rec.byoff) do
			if v < lowv then low, lowv = k, v end
		end
		if low then rec.byoff[low] = nil end
	end
end
rec.last = now()
hist_dirty = true
end
local function hist_save()
if not hist_dirty then return end
local keys = {}
for k in pairs(HIST.entries) do keys[#keys + 1] = k end
if #keys > HIST_MAX then
	table.sort(keys, function(a, b)
		return (HIST.entries[a].last or 0) > (HIST.entries[b].last or 0)
	end)
	for i = HIST_MAX + 1, #keys do
		HIST.entries[keys[i]] = nil
	end
end
rx_store()
HIST.version = 1
safe(database.write, HIST_KEY, HIST)
safe(database.flush)
hist_dirty = false
hist_last_save = now()
end
rs_sec:new_button("Clear Hit History", function()
HIST = { entries = {} }
RX.pol = { vis = 0.65, dsn = 0.65 }
RX.rel = {}
hist_dirty = true
hist_save()
notify("Resolver", "Hit history cleared", 2, false)
end)
local function get_r(slot)
local st = R.state[slot]
if not st then
	st = { cands = {}, active = nil, frozen = 0, misses = 0, hold_until = 0,
		locked = nil, locked_until = 0, samples = {}, ring_phase = 1,
		kind = "unknown", amp = 0, band = 0, mean = 0, desync = 0, name = nil,
		mode_used = nil, applied = 0, takeover = false, last_hit = nil,
		eye = 0, feet = nil, lby = nil, torso = nil, anim = nil,
		best_name = nil, last_eval = 0, switch_at = 0, mode_since = 0,
		bad = {}, ctx = "stand", ctx_hit = {}, active_also = nil, locked_ctx = nil,
		buf = {}, miss = {}, pol = {}, rel = {}, sbias = {}, sc = { pos = 0, neg = 0 },
		mm_step = 38, stab = 1, sens = {}, desync_raw = 0, wd_fail = 0 }
	R.state[slot] = st
end
return st
end
local function cand(st, name)
local c = st.cands[name]
if not c then
	c = { score = 0, last = 0, bad_until = 0, hits = 0, misses = 0 }
	st.cands[name] = c
end
return c
end
local function target_angles(enemy)
local p, y = safe(entity.get_player_angles_deg, enemy)
if type(p) == "number" and type(y) == "number" then return p, y end
local ey = safe(entity.get_prop, enemy, "eye_angles_y")
local ex = safe(entity.get_prop, enemy, "eye_angles_x")
return ex or 0, ey or 0
end
local function target_feet(enemy)
local v = safe(entity.get_player_lby_deg, enemy)
if type(v) ~= "number" then v = safe(entity.get_prop, enemy, "lby") end
return type(v) == "number" and v or nil
end
local function push_sample(st, yaw, feet, t)
local s = st.samples
st.eye = yaw
st.feet = feet
local a = st.anim
st.lby = feet
st.torso = a and a.torso_yaw or nil
-- "delta" fallback chain (учу_1 / fem EstimateDesync): anim.desync is sometimes 0 or missing;
-- fall back to the torso/eye split, then the engine's own info.desync_delta, then feet/eye
local dz = a and a.desync or nil
if type(dz) ~= "number" or dz == 0 then
	if type(a) == "table" and type(a.torso_yaw) == "number" then
		local tdz = norm180(a.torso_yaw - yaw)
		if tdz >= 6 or tdz <= -6 then dz = tdz end
	end
	if (type(dz) ~= "number" or dz == 0) and type(st.delta_raw) == "number" and st.delta_raw ~= 0 then
		dz = st.delta_raw
	end
	if (type(dz) ~= "number" or dz == 0) and type(feet) == "number" then
		local fdz = norm180(feet - yaw)
		if fdz >= 6 or fdz <= -6 then dz = fdz end
	end
end
st.desync = dz or 0
st.desync_raw = (type(st.delta_raw) == "number" and st.delta_raw ~= 0) and st.delta_raw or st.desync
s[#s + 1] = { t = t, yaw = yaw, feet = feet }
if #s > SAMPLE_MAX then table.remove(s, 1) end
end
local function classify(st)
local s = st.samples
local n = #s
if n < 4 then
	st.band = 0
	st.mean = st.eye or 0
	return "unknown", 0
end
local miny, maxy, sum = math.huge, -math.huge, 0
for i = 1, n do
	local y = s[i].yaw
	if y < miny then miny = y end
	if y > maxy then maxy = y end
	sum = sum + y
end
local mean = sum / n
local band = (maxy - miny) * 0.5
local span = math.max(0.0001, s[n].t - s[1].t)
local acc = 0
for i = math.max(2, n - 11), n do
	acc = acc + math.abs(norm180(s[i].yaw - s[i - 1].yaw))
end
local rate = acc / span
st.mean = mean
st.band = band
local kind = "static"
if band >= 70 and rate > 60 then
	kind = "spin"
elseif band >= 8 then
	kind = "jitter"
end
return kind, band
end
local predict_yaw, lead_time, rx_update, rx_learn, rx_snap, wd_reset
local RXB = { t0 = 0 }
-- Evidence layer: sample buffer with interpolation / extrapolation, k-means angle
-- clusters, jitter phase (autocorrelation), evidence-fused side, hit calibration and
-- a watchdog. The side is no longer guessed as +d / -d and cycled on misses: every
-- sensor gives a signed offset, the sign convention is learned once from hits
-- (shared by all targets) and a miss only removes the failed zone.
do
	local BUF_MAX = 64
	local PH_N, PH_DT, PH_K = 32, 1 / 64, 16

	-- ---------- sample buffer: unwrapped angles, interpolation, extrapolation ----------
	local function buf_push(st, t, eye, feet, torso)
		if eye ~= eye or feet ~= feet then return end -- NaN would poison the unwrapped chain
		local b = st.buf
		local n = #b
		local last = b[n]
		if last and t - last.t > 1.5 then
			for i = n, 1, -1 do b[i] = nil end
			n = 0
			last = nil
		end
		local ue, uf, ut = eye, feet, torso
		if last then
			local dt = t - last.t
			if dt <= 0 then return end
			local de = norm180(eye - last.eye)
			local df = norm180(feet - last.feet)
			if dt < 0.06 and math.abs(de) < 0.02 and math.abs(df) < 0.02 then return end
			ue = last.ue + de
			uf = last.uf + df
			if torso and last.torso then ut = last.ut + norm180(torso - last.torso) end
		end
		n = n + 1
		b[n] = { t = t, eye = eye, feet = feet, torso = torso, ue = ue, uf = uf, ut = ut, o = norm180(feet - eye) }
		if n > BUF_MAX then table.remove(b, 1) end
	end

	local function buf_find(b, t)
		local n = #b
		if n == 0 then return nil end
		if t >= b[n].t then return n end
		if t < b[1].t then return 0 end
		for i = n - 1, 1, -1 do
			if b[i].t <= t then return i end
		end
		return 0
	end

	-- linear interpolation of an unwrapped channel between two samples
	local function interp_u(b, key, t)
		local n = #b
		if n == 0 then return nil end
		local i = buf_find(b, t)
		if i == 0 then return b[1][key] end
		if i >= n then return b[n][key] end
		local a, c = b[i], b[i + 1]
		local span = c.t - a.t
		if span <= 0 then return c[key] end
		return a[key] + (c[key] - a[key]) * ((t - a.t) / span)
	end

	-- zero-order hold (right for discrete jitter, where a lerp would invent angles)
	local function hold_val(b, key, t)
		local i = buf_find(b, t)
		if not i then return nil end
		if i == 0 then return b[1][key] end
		return b[i][key]
	end

	-- least-squares line over the last `win` seconds: slope (deg/s), value at t_end, rms
	local function ls_fit(b, key, t_end, win)
		local n = #b
		local m = 0
		local i0 = n + 1
		for i = n, 1, -1 do
			if t_end - b[i].t > win then break end
			i0 = i
			m = m + 1
		end
		if m < 3 then return nil end
		local tm, ym = 0, 0
		for i = i0, n do
			tm = tm + b[i].t
			ym = ym + b[i][key]
		end
		tm = tm / m
		ym = ym / m
		local sxx, sxy = 0, 0
		for i = i0, n do
			local dx = b[i].t - tm
			sxx = sxx + dx * dx
			sxy = sxy + dx * (b[i][key] - ym)
		end
		if sxx < 1e-6 then return nil end
		local slope = sxy / sxx
		local rs = 0
		for i = i0, n do
			local e = ym + slope * (b[i].t - tm) - b[i][key]
			rs = rs + e * e
		end
		return slope, ym + slope * (t_end - tm), math.sqrt(rs / m)
	end

	-- angle at an arbitrary time: inside the buffer = interpolation,
	-- after the newest sample = extrapolation along the fitted angular velocity
	local function angle_at(st, key, tq)
		local b = st.buf
		local n = #b
		if n == 0 then return nil end
		local last = b[n]
		if tq <= last.t then return interp_u(b, key, tq) end
		local slope, v, rms = ls_fit(b, key, last.t, 0.16)
		if slope and rms <= 10 then
			return v + clamp(slope, -1500, 1500) * (tq - last.t)
		end
		return last[key]
	end

	predict_yaw = function(st, lead, tnow)
		if el.rs_pred:get() then
			local b = st.buf
			local n = #b
			if n >= 1 then
				local u = angle_at(st, "ue", (tnow or b[n].t) + lead)
				if u then return norm180(u) end
			end
		end
		local s = st.samples
		local n = #s
		if n < 3 then return n > 0 and s[n].yaw or 0 end
		local a, b = s[n - 1], s[n]
		local dt = b.t - a.t
		if dt <= 0 then return b.yaw end
		local v = norm180(b.yaw - a.yaw) / dt
		return norm180(b.yaw + v * lead)
	end

	-- ping-aware lead: latency + my own choked ticks; the slider scales it
	-- (above 100% = look further ahead, below 0 = interpolate back in the buffer)
	lead_time = function()
		local lat = safe(client.latency) or 0.05
		local choke = safe(globals.choke_ticks) or 0
		local base = lat + choke * (safe(globals.tickinterval) or 0.015625)
		if el.rs_pred:get() then
			return base * (el.rs_lead:get() or 100) / 100
		end
		return base
	end

	-- ---------- model size: head width and the yaw step that moves it by one head width ----------
	local function model_update(enemy, st, t)
		if t < (st.mm_next or 0) then return end
		st.mm_next = t + 0.25
		pcall(function()
			local la = entity.get_player_hitbox_position(enemy, "left_arm")
			local ra = entity.get_player_hitbox_position(enemy, "right_arm")
			local hd = entity.get_player_hitbox_position(enemy, "head")
			local ch = entity.get_player_hitbox_position(enemy, "chest")
			if la and ra then
				local dx, dz = la.X - ra.X, la.Z - ra.Z
				local sw = math.sqrt(dx * dx + dz * dz)
				if sw > 0.5 then st.mm_sw = st.mm_sw and (st.mm_sw * 0.7 + sw * 0.3) or sw end
			end
			if hd and ch then
				local dx, dz = hd.X - ch.X, hd.Z - ch.Z
				local rh = math.sqrt(dx * dx + dz * dz)
				st.mm_rh = st.mm_rh and (st.mm_rh * 0.7 + rh * 0.3) or rh
			end
		end)
		local sw = clamp(st.mm_sw or 3.0, 1.2, 6)
		local hw = clamp(sw / 3, 0.6, 1.5)
		local rr = clamp(math.max(st.mm_rh or 0, sw * 0.3), 0.45, 1.8)
		-- a point at radius rr moves by one head width when the model turns by hw / rr
		st.mm_step = clamp(math.deg(hw / rr), 14, 70)
	end

	-- ---------- learned sign convention (shared by all targets) + sensor trust ----------
	local function pol_p(st, grp)
		local g = RX.pol[grp] or 0.5
		local tp = st.pol[grp] or 0.5
		local a = g * tp
		return a / (a + (1 - g) * (1 - tp))
	end
	local function pol_upd(tbl, grp, a, lo, hi)
		local p = tbl[grp] or 0.5
		local nu = p * a
		p = nu / (nu + (1 - p) * (1 - a))
		if p < lo then p = lo elseif p > hi then p = hi end
		tbl[grp] = p
	end
	local function relw(st, name)
		return (RX.rel[name] or 1) * (st.rel[name] or 1)
	end
	local function rel_bump(tbl, name, f)
		local v = (tbl[name] or 1) * f
		if v < 0.2 then v = 0.2 elseif v > 2.5 then v = 2.5 end
		tbl[name] = v
	end

	-- ---------- 1-D weighted k-means over the offset series ----------
	-- two clusters on a line: move the split point between the two means
	local function km2(x, w, n, lo, hi)
		local c1, c2 = lo, hi
		for _ = 1, 4 do
			local thr = 0.5 * (c1 + c2)
			local s1, w1, s2, w2 = 0, 0, 0, 0
			for i = 1, n do
				local xi, wi = x[i], w[i]
				if xi <= thr then
					s1 = s1 + wi * xi
					w1 = w1 + wi
				else
					s2 = s2 + wi * xi
					w2 = w2 + wi
				end
			end
			local n1 = w1 > 1e-9 and s1 / w1 or c1
			local n2 = w2 > 1e-9 and s2 / w2 or c2
			local settled = (n1 - c1 < 0.05 and c1 - n1 < 0.05) and (n2 - c2 < 0.05 and c2 - n2 < 0.05)
			c1, c2 = n1, n2
			if settled then break end
		end
		local thr = 0.5 * (c1 + c2)
		local cw1, cw2, v1, v2, k1, k2 = 0, 0, 0, 0, 0, 0
		for i = 1, n do
			local xi, wi = x[i], w[i]
			if xi <= thr then
				local e = xi - c1
				cw1 = cw1 + wi
				v1 = v1 + wi * e * e
				k1 = k1 + 1
			else
				local e = xi - c2
				cw2 = cw2 + wi
				v2 = v2 + wi * e * e
				k2 = k2 + 1
			end
		end
		return c1, c2, cw1, cw2, v1, v2, k1, k2
	end

	-- general k (used for k = 3 only)
	local function km_run(x, w, n, k, lo, hi, mean)
		local c = { lo, mean, hi }
		local asg = {}
		for _ = 1, 4 do
			local changed = false
			local sw, sx = { 0, 0, 0 }, { 0, 0, 0 }
			for i = 1, n do
				local xi = x[i]
				local bq, bd = 1, xi - c[1]
				if bd < 0 then bd = -bd end
				for q = 2, k do
					local dd = xi - c[q]
					if dd < 0 then dd = -dd end
					if dd < bd then bq, bd = q, dd end
				end
				if asg[i] ~= bq then asg[i] = bq changed = true end
				sw[bq] = sw[bq] + w[i]
				sx[bq] = sx[bq] + w[i] * xi
			end
			for q = 1, k do
				if sw[q] > 1e-9 then c[q] = sx[q] / sw[q] end
			end
			if not changed then break end
		end
		local cw, sp, cn = { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 }
		local tw, wcss = 0, 0
		for i = 1, n do
			local q = asg[i]
			local e = x[i] - c[q]
			cw[q] = cw[q] + w[i]
			cn[q] = cn[q] + 1
			sp[q] = sp[q] + w[i] * e * e
			wcss = wcss + w[i] * e * e
			tw = tw + w[i]
		end
		for q = 1, k do
			sp[q] = cw[q] > 1e-9 and math.sqrt(sp[q] / cw[q]) or 0
			cw[q] = cw[q] / tw
		end
		return c, cw, sp, wcss, cn
	end

	-- real centres of the target's desync from the last ~32 samples (newer samples weigh more)
	local function clusters_of(st, t)
		local b = st.buf
		local n = #b
		if n < 8 then st.clus = nil return end
		local ref = b[n].o
		local x, w = {}, {}
		local m, tw, mean = 0, 0, 0
		local lo, hi = 1e9, -1e9
		local ft = (st.flip_t or 0) - 0.001
		for i = math.max(1, n - 31), n do
			local bi = b[i]
			local age = t - bi.t
			if age <= 1.5 and bi.t >= ft then
				local wt = math.exp(-age / 0.45)
				local v = bi.o - ref
				if v > 180 then v = v - 360 elseif v < -180 then v = v + 360 end
				m = m + 1
				x[m] = v
				w[m] = wt
				tw = tw + wt
				mean = mean + v * wt
				if v < lo then lo = v end
				if v > hi then hi = v end
			end
		end
		if m < 8 or tw < 1.5 then st.clus = nil return end
		mean = mean / tw
		local e1 = 0
		for i = 1, m do
			local e = x[i] - mean
			e1 = e1 + w[i] * e * e
		end
		local sd1 = math.sqrt(e1 / tw)
		local list
		if hi - lo >= 14 and sd1 > 3 then
			local c1, c2, cw1, cw2, v1, v2, k1, k2 = km2(x, w, m, lo, hi)
			local e2 = v1 + v2
			local gap = c1 > c2 and c1 - c2 or c2 - c1
			local f1, f2 = cw1 / tw, cw2 / tw
			if e2 <= 0.35 * e1 and k1 >= 2 and k2 >= 2 and f1 >= 0.06 and f2 >= 0.06 and gap >= 10 then
				list = {
					{ c = c1 + ref, w = f1, s = cw1 > 1e-9 and math.sqrt(v1 / cw1) or 0 },
					{ c = c2 + ref, w = f2, s = cw2 > 1e-9 and math.sqrt(v2 / cw2) or 0 },
				}
				-- a third state only if two tight clusters do not explain the data
				if m >= 14 and hi - lo >= 28 and math.sqrt(e2 / tw) > 8 then
					local c3, w3, s3, e3, n3 = km_run(x, w, m, 3, lo, hi, mean)
					local mn = math.min(c3[1], c3[2], c3[3])
					local mx = math.max(c3[1], c3[2], c3[3])
					local md = c3[1] + c3[2] + c3[3] - mn - mx
					if e3 <= 0.4 * e2 and math.min(n3[1], n3[2], n3[3]) >= 2
						and math.min(w3[1], w3[2], w3[3]) >= 0.06
						and (md - mn) >= 10 and (mx - md) >= 10 then
						list = {}
						for q = 1, 3 do list[q] = { c = c3[q] + ref, w = w3[q], s = s3[q] } end
					end
				end
				for q = 1, #list do list[q].c = norm180(list[q].c) end
				-- strongest cluster first
				for i = 2, #list do
					local item = list[i]
					local pos = i
					while pos > 1 and list[pos - 1].w < item.w do
						list[pos] = list[pos - 1]
						pos = pos - 1
					end
					list[pos] = item
				end
			end
		end
		if not list then list = { { c = norm180(mean + ref), w = 1, s = sd1 } } end
		st.clus = { list = list, k = #list }
	end

	-- ---------- jitter period / phase by autocorrelation ----------
	local function phase_scan(st, t)
		st.phase = nil
		local b = st.buf
		local nb = #b
		if nb < 12 or t - b[1].t < 0.4 then return end
		local ref = b[nb].o
		local v = {}
		local idx = nb
		local mu = 0
		local lo, hi = 1e9, -1e9
		for k = PH_N, 1, -1 do
			local tk = t - (PH_N - k) * PH_DT
			while idx > 1 and b[idx].t > tk do idx = idx - 1 end
			local xv = b[idx].o - ref
			if xv > 180 then xv = xv - 360 elseif xv < -180 then xv = xv + 360 end
			v[k] = xv
			mu = mu + xv
			if xv < lo then lo = xv end
			if xv > hi then hi = xv end
		end
		if hi - lo < 10 then return end -- nothing moves: static, nothing to time
		mu = mu / PH_N
		local den = 0
		for k = 1, PH_N do
			local y = v[k] - mu
			v[k] = y
			den = den + y * y
		end
		if den < PH_N * 9 then return end -- std below 3 deg
		local r = {}
		for lag = 1, PH_K do
			local num = 0
			for i = 1, PH_N - lag do num = num + v[i] * v[i + lag] end
			r[lag] = (num / den) * (PH_N / (PH_N - lag))
		end
		local top, npk = -1, 0
		local pk = {}
		for lag = 2, PH_K do
			local rl = r[lag]
			if rl > r[lag - 1] and (lag == PH_K or rl >= r[lag + 1]) and rl >= 0.5 then
				npk = npk + 1
				pk[npk] = lag
				if rl > top then top = rl end
			end
		end
		if npk == 0 then return end
		local L = pk[1]
		for i = 1, npk do
			if r[pk[i]] >= 0.9 * top then L = pk[i] break end
		end
		-- refine the period below one tick: parabola through the peak and its two neighbours
		local delta = 0
		if L > 1 and L < PH_K then
			local dn = r[L - 1] - 2 * r[L] + r[L + 1]
			if dn < -1e-6 then
				delta = 0.5 * (r[L - 1] - r[L + 1]) / dn
				if delta > 0.5 then delta = 0.5 elseif delta < -0.5 then delta = -0.5 end
			end
		end
		st.phase = { P = (L + delta) * PH_DT, conf = clamp((r[L] - 0.4) / 0.5, 0, 1), ref = ref }
	end

	-- offset of the same phase one or more periods ago = offset at shot time (fire in phase)
	local function phase_pred(st, t, lead)
		local ph = st.phase
		if not ph then return nil end
		local b = st.buf
		if #b == 0 then return nil end
		if lead <= 0 then return hold_val(b, "o", t + lead) end
		local P = ph.P
		local m = math.ceil(lead / P)
		local ts = t + lead - m * P
		local acc, cnt, first = 0, 0, nil
		for j = 0, 2 do
			local tj = ts - j * P
			if tj >= b[1].t then
				local o = hold_val(b, "o", tj + 0.0078)
				if o ~= nil then
					local xv = norm180(o - ph.ref)
					if first == nil then first = xv end
					if math.abs(xv - first) <= 25 then
						acc = acc + xv
						cnt = cnt + 1
					end
				end
			end
		end
		if cnt == 0 then return nil end
		return norm180(acc / cnt + ph.ref)
	end

	-- ---------- sensors: every one is a signed offset (feet yaw - eye yaw) with a quality ----------
	local function sens_build(enemy, st, t, engine_on)
		local S = {}
		local ns = 0
		local eref = st.eye_ref or st.eye or 0
		local stab = 0.4 + 0.6 * (st.stab or 1)
		st.ph_sens = nil
		local function qual(o)
			if o < 0 then o = -o end
			return clamp((o - 5) / 15, 0, 1)
		end
		local function put(name, grp, off, q, w, sg)
			if q > 0.02 and w > 0 then
				ns = ns + 1
				local e = { name = name, grp = grp, off = off, q = q, w = w, s = sg or 9 }
				S[ns] = e
				return e
			end
		end
		if st.feet then
			local o = norm180(st.feet - eref)
			put("feet", "vis", o, qual(o) * stab, RX_W.feet)
		end
		if st.torso and (st.spd or 0) < 160 then
			local o = norm180(st.torso - eref)
			put("torso", "vis", o, qual(o) * stab, RX_W.torso)
		end
		if type(st.tw) == "number" and (st.tw >= 5 or st.tw <= -5) then
			local o = norm180((st.feet or st.eye or 0) + st.tw - eref)
			put("twist", "vis", o, qual(o) * stab, RX_W.twist)
		end
		if RX.dsn_signed and type(st.desync_raw) == "number" then
			put("dsign", "dsn", st.desync_raw, qual(st.desync_raw), RX_W.dsign)
		end
		if engine_on and RX.eng_ok and not st.takeover and type(st.ry) == "number" then
			local o = norm180(st.ry - eref)
			put("eng", nil, o, qual(o), RX_W.eng)
		end
		local cl = st.clus
		if cl then
			local f = (cl.k == 1) and 0.5 or 1
			for i = 1, #cl.list do
				local c = cl.list[i]
				put("clus", "vis", c.c, qual(c.c) * c.w * f, RX_W.clus, math.max(6, c.s * 1.3))
			end
		end
		if st.phase and st.phase_o ~= nil then
			st.ph_sens = put("phase", "vis", st.phase_o, qual(st.phase_o) * st.phase.conf, RX_W.phase, 8)
		end
		local memf = (st.orng or 0) >= 30 and 0.25 or 1
		if st.hist_off then
			put("hist", nil, st.hist_off, 1, memf * math.min(0.6, 0.12 * (st.hist_w or 0)), 10)
		end
		local ch = st.ctx_hit and st.ctx_hit[st.ctx or "stand"]
		if ch and t - (ch.t or 0) < 25 then
			local okc = true
			local lb = st.buf[#st.buf]
			if ch.o ~= nil and lb then
				local dv = norm180(lb.o - ch.o)
				okc = dv <= 30 and dv >= -30
			end
			if okc then
				put("ctx", nil, ch.off, 1, memf * math.min(1.2, 0.5 + 0.35 * (ch.n or 1)), 8)
			end
		end
		return S
	end

	-- ---------- fusion: weighted vote of all sensors; a miss removes a zone one head-step wide ----------
	local function fuse(enemy, st, t)
		local S = st.sens
		local calib = el.rs_calib:get()
		local pv, pd = pol_p(st, "vis"), pol_p(st, "dsn")
		local d = st.desync or 0
		if d < 0 then d = -d end
		local qd = clamp((d - 5) / 15, 0, 1)
		local cc, cw, ck = {}, {}, {}
		local nc, wmax = 0, 0
		for i = 1, #S do
			local s = S[i]
			local w = s.w * s.q * relw(st, s.name)
			if w > 0.01 then
				local bs = calib and st.sbias[s.name] or 0
				local k = 1 / s.s
				local o = s.off
				if s.grp then
					local p = (s.grp == "vis") and pv or pd
					nc = nc + 1 cc[nc] = o + bs cw[nc] = w * p ck[nc] = k
					nc = nc + 1 cc[nc] = bs - o cw[nc] = w * (1 - p) ck[nc] = k
					-- a sensor that only knows the side (its own size differs from |desync|) votes for that side at |desync|
					local ao = o < 0 and -o or o
					if qd > 0 and ao >= 8 and (ao - d > 12 or d - ao > 12) then
						local sd = (o >= 0) and d or -d
						nc = nc + 1 cc[nc] = sd + bs cw[nc] = 0.5 * w * p ck[nc] = 0.0833
						nc = nc + 1 cc[nc] = bs - sd cw[nc] = 0.5 * w * (1 - p) ck[nc] = 0.0833
					end
				else
					nc = nc + 1 cc[nc] = o + bs cw[nc] = w ck[nc] = k
				end
				if w > wmax then wmax = w end
			end
		end
		if nc == 0 and qd <= 0 then
			st.side = nil
			return
		end
		-- zones that already failed (decaying), as one-sided penalties
		local po, ps, pf, np = {}, {}, {}, 0
		local ml = st.miss
		for i = #ml, 1, -1 do
			local age = t - ml[i].t
			if age > 9 then
				table.remove(ml, i)
			else
				np = np + 1
				po[np] = ml[i].off
				ps[np] = 1 / ml[i].sg
				pf[np] = 0.85 * math.exp(-age / 5)
			end
		end
		local sc = st.sc
		local function total(c)
			local e = 0
			for i = 1, nc do
				local z = (c - cc[i]) * ck[i]
				e = e + cw[i] / (1 + z * z)
			end
			local r = 0
			if qd > 0 then
				local z = ((c < 0 and -c or c) - d) * 0.0833
				r = 0.8 * qd / (1 + z * z)
			end
			local p = 1
			for i = 1, np do
				local z = (c - po[i]) * ps[i]
				p = p * (1 - pf[i] / (1 + z * z))
			end
			local v = (c >= 0) and (sc.pos - sc.neg) or (sc.neg - sc.pos)
			if v > 3 then v = 3 elseif v < -3 then v = -3 end
			return (e + r) * p * (1 + 0.0667 * v), e * p
		end
		local cands, ncd = {}, 0
		local function addc(c)
			if c > 86 then c = 86 elseif c < -86 then c = -86 end
			for i = 1, ncd do
				local dd = cands[i] - c
				if dd < 6 and dd > -6 then return end
			end
			ncd = ncd + 1
			cands[ncd] = c
		end
		local wmin = 0.04 * wmax
		for i = 1, nc do
			if cw[i] >= wmin then addc(cc[i]) end
		end
		if qd > 0 then
			addc(d)
			addc(-d)
		end
		local best, bt, be = nil, -1, 0
		local evs = {}
		for i = 1, ncd do
			local tt, ee = total(cands[i])
			evs[i] = ee
			if tt > bt then best, bt, be = cands[i], tt, ee end
		end
		if best == nil then
			st.side = nil
			return
		end
		-- hill-climb inside the winning mode so merged sources give an in-between angle
		local stp = 5
		for _ = 1, 2 do
			local c2 = best - stp
			if c2 < -86 then c2 = -86 end
			local t2, e2 = total(c2)
			if t2 > bt then best, bt, be = c2, t2, e2 end
			c2 = best + stp
			if c2 > 86 then c2 = 86 end
			t2, e2 = total(c2)
			if t2 > bt then best, bt, be = c2, t2, e2 end
			stp = stp * 0.5
		end
		local other = 0
		for i = 1, ncd do
			local dd = cands[i] - best
			if (dd >= 20 or dd <= -20) and evs[i] > other then other = evs[i] end
		end
		local conf = clamp((be - other) / (be + other + 0.25), 0, 1)
		-- hysteresis: keep the old answer unless the new mode is clearly better
		local old = st.side
		local nohyst = st.nohyst
		st.nohyst = false
		if old and old.mode == "fuse" and old.off ~= nil and not nohyst then
			local dd = best - old.off
			if dd < 5 and dd > -5 then
				best = old.off
			else
				local to = total(old.off)
				if to * 1.1 >= bt then best = old.off end
			end
		end
		local mode = "fuse"
		local pb = (calib and st.sbias.phase) or 0
		if st.phase and st.phase_o ~= nil then
			local sgn = (pv >= 0.5) and 1 or -1
			local pconf = st.phase.conf * math.abs(2 * pv - 1) * math.min(1, relw(st, "phase"))
			-- a clear period always wins: a snapshot of the current phase is stale by the time the shot lands
			if st.phase.conf >= 0.5 or pconf > conf then
				mode, conf = "phase", pconf
				best = clamp(sgn * st.phase_o + pb, -86, 86)
			end
		end
		st.side = { off = best, conf = conf, ev = be, n = nc, mode = mode, pb = pb }
	end

	-- per tick, only for a target in phase mode: re-read the offset at shot time
	local function phase_tick(st, t)
		local sd = st.side
		if not sd or sd.mode ~= "phase" or not st.phase then return end
		local o = phase_pred(st, t, st.lead or 0)
		if o == nil then return end
		local sgn = (pol_p(st, "vis") >= 0.5) and 1 or -1
		sd.off = clamp(sgn * o + (sd.pb or 0), -86, 86)
		st.phase_o = o
		if st.ph_sens then st.ph_sens.off = o end
	end

	-- ---------- watchdog: forget stale adaptation ----------
	wd_reset = function(st, t, why)
		st.locked = nil
		st.bad = {}
		st.miss = {}
		for _, c in pairs(st.cands) do
			c.score = c.score * 0.3
			c.bad_until = 0
			c.streak = 0
			c.misses = 0
		end
		st.misses = 0
		st.active = nil
		st.ctx_hit = {}
		st.pol = {}
		st.rel = {}
		st.sbias = {}
		st.sc = { pos = 0, neg = 0 }
		st.wd_fail = 0
		st.wd_count = (st.wd_count or 0) + 1
		st.wd_baim_until = t + 0.8
		st.rx_dirty = true
		if el.rs_dbg:get() then
			client.log(string.format("[RES] watchdog reset %s (%s) #%.0f", tostring(st.name), why, st.wd_count))
		end
	end

	local function wd_check(st, t)
		if not el.rs_wdog:get() then return end
		local r = st.orng
		if r == nil then return end
		local k = st.wd_kind
		if k == nil then
			st.wd_kind = (r >= 30) and "jumping" or "steady"
			st.wd_since = t
			return
		end
		local nk = k
		if k == "steady" and r >= 30 then nk = "jumping" elseif k == "jumping" and r < 12 then nk = "steady" end
		if nk == k then
			st.wd_cand = nil
			return
		end
		if st.wd_cand ~= nk then
			st.wd_cand = nk
			st.wd_ct = t
			return
		end
		-- the new state held for 0.6 s and the old one had been stable for 1.5 s: the target changed its AA
		if t - st.wd_ct >= 0.6 then
			if t - (st.wd_since or 0) >= 1.5 then
				wd_reset(st, t, k .. ">" .. nk)
			end
			st.wd_kind = nk
			st.wd_since = t
			st.wd_cand = nil
		end
	end

	-- ---------- per-target update ----------
	-- cheap numeric fingerprint of everything the fusion reads; unchanged -> the old verdict still stands
	local function r2(x) return math.floor(x * 0.5 + 0.5) end
	local function fuse_sig(st, eref)
		local sg = 0
		if st.feet then sg = sg + r2(norm180(st.feet - eref)) * 3 end
		if st.torso then sg = sg + r2(norm180(st.torso - eref)) * 5 end
		if type(st.tw) == "number" then sg = sg + r2(st.tw) * 7 end
		sg = sg + r2(st.desync or 0) * 11 + r2(st.desync_raw or 0) * 13
		if type(st.ry) == "number" then sg = sg + r2(norm180(st.ry - eref)) * 17 end
		sg = sg + #st.miss * 101 + math.floor((st.sc.pos - st.sc.neg) * 2) * 31
		sg = sg + math.floor(pol_p(st, "vis") * 50) * 37 + math.floor(pol_p(st, "dsn") * 50) * 41
		local cl = st.clus
		if cl then sg = sg + r2(cl.list[1].c) * 43 + cl.k * 47 end
		if st.phase_o ~= nil then sg = sg + r2(st.phase_o) * 53 end
		if st.hist_off then sg = sg + st.hist_off * 59 end
		local ch = st.ctx_hit[st.ctx or "stand"]
		if ch then sg = sg + ch.off * 61 + (ch.n or 0) * 67 end
		sg = sg + math.floor((st.stab or 1) * 5) * 71 + (st.o_static and 73 or 0)
		return sg
	end

	rx_update = function(enemy, st, t, engine_on)
		buf_push(st, t, st.eye, st.feet or st.eye, st.torso)
		local pred = el.rs_pred:get()
		if pred and st.kind == "spin" then
			local u = predict_yaw(st, st.lead or 0, t)
			st.eye_ref = u or st.eye
		else
			st.eye_ref = st.eye
		end
		if t < (st.rx_next or 0) and not st.rx_dirty then
			local sd = st.side
			local ph = st.phase
			if sd and sd.mode == "phase" then
				phase_tick(st, t)
			elseif st.o_hv ~= nil and t >= (st.flip_at or 0) and not (ph and ph.conf >= 0.5) then
				-- the measured offset jumped (side flip): old verdict and old failed zones no longer apply
				local b = st.buf
				local last = b[#b]
				if last then
					local dj = last.o - st.o_hv
					if dj > 180 then dj = dj - 360 elseif dj < -180 then dj = dj + 360 end
					if dj > 35 or dj < -35 then
						-- a plateau flip (rare) starts a new statistics window; fast jitter keeps its history
						if t - (st.flip_prev or -9) > 0.3 then st.flip_t = last.t end
						st.flip_prev = t
						st.flip_det = t
						st.flip_at = t + 0.06
						st.rx_dirty = true
						st.nohyst = true
						st.miss = {}
						st.bad = {}
						st.locked = nil
						st.clus = nil
						st.cl_next = 0
					end
				end
			end
			return
		end
		if os.clock() - RXB.t0 > 0.002 then
			st.rx_next = t + 0.02
			return
		end
		local forced = st.rx_dirty
		st.rx_dirty = false
		-- a steady target is re-read slowly; anything that moves is re-read ten times a second
		st.rx_next = t + (st.o_static and 0.2 or 0.1)
		local lead = lead_time()
		st.lead = pred and lead or 0
		model_update(enemy, st, t)
		local b = st.buf
		local n = #b
		st.o_hv = b[n] and b[n].o or nil
		-- how much does the measured offset (feet - eye) move? turning the mouse moves both angles together
		local ft = (st.flip_t or 0) - 0.001
		local oref = b[n] and b[n].o or 0
		local olo, ohi, oc = 1e9, -1e9, 0
		for i = n, math.max(1, n - 31), -1 do
			local bi = b[i]
			if t - bi.t > 0.5 or bi.t < ft then break end
			local v = bi.o - oref
			if v > 180 then v = v - 360 elseif v < -180 then v = v + 360 end
			oc = oc + 1
			if v < olo then olo = v end
			if v > ohi then ohi = v end
		end
		st.orng = (oc >= 3) and (ohi - olo) or nil
		st.o_static = st.orng ~= nil and st.orng < 12
		local sp, sn, cnt = 0, 0, 0
		for i = math.max(1, n - 4), n do
			if b[i].t >= ft then
				local o = b[i].o
				cnt = cnt + 1
				if o > 5 then sp = sp + 1 elseif o < -5 then sn = sn + 1 end
			end
		end
		st.stab = (cnt >= 2 and (sp + sn) > 0) and (math.abs(sp - sn) / (sp + sn)) or 1
		st.tw = safe(entity.get_player_twist_deg, enemy)
		-- is anim.desync really signed? (both signs seen over all targets)
		local dr = st.desync_raw
		if type(dr) == "number" and (dr >= 6 or dr <= -6) then
			if dr > 0 then RX.dp = RX.dp + 1 else RX.dn = RX.dn + 1 end
			if RX.dp >= 8 and RX.dn >= 8 then RX.dsn_signed = true end
		end
		-- engine read-back: only trusted after it matched my own override on a static target
		if st.takeover and type(st.applied) == "number" then
			st.ry = nil
			if st.o_static and t >= (st.eng_chk_at or 0) then
				st.eng_chk_at = t + 1
				local ry = safe(entity.get_prop, enemy, "resolved_yaw")
				if type(ry) == "number" then
					local chk = math.abs(norm180(ry - st.eye - st.applied))
					if chk <= 4 then RX.eng_ok_n = RX.eng_ok_n + 1 elseif chk > 12 then RX.eng_bad_n = RX.eng_bad_n + 1 end
					RX.eng_ok = RX.eng_ok_n >= 3 and RX.eng_ok_n >= 2 * RX.eng_bad_n
				end
			end
		elseif engine_on and RX.eng_ok then
			local ry = safe(entity.get_prop, enemy, "resolved_yaw")
			st.ry = type(ry) == "number" and ry or nil
		else
			st.ry = nil
		end
		-- jitter period first: when it explains the series, the clusters are not needed
		local ph_ok = false
		if el.rs_phase:get() then
			if t >= (st.ph_next or 0) then
				st.ph_next = t + 0.25
				phase_scan(st, t)
			end
			st.phase_o = st.phase and phase_pred(st, t, st.lead) or nil
			ph_ok = st.phase ~= nil and st.phase.conf >= 0.5
		else
			st.phase = nil
			st.phase_o = nil
		end
		if el.rs_clus:get() and not ph_ok then
			if t >= (st.cl_next or 0) then
				st.cl_next = t + 0.25
				clusters_of(st, t)
			end
		else
			st.clus = nil
		end
		local sig = fuse_sig(st, st.eye_ref or st.eye or 0)
		if forced or sig ~= st.fz_sig or t >= (st.fz_t or 0) then
			st.fz_sig = sig
			st.fz_t = t + 0.5
			st.sens = sens_build(enemy, st, t, engine_on)
			fuse(enemy, st, t)
		end
		wd_check(st, t)
		if el.rs_dbg:get() and t >= (st.dbg_at or 0) then
			st.dbg_at = t + 1
			local sd = st.side
			client.log(string.format("[RES] %s kind=%s d=%.0f side=%s conf=%.2f mode=%s pol=%.2f/%.2f K=%s per=%s lead=%.0fms step=%.0f",
				tostring(st.name), tostring(st.kind), math.abs(st.desync or 0),
				sd and string.format("%+.0f", sd.off) or "-", sd and sd.conf or 0, sd and sd.mode or "-",
				pol_p(st, "vis"), pol_p(st, "dsn"),
				st.clus and tostring(st.clus.k) or "-",
				st.phase and string.format("%.0fms", st.phase.P * 1000) or "-",
				(st.lead or 0) * 1000, st.mm_step or 0))
		end
	end

	-- a copy of the sensors as they were when the shot was fired
	rx_snap = function(S)
		if not S then return nil end
		local o = {}
		for i = 1, #S do
			local e = S[i]
			o[i] = { name = e.name, grp = e.grp, off = e.off, q = e.q, w = e.w, s = e.s }
		end
		return o
	end

	-- ---------- learning from my own shots ----------
	-- A hit tells which sensor reading (direct or mirrored) was right -> sign convention,
	-- trust and a per-sensor bias. A miss only removes the failed zone and gently lowers trust.
	rx_learn = function(st, info, hit)
		if not info or not info.took then return end
		local X = info.offset
		if type(X) ~= "number" then return end
		if hit and info.o ~= nil then
			local ch = st.ctx_hit[info.ctx or st.ctx or "stand"]
			if ch and math.abs(ch.off - X) <= 4 then ch.o = info.o end
		end
		-- a shot fired around a side flip says nothing about the estimate: the target just changed side
		local fd = st.flip_det
		if fd and info.tf and info.tf - fd < 0.2 and fd - info.tf < 0.2 then return end
		local t = now()
		local sgk = (X >= 0) and "pos" or "neg"
		st.sc[sgk] = st.sc[sgk] + (hit and 1 or -0.5)
		local sig = el.rs_aaa:get() and math.max(8, 0.5 * (st.mm_step or 38)) or 5
		local ml = st.miss
		if hit then
			for i = #ml, 1, -1 do
				if math.abs(ml[i].off - X) <= ml[i].sg then table.remove(ml, i) end
			end
		else
			ml[#ml + 1] = { off = X, t = t, sg = sig }
			if #ml > 6 then table.remove(ml, 1) end
		end
		st.rx_dirty = true
		local S = info.sens
		if not S then return end
		local calib = el.rs_calib:get()
		local seen_g, seen_n = {}, {}
		for i = 1, #S do
			local s = S[i]
			local nm = s.name
			local bs = calib and st.sbias[nm] or 0
			local ed = X - (s.off + bs)
			local em = X - (bs - s.off)
			local direct = ed <= 22 and ed >= -22
			local mirror = em <= 22 and em >= -22
			if s.grp and not seen_g[s.grp] and direct ~= mirror then
				seen_g[s.grp] = true
				local ag, at
				if hit then
					ag = direct and 0.85 or 0.15
					at = ag
				else
					ag = direct and 0.46 or 0.54
					at = direct and 0.28 or 0.72
				end
				if st.o_static then pol_upd(RX.pol, s.grp, ag, 0.08, 0.92) end
				pol_upd(st.pol, s.grp, at, 0.2, 0.8)
			end
			if not seen_n[nm] then
				seen_n[nm] = true
				if direct or mirror then
					if hit then
						if st.o_static then rel_bump(RX.rel, nm, 1.04) end
						rel_bump(st.rel, nm, 1.06)
						if calib then
							local e = ed
							if mirror and (not direct or math.abs(em) < math.abs(ed)) then e = em end
							st.sbias[nm] = clamp((st.sbias[nm] or 0) + 0.3 * e, -20, 20)
						end
					else
						if st.o_static then rel_bump(RX.rel, nm, 0.97) end
						rel_bump(st.rel, nm, 0.94)
					end
				elseif hit then
					if st.o_static then rel_bump(RX.rel, nm, 0.97) end
					rel_bump(st.rel, nm, 0.94)
				end
			end
		end
		hist_dirty = true
		if el.rs_dbg:get() then
			client.log(string.format("[RES] %s %s off=%+.0f pol=%.2f/%.2f", tostring(st.name),
				hit and "HIT" or "MISS", X, pol_p(st, "vis"), pol_p(st, "dsn")))
		end
	end
end
local function off_bad(st, off, t)
local b = st.bad
if not b then return false end
for i = #b, 1, -1 do
	local e = b[i]
	if t >= e.t then
		table.remove(b, i)
	elseif math.abs(e.off - off) <= 5 then
		return true
	end
end
return false
end
local function bad_add(st, off, t, dur)
local b = st.bad
if not b then b = {} st.bad = b end
b[#b + 1] = { off = off, t = t + dur }
if #b > 8 then table.remove(b, 1) end
end
local function off_clear(st, off)
local b = st.bad
if not b then return end
for i = #b, 1, -1 do
	if math.abs(b[i].off - off) <= 5 then table.remove(b, i) end
end
end
local function ctx_of(enemy, pre)
local inf = pre or safe(entity.get_info, enemy)
if type(inf) == "table" then
	if inf.is_in_air then return "air" end
	if inf.is_crouching then return "duck" end
	if (inf.speed or 0) > 5 then return "move" end
	return "stand"
end
local sp = safe(entity.get_player_speed, enemy) or 0
return sp > 5 and "move" or "stand"
end
local function hyp_values(enemy, st, mode, t)
local out = {}
local eye = st.eye or 0
local eref = st.eye_ref or eye
local spd = safe(entity.get_player_speed, enemy) or 0
st.spd = spd
local d = math.abs(st.desync or 0)
local function add(name, off, det, conf)
	if type(off) ~= "number" then return end
	off = clamp_off(off)
	for i = 1, #out do
		if math.abs(out[i].off - off) <= 4 then
			local o = out[i]
			if name == "side" then
				-- the fused side keeps the primary name of a merged entry, the others are only credited
				o.also = o.also or {}
				o.also[#o.also + 1] = o.name
				o.name, o.det, o.conf, o.off = "side", true, conf, off
			elseif det and not o.det then
				o.also = o.also or {}
				o.also[#o.also + 1] = o.name
				o.name, o.det, o.conf = name, true, conf
			elseif o.name ~= name then
				o.also = o.also or {}
				o.also[#o.also + 1] = name
			end
			return
		end
	end
	out[#out + 1] = { name = name, off = off, det = det == true, conf = conf }
end
-- a target in phase mode alternates by design: one remembered angle can only be right half of the time
local in_phase = st.side ~= nil and st.side.mode == "phase"
if st.hist_off and mode ~= "Brute" and mode ~= "Freestanding" and not in_phase then
	add("hist", st.hist_off, true)
end
if st.ctx_hit and mode ~= "Brute" and mode ~= "Freestanding" and not in_phase then
	local ch = st.ctx_hit[st.ctx or "stand"]
	if ch and t - (ch.t or 0) < 25 then
		local lb = st.buf[#st.buf]
		local dv = (ch.o ~= nil and lb) and norm180(lb.o - ch.o) or 0
		-- a confirmed offset holds only while the sensors read what they read at that hit
		if dv <= 30 and dv >= -30 then add("ctx", ch.off, true) end
	end
end
for _, name in ipairs(MODE_EST[mode] or MODE_EST.Mixed) do
	if name == "eye" then
		if d < 6 then add("eye", 0, true) end
	elseif name == "side" then
		-- one measured side (sensors + clusters + phase + learned sign), not a +d / -d guess
		local sd = st.side
		if sd and sd.off then add("side", sd.off, true, sd.conf or 0) end
	elseif name == "lby" then
		if st.lby and spd < 160 then add("lby", norm180(st.lby - eref), true) end
	elseif name == "torso" then
		if st.torso and spd < 160 then add("torso", norm180(st.torso - eref), true) end
	elseif name == "feet" then
		if st.feet then add("feet", norm180(st.feet - eref), true) end
	elseif name == "twist" then
		local tw = st.tw
		if tw == nil then tw = safe(entity.get_player_twist_deg, enemy) end
		if type(tw) == "number" and math.abs(tw) >= 5 then
			add("twist", norm180((st.feet or eye) + tw - eref), true)
		end
	elseif name == "spin" then
		if st.feet and #st.samples >= 3 and (st.kind == "spin" or st.kind == "unknown") then
			add("spin", norm180(st.feet - predict_yaw(st, lead_time(), t)), true)
		end
	elseif name == "brute" then
		local idx = st.ring_phase or 1
		if idx > #R.ring then idx = 1 end
		for k = 0, #R.ring - 1 do
			local j = ((idx - 1 + k) % #R.ring) + 1
			if not off_bad(st, R.ring[j], t) then
				idx = j
				break
			end
		end
		add("brute", R.ring[idx], false)
	end
end
return out
end
local function hist_apply(enemy, st)
if not el.rs_hist:get() then return end
st.hist_done = true
local key = hist_key(enemy)
local rec = key and HIST.entries[key]
if not rec then return end
local hits = rec.hits or 0
if hits < 1 then return end
local name, n = hist_top_name(rec)
local off, m = hist_top_off(rec)
if name == "animP" or name == "animN" or name == "jitP" or name == "jitN" then name = "side" end
st.hist_w = math.min(6, hits)
if off and m and m >= 2 then
	st.hist_off = clamp_off(off)
	cand(st, "hist").score = math.max(cand(st, "hist").score, math.min(6, m * 0.8))
end
if name and n >= 2 then
	local cc = cand(st, name)
	cc.score = math.max(cc.score, math.min(8, n))
	st.best_name = name
end
end
local function resolve(enemy, st, mode, t)
local conf = el.rs_conf:get()
local limit = el.rs_miss:get()
if st.locked and t < st.locked_until then
	if st.locked_ctx == nil or st.locked_ctx == st.ctx then
		return clamp_off(st.locked), true
	end
	st.locked = nil
end
if st.mode_used ~= mode then
	st.mode_used = mode
	st.active = nil
	st.misses = 0
	st.mode_since = t
end
local dt = t - (st.last_eval or t)
if dt > 0 and dt < 1.5 then
	local f = math.max(0, 1 - dt * 0.4)
	for _, c in pairs(st.cands) do c.score = c.score * f end
end
st.last_eval = t
local list = hyp_values(enemy, st, mode, t)
-- a confident fused side is the verdict (it already weighs hits, history and sensors);
-- the name-score juggling below only decides while the fusion is unsure
for i = 1, #list do
	if list[i].name == "side" then
		if (list[i].conf or 0) >= (el.rs_sure:get() or 10) / 100 and ((st.side and st.side.mode == "phase") or not off_bad(st, list[i].off, t)) then
			list = { list[i] }
		end
		break
	end
end
if #list == 0 then list[1] = { name = "brute", off = 0, det = false } end
local alive = {}
for i = 1, #list do
	local c = cand(st, list[i].name)
	if not (c.bad_until and t < c.bad_until) and not off_bad(st, list[i].off, t) then alive[#alive + 1] = list[i] end
end
if #alive == 0 then
	for i = 1, #list do
		local c = cand(st, list[i].name)
		if not (c.bad_until and t < c.bad_until) then alive[#alive + 1] = list[i] end
	end
end
if #alive == 0 then alive = list end
local best_det = nil
for i = 1, #alive do
	local h = alive[i]
	if h.det and (not best_det or cand(st, h.name).score > cand(st, best_det.name).score) then
		best_det = h
	end
end
local cur = nil
for i = 1, #alive do
	if alive[i].name == st.active then
		cur = alive[i]
		break
	end
end
local best, best_score = nil, -math.huge
local det_ok = best_det ~= nil and cand(st, best_det.name).score >= -3
for i = 1, #alive do
	local h = alive[i]
	if not (det_ok and not h.det) then
		local sc = cand(st, h.name).score + (h.det and 0.35 or 0)
		if h.name == "hist" then sc = sc + math.min(2, (st.hist_w or 0) * 0.3) end
		if h.name == st.best_name then sc = sc + 0.5 end
		if sc > best_score then
			best, best_score = h, sc
		end
	end
end
local switch = false
if not cur then
	switch = true
elseif st.misses >= limit then
	switch = true
elseif best and best.name ~= cur.name and best_score > cand(st, cur.name).score + 1.2 then
	switch = true
elseif cur.name == "brute" and best_det and (t - (st.switch_at or 0)) > 0.3 then
	switch = true
end
if switch then
	if cur then cand(st, cur.name).last = t end
	local chosen = best or best_det or alive[1]
	if cur and chosen.name == cur.name then
		local alt, alt_score = nil, -math.huge
		for i = 1, #alive do
			local h = alive[i]
			if h.name ~= cur.name and not (best_det and h.name == "brute") then
				local sc = cand(st, h.name).score + (h.det and 0.2 or 0)
				if sc > alt_score then
					alt, alt_score = h, sc
				end
			end
		end
		if alt then chosen = alt end
	end
	st.active = chosen.name
	st.frozen = chosen.off
	st.misses = 0
	st.switch_at = t
end
local hb = nil
for i = 1, #alive do
	if alive[i].name == st.active then
		hb = alive[i]
		break
	end
end
st.active_also = hb and hb.also or nil
local off = hb and hb.off or (st.frozen or 0)
local score = st.active and cand(st, st.active).score or 0
local det_sure = hb ~= nil and hb.name ~= "brute"
if det_sure and hb.name == "side" and (hb.conf or 0) < (el.rs_sure:get() or 10) / 100 then det_sure = false end
local sure = (st.locked ~= nil)
	or (st.last_hit ~= nil and t - st.last_hit < 3.0)
	or (score >= conf)
	or det_sure
	or (mode == "Brute" or mode == "Freestanding")
return clamp_off(off), sure
end
-- "matrix" (fem_rez_v9 BuildMatrix/ApplyPair, trimmed to the one angle the resolver just committed to):
-- joint damage / hitchance scoring across hitboxes; the winner becomes the only allowed hitbox for that
-- target. Only per-player plist keys are used, so nothing global has to be restored afterwards.
local MX_HITBOXES = { "head", "chest", "pelvis", "arms", "legs" }
local MX_LIST = { head = { "head" }, chest = { "chest" }, pelvis = { "pelvis" }, arms = { "arms" }, legs = { "legs" } }
for k, v in pairs(MX_LIST) do HB_KEY[v] = k end
local function mx_score(dmg, hc, lethal, part)
local score = lethal and (4000 + hc) or (dmg * 10 + hc * 1.5)
if part == "head" then score = score + 8 end
return score
end
local function matrix_pick(enemy, r, off, no_head)
local eye = safe(client.eye_position)
local hp = tonumber(safe(entity.get_player_health, enemy))
if not eye or not hp then return nil end
local max_parts = clamp(floor(el.rs_mx_parts:get() or 3), 1, #MX_HITBOXES)
local finisher = el.rs_mx_low:get() and hp <= (el.rs_mx_lowhp:get() or 40)
local only_vis = el.rs_mx_vis:get()
local max_walls = el.rs_mx_walls:get() or 1
local wb_dmg = el.rs_mx_wbdmg:get() or 10
local wb_hc = el.rs_mx_wbhc:get() or 15
local smart = el.rs_mx_smart:get() or finisher
local min_dmg = el.rs_mx_mindmg:get() or 70
local dt_ready = el.rs_mx_dt:get() and safe(rage.is_double_tap_charged) == true
local hp_eff = (hp > 1 and dt_ready) and hp * 0.55 or hp
-- body-aim is forced for this target: the head is not a candidate
local parts = {}
for i = 1, #MX_HITBOXES do
	local p = MX_HITBOXES[i]
	if #parts < max_parts and not (no_head and p == "head") then parts[#parts + 1] = p end
end
if finisher then
	local have = {}
	for i = 1, #parts do have[parts[i]] = true end
	for i = 1, #MX_HITBOXES do
		local p = MX_HITBOXES[i]
		if not have[p] and not (no_head and p == "head") then parts[#parts + 1] = p end
	end
end
local best, best_score = nil, -1
local best_head, best_head_score = nil, -1
local valid = {}
for i = 1, #parts do
	local part = parts[i]
	if not only_vis or vis_of(eye, enemy, part) == true then
		local dmg, is_wb, walls = safe(rage.get_damage, eye, enemy, part)
		if type(dmg) == "number" and dmg > 0 then
			local hc = safe(rage.get_hitchance, enemy, part) or 0
			local lethal = dmg >= hp_eff
			local wall = is_wb == true
			walls = walls or 0
			local skip = false
			if wall then
				if walls > max_walls or dmg < wb_dmg or hc < wb_hc then skip = true end
			end
			if not skip and not wall and not lethal and dmg < min_dmg and not finisher then skip = true end
			if not skip and lethal and dmg < min_dmg and not wall and not smart then skip = true end
			if not skip then
				local score = mx_score(dmg, hc, lethal, part)
				if wall then score = score - walls * 12 end
				if dt_ready and part == "head" then score = score + 120 + hc end
				local pk = { off = off, part = part, dmg = dmg, hc = hc, lethal = lethal, wall = wall, walls = walls, fin = finisher, nh = no_head }
				valid[part] = { pk = pk, score = score }
				if score > best_score then best_score, best = score, pk end
				if part == "head" and score > best_head_score then best_head_score, best_head = score, pk end
			end
		end
	end
end
-- keep the previous part unless the new one is clearly better (no head/chest flicker between scans)
local prev = r.mx_pick
if best and prev and prev.off == off and prev.part ~= best.part then
	local pv = valid[prev.part]
	if pv and best_score < pv.score * 1.08 + 5 then best = pv.pk end
end
if dt_ready and best_head then best = best_head end
return best
end
-- fake pitch (учу_1): the target's pitch swings by more than 45 deg inside ~0.25 s -> its head is not where it looks
local function fp_update(st, pitch, t)
local h = st.pitch_h
if not h then
	h = {}
	st.pitch_h = h
end
if t - (st.pitch_t or 0) >= 0.035 then
	st.pitch_t = t
	h[#h + 1] = pitch
	if #h > 7 then table.remove(h, 1) end
end
local lo, hi = 1e9, -1e9
for i = 1, #h do
	local v = h[i]
	if v < lo then lo = v end
	if v > hi then hi = v end
end
st.fake_pitch = #h >= 4 and (hi - lo) > 45
end
local engine_prev, emode_prev, emiss_prev, source_prev = nil, nil, nil, nil
local function apply_resolver()
local source = el.rs_source:get()
local engine_off = source == "Lua"
local engine_global = not engine_off
local use_lua = engine_off or source == "Combined"
if engine_global ~= engine_prev then
	safe(rage.set_resolver_enabled, engine_global)
	engine_prev = engine_global
end
if engine_global then
	local em = el.rs_emode:get()
	if em ~= emode_prev then
		safe(rage.set_resolver_mode, em)
		emode_prev = em
	end
	local ml = el.rs_emiss:get()
	if ml ~= emiss_prev then
		safe(rage.set_resolver_miss_limit, ml)
		emiss_prev = ml
	end
end
if source ~= source_prev then
	plist_reset_all()
	source_prev = source
end
local lua_mode = el.rs_mode:get()
local baim_limit = el.rs_baim:get()
local safe_pt = el.rs_safe:get() and "Force" or false
local afd_on = el.afd_on:get()
local ad_on = el.ad_enabled:get()
local ad_prio = el.ad_prio:get()
local take_only = el.rs_take:get()
local guard = el.oc_enabled:get()
local wh_block = el.oc_block:get()
local freeze_dt = el.aa_freez_dt:get() and dt_active()
local t = now()
RXB.t0 = os.clock()
local enemies = entity.get_enemies()
ENEMIES = enemies
local origin, info
if guard then origin, info = server_eye() end
for _, enemy in ipairs(enemies) do
	if entity.is_alive(enemy) then
		local slot = entity.get_player_slot(enemy)
		if slot then
			local g = get_g(slot)
			local r = get_r(slot)
			local cv = pc_slot(slot, t)
			if not r.hist_done then hist_apply(enemy, r) end
			if g.name == nil then
				g.name = safe(entity.get_player_name, enemy) or tostring(slot)
				r.name = g.name
			end
			local blocked, hb = false, HB_ALL
			local ad_recent = false
			local afd_recent = false
			if guard then
				blocked = update_guard(g, enemy, t, origin, info)
				hb = hitbox_list(g)
			end
			if ad_on then
				local ad_block
				ad_block, ad_recent = update_antidt(g, enemy, t)
				if ad_block then
					blocked = true
					hb = HB_BODY
				elseif ad_recent then
					hb = HB_BODY
				end
			end
			if afd_on and update_afd(g, enemy, t) then
				afd_recent = true
				hb = HB_BODY
			end
			local baim = (baim_limit > 0 and g.occl >= baim_limit)
				or (guard and not g.head and g.body)
				or (guard and not g.vis)
				or ad_recent
				or afd_recent
				or (r.wd_baim_until or 0) > t
				or (el.rs_fp:get() and r.fake_pitch == true)
			pset(cv, enemy, "High priority", (ad_recent and ad_prio) and true or false)
			local offset, sure = 0, false
			if use_lua and not blocked then
				local pitch, eye = target_angles(enemy)
				r.anim = safe(entity.get_anim_state, enemy)
				r.desync = r.anim and (r.anim.desync or 0) or 0
				local ginfo = safe(entity.get_info, enemy)
				r.ctx = ctx_of(enemy, ginfo)
				r.delta_raw = ginfo and ginfo.desync_delta
				push_sample(r, eye, target_feet(enemy) or eye, t)
				if el.rs_fp:get() then fp_update(r, pitch, t) end
				r.kind, r.amp = classify(r)
				guard_call(rx_update, enemy, r, t, engine_global)
				if freeze_dt and r.locked then
					offset = r.frozen or 0
					sure = true
				else
					offset, sure = resolve(enemy, r, lua_mode, t)
				end
				if el.rs_dsign:get() then offset = clamp_off(-offset) end
			end
			local take = (use_lua and not blocked) and (engine_off or sure or not take_only)
			local mx_list = nil
			if take then
				pset(cv, enemy, "Force body yaw", true)
				pset(cv, enemy, "Override yaw offset", offset)
				r.applied = offset
				if el.rs_mx:get() and not ad_recent and not afd_recent then
					local mx_nh = baim and true or false
					if t >= (r.mx_next or 0) then
						if os.clock() - RXB.t0 > 0.003 then
							r.mx_next = t + 0.02
						else
							r.mx_next = t + 1 / (el.rs_mx_hz:get() or 10)
							local ok, npk = pcall(matrix_pick, enemy, r, offset, mx_nh)
							r.mx_pick = ok and npk or nil
						end
					end
					local pk = r.mx_pick
					if pk and pk.off == offset and pk.nh == mx_nh then
						mx_list = MX_LIST[pk.part]
						local mdmin = el.rs_mx_mindmg:get() or 70
						local md
						if pk.wall then
							md = clamp(floor(pk.dmg) - 1, 1, 100)
						elseif pk.fin then
							md = 1
						else
							md = clamp(min(mdmin, floor(pk.dmg)), 1, 100)
						end
						pset(cv, enemy, "Override min damage", md)
						r.mx_md = true
					end
				end
			else
				pset(cv, enemy, "Force body yaw", false)
				pset(cv, enemy, "Override yaw offset", 0)
				r.applied = 0
			end
			r.takeover = take
			do
				local want_p0 = el.rs_fp:get() and el.rs_fp0:get() and use_lua and not blocked and r.fake_pitch == true
				if want_p0 then
					if not PITCH0[slot] then
						PITCH0[slot] = enemy
						safe(rage.override_player_pitch, enemy, 0)
					end
				elseif PITCH0[slot] then
					PITCH0[slot] = nil
					safe(rage.reset_player_pitch, enemy)
				end
			end
			if mx_list then
				apply_hitboxes(enemy, g, mx_list)
				r.mx_on = true
			else
				if r.mx_on then
					r.mx_on = false
					if r.mx_md then
						r.mx_md = nil
						safe(plist.set, enemy, "Override min damage", nil)
						cv["Override min damage"] = nil
					end
					apply_hitboxes(enemy, g, hb)
				elseif guard or ad_on or afd_on then
					apply_hitboxes(enemy, g, hb)
				end
			end
			if wh_block then
				pset(cv, enemy, "Whitelist", blocked)
			end
			pset(cv, enemy, "Override prefer body aim", baim and "Force" or "-")
			pset(cv, enemy, "Override safe point", safe_pt)
		end
	end
end
if hist_dirty and (t - hist_last_save) > 30 then hist_save() end
end
local STAT = { shots = 0, hits = 0, heads = 0, t_shots = 0, t_hits = 0, e_shots = 0, e_hits = 0, reclass = 0, miss = {} }
local function stat_print()
local function pc(a, b) return b > 0 and a / b * 100 or 0 end
safe(client.log, string.format("[HVH Stats] shots=%d hit=%.1f%% head=%.1f%% | Lua takeover: %d shots %.1f%% | engine: %d shots %.1f%%",
	STAT.shots, pc(STAT.hits, STAT.shots), pc(STAT.heads, STAT.shots),
	STAT.t_shots, pc(STAT.t_hits, STAT.t_shots), STAT.e_shots, pc(STAT.e_hits, STAT.e_shots)))
local parts = {}
for k, v in pairs(STAT.miss) do parts[#parts + 1] = k .. "=" .. v end
table.sort(parts)
safe(client.log, "[HVH Stats] misses: " .. (#parts > 0 and table.concat(parts, " ") or "none") .. " | spread counted as angle miss: " .. STAT.reclass)
end
rs_sec:new_button("Print Stats", stat_print)
rs_sec:new_button("Reset Stats", function()
STAT.shots, STAT.hits, STAT.heads, STAT.t_shots, STAT.t_hits, STAT.e_shots, STAT.e_hits, STAT.reclass = 0, 0, 0, 0, 0, 0, 0, 0
STAT.miss = {}
safe(client.log, "[HVH Stats] reset")
end)
client.set_event_callback("aim_fire", function(a)
local e = norm_shot(a)
local slot = to_slot(e.target)
STAT.shots = STAT.shots + 1
do
	local r0 = slot and R.state[slot]
	if r0 and r0.takeover == true then STAT.t_shots = STAT.t_shots + 1 else STAT.e_shots = STAT.e_shots + 1 end
end
if slot then
	local r = R.state[slot]
	if r and e.id then
		R.shots[e.id] = {
			slot = slot,
			offset = r.applied or 0,
			est = r.active,
			took = r.takeover == true,
			ctx = r.ctx,
			also = r.active_also,
			sens = rx_snap(r.sens),
			tf = now(),
			o = r.buf[#r.buf] and r.buf[#r.buf].o or nil,
			hc = e.hc,
			still = (safe(entity.get_player_speed, entity.get_local_player()) or 99) < 5,
			nospread = (safe(weapon.get_spread) or 1) <= 0.0001 and (safe(weapon.get_inaccuracy) or 1) <= 0.0001,
		}
		if type(e.id) == "number" then R.shots[e.id - 64] = nil end
	end
end
if not dt_active() then
	safe(aa.unchoke)
end
end)
client.set_event_callback("aim_hit", function(a)
local e = norm_shot(a)
local slot = to_slot(e.target)
G.hits = G.hits + 1
local info = e.id and R.shots[e.id]
if e.id then R.shots[e.id] = nil end
STAT.hits = STAT.hits + 1
if e.hitbox == "head" then STAT.heads = STAT.heads + 1 end
if info and info.took then STAT.t_hits = STAT.t_hits + 1 else STAT.e_hits = STAT.e_hits + 1 end
local r = (info and info.slot and R.state[info.slot]) or (slot and R.state[slot])
if r then
	if info and info.took and info.est and r.cands[info.est] then
		local c = r.cands[info.est]
		c.score = math.min(12, c.score + 3)
		c.last = now()
		c.hits = (c.hits or 0) + 1
		c.bad_until = 0
		c.streak = 0
		if info.also then
			for i = 1, #info.also do
				local nm = info.also[i]
				if nm ~= info.est then
					local ac = cand(r, nm)
					ac.score = math.min(12, ac.score + 1.5)
					ac.last = now()
					ac.hits = (ac.hits or 0) + 1
				end
			end
		end
		local anti = ({ lby = "feet", feet = "lby" })[info.est]
		if anti and r.cands[anti] then
			r.cands[anti].score = math.max(-4, r.cands[anti].score - 2)
		end
		r.best_name = info.est
		r.frozen = info.offset
		r.last_hit = now()
		r.ring_phase = 1
		if c.score >= el.rs_conf:get() and r.orng ~= nil and r.orng < 30 and not (r.side and r.side.mode == "phase") then
			r.locked = info.offset
			r.locked_until = now() + 2.5
			r.locked_ctx = info.ctx
		end
	end
	if info and info.took and info.est then
		hist_add(entity.get_player(info.slot), info.est, info.offset)
	end
	if info and info.took and type(info.offset) == "number" then
		local cx = info.ctx or r.ctx or "stand"
		local prev = r.ctx_hit[cx]
		local n = 1
		if prev and math.abs(prev.off - info.offset) <= 4 then n = (prev.n or 1) + 1 end
		r.ctx_hit[cx] = { off = info.offset, n = n, t = now(), fails = 0 }
		local cc = cand(r, "ctx")
		cc.score = math.max(cc.score, math.min(6, n * 1.5))
		off_clear(r, info.offset)
	end
	if info and info.took then guard_call(rx_learn, r, info, true) end
	r.wd_fail = 0
	r.misses = 0
end
if slot and G.state[slot] then G.state[slot].occl = 0 end
end)
client.set_event_callback("aim_miss", function(a, b)
local e = norm_shot(a, b)
local slot = to_slot(e.target)
G.misses = G.misses + 1
if e.reason == "occlusion" and slot and G.state[slot] then
	G.state[slot].occl = G.state[slot].occl + 1
end
local info = e.id and R.shots[e.id]
if e.id then R.shots[e.id] = nil end
local why = e.reason
do
	local rk = tostring(e.reason or "resolver")
	STAT.miss[rk] = (STAT.miss[rk] or 0) + 1
	-- zero inaccuracy / nothing to spread / standing still at ~full hitchance: spread cannot be the cause, the angle was
	if why == "spread" and info and info.took then
		if (type(e.inacc) == "number" and e.inacc < 0.001) or info.nospread or (info.still and (info.hc or 0) >= 95) then
			why = "resolver"
			STAT.reclass = STAT.reclass + 1
		end
	end
end
if why and why ~= "resolver" then return end
if not (info and info.took) then return end
local r = info.slot and R.state[info.slot]
if not r then return end
local tm = now()
if info.est and r.cands[info.est] then
	local c = r.cands[info.est]
	c.streak = (c.streak or 0) + 1
	if info.est ~= "side" then c.score = math.max(-6, c.score - (1 + math.min(2, c.streak - 1) * 0.5)) end
	c.last = now()
	c.misses = (c.misses or 0) + 1
	if c.misses >= 2 and (info.est == "brute" or info.est == "jitP" or info.est == "jitN") then
		c.bad_until = now() + 0.45
		c.misses = 0
	end
	if r.best_name == info.est then r.best_name = nil end
end
if info.also then
	for i = 1, #info.also do
		local nm = info.also[i]
		local ac = nm ~= info.est and r.cands[nm]
		if ac then
			ac.score = math.max(-6, ac.score - 0.5)
			ac.last = tm
		end
	end
end
if type(info.offset) == "number" then
	local dur = (r.kind == "jitter") and 1.5 or 3.5
	if r.last_hit and tm - r.last_hit < 3 then dur = 1.2 end
	bad_add(r, info.offset, tm, dur)
	local cx = info.ctx or r.ctx or "stand"
	local ch = r.ctx_hit[cx]
	if ch and math.abs(ch.off - info.offset) <= 4 then
		ch.fails = (ch.fails or 0) + 1
		if ch.fails >= 2 then r.ctx_hit[cx] = nil end
	end
end
if info.est ~= "side" then r.misses = r.misses + 1 end
guard_call(rx_learn, r, info, false)
r.wd_fail = (r.wd_fail or 0) + 1
if r.wd_fail >= 4 and el.rs_wdog:get() then wd_reset(r, tm, "4 misses") end
if info.est == "brute" then
	local j
	for k = 1, #R.ring do
		if R.ring[k] == info.offset then j = k break end
	end
	r.ring_phase = ((j or r.ring_phase or 1) % #R.ring) + 1
end
r.locked = nil
end)
client.set_event_callback("round_start", function()
R.state = {}
G.state = {}
G.blocked = 0
R.shots = {}
plist_reset_all()
end)
client.set_event_callback("round_end", function()
hist_save()
end)
client.set_event_callback("player_death", function(e)
if type(e) == "table" then
	local slot = to_slot(e.victim)
	if slot then
		R.state[slot] = nil
		G.state[slot] = nil
		PC[slot] = nil
	end
end
end)
on_tick(function()
	apply_aa()
	apply_resolver()
	ct_apply()
end)


client.set_event_callback("shutdown", function()
	safe(aa.reset)
	plist_reset_all()
	hist_save()
	safe(rage.set_resolver_enabled, true)
	ct_reset()
end)

apply_preset("Static")
safe(function() el.aa_side:set_visible(true) end)
