from src.modules.weather.strategies import RecommendationStrategyFactory
from src.modules.weather.facade import WeatherRecommendationFacade
from src.modules.weather.safety import evaluar_seguridad_temporal
from src.shared.custom_logging import imprimir_tabla_comparativa_apis, registrar_log_clima, registrar_log_recomendacion
from src.modules.weather import rules
"""Capa de orquestación del módulo weather.

Implementa el Patrón Aggregator: dispara consultas concurrentes a los
proveedores configurados, colecta las respuestas válidas (tolerando fallos
parciales), y calcula un consenso/promedio para entregar un dato altamente
preciso y resiliente.
"""

import asyncio
import logging
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from uuid import UUID

from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from src.core.config import configuracion
from src.modules.catalog.models import Attraction
from src.modules.ai_engine import recommender as ai_engine
from src.modules.weather import provider, scoring
from src.modules.weather.adapters import (
    AdaptadorClimaBase,
    AdaptadorOpenMeteo,
    AdaptadorOpenWeatherMap,
    AdaptadorWeatherAPI,
)
from src.modules.weather.constants import DESTINOS_ICA, normalizar_nombre_destino
from src.modules.weather.exceptions import (
    AtractivoSinClimaException,
    DatosClimaDesactualizadosException,
    DestinoNoEncontradoException,
    TodosLosProveedoresFallaronException,
)
from src.modules.weather.models import (
    AIRecommendation,
    SeveridadAlerta,
    WeatherAlert,
    WeatherSnapshot,
)
from src.modules.weather.schemas import (
    AlternativaParada,
    BloquePlanDia,
    ClimaActual,
    ClimaActualResponse,
    EstadoParadaEvaluada,
    PronosticoResponse,
    RecomendacionResponse,
    ReevaluacionPlanRequest,
    ReevaluacionPlanResponse,
)
from src.redis_client import cache_guardar_json, cache_obtener_json

logger = logging.getLogger(__name__)


class AgregadorClima:
    """Orquestador que implementa el Patrón Aggregator.

    Recibe una lista de adaptadores por inyección de dependencias,
    los llama en paralelo y promedia los resultados válidos.
    """

    def __init__(self, adaptadores: list[AdaptadorClimaBase]):
        self.adaptadores = adaptadores

    async def obtener_consenso(self, latitud: float, longitud: float) -> ClimaActual:
        """Lanza todas las peticiones en paralelo y devuelve el promedio."""
        tareas = [
            adaptador.obtener_clima_actual(latitud, longitud)
            for adaptador in self.adaptadores
        ]

        resultados = await asyncio.gather(*tareas, return_exceptions=True)

        exitosos: list[ClimaActual] = []
        nombres_fallidos: list[str] = []
        nombres_exitosos: list[str] = []

        for i, resultado in enumerate(resultados):
            nombre_api = self.adaptadores[i].nombre_proveedor
            if isinstance(resultado, Exception):
                logger.warning("Fallo en proveedor %s: %s", nombre_api, resultado)
                nombres_fallidos.append(nombre_api)
            else:
                exitosos.append(resultado)
                nombres_exitosos.append(nombre_api)

        if not exitosos:
            raise TodosLosProveedoresFallaronException([])

        logger.info(
            "Consenso de clima obtenido de %d proveedor(es): %s",
            len(exitosos),
            ", ".join(nombres_exitosos),
        )
        consenso = self._promediar_resultados(exitosos, nombres_exitosos)

        try:
            resultados_map = {}
            for i, res in enumerate(resultados):
                nombre = self.adaptadores[i].nombre_proveedor
                resultados_map[nombre] = res if not isinstance(res, Exception) else None
            imprimir_tabla_comparativa_apis(resultados_map, consenso)
        except Exception as e:
            logger.warning("Error imprimiendo tabla comparativa de clima: %s", e)

        return consenso

    def _promediar_resultados(
        self, resultados: list[ClimaActual], nombres: list[str]
    ) -> ClimaActual:
        n = len(resultados)

        def prom(lista: list[float]) -> float:
            return sum(lista) / n

        rafagas_validas = [r.rafagas_viento for r in resultados if r.rafagas_viento is not None]
        promedio_rafagas = sum(rafagas_validas) / len(rafagas_validas) if rafagas_validas else None

        uvs_validos = [r.indice_uv for r in resultados if r.indice_uv > 0]
        promedio_uv = sum(uvs_validos) / len(uvs_validos) if uvs_validos else 0.0

        def primer_valido(attr):
            for r in resultados:
                val = getattr(r, attr, None)
                if val is not None:
                    return val
            return None

        return ClimaActual(
            temperatura_actual=round(prom([r.temperatura_actual for r in resultados]), 1),
            sensacion_termica=round(prom([r.sensacion_termica for r in resultados]), 1),
            probabilidad_precipitacion=round(
                prom([r.probabilidad_precipitacion for r in resultados]), 1
            ),
            humedad=round(prom([r.humedad for r in resultados]), 1),
            velocidad_viento=round(prom([r.velocidad_viento for r in resultados]), 1),
            rafagas_viento=round(promedio_rafagas, 1) if promedio_rafagas is not None else None,
            indice_uv=round(promedio_uv, 1),
            descripcion_clima=resultados[0].descripcion_clima,
            visibilidad=round(prom([r.visibilidad for r in resultados]), 1),
            hora_amanecer=resultados[0].hora_amanecer,
            hora_atardecer=resultados[0].hora_atardecer,
            fecha_hora_pronostico=datetime.now(tz=timezone.utc),
            origen_api=f"Consenso ({n} APIs): {', '.join(nombres)}",
            presion_atmosferica=primer_valido("presion_atmosferica"),
            precipitacion_mm=primer_valido("precipitacion_mm"),
            temperatura_suelo_arena=primer_valido("temperatura_suelo_arena"),
            calidad_aire_pm10=primer_valido("calidad_aire_pm10"),
            ventana_pico_uv=primer_valido("ventana_pico_uv"),
            horas_sol_directo=primer_valido("horas_sol_directo"),
            altura_ola_metros=primer_valido("altura_ola_metros"),
        )


agregador_clima = AgregadorClima(
    adaptadores=[
        AdaptadorOpenWeatherMap(),
        AdaptadorWeatherAPI(),
        AdaptadorOpenMeteo(),
    ]
)


def resolver_coordenadas_destino(destino: str) -> tuple[float, float]:
    """Resuelve las coordenadas a partir de un nombre de destino o actividad.
    
    Acepta tanto nombres exactos del diccionario (ej. "huacachina") como
    nombres de actividades del catálogo (ej. "Sandboarding en Huacachina").
    """
    clave = normalizar_nombre_destino(destino)
    
    # 1. Búsqueda exacta
    if clave in DESTINOS_ICA:
        return DESTINOS_ICA[clave]
    
    # 2. Búsqueda por coincidencia parcial
    for nombre_destino, coords in DESTINOS_ICA.items():
        if nombre_destino in clave or clave in nombre_destino:
            return coords
    
    # 3. Mapeo manual de actividades del catálogo
    mapeo_actividades = {
        "sandboarding": "huacachina",
        "buggy": "huacachina",
        "laguna": "huacachina",
        "dunas": "huacachina",
        "ballestas": "islas ballestas",
        "reserva": "reserva nacional de paracas",
        "paracas": "reserva nacional de paracas",
        "vino": "bodega tacama",
        "viñedo": "bodega tacama",
        "viñedos": "bodega tacama",
        "bodega": "bodega tacama",
        "tacama": "bodega tacama",
        "cachiche": "pueblo de cachiche",
        "brujas": "pueblo de cachiche",
        "cañon": "cañon de los perdidos",
        "perdidos": "cañon de los perdidos",
        "cañón": "cañon de los perdidos",
        "pisco": "plaza de armas de pisco",
        "chincha": "plaza de armas de chincha",
        "marcona": "playa hermosa de marcona",
        "chaco": "playa el chaco",
        "playa roja": "playa roja",
        "playa la mina": "playa la mina",
        "plaza de armas de ica": "plaza de armas de ica",
        "plaza de armas": "plaza de armas de ica",
        "cerro blanco": "cerro blanco",
        "subtanjalla": "subtanjalla",
        "sotelo": "subtanjalla",
        "tres generaciones": "subtanjalla",
        "ocucaje": "ocucaje",
    }
    
    for palabra_clave, nombre_destino in mapeo_actividades.items():
        if palabra_clave in clave:
            return DESTINOS_ICA[nombre_destino]
    
    # 4. Si nada coincide
    raise DestinoNoEncontradoException(destino)


