# 내 컴퓨터에서 공개하기 — Docker + Cloudflare Tunnel

> **지금은 보류(사용자 지시로 비공개 유지)입니다.** 2026-11-19 에 모든 작업을 비공개로 두기로 정했습니다. 인터넷에 내놓는 단계(4-4 · 4-5 · 4-6)는 하지 않고, 이 컴퓨터 안에서만 띄워 확인하는 4-3 까지만 씁니다. 터널을 띄우지 않고, Cloudflare 에 연결하지 않고, 실제 언어 모델 키도 넣지 않습니다. 저장소도 모두 비공개로 둡니다. 아래 공개 절차는 나중을 위해 지우지 않고 남겨 둔 것입니다.

켜 둔 컴퓨터 한 대에서 봇 스튜디오를 띄우고, Cloudflare Tunnel 로 챗봇 페이지를 인터넷에 공개하는 방법입니다.
공유기 포트를 열지 않고, HTTPS 는 Cloudflare 가 붙이며, 내 IP 는 드러나지 않습니다.

지금은 **개발에 쓰는 맥**을 데모 서버로 씁니다. 그래서 절차는 맥 기준이고, 개발용 구성과 한 컴퓨터에서 함께 띄우는 경우를 5장에 따로 적었습니다. 나중에 다른 PC(윈도우)로 옮길 때 달라지는 것은 9장에 있습니다.

> 이 문서의 구성은 **이 맥에서 터널 없이 띄워 확인한 것**까지입니다. 실제 터널 연결과 재부팅 뒤 자동 시작은 직접 해 보지 못했습니다. 무엇을 확인했고 무엇이 남았는지는 10장에 있습니다.

## 1. 결과

| 주소 | 누가 | 무엇 |
|---|---|---|
| `https://bot.<내 도메인>/b1` | 누구나 | 챗봇 페이지(예시 봇). 이력서에 적는 주소 — 보류(사용자 지시로 비공개 유지) |
| `https://bot-admin.<내 도메인>` | 나만(Cloudflare Access) | 관리자 페이지 — 보류(사용자 지시로 비공개 유지) |
| `http://localhost:13300/b1` · `http://localhost:13200` | 이 컴퓨터에서만 | 운영 구성을 터널 없이 띄웠을 때의 챗봇 · 관리자 페이지. **지금 쓰는 것은 이쪽입니다** |

그 밖의 것(설계 서비스, 대화 실행 서비스, DB 둘)에는 밖에서 닿을 주소가 없습니다.

주소 이름은 `.env.prod` 와 Cloudflare 설정에서 정하는 것이라 바꿔도 됩니다. 정할 때 두 가지만 지킵니다.

- **서브도메인은 한 단계만.** `bot.<내 도메인>` 은 되고 `admin.bot.<내 도메인>` 은 HTTPS 가 붙지 않습니다(Cloudflare 의 기본 인증서는 `*.<내 도메인>` 한 단계만 덮습니다).
- **같은 도메인에 다른 프로젝트도 올린다면 접두어를 붙입니다.** 그래서 예시가 `admin` 이 아니라 `bot-admin` 입니다. 터널도 프로젝트마다 하나씩 따로 만듭니다(토큰이 다릅니다) — 이 구성의 `cloudflared` 는 이 프로젝트의 화면 둘에만 닿습니다.

## 2. 구성

```mermaid
flowchart LR
  V[방문자] --> CF[Cloudflare]
  ME[나] --> AC[Cloudflare Access] --> CF
  CF -. 터널 .-> T[cloudflared]
  subgraph PC[내 컴퓨터 · docker compose]
    T --> CHAT[chat<br/>챗봇 페이지]
    T --> ADMIN[admin<br/>관리자 페이지]
    CHAT --> RT[runtime<br/>대화 실행 서비스]
    ADMIN --> WEB[api-web] --> API[api<br/>설계 서비스]
    API -- 릴리스 --> RT
    API --> DB1[(mysql)]
    RT --> DB2[(runtime-db)]
  end
  RT -. 답 · 임베딩 .-> LLM[Claude · Voyage]
```

