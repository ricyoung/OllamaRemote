# Design Critique: OllamaRemote 2.1 (iPhone + iPad)

Sources: the App Store screenshots in `AppStoreScreenshots/` (iPhone chat and conversation list, iPad main and Settings) and the SwiftUI views (`ContentView`, `ConversationListView`, `ChatView`, `MessageView`, `SettingsView`). The new Choose a Model screen has no screenshot yet, so it was reviewed from code only. This pass also covers accessibility and wording, in lighter detail than a full audit.

## Overall Impression
The app looks clean and modern: soft material backgrounds, rounded bubbles, and a clear "Ask anything" entry point. The biggest opportunity is structural. iPhone and iPad share a single navigation built for iPhone. That is the cause of the iPad complaints in issue #2, and it also leaves both layouts with duplicated controls.

## Usability
| Finding | Severity | Recommendation |
|---|---|---|
| iPad: Settings and chats are pushed from inside the sidebar (`NavigationLink` in `ConversationListView`). Opening Settings replaces the open chat in the detail column, and there is no consistent back path (issue #2). | 🔴 Critical | Use a real split-view model. The sidebar list uses `List(selection:)` bound to `appState.selectedConversation`, the detail column shows the chat, and Settings opens as a sheet (iPhone) or a form sheet (iPad). Remove the `navigationDestination` from the sidebar on iPad. |
| iPhone chat has two stacked header bars: the nav bar with title and share, plus a provider/model/inspector bar. Together they take about 20% of the screen before the first message. | 🔴 Critical | Merge them into one. Put the model name as a tappable subtitle under the chat title that opens Choose a Model, and move the provider into that picker. The inspector button goes into a "…" menu. |
| Long model names wrap to two lines in the model chip (`kimi-k2:1t-cloud`). | 🟡 Moderate | Use `.lineLimit(1)` with `.truncationMode(.middle)`, or a short display name with the full ID in the picker. |
| iPhone list shows two inputs at the bottom: "Ask anything…" and "Search conversations". They look alike and compete. | 🟡 Moderate | Move search back to the top (`.searchable` in the nav bar drawer, collapsing). Keep a single bottom input for a new chat. |
| iPad sidebar has its own "Ask anything" input while the detail pane says "No Conversation Selected", so there are two places to type and the big empty pane gives no hint. | 🟡 Moderate | On iPad, drop the sidebar input. Make the empty detail state a real start screen with the input, the current model, and 3 suggested prompts. |
| "+" creates empty "New Chat" rows that persist ("No messages yet" ×2 on iPad). | 🟡 Moderate | Create the conversation only on the first send. Delete empty conversations when you leave them. |
| Conversation previews show raw markdown (`The **Apple Newton** was a **…`). | 🟡 Moderate | Strip markdown for previews. `AttributedString(markdown:)` → `String(characters)` works well. |
| Sidebar title is truncated to "Conver…" by four toolbar items (gear, Edit, +, sidebar toggle). | 🟢 Minor | Fold Edit into the swipe and long-press actions already present, and move Settings to the bottom of the sidebar or into a menu. |
| "Show Follow-Up Questions" is on by default, but follow-ups never appear: they are generated before the reply finishes. | 🟡 Moderate | Decide first. Either fix it (one extra request per reply, which costs money on paid models) or hide the toggle until it works. |

## Visual Hierarchy
- **What draws the eye first:** iPhone list: the large glowing provider icons. Chat: the two colored pickers in the second header, ahead of the conversation itself. In both cases the eye should land on the content.
- **Reading flow:** the chat reads well once you are in the messages. Bubbles have good padding, and assistant and user messages are distinct.
- **Emphasis:** Settings opens with "Your Stats / 1 day streak" above Providers. Setup matters more than gamification, so put Providers (or Choose a Model) first and move Stats lower.

## Consistency
| Element | Issue | Recommendation |
|---|---|---|
| Placeholder text | The animated rainbow gradient on "Ask anything…" differs from every other field and is hard to read. | Use a standard secondary placeholder, and keep color for the send button or the accent. |
| Icons | Provider icons are big glowing circles in the list, plain glyphs in Settings, and filled capsules in chat. | Pick one treatment: small tinted SF Symbols everywhere. |
| Text size | A custom A⁻² to A⁺² control sets a fixed point size (17 + offset×2) for chat only. | Use Dynamic Type (`.font(.body)`) so it follows the system setting. Keep the in-app offset as a relative adjustment if wanted. |
| Settings grouping | The "Feedback" section mixes haptics with follow-up questions, which are a chat behavior. | Group by what users think about: Models & Providers, Chat (system prompt, follow-ups), Display (text, keep screen on), History, Support. |

## Accessibility
- **Color contrast:** the model label under replies (`.tertiary`, caption2) and the rainbow placeholder likely fail 4.5:1. Use `.secondary` at a larger size.
- **Touch targets:** the main buttons look ≥44pt. Check the small "Copy / Notes" text buttons under replies and the follow-up chips.
- **VoiceOver:** several icon-only buttons have no label: the inspector toggle, the share button, the provider icons in rows, and the assistant avatar `cpu` image, which should be hidden from VoiceOver. Add `accessibilityLabel` and decorative hiding.
- **Dynamic Type:** chat text uses a fixed `.system(size:)` and won't scale with the accessibility text sizes (see Consistency).
- **Motion:** the rainbow `TimelineView` animation runs continuously. Respect `accessibilityReduceMotion`.

## Wording
- "No Conversation Selected / Select a conversation or create a new one" becomes "Start a new chat" with the input right there.
- "Auto-Save Conversations": is it ever off? If it's always on, remove it.
- Every new chat is named "New Chat" until the first message. Name it from the first message, which already happens, and don't show the empty ones.
- "On-Device" vs "On-Device (MLX)" vs "Neural Engine" (bug template): use one name everywhere.

## What Works Well
- The chat bubbles: readable line length, good padding, and clear user/assistant distinction.
- The "Ask anything" quick start from the list is a good idea, and a fast path into a chat.
- Settings is a clean grouped inset list that fits iOS conventions.
- Choose a Model (new in 2.1) is the right answer to the provider/model confusion. Make it *the* way to pick models.

## Priority Recommendations
1. **Rebuild iPad navigation as a real split view** with selection-driven detail and Settings in a sheet. This fixes issue #2 and removes the sidebar input and the empty "New Chat" rows.
2. **One header in chat.** The model name becomes a subtitle that opens Choose a Model, and the provider/inspector controls move into a menu. You get about 15–20% more screen for messages on iPhone.
3. **Accessibility basics:** Dynamic Type for chat text, labels on icon-only buttons, Reduce Motion for the rainbow, and higher-contrast metadata.