@dataclass(frozen=True)
class Ubicacion:
    clave: str
    nombre: str
    latitud: float
    longitud: float
    atractivo_id: UUID | None = None


def _vigencia() -> timedelta:
    return timedelta(hours=configuracion.CLIMA_VIGENCIA_HORAS)


def ubicacion_region() -> Ubicacion:
    return Ubicacion(
        clave="region",
        nombre="Ica",
        latitud=configuracion.CLIMA_LATITUD_REGION,
        longitud=configuracion.CLIMA_LONGITUD_REGION,
    )


def ubicacion_de_atractivo(atractivo: Attraction) -> Ubicacion:
    return Ubicacion(
        clave=str(atractivo.id),
        nombre=atractivo.name,
        latitud=atractivo.latitude,
        longitud=atractivo.longitude,
        atractivo_id=atractivo.id,
    )


async def resolver_ubicacion(
    db: AsyncSession, *, atractivo_id: UUID | None = None, destino: str | None = None
) -> Ubicacion:
    if atractivo_id is not None:
        resultado = await db.execute(
            select(Attraction).where(Attraction.id == atractivo_id, Attraction.is_active.is_(True))
        )
        atractivo = resultado.scalar_one_or_none()
        if atractivo is None:
            raise AtractivoSinClimaException()
        return ubicacion_de_atractivo(atractivo)
    if destino:
        try:
            latitud, longitud = resolver_coordenadas_destino(destino)
            return Ubicacion(
                clave=f"destino:{normalizar_nombre_destino(destino)}",
                nombre=destino,
                latitud=latitud,
                longitud=longitud,
            )
        except DestinoNoEncontradoException:
            resultado = await db.execute(
                select(Attraction).where(
                    (Attraction.district.ilike(f"%{destino}%")) | (Attraction.name.ilike(f"%{destino}%")),
                    Attraction.is_active.is_(True),
                ).limit(1)
            )
            atractivo = resultado.scalar_one_or_none()
            if atractivo is not None:
                return ubicacion_de_atractivo(atractivo)
            raise
    return ubicacion_region()


def _clave_cache(prefijo: str, ubicacion: Ubicacion) -> str:
    return f"weather:{prefijo}:{ubicacion.clave}"


async def _ultimo_snapshot_vigente(
    db: AsyncSession, ubicacion: Ubicacion
) -> WeatherSnapshot | None:
    limite = datetime.now(tz=timezone.utc) - _vigencia()
    consulta = select(WeatherSnapshot).where(WeatherSnapshot.creado_en >= limite)
    if ubicacion.atractivo_id is not None:
        consulta = consulta.where(WeatherSnapshot.atractivo_id == ubicacion.atractivo_id)
    else:
        consulta = consulta.where(
            WeatherSnapshot.atractivo_id.is_(None), WeatherSnapshot.destino == ubicacion.nombre
        )
    resultado = await db.execute(consulta.order_by(WeatherSnapshot.creado_en.desc()).limit(1))
    return resultado.scalar_one_or_none()


def _normalizar_descripcion_clima(descripcion: str) -> str:
    """Ajusta términos poco naturales del proveedor meteorológico (p. ej. 'Muy nuboso' -> 'Muy nubloso')."""
    if not descripcion:
        return descripcion
    import re
    return re.sub(r"(?i)muy\s+nuboso", "Muy nubloso", descripcion)


def _a_respuesta(snapshot: WeatherSnapshot, *, en_cache: bool) -> ClimaActualResponse:
    respuesta = ClimaActualResponse.model_validate(snapshot)
    return respuesta.model_copy(
        update={
            "is_cached": en_cache,
            "descripcion_clima": _normalizar_descripcion_clima(respuesta.descripcion_clima),
        }
    )


async def _guardar_en_redis(ubicacion: Ubicacion, respuesta: ClimaActualResponse) -> None:
    await cache_guardar_json(
        _clave_cache("current", ubicacion),
        respuesta.model_dump(mode="json"),
        int(_vigencia().total_seconds()),
    )


async def get_fresh_snapshot(
    db: AsyncSession,
    ubicacion: Ubicacion,
    *,
    forzar_refresco: bool = False,
    agregador: AgregadorClima | None = None,
) -> ClimaActualResponse:
    if not forzar_refresco:
        en_redis = await cache_obtener_json(_clave_cache("current", ubicacion))
        if en_redis is not None:
            try:
                resp_cache = ClimaActualResponse(**{**en_redis, "is_cached": True})
                return resp_cache.model_copy(
                    update={
                        "descripcion_clima": _normalizar_descripcion_clima(resp_cache.descripcion_clima)
                    }
                )
            except ValueError:
                logger.warning("Entrada de caché inválida para %s; se ignora.", ubicacion.clave)

        snapshot = await _ultimo_snapshot_vigente(db, ubicacion)
        if snapshot is not None:
            respuesta = _a_respuesta(snapshot, en_cache=True)
            await _guardar_en_redis(ubicacion, respuesta)
            registrar_log_clima(
                destino=ubicacion.nombre,
                origen="cache_redis",
                temperatura=respuesta.temperatura_actual,
                sensacion=respuesta.sensacion_termica,
                viento=respuesta.velocidad_viento,
                uv=respuesta.indice_uv,
                condicion=respuesta.descripcion_clima,
                alertas_activas=0,
            )
            return respuesta

    if not forzar_refresco:
        clave_lock = f"weather:lock:{ubicacion.clave}"
        from src.redis_client import obtener_cliente_redis
        cliente_redis = await obtener_cliente_redis()
        lock_obtenido = False
        if cliente_redis:
            try:
                lock_obtenido = bool(await cliente_redis.set(clave_lock, "1", nx=True, ex=15))
                if not lock_obtenido:
                    for _ in range(10):
                        await asyncio.sleep(0.2)
                        en_redis = await cache_obtener_json(_clave_cache("current", ubicacion))
                        if en_redis:
                            return ClimaActualResponse(**{**en_redis, "is_cached": True})
            except Exception as e:
                logger.warning("Error en lock redis anti-stampede: %s", e)

    agregador = agregador or agregador_clima
    try:
        clima = await agregador.obtener_consenso(ubicacion.latitud, ubicacion.longitud)
    except TodosLosProveedoresFallaronException as exc:
        raise DatosClimaDesactualizadosException() from exc

    snapshot = WeatherSnapshot(
        destino=ubicacion.nombre, atractivo_id=ubicacion.atractivo_id, **clima.model_dump()
    )
    db.add(snapshot)
    await db.commit()
    await db.refresh(snapshot)
    respuesta = _a_respuesta(snapshot, en_cache=False)
    await _guardar_en_redis(ubicacion, respuesta)
    registrar_log_clima(
        destino=ubicacion.nombre,
        origen="api_open_meteo",
        temperatura=respuesta.temperatura_actual,
        sensacion=respuesta.sensacion_termica,
        viento=respuesta.velocidad_viento,
        uv=respuesta.indice_uv,
        condicion=respuesta.descripcion_clima,
        alertas_activas=0,
    )
    return respuesta


async def obtener_clima_actual(
    db: AsyncSession,
    *,
    atractivo_id: UUID | None = None,
    destino: str | None = None,
    forzar_refresco: bool = False,
) -> ClimaActualResponse:
    ubicacion = await resolver_ubicacion(db, atractivo_id=atractivo_id, destino=destino)
    return await get_fresh_snapshot(db, ubicacion, forzar_refresco=forzar_refresco)


TTL_PRONOSTICO_SEGUNDOS = 3 * 60 * 60


async def obtener_pronostico(
    db: AsyncSession,
    *,
    atractivo_id: UUID | None = None,
    destino: str | None = None,
    dias: int = 3,
) -> PronosticoResponse:
    ubicacion = await resolver_ubicacion(db, atractivo_id=atractivo_id, destino=destino)
    clave = _clave_cache("forecast", ubicacion)
    en_redis = await cache_obtener_json(clave)
    if en_redis is not None:
        completo = PronosticoResponse(**en_redis)
    else:
        datos = await provider.obtener_clima(ubicacion.latitud, ubicacion.longitud)
        completo = PronosticoResponse(
            destino=ubicacion.nombre,
            atractivo_id=ubicacion.atractivo_id,
            horas=[vars(h) for h in datos.horas],
            dias=[vars(d) for d in datos.dias],
        )
        await cache_guardar_json(clave, completo.model_dump(mode="json"), TTL_PRONOSTICO_SEGUNDOS)
    return completo.model_copy(update={"dias": completo.dias[:dias]})


