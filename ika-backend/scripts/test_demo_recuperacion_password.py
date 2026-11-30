"""ETAPA 2 · Tests pytest de la demo aislada de recuperación de contraseña.

Aislados: solo importan `demo_recuperacion_password` (stdlib). Sin red,
sin Gmail, sin `paulomoronpoma@gmail.com`, sin tocar el backend real.

Ejecución:
    python -m pytest scripts/test_demo_recuperacion_password.py -v
"""

from __future__ import annotations

import asyncio
import hmac
import re
import threading
from datetime import timedelta

import pytest

from demo_recuperacion_password import (
    MAX_INTENTOS,
    TTL_AUTORIZACION_MINUTOS,
    TTL_CODIGO_MINUTOS,
    Almacen,
    Reloj,
    cambiar_password,
    generar_codigo,
    hash_codigo,
    registro_activo,
    obtener_pepper,
    solicitar_codigo,
    validar_codigo,
)

PEPPER = "pepper-de-prueba-solo-para-tests"
PEPPER_OTRO = "otro-pepper-completamente-distinto"


def run(coro):
    """Ejecuta una corrutina sin depender de pytest-asyncio."""
    return asyncio.run(coro)


def ultimo_registro(almacen: Almacen, user_id: str):
    """Último registro del historial (puede estar ya invalidado)."""
    return almacen.codigos[user_id][-1]


# ----------------------------------------------------------------------
# 1. Generación segura de 6 dígitos
# ----------------------------------------------------------------------
def test_codigo_tiene_exactamente_6_digitos():
    for _ in range(200):
        codigo = generar_codigo()
        assert len(codigo) == 6
        assert codigo.isdigit()


def test_generacion_usa_secrets_randbelow(monkeypatch):
    """Verifica el uso de `secrets.randbelow` (criptográficamente seguro)."""
    import demo_recuperacion_password as demo

    capturado = {}

    def fake_randbelow(limite):
        capturado["limite"] = limite
        return 3821

    monkeypatch.setattr(demo.secrets, "randbelow", fake_randbelow)
    assert generar_codigo() == "003821"
    assert capturado["limite"] == 10**6


def test_preserva_ceros_iniciales():
    """Un código como '003821' conserva sus ceros a la izquierda."""
    import demo_recuperacion_password as demo

    monkey_valores = [3821, 7, 999999, 0]
    monkey_iter = iter(monkey_valores)

    original = demo.secrets.randbelow
    demo.secrets.randbelow = lambda limite: next(monkey_iter)
    try:
        assert generar_codigo() == "003821"
        assert generar_codigo() == "000007"
        assert generar_codigo() == "999999"
        assert generar_codigo() == "000000"
    finally:
        demo.secrets.randbelow = original


def test_generacion_uniforme_sin_sesgo():
    codigos = [generar_codigo() for _ in range(1000)]
    assert len({c[0] for c in codigos}) == 10  # todos los dígitos iniciales
    assert len(set(codigos)) > 900


# ----------------------------------------------------------------------
# 3. Código correcto dentro de los 10 minutos
# ----------------------------------------------------------------------
def test_codigo_correcto_dentro_de_los_10_minutos():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))

    reloj.avanzar(9 * 60 + 59)  # 9:59 → vigente
    ok, motivo, auth = run(
        validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER)
    )
    assert ok and motivo == "ok"
    assert auth is not None and len(auth) >= 43  # token_urlsafe(32)


def test_ttl_del_codigo_es_10_minutos():
    reloj, almacen = Reloj(), Almacen()
    run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    reg = registro_activo(almacen, "u1")
    assert reg.expira_en - reg.creado_en == timedelta(minutes=TTL_CODIGO_MINUTOS) == timedelta(minutes=10)


# ----------------------------------------------------------------------
# 4. Código incorrecto
# ----------------------------------------------------------------------
def test_codigo_incorrecto_se_rechaza():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    otro = "999999" if codigo != "999999" else "999998"
    ok, motivo, auth = run(
        validar_codigo(almacen, "u1", otro, reloj=reloj, pepper=PEPPER)
    )
    assert not ok
    assert motivo.startswith("codigo_incorrecto")
    assert auth is None
    assert registro_activo(almacen, "u1").intentos == 1
    assert registro_activo(almacen, "u1").activo  # sigue activo tras 1 fallo


# ----------------------------------------------------------------------
# 5 y 6. Bloqueo exacto en el tercer intento y rechazo del cuarto
# ----------------------------------------------------------------------
def test_bloqueo_exactamente_en_el_tercer_intento_fallido():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    incorrecto = "000000" if codigo != "000000" else "111111"

    for n in (1, 2):
        ok, motivo, _ = run(
            validar_codigo(almacen, "u1", incorrecto, reloj=reloj, pepper=PEPPER)
        )
        assert not ok and motivo == f"codigo_incorrecto:{MAX_INTENTOS - n}"
        assert registro_activo(almacen, "u1").activo  # sigue activo en el intento 2

    # Tercer intento fallido → invalidación
    ok, motivo, _ = run(
        validar_codigo(almacen, "u1", incorrecto, reloj=reloj, pepper=PEPPER)
    )
    assert not ok and motivo == "maximo_intentos_alcanzado"
    assert registro_activo(almacen, "u1") is None  # invalidado en el 3.er fallo
    assert ultimo_registro(almacen, "u1").intentos == MAX_INTENTOS


