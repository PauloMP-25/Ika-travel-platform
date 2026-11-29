"""Esquemas Pydantic del módulo `users`.

Nunca se expone `password_hash` en un esquema de respuesta.
"""

from datetime import datetime
from typing import Any, Literal
from uuid import UUID

from pydantic import (
    BaseModel,
    ConfigDict,
    EmailStr,
    Field,
    field_validator,
    model_validator,
)
from pydantic_core import PydanticCustomError

from src.modules.users.models import CategoriaTuristicaIca, UserRole
from src.modules.users.validacion import (
    NOMBRE_MAX,
    USERNAME_MAX,
    validar_nombre,
    validar_username,
)


class UserCreate(BaseModel):
    """Payload de registro (`POST /auth/register`)."""

    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    full_name: str = Field(min_length=1, max_length=120)
    phone: str | None = Field(default=None, max_length=32)
    preferred_language: str = Field(default="es", max_length=5, pattern=r"^(es|en)$")
    preferences: list[CategoriaTuristicaIca] = Field(default_factory=list)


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
    first_name: str | None = None
    last_name: str | None = None
    username: str | None = None
    phone: str | None = None
    role: UserRole = UserRole.TOURIST
    preferred_language: str = "es"
    preferences: list[str] = Field(default_factory=list)
    created_at: datetime


class UserUpdate(BaseModel):
    """Actualización parcial del perfil (`PUT /users/me`).

    Lista blanca estricta (`extra="forbid"`): cualquier campo no declarado
    (`email`, `role`, `is_active`, `password_hash`...) hace fallar la petición
    con 422 en lugar de ignorarse en silencio. El correo electrónico es
    inmutable tras crear la cuenta y se rechaza con un mensaje propio.
    """

    model_config = ConfigDict(extra="forbid")

    full_name: str | None = Field(default=None, min_length=1, max_length=120)
    first_name: str | None = Field(default=None, max_length=NOMBRE_MAX + 20)
    last_name: str | None = Field(default=None, max_length=NOMBRE_MAX + 20)
    username: str | None = Field(default=None, max_length=USERNAME_MAX + 10)
    phone: str | None = Field(default=None, max_length=32)
    preferred_language: str | None = Field(default=None, max_length=5, pattern=r"^(es|en)$")
    preferences: list[CategoriaTuristicaIca] | None = None

    @model_validator(mode="before")
    @classmethod
    def _rechazar_cambio_de_correo(cls, datos: Any) -> Any:
        if isinstance(datos, dict) and "email" in datos:
            raise PydanticCustomError(
                "correo_no_modificable",
                "El correo electrónico no puede modificarse.",
            )
        return datos

    @field_validator("first_name")
    @classmethod
    def _validar_nombres(cls, valor: str | None) -> str | None:
        return None if valor is None else validar_nombre(valor, "Los nombres")

    @field_validator("last_name")
    @classmethod
    def _validar_apellidos(cls, valor: str | None) -> str | None:
        return None if valor is None else validar_nombre(valor, "Los apellidos")

    @field_validator("username")
    @classmethod
    def _validar_username(cls, valor: str | None) -> str | None:
        return None if valor is None else validar_username(valor)


class TokenResponse(BaseModel):
    """Payload de respuesta tras autenticarse."""

    access_token: str
    token_type: str = "bearer"
    expires_in: int


class ForgotPasswordRequest(BaseModel):
    """Payload de `POST /auth/password/forgot` (RF-03).

    Solo se pide el correo: la respuesta es idéntica exista o no la cuenta.
    """

    email: EmailStr


class ResetPasswordRequest(BaseModel):
    """Payload de `POST /auth/password/reset` (RF-03)."""

    token: str = Field(min_length=10, max_length=512)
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
