from src.shared.custom_logging import log_auth
"""Endpoints del módulo `users` (Auth).

Solo recibe la petición, delega en `service` y devuelve la respuesta:
toda la lógica de negocio vive en `service.py`.
"""

from fastapi import APIRouter, Depends, status
from redis.asyncio import Redis

from src.core.config import configuracion
from src.modules.users import service
from src.modules.users.dependencies import (
    CurrentUser,
    DbSession,
    limit_password_reset_ip,
    limit_password_reset_reset_ip,
    limit_password_reset_verify_ip,
)
from src.modules.users.email import EmailSender, obtener_email_sender
from src.modules.users.schemas import (
    ForgotPasswordRequest,
    GoogleLoginRequest,
    ResetPasswordRequest,
    SocialLoginRequest,
    TokenResponse,
    TokenSocialResponse,
    UserCreate,
    UserLogin,
    UserResponse,
    UserUpdate,
    VerifyCodeRequest,
)
from src.redis_client import obtener_cliente_redis

users_router = APIRouter()


@users_router.post(
    "/auth/register",
    response_model=UserResponse,
    status_code=status.HTTP_201_CREATED,
    tags=["auth"],
)
async def register(
    data: UserCreate,
    db: DbSession,
    sender: EmailSender = Depends(obtener_email_sender),
    redis_client: Redis = Depends(obtener_cliente_redis),
) -> UserResponse:
    """Registra una cuenta nueva y envía código OTP de verificación (10 min)."""
    user = await service.register_user(
        db, data, sender=sender, redis_client=redis_client
    )
    log_auth("registro de turista", user.email, metodo="email", exitoso=True)
    return UserResponse.model_validate(user)


@users_router.post(
    "/auth/verify-email",
    response_model=TokenResponse,
    tags=["auth"],
)
async def verify_email(
    data: VerifyCodeRequest,
    db: DbSession,
    redis_client: Redis = Depends(obtener_cliente_redis),
) -> TokenResponse:
    """Verifica el código OTP de 6 dígitos enviado al correo y emite JWT."""
    res = await service.verificar_correo_cuenta(db, data, redis_client=redis_client)
    log_auth("verificación de correo", data.email, metodo="otp", exitoso=True)
    return res


@users_router.post(
    "/auth/resend-verification",
    status_code=status.HTTP_202_ACCEPTED,
    tags=["auth"],
)
async def resend_verification(
    data: ForgotPasswordRequest,
    db: DbSession,
    sender: EmailSender = Depends(obtener_email_sender),
    redis_client: Redis = Depends(obtener_cliente_redis),
) -> dict[str, str]:
    """Reenvía un nuevo código OTP de 6 dígitos (TTL 10 min)."""
    await service.reenviar_codigo_verificacion(
        db, str(data.email), sender=sender, redis_client=redis_client
    )
    return {"detail": "Se ha reenviado un nuevo código de verificación a tu correo."}


@users_router.post(
    "/auth/login",
    response_model=TokenResponse,
    tags=["auth"],
)
async def login(data: UserLogin, db: DbSession) -> TokenResponse:
    """Autentica con email/contraseña y emite un JWT."""
    res = await service.login_user(db, data)
    log_auth("inicio de sesión", data.email, metodo="email", exitoso=True)
    return res


@users_router.post(
    "/auth/password/forgot",
    status_code=status.HTTP_202_ACCEPTED,
    tags=["auth"],
    # RF-03: 5 solicitudes por IP cada 15 minutos (la IP solo vive en Redis).
    dependencies=[Depends(limit_password_reset_ip)],
)
async def forgot_password(
    data: ForgotPasswordRequest,
    db: DbSession,
    sender: EmailSender = Depends(obtener_email_sender),
    redis_client: Redis = Depends(obtener_cliente_redis),
) -> dict[str, str]:
    """Solicita el código de recuperación (RF-03 v2).

    Devuelve **siempre 202** con el mismo mensaje exista o no el correo, esté
    la cuenta inactiva o sea creada exclusivamente con Google: la respuesta
    no permite enumerar usuarios. Genera un código de 6 dígitos (10 minutos,
    3 intentos) y lo envía por correo; reenviar es repetir esta misma
    petición (con cooldown de 60 s y límite de 3/hora).
    """
    await service.solicitar_recuperacion(
        db, data, sender=sender, redis_client=redis_client
    )
    return {"detail": service.MENSAJE_RECUPERACION_GENERICO}


