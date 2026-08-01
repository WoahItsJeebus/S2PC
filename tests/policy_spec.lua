package.path = "KeepCrafting/Scripts/?.lua;" .. package.path

local policy = require("policy")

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

equal(
    policy.hasFlag(0x00000401, policy.FUNC_NATIVE),
    true,
    "native flag detected"
)
equal(
    policy.hasFlag(0x00000001, policy.FUNC_NATIVE),
    false,
    "missing native flag detected"
)
equal(
    policy.withoutFlag(0x00000401, policy.FUNC_NATIVE),
    0x00000001,
    "native flag removed"
)
equal(
    policy.withoutFlag(0x00000001, policy.FUNC_NATIVE),
    0x00000001,
    "flag removal idempotent"
)
equal(
    policy.withFlag(0x00000001, policy.FUNC_NATIVE),
    0x00000401,
    "native flag restored"
)
equal(
    policy.withFlag(0x00000401, policy.FUNC_NATIVE),
    0x00000401,
    "flag restore idempotent"
)

equal(
    policy.chooseSubmissionAction(false, false, true),
    "allow",
    "idle fabricator"
)
equal(
    policy.chooseSubmissionAction(true, true, true),
    "allow",
    "queue owner"
)
equal(
    policy.chooseSubmissionAction(true, false, true),
    "block",
    "remote player with notification"
)
equal(
    policy.chooseSubmissionAction(true, false, false),
    "block",
    "remote player without notification still cannot replace queue"
)

print("policy_spec: all tests passed")
