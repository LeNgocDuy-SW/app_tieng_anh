# KẾ HOẠCH TRIỂN KHAI DỰ ÁN CAPYLINGO & BỘ PROMPT CHO ANTIGRAVITY

Tài liệu này chứa lộ trình kỹ thuật chi tiết và các câu lệnh (Prompt) được thiết kế riêng cho **Antigravity** nhằm chuyển đổi 5 màn hình UI sẵn có thành một ứng dụng học tiếng Anh hoàn chỉnh (Gamified AI English Learning App).

---

## PHẦN 1: TỔNG QUAN KIẾN TRÚC & LỘ TRÌNH (PROJECT ROADMAP)

### 1.1. Tech Stack Đề Xuất
* **Frontend (Mobile App):** Flutter (Dart), Material 3, Google Fonts (`Nunito` hoặc `Fredoka`).
* **State Management & Routing:** `flutter_riverpod` (hoặc `bloc`) + `go_router` để điều hướng 5 màn hình.
* **Audio & Voice (Frontend):** `record` (thu âm giọng đọc chuẩn WAV/PCM 16kHz), `just_audio` (phát âm thanh mẫu & giọng AI).
* **Local Storage:** `shared_preferences` hoặc `hive` / `isar` (lưu Streak, điểm kinh nghiệm XP, và danh sách từ vựng Flashcard SRS).
* **Backend API (AI Server):** Python **FastAPI** (xử lý chấm điểm phát âm, hội thoại AI Role-play, và dịch phân tích cấu trúc câu).

### 1.2. Các Giai Đoạn Triển Khai (5 Phases)
* **Phase 1: Chuẩn hóa UI System & Điều hướng (UI Refactoring & Routing)**
  * Tách các thành phần dùng chung chuẩn phong cách Duolingo (`DuoButton`, `DuoCard`, `DuoProgressBar`, `TopStatBar`).
  * Kết nối 5 màn hình bằng Bottom Navigation Bar và Router.
* **Phase 2: Quản lý trạng thái & Gamification (State & Local Data)**
  * Xây dựng hệ thống tính điểm Streak, Gems, Hearts (Năng lượng), tiến độ mở khóa bài học trên bản đồ.
  * Xây dựng logic lật thẻ Flashcard và thuật toán lặp lại ngắt quãng (SRS: Hard / Good / Easy).
* **Phase 3: Xây dựng Backend AI với Python FastAPI**
  * Endpoint 1: `/api/pronunciation/assess` (Nhận file âm thanh + câu mẫu -> Trả về điểm tổng và điểm từng từ Xanh/Vàng/Đỏ kèm IPA).
  * Endpoint 2: `/api/chat/roleplay` (Hội thoại nhập vai AI -> Trả về câu trả lời, audio TTS, sửa lỗi ngữ pháp và kiểm tra từ khóa nhiệm vụ).
  * Endpoint 3: `/api/translate/analyze` (Dịch câu -> Trả về bản dịch, tách chip từ vựng, giải thích ngữ pháp/idiom).
* **Phase 4: Tích hợp Audio & Kết nối API vào 5 Màn hình**
  * Gắn chức năng thu âm thực tế vào Màn hình 2 (Luyện đọc) và Màn hình 3 (Chat AI).
  * Liên kết luồng dữ liệu: Lưu từ mới từ Màn hình 5 (Dịch) -> Tự động xuất hiện ở Màn hình 4 (Flashcard) -> Đưa vào nhiệm vụ ở Màn hình 3 (AI Role-play).
* **Phase 5: Hiệu ứng Âm thanh, Hoạt ảnh & Hoàn thiện (Polish & Gamification UX)**
  * Thêm hiệu ứng rung (Haptic Feedback), âm thanh khi chọn đúng/sai, và hoạt ảnh cho Mascot Capybara.

---

## PHẦN 2: BỘ PROMPT CHI TIẾT ĐỂ DÁN VÀO ANTIGRAVITY

> **Cách sử dụng hiệu quả nhất:**
> 1. Lưu file này vào thư mục gốc của project dưới tên `PLAN.md`.
> 2. Copy **Master System Prompt** bên dưới gửi cho Antigravity trước để nó hiểu toàn bộ ngữ cảnh.
> 3. Sau đó, gửi lần lượt từng **Prompt theo Phase** để Antigravity code sạch, không bị quá tải hay sinh lỗi.

---

### BƯỚC 0: MASTER SYSTEM PROMPT (Khởi tạo ngữ cảnh cho Antigravity)
*Copy đoạn này dán vào khung chat của Antigravity đầu tiên:*

