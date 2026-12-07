from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query
from sqlalchemy.ext.asyncio import AsyncSession

from src.core.database import obtener_bd
from src.core.security import decode_access_token_payload
from src.modules.users.dependencies import jwt_valido_para_el_usuario
from src.modules.users.models import User
from src.modules.weather import service
from src.modules.weather.schemas import (
    AlertaClimaResponse,
    AlertaLeidaRequest,
    ClimaActualResponse,
    PronosticoResponse,
    RecomendacionResponse,
    ReevaluacionPlanRequest,
    ReevaluacionPlanResponse,
)

# Los endpoints son públicos (RN-02). Si se provee token en Authorization,
# se obtienen las preferencias e idioma del turista para personalizar las recomendaciones.
router = APIRouter(prefix="/weather", tags=["weather"])


async def obtener_usuario_opcional(
    authorization: Annotated[str | None, Header()] = None,
    db: AsyncSession = Depends(obtener_bd),
) -> User | None:
    """Extrae el usuario si se envía un Bearer token válido y vigente.

    Los endpoints de clima son públicos (RN-02): si el token falta, está
    manipulado o es anterior al último cambio de contraseña (RF-03), la
    petición continúa en modo anónimo (devuelve `None`), igual que antes.
    """
    if not authorization or not authorization.startswith("Bearer "):
        return None
    token = authorization.split(" ", 1)[1]
    try:
        payload = decode_access_token_payload(token)
        user_id = UUID(str(payload["sub"]))
        user = await db.get(User, user_id)
    except Exception:
        return None
    if user is None or not jwt_valido_para_el_usuario(payload, user):
        return None
    return user


@router.get("/current", response_model=ClimaActualResponse)
async def obtener_clima_actual(
    attraction_id: UUID | None = Query(None, description="Atractivo del catálogo"),
    destino: str | None = Query(None, description="Nombre de destino conocido, ej. 'Huacachina'"),
    force_refresh: bool = Query(False, description="Fuerza consulta en vivo a las 3 APIs (Open-Meteo, OWM, WeatherAPI) ignorando caché"),
    db: AsyncSession = Depends(obtener_bd),
) -> ClimaActualResponse:
    """RF-06: clima actual consensuado (OpenWeatherMap, WeatherAPI, Open-Meteo).

    Sin parámetros devuelve el clima de la región. RN-03: el dato nunca supera
    las 6 h; si no se puede refrescar responde 503. `is_cached` indica si salió
    de Redis o de un snapshot reciente.
    """
    return await service.obtener_clima_actual(
        db, atractivo_id=attraction_id, destino=destino, forzar_refresco=force_refresh
    )


@router.get("/forecast", response_model=PronosticoResponse)
async def obtener_pronostico(
    attraction_id: UUID | None = Query(None),
    destino: str | None = Query(None),
    days: int = Query(3, ge=1, le=7),
    db: AsyncSession = Depends(obtener_bd),
) -> PronosticoResponse:
    """Pronóstico por horas (próximas 24 h) y por días (1–7)."""
    return await service.obtener_pronostico(db, atractivo_id=attraction_id, destino=destino, dias=days)


@router.get("/alerts", response_model=list[AlertaClimaResponse])
async def listar_alertas(db: AsyncSession = Depends(obtener_bd)) -> list[AlertaClimaResponse]:
    """Alertas meteorológicas activas (`ends_at > now()`) que el usuario no ha marcado como leídas."""
    alertas = await service.listar_alertas_activas(db, excluir_leidas=True)
    return [AlertaClimaResponse.model_validate(a) for a in alertas]


@router.get("/alerts/history", response_model=list[AlertaClimaResponse])
async def listar_historial_alertas(
    horas: int = Query(24, ge=1, le=168, description="Ventana de historial en horas"),
    db: AsyncSession = Depends(obtener_bd),
) -> list[AlertaClimaResponse]:
    """Alertas leídas en las últimas N horas (default 24h)."""
    alertas = await service.listar_alertas_historial(db, horas=horas)
    return [AlertaClimaResponse.model_validate(a) for a in alertas]


@router.patch("/alerts/{alert_id}", response_model=AlertaClimaResponse)
async def marcar_alerta_leida(
    alert_id: UUID,
    body: AlertaLeidaRequest,
    db: AsyncSession = Depends(obtener_bd),
) -> AlertaClimaResponse:
    """Marca o desmarca una alerta como leída por el usuario."""
    alerta = await service.marcar_alerta_como_leida(db, alert_id, body.read)
    if alerta is None:
        raise HTTPException(status_code=404, detail="Alerta no encontrada")
    return AlertaClimaResponse.model_validate(alerta)


