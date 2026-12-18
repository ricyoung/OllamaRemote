# Custom Servers and Quick Connect — Design

Status: draft for approval · 2026-12-15

## Intent and why

The app talks to six providers that are built in: Local Ollama, Ollama Cloud, OpenRouter, OpenClaw, Apple Intelligence and On-Device (MLX). Many other servers speak the same OpenAI-compatible chat API:
- self-hosted servers on your own network: LM Studio, llama.cpp, vLLM, Jan, Unsloth Studio
- your own internal models
- hosted services: OpenAI, Groq, Together, DeepSeek, Mistral, Fireworks

Users can't reach any of them today. Issue #18 asks for this, and Richard wants it for his internal models.

Typing URLs and copy-pasting API keys on a phone is the main pain ("copying and pasting API keys is horrible"). So adding a server should take as few taps as each service allows.

## Goals
- Add any number of OpenAI-compatible servers, each with a name, a base URL and an optional API key. Each one appears as a provider: it shows in the provider list and in the chat title menu, and its models fill the model menu.
- Quick connect, in four ways:
  1. **One-tap sign-in** where a service supports it for apps (OpenRouter OAuth PKCE).
  2. **Find on my network**: detect LM Studio, Ollama, llama.cpp, vLLM and Jan on the local network and add one with a tap.
  3. **Presets** for hosted services: the URL is pre-filled, a link opens the service's key page, and a one-tap Paste checks the key's format.
  4. **Manual entry** for anything else.
- Streaming, reasoning (thinking) display, system prompt, follow-ups and cancel all work as they do for OpenRouter.

## Non-goals
- Bundling anyone's internal servers into the App Store build. Servers live only on the user's device.
- OAuth for services that don't offer it to third-party apps. That covers every preset except OpenRouter.
- Non-OpenAI APIs, such as Anthropic's native API or Gemini's native API, unless reached through an OpenAI-compatible gateway.
- Syncing servers across devices.
- Tool calling, images or file upload.

## Anti-goals (a failure even if it works)
- An API key appears in logs, diagnostics exports, UserDefaults or a URL.
- The network scan runs without the user asking, or reaches beyond the local subnet.
- Adding the feature makes the existing OpenRouter, Ollama or OpenClaw setup harder.

## Constraints
- iOS 26, Swift 6 strict concurrency, MV pattern (no view models), SwiftUI, Swift Testing.
- API keys go in the Keychain through the existing `KeychainService`, referenced by `apiKeyReference`. Configs are saved through `SettingsStore`.
- Scanning the local network triggers iOS's Local Network permission prompt. The app already reaches Local Ollama over the network, so the prompt is not new. Add a clear `NSLocalNetworkUsageDescription`.
- The OpenRouter OAuth details (auth URL, key exchange endpoint, whether a custom-scheme callback is allowed) could not be fetched from the cloud session. Confirm them against openrouter.ai docs on the Mac before shipping. See the open questions.

## Approaches considered
1. **One generic "Custom Server" provider type plus quick-connect helpers that all create it (chosen).** One provider implementation shares OpenAI-compatible streaming with OpenRouter and OpenClaw. Presets, discovery and OAuth are just ways of filling in its config. It is the smallest surface, and every new service is data, not code.
2. **A separate built-in provider per service** (Groq, LM Studio, and so on). Each gets tailored settings, but it multiplies `ProviderType` cases, settings screens and switch statements. It doesn't scale.
3. **Turn OpenClaw into the generic provider.** OpenClaw is already OpenAI-compatible, but it carries gateway-specific WebSocket and diagnostics code. Bending it would risk regressions for OpenClaw users.

## Design

