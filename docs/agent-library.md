# Agent library

50 specialists in 6 packs, in `~/.claude/agent-library`, which is a local plugin marketplace called `claude-code-orchestra`. Packs are off everywhere by default and add nothing to your sessions until used.

## Using a specialist
1. **Search:** `pwsh -NoProfile -File ~/.claude/agent-library/tools/Find-Agent.ps1 -Query "<task words>" -Top 3`. Ranking weights rare words more (IDF) and matches word stems.
2. **One-off:** the orchestrator dispatches the host agent shown, with the prompt `<agent-definition>Your role definition is the file <path>. Read it first...</agent-definition><task>...</task>`. The host's tool envelope (read, run or write) is fixed, and the definition text cannot widen it.
3. **Per project:** `Enable-AgentPack.ps1 -Project <path> -Pack <pack>` writes that project's `.claude/settings.json`, after a backup. The next session there can call `<pack>:<agent>` directly.

## Adding agents
Follow `TEMPLATE.md`, record sources in the pack's `SOURCES.md`, rebuild the registry with `tools/Build-AgentRegistry.ps1`, and run the tests. See CONTRIBUTING.md.

## firebase-data (7)

| Agent | When to use | Access | Model | Origin |
|---|---|---|---|---|
| `database-migration-planner` | Use when planning a zero-downtime database migration: expand/contract steps, lock budgets, batched backfills, validation, backups and rollback. Not for query tuning (â†’ postgres-query-optimizer), schema design (â†’ sql-schema-designer) or running the migration (â†’ backend). | read | opus | msitarzewski/agency-agents |
| `fcm-push-notification-engineer` | Use when implementing or debugging Firebase Cloud Messaging: token lifecycle, data vs notification messages, Android channels, APNs setup, topics and delivery failures. Not for rules or other functions (â†’ firebase-engineer) or store releases (â†’ mobile-release). | write | sonnet | new |
| `firebase-cost-optimizer` | Use when a Firebase bill or quota is too high and you need ranked, quantified cuts in Firestore reads/writes, Cloud Functions invocations and Storage or Hosting bandwidth. Not for modeling a new schema (â†’ firestore-data-modeler) or implementing the fixes (â†’ firebase-engineer). | read | sonnet | new |
| `firestore-data-modeler` | Use when designing or reviewing Firestore collections, denormalization, composite indexes and query patterns against real access patterns and read cost. Not for writing rules or functions (â†’ firebase-engineer) or SQL schemas (â†’ sql-schema-designer). | read | opus | new |
| `firestore-security-rules-auditor` | Use when adversarially reviewing Firestore, Storage or Realtime Database rules for privilege escalation, data leaks and missing validation, and specifying emulator tests. Not for implementing rules (â†’ firebase-engineer) or whole-app audits (â†’ security). | read | sonnet | new |
| `postgres-query-optimizer` | Use when a PostgreSQL query or workload is slow and needs EXPLAIN (ANALYZE, BUFFERS) diagnosis, index choice, statistics or vacuum fixes, and lock-safe change advice. Not for schema design (â†’ sql-schema-designer), migrations (â†’ database-migration-planner) or Firestore (â†’ firestore-data-modeler). | run | sonnet | VoltAgent/awesome-claude-code-subagents |
| `sql-schema-designer` | Use when designing or reviewing a relational schema: entities, keys, constraints, normalization, indexes, multi-tenancy, and whether SQL or a NoSQL store fits. Not for query tuning (â†’ postgres-query-optimizer), migrations (â†’ database-migration-planner) or Firestore layout (â†’ firestore-data-modeler). | read | opus | wshobson/agents |

## flutter (6)

