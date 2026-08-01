local LOG_TAG = "[CrafterApiProbe]"
local RETRY_INTERVAL_MS = 2000
local MAX_ATTEMPTS = 150
local STATE_POLL_INTERVAL_MS = 250

local attempts = 0
local finished = false
local stateSnapshots = {}

local function log(message)
    print(string.format("%s %s\n", LOG_TAG, message))
end

local function valid(object)
    if not object then
        return false
    end

    local ok, result = pcall(function()
        return object:IsValid()
    end)
    return ok and result
end

local function objectName(object)
    if not valid(object) then
        return "<invalid>"
    end

    local ok, result = pcall(function()
        return object:GetFullName()
    end)
    return ok and result or tostring(object)
end

local function nameValue(value)
    if not value then
        return "<nil>"
    end

    local ok, result = pcall(function()
        return value:ToString()
    end)
    return ok and result or tostring(value)
end

local function dumpDelegate(listener, propertyName)
    local propertyOk, delegate = pcall(function()
        return listener[propertyName]
    end)
    if not propertyOk or not delegate then
        log(propertyName .. " unavailable: " .. tostring(delegate))
        return false
    end

    local bindingsOk, bindings = pcall(function()
        return delegate:GetBindings()
    end)
    if not bindingsOk then
        log(propertyName .. ": GetBindings failed: " .. tostring(bindings))
        return false
    end

    local count = bindings and #bindings or 0
    log(string.format("%s bindings=%d", propertyName, count))
    for index, binding in ipairs(bindings or {}) do
        log(string.format(
            "%s[%d] target=%s function=%s",
            propertyName,
            index,
            objectName(binding.Object),
            nameValue(binding.FunctionName)
        ))
    end
    return true
end

local function dumpBindings()
    local findOk, components = pcall(FindAllOf, "UWECrafterComponent")
    if not findOk or not components then
        log("UWECrafterComponent enumeration unavailable")
        return false
    end

    local inspected = 0
    local delegateReads = 0
    for _, component in pairs(components) do
        if valid(component) then
            local listenerOk, listener = pcall(function()
                return component.ListenPlayerInRange
            end)
            if listenerOk and valid(listener) then
                inspected = inspected + 1
                log("component=" .. objectName(component))
                log("listener=" .. objectName(listener))
                if dumpDelegate(listener, "InRangeCallback") then
                    delegateReads = delegateReads + 1
                end
                if dumpDelegate(listener, "OutOfRangeCallback") then
                    delegateReads = delegateReads + 1
                end
            end
        end
    end

    log(string.format(
        "summary: componentsWithListener=%d delegateReads=%d",
        inspected,
        delegateReads
    ))
    return inspected > 0 and delegateReads > 0
end

local function readMember(object, memberName)
    if not valid(object) then
        return "<invalid>"
    end
    local ok, value = pcall(function()
        return object[memberName]
    end)
    return ok and tostring(value) or "<unavailable>"
end

local function callMember(object, memberName)
    if not valid(object) then
        return "<invalid>"
    end
    local ok, value = pcall(function()
        return object[memberName](object)
    end)
    return ok and tostring(value) or "<unavailable>"
end

local function readArrayLength(object, memberName)
    if not valid(object) then
        return "<invalid>"
    end
    local ok, value = pcall(function()
        return #object[memberName]
    end)
    return ok and tostring(value) or "<unavailable>"
end

local function isStandardFabricator(component)
    local name = objectName(component)
    return name:find("Fabricator", 1, true) ~= nil
        and name:find("VehicleFabricator", 1, true) == nil
        and name:find("ModificationStation", 1, true) == nil
        and name:find("Refinery", 1, true) == nil
end

local function mapViewModels()
    local result = {}
    local ok, viewModels = pcall(FindAllOf, "SN2FabricatorViewModel")
    if not ok or not viewModels then
        return result
    end
    for _, viewModel in pairs(viewModels) do
        if valid(viewModel) then
            local crafterOk, crafter = pcall(function()
                return viewModel.CrafterComponent
            end)
            if crafterOk and valid(crafter) then
                result[objectName(crafter)] = viewModel
            end
        end
    end
    return result
end

local function pollCraftingState()
    local findOk, components = pcall(FindAllOf, "UWECrafterComponent")
    if not findOk or not components then
        return
    end

    local viewModels = mapViewModels()
    for _, component in pairs(components) do
        if valid(component) and isStandardFabricator(component) then
            local key = objectName(component)
            local viewModel = viewModels[key]
            local snapshot = table.concat({
                "componentProgress=" .. readMember(
                    component,
                    "bCraftingInProgress"
                ),
                "busy=" .. callMember(component, "IsCrafterBusy"),
                "animation=" .. callMember(
                    component,
                    "GetCrafterAnimationState"
                ),
                "activeCrafts=" .. readArrayLength(component, "ActiveCrafts"),
                "playerInRange=" .. readMember(component, "bPlayerInRange"),
                "viewModel=" .. objectName(viewModel),
                "viewProgress=" .. readMember(
                    viewModel,
                    "IsCraftingInProgress"
                ),
                "localProgress=" .. readMember(
                    viewModel,
                    "IsLocalCraftingInProgress"
                ),
                "queue=" .. readMember(viewModel, "QueueSize"),
            }, " ")
            if stateSnapshots[key] ~= snapshot then
                stateSnapshots[key] = snapshot
                log("state component=" .. key .. " " .. snapshot)
            end
        end
    end
end

local function scheduleStateMonitor()
    ExecuteWithDelay(STATE_POLL_INTERVAL_MS, function()
        ExecuteInGameThread(function()
            local ok, result = pcall(pollCraftingState)
            if not ok then
                log("state poll failed: " .. tostring(result))
            end
            scheduleStateMonitor()
        end)
    end)
end

local function runProbe()
    ExecuteInGameThread(function()
        local ok, result = pcall(dumpBindings)
        if not ok then
            log("probe failed: " .. tostring(result))
            return false
        end
        return result
    end)
end

local function scheduleProbe()
    if finished or attempts >= MAX_ATTEMPTS then
        if not finished then
            log("automatic probe timed out; run keepcrafting_probe_bindings")
        end
        return
    end

    ExecuteWithDelay(RETRY_INTERVAL_MS, function()
        attempts = attempts + 1
        ExecuteInGameThread(function()
            local ok, result = pcall(dumpBindings)
            if ok and result then
                finished = true
                log("automatic probe complete")
                return
            end
            if not ok then
                log("probe attempt failed: " .. tostring(result))
            end
            scheduleProbe()
        end)
    end)
end

RegisterConsoleCommandHandler("keepcrafting_probe_bindings", function()
    runProbe()
    return true
end)

log("loaded; waiting for a fabricator component")
scheduleProbe()
scheduleStateMonitor()
