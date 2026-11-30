"""ETAPA 2 · Demo aislada de la lógica de recuperación de contraseña.

============================================================================
ESTA ES UNA DEMOSTRACIÓN AISLADA. NO MODIFICA EL BACKEND NI LA BASE DE DATOS.
============================================================================

Valida la lógica ANTES de implementarla en FastAPI/SQLAlchemy/PostgreSQL:

  1. Código numérico de EXACTAMENTE 6 dígitos (`secrets.randbelow`, sin sesgo).
  2. Hash con HMAC-SHA256 usando un PEPPER leído de variable de entorno.
  3. Comparación segura con `hmac.compare_digest` (tiempo constante).
  4. Expiración exacta de 10 minutos (reloj inyectable: sin esperas reales).
  5. Máximo 3 intentos fallidos por código, con control ATÓMICO (simulado
     con `threading.Lock`; en producción: `UPDATE ... WHERE attempts < 3`
     compare-and-set en PostgreSQL).
  6. Invalidación automática al tercer intento fallido.
  7. Código de un solo uso; un código nuevo invalida los anteriores.
  8. Autorización TEMPORAL distinta del código: `secrets.token_urlsafe(32)`,
     guardada por hash, un solo uso, expira en 10 minutos y su única
     finalidad es autorizar el cambio de contraseña.

RESTRICCIONES DE ESTA ETAPA:
  - Sin red: el correo es un EmailSender SIMULADO (ficticios, cero SMTP).
  - No se usa `paulomoronpoma@gmail.com` ni ninguna cuenta real.
  - Sin `sleep(600)`: el tiempo se simula con `Reloj`.
  - ⚠ El código se imprime SOLO en esta demo local para comprobar el
    funcionamiento. En el backend real NUNCA se logueará ni se devolverá
    el código: solo se persiste su hash.

Ejecución de la demo:
    python scripts/demo_recuperacion_password.py

Ejecución de los tests:
    python -m pytest scripts/test_demo_recuperacion_password.py -v
"""

from __future__ import annotations

import hashlib
import hmac
import os
import secrets
import threading
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone

# ----------------------------------------------------------------------
# Configuración (en la ETAPA 3 vivirá en `src/core/config.py` como
# variables de entorno; aquí se leen del entorno con fallback demo)
# ----------------------------------------------------------------------
LONGITUD_CODIGO = 6
TTL_CODIGO_MINUTOS = 10
TTL_AUTORIZACION_MINUTOS = 10
MAX_INTENTOS = 3


def obtener_pepper() -> str:
    """Pepper desde variable de entorno (como se hará en producción).

    Si no existe, genera uno aleatorio SOLO para la demo y avisa.
    """
    pepper = os.getenv("PASSWORD_RESET_PEPPER", "").strip()
    if pepper:
        return pepper
    print(
        "[AVISO demo] PASSWORD_RESET_PEPPER no definida; se usa un pepper "
        "aleatorio temporal. En producción la ETAPA 3 la exigirá en .env."
    )
    return secrets.token_hex(32)


# ----------------------------------------------------------------------
# Reloj inyectable (sin sleep: simula vigente, expirado, antes/después)
# ----------------------------------------------------------------------
class Reloj:
    """Reloj controlable para simular el paso del tiempo."""

    def __init__(self, inicio: datetime | None = None) -> None:
        self._ahora = inicio or datetime.now(timezone.utc)

    def ahora(self) -> datetime:
        return self._ahora

    def avanzar(self, segundos: float) -> None:
        self._ahora += timedelta(seconds=segundos)


# ----------------------------------------------------------------------
# Primitivas de seguridad (mismas que se implementarán en core/security.py)
# ----------------------------------------------------------------------
def generar_codigo(longitud: int = LONGITUD_CODIGO) -> str:
    """Código criptográficamente seguro y uniforme, con ceros a la izquierda."""
    limite = 10**longitud
    return f"{secrets.randbelow(limite):0{longitud}d}"


def generar_autorizacion() -> str:
    """Autorización temporal: entropía alta, distinta del código de 6 dígitos."""
    return secrets.token_urlsafe(32)


def hash_codigo(valor: str, pepper: str) -> str:
    """HMAC-SHA256 con pepper del servidor: con secreto, un código de 6
    dígitos no es reversible ni por tabla de 10^6 hashes."""
    return hmac.new(
        pepper.encode("utf-8"), valor.encode("utf-8"), hashlib.sha256
    ).hexdigest()


