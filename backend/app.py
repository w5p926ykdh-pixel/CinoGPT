
import os
import httpx

from typing import Literal
from fastapi import FastAPI, Header, HTTPException
from pydantic import BaseModel, Field

HF_TOKEN = os.environ.get("HF_TOKEN", "")
APP_API_KEY = os.environ.get("APP_API_KEY", "")

HF_MODEL = os.environ.get(
    "HF_MODEL",
    "Qwen/Qwen2.5-7B-Instruct"
)

HF_URL = (
    "https://router.huggingface.co/v1/chat/completions"
)

app = FastAPI(
    title="CinoGPT API",
    version="1.0.0"
)


class Message(BaseModel):
    role: Literal["system", "user", "assistant"]
    content: str = Field(min_length=1, max_length=12000)


class ChatInput(BaseModel):
    messages: list[Message] = Field(
        min_length=1,
        max_length=30
    )


class ChatOutput(BaseModel):
    reply: str


@app.get("/health")
async def health():
    return {"status": "ok"}


@app.post("/chat", response_model=ChatOutput)
async def chat(
    body: ChatInput,
    x_app_key: str | None = Header(default=None)
):

    if not APP_API_KEY or not HF_TOKEN:
        raise HTTPException(
            status_code=503,
            detail="Backend is not configured."
        )

    if x_app_key is None or x_app_key != APP_API_KEY:
        raise HTTPException(
            status_code=401,
            detail="Invalid app key."
        )

    payload = {
        "model": HF_MODEL,
        "messages": [
            message.model_dump()
            for message in body.messages
        ],
        "max_tokens": 500,
        "temperature": 0.7,
        "stream": False
    }

    headers = {
        "Authorization": f"Bearer {HF_TOKEN}"
    }

    try:
        async with httpx.AsyncClient(
            timeout=110
        ) as client:

            response = await client.post(
                HF_URL,
                json=payload,
                headers=headers
            )

        if response.status_code >= 400:
            raise HTTPException(
                status_code=502,
                detail=(
                    "AI provider request failed. "
                    "Check model access and provider credits."
                )
            )

        data = response.json()

        reply = data["choices"][0]["message"]["content"]

        if not isinstance(reply, str) or not reply.strip():
            raise ValueError("Empty model response")

        return ChatOutput(reply=reply.strip())

    except HTTPException:
        raise

    except (
        httpx.HTTPError,
        KeyError,
        IndexError,
        ValueError,
        TypeError
    ):
        raise HTTPException(
            status_code=502,
            detail="Could not get a valid AI response."
        )
