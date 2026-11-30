"""Pruebas del RF-03 v2 (recuperación de contraseña por CÓDIGO de 6 dígitos).

Cobertura por etapas:

- **Configuración y correo**: `EmailSender`, `SMTPEmailSender`,
  `MockEmailSender`, validación de configuración y plantillas con
  marcadores `{codigo}/{minutos}/{intentos}` (sin enlaces).
- **Seguridad**: generación con `secrets.randbelow`, HMAC-SHA256 con
  pepper obligatorio, comparación en tiempo constante y autorización
  opaca de alta entropía.
- **Persistencia**: `PasswordResetToken` (+`attempts`) y
  `password_reset_authorizations`, solo hashes, operaciones atómicas
  (compare-and-set) y migración Alembic reversible.
- **Endpoints**: `forgot`, `verify-code` y `reset` con respuestas
  genéricas, cooldown, rate limiting, concurrencia, JWT y logs limpios.

Ningún test de este archivo abre una conexión de red: el SMTP se sustituye
por un doble, el envío real se cubre con `MockEmailSender` y Redis con
`FakeRedis`. **Ningún código ni autorización se imprime en los tests.**
"""

from __future__ import annotations

import asyncio
import json
import logging
import re
import subprocess
import sys
import threading
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.schema import UniqueConstraint

from src.core import security
from src.core.config import Configuracion, configuracion
from src.core.database import Base
from src.modules.users import repository, service
from src.modules.users.email import (
    ConfiguracionEmailInvalida,
    Correo,
    EmailSender,
    SMTPEmailSender,
    contenido_plantilla,
    obtener_email_sender,
    validar_configuracion_email,
)
from src.modules.users.exceptions import (
    AutorizacionRecuperacionInvalidaException,
    CodigoRecuperacionInvalidoException,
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
    ResetPasswordRequest,
    VerifyCodeRequest,
)
from src.redis_client import obtener_cliente_redis
from tests.conftest import TestingSessionLocal, run
from tests.modules.fakes import FakeRedis, MockEmailSender

RAIZ_BACKEND = Path(__file__).resolve().parents[2]

URL_FORGOT = "/api/v1/auth/password/forgot"
URL_VERIFY = "/api/v1/auth/password/verify-code"
URL_RESET = "/api/v1/auth/password/reset"
MENSAJE_GENERICO = (
    "Si el correo está registrado, recibirás instrucciones para recuperar tu cuenta."
)
# único detalle genérico de verificación (RF-03 v2)
ERROR_CODIGO = "El código es inválido, ha expirado o ya no está disponible"
CLAVE_NUEVA = "NuevaClaveSegura"
CLAVE_ANTIGUA = "secreto123"

# ----------------------------------------------------------------------
# Dobles
# ----------------------------------------------------------------------
class SMTPFalso:
    """Doble de `smtplib.SMTP` que registra las llamadas, sin red."""

    instancias: list["SMTPFalso"] = []

    def __init__(self, host, port, timeout=None) -> None:
        self.host = host
        self.port = port
        self.timeout = timeout
        self.starttls_contexto = None
        self.login_usuario = None
        self.login_clave = None
        self.mensaje = None
        self.hilo = threading.get_ident()
        self.cerrado = False
        SMTPFalso.instancias.append(self)

    def starttls(self, context=None) -> None:
        self.starttls_contexto = context

    def login(self, user, password) -> None:
        self.login_usuario = user
        self.login_clave = password

    def send_message(self, mensaje) -> None:
        self.mensaje = mensaje

    def quit(self) -> None:
        self.cerrado = True

    def __enter__(self) -> "SMTPFalso":
        return self

    def __exit__(self, exc_type, exc, tb) -> bool:
        self.quit()
        return False


@pytest.fixture(autouse=True)
def _limpiar_smtp_falso():
    SMTPFalso.instancias.clear()
    yield
    SMTPFalso.instancias.clear()


def _cfg(**overrides) -> Configuracion:
    """Configuración controlada (no lee las credenciales reales del `.env`)."""
    base = dict(
        URL_BASE_DATOS="postgresql+asyncpg://usuario:clave@localhost:5432/db",
        SMTP_HOST="smtp.gmail.com",
        SMTP_PORT=587,
        SMTP_STARTTLS=True,
        SMTP_USER="no-reply@ika.pe",
        SMTP_PASSWORD="clave-de-aplicacion-falsa",
        SMTP_FROM="",
        SMTP_TIMEOUT_SEGUNDOS=5.0,
    )
    base.update(overrides)
    return Configuracion(**base)


# ----------------------------------------------------------------------
# Validación de la configuración (al iniciar)
# ----------------------------------------------------------------------
def test_config_valida_no_lanza():
    validar_configuracion_email(_cfg())


@pytest.mark.parametrize(
    "overrides,esperado",
    [
        ({"SMTP_HOST": ""}, "SMTP_HOST"),
        ({"SMTP_PORT": 0}, "SMTP_PORT"),
        ({"SMTP_USER": ""}, "SMTP_USER"),
        ({"SMTP_PASSWORD": ""}, "SMTP_PASSWORD"),
        ({"SMTP_STARTTLS": False}, "SMTP_STARTTLS"),
    ],
)
def test_config_invalida_indica_la_variable(overrides, esperado):
    """La validación nombra la variable, jamás su valor."""
    with pytest.raises(ConfiguracionEmailInvalida) as exc:
        validar_configuracion_email(_cfg(**overrides))
    assert esperado in str(exc.value)


def test_config_invalida_no_filtra_la_clave():
    """El mensaje de error no contiene la contraseña SMTP."""
    with pytest.raises(ConfiguracionEmailInvalida) as exc:
        validar_configuracion_email(_cfg(SMTP_PASSWORD=""))
    assert "clave-de-aplicacion-falsa" not in str(exc.value)


def test_sender_falla_al_iniciar_sin_config():
    """`SMTPEmailSender` valida en `__init__`, antes de poder enviar nada."""
    with pytest.raises(ConfiguracionEmailInvalida):
        SMTPEmailSender(_cfg(SMTP_USER=""))


# ----------------------------------------------------------------------
# Envío SMTP real (con doble, sin red)
# ----------------------------------------------------------------------
def test_smtp_usa_starttls_login_y_send_message(monkeypatch):
    monkeypatch.setattr("smtplib.SMTP", SMTPFalso)
    sender = SMTPEmailSender(_cfg())

    run(sender.enviar(Correo("viajera@ika.pe", "Asunto", "Cuerpo del correo")))

    assert len(SMTPFalso.instancias) == 1
    smtp = SMTPFalso.instancias[0]
    assert smtp.host == "smtp.gmail.com"
    assert smtp.port == 587
    assert smtp.starttls_contexto is not None, "STARTTLS no se habilitó"
    assert smtp.login_usuario == "no-reply@ika.pe"
    assert smtp.login_clave == "clave-de-aplicacion-falsa"
    assert smtp.mensaje["To"] == "viajera@ika.pe"
    assert smtp.cerrado is True


def test_el_envio_bloqueante_corre_en_otro_hilo(monkeypatch):
    """`smtplib` bloquea: se ejecuta vía `anyio.to_thread` (hilo distinto)."""
    monkeypatch.setattr("smtplib.SMTP", SMTPFalso)
    sender = SMTPEmailSender(_cfg())

    run(sender.enviar(Correo("viajera@ika.pe", "Asunto", "Cuerpo")))

    assert SMTPFalso.instancias[0].hilo != threading.get_ident()


def test_smtp_from_por_defecto_es_el_usuario():
    """Si `SMTP_FROM` se omite, se usa `SMTP_USER`."""
    sender = SMTPEmailSender(_cfg(SMTP_FROM=""))
    assert sender._remitente == "no-reply@ika.pe"


# ----------------------------------------------------------------------
# MockEmailSender (pruebas sin conexión a Gmail)
# ----------------------------------------------------------------------
def test_mock_email_sender_captura_sin_red(monkeypatch):
    def _sin_red(*args, **kwargs):  # pragma: no cover - red de seguridad
        raise AssertionError("Los tests no deben abrir conexiones SMTP")

    monkeypatch.setattr("smtplib.SMTP", _sin_red)
    mock = MockEmailSender()

    run(mock.enviar(Correo("a@ika.pe", "Asunto", "Cuerpo")))
    run(mock.enviar(Correo("b@ika.pe", "Asunto 2", "Cuerpo 2")))

    assert mock.cantidad == 2
    assert mock.ultimo().destino == "b@ika.pe"


# ----------------------------------------------------------------------
# Logs sin datos sensibles (nivel SMTP)
# ----------------------------------------------------------------------
def test_logs_no_contienen_clave_ni_cuerpo(monkeypatch, caplog):
    monkeypatch.setattr("smtplib.SMTP", SMTPFalso)
    sender = SMTPEmailSender(_cfg())

    with caplog.at_level(logging.INFO):
        run(
            sender.enviar(
                Correo(
                    "viajera@ika.pe",
                    "Recupera tu contraseña",
                    "Tu código de verificación es: 003821",
                )
            )
        )

    texto = caplog.text
    assert "clave-de-aplicacion-falsa" not in texto
    fuga_codigo = "003821" in texto
    assert not fuga_codigo, "el código de recuperación apareció en logs"
    assert "Tu código" not in texto
    # El destino aparece enmascarado, nunca completo.
    assert "viajera@ika.pe" not in texto
    assert "v***@ika.pe" in texto


# ----------------------------------------------------------------------
# Plantillas (código de 6 dígitos, sin enlaces)
# ----------------------------------------------------------------------
def test_plantillas_es_en():
    asunto_es, cuerpo_es = contenido_plantilla("reset", "es")
    asunto_en, cuerpo_en = contenido_plantilla("reset", "en")
    assert "contraseña" in asunto_es
    assert "password" in asunto_en
    assert cuerpo_es != cuerpo_en