- 구성 파일은 개발용(`docker-compose.yml`)과 따로인 `docker-compose.prod.yml` 입니다. 프로젝트 이름(`botstudio-prod`)과 볼륨이 달라서 개발용과 섞이지 않습니다.
- 운영용은 코드가 이미지 안에 있습니다. 소스 폴더를 컨테이너에 연결하지 않고, 화면은 개발 서버가 아니라 빌드한 결과물로 돕니다.
- 어떤 컨테이너도 컴퓨터의 포트를 열지 않습니다. `cloudflared` 가 Cloudflare 쪽으로 **나가는** 연결만 만듭니다.
- 네트워크를 넷으로 나눠 닿는 범위를 줄였습니다.

| 네트워크 | 들어 있는 것 | 뜻 |
|---|---|---|
| `edge` | cloudflared · chat · admin | 터널이 닿는 것은 화면 둘뿐 |
| `app` | chat · admin · api-web · api · api-scheduler · runtime | 서비스끼리 부르는 길 |
| `design-data` | mysql · api · api-scheduler | 설계 서비스의 DB. 인터넷으로 나가지 못함 |
| `runtime-data` | runtime-db · runtime | 실행 서비스의 DB. 인터넷으로 나가지 못함 |

## 3. 준비물

- 켜 두는 컴퓨터: Docker Desktop 이 도는 맥. 운영 구성은 메모리를 1.2GB 쯤 씁니다(잰 값, 5장). GPU 는 필요 없습니다 — 임베딩과 답 생성은 바깥 API 가 합니다.
- Cloudflare 계정과, Cloudflare 에 연결한 내 도메인.
- (선택) Anthropic · Voyage API 키. 없으면 문서 답이 가짜 모드로 돕니다.

### 맥을 서버로 켜 두려면(직접 설정)

컴퓨터가 잠들거나 Docker 가 꺼지면 데모도 꺼집니다. 세 가지를 직접 맞춥니다.

- **잠자기 끄기** — 전원에 연결해 둔 동안 잠들지 않게 합니다. 뚜껑을 닫으면 잠드는 것도 감안합니다.
- **Docker Desktop 을 로그인할 때 자동으로 시작** — 꺼져 있으면 재부팅 뒤 컨테이너가 돌아오지 않습니다. 재부팅 뒤에는 로그인까지 해야 Docker 가 뜹니다.
- **Docker Desktop 의 메모리 할당** — 개발용과 함께 띄울 때의 사용량은 5장에 있습니다.

## 4. 순서

### 4-1. 저장소 확인

다섯 저장소가 한 폴더에 나란히 있어야 합니다(구성 파일이 옆 폴더를 가리킵니다). 개발하던 컴퓨터라면 이미 그렇게 되어 있으니 넘어갑니다.
운영 이미지는 **그때 폴더에 있는 코드**로 만들어집니다. 공개할 내용이 커밋돼 있는지, 하다 만 변경이 섞여 있지 않은지 먼저 봅니다.

```text
botstudio/
  botstudio-docker/    ← 여기서 명령을 실행
  botstudio-api/
  botstudio-runtime/
  botstudio-admin/
  botstudio-chat/
```

### 4-2. 환경 값 파일 만들기

`botstudio-docker` 폴더에서 예시를 복사해 `.env.prod` 를 만듭니다. 이 파일은 저장소에 올라가지 않습니다(`.gitignore`).

```bash
cp .env.prod.example .env.prod
```

비밀 값은 직접 만들어 넣습니다. 설계 서비스 이미지를 먼저 한 번 만들어 두면, 아래 명령으로 운영체제와 상관없이 만들 수 있습니다.

```bash
docker build -f ../botstudio-api/docker/Dockerfile.prod --target app -t botstudio-api:prod ../botstudio-api
```

```bash
docker run --rm --entrypoint php botstudio-api:prod artisan key:generate --show
```

```bash
docker run --rm --entrypoint php botstudio-api:prod -r "echo bin2hex(random_bytes(24)), PHP_EOL;"
```

- 첫 명령의 결과(`base64:` 로 시작)를 `APP_KEY` 에 넣습니다.
- 둘째 명령을 다섯 번 돌려 `INTERNAL_SECRET` · `DB_PASSWORD` · `DB_ROOT_PASSWORD` · `RUNTIME_DB_PASSWORD` · `RUNTIME_DB_ROOT_PASSWORD` 에 서로 다른 값을 넣습니다.
- `CHAT_PUBLIC_URL` · `ADMIN_PUBLIC_URL` 에 공개할 주소를 넣습니다.
- DB 비밀번호는 **처음 띄울 때 정해집니다.** 나중에 `.env.prod` 만 바꾸면 접속이 끊깁니다.

