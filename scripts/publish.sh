#!/bin/sh
#
# 로컬 CI 를 돌린 뒤 build.rbxlx 를 Open Cloud 로 게시한다.
#
#   ROBLOX_API_KEY=<키> sh scripts/publish.sh
#
# 키는 create.roblox.com/dashboard/credentials 에서 만든다.
#   API System  : universe-places
#   Operations  : Write
#   Experience  : roblox tcg - test
# 키를 파일에 적지 않는다 — 환경변수로만 받는다.
#
# 왜 rojo upload 가 아니라 curl 인가:
#   - rojo 7.7 의 --api_key 경로는 x-api-key 헤더를 붙이지 않는다
#     ("Missing API Key Header" 가 돌아온다). 쿠키 경로도 못 쓴다 —
#     요즘 Studio 는 쿠키를 DPAPI 로 암호화해 RobloxCookies.dat 에 넣는데
#     rojo 는 옛 레지스트리 키만 본다
#   - 그래서 빌드는 rojo 가, 업로드는 curl 이 한다
#

cd "$(dirname "$0")/.." || exit 1

UNIVERSE_ID=${UNIVERSE_ID:-10765561574}
PLACE_ID=${PLACE_ID:-99068902468325}

if [ -z "$ROBLOX_API_KEY" ]; then
	printf "ROBLOX_API_KEY 가 비어 있습니다.\n"
	printf "  ROBLOX_API_KEY=<키> sh scripts/publish.sh\n"
	exit 1
fi

root=$PWD
if command -v cygpath >/dev/null 2>&1; then
	root=$(cygpath -u "$PWD")
fi
PATH="$HOME/.aftman/bin:$root/.tools:$PATH"
export PATH

# CI 가 build.rbxlx 까지 만든다. 깨지면 올리지 않는다.
sh scripts/ci.sh --quiet || exit 1

commit=$(git rev-parse --short HEAD 2>/dev/null || echo "커밋 없음")
dirty=""
if ! git diff --quiet 2>/dev/null || ! git diff --cached --quiet 2>/dev/null; then
	dirty=" + 커밋 안 된 변경"
fi
printf "\033[2m> 게시 중 — %s%s -> place %s\033[0m\n" "$commit" "$dirty" "$PLACE_ID"

url="https://apis.roblox.com/universes/v1/$UNIVERSE_ID/places/$PLACE_ID/versions?versionType=Published"
body=$(curl -s --max-time 180 -w "%{http_code}" -X POST -H "x-api-key: $ROBLOX_API_KEY" -H "Content-Type: application/xml" --data-binary @build.rbxlx "$url")

code=$(printf "%s" "$body" | tail -c 3)
json=$(printf "%s" "$body" | sed 's/...$//')

if [ "$code" = "200" ]; then
	printf "\033[32m게시 완료\033[0m %s\n" "$json"
else
	printf "\033[31m게시 실패 (HTTP %s)\033[0m %s\n" "$code" "$json"
	exit 1
fi
