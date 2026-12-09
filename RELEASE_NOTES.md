# Release Notes

## 2.1

### App Store "What's New" (Suggested)
- New: Custom system prompt. Give every conversation your own instructions from Settings.
- New: The screen stays awake while a response is generating, and a Keep Screen On option keeps it awake whenever the app is open.
- Fixed: Apple Intelligence responses showed "\n" instead of line breaks.
- Fixed: Long or slow responses from Local Ollama no longer time out after 5 minutes, and large models get more time to load before the first token.
- Stopping a response now also stops generation on your Ollama server.
- The version number in Settings now comes from the app build.

### Issues Addressed
- #8 System prompt
- #11 Local Ollama times out on queries that work on the server
- #14 Newline rendering (Apple Intelligence)
- #20 Keep screen on while open

## 2.0

### App Store "What's New" (Suggested)
- Added OpenClaw provider support with improved diagnostics.
- Improved streaming reliability with clearer fallback and error handling.
- Added exportable debug diagnostics with secret redaction.
- Bug fixes and stability improvements, including connection crash fixes for Local Ollama configuration.
