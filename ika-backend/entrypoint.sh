#!/usr/bin/env bash
set -e

echo "==> [Ika Travel] Verificando disponibilidad de la base de datos..."
python3 -c "
import socket
import sys
import urllib.parse
import os

url = os.environ.get('URL_BASE_DATOS', '')
host = 'db'
port = 5432

if url:
    # Formato: postgresql+asyncpg://user:pass@host:port/dbname
    try:
        clean_url = url.replace('postgresql+asyncpg://', 'http://')
        parsed = urllib.parse.urlparse(clean_url)
        if parsed.hostname:
            host = parsed.hostname
        if parsed.port:
            port = parsed.port
    except Exception:
        pass

import time
for i in range(30):
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        s.settimeout(2.0)
        s.connect((host, port))
        s.close()
        print(f'Conexion exitosa a Postgres en {host}:{port}')
        sys.exit(0)
    except Exception:
        time.sleep(1)

print(f'Tiempo de espera agotado para conectar a Postgres en {host}:{port}', file=sys.stderr)
sys.exit(1)
"

# Nada de lo que sigue puede impedir que el servicio arranque.
#
# El healthcheck del compose da 90 s de margen. Si una de estas tareas se
# cuelga o falla, antes el contenedor nunca llegaba a `exec uvicorn`, Docker
# lo marcaba como unhealthy y el despliegue entero se caia. Que un dato no se
# actualice es un problema menor; que la API no arranque, no.
tarea_opcional() {
  descripcion="$1"
  limite="$2"
  shift 2
  echo "==> [Ika Travel] ${descripcion}"
  if timeout "${limite}" "$@"; then
    return 0
  fi
  codigo=$?
  if [ "${codigo}" -eq 124 ]; then
    echo "    AVISO: se agoto el tiempo (${limite}s). Se continua sin ello."
  else
    echo "    AVISO: termino con error (${codigo}). Se continua sin ello."
  fi
  return 0
}

# Las migraciones tampoco tumban el arranque: el `ciclo_de_vida` de la app
# crea de forma idempotente las columnas y tablas nuevas, asi que la API puede
# servir aunque alembic se atasque.
tarea_opcional "Aplicando migraciones de Alembic (upgrade head)..." 240   alembic upgrade head

tarea_opcional "Sincronizando datos semilla y usuario DIRCETUR..." 180   python3 -m src.modules.catalog.seed

# Asigna a cada ficha sus fotos reales (Cloudinary). Es idempotente.
# Va DESPUES del seed a proposito: el seed crea las fichas que falten y este
# script corrige las fotos de las que existen, incluidas las que el seed deja
# apuntando a imagenes de otro lugar.
tarea_opcional "Asignando fotos de los atractivos..." 180   python3 -m scripts.asignar_imagenes

echo "==> [Ika Travel] Iniciando servicio..."
exec "$@"
