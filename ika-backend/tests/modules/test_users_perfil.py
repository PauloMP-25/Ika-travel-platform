"""Pruebas de la edición de perfil (`PUT /users/me`) y de la política de dominios.

Aisladas como `test_users.py`: sin BD ni red. La sesión es un doble en
memoria y el repositorio se parchea.
"""

import os
from pathlib import Path

import pytest

_ARCHIVOS_ENV = (Path(".env"), Path(__file__).resolve().parents[2] / ".env")
if not os.getenv("DATABASE_URL") and not any(
    ruta.exists() for ruta in _ARCHIVOS_ENV
):
    pytest.skip(
        "Falta la configuración oficial de base de datos: crea `.env` a partir "
        "de `.env.example` para ejecutar las pruebas del módulo users.",
        allow_module_level=True,
    )

import asyncio  # noqa: E402
from datetime import datetime, timezone  # noqa: E402
from uuid import uuid4  # noqa: E402

from fastapi import FastAPI  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from pydantic import ValidationError  # noqa: E402
from sqlalchemy.exc import IntegrityError  # noqa: E402

from src.core.database import obtener_bd  # noqa: E402
from src.modules.users import service, validacion  # noqa: E402
from src.modules.users.auth_strategies.base import IdentidadSocial  # noqa: E402
from src.modules.users.dependencies import get_current_user  # noqa: E402
from src.modules.users.exceptions import (  # noqa: E402
    DominioCorreoNoPermitidoException,
    UsernameNoDisponibleException,
    register_users_exception_handlers,
)
from src.modules.users.models import AuthProvider, User, UserRole  # noqa: E402
from src.modules.users.router import users_router  # noqa: E402
from src.modules.users.schemas import UserCreate, UserResponse, UserUpdate  # noqa: E402


def run(coro):
    return asyncio.run(coro)


class FakeSession:
    def __init__(self, fallar_commit: bool = False) -> None:
        self.added: list[object] = []
        self.commits = 0
        self.rollbacks = 0
        self.fallar_commit = fallar_commit

    def add(self, obj: object) -> None:
        self.added.append(obj)

    async def commit(self) -> None:
        if self.fallar_commit:
            raise IntegrityError("UPDATE users", {}, Exception("uq_users_username"))
        self.commits += 1

    async def rollback(self) -> None:
        self.rollbacks += 1

    async def refresh(self, obj: object) -> None:
        return None


def make_user(**overrides) -> User:
    now = datetime.now(timezone.utc)
    fields = dict(
        id=uuid4(),
        email="viajero@ika.pe",
        password_hash=None,
        full_name="Francisco Ica",
        auth_provider=AuthProvider.EMAIL,
        role=UserRole.TOURIST,
        preferred_language="es",
        preferences=[],
        is_active=True,
        created_at=now,
        updated_at=now,
    )
    fields.update(overrides)
    return User(**fields)


def patch_username(monkeypatch, dueno: User | None) -> None:
    async def _fake(db, username):
        return dueno if dueno is not None and dueno.username == username else None

    monkeypatch.setattr(service.repository, "get_user_by_username", _fake)


# ------------------------------------------------------------ esquema UserUpdate


def test_user_update_rechaza_el_correo() -> None:
    with pytest.raises(ValidationError) as exc:
        UserUpdate.model_validate({"first_name": "Ana", "email": "otro@ika.pe"})

    assert "correo electrónico no puede modificarse" in str(exc.value)


@pytest.mark.parametrize("campo", ["role", "is_active", "password_hash", "id", "role_id"])
def test_user_update_rechaza_campos_no_autorizados(campo) -> None:
    with pytest.raises(ValidationError):
        UserUpdate.model_validate({campo: "x"})


@pytest.mark.parametrize("valor", ["", "   ", "Ana3", "Ana_María", "a" * 51])
def test_user_update_rechaza_nombres_invalidos(valor) -> None:
    with pytest.raises(ValidationError):
        UserUpdate(first_name=valor)


def test_user_update_normaliza_nombres_con_tildes_y_espacios() -> None:
    data = UserUpdate(first_name="  María   José ", last_name="O'Higgins-Ñañez")

    assert data.first_name == "María José"
    assert data.last_name == "O'Higgins-Ñañez"


@pytest.mark.parametrize("valor", ["ab", "", ".ana", "ana.", "ana maria", "ana@ika", "a" * 31])
def test_user_update_rechaza_username_invalido(valor) -> None:
    with pytest.raises(ValidationError):
        UserUpdate(username=valor)