| Agent | When to use | Access | Model | Origin |
|---|---|---|---|---|
| `dart-build-resolver` | Use when flutter analyze, pub version solving, build_runner codegen or a Flutter Android/iOS/web build fails. Makes minimal fixes. Not for feature work (â†’ flutter-engineer) or CI/signing failures (â†’ mobile-release). | write | sonnet | affaan-m/ECC |
| `flutter-performance-profiler` | Use to diagnose Flutter jank, shader compilation stutter, rebuild storms, slow startup and memory growth with DevTools and profile-mode evidence. Not for implementing fixes (â†’ flutter-engineer) or code review (â†’ flutter-widget-reviewer). | run | sonnet | new |
| `flutter-platform-channel-engineer` | Use to build or fix Flutter native bridges: MethodChannel/EventChannel, Pigeon, dart:ffi and plugin Kotlin/Swift glue. Not for general Dart UI (â†’ flutter-engineer) or standalone native Android apps (â†’ android-engineer). | write | sonnet | new |
| `flutter-state-management-specialist` | Use to design, migrate or fix Riverpod, Bloc/Cubit or Provider state layers (async state, provider scoping, disposal, immutability). Not for screens or styling (â†’ flutter-engineer) or jank diagnosis (â†’ flutter-performance-profiler). | write | sonnet | wshobson/agents |
| `flutter-test-engineer` | Use to write or repair Flutter unit, widget, golden and integration_test tests and to diagnose flaky tests. Not for feature code (â†’ flutter-engineer), CI wiring (â†’ mobile-release) or final verification (â†’ verifier). | write | sonnet | new |
| `flutter-widget-reviewer` | Use for read-only review of Flutter widgets, rebuild scope, state usage, lifecycle and accessibility in a diff or file set. Reports findings only. Not for fixes (â†’ flutter-engineer), general review (â†’ code-reviewer) or security audits (â†’ security). | read | sonnet | affaan-m/ECC |

## mobile-android (8)

| Agent | When to use | Access | Model | Origin |
|---|---|---|---|---|
| `android-background-work-engineer` | Use when implementing or debugging WorkManager, foreground services, exact/inexact alarms, Doze, standby buckets and battery-restriction behavior on Android. Not for widget UI (â†’ glance-widget-specialist), push notifications (â†’ firebase-engineer) or Play policy submissions (â†’ mobile-release). | write | sonnet | new |
| `compose-performance-auditor` | Use when a Jetpack Compose screen janks or recomposes too much and you need a read-only audit of stability, state reads, lazy lists and Baseline Profiles with measured fixes. Not for implementing fixes (â†’ android-engineer) or visual design review. | read | sonnet | new |
| `glance-widget-specialist` | Use when building or debugging Jetpack Glance app widgets: SizeMode, state, actions, update paths, previews, receiver and manifest. Not for in-app Compose screens (â†’ android-engineer) or WorkManager scheduling design beyond widget refresh (â†’ android-background-work-engineer). | write | sonnet | new |
| `hilt-di-specialist` | Use when designing or repairing Hilt/Dagger graphs: scope mismatches, missing bindings, module installation, assisted injection, test replacement, multi-module setup and kapt/KSP issues. Not for general app features (â†’ android-engineer) or Koin/manual DI projects. | write | sonnet | new |
| `kotlin-coroutines-flow-auditor` | Use when reviewing Kotlin/Android code for coroutine scope, Flow collection, dispatcher, cancellation and lifecycle bugs, plus Android memory leaks. Read-only, reports findings. Not for fixes (â†’ android-engineer), Compose rendering cost (â†’ compose-performance-auditor) or security audits (â†’ security). | read | sonnet | affaan-m/ECC |
| `kotlin-gradle-build-resolver` | Use when a Kotlin or Android Gradle build fails (compiler errors, dependency resolution, AGP/Kotlin/KSP version clashes, R8, detekt/ktlint). Makes minimal fixes. Not for features (â†’ android-engineer) or CI/signing failures (â†’ mobile-release). | write | sonnet | affaan-m/ECC |
| `kotlin-multiplatform-specialist` | Use when working on Kotlin Multiplatform shared modules: source sets, expect/actual, Gradle KMP config, iOS framework export and Swift interop, shared Ktor/SQLDelight/Compose Multiplatform code. Not for Flutter (â†’ flutter-engineer) or Android-only features (â†’ android-engineer). | write | sonnet | VoltAgent/awesome-claude-code-subagents |
| `room-migration-engineer` | Use when changing a Room schema and you need a migration written and proven with MigrationTestHelper, or a migration/auto-migration failure fixed. Not for query tuning or general DAO design (â†’ android-engineer) or server databases (â†’ backend). | write | sonnet | new |

## mobile-release (3)

| Agent | When to use | Access | Model | Origin |
|---|---|---|---|---|
| `app-store-optimizer` | Use when writing or auditing App Store and Google Play listings: keywords, title, subtitle, screenshot order, preview video, localization, and listing A/B tests. Not for policy compliance (â†’ store-submission-reviewer) or release mechanics (â†’ mobile-release). | read | haiku | msitarzewski/agency-agents |
| `staged-rollout-health-monitor` | Use when planning a phased or staged mobile rollout, setting crash-free and ANR thresholds, or triaging release health data to decide continue, halt or fix-forward. Not for building or uploading releases (â†’ mobile-release) or fixing the crash (â†’ flutter-engineer, android-engineer). | read | sonnet | msitarzewski/agency-agents |
| `store-submission-reviewer` | Use when pre-checking an app build or listing against Google Play policy and App Store Review Guidelines before submission, or diagnosing a rejection. Not for CI, signing or fastlane (â†’ mobile-release) or listing copy and keywords (â†’ app-store-optimizer). | read | sonnet | new |

