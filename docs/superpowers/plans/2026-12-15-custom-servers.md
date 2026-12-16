# Custom Servers and Quick Connect Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let users add any OpenAI-compatible server as a provider. They can do it four ways: by one-tap OpenRouter sign-in, by finding servers on the local network, from presets for hosted services, or by typing it in by hand.

**Architecture:**
- A new `ProviderType.customServer` / `AnyProviderConfiguration.custom(CustomServerConfig)` is served by one `OpenAICompatibleProvider` actor.
- Custom servers are stored under their own UserDefaults key and merged into `AppState.providerConfigurations` in memory.
- The quick-connect helpers (presets, LAN scanner, OpenRouter PKCE) only produce a `CustomServerConfig` or an OpenRouter key. All of them finish in one shared `ServerFormView`, which does Test & Save.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, iOS 26, Swift Testing, AuthenticationServices (`WebAuthenticationSession`), CryptoKit, `getifaddrs`.

**Spec:** `docs/superpowers/specs/2026-12-15-custom-servers-design.md`

## Global Constraints
- iOS 26 target, Swift 6 strict concurrency, MV pattern (no view models), Swift Testing (`@Test`, `#expect`) in `OllamaRemotePackage/Tests/OllamaRemoteFeatureTests/`.
- All code lives in `OllamaRemotePackage/Sources/OllamaRemoteFeature/`. The only change outside the package is the Info.plist keys in Task 5.
- API keys go only to the Keychain (`KeychainService.shared.store(key:value:)`) under `"custom.<uuid>"`. A key must never reach UserDefaults, logs, diagnostics or a URL.
- Custom servers are stored under the UserDefaults key `customServerConfigurations`, **never** in `providerConfigurations`.
- `http://` is allowed only for IP-address hosts (IPv4, including Tailscale 100.x, and IPv6) and `*.local`. Named hosts require `https://`. Self-signed certificates are not supported.
- The auth header defaults to `Authorization: Bearer <key>`. An Advanced section allows any header name, and the prefix can be "Bearer" or none.
- The network scan runs only when the user taps. It is limited to the device's own /24 subnet, with a per-probe timeout of about 400 ms and at most 32 probes at once.
- Discovery ports: Ollama 11434 `/api/tags`, LM Studio 1234 `/v1/models`, llama.cpp 8080 `/v1/models`, vLLM 8000 `/v1/models`, Jan 1337 `/v1/models`.
- Presets: OpenAI, Groq, Together, DeepSeek, Mistral, Fireworks. SF Symbols only, no brand logos.
- OpenRouter OAuth is unverified (spec, open question 1). Every OAuth failure falls back to the Paste flow and never blocks.

## Review Focus
1. **Input without a scheme or path,** such as `10.10.0.51:1234` or `lmstudio.local:1234`, becomes `http://…:1234/v1`. `ai.example.com` becomes `https://ai.example.com/v1`. Typing `http://ai.example.com` shows the "needs https" message and must not crash. Tested in Task 1.
2. **A server that answers 401 or 403** shows "The server rejected the API key" and does not save. A 404 on `/models` offers **Save anyway**. A host that can't be reached shows "Can't reach the server". Tested in Task 3.
3. **Deleting the selected custom server** makes the app select the first enabled provider. Its Keychain entry is removed. Tested in Task 1.
4. **Corrupt or unknown `customServerConfigurations` data** is ignored, and the built-in providers stay intact. Tested in Task 1.
5. **Scanning with no Wi-Fi IPv4 address** shows "Connect to Wi-Fi to search your network" right away and never hangs. Tested in Task 5.

---

### Task 1: Custom server model, URL rules and storage

