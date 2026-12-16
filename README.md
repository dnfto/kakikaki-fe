# カキカキ (kakikaki)
**카키카키**는 Flutter와 Supabase를 기반으로 한 일본어 학습 지원 애플리케이션입니다. 
---

[스토리보드와 ERD](docs/design/README.md) · [DB 무결성과 권한 점검](docs/database-integrity.md)

## Tech Stack

- **FrontEnd**: Flutter (Dart)
- **BackEnd**: Supabase

---

## 브랜치 전략 (Branch Strategy)

본 프로젝트는 효율적인 협업과 안정적인 배포를 위해 **Git Flow** 기반의 브랜치 전략을 사용합니다.
아래는 팀원이 2명 이상일 경우 시나리오이며,
현재는 1인 개발로 진행되고 있는 관계로 개발 편의성을 위해 `main`, `develop` 브랜치만 운용합니다.
필요 시 `feat/` 브랜치도 간헐적으로 운용합니다.

### 1. 브랜치 구조
| 브랜치명 | 역할 | 설명 |
| :--- | :--- | :--- |
| **`main`** | **배포 브랜치** | 스토어에 출시된 가장 안정적인 코드입니다. 직접 커밋하지 않습니다. |
| **`release/`** | **출시 준비** | 심사 전 최종 버그 수정 및 버전(`pubspec.yaml`)을 조정하는 단계입니다. |
| **`develop`** | **개발 중심** | 다음 버전 출시를 위해 모든 기능이 합쳐지는 메인 개발 브랜치입니다. |
| **`feat/`** | **기능 개발** | 새로운 기능 단위로 생성하며, 작업 완료 후 `develop`으로 합칩니다. |
| **`hotfix/`** | **긴급 수정** | 출시된 앱에서 발견된 치명적인 버그를 급히 수정할 때 사용합니다. |

### 2. 작업 흐름 (Workflow)
1. 새로운 기능을 만들 때는 `develop`에서 **`feat/기능명`** 브랜치를 생성합니다.
2. 기능 구현이 끝나면 `develop` 브랜치로 **Pull Request (PR)**를 보냅니다.
3. 배포 시점이 되면 `develop`에서 **`release/vX.X.X`**를 생성하여 최종 점검을 수행합니다.
4. 배포가 완료되면 `main`에 병합하고 **버전 태그(Tag)**를 답니다. 수정 사항은 `develop`에도 반영합니다.

---

## 시작하기 (Setup)

### 1. 환경 변수 설정

프로젝트 실행을 위해 환경별 `.env` 파일이 필요합니다. `.env.example` 파일을 참고하여 생성하세요.

```bash
# 개발 환경용 설정
cp .env.example dev.env

# 프로덕션 환경용 설정
cp .env.example prod.env
```

### 2. 프로젝트 초기화

Flutter 3.47.2와 Dart 3.13.2에서 검증했습니다. 다국어 원본을 병합한 뒤 의존성을 설치하고 다국어 코드와 모델을 생성합니다. 한 단계라도 실패하면 즉시 종료합니다.

```bash
make init
```

---

## 개발 및 실행 (Development)

모든 실행 명령어는 Flavor(`dev` / `prod`) 구분을 지원합니다.

### 앱 실행

| 명령어        | 설명                                           |
| ------------- | ---------------------------------------------- |
| `make run-dev`  | 개발 환경 실행 (dev flavor / `dev.env`)        |
| `make run-prod` | 프로덕션 환경 실행 (prod flavor / `prod.env`) |

### 코드 생성 및 UI 관리

| 명령어           | 설명                                                                 |
| ---------------- | -------------------------------------------------------------------- |
| `make generate`  | 코드 자동 생성 (`build_runner`)                                      |
| `make l10n`      | 다국어 파일(L10n) 생성                                               |
| `make splash`    | 스플래시 화면 생성                                                   |
| `make icons`     | 앱 아이콘 생성                                                       |
| `make ios-env`   | iOS용 환경설정 동기화 (`dev.env` / `prod.env` 변경 후 실행) |

---

## 빌드 및 배포 (Build)

### Android 빌드

```bash
# 개발용 APK 빌드 (Debug)
make android-dev-build

# 스토어 배포용 AAB 빌드 (Release, Play Store용)
make android-prod-build
```

### iOS 빌드 (macOS 전용)

```bash
# 개발용 빌드 (Debug Scheme)
make ios-dev-build

# 앱스토어 배포용 IPA 빌드 (Release, App Store용)
make ios-prod-build
```

### Supabase Edge Functions 배포

```bash
# Gemini Agent 및 계정 삭제 함수 등 배포
make supa-deploy
```

