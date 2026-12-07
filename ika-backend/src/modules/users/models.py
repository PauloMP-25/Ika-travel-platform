"""Modelo SQLAlchemy del módulo `users`."""

import enum
from datetime import datetime
from uuid import UUID, uuid4

from sqlalchemy import (
    Boolean,
    DateTime,
    Enum,
    ForeignKey,
    Index,
    Integer,
    JSON,
    String,
    UniqueConstraint,
    Uuid,
    func,
    text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from src.core.database import Base


class AuthProvider(str, enum.Enum):
    """Proveedor con el que se autenticó el usuario."""

    EMAIL = "email"
    GOOGLE = "google"
    FACEBOOK = "facebook"


class UserRole(str, enum.Enum):
    """Rol de usuario en la plataforma."""

    TOURIST = "tourist"
    DIRCETUR_ADMIN = "dircetur_admin"


class CategoriaTuristicaIca(str, enum.Enum):
    """Categorías oficiales de actividades y preferencias turísticas en Ica.
    
    Alineadas al PERTUR Ica y PROMPERÚ ("Y tú qué planes"):
    - AVENTURA_DESIERTO: Sandboarding, tubulares (buggies), expediciones en dunas y Cañón de los Perdidos.
    - ENOTURISMO_GASTRONOMIA: Ruta del pisco y vino, catas en bodegas vitivinícolas y gastronomía tradicional.
    - CULTURA_MISTICA: Pueblo místico de Cachiche, Santuario de Luren, Museo Regional y patrimonio histórico.
    - NATURALEZA_MARINA: Excursiones a Islas Ballestas, fauna marina y Reserva Nacional de Paracas.
    - ARQUEOLOGIA_ENIGMAS: Líneas de Nasca y Palpa, geoglifos, Cahuachi y acueductos milenarios.
    """

    AVENTURA_DESIERTO = "aventura_desierto"
    ENOTURISMO_GASTRONOMIA = "enoturismo_gastronomia"
    CULTURA_MISTICA = "cultura_mistica"
    NATURALEZA_MARINA = "naturaleza_marina"
    ARQUEOLOGIA_ENIGMAS = "arqueologia_enigmas"


def _enum_values(enum_cls: enum.EnumMeta) -> list[str]:
    """Guarda en BD el valor (`'email'`) y no el nombre del miembro."""
    return [member.value for member in enum_cls]


# UUIDs fijos de los roles semilla (Corrección N.º 14). Son deterministas
# para poder asignarlos sin consultar la tabla en cada alta de usuario y
# para que la migración, el modelo y los tests usen exactamente los mismos.
ROLE_TOURIST_ID = UUID("11111111-1111-4111-8111-111111111111")
ROLE_DIRCETUR_ADMIN_ID = UUID("22222222-2222-4222-8222-222222222222")


class Role(Base):
    """Catálogo de roles de negocio (`roles`, Corrección N.º 14).

    Cada fila es un actor del informe del proyecto. `users.role_id` es la
    llave foránea hacia esta tabla (fuente de verdad de los permisos) y el
    enum `users.role` queda como espejo de compatibilidad para la API.
    """

    __tablename__ = "roles"
    __table_args__ = (UniqueConstraint("name", name="uq_roles_name"),)

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    name: Mapped[str] = mapped_column(String(50), nullable=False)
    description: Mapped[str] = mapped_column(String(255), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )


class User(Base):
    """Cuenta de usuario de la plataforma."""

    __tablename__ = "users"
    __table_args__ = (
        # Sprint 4: el `sub` del proveedor social es único entre los usuarios
        # que tienen uno (índice parcial: los usuarios por email no chocan).
        Index(
            "uq_users_provider_id",
            "provider_id",
            unique=True,
            postgresql_where=text("provider_id IS NOT NULL"),
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    email: Mapped[str] = mapped_column(
        String(255), unique=True, index=True, nullable=False
    )
    password_hash: Mapped[str | None] = mapped_column(String(255), nullable=True)
    full_name: Mapped[str] = mapped_column(String(120), nullable=False)
    phone: Mapped[str | None] = mapped_column(String(32), nullable=True)
    auth_provider: Mapped[AuthProvider] = mapped_column(
        Enum(AuthProvider, name="auth_provider", values_callable=_enum_values),
        nullable=False,
        default=AuthProvider.EMAIL,
    )
    provider_id: Mapped[str | None] = mapped_column(String(255), nullable=True)
    # Espejo de compatibilidad (API/cliente): la fuente de verdad de los
    # permisos es `role_id` -> `roles.name` (Corrección N.º 14).
    role: Mapped[UserRole] = mapped_column(
        Enum(UserRole, name="user_role", values_callable=_enum_values),
        nullable=False,
        default=UserRole.TOURIST,
        server_default="tourist",
    )
    # Llave foránea hacia el catálogo de roles de negocio. El `server_default`
    # apunta al UUID fijo del rol `tourist` sembrado en la migración, de modo
    # que también los INSERT crudos (scripts) cumplan la FK.
    role_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("roles.id"),
        nullable=False,
        default=ROLE_TOURIST_ID,
        server_default=text("'11111111-1111-4111-8111-111111111111'"),
    )
    preferred_language: Mapped[str] = mapped_column(
        String(5), nullable=False, default="es", server_default="es"
    )
    preferences: Mapped[list[str]] = mapped_column(
        JSON, nullable=False, default=list, server_default="[]"
    )
    is_active: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=True, server_default="true"
    )
    is_verified: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=True, server_default="true"
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
        onupdate=func.now(),
        nullable=False,
    )
    # RF-03: cualquier JWT con `iat` anterior a esta marca se rechaza.
    password_changed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    sos_reports: Mapped[list["SOSReport"]] = relationship(
        "SOSReport", back_populates="user"
    )


