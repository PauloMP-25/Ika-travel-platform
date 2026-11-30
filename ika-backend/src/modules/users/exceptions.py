"""Excepciones personalizadas del módulo `users` y su manejador HTTP.

El módulo es autocontenido: no depende de `src/core/exceptions.py`. Basta
con llamar a `register_users_exception_handlers(app)` desde `main.py`.
"""

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse


class UsersException(Exception):
    """Base de las excepciones de negocio del módulo `users`."""

    status_code: int = 500
    default_detail: str = "Error en el módulo de usuarios"
    # Identificador estable que el cliente puede usar para lógica (Sprint 4).
    codigo: str = "error_users"

    def __init__(self, detail: str | None = None) -> None:
        self.detail = detail if detail is not None else self.default_detail
        super().__init__(self.detail)


class UserAlreadyExistsException(UsersException):
    """Ya existe un usuario registrado con ese email (HTTP 409)."""

    status_code = 409
    codigo = "usuario_ya_existe"
    default_detail = "Ya existe una cuenta con ese email"

    def __init__(self, email: str) -> None:
        super().__init__(detail=f"Ya existe una cuenta con el email {email}")


class InvalidCredentialsException(UsersException):
    """Email o contraseña incorrectos, o token inválido/expirado (HTTP 401)."""

    status_code = 401
    codigo = "credenciales_invalidas"
    default_detail = "Credenciales incorrectas"


class InactiveUserException(UsersException):
    """La cuenta existe pero está desactivada (HTTP 403)."""

    status_code = 403
    codigo = "cuenta_desactivada"
    default_detail = "La cuenta está desactivada"


# ----------------------------------------------------------------------
# Recuperación de contraseña (RF-03)
# ----------------------------------------------------------------------
class CodigoRecuperacionInvalidoException(UsersException):
    """Código inválido, expirado, agotado o ya usado (HTTP 400).

    Un **único** error genérico para todos los casos (correo inexistente,
    código incorrecto, código de otro usuario, código anterior invalidado,
    intentos agotados): la respuesta no permite adivinar nada.
    """

    status_code = 400
    codigo = "CODIGO_INVALIDO"
    default_detail = "El código es inválido, ha expirado o ya no está disponible"


class AutorizacionRecuperacionInvalidaException(UsersException):
    """Autorización temporal inválida, expirada o ya usada (HTTP 400).

    Mismo patrón genérico: no distingue entre "no existe", "venció" y
    "ya se usó" para no facilitar inferencias.
    """

    status_code = 400
    codigo = "AUTORIZACION_INVALIDA"
    default_detail = (
        "La autorización no es válida, ha expirado o ya no está disponible."
    )


# ----------------------------------------------------------------------
# Autenticación social (Sprint 4, F1)
# ----------------------------------------------------------------------
class TokenSocialInvalidoException(UsersException):
    """El id_token de Google no es válido, está expirado o su `aud`/`iss` no coincide."""

    status_code = 401
    codigo = "TOKEN_SOCIAL_INVALIDO"
    default_detail = "El token de autenticación social no es válido o ha expirado."


class EmailSocialNoVerificadoException(UsersException):
    """Google no tiene el email verificado: no se permite el acceso (HTTP 403)."""

    status_code = 403
    codigo = "EMAIL_NO_VERIFICADO"
    default_detail = "El proveedor social no tiene verificado el correo electrónico."


class ConsentimientoRequeridoException(UsersException):
    """Falta el consentimiento de la política de datos personales (HTTP 428)."""

    status_code = 428
    codigo = "CONSENTIMIENTO_REQUERIDO"
    default_detail = (
        "Debes aceptar la política de tratamiento de datos personales "
        "(acepta_politica_datos=true) para crear la cuenta."
    )


class ProveedorSocialNoSoportadoException(UsersException):
    """El proveedor social pedido no está registrado (HTTP 400)."""

    status_code = 400
    codigo = "PROVEEDOR_NO_SOPORTADO"
    default_detail = "Proveedor de autenticación social no soportado."


def register_users_exception_handlers(app: FastAPI) -> None:
    """Adjunta el manejador de las excepciones de `users` a la app.

    Llamar desde `src/main.py` (una línea) para que las excepciones del
    servicio se traduzcan a su código HTTP en lugar de dar 500.
    """

    @app.exception_handler(UsersException)
    async def handle_users_exception(
        request: Request, exc: UsersException
    ) -> JSONResponse:
        return JSONResponse(
            status_code=exc.status_code,
            content={"detail": exc.detail, "codigo": exc.codigo},
        )
