from fastapi import APIRouter, Form, UploadFile, File
from typing import Optional
from backend.services.ai_service import AIService

router = APIRouter(prefix="/pronunciation", tags=["Pronunciation"])
ai_service = AIService()

@router.post("/assess")
async def assess_pronunciation(
    target_sentence: str = Form(...),
    audio_file: Optional[UploadFile] = File(None)
):
    audio_bytes = None
    if audio_file:
        audio_bytes = await audio_file.read()
    return ai_service.assess_pronunciation(target_sentence=target_sentence, audio_bytes=audio_bytes)

