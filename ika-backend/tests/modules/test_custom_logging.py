"""Tests de regresión del logging (causa raíz del HTTP 500 del registro).

Reproducción del fallo real: una salida estándar con codificación ``cp1252``
(PowerShell 5.1 redirigiendo ``*>`` a archivo) al imprimir el emoji 🔑 de
``log_auth`` provocaba ``UnicodeEncodeError`` dentro del endpoint, que el
manejador global convertía en HTTP 500 ``error_interno``.

Corrección bajo prueba: `src/shared/custom_logging.py`
(`reconfigure(errors="replace")` al importar + protección localizada en la
función de salida).
"""

import io
import sys

from fastapi.testclient import TestClient

API = "/api/v1"


def _salida_cp1252() -> io.TextIOWrapper:
    """Salida estándar sintética con la codificación que originó el fallo."""
    return io.TextIOWrapper(io.BytesIO(), encoding="cp1252")


def test_log_auth_no_lanza_unicode_error_en_salida_cp1252() -> None:
    from src.shared.custom_logging import log_auth

    salida = _salida_cp1252()
    original = sys.stdout
    sys.stdout = salida
    try:
        log_auth(
            "registro de turista",
            "prueba.cp1252@ejemplo.com",
            metodo="email",
            exitoso=True,
        )
    finally:
        sys.stdout = original

    salida.flush()
    bytes_escritos = salida.buffer.getvalue()

    # 1) No se lanzó UnicodeEncodeError (el test llegaría aquí)…
    assert bytes_escritos, "log_auth no escribió nada"
    # 2) …y el emoji fue SUSTITUIDO (posición 0) en lugar de romper la salida.
    assert bytes_escritos.startswith(b"?"), bytes_escritos[:20]
    texto = bytes_escritos.decode("cp1252")
    # 3) El resto del mensaje se escribió completo y correcto.
    assert "[AUTH] REGISTRO DE TURISTA" in texto
    assert "prueba.cp1252@ejemplo.com" in texto
    assert "EXITOSO" in texto


def test_log_auth_fallido_tambien_soporta_salida_cp1252() -> None:
    from src.shared.custom_logging import log_auth

    salida = _salida_cp1252()
    original = sys.stdout
    sys.stdout = salida
    try:
        log_auth("inicio de sesión", "prueba.cp1252@ejemplo.com", exitoso=False)
    finally:
        sys.stdout = original

    salida.flush()
    texto = salida.buffer.getvalue().decode("cp1252")
    assert texto.startswith("?")
    assert "[AUTH] INICIO DE SESIÓN" in texto
    assert "FALLIDO" in texto


def test_register_endpoint_no_devuelve_500_por_logging(client: TestClient) -> None:
    """Petición válida a POST /auth/register con stdout cp1252: 201, nunca 500.

    Es el escenario exacto del incidente (correo ficticio y aislado; no se
    envía ningún correo).
    """
    payload = {
        "email": "logging.cp1252.regresion@ejemplo.com",
        "password": "ClaveDePrueba123",
        "full_name": "Viajero Regresion",
        "preferred_language": "es",
    }

    salida = _salida_cp1252()
    original = sys.stdout
    sys.stdout = salida
    try:
        respuesta = client.post(f"{API}/auth/register", json=payload)
    finally:
        sys.stdout = original

    assert respuesta.status_code == 201, respuesta.text
    assert respuesta.json()["email"] == payload["email"]
    assert "password_hash" not in respuesta.text

    # El log del evento de auth se escribió con sustitución, sin romper nada.
    salida.flush()
    texto = salida.buffer.getvalue().decode("cp1252")
    assert "[AUTH] REGISTRO DE TURISTA" in texto
