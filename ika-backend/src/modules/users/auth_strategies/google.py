"""Estrategia de autenticación con Google (Sprint 4, F1).

Verifica el `id_token` emitido por Google Sign-In con `google-auth`. La
verificación de firma es síncrona (`verify_oauth2_token` hace una petición
de red a los certificados de Google), así que se ejecuta en un hilo del
pool de `anyio` para no bloquear el event loop.

Se almacenan únicamente `sub`, email y nombre (minimización de datos,
Ley N° 29733). El ID token NO se persiste.
"""

from typing import Any

import anyio
import httpx
from google.auth.transport import requests as google_requests
from google.oauth2 import id_token

from src.modules.users.exceptions import (
    EmailSocialNoVerificadoException,
    TokenSocialInvalidoException,
)
from src.modules.users.auth_strategies.base import IdentidadSocial

# Emisores válidos de un id_token de Google (firma emitida por Google).
_EMISORES_VALIDOS = {"accounts.google.com", "https://accounts.google.com"}
_GOOGLE_TOKENINFO_URL = "https://www.googleapis.com/oauth2/v3/tokeninfo"
_GOOGLE_USERINFO_URL = "https://www.googleapis.com/oauth2/v3/userinfo"


class GoogleAuthStrategy:
    """Verifica tokens de Google (id_token en móvil o access_token en Flutter Web)
    y devuelve una `IdentidadSocial`."""

    proveedor = "google"

    def __init__(self, client_ids: list[str]) -> None:
        self._client_ids = set(client_ids)

    async def verificar(self, token: str) -> IdentidadSocial:
        # Flutter Web con google_sign_in_web (GIS) entrega `access_token` en lugar de `id_token`
        if token.startswith("access_token:") or token.count(".") != 2:
            raw_access = token.removeprefix("access_token:").strip()
            return await self._verificar_access_token(raw_access)

        try:
            claims = await anyio.to_thread.run_sync(self._verificar_sync, token)
        except ValueError as exc:  # firma, expiración o formato inválidos
            raise TokenSocialInvalidoException() from exc

        # `aud` se valida contra la lista completa de client IDs (Android,
        # iOS y web), no contra uno solo.
        if claims.get("iss") not in _EMISORES_VALIDOS:
            raise TokenSocialInvalidoException()
        if not self._client_ids or claims.get("aud") not in self._client_ids:
            raise TokenSocialInvalidoException()
        if claims.get("email") is None:
            raise TokenSocialInvalidoException()
        if claims.get("email_verified") is not True:
            raise EmailSocialNoVerificadoException()

        email = str(claims["email"]).lower()
        return IdentidadSocial(
            proveedor=self.proveedor,
            id_proveedor=str(claims["sub"]),
            email=email,
            email_verificado=True,
            nombre_completo=str(claims.get("name") or email),
        )

    async def _verificar_access_token(self, access_token: str) -> IdentidadSocial:
        """Valida un OAuth2 access_token de Google (usado en Flutter Web) contra
        tokeninfo (para validar `aud`) y userinfo (para obtener perfil verificado)."""
        if not access_token or not self._client_ids:
            raise TokenSocialInvalidoException()

        try:
            async with httpx.AsyncClient(timeout=8.0) as client:
                ti_resp = await client.get(
                    _GOOGLE_TOKENINFO_URL, params={"access_token": access_token}
                )
                if ti_resp.status_code != 200:
                    raise TokenSocialInvalidoException()
                ti_data = ti_resp.json()
                aud = ti_data.get("aud") or ti_data.get("azp")
                if aud not in self._client_ids:
                    raise TokenSocialInvalidoException()

                ui_resp = await client.get(
                    _GOOGLE_USERINFO_URL,
                    headers={"Authorization": f"Bearer {access_token}"},
                )
                if ui_resp.status_code != 200:
                    raise TokenSocialInvalidoException()
                ui_data = ui_resp.json()
        except TokenSocialInvalidoException:
            raise
        except Exception as exc:
            raise TokenSocialInvalidoException() from exc

        if not ui_data.get("email") or not ui_data.get("sub"):
            raise TokenSocialInvalidoException()
        if ui_data.get("email_verified") is not True:
            raise EmailSocialNoVerificadoException()

        email = str(ui_data["email"]).lower()
        return IdentidadSocial(
            proveedor=self.proveedor,
            id_proveedor=str(ui_data["sub"]),
            email=email,
            email_verificado=True,
            nombre_completo=str(ui_data.get("name") or email),
        )

    @staticmethod
    def _verificar_sync(token: str) -> dict[str, Any]:
        # audience=None: la comprobación de `aud` (varios client IDs) se hace
        # arriba, contra GOOGLE_CLIENT_IDS del entorno.
        return id_token.verify_oauth2_token(token, google_requests.Request(), audience=None)