### 4-3. 터널 없이 먼저 띄워 보기

공개하기 전에 내 컴퓨터 안에서만 열어 확인합니다.

```bash
docker compose -f docker-compose.prod.yml -f docker-compose.prod.local.yml --env-file .env.prod up -d --build
```

- 챗봇: http://localhost:13300/b1
- 관리자: http://localhost:13200
- 상태: `docker compose -f docker-compose.prod.yml ps` 에서 모두 `running`(DB · runtime · chat · admin 은 `healthy`)

확인이 끝나면 내립니다(데이터는 남습니다).

```bash
docker compose -f docker-compose.prod.yml -f docker-compose.prod.local.yml --env-file .env.prod stop
```

### 4-4. Cloudflare 에서 할 일(직접) — 보류(사용자 지시로 비공개 유지)

계정 · 도메인 · 토큰은 직접 다룹니다. 메뉴 이름은 바뀔 수 있으니 Cloudflare 의 지금 안내를 따르세요.

1. Zero Trust 에서 터널을 하나 만들고(연결 방식은 cloudflared), 나오는 **토큰**을 `.env.prod` 의 `TUNNEL_TOKEN` 에 넣습니다.
2. **관리자 주소를 잇기 전에** Access 에서 `bot-admin.<내 도메인>` 을 보호하는 애플리케이션을 만들고, 허용 대상에 내 이메일만 넣습니다. 관리자 페이지에는 아직 로그인이 없어서, 이 보호 없이 주소를 이으면 누구나 봇을 고칠 수 있습니다.
3. 터널의 공개 호스트 이름을 둘 만듭니다.

| 호스트 이름 | 서비스 |
|---|---|
| `bot.<내 도메인>` | `http://chat:3000` |
| `bot-admin.<내 도메인>` | `http://admin:3000` |

`api-web` · `runtime` · DB 에는 호스트 이름을 만들지 않습니다.

### 4-5. 공개 — 보류(사용자 지시로 비공개 유지)

```bash
docker compose -f docker-compose.prod.yml --env-file .env.prod --profile tunnel up -d --build
```

`docker-compose.prod.local.yml` 은 붙이지 않습니다(포트를 열지 않고 터널로만 나갑니다).

### 4-6. 공개한 뒤 확인 — 보류(사용자 지시로 비공개 유지)

- 다른 망(휴대폰 데이터)에서 `https://bot.<내 도메인>/b1` 이 열리고 대화가 된다.
- 로그인하지 않은 브라우저에서 `https://bot-admin.<내 도메인>` 은 Cloudflare 로그인 화면이 먼저 나온다.
- `https://bot.<내 도메인>/runtime/internal/bots` 는 404 다(내부 API 는 밖으로 나가지 않는다).
- 관리자 대시보드에 「릴리스 N · 반영됨」이 보인다.

## 5. 개발용 구성과 한 컴퓨터에서 함께 띄우기

개발용(`docker-compose.yml`, 프로젝트 `botstudio`)을 띄워 둔 채로 운영 구성(`botstudio-prod`)을 함께 띄워도 됩니다. 2026-11-19 에 이 맥(메모리 16GB, Docker 에 7.7GB 할당)에서 둘을 함께 띄워 확인했습니다.

| 볼 것 | 결과 |
|---|---|
| 이름 | 컨테이너 · 볼륨 · 네트워크가 프로젝트 이름으로 갈려 겹치지 않음(`botstudio-prod-…` 과 `botstudio-…`) |
| 포트 | 운영 구성은 포트를 열지 않음. 터널 없이 확인할 때만 127.0.0.1:13200 · 13300 을 쓰고, 개발용(3200 · 3300 · 8200 · 8300 · 3330 · 3331)과 다름 |
| DB · 데이터 | 서로 다른 MySQL 볼륨. 예시 봇과 지식 문서는 **각자** 따로 들어가고, 한쪽에서 고친 것이 다른 쪽에 보이지 않음 |
| 릴리스 | 따로 감 — 함께 띄웠을 때 운영은 릴리스 1, 개발용은 릴리스 31 이었고 서로 건드리지 않음 |
| 1분 스케줄 | 스케줄러가 둘 뜨지만 각자 자기 DB 의 릴리스만 자기 실행 서비스로 보냄. 겹쳐 보내는 일 없음 |
| 대화 | 두 챗봇 주소에서 동시에 대화가 됨 |
| 메모리 | 운영 구성 8개 컨테이너 약 1.2GB(그중 MySQL 둘이 약 0.9GB). 개발용 봇 스튜디오 약 1.2~1.4GB. 다른 프로젝트 컨테이너까지 38개를 함께 띄운 전체가 약 4.8GB 로, 할당 7.7GB 안에 들어옴 |

