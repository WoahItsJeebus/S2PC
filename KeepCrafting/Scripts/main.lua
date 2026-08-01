local UEHelpers = require("UEHelpers")
local policy = require("policy")

local MOD_NAME = "KeepCrafting"
local VERSION = "0.6.6"
local LOG_TAG = "[" .. MOD_NAME .. "]"

local CLEAR_QUEUE_FUNCTION =
    "/Script/Subnautica2.SN2FabricatorViewModel:ClearCrafterQueue"
local CRAFT_FROM_RECIPE_FUNCTION =
    "/Script/Subnautica2.SN2FabricatorViewModel:CraftFromRecipe"
local QUEUE_UPDATED_FUNCTION =
    "/Script/Subnautica2.SN2FabricatorViewModel:OnCrafterQueueUpdated"
local CRAFT_COMPLETED_FUNCTION =
    "/Script/Subnautica2.SN2FabricatorViewModel:ForwardCraftingCompleted"
local FABRICATOR_CLASS =
    "/Script/Subnautica2.SN2Fabricator"

local SHARED_CRAFT_PRE = MOD_NAME .. ".CraftHookPre"
local SHARED_CRAFT_POST = MOD_NAME .. ".CraftHookPost"
local SHARED_QUEUE_PRE = MOD_NAME .. ".QueueHookPre"
local SHARED_QUEUE_POST = MOD_NAME .. ".QueueHookPost"
local SHARED_COMPLETED_PRE = MOD_NAME .. ".CompletedHookPre"
local SHARED_COMPLETED_POST = MOD_NAME .. ".CompletedHookPost"

local HOLD_WATCH_INTERVAL_MS = 200
local GLOBAL_SCAN_INTERVAL_MS = 1000
local STARTUP_GRACE_POLLS = 15
local DELEGATE_GRACE_POLLS = 10
local COMPLETION_GRACE_POLLS = 5
local FINAL_IDLE_GRACE_POLLS = 3

local ANIMATION_BUSY = 2
local ANIMATION_DEACTIVATED = 3

local clearQueueFunction = nil
local fabricatorClass = nil
local clearQueuePatched = false
local craftHookInstalled = false
local queueHookInstalled = false
local completedHookInstalled = false
local modEnabled = true
local warnedReadFailure = false
local holdMonitorRunning = false
local holdMonitorGeneration = 0
local craftingHolds = {}
local completedCrafters = {}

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

local function resolveClass(cachedClass, path)
    if valid(cachedClass) then
        return cachedClass
    end

    local ok, result = pcall(StaticFindObject, path)
    if ok and valid(result) then
        return result
    end
    return nil
end

local function resolveFabricatorClass()
    fabricatorClass = resolveClass(fabricatorClass, FABRICATOR_CLASS)
    return fabricatorClass
end

local function getObjectName(object)
    if not valid(object) then
        return "<invalid>"
    end
    local ok, result = pcall(function()
        return object:GetFullName()
    end)
    if ok then
        return result
    end
    return tostring(object)
end

local function sameObject(left, right)
    if not valid(left) or not valid(right) then
        return false
    end

    local identityOk, identical = pcall(function()
        return left == right
    end)
    if identityOk and identical then
        return true
    end
    return getObjectName(left) == getObjectName(right)
end

local function clearCompletedCrafter(component)
    if not valid(component) then
        return
    end
    completedCrafters[getObjectName(component)] = nil
end

local function markCompletedCrafter(component)
    if not valid(component) then
        return
    end
    completedCrafters[getObjectName(component)] = component
end

local function getNameValue(value)
    if value == nil then
        return "<nil>"
    end

    local ok, result = pcall(function()
        return value:ToString()
    end)
    return ok and result or tostring(value)
end

local function isStandardFabricatorComponent(component)
    if not valid(component) then
        return false
    end

    local ownerOk, owner = pcall(function()
        return component:GetOwner()
    end)
    if not ownerOk or not valid(owner) then
        return false
    end

    local fullName = getObjectName(owner)
    if fullName:find("VehicleFabricator", 1, true)
        or fullName:find("ModificationStation", 1, true)
        or fullName:find("Refinery", 1, true)
    then
        return false
    end

    local class = resolveFabricatorClass()
    if class then
        local classOk, matches = pcall(function()
            return owner:IsA(class)
        end)
        if classOk then
            return matches
        end
    end

    return fullName:find("Fabricator", 1, true) ~= nil
end