```text
You are an Expert Full-Stack Mobile Developer specializing in Flutter and Python FastAPI. 
We are building "CapyLingo", a gamified AI-powered English learning mobile app inspired by Duolingo's tactile 3D UI/UX.

CURRENT STATE:
I have already created the 5 core UI screens:
1. Home & Adventure Map Screen (Learning path, user stats: Streak, Gems, Hearts).
2. AI Pronunciation Coach Screen (Word-level color-coded accuracy feedback: Green >85%, Yellow 60-85%, Red <60%, IPA, audio recording).
3. AI Role-play Chat Screen (Scenario-based voice/text chat, mission word tracker, inline grammar correction card).
4. Interactive Vocabulary & SRS Flashcard Screen (3D flip card, audio/mic buttons, Hard/Good/Easy spaced repetition rating).
5. Smart Sentence Translator Screen (Translation, clickable word chips, AI grammar/idiom breakdown, "+ Save to Flashcards" action).

YOUR GOAL:
Help me transform these 5 static/prototype screens into a fully functional, production-ready application following a strict modular architecture. 

First, please inspect my workspace directory to understand the current file structure of the 5 screens I created, list what you see, and confirm you are ready for Phase 1. Do not rewrite working UI unnecessarily—preserve the Duolingo 3D tactile design system.
```

---

### PHASE 1 PROMPT: Chuẩn hóa Design System & Luồng điều hướng (Navigation)
*Sau khi Antigravity đã đọc xong cấu trúc file của bạn, hãy dán prompt này:*

```text
Let's execute PHASE 1: UI Architecture, Reusable Duolingo Components, and Navigation.

Tasks:
1. Inspect the 5 existing screens and extract common Duolingo-style UI elements into a `core/widgets/` directory:
   - `DuoButton`: Reusable tactile 3D button with a 2px border, 4px solid bottom lip shadow, and physical press-down animation (translates Y by 4px on tap down) + HapticFeedback.
   - `DuoCard`: Chunky container with rounded corners (16-24px), 2px border, and 4px bottom lip shadow.
   - `TopStatsBar`: Sticky header displaying Streak (Orange), Gems (Blue), and Hearts (Red).
2. Set up clean navigation connecting all 5 screens:
   - Create a Main Scaffold with a custom gamified Bottom Navigation Bar containing 4 main tabs: Home (Map), Vocab (Flashcards), AI Buddy (Role-play Chat), and Translator.
   - Configure routing so clicking an active node on the "Home & Adventure Map" opens the "AI Pronunciation Coach Screen" as a full-screen lesson modal with a working close ("X") button and progress bar.
3. Ensure all screens compile cleanly without any broken imports or layout overflow issues.
```

---

### PHASE 2 PROMPT: Quản lý Trạng thái, Gamification & Luồng dữ liệu nội bộ (Local State & Killer Flow)
*Dùng prompt này để làm cho app có khả năng tương tác thật ngay trên máy trước khi nối AI:*

```text
Let's execute PHASE 2: State Management, Gamification Logic, and Cross-Screen Data Flow.

Tasks:
1. Create a centralized State Management layer (using Riverpod or Provider/Bloc matching the project setup) with the following stores/notifiers:
   - `UserStatsNotifier`: Tracks `streakCount`, `gemsCount`, `heartsCount` (max 5), and `completedLessonIds`. Completing a pronunciation lesson increases XP/Gems and unlocks the next node on the Home Map.
   - `VocabularyNotifier`: Manages a list of `VocabWord` models (`id`, `word`, `ipa`, `partOfSpeech`, `meaning`, `exampleSentence`, `nextReviewDate`, `difficultyLevel`). Pre-populate it with 5 sample words.
2. Implement the Interactive Flashcard & SRS Logic (Screen 4):
   - Add smooth 3D card flip animation when tapping the card or after speaking the word.
   - Make the "Hard (1m)", "Good (1d)", and "Easy (4d)" buttons functional: update the word's SRS scheduling, animate to the next card in the deck, and show a celebratory summary card when the daily review is finished.
3. Implement the "Killer Flow" connection between Screen 5, Screen 4, and Screen 3:
   - On Screen 5 (Translator), when the user taps "+ Save to Flashcards" on a word chip or phrase, actually add that word into `VocabularyNotifier` and show a playful toast/snackbar ("Saved to Flashcards! +5 Gems").
   - On Screen 3 (AI Role-play), dynamically pull 2 recently saved/learned words from `VocabularyNotifier` and set them as the active "Mission Words" in the yellow mission banner. When the user types or speaks a message containing those words, automatically mark the mission progress (e.g., 1/2 -> 2/2 completed) with a visual highlight!
```

---

### PHASE 3 PROMPT: Xây dựng Backend Python FastAPI (Chấm điểm phát âm, Chat AI & Dịch thuật)
*Dùng prompt này để Antigravity tự tạo thư mục `backend/` với đầy đủ API thông minh:*

