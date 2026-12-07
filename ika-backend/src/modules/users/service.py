"""Lógica de negocio del módulo `users` (registro, login y perfil)."""

import logging
from collections.abc import Mapping
from datetime import datetime, timedelta, timezone

from redis.asyncio import Redis
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from src.core import security
from src.core.config import configuracion
from src.core.rate_limit import establecer_cooldown, limit_by_key
from src.modules.users import repository
from src.modules.users.auth_strategies import ESTRATEGIAS_SOCIALES
from src.modules.users.auth_strategies.base import IdentidadSocial
from src.modules.users.email import (
    Correo,
    EmailSender,
    contenido_plantilla,
)
from src.modules.users.exceptions import (
    AutorizacionRecuperacionInvalidaException,
    CodigoRecuperacionInvalidoException,
    ConsentimientoRequeridoException,
    EmailSocialNoVerificadoException,
    InactiveUserException,
    InvalidCredentialsException,
    ProveedorSocialNoSoportadoException,
    UserAlreadyExistsException,
)
from src.modules.users.models import (
    AuthProvider,
    PasswordResetAuthorization,
    PasswordResetToken,
    User,
    UserRole,
)
from src.modules.users.schemas import (
    ForgotPasswordRequest,
    GoogleLoginRequest,
    ResetPasswordRequest,
    TokenResponse,
    TokenSocialResponse,
    UserCreate,
    UserLogin,
    UserUpdate,
    VerifyCodeRequest,
)

logger = logging.getLogger(__name__)


def normalizar_correo(correo: str) -> str:
    """Normalización única y consistente del correo (registro, login y
    recuperación): sin espacios y en minúsculas.

    Google ya normaliza igual (`GoogleAuthStrategy`), de modo que todas las
    rutas consultan la base de datos con la misma forma canónica.
    """
    return correo.strip().lower()


VERIFICACION_OTP_TTL_SEGUNDOS = 600  # 10 minutos máximo


async def _generar_y_enviar_otp_verificacion(
    email: str,
    full_name: str,
    *,
    sender: EmailSender | None,
    redis_client: Redis | None,
) -> str:
    import secrets
    from src.modules.users.email import Correo

    codigo = f"{secrets.randbelow(1_000_000):06d}"
    if redis_client is not None:
        await redis_client.setex(
            f"verify_email:{email}",
            VERIFICACION_OTP_TTL_SEGUNDOS,
            codigo,
        )
    if sender is not None:
        try:
            await sender.enviar(
                Correo(
                    destino=email,
                    asunto="Código de verificación de cuenta - Ika Travel",
                    cuerpo=(
                        f"Hola {full_name},\n\n"
                        f"Tu código único de verificación de cuenta en Ika Travel es:\n\n"
                        f"    {codigo}\n\n"
                        f"Este código expira en 10 minutos.\n"
                        f"Si no creaste esta cuenta, ignora este mensaje."
                    ),
                )
            )
        except Exception as exc:
            logger.warning(
                "No se pudo enviar correo SMTP de verificación para %s (%s). Código OTP en consola local: %s",
                email,
                type(exc).__name__,
                codigo,
            )
    else:
        logger.info("Código OTP de verificación para %s: %s", email, codigo)
    return codigo


async def register_user(
    db: AsyncSession,
    data: UserCreate,
    *,
    sender: EmailSender | None = None,
    redis_client: Redis | None = None,
) -> User:
    """Crea una cuenta nueva con contraseña (valida email único) y envía código OTP de 10 min."""
    correo = normalizar_correo(data.email)
    existing = await repository.get_user_by_email(db, correo)
    if existing is not None:
        raise UserAlreadyExistsException(data.email)

    user = User(
        email=correo,
        password_hash=security.hash_password(data.password),
        full_name=data.full_name,
        phone=data.phone,
        preferred_language=data.preferred_language,
        preferences=[p.value if hasattr(p, "value") else str(p) for p in data.preferences],
        role=UserRole.TOURIST,
        auth_provider=AuthProvider.EMAIL,
        is_verified=False if redis_client is not None else True,
    )
    repository.add_user(db, user)
    try:
        await db.commit()
    except IntegrityError:
        await db.rollback()
        raise UserAlreadyExistsException(data.email)
    await db.refresh(user)

    if redis_client is not None:
        await _generar_y_enviar_otp_verificacion(
            correo, user.full_name, sender=sender, redis_client=redis_client
        )
    return user


