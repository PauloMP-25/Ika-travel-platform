"""Capa de repositorio del módulo `users`: consultas SQLAlchemy puras.

Aquí solo viven las queries; toda la lógica de negocio está en `service.py`.
"""

from datetime import datetime, timezone
from uuid import UUID

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from src.modules.users.models import (
    PasswordResetAuthorization,
    PasswordResetToken,
    User,
)


async def get_user_by_email(db: AsyncSession, email: str) -> User | None:
    """Busca un usuario por su email."""
    result = await db.execute(select(User).where(User.email == email))
    return result.scalar_one_or_none()


async def get_user_by_id(db: AsyncSession, user_id: UUID) -> User | None:
    """Busca un usuario por su id."""
    result = await db.execute(select(User).where(User.id == user_id))
    return result.scalar_one_or_none()


async def get_user_by_provider_id(db: AsyncSession, provider_id: str) -> User | None:
    """Busca un usuario por el identificador del proveedor social (`sub`)."""
    result = await db.execute(select(User).where(User.provider_id == provider_id))
    return result.scalar_one_or_none()


def add_user(db: AsyncSession, user: User) -> None:
    """Encola un usuario nuevo en la sesión actual."""
    db.add(user)


# ----------------------------------------------------------------------
# Códigos de recuperación (RF-03 v2)
# ----------------------------------------------------------------------
async def bloquear_usuario_para_recuperacion(db: AsyncSession, user_id: UUID) -> None:
    """Bloquea la fila del usuario (`SELECT ... FOR UPDATE`) durante la emisión.

    Serializa las solicitudes concurrentes de un mismo correo: la segunda
    petición espera a que la primera confirme y entonces invalida su código,
    de modo que **siempre** queda un solo código activo en PostgreSQL.
    """
    await db.execute(
        select(User).where(User.id == user_id).with_for_update()
    )


def add_password_reset_token(db: AsyncSession, token: PasswordResetToken) -> None:
    """Encola un código nuevo en la sesión actual (la sesión lo hashea antes)."""
    db.add(token)


def add_password_reset_authorization(
    db: AsyncSession, auth: PasswordResetAuthorization
) -> None:
    """Encola una autorización temporal nueva (solo su hash llega a la sesión)."""
    db.add(auth)


async def get_password_reset_token_by_hash(
    db: AsyncSession, token_hash: str
) -> PasswordResetToken | None:
    """Busca un código por su HMAC (nunca por el valor en claro)."""
    result = await db.execute(
        select(PasswordResetToken).where(PasswordResetToken.token_hash == token_hash)
    )
    return result.scalar_one_or_none()


async def get_authorization_by_hash(
    db: AsyncSession, token_hash: str
) -> PasswordResetAuthorization | None:
    """Busca una autorización temporal por su HMAC."""
    result = await db.execute(
        select(PasswordResetAuthorization).where(
            PasswordResetAuthorization.token_hash == token_hash
        )
    )
    return result.scalar_one_or_none()


async def get_active_reset_code(
    db: AsyncSession, user_id: UUID, ahora: datetime
) -> PasswordResetToken | None:
    """Devuelve el único código ACTIVO y vigente del usuario.

    Solo puede haber uno: `invalidate_active_codes` se ejecuta en la misma
    transacción que inserta el nuevo. No bloquea la fila; la protección
    frente a concurrencia la aportan los UPDATE condicionales (CAS).
    """
    result = await db.execute(
        select(PasswordResetToken)
        .where(
            PasswordResetToken.user_id == user_id,
            PasswordResetToken.used_at.is_(None),
            PasswordResetToken.expires_at > ahora,
        )
        .order_by(PasswordResetToken.created_at.desc())
        .limit(1)
    )
    return result.scalar_one_or_none()