**Files:**
- Create: `Models/Provider/CustomServerConfig.swift`
- Modify:
  - `Models/Provider/ProviderType.swift`: new case `.customServer = "custom"`, `displayName` "Custom Server", `requiresAPIKey` false, `iconName` "server.rack"
  - `Models/Provider/ProviderConfiguration.swift`: case `.custom(CustomServerConfig)` in every switch. `apiKeyReference` returns `config.requiresAPIKey ? config.apiKeyReference : nil`.
  - `Services/Storage/SettingsStore.swift`
  - `AppState.swift`
  - every other exhaustive switch the compiler flags: `ProviderDropdownView`, `InspectorView`, `ConversationRowView`, `StatsView`, `ProviderSettingsView`, `OpenClawProvider`, `ProviderFactory`. Colour `.teal`, endpoint label "Custom server". `ProviderSettingsView` handles `.custom` by showing `CustomServerSettings` from Task 3. Until Task 3 lands, show an empty section.
- Test: `Tests/OllamaRemoteFeatureTests/CustomServerConfigTests.swift`

**Interfaces:**
- Produces:
  - `public struct CustomServerConfig: ProviderConfiguration, Codable, Hashable`, with the fields:
    - `id: UUID`
    - `displayName: String`
    - `isEnabled: Bool`
    - `baseURL: URL`
    - `presetID: String?`
    - `discoveredKind: String?`
    - `requiresAPIKey: Bool`
    - `authHeaderName: String` (default `"Authorization"`)
    - `authPrefix: String` (default `"Bearer "`, may be `""`)
    - `apiKeyReference: String { "custom.\(id.uuidString)" }`
  - `public enum ServerURLError: LocalizedError, Equatable { case empty, invalid, insecureHostname(String) }`. The `insecureHostname` message is "Use https:// for \(host). Plain http only works for IP addresses and .local names."
  - `public static func normalizedBaseURL(from input: String) throws(ServerURLError) -> URL` on `CustomServerConfig`
  - `public static func isLocalOrIPHost(_ host: String) -> Bool` on `CustomServerConfig`
  - `SettingsStore.loadCustomServers() -> [CustomServerConfig]` and `saveCustomServers(_:)`, using the key `"customServerConfigurations"`. Each entry is decoded on its own, and an undecodable entry is skipped.
  - `AppState.addCustomServer(_ config: CustomServerConfig, apiKey: String?) throws`, `AppState.updateCustomServer(_:apiKey:) throws` and `AppState.deleteCustomServer(id: UUID)`
  - `AppState.customServers: [CustomServerConfig]`, a computed property over `providerConfigurations`

- [ ] **Step 1: Write the failing tests**
  - `normalizesBareHostPort`: `"10.10.0.51:1234"` gives `http://10.10.0.51:1234/v1`.
  - `keepsGivenPath`: `"http://10.0.0.5:8000/api/v1"` stays unchanged.
  - `trailingSlashStripped`: `"https://api.groq.com/openai/v1/"` gives `https://api.groq.com/openai/v1`.
  - `namedHostDefaultsToHTTPS`: `"ai.example.com"` gives `https://ai.example.com/v1`.
  - `localNameAllowsHTTP`: `"lmstudio.local:1234"` gives `http://lmstudio.local:1234/v1`.
  - `tailscaleIPAllowsHTTP`: `"100.101.102.103:11434"` gives `http://…/v1`.
  - `rejectsHTTPNamedHost`: `"http://ai.example.com"` throws `.insecureHostname("ai.example.com")`.
  - `rejectsEmpty`: `"  "` throws `.empty`.
  - `codableRoundTrip` and `apiKeyReferenceFormat`, which checks the `"custom."` prefix.
  - `storeSkipsCorruptEntries`: an array of one valid entry and one garbage entry, written to a test `UserDefaults(suiteName:)`, loads exactly one server. `SettingsStore` needs an `init(defaults: UserDefaults)` for tests. Keep `shared` as is.
  - `deleteSelectedFallsBack`: an `AppState` with a selected custom server selects the first enabled provider after `deleteCustomServer(id:)`. `AppState` needs `init(settingsStore:…)`, which already exists, to accept the test store.
