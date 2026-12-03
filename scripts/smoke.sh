#!/usr/bin/env bash
# 띄워 둔 스택을 바깥에서 한 바퀴 돌려 본다 — 서비스 넷이 실제로 이어져 있는지(화면 → 설계 서비스 → 대화 실행 서비스 → DB).
# 저장소마다의 테스트는 서비스 하나씩만 보고, 서비스 사이는 계약 테스트(가짜 응답 · 꺼내 둔 스냅샷)로만 본다. 이 스크립트가 그 사이를 실제 HTTP 로 본다.
#
#   scripts/smoke.sh          개발용 구성(관리자 :3200 · 챗봇 :3300)
#   scripts/smoke.sh prod     운영 구성을 이 컴퓨터에만 띄운 것(관리자 :13200 · 챗봇 :13300 · 읽기 전용 데모 :13201)
#
# 예시 봇(b1, 가상의 공유오피스 고객센터)과 그 지식 문서가 공개돼 있어야 한다. 대화 하나를 실제로 만든다(대화 기록에 남는다).
set -uo pipefail

mode="${1:-dev}"
case "$mode" in
  dev)  ADMIN="http://localhost:${ADMIN_PORT:-3200}"; CHAT="http://localhost:${CHAT_PORT:-3300}"; DEMO="" ;;
  prod) ADMIN="http://localhost:${PROD_LOCAL_ADMIN_PORT:-13200}"; CHAT="http://localhost:${PROD_LOCAL_CHAT_PORT:-13300}"; DEMO="http://localhost:${PROD_LOCAL_DEMO_PORT:-13201}" ;;
  *) echo "smoke.sh: dev 또는 prod 를 주세요" >&2; exit 2 ;;
esac
BOT="${SMOKE_BOT:-b1}"

