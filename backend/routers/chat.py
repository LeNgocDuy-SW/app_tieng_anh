from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, ConfigDict, Field
from typing import List, Dict
from backend.services.ai_service import AIService
from backend.services.roleplay_service import RoleplayServiceError

router = APIRouter(prefix="/chat", tags=["AI Role-play Chat"])
ai_service = AIService()

class RoleplayRequest(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    scenario: str = Field(default="Airport Check-in Counter", max_length=500)
    user_message: str = Field(min_length=1, max_length=8_000)
    mission_words: List[str] = Field(default_factory=list, max_length=20)
    conversation_history: List[Dict[str, str]] = Field(default_factory=list)

@router.post("/roleplay")
def chat_roleplay(request: RoleplayRequest):
    # The synchronous HTTP client runs in FastAPI's worker pool, leaving the
    # event loop free for realtime calls while a roleplay reply is generated.
    try:
        return ai_service.chat_roleplay(
            scenario=request.scenario,
            user_message=request.user_message,
            mission_words=request.mission_words,
            history=request.conversation_history
        )
    except RoleplayServiceError as error:
        raise HTTPException(
            status_code=error.status_code,
            detail=error.detail,
            headers={"Cache-Control": "no-store"},
        ) from None

