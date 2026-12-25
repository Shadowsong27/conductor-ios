# Tasks: scaffold-ios-foundation

<!-- opsx:tdd-header:begin -->
## Test rule for this change

A test case (TC) in this file names a behaviour that must hold. It is not a request for a new test function.

1. Before you write a test, find the tests that already drive the same code. Extend one, or add a parametrize row.
2. Write a new test function only for a behaviour that no existing test fails on.
3. See each new test fail without your change. A test that passes before the change proves nothing.
4. Cover every TC: with a new test, with an extended test, or with a note under the task, `covered by <test name>`.
5. State two numbers in the pull request: new unit test functions and added source lines. Above 5 new tests and above 1 test for each 10 added source lines, state the reason.
6. A task on a Makefile, a prompt, a document, a preset or a migration gets no unit test. Its proof is the command in its Validation line, run and quoted in the pull request.

The `testing` context has the full rules. It wins over any other test instruction in this file.
<!-- opsx:tdd-header:end -->

<!-- opsx:repos-table:begin -->
## Repositories & Branches

| Repo | Path | Branch | Role |
|------|------|--------|------|
| `conductor-ios` | `the prepared workspace` | `the branch the build run prepares` | Code changes — package, app, CI and scripts |
| `agentic-conductor` | `read-only sibling checkout` | `main` | Not involved — source of the wire contract only |
<!-- opsx:repos-table:end -->


## 1. Core package models

<!-- opsx:phase-summary:1:begin -->
**Goal**: Give every later wave one typed view of the server data.
**Input**: Empty repo
**Output**: Package with models, frames and sorter
**Validation**: Linux package tests pass
<!-- opsx:phase-summary:1:end -->


- [x] 1.1 Create `Packages/ConductorCore/Package.swift` (tools 6.0, `.iOS(.v17)`, `.macOS(.v14)`, no dependencies) and the root `.gitignore` (`*.xcodeproj`, `Config/LocalSigning.xcconfig`, `build/`, `.build/`, `DerivedData/`, `.DS_Store`) (D3)
- [x] 1.2 Add `ConductorJSON` (shared coder with the tolerant timestamp parser), `AuthStatus`, `MobileSummary` with its five nested types, the session enums, `TerminalRecord`, `ExternalTerminal` and `TerminalCreateRequest` (D4)
<!-- opsx:tdd:1.2:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ModelDecodingTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: decode a full mobile summary, a terminal list and an external list fixture → every field has the fixture value, and null optional fields are nil
    - TC2: decode timestamps ending in Z and +00:00, with 0, 1 and 6 fraction digits → the same instant to within 1 ms; text that is not a date → a decoding error
    - TC3: decode a terminal row with an unknown key, an unknown preset, an unknown attention reason and an unknown agent state → the row decodes; the preset and reason keep their raw text, and the agent state is unknown
    - TC4: decode a terminal row without its id → a decoding error
    - TC5: encode a create request with only a preset, and one with every field → JSON with only the set keys, in snake_case
<!-- opsx:tdd:1.2:end -->
  - covered by ModelDecodingTests.testDecodesFullMobileSummaryTerminalListAndExternalList (TC1), ModelDecodingTests.testDecodesTolerantTimestampsAndRejectsNonDates (TC2), ModelDecodingTests.testDecodesUnknownKeysPresetsReasonsAndAgentState (TC3), ModelDecodingTests.testThrowsWhenTerminalRowMissesID (TC4), ModelDecodingTests.testEncodesTerminalCreateRequestWithOnlySetSnakeCaseKeys (TC5)
- [x] 1.3 Add `TerminalControlFrame` with all nine frame types (D5)
<!-- opsx:tdd:1.3:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter TerminalControlFrameTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: encode then decode each of the nine frames → an equal frame, and the JSON has exactly the keys that V1_SPEC.md lists
    - TC2: decode an unknown type, a missing type and a resize without rows → a typed error for each
    - TC3: decode a closed frame with a new reason → a closed frame that keeps the raw reason
<!-- opsx:tdd:1.3:end -->
  - covered by TerminalControlFrameTests.testEncodesAndDecodesAllNineFramesWithExactKeys (TC1), TerminalControlFrameTests.testThrowsTypedErrorsForInvalidFrames (TC2), TerminalControlFrameTests.testDecodesClosedFrameWithUnknownReasonRawValue (TC3)
- [x] 1.4 Add `InboxSession` and `SessionInboxSorter` (D11)
<!-- opsx:tdd:1.4:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter SessionInboxSorterTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: sort mixed Conductor and external sessions in every state, with one exited session marked needs_you → needs_you, working, idle, shell, unknown, exited
    - TC2: sort sessions of equal rank with different, missing and equal activity times → newest first, created_at used when activity is missing, id order on a full tie, and the same result for a reversed input
<!-- opsx:tdd:1.4:end -->

  - covered by SessionInboxSorterTests.testSortsMixedSessionsByAttentionRankWithExitedLast (TC1), SessionInboxSorterTests.testSortsEqualRankByNewestActivityThenIDAndIsStableWhenReversed (TC2)
