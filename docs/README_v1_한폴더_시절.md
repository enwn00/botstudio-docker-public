# 챗봇 관리자 (대화그래프 편집기) — Docker 개발판

시나리오 + 문서(RAG) 하이브리드 상담 봇의 **관리자 화면**입니다.
HTML 시안을 실제 서버 구성으로 옮긴 판입니다.

- 화면: Next.js(React) — 봇 고르기 → 대화그래프 목록 → 새 그래프 만들기 → 캔버스에서 노드 잇기 → 노드 안 설정 → 테스트 → 공개
- API: Laravel — 봇·대화그래프 초안 저장, 공개(버전 +1, 이력), 그래프 구조 검사
- DB: MySQL — 초안 그래프와 운영(공개) 그래프를 따로 저장

> 소재(공유오피스, 회원, 회의실 예약)는 모두 가상입니다. 회사 소스·스키마·고객 데이터는 쓰지 않았습니다.

## 실행

```bash
cd chatbot-admin
docker compose up -d --build
```

처음에는 이미지 빌드, `composer install`, `npm ci`, 마이그레이션·시드가 자동으로 돌아 1~2분 걸립니다.

| 주소 | 내용 |
|---|---|
| http://localhost:3200 | 관리자 화면 (Next.js 개발 서버) |
| http://localhost:8200/api/v1/health | API 상태 (PHP·Laravel·MySQL 버전) |
| 127.0.0.1:3330 | MySQL (`chatbot` / `chatbot_local`, DB `chatbot_admin`) |
| http://localhost:3200/prototype.html | 원본 HTML 시안 (비교용) |

모든 포트는 `127.0.0.1` 에만 열립니다. 포트는 `WEB_PORT`, `API_PORT`, `MYSQL_PORT` 환경 변수로 바꿀 수 있습니다.

```bash
docker compose ps                 # 상태
docker compose logs -f frontend   # Next 로그
docker compose down               # 멈춤 (데이터는 볼륨에 남음)
docker compose down -v            # 멈추고 MySQL·node_modules 볼륨까지 지움
```

시험 데이터를 처음 상태로 되돌리려면 봇 목록 화면의 [시안 데이터로 되돌리기]를 누르거나 아래를 부릅니다(로컬 환경에서만 동작).

```bash
curl -X POST http://localhost:8200/api/v1/demo/reset
```

## 구성과 버전 (2026-11-12 기준 최신)

| 서비스 | 이미지 / 버전 | 역할 |
|---|---|---|
| `frontend` | `node:26.13.1-bookworm-slim` · Next.js 16.4.6 · React 19.3.1 · TypeScript 7.0.2 · ESLint 10.14.0 | 화면. `/api/*` 요청은 `next.config.ts` rewrites 로 `web` 에 넘김 |
| `web` | `nginx:1.31.8-alpine` | PHP-FPM 앞단 |
| `backend` | `php:8.5.12-fpm` · Laravel 13.42.0 · Composer 2.11 | API (`/api/v1`) |
| `mysql` | `mysql:26.10.0` (utf8mb4) | 저장소 |

브라우저는 `frontend`(3200) 하나만 부릅니다. 같은 출처라 CORS 설정이 필요 없습니다.

### TypeScript 7 과 ESLint

TypeScript 7.0 은 아직 프로그래밍 API 가 없어 typescript-eslint 와 Next.js 빌드의 타입 검사가 TS 7 을 직접 쓰지 못합니다.
TypeScript 팀 안내대로 두 판을 나란히 둡니다(`frontend/package.json`).

```json
"@typescript/native": "npm:typescript@^7.0.2",
"typescript": "npm:@typescript/typescript6@^6.0.2"
```

- `tsc` 명령(= `npm run typecheck`)은 TS 7.0.2 입니다.
- `typescript` 를 불러가는 도구(ESLint, `next build`)는 TS 6.0 API 를 씁니다.
- typescript-eslint 가 TS 7.1 API 를 지원하면 별칭을 걷어 냅니다.

## 폴더