async def _atractivos_activos(db: AsyncSession) -> list[Attraction]:
    resultado = await db.execute(
        select(Attraction).where(Attraction.is_active.is_(True)).options(selectinload(Attraction.categories))
    )
    return list(resultado.scalars().unique().all())


def _recomendar(
    atractivo: Attraction, clima: ClimaActualResponse, preferencias: list[str] | None = None
) -> scoring.ResultadoRecomendacion:
    return scoring.generar_recomendacion(
        nombre_atractivo=atractivo.name,
        slugs_categorias=[c.slug for c in atractivo.categories],
        temperatura=clima.temperatura_actual,
        uv=clima.indice_uv,
        viento=clima.velocidad_viento,
        precipitacion=clima.probabilidad_precipitacion / 100.0 * 3.0,
        preferencias_usuario=preferencias,
    )


def _a_recomendacion_response(
    atractivo: Attraction, resultado: scoring.ResultadoRecomendacion, texto: str | None = None, consejos: list[str] | None = None
) -> RecomendacionResponse:
    return RecomendacionResponse(
        atractivo_id=atractivo.id,
        atractivo_nombre=atractivo.name,
        score=resultado.score,
        nivel=resultado.nivel,
        recommendation_text=texto or resultado.texto,
        consejos=consejos or resultado.consejos,
        generated_at=datetime.now(tz=timezone.utc),
    )


def _ajuste_horario_ica(
    *,
    nombre_atractivo: str,
    codigo_perfil: str,
    hora_lima: int,
    uv: float,
) -> float:
    """Ajuste suave (-0.12 a +0.06) según la hora real de Ica (UTC-5) para diversificar
    el destino principal de acuerdo al momento del día y evitar que siempre gane el mismo."""
    if 6 <= hora_lima < 11:
        # Mañana: favorece marina/Paracas, arqueología y naturaleza
        if codigo_perfil in {"naturaleza_marina", "arqueologia_misterio"}:
            return 0.06
        if codigo_perfil == "cultura_historia":
            return 0.03
        return 0.0
    if 11 <= hora_lima < 15:
        # Mediodía (sol fuerte / UV alto): favorece bodegas techadas, enoturismo y cultura
        if codigo_perfil in {"enoturismo_gastronomia", "cultura_historia"}:
            return 0.06
        if uv >= 9 and codigo_perfil in {"aventura_desierto", "naturaleza_marina"}:
            return -0.06
        return 0.0
    if 15 <= hora_lima < 19:
        # Tarde: ideal para dunas, oasis, cañones y atardeceres
        if codigo_perfil in {"aventura_desierto", "enoturismo_gastronomia"}:
            return 0.05
        if codigo_perfil == "arqueologia_misterio":
            return 0.02
        return 0.0
    # Noche (19:00 - 05:59): penaliza destinos estrictamente diurnos, favorece urbano/cultura/oasis
    if _es_solo_diurno(nombre_atractivo, codigo_perfil):
        return -0.18
    if codigo_perfil in {"cultura_historia", "enoturismo_gastronomia"}:
        return 0.05
    return 0.0


async def listar_recomendaciones(
    db: AsyncSession, preferencias_usuario: list[str] | None = None
) -> list[RecomendacionResponse]:
    import hashlib

    ahora_lima = datetime.now(tz=timezone(timedelta(hours=-5)))
    hora_lima = ahora_lima.hour
    semilla_dia_franja = f"{ahora_lima.strftime('%Y-%m-%d')}:{hora_lima // 3}"

    recomendaciones_con_orden: list[tuple[float, str, RecomendacionResponse]] = []
    for atractivo in await _atractivos_activos(db):
        clima = await get_fresh_snapshot(db, ubicacion_de_atractivo(atractivo))
        slugs = [c.slug for c in atractivo.categories]
        perfil_pertur = rules.seleccionar_perfil(slugs, atractivo.name)
        estrategia = RecommendationStrategyFactory.obtener_estrategia(
            preferencias_turista=preferencias_usuario,
            categoria_principal=slugs[0] if slugs else "general",
        )
        resultado = _recomendar(atractivo, clima, preferencias=preferencias_usuario)
        afinidad = estrategia.calcular_afinidad(preferencias_usuario, slugs)
        ajuste_clima = estrategia.calcular_ajuste_climatico(
            clima.temperatura_actual, clima.velocidad_viento, clima.indice_uv
        )
        ajuste_hora = _ajuste_horario_ica(
            nombre_atractivo=atractivo.name,
            codigo_perfil=perfil_pertur.codigo_categoria,
            hora_lima=hora_lima,
            uv=clima.indice_uv,
        )
        score_combinado = max(
            0.0,
            min(1.0, (resultado.score * 0.8 + afinidad) * ajuste_clima + ajuste_hora),
        )

        alertas = rules.evaluar_alertas(
            temperatura=clima.temperatura_actual,
            uv=clima.indice_uv,
            viento=clima.velocidad_viento,
            precipitacion=clima.probabilidad_precipitacion / 100.0 * 3.0,
            temperatura_arena=clima.temperatura_suelo_arena,
            zona=atractivo.name,
        )
        hay_peligro = any(a.severity == "high" for a in alertas)
        score_evaluado = min(score_combinado, 0.30) if hay_peligro else score_combinado
        nivel_evaluado = "no_recomendado" if hay_peligro else rules.nivel_desde_puntaje(score_evaluado)
        res_eval = scoring.ResultadoRecomendacion(
            score=round(score_evaluado, 2),
            nivel=nivel_evaluado,
            texto=f"Condiciones de riesgo en {atractivo.name}." if hay_peligro else resultado.texto,
            factores=resultado.factores,
            consejos=resultado.consejos,
            perfil=resultado.perfil,
            afinidad_preferencia=afinidad,
        )
        # Desempate determinista por fecha + franja de 3h para que destinos igualmente
        # óptimos roten de forma justa y no gane siempre el primer registro de la BD.
        clave_desempate = hashlib.sha256(
            f"{semilla_dia_franja}|{atractivo.name}".encode("utf-8")
        ).hexdigest()[:8]
        recomendaciones_con_orden.append(
            (res_eval.score, clave_desempate, _a_recomendacion_response(atractivo, res_eval))
        )
    recomendaciones_con_orden.sort(key=lambda item: (item[0], item[1]), reverse=True)
    return [item[2] for item in recomendaciones_con_orden]


async def _persistir_ai_recommendation(
    db: AsyncSession,
    atractivo_id: UUID,
    atractivo_nombre: str,
    texto: str,
    score: float,
    nivel: str,
    fecha: datetime,
) -> None:
    """Guarda correctamente cada recomendación de la IA en la tabla ai_recommendation (Corrección N° 4)."""
    try:
        snapshot_id = (
            await db.execute(
                select(WeatherSnapshot.id)
                .where(
                    (WeatherSnapshot.atractivo_id == atractivo_id)
                    | (WeatherSnapshot.destino == atractivo_nombre)
                )
                .order_by(WeatherSnapshot.creado_en.desc())
                .limit(1)
            )
        ).scalar_one_or_none()

        if snapshot_id is None:
            snapshot_id = (
                await db.execute(
                    select(WeatherSnapshot.id)
                    .order_by(WeatherSnapshot.creado_en.desc())
                    .limit(1)
                )
            ).scalar_one_or_none()

        if snapshot_id is not None:
            db.add(
                AIRecommendation(
                    atractivo_id=atractivo_id,
                    weather_snapshot_id=snapshot_id,
                    recommendation_text=texto,
                    score=score,
                    nivel=nivel,
                    generated_at=fecha,
                )
            )
            await db.commit()
    except Exception as exc:
        logger.warning('No se pudo persistir ai_recommendation para %s: %s', atractivo_nombre, exc)


CACHE_REC_DIA_TTL_SEGUNDOS = 3600  # 1 hora
_CACHE_REC_DIA_MEMORIA: dict[str, dict] = {}


def _clave_cache_rec_dia(
    *,
    idioma: str,
    preferencias_usuario: list[str] | None,
    estilo: str | None,
    presupuesto: str | None,
    compania: str | None,
) -> str:
    import hashlib

    prefs_norm = ",".join(sorted(p.strip().lower() for p in (preferencias_usuario or []) if p))
    raw = f"{idioma}|{prefs_norm}|{(estilo or '').lower()}|{(presupuesto or '').lower()}|{(compania or '').lower()}"
    digest = hashlib.sha256(raw.encode("utf-8")).hexdigest()[:16]
    return f"weather:rec_dia_v3:{digest}"