## 2. Core package networking and pairing

<!-- opsx:phase-summary:2:begin -->
**Goal**: Reach the server safely, and pair without leaking the token.
**Input**: Phase 1 models
**Output**: API client, errors, credential store protocol, pairing check
**Validation**: Linux package tests pass
<!-- opsx:phase-summary:2:end -->


- [x] 2.1 Add `ServerURL` parsing, HTTPS only (D8)
<!-- opsx:tdd:2.1:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ServerURLTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: parse a host without a scheme, an https URL with spaces around it, one with a port, and one with a path and query → an https origin with only host and port
    - TC2: parse an http URL, an empty text, a URL without a host and a URL with user info → the invalid URL error
<!-- opsx:tdd:2.1:end -->
  - covered by ServerURLTests.testParsesHTTPSOriginsKeepingOnlyHostAndPort (TC1), ServerURLTests.testRejectsNonHTTPSMalformedAndUserInfoURLs (TC2)
- [x] 2.2 Add `HTTPTransport`, its `URLSession` implementation, `ConductorAPIError` and `ConductorAPIClient` with the seven endpoints (D6, D7)
<!-- opsx:tdd:2.2:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter ConductorAPIClientTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: call each of the seven endpoints on a stub transport → the recorded request has the documented method, path, Bearer header and both actor headers, and the call returns the decoded answer
    - TC2: call with an empty token → the recorded request has no Authorization header
    - TC3: stop a terminal whose id holds a slash and a space → the recorded path has one percent-encoded segment
    - TC4: answer 401, 429 with Retry-After, and 409, 422 and 502 in the four error body shapes → the matching error case with its code, message and retry time
    - TC5: answer 302, 200 with HTML, and 200 with JSON of the wrong shape → unexpectedResponse, unexpectedResponse and decoding
    - TC6: the transport fails with no connection, and with a cancellation → a transport error, and a CancellationError
<!-- opsx:tdd:2.2:end -->
  - covered by ConductorAPIClientTests.testEachEndpointSendsDocumentedRequestAndDecodesAnswer (TC1), ConductorAPIClientTests.testEmptyTokenOmitsAuthorizationHeader (TC2), ConductorAPIClientTests.testStopTerminalEncodesIDAsSinglePathSegment (TC3), ConductorAPIClientTests.testMapsAuthRateLimitValidationAndServerErrorBodies (TC4), ConductorAPIClientTests.testReportUnexpectedResponseAndDecodingShapeMismatch (TC5), ConductorAPIClientTests.testMapsTransportFailuresAndCancellation (TC6)
- [x] 2.3 Add `ServerCredentials` with a hidden token, the `CredentialStore` protocol and `InMemoryCredentialStore` (D10)
<!-- opsx:tdd:2.3:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter PairingVerifierTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: print and debug-print credentials → text that holds the URL and not the token
<!-- opsx:tdd:2.3:end -->
  - covered by PairingVerifierTests.testCredentialsDescriptionHidesToken (TC1)
- [x] 2.4 Add `PairingVerifier`, including the rule for reusing a stored token (D9)
<!-- opsx:tdd:2.4:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build --filter PairingVerifierTests
  - **Expected Output**: All tests pass
  - **Validation**: Exit code 0
  - **Test Cases (behaviours to cover):**
    - TC1: verify with both answers good → a connected result with the summary, and the store holds the new credentials
    - TC2: verify with authenticated false → tokenRejected, only the status request was recorded, and the store keeps its old credentials
    - TC3: status passes and the summary fails → the summary error, and the store keeps its old credentials
    - TC4: verify with an empty token on a server without auth → a connected result
    - TC5: a blank token field with the stored origin, and with a different origin → the stored token is used, and no token is used
<!-- opsx:tdd:2.4:end -->

  - covered by PairingVerifierTests.testVerifyBothGoodStoresCredentialsAndReturnsSummary (TC1), PairingVerifierTests.testTokenRejectedDoesNotCallSummaryOrReplaceStoredCredentials (TC2), PairingVerifierTests.testSummaryFailureKeepsOldCredentials (TC3), PairingVerifierTests.testEmptyTokenIsAcceptedWhenServerDoesNotRequireAuth (TC4), PairingVerifierTests.testBlankTokenReusesStoredTokenOnlyForSameOrigin (TC5), PairingVerifierTests.testVerifyDoesNotSaveCredentialsWhenCancelled
## 3. App shell

<!-- opsx:phase-summary:3:begin -->
**Goal**: Give the operator an app that pairs and shows live counts.
**Input**: Phases 1 and 2
**Output**: XcodeGen project and SwiftUI app
**Validation**: Unsigned simulator build is green in CI
<!-- opsx:phase-summary:3:end -->