- [ ] **Step 2:** Run `swift test --filter CustomServerConfigTests` (or Xcode `test_sim`). Expected: compile failure, because the types are missing.
- [ ] **Step 3: Implement.**
  - `isLocalOrIPHost`: true for a parseable IPv4 or IPv6 literal (`IPv4Address` / `IPv6Address` from Network) or a host ending in `.local`.
  - Normalization rules:
    1. Trim the input.
    2. Add `http://` if the host is local or an IP, otherwise `https://`.
    3. Reject http for any other host.
    4. Use `/v1` when the path is empty or `/`.
    5. Drop a trailing `/`.
  - `AppState.loadConfigurations` appends `settingsStore.loadCustomServers()` as `.custom`. `saveConfigurations` saves the non-custom entries with `saveProviderConfigurations` and the custom ones with `saveCustomServers`.
  - `isProviderConfigured` for `.customServer`: `!requiresAPIKey || configuredProviderIds.contains(id)`.
  - `delete` also calls `KeychainService.shared.delete(key:)` and `markProviderUnconfigured`.
- [ ] **Step 4:** Run the tests. Expected: PASS. Build the app. Expected: no exhaustive-switch errors.
- [ ] **Step 5:** Commit: `feat: Custom server config, URL rules and storage`.

### Task 2: OpenAI-compatible provider

**Files:**
- Create: `Services/Providers/OpenAICompatibleProvider.swift`
- Modify: `Services/Providers/ProviderFactory.swift`, to add `case .custom(let config): OpenAICompatibleProvider(configuration: config, httpClient: httpClient, keychainService: keychainService)`
- Test: `Tests/OllamaRemoteFeatureTests/OpenAICompatibleProviderTests.swift`, using a file-private `URLProtocol` mock like the one in `ConversationSessionTests.swift`

**Interfaces:**
- Consumes: `CustomServerConfig` (Task 1), `OpenAIStreamChunk` and `Delta.reasoningText`, `ThinkTagFilter`, `HTTPClient.get/post/streamSSE`.
- Produces: `public actor OpenAICompatibleProvider: LLMProvider` with `init(configuration: CustomServerConfig, httpClient: HTTPClient = .shared, keychainService: KeychainService = .shared)`, and `func headers() async throws -> [String: String]`, which sends `authHeaderName: authPrefix + key` only when a key exists.

- [ ] **Step 1: Write the failing tests**
  - `fetchModelsParsesOpenAIList`: `{"data":[{"id":"qwen3:8b"},{"id":"llama"}]}` gives ids `["qwen3:8b","llama"]` with provider `.customServer`.
  - `streamsContentAndReasoning`: SSE lines `data: {"id":"1","choices":[{"delta":{"reasoning_content":"plan"},"finish_reason":null}]}`, `data: {"id":"1","choices":[{"delta":{"content":"<think>x</think>Hi"},"finish_reason":null}]}` and `data: [DONE]`. The answer `delta`s join to `"Hi"` and the reasoning joins to `"planx"`.
  - `noKeyMeansNoAuthHeader`: the mock records the request. There is no `Authorization` header when `requiresAPIKey == false`.
  - `nonStreamingChatStripsThink`: `chat(request:)` on `{"id":"1","choices":[{"message":{"role":"assistant","content":"<think>a</think>B"},"finish_reason":"stop"}]}` returns `"B"`.