def _objetos_para_bloque(codigo_perfil: str, franja: str, clima: ClimaActualResponse, idioma: str) -> list[str]:
    en = (idioma or "es").strip().lower().startswith("en")
    if en:
        if franja == "manana":
            base = ["SPF 50+ sunscreen", "Sunglasses", "1L water bottle"]
        elif franja == "tarde":
            base = ["Sun hat or cap", "Sunglasses", "Fresh breathable clothes"]
        else:
            base = ["Light jacket", "Charged phone", "Comfortable walking shoes"]
        if codigo_perfil == "aventura_desierto":
            base.append("Closed shoes for sand")
        elif codigo_perfil == "naturaleza_marina" or clima.velocidad_viento >= 25:
            base.append("Windbreaker")
        elif codigo_perfil == "enoturismo_gastronomia":
            base.append("ID & camera")
        return base[:4]

    if franja == "manana":
        base = ["Bloqueador SPF 50+", "Lentes de sol", "Botella de agua (1 L)"]
    elif franja == "tarde":
        base = ["Gorra o sombrero", "Lentes de sol", "Ropa ligera y fresca"]
    else:
        base = ["Abrigo o casaca ligera", "Calzado cómodo", "Celular cargado"]

    if codigo_perfil == "aventura_desierto":
        base.append("Zapatillas cerradas para arena")
    elif codigo_perfil == "naturaleza_marina" or clima.velocidad_viento >= 25:
        base.append("Cortavientos")
    elif codigo_perfil == "enoturismo_gastronomia":
        base.append("DNI y cámara")
    return base[:4]


def _es_solo_diurno(nombre_atractivo: str, codigo_perfil: str) -> bool:
    """Destinos marinos, playas y cañón remoto no son viables ni seguros de noche."""
    n = nombre_atractivo.lower()
    if codigo_perfil == "naturaleza_marina":
        return True
    return any(
        k in n
        for k in ("ballestas", "paracas", "playa", "cañón", "canon", "marcona", "reserva")
    )


def _es_preferible_manana(nombre_atractivo: str, codigo_perfil: str) -> bool:
    n = nombre_atractivo.lower()
    return codigo_perfil in {"naturaleza_marina", "arqueologia_misterio"} or any(
        k in n for k in ("ballestas", "cañón", "canon", "reserva", "nazca")
    )


def _construir_plan_del_dia(
    ranking: list[RecomendacionResponse],
    atractivos_por_id: dict[UUID, Attraction],
    clima: ClimaActualResponse,
    idioma: str,
) -> list[BloquePlanDia]:
    """Arma un itinerario real de 3 paradas distintas (Mañana, Tarde y Noche)
    cruzando el ranking PERTUR + clima actual y respetando restricciones horarias reales."""
    en = (idioma or "es").strip().lower().startswith("en")
    franjas_cfg = [
        (
            "manana",
            "Morning" if en else "Mañana",
            "08:30 - 12:00",
            {"naturaleza_marina", "arqueologia_misterio", "aventura_desierto"},
        ),
        (
            "tarde",
            "Afternoon" if en else "Tarde",
            "14:00 - 17:30",
            {"aventura_desierto", "enoturismo_gastronomia", "cultura_mistica"},
        ),
        (
            "noche",
            "Evening" if en else "Noche",
            "18:30 - 21:00",
            {"cultura_mistica", "enoturismo_gastronomia", "aventura_desierto"},
        ),
    ]

    usados: set[UUID] = set()
    bloques: list[BloquePlanDia] = []

    for franja, titulo_franja, horario, perfiles_pref in franjas_cfg:
        elegido_rec: RecomendacionResponse | None = None
        elegido_atr: Attraction | None = None
        elegido_perfil = None

        def _permitido_en_franja(atr: Attraction, perfil: rules.PerfilActividad) -> bool:
            if franja == "noche" and _es_solo_diurno(atr.name, perfil.codigo_categoria):
                return False
            if franja == "tarde" and "ballestas" in atr.name.lower():
                return False
            return True

        # 1. Preferir un atractivo no usado cuyo perfil PERTUR calce con la franja
        for rec in ranking:
            if rec.atractivo_id in usados:
                continue
            atr = atractivos_por_id.get(rec.atractivo_id)
            if atr is None:
                continue
            perfil = rules.seleccionar_perfil([c.slug for c in atr.categories], atr.name)
            if not _permitido_en_franja(atr, perfil):
                continue
            if franja == "manana" and _es_preferible_manana(atr.name, perfil.codigo_categoria):
                elegido_rec, elegido_atr, elegido_perfil = rec, atr, perfil
                break
            if perfil.codigo_categoria in perfiles_pref and elegido_rec is None:
                elegido_rec, elegido_atr, elegido_perfil = rec, atr, perfil
                if franja != "manana":
                    break

        # 2. Fallback: cualquier atractivo permitido en esa franja
        if elegido_rec is None:
            for rec in ranking:
                if rec.atractivo_id in usados:
                    continue
                atr = atractivos_por_id.get(rec.atractivo_id)
                if atr is None:
                    continue
                perfil = rules.seleccionar_perfil([c.slug for c in atr.categories], atr.name)
                if not _permitido_en_franja(atr, perfil):
                    continue
                elegido_rec, elegido_atr, elegido_perfil = rec, atr, perfil
                break

        # 3. Último recurso si hubiera < 3 atractivos en BD de pruebas
        if elegido_rec is None:
            for rec in ranking:
                if rec.atractivo_id in usados:
                    continue
                atr = atractivos_por_id.get(rec.atractivo_id)
                if atr is None:
                    continue
                elegido_rec = rec
                elegido_atr = atr
                elegido_perfil = rules.seleccionar_perfil([c.slug for c in atr.categories], atr.name)
                break

        if elegido_rec is None or elegido_atr is None or elegido_perfil is None:
            break

        usados.add(elegido_rec.atractivo_id)
        if en:
            motivo = (
                f"Ideal {titulo_franja.lower()} stop ({elegido_perfil.nombre}) with "
                f"{clima.temperatura_actual:.0f} °C and {clima.velocidad_viento:.0f} km/h wind."
            )
        else:
            if franja == "manana":
                motivo = (
                    f"Aprovecha la menor radiación solar y el viento moderado ({clima.velocidad_viento:.0f} km/h) "
                    f"para disfrutar {elegido_atr.name} en el perfil {elegido_perfil.nombre}."
                )
            elif franja == "tarde":
                motivo = (
                    f"Excelente opción para la tarde ({clima.temperatura_actual:.0f} °C) dentro de "
                    f"{elegido_perfil.nombre}, evitando el pico más duro del mediodía."
                )
            else:
                motivo = (
                    f"Cierre ideal al caer la tarde en {elegido_atr.name}, con ambiente fresco "
                    f"y menor radiación UV para recorrer con tranquilidad."
                )

        bloques.append(
            BloquePlanDia(
                franja=franja,
                titulo_franja=titulo_franja,
                horario_sugerido=horario,
                atractivo_id=elegido_atr.id,
                atractivo_nombre=elegido_atr.name,
                categoria=elegido_perfil.nombre,
                latitud=float(elegido_atr.latitude),
                longitud=float(elegido_atr.longitude),
                score=round(elegido_rec.score, 2),
                motivo=motivo,
                objetos_recomendados=_objetos_para_bloque(
                    elegido_perfil.codigo_categoria, franja, clima, idioma
                ),
            )
        )

    return bloques


