#!/usr/bin/env bash
# 두 곳에 같은 내용으로 적어 둔 코드가 어긋나지 않았는지 본다. 어긋나면 무엇이 다른지 적고 1 로 끝난다.
#
#   1. 관리자 페이지에 남은 사본 — botstudio-runtime/src/engine 과 botstudio-admin/src/lib 의 같은 이름 파일.
#      대화 엔진(engine.ts)과 인텐트 고르기 · 발화 나누기는 R4 뒤 대화 실행 서비스에만 있다(관리자 테스트 탭은 미리보기 세션을 부른다).
#      편집기가 쓰는 그래프 · 노드 · 검사 규칙과 엔터티 뽑기만 사본으로 남는다.
#      - 통째로 같은 파일: 다른 것은 가져오기 경로뿐이어야 한다(.ts 확장자, 「지금 봇」을 주는 곳: runtime 은 context, admin 은 store).
#      - 앞부분만 같은 파일(nlu · rules): runtime 파일의 표시 줄 앞까지가 admin 파일과 같아야 한다. 가져오기 줄은 견주지 않는다.
#   2. 두 서비스에 겹쳐 적은 상수 — 설계 서비스(PHP)와 대화 실행 서비스(TypeScript)가 같은 값을 따로 들고 있는 것.
#      API 도구의 필수 입력, 기본 엔터티, 흐름 종류, 노드 종류, 목록 노드의 상한 · 표시 방식, 웹 콘텐츠 노드의 상한. 2 는 compose 로 api · runtime 이 떠 있어야 한다.
#   3. 두 화면에 같이 둔 그리기 · 판정 — botstudio-chat 과 botstudio-admin 의 src/components/rich(정리된 나무 · 목록 · 웹 콘텐츠 그리기 · 틀 CSS)와
#      src/lib/cond.ts(입력 폼의 보이는 조건 판정 — 실행 서비스 src/engine/cond.ts 와도 1번에서 견준다). 통째로 같아야 한다.
#   4. 첫 화면 안내 카드 규칙 — chat src/lib/firstrun.ts 와 admin src/lib/settings.ts 의 GUIDE_DEFAULTS · guideLines · pickTryItems
#      (머리 줄 다음의 몸이 같아야 한다)와 isHandoff · isQuestion 한 줄, 기본 문구는 api app/Support/BotSettings.php GUIDE_DEFAULTS 와도 견준다.
#
# 쓰는 법(botstudio-docker 폴더에서):  scripts/check-shared-code.sh
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="${CHECK_ROOT:-..}"  # 저장소들이 나란히 있는 폴더(시험할 때만 바꾼다)
RUNTIME_ENGINE="$ROOT/botstudio-runtime/src/engine"
ADMIN_LIB="$ROOT/botstudio-admin/src/lib"
WHOLE_FILES=(graph catalog types josa util list web cond form mask chart customerName)
# 이름:표시 줄 — runtime 파일에서 이 줄부터는 대화 실행 서비스에만 있다
PREFIX_FILES=("nlu:/* ── 인텐트 고르기" "rules:/* ── 발화 나누기")
failed=0

echo "1. 관리자 페이지에 남은 사본(runtime src/engine ↔ admin src/lib)"
if [[ -f "$ADMIN_LIB/engine.ts" ]]; then
  echo "   ✗ engine.ts — 관리자 페이지에 대화 엔진 사본이 다시 생겼습니다(R4 뒤에는 대화 실행 서비스에만 둡니다)"
  failed=1
fi
for entry in "${PREFIX_FILES[@]}"; do
  name="${entry%%:*}"
  marker="${entry#*:}"
  runtime_file="$RUNTIME_ENGINE/$name.ts"
  admin_file="$ADMIN_LIB/$name.ts"
  if ! grep -qF "$marker" "$runtime_file"; then
    echo "   ✗ $name.ts — runtime 파일에 표시 줄 「$marker」이 없습니다"
    failed=1
    continue
  fi
  # 표시 줄 앞까지, 가져오기 줄과 끝의 빈 줄을 빼고 견준다
  runtime_part=$(awk -v m="$marker" 'index($0, m) == 1 { exit } { print }' "$runtime_file" | grep -v '^import ' | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}')
  admin_part=$(grep -v '^import ' "$admin_file" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}')
  if difference=$(diff <(printf '%s\n' "$runtime_part") <(printf '%s\n' "$admin_part")); then
    echo "   ✓ $name.ts(「$marker」 앞까지)"
  else
    echo "   ✗ $name.ts — 「$marker」 앞까지가 다릅니다(왼쪽 runtime, 오른쪽 admin):"
    echo "$difference" | sed 's/^/       /'
    failed=1
  fi