fail=0
ok()  { echo "  통과  $*"; }
bad() { echo "  실패  $*"; fail=1; }
# 관리자 API 는 로그인해야 쓴다 — 세션 쿠키를 여기 담아 두고 요청마다 싣는다
JAR="$(mktemp)"; trap 'rm -f "$JAR"' EXIT
# 쿠키 그릇에서 요청 위조 방지 토큰을 꺼낸다(바꾸는 요청의 헤더로 싣는다)
xsrf() { python3 -I -c "
import sys, urllib.parse
for line in open(sys.argv[1]):
    part = line.rstrip('\n').split('\t')
    if len(part) > 6 and part[5] == 'XSRF-TOKEN': print(urllib.parse.unquote(part[6]))" "$JAR" 2>/dev/null | tail -1; }
# 설정 값을 읽는다: 환경 변수 → 이 폴더의 값 파일(개발용 .env, 운영용 .env.prod) → 개발용이면 .env.example 의 기본값
setting() {
  local value="${!1:-}" file
  if [ -z "$value" ]; then
    for file in $([ "$mode" = "prod" ] && echo ".env.prod.local .env.prod" || echo ".env .env.example"); do
      [ -f "$file" ] && value="$(grep -E "^$1=" "$file" | tail -1 | cut -d= -f2-)"
      [ -n "$value" ] && break
    done
  fi
  printf '%s' "$value"
}
# 주소를 불러 상태 코드와 본문을 받는다: call <메서드> <주소> [본문] → $code, $body
call() {
  local out token=""
  [ "$1" = "GET" ] || token="$(xsrf)"
  if [ -n "${3:-}" ]; then out="$(curl -s --max-time 30 -b "$JAR" -c "$JAR" -w '\n%{http_code}' -X "$1" -H 'Content-Type: application/json' -H 'Accept: application/json' ${token:+-H "X-XSRF-TOKEN: $token"} -d "$3" "$2" || true)"
  else out="$(curl -s --max-time 30 -b "$JAR" -c "$JAR" -w '\n%{http_code}' -X "$1" -H 'Accept: application/json' ${token:+-H "X-XSRF-TOKEN: $token"} "$2" || true)"; fi
  code="${out##*$'\n'}"; body="${out%$'\n'*}"
}
# 본문(JSON)에서 값을 꺼낸다: json '<파이썬 식 — d 가 본문>'
json() { printf '%s' "$body" | python3 -I -c "import json,sys
try:
    d = json.load(sys.stdin); print($1)
except Exception as e:
    print('')" 2>/dev/null; }

echo "1. 화면과 서비스가 떠 있는가"
call GET "$CHAT/$BOT";                [ "$code" = "200" ] && ok "챗봇 페이지($CHAT/$BOT)" || bad "챗봇 페이지가 열리지 않습니다($code)"
call GET "$ADMIN/";                   [ "$code" = "200" ] && ok "관리자 페이지($ADMIN)" || bad "관리자 페이지가 열리지 않습니다($code)"
call GET "$ADMIN/api/v1/health";      [ "$code" = "200" ] && ok "관리자 → 설계 서비스: DB $(json "d['data']['database']")" || bad "관리자에서 설계 서비스가 닿지 않습니다($code)"
call GET "$CHAT/runtime/v1/bots";     [ "$code" = "200" ] && [ -n "$(json "[b for b in d if b['id']=='$BOT'][0]['name']")" ] && ok "챗봇 → 대화 실행 서비스: 봇 「$(json "[b for b in d if b['id']=='$BOT'][0]['name']")」" || bad "챗봇에서 대화 실행 서비스의 봇 $BOT 가 보이지 않습니다($code)"

echo "2. 관리자 로그인"
call GET "$ADMIN/api/v1/bots"; [ "$code" = "401" ] && ok "로그인하지 않으면 관리자 API 는 닫혀 있음(401)" || bad "로그인 없이 관리자 API 가 열려 있습니다($code)"
call GET "$ADMIN/api/v1/auth/me"   # 세션과 요청 위조 방지 토큰을 받는다
admin_email="$(setting ADMIN_EMAIL)"; admin_password="$(setting ADMIN_PASSWORD)"
if [ -z "$admin_email" ] || [ -z "$admin_password" ]; then
  bad "관리자 계정 값(ADMIN_EMAIL · ADMIN_PASSWORD)을 찾지 못했습니다 — 환경 변수나 이 폴더의 값 파일에 넣어 주세요"
else
  # 본문은 따로 만든다 — 맥의 bash 3.2 는 "$( … "…{a, b}…" … )" 처럼 겹친 따옴표 안의 중괄호를 풀어 버린다
  login_body="$(python3 -I -c 'import json, sys; print(json.dumps(dict(email=sys.argv[1], password=sys.argv[2])))' "$admin_email" "$admin_password")"
  call POST "$ADMIN/api/v1/auth/login" "$login_body"
  [ "$code" = "200" ] && ok "로그인($admin_email)" || bad "로그인하지 못했습니다($code · $(json "d.get('message','')")) — 계정 값이 띄운 서비스의 것과 같은지 확인하세요"
fi

echo "3. 설계 서비스가 만든 릴리스가 실행 서비스에 가 있는가"
call GET "$ADMIN/api/v1/bots/$BOT/release"
design_release="$(json "d['data']['number']")"; pending="$(json "d['data']['pending']")"
call GET "$CHAT/runtime/v1/bots/$BOT"
serving_release="$(json "d['release']")"
[ -n "$design_release" ] && [ "$design_release" = "$serving_release" ] && [ "$pending" = "0" ] \
  && ok "설계 서비스의 마지막 릴리스 $design_release = 고객에게 나가는 릴리스 $serving_release (못 보낸 것 0)" \
  || bad "릴리스가 어긋납니다(설계 ${design_release:-?} · 나가는 것 ${serving_release:-?} · 못 보낸 것 ${pending:-?})"

echo "4. 고객 대화 — 챗봇 주소로만"
call POST "$CHAT/runtime/v1/bots/$BOT/sessions" '{}'
session="$(json "d['sessionId']")"
[ "$code" = "201" ] && [ -n "$session" ] && ok "대화 시작($session)" || bad "대화를 시작하지 못했습니다($code)"
call POST "$CHAT/runtime/v1/sessions/$session/input" '{"type":"text","text":"취소 수수료 있어요?"}'
source="$(json "[m for m in d['messages'] if m['type']=='bot'][-1].get('sources',[''])[0]")"
case "$source" in "환불 규정"*) ok "문서에서 찾아 근거와 함께 답함(근거: $source)" ;; *) bad "문서 답의 근거가 환불 규정이 아닙니다(받은 근거: ${source:-없음} · $code)" ;; esac
call POST "$CHAT/runtime/v1/sessions/$session/input" '{"type":"text","text":"예약 변경할게요"}'
waiting="$(json "d['wait']['type']")"; form="$(json "[m for m in d['messages'] if m['type']=='form'][-1]['title']")"
[ "$waiting" = "form" ] && ok "시나리오 시작 — 입력 폼 「$form」을 기다림" || bad "예약 변경 시나리오가 시작되지 않았습니다(기다리는 것: ${waiting:-없음})"
# 새 예약을 끝까지 — 말한 값이 입력 폼에 미리 채워져 오고, 도구를 거쳐 끝난다. 대화를 따로 연다(위의 대화는 아래 4 에서 「입력 중 멈춤」으로 본다).
# 문자를 실제로 보내지 않는 시험 방식이라 번호는 아무 값이고, 서버가 만든 인증번호가 응답의 폼에 실려 온다 — 그 값을 그대로 낸다.
call POST "$CHAT/runtime/v1/bots/$BOT/sessions" '{}'; booking="$(json "d['sessionId']")"
call POST "$CHAT/runtime/v1/sessions/$booking/input" '{"type":"text","text":"판교점 대회의실 내일 오후 2시에 예약하고 싶어요"}'
call POST "$CHAT/runtime/v1/sessions/$booking/input" '{"type":"send_code","field":"phone","phone":"01012345678"}'
vcode="$(json "[m for m in d['messages'] if m['type']=='form'][-1]['verify']['phone'].get('testCode','')")"
case "$vcode" in [0-9][0-9][0-9][0-9][0-9][0-9]) ok "휴대폰 인증 — 인증번호를 새로 만들어 폼에 실어 줌(문자를 보내지 않는 시험 방식)" ;; *) bad "응답에 인증번호가 없습니다(받은 값: ${vcode:-없음} · $code)" ;; esac
call POST "$CHAT/runtime/v1/sessions/$booking/input" "{\"type\":\"check_code\",\"field\":\"phone\",\"code\":\"$vcode\"}"
call POST "$CHAT/runtime/v1/sessions/$booking/input" '{"type":"form","values":{"member_type":"개인","member_name_input":"홍길동","phone":"01012345678"}}'
filled="$(json "' · '.join([m for m in d['messages'] if m['type']=='form'][-1]['values'].get(k,'') for k in ['branch','room_type','want_date','want_time'])")"
[ "$filled" = "판교점 · 대회의실 · 내일 · 오후 2시" ] && ok "새 예약 — 말한 값이 입력 폼에 미리 채워져 옴($filled)" || bad "입력 폼이 말한 값으로 채워지지 않았습니다(받은 값: ${filled:-없음} · $code)"
call POST "$CHAT/runtime/v1/sessions/$booking/input" '{"type":"form","values":{"branch":"판교점","room_type":"대회의실","want_date":"내일","want_time":"오후 2시"}}'
booked="$(json "[m['text'] for m in d['messages'] if m['type']=='bot' and '예약번호' in m['text']][-1].splitlines()[-1] if d.get('closed') else ''")"
case "$booked" in "예약번호: "*) ok "새 예약 — 도구를 거쳐 끝까지 감($booked)" ;; *) bad "새 예약이 끝나지 않았습니다($code)" ;; esac
# 목록 · 웹 콘텐츠 — 처음 데이터의 「지점 둘러보기」(직접 입력 바둑판 → 고르면 붙여 넣은 HTML 이용 안내 시트). 그 전의 데이터로 띄운 스택이면 건너뛴다
call POST "$CHAT/runtime/v1/bots/$BOT/sessions" '{}'; tour="$(json "d['sessionId']")"
call POST "$CHAT/runtime/v1/sessions/$tour/input" '{"type":"text","text":"지점 둘러보고 싶어요"}'
cards="$(json "len([m for m in d['messages'] if m['type']=='list'][-1]['cards'])")"
if [ -z "$cards" ]; then
  echo "  건너뜀  「지점 둘러보기」가 없는 릴리스입니다(관리자의 「처음 데이터로 되돌리기」 뒤에 봅니다)"
