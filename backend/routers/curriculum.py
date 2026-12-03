from fastapi import APIRouter
from pydantic import BaseModel, Field
from typing import List
from backend.services.ai_service import AIService

router = APIRouter(prefix="/curriculum", tags=["Curriculum"])
ai_service = AIService()

class SurveyRequest(BaseModel):
    learning_goal: str
    proficiency_level: str
    interests: List[str] = Field(default_factory=list)
    daily_commitment: str
    quiz_answer_correct: bool = True

@router.post("/generate")
async def generate_curriculum(survey: SurveyRequest):
    return ai_service.generate_curriculum(
        learning_goal=survey.learning_goal,
        proficiency_level=survey.proficiency_level,
        interests=survey.interests,
        daily_commitment=survey.daily_commitment
    )

