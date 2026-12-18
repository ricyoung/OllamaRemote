# OllamaRemote

A modern iOS/iPadOS client for interacting with Large Language Models (LLMs) across multiple providers.

**Version:** 2.1
**Platform:** iOS 18+ / iPadOS 18+
**License:** GPL-3.0
**Developer:** [Richard Young](https://deepneuro.ai/richard)
**Release Notes:** See `RELEASE_NOTES.md`

## Features

### Multi-Provider Support
- **Local Ollama** - Connect to Ollama running on your local network (IP:port)
- **Ollama Cloud** - Connect to Ollama's cloud service with API key
- **OpenRouter** - Access 200+ models including free tiers from OpenAI, Anthropic, Google, Meta, and more
- **On-Device (MLX)** - Run models privately on your iPhone or iPad, including PrismML's 1-bit and ternary Bonsai models
- **Apple Intelligence** - Use Apple's on-device model on supported devices
- **OpenClaw** - Connect to an OpenClaw gateway
- **Choose a Model** - A guided picker that recommends a model for your device and budget
- **Custom Servers** - Add any OpenAI-compatible server: LM Studio, llama.cpp, vLLM, Jan, Groq, Together, DeepSeek, Mistral, Fireworks, OpenAI, or your own. Connect OpenRouter with one tap, find servers on your Wi-Fi automatically, or paste a key for hosted services.

### Chat Experience
- **Streaming Responses** - Real-time token streaming for responsive conversations
- **Markdown Rendering** - Beautiful formatting of code blocks, lists, headers, and more
- **Conversation History** - Persistent chat history with SwiftData
- **Auto-Generated Titles** - Conversations automatically named from first message
- **Search** - Find past conversations by title or content
- **Rename Conversations** - Long-press to rename any conversation
- **Share/Export** - Export conversations as markdown

### User Experience
- **Adaptive Layout** - Optimized for both iPhone and iPad
- **Dark/Light Mode** - Follows system appearance
- **Font Size Control** - Adjustable text size (-2 to +2)
- **Haptic Feedback** - Tactile feedback for actions (toggleable)
- **Copy Messages** - One-tap copy for AI responses
- **Quick Start** - Start new conversations directly from the main screen
- **System Prompt** - Set custom instructions that are sent with every chat (Settings → System Prompt)
- **Keep Screen On** - The screen stays awake while a response is generating, or whenever the app is open if you turn it on in Settings

### iPad Keyboard Shortcuts
- `⌘ + Return` - Send message
- `⌘ + N` - New conversation
- `⌘ + ,` - Open settings

### Security
- **Keychain Storage** - API keys stored securely in iOS Keychain
- **No Telemetry** - Your conversations stay on your device

## On-Device Models

On-device models run entirely on your iPhone or iPad with [MLX](https://github.com/ml-explore/mlx-swift). Models that need more memory than your device has are greyed out.

### Bonsai (PrismML, 1-bit and ternary)
| Model | Download | Minimum device memory |
|-------|----------|-----------------------|
| Bonsai 1.7B (1-bit) | 290 MB | 4 GB |
| Bonsai 4B (1-bit) | 640 MB | 4 GB |
| Bonsai 8B (1-bit) | 1.3 GB | 6 GB |
| Ternary Bonsai 2 4B | 1.95 GB | 6 GB |
| Ternary Bonsai 2 9B | 3.6 GB | 8 GB |
| Bonsai 27B (1-bit) | 5.2 GB | 12 GB |

Standard 4-bit models from mlx-community (Qwen3, Gemma 3, SmolLM2, Ministral) are also available.

> Upgrading to 2.1: on-device models downloaded with earlier versions need to be downloaded once more.

## Screenshots

### iPhone
<p align="center">
  <img src="screenshots/iphone_conversations.png" alt="iPhone Conversations" width="300">
  <img src="screenshots/01_chat_response.png" alt="iPhone Chat" width="300">
</p>

### iPad
<p align="center">
  <img src="screenshots/ipad_conversations.png" alt="iPad Split View" width="600">
</p>

## Installation

### Requirements
- iOS 18.0+ / iPadOS 18.0+
- Xcode 16.0+
- Swift 6.0+

### Build from Source

1. Clone the repository:
```bash
git clone https://github.com/ricyoung/OllamaRemote.git
cd OllamaRemote
```

2. Open the workspace in Xcode:
```bash
open OllamaRemote.xcworkspace
```

3. Select your target device and build (⌘+R)

## Configuration

### Local Ollama Setup
1. Install [Ollama](https://ollama.ai) on your Mac/PC
2. Start Ollama: `ollama serve`
3. In OllamaRemote, go to Settings > Local Ollama
4. Enter your computer's IP address and port (default: 11434)
5. Test Connection to verify
6. **Tap Save** to enable the provider

### OpenRouter Setup
1. Sign up at [OpenRouter](https://openrouter.ai)
2. Get your API key from [openrouter.ai/keys](https://openrouter.ai/keys)
3. In OllamaRemote, go to Settings > OpenRouter
4. Enter your API key
5. Enable "Prefer Free Models" for cost-free usage
6. **Tap Save** to enable the provider

> **Need Help?** See the full [Help Guide](HELP.md) for detailed setup instructions, troubleshooting, and tips.

## Project Architecture

```
OllamaRemote/
├── OllamaRemote.xcworkspace/     # Open this in Xcode
├── OllamaRemotePackage/          # Main development area
│   └── Sources/OllamaRemoteFeature/
│       ├── Models/
│       │   ├── Provider/         # Provider configurations
│       │   ├── Chat/             # Conversation & Message models
│       │   └── LLM/              # LLM request/response types
│       ├── Services/
│       │   ├── Providers/        # LLM provider implementations
│       │   ├── Network/          # HTTP client & streaming
│       │   └── Storage/          # Keychain & settings
│       └── Views/
│           ├── Chat/             # Chat UI components
│           ├── Conversations/    # Conversation list
│           ├── Settings/         # Settings screens
│           └── Components/       # Reusable components
└── Config/                       # Build configuration
```

## Technology Stack

- **SwiftUI** - Modern declarative UI
- **SwiftData** - Persistent conversation storage
- **@Observable** - State management (not ObservableObject)
- **async/await** - Swift concurrency
- **Keychain** - Secure credential storage

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

## License

This project is licensed under the GPL-3.0 License - see the [LICENSE](LICENSE) file for details.

## Acknowledgments

- [Ollama](https://ollama.ai) for local LLM inference
- [OpenRouter](https://openrouter.ai) for unified LLM API access
- [Apple](https://developer.apple.com/machine-learning/core-ml/) for Core ML and Neural Engine
- Built with [XcodeBuildMCP](https://github.com/cameroncooke/XcodeBuildMCP)

---

**Developed by [Richard Young](https://deepneuro.ai/richard)**
