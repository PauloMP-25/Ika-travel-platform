"""La guardia de los endpoints administrativos del catálogo.

Acepta **dos** credenciales y basta con una: la clave de servicio
(`X-Admin-Key`, para scripts y semillas) o el JWT de una cuenta con rol
DIRCETUR (lo que usa el panel de la app).

El segundo camino se añadió porque el panel no podía guardar nada: la app
llevaba la clave escrita en el código y en producción esa clave es otra, así
que el servidor respondía 403 a cada cambio. Estos tests existen para que no
se rompa ninguno de los dos caminos sin que salte una alarma.

No hace falta base de datos: se monta una app mínima con la misma dependencia
y una sesión simulada. Lo que aquí no se cubre es la consulta real a
PostgreSQL, que la hace `AsyncSession.get`.
"""

import uuid

import pytest
from fastapi import Depends, FastAPI
from fastapi.testclient import TestClient

from src.core.config import configuracion
from src.core.database import obtener_bd
from src.core.exceptions import registrar_manejadores_excepciones
from src.core.security import create_access_token
from src.modules.users.models import ROLE_DIRCETUR_ADMIN_ID
from src.shared.admin import requerir_admin

ID_ADMIN = uuid.uuid4()
ID_TURISTA = uuid.uuid4()
ID_ADMIN_DESACTIVADA = uuid.uuid4()


class _UsuarioFalso:
    """Lo mínimo que mira la guardia de un `User`."""

    def __init__(self, role_id: uuid.UUID, *, is_active: bool = True) -> None:
        self.role_id = role_id
        self.is_active = is_active
        self.password_changed_at = None


_USUARIOS = {
    ID_ADMIN: _UsuarioFalso(ROLE_DIRCETUR_ADMIN_ID),
    ID_TURISTA: _UsuarioFalso(uuid.uuid4()),
    ID_ADMIN_DESACTIVADA: _UsuarioFalso(ROLE_DIRCETUR_ADMIN_ID, is_active=False),
}


class _BdFalsa:
    async def get(self, _modelo, user_id):  # noqa: ANN001
        return _USUARIOS.get(user_id)


@pytest.fixture
def cliente(monkeypatch: pytest.MonkeyPatch) -> TestClient:
    monkeypatch.setattr(configuracion, "CLAVE_ADMIN", "clave-de-prueba")

    app = FastAPI()
    # Los mismos manejadores que monta `src.main`; sin ellos las excepciones
    # de negocio saldrían como 500 y se estaría midiendo algo que no existe.
    registrar_manejadores_excepciones(app)

    @app.put("/protegido", dependencies=[Depends(requerir_admin)])
    def _protegido() -> dict[str, bool]:
        return {"ok": True}

    app.dependency_overrides[obtener_bd] = lambda: _BdFalsa()
    return TestClient(app, raise_server_exceptions=False)


def _bearer(user_id: uuid.UUID) -> dict[str, str]:
    return {"Authorization": f"Bearer {create_access_token(user_id)}"}


# ----------------------------------------------------------------------
# Camino 1: clave de servicio
# ----------------------------------------------------------------------
def test_la_clave_de_servicio_correcta_abre(cliente: TestClient) -> None:
    r = cliente.put("/protegido", headers={"X-Admin-Key": "clave-de-prueba"})
    assert r.status_code == 200


def test_sin_credencial_se_rechaza(cliente: TestClient) -> None:
    assert cliente.put("/protegido").status_code == 403


def test_una_clave_que_no_es_la_del_entorno_se_rechaza(cliente: TestClient) -> None:
    r = cliente.put("/protegido", headers={"X-Admin-Key": "otra-cosa"})
    assert r.status_code == 403


# ----------------------------------------------------------------------
# Camino 2: sesión de un administrador DIRCETUR
# ----------------------------------------------------------------------
def test_el_jwt_de_un_admin_dircetur_abre(cliente: TestClient) -> None:
    """Es el caso que arregla el panel: sin esto no se podía editar una ficha."""
    assert cliente.put("/protegido", headers=_bearer(ID_ADMIN)).status_code == 200


def test_el_jwt_de_un_turista_no_abre(cliente: TestClient) -> None:
    """Una sesión cualquiera no puede tocar el catálogo."""
    assert cliente.put("/protegido", headers=_bearer(ID_TURISTA)).status_code == 403


def test_una_cuenta_desactivada_no_abre(cliente: TestClient) -> None:
    r = cliente.put("/protegido", headers=_bearer(ID_ADMIN_DESACTIVADA))
    assert r.status_code == 403


def test_un_jwt_de_usuario_inexistente_no_abre(cliente: TestClient) -> None:
    assert cliente.put("/protegido", headers=_bearer(uuid.uuid4())).status_code == 403


@pytest.mark.parametrize(
    "cabecera",
    ["Bearer esto-no-es-un-jwt", "Bearer ", "Basic abc", "token-suelto"],
)
def test_una_cabecera_de_autorizacion_malformada_no_rompe(
    cliente: TestClient, cabecera: str
) -> None:
    """Debe responder 403, nunca 500: un token ilegible no es un fallo nuestro."""
    r = cliente.put("/protegido", headers={"Authorization": cabecera})
    assert r.status_code == 403


def test_el_jwt_vale_aunque_la_clave_de_servicio_sea_incorrecta(
    cliente: TestClient,
) -> None:
    """Es exactamente lo que manda la app: la clave vieja más la sesión buena."""
    r = cliente.put(
        "/protegido",
        headers={**_bearer(ID_ADMIN), "X-Admin-Key": "secreto"},
    )
    assert r.status_code == 200
