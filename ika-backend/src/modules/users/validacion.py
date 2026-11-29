"""Reglas de formato centralizadas del módulo `users`.

Un único lugar para las reglas que el cliente Flutter replica en
`lib/config/validadores.dart`: nombres, apellidos, nombre de usuario y la
política de dominios de correo para cuentas nuevas.
"""

import re

from src.core.config import configuracion

# --- Nombres y apellidos -------------------------------------------------
# Letras Unicode (tildes, ñ, etc.) separadas por un espacio, apóstrofo o
# guion. `[^\W\d_]` equivale a "letra" en `re` (que no soporta `\p{L}`).
NOMBRE_MAX = 50
_PATRON_NOMBRE = re.compile(r"^[^\W\d_]+(?:[ '\-][^\W\d_]+)*$")

# --- Nombre de usuario ---------------------------------------------------
# 3 a 30 caracteres: minúsculas, dígitos, punto y guion bajo; empieza y
# termina en letra o dígito. Se guarda siempre en minúsculas, por lo que la
# unicidad es insensible a mayúsculas.
USERNAME_MIN = 3
USERNAME_MAX = 30
_PATRON_USERNAME = re.compile(r"^[a-z0-9](?:[a-z0-9._]*[a-z0-9])?$")


def normalizar_nombre(valor: str) -> str:
    """Recorta y colapsa espacios internos."""
    return " ".join(valor.split())


def validar_nombre(valor: str, campo: str) -> str:
    """Devuelve el nombre normalizado o lanza `ValueError` con un mensaje claro."""
    limpio = normalizar_nombre(valor)
    if not limpio:
        raise ValueError(f"{campo} no puede estar vacío.")
    if len(limpio) > NOMBRE_MAX:
        raise ValueError(f"{campo} admite como máximo {NOMBRE_MAX} caracteres.")
    if not _PATRON_NOMBRE.match(limpio):
        raise ValueError(
            f"{campo} solo puede contener letras, espacios, apóstrofos y guiones."
        )
    return limpio


def normalizar_username(valor: str) -> str:
    return valor.strip().lower()


def validar_username(valor: str) -> str:
    """Devuelve el username normalizado o lanza `ValueError`."""
    limpio = normalizar_username(valor)
    if not limpio:
        raise ValueError("El nombre de usuario no puede estar vacío.")
    if not USERNAME_MIN <= len(limpio) <= USERNAME_MAX:
        raise ValueError(
            f"El nombre de usuario debe tener entre {USERNAME_MIN} y "
            f"{USERNAME_MAX} caracteres."
        )
    if not _PATRON_USERNAME.match(limpio):
        raise ValueError(
            "El nombre de usuario solo admite letras minúsculas, números, punto "
            "y guion bajo, y debe empezar y terminar con letra o número."
        )
    return limpio


# --- Dominios de correo ----------------------------------------------------
def dominios_permitidos() -> list[str]:
    """Dominios configurados en `CORREO_DOMINIOS_PERMITIDOS` (vacío = sin restricción)."""
    return configuracion.correo_dominios_permitidos_lista


def dominio_permitido(email: str, dominios: list[str] | None = None) -> bool:
    """`True` si el dominio del correo está autorizado para crear una cuenta.

    Con la lista vacía no se restringe (política aún sin definir). El formato
    del correo ya lo valida `EmailStr` en los esquemas.
    """
    lista = dominios_permitidos() if dominios is None else dominios
    if not lista:
        return True
    dominio = email.rsplit("@", 1)[-1].strip().lower()
    return dominio in lista
