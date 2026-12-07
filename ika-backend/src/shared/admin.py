"""Protección de los endpoints administrativos del catálogo.

Se aceptan **dos** credenciales distintas, y basta con una:

1. ``X-Admin-Key``: clave de servicio. Es la que usan los scripts de carga,
   las semillas y las tareas programadas, que no tienen sesión de nadie.
2. ``Authorization: Bearer <jwt>`` de un usuario con rol **DIRCETUR admin**.
   Es la que usa el panel de la app.

La segunda se añadió porque el panel no podía guardar nada: la app llevaba la
clave de servicio escrita en el código y en producción esa clave es otra, así
que el servidor respondía 403 a cada cambio. Incrustar la clave real en el APK
no era salida: un APK se puede abrir, y esa clave abre todo el catálogo a
cualquiera. Con el JWT, en cambio, cada funcionaria entra con su cuenta y se
le puede revocar el acceso.

La vía 1 se conserva tal cual para no romper los scripts que ya dependen de
ella.
"""
import secrets
from typing import Annotated
from uuid import UUID

from fastapi import Depends, Header
from sqlalchemy.ext.asyncio import AsyncSession

from src.core.config import configuracion
from src.core.database import obtener_bd
from src.core.exceptions import AccesoAdminDenegadoException, AdminNoConfiguradoException


def _clave_de_servicio_valida(x_admin_key: str | None) -> bool:
    if not configuracion.CLAVE_ADMIN or x_admin_key is None:
        return False
    return secrets.compare_digest(
        x_admin_key.encode(), configuracion.CLAVE_ADMIN.encode()
    )


async def _es_admin_dircetur(authorization: str | None, db: AsyncSession) -> bool:
    """True si la cabecera trae el JWT de una cuenta DIRCETUR activa.

    Se importa aquí dentro, y no arriba, para no atar este módulo compartido
    al módulo `users` en tiempo de importación.
    """
    if not authorization or not authorization.lower().startswith("bearer "):
        return False
    token = authorization[7:].strip()
    if not token:
        return False

    from src.core.security import decode_access_token_payload
    from src.modules.users.dependencies import jwt_valido_para_el_usuario
    from src.modules.users.models import ROLE_DIRCETUR_ADMIN_ID, User

    try:
        payload = decode_access_token_payload(token)
        usuario = await db.get(User, UUID(str(payload["sub"])))
    except Exception:
        # Token ilegible, caducado o con un `sub` que no es un UUID: no es
        # una credencial válida, pero tampoco un error del servidor.
        return False

    if usuario is None or not usuario.is_active:
        return False
    if not jwt_valido_para_el_usuario(payload, usuario):
        return False
    return usuario.role_id == ROLE_DIRCETUR_ADMIN_ID


async def requerir_admin(
    db: Annotated[AsyncSession, Depends(obtener_bd)],
    x_admin_key: Annotated[str | None, Header()] = None,
    authorization: Annotated[str | None, Header()] = None,
) -> None:
    if _clave_de_servicio_valida(x_admin_key):
        return
    if await _es_admin_dircetur(authorization, db):
        return
    # Sin clave configurada y sin sesión válida, el aviso útil es que al
    # servidor le falta configuración, no que la credencial sea incorrecta.
    if not configuracion.CLAVE_ADMIN:
        raise AdminNoConfiguradoException()
    raise AccesoAdminDenegadoException()
