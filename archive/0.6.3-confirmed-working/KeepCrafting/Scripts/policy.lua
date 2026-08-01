local policy = {}

policy.FUNC_NATIVE = 0x00000400

function policy.hasFlag(flags, flag)
    if type(flags) ~= "number" or type(flag) ~= "number" or flag <= 0 then
        return false
    end
    return math.floor(flags / flag) % 2 == 1
end

function policy.withoutFlag(flags, flag)
    if policy.hasFlag(flags, flag) then
        return flags - flag
    end
    return flags
end

function policy.withFlag(flags, flag)
    if policy.hasFlag(flags, flag) then
        return flags
    end
    return flags + flag
end

-- "local" means that the active craft belongs to this local player. The
-- owner must remain able to add items or it would be impossible to build a
-- queue while the first item is fabricating. A non-owner is always blocked;
-- never clear another player's queue as a fallback.
function policy.chooseSubmissionAction(isBusy, isLocalOwner)
    if not isBusy or isLocalOwner then
        return "allow"
    end
    return "block"
end

return policy