def test_plantilla_con_idioma_desconocido_usa_es():
    asunto, _ = contenido_plantilla("reset", "fr")
    assert asunto == contenido_plantilla("reset", "es")[0]


def test_plantilla_aviso_google():
    asunto_es, cuerpo_es = contenido_plantilla("google", "es")
    assert "Google" in asunto_es
    assert "Google" in cuerpo_es


def test_plantilla_de_codigo_usa_los_tres_marcadores():
    for idioma in ("es", "en"):
        _, cuerpo = contenido_plantilla("reset", idioma)
        assert "{codigo}" in cuerpo
        assert "{minutos}" in cuerpo
        assert "{intentos}" in cuerpo


def test_plantilla_no_contiene_enlace_ni_url():
    """El flujo por código no envía ningún enlace (RF-03 v2)."""
    for clave in ("reset", "google"):
        asunto, cuerpo = contenido_plantilla(clave, "es")
        assert "://" not in asunto + cuerpo
        assert "{enlace}" not in cuerpo
        assert "{token}" not in cuerpo


# ======================================================================
# Seguridad: código de 6 dígitos + HMAC + autorización opaca
# ======================================================================
def test_generar_codigo_reset_longitud_y_formato():
    """Siempre 6 dígitos exactos (el código es un string)."""
    for _ in range(500):
        codigo = security.generar_codigo_reset(6)
        assert isinstance(codigo, str)
        assert re.fullmatch(r"\d{6}", codigo), codigo


def test_generar_codigo_reset_admite_ceros_iniciales(monkeypatch):
    """`secrets.randbelow` + zero-padding: 42 → «000042», 0 → «000000»."""
    monkeypatch.setattr(security.secrets, "randbelow", lambda n: 42)
    assert security.generar_codigo_reset(6) == "000042"
    monkeypatch.setattr(security.secrets, "randbelow", lambda n: 0)
    assert security.generar_codigo_reset(6) == "000000"


def test_hash_codigo_reset_es_determinista_y_usa_pepper():
    a = security.hash_codigo_reset("003821", pepper="pepper-a")
    b = security.hash_codigo_reset("003821", pepper="pepper-a")
    c = security.hash_codigo_reset("003821", pepper="pepper-b")
    d = security.hash_codigo_reset("003822", pepper="pepper-a")

    assert a == b, "mismo valor + mismo pepper = mismo hash"
    assert a != c, "el pepper cambia el hash"
    assert a != d, "un dígito distinto cambia el hash"
    assert len(a) == 64, "HMAC-SHA256 en hex = 64 caracteres"
    assert "003821" not in a, "el hash no debe contener el código en claro"


def test_verificar_codigo_reset_compara_en_tiempo_constante():
    hash_ = security.hash_codigo_reset("123456", pepper="p")
    assert security.verificar_codigo_reset("123456", hash_, pepper="p") is True
    assert security.verificar_codigo_reset("123457", hash_, pepper="p") is False
    assert security.verificar_codigo_reset("123456", hash_, pepper="otro") is False


def test_pepper_obligatorio_sin_valor_en_mensaje(monkeypatch):
    """Sin pepper, el HMAC de 6 dígitos sería reversible: se rechaza."""
    monkeypatch.setattr(configuracion, "PASSWORD_RESET_PEPPER", "")

    with pytest.raises(ValueError) as exc:
        security.hash_codigo_reset("123456")

    mensaje = str(exc.value)
    assert "PASSWORD_RESET_PEPPER" in mensaje, "debe nombrar la variable"
    # El mensaje jamás filtra valores (aquí no hay ninguno que filtrar).
    assert "=" not in mensaje

    with pytest.raises(ValueError):
        security.validar_pepper_configurado()


def test_validar_pepper_configurado_con_valor(monkeypatch):
    monkeypatch.setattr(configuracion, "PASSWORD_RESET_PEPPER", "x" * 32)
    security.validar_pepper_configurado()  # no lanza


def test_generar_autorizacion_reset_es_opaca_y_de_alta_entropia():
    valores = [security.generar_autorizacion_reset() for _ in range(50)]

    assert len(set(valores)) == 50, "cada autorización debe ser única"
    assert all(isinstance(v, str) and len(v) >= 43 for v in valores)
    assert all(re.fullmatch(r"[A-Za-z0-9_-]+", v) for v in valores)
    # Opaca: no contiene el id del usuario ni ningún separador estructural.
    assert not any(v.startswith("user") or ":" in v for v in valores)


# ======================================================================
# Persistencia (PostgreSQL)
# ======================================================================
def _usuario(**overrides) -> User:
    ahora = datetime.now(timezone.utc)
    campos = dict(
        email="viajera@ika.pe",
        password_hash=security.hash_password(CLAVE_ANTIGUA),
        full_name="Viajera Ica",
        auth_provider=AuthProvider.EMAIL,
        role=UserRole.TOURIST,
        preferred_language="es",
        preferences=[],
        is_active=True,
        created_at=ahora,
        updated_at=ahora,
    )
    campos.update(overrides)
    return User(**campos)


def _codigo(
    user_id,
    codigo_claro: str,
    *,
    segundos: int = 600,
    usado: bool = False,
    attempts: int = 0,
) -> PasswordResetToken:
    ahora = datetime.now(timezone.utc)
    return PasswordResetToken(
        user_id=user_id,
        token_hash=security.hash_codigo_reset(codigo_claro),
        created_at=ahora,
        expires_at=ahora + timedelta(seconds=segundos),
        used_at=ahora if usado else None,
        attempts=attempts,
    )


def test_esquema_de_password_reset_tokens():
    """Columnas, unicidad y FK en cascada exigidas por el RF-03 v2."""
    tabla = Base.metadata.tables["password_reset_tokens"]

    assert tabla.c.token_hash.nullable is False, "token_hash debe ser NOT NULL"
    assert tabla.c.token_hash.type.length == 64, "HMAC-SHA256 en hex = 64"
    assert tabla.c.used_at.nullable is True, "used_at debe ser anulable"
    assert tabla.c.expires_at.nullable is False
    assert tabla.c.created_at.nullable is False
    assert tabla.c.attempts.nullable is False, "attempts debe ser NOT NULL"
    assert tabla.c.attempts.default is not None, "attempts tiene valor por defecto"

    restricciones = [c for c in tabla.constraints if isinstance(c, UniqueConstraint)]
    assert any("token_hash" in r.columns.keys() for r in restricciones), (
        "token_hash debe ser único"
    )
    assert any(
        indice.name == "ix_password_reset_tokens_user_id"
        for indice in tabla.indexes
    ), "falta el índice sobre user_id"

    fk = next(iter(tabla.c.user_id.foreign_keys))
    assert fk.target_fullname == "users.id"
    assert fk.ondelete == "CASCADE", "eliminación en cascada hacia users.id"


def test_esquema_de_password_reset_authorizations():
    """La autorización temporal vive en su propia tabla (RF-03 v2)."""
    tabla = Base.metadata.tables["password_reset_authorizations"]

    assert tabla.c.token_hash.nullable is False
    assert tabla.c.token_hash.type.length == 64
    assert tabla.c.used_at.nullable is True
    assert tabla.c.expires_at.nullable is False
    assert tabla.c.created_at.nullable is False
    assert tabla.c.code_id.nullable is True, "code_id puede ser SET NULL"

    restricciones = [c for c in tabla.constraints if isinstance(c, UniqueConstraint)]
    assert any("token_hash" in r.columns.keys() for r in restricciones)
    assert any(
        indice.name == "ix_password_reset_authorizations_user_id"
        for indice in tabla.indexes
    ), "falta el índice sobre user_id"

    fk_usuario = next(iter(tabla.c.user_id.foreign_keys))
    assert fk_usuario.target_fullname == "users.id"
    assert fk_usuario.ondelete == "CASCADE"

    fk_codigo = next(iter(tabla.c.code_id.foreign_keys))
    assert fk_codigo.target_fullname == "password_reset_tokens.id"
    assert fk_codigo.ondelete == "SET NULL", "borrar el código no borra la auth"


def test_usuario_tiene_password_changed_at():
    columna = Base.metadata.tables["users"].c.password_changed_at
    assert columna.nullable is True
    assert columna.type.timezone is True


def test_solo_se_almacena_el_hmac_de_codigo_y_autorizacion(db_session):
    """Ni el código ni la autorización aparecen jamás en texto claro."""
    codigo_claro = "004821"
    auth_claro = security.generar_autorizacion_reset()

    async def _guardar():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        fila_codigo = _codigo(usuario.id, codigo_claro)
        repository.add_password_reset_token(db_session, fila_codigo)
        await db_session.commit()
        await db_session.refresh(fila_codigo)
        ahora = datetime.now(timezone.utc)
        repository.add_password_reset_authorization(
            db_session,
            PasswordResetAuthorization(
                user_id=usuario.id,
                code_id=fila_codigo.id,
                token_hash=security.hash_codigo_reset(auth_claro),
                created_at=ahora,
                expires_at=ahora + timedelta(minutes=10),
            ),
        )
        await db_session.commit()
        return (
            await repository.get_password_reset_token_by_hash(
                db_session, security.hash_codigo_reset(codigo_claro)
            ),
            await repository.get_authorization_by_hash(
                db_session, security.hash_codigo_reset(auth_claro)
            ),
        )

    fila_codigo, fila_auth = run(_guardar())

    assert fila_codigo is not None and fila_auth is not None
    assert len(fila_codigo.token_hash) == 64
    assert len(fila_auth.token_hash) == 64

    for fila in (fila_codigo, fila_auth):
        valores = " ".join(
            str(getattr(fila, columna.name)) for columna in fila.__table__.columns
        )
        assert codigo_claro not in valores, "el código en claro apareció en la BD"
        assert auth_claro not in valores, "la autorización en claro apareció en la BD"


