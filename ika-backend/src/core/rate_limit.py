from __future__ import annotations

import logging
from collections.abc import Awaitable, Callable

from fastapi import Depends, Request
from redis.asyncio import Redis
from redis.exceptions import RedisError

from src.core.exceptions import RateLimitExceededException
from src.redis_client import obtener_cliente_redis

logger = logging.getLogger(__name__)


async def limit_by_key(
    redis_client: Redis,
    scope: str,
    clave: str,
    maximum: int,
    window_seconds: int,
) -> None:
    """Comprueba el límite de `scope` para una clave arbitraria (IP, correo…).

    Ventana fija con contador en Redis y **falla abierto**: si Redis no está
    disponible se omite el límite y se registra una advertencia, sin
    interrumpir al usuario. Lanza `RateLimitExceededException` (429) al
    superar el máximo.
    """
    key = f"limite:{scope}:{clave}"
    try:
        async with redis_client.pipeline(transaction=True) as pipe:
            pipe.set(key, 0, ex=window_seconds, nx=True)
            pipe.incr(key)
            _, count = await pipe.execute()
    except (RedisError, OSError):
        logger.warning("Redis no disponible: rate limit omitido para %s", scope, exc_info=True)
        return
    if int(count) > maximum:
        raise RateLimitExceededException(window_seconds)


async def establecer_cooldown(
    redis_client: Redis,
    scope: str,
    clave: str,
    cooldown_seconds: int,
) -> bool:
    """Marca un cooldown (ventana fría) para `clave`; devuelve `True` si la
    solicitud **pasa** (primera petición o cooldown vencido).

    Usa `SET ... NX EX` atómico: si la clave ya existe, otro proceso pidió
    hace menos de `cooldown_seconds` y esta petición debe saltarse (sin
    generar código nuevo ni enviar correo), manteniendo la misma respuesta
    genérica. Como `limit_by_key`, **falla abierto**: si Redis no está
    disponible se permite la petición y se registra una advertencia.
    """
    key = f"cooldown:{scope}:{clave}"
    try:
        creado = await redis_client.set(key, 1, ex=cooldown_seconds, nx=True)
        return bool(creado)
    except (RedisError, OSError):
        logger.warning(
            "Redis no disponible: cooldown omitido para %s", scope, exc_info=True
        )
        return True


def limit_requests(
    scope: str, maximum: int, window_seconds: int
) -> Callable[..., Awaitable[None]]:
    """Fábrica de dependencias de rate limiting por IP (ventana fija, falla abierto).

    Detrás de un proxy, ejecutar uvicorn con --proxy-headers para que request.client.host
    sea la IP real del cliente.
    """

    async def dependency(request: Request, redis_client: Redis = Depends(obtener_cliente_redis)) -> None:
        client_ip = request.client.host if request.client else "desconocida"
        await limit_by_key(redis_client, scope, client_ip, maximum, window_seconds)

    return dependency
