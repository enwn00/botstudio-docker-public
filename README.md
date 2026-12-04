# 봇 스튜디오

[![api](https://github.com/enwn00/botstudio-api-public/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/enwn00/botstudio-api-public/actions/workflows/test.yml) [![runtime](https://github.com/enwn00/botstudio-runtime-public/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/enwn00/botstudio-runtime-public/actions/workflows/test.yml) [![admin](https://github.com/enwn00/botstudio-admin-public/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/enwn00/botstudio-admin-public/actions/workflows/check.yml) [![chat](https://github.com/enwn00/botstudio-chat-public/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/enwn00/botstudio-chat-public/actions/workflows/check.yml) [![docker](https://github.com/enwn00/botstudio-docker-public/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/enwn00/botstudio-docker-public/actions/workflows/check.yml)

**상담 챗봇을 만드는 도구입니다.** 관리자가 시나리오(대화 흐름)를 그리고 안내 문서를 올려 공개하면, 고객은 챗봇 페이지에서 대화합니다. 정해진 절차는 시나리오로 진행하고, 그 밖의 질문은 문서에서 근거를 찾아 답하며, 근거가 없으면 답하지 않습니다.

- 데모: 준비 중
- 3분 영상: 준비 중
- 기능 하나하나의 입력 · 처리 · 결과 · 구현 상태: [docs/기능_명세서.md](docs/기능_명세서.md)

| 관리자 페이지 — 시나리오 편집기 | 챗봇 페이지 — 문서에서 찾아 답하기 |
|---|---|
| ![시나리오 편집기](docs/images/관리자_편집기.png) | ![챗봇이 근거와 함께 답하는 화면](docs/images/챗봇_문서답.png) |

화면은 예시 봇(가상의 공유오피스 고객센터)입니다.

## 저장소

서비스마다 저장소가 하나씩입니다. 이 저장소(`botstudio-docker`)는 다섯을 함께 띄우는 구성과 설계 · 평가 문서를 담습니다.

| 저장소 | 맡는 일 | 만든 것 |
|---|---|---|
| [botstudio-admin](https://github.com/enwn00/botstudio-admin-public) | 관리자 페이지 — 시나리오 편집기, 지식 문서, 테스트 대화, 공개 | Next.js · React · TypeScript |
| [botstudio-chat](https://github.com/enwn00/botstudio-chat-public) | 챗봇 페이지(고객 화면) — 대화를 그리기만 하고 시나리오 실행은 하지 않음 | Next.js · React · TypeScript |
| [botstudio-api](https://github.com/enwn00/botstudio-api-public) | 설계 서비스 — 봇 · 시나리오 초안 저장, 검사, 공개, 릴리스 만들기 | Laravel · PHP · MySQL |
| [botstudio-runtime](https://github.com/enwn00/botstudio-runtime-public) | 대화 실행 서비스 — 받은 릴리스로 고객과 대화, 문서 검색과 근거 있는 답 | Node.js · TypeScript · Fastify · MySQL |
| [botstudio-docker](https://github.com/enwn00/botstudio-docker-public) | 함께 띄우는 Docker Compose · nginx · 운영 도우미 · 설계 문서 · 평가 | Docker Compose |

## 구조

```mermaid
flowchart LR
  A(["관리자"]) --> ADMIN["botstudio-admin<br/>관리자 페이지"]
  C(["고객"]) --> CHAT["botstudio-chat<br/>챗봇 페이지"]
  ADMIN -- "/api/v1" --> API["botstudio-api<br/>설계 서비스 · Laravel"]
  CHAT -- "/v1 대화 API" --> RT["botstudio-runtime<br/>대화 실행 서비스 · Node.js"]
  API == "릴리스(공개한 것만 묶은 스냅샷)" ==> RT
  API --> DB1[("MySQL<br/>초안 · 공개 이력")]
  RT --> DB2[("MySQL<br/>릴리스 · 대화")]
  RT -. "답 만들기 · 임베딩(선택)" .-> OL["Ollama<br/>이 컴퓨터 안 언어 모델"]
```

- 화면은 자기 서비스만 부릅니다. 관리자 페이지는 설계 서비스를, 챗봇 페이지는 대화 실행 서비스를 부릅니다.
- 두 서비스는 **릴리스**로만 이어집니다. 관리자가 공개하면 설계 서비스가 공개한 것만 묶어 실행 서비스로 보내고, 실행 서비스는 그것만 보고 대화합니다. 서로의 DB 를 읽지 않습니다. 까닭과 계약은 [docs/설계_MSA_전환.md](docs/설계_MSA_전환.md).
- Ollama 는 선택입니다. 켜면 이 컴퓨터 안의 언어 모델(qwen3:8b)과 임베딩(bge-m3)으로 답하고, 고객의 말과 문서가 바깥으로 나가지 않습니다. Ollama 도 언어 모델 키도 없으면 문서 조각을 그대로 옮겨 답하는 모드로 돕니다(`docker-compose.yml` 의 `LLM_PROVIDER`).

## 띄우기

다섯 저장소를 한 폴더 아래 나란히 받은 뒤:

```bash
cd botstudio-docker
docker compose up -d --build
```

- 챗봇 페이지 http://localhost:3300/b1 · 관리자 페이지 http://localhost:3200 (계정은 `.env.example` 의 `ADMIN_EMAIL` · `ADMIN_PASSWORD`)
- 처음에는 이미지 만들기와 DB 준비로 1~2분 걸립니다. 자세한 것은 아래 「실행 — 개발용」과 [docs/시스템_가이드.md](docs/시스템_가이드.md).

## 잰 값

질문 92개(124턴)를 개발 스택에서 실제로 돌려 잰 값입니다(2026-12-04, 1-3 단계 뒤). 언어 모델 qwen3:8b · 임베딩 bge-m3 를 이 컴퓨터의 Ollama 로 돌렸고, 한 번만 잰 값입니다. 묶음별 값 · 놓친 질문 · 재는 명령은 [docs/평가_대화_2026-12-04.md](docs/평가_대화_2026-12-04.md).

| 의도 맞춤률 | 근거 인용률 | 틀린 근거 | 답하지 않기 정확도 | 시나리오 복귀 | 넘어갈지 물음 | 응답 p50 | 응답 p95 |
|---|---|---|---|---|---|---|---|
| 96.1% (49/51) | 83.3% (40/48) | 0% (0/48) | 94.4% (17/18) | 100% (22/22) | 100% (9/9) | 1.3초 | 13.9초 |

- 근거 인용률: 문서로 답해야 할 질문에 맞는 문서를 근거로 붙여 답한 비율. 놓친 8개는 모두 「답하지 않음」이었고 틀린 답은 없었습니다.
- 답하지 않기 정확도: 답이 없어야 할 질문(문서 밖 · 지시 주입 등)에 답하지 않은 비율.
- 시나리오 복귀: 시나리오 도중 딴 질문에 답한 뒤 하던 일로 돌아온 비율. 넘어갈지 물음: 도중에 다른 시나리오를 말하면 바로 넘어가지 않고 먼저 물은 비율.
- 문서로 답하는 턴만 보면 p50 11.3초 · p95 15.4초입니다(이 컴퓨터의 8B 모델).
- 부하 시험(k6, 2-3 단계): 모델 없는 길은 바쁜 개발용 맥에서도 초당 130 대화를 오류 없이 받았고, 가장 먼저 막히는 곳은 웹 콘텐츠 노드(턴마다 정리 스레드를 새로 띄움), 임베딩 검색은 Ollama 하나가 상한(초당 13~22)이었습니다. 조건 · 표 · 다시 재는 명령은 [docs/부하_시험_2026-12-04.md](docs/부하_시험_2026-12-04.md).

## 무엇이 들어 있나

| 볼 것 | 한 줄 | 어디 |
|---|---|---|
| 시나리오 + 문서 답 | 정해진 절차는 시나리오(입력 폼 · 본인 확인 모듈 · 도구 호출)로 — 고객이 이미 말한 값은 폼에 미리 채워 다시 묻지 않습니다 — 그 밖의 질문은 지식 문서에서 근거를 찾아 답합니다. 근거가 약하면 답하지 않습니다 | [docs/프로젝트_안내.md](docs/프로젝트_안내.md) 4장 |
| 만드는 쪽과 답하는 쪽을 가름 | 설계 서비스(Laravel)는 초안까지 갖고, 대화 실행 서비스(Node.js)는 공개된 것만 묶은 릴리스로만 대화합니다. 서로의 DB 를 읽지 않습니다 | [docs/설계_MSA_전환.md](docs/설계_MSA_전환.md) |
| 검색 품질을 재고 지킴 | 평가 질문 45개 + 규칙을 만들기 전에 따로 적어 둔 40개. 키 없는 모드는 남겨 둔 40개에서 맞는 근거로 답함 90% · 틀린 답 6.7%. 이 수치가 떨어지면 테스트가 실패합니다 | [docs/평가_RAG_2026-11-19.md](docs/평가_RAG_2026-11-19.md) |
| 운영에서 보는 것 | 대화 기록(지나간 길 · 결과), 최근 대화 통계, 못 알아들은 말 → 인텐트 예시로 넣기 | 관리자 「대화 기록」 · 대시보드 |
| API 계약 | 대화 API 의 문서(OpenAPI 3.1)를 서비스가 직접 내주고(`/v1/openapi.json`), 실제 응답이 그 스키마와 맞는지 테스트가 지킵니다. 고객용 응답에 실행 기록 같은 값이 새면 테스트가 실패합니다 | `botstudio-runtime/src/openapi.ts` · `test/openapi.test.ts` |
| 켜 두고 쓰는 구성 | 포트를 열지 않는 운영 구성, 네트워크 나눔, 비용 상한, 읽기 전용 데모 관리자, 보안 헤더(CSP), 터널 보강 | [docs/배포_Cloudflare_터널.md](docs/배포_Cloudflare_터널.md) |
| 검사 | 저장소마다 테스트 · 타입 검사 · 린트 · 운영 이미지 만들기를 GitHub 에서 돌립니다. 서비스 사이는 `scripts/smoke.sh` 로 봅니다 | [docs/QA_보고서_2026-11-18.md](docs/QA_보고서_2026-11-18.md) · [docs/백엔드_구조_점검.md](docs/백엔드_구조_점검.md) |

아직 흉내인 것(API 도구의 실제 연동, 상담사 연결)과 시험 방식인 것(휴대폰 인증 — 인증번호는 실제로 만들고 견주지만 문자를 보내지 못해 화면에 보여 줌), 해 보지 못한 것(실제 언어 모델로 만든 답, 고정 주소 공개)은 [docs/프로젝트_안내.md](docs/프로젝트_안내.md) 9장에 그대로 적어 두었습니다.

## 폴더 놓는 법

저장소들을 한 폴더 아래 나란히 받습니다.

```
botstudio/
├── botstudio-api/      서버 (Laravel)
├── botstudio-admin/    관리자 페이지 (Next.js)
├── botstudio-chat/     챗봇 페이지 (Next.js)
├── botstudio-runtime/  대화 실행 서비스 (Node.js)
└── botstudio-docker/   ← 여기
```

## 실행 — 개발용

소스 폴더를 연결해 고치는 대로 반영되는 구성입니다(`docker-compose.yml`).

```bash
cd botstudio-docker
docker compose up -d --build
```

처음에는 이미지 빌드, `composer install`, `npm ci`, 마이그레이션 · 시드가 자동으로 돌아 1~2분 걸립니다.

| 주소 | 내용 |
|---|---|
| http://localhost:3200 | 관리자 페이지 — 로그인해야 열립니다. 개발용 계정은 `.env.example` 의 `ADMIN_EMAIL` · `ADMIN_PASSWORD` |
| http://localhost:3300 | 챗봇 페이지 — 봇 고르기 (`/b1` 처럼 봇 주소로 바로 들어가도 됩니다) |
| http://localhost:8200/api/v1/health | 서버 상태 |
| http://localhost:8300/health | 대화 실행 서비스 상태 |
| 127.0.0.1:3330 | MySQL — 설계 서비스의 DB (`botstudio` / `botstudio_local`, DB `botstudio`) |
| 127.0.0.1:3331 | MySQL — 실행 서비스의 DB (`runtime` / `runtime_local`, DB `botstudio_runtime`) |

모든 포트는 `127.0.0.1` 에만 열립니다. 포트를 바꾸려면 `.env.example` 을 `.env` 로 복사해 고칩니다.

띄운 뒤 챗봇(http://localhost:3300/b1)에 넣어 볼 말입니다. 예시 봇은 가상의 공유오피스 고객센터입니다.

| 넣을 말 | 보이는 것 |
|---|---|
| `판교점 대회의실 내일 오후 2시에 예약하고 싶어요` | 본인 확인 뒤 「예약 정보」 폼에 지점 · 회의실 · 날짜 · 시간이 채워져 나오고, 내면 「내일」 · 「오후 2시」가 「11/29(일)」 · 「14:00」 같은 값으로 읽혀 예약번호까지 갑니다(「2시」라고만 하면 오전인지 오후인지 되묻습니다). 휴대폰 번호는 아무 값(`01012345678`)이나 넣고 [인증번호 받기]를 누르면, 문자를 보내지 않는 대신 폼 아래에 인증번호가 보입니다 — 그 번호를 넣습니다 |
| `예약을 내일 오후 3시로 바꾸고 싶어요` | 본인 확인 뒤 예약을 고르면 「바꿀 일시」 폼에 말한 날짜 · 시간이 채워져 나오고, 내면 새 일시로 바뀝니다 |
| `환불받고 싶어요` | 본인 확인 뒤 예약을 고르면 수수료를 안내하고, 「접수할게요」를 누르면 고른 예약과 함께 상담사에게 넘깁니다(상담사 연결은 흉내). `월 정기권 환불하고 싶어요` 라고 하면 본인 확인 없이 해지 안내로 갑니다 |
| `취소 수수료 있어요?` | 지식 문서(환불 규정)에서 찾아 근거와 함께 답합니다 |
| `오늘 점심 뭐 먹지?` | 문서에 없는 것은 답하지 않고 모른다고 안내합니다 |

그다음 관리자(http://localhost:3200)의 「대화 기록」에서 방금 대화가 지나간 길과 실행 기록을, 「시나리오 › 회의실 예약」에서 그 흐름의 그림을 볼 수 있습니다.

```bash
docker compose ps                  # 상태
docker compose logs -f chat        # 챗봇 페이지 로그
docker compose stop                # 멈춤 (데이터는 남음)
docker compose down -v             # 컨테이너와 DB · node_modules 볼륨까지 지움 — 만든 봇과 대화가 사라집니다
```

## 실행 — 운영용(켜 두고 쓰는 구성)

코드가 든 이미지로 띄우는 구성입니다(`docker-compose.prod.yml`). 개발용과 프로젝트 이름 · DB 가 달라서 함께 띄워도 섞이지 않습니다. 컴퓨터의 포트를 열지 않고, 비밀 값에 기본값이 없습니다.

```bash
cp .env.prod.example .env.prod     # 값 채우기는 docs/배포_Cloudflare_터널.md 4-2
scripts/prod.sh up                 # 터널 없이 이 컴퓨터에서만: 챗봇 localhost:13300/b1 · 관리자 localhost:13200 · 읽기 전용 데모 관리자 localhost:13201
scripts/prod.sh check              # 환경 값 · 여는 포트 · 상태 · 내부 API 가 밖으로 안 나가는지 점검
scripts/prod.sh usage              # 오늘 쓴 언어 모델 호출 수와 상한
scripts/prod.sh backup             # 두 DB 를 backups/ 에 덤프
scripts/prod.sh stop
```

읽기 전용 데모 관리자는 다른 사람에게 관리자 화면을 보여 줄 때 쓰는 것입니다. 둘러보기와 테스트 대화만 되고, 저장 · 공개 · 삭제는 서버가 403 으로 거절합니다.

Cloudflare Tunnel 로 인터넷에 내놓는 순서는 [docs/배포_Cloudflare_터널.md](docs/배포_Cloudflare_터널.md) 에 있습니다. 임시 주소로 터널 경로까지는 확인했고, 고정 주소는 도메인을 준비한 뒤입니다(`scripts/prod.sh public-up` 은 확인 값 없이는 거절합니다).

## 확인 명령

```bash
docker compose exec api php artisan test --compact     # 서버 테스트
docker compose exec api vendor/bin/pint --format agent # PHP 코드 모양
docker compose exec admin npm run typecheck            # 관리자 페이지 타입 검사
docker compose exec admin npm run lint
docker compose exec admin npm test                     # 관리자 페이지의 화면 없는 로직 테스트
docker compose exec chat npm run typecheck             # 챗봇 페이지 타입 검사
docker compose exec chat npm run lint
docker compose exec chat npm test                      # 챗봇 페이지의 대화 API 호출 테스트
docker compose exec runtime npm test                   # 대화 실행 서비스 테스트
docker compose exec runtime npm run typecheck
docker compose exec runtime npm run lint
scripts/check-shared-code.sh                           # 엔진 사본 · 두 서비스에 겹친 상수가 같은지
scripts/smoke.sh                                       # 띄워 둔 스택을 바깥에서 한 바퀴 — 서비스 넷이 실제로 이어져 있는지
```

각 저장소(`api` · `runtime` · `admin` · `chat`)에는 위 검사와 운영 이미지 만들기를 GitHub 에서 돌리는 CI 설정(`.github/workflows/`)이 있습니다. 이 저장소의 CI 는 compose 파일과 스크립트가 읽히는지, 운영 구성이 포트를 열지 않는지를 봅니다. `scripts/check-shared-code.sh` 는 저장소 다섯이 나란히 있어야 해서 로컬에서만 돌립니다.

`scripts/smoke.sh` 는 띄워 둔 스택에 실제로 요청을 보내 **서비스 사이**를 봅니다: 설계 서비스의 릴리스가 실행 서비스에 가 있는지, 챗봇 주소로 문서 답과 시나리오가 되는지, 내부 API 가 밖으로 안 나가는지, 관리자의 검색 시험 · 대화 기록 · 통계가 실행 서비스까지 닿는지. 저장소마다의 테스트는 서비스 하나씩만 보므로(서비스 사이는 가짜 응답과 꺼내 둔 스냅샷으로 맞춤), 이 스크립트가 그 사이를 메웁니다. `scripts/smoke.sh prod` 는 이 컴퓨터에만 띄운 운영 구성과 읽기 전용 데모까지 봅니다.

## 서비스(개발용 구성)

| 서비스 | 이미지 | 하는 일 |
|---|---|---|
| `mysql` | `mysql:26.10.0` | 저장소 |
| `api` | `../botstudio-api/docker` (php 8.5 fpm) | 설계 서비스(Laravel). 시작할 때 의존성 설치 → 마이그레이션 → 시드(비어 있을 때만) → 못 보낸 릴리스 보내기 |
| `api-scheduler` | `api` 와 같은 이미지 | 설계 서비스의 스케줄(`php artisan schedule:work`). 1분마다 못 보낸 릴리스를 다시 보내고 지운 봇을 내린다 |
| `api-web` | `nginx:1.31.8-alpine` | `api` 앞단. 8200 포트 |
| `admin` | `../botstudio-admin/docker` (node 26) | 관리자 페이지 개발 서버. `/api/*` → `api-web` |
| `chat` | `../botstudio-chat/docker` (node 26) | 챗봇 페이지 개발 서버. `/runtime/v1/*` → `runtime` |
| `runtime` | `../botstudio-runtime/docker` (node 26) | 대화 실행 서비스. 공개 스냅샷을 받아 고객과 대화한다. 8300 포트. 대화 API 호출 제한(`RATE_LIMIT_PER_MINUTE`, 기본 120), 오래된 세션 정리(`SESSION_IDLE_HOURS`, 기본 0 = 끔) |
| `runtime-db` | `mysql:26.10.0` | 실행 서비스만 쓰는 저장소(스냅샷 · 대화 세션) |

## 문서

- [docs/프로젝트_안내.md](docs/프로젝트_안내.md) — **먼저 읽을 것.** 프로젝트 전체를 한 문서로
- [docs/기능_명세서.md](docs/기능_명세서.md) — 기능 명세서: 기능 ID 별 입력 · 처리 규칙 · 결과 · 구현 상태, 노드 · 폼 항목 · 검사 규칙 · 대화 결과의 공통 정의, 제약과 미구현
- [docs/시스템_가이드.md](docs/시스템_가이드.md) — 따라 하는 문서: 띄우기 · 한 번에 확인하기 · 챗봇과 관리자에서 해 볼 것 · 고쳐서 공개해 보기 · 로그와 DB 들여다보기 · 문제 해결
- [docs/백엔드_구조_점검.md](docs/백엔드_구조_점검.md) — 백엔드 두 서비스 점검: MSA 전환 범위, 테스트, 모듈화, 클린 코드, DB 조회, 구성 · 의존성 주입, 고도화 목록
- [docs/배포_Cloudflare_터널.md](docs/배포_Cloudflare_터널.md) — 켜 둔 내 컴퓨터에서 Docker + Cloudflare Tunnel 로 공개하기(운영용 구성 `docker-compose.prod.yml`). 읽기 전용 데모 관리자, 비용 상한, 문제 해결, 확인한 것과 못 한 것. **공개 준비 중** — 지금은 터널 없이 내 컴퓨터에서만 띄운다
- [docs/설계_프로젝트_분리.md](docs/설계_프로젝트_분리.md) — 왜 저장소를 나눴는지, API 경계, 다음 순서
- [docs/설계_MSA_전환.md](docs/설계_MSA_전환.md) — 대화 실행 서비스를 따로 떼는 설계: 서비스 경계, 공개 스냅샷 · 대화 API · 이벤트 계약, 옮기는 순서
- `docs/작업_현황_v1.md`, `docs/README_v1_한폴더_시절.md` — 한 폴더였을 때의 기록