알아 둘 것

- **공개되는 봇은 운영 구성의 것입니다.** 개발용 관리자(localhost:3200)에서 고친 내용은 공개 주소에 나가지 않습니다. 공개 데모의 봇 · 지식 문서는 `https://bot-admin.<내 도메인>` 에서 고칩니다.
- **명령이 어느 쪽을 향하는지 주의합니다.** `botstudio-docker` 폴더에서 `-f` 없이 치는 `docker compose …` 는 개발용이고, 운영 구성은 늘 `-f docker-compose.prod.yml` 을 붙입니다.
- **코드를 고쳐도 운영 구성은 바뀌지 않습니다.** 운영 이미지는 만들 때의 코드를 담고 있어서, 다시 빌드해 올리기 전까지는 그대로입니다. 개발하던 것이 공개 데모로 새어 나가지 않습니다.
- 메모리가 빠듯해지면 개발용을 잠깐 내리거나(`docker compose stop`), Docker Desktop 의 할당을 늘립니다. 운영 구성의 MySQL 둘이 가장 많이 씁니다.

## 6. 운영

| 일 | 방법 |
|---|---|
| 기록 보기 | `docker compose -f docker-compose.prod.yml logs -f runtime` (서비스 이름을 바꿔서) |
| 새 버전 올리기 | 고친 코드를 커밋해 둔 뒤 4-5 의 명령을 다시 실행(바뀐 이미지만 다시 만들고 바뀐 컨테이너만 다시 띄웁니다) |
| 잠깐 내리기 | `docker compose -f docker-compose.prod.yml --profile tunnel stop` |
| 재부팅 뒤 | 컨테이너는 `restart: unless-stopped` 라 Docker 가 뜨면 함께 뜹니다. Docker Desktop 은 **로그인해야** 뜨므로, 로그인할 때 자동 시작을 켜 두고 재부팅 뒤에는 로그인합니다 |
| 백업 | `docker compose -f docker-compose.prod.yml exec mysql sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" botstudio' > backup.sql` |
| 감시 | 바깥 감시 서비스가 `https://bot.<내 도메인>/b1` 을 몇 분마다 열어 보게 합니다 |

`down -v` 처럼 볼륨을 지우는 명령은 DB 를 지웁니다. 쓰지 않습니다.

## 7. 공개 데모로 쓸 때 조절하는 값

`.env.prod` 에서 정합니다.

| 값 | 기본 | 뜻 |
|---|---|---|
| `RATE_LIMIT_PER_MINUTE` | 60 | 대화 API 를 고객 주소마다 1분에 받는 횟수. 넘으면 429 |
| `SESSION_IDLE_HOURS` | 24 | 이 시간 동안 입력이 없던 대화를 지웁니다 |
| `SEED_DEMO` | true | 봇이 하나도 없을 때 예시 봇(가상의 공유오피스 고객센터)을 넣습니다 |
| `ANTHROPIC_API_KEY` · `VOYAGE_API_KEY` | 비움 | 비우면 가짜 모드. 넣으면 호출마다 요금이 나갑니다 |
| `LLM_DAILY_LIMIT` | 300 | 언어 모델을 하루에 부르는 총 횟수(답 · 인텐트 보조 · 이어지는 질문 다시 쓰기). 넘으면 모델을 부르지 않고 「지금은 이용이 많아 … 잠시 쉬고 있어요」라고 안내합니다 |
| `LLM_SESSION_LIMIT` | 20 | 대화 하나에서 언어 모델을 부르는 횟수 |
| `EMBEDDING_DAILY_LIMIT` | 3000 | 고객의 말을 하루에 임베딩하는 횟수. 넘으면 낱말 검색으로만 찾습니다 |
| `DEMO_NOTICE` | 예시에 문장 있음 | 챗봇 화면 맨 위에 띄우는 안내. 비우면 띄우지 않습니다 |

