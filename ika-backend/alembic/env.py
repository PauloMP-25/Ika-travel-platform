import asyncio
import os
import sys
from logging.config import fileConfig

# Inyectamos la ruta principal para poder importar src.*
sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))

from sqlalchemy import pool
from sqlalchemy.engine import Connection
from sqlalchemy.ext.asyncio import async_engine_from_config

from alembic import context
from src.core.config import configuracion
from src.core.database import Base

import src.modules.catalog.models  # noqa: F401
import src.modules.weather.models  # noqa: F401
import src.modules.users.models    # noqa: F401
import src.modules.emergency.models  # noqa: F401
import src.modules.reviews.models  # noqa: F401
import src.modules.analytics.models  # noqa: F401

# Este es el objeto de configuración de Alembic, que provee
# acceso a los valores dentro del archivo .ini en uso.
config = context.config


def _url_de_alembic() -> str:
    """Resuelve la base de datos sobre la que opera Alembic.

    Prioridad:
    1. `ALEMBIC_DATABASE_URL` — URL explícita (máxima prioridad).
    2. `ALEMBIC_TARGET=test` — usa `TEST_DATABASE_URL` (base de pruebas
       `ika_travel_test`); si no estuviera definida, **no** se cae en silencio
       hacia la base principal: se lanza un error para evitar migraciones
       sobre el entorno equivocado.
    3. Por defecto, `URL_BASE_DATOS` (base principal).

    La URL resuelta jamás se imprime ni se registra en los logs.
    """
    explicita = os.getenv("ALEMBIC_DATABASE_URL", "").strip()
    if explicita:
        return explicita

    destino = os.getenv("ALEMBIC_TARGET", "").strip().lower()
    if destino in {"test", "pruebas", "testing"}:
        url_test = configuracion.TEST_DATABASE_URL.strip()
        if not url_test:
            raise RuntimeError(
                "ALEMBIC_TARGET=test pero TEST_DATABASE_URL no está definida. "
                "Define la variable antes de ejecutar la migración."
            )
        return url_test
    if destino:
        raise RuntimeError(
            f"ALEMBIC_TARGET inválido: {destino!r}. Valores admitidos: 'test' o vacío."
        )

    return configuracion.URL_BASE_DATOS


config.set_main_option("sqlalchemy.url", _url_de_alembic())

# Interpretar el archivo de configuración para el registro (logging) de Python.
if config.config_file_name is not None:
    fileConfig(config.config_file_name)

# Añade el objeto MetaData de tus modelos aquí
# para soporte de 'autogenerate'
objetivo_metadatos = Base.metadata

def run_migrations_offline() -> None:
    """Ejecutar migraciones en modo 'offline'."""
    url = config.get_main_option("sqlalchemy.url")
    context.configure(
        url=url,
        target_metadata=objetivo_metadatos,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
    )

    with context.begin_transaction():
        context.run_migrations()

def do_run_migrations(connection: Connection) -> None:
    """Ejecutar migraciones en modo 'online' (conexión sincrónica interna)."""
    context.configure(connection=connection, target_metadata=objetivo_metadatos)

    with context.begin_transaction():
        context.run_migrations()

async def run_async_migrations() -> None:
    """En este escenario necesitamos crear un Motor y asociar
    una conexión con el contexto.
    """
    connectable = async_engine_from_config(
        config.get_section(config.config_ini_section, {}),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,
    )

    async with connectable.connect() as connection:
        await connection.run_sync(do_run_migrations)

    await connectable.dispose()

def run_migrations_online() -> None:
    """Ejecutar migraciones en modo 'online'."""
    asyncio.run(run_async_migrations())

if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