@router.get("/recommendations", response_model=list[RecomendacionResponse])
async def listar_recomendaciones(
    usuario_opcional: User | None = Depends(obtener_usuario_opcional),
    db: AsyncSession = Depends(obtener_bd),
) -> list[RecomendacionResponse]:
    """Atractivos ordenados por `score` descendente según el clima actual y preferencias del turista."""
    preferencias = usuario_opcional.preferences if usuario_opcional else None
    return await service.listar_recomendaciones(db, preferencias_usuario=preferencias)


@router.get("/recommendation-of-the-day", response_model=RecomendacionResponse | None)
async def recomendacion_del_dia(
    preferencias: list[str] | None = Query(None, description="Preferencias turísticas (ej. aventura, vino_pisco, naturaleza)"),
    estilo: str | None = Query(None, description="Estilo de viaje: Tranquilo, Aventurero, Equilibrado"),
    presupuesto: str | None = Query(None, description="Presupuesto: Económico, Medio, Premium"),
    compania: str | None = Query(None, description="Compañía: Solo, Pareja, Familia, Amigos"),
    idioma: str | None = Query(None, description="Idioma de salida: es, en, ja, zh"),
    usuario_opcional: User | None = Depends(obtener_usuario_opcional),
    db: AsyncSession = Depends(obtener_bd),
) -> RecomendacionResponse | None:
    """Top 1 de recomendaciones personalizadas por perfil (Strategy Pattern + Gemini AI)."""
    prefs_finales = list(preferencias or [])
    if usuario_opcional and usuario_opcional.preferences:
        for p in usuario_opcional.preferences:
            if p not in prefs_finales:
                prefs_finales.append(p)
    idioma_final = idioma or (usuario_opcional.preferred_language if usuario_opcional else "es")
    return await service.recomendacion_del_dia(
        db,
        preferencias_usuario=prefs_finales or None,
        estilo=estilo,
        presupuesto=presupuesto,
        compania=compania,
        idioma=idioma_final,
    )


@router.get(
    "/recommendations/{attraction_id}",
    response_model=RecomendacionResponse | None,
)
async def recomendacion_por_atractivo(
    attraction_id: UUID,
    preferencias: list[str] | None = Query(None),
    estilo: str | None = Query(None),
    presupuesto: str | None = Query(None),
    compania: str | None = Query(None),
    idioma: str | None = Query(None, description="Idioma de salida: es, en, ja, zh"),
    usuario_opcional: User | None = Depends(obtener_usuario_opcional),
    db: AsyncSession = Depends(obtener_bd),
) -> RecomendacionResponse | None:
    """Recomendación específica de un atractivo personalizada por perfil (Strategy Pattern + Gemini AI)."""
    prefs_finales = list(preferencias or [])
    if usuario_opcional and usuario_opcional.preferences:
        for p in usuario_opcional.preferences:
            if p not in prefs_finales:
                prefs_finales.append(p)
    idioma_final = idioma or (usuario_opcional.preferred_language if usuario_opcional else "es")
    return await service.recomendacion_para_atractivo(
        db,
        atractivo_id=attraction_id,
        preferencias_usuario=prefs_finales or None,
        estilo=estilo,
        presupuesto=presupuesto,
        compania=compania,
        idioma=idioma_final,
    )


@router.get("/tracking/{destino}/history")
async def historial_destino(
    destino: str,
    horas: int = Query(24, ge=1, le=168, description="Ventana de historial en horas"),
    limite: int = Query(10, ge=1, le=50, description="Maximo de cambios a devolver"),
    db: AsyncSession = Depends(obtener_bd),
) -> dict:
    """Historial cronologico de cambios significativos en un destino.

    Compara snapshots consecutivos de clima y devuelve los cambios que
    superan los umbrales (temperatura +/-2C, viento +/-5 km/h, humedad +/-10%,
    UV +/-1). Permite al turista entender la evolucion de las condiciones.
    """
    return await service.historial_cambios(
        db, destino=destino, horas=horas, limite=limite
    )


@router.post("/plans/reevaluate", response_model=ReevaluacionPlanResponse)
async def reevaluar_plan(
    body: ReevaluacionPlanRequest,
    usuario_opcional: User | None = Depends(obtener_usuario_opcional),
    db: AsyncSession = Depends(obtener_bd),
) -> ReevaluacionPlanResponse:
    """Re-evalúa un plan turístico guardado comparando la recomendación previa y el clima
    anterior contra el clima en vivo, proponiendo alternativas si alguna parada cambió."""
    if not body.idioma and usuario_opcional and usuario_opcional.preferred_language:
        body = body.model_copy(update={"idioma": usuario_opcional.preferred_language})
    return await service.reevaluar_plan_guardado(db, body)