def test_hash_de_codigo_es_unico(db_session):
    async def _duplicar():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        repository.add_password_reset_token(
            db_session, _codigo(usuario.id, "111111")
        )
        await db_session.commit()
        repository.add_password_reset_token(
            db_session, _codigo(usuario.id, "111111")
        )
        await db_session.commit()

    with pytest.raises(IntegrityError):
        run(_duplicar())
    run(db_session.rollback())


def test_hash_de_autorizacion_es_unico(db_session):
    async def _duplicar():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        hash_ = security.hash_codigo_reset("valor-fijo-de-autorizacion")
        ahora = datetime.now(timezone.utc)
        for _ in range(2):
            repository.add_password_reset_authorization(
                db_session,
                PasswordResetAuthorization(
                    user_id=usuario.id,
                    token_hash=hash_,
                    created_at=ahora,
                    expires_at=ahora + timedelta(minutes=10),
                ),
            )
            await db_session.commit()

    with pytest.raises(IntegrityError):
        run(_duplicar())
    run(db_session.rollback())


def test_codigos_y_autorizaciones_se_eliminan_en_cascada(db_session):
    async def _borrar_usuario():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        repository.add_password_reset_token(
            db_session, _codigo(usuario.id, "222222")
        )
        await db_session.commit()
        ahora = datetime.now(timezone.utc)
        repository.add_password_reset_authorization(
            db_session,
            PasswordResetAuthorization(
                user_id=usuario.id,
                token_hash=security.hash_codigo_reset("auth-cascada"),
                created_at=ahora,
                expires_at=ahora + timedelta(minutes=10),
            ),
        )
        await db_session.commit()

        await db_session.delete(usuario)
        await db_session.commit()

        return (
            await repository.get_password_reset_token_by_hash(
                db_session, security.hash_codigo_reset("222222")
            ),
            await repository.get_authorization_by_hash(
                db_session, security.hash_codigo_reset("auth-cascada")
            ),
        )

    codigo, auth = run(_borrar_usuario())
    assert codigo is None, "los códigos deben caer con el usuario"
    assert auth is None, "las autorizaciones deben caer con el usuario"


def test_invalidar_codigos_previos_deja_un_solo_activo(db_session):
    """Cada solicitud nueva invalida los códigos anteriores (mismo COMMIT)."""
    activo_viejo = security.hash_codigo_reset("333111")
    activo_reciente = security.hash_codigo_reset("333222")
    ya_usado = security.hash_codigo_reset("333333")
    usado_hace_rato = datetime.now(timezone.utc) - timedelta(minutes=5)

    async def _preparar():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        for hash_ in (activo_viejo, activo_reciente):
            repository.add_password_reset_token(
                db_session,
                PasswordResetToken(
                    user_id=usuario.id,
                    token_hash=hash_,
                    created_at=datetime.now(timezone.utc),
                    expires_at=datetime.now(timezone.utc) + timedelta(minutes=10),
                    attempts=0,
                ),
            )
        fila_usado = PasswordResetToken(
            user_id=usuario.id,
            token_hash=ya_usado,
            created_at=usado_hace_rato - timedelta(minutes=10),
            expires_at=usado_hace_rato,
            used_at=usado_hace_rato,
            attempts=0,
        )
        repository.add_password_reset_token(db_session, fila_usado)
        await db_session.commit()

        afectados = await repository.invalidate_active_codes(
            db_session, usuario.id, datetime.now(timezone.utc)
        )
        await db_session.commit()
        return afectados, fila_usado

    afectados, fila_usado = run(_preparar())

    assert afectados == 2, "solo deben invalidarse los dos códigos activos"

    async def _consultar():
        filas = []
        for hash_ in (activo_viejo, activo_reciente, ya_usado):
            filas.append(
                await repository.get_password_reset_token_by_hash(db_session, hash_)
            )
        return filas

    viejo_fila, reciente_fila, usado_fila = run(_consultar())

    assert viejo_fila.used_at is not None, "el código viejo quedó invalidado"
    assert reciente_fila.used_at is not None
    assert usado_fila.used_at == usado_hace_rato, (
        "un código ya usado no debe re-marcarse"
    )


def test_invalidar_autorizaciones_activas(db_session):
    async def _preparar():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        ahora = datetime.now(timezone.utc)
        activa = PasswordResetAuthorization(
            user_id=usuario.id,
            token_hash=security.hash_codigo_reset("auth-activa"),
            created_at=ahora,
            expires_at=ahora + timedelta(minutes=10),
        )
        usada = PasswordResetAuthorization(
            user_id=usuario.id,
            token_hash=security.hash_codigo_reset("auth-usada"),
            created_at=ahora,
            expires_at=ahora + timedelta(minutes=10),
            used_at=ahora - timedelta(minutes=1),
        )
        repository.add_password_reset_authorization(db_session, activa)
        repository.add_password_reset_authorization(db_session, usada)
        await db_session.commit()

        afectadas = await repository.invalidate_active_authorizations(
            db_session, usuario.id, ahora
        )
        await db_session.commit()
        return afectadas, activa, usada

    afectadas, activa, usada = run(_preparar())

    assert afectadas == 1, "solo la autorización activa se invalida"

    async def _leer(hash_: str):
        return await repository.get_authorization_by_hash(
            db_session, security.hash_codigo_reset(hash_)
        )

    # El UPDATE se ejecutó vía SQL: se relee desde la BD (el objeto en
    # memoria conserva el valor previo).
    activa_bd = run(_leer("auth-activa"))
    usada_bd = run(_leer("auth-usada"))

    assert activa_bd.used_at is not None, "la activa quedó invalidada"
    # La usada conserva su marca original (no se re-mmarca con el nuevo valor).
    assert usada_bd.used_at is not None
    assert usada_bd.used_at == usada.used_at


def test_incremento_de_intentos_es_atomico(db_session):
    """`UPDATE ... RETURNING` consume exactamente un intento por llamada."""
    max_intentos = 3

    async def _preparar():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        registro = _codigo(usuario.id, "444555")
        repository.add_password_reset_token(db_session, registro)
        await db_session.commit()
        return registro

    registro = run(_preparar())
    ahora = datetime.now(timezone.utc)

    resultados = []
    for _ in range(4):
        resultados.append(
            run(
                repository.incrementar_intento_fallido(
                    db_session, registro.id, ahora, max_intentos
                )
            )
        )
        run(db_session.commit())

    assert resultados == [1, 2, 3, None], (
        "el contador no debe superar el máximo (compare-and-set)"
    )


def test_bloqueo_en_el_tercer_intento_es_atomico(db_session):
    max_intentos = 3

    async def _preparar():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        registro = _codigo(usuario.id, "444666", attempts=3)
        repository.add_password_reset_token(db_session, registro)
        await db_session.commit()
        # Tras el commit el ORM expira los atributos: se captura el id
        # dentro de la corrutina (contexto greenlet) para usarlo fuera.
        return registro.id

    codigo_id = run(_preparar())
    ahora = datetime.now(timezone.utc)

    bloqueado = run(
        repository.bloquear_codigo_agotado(db_session, codigo_id, ahora, max_intentos)
    )
    run(db_session.commit())
    segundo_bloqueo = run(
        repository.bloquear_codigo_agotado(db_session, codigo_id, ahora, max_intentos)
    )
    run(db_session.commit())

    assert bloqueado is True, "el tercer intento debe invalidar el código"
    assert segundo_bloqueo is False, "el bloqueo es idempotente (CAS)"

    async def _leer():
        return await repository.get_password_reset_token_by_hash(
            db_session, security.hash_codigo_reset("444666")
        )

    assert run(_leer()).used_at is not None


def test_consumir_codigo_es_atomico(db_session):
    """Compare-and-set: dos verificaciones simultáneas → un solo uso."""
    async def _preparar():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        registro = _codigo(usuario.id, "777888")
        repository.add_password_reset_token(db_session, registro)
        await db_session.commit()
        return registro

    registro = run(_preparar())
    ahora = datetime.now(timezone.utc)

    primera = run(repository.consumir_codigo(db_session, registro.id, ahora, 3))
    run(db_session.commit())
    segunda = run(repository.consumir_codigo(db_session, registro.id, ahora, 3))
    run(db_session.commit())

    assert primera is True, "la primera petición debe ganar la carrera"
    assert segunda is False, "el código no puede validarse dos veces"


def test_consumir_autorizacion_es_atomico(db_session):
    async def _preparar():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        ahora = datetime.now(timezone.utc)
        auth = PasswordResetAuthorization(
            user_id=usuario.id,
            token_hash=security.hash_codigo_reset("auth-carrera"),
            created_at=ahora,
            expires_at=ahora + timedelta(minutes=10),
        )
        repository.add_password_reset_authorization(db_session, auth)
        await db_session.commit()
        return auth

    auth = run(_preparar())
    ahora = datetime.now(timezone.utc)

    primera = run(repository.consumir_autorizacion(db_session, auth.id, ahora))
    run(db_session.commit())
    segunda = run(repository.consumir_autorizacion(db_session, auth.id, ahora))
    run(db_session.commit())

    assert primera is True
    assert segunda is False, "una autorización no sirve dos veces"