local function getPlayerController()
    local ok, controller = pcall(function()
        return UEHelpers:GetPlayerController()
    end)
    return ok and valid(controller) and controller or nil
end

local function readBooleanMember(object, memberName)
    if not valid(object) then
        return false, false
    end

    local valueOk, value = pcall(function()
        return object[memberName]
    end)
    if valueOk and type(value) == "boolean" then
        return true, value
    end

    local callOk, result = pcall(function()
        return object[memberName](object)
    end)
    if callOk and type(result) == "boolean" then
        return true, result
    end
    return false, false
end

local function getViewModelCrafter(viewModel)
    if not valid(viewModel) then
        return nil
    end

    for _, memberName in ipairs({
        "CrafterComponent",
        "CrafterComponentRef",
    }) do
        local ok, component = pcall(function()
            return viewModel[memberName]
        end)
        if ok and valid(component) then
            return component
        end
    end
    return nil
end

local function viewModelMatchesComponent(viewModel, component)
    local viewModelCrafter = getViewModelCrafter(viewModel)
    return viewModelCrafter and sameObject(viewModelCrafter, component)
end

local function hasActiveWork(
    component,
    viewModel,
    observedQueueSize,
    queueCompletionKnown
)
    local stateKnown = false
    local active = false
    local queueKnown = false

    local progressOk, inProgress = readBooleanMember(
        component,
        "bCraftingInProgress"
    )
    if progressOk then
        stateKnown = true
        if inProgress then
            active = true
        end
    end

    -- bCraftingInProgress drops between individual items. IsCrafterBusy stays
    -- true while this physical fabricator still owns pending queue work, so it
    -- must participate even when the progress property was readable.
    local busyOk, busy = pcall(function()
        return component:IsCrafterBusy()
    end)
    if busyOk and type(busy) == "boolean" then
        stateKnown = true
        if busy then
            active = true
        end
    end

    if viewModelMatchesComponent(viewModel, component) then
        if not progressOk then
            local viewBusyOk, viewBusy = readBooleanMember(
                viewModel,
                "IsCraftingInProgress"
            )
            if viewBusyOk then
                stateKnown = true
                if viewBusy then
                    active = true
                end
            end
        end

        if not queueCompletionKnown then
            local queueOk, queueSize = pcall(function()
                return tonumber(viewModel.QueueSize)
            end)
            if queueOk and queueSize then
                stateKnown = true
                queueKnown = true
                if queueSize > 0 then
                    active = true
                end
            end
        end
    end

    -- The callback value gets us attached before the reflected property is
    -- updated, but a readable live QueueSize is authoritative afterward.
    -- Some completion paths do not emit a final size-zero callback.
    if not queueCompletionKnown
        and not queueKnown
        and type(observedQueueSize) == "number"
    then
        stateKnown = true
        queueKnown = true
        if observedQueueSize > 0 then
            active = true
        end
    end

    if stateKnown then
        return true, active, queueKnown
    end
    return false, false, false
end

local function crafterHasReachedStableIdle(record)
    if not record.seenActiveWork then
        record.finalIdlePolls = 0
        return false
    end

    local busyOk, busy = pcall(function()
        return record.component:IsCrafterBusy()
    end)
    if not busyOk or type(busy) ~= "boolean" then
        record.finalIdlePolls = 0
        return false
    end
    if busy then
        record.finalIdlePolls = 0
        return false
    end

    -- IsCrafterBusy remains true through the observed between-item pauses and
    -- becomes false only after this physical fabricator exhausts its queue.
    -- Require a stable idle result before restoring the folding callback.
    record.finalIdlePolls = record.finalIdlePolls + 1
    return record.finalIdlePolls >= FINAL_IDLE_GRACE_POLLS
end

local function isPlayerInPhysicalRange(component)
    local ok, result = pcall(function()
        return component.bPlayerInRange
    end)
    return ok and result or false
end

local function readRange(component)
    local ok, value = pcall(function()
        return component.PlayerInRangeMaxRange
    end)
    return ok and tonumber(value) or nil
end

local function requestAnimation(component, state)
    local ok, errorMessage = pcall(function()
        component:SetAnimationState(state)
    end)
    if not ok then
        log("WARNING: animation request failed for "
            .. getObjectName(component) .. ": "
            .. tostring(errorMessage))
    end
    return ok
end

