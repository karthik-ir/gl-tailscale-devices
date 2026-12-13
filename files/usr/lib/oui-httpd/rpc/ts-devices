--[[
    @object-name: ts-devices
    @object-desc: Per-device Tailscale exit node policy (ts-devices plugin)

    A thin adapter: GL's web server cannot call plain ubus/rpcd objects, so
    this module passes each call to /usr/bin/ts-devices. All logic and all
    validation live in that engine. It is spawned with an argv array (no
    shell), so request data is never parsed as shell text.
--]]

local cjson = require "cjson"
local rpc = require "oui.rpc"

local M = {}

local CLI = "/usr/bin/ts-devices"

-- Run argv and return ok(bool), combined output.
--
-- GL replaces ngx.pipe with a shim (/usr/share/gl-ngx/oui-init.lua) that
-- forwards the command to a root helper and only returns its output: no exit
-- status, no set_timeouts(). So the exit status is appended by a tiny sh
-- wrapper. Arguments stay separate argv entries ("$@"), never shell text.
local RC_MARK = "__ts_devices_rc="
local function run(argv, timeout_ms)
    local wrapped = { "/bin/sh", "-c", '"$@"; echo "' .. RC_MARK .. '$?"', "sh" }
    for _, a in ipairs(argv) do wrapped[#wrapped + 1] = a end

    local proc, err = ngx.pipe.spawn(wrapped, {
        merge_stderr = true,
        stdout_read_timeout = timeout_ms or 5000,
    })
    if not proc then
        ngx.log(ngx.ERR, "ts-devices: spawn failed: ", tostring(err))
        return false, err or "spawn failed"
    end
    local out = proc:stdout_read_all() or ""
    -- the shim hands back stdout first, then stderr: the marker can be followed
    -- by error text, so look for it anywhere and keep both sides
    local from, to, rc = out:find(RC_MARK .. "(%d+)")
    if not rc then
        ngx.log(ngx.ERR, "ts-devices: no exit status (timeout?)")
        return false, out, ""
    end
    return tonumber(rc) == 0, out:sub(1, from - 1), out:sub(to + 1)
end

local function trim(s) return (s or ""):gsub("^%s+", ""):gsub("%s+$", "") end

local function failure(out, err)
    local msg = trim((out or "") .. (err or ""))
    return { err_code = -1, err_msg = msg ~= "" and msg or "failed" }
end

-- Engine commands that print JSON (the engine allows up to ~10s for Tailscale)
local function read(cmd)
    local ok, out, err = run({ CLI, cmd, "--json" }, 20000)
    local okj, data = pcall(cjson.decode, ok and out or "")
    if not okj or type(data) ~= "table" then return failure(out, err) end
    return data
end

--[[
    @method-type: call
    @method-name: get_status
    @method-desc: Plugin settings plus health of the routing rules and exit node
    @in-example:  {"jsonrpc":"2.0","id":1,"method":"call","params":["","ts-devices","get_status",{}]}
--]]
function M.get_status() return read("status") end

--[[
    @method-type: call
    @method-name: get_devices
    @method-desc: Known devices (GL client list plus configured entries) with their effective policy
    @in-example:  {"jsonrpc":"2.0","id":1,"method":"call","params":["","ts-devices","get_devices",{}]}
--]]
function M.get_devices() return read("devices") end

--[[
    @method-type: call
    @method-name: set_device
    @method-desc: Set a device's policy and apply immediately

    @in  string  mac      Device MAC address
    @in  string  policy   tailscale | direct | default (remove the entry)
    @in  string  ?name    Optional label stored with the entry
    @in-example:  {"jsonrpc":"2.0","id":1,"method":"call","params":["","ts-devices","set_device",{"mac":"AA:BB:CC:DD:EE:FF","policy":"direct"}]}
--]]
function M.set_device(params)
    params = params or {}
    for k, v in pairs(params) do
        if (k ~= "mac" and k ~= "policy" and k ~= "name") or type(v) ~= "string" then
            return rpc.ERROR_CODE_INVALID_PARAMS, "invalid parameter " .. tostring(k)
        end
    end
    -- the engine validates the values
    local argv = { CLI, "-q", "set", params.mac or "", params.policy or "" }
    if params.name and params.name ~= "" then argv[#argv + 1] = params.name end
    local ok, out, err = run(argv, 40000)
    if not ok then return failure(out, err) end
    return {}
end

--[[
    @method-type: call
    @method-name: set_config
    @method-desc: Change plugin settings (any subset) and apply once

    @in  bool    ?enabled
    @in  string  ?default_policy  tailscale | direct
    @in  bool    ?tailnet_access
    @in  bool    ?router_direct
    @in  bool    ?killswitch
    @in-example:  {"jsonrpc":"2.0","id":1,"method":"call","params":["","ts-devices","set_config",{"tailnet_access":false}]}
--]]
function M.set_config(params)
    local argv = { CLI, "-q", "option" }
    for k, v in pairs(params or {}) do
        if type(v) == "boolean" then v = v and "1" or "0" end
        if type(v) ~= "string" then
            return rpc.ERROR_CODE_INVALID_PARAMS, "invalid " .. tostring(k)
        end
        argv[#argv + 1] = tostring(k)
        argv[#argv + 1] = v
    end
    if #argv == 3 then return rpc.ERROR_CODE_INVALID_PARAMS, "nothing to set" end
    -- the engine accepts only known keys with valid values
    local ok, out, err = run(argv, 40000)
    if not ok then return failure(out, err) end
    return {}
end

return M