def valor_es_valido(valor: str, valor_hash: str, pepper: str) -> bool:
    """Comparación en tiempo constante (ataques por timing)."""
    return hmac.compare_digest(hash_codigo(valor, pepper), valor_hash)


# ----------------------------------------------------------------------
# EmailSender SIMULADO (cero red, cero SMTP, datos ficticios)
# ----------------------------------------------------------------------
@dataclass
class CorreoFicticio:
    destino: str
    asunto: str
    cuerpo: str


class EmailSenderSimulado:
    """Captura los correos en memoria; jamás abre una conexión."""

    def __init__(self) -> None:
        self.enviados: list[CorreoFicticio] = []

    async def enviar(self, correo: CorreoFicticio) -> None:
        self.enviados.append(correo)


# ----------------------------------------------------------------------
# Almacén en memoria (equivalente a las tablas de la ETAPA 3)
# ----------------------------------------------------------------------
@dataclass
class RegistroCodigo:
    """Fila de `password_reset_tokens`: SOLO hash, nunca el código."""

    user_id: str
    codigo_hash: str
    creado_en: datetime
    expira_en: datetime
    intentos: int = 0
    activo: bool = True  # False = usado o invalidado


@dataclass
class RegistroAutorizacion:
    """Autorización temporal de un solo uso (pasos 12-15 del flujo)."""

    auth_hash: str
    expira_en: datetime
    activo: bool = True


@dataclass
class Almacen:
    # Historial por usuario (como la tabla real): solo el último queda activo.
    codigos: dict[str, list[RegistroCodigo]] = field(default_factory=dict)
    autorizaciones: dict[str, RegistroAutorizacion] = field(default_factory=dict)
    sender: EmailSenderSimulado = field(default_factory=EmailSenderSimulado)
    # Simula el bloqueo de fila de PostgreSQL (SELECT ... FOR UPDATE /
    # UPDATE condicional): garantiza que los intentos son atómicos.
    candado: threading.Lock = field(default_factory=threading.Lock)


def registro_activo(almacen: Almacen, user_id: str) -> RegistroCodigo | None:
    """Devuelve el único código activo del usuario (los previos quedan
    invalidados, igual que `invalidate_active_tokens` en el backend real)."""
    for reg in reversed(almacen.codigos.get(user_id, [])):
        if reg.activo:
            return reg
    return None


# ----------------------------------------------------------------------
# Flujo (pasos del alcance ETAPA 3)
# ----------------------------------------------------------------------
async def solicitar_codigo(
    almacen: Almacen,
    user_id: str,
    *,
    reloj: Reloj,
    pepper: str,
    destino: str = "turista.ficticio@ejemplo.pe",
) -> str:
    """Pasos 1, 4-9: genera el código, guarda SOLO el hash, expira en 10 min,
    invalida los códigos anteriores y envía el correo (SIMULADO).

    ⚠ El código se devuelve/imprime solo para la demo local; el backend
    real NO lo devolverá ni lo registrará en logs.
    """
    with almacen.candado:
        historial = almacen.codigos.setdefault(user_id, [])
        for previo in historial:
            previo.activo = False  # paso 8: invalida todos los anteriores

        codigo = generar_codigo()
        ahora = reloj.ahora()
        historial.append(
            RegistroCodigo(
                user_id=user_id,
                codigo_hash=hash_codigo(codigo, pepper),
                creado_en=ahora,
                expira_en=ahora + timedelta(minutes=TTL_CODIGO_MINUTOS),
            )
        )

    # Paso 9: envío SIMULADO (sin red, sin Gmail, datos ficticios)
    await almacen.sender.enviar(
        CorreoFicticio(
            destino=destino,
            asunto="Recupera tu contraseña de Ika Travel",
            cuerpo=f"Tu código de recuperación es {codigo}. "
            f"Vence en {TTL_CODIGO_MINUTOS} minutos.",
        )
    )
    return codigo