local function getActorLocation(actor)
    if not valid(actor) then
        return nil
    end

    local ok, location = pcall(function()
        return actor:K2_GetActorLocation()
    end)
    if not ok then
        ok, location = pcall(function()
            return actor:GetActorLocation()
        end)
    end
    if not ok or not location then
        return nil
    end

    local vectorOk, x, y, z = pcall(function()
        return tonumber(location.X),
            tonumber(location.Y),
            tonumber(location.Z)
    end)
    if not vectorOk or not x or not y or not z then
        return nil
    end
    return { x = x, y = y, z = z }
end

local function distanceFromLocalPlayer(component)
    local controller = getPlayerController()
    if not controller then
        return nil
    end

    local pawnOk, pawn = pcall(function()
        return controller.Pawn
    end)
    local ownerOk, owner = pcall(function()
        return component:GetOwner()
    end)
    if not pawnOk or not ownerOk then
        return nil
    end

    local playerLocation = getActorLocation(pawn)
    local fabricatorLocation = getActorLocation(owner)
    if not playerLocation or not fabricatorLocation then
        return nil
    end

    local dx = playerLocation.x - fabricatorLocation.x
    local dy = playerLocation.y - fabricatorLocation.y
    local dz = playerLocation.z - fabricatorLocation.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function repairBusyAnimation(record)
    local component = record.component
    if not valid(component) then
        return
    end

    local stateOk, state = pcall(function()
        return component:GetCrafterAnimationState()
    end)

    -- Other interactions, including opening a container, can independently
    -- deactivate the fabricator. Any remaining queue work owns the Busy state.
    -- ReadyToStartCraft and ReadyToSpawnProxy are part of the vanilla opening
    -- sequence. Overriding either with Busy restarts/stalls that sequence.
    -- Only repair an animation that another action actually deactivated.
    if stateOk and state == ANIMATION_DEACTIVATED then
        requestAnimation(component, ANIMATION_BUSY)
    end
end

local function maintainUnfoldedAnimation(record)
    local component = record.component
    if not valid(component) then
        return
    end

    -- A late replicated detection can happen after the native range callback
    -- has already folded the machine. Re-enter the native in-range state once
    -- while our out-of-range binding is detached, then keep Busy repaired.
    if not isPlayerInPhysicalRange(component) then
        local unfoldOk, unfoldError = pcall(function()
            component:OnPlayerInRange()
        end)
        if not unfoldOk then
            log("WARNING: native unfold recovery failed for "
                .. record.key .. ": " .. tostring(unfoldError))
        end
    end
    repairBusyAnimation(record)
end

local function getOutOfRangeDelegate(component)
    if not valid(component) then
        return nil, nil
    end

    local listenerOk, listener = pcall(function()
        return component.ListenPlayerInRange
    end)
    if not listenerOk or not valid(listener) then
        return nil, nil
    end

    local delegateOk, delegate = pcall(function()
        return listener.OutOfRangeCallback
    end)
    if not delegateOk or not delegate then
        return listener, nil
    end
    return listener, delegate
end

local function hasOutOfRangeBinding(component, delegate)
    if not valid(component) or not delegate then
        return false, false
    end

    local ok, bindings = pcall(function()
        return delegate:GetBindings()
    end)
    if not ok or not bindings then
        return false, false
    end

    for _, binding in ipairs(bindings) do
        if sameObject(binding.Object, component)
            and getNameValue(binding.FunctionName)
                == "OnPlayerOutOfRange"
        then
            return true, true
        end
    end
    return true, false
end

local function restoreBindingOnListener(component, listener)
    if not valid(component) or not valid(listener) then
        return false
    end

    local delegateOk, delegate = pcall(function()
        return listener.OutOfRangeCallback
    end)
    if not delegateOk or not delegate then
        return false
    end

    local known, bound = hasOutOfRangeBinding(component, delegate)
    if not known then
        return false
    end
    if bound then
        return true
    end

    local addOk = pcall(function()
        delegate:Add(component, "OnPlayerOutOfRange")
    end)
    if not addOk then
        return false
    end

    known, bound = hasOutOfRangeBinding(component, delegate)
    return known and bound
end


local function suppressOutOfRange(record)
    local component = record.component
    local listener, delegate = getOutOfRangeDelegate(component)
    if not listener or not delegate then
        return false
    end

    if valid(record.listener)
        and not sameObject(record.listener, listener)
        and record.bindingRemoved
    then
        restoreBindingOnListener(component, record.listener)
        record.bindingRemoved = false
    end

    local known, bound = hasOutOfRangeBinding(component, delegate)
    if not known then
        return false
    end
    if not bound then
        return record.bindingRemoved
            and sameObject(record.listener, listener)
    end

    local removeOk = pcall(function()
        delegate:Remove(component, "OnPlayerOutOfRange")
    end)
    if not removeOk then
        return false
    end

    known, bound = hasOutOfRangeBinding(component, delegate)
    if not known or bound then
        return false
    end

    record.listener = listener
    record.bindingRemoved = true
    return true
