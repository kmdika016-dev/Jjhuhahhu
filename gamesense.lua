local mainTab = menu.new_tab("gamesense.lua", "rbxassetid://10734975692")
local header = mainTab:new_section("gamesense.lua", "Left")
local mainControls = mainTab:new_section("settings", "Left")
local extraControls = mainTab:new_section("more settings", "Right")
local pages = {"home", "resolver", "anti-aim", "movement", "visuals", "nade helper"}
local selection = header:new_combobox("selection", pages, "home")
local pageWidgets = {}
local activePage

local widgetVisibility = {}

local function syncWidgetRow(widget, visible)
    if type(widget) ~= "table" then return end
    pcall(function()
        local row = widget._elem and widget._elem.Row
        if row and row.Visible ~= visible then row.Visible = visible end
    end)
end

local function setWidgetVisible(widget, visible)
    if widgetVisibility[widget] ~= visible then
        local ok, result = pcall(function() return widget:set_visible(visible) end)
        if ok and result ~= false then widgetVisibility[widget] = visible end
    end
    syncWidgetRow(widget, visible)
end

local function refreshPages()
    local selected = selection:get()
    if not pageWidgets[selected] then selected = "Home" end
    if selected == activePage then return end

    local previous = activePage
    activePage = selected
    if previous then
        for _, widget in ipairs(pageWidgets[previous]) do setWidgetVisible(widget, false) end
        for _, widget in ipairs(pageWidgets[selected]) do setWidgetVisible(widget, true) end
    else
        for name, widgets in pairs(pageWidgets) do
            for _, widget in ipairs(widgets) do setWidgetVisible(widget, name == selected) end
        end
    end
end