async def reevaluar_plan_guardado(
    db: AsyncSession,
    req: ReevaluacionPlanRequest,
) -> ReevaluacionPlanResponse:
    """Re-evalúa un plan guardado comparando su narrativa/clima anterior contra el clima
    en vivo de Ica y propone alternativas seguras del catálogo PERTUR si algo cambió."""
    from src.modules.ai_engine.prompts.prompt_reevaluacion_plan import (
        generar_prompt_reevaluacion_plan,
    )
    from src.modules.ai_engine.recommender import _obtener_motor_gemini

    idioma = (req.idioma or "es").strip().lower()
    en = idioma.startswith("en")
    atractivos_activos = await _atractivos_activos(db)
    atractivos_por_id = {str(a.id): a for a in atractivos_activos}
    atractivos_por_nombre = {a.name.lower(): a for a in atractivos_activos}

    clima_region = await obtener_clima_actual(db)
    ranking = await listar_recomendaciones(db)
    ranking_por_id = {str(r.atractivo_id): r for r in ranking}

    alertas_objs = await listar_alertas_activas(db, excluir_leidas=False)
    alertas_texto = [f"{a.zone}: {a.message}" for a in alertas_objs[:5]]

    # 1. Detectar si el clima EMPEORÓ hacia condiciones críticas respecto al plan guardado.
    # Si el clima mejoró (p. ej. bajó de 32°C a 24°C), NO se marca como cambio riesgoso.
    hubo_cambio = False
    motivos_cambio: list[str] = []
    t_act = clima_region.temperatura_actual
    v_act = clima_region.velocidad_viento
    if req.clima_anterior:
        t_prev = req.clima_anterior.get("temperatura")
        v_prev = req.clima_anterior.get("viento")
        if t_prev is not None:
            t_prev_f = float(t_prev)
            empeoro_calor = t_act >= 34.0 or (t_act >= 31.0 and (t_act - t_prev_f) >= 5.0)
            empeoro_frio = t_act <= 13.0 and (t_prev_f - t_act) >= 4.0
            if empeoro_calor or empeoro_frio:
                hubo_cambio = True
                motivos_cambio.append(
                    f"temperatura crítica ({t_prev_f:.0f}°C → {t_act:.0f}°C)"
                )
        if v_prev is not None:
            v_prev_f = float(v_prev)
            if v_act >= 30.0 or (v_act - v_prev_f) >= 12.0:
                hubo_cambio = True
                motivos_cambio.append(
                    f"aumento de viento ({v_prev_f:.0f} → {v_act:.0f} km/h)"
                )
    if clima_region.indice_uv >= 11 or v_act >= 35 or t_act >= 34.0 or any(
        a.severity == "high" for a in alertas_objs
    ):
        hubo_cambio = True
        motivos_cambio.append("alerta o condición climática crítica activa")

    nombres_en_plan = {p.atractivo_nombre.lower() for p in req.paradas}
    paradas_evaluadas: list[EstadoParadaEvaluada] = []
    paradas_prompt: list[dict] = []
    alternativas_usadas: set[str] = set()

    for idx, parada in enumerate(req.paradas):
        atr = (
            atractivos_por_id.get(parada.atractivo_id or "")
            or atractivos_por_nombre.get(parada.atractivo_nombre.lower())
        )
        if atr is None:
            for cand in atractivos_activos:
                if parada.atractivo_nombre.lower() in cand.name.lower() or cand.name.lower() in parada.atractivo_nombre.lower():
                    atr = cand
                    break

        franja = parada.franja.lower() if parada.franja else ("manana" if idx == 0 else ("tarde" if idx == 1 else "noche"))
        if atr is not None:
            perfil = rules.seleccionar_perfil([c.slug for c in atr.categories], atr.name)
            rec_actual = ranking_por_id.get(str(atr.id))
            score_actual = rec_actual.score if rec_actual else 0.75
            inviable_por_horario = (
                ("noche" in franja or "evening" in parada.horario_sugerido.lower() or "18:30" in parada.horario_sugerido)
                and _es_solo_diurno(atr.name, perfil.codigo_categoria)
            )
            riesgo_clima = score_actual < 0.50 or (
                perfil.codigo_categoria in {"naturaleza_marina", "aventura_desierto"}
                and clima_region.velocidad_viento >= 35
            )
            precaucion = (
                not riesgo_clima
                and not inviable_por_horario
                and (score_actual < 0.75 or clima_region.indice_uv >= 10)
            )
        else:
            perfil = rules._PERFIL_GENERAL
            score_actual = 0.75
            inviable_por_horario = False
            riesgo_clima = False
            precaucion = clima_region.indice_uv >= 10

        alternativa: AlternativaParada | None = None
        if riesgo_clima or inviable_por_horario:
            estado = "reemplazar"
            # Buscar mejor alternativa segura que no esté ya en el plan
            es_noche = (
                "noche" in franja
                or "evening" in parada.horario_sugerido.lower()
                or "18:30" in parada.horario_sugerido
            )
            for umbral_score in (0.65, 0.0):
                if alternativa is not None:
                    break
                for r in ranking:
                    cand_atr = atractivos_por_id.get(str(r.atractivo_id))
                    if cand_atr is None:
                        continue
                    if cand_atr.name.lower() in nombres_en_plan or str(cand_atr.id) in alternativas_usadas:
                        continue
                    cand_perfil = rules.seleccionar_perfil([c.slug for c in cand_atr.categories], cand_atr.name)
                    if es_noche and _es_solo_diurno(cand_atr.name, cand_perfil.codigo_categoria):
                        continue
                    if r.score >= umbral_score:
                        alternativas_usadas.add(str(cand_atr.id))
                        alternativa = AlternativaParada(
                            atractivo_id=cand_atr.id,
                            atractivo_nombre=cand_atr.name,
                            categoria=cand_perfil.nombre,
                            latitud=float(cand_atr.latitude),
                            longitud=float(cand_atr.longitude),
                            motivo=(
                                f"Safer option ({cand_perfil.nombre}) under current weather and schedule."
                                if en
                                else f"Alternativa más segura ({cand_perfil.nombre}) para el clima y horario actual."
                            ),
                        )
                        break

            if inviable_por_horario:
                motivo_parada = (
                    f"{parada.atractivo_nombre} is not recommended in the evening/night slot."
                    if en
                    else f"{parada.atractivo_nombre} no es recomendable en horario nocturno; conviene reemplazarla."
                )
            else:
                motivo_parada = (
                    f"Weather conditions shifted for {parada.atractivo_nombre} ({clima_region.velocidad_viento:.0f} km/h wind)."
                    if en
                    else f"Las condiciones climáticas cambiaron para {parada.atractivo_nombre} (viento {clima_region.velocidad_viento:.0f} km/h)."
                )
        elif precaucion:
            estado = "precaucion"
            motivo_parada = (
                f"Viable with extra sun/wind protection ({clima_region.temperatura_actual:.0f} °C, UV {clima_region.indice_uv:.0f})."
                if en
                else f"Sigue siendo viable con precaución extra ({clima_region.temperatura_actual:.0f} °C, UV {clima_region.indice_uv:.0f})."
            )
        else:
            estado = "optimo"
            motivo_parada = (
                f"Still optimal right now ({clima_region.temperatura_actual:.0f} °C, {clima_region.velocidad_viento:.0f} km/h wind)."
                if en
                else f"Se mantiene en condiciones óptimas ({clima_region.temperatura_actual:.0f} °C, viento {clima_region.velocidad_viento:.0f} km/h)."
            )

        paradas_evaluadas.append(
            EstadoParadaEvaluada(
                franja=franja,
                horario_sugerido=parada.horario_sugerido,
                atractivo_nombre=parada.atractivo_nombre,
                estado=estado,
                score_actual=round(score_actual, 2),
                motivo=motivo_parada,
                objetos_actualizados=_objetos_para_bloque(
                    perfil.codigo_categoria, franja, clima_region, idioma
                ),
                alternativa_sugerida=alternativa,
            )
        )
        paradas_prompt.append(
            {
                "franja": franja,
                "horario_sugerido": parada.horario_sugerido,
                "atractivo_nombre": parada.atractivo_nombre,
                "estado": estado,
                "alternativa_nombre": alternativa.atractivo_nombre if alternativa else "",
            }
        )

    hay_reemplazo = any(p.estado == "reemplazar" for p in paradas_evaluadas)
    hay_precaucion = any(p.estado == "precaucion" for p in paradas_evaluadas)
    estado_general = "riesgo" if hay_reemplazo else ("ajustar" if (hay_precaucion or hubo_cambio) else "optimo")

    clima_actual_dict = {
        "temperatura": round(clima_region.temperatura_actual, 1),
        "viento": round(clima_region.velocidad_viento, 1),
        "uv": round(clima_region.indice_uv, 1),
        "humedad": round(clima_region.humedad, 1),
        "descripcion": clima_region.descripcion_clima,
    }

    # 2. Invocar al nuevo prompt dedicado de Gemini para narrativa comparativa
    alternativas_nombres = [a.name for a in atractivos_activos if a.name.lower() not in nombres_en_plan][:8]
    prompt_xml = generar_prompt_reevaluacion_plan(
        nombre_plan=req.nombre_plan,
        recomendacion_anterior=req.recomendacion_anterior,
        paradas_resumen=paradas_prompt,
        clima_anterior=req.clima_anterior,
        clima_actual=clima_actual_dict,
        alertas_activas=alertas_texto,
        alternativas_disponibles=alternativas_nombres,
        idioma=idioma,
    )

    motor = _obtener_motor_gemini()
    narrativa_ia = await motor.reevaluar_plan_estructurado(prompt_xml, idioma=idioma)

    if narrativa_ia is not None:
        resumen_cambio = narrativa_ia.resumen_cambio
        narrativa_actualizada = narrativa_ia.narrativa_actualizada
        fuente_motor = "gemini"
    else:
        fuente_motor = "fallback"
        if en:
            if hay_reemplazo:
                resumen_cambio = "Adjustments suggested based on current weather or schedule."
                narrativa_actualizada = (
                    f"Compared to your saved plan '{req.nombre_plan}', current conditions in Ica "
                    f"({clima_region.temperatura_actual:.0f} °C, wind {clima_region.velocidad_viento:.0f} km/h, UV {clima_region.indice_uv:.0f}) "
                    "recommend replacing the flagged stop with the safer alternative suggested below."
                )
            else:
                resumen_cambio = "Your saved plan remains favorable under current Ica weather."
                narrativa_actualizada = (
                    f"Your saved recommendation for '{req.nombre_plan}' is still valid today "
                    f"({clima_region.temperatura_actual:.0f} °C, wind {clima_region.velocidad_viento:.0f} km/h, {clima_region.descripcion_clima}). "
                    "You can head straight to the map and start GPS navigation."
                )
        else:
            if hay_reemplazo:
                resumen_cambio = "Conviene ajustar al menos una parada según el clima u horario actual."
                narrativa_actualizada = (
                    f"Revisando tu plan '{req.nombre_plan}' frente a la recomendación anterior, "
                    f"el clima actual en Ica ({clima_region.temperatura_actual:.0f} °C, viento {clima_region.velocidad_viento:.0f} km/h, UV {clima_region.indice_uv:.0f}) "
                    "sugiere aplicar la alternativa más segura marcada abajo antes de iniciar tu ruta GPS."
                )
            elif hubo_cambio:
                detalle = ", ".join(motivos_cambio) if motivos_cambio else "el clima actual"
                resumen_cambio = f"Se detectaron variaciones en {detalle}; tu plan sigue viable con precauciones."
                narrativa_actualizada = (
                    f"Tu recomendación anterior para '{req.nombre_plan}' se mantiene vigente, pero considera "
                    f"las condiciones actuales ({clima_region.temperatura_actual:.0f} °C, viento {clima_region.velocidad_viento:.0f} km/h, {clima_region.descripcion_clima}) "
                    "y revisa la lista actualizada de qué llevar en cada parada."
                )
            else:
                resumen_cambio = "El clima se mantiene estable: tu plan guardado sigue en condiciones óptimas."
                narrativa_actualizada = (
                    f"La recomendación anterior de '{req.nombre_plan}' continúa completamente vigente con el clima actual "
                    f"({clima_region.temperatura_actual:.0f} °C, viento {clima_region.velocidad_viento:.0f} km/h, {clima_region.descripcion_clima}). "
                    "Puedes abrir el mapa e iniciar la navegación GPS con tranquilidad."
                )

    return ReevaluacionPlanResponse(
        estado_general=estado_general,
        hubo_cambio_climatico=hubo_cambio or hay_reemplazo,
        resumen_cambio=resumen_cambio,
        narrativa_actualizada=narrativa_actualizada,
        clima_actual_resumen=clima_actual_dict,
        paradas_evaluadas=paradas_evaluadas,
        fuente_motor=fuente_motor,
        generated_at=datetime.now(tz=timezone.utc),
    )