end

local function updatePlayerDistance(record)
    local distance = distanceFromLocalPlayer(record.component)
    if distance then
        record.lastDistance = distance
        record.playerBeyondRange = distance > record.range
    end
end

local restoreCraftingHold
local scheduleHoldWatch

restoreCraftingHold = function(record, reason)
    if not record then
        return
    end

    local key = record.key
    if craftingHolds[key] ~= record then
        return
    end
    craftingHolds[key] = nil

    local component = record.component
    if not valid(component) then
        return
    end

    if reason == "crafter idle" or reason == "queue completed" then
        markCompletedCrafter(component)
    end

    updatePlayerDistance(record)
    local bindingOk = not record.bindingRemoved
        or restoreBindingOnListener(component, record.listener)
    if bindingOk then
        record.bindingRemoved = false
    else
        log("ERROR: could not restore out-of-range binding for " .. key)
    end

    if bindingOk and record.playerBeyondRange then
        local outOk, outError = pcall(function()
            component:OnPlayerOutOfRange()
        end)
        if not outOk then
            log("WARNING: native out-of-range restore failed for "
                .. key .. ": " .. tostring(outError))
            requestAnimation(component, ANIMATION_DEACTIVATED)
        end
    end

    log(string.format(
        "Restored folding for %s (range=%.1f cm, distance=%s, "
            .. "beyond=%s, reason=%s)",
        key,
        record.range,
        tostring(record.lastDistance),
        tostring(record.playerBeyondRange),
        reason or "hold ended"
    ))
end

scheduleHoldWatch = function(record)
    ExecuteWithDelay(HOLD_WATCH_INTERVAL_MS, function()
        ExecuteInGameThread(function()
            if craftingHolds[record.key] ~= record then
                return
            end
            if not modEnabled or not valid(record.component) then
                restoreCraftingHold(record, "disabled or unloaded")
                return
            end
            if crafterHasReachedStableIdle(record) then
                restoreCraftingHold(record, "crafter idle")
                return
            end

            local workKnown, active, queueKnown = hasActiveWork(
                record.component,
                record.viewModel,
                record.observedQueueSize,
                record.queueCompletionKnown
            )
            if workKnown and active then
                record.seenActiveWork = true
                record.inactivePolls = 0
            end

            if workKnown
                and record.seenActiveWork
                and not active
            then
                record.inactivePolls = record.inactivePolls + 1
                if record.queueCompletionKnown
                    or queueKnown
                    or record.inactivePolls >= COMPLETION_GRACE_POLLS
                then
                    restoreCraftingHold(record, "queue completed")
                    return
                end
            end

            if workKnown
                and not active
                and not record.seenActiveWork
            then
                record.startupGrace = record.startupGrace - 1
                if record.startupGrace <= 0 then
                    restoreCraftingHold(record, "craft did not start")
                    return
                end
            end

            if not suppressOutOfRange(record) then
                record.delegateGrace = record.delegateGrace - 1
                if record.delegateGrace <= 0 then
                    restoreCraftingHold(record, "delegate unavailable")
                    return
                end
            else
                record.delegateGrace = DELEGATE_GRACE_POLLS
            end

            updatePlayerDistance(record)
            if active then
                maintainUnfoldedAnimation(record)
            end
            scheduleHoldWatch(record)
        end)
    end)
end