async def verificar_correo_cuenta(
    db: AsyncSession,
    data: VerifyCodeRequest,
    *,
    redis_client: Redis,
) -> TokenResponse:
    """Valida el código OTP de 6 dígitos (TTL 10 min), activa la cuenta y emite JWT."""
    from src.core.exceptions import ErrorDeNegocio

    correo = normalizar_correo(data.email)
    user = await repository.get_user_by_email(db, correo)
    if user is None:
        raise ErrorDeNegocio(
            "Código inválido o expirado.",
            codigo="CODIGO_VERIFICACION_INVALIDO",
            status_code=400,
        )

    clave = f"verify_email:{correo}"
    guardado = await redis_client.get(clave)
    if guardado is None or str(guardado).strip() != data.code.strip():
        raise ErrorDeNegocio(
            "El código es incorrecto o ha expirado (máximo 10 minutos).",
            codigo="CODIGO_VERIFICACION_INVALIDO",
            status_code=400,
        )

    user.is_verified = True
    await db.commit()
    await redis_client.delete(clave)

    token = security.create_access_token(user.id)
    return TokenResponse(
        access_token=token,
        expires_in=security.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
    )


async def reenviar_codigo_verificacion(
    db: AsyncSession,
    email: str,
    *,
    sender: EmailSender,
    redis_client: Redis,
) -> None:
    correo = normalizar_correo(email)
    user = await repository.get_user_by_email(db, correo)
    if user is None or user.is_verified:
        return
    await _generar_y_enviar_otp_verificacion(
        correo, user.full_name, sender=sender, redis_client=redis_client
    )


async def authenticate_user(
    db: AsyncSession, email: str, password: str
) -> User:
    """Valida credenciales por email/contraseña y devuelve el usuario."""
    user = await repository.get_user_by_email(db, normalizar_correo(email))
    if user is None:
        raise InvalidCredentialsException()

    if not user.is_active:
        raise InactiveUserException()

    if not user.is_verified:
        from src.core.exceptions import ErrorDeNegocio

        raise ErrorDeNegocio(
            "Debes verificar tu correo con el código de 6 dígitos antes de iniciar sesión.",
            codigo="EMAIL_NOT_VERIFIED",
            status_code=403,
        )

    # Cuentas creadas con login social: sin contraseña que comparar. Se
    # responde el mismo 401 genérico para no revelar que la cuenta existe.
    if user.password_hash is None:
        raise InvalidCredentialsException()

    if not security.verify_password(password, user.password_hash):
        raise InvalidCredentialsException()

    return user


async def login_user(db: AsyncSession, data: UserLogin) -> TokenResponse:
    """Orquesta la autenticación y la emisión del token JWT."""
    user = await authenticate_user(db, data.email, data.password)
    token = security.create_access_token(user.id)
    return TokenResponse(
        access_token=token,
        expires_in=security.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
    )


async def update_user_profile(
    db: AsyncSession, user: User, data: UserUpdate
) -> User:
    """Actualiza únicamente los campos enviados (no-`None`)."""
    updates = data.model_dump(exclude_unset=True)
    for field, value in updates.items():
        if value is not None:
            if field == "preferences" and isinstance(value, list):
                value = [p.value if hasattr(p, "value") else str(p) for p in value]
            setattr(user, field, value)

    db.add(user)
    await db.commit()
    await db.refresh(user)
    return user


# ----------------------------------------------------------------------
# Autenticación social (Sprint 4, F1)
# ----------------------------------------------------------------------
def _emitir_token_social(user: User, *, es_nuevo_usuario: bool) -> TokenSocialResponse:
    return TokenSocialResponse(
        access_token=security.create_access_token(user.id),
        expires_in=security.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
        es_nuevo_usuario=es_nuevo_usuario,
    )


async def _vincular_cuenta_existente(db: AsyncSession, user: User, identidad: IdentidadSocial) -> User:
    """Vincula el proveedor social a una cuenta de email ya registrada.

    Decisión (Sprint 4, F1): `auth_provider` se conserva en `email` para que
    la contraseña siga funcionando; solo se completa `provider_id`. Una tabla
    `social_identities` queda para una futura iteración.
    """
    user.provider_id = identidad.id_proveedor
    db.add(user)
    try:
        await db.commit()
    except IntegrityError as exc:  # carrera con otra petición que vinculó el mismo `sub`
        await db.rollback()
        raise UserAlreadyExistsException(user.email) from exc
    await db.refresh(user)
    return user


