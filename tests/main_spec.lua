package.path = "KeepCrafting/Scripts/?.lua;" .. package.path

local function equal(actual, expected, label)
    if actual ~= expected then
        error(string.format(
            "%s: expected %s, got %s",
            label,
            tostring(expected),
            tostring(actual)
        ))
    end
end

local function object(isValid, fullName)
    local result = {
        IsValid = function()
            return isValid ~= false
        end,
    }
    function result:GetFullName()
        return fullName or tostring(self)
    end
    return result
end

local clearFunction = object(true, "ClearCrafterQueue Function")
clearFunction.flags = 0x00000401
function clearFunction:GetFunctionFlags()
    return self.flags
end
function clearFunction:SetFunctionFlags(flags)
    self.flags = flags
end

local fabricatorClass = object(true, "SN2Fabricator Class")
local baseLockClass = object(true, "UWEBaseCellLockComponent Class")
local baseA = object(true, "UWESculpturalBaseActor TestWorld.Base_A")
local baseB = object(true, "UWESculpturalBaseActor TestWorld.Base_B")
local currentPlayerBase = baseA

local notificationCount = 0
local messageLibrary = object(true, "Message Library")
function messageLibrary:NotifyLocalPlayerSimple()
    notificationCount = notificationCount + 1
end

local localPawn = object(true, "SN2PlayerCharacter Local")
localPawn.location = { X = 1000, Y = 0, Z = 0 }
function localPawn:K2_GetActorLocation()
    return self.location
end

local playerController = object(true, "SN2PlayerController Local")
playerController.Pawn = localPawn
function playerController:GetBasePlayerIsIn()
    return currentPlayerBase
end

package.preload.UEHelpers = function()
    return {
        GetPlayerController = function()
            return playerController
        end,
    }
end

local function makeBaseLock(base, name)
    local lock = object(
        true,
        "UWEBaseCellLockComponent " .. name
    )
    function lock:GetBase()
        return base
    end
    return lock
end

local function makeOwner(name, isFabricator, base)
    local result = object(true, name)
    result.location = { X = 0, Y = 0, Z = 0 }
    result.lock = makeBaseLock(base, name .. ".BaseLock")
    function result:IsA(class)
        return isFabricator and class == fabricatorClass
    end
    function result:GetComponentByClass(class)
        if class == baseLockClass then
            return self.lock
        end
        return object(false)
    end
    function result:K2_GetActorLocation()
        return self.location
    end
    result.lock.GetOwner = function()
        return result
    end
    return result
end

local function makeMulticastDelegate()
    local result = { bindings = {} }

    function result:GetBindings()
        return self.bindings
    end

    function result:Add(target, functionName)
        table.insert(self.bindings, {
            Object = target,
            FunctionName = functionName,
        })
    end

    function result:Remove(target, functionName)
        for index = #self.bindings, 1, -1 do
            local binding = self.bindings[index]
            if binding.Object == target
                and tostring(binding.FunctionName) == tostring(functionName)
            then
                table.remove(self.bindings, index)
            end
        end
    end

    function result:Broadcast(...)
        local bindings = {}
        for index, binding in ipairs(self.bindings) do
            bindings[index] = binding
        end
        for _, binding in ipairs(bindings) do
            binding.Object[binding.FunctionName](binding.Object, ...)
        end
    end

    return result
end