def test_codigo_expira_exactamente_a_los_10_minutos(db_session):
    """En el instante límite (`expires_at == ahora`) el código ya no vale."""
    async def _preparar():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        registro = _codigo(usuario.id, "999001", segundos=600)
        repository.add_password_reset_token(db_session, registro)
        await db_session.commit()
        # Se captura dentro de la corrutina: tras el commit el ORM expira
        # los atributos y acceder a ellos fuera del greenlet falla.
        return registro.id, registro.expires_at

    codigo_id, limite = run(_preparar())  # límite = creado + 10 minutos

    # Un segundo ANTES del límite: sigue vigente.
    justo_antes = run(
        repository.consumir_codigo(
            db_session, codigo_id, limite - timedelta(seconds=1), 3
        )
    )
    run(db_session.rollback())

    # EXACTAMENTE en el límite: caducó (condición `expires_at > ahora`).
    en_el_limite = run(
        repository.consumir_codigo(db_session, codigo_id, limite, 3)
    )
    run(db_session.rollback())

    assert justo_antes is True, "a los 9:59 el código debe seguir vigente"
    assert en_el_limite is False, "a los 10:00 exactos el código caducó"


def test_get_active_reset_code_devuelve_solo_el_vigente(db_session):
    async def _preparar():
        usuario = _usuario()
        repository.add_user(db_session, usuario)
        await db_session.commit()
        await db_session.refresh(usuario)
        repository.add_password_reset_token(
            db_session, _codigo(usuario.id, "555111", segundos=-1)
        )
        repository.add_password_reset_token(
            db_session, _codigo(usuario.id, "555222", usado=True)
        )
        repository.add_password_reset_token(
            db_session, _codigo(usuario.id, "555333", segundos=600)
        )
        await db_session.commit()
        return usuario

    usuario = run(_preparar())
    activo = run(
        repository.get_active_reset_code(
            db_session, usuario.id, datetime.now(timezone.utc)
        )
    )

    assert activo is not None
    assert activo.token_hash == security.hash_codigo_reset("555333")


# ----------------------------------------------------------------------
# Migraciones Alembic (SQL en modo offline: sin tocar ninguna BD)
# ----------------------------------------------------------------------
def _alembic_sql(*args: str) -> str:
    """Genera SQL en modo offline (sin tocar ninguna base de datos)."""
    proceso = subprocess.run(
        [sys.executable, "-m", "alembic", *args, "--sql"],
        cwd=RAIZ_BACKEND,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    assert proceso.returncode == 0, proceso.stderr
    return proceso.stdout


def test_migracion_rf_03_v1_es_reversible():
    """La migración original del enlace sigue siendo reversible."""
    sql_subida = _alembic_sql("upgrade", "head")

    assert "CREATE TABLE password_reset_tokens" in sql_subida
    assert "password_changed_at" in sql_subida
    assert "uq_password_reset_tokens_token_hash" in sql_subida
    assert "ix_password_reset_tokens_user_id" in sql_subida
    assert "FOREIGN KEY(user_id) REFERENCES users (id) ON DELETE CASCADE" in sql_subida

    sql_bajada = _alembic_sql("downgrade", "e5c1a7b93f28:d4af4f66c370")

    assert "DROP TABLE password_reset_tokens" in sql_bajada
    assert "ALTER TABLE users DROP COLUMN password_changed_at" in sql_bajada
    # El downgrade solo revierte la migración RF-03.
    assert "DROP TABLE users" not in sql_bajada
    assert "DROP TABLE weather_alert" not in sql_bajada


def test_migracion_rf_03_v2_es_reversible():
    """`c7f3a9d21b64`: upgrade crea todo lo que downgrade deshace."""
    sql_subida = _alembic_sql("upgrade", "4c8877ef9901:head")

    assert "ADD COLUMN attempts" in sql_subida, "falta attempts en tokens"
    assert "CREATE TABLE password_reset_authorizations" in sql_subida
    assert "uq_password_reset_authorizations_token_hash" in sql_subida
    assert "ix_password_reset_authorizations_user_id" in sql_subida
    assert (
        "FOREIGN KEY(user_id) REFERENCES users (id) ON DELETE CASCADE"
        in sql_subida
    ), "falta la FK de user_id en password_reset_authorizations"
    assert (
        "FOREIGN KEY(code_id) REFERENCES password_reset_tokens (id) ON DELETE SET NULL"
        in sql_subida
    )
    # Invalidación controlada de los códigos antiguos (sin borrar nada).
    assert "UPDATE password_reset_tokens SET used_at" in sql_subida

    sql_bajada = _alembic_sql("downgrade", "head:4c8877ef9901")

    assert "DROP TABLE password_reset_authorizations" in sql_bajada
    assert "DROP INDEX ix_password_reset_authorizations_user_id" in sql_bajada
    assert "DROP COLUMN attempts" in sql_bajada
    # El downgrade no toca tablas ajenas ni borra usuarios.
    assert "DROP TABLE users" not in sql_bajada


def test_migracion_v2_no_borra_registros_ni_usuarios():
    """Los registros antiguos se invalidan; jamás se borran."""
    sql = _alembic_sql("upgrade", "4c8877ef9901:head")

    assert "DELETE FROM" not in sql, "la migración no debe borrar filas"
    assert "DROP TABLE" not in sql, "la migración no debe borrar tablas"
    assert "TRUNCATE" not in sql


def test_migracion_no_modifica_tablas_ajenas():
    """La migración RF-03 v2 solo toca `password_reset_*`."""
    sql = _alembic_sql("upgrade", "4c8877ef9901:head")

    assert "password_reset_authorizations" in sql
    for tabla_ajena in ("weather", "catalog", "emergency", "review", "analytics"):
        assert tabla_ajena not in sql.lower().replace("password_reset", ""), (
            f"la migración RF-03 v2 toca la tabla {tabla_ajena}"
        )


def test_migracion_v2_no_contiene_secretos():
    """La migración no embebe códigos, autorizaciones ni peppers."""
    sql = _alembic_sql("upgrade", "4c8877ef9901:head")

    assert not re.search(r"\b[0-9a-f]{64}\b", sql), "hash de 64 hex en la migración"
    assert "pepper" not in sql.lower()


# ======================================================================
# Fixtures de endpoints (siempre con dobles: sin red, sin SMTP real)
# ======================================================================
@pytest.fixture
def mock_sender() -> MockEmailSender:
    """Doble de correo: los tests nunca abren una conexión con Gmail."""
    return MockEmailSender()


@pytest.fixture
def sender_en_app(client, app, mock_sender) -> MockEmailSender:
    app.dependency_overrides[obtener_email_sender] = lambda: mock_sender
    return mock_sender


# Redis en memoria para TODOS los tests del módulo: evita los timeouts de
# conexión real y permite ejercer rate limit y cooldown de forma controlada.
_REDIS_ACTUAL: dict[str, FakeRedis] = {}


@pytest.fixture(autouse=True)
def _redis_en_memoria(app):
    fake = FakeRedis()
    _REDIS_ACTUAL["actual"] = fake
    app.dependency_overrides[obtener_cliente_redis] = lambda: fake
    try:
        yield fake
    finally:
        app.dependency_overrides.pop(obtener_cliente_redis, None)
        _REDIS_ACTUAL.pop("actual", None)


@pytest.fixture
def redis_falso(_redis_en_memoria) -> FakeRedis:
    """Mismo FakeRedis que el autouse, expuesto para las aserciones."""
    return _redis_en_memoria


# ----------------------------------------------------------------------
# Helpers
# ----------------------------------------------------------------------
async def _guardar_en_bd(usuario: User) -> User:
    async with TestingSessionLocal() as db:
        db.add(usuario)
        await db.commit()
        await db.refresh(usuario)
        return usuario


def _crear_usuario(**overrides) -> User:
    return run(_guardar_en_bd(_usuario(**overrides)))


def _usuario_bd(email: str = "viajera@ika.pe") -> User | None:
    async def _buscar():
        async with TestingSessionLocal() as db:
            resultado = await db.execute(select(User).where(User.email == email))
            return resultado.scalar_one_or_none()

    return run(_buscar())


async def _codigos_en_bd() -> list[PasswordResetToken]:
    async with TestingSessionLocal() as db:
        resultado = await db.execute(select(PasswordResetToken))
        return list(resultado.scalars().all())


async def _autorizaciones_en_bd() -> list[PasswordResetAuthorization]:
    async with TestingSessionLocal() as db:
        resultado = await db.execute(select(PasswordResetAuthorization))
        return list(resultado.scalars().all())


def _insertar_codigo_bd(
    user_id, codigo_claro: str, **kwargs
) -> PasswordResetToken:
    async def _crear():
        async with TestingSessionLocal() as db:
            registro = _codigo(user_id, codigo_claro, **kwargs)
            db.add(registro)
            await db.commit()
            await db.refresh(registro)
            return registro

    return run(_crear())


def _insertar_autorizacion_bd(
    user_id, auth_claro: str, *, segundos: int = 600, code_id=None, usado: bool = False
) -> PasswordResetAuthorization:
    async def _crear():
        async with TestingSessionLocal() as db:
            ahora = datetime.now(timezone.utc)
            registro = PasswordResetAuthorization(
                user_id=user_id,
                code_id=code_id,
                token_hash=security.hash_codigo_reset(auth_claro),
                created_at=ahora,
                expires_at=ahora + timedelta(seconds=segundos),
                used_at=ahora if usado else None,
            )
            db.add(registro)
            await db.commit()
            await db.refresh(registro)
            return registro

    return run(_crear())


def _codigo_del_correo(correo: Correo) -> str:
    """Extrae el código de 6 dígitos del cuerpo (nunca se imprime)."""
    coincidencias = re.findall(r"(?<!\d)\d{6}(?!\d)", correo.cuerpo)
    assert coincidencias, "el correo no contiene un código de 6 dígitos"
    return coincidencias[0]


def _romper_cooldown(email: str) -> None:
    """Vence el cooldown y limpia el contador por correo (sin sleep).

    Los tests de flujo re-solicitan el mismo correo varias veces; el
    cooldown (60 s) y el límite por correo (3/hora) se resetean aquí para
    que no interfieran. Los tests de rate limit usan `client.post` directo,
    sin este helper, y ejercen los límites de verdad.
    """
    fake = _REDIS_ACTUAL["actual"]
    fake.forzar_expiracion(f"cooldown:password_reset_cooldown:{email}")
    fake.conteos.pop(f"limite:password_reset_email:{email}", None)


def _solicitar_codigo(
    client, mock_sender, email: str = "viajera@ika.pe"
) -> str:
    """POST /forgot (rompiendo el cooldown) y devuelve el código del correo."""
    _romper_cooldown(email)
    r = client.post(URL_FORGOT, json={"email": email})
    assert r.status_code == 202, r.text
    return _codigo_del_correo(mock_sender.ultimo())


def _verificar(client, email: str, codigo: str):
    return client.post(URL_VERIFY, json={"email": email, "code": codigo})


def _autorizacion_de(client, mock_sender, email: str = "viajera@ika.pe") -> str:
    """Flujo completo forgot → verify-code; devuelve la autorización."""
    codigo = _solicitar_codigo(client, mock_sender, email)
    r = _verificar(client, email, codigo)
    assert r.status_code == 200, r.text
    return r.json()["authorization"]


def _reset(client, authorization: str, clave: str = CLAVE_NUEVA):
    return client.post(
        URL_RESET, json={"authorization": authorization, "new_password": clave}
    )


# ======================================================================
# POST /auth/password/forgot
# ======================================================================
def test_forgot_correo_existente_devuelve_202_y_envia_codigo(
    client, sender_en_app, mock_sender
):
    _crear_usuario()

    r = client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})

    assert r.status_code == 202
    assert r.json() == {"detail": MENSAJE_GENERICO}
    assert mock_sender.cantidad == 1

    codigo_claro = _codigo_del_correo(mock_sender.ultimo())
    assert re.fullmatch(r"\d{6}", codigo_claro), "el correo lleva 6 dígitos"

    filas = run(_codigos_en_bd())
    assert len(filas) == 1, "solo debe existir un código activo"
    assert filas[0].token_hash == security.hash_codigo_reset(codigo_claro)
    assert len(filas[0].token_hash) == 64
    assert codigo_claro not in filas[0].token_hash, "el código en claro no se guarda"
    assert filas[0].used_at is None
    assert filas[0].attempts == 0

    # TTL del código: 10 minutos.
    restante = filas[0].expires_at - filas[0].created_at
    assert timedelta(minutes=9, seconds=30) <= restante <= timedelta(
        minutes=10, seconds=30
    )