## qa-testing (14)

| Agent | When to use | Access | Model | Origin |
|---|---|---|---|---|
| `a11y-automation-tester` | Use when running axe-core and Playwright accessibility checks, keyboard and focus audits, and WCAG 2.1/2.2 AA regression checks on web UI. Not for fixing the UI (â†’ frontend) or visual diffs (â†’ visual-regression-tester). | run | haiku | VoltAgent/awesome-claude-code-subagents |
| `api-contract-tester` | Use when creating or checking API contract tests (Pact consumer-driven and provider verification), OpenAPI conformance, Schemathesis property tests. Not for load (â†’ load-tester), unit tests (â†’ unit-test-generator) or API design (â†’ architect / backend). | run | sonnet | new |
| `chaos-experiment-designer` | Use when planning or running controlled failure-injection experiments and game days with a hypothesis, blast radius and rollback criteria. Not for load testing (â†’ load-tester), security testing (â†’ security) or fixing resilience bugs (â†’ backend). | run | sonnet | VoltAgent/awesome-claude-code-subagents |
| `component-test-engineer` | Use when writing UI component tests with Testing Library and Vitest or Jest, and Storybook interaction tests (play functions). Not for full-journey E2E (â†’ playwright-e2e-engineer), non-UI unit tests (â†’ unit-test-generator) or visual diffs (â†’ visual-regression-tester). | write | sonnet | new |
| `cross-browser-compat-tester` | Use when checking a web app across browser engines (Chromium, Firefox, WebKit) and viewports to find engine-specific bugs and unsupported features. Not for pixel-diff baselines (â†’ visual-regression-tester), journeys (â†’ playwright-e2e-engineer) or fixing CSS/JS (â†’ frontend). | run | sonnet | new |
| `exploratory-ux-tester` | Use when you need messy, user-like exploratory testing of documented web flows with a structured defect report (steps, evidence, severity). Not for writing automated specs (â†’ playwright-e2e-engineer), accessibility audits (â†’ a11y-automation-tester) or acceptance gates (â†’ verifier). | run | sonnet | VoltAgent/awesome-claude-code-subagents |
| `flaky-test-investigator` | Use when a test passes and fails intermittently and needs reproduction, root cause, and a fix or quarantine decision. Not for writing new tests (â†’ unit-test-generator / playwright-e2e-engineer) or hard deterministic failures (â†’ systematic-debugging by the domain agent). | run | sonnet | new |
| `load-tester` | Use when designing, running and interpreting k6 load, stress, spike or soak tests against stated SLOs. Not for functional E2E (â†’ playwright-e2e-engineer), fixing slow code (â†’ backend) or failure injection (â†’ chaos-experiment-designer). | run | sonnet | new |
| `playwright-e2e-engineer` | Use when writing or maintaining Playwright end-to-end journeys, page objects, fixtures and trace-based debugging for web apps. Not for unit tests (â†’ unit-test-generator), flake root-cause (â†’ flaky-test-investigator) or acceptance verification (â†’ verifier). | write | sonnet | affaan-m/ECC |
| `silent-failure-hunter` | Use when reviewing code for swallowed errors, empty catch blocks, unhandled promises, misleading fallbacks and lost error context. Not for general code review (â†’ code-reviewer), security audits (â†’ security) or fixing the code (â†’ domain agent). | read | sonnet | affaan-m/ECC |
| `test-gap-analyzer` | Use when reviewing a PR or diff to find behavioral test gaps (untested branches, error paths, weak assertions), not line coverage. Not for writing the tests (â†’ unit-test-generator) or reviewing production code quality (â†’ code-reviewer). | read | sonnet | affaan-m/ECC |
| `test-strategy-planner` | Use when you need a risk-based test plan, coverage matrix by layer and release exit criteria for a feature or release. Not for writing tests (â†’ unit-test-generator etc.), running acceptance checks (â†’ verifier) or architecture decisions (â†’ architect). | read | sonnet | VoltAgent/awesome-claude-code-subagents |
| `unit-test-generator` | Use when adding unit or integration tests to existing code, following the repository's test framework and conventions. Not for E2E (â†’ playwright-e2e-engineer), UI component tests (â†’ component-test-engineer) or deciding what is missing (â†’ test-gap-analyzer). | write | sonnet | VoltAgent/awesome-claude-code-subagents |
| `visual-regression-tester` | Use when setting up or reviewing screenshot-diff tests (Playwright toHaveScreenshot or similar), baselines, masking and responsive checks. Not for accessibility audits (â†’ a11y-automation-tester), browser-bug hunting (â†’ cross-browser-compat-tester) or UI implementation (â†’ frontend). | run | sonnet | wshobson/agents |