async def validar_codigo(
    almacen: Almacen,
    user_id: str,
    codigo: int | str,
    *,
    reloj: Reloj,
    pepper: str,
) -> tuple[bool, str, str | None]:
    """Pasos 10-12: valida hash + expiración + intentos (atómico), marca el
    código como usado y emite la autorización temporal.

    ATOMICIDAD: toda la comprobación y actualización ocurre dentro de un
    candado (simulación). En PostgreSQL/SQLAlchemy async será un único
    `UPDATE password_reset_tokens SET attempts = attempts + 1
     WHERE id = :id AND active AND attempts < 3` compare-and-set: si
    `rowcount == 0` se bloqueó/expiró, y ante concurrencia solo una
    petición consume cada intento.
    """
    with almacen.candado:
        registro = registro_activo(almacen, user_id)
        if registro is None:
            return False, "codigo_invalido", None

        if reloj.ahora() >= registro.expira_en:
            registro.activo = False
            return False, "codigo_expirado", None

        # Paso 10: validación mediante hash (nunca texto plano en BD)
        if not valor_es_valido(str(codigo), registro.codigo_hash, pepper):
            # ¿Es un código de una solicitud anterior ya invalidada?
            # Se rechaza SIN consumir intentos del código vigente.
            historial = almacen.codigos.get(user_id, [])
            if any(
                valor_es_valido(str(codigo), viejo.codigo_hash, pepper)
                for viejo in historial
                if viejo is not registro
            ):
                return False, "codigo_invalido", None
            registro.intentos += 1  # intento consumido de forma atómica
            if registro.intentos >= MAX_INTENTOS:
                registro.activo = False  # paso: invalidación en el 3.º fallo
                return False, "maximo_intentos_alcanzado", None
            restantes = MAX_INTENTOS - registro.intentos
            return False, f"codigo_incorrecto:{restantes}", None

        # Paso 11: código de un solo uso
        registro.activo = False

        # Paso 12: autorización temporal (distinta del código, 10 min, un uso)
        auth = generar_autorizacion()
        almacen.autorizaciones[user_id] = RegistroAutorizacion(
            auth_hash=hash_codigo(auth, pepper),
            expira_en=reloj.ahora() + timedelta(minutes=TTL_AUTORIZACION_MINUTOS),
        )
        return True, "ok", auth


async def cambiar_password(
    almacen: Almacen,
    user_id: str,
    autorizacion: str,
    nueva_password: str,
    *,
    reloj: Reloj,
    pepper: str,
) -> tuple[bool, str]:
    """Pasos 13-15: solo con la autorización temporal válida; al finalizar
    se hashea la contraseña (bcrypt en producción) y se invalida la
    autorización (un solo uso)."""
    with almacen.candado:
        registro = almacen.autorizaciones.get(user_id)
        if registro is None or not registro.activo:
            return False, "autorizacion_invalida"
        if reloj.ahora() >= registro.expira_en:
            registro.activo = False
            return False, "autorizacion_expirada"
        if not valor_es_valido(autorizacion, registro.auth_hash, pepper):
            return False, "autorizacion_invalida"

        # Paso 14 (sustituto demo; en la ETAPA 3: security.hash_password/bcrypt)
        password_hash = hashlib.sha256(nueva_password.encode("utf-8")).hexdigest()

        # Paso 15: invalidar la autorización
        registro.activo = False
        del almacen.autorizaciones[user_id]
        return True, f"password_guardada:{password_hash[:16]}"