async def invalidate_active_codes(
    db: AsyncSession, user_id: UUID, ahora: datetime
) -> int:
    """Invalida todos los códigos activos del usuario. Devuelve los afectados.

    Un único `UPDATE` dentro de la misma transacción que inserta el código
    nuevo: una solicitud válida siempre deja **un solo** código activo.
    """
    result = await db.execute(
        update(PasswordResetToken)
        .where(
            PasswordResetToken.user_id == user_id,
            PasswordResetToken.used_at.is_(None),
        )
        .values(used_at=ahora)
    )
    return int(result.rowcount or 0)


async def invalidate_active_authorizations(
    db: AsyncSession, user_id: UUID, ahora: datetime
) -> int:
    """Invalida las autorizaciones temporales activas del usuario."""
    result = await db.execute(
        update(PasswordResetAuthorization)
        .where(
            PasswordResetAuthorization.user_id == user_id,
            PasswordResetAuthorization.used_at.is_(None),
        )
        .values(used_at=ahora)
    )
    return int(result.rowcount or 0)


async def incrementar_intento_fallido(
    db: AsyncSession,
    token_id: UUID,
    ahora: datetime,
    max_intentos: int,
) -> int | None:
    """Incrementa de forma **atómica** el contador de intentos fallidos.

    `UPDATE … SET attempts = attempts + 1 WHERE … attempts < max RETURNING
    attempts` es un compare-and-set: el contador jamás supera el máximo y,
    ante peticiones simultáneas, cada una consume exactamente un intento.

    Devuelve el nuevo número de intentos, o `None` si la fila no estaba
    activa/vigente (ya usada, expirada o bloqueada).
    """
    result = await db.execute(
        update(PasswordResetToken)
        .where(
            PasswordResetToken.id == token_id,
            PasswordResetToken.used_at.is_(None),
            PasswordResetToken.expires_at > ahora,
            PasswordResetToken.attempts < max_intentos,
        )
        .values(attempts=PasswordResetToken.attempts + 1)
        .returning(PasswordResetToken.attempts)
        .execution_options(synchronize_session=False)
    )
    fila = result.first()
    return int(fila[0]) if fila is not None else None


async def bloquear_codigo_agotado(
    db: AsyncSession, token_id: UUID, ahora: datetime, max_intentos: int
) -> bool:
    """Invalida el código cuando alcanzó el máximo de intentos (CAS)."""
    result = await db.execute(
        update(PasswordResetToken)
        .where(
            PasswordResetToken.id == token_id,
            PasswordResetToken.used_at.is_(None),
            PasswordResetToken.attempts >= max_intentos,
        )
        .values(used_at=ahora)
        .execution_options(synchronize_session=False)
    )
    return int(result.rowcount or 0) == 1


async def consumir_codigo(
    db: AsyncSession,
    token_id: UUID,
    ahora: datetime,
    max_intentos: int,
) -> bool:
    """Marca el código como usado de forma **atómica** (CAS).

    El `UPDATE … WHERE used_at IS NULL AND expires_at > ahora AND attempts
    < max` garantiza que, ante dos verificaciones correctas simultáneas,
    solo una obtiene `rowcount == 1` y recibe la autorización.
    """
    result = await db.execute(
        update(PasswordResetToken)
        .where(
            PasswordResetToken.id == token_id,
            PasswordResetToken.used_at.is_(None),
            PasswordResetToken.expires_at > ahora,
            PasswordResetToken.attempts < max_intentos,
        )
        .values(used_at=ahora)
        .execution_options(synchronize_session=False)
    )
    return int(result.rowcount or 0) == 1


async def consumir_autorizacion(
    db: AsyncSession, auth_id: UUID, ahora: datetime
) -> bool:
    """Consume la autorización de forma **atómica** (CAS).

    Ante dos peticiones `/reset` simultáneas con la misma autorización,
    solo una obtiene `rowcount == 1` y cambia la contraseña.
    """
    result = await db.execute(
        update(PasswordResetAuthorization)
        .where(
            PasswordResetAuthorization.id == auth_id,
            PasswordResetAuthorization.used_at.is_(None),
            PasswordResetAuthorization.expires_at > ahora,
        )
        .values(used_at=ahora)
        .execution_options(synchronize_session=False)
    )
    return int(result.rowcount or 0) == 1