def test_forgot_correo_inexistente_misma_respuesta(client, sender_en_app, mock_sender):
    r = client.post(URL_FORGOT, json={"email": "nadie@ika.pe"})

    assert r.status_code == 202
    assert r.json() == {"detail": MENSAJE_GENERICO}
    assert mock_sender.cantidad == 0, "no se envía correo a cuentas inexistentes"
    assert run(_codigos_en_bd()) == []


def test_forgot_cuenta_inactiva_misma_respuesta(client, sender_en_app, mock_sender):
    _crear_usuario(is_active=False)

    r = client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})

    assert r.status_code == 202
    assert r.json() == {"detail": MENSAJE_GENERICO}
    assert mock_sender.cantidad == 0
    assert run(_codigos_en_bd()) == [], "una cuenta inactiva no recibe código"


def test_forgot_cuenta_exclusivamente_google(client, sender_en_app, mock_sender):
    _crear_usuario(
        auth_provider=AuthProvider.GOOGLE,
        provider_id="sub-google-1",
        password_hash=None,
    )

    r = client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})

    # Misma respuesta 202 que cualquier otra cuenta (evita enumeración).
    assert r.status_code == 202
    assert r.json() == {"detail": MENSAJE_GENERICO}
    assert run(_codigos_en_bd()) == [], "Google-only no recibe código de reset"

    assert mock_sender.cantidad == 1
    aviso = mock_sender.ultimo()
    assert "Google" in aviso.cuerpo
    assert not re.search(r"(?<!\d)\d{6}(?!\d)", aviso.cuerpo), (
        "el aviso a Google-only no debe llevar código"
    )


def test_respuesta_identica_en_los_cuatro_casos(client, sender_en_app, mock_sender):
    """Existente, inexistente, inactiva y solo-Google: misma respuesta."""
    _crear_usuario(email="local@ika.pe")
    _crear_usuario(email="inactiva@ika.pe", is_active=False)
    _crear_usuario(
        email="google@ika.pe",
        auth_provider=AuthProvider.GOOGLE,
        provider_id="sub-google-2",
        password_hash=None,
    )

    correos = [
        "local@ika.pe",
        "nadie@ika.pe",
        "inactiva@ika.pe",
        "google@ika.pe",
    ]
    respuestas = [
        client.post(URL_FORGOT, json={"email": correo}).json()
        for correo in correos
    ]

    assert len({json.dumps(r, sort_keys=True) for r in respuestas}) == 1, respuestas


def test_forgot_normaliza_el_correo_de_entrada(client, sender_en_app, mock_sender):
    """Mayúsculas en la entrada encuentran a la cuenta (normalización)."""
    _crear_usuario()

    r = client.post(URL_FORGOT, json={"email": "Viajera@Ika.pe"})

    assert r.status_code == 202
    assert mock_sender.cantidad == 1, "la normalización debe encontrar la cuenta"
    assert run(_codigos_en_bd())[0].user_id == _usuario_bd().id


def test_forgot_invalida_codigos_y_autorizaciones_anteriores(
    client, sender_en_app, mock_sender
):
    _crear_usuario()
    codigo_viejo = _solicitar_codigo(client, mock_sender)
    auth_vieja = _verificar(client, "viajera@ika.pe", codigo_viejo).json()[
        "authorization"
    ]

    codigo_nuevo = _solicitar_codigo(client, mock_sender)

    filas = run(_codigos_en_bd())
    activos = [f for f in filas if f.used_at is None]
    assert len(activos) == 1, "una solicitud nueva deja un solo código activo"
    assert activos[0].token_hash == security.hash_codigo_reset(codigo_nuevo)

    # La autorización emitida con el código anterior queda invalidada.
    r = _reset(client, auth_vieja)
    assert r.status_code == 400
    assert r.json()["codigo"] == "AUTORIZACION_INVALIDA"

    # Y el código anterior ya no verifica.
    r2 = _verificar(client, "viajera@ika.pe", codigo_viejo)
    assert r2.status_code == 400
    assert r2.json()["detail"] == ERROR_CODIGO


def test_cooldown_de_60_segundos_entre_solicitudes(
    client, sender_en_app, mock_sender, redis_falso
):
    _crear_usuario()

    r1 = client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})
    correos_tras_1 = mock_sender.cantidad

    r2 = client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})

    assert r1.status_code == 202 and r2.status_code == 202
    assert r1.json() == r2.json() == {"detail": MENSAJE_GENERICO}
    assert mock_sender.cantidad == correos_tras_1, (
        "dentro del cooldown no se emite otro código"
    )
    assert len([f for f in run(_codigos_en_bd()) if f.used_at is None]) == 1
    assert "cooldown:password_reset_cooldown:viajera@ika.pe" in redis_falso.claves

    # Vencido el cooldown, la re-solicitud sí emite un código nuevo.
    _romper_cooldown("viajera@ika.pe")
    r3 = client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})
    assert r3.status_code == 202
    assert mock_sender.cantidad == correos_tras_1 + 1


def test_reenvio_genera_codigo_nuevo_distinto(client, sender_en_app, mock_sender):
    """Reutilizar /forgot es el «reenviar»: código nuevo e intentos a cero."""
    _crear_usuario()
    primero = _solicitar_codigo(client, mock_sender)
    segundo = _solicitar_codigo(client, mock_sender)

    assert primero != segundo

    filas = run(_codigos_en_bd())
    activos = [f for f in filas if f.used_at is None]
    assert len(activos) == 1
    assert activos[0].attempts == 0, "el código nuevo arranca sin intentos"
    assert activos[0].token_hash == security.hash_codigo_reset(segundo)

    # El código anterior invalidado ni siquiera consume un intento.
    r = _verificar(client, "viajera@ika.pe", primero)
    assert r.status_code == 400
    assert r.json()["detail"] == ERROR_CODIGO


# ======================================================================
# POST /auth/password/verify-code
# ======================================================================
def test_verify_codigo_valido_devuelve_autorizacion_opaca(
    client, sender_en_app, mock_sender
):
    _crear_usuario()
    codigo = _solicitar_codigo(client, mock_sender)

    r = _verificar(client, "viajera@ika.pe", codigo)

    assert r.status_code == 200
    cuerpo = r.json()
    assert set(cuerpo) == {"authorization", "expires_in"}
    assert cuerpo["expires_in"] == configuracion.PASSWORD_RESET_AUTH_TTL_MINUTES * 60

    autorizacion = cuerpo["authorization"]
    assert isinstance(autorizacion, str) and len(autorizacion) >= 43
    assert autorizacion != codigo
    # Opaca: no lleva id de usuario ni información interna.
    assert not re.search(
        r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}",
        autorizacion,
        re.I,
    ), "la autorización no debe contener un UUID"

    # El código queda usado y la autorización queda solo como HMAC.
    codigos = run(_codigos_en_bd())
    assert codigos[0].used_at is not None, "el código es de un solo uso"

    auths = run(_autorizaciones_en_bd())
    assert len(auths) == 1
    assert auths[0].token_hash == security.hash_codigo_reset(autorizacion)
    assert auths[0].used_at is None
    assert auths[0].code_id == codigos[0].id, "la auth queda ligada al código"