else
  [ "$cards" = "4" ] && ok "목록 — 지점 카드 $cards개(관리자가 쓴 틀 · CSS 를 실행 서비스가 정리해 그림)" || bad "지점 목록 카드가 4개가 아닙니다(${cards})"
  call POST "$CHAT/runtime/v1/sessions/$tour/input" '{"type":"pick","index":1}'
  sheet="$(json "[(m['title'], m['display'], m['ok']) for m in d['messages'] if m['type']=='web'][-1]")"
  [ "$sheet" = "('판교점 이용 안내', 'sheet', True)" ] && ok "웹 콘텐츠 — 고른 지점의 이용 안내 시트(붙여 넣은 HTML 을 정리한 본문)" || bad "고른 뒤 웹 콘텐츠 시트가 오지 않았습니다(${sheet:-없음} · $code)"
  case "$body" in *trackPage*) bad "웹 콘텐츠 본문에 붙여 넣은 HTML 의 스크립트가 남았습니다" ;; *) ok "웹 콘텐츠 본문에 스크립트가 남지 않음" ;; esac
fi
# 입력 폼 — 처음 데이터의 「입주 상담 신청」(상위값 연동 · 동의 · 주소 · 날짜 · 마스킹). 가린 항목의 원문은 응답에 없어야 한다. 그 전의 데이터면 건너뛴다
call POST "$CHAT/runtime/v1/bots/$BOT/sessions" '{}'; movein="$(json "d['sessionId']")"
call POST "$CHAT/runtime/v1/sessions/$movein/input" '{"type":"text","text":"입주 상담 받고 싶어요"}'
if [ "$(json "[m for m in d['messages'] if m['type']=='form'][-1]['title']")" != "입주 상담 신청" ]; then
  echo "  건너뜀  「입주 상담 신청」이 없는 릴리스입니다(demo:catch-up 이나 처음 데이터로 되돌린 뒤에 봅니다)"
