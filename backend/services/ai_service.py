import os
import json
from typing import List, Dict, Any, Optional
from backend.services.mock_service import MockService
from backend.services.roleplay_service import generate_roleplay_reply

class AIService:
    def __init__(self):
        self.api_key = os.getenv("GEMINI_API_KEY", "")
        self.use_mock = os.getenv("USE_MOCK_AI", "true").lower() in ("true", "1", "yes")

    def assess_pronunciation(self, target_sentence: str, audio_bytes: Optional[bytes] = None) -> Dict[str, Any]:
        if self.use_mock or not self.api_key:
            return MockService.assess_pronunciation(target_sentence)

        try:
            from google import genai
            client = genai.Client(api_key=self.api_key)

            prompt = f"""
            Analyze the pronunciation for the English target sentence: "{target_sentence}".
            Return a valid JSON object matching this schema:
            {{
              "target_sentence": "{target_sentence}",
              "overall_score": 85,
              "cadence_wpm": 90,
              "main_tip": "Advice string",
              "words": [
                 {{
                   "word": "word_here",
                   "score": 90,
                   "status": "green" (>=85) | "yellow" (60-84) | "red" (<60),
                   "ipa": "/.../",
                   "tip": "optional string or null"
                 }}
              ]
            }}
            Only return the JSON.
            """

            response = client.models.generate_content(
                model='gemini-1.5-flash',
                contents=prompt,
            )
            raw = response.text.strip().replace("```json", "").replace("```", "")
            return json.loads(raw)
        except Exception:
            return MockService.assess_pronunciation(target_sentence)

    def chat_roleplay(
        self,
        scenario: str,
        user_message: str,
        mission_words: List[str],
        history: List[Dict[str, str]]
    ) -> Dict[str, Any]:
        return generate_roleplay_reply(scenario, user_message, mission_words, history)

    def translate_and_analyze(self, text: str, source_lang: str = "vi", target_lang: str = "en") -> Dict[str, Any]:
        if self.use_mock or not self.api_key:
            return MockService.translate_and_analyze(text, source_lang, target_lang)

        try:
            from google import genai
            client = genai.Client(api_key=self.api_key)

            prompt = f"""
            Translate and analyze the sentence: "{text}" from {source_lang} to {target_lang}.
            Break down chunks for Vietnamese learners studying English.
            Return a strict JSON object:
            {{
               "original_text": "{text}",
               "translated_text": "Natural translation",
               "chunks": ["chunk1", "chunk2", "chunk3"],
               "phrase_spotlight": "Key idiom or phrase",
               "phrase_spotlight_meaning": "Meaning in Vietnamese",
               "politeness_tip": "Tip on politeness nuance",
               "sentence_anatomy": [
                  {{"chunk": "chunk1", "origin": "Vietnamese meaning", "role": "Grammar role"}}
               ]
            }}
            Only return raw JSON.
            """

            response = client.models.generate_content(
                model='gemini-1.5-flash',
                contents=prompt,
            )
            raw = response.text.strip().replace("```json", "").replace("```", "")
            return json.loads(raw)
        except Exception:
            return MockService.translate_and_analyze(text, source_lang, target_lang)

    def generate_curriculum(
        self,
        learning_goal: str,
        proficiency_level: str,
        interests: List[str],
        daily_commitment: str
    ) -> Dict[str, Any]:
        if self.use_mock or not self.api_key:
            return MockService.generate_curriculum(learning_goal, proficiency_level, interests, daily_commitment)

        try:
            from google import genai
            client = genai.Client(api_key=self.api_key)

            prompt = f"""
            Design a comprehensive 4-Unit gamified personalized English learning curriculum for a Vietnamese learner.
            - Goal: {learning_goal}
            - Level: {proficiency_level}
            - Interests: {interests}
            - Daily time commitment: {daily_commitment}

            Generate a complete structured JSON response with 4 full Units (U1: green, U2: blue, U3: purple, U4: orange) matching this schema:
            {{
              "curriculum_title": "string",
              "user_goal": "{learning_goal}",
              "level": "{proficiency_level}",
              "daily_minutes": 15,
              "units": [
                {{
                  "id": "U1",
                  "unit_number": 1,
                  "title": "UNIT 1: ...",
                  "description": "Short description in Vietnamese",
                  "icon": "menu_book",
                  "color_theme": "green",
                  "nodes": [
                    {{
                      "id": "L1",
                      "title": "L1 • Greetings",
                      "type": "lesson",
                      "is_completed": true,
                      "is_active": false,
                      "vocab_list": [],
                      "pronunciation_sentences": []
                    }},
                    {{
                      "id": "L2",
                      "title": "L2 • Core Concepts",
                      "type": "lesson",
                      "is_completed": true,
                      "is_active": false,
                      "vocab_list": [],
                      "pronunciation_sentences": []
                    }},
                    {{
                      "id": "L3",
                      "title": "L3 • Active Practice",
                      "type": "lesson",
                      "is_completed": false,
                      "is_active": true,
                      "vocab_list": [
                        {{
                          "id": "1",
                          "word": "string",
                          "part_of_speech": "noun/verb",
                          "ipa": "/.../",
                          "meaning": "Nghĩa tiếng Việt",
                          "example_sentence": "English sentence",
                          "example_translation": "Câu dịch tiếng Việt",
                          "difficulty_level": "Good"
                        }}
                      ],
                      "pronunciation_sentences": [
                        {{
                          "sentence": "English practice sentence",
                          "ipa": "/.../",
                          "translation": "Bản dịch",
                          "tip": "Mẹo phát âm cho người Việt"
                        }}
                      ],
                      "roleplay_scenario": {{
                        "scenario_title": "Scenario Name",
                        "ai_role": "AI Partner Role",
                        "ai_opening_message": "Opening question",
                        "mission_words": ["word1", "word2"],
                        "suggested_hints": ["Hint 1", "Hint 2"]
                      }}
                    }},
                    {{
                      "id": "chest_u1",
                      "title": "Bonus Chest",
                      "type": "chest",
                      "is_completed": false,
                      "is_active": false,
                      "vocab_list": [],
                      "pronunciation_sentences": []
                    }},
                    {{
                      "id": "L4",
                      "title": "L4 • Advanced Practice",
                      "type": "lesson",
                      "is_completed": false,
                      "is_active": false,
                      "vocab_list": [],
                      "pronunciation_sentences": []
                    }},
                    {{
                      "id": "L5",
                      "title": "L5 • Checkpoint",
                      "type": "checkpoint",
                      "is_completed": false,
                      "is_active": false,
                      "vocab_list": [],
                      "pronunciation_sentences": []
                    }}
                  ]
                }}
              ]
            }}
            Provide all 4 units (U1, U2, U3, U4) each with 5-6 nodes. Return ONLY raw valid JSON.
            """

            response = client.models.generate_content(
                model='gemini-1.5-flash',
                contents=prompt,
            )
            raw = response.text.strip().replace("```json", "").replace("```", "")
            return json.loads(raw)
        except Exception:
            return MockService.generate_curriculum(learning_goal, proficiency_level, interests, daily_commitment)