상한에 닿아도 시나리오 · 간편 답변 · 상담사 연결은 그대로 됩니다. 오늘 쓴 양은 `docker compose -f docker-compose.prod.yml exec runtime node -e "fetch('http://127.0.0.1:3000/health').then(r=>r.json()).then(j=>console.log(j.knowledge.usage))"` 로 봅니다.

## 8. 공개 전에 남은 일

공개 자체가 보류(사용자 지시로 비공개 유지)입니다. 아래는 보류를 풀 때 먼저 정해야 하는 것들입니다.

구성은 준비됐지만, 아래는 아직 되어 있지 않습니다. 실제로 공개하기 전에 정해야 합니다.

1. **비용 상한의 숫자를 정해야 합니다.** 하루 · 대화당 호출 수 상한은 들어가 있습니다(7장). 기본값(하루 300 · 대화당 20)이 실제로 얼마의 요금인지는 실제 키로 돌려 봐야 압니다. 코드의 상한과 별개로, 제공자(Anthropic · Voyage) 쪽에서 월 지출 한도를 낮게 정해 두는 것을 권합니다 — 코드에 문제가 생겨도 거기서 멈춥니다.
2. **호출 제한이 고객 주소를 제대로 보는지 터널 뒤에서는 확인하지 못했습니다.** 터널 없이 확인한 것은 여기까지입니다: 챗봇 페이지는 `X-Forwarded-For` 를 고치지 않고 넘기고, 실행 서비스는 그 헤더의 맨 뒤 주소를 고객으로 봅니다(`TRUST_PROXY_HOPS=1`). Cloudflare 가 그 자리에 실제 고객 주소를 붙여 주므로 터널 뒤에서는 방문자마다 따로 세어질 것으로 봅니다. 공개 뒤 `docker compose -f docker-compose.prod.yml logs runtime` 의 `remoteAddress` 가 방문자마다 다른지 한 번 보세요. 모두 같으면 방문자 전체가 한 한도를 나눠 쓰는 것입니다.
3. **실제 Claude · Voyage 로는 돌려 보지 않았습니다.** 답의 품질과 근거 기준값은 `평가_RAG_2026-11-19.md` 의 평가를 실제 키로 돌린 뒤 정합니다.
4. **데모 안내 문장을 확인하세요.** 예약 변경 폼이 휴대폰 번호를 받습니다(인증은 시험용). `.env.prod` 의 `DEMO_NOTICE` 문장이 챗봇 화면 맨 위에 뜹니다. 예시 문장을 그대로 쓰거나 고쳐 쓰고, 비워 두지는 마세요.
5. **관리자 페이지에 로그인이 없습니다.** Cloudflare Access 가 유일한 문입니다. 면접관에게 관리자 화면을 보여 주려면 Access 에 그 사람의 이메일을 넣거나, 화면 캡처 · 영상을 씁니다.
6. **이 저장소들을 공개로 바꾸려면 먼저 정할 것이 있습니다.** 2026-11-19 에 다섯 저장소의 전체 커밋 기록을 검사했습니다(더해진 줄 전부를 정규식으로). API 키 · 개인 키 · 토큰 · `.env` 파일은 기록에 들어간 적이 없고, 커밋 작성자 메일은 모두 GitHub noreply 주소입니다. 다만 **옛 커밋에 실제 회사 · 제품 이름이 두 곳** 남아 있습니다: `botstudio-admin` 의 `public/prototype-v2.html`(커밋 `302ca5c` 부터), `botstudio-docker` 의 `docs/설계_프로젝트_분리.md`(커밋 `ae2ade4`). 지금 파일에서는 둘 다 일반 표현으로 바꿨지만 기록에는 남습니다. 고를 수 있는 길은 셋입니다 — 이 저장소들은 비공개로 두고 쇼케이스 저장소만 공개하기, 기록을 고쳐 쓰기(강제 푸시가 필요해 직접 정하실 일), 기록 없이 새 저장소에 올리기.

## 9. 나중에 다른 PC(윈도우)로 옮길 때

구성 파일은 그대로 쓸 수 있을 것으로 보지만 **직접 해 보지 않았습니다.** 달라지는 것만 적습니다.