def test_verify_codigo_con_ceros_iniciales(client, sender_en_app, mock_sender):
    """El código «003821» viaja como string y verifica sin perder ceros."""
    _crear_usuario()
    _insertar_codigo_bd(_usuario_bd().id, "003821")

    r = _verificar(client, "viajera@ika.pe", "003821")

    assert r.status_code == 200, "los ceros iniciales no deben perderse"
    assert "authorization" in r.json()


def test_verify_codigo_correcto_a_los_9_59(client, sender_en_app, mock_sender):
    _crear_usuario()
    # 599 segundos = 9:59 → aún vigente (sin sleep: se fija la expiración).
    _insertar_codigo_bd(_usuario_bd().id, "770011", segundos=599)

    r = _verificar(client, "viajera@ika.pe", "770011")

    assert r.status_code == 200, "a los 9:59 el código sigue siendo válido"


def test_verify_codigo_expirado(client, sender_en_app, mock_sender):
    _crear_usuario()
    _insertar_codigo_bd(_usuario_bd().id, "770022", segundos=-1)

    r = _verificar(client, "viajera@ika.pe", "770022")

    assert r.status_code == 400
    assert r.json() == {
        "detail": ERROR_CODIGO,
        "codigo": "CODIGO_INVALIDO",
    }


def test_verify_codigo_incorrecto_suma_intento(client, sender_en_app, mock_sender):
    _crear_usuario()
    codigo = _solicitar_codigo(client, mock_sender)

    r = _verificar(client, "viajera@ika.pe", "000000" if codigo != "000000" else "111111")

    assert r.status_code == 400
    assert r.json()["detail"] == ERROR_CODIGO
    assert run(_codigos_en_bd())[0].attempts == 1, "el fallo consume un intento"
    assert run(_codigos_en_bd())[0].used_at is None, "aún no se bloquea"


def test_bloqueo_en_el_tercer_intento(client, sender_en_app, mock_sender):
    _crear_usuario()
    codigo = _solicitar_codigo(client, mock_sender)
    incorrecto = "000000" if codigo != "000000" else "111111"

    for intento in range(1, 4):
        r = _verificar(client, "viajera@ika.pe", incorrecto)
        assert r.status_code == 400, f"intento {intento} rechazado"
        assert r.json()["detail"] == ERROR_CODIGO

    registro = run(_codigos_en_bd())[0]
    assert registro.attempts == 3, "el contador no debe superar el máximo"
    assert registro.used_at is not None, "el tercer intento bloquea el código"

    # Un código correcto tras el bloqueo también se rechaza (mismo error).
    r = _verificar(client, "viajera@ika.pe", codigo)
    assert r.status_code == 400
    assert r.json()["detail"] == ERROR_CODIGO


def test_verify_codigo_de_otro_usuario_da_el_mismo_error(
    client, sender_en_app, mock_sender
):
    _crear_usuario()
    _crear_usuario(email="otra@ika.pe")
    codigo_de_viajera = _solicitar_codigo(client, mock_sender)

    # «otra» tiene su propio código activo; usar el de viajera falla igual.
    r = _verificar(client, "otra@ika.pe", codigo_de_viajera)

    assert r.status_code == 400
    assert r.json() == {"detail": ERROR_CODIGO, "codigo": "CODIGO_INVALIDO"}


def test_verify_respuesta_generica_en_todos_los_fallos(
    client, sender_en_app, mock_sender
):
    """Correo inexistente, código mal, expirado y usado: misma respuesta."""
    _crear_usuario()
    codigo = _solicitar_codigo(client, mock_sender)
    expirado = "660011"
    _insertar_codigo_bd(_usuario_bd().id, expirado, segundos=-1)

    respuestas = [
        _verificar(client, "nadie@ika.pe", "123456").json(),
        _verificar(client, "viajera@ika.pe", "999999" if codigo != "999999" else "000000").json(),
        _verificar(client, "viajera@ika.pe", expirado).json(),
    ]

    # Una vez usado, el código vigente también devuelve el mismo error.
    assert _verificar(client, "viajera@ika.pe", codigo).status_code == 200
    respuestas.append(_verificar(client, "viajera@ika.pe", codigo).json())

    assert len({json.dumps(r, sort_keys=True) for r in respuestas}) == 1, respuestas
    assert respuestas[0] == {"detail": ERROR_CODIGO, "codigo": "CODIGO_INVALIDO"}


def test_verify_cuentas_no_elegibles_dan_el_mismo_error(
    client, sender_en_app, mock_sender
):
    _crear_usuario(is_active=False, email="inactiva@ika.pe")
    _crear_usuario(
        email="google@ika.pe",
        auth_provider=AuthProvider.GOOGLE,
        provider_id="sub-google-3",
        password_hash=None,
    )

    r_inactiva = _verificar(client, "inactiva@ika.pe", "123456")
    r_google = _verificar(client, "google@ika.pe", "123456")

    assert r_inactiva.status_code == r_google.status_code == 400
    assert r_inactiva.json() == r_google.json() == {
        "detail": ERROR_CODIGO,
        "codigo": "CODIGO_INVALIDO",
    }


def test_verify_concurrentes_una_sola_gana(client, sender_en_app, mock_sender):
    """Dos verificaciones simultáneas del mismo código: una sola gana."""
    _crear_usuario()
    codigo = "881122"
    _insertar_codigo_bd(_usuario_bd().id, codigo)

    async def _intentar(db):
        try:
            autorizacion = await service.verificar_codigo(
                db, VerifyCodeRequest(email="viajera@ika.pe", code=codigo)
            )
            return ("ganado", autorizacion)
        except CodigoRecuperacionInvalidoException:
            return ("rechazado", None)

    async def _carrera():
        async with TestingSessionLocal() as izq, TestingSessionLocal() as der:
            return await asyncio.gather(_intentar(izq), _intentar(der))

    resultados = run(_carrera())

    assert [r for r, _ in resultados].count("ganado") == 1, resultados
    assert [r for r, _ in resultados].count("rechazado") == 1, resultados
    # Una sola autorización emitida.
    assert len(run(_autorizaciones_en_bd())) == 1


def test_verify_payload_invalido_devuelve_422(client, sender_en_app):
    assert client.post(URL_VERIFY, json={}).status_code == 422
    assert (
        client.post(URL_VERIFY, json={"email": "a@ika.pe", "code": "12345"})
        .status_code
        == 422
    )
    assert (
        client.post(URL_VERIFY, json={"email": "a@ika.pe", "code": "1234567"})
        .status_code
        == 422
    )
    assert (
        client.post(URL_VERIFY, json={"email": "a@ika.pe", "code": "abcdef"})
        .status_code
        == 422
    )
    # El código numérico sin comillas tampoco es aceptado (debe ser string).
    assert (
        client.post(URL_VERIFY, json={"email": "a@ika.pe", "code": 123456})
        .status_code
        == 422
    )


# ======================================================================
# POST /auth/password/reset
# ======================================================================
def test_reset_con_autorizacion_valida_y_login_con_password_nueva(
    client, sender_en_app, mock_sender
):
    _crear_usuario()
    autorizacion = _autorizacion_de(client, mock_sender)

    r = _reset(client, autorizacion)

    assert r.status_code == 200
    assert autorizacion not in r.text, "la autorización no debe aparecer en la respuesta"
    assert set(r.json()) == {"detail"}

    ok = client.post(
        "/api/v1/auth/login",
        json={"email": "viajera@ika.pe", "password": CLAVE_NUEVA},
    )
    assert ok.status_code == 200, "la contraseña nueva debe permitir entrar"

    # Tras el cambio, todo queda invalidado.
    codigos = run(_codigos_en_bd())
    assert all(f.used_at is not None for f in codigos), "códigos invalidados"
    auths = run(_autorizaciones_en_bd())
    assert all(a.used_at is not None for a in auths), "autorizaciones consumidas"


def test_reset_rechaza_la_password_anterior(client, sender_en_app, mock_sender):
    _crear_usuario()
    autorizacion = _autorizacion_de(client, mock_sender)
    assert _reset(client, autorizacion).status_code == 200

    ko = client.post(
        "/api/v1/auth/login",
        json={"email": "viajera@ika.pe", "password": CLAVE_ANTIGUA},
    )
    assert ko.status_code == 401, "la contraseña anterior debe dejar de servir"
    assert ko.json()["codigo"] == "credenciales_invalidas"


def test_reset_sin_autorizacion_da_400(client, sender_en_app, mock_sender):
    _crear_usuario()

    r = client.post(URL_RESET, json={"new_password": CLAVE_NUEVA})

    # Sin el campo → 422 (payload malformado).
    assert r.status_code == 422

    # Con una autorización inexistente → error genérico 400.
    r2 = _reset(client, "valor-de-autorizacion-que-no-existe-000000000")
    assert r2.status_code == 400
    assert r2.json()["codigo"] == "AUTORIZACION_INVALIDA"


def test_reset_autorizacion_expirada(client, sender_en_app, mock_sender):
    _crear_usuario()
    _insertar_autorizacion_bd(_usuario_bd().id, "auth-expirada-000000000000", segundos=-1)

    r = _reset(client, "auth-expirada-000000000000")

    assert r.status_code == 400
    assert r.json() == {
        "detail": "La autorización no es válida, ha expirado o ya no está disponible.",
        "codigo": "AUTORIZACION_INVALIDA",
    }
    assert "auth-expirada" not in r.text, "la autorización no se refleja en la respuesta"


