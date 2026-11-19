# botstudio-docker

봇 스튜디오의 프로젝트들을 로컬에서 함께 띄우는 실행 구성입니다. 코드는 없고, Docker Compose 파일과 nginx 설정, 설계 문서만 있습니다.

**프로젝트가 처음이면 [docs/프로젝트_안내.md](docs/프로젝트_안내.md) 부터 읽으세요.** 무엇을 하는 도구인지, 어떻게 생겼는지, 어디를 보면 되는지 그 문서 하나에 있습니다.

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

## 실행

```bash
cd botstudio-docker
docker compose up -d --build
```

처음에는 이미지 빌드, `composer install`, `npm ci`, 마이그레이션 · 시드가 자동으로 돌아 1~2분 걸립니다.

| 주소 | 내용 |
|---|---|
| http://localhost:3200 | 관리자 페이지 |
| http://localhost:3300 | 챗봇 페이지 — 봇 고르기 (`/b1` 처럼 봇 주소로 바로 들어가도 됩니다) |
| http://localhost:8200/api/v1/health | 서버 상태 |
| http://localhost:8300/health | 대화 실행 서비스 상태 |
| 127.0.0.1:3330 | MySQL — 설계 서비스의 DB (`botstudio` / `botstudio_local`, DB `botstudio`) |
| 127.0.0.1:3331 | MySQL — 실행 서비스의 DB (`runtime` / `runtime_local`, DB `botstudio_runtime`) |

모든 포트는 `127.0.0.1` 에만 열립니다. 포트를 바꾸려면 `.env.example` 을 `.env` 로 복사해 고칩니다.

```bash
docker compose ps                  # 상태
docker compose logs -f chat        # 챗봇 페이지 로그
docker compose down                # 멈춤 (데이터는 남음)
docker compose down -v             # 멈추고 DB · node_modules 볼륨까지 지움
```

## 확인 명령

```bash
docker compose exec api php artisan test --compact     # 서버 테스트
docker compose exec api vendor/bin/pint --format agent # PHP 코드 모양
docker compose exec admin npm run typecheck            # 관리자 페이지 타입 검사
docker compose exec admin npm run lint
docker compose exec chat npm run typecheck             # 챗봇 페이지 타입 검사
docker compose exec chat npm run lint
docker compose exec runtime npm test                   # 대화 실행 서비스 테스트
docker compose exec runtime npm run typecheck
docker compose exec runtime npm run lint
scripts/check-shared-code.sh                           # 엔진 사본 · 두 서비스에 겹친 상수가 같은지
```

각 저장소(`api` · `runtime` · `admin` · `chat`)에는 위 검사를 GitHub 에서 돌리는 CI 설정(`.github/workflows/`)이 있습니다. `scripts/check-shared-code.sh` 는 저장소 다섯이 나란히 있어야 해서 로컬에서만 돌립니다.

## 서비스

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
- [docs/백엔드_구조_점검.md](docs/백엔드_구조_점검.md) — 백엔드 두 서비스 점검: MSA 전환 범위, 테스트, 모듈화, 클린 코드, DB 조회, 구성 · 의존성 주입, 고도화 목록
- [docs/배포_Cloudflare_터널.md](docs/배포_Cloudflare_터널.md) — 켜 둔 내 컴퓨터에서 Docker + Cloudflare Tunnel 로 공개하기. **공개는 보류(사용자 지시로 비공개 유지)** — 지금은 터널 없이 내 컴퓨터에서만 띄운다(운영용 구성 `docker-compose.prod.yml`)
- [docs/설계_프로젝트_분리.md](docs/설계_프로젝트_분리.md) — 왜 저장소를 나눴는지, API 경계, 다음 순서
- [docs/설계_MSA_전환.md](docs/설계_MSA_전환.md) — 대화 실행 서비스를 따로 떼는 설계: 서비스 경계, 공개 스냅샷 · 대화 API · 이벤트 계약, 옮기는 순서
- `docs/작업_현황_v1.md`, `docs/README_v1_한폴더_시절.md` — 한 폴더였을 때의 기록
