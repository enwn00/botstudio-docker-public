#!/usr/bin/env bash
# 운영용 구성(docker-compose.prod.yml)을 다루는 줄임 명령. 개발용(docker-compose.yml)과 헷갈리지 않게 여기로만 다룬다.
#
#   scripts/prod.sh up            터널 없이 내 컴퓨터에서만 띄운다(이미지도 만든다) → 127.0.0.1:13300(챗봇) · 13200(관리자) · 13201(읽기 전용 데모 관리자)
#   scripts/prod.sh stop          내린다(데이터는 남는다)
#   scripts/prod.sh status        컨테이너 상태
#   scripts/prod.sh logs [서비스] 기록을 따라 본다
#   scripts/prod.sh usage         오늘 쓴 언어 모델 · 임베딩 호출 수와 상한
#   scripts/prod.sh check         띄운 뒤 점검 — 환경 값, 열린 포트, 상태, 내부 API 가 밖으로 안 나가는지
#   scripts/prod.sh backup [폴더] 두 DB 를 덤프한다(기본 폴더: backups/)
#   scripts/prod.sh public-up     터널까지 띄워 인터넷에 공개한다. 실수로 치지 않게 BOTSTUDIO_ALLOW_PUBLIC=yes 를 줘야만 동작한다
#
# 환경 값 파일은 .env.prod 를 쓴다(ENV_FILE 로 바꿀 수 있다). 자세한 순서는 docs/배포_Cloudflare_터널.md.
set -euo pipefail

cd "$(dirname "$0")/.."
ENV_FILE="${ENV_FILE:-.env.prod}"
LOCAL_FILES=(-f docker-compose.prod.yml -f docker-compose.prod.local.yml)
PUBLIC_FILES=(-f docker-compose.prod.yml)

