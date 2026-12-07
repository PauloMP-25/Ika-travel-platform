"""Esquemas Pydantic del módulo `users`.

Nunca se expone `password_hash` en un esquema de respuesta.
"""

from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator

from src.modules.users.models import CategoriaTuristicaIca, UserRole

DOMINIOS_CORREO_VALIDOS = {
    "gmail.com",
    "googlemail.com",
    "outlook.com",
    "outlook.es",
    "hotmail.com",
    "hotmail.es",
    "live.com",
    "msn.com",
    "yahoo.com",
    "yahoo.es",
    "icloud.com",
    "me.com",
    "proton.me",
    "protonmail.com",
}


def es_dominio_correo_real(email: str) -> bool:
    if "@" not in email:
        return False
    dominio = email.strip().lower().split("@")[-1]
    if dominio in DOMINIOS_CORREO_VALIDOS:
        return True
    return dominio.endswith((".edu.pe", ".gob.pe", ".org.pe"))


class UserCreate(BaseModel):
    """Payload de registro (`POST /auth/register`)."""

    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    full_name: str = Field(min_length=1, max_length=120)
    phone: str | None = Field(default=None, max_length=32)
    preferred_language: str = Field(default="es", max_length=5, pattern=r"^(es|en)$")
    preferences: list[CategoriaTuristicaIca] = Field(default_factory=list)

    @field_validator("email")
    @classmethod
    def validar_dominio_real(cls, v: EmailStr) -> EmailStr:
        if not es_dominio_correo_real(str(v)):
            raise ValueError(
                "Usa un correo de un proveedor válido (Gmail, Outlook, Hotmail, Yahoo, iCloud o institucional .edu.pe / .gob.pe)."
            )
        return v


class UserLogin(BaseModel):
    """Payload de login (`POST /auth/login`)."""

    email: EmailStr
    password: str = Field(min_length=1, max_length=128)


class UserResponse(BaseModel):
    """Perfil público de usuario. Jamás incluye `password_hash`."""

    model_config = ConfigDict(from_attributes=True)

    id: UUID
    email: EmailStr
    full_name: str
    phone: str | None = None
    role: UserRole = UserRole.TOURIST
    preferred_language: str = "es"
    preferences: list[str] = Field(default_factory=list)
    created_at: datetime


class UserUpdate(BaseModel):
    """Actualización parcial del perfil (`PUT /users/me`)."""

    full_name: str | None = Field(default=None, min_length=1, max_length=120)
    phone: str | None = Field(default=None, max_length=32)
    preferred_language: str | None = Field(default=None, max_length=5, pattern=r"^(es|en)$")
    preferences: list[CategoriaTuristicaIca] | None = None


class TokenResponse(BaseModel):
    """Payload de respuesta tras autenticarse."""

    access_token: str
    token_type: str = "bearer"
    expires_in: int


class ForgotPasswordRequest(BaseModel):
    """Payload de `POST /auth/password/forgot` (RF-03).

    Solo se pide el correo: la respuesta es idéntica exista o no la cuenta.
    El correo se normaliza (minúsculas y sin espacios) en el servicio antes
    de tocar la base de datos.
    """

    email: EmailStr


class VerifyCodeRequest(BaseModel):
    """Payload de `POST /auth/password/verify-code` (RF-03 v2).

    `code` va **como string**: el código puede empezar por ceros
    (p. ej. `"003821"`), de modo que un entero lo destruiría.
    """

    email: EmailStr
    code: str = Field(min_length=6, max_length=6, pattern=r"^\d{6}$")


class ResetPasswordRequest(BaseModel):
    """Payload de `POST /auth/password/reset` (RF-03 v2).

    Solo la autorización temporal (emitida por `verify-code`) permite
    cambiar la contraseña. Misma política de contraseña que el registro
    (8 a 128 caracteres).
    """

    authorization: str = Field(min_length=20, max_length=512)
    new_password: str = Field(min_length=8, max_length=128)


class GoogleLoginRequest(BaseModel):
    """Payload del login con Google (`POST /auth/login/google`).

    `acepta_politica_datos` es obligatorio la primera vez que se crea la
    cuenta (RN de datos personales, Ley N° 29733).
    """

    id_token: str = Field(min_length=20, max_length=4096)
    preferred_language: Literal["es", "en"] | None = None
    acepta_politica_datos: bool = False


class SocialLoginRequest(GoogleLoginRequest):
    """Alias genérico `POST /auth/login/social` (hoy solo `google`)."""

    provider: Literal["google"] = "google"


class TokenSocialResponse(TokenResponse):
    """JWT emitido tras un login social; `es_nuevo_usuario` indica alta nueva."""

    es_nuevo_usuario: bool = False