@users_router.post(
    "/auth/password/verify-code",
    tags=["auth"],
    # RF-03 v2: 10 intentos de verificación por IP cada 15 minutos.
    dependencies=[Depends(limit_password_reset_verify_ip)],
)
async def verify_code(
    data: VerifyCodeRequest,
    db: DbSession,
) -> dict[str, str | int]:
    """Valida el código de 6 dígitos y emite la autorización temporal.

    Éxito → **200** con `{"authorization": "<opaca>", "expires_in": 600}`:
    la autorización es opaca (no contiene el id del usuario ni ningún dato
    interno) y solo se devuelve **una vez**, en esta respuesta.

    Cualquier fallo (correo inexistente, código incorrecto, expirado, de
    otro usuario, agotado en 3 intentos o ya usado) → **400** con el mismo
    detalle genérico `CODIGO_INVALIDO`.
    """
    autorizacion = await service.verificar_codigo(db, data)
    return {
        "authorization": autorizacion,
        "expires_in": configuracion.PASSWORD_RESET_AUTH_TTL_MINUTES * 60,
    }


@users_router.post(
    "/auth/password/reset",
    tags=["auth"],
    # RF-03 v2: 10 cambios de contraseña por IP cada 15 minutos.
    dependencies=[Depends(limit_password_reset_reset_ip)],
)
async def reset_password(data: ResetPasswordRequest, db: DbSession) -> dict[str, str]:
    """Establece la contraseña nueva con la autorización temporal (RF-03 v2).

    Un paso más en la cadena de seguridad: **solo** quien validó el código
    recibe la autorización, y esta sirve una única vez (10 minutos).
    Cualquier fallo responde 400 con `AUTORIZACION_INVALIDA` y la
    autorización nunca aparece en la respuesta.
    """
    await service.restablecer_password(db, data)
    return {"detail": "Tu contraseña ha sido restablecida correctamente."}


@users_router.get("/users/me", response_model=UserResponse, tags=["users"])
async def read_current_user(current_user: CurrentUser) -> UserResponse:
    """Devuelve el perfil del usuario autenticado (alimenta la pantalla Más)."""
    return UserResponse.model_validate(current_user)


@users_router.put("/users/me", response_model=UserResponse, tags=["users"])
async def update_current_user(
    data: UserUpdate,
    current_user: CurrentUser,
    db: DbSession,
) -> UserResponse:
    """Actualiza el perfil del usuario autenticado."""
    user = await service.update_user_profile(db, current_user, data)
    return UserResponse.model_validate(user)


@users_router.post(
    "/auth/login/google",
    response_model=TokenSocialResponse,
    tags=["auth"],
)
async def login_google(data: GoogleLoginRequest, db: DbSession) -> TokenSocialResponse:
    """Login con Google (Sprint 4, F1).

    Verifica el `id_token`, aprovisiona o vincula la cuenta de turista y
    emite el JWT. `es_nuevo_usuario` indica si se creó la cuenta en esta
    petición (el cliente puede mostrar el onboarding).
    """
    res = await service.login_con_google(db, data)
    log_auth("inicio de sesión con Google", "usuario_google", metodo="google", exitoso=True, detalle=f"nuevo_usuario={res.es_nuevo_usuario}")
    return res


@users_router.post(
    "/auth/login/social",
    response_model=TokenSocialResponse,
    tags=["auth"],
)
async def login_social(data: SocialLoginRequest, db: DbSession) -> TokenSocialResponse:
    """Alias genérico del login social (hoy solo `google`); delega en el mismo servicio."""
    res = await service.login_con_google(db, data)
    log_auth("inicio de sesión con Google", "usuario_google", metodo="google", exitoso=True, detalle=f"nuevo_usuario={res.es_nuevo_usuario}")
    return res