def _hubo_cambio_climatico_brusco(
    clima_base: dict,
    clima_actual: ClimaActualResponse,
) -> tuple[bool, str | None]:
    """Detecta cambios meteorológicos bruscos que ameritan regenerar la narrativa de Gemini
    antes de cumplir la ventana de ahorro de tokens de 1 hora.
    """
    temp_base = float(clima_base.get("temperatura", clima_actual.temperatura_actual))
    temp_actual = float(clima_actual.temperatura_actual)
    if abs(temp_actual - temp_base) >= 5.0 or (temp_base <= 26.0 and temp_actual > 30.0):
        return True, f"salto térmico brusco ({temp_base:.1f}°C -> {temp_actual:.1f}°C)"

    ola_base = clima_base.get("altura_ola")
    ola_actual = clima_actual.altura_ola_metros
    if ola_actual is not None:
        if ola_base is not None and (ola_actual - float(ola_base)) >= 0.5:
            return True, f"subida brusca de marea/oleaje ({float(ola_base):.2f}m -> {ola_actual:.2f}m)"
        if (ola_base is None or float(ola_base) < 1.8) and ola_actual >= 1.8:
            return True, f"oleaje elevado detectado ({ola_actual:.2f}m)"

    hum_base = float(clima_base.get("humedad", clima_actual.humedad))
    hum_actual = float(clima_actual.humedad)
    if abs(hum_actual - hum_base) >= 20.0:
        return True, f"cambio brusco de humedad ({hum_base:.0f}% -> {hum_actual:.0f}%)"

    viento_base = float(clima_base.get("viento", clima_actual.velocidad_viento))
    viento_actual = float(clima_actual.velocidad_viento)
    if abs(viento_actual - viento_base) >= 15.0:
        return True, f"cambio brusco de viento ({viento_base:.1f} -> {viento_actual:.1f} km/h)"

    return False, None


async def recomendacion_del_dia(
    db: AsyncSession,
    preferencias_usuario: list[str] | None = None,
    estilo: str | None = None,
    presupuesto: str | None = None,
    compania: str | None = None,
    idioma: str = "es",
) -> RecomendacionResponse | None:
    ranking = await listar_recomendaciones(db, preferencias_usuario=preferencias_usuario)
    if not ranking:
        return None
    mejor = ranking[0]
    atractivos_activos = await _atractivos_activos(db)
    atractivos_por_id = {a.id: a for a in atractivos_activos}
    atractivo = atractivos_por_id[mejor.atractivo_id]
    clima = await get_fresh_snapshot(db, ubicacion_de_atractivo(atractivo))

    # --- Caché inteligente de 1 hora (ahorro de tokens y narrativa estable) ---
    clave_cache = _clave_cache_rec_dia(
        idioma=idioma,
        preferencias_usuario=preferencias_usuario,
        estilo=estilo,
        presupuesto=presupuesto,
        compania=compania,
    )
    entrada_cache = await cache_obtener_json(clave_cache) or _CACHE_REC_DIA_MEMORIA.get(clave_cache)
    ahora_utc = datetime.now(tz=timezone.utc)

    if entrada_cache and isinstance(entrada_cache, dict):
        try:
            cached_at_str = entrada_cache.get("cached_at")
            cached_at = datetime.fromisoformat(cached_at_str) if cached_at_str else None
            clima_base = entrada_cache.get("clima_base") or {}
            mismo_atractivo = str(clima_base.get("atractivo_id")) == str(atractivo.id)
            dentro_de_hora = (
                cached_at is not None
                and (ahora_utc - cached_at).total_seconds() < CACHE_REC_DIA_TTL_SEGUNDOS
            )
            cambio_brusco, motivo_cambio = _hubo_cambio_climatico_brusco(clima_base, clima)
            if dentro_de_hora and mismo_atractivo and not cambio_brusco:
                logger.info(
                    "CACHE HIT recomendación del día (%s) — ahorro de tokens Gemini (<1h, sin cambio brusco).",
                    atractivo.name,
                )
                return RecomendacionResponse(**entrada_cache["respuesta"])
            if cambio_brusco:
                logger.info(
                    "Invalidando caché recomendación del día por %s en %s.",
                    motivo_cambio,
                    atractivo.name,
                )
        except Exception as exc:
            logger.debug("No se pudo reutilizar caché de recomendación del día: %s", exc)

    consulta_anterior = (
        select(AIRecommendation.recommendation_text)
        .where(AIRecommendation.atractivo_id == atractivo.id)
        .order_by(AIRecommendation.generated_at.desc())
        .limit(1)
    )
    rec_previa = (await db.execute(consulta_anterior)).scalar_one_or_none()
    top_alternativos = [r.atractivo_nombre for r in ranking if r.atractivo_id != atractivo.id][:2]

    horas_pronostico = []
    try:
        pronostico = await obtener_pronostico(db, atractivo_id=atractivo.id)
        horas_pronostico = pronostico.horas
    except Exception:
        pass

    respuesta, _ = await WeatherRecommendationFacade.generar_recomendacion_personalizada(
        atractivo=atractivo,
        clima=clima,
        preferencias_usuario=preferencias_usuario,
        estilo=estilo,
        presupuesto=presupuesto,
        compania=compania,
        idioma=idioma,
        narrativa_previa=rec_previa,
        atractivos_alternativos=top_alternativos,
        horas_pronostico=horas_pronostico,
    )

    plan_del_dia = _construir_plan_del_dia(
        ranking=ranking,
        atractivos_por_id=atractivos_por_id,
        clima=clima,
        idioma=idioma,
    )
    respuesta = respuesta.model_copy(update={"plan_del_dia": plan_del_dia})

    registrar_log_recomendacion(
        atractivo=atractivo.name,
        modo="planificacion_manana" if respuesta.es_planificacion_manana else "tiempo_real",
        score=respuesta.score,
        nivel=respuesta.nivel,
        temperatura=clima.temperatura_actual,
        uv=clima.indice_uv,
        viento=clima.velocidad_viento,
        condicion=clima.descripcion_clima,
        hora_sugerida=respuesta.hora_sugerida,
        justificacion_seguridad=respuesta.normativa_oficial,
        fuente_motor="gemini",
    )

    await _persistir_ai_recommendation(
        db=db,
        atractivo_id=atractivo.id,
        atractivo_nombre=atractivo.name,
        texto=respuesta.recommendation_text,
        score=respuesta.score,
        nivel=respuesta.nivel,
        fecha=respuesta.generated_at,
    )

    # Persistir caché 1h (Redis + respaldo en memoria) con snapshot climático base
    payload_cache = {
        "cached_at": ahora_utc.isoformat(),
        "clima_base": {
            "atractivo_id": str(atractivo.id),
            "temperatura": clima.temperatura_actual,
            "viento": clima.velocidad_viento,
            "humedad": clima.humedad,
            "altura_ola": clima.altura_ola_metros,
        },
        "respuesta": respuesta.model_dump(mode="json"),
    }
    _CACHE_REC_DIA_MEMORIA[clave_cache] = payload_cache
    await cache_guardar_json(clave_cache, payload_cache, ttl_segundos=CACHE_REC_DIA_TTL_SEGUNDOS)

    return respuesta