온라인 일기 교정에는 Edge Function의 `DIARY_WEBHOOK_SECRET`과 AI 제공자 설정이 필요합니다. [서버 AI 설정](supabase/learning/README.md#openrouter-server-configuration)에 따라 무료 모델을 먼저 사용합니다. 무료 경로를 모두 사용할 수 없을 때만 유료 결제와 데이터 무보관 조건을 검증한 Gemini를 호출합니다. 같은 Supabase 프로젝트의 Vault에 함수 URL을 `kakikaki_diary_webhook_url`로, `DIARY_WEBHOOK_SECRET`과 같은 값을 `kakikaki_diary_webhook_secret`으로 저장합니다. DB가 일기 분석 요청을 보내면 함수가 이 공유 비밀을 확인한 뒤 분석을 시작합니다.

개발 환경에서는 운영과 다른 Supabase 프로젝트 또는 로컬 인스턴스를 사용합니다. 마이그레이션은 기존 앱 스키마 위에 적용되므로 빈 DB에서 시작할 때는 기존 스키마가 먼저 필요합니다.

---

## 유지보수 및 유틸리티

### 프로젝트 클린 (전체 초기화)

빌드 캐시, 의존성, iOS Pods, 생성된 파일을 모두 지우고 다시 설치합니다. 코드가 꼬였을 때 사용하세요.

```bash
make clean-all
```

### 코드 분석 및 테스트

| 명령어         | 설명                                      |
| -------------- | ----------------------------------------- |
| `make analyze` | 정적 분석                                 |
| `make warning` | 경고(Warning) 확인 (생성된 파일 제외)     |
| `make test`    | 유닛 테스트                               |

### Git 관리 (민감 정보 제거 등)

| 명령어 | 설명 |
| ------ | ---- |
| `make git-rm-cached FILE_PATH=<경로>` | 캐시에서 파일 제거 (로컬 파일은 유지) |
| `make git-remove-history FILE_PATH=<경로>` | 히스토리에서 파일 완전 삭제 (**주의: 히스토리 재작성**) |

---

## 주의 사항

- **Flavor 설정**: Android는 `build.gradle`에, iOS는 Xcode Scheme에 각 flavor(`dev` / `prod`)가 정의되어 있어야 합니다.
- **iOS 환경**: iOS 관련 빌드 및 `ios-env` 명령어는 **반드시 macOS** 환경에서 실행해야 합니다.
- **Firebase**: 환경별 Firebase 설정(`google-services.json`, `GoogleService-Info*.plist` 등)이 올바른지 확인하세요.

---

## 명령어 도움말

전체 명령어 목록은 터미널에서 아래와 같이 입력하여 확인할 수 있습니다.

```bash
make help
```

## Performance benchmarking

### What the clocks measure

Online correction goes from Flutter to the submission RPC, then through an ID-only
database webhook to the `gemini-agent` Edge Function. The app observes a committed
result via Realtime. It never waits on an HTTP request directly to an AI model.

| Clock | Measurement and boundary |
| --- | --- |
| Flutter | Start at online submission. `submit_ack` measures the RPC round trip. `subscribed`, `realtime`, `read_start` or `snapshot_start`, `read_end`, `result_ready` and `done_frame` are elapsed milliseconds from start. The last mark is the frame callback after the completion state, not a guarantee the page is visible. |
| Postgres | `dispatchMs` runs from recording the idempotent submission to the successful database claim. It includes commit, queueing, network, handler startup and part of the claim. It overlaps the client and Edge clocks. |
| Edge | `diary_timing` includes first-handler flag, module setup after imports, body readiness, claim, correction, post-processing, recommendation lookups, save, save acknowledgement and total handler time including push. Platform provisioning and imports are outside `initMs`. Push runs after the save. |
| Router | Discovery includes concurrent catalog, health and ranking work still pending after any prefetch. Quota reservation and accounting are separate DB timings. Each attempt measures provider round trip through body download and local JSON decoding, validation and normalization separately. |
| Provider | Only Groq-reported prompt and completion durations populate `promptMs` and `completionMs`. Other adapters leave these null. Network time includes more than inference. |
| Synthetic caller | `totalMs` covers local Node request through response parsing. `serverMs` is handler duration before response serialization. Their difference includes network, platform and serialization overhead. Deployment and inter-batch sleeps are excluded. |

Do not add overlapping clocks. For a device trace, use a development account and synthetic diary on a verified development project. Submit once with the processing screen visible.

```sh
flutter run --flavor dev -t lib/main.dart --dart-define-from-file=dev.env --dart-define=FLAVOR=dev --dart-define=DIARY_TIMING=true
```

Match the random UUID in `diary_timing` and `ai_attempt` records across Flutter and Edge logs.
Uncertain submission retries reuse this idempotency key. Legacy claims without a current
submission get an Edge-only UUID. Reopening a wait screen has no original stopwatch.
Client timing is off by default. Time a physical device separately from the benchmark.

### Reproduce a run

Use Node 23.11+ and the existing Supabase CLI. All commands run from the repository root.
The default offline fixture exercises scheduling, expected text checks and reporting only.
It has no measured latency or model quality. Run the routing tests for simulated paid failover.

```sh
node benchmark/diary/run.mjs
node benchmark/diary/run.mjs --cases recovery --targets groq120 --workflow
node benchmark/diary/run.mjs --cases coverage --workflow
bash scripts/test_diary_recommendations.sh --compare
node --experimental-strip-types --test test/*.test.mjs
flutter test --no-pub --reporter expanded
```

For live runs, authenticate the CLI and choose a dedicated Supabase test project with the
AI migrations and verified free-provider secrets below. The CLI rejects the current
production project before deployment. Use separate provider quotas for tests as well.
The runner deploys a randomly
named temporary function, authenticates with a random in-memory capability checked against
an expiring digest, accepts only compiled case IDs and targets, then deletes the function.
No arbitrary diary can be supplied through its endpoint. It excludes Gemini credentials
even on projects configured for paid fallback. It uses the real quota, cooldown and
accounting tables. Runs consume shared free capacity and can affect routing for other
requests. Check the CLI deletion confirmation. If interrupted by a hard kill, delete
the printed temporary slug with `supabase functions delete <slug> --project-ref <ref> --yes`.
Access expires after one hour. Split longer runs into smaller batches.

```sh
export BENCH_PROJECT_REF='<20-character-test-project-ref>'

# Full free routing and lookups against an empty synthetic library
node benchmark/diary/run.mjs --live --workflow --gap 61 --label flow
# Isolate the 882-character case on the test project
node benchmark/diary/run.mjs --live --cases recovery --targets groq120 --workflow --label long
# Compare the 785-character diary once per free model on a dedicated test project
node benchmark/diary/run.mjs --live --cases coverage --targets groq20,groq120 --review --label coverage

# One provider or a pinned model
node benchmark/diary/run.mjs --live --targets openrouter --cases tense
node benchmark/diary/run.mjs --live --targets cf --cases tense
node benchmark/diary/run.mjs --live --targets groq120 --gap 61 --repeat 2

# Same cases, two pinned models per batch, original and experimental compact prompts
node benchmark/diary/run.mjs --live --baseline --targets groq120,groq20 --concurrency 2 --gap 61 --label before
sleep 61
node benchmark/diary/run.mjs --live --compact --targets groq120,groq20 --concurrency 2 --gap 61 --label after

# Controlled concurrency and opt-in review of synthetic outputs
node benchmark/diary/run.mjs --live --targets route --cases tense,particle --repeat 2 --concurrency 2 --gap 61 --review --label stress
node benchmark/diary/run.mjs --compare benchmark/diary/results/*-before-*.json benchmark/diary/results/*-after-*.json
```

`route` is the free router. `groq` and `openrouter` permit rotation within that provider.
`cf`, `groq120` and `groq20` pin a single reviewed model. Pinning filters the eligible
catalog and never enables an ineligible model. Reported mismatches fail the test.
`--baseline` uses the original prompts with the current validation and routing code.
The default uses the current production prompt. Use --baseline for the historical prompt. `--compact` uses the shorter candidate with normal reasoning.
`--trial` reproduces a rejected short prompt and low Groq reasoning experiment.
Defaults are one pass and sequential execution. Use 1–20 repetitions, concurrency 1–4
and a gap of 0–300 seconds **between batches**. The scheduler orders by repetition,
case, then target. Allow for conservative token reservations even on an idle project.
`--workflow` exercises extraction and lookup logic with an in-memory library.
Only `--workflow --legacy-enrichment` asks an additional model for missing definitions.
Run the separate SQL benchmark for completion and recommendation supplementation.
The runner never submits points, stores a diary, writes learning
records, tests device delivery or sends a notification.

### Results and quality review

`benchmark/diary/cases.json` contains six invented Japanese entries in
`ja-synthetic-1`. Cases cover tense, double particles, collocations, casual speech,
unchanged prose and a long multi-clause diary. Each has tags, reference text, required
correction patterns and meaning anchors. Increment the version if data or criteria change.
Use `--cases recovery` alone to select `benchmark/diary/recovery.json` instead.
It checks two grammar errors and four meaning anchors in a long synthetic diary.
Use `--cases coverage` alone for `benchmark/diary/coverage.json`, with eight
errors across six paragraphs and six meaning anchors. Both long cases can use
the test project's read-only `diary_readings` RPC. Only `route` can perform
the optional second-model check. Pinned comparisons stay on one model.

Compare `targetHits` against `targets` to measure the expected fixes.
`explainedTargets` also requires a nonempty explanation with corresponding
before and after quotes. These are pattern and substring checks. Review
alternate correct phrasings and explanations manually. For the coverage case,
`readingsMatch` checks both annotated texts against the plain versions.
`nonReferenceChanges` flags any difference from applying just the detected
reference fixes. Inspect flagged changes for valid alternatives, omissions
and unnecessary rewrites. The fixture runner
returns reference text with empty notes, so it cannot measure a model.
The primary model stays on the result row. The attempts list includes
both models, and `audits` and `addedEdits` track optional checks separately
from retries. Timing and token totals include the extra call.
Keep the language (Korean explanations), revision, dataset hash, flags, order and
account settings fixed. Quotas, model versions, provider load and cold starts can vary.

Each run writes a new timestamped JSON with a random suffix to
`benchmark/diary/results/` or `--out <directory>`. A row includes attempted and
reported models, stage times, status, token counts, free cost, failed attempts and
quality flags. A missing provider-reported ID leaves the requested model as evidence.
Summaries show successful-run mean, P50 (median), P95 (nearest rank), min, max and
sample count. At six samples P95 is the maximum. Missing measurements are null.
Failures have a separate latency distribution. Rates use all executed cases.
`excluded` counts unexecuted jobs. Fallback counts multiple attempts within a single
task. Separate enrichment is not a retry. A usable correction can survive incomplete
enrichment. Check `enrichmentFailures` and the per-attempt statuses.
`--compare` prints summaries and second-minus-first latency for matched successful
case, iteration, target, provider and model pairs. Compare success counts before
interpreting these deltas. Do not compare fixture data with live results.

Use `--review` only for synthetic examples. Compare the private `.review.json` files
side by side with the references, preferably with model names hidden. For each case,
record pass or fail for grammar, natural phrasing and register, preserved meaning,
unnecessary rewriting, missed corrections, accurate localized explanations, readings
and recommendation relevance. Verify required JSON fields and types separately.
Regex matches, Hangul presence, unchanged notes and ruby coverage are review signals.
A fluent alternative may differ from the reference. A matching sentence can have an
incorrect reading. Reject changes that lose meaning or introduce missed corrections.
Do not promote a smaller model based on latency alone. Never commit raw review files.

### Streaming decision

Groq [structured outputs](https://console.groq.com/docs/structured-outputs) do not
support streaming. The webhook acknowledges with an empty 204 and the client consumes
a validated, atomic save. Partial JSON can be invalidated by a later provider error,
retry, or stale claim. The current path keeps the atomic contract. TTFT and time to
first streamed meaningful content are null. Device `result_ready` measures completed
feedback, not either streaming metric.

### Measurements on 2026-12-15

The historical **18.117 s** was one Cloudflare GPT-OSS 120B correction through a
test function. It did not cover submission, recommendation generation, saving,
Realtime or rendering. No instrumented physical-device baseline is available.

| Shipped change | Before | After |
| --- | ---: | ---: |
| Missing word + grammar lookup, live Edge to Supabase, mean of 12 pairs | 178.99 ms | 65.54 ms |
| Same lookup P50 | 133.94 ms | 62.13 ms |
| Same lookup P95 | 518.68 ms | 97.11 ms |
| Library read requests for that path | 3 in two stages | 1 |
| Diary reads in pending → complete widget fixture | 2 | 1 |

For the database test each pair uses the same synthetic UUID miss. The order alternates.
All 12 pairs passed. Empty results measure round trips and do not represent transferring
large dictionary records. The initial widget fixture used a pending read followed by a
terminal refetch. Reconnection checks can still cause additional reads in the app.

```sh
node benchmark/diary/run.mjs --live --targets lookup --repeat 12 --label lookup
node benchmark/diary/run.mjs --compare benchmark/diary/samples/baseline.json benchmark/diary/samples/compact.json
```

**Model selection study.** These times include local Node → temporary Edge → provider
and response parsing. Each model saw the same six cases. The baseline and compact
variants used the model's default reasoning. The trial used another shorter prompt and
low reasoning on Groq. These measurements predate the long-diary recovery changes below.

| Groq GPT-OSS | Success / executed | Mean s | P50 s | P95 s | Mean provider s | Mean input / output tokens | Exact references |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Baseline 120B | 6/8 | 6.53 | 6.20 | 10.62 | 4.98 | 608 / 2162 | 5/6 |
| Baseline 20B | 6/8 | 4.67 | 4.75 | 6.10 | 3.14 | 608 / 2469 | 5/6 |
| Compact 120B | 6/6 | 5.87 | 5.60 | 9.32 | 5.04 | 546 / 2209 | 3/6 |
| Compact 20B | 6/6 | 4.33 | 4.04 | 6.67 | 3.54 | 546 / 2935 | 4/6 |
| Low effort 120B | 3/6 | 2.89 | 2.84 | 3.84 | 2.08 | 503 / 780 | 3/3 |
| Low effort 20B | 6/6 | 2.57 | 2.29 | 4.34 | 1.14 | 490 / 674 | 5/6 |

The baseline includes two unavailable jobs per Groq model without a provider attempt,
then successful repeats after the reservation window. Low effort 120B had two HTTP 400s
and a skipped attempt. No pinned fallback occurred. Successful requests cost an estimated
$0 under the confirmed free plans. Unknown usage stays null. No paid benchmark call ran.

Baseline 120B averaged 364 ms for discovery, 106 ms reservation, 112 ms accounting,
1.24 ms parsing and 4.52 s of reported completion time. The compact prompt saved 62
input tokens on average while increasing output tokens and mean external latency on
both models. Different cold starts and batch schedules confound total latency. These
small runs are diagnostic and cannot establish an end-to-end speedup.

Manual review found both baseline models fixed the tense, repeated particle, unnatural
sweating expression and duplicated ending. Both retained the final polite form
`描いてみました` amid plain prose instead of the reference `描いてみた`. All four
20B baseline explanations missed the requested Korean. Baseline 120B had better locale
adherence but an awkward collocation explanation and a wrong reading for 汗. The compact
120B sometimes rewrote valid phrases, including changing 走った to 走って行った.
Compact 20B converted valid kana in the clean case. The low-effort 20B trial even
explained an unchanged phrase. No required correction or meaning anchor failed the
automatic checks on successful Groq responses. That did not establish equivalent
teaching quality. Keep the existing ranking and original prompt.

Cloudflare baseline had four timeouts and two skips. The low-effort experiment's
Cloudflare arm used the shorter prompt only and completed 1/6. Compact Cloudflare
completed 1/7 including a separate cooldown probe. Its successful tense case was
24.74 s, slower than the 18.117 s historical sample. Preserve failures in comparisons.
The first free workflow took 42.19 s including 26.07 s of unsuccessful enrichment.
That exploratory run lacked second-stage attempt telemetry and is excluded from
per-attempt statistics. The instrumented repeat ended after 429, timeout, 429 with
Groq quota unavailable. The old OpenRouter catalog included a model later identified
as Safety Retention eligible. Only synthetic data was tested. Current code excludes it.

A [post-deployment synthetic workflow](benchmark/diary/samples/deployed.json)
completed in **33.17 s**. OpenRouter returned 429 in 0.64 s, Workers AI timed out
after 23.38 s, Groq 120B completed correction in 4.08 s and Groq 20B generated
five usable entries in 2.28 s. Server time was 31.67 s, including 30.39 s external
latency, 0.50 s discovery, 0.43 s reservation and 0.35 s accounting. Parsing took
2.37 ms. Groq reported 3.51 s and 2.04 s of completion time and 1,169 input and
3,579 output tokens across the two calls. Failed attempts did not report tokens.
The corrected text matched the tense reference. No paid inference occurred.
This fixture deliberately exercises a library miss. Pool state changed between runs,
so neither this figure nor the earlier Cloudflare sample establishes a device speedup.

On the [same workflow after the Groq minute window reset](benchmark/diary/samples/recovery.json),
OpenRouter and Cloudflare were cooling down. The two Groq calls completed the job in
**9.38 s** including transport. Correction took 5.16 s and recommendations 2.55 s
server-side. Both final runs matched the reference and resolved all five entries.
The repeat had a Korean explanation language flag. Together the two calls to the
workflow had P50 21.27 s, P95 33.17 s, 2/2 successes and one retrying job.
Two observations in different availability states are insufficient for a production SLO.
The largest measured delay was waiting for an unsuccessful provider. The timeout study below follows up on this bottleneck.

[Archived samples](benchmark/diary/samples/) combine each variant's runs with their
timestamps, configurations and original row-to-run indices. Quality flags and transport
residuals were recomputed from the captured measurements and synthetic reviews. The
archive excludes raw content. The baseline predates stricter endpoint filtering.
Never disable today's privacy restrictions to replay historical routes.

### Groq-first comparison (2026-12-15)

The authenticated warmup now requests only the Groq catalog when eligible.
A successful cold Groq path avoids two OpenRouter GETs and one Cloudflare GET.
When Groq fails, deferred catalog requests can add latency. The three-attempt
ceiling and privacy, safety, quota and billing checks still apply.

Run `node --experimental-strip-types --test test/cloudflare_timeout.test.mjs`.
Using the same mock clock, a 600 ms OpenRouter 429, stalled Cloudflare with a
recent timeout streak, 100 ms quota check and 4 s Groq answer, the prior route
took 6.2 s with 120B alone or 7.7 s with 20B alone. Groq-first took 4.1 s
in both cases with one inference. One deterministic case per configuration.
This excludes discovery latency, enrichment, saving and client transport.

For a local input-size comparison, sum `encode(correctionSystem).length` and
`encode(singleCopyPrompt(prompt, text) ?? prompt).length` per synthetic case,
using `correctionPrompt(text, 'ko')` and the o200k_base encoder in
`gpt-tokenizer@3.4.0`. The six cases in `benchmark/diary/cases.json` totaled
1,713 tokens before and 1,383 after (19.3% less). The single 850-character
synthetic smoke case went from 887 to 826. These are tokenizer estimates for
instruction and input text only. They exclude schema, message framing, reasoning
and generated tokens. No new live latency, billing or Japanese quality claim
follows from these tests.

### Online diary failures and diagnostics (2026-12-17, v181)

The v180 incident involved a voluntary 120B handoff at 6.52 s, a 20B
HTTP 200 whose two explanations both failed the requested-language check,
and a final free endpoint returning 429. The 5 s pg_net timeout was a
separate delivery observation. The handler continued for 10.41 s.
A diary's current status can change on resubmission.

For 350–500 Unicode code points the production Groq 120B path keeps both
annotated copies, uses JSON Object Mode with low reasoning, and allows 7.5 s
before reserving a peer. Shorter entries keep the 6.5 s handoff. The system
message reinforces the requested explanation language. With only one attempt
left, a free model whose most recent status was 429 in the last hour and
whose failure streak is at least two moves behind other free candidates.
A final Cloudflare review can use verified readings to request only edits
and recommendation keys. Quota, ZDR and the three-attempt limit still apply.

The synthetic 419-character regression in `test/cloudflare_timeout.test.mjs`
completed in 11.6 s of virtual time with a stalled first attempt, two rejected
explanations and an available alternative supplying a valid response. The
482-character handoff simulation now takes 9.7 s. Neither is a measurement
of live quality or latency.

Apply `20261217040200_diary_inference_diagnostics.sql` before deploying the
function. The asynchronous webhook waits up to 120 s for the existing handler
budget, without extending any provider deadline. After a successful claim,
the worker writes one summary to the matching private submission. If the first
write loses its acknowledgement it retries once. The first recorded result
wins. Inspect `diary_timing.recorded` and `diary_diagnostics_unavailable` for
write failures. A null result can also mean an older submission, a reused
correction, no claim, or an interruption before finalization. Never count
nulls as successful inferences. The in-app device diagnostic screen covers
on-device jobs only.

For an operator with database access, this query separates HTTP failures,
local validation and accounting gaps without reading diary text.

```sql
select r.submitted_at, left(r.request_id::text,8) as request_prefix,
       r.inference_result->>'outcome' as outcome,
       r.inference_result->>'phase' as phase,
       a.provider, a.model, t.n as attempt,
       t.item->>'http' as http, t.item->>'status' as status,
       t.item->>'kind' as failure, t.item->>'localeRejected' as locale_rejected,
       t.item->>'accountingPending' as accounting_pending
from public.diary_online_feedback_requests r
left join lateral jsonb_array_elements(r.inference_result->'attempts')
  with ordinality as t(item,n) on true
left join public.ai_attempts a on a.id = (t.item->>'ticket')::uuid
where r.submitted_at > now() - interval '24 hours'
order by r.submitted_at desc, t.n limit 60;
```

### Short diary recovery (2026-12-16, historical)

In v176, a 482-character entry failed during correction after 39.80 s in
the handler. Groq 120B returned HTTP 400 (`groq_json`) after 13.00 s.
OpenRouter returned 429 after 0.57 s and Cloudflare timed out after 24 s.
The short route inserted those backups ahead of Groq 20B, exhausting the
three-attempt limit. The failure occurred before recommendation lookup or save.

Both diary lengths now try the other eligible Groq model before discovering
backups. The first short request still uses the existing ranking and strict
schema. When 120B has sent no headers after 6.5 s, the router can reserve
an idle free 20B before canceling 120B. The threshold leaves room for the
slowest successful 120B attempt observed in the preceding day (6.35 s).
If 20B is unavailable, keep the original deadline. If 120B responds during
the reservation, release the unused slot. A 20B retry after a handoff or
JSON rejection uses JSON Object Mode and low reasoning.

On 2026-12-17 (KST), v177 switched after 6.54 s but the short retry returned
no notes and no usable readings. A final 429 ended the request. Short Groq
retries now use the same bounded dictionary lookup as long recovery, even
when 20B already holds a reservation. With verified source readings, request
only feedback and recommendation keys. Apply unambiguous, disjoint changes
to the source and check the projected readings. With verified readings an
explicit empty edit list means the review found no changes. Without
verified readings the four-field response stays in effect. Local validation,
the 6,000-token ceiling and the three-attempt limit still apply.

With a synthetic 482-character entry, a 100 ms reservation per model and
a simulated 2 s 20B response, the previous router exhausted its attempts
in 37.7 s. The revised router completed in 8.7 s, or 4.4 s when 120B
rejected JSON after 2.2 s. These are virtual routing times excluding
dispatch, discovery, saving and app delivery. Run
`node --experimental-strip-types --test test/cloudflare_timeout.test.mjs test/multi_provider.test.mjs`.
Check `diary_timing.correctionMs` on failures as well as successes and
`attempts[].handoffMs` for voluntary switches.

### Cloudflare timeout and fallback benchmark

These historical comparisons use the pre-Groq-first order. When Cloudflare is reached with a free Groq peer still eligible, the handoff rules below continue to apply. Normally for diary correction the router
checks Groq 120B at **5 s** and allows the smaller 20B to take over after
**8 s** of Cloudflare waiting. Each threshold is relative to the same request
start. The router follows its current ranking and probes only consecutive
Groq candidates. A cooldown or quota denial on the first model can leave
another free model available. A failed reservation RPC keeps Cloudflare running.
Grammar and vocabulary details still check only the next Groq candidate at 3 s.
Chat and pinned comparisons keep their existing limits.

**Adaptive diary handoff.** After cooldown, if the Cloudflare model has
at least two consecutive model-level failures and the latest is a 408 within
two hours, check the next eligible Groq 120B at 1.5 s or 20B at 3 s. The
signal uses the existing health read across tasks. Task-scoped intentional
handoffs never extend this period. Model success, a different latest status
or expiry restores the normal timing. With no reserved free peer, preserve
Cloudflare's original deadline. A shorter wait can use Groq quota sooner.

In the virtual 429 scenario below, with a recent model failure streak of
eight ending in a timeout, the 120B-only Groq path went from 9.7 s to 6.2 s
and the 20B-only path from 12.7 s to 7.7 s. One deterministic simulation per
path and version. Run the same Node test file for timing and recovery checks.
No live post-change latency has been measured.

The Edge attempt log and trace include `headersMs` (send to fetch response)
and `bodyMs` (response to end of read or interruption). Both are null when
fetch never resolves successfully. These intervals are included in provider
time. They cannot distinguish remote queueing, network transit and inference.
No HTTP header values, prompts or response text are logged.

**2026-12-15 simulated correction times.** The Node virtual clock uses a stalled
Cloudflare call, 100 ms per Groq quota check and a 4 s Groq answer. Each row is
one deterministic case per version. Times exclude app transport, recommendation
enrichment and persistence. These are regression checks, not live percentiles.

| Scenario | Before | After |
| --- | ---: | ---: |
| Only 20B available | 28.1 s | 12.1 s |
| 20B ranked first with both available | 20.1 s | 12.1 s |
| 120B cooling down | 28.1 s | 12.1 s |
| 120B reservation denied | 20.2 s | 12.1 s |
| OpenRouter 429 at 600 ms, then Cloudflare stalls and only 20B available | 28.4 s | 12.7 s |

Run `node --experimental-strip-types --test test/cloudflare_timeout.test.mjs`.
The 429 test compares both behaviors by disabling early release for the old
case. The four other baselines were measured before this change. Production
latency after deployment is unmeasured.

The router checks eligibility and context, then reserves the full token budget through
the existing quota RPC. No second inference starts until the Cloudflare fetch aborts.
An intentional handoff counts as an attempt and has a fixed 15 s task-specific
cooldown. Hard timeouts still use exponential backoff. If Cloudflare wins
during reservation, return the unused Groq slot. No early switch occurs unless an eligible free model with verified ZDR
has a confirmed reservation and the attempt budget permits another call. The original hard limit (up to 24 seconds per free attempt)
still applies. This preserves the three-attempt cap, model order, schema, prompts,
reasoning effort and Gemini gates. Client cancellation cannot guarantee a provider stops
work already accepted, so Cloudflare may still count neurons for an aborted request.

Apply `20261215140000_release_unused_groq.sql` before deploying the router. The
service-only function removes only an unsent pending Groq ticket on a lost race.
Monitor the warning for a failed release. An unreleased ticket conservatively consumes
quota until its normal window expires. `ai_attempt` and benchmark attempt rows include
`hardLimitMs` and `handoffMs` (null without early cancellation). The quota check can
overlap the provider clock. Do not add them.

```sh
node --experimental-strip-types --test test/cloudflare_timeout.test.mjs
node benchmark/diary/run.mjs --live --workflow --legacy-enrichment --cases tense --legacy-timeouts --label latencyBefore
# Wait for the same providers to recover before repeating
node benchmark/diary/run.mjs --live --workflow --legacy-enrichment --cases tense --label latencyAfter
node benchmark/diary/run.mjs --compare benchmark/diary/samples/latencyBefore.json benchmark/diary/samples/latencyAfter.json
```

`--legacy-timeouts` reproduces the original OpenRouter-first order without early handoff in the synthetic benchmark. The Node
tests use virtual time, a stalled Cloudflare transport, two eligible Groq models, a
100 ms quota check and 4 s Groq response. Correction completed in 20.1 s before and
9.1 s after. Grammar and vocabulary each took 16.1 s before and 7.1 s after. A lone
Cloudflare response at 23 s still completed. These simulated durations isolate the
timer behavior. Live outcomes depend on the provider pool and the generated output.

**Live comparison on 2026-12-15.** Both runs used the synthetic tense case and an
empty library. OpenRouter was cooling down. The route was Cloudflare timeout,
Groq 120B correction, then Groq 20B enrichment. Each run used one correction
fallback, completed all four missing items and matched the Japanese reference.

| Elapsed time | [Original](benchmark/diary/samples/latencyBefore.json) | [Early handoff](benchmark/diary/samples/latencyAfter.json) |
| --- | ---: | ---: |
| Cloudflare wait | 15.85 s | 5.12 s |
| Groq correction API | 4.25 s | 3.64 s |
| Correction stage with routing | 20.83 s | 9.82 s |
| Recommendations including enrichment | 2.94 s | 3.03 s |
| Edge handler | 23.78 s | 12.86 s |
| Node through Edge and back | 25.49 s | 14.60 s |

The observed workflow time fell by **10.88 seconds (42.7%)** using unrounded data.
This is one matched pair, insufficient for representative P50/P95 or a device-level
claim. Both corrected 行きます to 行きました and kept the rest of the diary intact.
The first explanation was Japanese despite the Korean request. The second was
Korean. No prompt, reasoning, output limits or validation changes were made.
Groq reported 1,145 input tokens in each run, with 3,983 and 3,765 output tokens
respectively. Cloudflare timeout usage is unknown. Both used only free routes.

### Long diary save timeout and cost check (2026-12-16)

One failed production request took 41.87 s in the handler. Correction took
17.39 s. The first Groq completion hit 6,000 tokens, followed by a validated
second answer. Optional definition generation took 6.65 s across two more free
attempts, a 429 and a timeout. PostgreSQL then canceled the recommendation
query twice during the atomic save. No exact save duration was logged.

The former trigger used the regex's C collation for the dictionary join.
The production plan scanned the dictionary for each compound. The new query
uses the primary key's default collation, looks up at most 40 whole compounds
and examines up to two variants per word before checking grades and glosses.
The read-only production plan with the synthetic fixture used 40 index probes
and took 217.65 ms once. This covers the candidate query alone.

Run `bash scripts/test_diary_recommendations.sh --compare` for an isolated
PostgreSQL comparison with the same full catalog, corrected fixture and zero
preselected IDs. Each run required five saved suggestions. The clock covers
`complete_diary_analysis` within a rolled-back transaction, excluding network,
AI, transaction commit and the app. SQL P95 uses continuous interpolation.

| Local save | Runs | Mean ms | P50 ms | P95 ms | Maximum ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Previous trigger | 12 | 2736.29 | 2704.97 | 3130.73 | 3307.58 |
| Indexed trigger | 12 | 2.70 | 1.86 | 6.08 | 10.47 |

A separately authorized one-shot test used the 882-character synthetic
fixture and the new long prompt on free Groq GPT-OSS 120B. A temporary
function restricted to this case and model returned in 7.98 s including
transport. The handler took 6.22 s, provider round trip 4.15 s, provider-reported
completion 3.80 s, and parsing 8.8 ms. One attempt used 1,232 input and 1,816
output tokens at $0. There was no recommendation generation, diary write or push.
Both target errors were fixed, both Korean explanations matched quoted spans,
five keys were returned and the readings round-tripped (82 original, 99 corrected).
The 869-character result differed from the 882-character reference. Only
metrics were kept. The subsequent omission guard was tested offline with
a deliberate 13-character omission and an explained deletion. It has not
been verified against that live output. This sample cannot establish quality
parity, a production latency percentile or a client-perceived speedup.

## AI provider architecture

**Free First → Paid Gemini Fallback → Free Recovery** applies to online correction,
grammar, enrichment and chat. GroqCloud is first. Its catalog is checked without
waiting on other providers. If reservation is denied or a model is cooling down,
try the next eligible Groq candidate. For long diaries, try the other eligible Groq model after the first inference fails. Then use OpenRouter or Cloudflare within the three-attempt budget. Other tasks rotate through OpenRouter and Cloudflare after a failed Groq inference.
Only fetch backup catalogs when needed. If Groq is disabled, start with the
remaining providers. A warm worker caches public
catalogs for two minutes. Health, busy status, task, size, recent success, latency and
usage rank models within providers. Diary and grammar favor stronger models. Only
accounts with confirmed zero-cost entitlements qualify for direct free adapters.

| Provider | Eligible models and accounting |
| --- | --- |
| OpenRouter | Dynamically intersect concrete `:free` text models and reviewed endpoint metadata. Require explicit zero costs, a usable endpoint tag, `safety_retention: false`, no data collection, ZDR, zero price caps and disabled internal fallback. 20 requests per minute and 50 per day unless a larger allowance is verified. |
| Workers AI | Direct stateless `@cf/openai/gpt-oss-120b` on Workers Free with the live model catalog check. 300 requests per minute. Cloudflare enforces 10,000 neurons per UTC day. No inferred remaining balance. |
| GroqCloud | Active catalog listings of `openai/gpt-oss-120b` and `openai/gpt-oss-20b` on Free. Per-model caps of 10 requests/minute, 100 requests/rolling day, 8,000 tokens/minute and 200,000 tokens/rolling day. Reservations allow for output and concurrent work. |
| Google Gemini | Only paid `gemini-3.1-flash-lite` through the direct Developer API. Disabled pending verification. No free Google service. Metered token estimates are separate from invoice reconciliation. |

The router reserves capacity before inference. A 429 can cool down a model or account.
Server errors, timeouts and schema failures advance to another eligible candidate.
Format cooldowns are task-specific. Honor retry and reset headers. Never retry the same
model within a task. A safety refusal or unexpected charge stops routing. The three-call
ceiling includes any paid attempt. If that budget is spent, fail safely. A budget limit
does not authorize jumping past eligible free models. Gemini requires both paid and ZDR
approval, exhaustion of all eligible free routes and an available attempt. Recheck free
availability on the next request. See [quota sources and monitoring](supabase/learning/README.md#eligibility-and-privacy).

The authenticated webhook overlaps public catalog discovery with the ownership and
status claim. Only the winner submits content. Correction includes recommendation keys
and furigana. A single read-only RPC obtains words, grammar and matching dictionary
data for missing words. Use unambiguous curated entries and existing localized
definitions. The completion trigger fills gaps without another model request.
Atomic completion checks ownership, content and processing state.
An owner-filtered complete Realtime update can supply the diary directly. Reconnects,
mismatched or incomplete rows still use the authoritative read. Keep the initial read
to handle completions before subscription. The offline dictionary and the separate
paid embedding route do not participate in this router.

### Canonical correction format

All correction routes project the five fields defined in `correctionSchema`.
Full-width ruby delimiters, common HTML ruby and Japanese book-style readings
are normalized to `[漢字](かんじ)`. Readings use hiragana. Exact matching kana
affixes move outside the brackets, for example `[食べた](タベタ)` becomes
`[食](た)べた`. Ambiguous bare parentheses require a matching plain reference.
Detected malformed ruby fails validation within the same attempt budget.
Bare Japanese markers added by the model, including `[する]`, `[駅]` and
`［学校］`, are removed before deriving the plain correction. The server first
checks incomplete kanji spans for dictionary readings, even in partially
annotated responses. Common inflections such as `[読]みました` can be restored
as `[読](よ)みました` when the dictionary candidates agree on the stem.
Ambiguous or unavailable readings leave plain Japanese. The server preserves
complete annotations, numeric labels and matching literal source brackets.
The Flutter result builder also cleans older stored markers before comparing
or highlighting texts, with no database writes. Run
`flutter test --no-pub test/diary_feedback_test.dart` for that path.
An edit that changes only markup is discarded. Feedback quotes are plain text.
Duplicate edit pairs and duplicate recommendation
keys are removed. The model supplies up to five candidates. The database
supplements the saved list on completion. Format checks cannot
certify pronunciation, naturalness or complete coverage of every kanji.
Run `node --experimental-strip-types --test test/multi_provider.test.mjs`.

### Feedback quality and recommendation language

For online diary corrections, a Japanese result containing kanji needs at least
one inline reading. A changed passage needs a nonempty explanation of an edit.
Failures use the existing attempt budget and task cooldown. If all routes fail,
the normal failure and refund path applies. Check every sentence and explain
only actual changes. Include grammatically valid but awkward Japanese in
`spelling_feedback` when a native diary writer would use a different collocation
or less literal phrasing. Explain why the expression fits this context and
preserve the writer’s meaning, register and natural colloquial wording.
An equally idiomatic alternative does not warrant an edit. The same rule
applies to short, long, fallback and edit-only requests within the existing
model call budget. An unchanged entry uses `spelling_feedback: []`. A missing
or malformed list still fails validation. When the model echoes the exact
unchanged source without readings, one bounded dictionary lookup can restore
them before validation. A changed diary still requires an explained edit.

The long 120B prompt asks for a sentence-by-sentence check of particles, tense,
conjugation, vocabulary and phrasing through the final line. Keep facts, register
and natural colloquial expressions intact. Long prompts request one explanation
per independent issue before generating the annotated copy. There is no
minimum or maximum number of corrections.
Unchanged usage examples are excluded from saved corrections.
The five suggested expressions have a separate count. If an unexplained rewrite is followed
by an independent unchanged review with fewer than two distinct notes,
`validation.thinReview` marks the second answer. The router holds it in memory
and can use the remaining attempt on another eligible free model under the
same eight-second cutoff as the coverage check. It never waits for cooldown
or pays Gemini. If it fails or finds no usable edits the prior
validated answer survives. An unchanged entry over 500 characters with fewer
than two notes is ineligible for reuse on explicit resubmission. Normal point
rules apply to a new correction.

**Optional coverage check for long entries.** When the first successful
attempt is Groq 20B on a production prompt over 500 characters, the router
can request one independent 120B review. Zero through five retained edits
qualify, as does a larger correction when validation discarded a proposed
edit. Usage examples do not count. Long correction quotes must occur in
the original and the corresponding result. The source readings must
reproduce the original exactly. A ready, idle 120B must already be in
the free pool and pass its own quota reservation. A cooldown that elapsed
during 20B is acceptable. Never retry a denied reservation for review. The extra pass uses
low reasoning and counts toward the three-attempt limit. It never waits
for a quota reset, discovers another provider or calls Gemini for this purpose.

Both optional reviews stop **eight seconds from the start of the Edge
handler** or at an earlier caller deadline. This includes the webhook
claim, discovery, the first correction and quota checks. Skip the review
when less than a second remains. If the deadline expires while a review,
reservation or accounting request is pending, return the first validated
answer and let quota cleanup finish. Saving the result and delivering it
can take additional time. Without any valid answer the usual recovery
budget still applies.

The reviewer sees only the original with the requested explanation language.
It supplies edits without regenerating readings or recommendations. Existing
corrections take precedence. Additional quotes must be unique and disjoint,
and replaying all edits on the source must reproduce the merged text exactly.
Discard replacements that change paragraph boundaries, sentence-ending
punctuation or literal square brackets. Reject a switch from a polite ending
to plain past at the end of a sentence. Leave embedded clauses eligible.
A timeout, rejected response or conflicting change leaves the first answer
available. Check `validation.usageNotes`, `validation.audit` and
`validation.addedEdits` for counts and flags. No quotes or explanations
are logged. Existing stored corrections and reuse rules remain unchanged.

**2026-12-16 live baseline.** One authorized synthetic run pinned to free
Groq 20B used the earlier prompt. The 785-character case produced five
retained Korean explanations, corrected and explained four of eight target
errors and kept all six meaning anchors. Provider time was 1.70 s, handler
time 2.97 s and caller time 5.01 s. It used 1,213 input and 1,131 output
tokens at $0. A separate mocked regression merged three verified corrections
with five independent additions and matched the reference. The optional
second pass has only been tested with mocks.

**Matched Groq comparison, 2026-12-16.** Each free model saw the same
785-character synthetic diary and the same detailed prompt once. Each
request used Korean explanations, low reasoning, a 6,000-token output limit,
normal quota reservations and ZDR checks. Both returned valid JSON and
passed the furigana round-trip checks after dictionary lookup. Both kept
all six meaning anchors and cost $0.

| Model | Target fixes | Explained fixes | Provider | Handler | Caller | Input / output tokens |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 20B | 2/8 | 2/8 | 1.26 s | 2.57 s | 4.45 s | 1,311 / 999 |
| 120B | 7/8 | 6/8 | 5.18 s | 6.04 s | 6.45 s | 1,311 / 2,181 |

20B fixed the repeated ending and the extra を after the counter. 120B
also fixed the meeting particle, both adjective endings, the verb for the
cat's presence and the negative with しか. Manual review found no note for
the しか correction, a misleading explanation for 静かでした, eight unrequested
spelling or wording changes such as かばん → 鞄, and a switch from polite
送るました to plain 送った where the reference uses 送りました.

**Offline replay of those responses.** Rebuilding the 120B copy from
verified edits kept **6/8 explained fixes, 6/6 anchors and zero changes
outside the reference fixes**. It left the しか and 送るました errors in place.
The server corrected the conflicting explanation for the でした ending.
Both replays passed JSON and furigana checks. The 20B score stayed at 2/8.
The times above cover the live requests before this validation change.
One sample per model cannot estimate production averages or P95.

The two calls used 5,802 tokens in total. They started 66 seconds apart.
No concurrent attempts, 429s or active cooldowns appeared during the check.
Both rolling minute counters returned to zero. The temporary verifier was
removed immediately after the pair. The benchmark runner continues to
reject the app project for live runs.

**785-character regression against deployed v175, 2026-12-16.** The
following comparison ran both routers locally on the same synthetic diary.
The mocked first model supplied the first four, five or six reference edits.
The mock reviewer supplied all eight when called. Both routers preserved
all six meaning anchors, passed JSON and reading checks, and made no edits
outside the reference set.

| First answer | v175 fixes explained | Revised fixes explained | Revised calls |
| --- | ---: | ---: | ---: |
| Four edits | 4/8 | 8/8 | 2 |
| Five edits | 5/8 | 8/8 | 2 |
| Six edits with no rejections | 6/8 | 6/8 | 1 |

In a virtual timing test, two seconds before routing, three seconds for
the first inference and two 250 ms reservations left 2.5 seconds for review.
A stalled reviewer was canceled at eight seconds and the first five edits
survived. A separate first failure at 9.5 seconds still allowed recovery.
Run `node --experimental-strip-types --test test/multi_provider.test.mjs`
to exercise these cases. These scripted results measure routing behavior.

**Model selection and rollout.** Edge Function `gemini-agent` v176 went
live on 2026-12-16 at 08:18 UTC. For entries over 500 Unicode code points,
prefer a healthy Groq 120B with the detailed prompt. It explained six fixes
within ten seconds on the matched case. Recent usage and latency alone
cannot displace it. Failure history, in-flight work, cooldowns, eligibility
and quota still apply. Keep the earlier full-copy prompt for 20B and other
fallbacks because 20B went from four explained fixes to two with the detailed
prompt. Entries of up to 500 code points retain their prompt and ranking.

For insertion or deletion feedback with one blank quote, the server can add
surrounding context when removing a unique span exactly reproduces the shorter
text. It keeps the provider's reason. Malformed items are isolated when another
valid note exists. Edits without usable explanations still fail validation.

After rollout, compare `serverMs`, `correctionMs`, final `edits` and the
failed share of claimed diaries by deployment version. Exclude unclaimed
webhooks. Sum `input` and `output` across attempts per request, keeping
unknown usage separate. Check late completions against `ai_attempt` and
the quota ledger. Correlate Edge logs using `requestId`. The `diary_timing` event includes the
last phase, skipped routes, per-attempt model, failure kind and validation
counts. In `ai_attempt`, compare provider `httpStatus` and local `status`.
A 200 followed by 422 means local validation failed. For `diary_notes`,
`validation.noteFailure` distinguishes missing or malformed lists, empty lists,
blank fields and notes with no real edit. In an edit-only review,
`validation.reviewRejected` counts source mismatches, missing or ambiguous
quotes, blank fields, unsafe markup, changed boundaries, sentence-final
register changes, duplicate pairs and overlapping edits.
Compare these counts with `validation.localeRejected` and
`validation.retained`. A dropped duplicate does not imply the whole request
failed. `ai_cooldown` reports scope and
expiry. `ai_quota_denied`, `ai_reservation_error` and `ai_health_unavailable`
distinguish quota denials from database failures. Never add provider bodies
or note text to these events.

Apply `20261215183500_reset_ai_task_streak.sql` after the routing migration.
A model success resets the expired failure streak for that task only. Active
cooldowns and historical counts remain intact. The transaction in
`supabase/tests/diary_task_streak.sql` tests this with synthetic IDs and rolls back.

### Recovery for incomplete diary responses

A long response with valid readings but an unexplained edit can contribute
only the readings that project back onto the exact input. These stay in the
current request's memory. The next eligible Groq model independently reviews
the original for edits, reasons and lookup keys. It never receives the rejected
rewrite. The server matches every quote against the unmodified original.
It keeps one copy of each identical edit, discards every member of a
conflicting group and applies the remaining unique edits in source order.
Missing or ambiguous quotes, invalid markup and explanations in an unexpected
script are excluded together with their edits. Script checks cannot establish
fluency. The server checks reconstructed text and readings again. A review
that proposes edits but has no usable change cannot pass as an unchanged
diary. An unchanged review can explicitly return an empty list.

After a failed long correction, the next Groq attempt can also use this
edit-only review if the server can independently annotate the source from
the dictionary. A rejected model generation never supplies the source text.
If the reviewer echoes the original but proposes edits, the server applies
the exact quoted changes. Any separate plain correction must match the
reconstruction. Without trustworthy source readings the next Groq request
keeps the full annotated response format.

Incomplete bracket repair, review preparation and recovery of missing
readings share one read-only `diary_readings` POST per request with up to
40 distinct dictionary keys and a 1.2 s timeout. Plain text lookup uses
whole multi-kanji compounds. `validation.bareKanji` and
`validation.filledKanji` count incomplete and recovered spans across both
annotated fields. Only matching curated
rows with one unambiguous kana reading qualify. The RPC includes dictionary
entries already in the recommendation library and returns only words and
readings. Unknown or ambiguous compounds can still lack readings. It does
not call embeddings.
The benchmark stub does not access the production library. The
`validation.review`, `reusedReadings`, `localeRejected`, `dictionaryRuby`
and `dictionaryMs` diagnostics contain only booleans or numbers.

When routes run out with unused slots, the diary router may wait once for
an untried free model to exit cooldown or for a denied Groq reservation
to clear the rolling minute. `diary_groq_window` uses the reservation ledger,
excludes exhausted daily budgets and cannot guarantee upstream capacity.
The normal routing budget is 48 seconds. Only an otherwise unsuccessful
diary without an explicit deadline can extend this budget to at most 90
seconds with one wait of at most 61 seconds. The router leaves at least
8 seconds at the scheduled wake-up, reloads shared health and reserves
quota normally. An explicit budget still limits the wait to at most 20
seconds within that budget. Look for
`diary_cooldown_wait`. A refusal, pricing violation, paid attempt or exhausted
three-model budget ends routing. If recovery fails, preserve the original
entry and follow the existing failure and refund path. No unverified provider
or synthetic success substitutes for a validated correction.

The atomic completion RPC can retry once on a transport or transient database
error, including a canceled statement (SQLSTATE 57014). A foreign key conflict on a request with recommendations permits a
second save without optional recommendation IDs. Both writes require the
matching user, source and processing status. Neither invokes a model.
`saveAttempts`, `saveStatus` (last HTTP status), `saveMs`, and, when applicable,
`saveCanceled` and `saveTransportErrors` also cover unsuccessful saves. A client
abort can mask a database cancellation. Check PostgreSQL error codes separately.

### Repeated submissions and connection loss

For an existing diary, the database can reuse the current completed online
result if the owner, diary, content and language match. The trigger checks
that annotations round-trip to the stored texts and that quoted feedback
and the expected explanation script are present. These checks cover structure
only. A hit preserves the result and sharing changes,
without a new point reservation, inference, push or separate content cache.
Failed, offline, changed or incomplete entries follow normal submission.
This cannot recover feedback already cleared by an older submission.

Flutter listens for completion and checks the saved row after 8 seconds of
silence, then every 20 seconds after four successful pending reads. Read
errors back off for 2, 4, 8 and 16 seconds. Five consecutive errors show a
network retry that watches the same diary without submitting it again.
A confirmed failure remains visible. Closing the screen cancels polling.

Reproduce the offline tests with
`node --experimental-strip-types --test test/multi_provider.test.mjs`.
The 882-character synthetic fixture in `benchmark/diary/recovery.json`
covers a rejected rewrite, an unannotated second answer and a third 429.
The test now finishes on the second answer. Separate cases cover two actual
edits, ungrounded changes, ambiguous readings and concurrent cooldowns.
The 2026-12-16 regression also simulates a Groq JSON rejection, an unchanged
plain copy with one edit, and a pending OpenRouter 429. The old router failed
the fixture. The updated router completes on the second mocked model.
In a separate local replay with the production dictionary and two scripted
edits, the 882-character result matched the reference. The source had 31
reading annotations and the correction had 30. Both tests use mocked models
and cannot establish live reliability or model quality.
Run `node --experimental-strip-types --test test/diary_completion.test.mjs`
for save retries and `flutter test --no-pub test/diary_processing_page_test.dart`
for missed events, interrupted connections and account switches.

On 2026-12-15 one isolated synthetic run simulated the rejected first reply
and called free Groq GPT-OSS 20B once for review. Provider time was 1,548 ms
with 1,147 input and 1,190 completion tokens. The two target errors (tense
and repeated particle) were fixed and the checked reading survived. The output
differed from the reference and at least one of four reasons lacked Hangul.
This prompted the script filter and more specific review instructions. Those
follow-up changes were tested offline only. One sample cannot establish
latency percentiles, complete Japanese quality or production success rates.

Before attaching recommendations to a new diary, the server checks the resolved
vocabulary and grammar IDs in parallel against the submission language. This
includes existing rows and dictionary imports.
Rows without a localized meaning or with example translations that would fall
back to another language are omitted. Japanese source sentences stay Japanese.
An unavailable lookup can reduce the initial list. The counts
`recommendationKeys`, `resolvedSuggestions` and `localizedSuggestions` are
recorded before database supplementation. These fields contain no text.

### Minimum of five recommended expressions

Apply `20261216141000_diary_recommendations.sql`,
`20261216150000_bound_diary_suggestions.sql` and
`20261217030000_rank_diary_suggestions.sql` in order for new online and device
corrections. On the transition from processing to completed, PostgreSQL
counts distinct words and grammar with translations in the submission
language, then fills any shortfall in the same transaction. It first matches
grammar and words from the correction, including unambiguous whole compounds
from the graded dictionary. When there are too few matches, it uses general
diary-writing patterns with translated examples. The selection is stable for
each diary. No extra model, embedding or network call is used to fill gaps.
The migration seeds seven multilingual patterns when missing and preserves
existing definitions. Keep at least five eligible distinct patterns per
language in the library. At rollout all three languages had 16 each.

Prioritize relevant vocabulary and grammar by **N2 → N3 → N1 → N4 → N5**.
Display and rank a word by its **first stored grade**. For example,
`[N5, N2]` remains N5, behind an N4 pattern. A leading ETC remains
ungraded. Online results place ungraded entries last and offline feedback
omits them. The completion trigger ranks matched terms first, then applies
the same grade order to fill gaps.
Flutter reads both vocabulary and grammar in a single embedded query, down
from three HTTP requests for mixed results. Shared feedback uses the same
priority in its RPC. Ties preserve the incoming order in the app.
Bookmark checks use one filtered join per item type, in parallel, across
the current user's diaries.

Apply `20261217040000_primary_diary_grade.sql` after the earlier ranking
migration. The same function handles offline resolution, online supplementation
and shared feedback. `20261217040100_diary_item_integrity.sql` requires exactly
one matching catalog reference and prevents duplicate items in a diary on
PostgreSQL 15+. Detached bookmarks remain independent. Neither migration
rewrites existing recommendations. If existing associations are invalid
or duplicated, the integrity migration fails without deleting any data.

Supplementation applies only to new completions. Opening an existing diary, changing
sharing or saving without feedback does not populate recommendations. A later
locale change or a network outage can affect displayed translations.
Use `bash scripts/test_diary_recommendations.sh` with Node and local PostgreSQL 17
tools on PATH. It starts an isolated temporary cluster and runs 42 synthetic
completions with both the small fixture and the full dictionary. The test
covers zero through six preselected entries, three languages, both feedback
sources, duplicates, ambiguous readings and retry behavior. Use
`node --experimental-strip-types --test test/*.test.mjs` for the mocked
provider tests, including disagreement and rate-limit recovery.

When reopening a personal diary, Flutter selects only the current locale's
meaning, prioritizes a Japanese example with a matching translation, and
hides missing translations even when expanding other examples. The Japanese
source remains visible. Identical before/after pairs are hidden from feedback.
This does not regenerate past feedback. Shared diaries still receive a single
preselected meaning from the shared-feedback RPC.
Run `flutter test --no-pub test/diary_recommendation_language_test.dart`
to check Korean, English and Japanese selection.

### Long diary recovery

Groq correction uses the advertised context size separately from the free 8,000
tokens/minute reservation ceiling. The existing 6,000 completion token cap includes
reasoning. Reserving up to a full minute prevents parallel requests consuming the
same allowance. Actual usage comes from provider reports. Groq can still reject a
request or enforce its rate limit.

For production entries up to 500 Unicode code points, the provider returns the
annotated original, annotated correction (empty if unchanged), feedback and
recommendations. The server normalizes ruby and derives `corrected_text` from
the annotated correction or the original for unchanged entries. An empty
correction with contradictory edit notes or a substituted original is rejected.
Separate original readings preserve words removed during editing. Historical
benchmark prompt variants retain their previous schemas.

Run `node --experimental-strip-types --test test/multi_provider.test.mjs`.
All six synthetic references round-tripped through the mocked short response
on 2026-12-15. The removed field alone totaled 337 estimated output tokens
(31, 26, 64, 35, 29, 152 in fixture order). To reproduce, sum
`encode('"corrected_text":' + JSON.stringify(reference) + ',').length`
over `benchmark/diary/cases.json` with the o200k_base encoder above.
This isolates the redundant JSON fragment. Live token counts, end-to-end
latency and model quality require separate provider runs.

For production prompts over 500 Unicode code points, providers return one complete
annotated correction plus `spelling_feedback` and `recommendations`. The server
derives plain Japanese and transfers readings to unchanged original kanji groups
only when two characters of context on each side match and the reading is
unambiguous. Some original words can therefore appear without readings. A
correction below 70% of the non-whitespace input length is rejected as potentially
truncated. This heuristic cannot detect every omission. The server validates and
projects the same five fields before post-processing on every route, including
`corrected_text`, `content_furigana` and `corrected_content_furigana`. The app
reads the saved result. It never parses raw provider JSON.

Groq corrections up to 500 Unicode code points start with a strict JSON schema
except for the production 120B path from 350 through 500 described above.
Long production prompts use [JSON Object Mode](https://console.groq.com/docs/structured-outputs)
from the first Groq attempt to avoid repeated constrained decoding failures.
The system prompt includes the schema for the annotated correction, feedback
and recommendations. Edit-only reviews omit the full copy. Both paths validate
the result locally and project the same five application fields. The historical
`jsonModeFallback` log flag indicates JSON Object Mode even on the first attempt.
Numeric kanji bases such as `[12月](じゅうにがつ)`, padded brackets and HTML
ruby with rb/rp tags are normalized. Missing readings produce `diary_missing_ruby`
and invalid markup produces `diary_ruby`. Neither diagnosis records the text.

In the offline 882-character regression in `test/multi_provider.test.mjs`, a
mocked JSON rejection followed by recoverable numeric and HTML readings takes
two attempts. With invalid readings and a third provider returning 429, the
router still fails safely at three attempts. The original incident did not
record the rejected markup. These fixtures cannot establish live success rates.

The 882-character mixed review simulation covers a Groq 400 followed by five
notes with two exact edits, one missing quote, one ambiguous quote and a
duplicate. Before item-level validation the router reached a third 429 and
failed. With the fix it returns the expected Japanese correction and both
explanations on attempt two. Provider responses are synthetic. The production
incident did not record the individual rejection reasons.

Groq uses low reasoning on every long full-copy request to leave room for
the annotated answer. Initial short requests and edit-only recovery after a
failed answer retain default reasoning. The optional coverage check and
short 20B retries in JSON Object Mode use low reasoning.
No active cooldown is bypassed.
For long annotated copies, replay unique, non-overlapping edits in source
order and verify their replacements occur in order in the returned copy.
Keep the original text between edits, project matching readings onto the
result and recheck the plain text. If repeated quotes alone prevent a
unique replay, keep the previous full-copy validation. `validation.rebuiltCopy`
records a rebuild and `validation.restoredChars` counts only a net increase
in length.
Run `node --experimental-strip-types --test test/multi_provider.test.mjs`
for the sole-model and cross-worker recovery cases. Reasoning shares the 6,000-token limit with visible JSON.
Length stops still fail with `output_limit` and a task-specific cooldown.

The resolver isolates recommendation lookup and registration errors. A vocabulary
or grammar insert error preserves existing matches and results from the other
insert. Production skips the optional enrichment request and leaves
`enrichmentMs` at zero. Unknown keys may be replaced by localized learning
patterns. Diary completion still uses the atomic save.

**Recovery simulation (2026-12-15).** Reproduce with
`node --experimental-strip-types --test test/cloudflare_timeout.test.mjs`.
With a mocked Groq 120B JSON rejection after 12.7 s, OpenRouter 429 and a stalled
Cloudflare request, v162 failed in 37.4 s. The new route completed on the
second Groq model in 16.9 s with a mocked 4 s answer and 100 ms reservation.
An optional 12 s response now times out at 6.5 s in the isolated test. These
single virtual runs measure routing only. Live post-deployment latency and
Japanese quality for freshly generated outputs have yet to be measured.

**Mixed-script furigana regression (2026-12-15).** A single authorized,
isolated 850-character synthetic Groq GPT-OSS 120B check returned 1,137 input
and 2,038 completion tokens in 4,885 ms (attempt time, free quota). The same
response failed v157 validation because two occurrences of `[シャボン玉](しゃぼんだま)`
and one of `[パン屋](ぱんや)` contained kana in the base. The corrected validator
keeps mixed Japanese bases intact, validates kana readings and returns all five
fields. Ignoring whitespace, only the two intended tense and particle errors
changed. This check did not exercise persistence or the app. One sample gives
no reliable latency distribution. Reproduce the reduced regression offline
with `node --experimental-strip-types --test test/multi_provider.test.mjs`.
Use `diary_json`, `diary_text`, `diary_notes`, `diary_schema`, `diary_ruby`,
`diary_short` and `diary_language` to diagnose validation failures without
capturing diary contents.

Offline size check (2026-12-15) used 48 repetitions of the 19-character
synthetic sentence in `test/multi_provider.test.mjs`, annotating 今日, 部屋,
日本語, 小説 and 読 and changing the first 読みました to 読んだ. With empty
feedback and recommendation arrays, compact UTF-8 JSON measured 5,927 bytes
versus 14,555 for the expanded object. This measures serialization only.
The single live check above does not establish a speedup or general quality parity.

After a non-policy Groq HTTP 400 on a correction, the next eligible distinct Groq
model uses [JSON object mode](https://console.groq.com/docs/structured-outputs)
with the schema embedded in the instructions. The server validates required fields,
types, enumerations and Japanese text before saving. Never use rejected generations
as corrections. Safety refusals remain terminal. No extra attempt or paid route is
introduced. The failure categories `groq_json`, `groq_context`, `groq_request` and
`groq_400` are fixed labels. Raw messages and partial generations may contain diary
text and must stay out of logs. Use the offline tests in `test/multi_provider.test.mjs`
to reproduce the failure sequence without touching live health or quotas.

## ZDR and data privacy

ZDR covers provider handling of submitted inputs and outputs. It does not describe every
system that receives data. Apply the same rules to diary text, extracted keys and chat.

| Provider | Evidence and limitations reviewed on 2026-12-15 |
| --- | --- |
| OpenRouter | Eligible only with [ZDR](https://openrouter.ai/docs/guides/features/zdr), data collection denied and [provider restriction](https://openrouter.ai/docs/guides/routing/provider-selection). The public ZDR catalog can include Safety Retention endpoints. Exclude positive and unknown flags and restrict the backend. Verify account privacy settings including ZDR only, no prompt sharing or logging and no conflicting BYOK declaration. Dashboard state is not independently attested here. Flagged illegal content may be retained for review. |
| Cloudflare | Permitted for direct standard inference only. Owner confirmed Workers Free and no content logging. The [Workers AI policy](https://developers.cloudflare.com/workers-ai/platform/data-usage/) covers stateless requests, with no routine content retention or training. Operational metadata, legal, safety and security exceptions remain. No AI Gateway logging or response cache, KV, R2, Durable Objects, files, vector store or batch processing is invoked. |
| Groq | Permitted on the operator-confirmed Free organization. Supplied settings showed Global ZDR enabled and overriding API settings. [Data Controls](https://console.groq.com/docs/your-data) opt out of content retention for abuse monitoring and reliability. Usage metadata remains. No storage-dependent APIs. Inference headers alone cannot verify the organization setting. |
| Gemini | Blocked. [Paid API ZDR](https://ai.google.dev/gemini-api/docs/zdr) and [abuse monitoring](https://ai.google.dev/gemini-api/docs/usage-policies) require confirmation of an approved exception covering logs and review, disabled sharing and a verified paid project. Billing alone is insufficient. |

The app stores user-facing diaries, corrections, recommendations and drafts intentionally.
The webhook queue carries identifiers and status. Sensitive claim and completion data
travel in RPC bodies. The webhook sends an empty completion acknowledgement. The router
coalesces identical in-flight calls per user and discards each promise on settlement.
It has no persistent result cache. Supabase monitoring records operational metadata in
`ai_attempts`, `free_ai_health`, `ai_recent_health` and `ai_daily_usage`. FCM receives
notification metadata including a diary ID. Sentry and hosting infrastructure may
receive operational diagnostics. Their external configuration, historical logs, backups,
regional storage and any exceptional human access require separate review. These checks
do not certify end-to-end zero retention.

## Environment variables and configuration

| Location | Names and requirements |
| --- | --- |
| Flutter flavor settings | `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `FLAVOR` as in development setup above. Optional compile flag `DIARY_TIMING=true`. Never put service or provider credentials in Flutter. |
| Supabase Edge Function Secrets | Runtime `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_ANON_KEY` and configured `DIARY_WEBHOOK_SECRET`. Optional delivery uses `FIREBASE_PROJECT_ID`, `FIREBASE_CLIENT_EMAIL`, `FIREBASE_PRIVATE_KEY`. |
| Supabase Vault | `kakikaki_diary_webhook_url` points to the deployed function. `kakikaki_diary_webhook_secret` matches the server webhook secret. |
| OpenRouter secrets | `OPENROUTER_API_KEY`. Set `OPENROUTER_VERIFIED_RPD=1000` only with documented eligibility. |
| Workers AI secrets | `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_FREE_ZDR_VERIFIED=true` only after verification. |
| Groq secrets | `GROQ_API_KEY`, `GROQ_FREE_ZDR_VERIFIED=true` only after verification. |
| Gemini secrets | `GEMINI_API_KEY`. Leave `GEMINI_PAID_VERIFIED` and `GEMINI_ZDR_VERIFIED` unset or false pending approval. |
| Local benchmark shell | `BENCH_PROJECT_REF` only for live runs. Use the CLI session. No provider keys or user tokens are required locally. |

Apply `20261215130000_diary_timing.sql` and `20261215131000_diary_library_lookup.sql`
after the existing claim and ID-only webhook migrations, before deploying the updated
function. Apply `20261216133000_diary_recovery.sql` and
`20261216133100_reuse_identical_diary.sql` before deploying the recovery
code. The first exposes two service-only RPCs. The second runs after
`protect_diary_feedback` and before `reserve_or_release_diary_points` in
PostgreSQL's alphabetical trigger order. Run `supabase/tests/diary_recovery.sql`
and `supabase/tests/diary_reuse.sql` in an isolated migrated database.
Both roll back their fixtures. Rebuild Flutter for status-only retries.

## Security and operational guidelines

- Never log prompts, generated text, message bodies, filenames containing user data,
  raw provider errors, credentials, headers or personal identifiers. Use random request
  IDs, status categories, model names, counts and durations. Restrict access to telemetry.
- Test outages, exhausted quotas, malformed output, duplicate requests, disabled
  attestations, paid fallback and free recovery with mocked providers. Keep live
  benchmarks free-only. Review shared usage after load tests.
- Before adding a provider, check official plan, overage, terms, training, human review,
  abuse logs, retention, stateful features, regions and data controls for the actual
  organization. Disable its eligibility before any plan, key or policy change.
- Implement discovery and transport in `providers.ts`, require explicit eligibility,
  validate structured replies, handle reservation/reset semantics and add routing,
  privacy and failure tests. Extend SQL constraints and monitoring before activation.
  Keep the client unable to select providers or send credentials.