local function makeCrafter(name, owner)
    local result = object(
        true,
        "UWECrafterComponent " .. name
    )
    result.active = false
    result.bCraftingInProgress = false
    result.bPlayerInRange = false
    result.PlayerInRangeMaxRange = 300
    result.currentAnimationState = 3
    result.animationRequestCount = 0
    result.outOfRangeCount = 0
    result.inRangeCount = 0
    result.ActiveCrafts = {
        GetArrayNum = function()
            -- The live game retains inactive entries here. A non-zero array
            -- length must never be treated as proof of queued work.
            return 1
        end,
    }
    function result:GetOwner()
        return owner
    end
    function result:IsCrafterBusy()
        return self.active
    end
    function result:SetAnimationState(state, forceImmediate)
        self.animationRequestCount = self.animationRequestCount + 1
        self.lastAnimationState = state
        self.lastForceImmediate = forceImmediate
        self.currentAnimationState = state
    end
    function result:GetCrafterAnimationState()
        return self.currentAnimationState
    end
    function result:OnPlayerInRange()
        self.inRangeCount = self.inRangeCount + 1
        self.bPlayerInRange = true
    end
    function result:OnPlayerOutOfRange()
        self.outOfRangeCount = self.outOfRangeCount + 1
        self.bPlayerInRange = false
        self:SetAnimationState(3, false)
    end

    local listener = object(
        true,
        "UWEListenPlayerInRange " .. name .. ".Listener"
    )
    listener.InRangeCallback = makeMulticastDelegate()
    listener.OutOfRangeCallback = makeMulticastDelegate()
    listener.InRangeCallback:Add(result, "OnPlayerInRange")
    listener.OutOfRangeCallback:Add(result, "OnPlayerOutOfRange")
    result.ListenPlayerInRange = listener
    owner.CrafterComponent = result
    return result
end

local function wrapperForCrafter(component)
    local wrapper = object(true, component:GetFullName())
    return setmetatable(wrapper, { __index = component })
end

local function hasOutOfRangeBinding(component)
    for _, binding in ipairs(
        component.ListenPlayerInRange.OutOfRangeCallback:GetBindings()
    ) do
        if binding.Object == component
            and tostring(binding.FunctionName) == "OnPlayerOutOfRange"
        then
            return true
        end
    end
    return false
end

local fabricatorA = makeCrafter(
    "TestWorld.Fabricator_A.Crafter",
    makeOwner("BP_Fabricator_C TestWorld.Fabricator_A", true, baseA)
)
local fabricatorB = makeCrafter(
    "TestWorld.Fabricator_B.Crafter",
    makeOwner("BP_Fabricator_C TestWorld.Fabricator_B", true, baseB)
)
local fabricatorC = makeCrafter(
    "TestWorld.Fabricator_C.Crafter",
    makeOwner("BP_Fabricator_C TestWorld.Fabricator_C", true, baseA)
)
local refinery = makeCrafter(
    "TestWorld.Refinery_A.Crafter",
    makeOwner("SN2Refinery TestWorld.Refinery_A", false, baseA)
)
local modificationStation = makeCrafter(
    "TestWorld.ModificationStation_A.Crafter",
    makeOwner(
        "BP_ModificationStation_C TestWorld.ModificationStation_A",
        true,
        baseA
    )
)
local foundCrafters = {
    fabricatorA,
    fabricatorB,
    fabricatorC,
    refinery,
    modificationStation,
}

local registeredHooks = {}
local consoleCommands = {}
local shared = {
    ["KeepCrafting.Animation.SetAnimationState.Pre"] = 201,
    ["KeepCrafting.Animation.SetAnimationState.Post"] = 202,
}
local delayedCallbacks = {}
local unregisteredPaths = {}
local nextHookId = 100

ModRef = {
    GetSharedVariable = function(_, key)
        return shared[key]
    end,
    SetSharedVariable = function(_, key, value)
        shared[key] = value
    end,
}

function StaticFindObject(path)
    if path:find("ClearCrafterQueue", 1, true) then
        return clearFunction
    end
    if path:find("UWEGameplayMessageBPLibrary", 1, true) then
        return messageLibrary
    end
    if path:find("SN2Fabricator", 1, true) then
        return fabricatorClass
    end
    if path:find("UWEBaseCellLockComponent", 1, true) then
        return baseLockClass
    end
    return object(false)
end

function FindAllOf(className)
    if className == "UWECrafterComponent" then
        return foundCrafters
    end
    if className == "UWEBaseCellLockComponent" then
        local locks = {}
        for _, component in ipairs(foundCrafters) do
            table.insert(locks, component:GetOwner().lock)
        end
        return locks
    end
    return {}