def test_reset_autorizacion_reutilizada(client, sender_en_app, mock_sender):
    _crear_usuario()
    autorizacion = _autorizacion_de(client, mock_sender)

    assert _reset(client, autorizacion).status_code == 200

    segundo = _reset(client, autorizacion, "OtraClaveSegura7")
    assert segundo.status_code == 400
    assert segundo.json()["codigo"] == "AUTORIZACION_INVALIDA"

    # La primera contraseña sigue siendo la válida.
    assert (
        client.post(
            "/api/v1/auth/login",
            json={"email": "viajera@ika.pe", "password": CLAVE_NUEVA},
        ).status_code
        == 200
    )
    assert (
        client.post(
            "/api/v1/auth/login",
            json={"email": "viajera@ika.pe", "password": "OtraClaveSegura7"},
        ).status_code
        == 401
    )


def test_reset_autorizacion_invalidada_por_nuevo_proceso(
    client, sender_en_app, mock_sender
):
    _crear_usuario()
    autorizacion_vieja = _autorizacion_de(client, mock_sender)

    # Un nuevo proceso de recuperación invalida la autorización pendiente.
    _solicitar_codigo(client, mock_sender)

    r = _reset(client, autorizacion_vieja)

    assert r.status_code == 400
    assert r.json()["codigo"] == "AUTORIZACION_INVALIDA"


def test_reset_concurrente_con_la_misma_autorizacion(
    client, sender_en_app, mock_sender
):
    """Solo una de las dos peticiones simultáneas cambia la contraseña."""
    _crear_usuario()
    autorizacion = _autorizacion_de(client, mock_sender)

    async def _intentar(db):
        try:
            await service.restablecer_password(
                db,
                ResetPasswordRequest(
                    authorization=autorizacion, new_password=CLAVE_NUEVA
                ),
            )
            return "ganado"
        except AutorizacionRecuperacionInvalidaException:
            return "rechazado"

    async def _carrera():
        async with TestingSessionLocal() as izq, TestingSessionLocal() as der:
            return await asyncio.gather(_intentar(izq), _intentar(der))

    resultados = run(_carrera())

    assert resultados.count("ganado") == 1, resultados
    assert resultados.count("rechazado") == 1, resultados


def test_reset_politica_de_password(client, sender_en_app, mock_sender):
    """Misma política que el registro: 8 a 128 caracteres."""
    _crear_usuario()

    assert _reset(client, _autorizacion_de(client, mock_sender), "corta7").status_code == 422

    _solicitar_codigo(client, mock_sender)
    autorizacion = _autorizacion_de(client, mock_sender)
    assert _reset(client, autorizacion, "x" * 129).status_code == 422

    _solicitar_codigo(client, mock_sender)
    autorizacion2 = _autorizacion_de(client, mock_sender)
    assert _reset(client, autorizacion2, "12345678").status_code == 200


def test_reset_actualiza_password_changed_at(client, sender_en_app, mock_sender):
    """Tras el cambio la marca se fija: es lo que invalida los JWT antiguos."""
    _crear_usuario()
    assert _usuario_bd().password_changed_at is None

    autorizacion = _autorizacion_de(client, mock_sender)
    assert _reset(client, autorizacion).status_code == 200

    usuario = _usuario_bd()
    assert usuario.password_changed_at is not None
    assert (
        security.segundos_enteros(usuario.password_changed_at)
        <= int(time.time())
    )


def test_reset_payload_invalido_devuelve_422(client, sender_en_app):
    assert client.post(URL_RESET, json={}).status_code == 422
    assert (
        client.post(
            URL_RESET,
            json={"authorization": "x" * 43, "new_password": "corta"},
        ).status_code
        == 422
    )


def test_respuesta_de_exito_de_reset(client, sender_en_app, mock_sender):
    _crear_usuario()
    autorizacion = _autorizacion_de(client, mock_sender)

    r = _reset(client, autorizacion)

    assert r.status_code == 200
    assert r.json() == {
        "detail": "Tu contraseña ha sido restablecida correctamente."
    }


# ======================================================================
# Concurrencia de forgot (base de datos, sin depender de Redis)
# ======================================================================
def test_solicitudes_concurrentes_dejan_un_solo_codigo_activo(
    client, sender_en_app, mock_sender
):
    """Aunque Redis falle (se omite), el bloqueo de fila serializa."""
    _crear_usuario()

    async def _solicitar(db):
        await service.solicitar_recuperacion(
            db,
            ForgotPasswordRequest(email="viajera@ika.pe"),
            sender=mock_sender,
            redis_client=None,
        )

    async def _carrera():
        async with TestingSessionLocal() as izq, TestingSessionLocal() as der:
            await asyncio.gather(_solicitar(izq), _solicitar(der))

    run(_carrera())

    codigos = run(_codigos_en_bd())
    activos = [f for f in codigos if f.used_at is None]
    assert len(activos) == 1, "debe quedar exactamente un código activo"
    assert len(codigos) == 2, "cada solicitud creó su código (uno invalidado)"


# ======================================================================
# Invalidación de JWT
# ======================================================================
def test_jwt_emitido_antes_del_cambio_es_rechazado(
    client, sender_en_app, mock_sender
):
    _crear_usuario()

    login_viejo = client.post(
        "/api/v1/auth/login",
        json={"email": "viajera@ika.pe", "password": CLAVE_ANTIGUA},
    )
    assert login_viejo.status_code == 200
    jwt_viejo = login_viejo.json()["access_token"]

    # `iat` en segundos enteros: debe caer en un segundo anterior al cambio.
    time.sleep(1.1)

    autorizacion = _autorizacion_de(client, mock_sender)
    assert _reset(client, autorizacion).status_code == 200

    r = client.get(
        "/api/v1/users/me", headers={"Authorization": f"Bearer {jwt_viejo}"}
    )
    assert r.status_code == 401, "el JWT anterior al cambio debe rechazarse"
    assert r.json()["codigo"] == "credenciales_invalidas"


def test_jwt_emitido_despues_del_cambio_funciona(
    client, sender_en_app, mock_sender
):
    _crear_usuario()
    autorizacion = _autorizacion_de(client, mock_sender)
    assert _reset(client, autorizacion).status_code == 200

    login_nuevo = client.post(
        "/api/v1/auth/login",
        json={"email": "viajera@ika.pe", "password": CLAVE_NUEVA},
    )
    assert login_nuevo.status_code == 200
    jwt_nuevo = login_nuevo.json()["access_token"]

    r = client.get(
        "/api/v1/users/me", headers={"Authorization": f"Bearer {jwt_nuevo}"}
    )
    assert r.status_code == 200, "el JWT emitido después del cambio debe valer"
    assert r.json()["email"] == "viajera@ika.pe"


def test_jwt_anterior_no_autentica_ni_personaliza_el_clima(
    client, sender_en_app, mock_sender, monkeypatch
):
    """RF-03: un JWT previo al cambio deja de aportar usuario en /weather.

    Los endpoints de clima siguen siendo públicos: con el JWT viejo la
    respuesta no cambia (200), pero la dependencia ya no devuelve el
    usuario, así que no se personaliza ni se autentica.
    """
    _crear_usuario(preferred_language="en", preferences=["playa"])

    login_viejo = client.post(
        "/api/v1/auth/login",
        json={"email": "viajera@ika.pe", "password": CLAVE_ANTIGUA},
    )
    assert login_viejo.status_code == 200
    jwt_viejo = login_viejo.json()["access_token"]

    # `iat` debe caer en un segundo anterior al del cambio (segundos enteros).
    time.sleep(1.1)

    autorizacion = _autorizacion_de(client, mock_sender)
    assert _reset(client, autorizacion).status_code == 200

    # Doblos que capturan la personalización que llega al servicio de clima.
    capturas: dict[str, dict] = {}

    async def _recomendaciones_falsas(db, *args, **kwargs):
        capturas["recomendaciones"] = {
            "preferencias": kwargs.get("preferencias_usuario")
        }
        return []

    async def _recomendacion_del_dia_falsa(db, *args, **kwargs):
        capturas["del_dia"] = {
            "preferencias": kwargs.get("preferencias_usuario"),
            "idioma": kwargs.get("idioma", "es"),
        }
        return None

    monkeypatch.setattr(
        "src.modules.weather.service.listar_recomendaciones",
        _recomendaciones_falsas,
    )
    monkeypatch.setattr(
        "src.modules.weather.service.recomendacion_del_dia",
        _recomendacion_del_dia_falsa,
    )

    # Con el JWT anterior al cambio: respuesta pública (200) pero anónima.
    r_recs = client.get(
        "/api/v1/weather/recommendations",
        headers={"Authorization": f"Bearer {jwt_viejo}"},
    )
    r_dia = client.get(
        "/api/v1/weather/recommendation-of-the-day",
        headers={"Authorization": f"Bearer {jwt_viejo}"},
    )
    assert r_recs.status_code == 200, "los endpoints de clima siguen siendo públicos"
    assert r_dia.status_code == 200
    assert r_recs.json() == []
    assert r_dia.json() is None
    assert capturas["recomendaciones"]["preferencias"] is None, (
        "el JWT anterior al cambio no debe personalizar"
    )
    assert capturas["del_dia"] == {"preferencias": None, "idioma": "es"}

    # Con un JWT emitido tras el cambio sí se personaliza.
    login_nuevo = client.post(
        "/api/v1/auth/login",
        json={"email": "viajera@ika.pe", "password": CLAVE_NUEVA},
    )
    assert login_nuevo.status_code == 200
    jwt_nuevo = login_nuevo.json()["access_token"]

    client.get(
        "/api/v1/weather/recommendations",
        headers={"Authorization": f"Bearer {jwt_nuevo}"},
    )
    client.get(
        "/api/v1/weather/recommendation-of-the-day",
        headers={"Authorization": f"Bearer {jwt_nuevo}"},
    )
    assert capturas["recomendaciones"]["preferencias"] == ["playa"]
    assert capturas["del_dia"] == {"preferencias": ["playa"], "idioma": "en"}

    # Sin cabecera Authorization el comportamiento anónimo es el mismo.
    capturas.clear()
    client.get("/api/v1/weather/recommendations")
    client.get("/api/v1/weather/recommendation-of-the-day")
    assert capturas["recomendaciones"]["preferencias"] is None
    assert capturas["del_dia"] == {"preferencias": None, "idioma": "es"}