die() { echo "prod.sh: $*" >&2; exit 1; }
need_env() { [ -f "$ENV_FILE" ] || die "$ENV_FILE 이 없습니다. .env.prod.example 을 복사해 값을 채우세요(docs/배포_Cloudflare_터널.md 4-2)."; }
# 읽기 전용 데모 관리자(프로필 demo)까지 함께 다룬다
compose() { docker compose "${LOCAL_FILES[@]}" --env-file "$ENV_FILE" --profile demo "$@"; }
# 환경 값 파일에서 값 하나를 읽는다(따옴표는 벗긴다). 없으면 빈 값
env_value() { sed -n "s/^$1=//p" "$ENV_FILE" | tail -1 | sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/"; }
running() { [ -n "$(compose ps -q "$1" 2>/dev/null)" ]; }

cmd="${1:-help}"
shift || true

case "$cmd" in
  up)
    need_env
    compose up -d --build "$@"
    echo "챗봇 http://localhost:${PROD_LOCAL_CHAT_PORT:-13300}/b1 · 관리자 http://localhost:${PROD_LOCAL_ADMIN_PORT:-13200} · 읽기 전용 데모 관리자 http://localhost:${PROD_LOCAL_DEMO_PORT:-13201} (이 컴퓨터에서만 열립니다)"
    ;;

  stop)
    need_env
    # 터널이 떠 있었다면 그것도 함께 내린다
    docker compose "${LOCAL_FILES[@]}" --env-file "$ENV_FILE" --profile demo --profile tunnel stop "$@"
    ;;

  status)
    need_env
    compose ps -a --format 'table {{.Service}}\t{{.State}}\t{{.Status}}'
    ;;

  logs)
    need_env
    compose logs -f --tail 100 "$@"
    ;;

  usage)
    need_env
    running runtime || die "실행 서비스가 떠 있지 않습니다. scripts/prod.sh up 을 먼저 하세요."
    compose exec -T runtime node -e "fetch('http://127.0.0.1:3000/health').then(r=>r.json()).then(j=>{const k=j.knowledge||{};const u=k.usage||{};console.log('방식: 임베딩 '+k.embedding+' · 답 '+k.answer+(k.fake?' (가짜 모드)':''));console.log('오늘('+u.day+') 언어 모델 '+u.llm.used+' / '+(u.llm.dailyLimit||'제한 없음')+' · 대화당 상한 '+(u.llm.perSessionLimit||'제한 없음')+' · 임베딩 '+u.embedding.used+' / '+(u.embedding.dailyLimit||'제한 없음'))})"
    ;;

  check)
    need_env
    fail=0
    ok() { echo "  통과  $*"; }
    bad() { echo "  확인  $*"; fail=1; }

    echo "1. 환경 값($ENV_FILE)"
    for key in APP_KEY INTERNAL_SECRET DB_PASSWORD DB_ROOT_PASSWORD RUNTIME_DB_PASSWORD RUNTIME_DB_ROOT_PASSWORD; do
      value="$(env_value "$key")"
      if [ "${#value}" -lt 16 ]; then bad "$key 가 비었거나 16자보다 짧습니다"; else ok "$key (${#value}자)"; fi
    done
    secrets="$(for key in INTERNAL_SECRET DB_PASSWORD DB_ROOT_PASSWORD RUNTIME_DB_PASSWORD RUNTIME_DB_ROOT_PASSWORD; do env_value "$key"; echo; done | sort | uniq -d | grep -c . || true)"
    if [ "$secrets" != "0" ]; then bad "비밀 값 중 같은 것이 있습니다 — 모두 서로 다르게 넣으세요"; else ok "비밀 값이 서로 다름"; fi
    admin_password="$(env_value ADMIN_PASSWORD)"
    if [ -z "$(env_value ADMIN_EMAIL)" ] || [ -z "$admin_password" ]; then echo "  알림  ADMIN_EMAIL · ADMIN_PASSWORD 가 비어 있습니다 — 고칠 수 있는 관리자 페이지에 아무도 로그인할 수 없습니다(읽기 전용 데모는 로그인 없이 열립니다)"
    elif [ "${#admin_password}" -lt 12 ]; then bad "ADMIN_PASSWORD 가 12자보다 짧습니다 — 설계 서비스가 뜨지 않습니다"
    else ok "관리자 계정 값 있음(비밀번호 ${#admin_password}자)"; fi
    if [ -z "$(env_value DEMO_NOTICE)" ]; then bad "DEMO_NOTICE 가 비어 있습니다 — 다른 사람에게 보여 줄 때는 안내 문장을 넣으세요"; else ok "DEMO_NOTICE 있음"; fi
    if [ -n "$(env_value ANTHROPIC_API_KEY)" ] || [ -n "$(env_value VOYAGE_API_KEY)" ]; then
      echo "  알림  실제 언어 모델 · 임베딩 키가 들어 있습니다 — 호출마다 요금이 나가고, 고객의 말과 문서 조각이 그 서비스로 나갑니다"
      for key in LLM_DAILY_LIMIT LLM_SESSION_LIMIT; do
        if [ "$(env_value "$key")" = "0" ]; then bad "$key 가 0(제한 없음)입니다"; fi
      done
    else
      ok "키 없음 — 가짜 모드(바깥 서비스로 나가는 것 없음)"
    fi

    echo "2. 구성"
    if compose config -q 2>/dev/null; then ok "compose 설정이 유효함"; else bad "compose 설정을 읽지 못했습니다"; fi
    open_ports="$(compose config 2>/dev/null | grep -B4 'published:' | grep -c 'host_ip: 127.0.0.1' || true)"
    all_ports="$(compose config 2>/dev/null | grep -c 'published:' || true)"
    if [ "$open_ports" = "$all_ports" ]; then ok "여는 포트 ${all_ports}개가 모두 127.0.0.1(이 컴퓨터)에만 열림"; else bad "127.0.0.1 이 아닌 곳에 여는 포트가 있습니다"; fi
    if [ -n "$(docker compose "${PUBLIC_FILES[@]}" --env-file "$ENV_FILE" --profile tunnel ps -q cloudflared 2>/dev/null)" ]; then
      echo "  알림  터널(cloudflared)이 떠 있습니다 — 인터넷에 공개된 상태입니다"
    else
      ok "터널이 떠 있지 않음 — 밖에서 들어올 길 없음"
    fi

    echo "3. 상태"
    for service in mysql runtime-db api api-scheduler api-web runtime admin chat api-demo api-web-demo admin-demo; do
      state="$(compose ps -a --format '{{.State}} {{.Health}}' "$service" 2>/dev/null | head -1)"
      case "$state" in
        "running healthy"|"running "|"running") ok "$service ($state)" ;;
        *) bad "$service 상태: ${state:-떠 있지 않음}" ;;
      esac
    done

    echo "4. 바깥에서 보이는 것"
    chat_port="${PROD_LOCAL_CHAT_PORT:-13300}"
    admin_port="${PROD_LOCAL_ADMIN_PORT:-13200}"
    code() { curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$1" || true; }
    [ "$(code "http://localhost:$chat_port/b1")" = "200" ] && ok "챗봇 페이지가 열림" || bad "챗봇 페이지가 열리지 않습니다"
    [ "$(code "http://localhost:$chat_port/runtime/v1/bots")" = "200" ] && ok "대화 API 가 챗봇 주소로 닿음" || bad "대화 API 가 닿지 않습니다"
    [ "$(code "http://localhost:$chat_port/runtime/internal/bots")" = "404" ] && ok "내부 API 는 챗봇 주소로 닿지 않음(404)" || bad "내부 API 가 챗봇 주소로 닿습니다"
    [ "$(code "http://localhost:$admin_port/api/v1/health")" = "200" ] && ok "관리자 페이지에서 설계 서비스가 닿음" || bad "설계 서비스가 닿지 않습니다"
    demo_port="${PROD_LOCAL_DEMO_PORT:-13201}"
    [ "$(code "http://localhost:$demo_port/api/v1/bots")" = "200" ] && ok "읽기 전용 데모 관리자에서 봇 목록이 보임" || bad "읽기 전용 데모 관리자가 닿지 않습니다"
    # 브라우저가 같은 출처에서 보낸 요청처럼 부른다(Sec-Fetch-Site) — 그 표시도 토큰도 없는 요청은 요청 위조 방지가 먼저 419 로 거절한다
    write_code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 -X PATCH -H 'Sec-Fetch-Site: same-origin' -H 'Content-Type: application/json' -d '{"name":"x"}' "http://localhost:$demo_port/api/v1/bots/b1" || true)"
    [ "$write_code" = "403" ] && ok "읽기 전용 데모 관리자는 바꾸는 요청을 거절함(403)" || bad "읽기 전용 데모 관리자가 바꾸는 요청을 거절하지 않습니다($write_code)"
    [ "$(code "http://localhost:$admin_port/api/v1/bots")" = "401" ] && ok "고칠 수 있는 관리자는 로그인해야 열림(401)" || bad "로그인 없이 관리자 API 가 열려 있습니다"
    reset_code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 -X POST -H 'Sec-Fetch-Site: same-origin' "http://localhost:$admin_port/api/v1/demo/reset" || true)"
    # 로그인하지 않았으면 401, 로그인했더라도 운영 환경에서는 403 이다
    [ "$reset_code" = "401" ] || [ "$reset_code" = "403" ] && ok "처음 데이터로 되돌리기는 막혀 있음($reset_code)" || bad "처음 데이터로 되돌리기가 막혀 있지 않습니다($reset_code)"

    if [ "$fail" = "0" ]; then echo "모두 통과했습니다."; else echo "확인할 것이 있습니다(위의 「확인」 줄)."; exit 1; fi
    ;;

  backup)
    need_env
    running mysql || die "DB 가 떠 있지 않습니다. scripts/prod.sh up 을 먼저 하세요."
    dir="${1:-backups}"
    mkdir -p "$dir"
    stamp="$(date +%Y%m%d-%H%M%S)"
    # 비밀번호는 컨테이너 안의 환경 값을 쓴다(명령줄에 드러나지 않는다)
    compose exec -T mysql sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysqldump -uroot --single-transaction --no-tablespaces --set-gtid-purged=OFF "$MYSQL_DATABASE"' > "$dir/design-$stamp.sql"
    compose exec -T runtime-db sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysqldump -uroot --single-transaction --no-tablespaces --set-gtid-purged=OFF "$MYSQL_DATABASE"' > "$dir/runtime-$stamp.sql"
    for file in "$dir/design-$stamp.sql" "$dir/runtime-$stamp.sql"; do
      grep -q 'Dump completed' "$file" || die "$file 이 끝까지 쓰이지 않았습니다."
    done
    chmod 600 "$dir/design-$stamp.sql" "$dir/runtime-$stamp.sql"
    echo "덤프했습니다: $dir/design-$stamp.sql ($(wc -c < "$dir/design-$stamp.sql" | tr -d ' ')바이트) · $dir/runtime-$stamp.sql ($(wc -c < "$dir/runtime-$stamp.sql" | tr -d ' ')바이트)"
    echo "대화 내용과 봇 설정이 들어 있습니다. 저장소에 올리지 마세요(backups/ 는 .gitignore 에 있습니다)."
    ;;

  public-up)
    need_env
    # 인터넷에 내놓는 명령이다. 실수로 치지 않게 한 번 더 막는다
    [ "${BOTSTUDIO_ALLOW_PUBLIC:-}" = "yes" ] || die "인터넷에 공개하는 명령입니다. 정말 내놓으려면 BOTSTUDIO_ALLOW_PUBLIC=yes 를 주고 다시 실행하세요(docs/배포_Cloudflare_터널.md 4-4 · 4-5)."
    [ -n "$(env_value TUNNEL_TOKEN)" ] || die "TUNNEL_TOKEN 이 비어 있습니다."
    docker compose "${PUBLIC_FILES[@]}" --env-file "$ENV_FILE" --profile demo --profile tunnel up -d --build "$@"
    echo "터널을 띄웠습니다. 지금부터 인터넷에서 들어올 수 있습니다."
    ;;

  help|-h|--help)
    sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
    ;;

  *)
    die "모르는 명령입니다: $cmd (scripts/prod.sh help)"
    ;;
esac
