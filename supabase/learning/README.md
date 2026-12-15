# Kakikaki downloadable learning catalog (2026-12-10)

## Data release

* Dictionary v4: 34,618 exact spelling/reading/POS keys (9,722 existing plus 24,896 new), 29,988 with KRDict records, 56,333 KRDict sense records, 6,775 with unofficial JLPT levels, 6,586 with at least one example (13,271 example associations; 1,049 Japanese–Korean associations across 676 entries), 5,892 with multiple examples.
* Grammar: 526 OpenJLPT patterns, original English definitions, connection patterns, and Japanese/English examples.
* Legacy exam pack v1 (superseded in updated app): 521 additional rounds, 28,749 questions (6,300 readings, 521 grammar recognition, 21,928 reading/translation/definition questions). N5 81 rounds, N4 98, N3 100, N2 121, N1 121. The official JLPT does not endorse these practice sets. Some questions use English translations when Korean translations are unavailable. These are deterministic practice materials, not human-certified official examinations.

The legacy generated question bank rejects repeated prompt/passage combinations, duplicate answer strings, known ambiguous readings and duplicate grammar meanings. The level is a study reference, not a certified JLPT difficulty. Independently licensed source records remain identified by field or question attribution. No private diary or AI-generated text was used to build this release.

## Revised mock exam pack v2

**Release:** 24 new rounds, 620 original questions (188 vocabulary, 228 grammar, 204 reading). N5 through N1 each have four 25-question sets; CSAT Japanese I has four 30-question sets. Reading passage lengths increase from a median of 58 characters (N5) to 363 (N1); N1 reaches 484 characters. CSAT includes 12 culture questions and a mixture of dialogues, notices, timetables, prices and survey data. All questions have Korean, Japanese and English explanations.


V1 contained 6,300 isolated reading questions, 521 definition-to-pattern questions, 10,637 sentence-translation questions and 11,291 definition-to-Korean-word questions. These are vocabulary drills rather than realistic mock exams; the updated client no longer loads that bank. Short bundled sample rounds are now hidden from the mock exam selector; the locally saved score records, sample source files and immutable v1 pack are retained. Only full 25-question JLPT and 30-question CSAT revised sets are shown.