async def autenticar_social(
    db: AsyncSession,
    *,
    proveedor: str,
    token: str,
    consentimiento: bool,
    preferred_language: str | None = None,
    estrategias: Mapping[str, object] | None = None,
) -> tuple[User, bool]:
    """Find-or-link-or-create de una identidad social. Devuelve `(usuario, es_nuevo)`.

    - Busca por `provider_id` (`sub`); si existe, ese es el usuario.
    - Si no, busca por email: con email verificado **vincula** la cuenta.
    - Si no existe, crea un turista nuevo (requiere `consentimiento`).
    """
    estrategia = (estrategias if estrategias is not None else ESTRATEGIAS_SOCIALES).get(proveedor)
    if estrategia is None:
        raise ProveedorSocialNoSoportadoException()

    identidad: IdentidadSocial = await estrategia.verificar(token)  # type: ignore[attr-defined]

    usuario = await repository.get_user_by_provider_id(db, identidad.id_proveedor)
    if usuario is not None:
        if not usuario.is_active:
            raise InactiveUserException()
        return usuario, False

    existente = await repository.get_user_by_email(db, identidad.email)
    if existente is not None:
        if not existente.is_active:
            raise InactiveUserException()
        if identidad.email_verificado:
            return await _vincular_cuenta_existente(db, existente, identidad), False
        # Email sin verificar y cuenta existente: no se vincula ni se crea nada.
        raise EmailSocialNoVerificadoException()

    if not consentimiento:
        # RN datos personales (Ley N° 29733): no se crea la cuenta sin consentimiento.
        raise ConsentimientoRequeridoException()

    usuario = User(
        email=identidad.email,
        password_hash=None,  # cuenta social: nunca hay contraseña que comparar
        full_name=identidad.nombre_completo[:120],
        auth_provider=AuthProvider.GOOGLE if proveedor == "google" else AuthProvider.EMAIL,
        provider_id=identidad.id_proveedor,
        role=UserRole.TOURIST,
        preferred_language=preferred_language or "es",
        preferences=[],
    )
    repository.add_user(db, usuario)
    try:
        await db.commit()
    except IntegrityError as exc:  # carrera con otra petición que creó la misma cuenta
        await db.rollback()
        raise UserAlreadyExistsException(identidad.email) from exc
    await db.refresh(usuario)
    return usuario, True


async def login_con_google(
    db: AsyncSession,
    data: GoogleLoginRequest,
    estrategias: Mapping[str, object] | None = None,
) -> TokenSocialResponse:
    """Orquesta el login con Google: verifica el token, aprovisiona y emite el JWT."""
    usuario, es_nuevo = await autenticar_social(
        db,
        proveedor="google",
        token=data.id_token,
        consentimiento=data.acepta_politica_datos,
        preferred_language=data.preferred_language,
        estrategias=estrategias,
    )
    return _emitir_token_social(usuario, es_nuevo_usuario=es_nuevo)


# ----------------------------------------------------------------------
# Recuperación de contraseña (RF-03)
# ----------------------------------------------------------------------
MENSAJE_RECUPERACION_GENERICO = (
    "Si el correo está registrado, recibirás instrucciones para recuperar tu cuenta."
)


def admite_password_local(usuario: User) -> bool:
    """`False` solo para cuentas creadas **exclusivamente** con Google.

    Esas cuentas no tienen contraseña local y este flujo no puede fijarles una.
    """
    return not (
        usuario.auth_provider == AuthProvider.GOOGLE
        and usuario.password_hash is None
    )


async def _enviar_correo(sender: EmailSender, correo: Correo) -> None:
    """Envía el correo sin que un fallo de SMTP cambie la respuesta HTTP.

    Si falla el envío se responde igual (202) para no revelar si la cuenta
    existe. En logs solo va el tipo de error: nunca el cuerpo, el enlace ni
    las credenciales.
    """
    try:
        await sender.enviar(correo)
    except Exception as exc:  # noqa: BLE001 - cualquier fallo de red/SMTP
        logger.error(
            "No se pudo enviar el correo de recuperación (%s)", type(exc).__name__
        )