else
  visit="$(python3 -I -c 'import datetime; print((datetime.date.today()+datetime.timedelta(days=5)).isoformat())')"
  call POST "$CHAT/runtime/v1/sessions/$movein/input" "{\"type\":\"form\",\"values\":{\"space\":\"room\",\"space_size\":\"room_4\",\"company\":\"스모크\",\"applicant\":\"김스모\",\"contact\":\"01077778888\",\"branch\":\"강남점\",\"visit_date\":\"$visit\",\"mail_addr\":\"서울시 중구 세종대로 110\",\"mail_addr_detail\":\"9층\",\"agree\":\"예\"}}"
  case "$body" in
    *김스모*|*77778888*|*"세종대로 110"*) bad "입력 폼 — 가린 항목의 원문이 응답에 남았습니다" ;;
    *"김*모"*) ok "입력 폼 — 상위값 연동 · 동의 · 주소 · 날짜를 내고 끝까지, 가린 항목(이름 · 연락처 · 주소)은 응답에 가린 값만" ;;
    *) bad "입력 폼을 끝까지 내지 못했습니다($code · $(json "[m for m in d['messages'] if m['type']=='form'][-1].get('errors')"))" ;;
  esac
fi
# 입력 폼의 API 선택지와 제출 시 검증 — 처음 데이터의 「쿠폰 등록」(예시 API 도구 · 흉내 응답).
# 지역 → 지점을 예시 API 로 불러오고(0건 · 오류 지역 포함), 실패 문구가 항목 아래에 남고, 맞는 쿠폰이면 응답 값으로 안내한다
call POST "$CHAT/runtime/v1/bots/$BOT/sessions" '{}'; coupon="$(json "d['sessionId']")"
call POST "$CHAT/runtime/v1/sessions/$coupon/input" '{"type":"text","text":"쿠폰 등록할게요"}'
if [ "$(json "[m for m in d['messages'] if m['type']=='form'][-1]['title']")" != "쿠폰 등록" ]; then
  echo "  건너뜀  「쿠폰 등록」이 없는 릴리스입니다(demo:catch-up 이나 처음 데이터로 되돌린 뒤에 봅니다)"
