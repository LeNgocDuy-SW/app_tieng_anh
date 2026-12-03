# CapyLingo

Ứng dụng Flutter học tiếng Anh: lộ trình, từ vựng, phát âm, hội thoại và dịch thuật.

## Chạy dự án

Cài các gói cần thiết:

```powershell
flutter pub get
python -m pip install -r backend/requirements.txt
```

Terminal thứ nhất chạy backend:

```powershell
python -m uvicorn backend.main:app --host 127.0.0.1 --port 8010
```

Terminal thứ hai chạy app:

```powershell
flutter run -d chrome --web-port 5300 --dart-define=API_BASE_URL=http://127.0.0.1:8010
```

Hoặc phục vụ bản web đã build trong `build/web`:

```powershell
python -m http.server 5300 --bind 127.0.0.1 --directory build/web
```

Giao diện: `http://127.0.0.1:5300`. API: `http://127.0.0.1:8010`. API docs: `http://127.0.0.1:8010/docs`.

Cổng 8010 tránh xung đột với các dịch vụ khác trên máy đang dùng 8000–8004. Địa chỉ localhost chỉ dành cho trình duyệt trên chính máy chạy server.

`USE_MOCK_AI=true` chỉ giữ chế độ dữ liệu mẫu của lộ trình, dịch thuật và chấm phát âm cũ. Hội thoại luyện nói luôn yêu cầu AI thật; server chạy không đồng nghĩa đã cấu hình key hoặc còn hạn mức API.

## Hội thoại theo từng lượt với Gemini

Trong **Luyện nói**, nhập câu hoặc dùng micro để gửi nội dung nhận dạng giọng nói. Gemini trả lời dựa trên câu vừa nói, tình huống và lịch sử hội thoại. Khi không kết nối được AI, ứng dụng báo lỗi để thử lại, không tự thay bằng một câu trả lời soạn sẵn.

Cấu hình theo một trong hai cách:

- **Qua backend:** điền `GEMINI_API_KEY` trong `backend/.env` theo mẫu `backend/.env.example`, rồi khởi động lại backend. Endpoint `/api/v1/chat/roleplay` gọi Gemini qua HTTP; không phụ thuộc gói `google-genai` cho hội thoại. `GEMINI_MODEL` mặc định là model cố định `gemini-3.5-flash-lite` và có thể đổi sang model mà key của bạn được phép dùng. `USE_MOCK_AI` không chuyển endpoint này sang trả lời mẫu.
- **Qua ứng dụng:** nhập Gemini API key trong **Hồ sơ** để dùng kết nối Gemini khi backend chưa được cấu hình hoặc không khả dụng. Không nhập OpenAI key vào trường Gemini.

Chế độ từng lượt chuyển lời nói thành chữ trước khi gửi AI. `GEMINI_MODEL` dùng cho câu trả lời hội thoại chữ, độc lập với model âm thanh `GEMINI_LIVE_MODEL`. Để đối thoại âm thanh liên tục bằng cùng Gemini key ở backend, dùng **Nói chuyện trực tiếp** bên dưới.

Nếu model đang quá tải, backend trả HTTP `503` với hướng dẫn thử lại sau; đây không phải lỗi API key. Lỗi key hoặc quyền dùng model có thông báo riêng, còn HTTP `504` cho biết AI phản hồi quá lâu. Không thay key chỉ vì gặp thông báo quá tải. Khi đổi `GEMINI_MODEL` trong `backend/.env`, cần khởi động lại backend để nạp cấu hình mới.

## Luyện nói trực tiếp với Gemini Live

Trên Chrome/Edge, mở **Luyện nói → Nói chuyện trực tiếp** để hội thoại bằng giọng nói với AI. App tự nhận lượt nói, phát câu trả lời, cho phép ngắt lời, tắt/bật micro và kết thúc cuộc gọi. Bản chép lời xuất hiện trong hội thoại; từ nhiệm vụ chỉ tính từ lời người học. Chuyển tab hoặc đổi bài sẽ kết thúc cuộc gọi và tắt micro. Chế độ này hiện hỗ trợ bản web; các nền tảng khác tiếp tục dùng luyện từng câu.