end

function RegisterHook(path, pre, post)
    nextHookId = nextHookId + 2
    registeredHooks[path] = { pre = pre, post = post }
    return nextHookId - 1, nextHookId
end

function UnregisterHook(path)
    unregisteredPaths[path] = true
end

function RegisterConsoleCommandHandler(name, callback)
    consoleCommands[name] = callback
end

function ExecuteInGameThread(callback)
    callback()
end

function ExecuteWithDelay(_, callback)
    table.insert(delayedCallbacks, callback)
end

function CreateInvalidObject()
    return object(false)
end

function FName(value)
    return value
end

function FText(value)
    return value
end

local function contextFor(value)
    return {
        get = function()
            return value
        end,
    }
end

local function recipeParam()
    local result = { value = object() }
    function result:set(value)
        self.value = value
    end
    return result
end

local function numberParam(value)
    return {
        get = function()
            return value
        end,
    }
end

local function takeLatestDelayed()
    local callback = table.remove(delayedCallbacks, #delayedCallbacks)
    if callback then
        callback()
    end
end

local function takeOldestDelayed()
    local callback = table.remove(delayedCallbacks, 1)
    if callback then
        callback()
    end
end

local function viewModelFor(component, busy, localOwner)
    local result = object(true, "SN2FabricatorViewModel Test")
    result.CrafterComponent = component
    result.IsCraftingInProgress = busy
    result.IsLocalCraftingInProgress = localOwner
    result.QueueSize = 0
    result.clearCount = 0
    function result:ClearCrafterQueue()
        self.clearCount = self.clearCount + 1
    end
    return result
end

dofile("KeepCrafting/Scripts/main.lua")

equal(clearFunction.flags, 0x00000001, "menu-close clear patched")
equal(
    unregisteredPaths[
        "/Script/UWECrafting.UWECrafterComponent:SetAnimationState"
    ],
    true,
    "rejected animation hook removed"
)

local craftPath =
    "/Script/Subnautica2.SN2FabricatorViewModel:CraftFromRecipe"
local craftHook = registeredHooks[craftPath]
equal(type(craftHook), "table", "craft hook registered")
local queuePath =
    "/Script/Subnautica2.SN2FabricatorViewModel:OnCrafterQueueUpdated"
local queueHook = registeredHooks[queuePath]
equal(type(queueHook), "table", "queue-update hook registered")
local completedPath =
    "/Script/Subnautica2.SN2FabricatorViewModel:ForwardCraftingCompleted"
local completedHook = registeredHooks[completedPath]
equal(type(completedHook), "table", "craft-completion hook registered")
equal(
    registeredHooks[
        "/Script/Subnautica2.SN2Fabricator:OnCraftingCompleted"
    ],
    nil,
    "unsafe fabricator actor completion hook is not registered"
)

local initialMonitor = table.remove(delayedCallbacks, 1)
equal(type(initialMonitor), "function", "global monitor scheduled")
initialMonitor()
equal(
    hasOutOfRangeBinding(fabricatorA),
    true,
    "stale inactive ActiveCrafts entry does not block idle folding"
)
equal(
    hasOutOfRangeBinding(fabricatorB),
    true,
    "global scan leaves every idle fabricator callback intact"
)
equal(
    hasOutOfRangeBinding(modificationStation),
    true,
    "modification station is excluded from folding control"
)

local firstCraftViewModel =
    viewModelFor(fabricatorA, false, false)
localPawn.location = { X = 100, Y = 0, Z = 0 }
fabricatorA:OnPlayerInRange()
fabricatorA.currentAnimationState = 0
firstCraftViewModel.QueueSize = 2
local inRangeBeforeQueueUpdate = fabricatorA.inRangeCount
local requestsBeforeQueueUpdate = fabricatorA.animationRequestCount
queueHook.pre(
    contextFor(firstCraftViewModel),
    recipeParam(),
    numberParam(2)
)
equal(
    fabricatorA.PlayerInRangeMaxRange,
    300,
    "first queue update leaves the native game-set range unchanged"
)
equal(
    hasOutOfRangeBinding(fabricatorA),
    false,
    "first queue update blocks the native folding callback"
)
equal(
    fabricatorA.inRangeCount,
    inRangeBeforeQueueUpdate,
    "normal queue update does not restart the in-range transition"
)
equal(
    fabricatorA.animationRequestCount,
    requestsBeforeQueueUpdate,
    "queue update preserves vanilla ReadyToStartCraft animation"
)

fabricatorA.active = true
fabricatorA.bCraftingInProgress = true
firstCraftViewModel.IsCraftingInProgress = true
fabricatorA.currentAnimationState = 1
local requestsBeforeSpawnProxy = fabricatorA.animationRequestCount
takeLatestDelayed()
equal(
    fabricatorA.PlayerInRangeMaxRange,
    300,
    "active queue watcher never changes fold distance"
)
equal(
    hasOutOfRangeBinding(fabricatorA),
    false,
    "active queue keeps folding callback detached"
)
equal(
    fabricatorA.animationRequestCount,
    requestsBeforeSpawnProxy,
    "watcher preserves vanilla ReadyToSpawnProxy animation"
)
fabricatorA.currentAnimationState = 2
fabricatorA.bCraftingInProgress = false
firstCraftViewModel.IsCraftingInProgress = false
local wrappedFabricatorA = wrapperForCrafter(fabricatorA)
local wrappedViewModel = viewModelFor(wrappedFabricatorA, false, true)
wrappedViewModel.QueueSize = 0
local callbacksBeforeWrapperUpdate = #delayedCallbacks
queueHook.pre(
    contextFor(wrappedViewModel),
    recipeParam(),
    numberParam(0)
)
equal(
    #delayedCallbacks,
    callbacksBeforeWrapperUpdate,
    "same Unreal crafter wrapper reuses the existing watcher"
)
takeLatestDelayed()
equal(
    hasOutOfRangeBinding(fabricatorA),
    false,
    "physical busy state blocks folding during an item transition"
)
fabricatorA.bCraftingInProgress = true
firstCraftViewModel.IsCraftingInProgress = true
firstCraftViewModel.QueueSize = 5
queueHook.pre(
    contextFor(firstCraftViewModel),
    recipeParam(),
    numberParam(4)
)

fabricatorA.bPlayerInRange = false
fabricatorA.currentAnimationState = 3
local inRangeBeforeInteractionRepair = fabricatorA.inRangeCount
local requestsBeforeInteractionRepair =
    fabricatorA.animationRequestCount
takeLatestDelayed()
equal(
    fabricatorA.animationRequestCount,
    requestsBeforeInteractionRepair + 1,
    "watcher repairs animation interrupted by another interaction"
)
equal(
    fabricatorA.inRangeCount,
    inRangeBeforeInteractionRepair + 1,
    "late fold recovery invokes the native in-range transition"
)
equal(
    fabricatorA.lastAnimationState,
    2,
    "interaction repair restores Busy while player remains in range"
)

local requestsBeforeStablePoll = fabricatorA.animationRequestCount
takeLatestDelayed()
equal(
    fabricatorA.animationRequestCount,
    requestsBeforeStablePoll,
    "watcher does not restart an uninterrupted Busy animation"
)

localPawn.location = { X = 1000, Y = 0, Z = 0 }
local outOfRangeBeforeExit = fabricatorA.outOfRangeCount
fabricatorA.ListenPlayerInRange.OutOfRangeCallback:Broadcast()
equal(
    fabricatorA.outOfRangeCount,
    outOfRangeBeforeExit,
    "leaving the native radius cannot fold during active queue"
)
takeLatestDelayed()
equal(
    hasOutOfRangeBinding(fabricatorA),
    false,
    "folding remains blocked after player leaves radius"
)

-- A container can expose the normal between-item progress drop for longer
-- than one completion grace window. The physical crafter remains busy, so the
-- watcher must not restore folding even with stale queue/view-model values.
fabricatorA.bCraftingInProgress = false
firstCraftViewModel.IsCraftingInProgress = true
for _ = 1, 6 do
    takeLatestDelayed()
end
equal(
    hasOutOfRangeBinding(fabricatorA),
    false,
    "container-open item transition cannot restore folding"
)

-- Live evidence shows the view-model queue/progress values remain stale, but
-- the physical fabricator's IsCrafterBusy() becomes false only after its last
-- item. That per-component state must restore folding after a stable idle.
fabricatorA.active = false
fabricatorA.bCraftingInProgress = false
firstCraftViewModel.IsCraftingInProgress = true
firstCraftViewModel.QueueSize = 5
takeLatestDelayed()
takeLatestDelayed()
equal(
    hasOutOfRangeBinding(fabricatorA),
    false,
    "brief final idle transition does not fold early"
)
takeLatestDelayed()
equal(
    fabricatorA.PlayerInRangeMaxRange,
    300,
    "queue completion still leaves native range unchanged"
)
equal(
    hasOutOfRangeBinding(fabricatorA),
    true,
    "physical crafter idle restores callback despite stale queue/view-model"
)
equal(
    fabricatorA.outOfRangeCount,
    outOfRangeBeforeExit + 1,
    "queue completion invokes native out-of-range behavior"
)
equal(
    fabricatorA.lastAnimationState,
    3,
    "queue completion folds when beyond native range"
)
equal(
    fabricatorA.lastForceImmediate,
    false,
    "queue-complete fold preserves transition"
)

-- Native folding can briefly make an idle component report busy again. The
-- replicated-queue scan must not create a new hold until real crafting starts.
local inRangeBeforeCompletedScan = fabricatorA.inRangeCount
fabricatorA.active = true
fabricatorA.bCraftingInProgress = false
takeOldestDelayed()
equal(
    hasOutOfRangeBinding(fabricatorA),
    true,
    "completed fabricator ignores stale busy recovery scan"
)
equal(
    fabricatorA.inRangeCount,
    inRangeBeforeCompletedScan,
    "completed recovery scan cannot reopen the fabricator"
)

fabricatorA.active = true
fabricatorA.bCraftingInProgress = true
localPawn.location = { X = 100, Y = 0, Z = 0 }
fabricatorA:OnPlayerInRange()
firstCraftViewModel.IsCraftingInProgress = true
firstCraftViewModel.IsLocalCraftingInProgress = true
firstCraftViewModel.QueueSize = 0
craftHook.pre(
    contextFor(firstCraftViewModel),
    recipeParam()
)
equal(
    fabricatorA.PlayerInRangeMaxRange,
    300,
    "active queue can begin a new callback hold"
)
currentPlayerBase = baseB
takeLatestDelayed()
equal(
    hasOutOfRangeBinding(fabricatorA),
    false,
    "base changes do not fold a fabricator with queued work"
)
local foldCountBeforeInRangeCompletion = fabricatorA.outOfRangeCount
fabricatorA.active = false
fabricatorA.bCraftingInProgress = false
firstCraftViewModel.IsCraftingInProgress = false
takeLatestDelayed()
equal(
    hasOutOfRangeBinding(fabricatorA),
    true,
    "in-range queue completion restores folding callback"
)
equal(
    fabricatorA.outOfRangeCount,
    foldCountBeforeInRangeCompletion,
    "in-range queue completion does not force a fold"
)

local otherBaseViewModel =
    viewModelFor(fabricatorB, false, false)
fabricatorB:OnPlayerInRange()
craftHook.pre(
    contextFor(otherBaseViewModel),
    recipeParam()
)
equal(
    fabricatorB.PlayerInRangeMaxRange,
    300,
    "another fabricator keeps its own native range"
)
equal(
    hasOutOfRangeBinding(fabricatorB),
    false,
    "another fabricator receives an independent folding hold"
)
fabricatorB.active = true
fabricatorB.bCraftingInProgress = true
currentPlayerBase = baseA
takeLatestDelayed()
equal(
    hasOutOfRangeBinding(fabricatorB),
    false,
    "active queue remains held independently of player base"
)
fabricatorB.active = false
fabricatorB.bCraftingInProgress = false
takeLatestDelayed()
equal(
    hasOutOfRangeBinding(fabricatorB),
    true,
    "another fabricator restores callback after its queue finishes"
)

local refineryViewModel =
    viewModelFor(refinery, false, false)
craftHook.pre(
    contextFor(refineryViewModel),
    recipeParam()
)
equal(
    refinery.PlayerInRangeMaxRange,
    300,
    "non-fabricator range remains vanilla"
)
equal(
    hasOutOfRangeBinding(refinery),
    true,
    "non-fabricator folding callback remains vanilla"
)

consoleCommands.keepcrafting_probe()

local remoteCrafter = object(
    true,
    "UWECrafterComponent Remote.Crafter"
)
local remoteViewModel =
    viewModelFor(remoteCrafter, true, false)
local blockedRecipe = recipeParam()
craftHook.pre(contextFor(remoteViewModel), blockedRecipe)
equal(blockedRecipe.value:IsValid(), false, "remote recipe invalidated")
equal(notificationCount, 1, "busy notification shown")
equal(remoteViewModel.clearCount, 0, "remote queue preserved")

local ownerViewModel =
    viewModelFor(fabricatorA, true, true)
fabricatorA.active = true
fabricatorA.bCraftingInProgress = true
local ownerRecipe = recipeParam()
craftHook.pre(contextFor(ownerViewModel), ownerRecipe)
equal(ownerRecipe.value:IsValid(), true, "queue owner remains allowed")
equal(notificationCount, 1, "owner receives no busy notification")
equal(
    hasOutOfRangeBinding(fabricatorA),
    false,
    "queue owner submission keeps folding blocked"
)

playerController.Pawn = object(false)
local fallbackRecipe = recipeParam()
craftHook.pre(contextFor(remoteViewModel), fallbackRecipe)
equal(fallbackRecipe.value:IsValid(), false, "remote submission still blocked")
equal(remoteViewModel.clearCount, 0, "fallback never clears old queue")
equal(
    clearFunction.flags,
    0x00000001,
    "queue persistence remains patched after remote block"
)
playerController.Pawn = localPawn

currentPlayerBase = baseA
fabricatorC.active = true
fabricatorC.bCraftingInProgress = true
local secondViewModel =
    viewModelFor(fabricatorC, true, true)
craftHook.pre(contextFor(secondViewModel), recipeParam())
equal(
    fabricatorA.PlayerInRangeMaxRange,
    300,
    "first active fabricator retains native range"
)
equal(
    fabricatorC.PlayerInRangeMaxRange,
    300,
    "second active fabricator retains native range"
)
equal(
    hasOutOfRangeBinding(fabricatorA),
    false,
    "first active fabricator remains independently held"
)
equal(
    hasOutOfRangeBinding(fabricatorC),
    false,
    "second active fabricator receives independent hold"
)

consoleCommands.keepcrafting_disable()
equal(clearFunction.flags, 0x00000401, "disable restores vanilla clear")
equal(
    fabricatorA.PlayerInRangeMaxRange,
    300,
    "disable leaves first fabricator range unchanged"
)
equal(
    fabricatorC.PlayerInRangeMaxRange,
    300,
    "disable leaves second fabricator range unchanged"
)
equal(
    hasOutOfRangeBinding(fabricatorA),
    true,
    "disable restores first folding callback"
)
equal(
    hasOutOfRangeBinding(fabricatorC),
    true,
    "disable restores second folding callback"
)

consoleCommands.keepcrafting_enable()
equal(clearFunction.flags, 0x00000001, "enable reapplies persistent clear")

print("main_spec: all tests passed")