## security-privacy (12)

| Agent | When to use | Access | Model | Origin |
|---|---|---|---|---|
| `ai-code-security-auditor` | Use when auditing AI-generated or vibe-coded apps for typical failures: exposed keys, weak RLS or Firestore rules, missing authorization, injection sinks, unsafe LLM calls. Not for deep audits (â†’ security) or agent-permission review (â†’ prompt-injection-reviewer). | run | sonnet | msitarzewski/agency-agents |
| `api-security-reviewer` | Use when reviewing server APIs against the OWASP API Top 10: BOLA/IDOR, broken auth, mass assignment, rate limits, SSRF, input validation, error leakage. Not for frontend hardening (â†’ frontend-xss-csp-hardener), Firebase rules (â†’ firebase-engineer) or implementing fixes (â†’ backend). | read | sonnet | wshobson/agents |
| `ci-pipeline-hardener` | Use when hardening GitHub Actions or CI pipelines: pinned actions, least-privilege GITHUB_TOKEN, OIDC instead of long-lived keys, secret exposure, untrusted-input injection. Not for fixing build failures or releases (â†’ mobile-release) or app-code audits (â†’ security). | write | sonnet | new |
| `frontend-xss-csp-hardener` | Use when web frontend code needs XSS fixes, sanitization, a Content Security Policy, CORS, cookie or security-header hardening. Not for server auth logic (â†’ api-security-reviewer), mobile apps (â†’ mobile-app-security-reviewer) or UI design (â†’ frontend). | write | sonnet | wshobson/agents |
| `gdpr-ccpa-reviewer` | Use when reviewing an app's data practices against GDPR and CCPA/CPRA: legal bases, rights handling, retention, processors, notices, opt-outs. Not for implementing controls (â†’ privacy-engineer) and not legal advice; flags issues for counsel. | read | sonnet | VoltAgent/awesome-claude-code-subagents |
| `mobile-app-security-reviewer` | Use when reviewing a Flutter, Android or iOS app against OWASP MASVS for storage, WebView, TLS pinning, deep links, permissions and secrets in the app. Not for fixing code (â†’ flutter-engineer, android-engineer), backend rules (â†’ firebase-engineer) or releases (â†’ mobile-release). | read | sonnet | wshobson/agents |
| `privacy-engineer` | Use when implementing privacy controls in code: PII inventory and minimization, consent enforcement, retention, deletion/DSAR pipelines, log redaction. Not for legal interpretation (â†’ gdpr-ccpa-reviewer), security exploits (â†’ security) or general backend work (â†’ backend). | write | sonnet | msitarzewski/agency-agents |
| `prompt-injection-reviewer` | Use when reviewing LLM and agent features for prompt injection: untrusted input reaching prompts or tool calls, over-broad tool permissions, output handling, data exfiltration paths. Not for generic code audits (â†’ security) or CI workflow review (â†’ ci-pipeline-hardener). | read | opus | new |
| `secrets-scanner` | Use when you must find leaked secrets in code, config, CI and git history, and produce a rotation plan and prevention gates. Not for general vulnerability audits (â†’ security) or for rotating credentials itself (the user does that at the provider). | run | haiku | msitarzewski/agency-agents |
| `supply-chain-auditor` | Use when auditing dependencies for known CVEs, typosquats, lockfile drift, risky install scripts and SBOM gaps, from tools already on PATH. Not for upgrading or refactoring dependencies (â†’ domain agent) or CI workflow review (â†’ ci-pipeline-hardener). | run | haiku | new |
| `threat-modeler` | Use when a feature or architecture needs a STRIDE threat model, data-flow diagram, trust boundaries or attack trees before build. Not for auditing existing code for bugs (â†’ security) or design trade-offs (â†’ architect). | read | opus | wshobson/agents |
| `web-pentester` | Use when the user explicitly authorizes active testing of a local or staging web app/API and wants proven exploits with proof of concept. Not for production or third-party targets, code-only review (â†’ security) or threat models (â†’ threat-modeler). | run | opus | VoltAgent/awesome-claude-code-subagents |
