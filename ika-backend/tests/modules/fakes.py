"""Dobles de prueba compartidos (RF-03).

- `MockEmailSender`: captura los correos en memoria; ningún test del paquete
  por defecto abre una conexión con Gmail ni con otro servidor SMTP.
- `FakeRedis`: contador de ventana fija para ejercer el rate limit sin un
  Redis real (en local el servidor no está disponible).
"""

from __future__ import annotations

import time

from src.modules.users.email import Correo, EmailSender


class MockEmailSender(EmailSender):
    """`EmailSender` de prueba: acumula los correos en vez de enviarlos."""

    def __init__(self) -> None:
        self.enviados: list[Correo] = []

    async def enviar(self, correo: Correo) -> None:
        self.enviados.append(correo)

    # --- Azúcar para las aserciones ---
    @property
    def cantidad(self) -> int:
        return len(self.enviados)

    def ultimo(self) -> Correo:
        assert self.enviados, "No se envió ningún correo."
        return self.enviados[-1]


class _PipelineFalso:
    """Pipeline de un solo comando: `SET ... NX` + `INCR` (ventana fija)."""

    def __init__(self, redis: "FakeRedis") -> None:
        self._redis = redis
        self._clave: str | None = None

    async def __aenter__(self) -> "_PipelineFalso":
        return self

    async def __aexit__(self, exc_type, exc, tb) -> bool:
        return False

    def set(self, key, value, ex=None, nx=None) -> None:
        self._clave = key

    def incr(self, key) -> None:
        self._clave = key

    async def execute(self) -> list:
        assert self._clave is not None
        self._redis.conteos[self._clave] = self._redis.conteos.get(self._clave, 0) + 1
        return [True, self._redis.conteos[self._clave]]


class FakeRedis:
    """Redis falso: contadores por clave (ventana fija) y claves SET NX EX.

    - `pipeline()` → contador incremental (`limit_by_key`).
    - `set(..., nx=True)` → cooldown (`establecer_cooldown`): solo la
      primera llamada dentro de la ventana devuelve `True`.
    """

    def __init__(self) -> None:
        self.conteos: dict[str, int] = {}
        self.claves: dict[str, float] = {}  # clave -> expiración (monotonic)
        self._reloj = time.monotonic

    def pipeline(self, transaction: bool = True) -> _PipelineFalso:
        return _PipelineFalso(self)

    def contar(self, clave: str) -> int:
        return self.conteos.get(clave, 0)

    async def set(self, key, value, ex=None, nx=False) -> bool:
        """Simula `SET key value [EX s] [NX]`; devuelve True si se creó."""
        ahora = self._reloj()
        expiracion = self.claves.get(key)
        if expiracion is not None and expiracion <= ahora:
            del self.claves[key]
            expiracion = None
        if nx and expiracion is not None:
            return False
        self.claves[key] = ahora + (ex if ex else 0)
        return True

    def forzar_expiracion(self, clave: str) -> None:
        """Hace que una clave de cooldown haya vencido (sin usar sleep)."""
        if clave in self.claves:
            self.claves[clave] = self._reloj() - 1