class PasswordResetToken(Base):
    """Código de recuperación de contraseña (RF-03 v2: código de 6 dígitos).

    En PostgreSQL **solo** se guarda el HMAC-SHA256 (`token_hash`, con pepper
    del servidor) del código: nunca el valor en claro. Un usuario puede tener
    varios códigos históricos, pero solo el más reciente queda activo (los
    anteriores se invalidan al emitir uno nuevo).

    `attempts` cuenta los fallos de verificación del código vigente: al
    alcanzar el máximo (3) se invalida el código fijando `used_at`.
    `used_at` se marca tanto al usarse (verify correcto) como al invalidarse
    (nueva solicitud, agotamiento de intentos o cambio de contraseña): no
    existe columna de estado y la respuesta de error es genérica en todos
    los casos.
    """

    __tablename__ = "password_reset_tokens"
    __table_args__ = (
        UniqueConstraint(
            "token_hash", name="uq_password_reset_tokens_token_hash"
        ),
        Index("ix_password_reset_tokens_user_id", "user_id"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    user_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )
    # HMAC-SHA256 (con pepper) en hexadecimal: 64 caracteres, único y no nulo.
    token_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    expires_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )
    # Se marca al usarse **y** al invalidarse por agotar intentos o por una
    # solicitud posterior.
    used_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    # Intentos fallidos de verificación (0..3); el incremento es atómico.
    attempts: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default=text("0")
    )

    # Autorizaciones temporales emitidas al validar este código.
    autorizaciones: Mapped[list["PasswordResetAuthorization"]] = relationship(
        "PasswordResetAuthorization", back_populates="codigo"
    )


class PasswordResetAuthorization(Base):
    """Autorización temporal para cambiar la contraseña (RF-03 v2).

    Se emite **solo** cuando la verificación del código es correcta y es el
    único elemento aceptado por `POST /auth/password/reset`.

    - Solo se persiste el HMAC-SHA256 (`token_hash`, con pepper).
    - Un solo uso (`used_at` vía compare-and-set) y expiración configurable
      (10 minutos).
    - Se invalida al cambiar la contraseña, al agotarse su uso y cuando se
      inicia un proceso de recuperación nuevo.
    """

    __tablename__ = "password_reset_authorizations"
    __table_args__ = (
        UniqueConstraint(
            "token_hash", name="uq_password_reset_authorizations_token_hash"
        ),
        Index("ix_password_reset_authorizations_user_id", "user_id"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    user_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )
    # Código que fue validado para emitirla. `SET NULL` porque el seed y la
    # limpieza de códigos pueden borrar la fila del código sin cascada.
    code_id: Mapped[UUID | None] = mapped_column(
        Uuid,
        ForeignKey("password_reset_tokens.id", ondelete="SET NULL"),
        nullable=True,
    )
    # HMAC-SHA256 (con pepper) en hexadecimal: 64 caracteres, único y no nulo.
    token_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    expires_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )
    # NULL = autorización activa; con valor = usada o invalidada.
    used_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    user: Mapped["User"] = relationship("User")
    codigo: Mapped[PasswordResetToken | None] = relationship(
        "PasswordResetToken", back_populates="autorizaciones"
    )