local function page(name, section)
    local widgets = pageWidgets[name]
    if not widgets then
        widgets = {}
        pageWidgets[name] = widgets
    end
    return setmetatable({}, {
        __index = function(_, method)
            return function(_, ...)
                local widget = section[method](section, ...)
                if widget then widgets[#widgets + 1] = widget end
                return widget
            end
        end,
    })
end

local secConfig = page("home", mainControls)
local secRage = page("resolver", mainControls)
local secAA = page("anti-aim", mainControls)
local secAAExtra = page("anti-aim", extraControls)
local secMovement = page("movement", mainControls)
local secVis = page("visuals", mainControls)
local secCrosshair = page("visuals", extraControls)
local secHit = secCrosshair
local secNades = page("nade helper", mainControls)

local Workspace  = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local LocalPlayer = game:GetService("Players").LocalPlayer

local cleanup = {}
local function registerCleanup(cb) cleanup[#cleanup + 1] = cb end
client.set_event_callback("shutdown", function()
    for i = #cleanup, 1, -1 do
        local ok, err = pcall(cleanup[i])
        if not ok then warn("gamesense cleanup: " .. tostring(err)) end
    end
end)

local eventHandlers = {}
local function registerFeatureEvent(name, callback)
    if not eventHandlers[name] then
        eventHandlers[name] = {}
        client.set_event_callback(name, function(...)
            for _, handler in ipairs(eventHandlers[name]) do
                local ok, err = pcall(handler, ...)
                if not ok then warn("gamesense " .. name .. ": " .. tostring(err)) end
            end
        end)
    end
    table.insert(eventHandlers[name], callback)
end

local function loadFeature(name, init)
    local ok, err = pcall(init)
    if not ok then warn("gamesense " .. name .. ": " .. tostring(err)) end
end

local cfg = {}
local function reg(key, handle) cfg[key] = handle; return handle end

local hudGui, hudLabels = nil, {}
local fontBox = reg("ui_font", secVis:new_textbox("Indicator font (Silkscreen asset)", "rbxassetid://... or rbxasset://fonts/families/...json", ""))

local function applyFont(label)
    local id = tostring(fontBox:get() or "")
    local done = false
    if id ~= "" then
        done = pcall(function() label.FontFace = Font.new(id) end)
    end
    if not done then
        done = pcall(function() label.FontFace = Font.fromEnum(Enum.Font.Arcade) end)
    end
    if not done then pcall(function() label.Font = Enum.Font.Arcade end) end
end

local function newLabel(size, rich)
    if not hudGui then
        hudGui = Instance.new("ScreenGui")
        hudGui.Name = "gamesenseHudMain"
        hudGui.DisplayOrder = 170
        hudGui.IgnoreGuiInset = true
        hudGui.ResetOnSpawn = false
        hudGui.Parent = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 3)
    end
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.BorderSizePixel = 0
    l.Size = UDim2.fromOffset(420, size + 4)
    l.TextSize = size
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.TextYAlignment = Enum.TextYAlignment.Top
    l.TextStrokeColor3 = Color3.new(0, 0, 0)
    l.TextStrokeTransparency = 0.35
    l.RichText = rich == true
    l.Text = ""
    l.Visible = false
    l.Active = false
    applyFont(l)
    l.Parent = hudGui
    hudLabels[#hudLabels + 1] = l
    return l
end

fontBox:set_callback(function()
    for _, l in ipairs(hudLabels) do applyFont(l) end
end)
registerCleanup(function()
    if hudGui then hudGui:Destroy(); hudGui = nil end
    hudLabels = {}
end)

local function number(v) return type(v) == "number" and v == v and math.abs(v) < math.huge end
local function angle(v) return (v + 180) % 360 - 180 end

local function makeVec2(x, y)
    if type(vector) == "function" then return vector(x, y) end
    return Vector2.new(x, y)
end

local function getScreenSize()
    if render and type(render.screen_size) == "function" then
        local ok, w, h = pcall(render.screen_size)
        if ok and number(w) and number(h) and w > 0 and h > 0 then return w, h end
    end
    local cam = Workspace.CurrentCamera
    if cam then return cam.ViewportSize.X, cam.ViewportSize.Y end
    return 1920, 1080
end

local function localAlive()
    local lp = entity.get_local_player()
    return lp and entity.is_alive(lp), lp
end

local extrapolation = reg("pred_enabled", secMovement:new_toggle("Extrapolation", true))
local maxLead = reg("pred_max_ms", secMovement:new_slider("Max extrapolation", 40, 400, 280, 0, "ms"))
local function futureShift(player)
    if not extrapolation:get() or not movement or type(movement.predict_position) ~= "function" then return end
    local base = entity.get_player_position(player)
    if not base then return end
    local latency = client.latency()
    local cap = math.max(1, math.floor(maxLead:get() * 0.064))
    local ticks = math.clamp(1 + math.floor((number(latency) and latency or 0) * 64 + 0.5), 1, cap)
    local future = movement.predict_position(player, ticks)
    if typeof(future) == "Vector3" then return future - base end
end

loadFeature("Movement Suite", function()
    local autoStop = reg("goon_auto_stop", secMovement:new_toggle("Quick stop (counter-strafe)", true))
    local edgeJump = reg("goon_edge_jump", secMovement:new_toggle("Edge jump assist", false))
    local strafeBoost = reg("goon_strafe_assist", secMovement:new_toggle("Air strafe velocity guard", true))
    local stopThresh = reg("goon_stop_speed", secMovement:new_slider("Stop threshold", 1, 15, 2, 0, " st/s"))

    local wasGrounded = true
    local conn = RunService.Heartbeat:Connect(function()
        local alive, lp = localAlive()
        if not alive then return end
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if not hum or not root then return end

        local grounded = hum.FloorMaterial ~= Enum.Material.Air
        local vel = root.AssemblyLinearVelocity
        local horiz = Vector3.new(vel.X, 0, vel.Z)

        if autoStop:get() and grounded and horiz.Magnitude > stopThresh:get() then
            local moveDir = hum.MoveDirection
            if moveDir.Magnitude < 0.05 then
                root.AssemblyLinearVelocity = Vector3.new(vel.X * 0.58, vel.Y, vel.Z * 0.58)
            end
        end

        if edgeJump:get() and wasGrounded and not grounded and vel.Y > 0 then
            root.AssemblyLinearVelocity = Vector3.new(vel.X * 1.06, vel.Y, vel.Z * 1.06)
        end

        if strafeBoost:get() and not grounded and horiz.Magnitude > 2 then
            local maxSpd = 68
            if horiz.Magnitude > maxSpd then
                local clamped = horiz.Unit * maxSpd
                root.AssemblyLinearVelocity = Vector3.new(clamped.X, vel.Y, clamped.Z)
            end
        end

        wasGrounded = grounded
    end)
    registerCleanup(function() conn:Disconnect() end)
end)

loadFeature("Resolver", function()
    local enabled = reg("resolver_enabled", secRage:new_toggle("Unified HvH", true))
    local fast = reg("resolver_fast", secRage:new_toggle("Fast resolving", true))
    local guard = reg("resolver_spread_guard", secRage:new_toggle("Reject stale shot data", true))
    local safe = reg("unified_low_conf_safe", secRage:new_toggle("Unified: safe point at low confidence", true))
    local bodyBelow = reg("unified_body_below", secRage:new_slider("Unified: body aim below HP (0 = off)", 0, 100, 79, 0, " hp"))
    local brute = reg("resolver_brute", secRage:new_toggle("Brute-force on misses", true))
    local bodyAfter = reg("resolver_body_after", secRage:new_slider("Body after head misses", 1, 8, 2, 0, ""))
    local adaptivePitch = reg("goon_adaptive_pitch", secRage:new_toggle("Adaptive pitch correction", true))
    local lethalBody = reg("goon_lethal_body", secRage:new_toggle("Force body on lethal HP", true))

    local YAW, PITCH = "Override yaw offset", "Force pitch value"
    local BODY, SAFE = "Override prefer body aim", "Override safe point"
    local TICK, LIMIT = 1 / 64, 84
    local states, pending, log = {}, {}, {}
    local stats, serial, nativeBackup
    local betweenRounds = false
    local nextUpdate, nextScan, aimSlot, localModel, lastError = 0, 0
    local function clearStats()
        stats = {shots = 0, hits = 0, heads = 0, done = 0, verified = 0, mismatch = 0,
            unknown = 0, skipped = 0, reasons = {}, byMode = {}, updates = 0, elapsed = 0}
        serial, pending, log = 0, {}, {}
    end
    clearStats()

    local function get(fn, ...)
        if type(fn) ~= "function" then return nil end
        local ok, value = pcall(fn, ...)
        if ok then return value end
        return nil
    end

    local function slotOf(target)
        if target == nil then return nil end
        local id = number(target) and target or get(entity.get_player_slot or entity.get_slot, target)
        if number(id) and id >= 0 and id <= 255 then return id end
    end

    local function syncNative(active)
        if not rage or type(rage.set_resolver_mode) ~= "function" then return end
        local mode = get(rage.get_resolver_mode)
        if active and not nativeBackup and type(mode) == "string" and mode ~= "Adaptive" then
            local ok, result = pcall(rage.set_resolver_mode, "Adaptive")
            if ok and result ~= false then nativeBackup = mode end
        elseif not active and nativeBackup then
            if mode == "Adaptive" then pcall(rage.set_resolver_mode, nativeBackup) end
            nativeBackup = nil
        end
    end

    local function read(s, key)
        return pcall(plist.get, s.slot, key)
    end

    local function write(s, key, value)
        local ok, result = pcall(plist.set, s.slot, key, value)
        return ok and result ~= false
    end

    local function release(s, key)
        local w = s.writes[key]
        if not w then return end
        local ok, current = read(s, key)
        if not ok then return end
        if current ~= w.value then
            s.blocked[key] = true
        elseif not write(s, key, w.original) then
            return
        end
        s.writes[key] = nil
    end

    local function releaseAll(s)
        release(s, YAW)
        release(s, PITCH)
        release(s, SAFE)
        release(s, BODY)
        s.decision = nil
    end

    local function setOwned(s, key, value)
        if value == nil then release(s, key); return false end
        if s.blocked[key] then return false end
        local ok, current = read(s, key)
        if not ok then return false end
        local w = s.writes[key]
        if w then
            if w.value ~= current then
                s.writes[key], s.blocked[key] = nil, true
                return false
            end
            if current == value then return true end
        elseif current ~= nil and not ((key == SAFE or key == BODY) and current == "-") then
            return false
        end
        if not write(s, key, value) then return false end
        if not w then w = {original = current}; s.writes[key] = w end
        w.value = value
        return true
    end

    local function occupied(s, key)
        local ok, v = read(s, key)
        return not ok or (v ~= nil and v ~= false and v ~= "-" and v ~= "Off")
    end

    local function manualYaw(s)
        if s.blocked[YAW] or occupied(s, "Force body yaw") or occupied(s, "Override resolver")
            or occupied(s, "Override yaw") then return true end
        local ok, current = read(s, YAW)
        if not ok then return true end
        local own = s.writes[YAW]
        if own then return current ~= own.value end
        return current ~= nil
    end

    local function forget(slot)
        local s = states[slot]
        if not s then return end
        releaseAll(s)
        states[slot] = nil
        for id, shot in pairs(pending) do
            if shot.slot == slot then pending[id] = nil end
        end
    end

    local function reset()
        for _, s in pairs(states) do releaseAll(s) end
        states, pending, aimSlot, nextScan, nextUpdate = {}, {}, nil, 0, 0
    end

    local function stance(a)
        if a.is_in_air or a.on_ground == false or a.state == "Jumping" or a.state == "InAir" then return "air" end
        if a.is_crouching or a.is_ducking or a.state == "Duck" or a.state == "Crouching" then return "duck" end
        if a.is_moving or (a.speed or a.feet_speed_forwards_or_sideways or 0) > 1.2 then return "move" end
        return "stand"
    end

    local function sample(s)
        local a = get(entity.get_anim_state, s.slot) or get(entity.get_info, s.player)
        if type(a) ~= "table" then return end
        local yaw = a.eye_angles_y or a.yaw
        if not number(yaw) then return end
        local twist = a.twist
        if not number(twist) then twist = get(entity.get_player_twist_deg, s.slot) end
        if not number(twist) then
            local feet = a.goal_feet_yaw or a.lby
            if number(feet) then twist = angle(yaw - feet) end
        end
        if not number(twist) or math.abs(twist) > 90 then return end
        return angle(yaw), twist, a.eye_angles_x or a.pitch, stance(a)
    end

    local function observe(s, yaw, twist, pitch, context, now)
        local m = s.motion
        if not m or context ~= m.context or now - m.time > 0.25 then
            m = {context = context, time = now, bands = {}, switches = {}, steady = 0, spin = 0,
                pitchCount = 0, flickEnd = 0, pitchEnd = 0}
            s.motion = m
        end
        local dt = now - m.time
        local turn = m.yaw and angle(yaw - m.yaw) or 0
        local sign = twist >= 7 and 1 or (twist <= -7 and -1 or 0)
        if m.twist and math.abs(twist - m.twist) < 6 then
            m.steady = math.min(8, m.steady + 1)
        else
            m.steady = 1
        end
        if sign ~= 0 then
            if m.lastSide and sign ~= m.lastSide then
                local flips = m.switches
                flips[#flips + 1] = now
                if #flips > 4 then table.remove(flips, 1) end
            end
            local band = m.bands[sign]
            if not band or now - band.time > 1.2 or math.abs(band.value - twist) > 10 then
                band = {value = twist}
                m.bands[sign] = band
            end
            band.value, band.time = band.value + (twist - band.value) * 0.40, now
            m.lastSide = sign
        end
        local n = #m.switches
        m.jitter = n >= 2 and now - m.switches[n - 1] <= 0.55 and now - m.switches[n] < 0.25
        if dt > 0 and math.abs(turn) > dt * 300 and turn * (m.turn or 0) > 0 then
            m.spin = math.min(6, m.spin + 1)
        else
            m.spin = 0
        end
        if math.abs(turn) > 100 and not m.jitter and m.spin < 2 then m.flickEnd = now + 5 * TICK end
        if number(pitch) and number(m.pitch) then
            local jump = math.abs(pitch - m.pitch)
            if jump >= 55 and m.pitchCount >= 3 then
                m.heldPitch, m.pitchEnd = m.pitch, now + 5 * TICK
            end
            m.pitchCount = jump < 12 and math.min(8, m.pitchCount + 1) or 0
        else
            m.pitchCount, m.pitchEnd = 0, 0
        end
        m.yaw, m.twist, m.pitch, m.time, m.turn, m.sign = yaw, twist, pitch, now, turn, sign
        m.defensive = now < m.flickEnd and not m.jitter and m.spin < 2
        local bandKey = sign == 0 and 0 or sign * (math.abs(twist) >= 72 and 3 or (math.abs(twist) >= 42 and 2 or 1))
        local key = context .. "/" .. tostring(bandKey)
        local p = s.history[key]
        if not p then p = {bans = {}, misses = 0, lastSerial = 0}; s.history[key] = p end
        if p.misses > 0 and now - p.lastMiss > 6 then p.misses, p.bans = 0, {} end
        if p.goodAt and (now - p.goodAt > 5 or math.abs(twist - p.goodTwist) > 12) then
            p.good, p.goodAt = nil, nil
        end
        if s.lastHeadMiss and now - s.lastHeadMiss > 6 then s.headMisses = 0 end
        return m, p
    end

    local function visible(eye, pos, params)
        if not pos then return false end
        local diff = pos - eye
        if diff.Magnitude < 0.01 then return false end
        local ok, hit = pcall(function() return Workspace:Raycast(eye, diff, params) end)
        return ok and not hit
    end

    local function checkSight(s, eye, now)
        if now < s.checkAt then return end
        s.checkAt = now + (fast:get() and 2 or 3) * TICK
        local head = entity.get_player_hitbox_position(s.player, "head")
        local body = entity.get_player_hitbox_position(s.player, "chest")
        s.head, s.body = visible(eye, head, s.params), visible(eye, body, s.params)
        if s.head or s.body then
            s.sighted = now
        elseif extrapolation:get() and (head or body) then
            local shift = get(futureShift, s.player)
            if shift and shift.Magnitude > 0.15 and
                ((head and visible(eye, head + shift, s.params)) or (body and visible(eye, body + shift, s.params))) then
                s.sighted = now
            end
        end
    end

    local function nativeSide(slot)
        local info = rage and get(rage.get_resolver_info, slot)
        if type(info) ~= "table" then return 0 end
        local side = info.side_number or info.side
        if side == "left" or side == -1 then return -1 end
        if side == "right" or side == 1 then return 1 end
        return 0
    end

    local function bucket(offset)
        return math.round(offset / 6)
    end

    local function choose(s, m, p, now)
        if m.defensive then return nil, "flick", false end
        local cycling = brute:get() and p.misses > 0
        if not cycling and m.sign == 0 then return nil, "native", true end
        if not fast:get() and m.steady < 2 and not m.jitter and not cycling then
            return nil, "settling", false
        end
        local function available(value)
            return not cycling or (p.bans[bucket(value)] or 0) <= now
        end
        if p.good ~= nil and available(p.good) then return p.good, "confirmed", true end
        local side = -m.sign
        if side == 0 then
            side = nativeSide(s.slot)
            if side == 0 then side = 1 end
        end
        local base = math.clamp(math.round(-m.twist), -LIMIT, LIMIT)
        if m.sign ~= 0 then
            local other = m.bands[side]
            if m.jitter and other and now - other.time < 0.35 then
                local opposite = math.clamp(math.round(other.value), -LIMIT, LIMIT)
                if available(opposite) then return opposite, "jitter", false end
            end
            if available(base) then
                local mode = m.jitter and "jitter" or (m.spin >= 2 and "spin" or "twist")
                return base, mode, m.steady >= 2 and m.spin < 2 and not m.jitter
            end
        end
        if cycling then
            local values = { -base, side * LIMIT, -side * LIMIT, side * 58, -side * 58, 0, side * 29, -side * 29, side * 74, -side * 74 }
            for _, value in ipairs(values) do
                if available(value) then return value, "retry", false end
            end
        end
        return nil, "native", false
    end

    local function evaluate(s, eye, now)
        s.decision = nil
        local yaw, twist, pitch, context = sample(s)
        if not yaw or manualYaw(s) or occupied(s, "Whitelist") then
            releaseAll(s)
            return
        end
        local m, profile = observe(s, yaw, twist, pitch, context, now)
        checkSight(s, eye, now)
        if now - s.sighted > 0.15 and s.slot ~= aimSlot then
            releaseAll(s)
            return
        end
        local offset, mode, confident = choose(s, m, profile, now)
        if offset ~= nil then
            if not setOwned(s, YAW, offset) then releaseAll(s); return end
        else
            release(s, YAW)
            if s.writes[YAW] then releaseAll(s); return end
        end
        s.decision = {mode = mode, offset = offset, at = now, yaw = yaw, twist = twist,
            context = context, profile = profile, motion = m, learn = not m.defensive and mode ~= "settling"}

        local held
        if adaptivePitch:get() and now < m.pitchEnd and number(m.heldPitch) and math.abs(m.heldPitch) > 3.2 then
            if s.writes[PITCH] or (not occupied(s, "Force pitch") and not occupied(s, "Override pitch")) then
                held = m.heldPitch
            end
        end
        setOwned(s, PITCH, held)
        local needs = m.sign ~= 0 or m.defensive or held ~= nil or profile.misses > 0 or s.headMisses > 0
        local needSafe = needs and safe:get() and not confident
        if needSafe and (occupied(s, "Force safe point") or occupied(s, "Prefer safe point")) then needSafe = false end
        setOwned(s, SAFE, needSafe and "Force" or nil)
        local wantBody = false
        if needs and s.body and not occupied(s, "Force body aim") then
            local threshold = bodyBelow:get()
            local hp = get(entity.get_player_health, s.player)
            local lowHp = threshold > 0 and number(hp) and hp > 0 and hp < threshold
            local lethal = lethalBody:get() and number(hp) and hp > 0 and hp <= 34
            wantBody = lowHp or lethal or s.headMisses >= bodyAfter:get() or (not confident and not s.head)
        end
        setOwned(s, BODY, wantBody and "Force" or nil)
    end

    local function addState(slot, player, model)
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        local ignore = {}
        if localModel then ignore[#ignore + 1] = localModel end
        if model then ignore[#ignore + 1] = model end
        params.FilterDescendantsInstances = ignore
        params.RespectCanCollide = true
        local s = {slot = slot, player = player, model = model, params = params,
            writes = {}, blocked = {}, history = {}, headMisses = 0, lastHeadSerial = 0,
            checkAt = 0, sighted = -10}
        states[slot] = s
        return s
    end

    local function update(now)
        local alive, me = localAlive()
        local cam = Workspace.CurrentCamera
        if not alive or not cam then
            if next(states) or next(pending) then reset() end
            return
        end
        if localModel ~= LocalPlayer.Character then reset(); localModel = LocalPlayer.Character end
        local eye = entity.get_player_hitbox_position(me, "head") or cam.CFrame.Position
        if now >= nextScan then
            nextScan = now + 3 * TICK
            local aim = rage and get(rage.get_target)
            aimSlot = type(aim) == "table" and (slotOf(aim.slot) or slotOf(aim.player)) or nil
        end
        local ranked, live = {}, {}
        for _, player in ipairs(entity.get_enemies()) do
            if entity.is_alive(player) then
                local slot = slotOf(player)
                local pos = entity.get_player_position(player)
                if slot and pos and not live[slot] then
                    live[slot] = player
                    local delta = pos - eye
                    local priority = slot == aimSlot and 2 or (delta.Magnitude > 0.01 and cam.CFrame.LookVector:Dot(delta.Unit) or -1)
                    if priority > 0.4 then
                        ranked[#ranked + 1] = {slot = slot, player = player, priority = priority}
                    end
                end
            end
        end
        table.sort(ranked, function(a, b)
            if a.priority == b.priority then return a.slot < b.slot end
            return a.priority > b.priority
        end)
        for slot, s in pairs(states) do
            if live[slot] ~= s.player or s.model ~= s.player.Character or now - s.seen > 12 then forget(slot) end
        end
        for i = 1, math.min(3, #ranked) do
            local c = ranked[i]
            local s = states[c.slot] or addState(c.slot, c.player, c.player.Character)
            s.seen = now
            evaluate(s, eye, now)
        end
        for _, s in pairs(states) do
            if s.seen ~= now then
                releaseAll(s)
                s.motion, s.sighted, s.checkAt = nil, -10, 0
            end
        end
        for id, shot in pairs(pending) do
            if now - shot.time > 2 then
                shot.result = "timeout"
                pending[id] = nil
            end
        end
    end

    local function head(e)
        local name = tostring(e.hitbox or ""):lower()
        return e.hitbox_id == 1 or name == "head" or name == "headshot"
    end

    local function reasonCode(reason)
        local text = tostring(reason or ""):lower()
        return text:match("^%s*([%a_]+)") or "unknown"
    end

    local function samePlayer(s, e)
        if not e.player then return true end
        if number(e.player) then return e.player == s.slot end
        return e.player == s.player
    end

    local function onFire(e)
        if betweenRounds or not enabled:get() or type(e) ~= "table" or e.id == nil or pending[e.id] then return end
        local slot = slotOf(e.target) or slotOf(e.player)
        if not slot then return end
        local now, s = globals.realtime(), states[slot]
        local d = s and s.decision
        if d and (not samePlayer(s, e) or now - d.at > 0.15) then d = nil end
        serial = serial + 1
        stats.shots = stats.shots + 1
        local shot = {id = e.id, tick = e.tick, serial = serial, slot = slot, time = now, state = s,
            decision = d, head = head(e), mode = d and d.mode or "untracked", result = "pending"}
        if d then
            local ok, _, current = pcall(entity.get_player_angles_deg, slot)
            local yaw = ok and number(current) and angle(current) or d.yaw
            local actual = number(e.resolved_yaw) and angle(e.resolved_yaw) or nil
            local expected = d.offset ~= nil and angle(yaw - d.offset) or nil
            shot.expected, shot.actual, shot.age = expected, actual, now - d.at
            shot.drift = math.abs(angle(yaw - d.yaw))
            shot.offset = d.offset
            if actual and expected then
                shot.verified = math.abs(angle(actual - expected)) <= 4
                if shot.verified then stats.verified = stats.verified + 1
                else stats.mismatch = stats.mismatch + 1 end
            elseif expected then
                stats.unknown = stats.unknown + 1
            elseif actual then
                shot.offset = math.round(angle(yaw - actual))
                shot.verified = math.abs(shot.offset) <= LIMIT + 2
            end
            shot.learn = d.learn and shot.verified == true and not manualYaw(s)
            if shot.learn and guard:get() then
                local twist = get(entity.get_player_twist_deg, slot)
                if shot.drift > 20 or shot.age > 0.08 or (number(twist) and math.abs(twist - d.twist) > 12) then
                    shot.learn = false
                end
            end
        end
        for _, other in pairs(pending) do
            if other.slot == slot and now - other.time < 0.4 then
                if not d or not other.decision or other.decision.profile ~= d.profile
                    or other.offset ~= shot.offset or other.head ~= shot.head or not (other.learn and shot.learn) then
                    shot.ambiguous, other.ambiguous = true, true
                end
            end
        end
        pending[e.id] = shot
        log[#log + 1] = shot
        if #log > 10 then table.remove(log, 1) end
    end

    local function finish(e, hit)
        if type(e) ~= "table" or e.id == nil then return end
        local shot = pending[e.id]
        local slot = slotOf(e.target) or slotOf(e.player)
        if shot and slot and shot.slot ~= slot then return end
        if not hit and slot and number(e.tick) and e.tick > 0
            and (not shot or (number(shot.tick) and shot.tick ~= e.tick)) then
            local match
            for _, item in pairs(pending) do
                if item.slot == slot and item.tick == e.tick then
                    if match then return end
                    match = item
                end
            end
            shot = match
        end
        if not shot or (shot.state and not samePlayer(shot.state, e)) then return end
        pending[shot.id] = nil
        local reason = hit and "hit" or reasonCode(e.reason)
        local headHit = hit and head(e)
        shot.result = headHit and "head" or reason
        stats.done = stats.done + 1
        local row = stats.byMode[shot.mode] or {done = 0, hits = 0}
        stats.byMode[shot.mode] = row
        row.done = row.done + 1
        if hit then
            row.hits = row.hits + 1
            stats.hits = stats.hits + 1
            if headHit then stats.heads = stats.heads + 1 end
        else
            stats.reasons[reason] = (stats.reasons[reason] or 0) + 1
        end
        if not hit and reason ~= "resolver" then return end
        local now, s, d = globals.realtime(), shot.state, shot.decision
        if not shot.learn or shot.ambiguous or not s or states[shot.slot] ~= s or not d
            or d.motion ~= s.motion or now - shot.time > 2 then
            stats.skipped = stats.skipped + 1
            return
        end
        local p = d.profile
        if shot.serial <= p.lastSerial then return end
        p.lastSerial = shot.serial
        if shot.serial > s.lastHeadSerial and (headHit or (not hit and shot.head)) then
            s.lastHeadSerial = shot.serial
            if headHit then s.headMisses = 0
            else
                s.headMisses = s.headMisses + 1
                s.lastHeadMiss = now
            end
        end
        local value = math.clamp(shot.offset, -LIMIT, LIMIT)
        if headHit then
            p.misses, p.bans = 0, {}
            if d.offset ~= nil then p.good, p.goodAt, p.goodTwist = value, now, d.twist end
        elseif not hit then
            p.misses, p.lastMiss = p.misses + 1, now
            p.bans[bucket(value)] = now + 4
            if p.good and bucket(value) == bucket(p.good) then p.good, p.goodAt = nil, nil end
        end
        nextUpdate = 0
    end

    local function fmt(v)
        if number(v) then return string.format("%.1f", v) end
        return "-"
    end

    secRage:new_button("Reset resolver stats", function() reset(); clearStats() end)
    secRage:new_button("Print all resolver stats", function()
        local pct = stats.done > 0 and fmt(100 * stats.hits / stats.done) .. "%" or "n/a"
        print(string.format("gamesense v3 | shots %d | completed %d | hits %d | head %d | accuracy %s | avg update %.3f ms",
            stats.shots, stats.done, stats.hits, stats.heads, pct, 1000 * stats.elapsed / math.max(1, stats.updates)))
        print(string.format("yaw ok %d | mismatch %d | unknown %d | skipped feedback %d",
            stats.verified, stats.mismatch, stats.unknown, stats.skipped))
        for reason, count in pairs(stats.reasons) do print("miss " .. reason .. " = " .. count) end
        for mode, r in pairs(stats.byMode) do print(mode .. " | hits " .. r.hits .. "/" .. r.done) end
        for _, shot in ipairs(log) do
            local d = shot.decision
            print(string.format("id=%s slot=%d %s/%s twist=%s offset=%s expected=%s actual=%s age_ms=%s drift=%s %s%s",
                tostring(shot.id), shot.slot, d and d.context or "-", shot.mode, fmt(d and d.twist),
                fmt(shot.offset), fmt(shot.expected), fmt(shot.actual), fmt(shot.age and 1000 * shot.age),
                fmt(shot.drift), shot.result, shot.ambiguous and " (ambiguous)" or ""))
        end
    end)

    registerFeatureEvent("aim_fire", onFire)
    registerFeatureEvent("aim_hit", function(e) finish(e, true) end)
    registerFeatureEvent("aim_miss", function(e) finish(e, false) end)
    registerFeatureEvent("round_start", function() betweenRounds = false; reset() end)
    registerFeatureEvent("round_end", function() betweenRounds = true; reset() end)
    local function lifeChanged(player, slot)
        if player == LocalPlayer then reset(); return end
        local id = slotOf(slot) or slotOf(player)
        if id ~= nil then forget(id) end
    end
    registerFeatureEvent("player_spawn", function(e) if e then lifeChanged(e.player, e.slot) end end)
    registerFeatureEvent("player_death", function(e) if e then lifeChanged(e.victim) end end)
    local conn = RunService.Heartbeat:Connect(function()
        if betweenRounds or not enabled:get() then return end
        local now = globals.realtime()
        if now < nextUpdate then return end
        local period = (fast:get() and 1 or 2) * TICK
        nextUpdate = (math.floor(now / period) + 1) * period
        local started = os.clock()
        local ok, err = pcall(update, now)
        stats.updates = stats.updates + 1
        stats.elapsed = stats.elapsed + os.clock() - started
        if not ok then
            reset()
            if err ~= lastError then warn("gamesense resolver: " .. tostring(err)) end
            lastError = err
        else
            lastError = nil
        end
    end)
    syncNative(enabled:get())
    enabled:set_callback(function() reset(); syncNative(enabled:get()) end)
    registerCleanup(function() conn:Disconnect(); reset(); syncNative(false) end)
end)

loadFeature("AntiAim", function()
    local aaEnable = reg("ds4_aa_enable", secAA:new_toggle("Enable Custom AA", false))
    local aaPreset = reg("ds4_aa_preset", secAA:new_combobox("AA Preset", {
        "Anti-2Way (3-Way Safe)",
        "Asymmetric Desync",
        "Low Delta Peek",
        "Sway + LBY",
        "Pulse Micro-Jitter",
    }, "Anti-2Way (3-Way Safe)"))
    local pitchMode = reg("ds4_pitch", secAA:new_combobox("Pitch", {"Down", "Up", "Zero", "Disabled"}, "Down"))
    local fakePitch = reg("ds4_fake_pitch", secAA:new_slider("Fake Pitch Offset", -20, 20, 16, 0, "°"))
    local desyncLimit = reg("ds4_desync_limit", secAA:new_slider("Body Yaw Limit", 0, 86, 86, 0, "°"))
    local rollAngle = reg("ds4_roll", secAA:new_slider("Lean Roll", -15, 15, 12, 0, "°"))
    local extAngles = reg("ds4_ext_angles", secAA:new_slider("Extended Lean", -100, 100, 72, 0, "%"))
    local airBreaker = reg("goon_air_breaker", secAA:new_toggle("Air pitch/yaw breaker", true))

    local flEnable = reg("ds4_fl_enable", secAAExtra:new_toggle("DT-Aware FakeLag", true))
    local flLimit = reg("ds4_fl_limit", secAAExtra:new_slider("FakeLag Limit", 1, 14, 14, 0, ""))
    local flVar = reg("ds4_fl_var", secAAExtra:new_slider("FakeLag Variability", 0, 100, 25, 0, "%"))
    local antiBfFlip = reg("ds4_anti_bf", secAAExtra:new_toggle("Flip Desync Side when hit", true))

    local aaState = {
        tick = 0,
        side = 1,
        lastLbyTime = 0,
        wasMoving = false,
        overridden = false,
        lastHealth = nil,
    }

    local function normalizeDeg(a)
        return (a + 180) % 360 - 180
    end

    local function call(fn, ...)
        if type(fn) == "function" then return pcall(fn, ...) end
        return false
    end

    local function clearOverrides()
        if not aaState.overridden or not aa then return end
        aaState.overridden = false
        if type(aa.reset) == "function" then
            pcall(aa.reset)
        elseif type(aa.clear) == "function" then
            pcall(aa.clear)
        end
    end

    local function watchDamage(lp)
        local ok, hp = pcall(entity.get_player_health, lp)
        if not ok or not number(hp) then return end
        local last = aaState.lastHealth
        aaState.lastHealth = hp
        if last and hp < last and hp > 0 and antiBfFlip:get() then
            aaState.side = -aaState.side
            aaState.tick = aaState.tick + 3
        end
    end

    local conn = RunService.Heartbeat:Connect(function()
        if not aaEnable:get() then
            clearOverrides()
            aaState.lastHealth = nil
            return
        end
        if not aa then return end

        local alive, lp = localAlive()
        if not alive then
            aaState.lastHealth = nil
            return
        end
        watchDamage(lp)

        local now = globals.realtime()
        aaState.tick = aaState.tick + 1
        aaState.overridden = true

        local speed2d = 0
        local isAir = false
        if type(entity.get_player_velocity) == "function" then
            local okV, vel = pcall(entity.get_player_velocity, lp)
            if okV and typeof(vel) == "Vector3" then
                speed2d = math.sqrt(vel.X * vel.X + vel.Z * vel.Z)
                isAir = math.abs(vel.Y) > 2.5
            end
        end

        local isMoving = speed2d > 1.25
        if isMoving then
            aaState.wasMoving = true
            aaState.lastLbyTime = now + 0.22
        elseif aaState.wasMoving then
            aaState.wasMoving = false
            aaState.lastLbyTime = now + 0.22
        elseif now >= aaState.lastLbyTime then
            aaState.side = -aaState.side
            aaState.lastLbyTime = now + 1.1
        end

        local preset = aaPreset:get()
        local limit = math.clamp(desyncLimit:get(), 0, 86)
        local pMode = pitchMode:get()
        local fPitch = math.clamp(fakePitch:get(), -20, 20)
        local rDeg = math.clamp(rollAngle:get(), -15, 15)
        local extPct = math.clamp(extAngles:get(), -100, 100)
        local side = aaState.side

        local yawOffset = 180
        local realDelta = limit * side
        local fakeDelta = -limit * side

        if preset == "Anti-2Way (3-Way Safe)" then
            local phase = math.floor(aaState.tick / 3) % 3
            if phase == 0 then
                yawOffset = 180 + (18 * side)
                realDelta = limit * side
                fakeDelta = -limit * side
            elseif phase == 1 then
                yawOffset = 180
                realDelta = (limit * 0.72) * side
                fakeDelta = -(limit * 0.85) * side
            else
                yawOffset = 180 - (14 * side)
                realDelta = limit * side
                fakeDelta = -math.min(42, limit) * side
            end
        elseif preset == "Asymmetric Desync" then
            local step = math.floor(aaState.tick / 4) % 2
            if step == 0 then
                yawOffset = 172
                realDelta = limit
                fakeDelta = -math.floor(limit * 0.65)
            else
                yawOffset = -174
                realDelta = -math.floor(limit * 0.75)
                fakeDelta = limit
            end
        elseif preset == "Low Delta Peek" then
            local jitter = (math.floor(aaState.tick / 3) % 2 == 0) and 6 or -6
            yawOffset = 180 + jitter
            realDelta = math.min(29, limit) * side
            fakeDelta = -math.min(58, limit) * side
        elseif preset == "Sway + LBY" then
            local sway = math.sin(aaState.tick * 0.14) * 24
            yawOffset = 180 + sway
        elseif preset == "Pulse Micro-Jitter" then
            local seq = {28, -34, 14, -22, 41, -16}
            local j = seq[(aaState.tick % #seq) + 1]
            yawOffset = 180 + (j * side)
            realDelta = (aaState.tick % 2 == 0 and limit or limit * 0.55) * side
            fakeDelta = -realDelta
        end

        if airBreaker:get() and isAir then
            yawOffset = yawOffset + (aaState.tick % 2 == 0 and 38 or -38)
            fPitch = math.clamp(fPitch + 4, -20, 20)
        end

        local manualDir
        if type(aa.get_manual) == "function" then
            local okM, m = pcall(aa.get_manual)
            if okM and type(m) == "string" then manualDir = string.lower(m) end
        end
        if manualDir == "left" or manualDir == "right" then
            yawOffset = 0
        end

        realDelta = math.clamp(realDelta, -86, 86)
        fakeDelta = math.clamp(fakeDelta, -86, 86)

        if type(aa.override_pitch) == "function" then
            if pMode == "Disabled" then
                pcall(aa.override_pitch, nil)
            else
                pcall(aa.override_pitch, pMode)
            end
        end
        call(aa.override_fake_pitch_angle, fPitch)
        call(aa.override_yaw_offset, normalizeDeg(yawOffset), false)
        call(aa.override_body_yaw, true)
        if type(aa.override_desync) == "function" then
            pcall(aa.override_desync, realDelta, fakeDelta)
        elseif type(aa.override_desync_limits) == "function" then
            pcall(aa.override_desync_limits, math.abs(realDelta), math.abs(fakeDelta))
            call(aa.override_inverter, side < 0)
        end

        local activeRoll = (realDelta >= 0) and rDeg or -rDeg
        local finalExt = math.clamp(extPct + math.floor(activeRoll * 1.5), -100, 100)
        call(aa.override_extended_angles_enabled, finalExt ~= 0)
        call(aa.override_extended_angles, finalExt)

        if flEnable:get() then
            local dtBlocking = false
            if rage and type(rage.is_dt_active) == "function" and rage.is_dt_active() then
                local charging = type(rage.is_dt_charging) == "function" and rage.is_dt_charging()
                local charge = type(rage.get_dt_charge) == "function" and rage.get_dt_charge() or 0
                dtBlocking = charging == true or (number(charge) and charge >= 14)
            end
            if dtBlocking then
                call(aa.override_fake_lag, false)
            else
                call(aa.override_fake_lag, true)
                call(aa.override_fake_lag_limit, flLimit:get())
                call(aa.override_fake_lag_variability, flVar:get())
            end
        end
    end)

    aaEnable:set_callback(function()
        if not aaEnable:get() then clearOverrides() end
    end)
    flEnable:set_callback(function()
        if not flEnable:get() then clearOverrides() end
    end)
    registerCleanup(function()
        conn:Disconnect()
        clearOverrides()
    end)
end)

local function safeRef(flag)
    if ui and type(ui.reference) == "function" then
        local ok, r = pcall(ui.reference, flag)
        if ok then return r end
    end
end

local function isBindActive(keyRef, parentRef)
    if parentRef then
        local okP, pVal = pcall(function() return parentRef:get() end)
        if okP and pVal == false then return false end
    end
    if not keyRef then return false end
    local elem = keyRef._elem
    if elem then
        if type(elem.GetActive) == "function" then
            local okA, act = pcall(function() return elem:GetActive() end)
            if okA then return act == true end
        end
        if elem.IsHeldActive == true or elem.State == true then return true end
    end
    local okG, g = pcall(function() return keyRef:get() end)
    return okG and g == true
end

loadFeature("Visuals", function()
    local indEnable = {get = function() return true end}
    local indDmg = {get = function() return true end}
    local indDt = {get = function() return true end}
    local indBinds  = reg("ind_binds", secVis:new_toggle("FD / SP", true))
    local hotkeysEnabled = reg("hotkeys_panel", secVis:new_toggle("Active hotkeys panel", true))
    local watermarkOn = reg("goon_watermark", secVis:new_toggle("Status bar", true))
    local clipsVisEnabled = reg("clips_visualizer", secVis:new_toggle("Clips visualizer", false))
    local clipsMaxDist = reg("clips_max_distance", secVis:new_slider("Clips max distance", 15, 250, 80, 0, " st"))
    local droppedBombVisEnabled = reg("dropped_bomb_tracker", secVis:new_toggle("Dropped bomb tracker", true))

    local MapEnv = {}
    do
        local nextClipsUpdate, clipsBoxes = 0, {}
        local clipsFolder = Instance.new("Folder")
        clipsFolder.Name = "gamesenseClipsCache"
        clipsFolder.Parent = Workspace

        local function findClips()
            local root = Workspace:FindFirstChild("Map")
            if not root then return nil end
            return root:FindFirstChild("Clips", true)
        end

        local function clearClipsBoxes()
            for part, box in pairs(clipsBoxes) do
                if box then pcall(function() box:Destroy() end) end
                clipsBoxes[part] = nil
            end
        end

        function MapEnv.UpdateClipsVisualizer(now)
            if not clipsVisEnabled or clipsVisEnabled:get() ~= true then
                if next(clipsBoxes) then clearClipsBoxes() end
                return
            end
            if now < nextClipsUpdate then return end
            nextClipsUpdate = now + 0.25

            local clips = findClips()
            local cam = Workspace.CurrentCamera
            if not clips or not cam then
                clearClipsBoxes()
                return
            end

            local origin = cam.CFrame.Position
            local maxD = clipsMaxDist and clipsMaxDist:get() or 80
            local activeParts = {}
            local count, cap = 0, 120

            for _, desc in ipairs(clips:GetDescendants()) do
                if desc:IsA("BasePart") and count < cap then
                    if (desc.Position - origin).Magnitude <= maxD then
                        activeParts[desc] = true
                        count = count + 1
                        local box = clipsBoxes[desc]
                        if not box then
                            box = Instance.new("SelectionBox")
                            box.Name = "gamesenseClipNode"
                            box.Adornee = desc
                            box.LineThickness = 0.03
                            box.Color3 = Color3.fromRGB(255, 190, 60)
                            box.SurfaceTransparency = 0.85
                            box.Parent = clipsFolder
                            clipsBoxes[desc] = box
                        end
                    end
                end
            end

            for part, box in pairs(clipsBoxes) do
                if not activeParts[part] or not part.Parent then
                    pcall(function() box:Destroy() end)
                    clipsBoxes[part] = nil
                end
            end
        end

        function MapEnv.GetBombInfo(customModel)
            local model = customModel
            if not model then
                local chars = Workspace:FindFirstChild("Characters")
                model = chars and chars:FindFirstChild("DroppedBomb")
            end
            if not model or not model.Parent then return nil end
            local anchor = model:FindFirstChild("Handle")
                or (model:IsA("Model") and model.PrimaryPart)
                or model:FindFirstChildWhichIsA("BasePart", true)
            if not anchor then return nil end
            return {
                model = model,
                part = anchor,
                position = anchor.Position,
            }
        end

        function MapEnv.WorldToScreen(worldPos)
            if typeof(worldPos) ~= "Vector3" or not render or type(render.world_to_screen) ~= "function" then
                return nil, nil, false
            end
            local x, y, visible = render.world_to_screen(worldPos)
            if type(x) == "number" and type(y) == "number" and visible then
                return x, y, true
            end
            return nil, nil, false
        end

        registerCleanup(function()
            clearClipsBoxes()
            pcall(function() clipsFolder:Destroy() end)
        end)
    end

    local xhStatic = reg("xh_static", secCrosshair:new_toggle("Custom static crosshair", true))
    local xhScope = reg("xh_scope", secCrosshair:new_toggle("Custom scope", true))
    local xhScopeDot = reg("xh_scope_dot", secCrosshair:new_toggle("Scope center dot", true))
    local xhHideStock = reg("xh_hide_stock_scope", secCrosshair:new_toggle("Hide default crosshair in scope", true))
    local hudColor = reg("hud_color", secVis:new_colorpicker("HUD color", Color3.fromRGB(229, 232, 245)))
    local function scopeSlider(key, label, lo, hi, value)
        local slider = reg(key, secCrosshair:new_slider(label, lo, hi, value, 0, "px"))
        if slider:get() ~= value then slider:set(value, true) end
        return slider
    end
    local xhLength = scopeSlider("xh_length", "Scope line length", 40, 1000, 1000)
    local xhGap = scopeSlider("xh_gap", "Scope line gap", 0, 60, 0)
    local xhThick = scopeSlider("xh_thickness", "Crosshair thickness", 1, 4, 1)
    local xhDot = scopeSlider("xh_dot", "Scope dot radius", 1, 8, 1)
    local xhColor   = reg("xh_color", secCrosshair:new_colorpicker("Line color", Color3.fromRGB(255, 255, 255)))
    local xhDotCol  = reg("xh_dot_color", secCrosshair:new_colorpicker("Scope dot color", Color3.fromRGB(220, 45, 45)))

    local refs = {
        minDmgVal = safeRef("Combat_MinDmgValue"), ovMinDmg = safeRef("Combat_OverrideMinDmg"),
        ovMinDmgKey = safeRef("Combat_OverrideMinDmgKey"), ovMinDmgVal = safeRef("Combat_OverrideMinDmgValue"),
        dtToggle = safeRef("Combat_DoubleTap"), dtKey = safeRef("Combat_DoubleTapKey"),
        fakeDuck = safeRef("Movement_FakeDuck"), fakeDuckKey = safeRef("Movement_FakeDuckKey"),
        baim = safeRef("Combat_BAim"), baimKey = safeRef("Combat_BAimKey"),
        safePoint = safeRef("Combat_SafePoint"), safePointKey = safeRef("Combat_SafePointKey"),
        peekAssist = safeRef("Combat_PeekAssist"), peekAssistKey = safeRef("Combat_PeekAssistKey"),
    }

    local ROWS = 5
    local rows = {}
    for i = 1, ROWS do
        rows[i] = newLabel(10, true)
        rows[i].Size = UDim2.fromOffset(84, 14)
        rows[i].TextXAlignment = Enum.TextXAlignment.Center
    end

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 3)
    local panelsGui = Instance.new("ScreenGui")
    panelsGui.Name = "gamesensePanels"
    panelsGui.IgnoreGuiInset = true
    panelsGui.ResetOnSpawn = false
    panelsGui.DisplayOrder = 169
    panelsGui.Parent = playerGui
    registerCleanup(function() panelsGui:Destroy() end)

    local function setProperty(object, key, value)
        if object[key] ~= value then object[key] = value end
    end

    local function label(parent, text, size, x, y, width, height, color, font, align)
        local result = Instance.new("TextLabel", parent)
        result.BackgroundTransparency = 1
        result.Position = UDim2.fromOffset(x, y)
        result.Size = UDim2.fromOffset(width, height)
        result.Font = font
        result.TextSize = size
        result.TextColor3 = color
        result.TextXAlignment = align or Enum.TextXAlignment.Left
        result.TextTruncate = Enum.TextTruncate.AtEnd
        result.Text = text
        return result
    end

    local function round(frame, radius)
        Instance.new("UICorner", frame).CornerRadius = UDim.new(0, radius)
    end

    local left, center = Enum.TextXAlignment.Left, Enum.TextXAlignment.Center
    local bold = Enum.Font.GothamBold
    local medium = Enum.Font.GothamMedium
    local HK_MAX = 6
    local hotkeys = {rows = {}}
    do
        local frame = Instance.new("Frame", panelsGui)
        frame.Name, frame.BackgroundTransparency, frame.Visible = "Hotkeys", 1, false
        frame.Position = UDim2.new(0, 20, 0.29, 0)
        frame.Size = UDim2.fromOffset(185, 29)
        hotkeys.frame = frame

        local header = Instance.new("Frame", frame)
        header.Name = "HotkeysHeader"
        header.Size = UDim2.fromOffset(118, 23)
        header.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
        header.BackgroundTransparency = 0.08
        header.BorderSizePixel, header.ZIndex = 0, 2
        round(header, 6)

        local title = label(header, "gamesense.Core", 13, 12, 0, 100, 23, Color3.fromRGB(255, 255, 255), bold, left)
        title.ZIndex = 3

        for i = 1, HK_MAX do
            local row = Instance.new("Frame", frame)
            row.Name = "HotkeyRow_" .. i
            row.BackgroundTransparency, row.BorderSizePixel, row.Visible = 1, 0, false
            row.Position, row.Size = UDim2.fromOffset(0, 29 + (i - 1) * 21), UDim2.new(1, 0, 0, 18)

            local pill = Instance.new("Frame", row)
            pill.Size, pill.Position = UDim2.fromOffset(14, 9), UDim2.new(0, 7, 0.5, -4)
            pill.BackgroundColor3, pill.BackgroundTransparency, pill.BorderSizePixel = Color3.fromRGB(10, 12, 16), 0.55, 0
            round(pill, 5)
            local stroke = Instance.new("UIStroke", pill)
            stroke.Color, stroke.Thickness, stroke.Transparency = Color3.fromRGB(242, 245, 250), 1.5, 0.1
            stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
            local knob = Instance.new("Frame", pill)
            knob.AnchorPoint, knob.Size, knob.Position = Vector2.new(1, 0.5), UDim2.fromOffset(5, 5), UDim2.new(1, -2, 0.5, 0)
            knob.BackgroundColor3, knob.BorderSizePixel = Color3.fromRGB(255, 255, 255), 0
            round(knob, 5)

            local value = label(row, "", 13, 0, 0, 28, 18, Color3.fromRGB(246, 248, 252), bold, center)
            value.TextStrokeColor3, value.TextStrokeTransparency, value.Visible = Color3.new(0, 0, 0), 0.65, false
            local text = label(row, "", 13, 31, 0, 150, 18, Color3.fromRGB(246, 248, 252), medium, left)
            text.TextStrokeColor3, text.TextStrokeTransparency = Color3.new(0, 0, 0), 0.65
            hotkeys.rows[i] = {row = row, pill = pill, value = value, text = text}
        end
    end

    local watermarkFrame = Instance.new("Frame", panelsGui)
    watermarkFrame.Name = "GooNWatermark"
    watermarkFrame.Size = UDim2.fromOffset(270, 24)
    watermarkFrame.Position = UDim2.new(0, 14, 0, 12)
    watermarkFrame.BackgroundColor3 = Color3.fromRGB(10, 12, 18)
    watermarkFrame.BackgroundTransparency = 0.2
    watermarkFrame.BorderSizePixel = 0
    watermarkFrame.Visible = false
    round(watermarkFrame, 5)
    local wmStroke = Instance.new("UIStroke", watermarkFrame)
    wmStroke.Color = Color3.fromRGB(140, 180, 255)
    wmStroke.Thickness = 1
    wmStroke.Transparency = 0.45
    local wmLabel = label(watermarkFrame, "gamesense.Core v8", 12, 10, 0, 252, 24, Color3.fromRGB(240, 245, 255), bold, left)

    local inputService = game:GetService("UserInputService")
    local mouseDown, mouseMove = Enum.UserInputType.MouseButton1, Enum.UserInputType.MouseMovement
    local movable = {hotkeys.frame, watermarkFrame}
    local positions, grabButtons = {}, {}
    local drag
    local connections = {}

    local function menuOpen()
        if not ui or type(ui.is_menu_open) ~= "function" then return false end
        local ok, open = pcall(ui.is_menu_open)
        return ok and open == true
    end

    local function applyPosition(frame, position)
        local camera = Workspace.CurrentCamera
        local width, height
        if camera then width, height = camera.ViewportSize.X, camera.ViewportSize.Y
        else width, height = getScreenSize() end
        if width <= 0 or height <= 0 then return end
        local size = frame.Size
        local x = math.clamp(position.x, 0, math.max(0, width - size.X.Offset))
        local y = math.clamp(position.y, 0, math.max(0, height - size.Y.Offset))
        setProperty(frame, "Position", UDim2.fromOffset(math.floor(x + 0.5), math.floor(y + 0.5)))
    end

    for _, frame in ipairs(movable) do
        local handle = Instance.new("TextButton", frame)
        handle.Name, handle.Text, handle.BackgroundTransparency = "DragHandle", "", 1
        handle.AutoButtonColor, handle.Selectable = false, false
        handle.Size = UDim2.fromScale(1, 1)
        handle.ZIndex, handle.Visible = 5, false
        grabButtons[#grabButtons + 1] = handle
        connections[#connections + 1] = handle.InputBegan:Connect(function(inputObject)
            if inputObject.UserInputType ~= mouseDown or not menuOpen() then return end
            local cursor, corner = inputObject.Position, frame.AbsolutePosition
            drag = {frame = frame, offsetX = cursor.X - corner.X, offsetY = cursor.Y - corner.Y}
        end)
    end

    connections[#connections + 1] = inputService.InputChanged:Connect(function(inputObject)
        if not drag or inputObject.UserInputType ~= mouseMove then return end
        if not menuOpen() or not drag.frame.Visible then drag = nil; return end
        local frame, cursor = drag.frame, inputObject.Position
        local position = {x = cursor.X - drag.offsetX, y = cursor.Y - drag.offsetY}
        positions[frame] = position
        setProperty(frame, "AnchorPoint", Vector2.new(0, 0))
        applyPosition(frame, position)
    end)
    connections[#connections + 1] = inputService.InputEnded:Connect(function(inputObject)
        if inputObject.UserInputType == mouseDown then drag = nil end
    end)
    connections[#connections + 1] = inputService.WindowFocusReleased:Connect(function() drag = nil end)
    registerCleanup(function()
        drag = nil
        for _, connection in ipairs(connections) do connection:Disconnect() end
    end)

    local function updatePanelPositions(open)
        if not open or (drag and not drag.frame.Visible) then drag = nil end
        for _, handle in ipairs(grabButtons) do setProperty(handle, "Visible", open) end
        for _, frame in ipairs(movable) do
            if frame.Visible and positions[frame] then applyPosition(frame, positions[frame]) end
        end
    end

    local function updateHotkeys(enabled, data)
        local count = math.min(#data, HK_MAX)
        local visible = enabled and count > 0
        setProperty(hotkeys.frame, "Visible", visible)
        if not visible then return end
        setProperty(hotkeys.frame, "Size", UDim2.fromOffset(185, 29 + 21 * count))
        for i = 1, HK_MAX do
            local r, d = hotkeys.rows[i], data[i]
            setProperty(r.row, "Visible", d ~= nil)
            if d then
                local numeric = tonumber(d[1]) ~= nil
                setProperty(r.pill, "Visible", not numeric)
                setProperty(r.value, "Visible", numeric)
                if numeric then setProperty(r.value, "Text", tostring(d[1])) end
                setProperty(r.text, "Text", d[2])
            end
        end
    end

    local function dtOn()
        if rage and type(rage.is_dt_active) == "function" then
            local ok, v = pcall(rage.is_dt_active)
            if ok and v == true then return true end
        end
        return isBindActive(refs.dtKey, refs.dtToggle)
    end
    local bindRows = {
        {"Min. Damage", function() return isBindActive(refs.ovMinDmgKey, refs.ovMinDmg) end},
        {"Double Tap", dtOn},
        {"Fake Duck", function() return isBindActive(refs.fakeDuckKey, refs.fakeDuck) end},
        {"Force Body Aim", function() return isBindActive(refs.baimKey, refs.baim) end},
        {"Safe Point", function() return isBindActive(refs.safePointKey, refs.safePoint) end},
        {"Peek Assist", function() return isBindActive(refs.peekAssistKey, refs.peekAssist) end},
    }
    local function updatePanels()
        local hotkeysOn = hotkeysEnabled:get() == true
        local rows = {}
        if hotkeysOn then
            for _, bind in ipairs(bindRows) do
                local okB, active = pcall(bind[2])
                if okB and active == true then
                    rows[#rows + 1] = {"on", bind[1]}
                end
            end
        end
        updateHotkeys(hotkeysOn, rows)

        local wmOn = watermarkOn:get() == true
        setProperty(watermarkFrame, "Visible", wmOn)
        if wmOn then
            local ping = 0
            local okP, lat = pcall(client.latency)
            if okP and number(lat) and lat >= 0 then ping = math.floor(lat * 1000 + 0.5) end
            local fps = 60
            wmLabel.Text = string.format("gamesense v3 recode | %dms", ping)
        end

        updatePanelPositions(menuOpen())
    end

    local function crosshairGui(name, order)
        local gui = Instance.new("ScreenGui")
        gui.Name, gui.DisplayOrder = name, order
        gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.Enabled = true, false, false
        gui.Parent = playerGui
        registerCleanup(function() gui:Destroy() end)
        return gui
    end

    local staticGui = crosshairGui("gamesenseCrosshair", 124)
    local scopeGui = crosshairGui("gamesenseScope", 125)
    local white, black = Color3.fromRGB(255, 255, 255), Color3.fromRGB(0, 0, 0)
    local red = Color3.fromRGB(220, 45, 45)

    local function crosshairFrame(parent, name, color, order)
        local frame = Instance.new("Frame", parent)
        frame.Name, frame.BackgroundColor3, frame.ZIndex = name, color, order
        frame.BorderSizePixel = 0
        return frame
    end

    local function outline(frame, transparency)
        local stroke = Instance.new("UIStroke", frame)
        stroke.Color, stroke.Thickness, stroke.Transparency = black, 1, transparency
        stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        return stroke
    end

    local function centerDot(parent)
        local dot = crosshairFrame(parent, "CenterDot", red, 3)
        dot.AnchorPoint = Vector2.new(0.5, 0.5)
        dot.Position = UDim2.fromScale(0.5, 0.5)
        dot.Size = UDim2.fromOffset(2, 2)
        Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)
        return dot, outline(dot, 0.25)
    end

    local function fade(frame, rotation, near, middle, far)
        local gradient = Instance.new("UIGradient", frame)
        gradient.Rotation = rotation
        gradient.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, near),
            NumberSequenceKeypoint.new(0.38, middle),
            NumberSequenceKeypoint.new(0.75, far),
            NumberSequenceKeypoint.new(1, 1),
        })
    end

    local function placeArm(frame, arm, gap, length, thickness)
        local offset = arm.sign * gap
        setProperty(frame, "Position", UDim2.new(0.5, arm.horizontal and offset or 0, 0.5, arm.horizontal and 0 or offset))
        setProperty(frame, "Size", UDim2.fromOffset(arm.horizontal and length or thickness, arm.horizontal and thickness or length))
    end

    local arms = {
        {name = "Left", horizontal = true, sign = -1, x = 1, y = 0.5, rotation = 180},
        {name = "Right", horizontal = true, sign = 1, x = 0, y = 0.5, rotation = 0},
        {name = "Top", horizontal = false, sign = -1, x = 0.5, y = 1, rotation = 270},
        {name = "Bottom", horizontal = false, sign = 1, x = 0.5, y = 0, rotation = 90},
    }
    for _, arm in ipairs(arms) do
        local static = crosshairFrame(staticGui, arm.name, white, 2)
        arm.core = crosshairFrame(scopeGui, "ScopeCore_" .. arm.name, white, 2)
        arm.shadow = crosshairFrame(scopeGui, "ScopeShadow_" .. arm.name, black, 1)
        local anchor = Vector2.new(arm.x, arm.y)
        static.AnchorPoint, arm.core.AnchorPoint, arm.shadow.AnchorPoint = anchor, anchor, anchor
        placeArm(static, arm, 4, 6, 2)
        outline(static, 0)
        fade(arm.core, arm.rotation, 0, 0.08, 0.55)
        fade(arm.shadow, arm.rotation, 0.35, 0.55, 0.8)
    end
    centerDot(staticGui)
    local scopeDot, scopeStroke = centerDot(scopeGui)
    local hiddenStock
    local function restoreStock()
        if hiddenStock and hiddenStock.Parent and not hiddenStock.Enabled then hiddenStock.Enabled = true end
        hiddenStock = nil
    end
    local function syncStock(hide)
        local stock = hide and playerGui and playerGui:FindFirstChild("CrosshairHUD")
        if stock ~= hiddenStock then restoreStock() end
        if stock and stock:IsA("ScreenGui") and stock.Enabled then
            hiddenStock = stock
            stock.Enabled = false
        end
    end

    local scopeAppearanceAt
    local function drawScope(progress)
        local length = math.max(1, math.floor(xhLength:get() * (0.35 + 0.65 * progress) + 0.5))
        local gap = math.floor(xhGap:get() + 18 * (1 - progress) + 0.5)
        local thickness, lineColor = xhThick:get(), xhColor:get()
        for _, arm in ipairs(arms) do
            placeArm(arm.core, arm, gap, length, thickness)
            placeArm(arm.shadow, arm, math.max(0, gap - 1), length + 2, thickness + 2)
            setProperty(arm.core, "BackgroundColor3", lineColor)
            setProperty(arm.core, "BackgroundTransparency", 1 - progress)
            setProperty(arm.shadow, "BackgroundTransparency", 1 - 0.65 * progress)
        end
        setProperty(scopeDot, "Visible", xhScopeDot:get() == true)
        local size = xhDot:get() * 2
        setProperty(scopeDot, "Size", UDim2.fromOffset(size, size))
        setProperty(scopeDot, "BackgroundColor3", xhDotCol:get())
        setProperty(scopeDot, "BackgroundTransparency", 1 - progress)
        setProperty(scopeStroke, "Transparency", 1 - 0.75 * progress)
    end

    local dmgLabel = newLabel(10, false)
    local function hideIndicators()
        dmgLabel.Visible = false
        for i = 1, ROWS do rows[i].Visible = false end
    end

    local function hexOf(c)
        return string.format("#%02x%02x%02x", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
    end
    local function rainbowText(text, t)
        local out = {}
        for i = 1, #text do
            local k = (math.sin(t * 3.2 - i * 0.7) + 1) * 0.5
            local c = hudColor:get():Lerp(Color3.fromRGB(110, 115, 130), k)
            out[i] = string.format('<font color="%s">%s</font>', hexOf(c), text:sub(i, i))
        end
        return table.concat(out)
    end

    local nextIndAt, nextPanelAt = 0, 0
    local scopeShift = 0
    local scoped, nextScopeAt, nextColorAt, cachedTitle = false, 0, 0, ""
    local hudCenterX, hudBaseY, hudShown = 0, 0, false
    local rowWidths = {}
    local lastPixel = nil
    local animationConn = RunService.RenderStepped:Connect(function(dt)
        if scopeAppearanceAt then
            local t = math.clamp((globals.realtime() - scopeAppearanceAt) / 0.45, 0, 1)
            drawScope(1 - (1 - t) ^ 3)
            if t == 1 then scopeAppearanceAt = nil end
        end
        local target = scoped and 58 or 0
        scopeShift = scopeShift + (target - scopeShift) * (1 - math.exp(-12 * math.min(dt or 0, 0.1)))
        if math.abs(target - scopeShift) < 0.05 then scopeShift = target end
        local pixel = math.floor(scopeShift + 0.5)
        if not hudShown or pixel == lastPixel then return end
        lastPixel = pixel
        local align = pixel / 58
        for i = 1, ROWS do
            local t = rows[i]
            if t.Visible then
                local correction = (84 - math.min(84, rowWidths[i] or 0)) * 0.5 * align
                t.Position = UDim2.fromOffset(math.floor(hudCenterX - 42 + pixel - correction + 0.5), hudBaseY + (i - 1) * 11)
            end
        end
    end)

    local visConn = RunService.Heartbeat:Connect(function()
        local now = globals.realtime()
        if now >= nextScopeAt then
            nextScopeAt = now + 0.05
            local ok, value = pcall(function() return weapon.is_scoped() end)
            scoped = ok and value == true
        end

        if now >= nextIndAt then
            nextIndAt = now + 0.04
            local alive = localAlive()
            local sw, sh = getScreenSize()
            local cx, cy = sw * 0.5, sh * 0.5

            local staticShown = not not alive and not scoped and xhStatic:get() == true
            local scopeShown = not not alive and scoped and xhScope:get() == true
            setProperty(staticGui, "Enabled", staticShown)
            if scopeShown then
                if not scopeGui.Enabled then
                    scopeAppearanceAt = now
                    drawScope(0)
                elseif not scopeAppearanceAt then
                    drawScope(1)
                end
            else
                scopeAppearanceAt = nil
            end
            setProperty(scopeGui, "Enabled", scopeShown)
            syncStock(staticShown or alive and scoped and xhHideStock:get() == true)

            if indEnable:get() == true and alive then
                local active = {{"gamesense.Core", nil, true}}
                local lp = entity.get_local_player()
                local info = lp and entity.get_info(lp) or {}
                active[#active + 1] = {"- " .. ((info and (info.is_in_air or info.state == "Jumping" or info.state == "InAir")) and "AIR" or "STAND") .. " -", Color3.fromRGB(230, 230, 230)}
                if indDt:get() == true then
                    local dtActive = (rage and type(rage.is_dt_active) == "function" and rage.is_dt_active() == true)
                        or isBindActive(refs.dtKey, refs.dtToggle)
                    local ready = true
                    if dtActive and rage and type(rage.is_dt_charged) == "function" then
                        ready = rage.is_dt_charged() == true
                    end
                    active[#active + 1] = {(dtActive and ready) and "DT READY" or "DT CHARGING", (dtActive and ready) and Color3.fromRGB(80, 255, 90) or Color3.fromRGB(255, 50, 50)}
                end
                dmgLabel.Visible = false
                if indDmg:get() == true then
                    local ovActive = isBindActive(refs.ovMinDmgKey, refs.ovMinDmg)
                    if not ovActive and rage and type(rage.is_min_dmg_override) == "function" then
                        local okO, o = pcall(rage.is_min_dmg_override)
                        if okO and o == true then ovActive = true end
                    end
                    local dmgVal
                    if ovActive and refs.ovMinDmgVal then
                        local okV, v = pcall(function() return refs.ovMinDmgVal:get() end)
                        if okV and number(v) then dmgVal = v end
                    end
                    if not dmgVal and refs.minDmgVal then
                        local okM, m = pcall(function() return refs.minDmgVal:get() end)
                        if okM and number(m) then dmgVal = m end
                    end
                    if not dmgVal and rage and type(rage.get_min_dmg) == "function" then
                        local okR, r = pcall(rage.get_min_dmg)
                        if okR and number(r) then dmgVal = r end
                    end
                    if dmgVal then
                        dmgLabel.Text = tostring(math.floor(dmgVal + 0.5))
                        dmgLabel.TextColor3 = ovActive and Color3.fromRGB(255, 50, 50) or Color3.new(1, 1, 1)
                        dmgLabel.Position = UDim2.fromOffset(cx + 14, cy - 15)
                        dmgLabel.Visible = true
                    end
                end
                if indBinds:get() == true then
                    if isBindActive(refs.fakeDuckKey, refs.fakeDuck) then active[#active + 1] = {"FD", Color3.fromRGB(130, 200, 255)} end
                    if isBindActive(refs.safePointKey, refs.safePoint) then active[#active + 1] = {"SP", Color3.fromRGB(150, 220, 255)} end
                end
                hudCenterX, hudBaseY, hudShown = cx, cy + 22, true
                local widthsChanged = false
                if now >= nextColorAt then cachedTitle = rainbowText("gamesense.Core", now); nextColorAt = now + 0.12 end
                for i = 1, ROWS do
                    local item, t = active[i], rows[i]
                    if item then
                        if item[3] then
                            if t.Text ~= cachedTitle then t.Text = cachedTitle end
                            t.TextColor3 = Color3.new(1, 1, 1)
                        else
                            if t.Text ~= item[1] then t.Text = item[1] end
                            t.TextColor3 = (i == 2) and hudColor:get() or item[2]
                        end
                        local width = t.TextBounds.X
                        if rowWidths[i] ~= width then rowWidths[i] = width; widthsChanged = true end
                        if not t.Visible then widthsChanged = true end
                        t.Visible = true
                    else
                        t.Visible = false
                    end
                end
                if widthsChanged then lastPixel = nil end
            else
                hudShown = false
                lastPixel = nil
                hideIndicators()
            end
        end

        if now >= nextPanelAt then
            nextPanelAt = now + 0.10
            updatePanels()
        end
    end)

    local bombMarker = Drawing.new("Text")
    bombMarker.Size = 14
    bombMarker.Center = true
    bombMarker.Outline = true
    bombMarker.Color = Color3.fromRGB(255, 195, 70)
    bombMarker.Visible = false
    registerCleanup(function() pcall(function() bombMarker:Remove() end) end)

    local function drawDroppedBomb()
        if droppedBombVisEnabled:get() ~= true then
            bombMarker.Visible = false
            return
        end
        local info = MapEnv.GetBombInfo()
        if not info then
            bombMarker.Visible = false
            return
        end
        local sx, sy, onScreen = MapEnv.WorldToScreen(info.position + Vector3.new(0, 0.8, 0))
        if not onScreen then
            bombMarker.Visible = false
            return
        end
        local cam = Workspace.CurrentCamera
        local dist = cam and math.floor((info.position - cam.CFrame.Position).Magnitude + 0.5) or 0
        bombMarker.Text = string.format("BOMB [%d st]", dist)
        bombMarker.Position = makeVec2(sx, sy)
        bombMarker.Visible = true
    end

    registerFeatureEvent("paint", function()
        MapEnv.UpdateClipsVisualizer(globals.realtime())
        drawDroppedBomb()
    end)

    registerCleanup(function()
        visConn:Disconnect()
        animationConn:Disconnect()
        bombMarker.Visible = false
        hideIndicators()
        restoreStock()
    end)
end)

loadFeature("Hit indicators", function()
    local hitOn     = reg("hit_enabled", secHit:new_toggle("Hit logs", true))
    local missOn    = reg("hit_misses", secHit:new_toggle("Show misses", true))
    local hitColor  = reg("hit_color", secHit:new_colorpicker("Name color", Color3.fromRGB(110, 170, 255)))
    local valColor  = reg("hit_value_color", secHit:new_colorpicker("Value color", Color3.fromRGB(190, 235, 120)))
    local hitTime   = reg("hit_time", secHit:new_slider("Display time", 1, 10, 5, 0, "s"))
    local hitOffset = reg("hit_offset", secHit:new_slider("Offset from bottom", 20, 400, 100, 0, "px"))
    local hitMax    = reg("hit_max_lines", secHit:new_slider("Max lines", 2, 10, 6, 0, ""))

    local HARD_MAX, SIZE = 10, 14
    local logs = {}
    local labels = {}
    for i = 1, HARD_MAX do
        local l = newLabel(SIZE, true)
        l.AnchorPoint = Vector2.new(0.5, 1)
        l.Size = UDim2.fromOffset(900, SIZE + 4)
        l.TextXAlignment = Enum.TextXAlignment.Center
        pcall(function() l.Font = Enum.Font.GothamMedium end)
        labels[i] = l
    end

    local function prettyHitbox(h)
        h = tostring(h or "body"):gsub("_", " ")
        if h == "pelvis" then h = "stomach" end
        return h
    end
    local function nameOf(e)
        if e.player and e.player.Name then return e.player.Name end
        local ok, n = pcall(entity.get_player_name, e.target)
        if ok and type(n) == "string" and n ~= "" then return n end
        return "enemy"
    end
    local function push(row)
        row.born = globals.realtime()
        table.insert(logs, row)
        while #logs > HARD_MAX do table.remove(logs, 1) end
    end

    registerFeatureEvent("aim_hit", function(e)
        if not hitOn:get() then return end
        local rhp = number(e.health_remaining) and math.max(0, math.floor(e.health_remaining + 0.5)) or nil
        push({kind = "hit", name = nameOf(e), box = prettyHitbox(e.hitbox), dmg = math.floor((e.damage or 0) + 0.5),
            bt = math.floor(tonumber(e.backtrack) or 0), hc = math.floor(tonumber(e.hitchance or e.hit_chance) or 0), rhp = rhp})
    end)
    registerFeatureEvent("aim_miss", function(e)
        if not (hitOn:get() and missOn:get()) then return end
        push({kind = "miss", name = nameOf(e), box = prettyHitbox(e.hitbox), reason = tostring(e.reason or "unknown"),
            hc = math.floor(tonumber(e.hitchance or e.hit_chance) or 0)})
    end)

    local function esc(t) return (tostring(t):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
    local function hex(c)
        return string.format("#%02x%02x%02x", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
    end
    local function hideAll() for i = 1, HARD_MAX do labels[i].Visible = false end end

    local conn = RunService.Heartbeat:Connect(function()
        if not hitOn:get() then hideAll() return end
        local now, life = globals.realtime(), hitTime:get()
        for i = #logs, 1, -1 do
            if now - logs[i].born > life then table.remove(logs, i) end
        end
        local limit = math.min(hitMax:get(), HARD_MAX)
        local nameHex, valHex, base = hex(hitColor:get()), hex(valColor:get()), "#ebebf0"
        for i = 1, HARD_MAX do
            local label = labels[i]
            local e = logs[#logs - i + 1]
            if not e or i > limit then
                label.Visible = false
            else
                local alpha = math.clamp((life - (now - e.born)) / 0.6, 0, 1)
                local function v(x) return string.format('<font color="%s">%s</font>', valHex, esc(x)) end
                local text
                if e.kind == "hit" then
                    text = string.format('<font color="%s">hit </font><font color="%s">%s</font><font color="%s"> hb: </font>%s<font color="%s"> dmg: </font>%s<font color="%s"> bt: </font>%s<font color="%s"> hc: </font>%s<font color="%s"> rhp: </font>%s%s',
                        base, nameHex, esc(e.name), base, v(e.box), base, v(e.dmg), base, v(e.bt), base, v(e.hc), base,
                        v(e.rhp or "?"), (e.rhp == 0) and string.format('<font color="%s"> (dead)</font>', "#ff6b6b") or "")
                else
                    text = string.format('<font color="#ff5f5f">miss </font><font color="%s">%s</font><font color="%s"> hb: </font>%s<font color="%s"> hc: </font>%s<font color="%s"> reason: </font><font color="#ff5f5f">%s</font>',
                        nameHex, esc(e.name), base, v(e.box), base, v(e.hc), base, esc(e.reason))
                end
                label.Text = text
                label.Position = UDim2.new(0.5, 0, 1, -(hitOffset:get() + (i - 1) * (SIZE + 4)))
                label.TextTransparency = 1 - alpha
                label.TextStrokeTransparency = 1 - alpha * 0.65
                label.Visible = true
            end
        end
    end)

    registerFeatureEvent("round_start", function() table.clear(logs) end)
    registerCleanup(function()
        conn:Disconnect()
        hideAll()
    end)
end)

loadFeature("HUD v2", function()
    local indOn = reg("left_ind_enabled", secVis:new_toggle("Left indicators (DA / PING / DT)", false))
    local indY = reg("left_ind_y", secVis:new_slider("Indicators Y", 100, 900, 520, 0, "px"))
    local specOn = reg("spectators_panel", secVis:new_toggle("Spectator names (top right)", true))
    local specX = reg("spec_names_x", secVis:new_slider("Spectator names X offset", 0, 600, 6, 0, "px"))
    local specY = reg("spec_names_y", secVis:new_slider("Spectator names Y", 0, 600, 4, 0, "px"))

    local players = game:GetService("Players")
    local statsService = game:GetService("Stats")
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 5)

    local gui = Instance.new("ScreenGui")
    gui.Name, gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.DisplayOrder = "gamesenseHudSecondary", true, false, 172
    gui.Parent = playerGui

    local function makeLabel(font, size, xAlign, width)
        local l = Instance.new("TextLabel")
        l.BackgroundTransparency, l.BorderSizePixel, l.Active = 1, 0, false
        l.Font, l.TextSize = font, size
        l.TextXAlignment, l.TextYAlignment = xAlign or Enum.TextXAlignment.Left, Enum.TextYAlignment.Top
        l.TextStrokeColor3, l.TextStrokeTransparency = Color3.new(0, 0, 0), 0.45
        l.TextColor3 = Color3.fromRGB(235, 235, 242)
        l.Size = UDim2.fromOffset(width or 200, size + 6)
        l.Text, l.Visible = "", false
        l.Parent = gui
        return l
    end

    local IND_MAX, SPEC_MAX = 6, 10
    local inds, specRows = {}, {}
    local IND_SIZE, IND_STEP = 19, 27
    local indBg = {}
    for i = 1, IND_MAX do
        local bg = Instance.new("Frame")
        bg.Name, bg.BorderSizePixel, bg.Active = "IndStrip", 0, false
        bg.BackgroundColor3, bg.BackgroundTransparency, bg.Visible = Color3.new(0, 0, 0), 0, false
        bg.Parent = gui
        local grad = Instance.new("UIGradient", bg)
        grad.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.25, 0.62),
            NumberSequenceKeypoint.new(0.75, 0.62),
            NumberSequenceKeypoint.new(1, 1),
        })
        indBg[i] = bg
        local l = makeLabel(Enum.Font.ArialBold, IND_SIZE, Enum.TextXAlignment.Left, 160)
        l.TextStrokeTransparency = 0.2
        l.ZIndex = 2
        inds[i] = l
    end
    for i = 1, SPEC_MAX do specRows[i] = makeLabel(Enum.Font.GothamMedium, 13, Enum.TextXAlignment.Right, 260) end

    local GRAY = Color3.fromRGB(120, 124, 136)
    local WHITE = Color3.fromRGB(235, 235, 242)
    local GREEN = Color3.fromRGB(150, 205, 60)
    local YELLOW = Color3.fromRGB(235, 200, 70)
    local RED = Color3.fromRGB(235, 80, 80)

    local refCache, refAt = {}, 0
    local function ref(key, flag)
        if refCache[key] == nil then
            local now = os.clock()
            if now - refAt < 0.5 then return nil end
            refAt = now
            refCache[key] = safeRef(flag) or nil
        end
        return refCache[key]
    end

    local function desyncActive()
        if aa and type(aa.get_info) == "function" then
            local ok, info = pcall(aa.get_info)
            if ok and type(info) == "table" then
                local real, fake = info.real_yaw or info[1], info.fake_yaw or info[2]
                if number(real) and number(fake) and math.abs(angle(real - fake)) > 5 then return true end
            end
        end
        local lp = entity.get_local_player()
        if lp and type(entity.get_info) == "function" then
            local ok, ei = pcall(entity.get_info, lp)
            if ok and type(ei) == "table" and number(ei.desync_delta) and math.abs(ei.desync_delta) > 5 then return true end
        end
        return false
    end

    local function pingMs()
        local ok, v = pcall(client.latency)
        if ok and number(v) and v >= 0 then return v * 1000 end
        local okS, ping = pcall(function() return statsService.Network.ServerStatsItem["Data Ping"]:GetValue() end)
        if okS and number(ping) then return ping end
        return 0
    end

    local function dtState()
        local active = false
        if rage and type(rage.is_dt_active) == "function" then
            local ok, v = pcall(rage.is_dt_active)
            active = ok and v == true
        end
        if not active then active = isBindActive(ref("dtKey", "Combat_DoubleTapKey"), ref("dt", "Combat_DoubleTap")) end
        if not active then return "off" end
        if rage and type(rage.is_dt_charged) == "function" then
            local ok, v = pcall(rage.is_dt_charged)
            if ok and v ~= true then return "charging" end
        end
        return "ready"
    end

    local function updateIndicators()
        local alive = false
        local okA, a = pcall(localAlive)
        alive = okA and a == true
        if indOn:get() ~= true or not alive then
            for i = 1, IND_MAX do inds[i].Visible = false; indBg[i].Visible = false end
            return
        end

        local list = {}
        list[#list + 1] = {"DA", desyncActive() and WHITE or GRAY}
        local ms = pingMs()
        list[#list + 1] = {"PING", ms < 60 and GREEN or (ms < 120 and YELLOW or RED)}
        local dt = dtState()
        list[#list + 1] = {"DT", dt == "ready" and GREEN or (dt == "charging" and RED or GRAY)}
        if isBindActive(ref("fdKey", "Movement_FakeDuckKey"), ref("fd", "Movement_FakeDuck")) then
            list[#list + 1] = {"FD", Color3.fromRGB(130, 200, 255)}
        end
        if isBindActive(ref("spKey", "Combat_SafePointKey"), ref("sp", "Combat_SafePoint")) then
            list[#list + 1] = {"SP", Color3.fromRGB(150, 220, 255)}
        end
        if isBindActive(ref("baKey", "Combat_BAimKey"), ref("ba", "Combat_BAim")) then
            list[#list + 1] = {"BAIM", Color3.fromRGB(255, 110, 110)}
        end

        local y = indY:get()
        for i = 1, IND_MAX do
            local l, item = inds[i], list[i]
            if item then
                if l.Text ~= item[1] then l.Text = item[1] end
                l.TextColor3 = item[2]
                local py = y + (i - 1) * IND_STEP
                l.Position = UDim2.fromOffset(22, py)
                local bg = indBg[i]
                bg.Position = UDim2.fromOffset(6, py - 2)
                bg.Size = UDim2.fromOffset(math.floor(l.TextBounds.X) + 52, IND_SIZE + 4)
                bg.Visible = true
                l.Visible = true
            else
                l.Visible = false
                indBg[i].Visible = false
            end
        end
    end

    local function collectSpectators()
        local names = {}
        local targetId = LocalPlayer.UserId
        local okS, sid = pcall(function() return LocalPlayer:GetAttribute("SpectatingUserId") end)
        if okS and number(sid) and sid > 0 then targetId = sid end
        for _, p in ipairs(players:GetPlayers()) do
            if p ~= LocalPlayer and p.UserId ~= targetId then
                local okW, watching = pcall(function() return p:GetAttribute("SpectatingUserId") end)
                if okW and watching == targetId then
                    local invisible = p:GetAttribute("AdminInvisible") == true
                        or Workspace:GetAttribute("AdminInvis_" .. tostring(p.UserId)) == true
                    if not invisible then
                        local name = p.DisplayName
                        if type(name) ~= "string" or name == "" then name = p.Name end
                        names[#names + 1] = name
                        if #names == SPEC_MAX then break end
                    end
                end
            end
        end
        return names
    end

    local nextSpecAt, specNames = 0, {}
    local function updateSpectators(now)
        if specOn:get() ~= true then
            for i = 1, SPEC_MAX do specRows[i].Visible = false end
            return
        end
        if now >= nextSpecAt then
            nextSpecAt = now + 0.25
            specNames = collectSpectators()
        end
        local x, y = specX:get(), specY:get()
        for i = 1, SPEC_MAX do
            local l, name = specRows[i], specNames[i]
            if name then
                if l.Text ~= name then l.Text = name end
                l.Position = UDim2.new(1, -(260 + x), 0, y + (i - 1) * 16)
                l.Visible = true
            else
                l.Visible = false
            end
        end
    end

    local lastErr = {}
    local function guarded(tag, fn, ...)
        local ok, err = pcall(fn, ...)
        if not ok and lastErr[tag] ~= tostring(err) then
            lastErr[tag] = tostring(err)
            warn("gamesense HUD v2 " .. tag .. ": " .. tostring(err))
        end
    end

    local conn = RunService.Heartbeat:Connect(function()
        guarded("indicators", updateIndicators)
        guarded("spectators", updateSpectators, globals.realtime())
    end)
    registerCleanup(function()
        conn:Disconnect()
        gui:Destroy()
    end)
end)

loadFeature("Clantag", function()
    local tag = "gamesense.Core v8"
    local setTag = (clantag and clantag.set) or client.set_clantag
    local getTag = (clantag and clantag.get) or client.get_clantag
    local resetTag = (clantag and clantag.reset) or client.reset_clantag
    if type(setTag) ~= "function" then error("clantag.set unavailable") end

    local function ensureTag()
        if type(getTag) == "function" and getTag() == tag then return end
        setTag(tag, "static")
    end

    setTag(tag, "static")
    registerFeatureEvent("round_start", ensureTag)
    registerFeatureEvent("player_spawn", function(e)
        if e and e.player == LocalPlayer then ensureTag() end
    end)
    registerCleanup(function()
        if type(resetTag) == "function" and (not getTag or getTag() == tag) then resetTag() end
    end)
end)

loadFeature("Config", function()
    local box = secConfig:new_textbox("Config JSON", "export, then copy / paste here", "")

    local function exportSettings()
        local data = {version = 3, kind = "gamesense-settings", settings = {}}
        for key, handle in pairs(cfg) do
            local ok, v = pcall(function() return handle:get() end)
            if ok then
                if typeof(v) == "Color3" then
                    v = {r = math.floor(v.R * 255 + 0.5), g = math.floor(v.G * 255 + 0.5), b = math.floor(v.B * 255 + 0.5), color = true}
                end
                data.settings[key] = v
            end
        end
        return json.stringify(data)
    end

    local function importSettings(text)
        local ok, data = pcall(json.parse, text)
        if not ok or type(data) ~= "table" or data.kind ~= "gamesense-settings" or type(data.settings) ~= "table" then
            notify("gamesense.Core", "Invalid config JSON.", 3)
            return
        end
        local oldScope = {xh_length = true, xh_gap = true, xh_thickness = true, xh_dot = true}
        local applied = 0
        for key, handle in pairs(cfg) do
            local v = data.settings[key]
            if v ~= nil and (data.version == 3 or not oldScope[key]) then
                if type(v) == "table" and v.color then v = Color3.fromRGB(v.r or 255, v.g or 255, v.b or 255) end
                if pcall(function() handle:set(v) end) then applied += 1 end
            end
        end
        notify("gamesense.Core", "Imported " .. applied .. " settings.", 3)
    end

    secConfig:new_button("Export settings", function()
        local text = exportSettings()
        pcall(function() box:set(text, true) end)
        print("gamesense config: " .. text)
        notify("gamesense.Core", "Exported to the box and the Lua console.", 3)
    end)
    secConfig:new_button("Import settings", function() importSettings(tostring(box:get() or "")) end)
end)

loadFeature("Nade Helper", function()
    local previewOn = reg("grenade_predict", secNades:new_toggle("Throw preview", true))
    local powerBox = reg("grenade_power", secNades:new_combobox("Preview throw", {"Full", "Medium", "Short"}, "Full"))
    local trackOn = reg("grenade_live_zones", secNades:new_toggle("Track thrown grenades", true))
    local trailOn = reg("grenade_flight_trail", secNades:new_toggle("Grenade trail", true))
    local colorPick = reg("grenade_color", secNades:new_colorpicker("Trail / ring color", Color3.fromRGB(255, 170, 60)))
    local markerOn = reg("grenade_marker", secNades:new_toggle("Landing marker", true))
    local dmgOn = reg("grenade_dmg", secNades:new_toggle("Show damage", true))
    local lineThick = reg("grenade_line_thick_v2", secNades:new_slider("Trajectory thickness", 0.5, 3, 1, 1, "px"))
    local markerColor = reg("grenade_marker_color", secNades:new_colorpicker("Marker color", Color3.fromRGB(222, 230, 40)))
    local radiusSlider = reg("grenade_radius", secNades:new_slider("Danger radius", 3, 25, 18, 0, " st"))

    local GRAVITY, DRAG, RADIUS, DT = 23.48, 0.04, 0.35, 1 / 64
    local HE_FUSE, MOLLY_AIR = 1.8, 2
    local POWER = {Full = 62, Medium = 48, Short = 35}
    local RED, WHITE, BLACK = Color3.fromRGB(255, 90, 90), Color3.fromRGB(255, 255, 255), Color3.fromRGB(0, 0, 0)
    local GOOD = Color3.fromRGB(190, 235, 120)
    local SCAN_EVERY = 0.1
    local NEAR = 0.35
    local TRAIL_STEP, TRAIL_MAX = 0.9, 256
    local FLIGHT_EXTRA = 0.5

    local clock = (type(os) == "table" and os.clock) or tick
    local function heldWidth() return lineThick:get() end
    local function flightWidth() return lineThick:get() + FLIGHT_EXTRA end

    local nades = {}
    local preview, previewAt = nil, -10
    local previewTargets, previewMolly = nil, false
    local pEye, pLook, pVel, pPower, pMolly
    local previewGap = 0
    local targetsAt = -10
    local scanAt = 0
    local ignoreList, ignoreAt = {}, -10
    local baseParams
    local frameSrv = 0

    local texts, textsUsed, textsShown = {}, 0, 0
    local function put(str, pos2, color, size, font)
        textsUsed += 1
        local t = texts[textsUsed]
        if not t then
            t = Drawing.new("Text")
            t.Outline = true
            t.ZIndex = 10
            t.Center = true
            texts[textsUsed] = t
        end
        t.Font = font or 2
        t.Text = str
        t.Position = pos2
        t.Color = color
        t.Size = size or 13
        t.Transparency = 1
        t.Visible = true
    end

    local lines, linesUsed, linesShown = {}, 0, 0
    local lnThick, lnColor, lnAlpha = {}, {}, {}
    local fastLine = nil
    local function seg(x1, y1, x2, y2, color, alpha, thick)
        linesUsed += 1
        local i = linesUsed
        local l = lines[i]
        if not l then
            l = Drawing.new("Line")
            l.ZIndex = 6
            lines[i] = l
            if fastLine == nil then
                fastLine = pcall(function() l:SetCoords(0, 0, 0, 0, false) end)
            end
        end
        if fastLine then
            l:SetCoords(x1, y1, x2, y2, true)
        else
            l.From, l.To, l.Visible = makeVec2(x1, y1), makeVec2(x2, y2), true
        end
        if lnThick[i] ~= thick then l.Thickness = thick; lnThick[i] = thick end
        if lnColor[i] ~= color then l.Color = color; lnColor[i] = color end
        if lnAlpha[i] ~= alpha then l.Transparency = alpha; lnAlpha[i] = alpha end
    end

    local dotsB, dotsBUsed, dotsBShown = {}, 0, 0
    local dotsF, dotsFUsed, dotsFShown = {}, 0, 0
    local function dot(x, y, radius, color, alpha)
        dotsBUsed += 1
        local b = dotsB[dotsBUsed]
        if not b then
            b = Drawing.new("Circle")
            b.Filled, b.NumSides, b.ZIndex = true, 14, 5
            dotsB[dotsBUsed] = b
        end
        b.Position, b.Radius, b.Color, b.Transparency, b.Visible = makeVec2(x, y), radius + 1, BLACK, 0.55 * alpha, true
        dotsFUsed += 1
        local f = dotsF[dotsFUsed]
        if not f then
            f = Drawing.new("Circle")
            f.Filled, f.NumSides, f.ZIndex = true, 14, 6
            dotsF[dotsFUsed] = f
        end
        f.Position, f.Radius, f.Color, f.Transparency, f.Visible = makeVec2(x, y), radius, color, alpha, true
    end

    local function cl(v) return v < -4000 and -4000 or (v > 8000 and 8000 or v) end
    local function proj(pos)
        local ok, x, y = pcall(render.world_to_screen, pos)
        if ok and number(x) and number(y) then return cl(x), cl(y) end
    end
    local function w2s(pos)
        local ok, x, y, on = pcall(render.world_to_screen, pos)
        if ok and on and number(x) and number(y) then return makeVec2(x, y) end
    end

    local function makeParams(list, extra)
        local params = RaycastParams.new()
        local l = list
        if extra then
            l = table.clone(list)
            l[#l + 1] = extra
        end
        pcall(function()
            params.FilterType = Enum.RaycastFilterType.Exclude
            params.FilterDescendantsInstances = l
        end)
        return params
    end

    local function getParams(extra)
        if extra then return makeParams(ignoreList, extra) end
        if not baseParams then baseParams = makeParams(ignoreList) end
        return baseParams
    end

    local function refreshIgnore(now)
        if now - ignoreAt < 1.5 then return end
        ignoreAt = now
        local list = {}
        for _, c in ipairs(Workspace:GetChildren()) do
            local name = c.Name
            if name == "Characters" or name == "gamesenseClipsCache" or name:sub(1, 7) == "gamesense" then
                list[#list + 1] = c
            elseif c:IsA("Folder") then
                local inner = c:FindFirstChild("gamesenseClipsCache")
                if inner then list[#list + 1] = inner end
            end
        end
        local same = #list == #ignoreList
        if same then
            for i = 1, #list do
                if list[i] ~= ignoreList[i] then same = false break end
            end
        end
        if not same then
            ignoreList = list
            baseParams = nil
        end
    end

    local function isClip(inst)
        return inst:GetAttribute("Clip") == true or string.find(string.lower(inst.Name), "clip", 1, true) ~= nil
    end

    local function castNoClip(pos, dir, params)
        local len = dir.Magnitude
        if len < 1e-4 then return nil end
        local unit = dir.Unit
        local start = pos
        for _ = 1, 4 do
            local r = Workspace:Raycast(start, unit * len, params)
            if not r then return nil end
            if not isClip(r.Instance) then return r end
            local skipped = (r.Position - start).Magnitude + 0.02
            if skipped >= len then return nil end
            start = r.Position + unit * 0.02
            len = len - skipped
        end
        return nil
    end

    local DRAG_K = math.clamp(1 - DRAG * DT, 0, 1)
    local function simulate(pos, vel, time, molly, ignore)
        local params = getParams(ignore)
        local points = {pos}
        local bounce = {}
        points.bounce = bounce
        local t = 0
        while t < time do
            t += DT
            vel = Vector3.new(vel.X * DRAG_K, (vel.Y - GRAVITY * DT) * DRAG_K, vel.Z * DRAG_K)
            local step = vel * DT
            local mag = step.Magnitude
            if mag < 0.0001 then break end
            local r = castNoClip(pos, step * (1 + RADIUS / mag), params)
            if r then
                local n = r.Normal
                if molly and n.Y >= 0.65 then
                    points[#points + 1] = r.Position
                    break
                end
                local dotv = vel:Dot(n)
                local stop = false
                if dotv < 0 then
                    vel = vel * 0.65 - n * (dotv * 1.1)
                    if n.Y >= 0.7 then
                        local sq = vel:Dot(vel)
                        if sq < 0.36 then
                            stop = true
                        elseif sq < 3.24 then
                            vel = (vel - n * vel:Dot(n)) * 0.3
                        end
                    end
                end
                pos = r.Position + n * RADIUS
                points[#points + 1] = pos
                bounce[#points] = true
                if stop and not molly then break end
            else
                pos = pos + step
                points[#points + 1] = pos
            end
        end
        return points, t
    end

    local function isNade(p)
        if not p:IsA("BasePart") then return false end
        if p:GetAttribute("IsGrenadeProjectile") == true then return true end
        local n = p.Name
        return string.find(n, "Grenade") ~= nil or n == "HE" or n == "Molotov" or n == "Flashbang" or n == "Smoke"
    end

    local function kindInfo(p)
        local kind = p:GetAttribute("WeaponId")
        if type(kind) ~= "string" or kind == "" then
            kind = string.gsub(p.Name, "Grenade", "")
            if kind == "" then kind = "Grenade" end
        end
        local lower = string.lower(kind)
        local molly = lower:find("molotov", 1, true) ~= nil or lower:find("incend", 1, true) ~= nil
        local harmful = molly or lower == "he" or lower:find("he", 1, true) == 1 or lower == "grenade"
            or lower:find("frag", 1, true) ~= nil
        return kind, molly, harmful
    end

    local function serverNow() return Workspace:GetServerTimeNow() end
    local function serverTime()
        local ok, t = pcall(serverNow)
        if ok and number(t) then return t end
        return globals.realtime()
    end

    local function register(p)
        local kind, molly, harmful = kindInfo(p)
        local fuse = molly and MOLLY_AIR or HE_FUSE
        local n = {kind = kind, molly = molly, harmful = harmful, fuse = fuse, spawn = serverTime(), trail = {p.Position}, pathIdx = 1}
        local st = p:GetAttribute("SpawnTime")
        if type(st) == "number" then n.spawn = st end
        local sp, iv = p:GetAttribute("SpawnPos"), p:GetAttribute("InitialVel")
        if typeof(sp) == "Vector3" and typeof(iv) == "Vector3" then
            local points, flight = simulate(sp, iv, fuse, molly, p)
            n.path = points
            if molly then n.fuse = flight end
        end
        return n
    end

    local CONTAINER_NAMES = {"Characters", "Grenades", "Projectiles", "Debris", "Effects", "Molotovs"}
    local contList, contAt = {Workspace}, -10
    local function containers(now)
        if now - contAt >= 0.5 then
            contAt = now
            local list = {Workspace}
            for _, name in ipairs(CONTAINER_NAMES) do
                local c = Workspace:FindFirstChild(name)
                if c then list[#list + 1] = c end
            end
            contList = list
        end
        return contList
    end

    local function scanNades(now)
        if now - scanAt >= SCAN_EVERY then
            scanAt = now
            local seen = {}
            for _, container in ipairs(containers(now)) do
                for _, p in ipairs(container:GetChildren()) do
                    if isNade(p) then
                        local n = nades[p]
                        if not n then
                            n = register(p)
                            nades[p] = n
                        end
                        seen[p] = true
                        n.part = p
                    end
                end
            end
            for p, n in pairs(nades) do
                if not seen[p] then
                    n.dead = n.dead or now
                    if now - n.dead > 1.5 then nades[p] = nil end
                end
            end
        end
        for p, n in pairs(nades) do
            if not n.dead and p.Parent then
                local pos = p.Position
                local trail = n.trail
                if (pos - trail[#trail]).Magnitude > TRAIL_STEP and #trail < TRAIL_MAX then trail[#trail + 1] = pos end
                n.pos = pos
            elseif not n.dead then
                n.dead = now
            end
        end
    end

    local selIdx, vx, vy, vd, vok = {}, {}, {}, {}, {}
    local function path2d(points, from, color, alpha, thick, stride, fade, marks)
        local n = #points
        if n - from < 1 or alpha <= 0.02 then return end
        local cam = Workspace.CurrentCamera
        if not cam then return end
        local cf = cam.CFrame
        local camPos, look = cf.Position, cf.LookVector
        local bounce = points.bounce

        local cnt, steps = 1, 0
        selIdx[1] = from
        for i = from + 1, n do
            steps += 1
            if i == n or steps >= stride or (bounce and bounce[i]) then
                cnt += 1
                selIdx[cnt] = i
                steps = 0
            end
        end

        for k = 1, cnt do
            local p = points[selIdx[k]]
            local d = (p - camPos):Dot(look) - NEAR
            vd[k] = d
            vok[k] = false
            if d >= 0 then
                local x, y = proj(p)
                if x then vx[k], vy[k], vok[k] = x, y, true end
            end
        end

        local fadeSegs = math.max(3, math.floor(cnt * 0.18))
        for k = 1, cnt - 1 do
            local da, db = vd[k], vd[k + 1]
            if da >= 0 or db >= 0 then
                local ax, ay, bx, by
                local okA, okB
                if da >= 0 then
                    ax, ay, okA = vx[k], vy[k], vok[k]
                else
                    ax, ay = proj(points[selIdx[k]]:Lerp(points[selIdx[k + 1]], da / (da - db)))
                    okA = ax ~= nil
                end
                if db >= 0 then
                    bx, by, okB = vx[k + 1], vy[k + 1], vok[k + 1]
                else
                    bx, by = proj(points[selIdx[k + 1]]:Lerp(points[selIdx[k]], db / (db - da)))
                    okB = bx ~= nil
                end
                if okA and okB then
                    local a = alpha
                    if fade then a = alpha * (0.3 + 0.7 * math.min(1, (k - 1) / fadeSegs)) end
                    seg(ax, ay, bx, by, color, a, thick)
                end
            end
        end

        if marks then
            local shown, last = 0, points[from]
            for k = 2, cnt - 1 do
                local i = selIdx[k]
                if bounce and bounce[i] and vok[k] then
                    local p = points[i]
                    if (p - last).Magnitude > 1.2 then
                        last = p
                        dot(vx[k], vy[k], 2.5, WHITE, 1)
                        shown += 1
                        if shown >= 6 then break end
                    end
                end
            end
            if vok[cnt] then dot(vx[cnt], vy[cnt], 3, WHITE, 1) end
        end
    end

    local function blastDamage(dist, armor)
        if dist >= 18.5 then return 0 end
        local d = 98 * math.exp(-((dist / 9.72) ^ 2))
        if (armor or 0) > 0 then d = d * 0.58 end
        return math.floor(math.max(0, d) + 0.5)
    end

    local function blastTargets(det, molly)
        local out = {}
        local okE, list = pcall(entity.get_enemies)
        if not okE or type(list) ~= "table" then return out end
        local params = getParams()
        for _, p in ipairs(list) do
            if entity.is_alive(p) then
                local okP, pos = pcall(entity.get_player_position, p)
                if okP and typeof(pos) == "Vector3" then
                    local dist = (pos - det).Magnitude
                    local head = entity.get_player_hitbox_position(p, "head") or (pos + Vector3.new(0, 2.5, 0))
                    if molly then
                        if dist <= 8 and math.abs(pos.Y - det.Y) <= 4.5 then
                            out[#out + 1] = {dmg = 0, head = head}
                        end
                    elseif dist < 18.5 then
                        local from, to = det + Vector3.new(0, 0.85, 0), pos + Vector3.new(0, 1, 0)
                        local delta = to - from
                        local hit = castNoClip(from, delta, params)
                        local blocked = hit and (hit.Position - from).Magnitude + 2.0 < delta.Magnitude
                        if not blocked then
                            local okA, armor = pcall(entity.get_player_armor, p)
                            local okH, hp = pcall(entity.get_player_health, p)
                            local dmg = blastDamage(dist, okA and number(armor) and armor or 0)
                            if dmg > 0 then
                                hp = okH and number(hp) and hp or 100
                                out[#out + 1] = {dmg = dmg, hp = hp, lethal = dmg >= hp, head = head}
                            end
                        end
                    end
                end
            end
        end
        return out
    end

    local function marker(land, targets, molly)
        if not markerOn:get() then return end
        local color = markerColor:get()
        render3d.ring(land, 1.15, 0.08, color, 0.1, true)
        if dmgOn:get() and targets and #targets > 0 then
            local text, tcol
            if molly then
                text, tcol = "x" .. #targets, color
            else
                local best, lethal = 0, false
                for _, t in ipairs(targets) do
                    if t.dmg > best then best = t.dmg end
                    if t.lethal then lethal = true end
                end
                if best > 0 then
                    text, tcol = lethal and "HK" or (best .. " dmg"), lethal and RED or color
                end
            end
            if text then
                local sp = w2s(land + Vector3.new(0, 3, 0))
                if sp then put(text, sp, tcol, 20, 0) end
            end
        end
    end

    local function enemyNumbers(targets, molly)
        if molly or not dmgOn:get() or not targets then return end
        for _, t in ipairs(targets) do
            local sp = w2s(t.head + Vector3.new(0, 1.4, 0))
            if sp then put(t.lethal and "HK" or ("-" .. t.dmg), sp, t.lethal and RED or GOOD, 14) end
        end
    end

    local function drawNades(now)
        local track, trail = trackOn:get(), trailOn:get()
        if not (track or trail) then
            if next(nades) then nades = {} end
            return
        end
        refreshIgnore(now)
        scanNades(now)
        if next(nades) == nil then return end
        local color, radius = colorPick:get(), radiusSlider:get()
        local width = flightWidth()
        local me = entity.get_local_player()
        local mine = me and entity.is_alive(me) and entity.get_player_position(me)
        for _, n in pairs(nades) do
            if trail then
                local alpha = 0
                if n.dead then alpha = math.clamp((now - n.dead) / 1.5, 0, 1) end
                path2d(n.trail, 1, color, 1 - alpha, width, 1, false, false)
            end
            if track and not n.dead and n.pos then
                local path = n.path
                local land = path and path[#path] or n.pos
                if path then
                    local idx, pos, last = n.pathIdx or 1, n.pos, #path - 1
                    while idx < last and (path[idx + 1] - pos).Magnitude <= (path[idx] - pos).Magnitude do idx += 1 end
                    n.pathIdx = idx
                    path2d(path, idx, WHITE, 0.7, width, 3, false, true)
                end
                local danger = n.harmful and mine and (mine - land).Magnitude <= radius
                render3d.ring(land, radius, 0.1, danger and RED or color, 0.2, true)
                if n.harmful and dmgOn:get() then
                    if now - (n.targetsAt or -10) > 0.1 then
                        n.targetsAt = now
                        n.targets = blastTargets(land, n.molly)
                    end
                else
                    n.targets = nil
                end
                marker(land, n.targets, n.molly)
                enemyNumbers(n.targets, n.molly)
                local sp = w2s(n.pos)
                if sp then
                    local left = math.max(0, n.fuse - (frameSrv - n.spawn))
                    put(string.format("%.1fs", left), makeVec2(sp.X, sp.Y - 22), color, 13)
                    if danger then put("DANGER", makeVec2(sp.X, sp.Y - 36), RED, 14) end
                end
            end
        end
    end

    local function sameVec(a, b) return a ~= nil and b ~= nil and (a - b).Magnitude < 0.002 end

    local function drawPreview(now)
        if not previewOn:get() then preview = nil return end
        local w = client.get_weapon and client.get_weapon()
        if not w then preview = nil return end
        local id = tostring(w.id or w.name or "")
        local molly = id == "Molotov"
        local harmful = molly or id == "HE" or id == "HE Grenade"
        if not (w.type == "Grenade" or harmful) then preview = nil return end

        refreshIgnore(now)
        local me = entity.get_local_player()
        local eye = me and entity.get_player_hitbox_position(me, "head")
        local cam = Workspace.CurrentCamera
        if not (eye and cam) then return end
        local look = cam.CFrame.LookVector
        local vel = entity.get_player_velocity(me) or Vector3.new(0, 0, 0)
        local powerKey = powerBox:get()

        local changed = not preview or not (sameVec(eye, pEye) and sameVec(look, pLook) and sameVec(vel, pVel))
            or powerKey ~= pPower or molly ~= pMolly
        if (changed and now - previewAt >= previewGap) or now - previewAt >= 0.25 then
            local flat = Vector3.new(look.X, 0, look.Z)
            if flat.Magnitude < 0.001 then return end
            flat = flat.Unit
            local deg = math.deg(math.asin(math.clamp(look.Y, -1, 1)))
            local a = math.rad(deg + (90 - math.abs(deg)) * (2 / 15))
            local dir = flat * math.cos(a) + Vector3.new(0, math.sin(a), 0)
            local v = vel
            if v.Magnitude > 35 then v = v.Unit * 35 end
            local power = POWER[powerKey] or 62
            local t0 = clock()
            preview = simulate(eye + dir * 1.25 + Vector3.new(0, -0.2, 0), dir * power + v * 1.25,
                molly and MOLLY_AIR or HE_FUSE, molly, nil)
            previewGap = (clock() - t0) > 0.0035 and (1 / 30) or 0
            previewAt, pEye, pLook, pVel, pPower, pMolly = now, eye, look, vel, powerKey, molly
            previewMolly = molly
        end
        if not preview then return end

        if harmful and dmgOn:get() then
            if now - targetsAt >= 0.1 then
                targetsAt = now
                previewTargets = blastTargets(preview[#preview], molly)
            end
        else
            previewTargets = nil
        end

        path2d(preview, 1, colorPick:get(), 1, heldWidth(), 2, true, true)
        marker(preview[#preview], previewTargets, previewMolly)
        enemyNumbers(previewTargets, previewMolly)
    end

    local function hideExtra(list, used, shown)
        for i = used + 1, shown do
            local item = list[i]
            if item then item.Visible = false end
        end
        return used
    end

    local lastError
    registerFeatureEvent("paint", function()
        textsUsed, linesUsed, dotsBUsed, dotsFUsed = 0, 0, 0, 0
        local now = globals.realtime()
        frameSrv = serverTime()
        local ok, err = pcall(function()
            drawNades(now)
            local alive = localAlive()
            if alive then drawPreview(now) else preview = nil end
        end)
        if not ok and err ~= lastError then warn("gamesense nade helper: " .. tostring(err)) end
        lastError = (not ok) and err or nil
        textsShown = hideExtra(texts, textsUsed, math.max(textsShown, textsUsed))
        linesShown = hideExtra(lines, linesUsed, math.max(linesShown, linesUsed))
        dotsBShown = hideExtra(dotsB, dotsBUsed, math.max(dotsBShown, dotsBUsed))
        dotsFShown = hideExtra(dotsF, dotsFUsed, math.max(dotsFShown, dotsFUsed))
    end)

    local function reset()
        nades, preview, previewTargets = {}, nil, nil
        pEye, pLook, pVel = nil, nil, nil
        for _, t in ipairs(texts) do t.Visible = false end
        for _, l in ipairs(lines) do l.Visible = false end
        for _, c in ipairs(dotsB) do c.Visible = false end
        for _, c in ipairs(dotsF) do c.Visible = false end
        textsShown, linesShown, dotsBShown, dotsFShown = 0, 0, 0, 0
    end
    registerFeatureEvent("round_start", reset)
    registerCleanup(function()
        reset()
        for _, t in ipairs(texts) do pcall(function() t:Remove() end) end
        for _, l in ipairs(lines) do pcall(function() l:Remove() end) end
        for _, c in ipairs(dotsB) do pcall(function() c:Remove() end) end
        for _, c in ipairs(dotsF) do pcall(function() c:Remove() end) end
        texts, lines, dotsB, dotsF = {}, {}, {}, {}
        lnThick, lnColor, lnAlpha = {}, {}, {}
    end)
end)

loadFeature("Shot visuals", function()
    local tracer = reg("bullet_tracer", secVis:new_toggle("Bullet tracer", true))
    local tracerColor = reg("bullet_tracer_color", secVis:new_colorpicker("Bullet tracer color", Color3.fromRGB(255, 139, 165)))
    local tracerTime = reg("bullet_tracer_time", secVis:new_slider("Bullet tracer duration", 0.3, 4, 1.2, 1, "s"))
    local chams = reg("kill_chams", secVis:new_toggle("Kill chams", true))
    local chamsColor = reg("kill_chams_color", secVis:new_colorpicker("Kill chams color", Color3.fromRGB(146, 228, 213)))
    local chamsTime = reg("kill_chams_time", secVis:new_slider("Kill chams duration", 0.3, 3, 1.1, 1, "s"))
    local centerMarker = reg("hitmarker_2d", secVis:new_toggle("Hitmarker", true))
    local worldMarker = reg("hitmarker_3d", secVis:new_toggle("Damage indicator", true))
    local markerColor = reg("hitmarker_color", secVis:new_colorpicker("Hitmarker color", Color3.fromRGB(255, 255, 255)))
    local hitSound = reg("goon_hit_sound", secVis:new_toggle("Hit sound ping", true))
    local traces, snapshots, ghosts, lastKill = {}, {}, {}, {}
    local aimPoints, markers = {}, {}
    local centerHit
    local markerLines, markerPool, markerDrawings = {}, {}, {}
    local centerShown, worldShown = false, 0
    local headColor, killColor = Color3.fromRGB(255, 215, 70), Color3.fromRGB(255, 75, 95)
    local corners = {{-1, -1}, {1, -1}, {-1, 1}, {1, 1}}
    local centerLifetime, worldLifetime = 0.42, 1.3
    local fadeSteps = 24
    local beamFade = {}
    for i = 0, fadeSteps do
        local visibility = 1 - i / fadeSteps
        beamFade[i] = {core = NumberSequence.new(1 - visibility * 0.92),
            halo = NumberSequence.new(1 - visibility * 0.32)}
    end

    local function playHitSound(head, kill)
        if not hitSound:get() then return end
        pcall(function()
            local s = Instance.new("Sound")
            s.SoundId = kill and "rbxassetid://9118823101" or (head and "rbxassetid://9118822728" or "rbxassetid://9118822460")
            s.Volume = 0.55
            s.Parent = Workspace
            s:Play()
            game:GetService("Debris"):AddItem(s, 1.5)
        end)
    end

    local function markerDrawing(kind, size)
        local item = Drawing.new(kind)
        item.Visible = false
        if kind == "Line" then item.Thickness = size
        else item.Size, item.Center, item.Outline, item.Font = size, true, true, 0 end
        markerDrawings[#markerDrawings + 1] = item
        return item
    end
    registerCleanup(function()
        for _, item in ipairs(markerDrawings) do pcall(item.Remove, item) end
    end)
    local markerShadow = {}
    for i = 1, 4 do
        markerShadow[i] = markerDrawing("Line", 3.6)
        markerShadow[i].ZIndex = 1
        markerLines[i] = markerDrawing("Line", 1.5)
        markerLines[i].ZIndex = 2
    end
    for i = 1, 8 do markerPool[i] = {markerDrawing("Text", 17)} end

    local function lineAt(line, x0, y0, x1, y1, color, alpha)
        line.From, line.To = makeVec2(x0, y0), makeVec2(x1, y1)
        line.Color, line.Transparency, line.Visible = color, alpha, true
    end

    local function hitColor(hit)
        return hit.kill and killColor or (hit.head and headColor or markerColor:get())
    end

    local function hideWorld(first)
        for i = first, worldShown do
            for _, item in ipairs(markerPool[i]) do item.Visible = false end
        end
    end

    local function hideCenter()
        if not centerShown then return end
        for _, line in ipairs(markerLines) do line.Visible = false end
        for _, line in ipairs(markerShadow) do line.Visible = false end
        centerShown = false
    end

    registerFeatureEvent("paint", function()
        if not centerHit and #markers == 0 and not centerShown and worldShown == 0 then return end
        local now = globals.realtime()
        if centerHit and centerMarker:get() and now - centerHit.at < centerLifetime then
            local w, h = getScreenSize()
            local x, y = w * 0.5, h * 0.5
            local color, alpha = hitColor(centerHit), 1 - (now - centerHit.at) / centerLifetime
            for i, corner in ipairs(corners) do
                local dx, dy = corner[1], corner[2]
                lineAt(markerShadow[i], x + 9 * dx, y + 9 * dy, x + 4 * dx, y + 4 * dy, Color3.new(0, 0, 0), alpha * 0.55)
                lineAt(markerLines[i], x + 9 * dx, y + 9 * dy, x + 4 * dx, y + 4 * dy, color, alpha)
            end
            centerShown = true
        else
            centerHit = nil
            hideCenter()
        end
        local shown = 0
        if worldMarker:get() then
            for i = #markers, 1, -1 do
                if now - markers[i].at >= worldLifetime then table.remove(markers, i) end
            end
            for _, hit in ipairs(markers) do
                local age = (now - hit.at) / worldLifetime
                local x, y, visible = render.world_to_screen(hit.point)
                if visible then
                    shown = shown + 1
                    local text = markerPool[shown][1]
                    local alpha = age < 0.5 and 1 or 1 - (age - 0.5) / 0.5
                    text.Size = 17 + (age < 0.1 and (1 - age / 0.1) * 5 or 0)
                    text.Position, text.Text = makeVec2(x + hit.jx, y - 8 - age * 38), hit.label
                    text.Color, text.Transparency, text.Visible = hitColor(hit), alpha, true
                end
            end
        elseif #markers > 0 then
            markers = {}
        end
        hideWorld(shown + 1)
        worldShown = shown
    end)
    local lastTrace
    local players = game:GetService("Players")
    local ammoWeapon, previousAmmo, nextAmmo = nil, nil, 0
    local shotParams = RaycastParams.new()
    shotParams.FilterType = Enum.RaycastFilterType.Exclude
    local boxes = {
        {"head", Vector3.new(1.2, 1.2, 1.2)}, {"chest", Vector3.new(2, 1.3, 1)},
        {"pelvis", Vector3.new(2, 0.8, 1)}, {"left_arm", Vector3.new(0.9, 1.8, 0.9)},
        {"right_arm", Vector3.new(0.9, 1.8, 0.9)}, {"left_leg", Vector3.new(0.9, 1.8, 0.9)},
        {"right_leg", Vector3.new(0.9, 1.8, 0.9)},
    }
    local function read(method, ...)
        if type(method) ~= "function" then return nil end
        local ok, value = pcall(method, ...)
        if ok then return value end
    end

    local function resolve(target, player)
        if typeof(player) == "Instance" and player:IsA("Player") then return player end
        if typeof(target) == "Instance" and target:IsA("Player") then return target end
        if target == nil then return nil end
        local resolved = read(entity.get_player, target)
        if typeof(resolved) == "Instance" and resolved:IsA("Player") then return resolved end
        local name = read(entity.get_player_name, target)
        if type(name) == "string" and name ~= "" then
            local byName = players:FindFirstChild(name)
            if byName and byName:IsA("Player") then return byName end
        end
        if number(target) then return read(players.GetPlayerByUserId, players, target) end
    end

    local function capture(target, player)
        local parts = {}
        local model = player and player.Character
        if model then
            for _, part in ipairs(model:GetChildren()) do
                if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" and part.Transparency < 1 then
                    parts[#parts + 1] = {frame = part.CFrame, size = part.Size}
                    if #parts == 20 then break end
                end
            end
        end
        if #parts == 0 then
            local subject = player or target
            if subject ~= nil then
                for _, box in ipairs(boxes) do
                    local point = read(entity.get_player_hitbox_position, subject, box[1])
                    if typeof(point) == "Vector3" then
                        parts[#parts + 1] = {frame = CFrame.new(point), size = box[2]}
                    end
                end
            end
        end
        return #parts > 0 and parts or nil
    end

    local function shapeTrace(entry, point)
        local delta = point - entry.origin
        if delta.Magnitude < 0.25 then return false end
        entry.tip.Position = delta.Unit * math.min(delta.Magnitude, 2048)
        return true
    end

    local function makeBeam(start, tip, width, color, transparency)
        local beam = Instance.new("Beam")
        beam.FaceCamera, beam.Segments = true, 1
        beam.LightInfluence, beam.LightEmission = 0, 1
        beam.Width0, beam.Width1 = width, width
        beam.Color, beam.Transparency = ColorSequence.new(color), transparency
        beam.Attachment0, beam.Attachment1 = start, tip
        beam.Parent = start
        return beam
    end

    local function addTrace(point, now, kind, shotId)
        local origin = read(client.eye_position)
        local camera = Workspace.CurrentCamera
        if typeof(origin) ~= "Vector3" and camera then origin = camera.CFrame.Position end
        if typeof(point) ~= "Vector3" or typeof(origin) ~= "Vector3" then return nil end
        local delta = point - origin
        if delta.Magnitude < 0.6 then return nil end
        local from = origin + delta.Unit * math.min(1.15, delta.Magnitude * 0.3)
        if camera and delta.Magnitude > 3 then
            from = from + camera.CFrame.RightVector * 0.14 - camera.CFrame.UpVector * 0.16
        end
        local part = Instance.new("Part")
        part.Name, part.Transparency, part.CastShadow = "gamesenseBeam", 1, false
        part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery = true, false, false, false
        part.Size, part.CFrame = Vector3.new(0.1, 0.1, 0.1), CFrame.new(from)
        local start, tip = Instance.new("Attachment", part), Instance.new("Attachment", part)
        local entry = {origin = from, at = now, duration = tracerTime:get(), part = part, tip = tip,
            kind = kind, shotId = shotId, fade = 0}
        if not shapeTrace(entry, point) then part:Destroy(); return nil end
        local color = tracerColor:get()
        entry.halo = makeBeam(start, tip, 0.075, color, beamFade[0].halo)
        entry.core = makeBeam(start, tip, 0.019, color:Lerp(Color3.new(1, 1, 1), 0.42), beamFade[0].core)
        part.Parent = Workspace
        traces[#traces + 1] = entry
        if #traces > 20 then table.remove(traces, 1).part:Destroy() end
        lastTrace = entry
        return entry
    end

    local function makeGhost(target, player, now, shotId)
        if not chams:get() then return end
        local victim = resolve(target, player)
        local key = victim or target
        if key == nil or (lastKill[key] and now - lastKill[key] < 0.25) then return end
        local snap = shotId ~= nil and snapshots["shot:" .. tostring(shotId)] or snapshots[key] or snapshots[target]
        local parts = (snap and now - snap.at < 2 and snap.parts) or capture(target, victim)
        if not parts then return end
        lastKill[key] = now
        local model = Instance.new("Model")
        model.Name = "gamesenseEcho"
        local color = chamsColor:get()
        local pieces = {}
        for _, saved in ipairs(parts) do
            local piece = Instance.new("Part", model)
            piece.Size, piece.CFrame, piece.Color = saved.size, saved.frame, color
            piece.Anchored, piece.CanCollide, piece.CanTouch, piece.CanQuery = true, false, false, false
            piece.CastShadow, piece.Material, piece.Transparency = false, Enum.Material.Neon, 0.60
            pieces[#pieces + 1] = piece
        end
        local outline = Instance.new("Highlight", model)
        outline.Adornee, outline.DepthMode = model, Enum.HighlightDepthMode.Occluded
        outline.FillColor, outline.OutlineColor = color, color
        outline.FillTransparency, outline.OutlineTransparency = 0.48, 0.12
        model.Parent = Workspace
        ghosts[#ghosts + 1] = {model = model, outline = outline, pieces = pieces, at = now, duration = chamsTime:get()}
        if #ghosts > 6 then table.remove(ghosts, 1).model:Destroy() end
    end

    registerFeatureEvent("aim_fire", function(event)
        if type(event) ~= "table" then return end
        local now = globals.realtime()
        local player = resolve(event.target, event.player)
        local traceOn, worldOn = tracer:get(), worldMarker:get()
        if traceOn or worldOn then
            local point = event.point
            if typeof(point) ~= "Vector3" then
                point = read(entity.get_player_hitbox_position, player or event.target, event.hitbox or "head")
            end
            if worldOn and event.id ~= nil and typeof(point) == "Vector3" then
                aimPoints[tostring(event.id)] = {point = point, at = now}
            end
            if traceOn and typeof(point) == "Vector3" then
                local entry
                if lastTrace and lastTrace.kind == "ammo" and now - lastTrace.at <= 0.075 then
                    if not lastTrace.confirmed then shapeTrace(lastTrace, point) end
                    lastTrace.kind, lastTrace.shotId = "aim", event.id
                    entry = lastTrace
                else
                    entry = addTrace(point, now, "aim", event.id)
                end
                if entry and ammoWeapon and weapon then
                    local ammo = read(weapon.get_ammo)
                    if number(ammo) then previousAmmo = ammo end
                end
            end
        end
        if chams:get() then
            local parts = capture(event.target, player)
            if parts then
                local entry = {parts = parts, at = now}
                if player then snapshots[player] = entry end
                if event.target ~= nil then snapshots[event.target] = entry end
                if event.id ~= nil then snapshots["shot:" .. tostring(event.id)] = entry end
            end
        end
    end)
    registerFeatureEvent("bullet_impact", function(event)
        if not tracer:get() or type(event) ~= "table" then return end
        local shooter = event.shooter or event.player or event.userid or event.attacker
        local localPlayer = read(entity.get_local_player)
        local slot = localPlayer ~= nil and read(entity.get_player_slot, localPlayer)
        if shooter == nil or (shooter ~= localPlayer and shooter ~= LocalPlayer and shooter ~= slot
            and shooter ~= LocalPlayer.UserId) then return end
        local point = event.position
        if typeof(point) ~= "Vector3" and number(event.x) and number(event.y) and number(event.z) then
            point = Vector3.new(event.x, event.y, event.z)
        end
        if typeof(point) ~= "Vector3" then return end
        local now = globals.realtime()
        local entry
        local id = event.shot_id
        if id ~= nil then
            for i = #traces, 1, -1 do
                local candidate = traces[i]
                if candidate.shotId ~= nil and tostring(candidate.shotId) == tostring(id) then
                    if candidate.confirmed then return end
                    entry = candidate
                    break
                end
            end
        end
        if not entry and lastTrace and not lastTrace.confirmed and now - lastTrace.at <= 0.14 then
            if id == nil or lastTrace.shotId == nil then entry = lastTrace end
        end
        if entry then
            entry.shotId = entry.shotId or id
            entry.confirmed = shapeTrace(entry, point)
        else
            entry = addTrace(point, now, "impact", id)
            if entry then entry.confirmed = true end
        end
    end)
    registerFeatureEvent("aim_hit", function(event)
        if type(event) ~= "table" then return end
        local now = globals.realtime()
        local head = type(event.hitbox) == "string" and event.hitbox:lower() == "head"
        local kill = event.health_remaining == 0
        playHitSound(head, kill)
        if centerMarker:get() then centerHit = {at = now, head = head, kill = kill} end
        local key = event.id ~= nil and tostring(event.id)
        local saved = key and aimPoints[key]
        if key then aimPoints[key] = nil end
        if worldMarker:get() then
            local point = event.point
            if typeof(point) ~= "Vector3" then point = saved and now - saved.at < 2 and saved.point end
            if typeof(point) ~= "Vector3" then
                point = read(entity.get_player_hitbox_position, event.player or event.target, event.hitbox or "head")
            end
            if typeof(point) == "Vector3" then
                markers[#markers + 1] = {at = now, head = head, kill = kill, point = point,
                    jx = math.random(-12, 12),
                    label = tostring(math.floor((tonumber(event.damage) or 0) + 0.5))}
                if #markers > #markerPool then table.remove(markers, 1) end
            end
        end
        if kill then makeGhost(event.target, event.player, now, event.id) end
    end)
    registerFeatureEvent("player_death", function(event)
        if type(event) ~= "table" or event.attacker == nil or event.victim == nil then return end
        local localPlayer = read(entity.get_local_player)
        local slot = localPlayer ~= nil and read(entity.get_player_slot, localPlayer)
        local attacker = event.attacker
        if attacker == localPlayer or attacker == LocalPlayer or attacker == slot or attacker == LocalPlayer.UserId then
            if event.victim ~= localPlayer and event.victim ~= slot and event.victim ~= LocalPlayer then
                makeGhost(event.victim, event.victim_player, globals.realtime())
            end
        end
    end)
    local function checkAmmo(now)
        if not tracer:get() or not weapon then ammoWeapon, previousAmmo = nil, nil; return end
        if now < nextAmmo then return end
        nextAmmo = now + 0.03
        if not localAlive() then ammoWeapon, previousAmmo = nil, nil; return end
        local active = read(weapon.get_active)
        local id = type(active) == "table" and (active.id or active.name)
        local ammo = read(weapon.get_ammo)
        if id and id == ammoWeapon and number(ammo) and number(previousAmmo) and ammo < previousAmmo
            and not read(weapon.is_reloading) and (not lastTrace or now - lastTrace.at > 0.08) then
            local camera = Workspace.CurrentCamera
            if camera then
                local origin = read(client.eye_position)
                if typeof(origin) ~= "Vector3" then origin = camera.CFrame.Position end
                shotParams.FilterDescendantsInstances = LocalPlayer.Character and {LocalPlayer.Character} or {}
                local direction = camera.CFrame.LookVector * 300
                local hit = Workspace:Raycast(origin, direction, shotParams)
                addTrace(hit and hit.Position or origin + direction, now, "ammo")
            end
        end
        ammoWeapon, previousAmmo = id, ammo
    end

    local function updateEffects(now)
        checkAmmo(now)
        for i = #traces, 1, -1 do
            local entry = traces[i]
            local age = (now - entry.at) / entry.duration
            if age >= 1 or not tracer:get() then
                entry.part:Destroy()
                if lastTrace == entry then lastTrace = nil end
                table.remove(traces, i)
            else
                local step = math.floor(math.clamp((age - 0.25) / 0.75, 0, 1) * fadeSteps)
                if step ~= entry.fade then
                    entry.fade = step
                    entry.core.Transparency, entry.halo.Transparency = beamFade[step].core, beamFade[step].halo
                end
            end
        end
        for i = #ghosts, 1, -1 do
            local entry = ghosts[i]
            local age = (now - entry.at) / entry.duration
            if age >= 1 or not chams:get() then
                entry.model:Destroy()
                table.remove(ghosts, i)
            else
                entry.outline.FillTransparency = 0.48 + age * 0.52
                entry.outline.OutlineTransparency = 0.12 + age * 0.88
                for _, piece in ipairs(entry.pieces) do piece.Transparency = 0.60 + age * 0.40 end
            end
        end
    end
    local nextPrune = 0
    local pruning = RunService.Heartbeat:Connect(function()
        local now = globals.realtime()
        updateEffects(now)
        if now < nextPrune then return end
        nextPrune = now + 1
        for key, entry in pairs(snapshots) do if now - entry.at >= 2 then snapshots[key] = nil end end
        for key, entry in pairs(aimPoints) do if now - entry.at >= 2 then aimPoints[key] = nil end end
        for key, at in pairs(lastKill) do if now - at > 1 then lastKill[key] = nil end end
    end)
    local function clear()
        for _, entry in ipairs(ghosts) do entry.model:Destroy() end
        for _, entry in ipairs(traces) do entry.part:Destroy() end
        traces, snapshots, ghosts, lastKill, lastTrace = {}, {}, {}, {}, nil
        aimPoints, markers, centerHit = {}, {}, nil
        hideCenter()
        hideWorld(1)
        worldShown = 0
        ammoWeapon, previousAmmo, nextAmmo = nil, nil, 0
    end
    registerFeatureEvent("round_start", clear)
    registerCleanup(function() pruning:Disconnect(); clear() end)
end)

loadFeature("Movement Suite v3", function()
    local autoPeek = reg("goon_auto_peek", secMovement:new_toggle("Auto-peek return assist", false))
    local peekRadius = reg("goon_peek_radius", secMovement:new_slider("Peek return threshold", 2, 18, 8, 0, " st"))
    local jumpBug = reg("goon_jumpbug_assist", secMovement:new_toggle("Jumpbug fall-dampener", true))
    local velHud = reg("goon_vel_hud", secMovement:new_toggle("Velocity & stamina HUD", true))
    local velY = reg("goon_vel_y", secMovement:new_slider("Velocity HUD Y offset", 40, 600, 140, 0, "px"))

    local anchorPos = nil
    local returning = false
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 3)

    local velGui = Instance.new("ScreenGui")
    velGui.Name, velGui.IgnoreGuiInset, velGui.ResetOnSpawn, velGui.DisplayOrder = "gamesenseVelHud", true, false, 174
    velGui.Parent = playerGui

    local velLabel = Instance.new("TextLabel", velGui)
    velLabel.BackgroundTransparency, velLabel.BorderSizePixel = 1, 0
    velLabel.AnchorPoint = Vector2.new(0.5, 0)
    velLabel.Position = UDim2.new(0.5, 0, 0, velY:get())
    velLabel.Size = UDim2.fromOffset(320, 32)
    velLabel.Font = Enum.Font.GothamBold
    velLabel.TextSize = 16
    velLabel.TextColor3 = Color3.fromRGB(235, 245, 255)
    velLabel.TextStrokeColor3, velLabel.TextStrokeTransparency = Color3.new(0, 0, 0), 0.35
    velLabel.Visible = false

    local conn = RunService.Heartbeat:Connect(function()
        local alive = localAlive()
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if not alive or not hum or not root then
            velLabel.Visible = false
            anchorPos, returning = nil, false
            return
        end

        local vel = root.AssemblyLinearVelocity
        local horiz = Vector3.new(vel.X, 0, vel.Z)
        local speed = math.floor(horiz.Magnitude + 0.5)

        if velHud:get() then
            velLabel.Position = UDim2.new(0.5, 0, 0, velY:get())
            velLabel.Text = string.format("%d st/s  |  air %.1f", speed, math.abs(vel.Y))
            velLabel.TextColor3 = speed > 45 and Color3.fromRGB(140, 255, 160) or Color3.fromRGB(235, 245, 255)
            velLabel.Visible = true
        else
            velLabel.Visible = false
        end

        if jumpBug:get() and vel.Y < -52 then
            local ray = Workspace:Raycast(root.Position, Vector3.new(0, -8, 0))
            if ray then
                root.AssemblyLinearVelocity = Vector3.new(vel.X, math.max(vel.Y, -24), vel.Z)
            end
        end

        if autoPeek:get() then
            local firing = false
            if rage and type(rage.is_firing) == "function" then
                local ok, f = pcall(rage.is_firing)
                firing = ok and f == true
            end
            if firing and not anchorPos then
                anchorPos = root.Position
                returning = false
            elseif anchorPos and not firing then
                returning = true
            end
            if returning and anchorPos then
                local delta = anchorPos - root.Position
                local flat = Vector3.new(delta.X, 0, delta.Z)
                if flat.Magnitude > 1.2 and flat.Magnitude < peekRadius:get() * 3 then
                    root.AssemblyLinearVelocity = flat.Unit * math.min(34, flat.Magnitude * 5) + Vector3.new(0, vel.Y, 0)
                else
                    anchorPos, returning = nil, false
                end
            end
        else
            anchorPos, returning = nil, false
        end
    end)

    registerCleanup(function()
        conn:Disconnect()
        pcall(function() velGui:Destroy() end)
    end)
end)

loadFeature("Rage Extensions v3", function()
    local dormantHelper = reg("goon_dormant_helper", secRage:new_toggle("Dormant target scanner", true))
    local priorityMode = reg("goon_target_prio", secRage:new_combobox("Target priority", {
        "FOV + AimSlot",
        "Lowest HP",
        "Closest Distance",
    }, "FOV + AimSlot"))
    local autoWallBoost = reg("goon_autowall_boost", secRage:new_toggle("Lethal body-aim override", true))
    local lethalThresh = reg("goon_lethal_thresh", secRage:new_slider("Lethal HP cutoff", 15, 85, 52, 0, " hp"))

    local nextTick = 0
    local conn = RunService.Heartbeat:Connect(function()
        local now = globals.realtime()
        if now < nextTick then return end
        nextTick = now + 0.12

        local alive, me = localAlive()
        if not alive or not plist or type(plist.set) ~= "function" then return end

        local myPos = entity.get_player_position(me)
        if not myPos then return end

        local bestSlot, bestScore = nil, math.huge
        for _, enemy in ipairs(entity.get_enemies()) do
            if entity.is_alive(enemy) then
                local slot = (entity.get_player_slot and entity.get_player_slot(enemy)) or nil
                local pos = entity.get_player_position(enemy)
                local hp = (entity.get_player_health and entity.get_player_health(enemy)) or 100
                if slot and pos then
                    if autoWallBoost:get() and hp <= lethalThresh:get() then
                        pcall(plist.set, slot, "Override prefer body aim", "Force")
                    end
                    local mode = priorityMode:get()
                    local score = (pos - myPos).Magnitude
                    if mode == "Lowest HP" then
                        score = hp
                    elseif mode == "Closest Distance" then
                        score = (pos - myPos).Magnitude
                    end
                    if score < bestScore then
                        bestScore = score
                        bestSlot = slot
                    end
                end
            end
        end

        if dormantHelper:get() and bestSlot and rage and type(rage.set_target_override) == "function" then
            pcall(rage.set_target_override, bestSlot)
        end
    end)

    registerCleanup(function() conn:Disconnect() end)
end)

loadFeature("Anti-Aim Extensions v3", function()
    local legBreaker = reg("goon_leg_breaker", secAAExtra:new_toggle("Slide / leg breaker", true))
    local onShotFlip = reg("goon_onshot_flip", secAAExtra:new_toggle("Yaw flip on shot fire", true))
    local aaStatusHud = reg("goon_aa_status", secAAExtra:new_toggle("AA state badge", true))

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 3)
    local badgeGui = Instance.new("ScreenGui")
    badgeGui.Name, badgeGui.IgnoreGuiInset, badgeGui.ResetOnSpawn, badgeGui.DisplayOrder = "gamesenseBadge", true, false, 175
    badgeGui.Parent = playerGui

    local badge = Instance.new("TextLabel", badgeGui)
    badge.BackgroundColor3, badge.BackgroundTransparency = Color3.fromRGB(12, 14, 22), 0.25
    badge.BorderSizePixel = 0
    badge.Position = UDim2.new(0, 14, 0, 42)
    badge.Size = UDim2.fromOffset(210, 22)
    badge.Font = Enum.Font.GothamBold
    badge.TextSize = 12
    badge.TextColor3 = Color3.fromRGB(160, 210, 255)
    badge.Visible = false
    Instance.new("UICorner", badge).CornerRadius = UDim.new(0, 5)

    registerFeatureEvent("aim_fire", function()
        if not onShotFlip:get() or not aa then return end
        if type(aa.override_inverter) == "function" then
            pcall(aa.override_inverter, math.random() > 0.5)
        end
    end)

    local conn = RunService.Heartbeat:Connect(function()
        local alive = localAlive()
        if not alive or not aaStatusHud:get() then
            badge.Visible = false
            return
        end
        if legBreaker:get() and aa and type(aa.override_leg_movement) == "function" then
            pcall(aa.override_leg_movement, "Slide")
        end
        local manual = (aa and type(aa.get_manual) == "function" and aa.get_manual()) or "AUTO"
        badge.Text = string.format("AA: %s | LEG: %s", tostring(manual):upper(), legBreaker:get() and "SLIDE" or "NORM")
        badge.Visible = true
    end)

    registerCleanup(function()
        conn:Disconnect()
        pcall(function() badgeGui:Destroy() end)
    end)
end)

loadFeature("Visuals Extensions v3", function()
    local killBanner = reg("goon_kill_banner", secVis:new_toggle("Killstreak banner", true))
    local radarBlips = reg("goon_radar_blips", secVis:new_toggle("Mini radar overlay", true))
    local radarSize = reg("goon_radar_size", secVis:new_slider("Radar size", 90, 220, 140, 0, "px"))
    local radarRange = reg("goon_radar_range", secVis:new_slider("Radar range", 40, 260, 140, 0, " st"))

    local kills = 0
    local bannerUntil = 0
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 3)

    local overlayGui = Instance.new("ScreenGui")
    overlayGui.Name, overlayGui.IgnoreGuiInset, overlayGui.ResetOnSpawn, overlayGui.DisplayOrder = "gamesenseRadar", true, false, 176
    overlayGui.Parent = playerGui

    local banner = Instance.new("TextLabel", overlayGui)
    banner.AnchorPoint = Vector2.new(0.5, 0)
    banner.Position = UDim2.new(0.5, 0, 0, 82)
    banner.Size = UDim2.fromOffset(260, 30)
    banner.BackgroundColor3, banner.BackgroundTransparency = Color3.fromRGB(20, 10, 16), 0.2
    banner.Font = Enum.Font.GothamBold
    banner.TextSize = 15
    banner.TextColor3 = Color3.fromRGB(255, 210, 90)
    banner.Visible = false
    Instance.new("UICorner", banner).CornerRadius = UDim.new(0, 6)

    local radarFrame = Instance.new("Frame", overlayGui)
    radarFrame.Position = UDim2.new(0, 14, 0, 74)
    radarFrame.Size = UDim2.fromOffset(radarSize:get(), radarSize:get())
    radarFrame.BackgroundColor3, radarFrame.BackgroundTransparency = Color3.fromRGB(8, 10, 16), 0.35
    radarFrame.BorderSizePixel = 0
    radarFrame.Visible = false
    Instance.new("UICorner", radarFrame).CornerRadius = UDim.new(1, 0)
    local rStroke = Instance.new("UIStroke", radarFrame)
    rStroke.Color, rStroke.Thickness, rStroke.Transparency = Color3.fromRGB(120, 170, 255), 1.5, 0.35

    local blipPool = {}
    for i = 1, 16 do
        local dot = Instance.new("Frame", radarFrame)
        dot.AnchorPoint = Vector2.new(0.5, 0.5)
        dot.Size = UDim2.fromOffset(7, 7)
        dot.BackgroundColor3 = Color3.fromRGB(255, 75, 95)
        dot.BorderSizePixel = 0
        dot.Visible = false
        Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)
        blipPool[i] = dot
    end

    registerFeatureEvent("player_death", function(e)
        if not e or not killBanner:get() then return end
        local lp = entity.get_local_player and entity.get_local_player()
        if e.attacker == lp or e.attacker == LocalPlayer then
            kills = kills + 1
            bannerUntil = globals.realtime() + 2.6
            banner.Text = string.format("STREAK #%d  |  gamesense.CORE", kills)
        end
    end)
    registerFeatureEvent("round_start", function() kills = 0; bannerUntil = 0 end)

    local nextRadar = 0
    local conn = RunService.Heartbeat:Connect(function()
        local now = globals.realtime()
        banner.Visible = killBanner:get() and now < bannerUntil

        if not radarBlips:get() or not localAlive() then
            radarFrame.Visible = false
            return
        end
        if now < nextRadar then return end
        nextRadar = now + 0.08

        local sz = radarSize:get()
        radarFrame.Size = UDim2.fromOffset(sz, sz)
        radarFrame.Visible = true

        local cam = Workspace.CurrentCamera
        local me = entity.get_local_player()
        local myPos = me and entity.get_player_position(me)
        if not cam or not myPos then return end

        local _, yaw, _ = cam.CFrame:ToEulerAnglesYXZ()
        local range = math.max(20, radarRange:get())
        local half = sz * 0.5
        local idx = 0

        for _, enemy in ipairs(entity.get_enemies()) do
            if entity.is_alive(enemy) and idx < #blipPool then
                local pos = entity.get_player_position(enemy)
                if pos then
                    local rel = pos - myPos
                    local dist = math.sqrt(rel.X * rel.X + rel.Z * rel.Z)
                    if dist <= range then
                        idx = idx + 1
                        local angleRel = math.atan2(rel.X, -rel.Z) - yaw
                        local r = math.min(half - 8, (dist / range) * (half - 8))
                        local bx = half + math.sin(angleRel) * r
                        local by = half - math.cos(angleRel) * r
                        local dot = blipPool[idx]
                        dot.Position = UDim2.fromOffset(bx, by)
                        dot.Visible = true
                    end
                end
            end
        end
        for i = idx + 1, #blipPool do blipPool[i].Visible = false end
    end)

    registerCleanup(function()
        conn:Disconnect()
        pcall(function() overlayGui:Destroy() end)
    end)
end)

loadFeature("Smart Body Cuck & Wallbang Check v6", function()
    local bcEnable = reg("goon_body_cuck_enable", secAA:new_toggle("Smart Body Cuck", true))
    local bcMode = reg("goon_body_cuck_mode", secAA:new_combobox("Body Cuck Mode", {
        "Adaptive",
        "Peek-Aware",
        "Anti-Resolver",
        "Aggressive",
        "Desync-Breaker",
    }, "Desync-Breaker"))
    local bcMaxLean = reg("goon_body_cuck_lean", secAA:new_slider("Body Cuck Lean", 15, 86, 82, 0, "°"))
    local bcPeekFlip = reg("goon_body_cuck_flip", secAA:new_toggle("Flip on enemy peek", true))
    local bcAntiAimbot = reg("goon_body_cuck_antibot", secAA:new_toggle("Threat-weighted micro-desync", true))

    local wbEnable = reg("goon_wallbang_check_enable", secRage:new_toggle("Smart Wallbang Check", true))
    local wbMinDmg = reg("goon_wallbang_min_dmg", secRage:new_slider("Wallbang min damage", 10, 100, 28, 0, " dmg"))
    local wbMaxDist = reg("goon_wallbang_max_dist", secRage:new_slider("Wallbang scan range", 40, 800, 480, 0, " st"))
    local wbAutoBody = reg("goon_wallbang_auto_body", secRage:new_toggle("Prefer body on lethal wallbang", true))
    local wbMultiPoint = reg("goon_wallbang_multipoint", secRage:new_toggle("Multi-hitbox scan (head/chest/pelvis)", true))
    local wbHud = reg("goon_wallbang_hud", secVis:new_toggle("Wallbang indicator HUD", true))

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 3)
    local wbGui = Instance.new("ScreenGui")
    wbGui.Name, wbGui.IgnoreGuiInset, wbGui.ResetOnSpawn, wbGui.DisplayOrder = "gamesenseScanHud", true, false, 177
    wbGui.Parent = playerGui

    local wbLabel = Instance.new("TextLabel", wbGui)
    wbLabel.AnchorPoint = Vector2.new(0.5, 0)
    wbLabel.Position = UDim2.new(0.5, 0, 0, 112)
    wbLabel.Size = UDim2.fromOffset(360, 26)
    wbLabel.BackgroundColor3, wbLabel.BackgroundTransparency = Color3.fromRGB(10, 14, 22), 0.18
    wbLabel.BorderSizePixel = 0
    wbLabel.Font = Enum.Font.GothamBold
    wbLabel.TextSize = 13
    wbLabel.TextColor3 = Color3.fromRGB(120, 255, 160)
    wbLabel.Visible = false
    Instance.new("UICorner", wbLabel).CornerRadius = UDim.new(0, 6)
    local wbStroke = Instance.new("UIStroke", wbLabel)
    wbStroke.Color, wbStroke.Thickness, wbStroke.Transparency = Color3.fromRGB(120, 255, 160), 1, 0.45

    local function isThinOrPenetrable(part)
        if not part or not part:IsA("BasePart") then return false, 0 end
        local name = string.lower(part.Name)
        if name:find("glass", 1, true) or name:find("window", 1, true) or name:find("grate", 1, true)
            or name:find("fence", 1, true) or name:find("wood", 1, true) or name:find("plank", 1, true) then
            return true, 0.88
        end
        if part.Transparency >= 0.40 then
            return true, 0.84
        end
        local sz = math.min(part.Size.X, part.Size.Y, part.Size.Z)
        if sz <= 0.75 then
            return true, 0.78
        elseif sz <= 1.85 then
            return true, 0.56
        elseif sz <= 3.4 then
            return true, 0.34
        end
        return false, 0
    end

    local function evaluateWallbang(origin, targetPos, targetPlayer, mult)
        local delta = targetPos - origin
        local dist = delta.Magnitude
        if dist < 0.5 or dist > wbMaxDist:get() then return false, 0, 0 end
        local dir = delta.Unit

        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        local ignore = {}
        if LocalPlayer.Character then ignore[#ignore + 1] = LocalPlayer.Character end
        if targetPlayer and targetPlayer.Character then ignore[#ignore + 1] = targetPlayer.Character end
        params.FilterDescendantsInstances = ignore
        params.IgnoreWater = true

        local cur = origin
        local remaining = dist
        local walls = 0
        local power = 1.0

        for _ = 1, 7 do
            local hit = Workspace:Raycast(cur, dir * remaining, params)
            if not hit then break end
            local pen, factor = isThinOrPenetrable(hit.Instance)
            if not pen then
                return false, 0, walls
            end
            walls = walls + 1
            power = power * factor
            local step = (hit.Position - cur).Magnitude + 1.0
            cur = cur + dir * step
            remaining = dist - (cur - origin).Magnitude
            if remaining <= 0.5 then break end
        end

        if walls == 0 then
            return true, math.floor(105 * mult + 0.5), 0
        end
        local baseDmg = 104 * mult
        local estDmg = math.floor(math.clamp(baseDmg * power * (1 - (dist / (wbMaxDist:get() * 1.45))), 0, 130) + 0.5)
        return estDmg >= wbMinDmg:get(), estDmg, walls
    end

    local cuckState = {side = 1, lastFlip = 0, phase = 0, threatStreak = 0}
    local nextEval = 0

    local conn = RunService.Heartbeat:Connect(function()
        local now = globals.realtime()
        if now < nextEval then return end
        nextEval = now + 0.05

        local alive, lp = localAlive()
        local cam = Workspace.CurrentCamera
        if not alive or not cam then
            wbLabel.Visible = false
            return
        end

        local eye = entity.get_player_hitbox_position(lp, "head") or cam.CFrame.Position
        local bestWb = nil
        local enemyThreat = false
        local closestThreatDist = math.huge

        for _, enemy in ipairs(entity.get_enemies()) do
            if entity.is_alive(enemy) then
                local ePos = entity.get_player_position(enemy)
                local eHead = entity.get_player_hitbox_position(enemy, "head") or (ePos and ePos + Vector3.new(0, 2.4, 0))
                local eChest = entity.get_player_hitbox_position(enemy, "chest") or (ePos and ePos + Vector3.new(0, 1.2, 0))
                local ePelvis = entity.get_player_hitbox_position(enemy, "pelvis") or (ePos and ePos + Vector3.new(0, 0.5, 0))
                local hp = (entity.get_player_health and entity.get_player_health(enemy)) or 100
                local slot = (entity.get_player_slot and entity.get_player_slot(enemy)) or nil

                if wbEnable:get() then
                    local candidates = {
                        {pos = eChest, mult = 1.0, box = "BODY"},
                    }
                    if wbMultiPoint:get() then
                        candidates[#candidates + 1] = {pos = eHead, mult = 1.22, box = "HEAD"}
                        candidates[#candidates + 1] = {pos = ePelvis, mult = 0.94, box = "PELVIS"}
                    end
                    for _, c in ipairs(candidates) do
                        if c.pos then
                            local okWb, estDmg, walls = evaluateWallbang(eye, c.pos, enemy, c.mult)
                            if okWb and walls > 0 then
                                if not bestWb or estDmg > bestWb.dmg then
                                    bestWb = {enemy = enemy, slot = slot, dmg = estDmg, walls = walls, hp = hp, box = c.box}
                                end
                                if wbAutoBody:get() and slot and plist and type(plist.set) == "function" and estDmg >= hp then
                                    pcall(plist.set, slot, "Override prefer body aim", "Force")
                                end
                            end
                        end
                    end
                end

                if eHead and bcPeekFlip:get() then
                    local los = Workspace:Raycast(eHead, eye - eHead, (function()
                        local rp = RaycastParams.new()
                        rp.FilterType = Enum.RaycastFilterType.Exclude
                        rp.FilterDescendantsInstances = enemy.Character and {enemy.Character} or {}
                        return rp
                    end)())
                    if not los then
                        enemyThreat = true
                        if ePos then
                            local d = (ePos - eye).Magnitude
                            if d < closestThreatDist then closestThreatDist = d end
                        end
                    end
                end
            end
        end

        if wbHud:get() and bestWb then
            local name = (bestWb.enemy and bestWb.enemy.Name) or "target"
            local lethal = bestWb.dmg >= bestWb.hp
            wbLabel.Text = string.format("WALLBANG [%s]: %s | ~%d dmg (%dw)%s",
                bestWb.box, name, bestWb.dmg, bestWb.walls, lethal and " [HK]" or "")
            wbLabel.TextColor3 = lethal and Color3.fromRGB(255, 75, 95) or Color3.fromRGB(120, 255, 160)
            wbStroke.Color = wbLabel.TextColor3
            wbLabel.Visible = true
        else
            wbLabel.Visible = false
        end

        if bcEnable:get() and aa then
            cuckState.phase = (cuckState.phase + 1) % 8
            if enemyThreat then
                cuckState.threatStreak = math.min(10, cuckState.threatStreak + 1)
            else
                cuckState.threatStreak = math.max(0, cuckState.threatStreak - 1)
            end

            local flipCooldown = closestThreatDist < 90 and 0.18 or 0.32
            if enemyThreat and bcPeekFlip:get() and (now - cuckState.lastFlip) > flipCooldown then
                cuckState.side = -cuckState.side
                cuckState.lastFlip = now
            end

            local lean = math.clamp(bcMaxLean:get(), 15, 86)
            local mode = bcMode:get()
            local realDelta = lean * cuckState.side
            local fakeDelta = -lean * 0.92 * cuckState.side
            local yawOff = 180

            if mode == "Desync-Breaker" then
                local seq = {158, -162, 179, -174, 166, -156}
                yawOff = seq[(cuckState.phase % #seq) + 1]
                realDelta = (cuckState.phase % 2 == 0 and lean or lean * 0.44) * cuckState.side
                fakeDelta = -lean * cuckState.side
            elseif mode == "Peek-Aware" then
                yawOff = enemyThreat and (180 + 34 * cuckState.side) or (180 - 16 * cuckState.side)
            elseif mode == "Anti-Resolver" then
                local seq = {162, -164, 179, -170}
                yawOff = seq[(cuckState.phase % #seq) + 1]
                realDelta = (cuckState.phase % 2 == 0 and lean or lean * 0.48) * cuckState.side
            elseif mode == "Aggressive" then
                yawOff = 180 + (enemyThreat and 42 or 22) * cuckState.side
                fakeDelta = -lean * cuckState.side
            else
                yawOff = 180 + (cuckState.phase < 4 and 20 or -20) * cuckState.side
            end

            if bcAntiAimbot:get() and enemyThreat then
                local micro = (cuckState.threatStreak % 2 == 0 and 6 or -6)
                realDelta = math.clamp(realDelta + micro, -86, 86)
            end

            if type(aa.override_yaw_offset) == "function" then
                pcall(aa.override_yaw_offset, angle(yawOff), false)
            end
            if type(aa.override_desync) == "function" then
                pcall(aa.override_desync, realDelta, fakeDelta)
            end
        end
    end)

    registerCleanup(function()
        conn:Disconnect()
        pcall(function() wbGui:Destroy() end)
    end)
end)

loadFeature("Smart One-Shot Engine v7", function()
    local osEnable = reg("goon_oneshot_enable", secRage:new_toggle("Smart One-Shot Engine", true))
    local osMode = reg("goon_oneshot_mode", secRage:new_combobox("One-Shot Mode", {
        "Lethal-First",
        "Head-Snap",
        "Wallbang-Lethal",
        "Instant-DT",
    }, "Lethal-First"))
    local osDmgBuffer = reg("goon_oneshot_buffer", secRage:new_slider("Lethal HP buffer", 0, 35, 12, 0, " hp"))
    local osMaxDist = reg("goon_oneshot_range", secRage:new_slider("One-Shot max range", 60, 900, 520, 0, " st"))
    local osAutoBody = reg("goon_oneshot_autobody", secRage:new_toggle("Force Body on guaranteed 1-tap", true))
    local osHud = reg("goon_oneshot_hud", secVis:new_toggle("One-Shot target HUD", true))

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 3)
    local osGui = Instance.new("ScreenGui")
    osGui.Name, osGui.IgnoreGuiInset, osGui.ResetOnSpawn, osGui.DisplayOrder = "gamesenseLethalHud", true, false, 178
    osGui.Parent = playerGui

    local osLabel = Instance.new("TextLabel", osGui)
    osLabel.AnchorPoint = Vector2.new(0.5, 0)
    osLabel.Position = UDim2.new(0.5, 0, 0, 142)
    osLabel.Size = UDim2.fromOffset(370, 26)
    osLabel.BackgroundColor3, osLabel.BackgroundTransparency = Color3.fromRGB(22, 10, 14), 0.16
    osLabel.BorderSizePixel = 0
    osLabel.Font = Enum.Font.GothamBold
    osLabel.TextSize = 13
    osLabel.TextColor3 = Color3.fromRGB(255, 85, 110)
    osLabel.Visible = false
    Instance.new("UICorner", osLabel).CornerRadius = UDim.new(0, 6)
    local osStroke = Instance.new("UIStroke", osLabel)
    osStroke.Color, osStroke.Thickness, osStroke.Transparency = Color3.fromRGB(255, 85, 110), 1, 0.35

    local function isVisiblePoint(origin, targetPos, enemy)
        if not targetPos then return false end
        local diff = targetPos - origin
        if diff.Magnitude < 0.25 then return true end
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        local ignore = {}
        if LocalPlayer.Character then ignore[#ignore + 1] = LocalPlayer.Character end
        if enemy and enemy.Character then ignore[#ignore + 1] = enemy.Character end
        params.FilterDescendantsInstances = ignore
        params.IgnoreWater = true
        local hit = Workspace:Raycast(origin, diff, params)
        return hit == nil
    end

    local nextEval = 0
    local conn = RunService.Heartbeat:Connect(function()
        local now = globals.realtime()
        if now < nextEval then return end
        nextEval = now + 0.04

        if not osEnable:get() then
            osLabel.Visible = false
            return
        end

        local alive, lp = localAlive()
        local cam = Workspace.CurrentCamera
        if not alive or not cam then
            osLabel.Visible = false
            return
        end

        local eye = entity.get_player_hitbox_position(lp, "head") or cam.CFrame.Position
        local mode = osMode:get()
        local buf = osDmgBuffer:get()
        local maxR = osMaxDist:get()

        local best = nil
        for _, enemy in ipairs(entity.get_enemies()) do
            if entity.is_alive(enemy) then
                local slot = (entity.get_player_slot and entity.get_player_slot(enemy)) or nil
                local pos = entity.get_player_position(enemy)
                if pos then
                    local dist = (pos - eye).Magnitude
                    if dist <= maxR then
                        local hp = (entity.get_player_health and entity.get_player_health(enemy)) or 100
                        local armor = (entity.get_player_armor and entity.get_player_armor(enemy)) or 0
                        local head = entity.get_player_hitbox_position(enemy, "head") or (pos + Vector3.new(0, 2.4, 0))
                        local chest = entity.get_player_hitbox_position(enemy, "chest") or (pos + Vector3.new(0, 1.2, 0))

                        local visHead = isVisiblePoint(eye, head, enemy)
                        local visChest = isVisiblePoint(eye, chest, enemy)
                        local effectiveHp = hp + (armor > 0 and armor * 0.22 or 0)
                        local lethal = (hp <= 105 + buf) and (visHead or visChest or mode == "Wallbang-Lethal")

                        if lethal then
                            local score = effectiveHp + dist * 0.15
                            if mode == "Head-Snap" and visHead then
                                score = score - 45
                            elseif mode == "Instant-DT" then
                                score = score - 25
                            end
                            if not best or score < best.score then
                                best = {
                                    enemy = enemy,
                                    slot = slot,
                                    hp = hp,
                                    dist = dist,
                                    score = score,
                                    visHead = visHead,
                                    visChest = visChest,
                                }
                            end
                        end
                    end
                end
            end
        end

        if best then
            if best.slot and plist and type(plist.set) == "function" then
                if osAutoBody:get() and best.visChest and best.hp <= 78 then
                    pcall(plist.set, best.slot, "Override prefer body aim", "Force")
                end
                if mode == "Head-Snap" and best.visHead then
                    pcall(plist.set, best.slot, "Override prefer body aim", "Off")
                end
            end

            if rage and type(rage.set_target_override) == "function" and best.slot then
                pcall(rage.set_target_override, best.slot)
            end
            if rage and mode == "Instant-DT" and type(rage.force_dt_shot) == "function" then
                pcall(rage.force_dt_shot, true)
            end

            if osHud:get() then
                local tag = best.visHead and "HEAD-1TAP" or (best.visChest and "BODY-1TAP" or "WALL-1TAP")
                osLabel.Text = string.format("ONE-SHOT [%s]: %s | %d HP | %.0f st",
                    tag, (best.enemy and best.enemy.Name) or "target", best.hp, best.dist)
                osLabel.Visible = true
            else
                osLabel.Visible = false
            end
        else
            osLabel.Visible = false
        end
    end)

    registerCleanup(function()
        conn:Disconnect()
        pcall(function() osGui:Destroy() end)
    end)
end)

loadFeature("Adaptive Pacing & Telemetry Guard v8", function()
    local humanize = reg("gamesense_human_pacing", secRage:new_toggle("Adaptive shot pacing", true))
    local jitterCadence = reg("gamesense_cadence_ms", secRage:new_slider("Micro-cadence variance", 0, 45, 14, 0, " ms"))
    local smartCull = reg("gamesense_smart_cull", secVis:new_toggle("Dynamic HUD auto-hide", true))
    local perfGuard = reg("gamesense_perf_guard", secConfig:new_toggle("Frame-time budget guard", true))

    local lastShotAt = 0
    local frameAvg = 1 / 60

    registerFeatureEvent("aim_fire", function()
        lastShotAt = globals.realtime()
    end)

    local conn = RunService.Heartbeat:Connect(function(dt)
        local d = number(dt) and math.clamp(dt, 0.001, 0.2) or (1 / 60)
        frameAvg = frameAvg * 0.92 + d * 0.08

        if perfGuard:get() and frameAvg > 0.032 then
            local g = LocalPlayer:FindFirstChild("PlayerGui")
            if g then
                for _, name in ipairs({ "gamesenseRadar", "gamesenseClipsCache" }) do
                    local obj = g:FindFirstChild(name) or Workspace:FindFirstChild(name)
                    if obj and obj:IsA("ScreenGui") then
                        obj.Enabled = false
                    end
                end
            end
        end

        if humanize:get() and rage and type(rage.set_burst_delay) == "function" then
            local now = globals.realtime()
            if now - lastShotAt < 0.25 then
                local variance = (jitterCadence:get() / 1000) * (0.5 + 0.5 * math.sin(now * 19.3))
                pcall(rage.set_burst_delay, variance)
            end
        end

        if smartCull:get() then
            local alive = localAlive()
            local pg = LocalPlayer:FindFirstChild("PlayerGui")
            if pg then
                for _, guiName in ipairs({ "gamesenseScanHud", "gamesenseLethalHud", "gamesenseVelHud" }) do
                    local sg = pg:FindFirstChild(guiName)
                    if sg and sg:IsA("ScreenGui") then
                        sg.Enabled = not not alive
                    end
                end
            end
        end
    end)

    registerCleanup(function() conn:Disconnect() end)
end)

loadFeature("Anti-Exploit & Priority One-Tap v9", function()
    local aeEnable = reg("gamesense_ae_enable", secRage:new_toggle("Anti-Exploit Guard (Speed/Fly)", true))
    local aeSpeedThresh = reg("gamesense_ae_speed", secRage:new_slider("Speed exploit threshold", 25, 120, 48, 0, " st/s"))
    local aeAirTime = reg("gamesense_ae_air", secRage:new_slider("Fly exploit air time", 0.4, 3.0, 0.9, 1, " s"))
    local aeForceOneTap = reg("gamesense_ae_onetap", secRage:new_toggle("Priority 1-tap exploiters", true))
    local aeForceBaim = reg("gamesense_ae_baim", secRage:new_toggle("Force body on speed/fly", true))
    local aeHud = reg("gamesense_ae_hud", secVis:new_toggle("Exploit alert HUD", true))

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 3)
    local aeGui = Instance.new("ScreenGui")
    aeGui.Name, aeGui.IgnoreGuiInset, aeGui.ResetOnSpawn, aeGui.DisplayOrder = "gamesenseExploitHud", true, false, 179
    aeGui.Parent = playerGui

    local aeLabel = Instance.new("TextLabel", aeGui)
    aeLabel.AnchorPoint = Vector2.new(0.5, 0)
    aeLabel.Position = UDim2.new(0.5, 0, 0, 172)
    aeLabel.Size = UDim2.fromOffset(390, 26)
    aeLabel.BackgroundColor3, aeLabel.BackgroundTransparency = Color3.fromRGB(28, 10, 10), 0.16
    aeLabel.BorderSizePixel = 0
    aeLabel.Font = Enum.Font.GothamBold
    aeLabel.TextSize = 13
    aeLabel.TextColor3 = Color3.fromRGB(255, 110, 75)
    aeLabel.Visible = false
    Instance.new("UICorner", aeLabel).CornerRadius = UDim.new(0, 6)
    local aeStroke = Instance.new("UIStroke", aeLabel)
    aeStroke.Color, aeStroke.Thickness, aeStroke.Transparency = Color3.fromRGB(255, 110, 75), 1, 0.35

    local airTracker = {}
    local lastEval = 0

    local conn = RunService.Heartbeat:Connect(function(dt)
        local now = globals.realtime()
        if now < lastEval then return end
        lastEval = now + 0.04

        if not aeEnable:get() then
            aeLabel.Visible = false
            return
        end

        local alive, me = localAlive()
        local cam = Workspace.CurrentCamera
        if not alive or not cam then
            aeLabel.Visible = false
            return
        end

        local speedCap = aeSpeedThresh:get()
        local flyCap = aeAirTime:get()
        local detected = nil

        for _, enemy in ipairs(entity.get_enemies()) do
            if entity.is_alive(enemy) then
                local slot = (entity.get_player_slot and entity.get_player_slot(enemy)) or nil
                local char = enemy.Character
                local root = char and char:FindFirstChild("HumanoidRootPart")
                local hum = char and char:FindFirstChildOfClass("Humanoid")

                if root then
                    local vel = root.AssemblyLinearVelocity
                    local horizSpeed = math.sqrt(vel.X * vel.X + vel.Z * vel.Z)
                    local isAir = hum and (hum.FloorMaterial == Enum.Material.Air) or (math.abs(vel.Y) > 6)

                    local key = slot or enemy
                    local info = airTracker[key] or { airTime = 0, lastPos = root.Position, lastT = now }
                    local elapsed = math.max(0.01, now - info.lastT)
                    local teleportDist = (root.Position - info.lastPos).Magnitude
                    local impliedSpeed = teleportDist / elapsed

                    if isAir then
                        info.airTime = info.airTime + elapsed
                    else
                        info.airTime = 0
                    end
                    info.lastPos = root.Position
                    info.lastT = now
                    airTracker[key] = info

                    local isSpeed = horizSpeed > speedCap or impliedSpeed > (speedCap * 1.45)
                    local isFly = info.airTime >= flyCap

                    if isSpeed or isFly then
                        local reason = (isSpeed and isFly) and "SPEED+FLY" or (isSpeed and "SPEED" or "FLY")
                        if not detected or horizSpeed > detected.speed then
                            detected = { enemy = enemy, slot = slot, speed = horizSpeed, reason = reason }
                        end

                        if aeForceOneTap:get() and slot and plist and type(plist.set) == "function" then
                            pcall(plist.set, slot, "Override safe point", "Force")
                            if aeForceBaim:get() then
                                pcall(plist.set, slot, "Override prefer body aim", "Force")
                            end
                        end
                    end
                end
            end
        end

        if detected then
            if aeForceOneTap:get() and detected.slot and rage then
                if type(rage.set_target_override) == "function" then
                    pcall(rage.set_target_override, detected.slot)
                end
                if type(rage.force_dt_shot) == "function" then
                    pcall(rage.force_dt_shot, true)
                end
            end

            if aeHud:get() then
                aeLabel.Text = string.format("EXPLOIT [%s]: %s | %.0f st/s",
                    detected.reason, (detected.enemy and detected.enemy.Name) or "target", detected.speed)
                aeLabel.Visible = true
            else
                aeLabel.Visible = false
            end
        else
            aeLabel.Visible = false
        end
    end)

    registerFeatureEvent("round_start", function()
        airTracker = {}
        aeLabel.Visible = false
    end)

    registerCleanup(function()
        conn:Disconnect()
        pcall(function() aeGui:Destroy() end)
    end)
end)

loadFeature("One-Shot Engine v22", function()
    local os22Enable = reg("os_v22_enable", secRage:new_toggle("One-Shot v22 (Max Damage / Instant)", true))
    local os22Mode = reg("os_v22_mode", secRage:new_combobox("One-Shot v22 Mode", {
        "Instant Head-Tap",
        "Guaranteed Body/Lethal",
        "Dual-DT Burst",
    }, "Instant Head-Tap"))
    local os22MinDmg = reg("os_v22_mindmg", secRage:new_slider("Override Min Damage", 1, 130, 105, 0, " dmg"))
    local os22ForceDt = reg("os_v22_dt", secRage:new_toggle("Force DT Instant Fire", true))
    local os22NoDelay = reg("os_v22_nodelay", secRage:new_toggle("Zero burst/shot delay", true))
    local os22Hud = reg("os_v22_hud", secVis:new_toggle("One-Shot v22 HUD", true))

    local YAW, PITCH, BODY, SAFE = "Override yaw offset", "Force pitch value", "Override prefer body aim", "Override safe point"

    local function getSlot(t)
        if t == nil then return nil end
        if number(t) then return t end
        if entity and type(entity.get_player_slot) == "function" then
            local ok, s = pcall(entity.get_player_slot, t)
            if ok and number(s) then return s end
        end
        return nil
    end

    local function applyRageBoost(dmgVal)
        if not rage then return end
        if os22ForceDt:get() then
            if type(rage.force_dt_shot) == "function" then pcall(rage.force_dt_shot, true) end
            if type(rage.set_dt_charged) == "function" then pcall(rage.set_dt_charged, true) end
        end
        if os22NoDelay:get() then
            if type(rage.set_burst_delay) == "function" then pcall(rage.set_burst_delay, 0) end
            if type(rage.set_shot_delay) == "function" then pcall(rage.set_shot_delay, 0) end
        end
        if type(rage.set_min_dmg_override) == "function" then
            pcall(rage.set_min_dmg_override, true)
        end
        if type(rage.set_min_dmg) == "function" then
            pcall(rage.set_min_dmg, dmgVal)
        end
        if type(rage.set_resolver_mode) == "function" then
            pcall(rage.set_resolver_mode, "Aggressive")
        end
    end

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 3)
    local gui = Instance.new("ScreenGui")
    gui.Name, gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.DisplayOrder = "gamesenseOneShotV22Hud", true, false, 188
    gui.Parent = playerGui

    local box = Instance.new("Frame", gui)
    box.Position = UDim2.new(0, 14, 0, 448)
    box.Size = UDim2.fromOffset(248, 30)
    box.BackgroundColor3, box.BackgroundTransparency = Color3.fromRGB(28, 6, 10), 0.16
    box.BorderSizePixel = 0
    box.Visible = false
    Instance.new("UICorner", box).CornerRadius = UDim.new(0, 6)
    local stroke = Instance.new("UIStroke", box)
    stroke.Color, stroke.Thickness, stroke.Transparency = Color3.fromRGB(255, 45, 75), 1.2, 0.25

    local lbl = Instance.new("TextLabel", box)
    lbl.Size = UDim2.fromScale(1, 1)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 11
    lbl.TextColor3 = Color3.fromRGB(255, 220, 225)

    local nextT = 0
    local conn = RunService.Heartbeat:Connect(function()
        local now = globals.realtime()
        if now < nextT then return end
        nextT = now + (1 / 64)

        if not os22Enable:get() or not localAlive() then
            box.Visible = false
            return
        end

        local mode = os22Mode:get()
        local baseDmg = os22MinDmg:get()
        applyRageBoost(baseDmg)

        local targetPlayer = nil
        if rage and type(rage.get_target) == "function" then
            local ok, t = pcall(rage.get_target)
            if ok and type(t) == "table" then targetPlayer = t.player or t.entity
            elseif ok and t then targetPlayer = t end
        end

        local slot = getSlot(targetPlayer)
        local status = "SCAN"
        if slot and plist and type(plist.set) == "function" then
            local hp = (entity and type(entity.get_player_health) == "function" and entity.get_player_health(targetPlayer)) or 100
            local dmgToUse = math.clamp(math.max(baseDmg, hp + 5), 1, 130)
            applyRageBoost(dmgToUse)

            pcall(plist.set, slot, PITCH, 89)
            if mode == "Instant Head-Tap" then
                pcall(plist.set, slot, BODY, "Off")
                pcall(plist.set, slot, SAFE, nil)
                status = "HEAD-1TAP"
            elseif mode == "Guaranteed Body/Lethal" then
                pcall(plist.set, slot, BODY, "Force")
                pcall(plist.set, slot, SAFE, "Force")
                status = "BODY-LETHAL"
            else
                pcall(plist.set, slot, BODY, hp <= 65 and "Force" or "Off")
                pcall(plist.set, slot, SAFE, nil)
                status = "DUAL-DT"
            end

            if rage and type(rage.set_target_override) == "function" then
                pcall(rage.set_target_override, slot)
            end
            if rage and type(rage.force_dt_shot) == "function" then
                pcall(rage.force_dt_shot, true)
            end
        end

        if os22Hud:get() then
            lbl.Text = string.format("1-SHOT v22 [%s] | DMG:%d", status, baseDmg)
            box.Visible = true
        else
            box.Visible = false
        end
    end)

    registerCleanup(function()
        conn:Disconnect()
        pcall(function() gui:Destroy() end)
    end)
end)

selection:set_callback(refreshPages)
refreshPages()

do
    local nextCheck, nextRowCheck = 0, 0
    local wasOpen = false
    local connection = RunService.Heartbeat:Connect(function()
        local now = os.clock()
        if now < nextCheck then return end
        nextCheck = now + 0.10
        refreshPages()

        local isOpen = true
        if ui and type(ui.is_menu_open) == "function" then
            local ok, open = pcall(ui.is_menu_open)
            isOpen = not ok or open == true
        end
        if isOpen and (not wasOpen or now >= nextRowCheck) then
            nextRowCheck = now + 0.25
            for name, widgets in pairs(pageWidgets) do
                local visible = name == activePage
                for _, widget in ipairs(widgets) do syncWidgetRow(widget, visible) end
            end
        end
        wasOpen = isOpen
    end)
    registerCleanup(function() connection:Disconnect() end)
end