### Data
- New `ProviderType.customServer` (icon `server.rack`, or the preset's icon) and `AnyProviderConfiguration.custom(CustomServerConfig)`.
- `CustomServerConfig` (Codable, Sendable) has these fields:
  - `id`
  - `displayName`
  - `isEnabled`
  - `baseURL` (normalized to end in `/v1` or a user-given path)
  - `presetID: String?`, which remembers the icon and the key-page link
  - `requiresAPIKey: Bool`
  - `apiKeyReference`, which is `"custom.<id>"`
  - `discoveredKind: String?`, e.g. "LM Studio"
- Unlike the built-ins, custom servers can be added and deleted. *(Builder's call after review.)* They are stored under their own UserDefaults key, `customServerConfigurations`, **not** in the existing `providerConfigurations` array. That array uses synthesized `Codable`, so one unknown case fails the whole decode. An older build, such as a TestFlight tester reinstalling an earlier version, would then silently reset every provider to defaults with fresh UUIDs and lose their Keychain keys. `AppState` merges the two lists for display.
- `AppState.isProviderConfigured`: a custom server is ready when it needs no key or its key is stored.

### Provider
- `OpenAICompatibleProvider` (actor, `LLMProvider`):
  - `fetchModels` calls `GET {base}/models`.
  - `chatStream` sends `POST {base}/chat/completions` with `stream: true` over SSE and parses `OpenAIStreamChunk`, including the `reasoning`/`reasoning_content` deltas and inline `<think>` tags through `ThinkTagFilter`.
  - `chat` sends the same request with `stream: false`.
  - It sends the key only when one exists. The default is `Authorization: Bearer <key>`. An **Advanced** section lets the user change the header name, e.g. `X-API-Key`, and the prefix: Bearer or none. *(Builder's call.)*
- Extract the SSE line parsing shared with `OpenRouterProvider` into a small helper, and leave OpenRouter's behavior unchanged.
- `ProviderFactory` builds it for `.custom`.

### Quick connect UI ("Add a Server" sheet)
Opened from Settings → Providers → **Add Server…**, and from Choose a Model.

1. **Connect OpenRouter** (one tap). It uses `ASWebAuthenticationSession` with PKCE (S256), exchanges the code for a key, and stores the key on the *existing* OpenRouter provider. It does not create a custom server, and it marks the provider configured.
2. **Find on my network.**
   - It probes the local /24 subnet for known ports, using HTTP GET with a short timeout (≈400 ms) and bounded concurrency (≈32):
     - Ollama: 11434 `/api/tags`
     - LM Studio: 1234 `/v1/models`
     - llama.cpp: 8080 `/v1/models`
     - vLLM: 8000 `/v1/models`
     - Jan: 1337 `/v1/models`
   - It works out the subnet from the device's Wi-Fi IPv4 address (`getifaddrs`, `en0`).
   - Results appear as they arrive, showing a kind, host and model count. Tapping one adds it with a suggested name, which can be edited.
   - An Ollama hit offers to point the existing Local Ollama provider there instead, so it isn't duplicated.
3. **Presets:** OpenAI, Groq, Together, DeepSeek, Mistral and Fireworks.
   - Each preset is data: name, base URL, key-page URL and a key prefix regex.
   - **Get a key** opens the key page (`SFSafariViewController` or `openURL`).
   - **Paste** uses SwiftUI `PasteButton`, which avoids the paste permission alert. A key that doesn't match the prefix shows a gentle warning and is still allowed.
4. **Manual:** name, URL (accepting `host:port`, `http(s)://…`, with or without `/v1`) and an optional key.

Every path ends with **Test & Save**:
- It fetches `/models`.
- On success it saves, selects the provider and shows its models.
- On failure it shows a plain-language error: can't reach, wrong key (401/403), or not OpenAI-compatible.
- If the server answers but has no `/models` endpoint (404), offer **Save anyway**. The user then types a model ID, as the existing "Set Model ID" alert already allows. *(Builder's call.)*

### Security and privacy
- Keys go only into the Keychain. The redaction in `DiagnosticsStore` also covers the new provider.
- **Plain `http://`** is allowed for any IP address (including Tailscale `100.x`), `.local` names and single-word names such as `localhost` or a MagicDNS short name. ATS does not apply to IP-address connections, which is why Local Ollama works today without ATS keys. Add `NSAllowsLocalNetworking` for `.local` names. A hostname such as `ai.company.com` or a MagicDNS `*.ts.net` name must use https, unless the answer to open question 3 says otherwise.
- **Self-signed certificates:** not supported in this version unless open question 3 says the internal servers need them.
- The scan never leaves the device's own /24 subnet and runs only when the user taps.

## Testing
Unit tests (Swift Testing):
- URL normalization
- preset key-prefix checks
- subnet calculation and host enumeration
- discovery response classification (Ollama vs OpenAI-style)
- `OpenAICompatibleProvider` streaming, with a mock `URLProtocol` covering content, reasoning and errors
- config Codable round trip
- PKCE verifier and challenge generation
- the OpenRouter key-exchange request shape

On the Mac:
- LM Studio or llama.cpp on the Mac Studio is found by the scan and chats.
- A Groq or OpenAI key by paste.
- OpenRouter one-tap sign-in on a device.

## Open questions
1. OpenRouter OAuth: confirm the auth URL (`https://openrouter.ai/auth?callback_url=…&code_challenge=…&code_challenge_method=S256`), the key exchange (`POST https://openrouter.ai/api/v1/auth/keys` with `code`, `code_verifier`, `code_challenge_method`), and whether a custom scheme callback such as `ollamaremote://openrouter-auth` is accepted. If it is not, fall back to the Paste flow.
3. **Richard's internal servers:**
   - how they are addressed (LAN IP, Tailscale IP or MagicDNS name, company hostname over VPN)
   - http or https, and with a public or self-signed certificate
   - which auth header they use
   - whether they serve `GET /models`

   The answers decide whether http to hostnames (`NSAllowsArbitraryLoads`, which App Review asks you to justify) or self-signed certificate trust are in scope.
2. Should "Find on my network" also try the Mac's Bonjour name, so it shows "Mac Studio" instead of an IP? Planned as best effort with reverse DNS. Bonjour needs the services declared, which LM Studio and Ollama do not advertise.

## Left to the builder
- Exact visual layout of the Add a Server sheet, within existing app styles.
- Concurrency limits and timeouts, within the bounds above.
- Icons for presets (SF Symbols only, no brand logos).