```
chatbot-admin/
├── docker-compose.yml
├── docker/
│   ├── backend/   Dockerfile(php-fpm + 확장) · entrypoint.sh(설치·마이그레이션·시드) · php.ini · fpm-pool.conf
│   ├── frontend/  Dockerfile · entrypoint.sh(package-lock 이 바뀌면 npm ci)
│   └── nginx/     default.conf
├── backend/       Laravel
│   ├── app/Http/Controllers/Api/   Health · Bot · Flow · Demo
│   ├── app/Http/Resources/         BotResource · FlowResource (화면이 쓰는 JSON 모양)
│   ├── app/Models/                 Bot · Flow · FlowPublish
│   ├── app/Support/GraphValidator  그래프 구조·공개 조건 검사(서버가 다시 확인)
│   ├── database/migrations/        bots · flows · flow_publishes
│   ├── database/seeders/           PrototypeSeeder + data/prototype-seed.json(시안 데이터)
│   └── tests/Feature/FlowApiTest   API 테스트
├── frontend/      Next.js (App Router, src/)
│   ├── src/app/                    layout · page · globals.css(시안 CSS)
│   ├── src/lib/                    types · store · actions · api · engine · rules · graph · catalog · ai · josa
│   └── src/components/             Studio · pages · editor/(Editor·Canvas·Inspector·Panels) · Chat · Modals · PhoneTab · RefsTab
└── docs/작업_현황.md               지금까지 한 것 · 확인한 것 · 남은 일
```

## API (`/api/v1`)

| 메서드 | 경로 | 내용 |
|---|---|---|
| GET | `/health` | PHP·Laravel·DB 버전 |
| GET | `/bots` | 봇 목록(흐름·공개 이력 포함) |
| POST | `/bots` | 봇 만들기(흐름 묶음 포함) |
| PATCH | `/bots/{bot}` | 이름·설명·채널·인텐트·컨텍스트·평가 세트 |
| POST | `/bots/{bot}/flows` | 흐름 만들기 (`id` 는 영문·숫자·`_` 40자 이내) |
| PUT | `/bots/{bot}/flows/{flowKey}` | 초안 저장(이름·사용 여부·그래프) — 운영 버전은 그대로 |
| DELETE | `/bots/{bot}/flows/{flowKey}` | 흐름 지우기 (시스템 흐름은 422) |
| POST | `/bots/{bot}/flows/{flowKey}/publish` | 공개 — 그래프 검사 후 운영 버전 +1, 이력 추가 |
| POST | `/demo/reset` | 시안 데이터로 되돌리기 (`APP_ENV=local` 에서만) |

잘못된 요청은 422 와 `errors` 를 돌려주고, 화면은 그 문구를 그대로 토스트로 보여 줍니다.
그래프 JSON 의 빈 객체(`{}`)가 배열로 바뀌지 않도록 모델 캐스트는 `object` 를 씁니다.

## 화면 상태를 다루는 방식

시안과 같은 구조입니다. `src/lib/store.ts` 의 객체(`S`, `ED`, `SESS`)를 이벤트에서 직접 고치고 `emit()` 하면,
`useSyncExternalStore` 로 구독한 루트가 화면 전체를 다시 그립니다.

- 그래프를 바꾸는 일은 `actions.ts` 의 `mutate(fn)` 로 감싸 되돌리기 지점과 「저장 안 됨」 판정을 함께 처리합니다.
- 글자 칸은 처음 들어갈 때 한 번만 되돌리기 지점을 남겨, ⌘/Ctrl+Z 한 번에 입력 전체가 돌아갑니다.
- 노드 카드 크기를 CSS 로 고정해, 연결선 좌표를 DOM 을 재지 않고 계산합니다(`graph.ts` 의 `inPoint`·`outPoint`).
- 이 방식 때문에 React Compiler 규칙 `react-hooks/immutability` 는 `eslint.config.mjs` 에서 껐습니다(React Compiler 는 켜지 않음).
  화면이 커지면 불변 갱신(예: zustand + immer)으로 바꾸고 규칙을 다시 켭니다.

## 확인 명령

```bash
docker compose exec backend php artisan test          # API 테스트 (sqlite 메모리 DB)
docker compose exec backend vendor/bin/pint --test    # PHP 코드 모양
docker compose exec frontend npm run typecheck        # TS 7 타입 검사
docker compose exec frontend npm run lint             # ESLint
docker compose exec frontend npx next build           # 운영 빌드(개발 서버와 동시에 돌려도 됨)
```

## 아직 흉내만 내는 것

도구(부품) 호출 결과, 문서 검색(RAG), 말로 만들기(LLM 생성)는 시안처럼 화면 안의 정해진 값으로 동작합니다.
서버 쪽 검사도 구조·연결·공개 필수 조건만 봅니다. 남은 일은 [docs/작업_현황.md](docs/작업_현황.md)에 있습니다.

## Laravel Boost

`backend/` 에 Laravel Boost 가이드라인·스킬을 설치했습니다(`backend/CLAUDE.md`, `backend/AGENTS.md`). MCP 서버는 켜지 않았습니다.
PHP 는 호스트에 설치하지 않고 컨테이너 안에서만 씁니다(`docker compose exec backend ...`).