- [ ] **Step 2:** Run the tests. Expected: FAIL, because the type is missing.
- [ ] **Step 3: Implement.**
  - The provider mirrors `OpenRouterProvider`'s SSE loop: it skips non-`data:` lines, stops at `[DONE]` or a `finish_reason`, and runs content through `ThinkTagFilter`. Inline reasoning goes into `reasoningDelta`.
  - `fetchModels` calls `GET {base}/models` and decodes `OpenAIModelsResponse`.
  - OpenRouter is not refactored. *(Builder's call: the duplication is small, and it keeps OpenRouter's behavior untouched.)*
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat: OpenAI-compatible provider for custom servers`.

### Task 3: Server form with Test & Save, plus settings entry points

**Files:**
- Create:
  - `Views/Servers/ServerFormView.swift`: name, URL, key, and an Advanced disclosure (header name, "Bearer" toggle). It serves both add and edit, and its Delete button is shown only in edit mode.
  - `Views/Servers/AddServerView.swift`: a sheet listing the four ways in. Tasks 4–6 fill in the rows. Manual goes to `ServerFormView`.
  - `Services/ServerConnectionTester.swift`
- Modify:
  - `Views/Settings/SettingsView.swift`: the Providers section lists `appState.customServers` (opening edit), then an **Add Server…** row that opens `AddServerView` as a sheet.
  - `Views/Models/ModelPickerView.swift`: an **Add Your Own Server** button that opens the same sheet.
  - `ProviderSettingsView`: the `.custom` case shows `ServerFormView(mode: .edit(config))`.
- Test: `Tests/OllamaRemoteFeatureTests/ServerConnectionTesterTests.swift`

**Interfaces:**
- Consumes: Tasks 1 and 2.
- Produces:
  - `enum ServerTestResult: Equatable { case ok(modelCount: Int), unauthorized, noModelsEndpoint, unreachable(String), notOpenAICompatible }`
  - `struct ServerConnectionTester { func test(baseURL: URL, headers: [String: String]) async -> ServerTestResult }`, initialized as `init(httpClient: HTTPClient = .shared)`
  - `ServerFormView(mode: ServerFormView.Mode, draft: ServerDraft)` with `enum Mode { case add, edit(CustomServerConfig) }`
  - `struct ServerDraft: Equatable` with the fields `name`, `urlText`, `apiKey`, `presetID: String?`, `discoveredKind: String?`, `authHeaderName`, `useBearerPrefix: Bool`, and `static func from(preset: ServerPreset)` (Task 4)

- [ ] **Step 1: Write the failing tests.** Use the mock URLProtocol with these statuses:
  - 200 with `{"data":[{"id":"a"}]}` gives `.ok(modelCount: 1)`.
  - 401 gives `.unauthorized`, and 403 gives `.unauthorized`.
  - 404 gives `.noModelsEndpoint`.
  - 200 with HTML gives `.notOpenAICompatible`.
  - A connection failure gives `.unreachable(_)`.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3: Implement the tester.** Map `NetworkError.httpError(statusCode:)` and the decoding errors. Then the form:
  - **Test & Save** normalizes the URL. On a `ServerURLError` it shows the error's `errorDescription` inline.
  - It runs the tester, then branches on the result:
    - `.ok`: `addCustomServer` / `updateCustomServer`, then `appState.selectProvider(id)`, then dismiss.
    - `.noModelsEndpoint`: shows **Save anyway**. The model ID is entered later through the existing "Set Model ID" alert.
    - `.unauthorized`: "The server rejected the API key."
    - `.unreachable`: "Can't reach the server. Check the address and that it's running."
    - `.notOpenAICompatible`: "This doesn't look like an OpenAI-compatible server."
  - The default name comes from the preset name, the discovered kind plus host, or the host.
- [ ] **Step 4:** Run the tests. Expected: PASS. Then build and check in the simulator: adding `http://<Mac IP>:11434/v1` succeeds, because Ollama serves `/v1/models`, and its models appear in the chat title menu.
- [ ] **Step 5:** Commit: `feat: Add, test and edit custom servers`.

### Task 4: Presets with Get a key and Paste

**Files:**
- Create: `Models/Provider/ServerPreset.swift`
- Modify: `Views/Servers/AddServerView.swift` (a Services section) and `ServerFormView.swift` (a **Get a key** link and a `PasteButton(payloadType: String.self)` when `presetID != nil`, or always for the key field)
- Test: `Tests/OllamaRemoteFeatureTests/ServerPresetTests.swift`

**Interfaces:**
- Produces: `public struct ServerPreset: Identifiable, Sendable` with `id`, `name`, `baseURL: URL`, `keyPageURL: URL`, `keyPrefix: String?` and `symbol: String`, plus `static let all: [ServerPreset]` and `func keyLooksValid(_ key: String) -> Bool` (true when `keyPrefix` is nil or the key has that prefix).