- [x] 3.1 Add `project.yml` (app target `ConductorMobile`, iOS 17, shared scheme, generated Info.plist, dark only, local `ConductorCore`, SwiftTerm `exactVersion: 1.21.0`), `Config/Base.xcconfig` and `Config/LocalSigning.xcconfig.example` (D1, D3, D12)
<!-- opsx:tdd:3.1:begin -->
  - **Input**: On macOS CI: xcodegen generate && xcodebuild build -project ConductorMobile.xcodeproj -scheme ConductorMobile -destination "generic/platform=iOS Simulator" -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO
  - **Expected Output**: BUILD SUCCEEDED, with SwiftTerm resolved at 1.21.0
  - **Validation**: CI step is green, and git ls-files lists no .xcodeproj
<!-- opsx:tdd:3.1:end -->
- [x] 3.2 Add `App/KeychainCredentialStore.swift` (D10)
- [x] 3.3 Add the theme tokens in `App/Theme.swift` (D14)
- [x] 3.4 Add `ConductorMobileApp`, the observable app session that loads credentials and refreshes the summary, and the four-tab shell with unpaired, paired and failed-refresh states (D15)
- [x] 3.5 Add the pairing and settings sheet with every state in the D16 table
<!-- opsx:tdd:3.5:begin -->
  - **Input**: Read the sheet beside the D16 table in design.md
  - **Expected Output**: Each D16 state has a branch in the view
  - **Validation**: Simulator build is green; listed under UI evidence in the pull request
<!-- opsx:tdd:3.5:end -->

## 4. CI and sideload

<!-- opsx:phase-summary:4:begin -->
**Goal**: Prove each change on macOS and make one-command installs.
**Input**: Phase 3 project
**Output**: Workflow, script and README
**Validation**: CI job is green, including the sideload step
<!-- opsx:phase-summary:4:end -->


- [x] 4.1 Add `scripts/build-sideload.sh`: default mode writes `build/ConductorMobile-unsigned.ipa`; `--signed` needs a development team, writes a signed `.ipa`, and installs it when `DEVICE_ID` is set; a missing tool or team stops with a clear message (D2, D12)
<!-- opsx:tdd:4.1:begin -->
  - **Input**: bash -n scripts/build-sideload.sh on Linux; ./scripts/build-sideload.sh on macOS CI
  - **Expected Output**: build/ConductorMobile-unsigned.ipa with Payload/ConductorMobile.app inside
  - **Validation**: unzip -l lists the app; --signed without a team exits non-zero and names DEVELOPMENT_TEAM
<!-- opsx:tdd:4.1:end -->
- [x] 4.2 Add `.github/workflows/ci.yml` on `macos-15` for pull requests and pushes to `main`: Xcode 16.4, `contents: read`, package tests, XcodeGen, unsigned simulator build with `-skipPackagePluginValidation`, then the unsigned sideload script (D1, D2, D13, R2)
<!-- opsx:tdd:4.2:begin -->
  - **Input**: gh pr checks <pull request number>
  - **Expected Output**: The macos-15 job passes
  - **Validation**: Package tests, simulator build and sideload steps are all green
<!-- opsx:tdd:4.2:end -->
- [x] 4.3 Update `README.md`: setup, Linux and macOS test commands, signing file, sideload commands, HTTPS-only pairing, and the notes from R3 and R4

## 5. Verification

<!-- opsx:phase-summary:5:begin -->
**Goal**: Show that the whole change works and matches the design.
**Input**: Phases 1 to 4
**Output**: Test results and UI evidence in the pull request
**Validation**: All checks green; UI evidence section present
<!-- opsx:phase-summary:5:end -->


- [x] 5.1 Run the package tests on Linux with the command in the Tests section of `design.md`, and get the macOS CI job green on the pull request
<!-- opsx:tdd:5.1:begin -->
  - **Input**: docker run --rm -v "$PWD":/w:ro -w /w swift:6.1 swift test --package-path Packages/ConductorCore --scratch-path /tmp/build
  - **Expected Output**: All tests pass, and the macOS job is green
  - **Validation**: Quote the Linux summary line and the CI run link in the pull request
<!-- opsx:tdd:5.1:end -->
  - covered by Linux `Executed 32 tests, with 0 failures (0 unexpected) in 1.147 (1.147) seconds` and macOS CI run https://github.com/Shadowsong27/conductor-ios/actions/runs/51811294974 (green on a8c0b6a)
- [x] 5.2 Compare every view with D14, D15 and D16, fix differences, and write `## UI evidence` in the pull request: state that no render was made, why, and any difference kept

<!-- opsx:metadata:begin -->
---

## Enhancement Metadata

**Enhanced**: 2026-12-25
**Methodology**: Spec-Driven Development + TDD
**Enhancements Applied**:
- TDD Workflow Header
- Repositories & Branches table
- Phase summaries (Goal/Input/Output/Validation)
- Task-level TDD criteria on 12 task(s)
- 24 test case(s) across complex tasks
- 0 task(s) flagged [MANUAL] (blocking pause)
- 0 task(s) flagged [MANUAL-DEFER] (non-blocking)
- 0 task(s) flagged [OPS]
- 0 task(s) routed to Cross-Repo Follow-ups

**Status**: Ready for implementation.
<!-- opsx:metadata:end -->
