import json
import os
import unittest
from unittest.mock import AsyncMock, patch

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient

from backend.routers import realtime


OFFER = "v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n"
ANSWER = "v=0\r\no=- 2 2 IN IP4 127.0.0.1\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n"
TEST_KEY = "test-server-only-credential"


class RealtimeTests(unittest.TestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(realtime.router, prefix="/api/v1")
        self.client = TestClient(app)
        self.environment = patch.dict(
            os.environ,
            {
                "OPENAI_API_KEY": "",
                "GEMINI_API_KEY": "",
                "REALTIME_PROVIDER": "openai",
                "REALTIME_ALLOWED_ORIGINS": "",
                "OPENAI_REALTIME_MODEL": "gpt-realtime-2.1",
                "OPENAI_REALTIME_VOICE": "marin",
                "OPENAI_REALTIME_ALLOWED_ORIGINS": "http://127.0.0.1:5300,http://localhost:5300",
            },
        )
        self.environment.start()
        self.addCleanup(self.environment.stop)
        self.addCleanup(self.client.close)

    def _mock_upstream(self, response=None, error=None):
        client = AsyncMock()
        if error is not None:
            client.post.side_effect = error
        else:
            client.post.return_value = response
        context = AsyncMock()
        context.__aenter__.return_value = client
        factory = patch.object(realtime.httpx, "AsyncClient", return_value=context)
        factory.start()
        self.addCleanup(factory.stop)
        return client

    def test_missing_key_is_visible_without_exposing_credentials(self):
        status = self.client.get("/api/v1/realtime/status")
        self.assertEqual(status.json(), {
            "configured": False, "provider": "openai", "model": "gpt-realtime-2.1",
            "transport": "webrtc",
        })
        self.assertEqual(status.headers["cache-control"], "no-store")
        with patch.object(realtime.httpx, "AsyncClient") as upstream:
            response = self.client.post("/api/v1/realtime/call", json={"sdp": OFFER})
        self.assertEqual(response.status_code, 503)
        self.assertIn("backend/.env", response.json()["detail"])
        self.assertEqual(response.headers["cache-control"], "no-store")
        upstream.assert_not_called()

    def test_placeholder_key_is_not_configured(self):
        os.environ["OPENAI_API_KEY"] = "your_openai_api_key_here"
        self.assertFalse(self.client.get("/api/v1/realtime/status").json()["configured"])

    def test_unrelated_browser_origins_cannot_use_the_server_key(self):
        os.environ["OPENAI_API_KEY"] = TEST_KEY
        with patch.object(realtime.httpx, "AsyncClient") as upstream:
            for origin in ("https://unrelated.example", "null", "http://127.0.0.1:5300.unrelated.example"):
                with self.subTest(origin=origin):
                    headers = {"Origin": origin}
                    status = self.client.get("/api/v1/realtime/status", headers=headers)
                    call = self.client.post("/api/v1/realtime/call", json={"sdp": OFFER}, headers=headers)
                    self.assertEqual(status.status_code, 403)
                    self.assertEqual(call.status_code, 403)
                    self.assertEqual(call.headers["cache-control"], "no-store")
                    self.assertNotIn(TEST_KEY, call.text)
        upstream.assert_not_called()
        for origin in ("http://127.0.0.1:5300", "http://localhost:5300"):
            self.assertEqual(self.client.get("/api/v1/realtime/status", headers={"Origin": origin}).status_code, 200)

    def test_browser_origin_allowlist_is_configurable(self):
        os.environ["OPENAI_REALTIME_ALLOWED_ORIGINS"] = " https://practice.example, http://localhost:5400 "
        for origin in ("https://practice.example", "http://localhost:5400"):
            self.assertEqual(self.client.get("/api/v1/realtime/status", headers={"Origin": origin}).status_code, 200)
        self.assertEqual(self.client.get("/api/v1/realtime/status", headers={"Origin": "http://localhost:5300"}).status_code, 403)

    def test_invalid_or_oversized_request_never_contacts_openai(self):
        os.environ["OPENAI_API_KEY"] = TEST_KEY
        with patch.object(realtime.httpx, "AsyncClient") as upstream:
            for payload in (
                {"sdp": ""},
                {"sdp": "plain text"},
                {"sdp": "v=0\r\nm=video 9 RTP/AVP 96\r\n"},
                {"sdp": OFFER + "a" * 65_536},
                {"sdp": OFFER, "mission_words": ["word"] * 21},
                {"sdp": OFFER, "scenario": "a" * 501},
            ):
                with self.subTest(payload_field=list(payload)[-1]):
                    response = self.client.post("/api/v1/realtime/call", json=payload)
                    self.assertEqual(response.status_code, 422)
        upstream.assert_not_called()

    def test_success_keeps_key_on_server_and_configures_voice(self):
        os.environ["OPENAI_API_KEY"] = TEST_KEY
        os.environ["OPENAI_REALTIME_MODEL"] = "custom-realtime-model"
        os.environ["OPENAI_REALTIME_VOICE"] = "cedar"
        status = self.client.get("/api/v1/realtime/status")
        self.assertTrue(status.json()["configured"])
        self.assertNotIn(TEST_KEY, status.text)
        upstream = self._mock_upstream(httpx.Response(201, text=ANSWER))
        response = self.client.post(
            "/api/v1/realtime/call",
            json={
                "sdp": OFFER,
                "scenario": "Book a table",
                "role": "Restaurant host",
                "level": "B1",
                "mission_words": ["reservation", "tonight"],
                "opening": "Welcome! How can I help?",
            },
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.text, ANSWER)
        self.assertIn("application/sdp", response.headers["content-type"])
        self.assertEqual(response.headers["cache-control"], "no-store")
        self.assertNotIn(TEST_KEY, response.text)
        call = upstream.post.call_args
        self.assertEqual(call.args[0], "https://api.openai.com/v1/realtime/calls")
        self.assertEqual(call.kwargs["headers"]["Authorization"], f"Bearer {TEST_KEY}")
        self.assertEqual(call.kwargs["files"]["sdp"], (None, OFFER))
        session = json.loads(call.kwargs["files"]["session"][1])
        self.assertEqual(session["model"], "custom-realtime-model")
        self.assertEqual(session["output_modalities"], ["audio"])
        self.assertEqual(session["audio"]["output"]["voice"], "cedar")
        self.assertEqual(session["audio"]["input"]["transcription"]["language"], "en")
        self.assertEqual(session["audio"]["input"]["turn_detection"], {
            "type": "semantic_vad", "create_response": True, "interrupt_response": True,
        })
        self.assertIn('"learner_cefr_level": "B1"', session["instructions"])
        self.assertIn('"practice_words": ["reservation", "tonight"]', session["instructions"])
        self.assertNotIn(TEST_KEY, json.dumps(session))

    def test_upstream_errors_hide_private_diagnostics(self):
        os.environ["OPENAI_API_KEY"] = TEST_KEY
        for status, expected in ((401, 502), (403, 502), (429, 429), (500, 502)):
            with self.subTest(upstream_status=status):
                upstream = self._mock_upstream(httpx.Response(status, text=TEST_KEY))
                response = self.client.post("/api/v1/realtime/call", json={"sdp": OFFER})
                self.assertEqual(response.status_code, expected)
                self.assertNotIn(TEST_KEY, response.text)
                self.assertEqual(response.headers["cache-control"], "no-store")
                upstream.post.assert_awaited_once()

    def test_network_timeout_and_invalid_answer_are_actionable(self):
        os.environ["OPENAI_API_KEY"] = TEST_KEY
        for error, status in (
            (httpx.ReadTimeout(TEST_KEY), 504),
            (httpx.ConnectError(TEST_KEY), 502),
        ):
            with self.subTest(error=type(error).__name__):
                self._mock_upstream(error=error)
                response = self.client.post("/api/v1/realtime/call", json={"sdp": OFFER})
                self.assertEqual(response.status_code, status)
                self.assertNotIn(TEST_KEY, response.text)
        self._mock_upstream(httpx.Response(200, text="not an SDP answer"))
        response = self.client.post("/api/v1/realtime/call", json={"sdp": OFFER})
        self.assertEqual(response.status_code, 502)


if __name__ == "__main__":
    unittest.main()