def test_cuarto_intento_rechazado_incluso_con_el_codigo_correcto():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    incorrecto = "000000" if codigo != "000000" else "111111"

    for _ in range(MAX_INTENTOS):
        run(validar_codigo(almacen, "u1", incorrecto, reloj=reloj, pepper=PEPPER))

    ok, motivo, _ = run(
        validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER)
    )
    assert not ok and motivo == "codigo_invalido"  # ya invalidado


# ----------------------------------------------------------------------
# 7. Código expirado (reloj inyectable, sin dormir)
# ----------------------------------------------------------------------
def test_codigo_expirado_tras_10_minutos():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))

    reloj.avanzar(10 * 60)  # exactamente 10 min → ya no vale
    ok, motivo, _ = run(
        validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER)
    )
    assert not ok and motivo == "codigo_expirado"
    assert registro_activo(almacen, "u1") is None  # la expiración invalida


def test_codigo_vigente_a_los_9_minutos_y_expirado_a_los_10():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    reloj.avanzar(9 * 60)
    ok, _, _ = run(validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER))
    assert ok

    # Otro código: expiración exacta
    codigo2 = run(solicitar_codigo(almacen, "u2", reloj=reloj, pepper=PEPPER))
    reloj.avanzar(10 * 60)
    ok2, motivo2, _ = run(
        validar_codigo(almacen, "u2", codigo2, reloj=reloj, pepper=PEPPER)
    )
    assert not ok2 and motivo2 == "codigo_expirado"


def test_codigo_expirado_cuenta_como_invalido_no_como_intento():
    """La expiración invalida el código sin consumir intentos."""
    reloj, almacen = Reloj(), Almacen()
    run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    reloj.avanzar(11 * 60)
    run(validar_codigo(almacen, "u1", "123456", reloj=reloj, pepper=PEPPER))
    assert ultimo_registro(almacen, "u1").intentos == 0  # no consume intentos
    assert registro_activo(almacen, "u1") is None


# ----------------------------------------------------------------------
# 8. Código de un solo uso (reutilización rechazada)
# ----------------------------------------------------------------------
def test_codigo_reutilizado_se_rechaza():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    ok1, _, _ = run(validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER))
    ok2, motivo2, _ = run(validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER))
    assert ok1
    assert not ok2 and motivo2 == "codigo_invalido"


# ----------------------------------------------------------------------
# 9. Código anterior invalidado al generar uno nuevo
# ----------------------------------------------------------------------
def test_codigo_anterior_invalidado_al_solicitar_otro():
    reloj, almacen = Reloj(), Almacen()
    viejo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    nuevo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))

    ok_viejo, motivo_viejo, _ = run(
        validar_codigo(almacen, "u1", viejo, reloj=reloj, pepper=PEPPER)
    )
    ok_nuevo, _, _ = run(
        validar_codigo(almacen, "u1", nuevo, reloj=reloj, pepper=PEPPER)
    )
    assert not ok_viejo and motivo_viejo == "codigo_invalido"
    assert ok_nuevo


# ----------------------------------------------------------------------
# Hash HMAC-SHA256 y pepper
# ----------------------------------------------------------------------
def test_solo_se_almacena_el_hash_nunca_el_codigo():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    reg = registro_activo(almacen, "u1")
    assert reg.codigo_hash != codigo
    assert len(reg.codigo_hash) == 64  # sha256 hex
    assert codigo not in reg.codigo_hash


def test_hmac_diferente_cuando_cambia_el_pepper():
    codigo = "003821"
    h1 = hash_codigo(codigo, PEPPER)
    h2 = hash_codigo(codigo, PEPPER_OTRO)
    assert h1 != h2
    assert len(h1) == 64 and len(h2) == 64
    # El mismo código con otro pepper NO valida contra el hash original
    assert not hmac.compare_digest(h1, h2)


def test_validacion_falla_si_el_pepper_es_distinto():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    ok, motivo, _ = run(
        validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER_OTRO)
    )
    assert not ok and motivo.startswith("codigo_incorrecto")


def test_comparacion_segura_usa_compare_digest(monkeypatch):
    """La comparación debe ser en tiempo constante (hmac.compare_digest)."""
    import demo_recuperacion_password as demo

    llamado = {"n": 0}
    original = demo.hmac.compare_digest

    def spy(a, b):
        llamado["n"] += 1
        return original(a, b)

    monkeypatch.setattr(demo.hmac, "compare_digest", spy)
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    run(validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER))
    assert llamado["n"] == 1  # se usó compare_digest, no ==


