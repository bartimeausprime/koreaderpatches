local ffi = require("ffi")
local android = require("android")
local Device = require("device")
local Screen = Device.screen
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local C = ffi.C

-- ===== CONFIGURATION =====
local ACTIVE_CHECK_INTERVAL = 5   -- Seconds when device is active (screen likely on)
local INACTIVE_CHECK_INTERVAL = 30 -- Seconds when device is inactive (screen likely off)
local INACTIVITY_TIMEOUT = 300     -- 5 minutes: switch to slow polling if no rotation

-- ===== STATE VARIABLES =====
local last_mode = nil
local last_activity_time = os.time()
local is_inactive_mode = false
local pending_check_timer = nil

-- ===== CORE FUNCTIONS =====
local function checkRotation()
    -- Safety check
    if not Screen or not Screen.getRotationMode then 
        pending_check_timer = UIManager:scheduleIn(5, checkRotation)
        return 
    end
    
    local current_mode = Screen:getRotationMode()
    
    -- Detect activity (rotation change = device is active)
    if current_mode ~= last_mode then
        last_mode = current_mode
        last_activity_time = os.time()
        is_inactive_mode = false
        
        -- Broadcast the event to trigger profiles
        pcall(function()
            UIManager:broadcastEvent(Event:new("SetRotationMode", current_mode))
        end)
    end
    
    -- Check for inactivity (no rotation for a while)
    local current_time = os.time()
    if not is_inactive_mode and (current_time - last_activity_time) > INACTIVITY_TIMEOUT then
        is_inactive_mode = true
    end
    
    -- Determine next check interval based on activity
    local next_interval = is_inactive_mode and INACTIVE_CHECK_INTERVAL or ACTIVE_CHECK_INTERVAL
    
    -- Reschedule
    pending_check_timer = UIManager:scheduleIn(next_interval, checkRotation)
end

local function stopPolling()
    if pending_check_timer then
        pcall(function() UIManager:unschedule(pending_check_timer) end)
        pending_check_timer = nil
    end
end

local function startPolling()
    stopPolling() -- Clean up any existing timer
    
    if not Screen or not Screen.getRotationMode then
        pending_check_timer = UIManager:scheduleIn(2, startPolling)
        return
    end
    
    -- Initialize state
    last_mode = Screen:getRotationMode()
    last_activity_time = os.time()
    is_inactive_mode = false
    
    -- Start the polling loop
    pending_check_timer = UIManager:scheduleIn(1, checkRotation)
end

-- ===== MANUAL SCREEN STATE DETECTION (FALLBACK) =====
-- Since we can't use event_tap, we'll use these heuristics:
-- 1. When user rotates device, we know screen is ON (obvious)
-- 2. After 5 minutes of no rotation, assume screen might be OFF and poll less often

-- ===== INITIALIZATION =====
local function init()
    -- Set orientation lock
    pcall(function()
        android.orientation.set(C.ASCREEN_ORIENTATION_SENSOR_PORTRAIT)
    end)
    
    -- Start the polling system
    startPolling()
    
    -- Optional: Show brief notification that patch is active
    pcall(function()
        UIManager:showNotification("Auto-rotation profiles active", 1500)
    end)
end

-- Start after delay to ensure system stability
UIManager:scheduleIn(3, init)

-- ===== CLEANUP ON EXIT (OPTIONAL) =====
-- This ensures timers are cleaned up if KOReader restarts
local function cleanup()
    stopPolling()
end

-- Register cleanup (if possible)
pcall(function()
    -- Some versions support this, others don't - wrap in pcall
    UIManager.event_tap:register({
        name = "auto_portrait_cleanup",
        handler = function(event)
            if event == "Close" then
                cleanup()
            end
        end
    }, { "Close" })
end)
