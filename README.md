# display-input-hop

**모니터 한 대를 맥북과 PC가 같이 쓸 때, 클릭 한 번으로 오가게 해 준다.**

![맥을 쓸 때, 그냥 PC로 넘겼을 때, display-input-hop을 쓸 때 화면 비교](docs/how-it-works.svg)

모니터를 PC로 넘겨도 macOS는 모니터가 계속 연결된 줄 안다. 그래서 창과 커서가 안 보이는 화면에 남는다.
display-input-hop은 모니터가 넘어간 것을 감지해 맥북 화면만 쓰게 하고, 돌아오면 원래 해상도와 배치로 되돌린다.

![메뉴 막대 버튼이나 단축키로 맥과 PC를 오간다](docs/toggle.svg)

- 메뉴 막대 버튼이나 단축키로 모니터 입력을 바꾼다.
- 모니터에 달린 버튼으로 넘겨도 맥 화면이 똑같이 정리된다.
- KVM이 없는 모니터에서도 쓸 수 있다.

## 필요한 것

- Apple Silicon 맥북
- [Hammerspoon](https://www.hammerspoon.org) (맥을 스크립트로 조종하는 무료 앱)
- Xcode Command Line Tools: `xcode-select --install`
- DDC/CI를 지원하는 모니터 (화면 케이블로 모니터를 조종하는 표준)

MacBook Pro 14 (M3 Pro, macOS 27)와 Alienware AW3926QW에서 확인했다. 맥은 HDMI, PC는 DP로 연결했다.
다른 환경에서 써 봤다면 이슈로 결과를 알려 달라.

## 시작하기

### 1. 설치하기

```bash
git clone https://github.com/donghyun1998/display-input-hop.git
cd display-input-hop
./install.sh
```

### 2. 모니터 이름과 입력 값 찾기

Hammerspoon 콘솔에 아래 줄을 넣으면 모니터 이름이 나온다.

```lua
for _, screen in ipairs(hs.screen.allScreens()) do print(screen:name()) end
```

터미널에서 아래 명령을 실행하면 입력 값이 나온다. `(current)`가 지금 맥이 쓰는 입력이다.

```console
$ ~/.hammerspoon/display-input-hop/monitor-input list
0x1B  vendor specific
0x0F  DP 1
0x11  HDMI 1  (current)
0x12  HDMI 2
```

### 3. 설정 넣기

`~/.hammerspoon/init.lua`에 찾은 값을 적는다.

```lua
require("display-input-hop").start({
  monitor = "AW3926QW",
  inputs = { mac = "0x11", pc = "0x0F" },
  detect = { type = "input" },
  mirrorMode = { w = 1512, h = 982 },
  hotkey = { { "ctrl", "alt", "cmd" }, "K" },
})
```

Hammerspoon 메뉴에서 Reload Config를 누르면 메뉴 막대에 `MAC` 버튼이 생긴다.
**KVM 모니터라면 아래 안내를 따라 `detect`를 `usb`로 바꾼다.** 더 빠르게 반응한다.

| 설정 | 뜻 |
|---|---|
| `monitor` | 외장 모니터 이름 |
| `inputs` | 맥과 PC가 연결된 입력 값 |
| `detect` | 모니터가 넘어간 것을 감지하는 방식 |
| `mirrorMode` | PC로 넘긴 동안 쓸 맥북 해상도. 빼면 바꾸지 않는다 |
| `hotkey` | 전환 단축키. 빼면 등록하지 않는다 |

## 감지 방식 고르기

| | `input` | `usb` |
|---|---|---|
| 맞는 환경 | KVM이 없는 모니터 | KVM 모니터, USB 전환기 |
| 감지하는 법 | 2초마다 모니터에 지금 입력을 물어본다 | 모니터의 USB 허브가 맥에서 빠지고 붙는 것을 본다 |
| 반응 | 최대 2초쯤 걸린다 | 감지하면 1초 안에 바뀐다 |

KVM이 없으면 화면만 넘어간다. 키보드와 마우스는 따로 옮겨야 한다.

<details>
<summary><b>usb 감지 설정하기</b></summary>

<br>

1. `init.lua`의 `start({...})` 부분을 아래 줄로 잠깐 바꾸고 Reload Config를 누른다. 화면은 바꾸지 않고 기록만 한다.

   ```lua
   require("display-input-hop").watchUsb()
   ```

2. 모니터 버튼으로 PC에 넘겼다가 맥으로 돌아온다.

3. `~/.hammerspoon/display-input-hop.log`에서 `usb removed` 줄을 찾는다. 괄호 안이 `vendorID:productID`다.

   ```
   usb removed USB2.1 Hub (3034:21513)
   ```

   키보드나 마우스 말고 허브를 고른다. 키보드를 고르면 키보드를 뽑기만 해도 화면이 바뀐다.

4. `start({...})`를 원래대로 되돌리고 `detect`를 바꾼다.

   ```lua
   detect = { type = "usb", vendorID = 3034, productID = 21513 },
   ```

</details>

## 사용하기

버튼은 지금 모니터를 쓰는 쪽을 보여 준다. 누르면 반대쪽으로 넘어간다.

| 버튼 | 지금 쓰는 쪽 | 누르면 |
|---|---|---|
| ![MAC](docs/button-mac.svg) | 맥 | PC로 넘어간다 |
| ![PC](docs/button-pc.svg) | PC | 맥으로 돌아온다 |

| 하고 싶은 것 | 방법 |
|---|---|
| 맥과 PC 오가기 | 메뉴 막대 버튼 클릭 또는 `⌃⌥⌘K` |
| Hammerspoon 콘솔 열기 | `⌥`를 누른 채 버튼 클릭 |

KVM 모니터를 쓰면 키보드도 PC로 넘어간다. 맥으로 돌아올 때는 맥북에 달린 키보드나 트랙패드를 쓴다.

## 문제 해결

<details>
<summary><b>메뉴 막대에 버튼이 안 보인다</b></summary>

<br>

노치에 가렸을 수 있다. 외장 모니터의 메뉴 막대에서 `⌘`를 누른 채 버튼을 오른쪽으로 끌어 둔다.
`init.lua`에 `hs.menuIcon(false)`를 넣어 Hammerspoon 기본 아이콘을 숨기면 자리가 더 생긴다.

</details>

<details>
<summary><b>버튼을 눌러도 입력이 안 바뀐다</b></summary>

<br>

`~/.hammerspoon/display-input-hop/monitor-input get`을 실행한다.
`no DDC reply`가 나오면 모니터 메뉴에서 DDC/CI가 켜져 있는지 확인한다.

</details>

<details>
<summary><b>모니터는 넘어갔는데 맥 화면이 그대로다</b></summary>

<br>

- `input` 감지: PC 화면이 떠 있을 때 `monitor-input get`을 실행한다. `no DDC reply`가 나오면 이 모니터에서는 `input` 감지를 쓸 수 없다.
- `usb` 감지: `~/.hammerspoon/display-input-hop.log`에 `usb removed` 줄이 있는지 본다. 없으면 허브가 같이 넘어가지 않는 것이니 `input` 감지로 바꾼다.

</details>

## 알려진 제한

- 외장 모니터가 여러 대면 입력 전환 명령은 처음 찾은 모니터에만 간다.
- 맥북 덮개를 닫고 쓰면 맥 화면을 정리하지 않는다. 옮길 내장 화면이 없기 때문이다.
- `input` 감지는 맥 입력이 아니면 모두 PC로 본다.
- `usb` 감지는 모니터의 USB 케이블을 뽑아도 PC로 넘긴 것으로 본다.
- Intel 맥은 지원하지 않는다.
- 입력 전환에 Apple이 공개하지 않은 API(`IOAVService`)를 쓴다. macOS가 바뀌면 동작하지 않을 수 있다.

## 라이선스

[MIT](LICENSE)