| id | baseURL | keyPageURL | keyPrefix |
|---|---|---|---|
| openai | https://api.openai.com/v1 | https://platform.openai.com/api-keys | `sk-` |
| groq | https://api.groq.com/openai/v1 | https://console.groq.com/keys | `gsk_` |
| together | https://api.together.xyz/v1 | https://api.together.ai/settings/api-keys | nil |
| deepseek | https://api.deepseek.com/v1 | https://platform.deepseek.com/api_keys | `sk-` |
| mistral | https://api.mistral.ai/v1 | https://console.mistral.ai/api-keys | nil |
| fireworks | https://api.fireworks.ai/inference/v1 | https://fireworks.ai/account/api-keys | `fw_` |

- [ ] **Step 1: Write the failing tests**
  - `allPresetsUseHTTPS`: every `baseURL.scheme == "https"`.
  - `groqPrefix`: `keyLooksValid("gsk_abc")` and `!keyLooksValid("sk-abc")`.
  - `noPrefixAcceptsAnything`
  - `draftFromPreset`: `ServerDraft.from(preset:)` fills in the name, the URL text and the presetID.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3: Implement.** A key that doesn't match the prefix shows a gentle footer, "This doesn't look like a Groq key", and saving is still allowed. **Get a key** uses `openURL`.
- [ ] **Step 4:** Run the tests. Expected: PASS.
- [ ] **Step 5:** Commit: `feat: Presets for hosted OpenAI-compatible services`.

### Task 5: Find on my network

**Files:**
- Create: `Services/Discovery/LocalNetworkScanner.swift` and `Views/Servers/NetworkScanView.swift`
- Create: `Config/Info.plist`, which contains only `NSAppTransportSecurity` → `NSAllowsLocalNetworking` = YES
- Modify:
  - `Config/Shared.xcconfig`: add `INFOPLIST_FILE = Config/Info.plist` (generation stays on and merges this file) and `INFOPLIST_KEY_NSLocalNetworkUsageDescription = Ollama Remote looks for AI servers, such as Ollama and LM Studio, on your local network.`
  - `AddServerView.swift`: a **Find on My Network** row
- Test: `Tests/OllamaRemoteFeatureTests/LocalNetworkScannerTests.swift`

**Interfaces:**
- Produces:
  - `enum DiscoveryKind: String, CaseIterable, Sendable { case ollama, lmStudio, llamaCpp, vllm, jan }`. Each has a `port` (11434, 1234, 8080, 8000, 1337), a `probePath` (`"/api/tags"` for Ollama, `"/v1/models"` otherwise) and a `displayName`.
  - `struct DiscoveredServer: Identifiable, Hashable, Sendable` with `host: String`, `kind: DiscoveryKind` and `modelCount: Int`, plus `var baseURL: URL`. Ollama uses `http://host:11434/v1`.
  - `enum LocalNetworkScanner`:
    - `static func hosts(around ipv4: String) -> [String]`: the /24 subnet minus the device itself and the .0/.255 addresses
    - `static func wifiIPv4Address() -> String?`: `getifaddrs`, `en0`, AF_INET
    - `static func classify(kind: DiscoveryKind, data: Data) -> Int?`: the model count when the body is a valid response for that kind, otherwise nil
    - `static func scan(httpTimeout: TimeInterval = 0.4, maxConcurrent: Int = 32) -> AsyncStream<DiscoveredServer>`
- **Ollama hits:** `NetworkScanView` offers **Use for Local Ollama**, which updates the existing `.local` config's host and port, as well as **Add as Server**.