else
  remote() { json "([m for m in d['messages'] if m['type']=='form'][-1].get('remote') or {}).get('$1', {}).get('$2', '')"; }
  call POST "$CHAT/runtime/v1/sessions/$coupon/input" '{"type":"form_options","field":"coupon_region","values":{}}'
  regions="$(json "len(([m for m in d['messages'] if m['type']=='form'][-1].get('remote') or {}).get('coupon_region', {}).get('choices') or [])")"
  call POST "$CHAT/runtime/v1/sessions/$coupon/input" '{"type":"form_options","field":"coupon_branch","values":{"coupon_region":"SEOUL"}}'
  seoul="$(json "','.join(c['value'] for c in ([m for m in d['messages'] if m['type']=='form'][-1].get('remote') or {}).get('coupon_branch', {}).get('choices') or [])")"
  if [ "$regions" = "5" ] && [ "$seoul" = "GN,SS" ]; then ok "입력 폼 API 선택지 — 지역 5개, 서울을 고르면 지점 강남점 · 성수점"
  else bad "API 선택지가 기대대로 돌지 않았습니다($code · 지역 ${regions:-?}개 · 서울 지점 ${seoul:-없음})"; fi
  call POST "$CHAT/runtime/v1/sessions/$coupon/input" '{"type":"form_options","field":"coupon_branch","values":{"coupon_region":"JEJU"}}'
  jeju="$(remote coupon_branch state)"
  call POST "$CHAT/runtime/v1/sessions/$coupon/input" '{"type":"form_options","field":"coupon_branch","values":{"coupon_region":"ERROR"}}'
  broken="$(remote coupon_branch state)"
  if [ "$jeju|$broken" = "empty|error" ]; then ok "입력 폼 API 선택지 — 지점 없는 지역은 0건, 점검 중 지역은 오류"
  else bad "API 선택지의 0건 · 오류가 기대와 다릅니다(제주: ${jeju:-?} · 점검 중: ${broken:-?})"; fi
  call POST "$CHAT/runtime/v1/sessions/$coupon/input" '{"type":"form","values":{"coupon_code":"USED10","coupon_region":"SEOUL","coupon_branch":"GN"}}'
  used="$(json "[m for m in d['messages'] if m['type']=='form'][-1]['errors'].get('coupon_code','')")"
  call POST "$CHAT/runtime/v1/sessions/$coupon/input" '{"type":"form","values":{"coupon_code":"WELCOME20","coupon_region":"SEOUL","coupon_branch":"GN"}}'
  case "$used|$body" in
    이미\ 사용한*"첫 달 이용료 20% 할인"*) ok "입력 폼 제출 시 검증 — 업무 실패 문구는 항목 아래, 통과하면 응답 값(쿠폰 이름)으로 안내" ;;
    *) bad "제출 시 검증이 기대대로 돌지 않았습니다($code · 실패 문구: $used)" ;;
  esac