async def solicitar_recuperacion(
    db: AsyncSession,
    data: ForgotPasswordRequest,
    *,
    sender: EmailSender,
    redis_client: Redis | None = None,
) -> None:
    """RF-03 v2: procesa `POST /auth/password/forgot` (pasos 1-9).

    1. Normaliza el correo (minúsculas y sin espacios).
    2. Rate limit por correo (3/hora) y cooldown (60 s) en Redis.
    3. Consulta el usuario; si no existe/inactivo responde **igual** (202).
    4. Genera un código seguro de 6 dígitos (`secrets.randbelow`).
    5. Guarda **solo** el HMAC-SHA256 con pepper (jamás el código en claro).
    6. Expiración de 10 minutos.
    7. Invalida los códigos anteriores y las autorizaciones activas
       (misma transacción: siempre queda un solo código activo).
    8. Envía el correo (el fallo de SMTP no cambia la respuesta 202).

    Termina **siempre** sin excepción (salvo rate limit) para que el
    endpoint responda 202 con el mismo mensaje en todos los casos.
    """
    correo = normalizar_correo(data.email)

    if redis_client is not None:
        # Límite por correo: 3 solicitudes cada hora. Clave solo en Redis.
        await limit_by_key(
            redis_client,
            "password_reset_email",
            correo,
            configuracion.PASSWORD_RESET_MAX_POR_CORREO,
            configuracion.PASSWORD_RESET_VENTANA_CORREO_SEGUNDOS,
        )
        # Cooldown: dentro de los 60 s no se emite otro código, pero la
        # respuesta pública sigue siendo la misma (no revela nada).
        en_cooldown = not await establecer_cooldown(
            redis_client,
            "password_reset_cooldown",
            correo,
            configuracion.PASSWORD_RESET_COOLDOWN_SEGUNDOS,
        )
        if en_cooldown:
            logger.info(
                "Solicitud de recuperación dentro del cooldown (sin efecto)"
            )
            return

    usuario = await repository.get_user_by_email(db, correo)

    if usuario is None or not usuario.is_active:
        # Correo inexistente o cuenta inactiva: sin código, sin correo, mismo 202.
        logger.info("Solicitud de recuperación sin efecto (cuenta no elegible)")
        return

    if not admite_password_local(usuario):
        # Cuenta creada exclusivamente con Google: se avisa para que entre con
        # Google. No se crea código ni se establece contraseña. Mismo 202.
        asunto, cuerpo = contenido_plantilla("google", usuario.preferred_language)
        await _enviar_correo(
            sender, Correo(destino=usuario.email, asunto=asunto, cuerpo=cuerpo)
        )
        return

    codigo_claro = security.generar_codigo_reset(
        configuracion.PASSWORD_RESET_CODE_LENGTH
    )
    ahora = datetime.now(timezone.utc)
    registro = PasswordResetToken(
        user_id=usuario.id,
        token_hash=security.hash_codigo_reset(codigo_claro),
        created_at=ahora,
        expires_at=ahora
        + timedelta(minutes=configuracion.PASSWORD_RESET_CODE_TTL_MINUTES),
        attempts=0,
    )

    # Una sola transacción: bloqueo del usuario (serializa solicitudes
    # concurrentes del mismo correo), invalidación de códigos y
    # autorizaciones previos e inserción del nuevo código (poste de un
    # solo código activo por usuario).
    await repository.bloquear_usuario_para_recuperacion(db, usuario.id)
    await repository.invalidate_active_codes(db, usuario.id, ahora)
    await repository.invalidate_active_authorizations(db, usuario.id, ahora)
    repository.add_password_reset_token(db, registro)
    await db.commit()

    asunto, cuerpo = contenido_plantilla("reset", usuario.preferred_language)
    await _enviar_correo(
        sender,
        Correo(
            destino=usuario.email,
            asunto=asunto,
            cuerpo=cuerpo.format(
                codigo=codigo_claro,
                minutos=configuracion.PASSWORD_RESET_CODE_TTL_MINUTES,
                intentos=configuracion.PASSWORD_RESET_MAX_ATTEMPTS,
            ),
        ),
    )