# ======================================================================
# Alertas: activas, marcadas como leídas e historial
# ======================================================================
async def listar_alertas_activas(
    db: AsyncSession, excluir_leidas: bool = True
) -> list[WeatherAlert]:
    """Alertas activas (`ends_at > now()`). Por defecto excluye las marcadas como leídas."""
    ahora = datetime.now(tz=timezone.utc)
    consulta = select(WeatherAlert).where(WeatherAlert.ends_at > ahora)
    if excluir_leidas:
        consulta = consulta.where(WeatherAlert.read.is_(False))
    resultado = await db.execute(consulta.order_by(WeatherAlert.starts_at.desc()))
    return list(resultado.scalars().all())


async def marcar_alerta_como_leida(
    db: AsyncSession, alerta_id: UUID, leida: bool
) -> WeatherAlert | None:
    """Marca o desmarca una alerta como leída. Devuelve la alerta o None si no existe."""
    resultado = await db.execute(select(WeatherAlert).where(WeatherAlert.id == alerta_id))
    alerta = resultado.scalar_one_or_none()
    if alerta is None:
        return None

    alerta.read = leida
    alerta.read_at = datetime.now(tz=timezone.utc) if leida else None
    await db.commit()
    await db.refresh(alerta)
    return alerta


async def listar_alertas_historial(
    db: AsyncSession, horas: int = 24
) -> list[WeatherAlert]:
    """Alertas leídas en las últimas `horas` (por defecto 24 h)."""
    hace_x_horas = datetime.now(tz=timezone.utc) - timedelta(hours=horas)
    resultado = await db.execute(
        select(WeatherAlert)
        .where(
            WeatherAlert.read.is_(True),
            WeatherAlert.read_at.is_not(None),
            WeatherAlert.read_at >= hace_x_horas,
        )
        .order_by(WeatherAlert.read_at.desc())
    )
    return list(resultado.scalars().all())


async def purgar_alertas_leidas_antiguas(
    db: AsyncSession, horas: int = 24
) -> int:
    """Elimina alertas leídas hace más de `horas`. Devuelve cuántas borró."""
    hace_x_horas = datetime.now(tz=timezone.utc) - timedelta(hours=horas)
    resultado = await db.execute(
        delete(WeatherAlert).where(
            WeatherAlert.read.is_(True),
            WeatherAlert.read_at.is_not(None),
            WeatherAlert.read_at < hace_x_horas,
        )
    )
    await db.commit()
    return resultado.rowcount or 0


async def regenerar_alertas_region(db: AsyncSession, clima: ClimaActualResponse) -> int:
    """Reemplaza las alertas activas de la región según el clima actual."""
    region = ubicacion_region().nombre
    await db.execute(delete(WeatherAlert).where(WeatherAlert.zone == region))
    ahora = datetime.now(tz=timezone.utc)
    detectadas = scoring.detectar_alertas(
        temperatura=clima.temperatura_actual,
        uv=clima.indice_uv,
        viento=clima.velocidad_viento,
        precipitacion=clima.probabilidad_precipitacion / 100.0 * 3.0,
    )
    for alerta in detectadas:
        db.add(
            WeatherAlert(
                zone=region,
                code=alerta.code,
                severity=SeveridadAlerta(alerta.severity),
                message=alerta.message,
                starts_at=ahora,
                ends_at=ahora + _vigencia(),
            )
        )
    await db.commit()
    return len(detectadas)


async def refrescar_todo(db: AsyncSession) -> dict[str, int]:
    """Tarea de Celery Beat: refresca clima, alertas y recomendaciones persistidas."""
    clima_region = await get_fresh_snapshot(db, ubicacion_region(), forzar_refresco=True)
    alertas = await regenerar_alertas_region(db, clima_region)

    generadas = 0
    for atractivo in await _atractivos_activos(db):
        clima = await get_fresh_snapshot(db, ubicacion_de_atractivo(atractivo), forzar_refresco=True)
        resultado = _recomendar(atractivo, clima)
        texto, _ = await ai_engine.redactar_con_gemini(
            nombre_atractivo=atractivo.name,
            resultado=resultado,
            temperatura=clima.temperatura_actual,
            uv=clima.indice_uv,
            viento=clima.velocidad_viento,
            condicion=clima.descripcion_clima,
        )
        snapshot_id = (
            await db.execute(
                select(WeatherSnapshot.id)
                .where(WeatherSnapshot.atractivo_id == atractivo.id)
                .order_by(WeatherSnapshot.creado_en.desc())
                .limit(1)
            )
        ).scalar_one()
        db.add(
            AIRecommendation(
                atractivo_id=atractivo.id,
                weather_snapshot_id=snapshot_id,
                recommendation_text=texto or resultado.texto,
                score=resultado.score,
                nivel=resultado.nivel,
            )
        )
        generadas += 1
    await db.commit()
    return {"alertas": alertas, "recomendaciones": generadas}


async def purgar_antiguos(db: AsyncSession, *, dias: int = 7) -> int:
    """Elimina snapshots viejos (las recomendaciones asociadas caen por CASCADE) y alertas vencidas."""
    limite = datetime.now(tz=timezone.utc) - timedelta(days=dias)
    resultado = await db.execute(delete(WeatherSnapshot).where(WeatherSnapshot.creado_en < limite))
    await db.execute(delete(WeatherAlert).where(WeatherAlert.ends_at < limite))
    await db.commit()
    return resultado.rowcount or 0

async def recomendacion_para_atractivo(
    db: AsyncSession,
    atractivo_id: UUID | None = None,
    attraction_id: UUID | None = None,
    preferencias_usuario: list[str] | None = None,
    estilo: str | None = None,
    presupuesto: str | None = None,
    compania: str | None = None,
    idioma: str = "es",
) -> RecomendacionResponse | None:
    """Recomendación específica de un atractivo personalizada mediante Facade y Strategy Pattern."""
    target_id = atractivo_id or attraction_id
    if target_id is None:
        return None
    resultado_db = await db.execute(
        select(Attraction)
        .where(Attraction.id == target_id, Attraction.is_active.is_(True))
        .options(selectinload(Attraction.categories))
    )
    atractivo = resultado_db.scalar_one_or_none()
    if atractivo is None:
        return None

    clima = await get_fresh_snapshot(db, ubicacion_de_atractivo(atractivo))
    rec_previa = (
        await db.execute(
            select(AIRecommendation.recommendation_text)
            .where(AIRecommendation.atractivo_id == atractivo.id)
            .order_by(AIRecommendation.generated_at.desc())
            .limit(1)
        )
    ).scalar_one_or_none()

    horas_pronostico = []
    try:
        pronostico = await obtener_pronostico(db, ubicacion_de_atractivo(atractivo))
        horas_pronostico = pronostico.horas
    except Exception:
        pass

    respuesta, _ = await WeatherRecommendationFacade.generar_recomendacion_personalizada(
        atractivo=atractivo,
        clima=clima,
        preferencias_usuario=preferencias_usuario,
        estilo=estilo,
        presupuesto=presupuesto,
        compania=compania,
        idioma=idioma,
        narrativa_previa=rec_previa,
        atractivos_alternativos=[],
        horas_pronostico=horas_pronostico,
    )

    registrar_log_recomendacion(
        atractivo=atractivo.name,
        modo="planificacion_manana" if respuesta.es_planificacion_manana else "tiempo_real",
        score=respuesta.score,
        nivel=respuesta.nivel,
        temperatura=clima.temperatura_actual,
        uv=clima.indice_uv,
        viento=clima.velocidad_viento,
        condicion=clima.descripcion_clima,
        hora_sugerida=respuesta.hora_sugerida,
        justificacion_seguridad=respuesta.normativa_oficial,
        fuente_motor="gemini",
    )

    await _persistir_ai_recommendation(
        db=db,
        atractivo_id=atractivo.id,
        atractivo_nombre=atractivo.name,
        texto=respuesta.recommendation_text,
        score=respuesta.score,
        nivel=respuesta.nivel,
        fecha=respuesta.generated_at,
    )
    return respuesta


