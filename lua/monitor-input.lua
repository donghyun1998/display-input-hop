-- 같은 폴더에 설치된 monitor-input 프로그램으로 모니터 입력을 읽고 바꾼다

local log = require("display-input-hop.log")

local PROGRAM_PATH = hs.configdir .. "/display-input-hop/monitor-input"

local runningTasks = {} -- Lua 가 거둬 가면 콜백이 오지 않으므로 끝날 때까지 붙잡아 둔다

local function run(arguments, onExit)
  local task
  local function finish(exitCode, stdout, stderr)
    runningTasks[task] = nil
    onExit(exitCode == 0, stdout, stderr)
  end

  task = hs.task.new(PROGRAM_PATH, finish, arguments)
  runningTasks[task] = true
  if not task:start() then finish(-1, "", "cannot run " .. PROGRAM_PATH) end
end

-- 모니터가 답하지 않으면 onRead(nil)
local function read(onRead)
  run({ "get" }, function(isSuccess, stdout)
    onRead(isSuccess and tonumber(stdout) or nil)
  end)
end

local function change(input, onFinished)
  local inputCode = string.format("0x%02X", input)
  run({ "set", inputCode }, function(isSuccess, _, stderr)
    log.append(string.format("input %s: %s %s", inputCode, tostring(isSuccess), stderr))
    if not isSuccess then hs.alert.show("모니터 입력을 바꾸지 못했습니다") end
    onFinished()
  end)
end

return { read = read, change = change }