fi
# 이미지 대신 받기는 실행 서비스가 서명한 주소만 — 두 화면의 경로 모두 실행 서비스의 서명 검사까지 닿는다
call GET "$CHAT/runtime/v1/media?u=aHR0cHM6Ly9leGFtcGxlLnRlc3QvYS5wbmc&s=00000000000000000000000000000000"
[ "$code" = "404" ] && [ -n "$(json "d['message']")" ] && ok "이미지 대신 받기 — 서명이 틀린 주소는 받지 않음(챗봇 경로 404)" || bad "서명이 틀린 이미지 주소를 받았거나 실행 서비스에 닿지 않습니다($code)"
call GET "$ADMIN/runtime/v1/media?u=aHR0cHM6Ly9leGFtcGxlLnRlc3QvYS5wbmc&s=00000000000000000000000000000000"
[ "$code" = "404" ] && [ -n "$(json "d['message']")" ] && ok "이미지 대신 받기 — 관리자 경로도 실행 서비스의 서명 검사로(404)" || bad "관리자 화면의 이미지 경로가 실행 서비스에 닿지 않습니다($code)"
call GET "$CHAT/runtime/internal/bots"; [ "$code" = "404" ] && ok "내부 API 는 챗봇 주소로 닿지 않음(404)" || bad "내부 API 가 챗봇 주소로 닿습니다($code)"
call GET "$CHAT/runtime/v1/sessions/$session"; [ "$code" = "404" ] && ok "대화 내용을 주소로 다시 읽어 갈 수 없음(404)" || bad "대화를 GET 으로 읽을 수 있습니다($code)"

echo "5. 관리자 — 미리보기와 대화 기록(설계 서비스가 실행 서비스를 부른다)"
call POST "$ADMIN/api/v1/bots/$BOT/preview/knowledge" '{"query":"주차 되나요?"}'
found="$(json "d['data']['reply']['source']")"
case "$found" in *주차*) ok "검색 시험: 「주차 되나요?」 → $found" ;; *) bad "검색 시험이 주차 조각을 찾지 못했습니다(받은 것: ${found:-없음} · $code)" ;; esac
call GET "$ADMIN/api/v1/bots/$BOT/conversations?limit=20"
listed="$(json "[s for s in d['data']['sessions'] if s['id']=='$session'][0]['outcome']")"
[ "$listed" = "waiting" ] && ok "방금 한 대화가 대화 기록에 「입력 중 멈춤」으로 보임" || bad "방금 한 대화가 대화 기록에 없습니다(결과: ${listed:-없음} · $code)"
call GET "$ADMIN/api/v1/bots/$BOT/conversations/$session"
said="$(json "[m for m in d['data']['messages'] if m['type']=='user'][0]['text']")"
[ "$said" = "취소 수수료 있어요?" ] && ok "대화 하나의 메시지와 실행 기록 $(json "len(d['data']['trace'])")줄" || bad "대화 하나를 읽지 못했습니다($code)"
call GET "$ADMIN/api/v1/bots/$BOT/conversations/stats?days=1"
[ "$code" = "200" ] && [ "$(json "d['data']['total'] >= 1")" = "True" ] && ok "최근 1일 대화 $(json "d['data']['total']")건 · 못 알아들은 말 $(json "len(d['data']['missed'])")가지" || bad "대화 통계를 읽지 못했습니다($code)"

# 노드 미리보기 — 목록 · 웹 콘텐츠 설정 창이 저장하기 전의 설정으로 고객 화면을 그린다(관리자 → 설계 서비스 → 실행 서비스)
call POST "$ADMIN/api/v1/bots/$BOT/preview/node" '{"node":{"type":"list","cfg":{"from":"manual","fields":[{"key":"name","label":"이름","type":"text"}],"rows":[{"name":"가"},{"name":"나"}],"layout":"grid","cols":2,"html":"<b class=\"it-n\">{name}</b>","css":".it-n { color: #101828; }","pick":"none"}}}'
scoped="$(json "[m for m in d['data']['messages'] if m['type']=='list'][0]['css']")"
case "$scoped" in *'[data-lst='*) ok "노드 미리보기(목록) — 카드 $(json "len([m for m in d['data']['messages'] if m['type']=='list'][0]['cards'])")개, 관리자 CSS 는 이 목록 범위로 묶임" ;; *) bad "목록 미리보기가 오지 않았습니다($code)" ;; esac
call POST "$ADMIN/api/v1/bots/$BOT/preview/node" '{"node":{"type":"web","cfg":{"from":"html","html":"<main><h2>안내</h2><p>본문 <b>굵게</b></p><script>x()</script></main>","title":"시험"}}}'
[ "$(json "d['data']['port']")" = "성공" ] && [ "$(json "[m for m in d['data']['messages'] if m['type']=='web'][0]['ok']")" = "True" ] && ok "노드 미리보기(웹 콘텐츠) — 붙여 넣은 HTML 을 정리해 「성공」" || bad "웹 콘텐츠 미리보기가 오지 않았습니다($code · $(json "d.get('message','')"))"

