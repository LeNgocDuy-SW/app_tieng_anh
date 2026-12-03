from typing import Literal

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, ConfigDict, Field

from backend.services.challenge_service import challenge_reply, evaluate_challenge
from backend.services.roleplay_service import RoleplayServiceError

router = APIRouter(prefix="/challenges", tags=["Communication Challenges"])


class ChallengeTurn(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)
    role: Literal["user", "assistant"]
    content: str = Field(min_length=1, max_length=4000)


class ChallengeRequest(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)
    challenge_id: str = Field(min_length=1, max_length=40)
    conversation_history: list[ChallengeTurn] = Field(default_factory=list, max_length=32)


class ChallengeReplyRequest(ChallengeRequest):
    user_message: str = Field(min_length=1, max_length=2000)


@router.post("/reply")
def reply(request: ChallengeReplyRequest):
    try:
        return challenge_reply(request.challenge_id, request.user_message, [turn.model_dump() for turn in request.conversation_history])
    except RoleplayServiceError as error:
        raise HTTPException(error.status_code, error.detail, headers={"Cache-Control": "no-store"}) from None


@router.post("/evaluate")
def evaluate(request: ChallengeRequest):
    try:
        return evaluate_challenge(request.challenge_id, [turn.model_dump() for turn in request.conversation_history])
    except RoleplayServiceError as error:
        raise HTTPException(error.status_code, error.detail, headers={"Cache-Control": "no-store"}) from None