```text
Let's execute PHASE 3: Build the Python FastAPI Backend for AI Features.

Create a `backend/` folder in the project root with a modular FastAPI application (`main.py`, `routers/`, `schemas/`, `services/`, `requirements.txt`, `.env.example`).

Implement 3 core API endpoints using Gemini API (`google-genai` SDK with `gemini-2.5-flash`) and Speech processing:

1. `POST /api/v1/pronunciation/assess`
   - Input: `multipart/form-data` with `audio_file` (WAV/M4A) and `target_sentence` (string).
   - Logic: Transcribe and analyze pronunciation against `target_sentence` down to the word and phoneme level. Calculate an `overall_score` (0-100) and return a list of words where each word has:
     - `word`: string
     - `score`: int (0-100)
     - `status`: "green" (>=85), "yellow" (60-84), or "red" (<60)
     - `ipa`: phonetic transcription string
     - `tip`: coaching tip if the word is yellow/red (e.g., "Stress the second syllable").
   - Also include a fallback/mock mode toggle in `.env` (`USE_MOCK_AI=true/false`) so I can test the UI immediately even before adding API keys.

2. `POST /api/v1/chat/roleplay`
   - Input JSON: `scenario` (string), `conversation_history` (list), `user_message` (string), `mission_words` (list of strings).
   - Logic: Prompt Gemini to stay in character (e.g., Barista, Airport Staff) and return a strict JSON response:
     - `ai_reply`: Natural in-character response (short, conversational).
     - `grammar_feedback`: `{ "has_error": bool, "corrected_sentence": string, "explanation": string, "grammar_score": int }`.
     - `mission_words_used`: list of mission words detected in `user_message`.
     - `suggested_hints`: list of 2 short reply ideas if the user gets stuck.

3. `POST /api/v1/translate/analyze`
   - Input JSON: `text` (string), `source_lang` ("vi" or "en"), `target_lang` ("en" or "vi").
   - Logic: Return strict JSON:
     - `translated_text`: main natural translation.
     - `word_chips`: array of segmented words/phrases with their individual meanings and IPA.
     - `grammar_breakdown`: list of key idioms/structures and politeness tips.
```

---

### PHASE 4 PROMPT: Kết nối Thu âm Giọng nói (Audio/Mic) & Tích hợp API vào Frontend
*Dùng prompt này để nối ứng dụng với Backend và kích hoạt microphone:*

```text
Let's execute PHASE 4: Audio Recording, TTS Playback, and API Integration.

Tasks:
1. Create an `ApiClient` service in the frontend to connect to our FastAPI backend endpoints (`/pronunciation/assess`, `/chat/roleplay`, `/translate/analyze`) with proper loading states and error handling.
2. Integrate Microphone Recording & Audio Playback:
   - Create an `AudioService` handling microphone permissions, voice recording (for Screen 2 and Screen 3), and Text-to-Speech (TTS) playback for native pronunciation (Screen 2, Screen 3, Screen 4, Screen 5).
3. Wire up Screen 2 (AI Pronunciation Coach):
   - When the user taps the giant purple Microphone button, start recording with a pulsing soundwave animation. Tap again to stop and send to `/api/v1/pronunciation/assess`.
   - Render the returned word-level assessment dynamically: color each word Green, Yellow, or Red. When the user taps a Red/Yellow word, pop up the specific `ipa` and `tip` tooltip card and allow playing the native audio for just that word.
4. Wire up Screen 3 (AI Role-play Chat) & Screen 5 (Translator):
   - Connect the chat input (voice & text) on Screen 3 to `/api/v1/chat/roleplay`, rendering the AI message bubble and the purple/yellow Grammar Feedback card beneath the user's message.
   - Connect Screen 5 input to `/api/v1/translate/analyze`, rendering dynamic clickable word chips and grammar breakdown cards.
```

---

### PHASE 5 PROMPT: Hoàn thiện Gamification, Biểu cảm Mascot & Kiểm thử (Polish & QA)
*Bước cuối cùng để làm cho app mượt và sống động chuẩn Duolingo:*

```text
Let's execute PHASE 5: Gamification Polish, Mascot States, and Final QA.

Tasks:
1. Dynamic Capybara Mascot States:
   - Create a `CapyMascotWidget` that changes expression/state based on user actions:
     - `idle` (chill smiling), `listening` (wearing headphones/leaning in when mic is recording), `celebrating` (jumping/stars when pronunciation score >= 85% or mission completed), and `encouraging` (holding pointer when score < 60%).
2. Lesson Completion Celebration Modal:
   - When the user finishes a pronunciation session or completes all mission words in AI Role-play, show a Duolingo-style "Lesson Complete!" reward screen showing Accuracy %, Gems earned (+20), and Streak animation.
3. Code Review & Cleanup:
   - Check all 5 screens for smooth transitions, loading skeletons/spinners during AI calls, and verify there are no console errors.
```