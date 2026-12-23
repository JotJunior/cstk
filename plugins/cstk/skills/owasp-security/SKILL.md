---
name: owasp-security
description: 'Security review: OWASP Top 10:2025, ASVS 5.0, Agentic AI 2026, LLM Top 10, API/CICD, NIST 800-63B-4, WebAuthn, OAuth 2.1, FAPI 2.0, post-quantum. Triggers: "security review", "OWASP", "vulnerability check", "auth code", "threat model", "MCP security". Skip for general code review.'
---

# OWASP Security Best Practices Skill

Apply these security standards when writing or reviewing code.

> **Scope & limits.** This skill is a **checklist-guided review assistant** over
> the standards below — useful for sweeping a diff or PR and surfacing
> high-signal findings. It is **not**, and does not replace, a formal audit,
> pentest, or certification: the breadth of the catalog (10+ frameworks) means
> *checklist* coverage, not exhaustive verification. Use it to raise the security
> floor and to prioritize. When you report findings, follow
> [Reporting findings](#reporting-findings-verdict-and-severity): every finding
> carries a verdict, and only a confirmed one carries a severity.

## Deep references

This file is the **operational entry point** — quick checklists and code patterns. For deep coverage of any topic below, open the matching file in [`references/`](./references/):

| Topic | File |
|-------|------|
| LLM Top 10:2025 + Agentic 2026 deep dive + MCP security + modern prompt injection + MAESTRO | [`references/llm-agentic.md`](./references/llm-agentic.md) |
| OWASP API Security Top 10:2023 + OWASP CI/CD Top 10 (PPE, OIDC federation, signing) | [`references/api-cicd.md`](./references/api-cicd.md) |
| NIST SP 800-63B-4 + WebAuthn/Passkeys + OAuth 2.1 + FAPI 2.0 | [`references/auth-modern.md`](./references/auth-modern.md) |
| Post-quantum crypto (FIPS 203/204/205) + crypto agility + 2026 secrets management | [`references/crypto-modern.md`](./references/crypto-modern.md) |
| CWE Top 25:2025 + Mobile Top 10:2024 + Kubernetes/Docker Top 10 + EU AI Act mapping | [`references/extras.md`](./references/extras.md) |

The full historical reference document with deeper background on Top 10:2025, ASVS 5.0, and Agentic 2026 is in [`OWASP-2025-2026-Report.md`](./OWASP-2025-2026-Report.md).

## Quick Reference: OWASP Top 10:2025

| # | Vulnerability | Key Prevention |
|---|---------------|----------------|
| A01 | Broken Access Control | Deny by default, enforce server-side, verify ownership |
| A02 | Security Misconfiguration | Harden configs, disable defaults, minimize features |
| A03 | Supply Chain Failures | Lock versions, verify integrity, audit dependencies |
| A04 | Cryptographic Failures | TLS 1.2+, AES-256-GCM, Argon2/bcrypt for passwords |
| A05 | Injection | Parameterized queries, input validation, safe APIs |
| A06 | Insecure Design | Threat model, rate limit, design security controls |
| A07 | Auth Failures | MFA, check breached passwords, secure sessions |
| A08 | Integrity Failures | Sign packages, SRI for CDN, safe serialization |
| A09 | Logging Failures | Log security events, structured format, alerting |
| A10 | Exception Handling | Fail-closed, hide internals, log with context |

## Security Code Review Checklist

When reviewing code, check for these issues:

### Input Handling
- [ ] All user input validated server-side
- [ ] Using parameterized queries (not string concatenation)
- [ ] Input length limits enforced
- [ ] Allowlist validation preferred over denylist

### Remote Content at Runtime
Content the product fetches while it runs (vendor notices, news feeds, banners,
remote config, feature flags, changelogs) is untrusted input, even when it
comes from the vendor of a component you trust. An intact package still renders
whatever its vendor's channel sends.
- [ ] Remote content treated as untrusted input, not as part of the product
- [ ] Fetched over HTTPS with certificate verification; `http://` in a feed, notice or remote-config URL is a signal to flag
- [ ] Escaped, or sanitized with an allowlist, at output (server and client): no `innerHTML`, `dangerouslySetInnerHTML`, `v-html`, `document.write`, or PHP `echo`/`print` of a remote field without escaping
- [ ] Cache stores the raw data and escapes on render, or validates the schema before storing

How to report it: [Dependencies, CI and release](#dependencies-ci-and-release).
Example: [Remote Content Rendering](#remote-content-rendering).

### Authentication & Sessions
- [ ] Passwords hashed with Argon2id / bcrypt cost ≥ 12 (never MD5/SHA1)
- [ ] Passwords ≥ 15 chars at AAL2, no composition rules, no periodic rotation (NIST 800-63B-4)
- [ ] Breached-password check on registration / change (haveibeenpwned k-anonymity API)
- [ ] **Passkeys (WebAuthn)** offered as primary; password as fallback
- [ ] Session tokens ≥ 128 bits entropy; HTTPOnly + Secure + SameSite cookies
- [ ] Sessions invalidated server-side on logout (not just cookie cleared)
- [ ] Reauthentication every 12h / 30min idle for AAL2
- [ ] Step-up auth for high-risk operations
- [ ] OAuth 2.1 baseline (no implicit, no password grant); PKCE everywhere
- [ ] DPoP or mTLS sender-constraining for sensitive APIs
- [ ] FAPI 2.0 for financial / healthcare / government APIs

Deep dive: [`references/auth-modern.md`](./references/auth-modern.md)

### Access Control
- [ ] Check for framework-level auth middleware (e.g., Next.js middleware.ts, proxy.ts, Express middleware) before flagging missing per-route auth
- [ ] Authorization checked on every request
- [ ] Using object references user cannot manipulate
- [ ] Deny by default policy
- [ ] Privilege escalation paths reviewed

### Data Protection
- [ ] Sensitive data encrypted at rest (AES-256-GCM or ChaCha20-Poly1305)
- [ ] TLS 1.2+ everywhere; TLS 1.3 + hybrid PQC for long-lived secrets (HNDL risk)
- [ ] No sensitive data in URLs / logs / error messages / container images
- [ ] **No static long-lived secrets** — prefer OIDC federation, Workload Identity, dynamic credentials
- [ ] Secret scanning (gitleaks / trufflehog) in pre-commit + push protection
- [ ] Crypto-agile design — algorithm IDs on the data, no hard-coded constants
- [ ] PQC migration plan for systems handling secrets that must survive past ~2035

Deep dive: [`references/crypto-modern.md`](./references/crypto-modern.md)

### Error Handling
- [ ] No stack traces exposed to users
- [ ] Fail-closed on errors (deny, not allow)
- [ ] All exceptions logged with context
- [ ] Consistent error responses (no enumeration)

## Reporting findings: verdict and severity

The checklist above tells you where to look. A finding is what survives this
section. Apply it whenever you report a review — of code, of a diff, or of a
design artifact (`spec.md`, `plan.md`). Writing code with the skill as a guide
does not produce findings; reviewing does.

### A finding names a boundary and a result

For every candidate, state all of these. If one is missing, it is not a finding
yet.

- **Who**: the lower-trust actor (anonymous user, another tenant, a fetched web
  page feeding an LLM, a pull request from a fork).
- **Input**: what that actor controls (field, header, file, tool argument).
- **Control**: the check that should stop it, and where it should run.
- **Crossed boundary and result**: whose data, account, or resource is affected,
  and what concretely happens (reads another tenant's record, runs a command,
  skips authentication).
- **Evidence**: `path:line` in the code, or the section of the design artifact
  that establishes it.

A missing best practice with no affected principal or resource is a **hardening
note**, not a finding. If another layer visibly stops the attack, the absence of
a second layer is also a hardening note (defense in depth is advice, not a
vulnerability).

### Three verdicts

- **`confirmed`** — the path from input to effect is complete in the evidence,
  no visible control prevents it, and the effect is the one observed or written
  in the source. Only `confirmed` findings get a severity.
- **`needs_validation`** — the path is grounded in the evidence, but one fact
  that decides the outcome is not in it: proxy or gateway behaviour, provider or
  IAM settings, deployment topology, a header set outside the repository. Write
  the **exact missing fact** and how the owner can check it without touching
  production. Never give it a severity, never fill the missing fact with a
  plausible guess, and never present it as a low-confidence confirmed finding.
- **`rejected`** — the evidence disproves the candidate (a control on the path
  stops it). Keep it out of the findings list; mention it only when the reader
  would otherwise raise it again.

**Design artifacts are evidence too.** When reviewing a `plan.md` or `spec.md`,
the document is the source. A flaw the design itself establishes — an endpoint
it exposes with no authentication model, tenant data it stores with no isolation
rule, a token it passes to a component that does not need it — is `confirmed`
from the document, with severity. `needs_validation` is reserved for a fact the
artifact does not state and that would change the verdict.

### Severity (confirmed only)

Severity follows the demonstrated effect, never how bad the category sounds.
It cannot exceed what the evidence shows.

| Severity | Anchor |
|----------|--------|
| `critical` | An unauthenticated actor gets code execution, the whole data store, or takeover of arbitrary accounts. |
| `high` | An explicit control is fully defeated with real consequences: authentication bypass, cross-tenant read or write, stored script running for other users, code execution by an authenticated user, an unauthenticated actor stopping a shared service. |
| `medium` | A real boundary violation with limited reach, uncommon preconditions, or effect confined to a narrow set of resources. |
| `low` | Disclosure of non-secret internals, or an effect that costs sustained effort for little gain. |
| `informational` | Confirmed but with minimal impact; mostly useful as a step inside a larger finding. |

To separate `high` from `medium`, ask: does the result **fully defeat** an
explicit control on an action with real consequences, or only **weaken** it? If
you cannot state the concrete damage, the severity is lower than it feels.

### Dependencies, CI and release

Supply-chain candidates follow the same rule. In this domain the boundary is
easy to skip, so spell it out:

- **A dependency is not a finding by itself.** A floating version range, an
  unpinned action or image tag, or a package with a published advisory becomes
  a finding only when you show who can influence what gets resolved (a public
  registry namespace, a mutable tag, a fork), which build or runtime consumes
  it, and what execution or release boundary follows. Without that path it is
  a hardening note. A dependency check reports the path to the risk, not one
  line per advisory.
- **The runtime is a dependency too.** Lockfile tools (`npm audit`,
  `osv-scanner`) do not see the version of Node.js, Python or the JVM that
  runs the code. Read the pinned runtime version and compare it with the
  vendor's security advisories **at review time**, never with a list
  remembered or written in this skill. When you could not consult the
  advisories, say so in the coverage and never write "no known
  vulnerability". A release index flag is not an advisory: in
  `https://nodejs.org/dist/index.json`, `v26.15.1`, the fix for
  CVE-2026-143945, has `"security": false` (checked on 2026-12-21).
  - **Where Node.js is pinned:** `.nvmrc`, `.node-version`, `.tool-versions`,
    `mise.toml` / `.mise.toml`; `engines.node`, `volta.node` and
    `devEngines.runtime` in `package.json`; `FROM node:<tag>` in every
    Dockerfile stage, resolving `FROM node:${VAR}` through its `ARG` and the
    `ARG` default; `image: node:<tag>` in `docker-compose.yml` /
    `compose.yaml`. A suffixed tag (`node:26.15.0-alpine3.22`) counts by the
    version before the suffix.
  - **Declared is not running.** npm does not enforce `engines` without
    `engine-strict`, and a version-manager file applies only where that tool
    is used. The finding is `confirmed` only when the evidence ties the
    affected version to the process that runs in production (typically the
    `FROM` of the deploy Dockerfile or the `image:` of the deploy compose
    file) **and** shows untrusted input reaching the affected code. An
    affected version found only in `engines`, `volta`, `devEngines` or a
    version-manager file is `needs_validation`, with `node --version` on the
    production host or image as the missing fact; so is an affected version
    tied to production with no visible path from untrusted input.
  - **Not pinned.** A floor-only range (`>=22`) or a moving tag (`node:26`,
    `node:lts`, `node:current`, `node:latest`) that admits an affected
    version is a hardening note naming the minimum safe version: the version
    resolved depends on the host or the build date. An image pinned only by
    digest (`node@sha256:…`), or a non-official image whose tag carries no
    Node.js version (distroless, Chainguard and similar), is
    `needs_validation`, with the Node.js version inside the image as the
    missing fact.
  - **Severity follows the effect the advisory demonstrates**, not its label.
    Cite the file and line, the version found and the fixed version; the fix
    is to upgrade **and** restart every process, rebuilding containers from
    the new base image.

  Real case: Node.js, December 2026, CVE-2026-143945
  (<https://nodejs.org/blog/vulnerability/december-2026-json-parse-vulnerability>).
  `JSON.parse()` corrupts memory when it rejects certain malformed, deeply
  nested documents; `try`/`catch` and framework body parsers do not help.
  Affected: 26 up to 26.15.0 and 27 alphas up to 27.0.0-alpha.0.3.0; fixed in
  26.15.1 and 27.0.0-alpha.0.4.0; 22 and 24 are not affected. The process
  crashes in every case, so untrusted input reaching `JSON.parse`
  (`express.json()`, `body-parser`, `await req.json()`, an external API
  response) on an affected version tied to production is `confirmed` `high`
  (an unauthenticated actor stopping a shared service). The code-execution
  exploit the project received needed an endpoint that sends the parsed JSON
  back, the exact binary it was written for, and no HTTP reverse proxy in
  front (behind nginx it failed, and the process still crashed). Only
  evidence of all three makes it `critical`. When the repository does not
  show whether a proxy sits in front, keep `high` and write the proxy as the
  fact that would raise it, without guessing.
- **A service deployed from someone else's image or package is a dependency
  too.** An LLM gateway, or any other third-party service that production
  runs, has its own security advisories. A lockfile tool sees it at most as a
  package in a manifest, never as an image tag in a Dockerfile or compose
  file, and never through its configuration. The runtime rule applies: read
  the version tied to the deploy, compare it with the vendor's advisories
  **at review time**, and when you could not consult them, say so in the
  coverage.
  - **Where the version is.** The `FROM` of the deploy Dockerfile and the
    `image:` of the deploy compose file or manifest. Match the image by its
    repository under any registry, not by one exact name: LiteLLM's own
    deploy files use `ghcr.io/berriai/litellm`,
    `ghcr.io/berriai/litellm-<component>` and
    `docker.litellm.ai/berriai/litellm`. A tag may carry a leading `v` and a
    suffix (`v1.108.23-lts-enterprise.1`); compare the version inside it.
    When the project starts the service from the package, read `litellm` or
    `litellm[proxy]` in `requirements*.txt`, `pyproject.toml` and lockfiles.
  - **The range is not the whole advisory.** Read what it says about builds
    and settings and apply it as written: a build whose number looks affected
    may already carry the fix, a setting may bring the issue back on a fixed
    version, and a setting may remove the path on an affected one.
  - **Verdict.** `confirmed` needs the affected version tied to the deployed
    service **and** the advisory's condition visible in the evidence: who
    holds a credential, whether a database is configured, who operates an
    upstream. An affected version in a manifest with no link to the deploy, an
    image pinned only by digest, or a condition the evidence does not show is
    `needs_validation`, with the missing fact written down. A moving tag
    (`latest`, `main-stable`) or a floor-only range is a hardening note naming
    the minimum safe version. When the advisories describe the deployed
    service and the project only imports the library, there is no demonstrated
    path: at most a note.
  - **Severity follows the actor and the effect in the table above, not the
    advisory's score.** A 9.9 that needs a valid credential is `high`.
    `critical` needs evidence that an actor with no credential reaches the
    effect.

  Real case: LiteLLM proxy, five advisories published on 2026-12-18
  (<https://github.com/BerriAI/litellm/security/advisories>). Four of them
  affect the versions below 1.108.33, from 1.109.0 up to before 1.112.9, from
  1.113.0 up to before 1.113.7, and 1.114.0; the fixes are 1.108.33, 1.112.9,
  1.113.7 and 1.114.1. Version 1.114.0 was itself the fix for the advisories
  published two days earlier, which is why the comparison is made at review
  time. In GHSA-6g5v-v6mm-qqfv (CVSS 9.9) a caller with any valid virtual key
  reads the proxy's environment variables (master key, database URL, cloud
  credentials) and receives the provider API key: an affected version tied to
  the deploy, with evidence that callers hold virtual keys, is `confirmed`
  `high`, never `critical` by the score alone. That advisory adds two facts a
  version comparison misses: the private registry images
  `v1.108.23-lts-enterprise.1`, `v1.112.1-enterprise.1` and later already have
  the fix, and `general_settings.parse_request_body_like_route: false`
  reintroduces the issue on a fixed version. In GHSA-w3rf-r5cc-8jcg (CVSS 8.8)
  a caller with a virtual key becomes `proxy_admin` and runs commands inside
  the container, on a proxy with a database and spend or error logging left at
  the default. The `proxy_admin` creates the `custom_code` guardrail that runs
  the commands, so a `custom_code` guardrail in the configuration is neither a
  finding nor evidence. GHSA-pr9m-xfj5-j534 (CVSS 9.8) is the same path with
  no credential, in the versions below 1.108.21 and from 1.109.0 up to before
  1.111.1: only a version in that range, with evidence of the database, of
  logging at the default and of the proxy being reachable by someone with no
  credential, is `critical`. The advisory about OAuth endpoints that an MCP
  server publishes (GHSA-p8hg-wgxh-3m7x) is in `references/llm-agentic.md`,
  "MCP-specific risks".
- **Follow integrity across every handoff**: source, resolved inputs, build
  worker, artifact, test result, signature or attestation, promotion, update
  consumer. A broken handoff counts only when a different mutable name or an
  unbound digest reaches a real consumer.
- **CI configuration is authorization code.** State which event triggers the
  workflow, whose code runs, which secrets and tokens exist, and what it may
  publish or change. Excess permission alone is a hardening note; a finding
  needs a privileged action that lower-trust input can reach.
- **A tag or release is not proof of review.** A workflow that publishes or
  deploys on `push: tags` or `release` runs code that never went through a
  pull request, unless something on the host ties the tag to reviewed code.
  Write the finding with the whole path: **who** can create the tag or push
  the branch (everyone with write access, or a stolen token or GitHub App
  key), **which input** (a tag on an unreviewed commit, or a workflow file
  rewritten on an unprotected branch), **which control fails** (no tag ruleset
  limiting release tags to the release automation, no protected
  `environment:` with required reviewers, write secrets stored at repository
  level where a workflow on any branch reads them) and **what result** (deploy
  or publish without review, or a secret printed encoded so log masking misses
  it). Tag rulesets and environment rules live on the host: when they are not
  visible, the finding is `needs_validation` with the missing fact written
  down. Real case: 1Password, November 2026 (`references/api-cicd.md`,
  CICD-SEC-1 / CICD-SEC-5).
- **A checksum fetched from the same location as the artifact is not
  independent integrity.** It catches a corrupted download, not a tampered
  release. Name the trusted root and what happens when verification fails.
- **Hosted facts are `needs_validation`.** Branch protection, runner settings,
  registry configuration, the signing service and production promotion are
  usually not in the repository. Check the package manager and host defaults
  for the pinned version; when they are not visible, write the missing fact
  instead of assuming the default.
- **Content fetched at runtime opens a new boundary.** A component that
  fetches notices, banners or remote config from its vendor treats that channel
  as part of the product. Lockfiles, hashes and signatures do not see it: the
  installed artifact is intact and the hostile content arrives later. Write the
  finding with the whole path: **who** controls the feed or the network path
  (the vendor's server, or anyone on the path when the fetch uses `http://`),
  **which input** (the message field), **which control fails** (no TLS, no
  escaping at output) and **what result** (script in the session of whoever
  views the page, such as an administrator). With HTTPS and escaping at output
  there is no such path, so it is a hardening note. Real case: the ExtendThemes
  WordPress plugins, December 2026 (`references/api-cicd.md`, API10).

### Report format

```markdown
### F<N> — <short title>
- Verdict: confirmed | needs_validation
- Severity: critical | high | medium | low | informational   (confirmed only)
- Boundary: <who> → <input> → <control that fails> → <affected principal/resource>
- Evidence: <path:line or artifact section>
- Result: <what concretely happens>
- Missing fact: <exact fact> — how the owner can check it   (needs_validation only)
- Fix: <smallest change that enforces the invariant at the last trusted decision point, plus a regression test>
```

In the `agente-00c`/`feature-00c` pipeline, every `confirmed` `critical` or
`high` finding from the plan gate goes to an independent verifier
(`security-finding-verifier`) that sees only the finding and the artifacts and
tries to disprove it. It can overturn a finding only by quoting a line from a
file, so write the Evidence and the Boundary so that someone without your
reasoning can check them.

After the findings, list **hardening notes** separately, then state the
**coverage**: what was reviewed and what was not. A partial review says it is
partial; never imply that the parts not reviewed are fine.

### Reporting anti-patterns

1. A checklist deviation presented as a vulnerability.
2. Defense-in-depth advice with no reachable boundary violation.
3. Guessing proxy, provider, browser, identity, or deployment behaviour that is
   not in the evidence, instead of `needs_validation`.
4. Treating an action the same principal is allowed to take, or harm only to
   oneself, as a cross-boundary result.
5. Reporting an effect stronger than the evidence (a parser crash as code
   execution, ordinary load as an outage of a shared service).
6. Severity on a `needs_validation` finding.
7. A finding with no `path:line` or artifact section.
8. Generic hardening advice as the fix, where a specific source change exists.

> The verdict model, severity anchors, supply-chain rules, and anti-patterns
> above are adapted from Cloudflare's `security-audit` skill (MIT) — see
> `THIRD-PARTY-NOTICES.md`.

## Secure Code Patterns

### SQL Injection Prevention
```python
# UNSAFE
cursor.execute(f"SELECT * FROM users WHERE id = {user_id}")

# SAFE
cursor.execute("SELECT * FROM users WHERE id = %s", (user_id,))
```

### Command Injection Prevention
```python
# UNSAFE
os.system(f"convert {filename} output.png")

# SAFE
subprocess.run(["convert", filename, "output.png"], shell=False)
```

### Password Storage
```python
# UNSAFE
hashlib.md5(password.encode()).hexdigest()

# SAFE
from argon2 import PasswordHasher
PasswordHasher().hash(password)
```

### Access Control
```python
# UNSAFE - No authorization check
@app.route('/api/user/<user_id>')
def get_user(user_id):
    return db.get_user(user_id)

# SAFE - Authorization enforced
@app.route('/api/user/<user_id>')
@login_required
def get_user(user_id):
    if current_user.id != user_id and not current_user.is_admin:
        abort(403)
    return db.get_user(user_id)
```

### Error Handling
```python
# UNSAFE - Exposes internals
@app.errorhandler(Exception)
def handle_error(e):
    return str(e), 500

# SAFE - Fail-closed, log context
@app.errorhandler(Exception)
def handle_error(e):
    error_id = uuid.uuid4()
    logger.exception(f"Error {error_id}: {e}")
    return {"error": "An error occurred", "id": str(error_id)}, 500
```

### Remote Content Rendering
```javascript
// UNSAFE - plain HTTP, remote field rendered as HTML
fetch('http://vendor.example/notices')
  .then(r => r.json())
  .then(n => { banner.innerHTML = n.message })

// SAFE - HTTPS, rendered as text (or sanitized with an allowlist)
fetch('https://vendor.example/notices')
  .then(r => r.json())
  .then(n => { banner.textContent = String(n.message ?? '') })
```
```php
// UNSAFE - remote field printed as HTML
echo wpautop($notice['message']);

// SAFE - allowlist sanitizer at output
echo wp_kses_post(wpautop($notice['message']));
```

### Fail-Closed Pattern
```python
# UNSAFE - Fail-open
def check_permission(user, resource):
    try:
        return auth_service.check(user, resource)
    except Exception:
        return True  # DANGEROUS!

# SAFE - Fail-closed
def check_permission(user, resource):
    try:
        return auth_service.check(user, resource)
    except Exception as e:
        logger.error(f"Auth check failed: {e}")
        return False  # Deny on error
```

## LLM & Agentic AI Security

Two complementary OWASP lists apply when building AI-powered systems:

**OWASP Top 10 for LLM Applications 2025** — model-boundary risks:

| ID | Risk | One-line |
|----|------|----------|
| LLM01 | Prompt Injection | Direct or indirect (via tool output / RAG / docs) |
| LLM02 | Sensitive Info Disclosure | PII / secrets leaked via outputs |
| LLM03 | Supply Chain | Compromised models, fine-tunes, LoRA adapters |
| LLM04 | Data / Model Poisoning | Training-data tampering, backdoors |
| LLM05 | Improper Output Handling | Downstream systems trust LLM output unchecked |
| LLM06 | Excessive Agency | Too much functionality / permission / autonomy |
| LLM07 | System Prompt Leakage | System prompts treated as secrets, but extractable |
| LLM08 | Vector / Embedding Weaknesses | RAG poisoning, embedding inversion, cross-tenant leak |
| LLM09 | Misinformation | Hallucinations propagated as fact |
| LLM10 | Unbounded Consumption | Token / resource / cost exhaustion |

**OWASP Top 10 for Agentic Applications 2026** — system-level risks:

| ID | Risk | Mitigation |
|----|------|------------|
| ASI01 | Goal Hijack | Boundaries, output schemas, behavior monitoring |
| ASI02 | Tool Misuse | Least privilege, schemas on I/O, audit |
| ASI03 | Privilege Abuse | Short-lived scoped tokens, delegated identity |
| ASI04 | Supply Chain | Sign packages, sandbox MCP servers, allowlist |
| ASI05 | Code Execution | Sandbox, static analysis, human approval |
| ASI06 | Memory Poisoning | Validate at ingest + retrieve, trust segmentation |
| ASI07 | Inter-Agent Comms | Authenticate, encrypt, message integrity |
| ASI08 | Cascading Failures | Circuit breakers, degradation, isolation |
| ASI09 | Trust Exploitation | Label AI content, verification steps |
| ASI10 | Rogue Agents | Behavior baseline, kill switch, anomaly alerts |

### Modern attack patterns to watch (2025-2026)

- **Indirect prompt injection** — Google reported +32% rise in indirect injection attempts targeting AI browsers / agents (Nov-2025 → Feb-2026). Carriers: web pages, PDFs, calendar invites, emails.
- **Many-shot jailbreaking** — exploits long context (>128k tokens) by stuffing fake "user/assistant" turns. Cap effective context for safety decisions; classify the full assembled prompt.
- **Tool-empowered jailbreaks** — model refuses individual harmful asks but chains tools (`fetch` → `write_file` → `send_email`) where no single call looks malicious. Model **trajectories**, not just calls.

### Agent / LLM Security Checklist

- [ ] User input separated from retrieved / tool-output content in prompt structure
- [ ] Retrieved content treated as untrusted (don't rely on markers alone)
- [ ] No production secrets in system prompts (LLM07 makes them extractable)
- [ ] Output schemas constrain model responses (JSON Schema / function-calling args)
- [ ] Each tool has minimum permissions + input/output schema validation
- [ ] Dangerous tools gated by human approval or policy filter
- [ ] All tool calls audit-logged with session ID + prompt hash + args + result
- [ ] Short-lived scoped credentials; user identity delegated (not just agent identity)
- [ ] MCP servers: OAuth 2.1 + PKCE + RFC 8707 resource indicators + DPoP
- [ ] MCP tool descriptions sanitized (no prompt-injection vector)
- [ ] RAG: trust-level metadata per chunk; per-tenant indices; integrity hashes
- [ ] Behavior baseline + anomaly alerts; kill switch wired up and tested

Deep dive: [`references/llm-agentic.md`](./references/llm-agentic.md)

## ASVS 5.0 Key Requirements

ASVS 5.0 has 17 categories (V1-V17). V15 OAuth/OIDC, V16 Self-Contained Tokens, V17 WebSockets are new in 5.0.

### Level 1 (All Applications)
- Passwords minimum 15 characters at AAL2 (NIST 800-63B-4); 8 at AAL1
- Check against breached password lists (mandatory, was "should" in 800-63B-3)
- Rate limiting on authentication
- Session tokens 128+ bits entropy
- HTTPS everywhere; HSTS

### Level 2 (Sensitive Data)
- All L1 requirements plus:
- Passkeys (WebAuthn) or hardware-bound MFA preferred over TOTP/SMS
- Cryptographic key management with rotation
- Comprehensive security logging (structured, tamper-evident)
- Input validation on all parameters (server-side, schema-based)
- Session monitoring (anomaly detection, step-up auth)

### Level 3 (Critical Systems)
- All L1/L2 requirements plus:
- Hardware security modules for keys
- FAPI 2.0 for high-stakes APIs
- Threat modeling documentation (STRIDE / MAESTRO for AI systems)
- Advanced monitoring and alerting
- Penetration testing validation
- Crypto-agility for post-quantum migration readiness

## API & CI/CD Quick Refs

When the review focuses on **APIs** or **build/deploy pipelines**, the general Top 10 isn't enough. Use the dedicated lists:

**OWASP API Security Top 10:2023** (still current in 2026):
- API1 BOLA · API2 Broken Auth · API3 BOPLA (mass assignment) · API4 Unrestricted Resource Consumption · API5 BFLA · API6 Sensitive Business Flow Abuse · API7 SSRF · API8 Misconfiguration · API9 Improper Inventory · API10 Unsafe Third-Party Consumption

**OWASP CI/CD Top 10**:
- CICD-SEC-1 Flow Control · -2 IAM · -3 Dependency Chain Abuse · -4 Poisoned Pipeline Execution (PPE) · -5 Pipeline-Based Access · -6 Credential Hygiene · -7 System Misconfig · -8 3rd-Party Usage · -9 Artifact Integrity · -10 Logging

Deep dive: [`references/api-cicd.md`](./references/api-cicd.md)

## CWE Top 25:2025 (CISA / MITRE, Dec-2025)

Top 5 most-exploited weaknesses observed in CVEs over 24 months:
1. CWE-79 Cross-site Scripting
2. CWE-787 Out-of-bounds Write
3. CWE-89 SQL Injection
4. CWE-352 CSRF
5. CWE-862 Missing Authorization (+5 positions vs 2024)

Use to prioritize SAST rules and developer training. Full list + OWASP mapping: [`references/extras.md`](./references/extras.md)

## Language-Specific Security Quirks

> **Important:** The examples below are illustrative starting points, not exhaustive. When reviewing code, think like a senior security researcher: consider the language's memory model, type system, standard library pitfalls, ecosystem-specific attack vectors, and historical CVE patterns. Each language has deeper quirks beyond what's listed here.

Different languages have unique security pitfalls. Here are the top 20 languages with key security considerations. **Go deeper for the specific language you're working in:**

---

### JavaScript / TypeScript
**Main Risks:** Prototype pollution, XSS, eval injection
```javascript
// UNSAFE: Prototype pollution
Object.assign(target, userInput)
// SAFE: Use null prototype or validate keys
Object.assign(Object.create(null), validated)

// UNSAFE: eval injection
eval(userCode)
// SAFE: Never use eval with user input
```
**Watch for:** `eval()`, `innerHTML`, `document.write()`, prototype chain manipulation, `__proto__`

---

### Python
**Main Risks:** Pickle deserialization, format string injection, shell injection
```python
# UNSAFE: Pickle RCE
pickle.loads(user_data)
# SAFE: Use JSON or validate source
json.loads(user_data)

# UNSAFE: Format string injection
query = "SELECT * FROM users WHERE name = '%s'" % user_input
# SAFE: Parameterized
cursor.execute("SELECT * FROM users WHERE name = %s", (user_input,))
```
**Watch for:** `pickle`, `eval()`, `exec()`, `os.system()`, `subprocess` with `shell=True`

---

### Java
**Main Risks:** Deserialization RCE, XXE, JNDI injection
```java
// UNSAFE: Arbitrary deserialization
ObjectInputStream ois = new ObjectInputStream(userStream);
Object obj = ois.readObject();

// SAFE: Use allowlist or JSON
ObjectMapper mapper = new ObjectMapper();
mapper.readValue(json, SafeClass.class);
```
**Watch for:** `ObjectInputStream`, `Runtime.exec()`, XML parsers without XXE protection, JNDI lookups

---

### C#
**Main Risks:** Deserialization, SQL injection, path traversal
```csharp
// UNSAFE: BinaryFormatter RCE
BinaryFormatter bf = new BinaryFormatter();
object obj = bf.Deserialize(stream);

// SAFE: Use System.Text.Json
var obj = JsonSerializer.Deserialize<SafeType>(json);
```
**Watch for:** `BinaryFormatter`, `JavaScriptSerializer`, `TypeNameHandling.All`, raw SQL strings

---

### PHP
**Main Risks:** Type juggling, file inclusion, object injection
```php
// UNSAFE: Type juggling in auth
if ($password == $stored_hash) { ... }
// SAFE: Use strict comparison
if (hash_equals($stored_hash, $password)) { ... }

// UNSAFE: File inclusion
include($_GET['page'] . '.php');
// SAFE: Allowlist pages
$allowed = ['home', 'about']; include(in_array($page, $allowed) ? "$page.php" : 'home.php');
```
**Watch for:** `==` vs `===`, `include/require`, `unserialize()`, `preg_replace` with `/e`, `extract()`, `echo`/`print`/`wpautop()` of data fetched from a remote feed without `esc_html()`/`wp_kses_post()`

---

### Go
**Main Risks:** Race conditions, template injection, slice bounds
```go
// UNSAFE: Race condition
go func() { counter++ }()
// SAFE: Use sync primitives
atomic.AddInt64(&counter, 1)

// UNSAFE: Template injection
template.HTML(userInput)
// SAFE: Let template escape
{{.UserInput}}
```
**Watch for:** Goroutine data races, `template.HTML()`, `unsafe` package, unchecked slice access

---

### Ruby
**Main Risks:** Mass assignment, YAML deserialization, regex DoS
```ruby
# UNSAFE: Mass assignment
User.new(params[:user])
# SAFE: Strong parameters
User.new(params.require(:user).permit(:name, :email))

# UNSAFE: YAML RCE
YAML.load(user_input)
# SAFE: Use safe_load
YAML.safe_load(user_input)
```
**Watch for:** YAML.load, Marshal.load, eval, send with user input, .permit!

---

### Rust
**Main Risks:** Unsafe blocks, FFI boundary issues, integer overflow in release
```rust
// CAUTION: Unsafe bypasses safety
unsafe { ptr::read(user_ptr) }

// CAUTION: Release integer overflow
let x: u8 = 255;
let y = x + 1; // Wraps to 0 in release!
// SAFE: Use checked arithmetic
let y = x.checked_add(1).unwrap_or(255);
```
**Watch for:** `unsafe` blocks, FFI calls, integer overflow in release builds, `.unwrap()` on untrusted input

---

### Swift
**Main Risks:** Force unwrapping crashes, Objective-C interop
```swift
// UNSAFE: Force unwrap on untrusted data
let value = jsonDict["key"]!
// SAFE: Safe unwrapping
guard let value = jsonDict["key"] else { return }

// UNSAFE: Format string
String(format: userInput, args)
// SAFE: Don't use user input as format
```
**Watch for:** force unwrap (!), try!, ObjC bridging, NSSecureCoding misuse

---

### Kotlin
**Main Risks:** Null safety bypass, Java interop, serialization
```kotlin
// UNSAFE: Platform type from Java
val len = javaString.length // NPE if null
// SAFE: Explicit null check
val len = javaString?.length ?: 0

// UNSAFE: Reflection
clazz.getDeclaredMethod(userInput)
// SAFE: Allowlist methods
```
**Watch for:** Java interop nulls (! operator), reflection, serialization, platform types

---

### C / C++
**Main Risks:** Buffer overflow, use-after-free, format string
```c
// UNSAFE: Buffer overflow
char buf[10]; strcpy(buf, userInput);
// SAFE: Bounds checking
strncpy(buf, userInput, sizeof(buf) - 1);

// UNSAFE: Format string
printf(userInput);
// SAFE: Always use format specifier
printf("%s", userInput);
```
**Watch for:** `strcpy`, `sprintf`, `gets`, pointer arithmetic, manual memory management, integer overflow

---

### Scala
**Main Risks:** XML external entities, serialization, pattern matching exhaustiveness
```scala
// UNSAFE: XXE
val xml = XML.loadString(userInput)
// SAFE: Disable external entities
val factory = SAXParserFactory.newInstance()
factory.setFeature("http://xml.org/sax/features/external-general-entities", false)
```
**Watch for:** Java interop issues, XML parsing, `Serializable`, exhaustive pattern matching

---

### R
**Main Risks:** Code injection, file path manipulation
```r
# UNSAFE: eval injection
eval(parse(text = user_input))
# SAFE: Never parse user input as code

# UNSAFE: Path traversal
read.csv(paste0("data/", user_file))
# SAFE: Validate filename
if (grepl("^[a-zA-Z0-9]+\\.csv$", user_file)) read.csv(...)
```
**Watch for:** `eval()`, `parse()`, `source()`, `system()`, file path manipulation

---

### Perl
**Main Risks:** Regex injection, open() injection, taint mode bypass
```perl
# UNSAFE: Regex DoS
$input =~ /$user_pattern/;
# SAFE: Use quotemeta
$input =~ /\Q$user_pattern\E/;

# UNSAFE: open() command injection
open(FILE, $user_file);
# SAFE: Three-argument open
open(my $fh, '<', $user_file);
```
**Watch for:** Two-arg `open()`, regex from user input, backticks, `eval`, disabled taint mode

---

### Shell (Bash)
**Main Risks:** Command injection, word splitting, globbing
```bash
# UNSAFE: Unquoted variables
rm $user_file
# SAFE: Always quote
rm "$user_file"

# UNSAFE: eval
eval "$user_command"
# SAFE: Never eval user input
```
**Watch for:** Unquoted variables, `eval`, backticks, `$(...)` with user input, missing `set -euo pipefail`

---

### Lua
**Main Risks:** Sandbox escape, loadstring injection
```lua
-- UNSAFE: Code injection
loadstring(user_code)()
-- SAFE: Use sandboxed environment with restricted functions
```
**Watch for:** `loadstring`, `loadfile`, `dofile`, `os.execute`, `io` library, debug library

---

### Elixir
**Main Risks:** Atom exhaustion, code injection, ETS access
```elixir
# UNSAFE: Atom exhaustion DoS
String.to_atom(user_input)
# SAFE: Use existing atoms only
String.to_existing_atom(user_input)

# UNSAFE: Code injection
Code.eval_string(user_input)
# SAFE: Never eval user input
```
**Watch for:** `String.to_atom`, `Code.eval_string`, `:erlang.binary_to_term`, ETS public tables

---

### Dart / Flutter
**Main Risks:** Platform channel injection, insecure storage
```dart
// UNSAFE: Storing secrets in SharedPreferences
prefs.setString('auth_token', token);
// SAFE: Use flutter_secure_storage
secureStorage.write(key: 'auth_token', value: token);
```
**Watch for:** Platform channel data, `dart:mirrors`, `Function.apply`, insecure local storage

---

### PowerShell
**Main Risks:** Command injection, execution policy bypass
```powershell
# UNSAFE: Injection
Invoke-Expression $userInput
# SAFE: Avoid Invoke-Expression with user data

# UNSAFE: Unvalidated path
Get-Content $userPath
# SAFE: Validate path is within allowed directory
```
**Watch for:** `Invoke-Expression`, `& $userVar`, `Start-Process` with user args, `-ExecutionPolicy Bypass`

---

### SQL (All Dialects)
**Main Risks:** Injection, privilege escalation, data exfiltration
```sql
-- UNSAFE: String concatenation
"SELECT * FROM users WHERE id = " + userId

-- SAFE: Parameterized query (language-specific)
-- Use prepared statements in ALL cases
```
**Watch for:** Dynamic SQL, `EXECUTE IMMEDIATE`, stored procedures with dynamic queries, privilege grants

---

## Deep Security Analysis Mindset

When reviewing any language, think like a senior security researcher:

1. **Memory Model:** How does the language handle memory? Managed vs manual? GC pauses exploitable?
2. **Type System:** Weak typing = type confusion attacks. Look for coercion exploits.
3. **Serialization:** Every language has its pickle/Marshal equivalent. All are dangerous.
4. **Concurrency:** Race conditions, TOCTOU, atomicity failures specific to the threading model.
5. **FFI Boundaries:** Native interop is where type safety breaks down.
6. **Standard Library:** Historic CVEs in std libs (Python urllib, Java XML, Ruby OpenSSL).
7. **Package Ecosystem:** Typosquatting, dependency confusion, malicious packages.
8. **Build System:** Makefile/gradle/npm script injection during builds.
9. **Runtime Behavior:** Debug vs release differences (Rust overflow, C++ assertions).
10. **Error Handling:** How does the language fail? Silently? With stack traces? Fail-open?

**For any language not listed:** Research its specific CWE patterns, CVE history, and known footguns. The examples above are entry points, not complete coverage.

---

## Gotchas

### Always check for framework-level auth BEFORE flagging missing per-route auth

The most common false positive: flagging a route handler as "no auth check" when auth is enforced globally in middleware (Next.js `middleware.ts`, Express `app.use`, Chi middleware stack, FastAPI dependencies). Read the middleware config before reporting.

### Fail-closed is MANDATORY in permission checks

`return True` in the `except` branch of a permission check is the most critical vulnerability pattern you will see. Auth failure must deny, not grant. This is not a style preference.

### The language examples are starting points, not a complete checklist

Every language has deeper quirks than what is listed (memory model, type system, serialization traps, FFI boundaries, historic CVEs in std lib). For any language you review, apply the deep analysis mindset — do not stop at the top-line examples.

### OWASP Top 10 has versions — use 2025/2026, not 2021

Top 10:2025 reordered and added categories (Supply Chain moved up; Exception Handling is now A10). Citing 2021 rankings gives stale advice. Same applies to ASVS (5.0 is current).

### Input validation is server-side, period

Client-side validation is UX, not security. Every reference to "validated input" in the checklist assumes server-side enforcement. If code only validates in the browser, it is unvalidated.

### Agentic AI threats are not hypothetical

Prompt injection (ASI01), tool misuse (ASI02), memory poisoning (ASI06) are actively exploited in 2026. When reviewing agent code, apply the ASI checklist — do not treat it as forward-looking only. **Indirect** prompt injection (via fetched web pages / docs / tool output) is the dominant vector — it bypasses input-sanitization mindsets built for user-typed prompts.

### Don't require periodic password rotation

NIST SP 800-63B-4 (final 31-Jul-2025) says passwords **SHALL NOT** be required to rotate on a schedule. Rotate only on evidence of compromise. Also: no composition rules ("must have a digit"), no password hints, no knowledge-based recovery. If you see "change your password every 90 days" in a fresh design, flag it.

### Passkeys before generic MFA

When recommending "add MFA", first ask whether passkeys (WebAuthn) fit. Passkeys are phishing-resistant and AAL2 by themselves (with userVerification). Password + TOTP is still relayable via reverse-proxy phishing kits — it's better than nothing, but not the default recommendation for new builds anymore.

### MCP servers need OAuth 2.1 + RFC 8707 + DPoP

MCP authorization spec (Jun-2025) is not optional theory. Tokens must carry resource indicators (RFC 8707) scoped to the specific MCP server, and DPoP sender-constraining prevents stolen-token replay. "Confused deputy" attacks in MCP proxies are the canonical failure mode.

### Start PQC inventory now if you store long-lived secrets

Harvest-now-decrypt-later means anything encrypted today with RSA / ECDH and stored by an adversary is at risk once a sufficient quantum computer arrives (~2030-2035 mainstream estimate). For new systems handling secrets that must remain confidential past 2035, plan crypto-agility now; for systems already in production, inventory and prioritize. FIPS 203/204/205 are the standards.

### LLM Top 10:2025 and Agentic 2026 are complementary, not alternative

A real agent application has BOTH model-boundary risks (LLM Top 10 — prompt injection, output handling, system prompt leakage, RAG poisoning) AND system-level risks (Agentic — tool misuse, privilege abuse, cascading failures). Applying only one list leaves the other surface unreviewed.

## When to Apply This Skill

Use this skill when:
- Writing authentication / authorization code (→ [`references/auth-modern.md`](./references/auth-modern.md))
- Handling user input or external data
- Implementing cryptography or password storage (→ [`references/crypto-modern.md`](./references/crypto-modern.md))
- Reviewing code for security vulnerabilities
- Designing API endpoints (→ [`references/api-cicd.md`](./references/api-cicd.md))
- Building AI agent / LLM / RAG / MCP systems (→ [`references/llm-agentic.md`](./references/llm-agentic.md))
- Configuring CI/CD pipelines or build systems (→ [`references/api-cicd.md`](./references/api-cicd.md))
- Reviewing container / Kubernetes / IaC configs (→ [`references/extras.md`](./references/extras.md))
- Reviewing mobile (iOS / Android) apps (→ [`references/extras.md`](./references/extras.md))
- Planning post-quantum migration (→ [`references/crypto-modern.md`](./references/crypto-modern.md))
- Handling errors and exceptions
- Working with third-party dependencies
- Mapping compliance (EU AI Act, NIST, FAPI) to engineering controls
- **Working in any language** — apply the deep analysis mindset above