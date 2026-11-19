#!/usr/bin/env bash
# 두 곳에 같은 내용으로 적어 둔 코드가 어긋나지 않았는지 본다. 어긋나면 무엇이 다른지 적고 1 로 끝난다.
#
#   1. 대화 엔진 사본 — botstudio-runtime/src/engine 과 botstudio-admin/src/lib 의 같은 이름 파일.
#      다른 것은 가져오기 경로뿐이어야 한다(.ts 확장자, 「지금 봇」을 주는 곳: runtime 은 context, admin 은 store).
#   2. 두 서비스에 겹쳐 적은 상수 — 설계 서비스(PHP)와 대화 실행 서비스(TypeScript)가 같은 값을 따로 들고 있는 것.
#      API 도구의 필수 입력, 기본 엔터티, 흐름 종류, 노드 종류. 2 는 compose 로 api · runtime 이 떠 있어야 한다.
#
# 쓰는 법(botstudio-docker 폴더에서):  scripts/check-shared-code.sh
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="${CHECK_ROOT:-..}"  # 저장소들이 나란히 있는 폴더(시험할 때만 바꾼다)
RUNTIME_ENGINE="$ROOT/botstudio-runtime/src/engine"
ADMIN_LIB="$ROOT/botstudio-admin/src/lib"
ENGINE_FILES=(engine nlu rules graph catalog types josa util)
failed=0

echo "1. 대화 엔진 사본(runtime src/engine ↔ admin src/lib)"
for name in "${ENGINE_FILES[@]}"; do
  runtime_file="$RUNTIME_ENGINE/$name.ts"
  admin_file="$ADMIN_LIB/$name.ts"
  if [[ ! -f "$runtime_file" || ! -f "$admin_file" ]]; then
    echo "   ✗ $name.ts — 한쪽에 파일이 없습니다"
    failed=1
    continue
  fi
  # runtime 쪽 가져오기 경로를 admin 모양으로 바꾼 뒤 견준다
  if difference=$(diff <(sed -E -e "s#from '\./([a-z]+)\.ts'#from './\1'#g" -e "s#from '\./context'#from './store'#g" "$runtime_file") "$admin_file"); then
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
  ], JSON_UNESCAPED_UNICODE);
')
printf '%s' "$design" | docker compose exec -T runtime node --input-type=module -e '
  import { readFileSync } from "node:fs";
  import { PARTS, TYPES } from "./src/engine/catalog.ts";
  import { SYSTEM_ENTITIES } from "./src/engine/nlu.ts";
  import { FLOW_KINDS } from "./src/snapshot.ts";

  const design = JSON.parse(readFileSync(0, "utf8"));
  const runtime = {
    parts: Object.fromEntries(PARTS.map((part) => [part.id, part.inputs.filter((input) => input.req).map((input) => input.label)])),
    systemEntities: SYSTEM_ENTITIES.map((entity) => entity.id),
    flowKinds: FLOW_KINDS,
    nodeTypes: Object.keys(TYPES),
  };
  const labels = { parts: "API 도구와 필수 입력", systemEntities: "기본 엔터티", flowKinds: "흐름 종류", nodeTypes: "노드 종류" };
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

if [[ $failed -ne 0 ]]; then
  echo "어긋난 곳이 있습니다. 한쪽을 고쳤다면 다른 쪽도 같이 고치세요."
  exit 1
fi
echo "모두 같습니다."