1. Điền Google Gemini API key vào `GEMINI_API_KEY` trong `backend/.env`. File cấu hình này được ưu tiên hơn biến môi trường kế thừa. Key cần có quyền và hạn mức dùng Gemini Live; key chỉ nhập trong Hồ sơ của app chưa cấu hình được proxy giọng nói ở backend.
2. Đặt `REALTIME_PROVIDER=gemini` hoặc để trống để tự chọn Gemini khi có key. `GEMINI_LIVE_MODEL` mặc định `gemini-3.8-live`, `GEMINI_LIVE_VOICE` mặc định `Kore`. Model hội thoại chữ `GEMINI_MODEL` là cấu hình riêng.
3. Cài dependencies backend, khởi động lại backend rồi mở app ở `http://127.0.0.1:5300`. Trên máy này có thể dùng `py -3.14 -m uvicorn backend.main:app --host 127.0.0.1 --port 8010`.
4. Chọn **Nói chuyện trực tiếp** và cho phép micro. Nếu chưa cấu hình hoặc kết nối thất bại, vẫn có thể luyện từng câu hay nhập chữ.

Giọng nói Gemini đi qua WebSocket `/api/v1/realtime/gemini` trên backend theo [Gemini Live API](https://aistudio.google.com/docs/live-api/get-started-websocket). Key không được gửi xuống trình duyệt. Backend tự tạo hướng dẫn bài học, giọng nói và cấu hình nhận diện lượt; trình duyệt chỉ gửi âm thanh PCM hoặc lời người học. Không chuyển sang câu trả lời mẫu hoặc nhà cung cấp khác khi phiên kết nối lỗi.

Endpoint `/api/v1/realtime/status` trả `configured`, `provider`, `model` và `transport`; `configured` chỉ xác nhận đã điền key, không xác nhận quyền dùng model hoặc hạn mức còn lại. `USE_MOCK_AI` không ảnh hưởng đến các cuộc trò chuyện trực tiếp.

Origin web được phép mặc định là `http://127.0.0.1:5300` và `http://localhost:5300`; cấu hình `REALTIME_ALLOWED_ORIGINS` khi đổi địa chỉ. Cấu hình cũ `OPENAI_REALTIME_ALLOWED_ORIGINS` vẫn được dùng khi chưa đặt biến mới. Backend hiện dành cho máy phát triển ở loopback; trước khi đưa lên mạng cần xác thực người dùng và giới hạn sử dụng API. Micro trên web cần localhost hoặc HTTPS.

### Tùy chọn OpenAI Realtime

Nếu dùng API key do OpenAI trực tiếp phát hành, đặt `REALTIME_PROVIDER=openai` và `OPENAI_API_KEY` trong `backend/.env`, rồi khởi động lại backend. Key của dịch vụ trung gian không tự dùng được ở OpenAI hoặc Gemini. Cần có API billing riêng; [ChatGPT và API thanh toán riêng](https://help.openai.com/en/articles/9039756-billing-settings-in-chatgpt-vs-platform). OpenAI vẫn dùng WebRTC qua `/api/v1/realtime/call`; `OPENAI_REALTIME_MODEL` mặc định `gpt-realtime-2.1`, `OPENAI_REALTIME_VOICE` mặc định `marin`.

Kiểm tra tích hợp không gọi API tính phí:

```powershell
py -3.14 -m unittest discover -s backend/tests -v
node --test test/realtime_voice_js_test.cjs
flutter test test/realtime_chat_test.dart
```

## Thiết kế và kiểm tra

Theme nằm ở `lib/core/theme/`. Font Roboto đóng gói offline dưới tên `CapySans`, kèm giấy phép tại `assets/fonts/roboto_license.txt`. Desktop từ 1000px có sidebar; từ 1320px có thêm góc tiến độ. Mobile dùng thanh điều hướng dưới. Tùy chọn giảm chuyển động ở màn chào và hồ sơ, đồng thời tôn trọng tùy chọn hệ điều hành.

```powershell
flutter analyze
flutter test
flutter build web
```

`test/ui_responsive_test.dart` kiểm tra màn chào và năm tab tại 320, 390, 768, 1440px. Bản sao mã nguồn trước đợt chỉnh giao diện nằm ở `.ui-backup/before-redesign/` trên máy này.