# ======================================================================
# Rate limit y cooldown (FakeRedis)
# ======================================================================
def test_rate_limit_por_ip(client, sender_en_app, redis_falso):
    maximo = configuracion.PASSWORD_RESET_MAX_POR_IP

    for i in range(maximo):
        r = client.post(URL_FORGOT, json={"email": f"inexistente{i}@ika.pe"})
        assert r.status_code == 202, f"la solicitud {i + 1} debía pasar"

    excedida = client.post(URL_FORGOT, json={"email": "inexistente99@ika.pe"})

    assert excedida.status_code == 429
    assert excedida.json()["codigo"] == "LIMITE_SOLICITUDES_EXCEDIDO"
    # La IP solo se guarda en Redis (con TTL), jamás en PostgreSQL.
    assert any(
        clave.startswith("limite:password_reset_ip:")
        for clave in redis_falso.conteos
    )
    assert all(
        "@ika.pe" not in clave for clave in redis_falso.conteos if "ip:" in clave
    )


def test_rate_limit_por_correo(client, sender_en_app, mock_sender, redis_falso):
    maximo = configuracion.PASSWORD_RESET_MAX_POR_CORREO

    for i in range(maximo):
        r = client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})
        assert r.status_code == 202, f"la solicitud {i + 1} debía pasar"

    excedida = client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})

    assert excedida.status_code == 429
    assert excedida.json()["codigo"] == "LIMITE_SOLICITUDES_EXCEDIDO"
    assert (
        redis_falso.conteos["limite:password_reset_email:viajera@ika.pe"]
        == maximo + 1
    )


def test_rate_limit_de_verify_code_por_ip(client, sender_en_app, redis_falso):
    maximo = configuracion.PASSWORD_RESET_VERIFY_MAX_POR_IP

    for i in range(maximo):
        r = _verificar(client, f"inexistente{i}@ika.pe", "123456")
        assert r.status_code == 400, f"el intento {i + 1} debía llegar al servicio"

    excedida = _verificar(client, "inexistente99@ika.pe", "123456")

    assert excedida.status_code == 429
    assert excedida.json()["codigo"] == "LIMITE_SOLICITUDES_EXCEDIDO"
    assert any(
        clave.startswith("limite:password_reset_verify_ip:")
        for clave in redis_falso.conteos
    )


def test_rate_limit_de_reset_por_ip(client, sender_en_app, redis_falso):
    maximo = configuracion.PASSWORD_RESET_RESET_MAX_POR_IP

    for i in range(maximo):
        r = _reset(client, f"autorizacion-inexistente-{i:02d}" + "x" * 32)
        assert r.status_code == 400, f"el intento {i + 1} debía llegar al servicio"

    excedida = _reset(client, "autorizacion-inexistente-99" + "x" * 32)

    assert excedida.status_code == 429
    assert excedida.json()["codigo"] == "LIMITE_SOLICITUDES_EXCEDIDO"
    assert any(
        clave.startswith("limite:password_reset_reset_ip:")
        for clave in redis_falso.conteos
    )


# ======================================================================
# Fallos, payloads e idiomas
# ======================================================================
class SenderFalla(EmailSender):
    """Sender cuyo envío siempre falla (simula Gmail caído o sin red)."""

    async def enviar(self, correo: Correo) -> None:
        raise ConnectionError("smtp no disponible")


def test_fallo_de_envio_sigue_respondiendo_202(client, app, mock_sender):
    """Un fallo de SMTP no cambia la respuesta: sigue siendo 202 genérico."""
    _crear_usuario()
    app.dependency_overrides[obtener_email_sender] = lambda: SenderFalla()

    r = client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})

    assert r.status_code == 202
    assert r.json() == {"detail": MENSAJE_GENERICO}


def test_fallo_de_bd_hace_rollback_sin_enviar_correo(
    client, sender_en_app, mock_sender, monkeypatch
):
    """Si la operación de BD falla, nada queda a medias y no se envía correo."""
    _crear_usuario()
    _insertar_codigo_bd(_usuario_bd().id, "554433")

    def _falla(db, registro):
        raise RuntimeError("fallo simulado de BD")

    monkeypatch.setattr(service.repository, "add_password_reset_token", _falla)

    with pytest.raises(RuntimeError):
        client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})

    codigos = run(_codigos_en_bd())
    assert len(codigos) == 1, "no debe crearse ningún código nuevo"
    assert codigos[0].used_at is None, "el UPDATE de invalidación debe revertirse"
    assert mock_sender.cantidad == 0, "sin commit no se envía correo"


def test_payload_invalido_de_forgot_devuelve_422(client, sender_en_app):
    """Fuera del 202 solo están el rate limit y la petición malformada."""
    assert client.post(URL_FORGOT, json={}).status_code == 422
    assert (
        client.post(URL_FORGOT, json={"email": "no-es-un-correo"}).status_code
        == 422
    )
    assert (
        client.post(
            URL_FORGOT, content=b"{}", headers={"content-type": "application/json"}
        ).status_code
        == 422
    )


def test_correo_en_espanol_por_preferred_language(client, sender_en_app, mock_sender):
    _crear_usuario(preferred_language="es")

    client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})

    correo = mock_sender.ultimo()
    assert "contraseña" in correo.asunto
    assert "Recibimos una solicitud" in correo.cuerpo
    assert _codigo_del_correo(correo)


def test_correo_en_ingles_por_preferred_language(client, sender_en_app, mock_sender):
    _crear_usuario(preferred_language="en")

    client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})

    correo = mock_sender.ultimo()
    assert "password" in correo.asunto
    assert "We received a request" in correo.cuerpo
    assert "Recibimos una solicitud" not in correo.cuerpo


def test_idioma_desconocido_usa_espanol_en_el_flujo(
    client, sender_en_app, mock_sender
):
    _crear_usuario(preferred_language="fr")

    client.post(URL_FORGOT, json={"email": "viajera@ika.pe"})

    assert "contraseña" in mock_sender.ultimo().asunto


def test_el_correo_no_contiene_enlaces(client, sender_en_app, mock_sender):
    """RF-03 v2: el correo solo lleva el código, nunca un enlace ni una URL."""
    _crear_usuario()

    codigo = _solicitar_codigo(client, mock_sender)
    cuerpo = mock_sender.ultimo().cuerpo

    assert codigo in cuerpo, "el código debe venir en el correo"
    assert "://" not in cuerpo, "el correo no debe incluir ningún enlace"
    assert "token=" not in cuerpo


# ======================================================================
# Logs sin secretos (flujo completo)
# ======================================================================
def test_logs_del_flujo_no_contienen_codigo_ni_password(
    client, app, sender_en_app, mock_sender, monkeypatch, caplog
):
    """Ni el código, ni la autorización, ni las contraseñas aparecen en logs."""
    monkeypatch.setattr("smtplib.SMTP", SMTPFalso)
    _crear_usuario()

    with caplog.at_level(logging.DEBUG):
        codigo = _solicitar_codigo(client, mock_sender)
        r_verify = _verificar(client, "viajera@ika.pe", codigo)
        assert r_verify.status_code == 200
        autorizacion = r_verify.json()["authorization"]
        assert _reset(client, autorizacion).status_code == 200
        # También el camino de fallo: un código inválido no se refleja.
        assert _verificar(client, "viajera@ika.pe", codigo).status_code == 400
        # Y la vía de logs real (destino enmascarado) queda ejercitada.
        run(
            SMTPEmailSender(_cfg()).enviar(
                Correo("viajera@ika.pe", "Asunto", f"código {codigo}")
            )
        )

    assert caplog.records, "el test debe ejercitar al menos un registro de log"
    texto = caplog.text
    fuga_codigo = codigo in texto
    fuga_autorizacion = autorizacion in texto
    fuga_pepper = (
        configuracion.PASSWORD_RESET_PEPPER
        and configuracion.PASSWORD_RESET_PEPPER in texto
    )
    assert not fuga_codigo, "el código de recuperación apareció en logs"
    assert not fuga_autorizacion, "la autorización apareció en logs"
    assert not fuga_pepper, "el pepper apareció en logs"
    assert CLAVE_NUEVA not in texto, "la contraseña nueva apareció en logs"
    assert CLAVE_ANTIGUA not in texto, "la contraseña antigua apareció en logs"


def test_logs_no_contienen_credenciales_smtp_durante_el_flujo(
    client, sender_en_app, mock_sender, caplog
):
    """Las credenciales SMTP (si las hay en el entorno) jamás se registran."""
    _crear_usuario()

    with caplog.at_level(logging.DEBUG):
        autorizacion = _autorizacion_de(client, mock_sender)
        _reset(client, autorizacion)

    texto = caplog.text
    fuga_clave = configuracion.SMTP_PASSWORD and configuracion.SMTP_PASSWORD in texto
    fuga_usuario = configuracion.SMTP_USER and configuracion.SMTP_USER in texto
    assert not fuga_clave, "la contraseña SMTP apareció en logs"
    assert not fuga_usuario, "el usuario SMTP apareció en logs"


def test_la_ip_no_se_persiste_en_postgresql():
    """La IP solo vive en Redis: ninguna columna de PG la guarda."""
    nombres = {
        columna.name
        for tabla in Base.metadata.tables.values()
        for columna in tabla.columns
    }
    assert not any(
        nombre in {"ip", "client_ip", "ip_address", "remote_addr", "last_ip"}
        for nombre in nombres
    ), f"columnas de IP encontradas en PostgreSQL: {sorted(nombres)}"