The replacement uses independently authored contextual language questions, plausible same-category distractors, original coherent reading passages and Korean/Japanese/English answer rationales. JLPT practice is aligned to public [JLPT test item descriptions](https://www.jlpt.jp/e/guideline/testsections.html) (vocabulary, grammar and reading only; no listening, no official timing or scaled scores). The test organizers' [copyright policy in their FAQ](https://www.jlpt.jp/e/faq/index.html) prohibits unauthorized copying of official questions. CSAT Japanese I uses five choices and includes reading/orthography, situational exchanges, functional documents, grammar and cultural comprehension; see [CSAT reference notes](curated/csat-references.md). No official test question, passage or image is republished. The questions are AI-assisted original practice materials, not certified practice tests or professionally calibrated exam items.

The source files in `curated/` are the editable authoring bank. `tool/build_curated_mock_exam_pack.py` rejects wrong option counts, out-of-range answers, repeated questions, missing explanations, missing skills and the old translation-drill prompt types. It balances correct answer positions without inventing distractors. `mock-exams-v2-quality.json` records round counts, skill distribution and passage lengths. These automated checks are structural, not proof of linguistic correctness. Please review any reported ambiguity through the authoring bank; released content must stay immutable. New sets use IDs starting at 1001 and display as revised sets starting at 1, so previous scores do not mark new questions as attempted.

Build and verify the immutable release independently of the older dictionary pipeline:

```sh
python3 tool/build_curated_mock_exam_pack.py --output build/mock-exam-v2 --release
python3 tool/build_curated_mock_exam_pack.py --output build/mock-exam-v2-verify --rebuild
supabase db push --linked --dry-run
supabase storage cp build/mock-exam-v2/mock-exams-v2.json ss:///mock-exam-packs/mock-exams-v2.json --linked --experimental
```

Production: migration `20261210101000` applied on 2026-12-10; `mock-exams-v2.json` uploaded to the private Storage bucket and downloaded again. The exact 532,085-byte artifact matches the release manifest SHA-256. The Flutter mock exam suite passed 19 tests, and the isolated PostgreSQL fixture verified both status RPC versions and authenticated object access. The updated app must be built/distributed to use v2; existing released clients continue to use v1.

The dedicated v2 migration adds authenticated Storage access and a versioned pack-status RPC while preserving the v1 endpoint. The new client requires a v2 download; a failed download leaves the installed v2 file untouched. Neither upgrade nor download deletes the old history. Reference links belong in the app's My Page → open-source licenses, not individual questions.

## Category downloads (v2)

The same immutable 620-question pack can be installed by category. N1–N5 each contain four 25-question rounds and CSAT four 30-question rounds. Splitting does not alter any prompt, choice, answer or round ID. The category archives are validated against the original aggregate pack; their new SHA-256 digests are recorded in the existing release manifest. An already valid full v2 installation is reused without network or migration. Local category files are read independently, and a corrupt category does not prevent using other installed categories. The selector offers download actions only for missing categories, plus a bulk action for missing packs.

```sh
python3 tool/split_mock_exam_pack.py --output build/mock-exam-v2-split --rebuild
# New releases only: --release
supabase db push --linked --dry-run
for name in mock-exams-v2-{n1,n2,n3,n4,n5,csat}.json; do
  supabase storage cp "build/mock-exam-v2-split/$name" "ss:///mock-exam-packs/$name" --linked --experimental --content-type application/json
done
```

Production: migration `20261210102000_mock_exam_category_packs.sql` applied; all six category files uploaded, re-downloaded and byte-compared successfully. The old aggregate file remains available for earlier releases and existing local v2 downloads. No attempt records or exam content changed.

## Sources and licensing

* [국립국어원 한국어기초사전](https://krdict.korean.go.kr/) November 2026 full JSON download, CC BY-SA 2.0 KR. Japanese equivalents are inverted by matching their explicitly supplied reading, spelling and compatible part of speech against a unique JMdict identity. Sense ID, Korean word, Korean definition, and Japanese definition remain attributable to NIKL. These are reversed translation equivalents, not newly written Japanese dictionary senses. The KRDict-derived definition questions retain their original CC BY-SA 2.0 KR notice.
* [JMdict / EDRDG](https://www.edrdg.org/edrdg/licence.html), CC BY-SA 4.0; [Korean Wiktionary / Kaikki](https://kaikki.org/kowiktionary/rawdata.html), CC BY-SA 4.0. The existing 9,722-entry reviewed intersection is retained. Reprocessing the latest November Wiktionary snapshot yielded the same count.
* [OpenJLPT notice](https://github.com/evanclan/OpenJLPT/blob/0d1d3410bec90bd4098a7c72de820543cb4f707c/NOTICE.md), CC BY-SA 4.0, including Jonathan Waller's JLPT lists (CC BY), JMdict and KANJIDIC2 (EDRDG), Tatoeba. The source vocabulary has 7,811 records; the grammar catalog has 526 records. Adaptations include selection, matching, translation choices, and deterministic question construction.
* [Tatoeba exports](https://tatoeba.org/en/downloads), CC BY 2.0 FR. Direct Korean examples retain both sentence IDs and usernames when available. English examples use OpenJLPT's word index and original sentence ID. Automatic Korean associations require a MeCab/IPADIC noun token, compatible reading, and a matching Korean equivalent in the linked translation. They are not all manually sense-reviewed. Existing hand-reviewed examples stay first.

License texts: [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), [CC BY-SA 2.0 KR](https://creativecommons.org/licenses/by-sa/2.0/kr/), [CC BY 2.0 FR](https://creativecommons.org/licenses/by/2.0/fr/). The collection is distributed with the corresponding source-specific license requirements; source content remains separately identifiable.

## Rebuild and publish

Production deployment on 2026-12-10: all catalog migrations through `20261210095000` applied, including the previously missing structured offline diary migration. The v4 SQLite and v1 exam JSON objects were uploaded and downloaded again; both SHA-256 digests match the release manifest. `gemini-agent` and `dictionary-semantic` are deployed. OpenRouter and semantic querying remain disabled pending server credentials and index population.

```sh
python3 tool/build_learning_catalog.py --rebuild --output build/learning-release
```

The committed compressed JSON snapshots and manifest permit rebuilding without fetching upstream again. SQLite serialization may vary with SQLite version; JSON SHA-256 is verified on rebuild. For a new release, use fresh output paths and the generator's explicit source flags, then assign new immutable pack versions instead of changing the contents of an already-published version (round numbers are part of score history).

Before release, review `supabase migration list --linked` and resolve any migration gaps. The existing linked environment may serve both dev and prod. Do not blindly apply other pending migrations. Apply the reviewed catalog migrations, then upload the two versioned files to the matching private Storage buckets:

```sh
supabase storage cp build/learning-release/jp-ko-v4.sqlite ss:///dictionary-packs/jp-ko-v4.sqlite --linked
supabase storage cp build/learning-release/mock-exams-v1.json ss:///mock-exam-packs/mock-exams-v1.json --linked
supabase functions deploy gemini-agent --no-verify-jwt
```

The prior dictionary packs remain usable. The mock exam selector displays only the full revised exams; downloading does not delete saved score history. Full exam access still requires paid or admin verification; a previously verified paid subscription can be used during network failures for up to 24 hours and never past its known expiry.

## OpenRouter server configuration

The `gemini-agent` Edge Function handles all online inference. Apply migrations `20261215090000_free_ai_health.sql`, `20261215110000_ai_routing.sql` and `20261215120000_private_diary_inference.sql` before deploying it. Apply `20261215121000_diary_webhook_ids.sql` after deploying the ID-only webhook handler. Apply `20261215130000_diary_timing.sql` and `20261215131000_diary_library_lookup.sql` before the performance update. Keep credentials and verification flags in **Supabase Edge Function secrets only**. Old model overrides and `AI_PROVIDER` have no effect.

### Privacy review on 2026-12-15

| Provider | Production status | Evidence and scope |
|---|---|---|
| OpenRouter | Active | Free-only endpoints with explicit ZDR, Safety Retention explicitly false, restricted endpoint slugs and data collection denied. |
| Cloudflare Workers AI | Active for stateless inference | Workers Free and no logging confirmed by the account owner. Direct account API only. The [official retention commitment](https://developers.cloudflare.com/workers-ai/platform/data-usage/) covers this path, subject to operational metadata and legal, safety and security exceptions. No AI Gateway, KV, R2, Durable Objects, Vectorize, batch jobs or uploaded files. |
| Groq | Active | Owner-supplied settings text showed Global ZDR enabled with API settings overridden, and Free as current plan. The deployed key returned 100 RPD and 8,000 TPM for both approved models. The inference API does not independently attest organization ZDR. |
| Gemini | Disabled | No verified exception for abuse logging. |

The webhook carries identifiers and status only. The claim RPC loads the pending text under a row lock. The failure RPC uses a POST body so content stays out of access-log URLs. The webhook returns 204 on completion. The application intentionally saves user diaries and their corrections, selected study material, chat history and local drafts. Provider ZDR does not delete those user-facing records or retroactively remove prior logs. Monitoring stores numerical usage, model identifiers and categorical outcomes only.

### Eligibility and privacy

All tasks use the same privacy threshold because even vocabulary keys and chat can contain personal information. Only stateless generation is allowed. Do not enable training, feedback sharing, prompt logging, tools, stored sessions, file uploads or stateful caching. Provider ZDR policies can still have narrow legal and safety exceptions. Verification flags are operator attestations for the exact account and key. APIs do not prove plan, training and retention settings from an inference credential. Remove the flags before changing accounts, enabling paid overage, or changing data controls. Reverify after provider policy changes.

| Route | Server configuration and evidence | Limits used |
|---|---|---|
| OpenRouter | `OPENROUTER_API_KEY`. Match concrete `:free` models to zero-priced [ZDR endpoints](https://openrouter.ai/docs/guides/features/zdr), deny data collection and enforce zero price caps. Flagged illegal material can be retained for human review. | [Free limits](https://openrouter.ai/collections/free-models) of 20 RPM and 50 daily. Set `OPENROUTER_VERIFIED_RPD=1000` only if eligible. |
| Cloudflare Workers AI | `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_FREE_ZDR_VERIFIED=true` only after verifying Workers Free, native stateless inference, and no paid overage. [Standard inference](https://developers.cloudflare.com/workers-ai/platform/data-usage/) has no routine storage or training. Legal, safety and security exceptions apply. | [Workers Free](https://developers.cloudflare.com/workers-ai/platform/pricing/) enforces 10,000 neurons per day at 00:00 UTC. [Text generation](https://developers.cloudflare.com/workers-ai/platform/limits/) uses 300 RPM. Only reviewed [GPT-OSS 120B](https://developers.cloudflare.com/workers-ai/models/gpt-oss-120b/) (128K context) is eligible. |
| GroqCloud | `GROQ_API_KEY`, `GROQ_FREE_ZDR_VERIFIED=true` only on Free with organization [Data Controls](https://console.groq.com/docs/your-data) set to ZDR. Without ZDR reliability and abuse logs may last 30 days. Confirm training and human review restrictions under applicable terms. | [Free plan](https://console.groq.com/docs/rate-limits) GPT OSS 20B and 120B, per model 10 RPM, 100 daily requests, 8K TPM, 200K daily tokens. Record remaining requests and tokens and reset intervals from headers. |
| Paid Google Gemini | `GEMINI_API_KEY`, `GEMINI_PAID_VERIFIED=true`, `GEMINI_ZDR_VERIFIED=true` only for a paid project with a documented exception covering Developer API abuse logging and confirmed no data sharing or human review. [Google default paid terms](https://ai.google.dev/gemini-api/docs/zdr) allow [55 days of abuse monitoring and possible human review](https://ai.google.dev/gemini-api/docs/usage-policies). Without coverage keep this disabled. Google free service permits human review and is never used. | Fixed [gemini-3.1-flash-lite](https://ai.google.dev/gemini-api/docs/models/gemini-3.1-flash-lite) via v1beta generateContent. Project quota depends on the billing tier. No numerical quota is assumed. |

Cloudflare and Groq prices depend on the account plan. The reviewed zero-cost entitlement and live model listing are both required. Groq may also return [standard list prices](https://console.groq.com/docs/models) on the Free plan. Only a reviewed catalog record for a model included in that plan and a confirmed Free organization qualify. Unrecognized models never inherit free eligibility. No claim is made about exact remaining quota when a provider does not expose it. Cloudflare enforces the neuron budget, and its dashboard is the source of truth. SQL reserves conservative request and token budgets before inference, including concurrent requests. The Groq daily cap uses a rolling 24 hours.

### Routing and measurement

On each new request the router checks OpenRouter, Workers AI, Groq, then another pass over unused free models. Model catalogs refresh every two minutes per warm worker. A missing catalog makes that provider unavailable. Recent per-task failure rates, latency, use, structured output support and model size inform selection. A diary call includes extraction. Enrichment batches only missing keys, with mixed grammar batches using the stronger profile. The app can complete a correction even when enrichment is unavailable.

Up to three distinct calls are allowed per task, including paid Gemini. A spent attempt budget cannot justify bypassing an eligible free model. When all three slots are spent, the request ends with 503. A content safety refusal stops the request. Each new request starts free. Identical concurrent requests from one account share only the in-flight promise. The worker discards the scoped digest and promise on settlement. Completed inference results are never cached by the router. No prompt hashes or generated text enter monitoring.

### Service-only monitoring

- `ai_daily_mix` shows free and paid requests, the paid percentage, metered costs and reconciled totals. `ai_daily_usage` groups by UTC day, provider, model and task.
- `ai_attempts` contains actual usage counts when supplied, reason codes for Gemini, remaining quota headers, reset times and cooldowns. A null status is a reservation with unconfirmed completion. `free_ai_health` tracks shared cooldowns, including account-wide and task-specific failures. `ai_recent_health` covers the latest hour.
- Gemini responses report tokens, not invoice amounts. Standard text rates per million are USD 0.25 input, 0.025 cached input and 1.50 output including thoughts. Keep `metered_usd` separate from invoices. Populate `ai_gemini_billing(usage_day,billed_usd)` from attributable UTC Google billing export totals only. Missing billing amounts remain null. No billing export is connected by default.
- Run `node --experimental-strip-types --test test/*.test.mjs`. Run `test/ai_routing_sql_fixture.sql` only on a disposable database after both AI migrations.

## Semantic retrieval evaluation

`tool/evaluate_dictionary_semantics.py` evaluates public data against twenty handwritten Korean paraphrases and spelling-level expected results. The first 3,058-document MiniLM runs (mixed text and Korean-only definitions) each yielded 2/20 top-10 hits versus 0/20 with the literal baseline. A search-oriented multilingual E5-large model on 1,058 documents yielded 20/20 top-10 hits on the same queries. The subsets include the relevant entries and are different sizes, so this is a feasibility test, not a full-catalog or independent benchmark. Ordinary offline lookup now also searches Korean equivalents/definitions and English labels, with exact/prefix/substring matches ahead of definition text.

The optional semantic search and indexer require matching E5 embeddings. The paid route is blocked even when the old feature flag is enabled. Ordinary offline lookup remains available. Run `python3 tool/index_dictionary_semantics.py` for a dry run.