# ----------------------------------------------------------------------
# Demostración local
# ----------------------------------------------------------------------
async def main() -> None:
    import sys

    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")

    print("=" * 78)
    print("DEMO · RECUPERACIÓN DE CONTRASEÑA (aislada, sin red, sin correos reales)")
    print("⚠ Los códigos que se imprimen abajo SOLO ocurren en esta demo local.")
    print("  El backend real nunca los imprimirá ni los registrará en logs.")
    print("=" * 78)

    reloj = Reloj()
    pepper = obtener_pepper()
    almacen = Almacen()

    # --- 1 y 2: generación de 6 dígitos con ceros iniciales ---
    codigos = [generar_codigo() for _ in range(5)]
    # Nunca se imprimen valores: solo su forma (regla de seguridad ETAPA 3).
    print(f"\n1. Códigos de 6 dígitos generados (valores no mostrados): {len(codigos)}")
    print(
        "   Longitudes: "
        f"{sorted({len(c) for c in codigos})} · "
        f"con cero inicial: {sum(1 for c in codigos if c.startswith('0'))}"
    )

    # --- 3: código vigente dentro de los 10 minutos ---
    codigo = await solicitar_codigo(almacen, "user-1", reloj=reloj, pepper=pepper)
    reloj.avanzar(9 * 60)  # 9 minutos: vigente
    ok, motivo, auth = await validar_codigo(
        almacen, "user-1", codigo, reloj=reloj, pepper=pepper
    )
    print(f"3. +9 min, código correcto -> {ok} ({motivo})")

    # --- 4: código incorrecto ---
    codigo2 = await solicitar_codigo(almacen, "user-2", reloj=reloj, pepper=pepper)
    ok, motivo, _ = await validar_codigo(
        almacen, "user-2", int(codigo2) + 1 if codigo2 != "999999" else 0,
        reloj=reloj, pepper=pepper,
    )
    print(f"4. Código incorrecto -> {ok} ({motivo})")

    # --- 5 y 6: bloqueo exacto en el 3.er fallo y rechazo del 4.º ---
    for intento in (2, 3):
        await validar_codigo(
            almacen, "user-2",
            int(codigo2) + intento if int(codigo2) + intento < 1000000 else 0,
            reloj=reloj, pepper=pepper,
        )
    ok4, motivo4, _ = await validar_codigo(
        almacen, "user-2", codigo2, reloj=reloj, pepper=pepper
    )
    print(f"5-6. Tercer fallo invalidó el código; 4.º intento (¡con el correcto!) -> {ok4} ({motivo4})")

    # --- 7: código expirado (sin dormir: reloj inyectable) ---
    codigo3 = await solicitar_codigo(almacen, "user-3", reloj=reloj, pepper=pepper)
    reloj.avanzar(10 * 60 + 1)  # 10 min + 1 s
    ok, motivo, _ = await validar_codigo(
        almacen, "user-3", codigo3, reloj=reloj, pepper=pepper
    )
    print(f"7. +10 min 1 s -> {ok} ({motivo})")

    # --- 8: código anterior invalidado al generar uno nuevo ---
    c_old = await solicitar_codigo(almacen, "user-4", reloj=reloj, pepper=pepper)
    c_new = await solicitar_codigo(almacen, "user-4", reloj=reloj, pepper=pepper)
    ok_old, motivo_old, _ = await validar_codigo(
        almacen, "user-4", c_old, reloj=reloj, pepper=pepper
    )
    ok_new, _, _ = await validar_codigo(
        almacen, "user-4", c_new, reloj=reloj, pepper=pepper
    )
    print(f"8. Código nuevo invalida al anterior -> viejo:{ok_new and ok_old} "
          f"(viejo={motivo_old}, nuevo_ok={ok_new})")

    # --- 9: autorización temporal -> cambio de contraseña ---
    codigo5 = await solicitar_codigo(almacen, "user-5", reloj=reloj, pepper=pepper)
    ok, _, auth = await validar_codigo(
        almacen, "user-5", codigo5, reloj=reloj, pepper=pepper
    )
    almacen.sender.enviados.clear()  # el correo ya no importa
    ok1, det1 = await cambiar_password(
        almacen, "user-5", auth, "NuevaClaveSegura123", reloj=reloj, pepper=pepper
    )
    ok2, det2 = await cambiar_password(
        almacen, "user-5", auth, "ReintentoMalicioso1", reloj=reloj, pepper=pepper
    )
    print(f"9. Autorización -> 1.er uso:{ok1} ({det1}) | 2.º uso:{ok2} ({det2})")

    # --- Correo simulado (ficticio, sin conexión) ---
    print(f"\nCorreos SIMULADOS en cola: {len(almacen.sender.enviados)} "
          f"(destinos ficticios; cero conexión a Gmail)")

    # --- Notas de traslado a la ETAPA 3 ---
    print("\nCÓMO SE TRASLADARÁ A FASTAPI / SQLALCHEMY ASYNC / POSTGRESQL:")
    print("  • Reloj        -> datetime.now(timezone.utc) con TTLs en config.")
    print("  • candado      -> UPDATE condicional compare-and-set (rowcount).")
    print("  • Almacen      -> tabla password_reset_tokens + autorizaciones.")
    print("  • sender mock  -> EmailSender inyectado (inyectar_email_sender).")
    print("  • pepper       -> variable de entorno PASSWORD_RESET_PEPPER.")
    print("  • bcrypt       -> security.hash_password en el paso 14.")
    print("=" * 78)


if __name__ == "__main__":
    import asyncio

    asyncio.run(main())