def test_user_update_username_se_normaliza_a_minusculas() -> None:
    assert UserUpdate(username="  Viajero.Ica_1 ").username == "viajero.ica_1"


def test_user_response_expone_nombres_apellidos_y_username() -> None:
    user = make_user(first_name="Ana", last_name="Pérez", username="ana.perez")

    body = UserResponse.model_validate(user).model_dump()

    assert body["first_name"] == "Ana"
    assert body["last_name"] == "Pérez"
    assert body["username"] == "ana.perez"
    assert "password_hash" not in body


# ------------------------------------------------------------------- servicio


def test_actualiza_nombres_apellidos_y_recompone_full_name(monkeypatch) -> None:
    patch_username(monkeypatch, None)
    db = FakeSession()
    user = make_user()

    run(service.update_user_profile(
        db, user, UserUpdate(first_name="Ana María", last_name="Pérez Soto")
    ))

    assert user.first_name == "Ana María"
    assert user.last_name == "Pérez Soto"
    assert user.full_name == "Ana María Pérez Soto"
    assert user.email == "viajero@ika.pe"
    assert db.commits == 1


def test_solo_apellidos_en_cuenta_antigua_no_pierde_el_nombre(monkeypatch) -> None:
    db = FakeSession()
    user = make_user()  # sin first_name (cuenta anterior al cambio)

    run(service.update_user_profile(db, user, UserUpdate(last_name="Pérez")))

    assert user.last_name == "Pérez"
    assert user.full_name == "Francisco Ica"


def test_actualiza_username_libre(monkeypatch) -> None:
    patch_username(monkeypatch, None)
    db = FakeSession()
    user = make_user()

    run(service.update_user_profile(db, user, UserUpdate(username="Viajero_Ica")))

    assert user.username == "viajero_ica"
    assert db.commits == 1


def test_username_de_otra_cuenta_da_409(monkeypatch) -> None:
    patch_username(monkeypatch, make_user(email="otra@ika.pe", username="ocupado"))
    db = FakeSession()
    user = make_user(username="mio")

    with pytest.raises(UsernameNoDisponibleException) as exc:
        run(service.update_user_profile(db, user, UserUpdate(username="OCUPADO")))

    assert exc.value.status_code == 409
    assert user.username == "mio"
    assert db.commits == 0
    # El mensaje no filtra datos de la otra cuenta.
    assert "otra@ika.pe" not in exc.value.detail


def test_conservar_el_propio_username_no_consulta_ni_falla(monkeypatch) -> None:
    async def _no_llamar(db, username):  # pragma: no cover - no debe ejecutarse
        raise AssertionError("no debía consultarse")

    monkeypatch.setattr(service.repository, "get_user_by_username", _no_llamar)
    db = FakeSession()
    user = make_user(username="mio")

    run(service.update_user_profile(db, user, UserUpdate(username="mio", first_name="Ana")))

    assert user.username == "mio"


def test_carrera_de_username_en_bd_da_409(monkeypatch) -> None:
    patch_username(monkeypatch, None)
    db = FakeSession(fallar_commit=True)
    user = make_user()

    with pytest.raises(UsernameNoDisponibleException):
        run(service.update_user_profile(db, user, UserUpdate(username="nuevo")))

    assert db.rollbacks == 1


def test_el_servicio_ignora_campos_fuera_de_la_lista_blanca(monkeypatch) -> None:
    """Defensa en profundidad: aunque llegara un `email` al servicio, no se aplica."""
    db = FakeSession()
    user = make_user()
    class _DatosManipulados:
        def model_dump(self, **_):
            return {"email": "hack@ika.pe", "role": UserRole.DIRCETUR_ADMIN, "is_active": False}

    run(service.update_user_profile(db, user, _DatosManipulados()))  # type: ignore[arg-type]

    assert user.email == "viajero@ika.pe"
    assert user.role == UserRole.TOURIST
    assert user.is_active is True


# ----------------------------------------------------------------- endpoint HTTP


def _cliente(usuario: User, db: FakeSession) -> TestClient:
    app = FastAPI()
    register_users_exception_handlers(app)
    app.include_router(users_router, prefix="/api/v1")
    app.dependency_overrides[get_current_user] = lambda: usuario
    app.dependency_overrides[obtener_bd] = lambda: db
    return TestClient(app)