# ======================================================================
# Historial cronológico de cambios por destino
# ======================================================================
UMBRALES_HISTORIAL = {
    "temperatura": 2.0,   # °C
    "viento": 5.0,        # km/h
    "humedad": 10.0,      # %
    "uv": 1.0,            # índice
}


def _resumen_temperatura(delta: float) -> str:
    if delta >= 5:
        return "Aumento brusco de temperatura. Riesgo de golpe de calor."
    if delta >= 2:
        return "Aumento gradual de temperatura."
    if delta <= -5:
        return "Descenso brusco de temperatura."
    if delta <= -2:
        return "Descenso gradual de temperatura."
    return "Variación leve de temperatura."


def _resumen_viento(delta: float) -> str:
    if delta >= 15:
        return "Ráfagas fuertes. Actividades al aire libre en riesgo."
    if delta >= 5:
        return "Aumento de viento. Precaución en dunas y playas."
    if delta <= -15:
        return "Disminución significativa del viento. Condiciones más seguras."
    if delta <= -5:
        return "Viento en descenso."
    return "Variación leve de viento."


def _resumen_uv(delta: float) -> str:
    if delta >= 2:
        return "Radiación UV en aumento. Usa protector solar."
    if delta <= -2:
        return "Radiación UV en descenso."
    return "Variación leve de radiación UV."


async def historial_cambios(
    db: AsyncSession,
    *,
    destino: str,
    horas: int = 24,
    limite: int = 10,
) -> dict:
    """Detecta cambios significativos comparando snapshots consecutivos.

    Compara cada snapshot con el anterior y registra los cambios que
    superan los umbrales definidos en UMBRALES_HISTORIAL.
    """
    desde = datetime.now(tz=timezone.utc) - timedelta(hours=horas)

    resultado = await db.execute(
        select(WeatherSnapshot)
        .where(
            WeatherSnapshot.creado_en >= desde,
            WeatherSnapshot.destino.ilike(f"%{destino}%"),
        )
        .order_by(WeatherSnapshot.creado_en.asc())
    )
    snapshots = list(resultado.scalars().all())

    if len(snapshots) < 2:
        return {"destino": destino, "cambios": []}

    cambios: list[dict] = []

    for anterior, actual in zip(snapshots, snapshots[1:]):
        # Temperatura
        delta_temp = actual.temperatura_actual - anterior.temperatura_actual
        if abs(delta_temp) >= UMBRALES_HISTORIAL["temperatura"]:
            cambios.append({
                "fecha": actual.creado_en.isoformat(),
                "parametro": "Temperatura",
                "valor_anterior": f"{anterior.temperatura_actual:.0f}°C",
                "valor_actual": f"{actual.temperatura_actual:.0f}°C",
                "resumen": _resumen_temperatura(delta_temp),
                "alerta_id": None,
            })

        # Viento
        delta_viento = actual.velocidad_viento - anterior.velocidad_viento
        if abs(delta_viento) >= UMBRALES_HISTORIAL["viento"]:
            cambios.append({
                "fecha": actual.creado_en.isoformat(),
                "parametro": "Velocidad de viento",
                "valor_anterior": f"{anterior.velocidad_viento:.0f} km/h",
                "valor_actual": f"{actual.velocidad_viento:.0f} km/h",
                "resumen": _resumen_viento(delta_viento),
                "alerta_id": None,
            })

        # Humedad
        delta_hum = actual.humedad - anterior.humedad
        if abs(delta_hum) >= UMBRALES_HISTORIAL["humedad"]:
            cambios.append({
                "fecha": actual.creado_en.isoformat(),
                "parametro": "Humedad relativa",
                "valor_anterior": f"{anterior.humedad:.0f}%",
                "valor_actual": f"{actual.humedad:.0f}%",
                "resumen": "Cambio de humedad en el ambiente.",
                "alerta_id": None,
            })

        # UV
        delta_uv = actual.indice_uv - anterior.indice_uv
        if abs(delta_uv) >= UMBRALES_HISTORIAL["uv"]:
            cambios.append({
                "fecha": actual.creado_en.isoformat(),
                "parametro": "Índice UV",
                "valor_anterior": f"{anterior.indice_uv:.0f}",
                "valor_actual": f"{actual.indice_uv:.0f}",
                "resumen": _resumen_uv(delta_uv),
                "alerta_id": None,
            })

    cambios.sort(key=lambda c: c["fecha"], reverse=True)
    return {"destino": destino, "cambios": cambios[:limite]}
async def poblar_clima_al_arranque() -> None:
    """Ejecuta la población inicial obligatoria de datos climáticos al encenderse el backend.

    Consulta en vivo las 3 APIs (Open-Meteo, OpenWeatherMap, WeatherAPI) mediante el
    patrón Aggregator, imprime la matriz comparativa de dimensiones en la consola,
    genera las alertas meteorológicas para la región y pre-calcula la recomendación del día.
    """
    from src.core.database import SesionAsincronaLocal
    from src.shared.custom_logging import BOLD, CYAN, GREEN, DIM, RESET, YELLOW

    print(
        f"\n{CYAN}╔═══════════════════════════════════════════════════════════════════════════════════════════╗{RESET}\n"
        f"{CYAN}║{RESET} {BOLD}{GREEN}🚀 [STARTUP] POBLACIÓN INICIAL DE CLIMA EN VIVO — IKA TRAVEL BACKEND{RESET}             {CYAN}║{RESET}\n"
        f"{CYAN}║{RESET} {DIM}Extrayendo dimensiones de 3 APIs (Open-Meteo, OpenWeatherMap, WeatherAPI)...{RESET}      {CYAN}║{RESET}\n"
        f"{CYAN}╚═══════════════════════════════════════════════════════════════════════════════════════════╝{RESET}",
        flush=True,
    )

    async with SesionAsincronaLocal() as db:
        try:
            # 1. Consulta live de las 3 APIs climáticas para la región (imprime la tabla 3xN de dimensiones)
            clima_region = await get_fresh_snapshot(db, ubicacion_region(), forzar_refresco=True)

            # 2. Generación proactiva de alertas meteorológicas (ej. Paracas vientos/oleaje)
            alertas = await regenerar_alertas_region(db, clima_region)

            # 3. Pre-calcular la recomendación del día para servirla al instante
            rec = await recomendacion_del_dia(db)
            dest = rec.atractivo_nombre if rec else "Región Ica"

            print(
                f"\n{GREEN}✅ [STARTUP] Módulo de clima poblado y listo para consumo:{RESET}\n"
                f"   • {BOLD}Condición Consensuada:{RESET} {clima_region.temperatura_actual} °C, {clima_region.velocidad_viento} km/h, {clima_region.descripcion_clima}\n"
                f"   • {BOLD}Alertas Iniciales Activas:{RESET} {alertas}\n"
                f"   • {BOLD}Recomendación del Día Lista:{RESET} {dest} (Pre-calculada con IA y Reglas de Seguridad)\n"
                f"{CYAN}─────────────────────────────────────────────────────────────────────────────────────────────\n{RESET}",
                flush=True,
            )
        except Exception as exc:
            logger.warning("Fallo en población inicial de clima al encenderse: %s", exc)
            print(f"{YELLOW}⚠️  [STARTUP] Aviso: No se pudo conectar a los proveedores meteorológicos ({exc}). Continuando arranque...{RESET}", flush=True)
