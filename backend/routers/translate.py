from fastapi import APIRouter
from pydantic import BaseModel
from backend.services.ai_service import AIService

router = APIRouter(prefix="/translate", tags=["Translator"])
ai_service = AIService()

class TranslateRequest(BaseModel):
    text: str
    source_lang: str = "vi"
    target_lang: str = "en"

@router.post("/analyze")
async def translate_and_analyze(request: TranslateRequest):
    return ai_service.translate_and_analyze(
        text=request.text,
        source_lang=request.source_lang,
        target_lang=request.target_lang
    )