local function beginCraftingHold(
    component,
    reason,
    viewModel,
    observedQueueSize
)
    if not modEnabled
        or not isStandardFabricatorComponent(component)
    then
        return false
    end

    local key = getObjectName(component)
    local existing = craftingHolds[key]
    if existing and sameObject(existing.component, component) then
        if viewModelMatchesComponent(viewModel, component) then
            existing.viewModel = viewModel
        end
        if type(observedQueueSize) == "number" then
            existing.observedQueueSize = observedQueueSize
            existing.queueCompletionKnown = observedQueueSize <= 0
            existing.finalIdlePolls = 0
        end
        local suppressed = suppressOutOfRange(existing)
        if suppressed then
            maintainUnfoldedAnimation(existing)
        end
        return suppressed
    end

    local range = readRange(component)
    if not range then
        return false
    end

    local attachedViewModel = nil
    if viewModelMatchesComponent(viewModel, component) then
        attachedViewModel = viewModel
    end
    local workKnown, active = hasActiveWork(
        component,
        attachedViewModel,
        observedQueueSize
    )
    local record = {
        key = key,
        component = component,
        viewModel = attachedViewModel,
        observedQueueSize = observedQueueSize,
        queueCompletionKnown = type(observedQueueSize) == "number"
            and observedQueueSize <= 0
            or false,
        finalIdlePolls = 0,
        range = range,
        seenActiveWork = workKnown and active or false,
        startupGrace = STARTUP_GRACE_POLLS,
        delegateGrace = DELEGATE_GRACE_POLLS,
        bindingRemoved = false,
        playerBeyondRange = false,
        inactivePolls = 0,
    }

    if not suppressOutOfRange(record) then
        return false
    end
    craftingHolds[key] = record
    updatePlayerDistance(record)

    log(string.format(
        "Blocked folding for %s (range remains %.1f cm, reason=%s)",
        key,
        range,
        reason or "active queue"
    ))
    if active then
        maintainUnfoldedAnimation(record)
    end
    scheduleHoldWatch(record)
    return true
end

local function restoreAllCraftingHolds(reason)
    local records = {}
    for _, record in pairs(craftingHolds) do
        table.insert(records, record)
    end
    for _, record in ipairs(records) do
        restoreCraftingHold(record, reason)
    end
end

local function countCraftingHolds()
    local count = 0
    for key, record in pairs(craftingHolds) do
        if valid(record.component) then
            count = count + 1
        else
            craftingHolds[key] = nil
        end
    end
    return count
end

local function scanForActiveFabricators()
    local findOk, components = pcall(
        FindAllOf,
        "UWECrafterComponent"
    )
    if not findOk or not components then
        return
    end

    for _, component in pairs(components) do
        if isStandardFabricatorComponent(component) then
            local key = getObjectName(component)
            local completedComponent = completedCrafters[key]
            local suppressCompletedTransition = false
            if completedComponent then
                if not valid(completedComponent)
                    or not sameObject(completedComponent, component)
                then
                    completedCrafters[key] = nil
                else
                    local progressOk, inProgress = readBooleanMember(
                        component,
                        "bCraftingInProgress"
                    )
                    if progressOk and inProgress then
                        completedCrafters[key] = nil
                    else
                        suppressCompletedTransition = true
                    end
                end
            end

            if not suppressCompletedTransition then
                local workKnown, active = hasActiveWork(component, nil)
                if workKnown and active then
                    beginCraftingHold(
                        component,
                        "replicated active queue"
                    )
                end
            end
        end
    end
end

local function startHoldMonitor()
    if holdMonitorRunning then
        return
    end

    holdMonitorRunning = true
    holdMonitorGeneration = holdMonitorGeneration + 1
    local generation = holdMonitorGeneration

    local function poll()
        ExecuteWithDelay(GLOBAL_SCAN_INTERVAL_MS, function()
            ExecuteInGameThread(function()
                if not modEnabled
                    or not holdMonitorRunning
                    or generation ~= holdMonitorGeneration
                then
                    return
                end
                scanForActiveFabricators()
                poll()
            end)
        end)
    end

    poll()
end

local function stopHoldMonitor()
    holdMonitorRunning = false
    holdMonitorGeneration = holdMonitorGeneration + 1
end

local function resolveClearQueueFunction()
    if valid(clearQueueFunction) then
        return clearQueueFunction
    end

    local ok, result = pcall(
        StaticFindObject,
        CLEAR_QUEUE_FUNCTION
    )
    if ok and valid(result) then
        clearQueueFunction = result
        return result
    end
    return nil
end

local function patchQueueClearing()
    if not modEnabled then
        return false
    end

    local func = resolveClearQueueFunction()
    if not func then
        clearQueuePatched = false
        return false
    end

    local ok, result = pcall(function()
        local flags = func:GetFunctionFlags()
        local patchedFlags = policy.withoutFlag(
            flags,
            policy.FUNC_NATIVE
        )
        if patchedFlags ~= flags then
            func:SetFunctionFlags(patchedFlags)
        end
        return not policy.hasFlag(
            func:GetFunctionFlags(),
            policy.FUNC_NATIVE
        )
    end)

    clearQueuePatched = ok and result
    return clearQueuePatched
end