- [ ] **Step 1: Write the failing tests**
  - `hostsAround`: `hosts(around: "10.10.0.51")` has 254 entries, starts with `"10.10.0.51"` (the Simulator's own address is the Mac), contains `"10.10.0.1"` and `"10.10.0.254"`, and contains neither `.0` nor `.255`.
  - `hostsAroundInvalid`: `"nonsense"` gives `[]`.
  - `classifyOllama`: `{"models":[{"name":"a"},{"name":"b"}]}` gives 2.
  - `classifyOpenAI`: `{"data":[{"id":"x"}]}` gives 1 for `.lmStudio`.
  - `classifyHTML`: HTML gives nil.
  - `discoveredBaseURL`: Ollama on `10.0.0.2` gives `http://10.0.0.2:11434/v1`.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - `scan` uses a `withTaskGroup` sliding window capped at `maxConcurrent`.
  - It uses its own `URLSession(configuration: .ephemeral)` with `timeoutIntervalForRequest = httpTimeout`.
  - It finishes the stream when the group completes.
  - The view shows a progress state, adds results as they arrive, and shows "Connect to Wi-Fi to search your network" when `wifiIPv4Address()` is nil.
- [ ] **Step 4:** Run the tests. Expected: PASS. Then, in the simulator, which shares the Mac's network, run the scan. It finds the Mac's Ollama.
- [ ] **Step 5:** Commit: `feat: Find AI servers on the local network`.

### Task 6: One-tap OpenRouter sign-in

**Files:**
- Create: `Services/Auth/OpenRouterAuth.swift`
- Modify:
  - `AddServerView.swift`: a **Connect OpenRouter** row using `@Environment(\.webAuthenticationSession)`
  - optionally `ProviderSettingsView`'s OpenRouter section, which gets the same button above the key field
- Test: `Tests/OllamaRemoteFeatureTests/OpenRouterAuthTests.swift`

**Interfaces:**
- Consumes: `AppState.saveOpenRouterAPIKey(_:)`, which already exists.
- Produces:
  - `enum PKCE { static func makeVerifier() -> String; static func challenge(for verifier: String) -> String }`. The verifier is 64 random URL-safe characters. The challenge is base64url (no padding) of SHA256.
  - `enum OpenRouterAuth`:
    - `static let callbackScheme = "ollamaremote"`
    - `static let callbackURL = URL(string: "ollamaremote://openrouter-auth")!`
    - `static func authorizationURL(challenge: String) -> URL`, which builds `https://openrouter.ai/auth?callback_url=<callbackURL>&code_challenge=<c>&code_challenge_method=S256`
    - `static func code(from callback: URL) -> String?`, which reads the `code` query item
    - `static func exchange(code: String, verifier: String, httpClient: HTTPClient = .shared) async throws -> String`, which sends `POST https://openrouter.ai/api/v1/auth/keys` with `{"code":…, "code_verifier":…, "code_challenge_method":"S256"}` and returns `key` from the response

- [ ] **Step 1: Write the failing tests**
  - `challengeKnownVector`: the verifier `"dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"` gives `"E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"` (the RFC 7636 test vector).
  - `verifierShape`: the length is 64 and every character is in `[A-Za-z0-9-._~]`.
  - `authURLHasParams`: the URL has the three query items above.
  - `codeFromCallback`: `ollamaremote://openrouter-auth?code=abc` gives `"abc"`, and `ollamaremote://openrouter-auth?error=x` gives nil.
  - `exchangeRequestShape`: the mock URLProtocol records a POST with that JSON body and returns `{"key":"sk-or-123"}`, so `exchange` returns `"sk-or-123"`.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - The button runs `try await webAuthenticationSession.authenticate(using: authorizationURL, callbackURLScheme: callbackScheme)`, then calls `exchange`, then `saveOpenRouterAPIKey`, and then selects OpenRouter.
  - Any error, including a user cancel, falls back. It shows the error inline with "Or paste a key instead", which leads to the existing OpenRouter key entry.
- [ ] **Step 4:** Run the tests. Expected: PASS. On the Mac, confirm the flow against the live OpenRouter docs (spec, open question 1). If a custom-scheme callback is rejected, hide the row and leave a note in the PR.
- [ ] **Step 5:** Commit: `feat: One-tap OpenRouter sign-in with PKCE`.

### Task 7: Docs

**Files:** `README.md` (Multi-Provider Support: Custom Servers), `HELP.md` (an "Add your own server" section covering the four ways and the http/https rule) and `RELEASE_NOTES.md` (a new `## 2.2 (in progress)` section listing #18)

- [ ] **Step 1:** Write the three sections.
- [ ] **Step 2:** Commit: `docs: Custom servers and quick connect`.