def test_pepper_se_lee_de_variable_de_entorno(monkeypatch):
    monkeypatch.setenv("PASSWORD_RESET_PEPPER", "secreto-desde-env")
    assert obtener_pepper() == "secreto-desde-env"
    monkeypatch.delenv("PASSWORD_RESET_PEPPER")
    assert len(obtener_pepper()) == 64  # fallback aleatorio de la demo


# ----------------------------------------------------------------------
# Autorización temporal (pasos 12-15)
# ----------------------------------------------------------------------
def test_autorizacion_distinta_del_codigo_y_de_alta_entropia():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    _, _, auth = run(validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER))
    assert auth is not None
    assert auth != codigo
    assert len(auth) >= 43  # secrets.token_urlsafe(32) → 43 chars
    assert re.fullmatch(r"[A-Za-z0-9_-]+", auth)


def test_autorizacion_se_guarda_por_hash():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    _, _, auth = run(validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER))
    reg = almacen.autorizaciones["u1"]
    assert reg.auth_hash != auth
    assert len(reg.auth_hash) == 64


def test_autorizacion_de_un_solo_uso():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    _, _, auth = run(validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER))

    ok1, det1 = run(
        cambiar_password(almacen, "u1", auth, "ClaveNueva123", reloj=reloj, pepper=PEPPER)
    )
    ok2, det2 = run(
        cambiar_password(almacen, "u1", auth, "Reintento456", reloj=reloj, pepper=PEPPER)
    )
    assert ok1 and det1.startswith("password_guardada")
    assert not ok2 and det2 == "autorizacion_invalida"


def test_autorizacion_expira_en_10_minutos():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    _, _, auth = run(validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER))
    assert TTL_AUTORIZACION_MINUTOS == 10

    reloj.avanzar(10 * 60 + 1)
    ok, det = run(
        cambiar_password(almacen, "u1", auth, "ClaveNueva123", reloj=reloj, pepper=PEPPER)
    )
    assert not ok and det == "autorizacion_expirada"


def test_reset_requiere_autorizacion_valida():
    reloj, almacen = Reloj(), Almacen()
    ok, det = run(
        cambiar_password(almacen, "u1", "token-inexistente", "Clave12345",
                         reloj=reloj, pepper=PEPPER)
    )
    assert not ok and det == "autorizacion_invalida"


def test_autorizacion_falla_con_pepper_distinto():
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    _, _, auth = run(validar_codigo(almacen, "u1", codigo, reloj=reloj, pepper=PEPPER))
    ok, det = run(
        cambiar_password(almacen, "u1", auth, "Clave12345",
                         reloj=reloj, pepper=PEPPER_OTRO)
    )
    assert not ok and det == "autorizacion_invalida"


# ----------------------------------------------------------------------
# Atomicidad de los 3 intentos (simulación de concurrencia)
# ----------------------------------------------------------------------
def test_intentos_atomicos_bajo_concurrencia():
    """10 hilos compiten: jamás se superan 3 intentos consumidos ni se
    obtiene más de un éxito (simula el compare-and-set de PostgreSQL)."""
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    incorrecto = "000000" if codigo != "000000" else "111111"

    resultados: list[tuple[bool, str]] = []
    barrera = threading.Barrier(10)

    def worker(valor: str) -> None:
        barrera.wait()
        resultados.append(
            run(validar_codigo(almacen, "u1", valor, reloj=reloj, pepper=PEPPER))[:2]
        )

    hilos = [threading.Thread(target=worker, args=(incorrecto,)) for _ in range(8)]
    hilos += [threading.Thread(target=worker, args=(codigo,)) for _ in range(2)]
    for h in hilos:
        h.start()
    for h in hilos:
        h.join()

    assert ultimo_registro(almacen, "u1").intentos <= MAX_INTENTOS
    assert registro_activo(almacen, "u1") is None  # invalidado como máximo en el 3.º
    # Solo puede haber como máximo 1 éxito (código de un solo uso)
    assert sum(1 for ok, _ in resultados if ok) <= 1
    # Ninguna petición vio el código activo tras la invalidación sin motivo
    assert all(motivo != "codigo_incorrecto:0" for _, motivo in resultados
               if motivo.startswith("codigo_incorrecto"))


# ----------------------------------------------------------------------
# Correo simulado (sin red) y ausencia de secretos
# ----------------------------------------------------------------------
def test_email_simulado_sin_red():
    reloj, almacen = Reloj(), Almacen()
    run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER,
                         destino="ficticio@ejemplo.pe"))
    assert len(almacen.sender.enviados) == 1
    correo = almacen.sender.enviados[0]
    assert correo.destino == "ficticio@ejemplo.pe"  # dato ficticio
    assert "@gmail.com" not in correo.destino


def test_el_codigo_no_queda_en_el_hash_ni_en_el_estado():
    """El hash no contiene el código en claro (ni como subcadena)."""
    reloj, almacen = Reloj(), Almacen()
    codigo = run(solicitar_codigo(almacen, "u1", reloj=reloj, pepper=PEPPER))
    reg = registro_activo(almacen, "u1")
    assert codigo not in reg.codigo_hash
    assert reg.intentos == 0