local function restoreQueueClearing()
    local func = resolveClearQueueFunction()
    if not func then
        clearQueuePatched = false
        return false
    end

    local ok = pcall(function()
        local flags = func:GetFunctionFlags()
        func:SetFunctionFlags(
            policy.withFlag(flags, policy.FUNC_NATIVE)
        )
    end)
    clearQueuePatched = false
    return ok
end

local function notifyLocal(message)
    local ok, result = pcall(function()
        local playerController = UEHelpers:GetPlayerController()
        if not valid(playerController) then
            return false
        end

        local pawn = playerController.Pawn
        if not valid(pawn) then
            return false
        end

        local messageLibrary = StaticFindObject(
            "/Script/UWEGameplayMessageRuntime."
                .. "Default__UWEGameplayMessageBPLibrary"
        )
        if not valid(messageLibrary) then
            return false
        end

        messageLibrary:NotifyLocalPlayerSimple(
            pawn,
            { TagName = FName("Notification.Info") },
            FText(message)
        )
        return true
    end)
    return ok and result
end

local function getCraftingOwnership(viewModel)
    local busyOk, isBusy = readBooleanMember(
        viewModel,
        "IsCraftingInProgress"
    )
    if not busyOk then
        if not warnedReadFailure then
            warnedReadFailure = true
            log("WARNING: could not read IsCraftingInProgress; "
                .. "leaving vanilla submission behavior in place")
        end
        return false, false, false
    end

    if not isBusy then
        return true, false, false
    end

    local localOk, isLocalOwner = readBooleanMember(
        viewModel,
        "IsLocalCraftingInProgress"
    )
    return true, true, localOk and isLocalOwner or false
end

local function invalidateRecipeParameter(recipeViewModelParam)
    if not recipeViewModelParam then
        return false
    end
    local ok = pcall(function()
        recipeViewModelParam:set(CreateInvalidObject())
    end)
    return ok
end

local function getFabricatorKey(viewModel)
    local ok, result = pcall(function()
        local crafter = getViewModelCrafter(viewModel)
        if valid(crafter) then
            return crafter:GetFullName()
        end
        return viewModel:GetFullName()
    end)
    if ok then
        return result
    end
    return "<unknown fabricator>"
end

local function onCraftFromRecipe(context, recipeViewModelParam)
    if not modEnabled then
        return
    end

    local contextOk, viewModel = pcall(function()
        return context:get()
    end)
    if not contextOk or not valid(viewModel) then
        return
    end

    local stateKnown, isBusy, isLocalOwner =
        getCraftingOwnership(viewModel)
    if stateKnown and isBusy and not isLocalOwner then
        notifyLocal("Fabricator in use!")
        if invalidateRecipeParameter(recipeViewModelParam) then
            log("Blocked remote recipe submission at "
                .. getFabricatorKey(viewModel))
            return
        end
        log("WARNING: recipe parameter could not be invalidated; "
            .. "left the existing player's queue untouched")
        return
    end

    pcall(function()
        local component = getViewModelCrafter(viewModel)
        clearCompletedCrafter(component)
        beginCraftingHold(
            component,
            "recipe submission",
            viewModel
        )
    end)
end

local function readHookNumber(parameter)
    if parameter == nil then
        return nil
    end

    local value = parameter
    pcall(function()
        value = parameter:get()
    end)
    return tonumber(value)
end

local function onCrafterQueueUpdated(
    context,
    queuedRecipeParam,
    queueSizeParam
)
    if not modEnabled then
        return
    end

    local contextOk, viewModel = pcall(function()
        return context:get()
    end)
    if not contextOk or not valid(viewModel) then
        return
    end

    local component = getViewModelCrafter(viewModel)
    if not isStandardFabricatorComponent(component) then
        return
    end

    local queueSize = readHookNumber(queueSizeParam)
    if type(queueSize) == "number" and queueSize > 0 then
        clearCompletedCrafter(component)
    end
    local key = getObjectName(component)
    log("Observed queue update for " .. key
        .. " (size=" .. tostring(queueSize) .. ")")
    local existing = craftingHolds[key]
    if existing and sameObject(existing.component, component) then
        existing.viewModel = viewModel
        if queueSize then
            existing.observedQueueSize = queueSize
            existing.queueCompletionKnown = queueSize <= 0
            existing.finalIdlePolls = 0
        end
    end

    local workKnown, active = hasActiveWork(
        component,
        viewModel,
        queueSize
    )
    if workKnown and active then
        beginCraftingHold(
            component,
            "queue update (size=" .. tostring(queueSize) .. ")",
            viewModel,
            queueSize
        )
    end