async def verificar_codigo(
    db: AsyncSession,
    data: VerifyCodeRequest,
    *,
    redis_client: Redis | None = None,
) -> str:
    """RF-03 v2: procesa `POST /auth/password/verify-code` (pasos 10-12).

    10. Valida el código contra su HMAC (comparación en tiempo constante),
        la expiración (10 min) y el máximo de 3 intentos fallidos, cuyo
        incremento es **atómico** (compare-and-set en PostgreSQL).
    11. Marca el código como usado (CAS: un solo uso, incluso con peticiones
        simultáneas).
    12. Emite una autorización temporal opaca (`secrets.token_urlsafe(32)`,
        guardada solo como HMAC, 10 minutos, un solo uso) y la devuelve en
        claro **solo** en esta respuesta.

    Todos los errores comparten un único detalle genérico: no revela si el
    correo no existe, si el código es incorrecto, si pertenece a otro usuario
    o si el código anterior fue invalidado.
    """
    correo = normalizar_correo(data.email)
    ahora = datetime.now(timezone.utc)
    max_intentos = configuracion.PASSWORD_RESET_MAX_ATTEMPTS

    usuario = await repository.get_user_by_email(db, correo)
    if (
        usuario is None
        or not usuario.is_active
        or not admite_password_local(usuario)
    ):
        raise CodigoRecuperacionInvalidoException()

    # Mismo orden de bloqueos que `forgot` (fila del usuario → códigos →
    # autorizaciones): las operaciones concurrentes de un mismo correo se
    # serializan y no pueden producir deadlocks.
    await repository.bloquear_usuario_para_recuperacion(db, usuario.id)

    registro = await repository.get_active_reset_code(db, usuario.id, ahora)
    if registro is None:
        # Sin código activo/vigente (expirado, usado o invalidado): mismo error.
        raise CodigoRecuperacionInvalidoException()

    if not security.verificar_codigo_reset(data.code, registro.token_hash):
        # Intento fallido: incremento atómico (nunca supera el máximo).
        intentos = await repository.incrementar_intento_fallido(
            db, registro.id, ahora, max_intentos
        )
        if intentos is not None and intentos >= max_intentos:
            # Tercer fallo: se invalida el código (CAS; idempotente).
            await repository.bloquear_codigo_agotado(
                db, registro.id, ahora, max_intentos
            )
        await db.commit()
        raise CodigoRecuperacionInvalidoException()

    # Paso 11: código correcto → un solo uso (CAS). Si otra petición
    # simultánea lo consumió primero, rowcount == 0 → mismo error genérico.
    if not await repository.consumir_codigo(db, registro.id, ahora, max_intentos):
        await db.rollback()
        raise CodigoRecuperacionInvalidoException()

    # Paso 12: autorización temporal opaca (solo su HMAC se persiste).
    autorizacion_claro = security.generar_autorizacion_reset()
    repository.add_password_reset_authorization(
        db,
        PasswordResetAuthorization(
            user_id=usuario.id,
            code_id=registro.id,
            token_hash=security.hash_codigo_reset(autorizacion_claro),
            created_at=ahora,
            expires_at=ahora
            + timedelta(minutes=configuracion.PASSWORD_RESET_AUTH_TTL_MINUTES),
        ),
    )
    # Código consumido + autorización creada en la MISMA transacción.
    await db.commit()
    return autorizacion_claro


async def restablecer_password(
    db: AsyncSession, data: ResetPasswordRequest
) -> None:
    """RF-03 v2: procesa `POST /auth/password/reset` (pasos 13-15).

    13. Solo la autorización temporal válida permite el cambio; se consume
        con un compare-and-set (un solo uso, aun con peticiones simultáneas).
    14. Hashea la contraseña nueva (bcrypt) y fija `password_changed_at`
        (invalida todos los JWT anteriores).
    15. Invalida la autorización usada, los códigos restantes y las
        autorizaciones pendientes del usuario: todo en UNA transacción.

    Un error de validación o de base de datos lanza excepción y la sesión
    hace rollback (la autorización no queda consumida a medias).
    """
    ahora = datetime.now(timezone.utc)
    registro = await repository.get_authorization_by_hash(
        db, security.hash_codigo_reset(data.authorization)
    )
    if registro is None:
        raise AutorizacionRecuperacionInvalidaException()

    usuario = await repository.get_user_by_id(db, registro.user_id)
    if (
        usuario is None
        or not usuario.is_active
        or not admite_password_local(usuario)
    ):
        raise AutorizacionRecuperacionInvalidaException()

    # Serializa con `forgot` y `verify-code` del mismo usuario (mismo orden
    # de bloqueos: fila del usuario → autorizaciones → códigos).
    await repository.bloquear_usuario_para_recuperacion(db, usuario.id)

    # Compare-and-set: ante dos `/reset` simultáneos con la misma
    # autorización, solo uno obtiene `rowcount == 1`.
    if not await repository.consumir_autorizacion(db, registro.id, ahora):
        raise AutorizacionRecuperacionInvalidaException()

    usuario.password_hash = security.hash_password(data.new_password)
    usuario.password_changed_at = ahora
    db.add(usuario)
    # El cambio deja sin efecto códigos y autorizaciones restantes.
    await repository.invalidate_active_codes(db, usuario.id, ahora)
    await repository.invalidate_active_authorizations(db, usuario.id, ahora)
    await db.commit()
