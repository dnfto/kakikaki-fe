# カキカキ (kakikaki)
**카키카키**는 Flutter와 Supabase를 기반으로 한 일본어 학습 지원 애플리케이션입니다. 
---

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

의존성 설치, iOS Pod 설치, 코드 생성을 한 번에 수행합니다.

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
| Edge | `diary_timing` includes first-handler flag, module setup after imports, body readiness, claim, correction, post-processing, recommendations including enrichment, save, save acknowledgement and total handler time including push. Platform provisioning and imports are outside `initMs`. Push runs after the save. |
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

# Full free routing with optional detail generation against an empty synthetic library
node benchmark/diary/run.mjs --live --workflow --gap 61 --label flow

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
`--workflow` exercises extraction, lookup logic and optional enrichment. Its library
adapter is in memory. The runner never submits points, stores a diary, writes learning
records, tests device delivery or sends a notification.

### Results and quality review

`benchmark/diary/cases.json` contains six invented Japanese entries in
`ja-synthetic-1`. Cases cover tense, double particles, collocations, casual speech,
unchanged prose and a long multi-clause diary. Each has tags, reference text, required
correction patterns and meaning anchors. Increment the version if data or criteria change.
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
node benchmark/diary/run.mjs --live --workflow --cases tense --legacy-timeouts --label latencyBefore
# Wait for the same providers to recover before repeating
node benchmark/diary/run.mjs --live --workflow --cases tense --label latencyAfter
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
data for missing words. Enrich only unresolved keys in one optional request. This avoids
regenerating the library and preserves existing meanings. Word and grammar inserts can
run in parallel. Atomic completion checks ownership, content and processing state.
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
keys are removed. Recommendations are limited to five. Format checks cannot
certify pronunciation, naturalness or complete coverage of every kanji.
Run `node --experimental-strip-types --test test/multi_provider.test.mjs`.

### Feedback quality and recommendation language

For online diary corrections, a Japanese result containing kanji needs at least
one inline reading. A changed passage needs a nonempty explanation of an edit.
Failures use the existing attempt budget and task cooldown. If all routes fail,
the normal failure and refund path applies. The prompt requests a usage note
quoting a natural phrase when there are no edits. An unchanged entry with valid
readings can still have no notes. Do not invent mistakes to meet a minimum count.

For insertion or deletion feedback with one blank quote, the server can add
surrounding context when removing a unique span exactly reproduces the shorter
text. It keeps the provider's reason. Malformed items are isolated when another
valid note exists. Edits without usable explanations still fail validation.

Correlate Edge logs using `requestId`. The `diary_timing` event includes the
last phase, skipped routes, per-attempt model, failure kind and validation
counts. In `ai_attempt`, compare provider `httpStatus` and local `status`.
A 200 followed by 422 means local validation failed. For `diary_notes`,
`validation.noteFailure` distinguishes missing or malformed lists, empty lists,
blank fields and notes with no real edit. `ai_cooldown` reports scope and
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
rewrite. The server applies unique, non-overlapping quotes in source order and
checks the resulting text and readings. An unchanged review needs a real usage
note for this reconstruction. For this path the server filters reasons by
expected script and drops their associated edits. Script presence alone cannot
prove fluency. Ambiguous spans, missing evidence or a rejected response must
never be treated as successful corrections.

Incomplete bracket repair and the fallback for a correction with grounded
notes and no readings share one read-only `diary_library_lookup` POST per
request with up to 40 distinct dictionary keys and a 1.2 s timeout. The latter
uses only whole multi-kanji compounds. `validation.bareKanji` and
`validation.filledKanji` count incomplete and recovered spans across both
annotated fields. Only matching curated
rows with one unambiguous kana reading qualify. This RPC omits existing
vocabulary, so some compounds may lack coverage. It does not call embeddings.
The benchmark stub does not access the production library. The
`validation.review`, `reusedReadings`, `localeRejected`, `dictionaryRuby`
and `dictionaryMs` diagnostics contain only booleans or numbers.

When routes run out with unused slots, the diary router may wait once for
an untried free model to exit cooldown. It waits at most 20 seconds within
the original 48-second budget, leaves at least 8 seconds at the scheduled
wake-up, reloads shared health and reserves quota normally. Look for
`diary_cooldown_wait`. A refusal, pricing violation, paid attempt or exhausted
three-model budget ends routing. If recovery fails, preserve the original
entry and follow the existing failure and refund path.

Reproduce the offline tests with
`node --experimental-strip-types --test test/multi_provider.test.mjs`.
The 882-character synthetic fixture in `benchmark/diary/recovery.json`
covers a rejected rewrite, an unannotated second answer and a third 429.
The test now finishes on the second answer. Separate cases cover two actual
edits, ungrounded changes, ambiguous readings and concurrent cooldowns.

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
includes existing rows, dictionary imports and new model-generated items.
Rows without a localized meaning or with example translations that would fall
back to another language are omitted. Japanese source sentences stay Japanese.
An unavailable lookup can reduce the list. No shared definitions are overwritten
and existing diary associations are untouched. No additional model call is
needed for this filter.

When reopening a personal diary, Flutter selects only the current locale's
meaning, prioritizes a Japanese example with a matching translation, and
hides missing translations even when expanding other examples. The Japanese
source remains visible. An unchanged usage note displays the quote once.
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

Groq corrections normally start with a strict JSON schema. The long
schema requires just the annotated correction, feedback and recommendations.
After a Groq format rejection on a long diary, the next distinct Groq model uses
[JSON Object Mode](https://console.groq.com/docs/structured-outputs) with the
schema in the prompt. Both paths validate text and explanations locally.
Numeric kanji bases such as `[12月](じゅうにがつ)`, padded brackets and HTML
ruby with rb/rp tags are normalized. Missing readings produce `diary_missing_ruby`
and invalid markup produces `diary_ruby`. Neither diagnosis records the text.

In the offline 882-character regression in `test/multi_provider.test.mjs`, a
mocked JSON rejection followed by recoverable numeric and HTML readings takes
two attempts. With invalid readings and a third provider returning 429, the
router still fails safely at three attempts. The original incident did not
record the rejected markup. These fixtures cannot establish live success rates.

Long corrections also start in JSON Object Mode with low reasoning
effort when only one eligible Groq model remains or the selected model's
previous task-specific rejection was HTTP 400. This uses the same schema
in the prompt and the same local validation. A success clears the previous
task error after cooldown. The normal first attempt can then use strict mode
when another Groq candidate is eligible. No active cooldown is bypassed.
Run `node --experimental-strip-types --test test/multi_provider.test.mjs`
for the sole-model and cross-worker recovery cases. Reasoning shares the 6,000-token limit with visible JSON.
Length stops still fail with `output_limit` and a task-specific cooldown.

The resolver isolates recommendation lookup and registration errors. A vocabulary
or grammar insert error preserves existing matches and results from the other
insert. Optional enrichment has a 6.5 s routing budget, with catalog and database
overhead accounted for separately. Missing recommendations do not invalidate a
validated correction. Diary completion still uses the atomic save.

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
function. The migrations keep the claim restricted to the service role. Rebuild Flutter
for client instrumentation and Realtime reuse.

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