- Docker Desktop + WSL2 가 필요합니다. 운영 이미지는 소스 폴더를 연결하지 않아서, 윈도우의 느린 파일 공유는 걸리지 않습니다.
- 다섯 저장소를 한 폴더에 나란히 새로 받습니다(비공개 저장소라 GitHub 로그인이 필요합니다).
- 데이터를 가져가려면 6장의 백업으로 덤프를 떠서 새 PC 의 MySQL 에 넣습니다. `.env.prod` 도 옮깁니다(비밀 값이 든 파일입니다).
- 터널 토큰은 같은 것을 쓰면 주소가 그대로 새 PC 로 옵니다. 두 컴퓨터에서 같은 터널을 동시에 띄우면 요청이 둘로 나뉘니, 옮길 때는 한쪽을 먼저 내립니다.
- Docker Desktop 은 로그인해야 뜨므로, 사람 없이 재부팅에서 돌아오게 하려면 자동 시작과 자동 로그인이 필요합니다.

## 10. 확인한 것과 못 한 것

2026-11-19, 이 맥에서 운영 구성을 터널 없이 띄워(`docker-compose.prod.local.yml` 을 덧붙여) 확인했습니다. 키가 없어 문서 답은 가짜 모드였습니다.

### 확인한 것

| 항목 | 결과 |
|---|---|
| 운영 이미지 다섯 개 만들기 | 모두 성공(실행 서비스 304MB, 화면 둘 각 745MB, 설계 서비스 671MB, nginx 63MB) |
| 빈 DB 에서 처음 뜨기 | 마이그레이션 → 예시 봇 2개와 지식 문서 3개 → 설정 · 경로 캐시 → 릴리스 2건 전달까지 스스로 함 |
| 화면 | 챗봇 · 관리자 페이지가 빌드한 결과물로 뜸 |
| 대화 | 입력 폼, 간편 답변, 문서 답(근거 표시), 상담사 연결 |
| 내부 API | 챗봇 주소로는 닿지 않음(404) |
| 운영 모드 | 처음 데이터로 되돌리기는 403, 오류 응답에 스택 추적 없음 |
| 호출 제한 | 같은 주소로 70번 → 60번 성공 · 10번 429(`Retry-After: 60`), 다른 주소는 따로 셈 |
| 비용 상한 | 대화당 상한을 2로 낮춰 띄우니 문서 답 두 번 뒤 셋째 질문에 「이 대화에서 문서를 찾아 답할 수 있는 횟수를 다 썼어요 …」 안내. 간편 답변과 시나리오는 그 뒤에도 됨. `/health` 에 오늘 쓴 양이 나옴 |
| 데모 안내 | `DEMO_NOTICE` 에 넣은 문장이 챗봇의 봇 정보로 내려옴(화면의 띠는 개발용 구성에서 확인) |
| 네트워크 나눔 | 실행 서비스에서 설계 DB 의 이름을 찾지 못함, DB 컨테이너는 인터넷으로 나가지 못함, 실행 서비스는 나감 |
| 실행 사용자 | 화면 둘 · 실행 서비스는 `node`, 스케줄러와 PHP 작업 프로세스는 `www-data` |
| 스케줄러 | 1분마다 `releases:deliver` 가 도는 기록 |
| 터널을 넣은 구성 | 서비스 9개로 풀리고 컴퓨터에 여는 포트가 0개, `cloudflared` 이미지(2026.11.1)를 받을 수 있음 |
| 개발용과 함께 띄우기 | 이름 · 포트 · 데이터 · 릴리스 · 스케줄이 서로 겹치지 않고, 메모리가 할당 안에 들어옴(5장) |

### 확인하지 못한 것

- **실제 터널 연결.** `cloudflared` 를 토큰으로 실행해 보지 않았습니다. Cloudflare 계정 · 도메인 · Access 설정은 직접 하셔야 합니다.
- **재부팅 뒤 돌아오는 것.** 맥을 껐다 켠 뒤 Docker 와 컨테이너가 스스로 다시 뜨는지.
- **다른 PC(윈도우)로 옮기기.** 9장의 내용은 해 보지 않은 것입니다.
- **터널 뒤에서의 고객 주소.** 8장 2번.
- **실제 언어 모델 · 임베딩으로 도는 것.** 키 없이 가짜 모드로만 봤습니다.
- **오래 켜 둔 상태.** 며칠 켜 뒀을 때의 메모리 · 디스크(기록은 컨테이너마다 10MB × 5개로 묶어 두었습니다).
