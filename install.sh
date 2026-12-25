#!/bin/sh
# monitor-input 을 빌드하고 Hammerspoon 모듈을 설치한다. 사용자의 init.lua 는 건드리지 않는다.
set -eu

cd "$(dirname "$0")"
target="$HOME/.hammerspoon/display-input-hop"

if ! command -v clang >/dev/null; then
  echo "clang 이 없습니다. xcode-select --install 을 먼저 실행하세요." >&2
  exit 1
fi

mkdir -p "$target/icons"
clang -Wall -O2 -o "$target/monitor-input" monitor-input.c -framework IOKit -framework CoreFoundation
cp lua/*.lua "$target/"
cp icons/*.svg "$target/icons/"

echo "설치했습니다: $target"
echo "README 의 '설정하기'를 따라 ~/.hammerspoon/init.lua 를 고친 뒤 Reload Config 를 누르세요."