end

local function onForwardCraftingCompleted(context)
    if not modEnabled then
        return
    end

    local contextOk, viewModel = pcall(function()
        return context:get()
    end)
    if not contextOk or not valid(viewModel) then
        return
    end

    local component = getViewModelCrafter(viewModel)
    if not isStandardFabricatorComponent(component) then
        return
    end

    local key = getObjectName(component)
    local record = craftingHolds[key]
    if not record or not sameObject(record.component, component) then
        return
    end

    record.viewModel = viewModel
    local remaining = record.observedQueueSize
    if type(remaining) ~= "number" then
        local queueOk, queueSize = pcall(function()
            return tonumber(viewModel.QueueSize)
        end)
        if queueOk then
            remaining = queueSize
        end
    end
    if type(remaining) == "number" then
        remaining = math.max(0, remaining - 1)
        record.observedQueueSize = remaining
        record.queueCompletionKnown = remaining <= 0
        record.finalIdlePolls = 0
    end

    log("Observed craft completion for " .. key
        .. " (remaining=" .. tostring(remaining)
        .. ", complete=" .. tostring(record.queueCompletionKnown) .. ")")
end

local function unregisterSharedHook(path, preKey, postKey)
    local oldPre = ModRef:GetSharedVariable(preKey)
    local oldPost = ModRef:GetSharedVariable(postKey)
    if type(oldPre) == "number" and type(oldPost) == "number" then
        pcall(UnregisterHook, path, oldPre, oldPost)
    end
    ModRef:SetSharedVariable(preKey, nil)
    ModRef:SetSharedVariable(postKey, nil)
end

local staleAnimationHooks = {
    {
        name = "SetAnimationState",
        path = "/Script/UWECrafting.UWECrafterComponent:"
            .. "SetAnimationState",
    },
    {
        name = "PlayerOutOfRange",
        path = "/Script/UWECrafting.UWECrafterComponent:"
            .. "OnPlayerOutOfRange",
    },
    {
        name = "PlayerInRange",
        path = "/Script/UWECrafting.UWECrafterComponent:"
            .. "OnPlayerInRange",
    },
    {
        name = "RepAnimationState",
        path = "/Script/UWECrafting.UWECrafterComponent:"
            .. "OnRep_AnimationState",
    },
}

local function removeStaleAnimationHooks()
    for _, definition in ipairs(staleAnimationHooks) do
        unregisterSharedHook(
            definition.path,
            MOD_NAME .. ".Animation." .. definition.name .. ".Pre",
            MOD_NAME .. ".Animation." .. definition.name .. ".Post"
        )
    end
end

local function installCraftHook()
    if craftHookInstalled then
        return true
    end

    unregisterSharedHook(
        CRAFT_FROM_RECIPE_FUNCTION,
        SHARED_CRAFT_PRE,
        SHARED_CRAFT_POST
    )
    local ok, preId, postId = pcall(
        RegisterHook,
        CRAFT_FROM_RECIPE_FUNCTION,
        onCraftFromRecipe,
        function()
        end
    )

    if not ok then
        log("ERROR: could not install multiplayer craft guard: "
            .. tostring(preId))
        return false
    end

    craftHookInstalled = true
    ModRef:SetSharedVariable(SHARED_CRAFT_PRE, preId)
    ModRef:SetSharedVariable(SHARED_CRAFT_POST, postId)
    return true
end

local function installQueueHook()
    if queueHookInstalled then
        return true
    end

    unregisterSharedHook(
        QUEUE_UPDATED_FUNCTION,
        SHARED_QUEUE_PRE,
        SHARED_QUEUE_POST
    )
    local ok, preId, postId = pcall(
        RegisterHook,
        QUEUE_UPDATED_FUNCTION,
        onCrafterQueueUpdated,
        function()
        end
    )

    if not ok then
        log("ERROR: could not install queue-update folding hook: "
            .. tostring(preId))
        return false
    end

    queueHookInstalled = true
    ModRef:SetSharedVariable(SHARED_QUEUE_PRE, preId)
    ModRef:SetSharedVariable(SHARED_QUEUE_POST, postId)
    return true
end

