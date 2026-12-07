"""Rutas del módulo translation: solo delegación, sin lógica de negocio."""

from __future__ import annotations

from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from src.core.database import obtener_bd
from src.modules.translation.models import UserSavedPhrase
from src.modules.users.dependencies import get_current_user
from src.modules.users.models import User

from src.modules.translation.dependencies import (
    get_phrasebook,
    get_translation_service,
    limit_translations,
)
from src.modules.translation.phrasebook import Phrasebook
from src.modules.translation.schemas import (
    PhraseCategory,
    PhrasebookResponse,
    SavedPhraseCreate,
    SavedPhraseResponse,
    TranslationRequest,
    TranslationResponse,
)
from src.modules.translation.service import TranslationService, build_phrasebook_response

router = APIRouter(prefix="/translation", tags=["translation"])

_EJEMPLO_ERROR_503 = {
    "detail": "El servicio de traducción no está disponible. Use las frases oficiales descargadas.",
    "codigo": "TRADUCCION_PROVEEDOR_NO_DISPONIBLE",
}

_EJEMPLO_ERROR_502 = {
    "detail": "El proveedor devolvió una traducción inválida. Intente nuevamente.",
    "codigo": "TRADUCCION_RESPUESTA_INVALIDA",
}


@router.post(
    "/translate",
    response_model=TranslationResponse,
    dependencies=[Depends(limit_translations)],
    summary="Traduce texto libre es↔en (frasebook, caché o proveedor)",
    responses={
        422: {"description": "Solicitud inválida: texto vacío, demasiado largo o idiomas iguales/no soportados"},
        429: {"description": "Límite de solicitudes por IP excedido"},
        502: {"description": "El proveedor devolvió una respuesta inválida", "content": {"application/json": {"example": _EJEMPLO_ERROR_502}}},
        503: {"description": "El proveedor de traducción no está disponible", "content": {"application/json": {"example": _EJEMPLO_ERROR_503}}},
    },
)
async def translate(
    body: TranslationRequest,
    service: TranslationService = Depends(get_translation_service),
) -> TranslationResponse:
    """Público sin token (RN-02): frasebook primero, luego caché y proveedor con respaldo."""
    return await service.translate(body)


@router.get(
    "/phrases",
    response_model=PhrasebookResponse,
    summary="Frasebook oficial versionado con ETag (32 frases, 8 categorías)",
    responses={
        304: {"description": "El ETag enviado en If-None-Match sigue vigente (respuesta sin cuerpo)"},
        422: {"description": "Categoría no soportada"},
    },
)
async def list_phrases(
    request: Request,
    response: Response,
    category: PhraseCategory | None = None,
    phrasebook: Phrasebook = Depends(get_phrasebook),
) -> PhrasebookResponse | Response:
    """Listado público de frases oficiales con caché de 1 h y revalidación por ETag."""
    payload = build_phrasebook_response(phrasebook, category)
    etag = f'"{payload.version}-{category.value if category else "all"}"'
    if request.headers.get("if-none-match") == etag:
        return Response(status_code=304, headers={"ETag": etag})
    response.headers["ETag"] = etag
    response.headers["Cache-Control"] = "public, max-age=3600"
    return payload


# ======================================================================
# "Mis frases": diccionario personal del turista (RF-04)
# ======================================================================
# Viven en la base de datos y no solo en el telefono para que la persona las
# recupere al reinstalar o al cambiar de aparato, que es justo cuando mas
# duele perderlas.


@router.get("/my-phrases", response_model=list[SavedPhraseResponse], tags=["translation"])
async def listar_mis_frases(
    usuario: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(obtener_bd)],
    limit: int = Query(default=100, ge=1, le=500),
) -> list[UserSavedPhrase]:
    filas = await db.execute(
        select(UserSavedPhrase)
        .where(UserSavedPhrase.user_id == usuario.id)
        .order_by(UserSavedPhrase.created_at.desc())
        .limit(limit)
    )
    return list(filas.scalars().all())


@router.post(
    "/my-phrases",
    response_model=SavedPhraseResponse,
    status_code=status.HTTP_201_CREATED,
    tags=["translation"],
)
async def guardar_mi_frase(
    datos: SavedPhraseCreate,
    usuario: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(obtener_bd)],
) -> UserSavedPhrase:
    # Guardar dos veces la misma frase no es un error del turista: pulsar el
    # boton otra vez devuelve la que ya tenia en vez de llenarle la lista de
    # repetidas.
    existente = await db.execute(
        select(UserSavedPhrase).where(
            UserSavedPhrase.user_id == usuario.id,
            UserSavedPhrase.source_text == datos.source_text.strip(),
            UserSavedPhrase.target_lang == datos.target_lang,
        )
    )
    ya = existente.scalar_one_or_none()
    if ya is not None:
        return ya

    frase = UserSavedPhrase(
        user_id=usuario.id,
        source_text=datos.source_text.strip(),
        translated_text=datos.translated_text.strip(),
        source_lang=datos.source_lang,
        target_lang=datos.target_lang,
    )
    db.add(frase)
    await db.commit()
    await db.refresh(frase)
    return frase


@router.delete(
    "/my-phrases/{frase_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    tags=["translation"],
)
async def borrar_mi_frase(
    frase_id: UUID,
    usuario: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(obtener_bd)],
) -> Response:
    # El filtro por `user_id` no es decorativo: sin el, cualquiera con un id
    # ajeno borraria las frases de otra persona.
    fila = await db.execute(
        select(UserSavedPhrase).where(
            UserSavedPhrase.id == frase_id,
            UserSavedPhrase.user_id == usuario.id,
        )
    )
    frase = fila.scalar_one_or_none()
    if frase is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Esa frase no existe o no es tuya.",
        )
    await db.delete(frase)
    await db.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)