echo "6. 보안 헤더"
# 응답 헤더 하나를 읽는다: header <주소> <이름>
header() { curl -s -D - -o /dev/null --max-time 15 "$1" | tr -d '\r' | grep -i "^$2:" | head -1 | cut -d' ' -f2-; }
for page in "$CHAT/$BOT" "$ADMIN/"; do
  [ "$(header "$page" X-Frame-Options)" = "DENY" ] && [ "$(header "$page" X-Content-Type-Options)" = "nosniff" ] \
    && ok "$page — 다른 사이트의 틀 안에 넣을 수 없고(X-Frame-Options), 내용 종류를 짐작하지 않음(nosniff)" || bad "$page 에 보안 헤더가 없습니다"
  [ -z "$(header "$page" X-Powered-By)" ] && ok "$page — 무엇으로 만들었는지 알리지 않음" || bad "$page 가 X-Powered-By 를 내보냅니다"
done
[ "$(header "$CHAT/runtime/v1/bots" X-Content-Type-Options)" = "nosniff" ] && [ "$(header "$CHAT/runtime/v1/bots" Cache-Control)" = "no-store" ] && ok "대화 API 응답 — nosniff · 저장 금지" || bad "대화 API 응답에 nosniff · no-store 가 없습니다"
[ "$(header "$ADMIN/api/v1/health" X-Content-Type-Options)" = "nosniff" ] && ok "설계 서비스 응답 — nosniff" || bad "설계 서비스 응답에 nosniff 가 없습니다"
if [ "$mode" = "prod" ]; then
  case "$(header "$CHAT/$BOT" Content-Security-Policy)" in *"default-src 'self'"*"frame-ancestors 'none'"*) ok "챗봇 페이지의 Content-Security-Policy(운영 빌드)" ;; *) bad "챗봇 페이지에 Content-Security-Policy 가 없습니다" ;; esac
  case "$(header "$ADMIN/" Content-Security-Policy)" in *"default-src 'self'"*) ok "관리자 페이지의 Content-Security-Policy(운영 빌드)" ;; *) bad "관리자 페이지에 Content-Security-Policy 가 없습니다" ;; esac
fi

if [ -n "$DEMO" ]; then
  echo "7. 읽기 전용 데모 관리자"
  : > "$JAR"   # 로그인 쿠키를 버린다 — 데모는 로그인 없이 보이는지 본다(쿠키는 포트를 가리지 않아 그대로 두면 실린다)
  call GET "$DEMO/api/v1/bots"; [ "$code" = "200" ] && ok "로그인 없이 봇 목록이 보임" || bad "데모 관리자에서 봇 목록이 보이지 않습니다($code)"
  call PATCH "$DEMO/api/v1/bots/$BOT" '{"name":"x"}'; [ "$code" = "403" ] && ok "바꾸는 요청은 거절(403)" || bad "데모 관리자가 바꾸는 요청을 거절하지 않습니다($code)"
  call GET "$DEMO/api/v1/bots/$BOT/conversations"; [ "$code" = "403" ] && ok "대화 기록은 보여 주지 않음(403)" || bad "데모 관리자에서 대화 기록이 보입니다($code)"
  call POST "$DEMO/api/v1/bots/$BOT/preview/knowledge" '{"query":"주차 되나요?"}'; [ "$code" = "200" ] && ok "검색 시험(저장하지 않는 미리보기)은 됨" || bad "데모 관리자에서 미리보기가 되지 않습니다($code)"
fi

if [ "$fail" = "0" ]; then echo "모두 통과했습니다."; else echo "실패한 것이 있습니다(위의 「실패」 줄)."; exit 1; fi
