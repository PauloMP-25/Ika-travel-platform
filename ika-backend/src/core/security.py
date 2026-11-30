"""Primitivas de seguridad: hasheo de contraseñas y tokens JWT."""

import hashlib
import hmac
import os
import secrets
from datetime import datetime, timedelta, timezone
from uuid import UUID, uuid4

import jwt
from passlib.context import CryptContext

from src.modules.users.exceptions import InvalidCredentialsException

# TODO(Paulo): migrar estas tres variables a `src.core.config.Settings` en
# cuanto se amplíe. Hoy se leen del entorno para no tocar `config.py`.
SECRET_KEY = os.getenv("SECRET_KEY", "dev-secret-key-cambiar-antes-de-produccion")
ALGORITHM = os.getenv("JWT_ALGORITHM", "HS256")
ACCESS_TOKEN_EXPIRE_MINUTES = int(os.getenv("ACCESS_TOKEN_EXPIRE_MINUTES", "1440"))

pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")


def hash_password(password: str) -> str:
    """Devuelve el hash bcrypt de la contraseña en texto plano."""
    return pwd_context.hash(password)


def verify_password(plain: str, hashed: str | None) -> bool:
    """Compara una contraseña en texto plano contra su hash."""
    if not hashed:
        return False
    return pwd_context.verify(plain, hashed)


def create_access_token(
    user_id: UUID,
    expires_minutes: int | None = None,
) -> str:
    """Firma un JWT con el `sub` igual al id del usuario."""
    now = datetime.now(timezone.utc)
    expire = now + timedelta(
        minutes=expires_minutes or ACCESS_TOKEN_EXPIRE_MINUTES
    )
    payload: dict[str, object] = {
        "sub": str(user_id),
        "iat": int(now.timestamp()),
        "exp": int(expire.timestamp()),
        "jti": str(uuid4()),
    }
    return jwt.encode(payload, SECRET_KEY, algorithm=ALGORITHM)


def segundos_enteros(momento: datetime) -> int:
    """Convierte una marca de tiempo a **segundos enteros** (UTC si es naive).

    Comparar en segundos enteros evita rechazar los tokens emitidos en el
    mismo segundo en el que se cambió la contraseña (redondeo vs. truncado).
    """
    if momento.tzinfo is None:
        momento = momento.replace(tzinfo=timezone.utc)
    return int(momento.timestamp())


def hash_token_reset(token: str) -> str:
    """SHA-256 (hex, 64 chars) del token de recuperación: lo único que se persiste.

    .. deprecated:: Flujo por enlace (RF-03 v1). Sustituido por
    `hash_codigo_reset` (HMAC-SHA256 con pepper). Se conserva solo como
    lectura histórica de hashes ya persistidos; el flujo activo no lo usa.
    """
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


# ----------------------------------------------------------------------
# RF-03 v2: código de 6 dígitos + autorización temporal (HMAC con pepper)
# ----------------------------------------------------------------------
def _pepper(pepper: str | None = None) -> str:
    """Pepper desde `PASSWORD_RESET_PEPPER` (variable de entorno).

    Es obligatorio: sin él, el HMAC de un código de 6 dígitos sería
    reversible con una tabla de 10^6 hashes. Lanza `ValueError` nombrando
    solo la **variable**, nunca su valor.
    """
    if pepper is None:
        from src.core.config import configuracion  # import diferido: evita ciclos

        pepper = configuracion.PASSWORD_RESET_PEPPER
    if not str(pepper).strip():
        raise ValueError(
            "Falta la variable de entorno PASSWORD_RESET_PEPPER "
            "(generar con: python -c \"import secrets; print(secrets.token_hex(32))\")"
        )
    return str(pepper)


def validar_pepper_configurado() -> None:
    """Comprueba que `PASSWORD_RESET_PEPPER` esté definida (arranque temprano).

    Se llama desde el ciclo de vida de la app: si falta la variable, el
    backend **no arranca** en lugar de emitir códigos con un HMAC débil.
    Lanza `ValueError` nombrando solo la variable, nunca su valor.
    """
    _pepper()


def generar_codigo_reset(longitud: int = 6) -> str:
    """Código numérico de `longitud` dígitos, uniforme y con ceros iniciales.

    `secrets.randbelow` es criptográficamente seguro y no tiene sesgo.
    El código se maneja **siempre como string** (puede empezar por `0`).
    """
    if longitud < 1:
        raise ValueError("PASSWORD_RESET_CODE_LENGTH debe ser >= 1")
    return f"{secrets.randbelow(10**longitud):0{longitud}d}"


def hash_codigo_reset(valor: str, pepper: str | None = None) -> str:
    """HMAC-SHA256 (hex, 64 chars) con pepper del servidor.

    Lo único que se persiste del código y de la autorización temporal.
    """
    return hmac.new(
        _pepper(pepper).encode("utf-8"), valor.encode("utf-8"), hashlib.sha256
    ).hexdigest()


def verificar_codigo_reset(valor: str, valor_hash: str, pepper: str | None = None) -> bool:
    """Compara un valor con su hash en **tiempo constante** (sin timing leak)."""
    return hmac.compare_digest(hash_codigo_reset(valor, pepper), valor_hash)


def generar_autorizacion_reset() -> str:
    """Autorización temporal opaca: 32 bytes aleatorios en URL-safe base64.

    Diferente por naturaleza del código numérico y de alta entropía
    (>= 43 caracteres); jamás se persiste en claro.
    """
    return secrets.token_urlsafe(32)


def decode_access_token_payload(token: str) -> dict[str, object]:
    """Valida un JWT y devuelve su payload completo (incluye `iat`).

    Lanza `InvalidCredentialsException` si el token es inválido, está
    manipulado o ya expiró (PyJWT valida `exp` automáticamente).
    """
    try:
        payload = jwt.decode(
            token,
            SECRET_KEY,
            algorithms=[ALGORITHM],
        )
        return payload
    except (jwt.PyJWTError, KeyError, ValueError):
        raise InvalidCredentialsException("Token inválido o expirado")


def decode_access_token(token: str) -> UUID:
    """Valida un JWT y devuelve el id del usuario."""
    payload = decode_access_token_payload(token)
    return UUID(payload["sub"])
