# Release Notes

## 2.2

### App Store "What's New" (Suggested)
New
- Add your own servers: connect LM Studio, llama.cpp, vLLM, Jan, Groq, Together, DeepSeek, Mistral, Fireworks, OpenAI, or any OpenAI-compatible server.
- Connect OpenRouter with one tap, with no API key to copy.
- Find on My Network discovers AI servers on your Wi-Fi.
- A new model browser: search, models grouped by family, and a Free Models Only switch.
- Reasoning models show "Thinking…" while they work, with their reasoning tucked away under the answer.
- See which Ollama models are already loaded in memory.

Improved
- Clearer errors: when a model fails, the app tells you why (for example, credits needed or model unavailable).
- Image generators no longer appear in the OpenRouter model list.
- One clean title bar everywhere, with the model shown under the chat title.
- Better on foldables and iPad: more room for the chat when unfolded or in landscape, conversations stay beside the chat in portrait, and Details no longer squeezes the chat.
- Follow-up question suggestions now appear after replies.
- Chat text follows your iPhone's text size, and VoiceOver labels are improved throughout.

Fixed
- Long replies could freeze the chat.
- Very long model names no longer fill the header.
- Stopping a reply now also stops generation on the server.
- Conversation previews no longer show Markdown symbols, and empty "New Chat" entries no longer pile up.

### Issues Addressed
- #18 Connect to any OpenAI-compatible endpoint
- #4 Indicate if a model is preloaded
- #13 Screen froze in a conversation

### Release Checklist
- Build and test on the Mac first: much of this release (PRs #25 and #26) has not been compiled yet.
- Archive with the regular (non-beta) Xcode.
- New permission: Local Network (used by Find on My Network and local servers). The prompt text is set in Shared.xcconfig.
- On a device, check:
  - Connect OpenRouter one-tap sign-in (if it fails, the paste fallback still works)
  - Find on My Network
  - a Groq key by Paste
  - a think model on Local Ollama
  - unfolded or iPad, portrait and landscape: one title bar, conversations beside the chat, and Details (toolbar button) hides the list below 1100 pt and brings it back when closed
  - the model browser

## 2.1

### App Store "What's New" (Suggested)
New
- Choose a Model: a new screen that helps you pick a model. It suggests Apple Intelligence, an on-device model sized for your device, free OpenRouter models, and a few paid picks that each ask before you use them.
- Bonsai on-device models: 1-bit and ternary models from 1.7B to 27B that run privately on your iPhone or iPad. Models too large for your device are greyed out.
- Custom system prompt: give every conversation your own instructions from Settings.
- The screen stays awake while a reply is being written, and a new Keep Screen On option keeps it awake whenever the app is open.

Improved
- On-device chats now remember the whole conversation, not just your last message, and replies can be longer.
- Downloading an on-device model can now be cancelled, and Delete frees the space.
- On iPad and foldable iPhones, conversations and the chat sit side by side, and a reply keeps going when you fold or unfold.
- Local Ollama settings show the address the app will connect to.

Fixed
- Apple Intelligence replies showed "\n" instead of line breaks.
- Long or slow replies from Local Ollama no longer time out after 5 minutes, and large models get more time to load.
- Stopping a reply now also stops generation on your Ollama server.
- Load Models now tells you why it failed instead of doing nothing.
- A Local Ollama host typed with http:// but no port now uses the Port field instead of port 80.
- Loading models or testing a connection no longer changes the server your chats use until you tap Save.

Please note: because the on-device engine was upgraded, any on-device models you downloaded before 2.1 need to be downloaded once more.

### Issues Addressed
- #8 System prompt
- #11 Local Ollama times out on queries that work on the server
- #14 Newline rendering (Apple Intelligence)
- #20 Keep screen on while open
- On-device (MLX) chats only sent the last message, with no conversation history

### Known Trade-offs
- #3 (don't re-download models between updates): 2.1 needs one re-download because mlx-swift-lm 3.x cannot read the 2.x cache. Old caches are deleted at launch to free the space. Future updates on 3.x keep models in place.
- Paid OpenRouter picks and prices in `ModelRecommendations.swift` are hard-coded; review them each release.

### Release Checklist
- The increased-memory-limit entitlement must be enabled on the App ID. Xcode automatic signing normally handles this.
- Archive with a release (non-beta) Xcode. App Store submissions built with beta Xcode are rejected.
- On a real device, test a Bonsai download and chat, the Choose a Model screen for a new user, and Apple Intelligence line breaks.

## 2.0

### App Store "What's New" (Suggested)
- Added OpenClaw provider support with improved diagnostics.
- Improved streaming reliability with clearer fallback and error handling.
- Added exportable debug diagnostics with secret redaction.
- Bug fixes and stability improvements, including connection crash fixes for Local Ollama configuration.
