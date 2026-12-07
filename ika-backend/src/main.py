from contextlib import asynccontextmanager
from pathlib import Path
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from src.core.config import configuracion
from src.core.database import motor
from src.core.exceptions import registrar_manejadores_excepciones
from src.modules.catalog.router import admin as catalog_admin_router
from src.modules.catalog.router import router as catalog_router
from src.modules.emergency.router import emergency_router
from src.modules.geo.router import router as geo_router
from src.modules.reviews.router import reviews_router
from src.modules.analytics.router import router as analytics_router
from src.modules.translation.router import router as translation_router
from src.modules.weather.router import router as weather_router
from src.modules.ai_engine.router import router as ai_engine_router
from src.modules.users.router import users_router
from src.modules.users.exceptions import register_users_exception_handlers
from src.redis_client import cerrar_redis


@asynccontextmanager
async def ciclo_de_vida(_: FastAPI):
    # RF-03 v2 (recuperación por código): el pepper del HMAC es obligatorio.
    # Se valida ANTES de servir: sin él, un código de 6 dígitos sería
    # reversible con una tabla de 10^6 hashes. El error nombra la variable,
    # jamás su valor.
    from src.core.security import validar_pepper_configurado

    validar_pepper_configurado()

    # Asegurar columnas nuevas de forma idempotente al arranque (compatibilidad VPS/Dokploy)
    try:
        from sqlalchemy import text
        from src.core.database import SesionAsincronaLocal

        async with SesionAsincronaLocal() as db:
            await db.execute(
                text(
                    "ALTER TABLE agency "
                    "ADD COLUMN IF NOT EXISTS facebook_url VARCHAR(300), "
                    "ADD COLUMN IF NOT EXISTS tiktok_url VARCHAR(300), "
                    "ADD COLUMN IF NOT EXISTS latitude DOUBLE PRECISION, "
                    "ADD COLUMN IF NOT EXISTS longitude DOUBLE PRECISION;"
                )
            )
            await db.execute(
                text(
                    "ALTER TABLE users "
                    "ADD COLUMN IF NOT EXISTS is_verified BOOLEAN NOT NULL DEFAULT true;"
                )
            )
            # "Mis frases": el diccionario personal del turista. Se crea aqui
            # ademas de en la migracion para que un redeploy en Dokploy no se
            # caiga si alguien olvida ejecutar `alembic upgrade head`.
            await db.execute(
                text(
                    "CREATE TABLE IF NOT EXISTS user_saved_phrases ("
                    "id UUID PRIMARY KEY, "
                    "user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE, "
                    "source_text TEXT NOT NULL, "
                    "translated_text TEXT NOT NULL, "
                    "source_lang VARCHAR(8) NOT NULL, "
                    "target_lang VARCHAR(8) NOT NULL, "
                    "created_at TIMESTAMPTZ NOT NULL DEFAULT now());"
                )
            )
            await db.execute(
                text(
                    "CREATE INDEX IF NOT EXISTS ix_user_saved_phrases_user_fecha "
                    "ON user_saved_phrases (user_id, created_at);"
                )
            )
            await db.commit()
    except Exception as exc:
        import logging
        logging.getLogger(__name__).warning("No se pudo verificar esquema incremental al arranque: %s", exc)

    # Tarea inicial del backend al encenderse:
    # Extrae en vivo los datos climáticos desde las 3 APIs (Open-Meteo, OWM, WeatherAPI),
    # imprime en consola la matriz comparativa de dimensiones, genera alertas y pre-calcula
    # la recomendación del día sin esperar peticiones del usuario.
    try:
        from src.modules.weather.service import poblar_clima_al_arranque
        await poblar_clima_al_arranque()
    except Exception as exc:
        import logging
        logging.getLogger(__name__).warning("Fallo en población inicial de clima: %s", exc)

    yield
    await cerrar_redis()
    await motor.dispose()


aplicacion = FastAPI(
    title="API de Ika Travel",
    description="Backend para la aplicación de turismo en Ica",
    version="1.0.0",
    lifespan=ciclo_de_vida,
)

aplicacion.add_middleware(
    CORSMiddleware,
    allow_origins=configuracion.origenes_cors_lista,
    allow_methods=["*"],
    allow_headers=["*"],
    # Sprint 4, F3/F4: el cliente web necesita leer estas cabeceras de origen.
    expose_headers=["ETag", "Idempotent-Replayed"],
)
registrar_manejadores_excepciones(aplicacion)
register_users_exception_handlers(aplicacion)

PREFIJO_API = "/api/v1"
aplicacion.include_router(users_router, prefix=PREFIJO_API)
aplicacion.include_router(catalog_router, prefix=PREFIJO_API)
aplicacion.include_router(catalog_admin_router, prefix=PREFIJO_API)
aplicacion.include_router(weather_router, prefix=PREFIJO_API)
aplicacion.include_router(ai_engine_router, prefix=PREFIJO_API)
aplicacion.include_router(geo_router, prefix=PREFIJO_API)
aplicacion.include_router(emergency_router, prefix=PREFIJO_API)
aplicacion.include_router(reviews_router, prefix=PREFIJO_API)
aplicacion.include_router(analytics_router, prefix=PREFIJO_API)
aplicacion.include_router(translation_router, prefix=PREFIJO_API)

# Fotos estáticas de atractivos servidas directamente en HTTPS desde el VPS
_STATIC_DIR = Path(__file__).resolve().parent.parent / "static"
_STATIC_DIR.mkdir(parents=True, exist_ok=True)
aplicacion.mount("/static", StaticFiles(directory=str(_STATIC_DIR)), name="static")


@aplicacion.get("/")
async def raiz():
    return {"mensaje": "Bienvenido a la API de Ika Travel"}