def test_put_me_actualiza_y_devuelve_el_perfil(monkeypatch) -> None:
    patch_username(monkeypatch, None)
    user = make_user()
    cliente = _cliente(user, FakeSession())

    resp = cliente.put(
        "/api/v1/users/me",
        json={"first_name": "Ana", "last_name": "Pérez", "username": "ana.perez"},
    )

    assert resp.status_code == 200
    body = resp.json()
    assert body["full_name"] == "Ana Pérez"
    assert body["username"] == "ana.perez"
    assert body["email"] == "viajero@ika.pe"


def test_put_me_con_correo_manipulado_da_422_y_no_cambia_nada() -> None:
    user = make_user()
    db = FakeSession()
    cliente = _cliente(user, db)

    resp = cliente.put(
        "/api/v1/users/me",
        json={"first_name": "Ana", "email": "atacante@ika.pe"},
    )

    assert resp.status_code == 422
    assert "correo electrónico no puede modificarse" in resp.text
    assert user.email == "viajero@ika.pe"
    assert user.first_name is None
    assert db.commits == 0


def test_put_me_username_ocupado_da_409_con_codigo(monkeypatch) -> None:
    patch_username(monkeypatch, make_user(username="ocupado"))
    cliente = _cliente(make_user(), FakeSession())

    resp = cliente.put("/api/v1/users/me", json={"username": "ocupado"})

    assert resp.status_code == 409
    assert resp.json()["codigo"] == "USERNAME_NO_DISPONIBLE"


def test_put_me_campos_vacios_dan_422() -> None:
    cliente = _cliente(make_user(), FakeSession())

    resp = cliente.put("/api/v1/users/me", json={"first_name": "  ", "username": ""})

    assert resp.status_code == 422


def test_put_me_sin_token_da_401() -> None:
    app = FastAPI()
    register_users_exception_handlers(app)
    app.include_router(users_router, prefix="/api/v1")

    resp = TestClient(app).put("/api/v1/users/me", json={"first_name": "Ana"})

    assert resp.status_code == 401


# ------------------------------------------------------------- dominios de correo


def test_lista_vacia_no_restringe_dominios() -> None:
    assert validacion.dominio_permitido("x@cualquiera.com", []) is True


def test_dominio_permitido_insensible_a_mayusculas() -> None:
    assert validacion.dominio_permitido("x@GMAIL.com", ["gmail.com"]) is True
    assert validacion.dominio_permitido("x@yahoo.com", ["gmail.com"]) is False


def test_registro_rechaza_dominio_no_permitido(monkeypatch) -> None:
    monkeypatch.setattr(service, "dominio_permitido", lambda email: False)
    datos = UserCreate(email="x@noautorizado.com", password="secreto123", full_name="X")

    with pytest.raises(DominioCorreoNoPermitidoException) as exc:
        run(service.register_user(FakeSession(), datos))

    assert exc.value.status_code == 422


class _EstrategiaFalsa:
    def __init__(self, email: str) -> None:
        self.email = email

    async def verificar(self, token: str) -> IdentidadSocial:
        return IdentidadSocial(
            proveedor="google",
            id_proveedor="sub-123",
            email=self.email,
            email_verificado=True,
            nombre_completo="Ana Pérez",
        )


def test_alta_con_google_rechaza_dominio_no_permitido(monkeypatch) -> None:
    async def _nadie(db, valor):
        return None

    monkeypatch.setattr(service.repository, "get_user_by_provider_id", _nadie)
    monkeypatch.setattr(service.repository, "get_user_by_email", _nadie)
    monkeypatch.setattr(service, "dominio_permitido", lambda email: False)

    with pytest.raises(DominioCorreoNoPermitidoException):
        run(service.autenticar_social(
            FakeSession(),
            proveedor="google",
            token="t" * 30,
            consentimiento=True,
            estrategias={"google": _EstrategiaFalsa("x@noautorizado.com")},
        ))


def test_cuenta_existente_con_google_entra_aunque_el_dominio_no_este_permitido(monkeypatch) -> None:
    existente = make_user(email="x@noautorizado.com", provider_id="sub-123")

    async def _por_sub(db, valor):
        return existente

    monkeypatch.setattr(service.repository, "get_user_by_provider_id", _por_sub)
    monkeypatch.setattr(service, "dominio_permitido", lambda email: False)

    usuario, es_nuevo = run(service.autenticar_social(
        FakeSession(),
        proveedor="google",
        token="t" * 30,
        consentimiento=True,
        estrategias={"google": _EstrategiaFalsa("x@noautorizado.com")},
    ))

    assert usuario is existente
    assert es_nuevo is False