local function installCompletedHook()
    if completedHookInstalled then
        return true
    end

    unregisterSharedHook(
        CRAFT_COMPLETED_FUNCTION,
        SHARED_COMPLETED_PRE,
        SHARED_COMPLETED_POST
    )
    local ok, preId, postId = pcall(
        RegisterHook,
        CRAFT_COMPLETED_FUNCTION,
        onForwardCraftingCompleted,
        function()
        end
    )

    if not ok then
        log("ERROR: could not install craft-completion folding hook: "
            .. tostring(preId))
        return false
    end

    completedHookInstalled = true
    ModRef:SetSharedVariable(SHARED_COMPLETED_PRE, preId)
    ModRef:SetSharedVariable(SHARED_COMPLETED_POST, postId)
    return true
end

local function probeCrafters()
    local findOk, components = pcall(
        FindAllOf,
        "UWECrafterComponent"
    )
    if not findOk or not components then
        log("probe: crafter enumeration unavailable")
        return
    end

    local count = 0
    for _, component in pairs(components) do
        if isStandardFabricatorComponent(component) then
            count = count + 1
            local workKnown, active = hasActiveWork(component)
            local record = craftingHolds[getObjectName(component)]
            local listener, delegate = getOutOfRangeDelegate(component)
            local bindingKnown, outOfRangeBound =
                hasOutOfRangeBinding(component, delegate)
            local stateOk, state = pcall(function()
                return component:GetCrafterAnimationState()
            end)
            log("probe fabricator " .. getObjectName(component)
                .. " workKnown=" .. tostring(workKnown)
                .. " active=" .. tostring(active)
                .. " reportedInRange="
                .. tostring(isPlayerInPhysicalRange(component))
                .. " range=" .. tostring(readRange(component))
                .. " distance="
                .. tostring(distanceFromLocalPlayer(component))
                .. " hold=" .. tostring(record ~= nil)
                .. " listener=" .. getObjectName(listener)
                .. " bindingKnown=" .. tostring(bindingKnown)
                .. " outOfRangeBound=" .. tostring(outOfRangeBound)
                .. " animationState="
                .. tostring(stateOk and state or "<unknown>"))
        end
    end
    log("probe: inspected " .. tostring(count)
        .. " standard fabricator(s)")
end

local function install()
    removeStaleAnimationHooks()

    local queueOk = patchQueueClearing()
    local guardOk = installCraftHook()
    local queueHookOk = installQueueHook()
    local completedHookOk = installCompletedHook()
    local classOk = resolveFabricatorClass() ~= nil

    startHoldMonitor()

    if queueOk
        and guardOk
        and queueHookOk
        and completedHookOk
        and classOk
    then
        log("Ready: persistent queues, multiplayer guard, and "
            .. "queue-aware folding are enabled")
    else
        log("WARNING: installation is incomplete (queue="
            .. tostring(queueOk) .. ", guard=" .. tostring(guardOk)
            .. ", queueHook=" .. tostring(queueHookOk)
            .. ", completedHook=" .. tostring(completedHookOk)
            .. ", class=" .. tostring(classOk) .. ")")
    end
    return queueOk
        and guardOk
        and queueHookOk
        and completedHookOk
        and classOk
end

local function printStatus()
    local nativeFlag = "<unavailable>"
    local func = resolveClearQueueFunction()
    if func then
        local ok, flags = pcall(function()
            return func:GetFunctionFlags()
        end)
        if ok then
            nativeFlag = tostring(
                policy.hasFlag(flags, policy.FUNC_NATIVE)
            )
        end
    end

    log(string.format(
        "status: enabled=%s queuePatch=%s craftGuard=%s queueHook=%s "
            .. "completedHook=%s "
            .. "holdMonitor=%s activeHolds=%d "
            .. "clearFunctionNative=%s",
        tostring(modEnabled),
        tostring(clearQueuePatched),
        tostring(craftHookInstalled),
        tostring(queueHookInstalled),
        tostring(completedHookInstalled),
        tostring(holdMonitorRunning),
        countCraftingHolds(),
        nativeFlag
    ))
end

RegisterConsoleCommandHandler("keepcrafting_status", function()
    printStatus()
    return true
end)

RegisterConsoleCommandHandler("keepcrafting_probe", function()
    probeCrafters()
    return true
end)

RegisterConsoleCommandHandler("keepcrafting_enable", function()
    modEnabled = true
    install()
    return true
end)

RegisterConsoleCommandHandler("keepcrafting_disable", function()
    modEnabled = false
    stopHoldMonitor()
    restoreAllCraftingHolds("mod disabled")
    restoreQueueClearing()
    log("Disabled; vanilla queue clearing and folding callbacks restored")
    return true
end)

install()
log("v" .. VERSION .. " loaded")
