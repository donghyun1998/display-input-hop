-- 모니터에 지금 입력을 물어본다. KVM 이 없어도 쓸 수 있다

local monitorInput = require("display-input-hop.monitor-input")

local POLL_SECONDS = 2

local function createInputDetector(macInput)
  local pendingCallbacks = {}

  -- 답이 없을 때 PC 로 단정하면 연결이 잠깐 불안해도 화면이 바뀐다
  local function getHost(input)
    if not input then return "unknown" end
    return input == macInput and "mac" or "pc"
  end

  -- 모니터는 한 번에 한 질문만 받을 수 있어, 묻는 동안 들어온 요청은 같은 답을 나눠 받는다
  local function detectHost(onDetected)
    table.insert(pendingCallbacks, onDetected)
    if #pendingCallbacks > 1 then return end

    monitorInput.read(function(input)
      local callbacks = pendingCallbacks
      pendingCallbacks = {}
      for _, callback in ipairs(callbacks) do callback(getHost(input)) end
    end)
  end

  local function watch(onMaybeChanged)
    return { hs.timer.doEvery(POLL_SECONDS, onMaybeChanged) }
  end

  return { detectHost = detectHost, watch = watch }
end

return createInputDetector
