from typing import List, Dict, Any

class MockService:
    @staticmethod
    def assess_pronunciation(target_sentence: str) -> Dict[str, Any]:
        return {
            "target_sentence": target_sentence,
            "overall_score": 82,
            "cadence_wpm": 92,
            "main_tip": "Stress the second syllable [kwa-SAHN] and round your lips softly.",
            "words": [
                {"word": "I", "score": 95, "status": "green", "ipa": "/aɪ/", "tip": None},
                {"word": "would", "score": 95, "status": "green", "ipa": "/wʊd/", "tip": None},
                {"word": "like", "score": 95, "status": "green", "ipa": "/laɪk/", "tip": None},
                {"word": "a", "score": 95, "status": "green", "ipa": "/ə/", "tip": None},
                {
                    "word": "croissant",
                    "score": 45,
                    "status": "red",
                    "ipa": "/krwɑːˈsɒ̃/",
                    "tip": "French accentuation: soften the 'r' sound and stress the final syllable [kwa-SAHN]."
                },
                {"word": "and", "score": 72, "status": "yellow", "ipa": "/ænd/", "tip": "Connect smoothly with the next word."},
                {"word": "a", "score": 72, "status": "yellow", "ipa": "/ə/", "tip": None},
                {"word": "latte", "score": 72, "status": "yellow", "ipa": "/ˈlɑː.teɪ/", "tip": "Stress first syllable [LAH-tay]."}
            ]
        }

    @staticmethod
    def chat_roleplay(
        scenario: str,
        user_message: str,
        mission_words: List[str],
        history: List[Dict[str, str]]
    ) -> Dict[str, Any]:
        lower_msg = user_message.lower()
        used = [mw for mw in mission_words if mw.lower() in lower_msg]

        has_error = False
        corrected = user_message
        explanation = ""
        score = 92

        if "i go to" in lower_msg:
            has_error = True
            corrected = "I am flying to Tokyo."
            explanation = "Use present continuous ('am flying') or 'I'm traveling to' for scheduled upcoming flights."
            score = 85

        return {
            "ai_reply": "Certainly! I have seat 14A available for Tokyo Narita. May I also see your boarding pass or passport?",
            "audio_duration": "0:04",
            "mission_words_used": used,
            "grammar_feedback": {
                "has_error": has_error,
                "corrected_sentence": corrected,
                "explanation": explanation,
                "grammar_score": score
            },
            "suggested_hints": [
                "Here is my passport and ticket.",
                "I'd like a window seat please."
            ]
        }

    @staticmethod
    def translate_and_analyze(text: str, source_lang: str = "vi", target_lang: str = "en") -> Dict[str, Any]:
        vi = "Tôi muốn đặt một bàn cho hai người tối nay"
        en = "I'd like to book a table for two tonight."
        sample = vi if source_lang == "vi" else en
        if text.strip().rstrip(".!?").lower() != sample.rstrip(".!?").lower():
            return {"is_demo": True, "error": "Chưa kết nối dịch vụ dịch. Hãy cấu hình AI trong Hồ sơ để dịch câu mới."}
        if target_lang == "vi":
            return {"is_demo": True, "original_text": text, "translated_text": vi,
                    "chunks": ["Tôi muốn", "đặt một bàn", "cho hai người", "tối nay"],
                    "phrase_spotlight": "Book a table", "phrase_spotlight_meaning": "Đặt bàn",
                    "politeness_tip": "Dùng 'I'd like' để đưa ra yêu cầu lịch sự.", "sentence_anatomy": []}
        return {
            "is_demo": True,
            "original_text": text,
            "translated_text": "I'd like to book a table for two tonight.",
            "chunks": ["I'd like", "to book", "a table", "for two", "tonight"],
            "phrase_spotlight": "Book a table",
            "phrase_spotlight_meaning": "Đặt bàn\nTransitive verb phrase • Hospitality context",
            "politeness_tip": "'I'd like' is significantly softer and more courteous than 'I want' (tôi muốn) when ordering in restaurants or making reservations in English.",
            "sentence_anatomy": [
                {"chunk": "I'd like", "origin": "Tôi muốn (lịch sự)", "role": "Modal Phrase"},
                {"chunk": "to book", "origin": "đặt", "role": "Infinitive Verb"},
                {"chunk": "a table", "origin": "một bàn", "role": "Noun Object"},
                {"chunk": "for two", "origin": "cho hai người", "role": "Prep Phrase"},
                {"chunk": "tonight", "origin": "tối nay", "role": "Adverb of Time"}
            ]
        }

    @staticmethod
    def generate_curriculum(
        learning_goal: str,
        proficiency_level: str,
        interests: List[str],
        daily_commitment: str
    ) -> Dict[str, Any]:
        is_it = "IT" in learning_goal or "Coding & Tech" in interests
        daily_mins = 15
        try:
            daily_mins = int("".join(filter(str.isdigit, daily_commitment))) or 15
        except Exception:
            pass

        return {
            "curriculum_title": f"Lộ trình {learning_goal} ({proficiency_level})",
            "user_goal": learning_goal,
            "level": proficiency_level,
            "daily_minutes": daily_mins,
            "units": [
                {
                    "id": "U1",
                    "unit_number": 1,
                    "title": "UNIT 1: AGILE STANDUP & GREETINGS" if is_it else "UNIT 1: EVERYDAY GREETINGS & SMALL TALK",
                    "description": "Làm chủ các buổi họp Scrum và giao tiếp cơ bản" if is_it else "Làm quen và chào hỏi tự nhiên như người bản xứ",
                    "icon": "menu_book",
                    "color_theme": "green",
                    "nodes": [
                        {
                            "id": "L1",
                            "title": "L1 • Greetings & Sync",
                            "type": "lesson",
                            "is_completed": True,
                            "is_active": False,
                            "vocab_list": [],
                            "pronunciation_sentences": []
                        },
                        {
                            "id": "L2",
                            "title": "L2 • Task Status & Sprint",
                            "type": "lesson",
                            "is_completed": True,
                            "is_active": False,
                            "vocab_list": [],
                            "pronunciation_sentences": []
                        },
                        {
                            "id": "L3",
                            "title": "L3 • Handling Blockers",
                            "type": "lesson",
                            "is_completed": False,
                            "is_active": True,
                            "vocab_list": [
                                {
                                    "id": "1",
                                    "word": "Blocker",
                                    "part_of_speech": "noun",
                                    "ipa": "/ˈblɒk.ər/",
                                    "meaning": "Vấn đề gây tắc nghẽn tiến độ dự án",
                                    "example_sentence": "I have a blocker regarding third-party payment auth.",
                                    "example_translation": "Tôi đang bị nghẽn ở phần xác thực bên thứ ba.",
                                    "difficulty_level": "Good"
                                },
                                {
                                    "id": "2",
                                    "word": "Pull request",
                                    "part_of_speech": "noun phrase",
                                    "ipa": "/pʊl rɪˈkwest/",
                                    "meaning": "Yêu cầu gộp mã nguồn",
                                    "example_sentence": "Could you review my pull request?",
                                    "example_translation": "Bạn có thể xem pull request giúp tôi không?",
                                    "difficulty_level": "Easy"
                                }
                            ],
                            "pronunciation_sentences": [
                                {
                                    "sentence": "I resolved the authentication blocker yesterday",
                                    "ipa": "/aɪ rɪˈzɒlvd ðiː ɔːˌθen.tɪˈkeɪ.ʃən ˈblɒk.ər ˈjes.tə.deɪ/",
                                    "translation": "Tôi đã giải quyết xong vấn đề nghẽn xác thực hôm qua",
                                    "tip": "Nhấn trọng âm vào âm tiết thứ 3 [au-then-ti-CA-tion]."
                                }
                            ],
                            "roleplay_scenario": {
                                "scenario_title": "Daily Standup Meeting",
                                "ai_role": "Scrum Master",
                                "ai_opening_message": "Good morning team! How is sprint progress today?",
                                "mission_words": ["blocker", "pull request"],
                                "suggested_hints": ["I have no blockers today.", "Submitted my PR."]
                            }
                        },
                        {
                            "id": "chest_u1",
                            "title": "Bonus Chest",
                            "type": "chest",
                            "is_completed": False,
                            "is_active": False,
                            "vocab_list": [],
                            "pronunciation_sentences": []
                        },
                        {
                            "id": "L4",
                            "title": "L4 • Sprint Retrospective",
                            "type": "lesson",
                            "is_completed": False,
                            "is_active": False,
                            "vocab_list": [],
                            "pronunciation_sentences": []
                        },
                        {
                            "id": "L5",
                            "title": "L5 • Unit 1 Checkpoint",
                            "type": "checkpoint",
                            "is_completed": False,
                            "is_active": False,
                            "vocab_list": [],
                            "pronunciation_sentences": []
                        }
                    ]
                },
                {
                    "id": "U2",
                    "unit_number": 2,
                    "title": "UNIT 2: CODE REVIEWS & GIT" if is_it else "UNIT 2: ORDERING COFFEE & FOOD",
                    "description": "Góp ý PR văn minh và thảo luận code" if is_it else "Gọi đồ ăn uống và trò chuyện tại quán cà phê",
                    "icon": "code",
                    "color_theme": "blue",
                    "nodes": [
                        {"id": "L6", "title": "L6 • Git Branching", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L7", "title": "L7 • PR Comments", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L8", "title": "L8 • Refactoring", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "chest_u2", "title": "Bonus Chest", "type": "chest", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L9", "title": "L9 • Performance", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L10", "title": "L10 • Unit 2 Checkpoint", "type": "checkpoint", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []}
                    ]
                },
                {
                    "id": "U3",
                    "unit_number": 3,
                    "title": "UNIT 3: SYSTEM ARCHITECTURE & APIS" if is_it else "UNIT 3: AIRPORT & TRAVEL ESSENTIALS",
                    "description": "Thuyết trình kiến trúc microservice và database" if is_it else "Thủ tục sân bay, khách sạn và di chuyển",
                    "icon": "cloud",
                    "color_theme": "purple",
                    "nodes": [
                        {"id": "L11", "title": "L11 • REST vs GraphQL", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L12", "title": "L12 • Database Scaling", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L13", "title": "L13 • CI/CD Pipelines", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "chest_u3", "title": "Bonus Chest", "type": "chest", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L14", "title": "L14 • Post-Mortem", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L15", "title": "L15 • Unit 3 Checkpoint", "type": "checkpoint", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []}
                    ]
                },
                {
                    "id": "U4",
                    "unit_number": 4,
                    "title": "UNIT 4: TECH INTERVIEW & NEGOTIATION" if is_it else "UNIT 4: ADVANCED CONVERSATIONS",
                    "description": "Phỏng vấn kỹ thuật và đàm phán lương thưởng" if is_it else "Thảo luận chuyên sâu và chia sẻ quan điểm",
                    "icon": "workspace_premium",
                    "color_theme": "orange",
                    "nodes": [
                        {"id": "L16", "title": "L16 • Behavioral Interview", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L17", "title": "L17 • System Design Round", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L18", "title": "L18 • Salary Negotiation", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "chest_u4", "title": "Bonus Chest", "type": "chest", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L19", "title": "L19 • First 90 Days", "type": "lesson", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []},
                        {"id": "L20", "title": "L20 • Capstone Trophy", "type": "checkpoint", "is_completed": False, "is_active": False, "vocab_list": [], "pronunciation_sentences": []}
                    ]
                }
            ]
        }