done
for name in "${WHOLE_FILES[@]}"; do
  runtime_file="$RUNTIME_ENGINE/$name.ts"
  admin_file="$ADMIN_LIB/$name.ts"
  if [[ ! -f "$runtime_file" || ! -f "$admin_file" ]]; then
    echo "   ✗ $name.ts — 한쪽에 파일이 없습니다"
    failed=1
    continue
  fi
  # runtime 쪽 가져오기 경로를 admin 모양으로 바꾼 뒤 견준다
  if difference=$(diff <(sed -E -e "s#from '\./([A-Za-z]+)\.ts'#from './\1'#g" -e "s#from '\./context'#from './store'#g" "$runtime_file") "$admin_file"); then
    echo "   ✓ $name.ts"
  else
    echo "   ✗ $name.ts — 가져오기 경로 말고도 다릅니다(왼쪽 runtime, 오른쪽 admin):"
    echo "$difference" | sed 's/^/       /'
    failed=1
  fi
done

echo "2. 두 서비스에 겹쳐 적은 상수(설계 서비스 ↔ 대화 실행 서비스)"
design=$(docker compose exec -T api php -r '
  require "vendor/autoload.php";
  echo json_encode([
    "parts" => App\Support\GraphValidator::PARTS,
    "systemEntities" => App\Support\BotNlu::SYSTEM_ENTITIES,
    "flowKinds" => App\Models\Flow::KINDS,
    "nodeTypes" => App\Support\GraphValidator::TYPES,
    "listLimits" => App\Support\ListRules::LIMITS,
    "listLayouts" => App\Support\ListRules::LAYOUTS,
    "webLimits" => App\Support\WebRules::LIMITS,
    "formLimits" => App\Support\FormRules::LIMITS,
    "formTypes" => App\Support\FormRules::TYPES,
  ], JSON_UNESCAPED_UNICODE);
')
printf '%s' "$design" | docker compose exec -T runtime node --input-type=module -e '
  import { readFileSync } from "node:fs";
  import { PARTS, SAMPLE_TOOLS, TYPES } from "./src/engine/catalog.ts";
  import { SYSTEM_ENTITIES } from "./src/engine/nlu.ts";
  import { FLOW_KINDS } from "./src/snapshot.ts";
  import { LIST_LAYOUTS, LIST_LIMITS } from "./src/engine/list.ts";
  import { WEB_LIMITS } from "./src/engine/web.ts";
  import { FORM_LIMITS, FORM_FIELD_TYPES } from "./src/engine/form.ts";

  const design = JSON.parse(readFileSync(0, "utf8"));
  const runtime = {
    parts: Object.fromEntries([...PARTS, ...SAMPLE_TOOLS].map((part) => [part.id, part.inputs.filter((input) => input.req).map((input) => input.label)])),
    systemEntities: SYSTEM_ENTITIES.map((entity) => entity.id),
    flowKinds: FLOW_KINDS,
    nodeTypes: Object.keys(TYPES),
    listLimits: LIST_LIMITS,
    listLayouts: LIST_LAYOUTS,
    webLimits: WEB_LIMITS,
    formLimits: FORM_LIMITS,
    formTypes: FORM_FIELD_TYPES,
  };
  const labels = { parts: "API 도구와 필수 입력", systemEntities: "기본 엔터티", flowKinds: "흐름 종류", nodeTypes: "노드 종류", listLimits: "목록 노드의 상한", listLayouts: "목록 표시 방식", webLimits: "웹 콘텐츠 노드의 상한", formLimits: "입력 폼의 상한", formTypes: "입력 폼 항목 종류" };
  // 순서는 보지 않는다(같은 것을 갖고 있는지만 본다)
  const canonical = (value) => JSON.stringify(Array.isArray(value) ? [...value].sort() : Object.fromEntries(Object.entries(value).sort()));
  let failed = false;
  for (const [key, label] of Object.entries(labels)) {
    if (canonical(design[key]) === canonical(runtime[key])) { console.log(`   ✓ ${label}`); continue; }
    failed = true;
    console.log(`   ✗ ${label}\n       설계 서비스: ${JSON.stringify(design[key])}\n       실행 서비스: ${JSON.stringify(runtime[key])}`);
  }
  process.exit(failed ? 1 : 0);
' || failed=1

echo "3. 두 화면에 같이 둔 그리기 · 판정(chat ↔ admin src/components/rich · form, src/lib/cond.ts)"
if [[ ! -f "$ROOT/botstudio-chat/src/lib/cond.ts" ]]; then
  echo "   ✗ cond.ts — 고객 채팅창에 보이는 조건 판정 사본이 없습니다"
  failed=1
elif difference=$(diff "$ROOT/botstudio-chat/src/lib/cond.ts" "$ADMIN_LIB/cond.ts"); then
  echo "   ✓ lib/cond.ts(보이는 조건 판정 — 서버 · 관리자 · 채팅창 같은 함수)"
else
  echo "   ✗ lib/cond.ts — 다릅니다(왼쪽 chat, 오른쪽 admin):"
  echo "$difference" | sed 's/^/       /'
  failed=1
fi
# 그리기 부품 — rich(정리된 나무 · 목록 · 웹 콘텐츠)와 form(입력 폼 카드)
for dir in rich form; do
  CHAT_DIR="$ROOT/botstudio-chat/src/components/$dir"
  ADMIN_DIR="$ROOT/botstudio-admin/src/components/$dir"
  for name in $( (ls "$CHAT_DIR" 2>/dev/null; ls "$ADMIN_DIR" 2>/dev/null) | sort -u ); do
    if [[ ! -f "$CHAT_DIR/$name" || ! -f "$ADMIN_DIR/$name" ]]; then
      echo "   ✗ $dir/$name — 한쪽에 파일이 없습니다"
      failed=1
    elif difference=$(diff "$CHAT_DIR/$name" "$ADMIN_DIR/$name"); then
      echo "   ✓ $dir/$name"
    else
      echo "   ✗ $dir/$name — 다릅니다(왼쪽 chat, 오른쪽 admin):"
      echo "$difference" | sed 's/^/       /'
      failed=1
    fi
  done
done

echo "4. 첫 화면 안내 카드 규칙(chat lib/firstrun.ts ↔ admin lib/settings.ts ↔ api BotSettings::GUIDE_DEFAULTS)"
CHAT_FIRSTRUN="$ROOT/botstudio-chat/src/lib/firstrun.ts"
ADMIN_SETTINGS="$ADMIN_LIB/settings.ts"
API_SETTINGS="$ROOT/botstudio-api/app/Support/BotSettings.php"
# 함수 · 상수의 몸(머리 줄 다음부터 닫는 줄까지) — 돌려주는 타입 이름은 두 화면이 달라도 되므로 머리 줄은 견주지 않는다
body_of() { awk -v head="$2" 'found && /^}/ { print; exit } found { print } index($0, head) == 1 { found = 1 }' "$1"; }
line_of() { grep -m1 "^$2" "$1" || true; }
if [[ ! -f "$CHAT_FIRSTRUN" || ! -f "$ADMIN_SETTINGS" || ! -f "$API_SETTINGS" ]]; then
  echo "   ✗ 안내 카드 사본 — 세 파일 중 없는 것이 있습니다"
  failed=1
else
  for part in "export const GUIDE_DEFAULTS" "export function guideLines" "export function pickTryItems"; do
    chat_body=$(body_of "$CHAT_FIRSTRUN" "$part"); admin_body=$(body_of "$ADMIN_SETTINGS" "$part")
    if [[ -z "$chat_body" ]]; then
      echo "   ✗ ${part##* } — chat 에서 찾지 못했습니다"; failed=1
    elif difference=$(diff <(printf '%s\n' "$chat_body") <(printf '%s\n' "$admin_body")); then
      echo "   ✓ ${part##* }"
    else
      echo "   ✗ ${part##* } — 다릅니다(왼쪽 chat, 오른쪽 admin):"; echo "$difference" | sed 's/^/       /'; failed=1
    fi
  done
  for helper in "const isHandoff" "const isQuestion"; do
    if [[ "$(line_of "$CHAT_FIRSTRUN" "$helper")" == "$(line_of "$ADMIN_SETTINGS" "$helper")" && -n "$(line_of "$CHAT_FIRSTRUN" "$helper")" ]]; then
      echo "   ✓ ${helper##* }"
    else
      echo "   ✗ ${helper##* } — chat 과 admin 이 다릅니다"; failed=1
    fi
  done
  # 기본 문구 — TS 의 key: '값' 과 PHP 의 'key' => '값' 을 key=값 꼴로 바꿔 견준다
  ts_pairs=$(body_of "$CHAT_FIRSTRUN" "export const GUIDE_DEFAULTS" | sed -nE "s/^ *([a-z]+): (.*),$/\1=\2/p")
  php_pairs=$(awk '/const GUIDE_DEFAULTS = \[/ { found = 1; next } found && /\];/ { exit } found { print }' "$API_SETTINGS" | sed -nE "s/^ *'([a-z]+)' => (.*),$/\1=\2/p")
  if [[ -n "$ts_pairs" && "$ts_pairs" == "$php_pairs" ]]; then
    echo "   ✓ 기본 문구(api BotSettings::GUIDE_DEFAULTS)"
  else
    echo "   ✗ 기본 문구 — chat 과 api 가 다릅니다(왼쪽 chat, 오른쪽 api):"
    diff <(printf '%s\n' "$ts_pairs") <(printf '%s\n' "$php_pairs") | sed 's/^/       /'
    failed=1
  fi
fi

if [[ $failed -ne 0 ]]; then
  echo "어긋난 곳이 있습니다. 한쪽을 고쳤다면 다른 쪽도 같이 고치세요."
  exit 1
fi
echo "모두 같습니다."
