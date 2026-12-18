--[[
	랭크 시즌 — 지금이 몇 번째 시즌인가, 그 시즌을 뭐라고 부르나.

	**한 시즌 = UTC 달력의 한 달.** 시즌 번호는 `연 × 12 + (월 − 1)` 이다.
	2026년 12월 = 24323, 2027년 1월 = 24324. 번호가 1씩 늘기만 하므로 "지난 시즌보다
	뒤인가" 를 크기 비교로 끝낸다.

	왜 달력 한 달인가 (★ docs/open-questions.md)
	  · "12월 시즌" 이라고 부르면 언제 끝나는지 따로 설명할 것이 없다
	  · 승률 50% 면 한 판 평균 +5 점이라 한 달(하루 서너 판)이면 실버 · 골드까지 간다 —
	    시즌이 너무 짧으면 위 티어는 아무도 못 보고, 너무 길면 리셋이 안 느껴진다
	날짜를 UTC 로 자르는 이유는 PvP 하루 보상(Campaign.dayOf)과 같다 — 서버마다 기준이
	같아야 하고, 사람마다 시간대를 따지면 시간대를 바꿔 시즌을 두 번 넘는 길이 생긴다.

	--------------------------------------------------------------------------
	이 파일이 Rank/init.luau 와 따로 있는 이유: **아무것도 require 하지 않는 순수 테이블**이라
	스모크(tests/smoke.luau)가 Lune 의 require 로 바로 읽을 수 있다. 순위표 저장소 이름이
	시즌 번호를 달고 있어서, 테스트가 그 이름을 같은 함수로 만들어야 한다.

	os.date 를 쓰지 않는다. 테스트 하네스는 os.time 만 가상 시계로 바꾸고 os.date 는 진짜를
	쓴다 — 둘을 섞으면 테스트에서 엉뚱한 달이 나온다. 그래서 날짜 계산을 직접 한다.
]]

local Season = {}

--[[
	유닉스 시각 → (연, 월). 1970-01-01 부터 센 날 수를 그레고리력 날짜로 바꾼다.
	(Howard Hinnant 의 civil_from_days — 400년 주기를 기준으로 윤년을 센다)
]]
function Season.yearMonth(unixTime)
	local days = math.floor(unixTime / 86400) + 719468
	local era = math.floor(days / 146097)
	local dayOfEra = days - era * 146097
	local yearOfEra = math.floor((dayOfEra - math.floor(dayOfEra / 1460) + math.floor(dayOfEra / 36524) - math.floor(dayOfEra / 146096)) / 365)
	local dayOfYear = dayOfEra - (365 * yearOfEra + math.floor(yearOfEra / 4) - math.floor(yearOfEra / 100))
	local mp = math.floor((5 * dayOfYear + 2) / 153)
	local month = if mp < 10 then mp + 3 else mp - 9
	local year = yearOfEra + era * 400 + (if month <= 2 then 1 else 0)
	return year, month
end

-- 이 시각의 시즌 번호.
function Season.idOf(unixTime)
	local year, month = Season.yearMonth(unixTime)
	return year * 12 + (month - 1)
end

-- 시즌 번호 → (연, 월)
function Season.split(id)
	return math.floor(id / 12), id % 12 + 1
end

-- "2026년 12월 시즌"
function Season.name(id)
	local year, month = Season.split(id)
	return ("%d년 %d월 시즌"):format(year, month)
end

--[[
	이 시즌의 순위표 저장소 이름(OrderedDataStore). 시즌마다 새 표다 — 지난 시즌 점수가
	남아 있으면 리셋된 사람이 순위표에서는 그대로 위에 있다. 지난 표는 지우지 않는다
	(나중에 "지난 시즌 순위" 를 보여줄 수 있게).
]]
function Season.boardName(id)
	return ("RankLeaderboard_s%d"):format(id)
end

return table.freeze(Season)
