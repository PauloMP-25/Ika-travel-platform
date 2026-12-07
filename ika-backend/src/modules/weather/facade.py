"""Patrón Fachada (Facade Pattern) para la Orquestación de Clima y Recomendaciones Inteligentes.

Proporciona una interfaz unificada y de alto nivel que simplifica y coordina:
1. Agregador meteorológico consensuado (Open-Meteo, OpenWeatherMap, WeatherAPI).
2. Evaluación de seguridad y alertas oficiales (DIRCETUR, SERNANP, DICAPI).
3. Selección de algoritmo de personalización mediante Strategy Pattern.
4. Redacción estructurada con IA generativa (Gemini) y fallback determinista.
"""

from __future__ import annotations

import logging
from datetime import datetime, timezone
from typing import Any
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from src.modules.catalog.models import Attraction
from src.modules.weather import rules, scoring
from src.modules.weather.safety import evaluar_seguridad_temporal
from src.modules.weather.schemas import ClimaActualResponse, RecomendacionResponse
from src.modules.weather.strategies import RecommendationStrategyFactory
from src.modules.ai_engine.recommender import (
    construir_fallback_enriquecido,
    redactar_con_gemini,
)

logger = logging.getLogger(__name__)


class WeatherRecommendationFacade:
    """Fachada que simplifica el flujo completo de evaluación meteorológica y recomendación personalizada."""

    @classmethod
    async def generar_recomendacion_personalizada(
        cls,
        *,
        atractivo: Attraction,
        clima: ClimaActualResponse,
        preferencias_usuario: list[str] | None = None,
        estilo: str | None = None,
        presupuesto: str | None = None,
        compania: str | None = None,
        idioma: str = "es",
        narrativa_previa: str | None = None,
        atractivos_alternativos: list[str] | None = None,
        horas_pronostico: list[Any] | None = None,
    ) -> tuple[RecomendacionResponse, bool]:
        """Ejecuta el ciclo de vida completo de recomendación turística personalizada.

        Devuelve (RecomendacionResponse, hay_peligro).
        """
        # 1. Estrategia personalizada (Strategy Pattern)
        slugs_categorias = [c.slug for c in atractivo.categories]
        categoria_primaria = slugs_categorias[0] if slugs_categorias else "general"
        estrategia = RecommendationStrategyFactory.obtener_estrategia(
            preferencias_turista=preferencias_usuario,
            categoria_principal=categoria_primaria,
        )

        # 2. Scoring base con ajuste de estrategia
        resultado_base = scoring.generar_recomendacion(
            nombre_atractivo=atractivo.name,
            slugs_categorias=slugs_categorias,
            temperatura=clima.temperatura_actual,
            uv=clima.indice_uv,
            viento=clima.velocidad_viento,
            precipitacion=clima.probabilidad_precipitacion / 100.0 * 3.0,
            preferencias_usuario=preferencias_usuario,
        )

        afinidad_estrategia = estrategia.calcular_afinidad(preferencias_usuario, slugs_categorias)
        ajuste_clima_estrategia = estrategia.calcular_ajuste_climatico(
            clima.temperatura_actual, clima.velocidad_viento, clima.indice_uv
        )
        score_combinado = min(1.0, (resultado_base.score * 0.8 + afinidad_estrategia) * ajuste_clima_estrategia)

        # 3. Alertas y Reglas de Seguridad Meteorológica Georreferenciadas
        alertas_candidatas = rules.evaluar_alertas(
            temperatura=clima.temperatura_actual,
            uv=clima.indice_uv,
            viento=clima.velocidad_viento,
            precipitacion=clima.precipitacion_mm or (clima.probabilidad_precipitacion / 100.0 * 3.0),
            temperatura_arena=clima.temperatura_suelo_arena,
            zona=atractivo.name,
        )
        hay_peligro = any(a.severity == "high" for a in alertas_candidatas)
        mensajes_alertas = [a.message for a in alertas_candidatas]

        # 4. Cálculo final de score y nivel según seguridad
        if hay_peligro:
            score_final = min(score_combinado, 0.30)
            nivel_final = "no_recomendado"
        else:
            score_final = score_combinado
            nivel_final = rules.nivel_desde_puntaje(score_final)

        resultado_evaluado = scoring.ResultadoRecomendacion(
            score=score_final,
            nivel=nivel_final,
            texto=f"Condiciones de riesgo en {atractivo.name}. Se desaconseja la visita temporalmente." if hay_peligro else resultado_base.texto,
            factores=resultado_base.factores,
            consejos=resultado_base.consejos,
            perfil=resultado_base.perfil,
            afinidad_preferencia=afinidad_estrategia,
        )

        # 5. Directiva personalizada para Gemini AI según preferencias y estrategia
        directiva_ia = estrategia.directiva_personalizada_ia(estilo, presupuesto, compania)

        # 6. Evaluación de seguridad temporal (noche / madrugada / horarios DIRCETUR)
        #    Se evalúa ANTES de enviar el prompt a Gemini para que la IA reciba el
        #    contexto horario y el pronóstico del día siguiente en una sola llamada.
        from zoneinfo import ZoneInfo

        hora_ica = datetime.now(ZoneInfo("America/Lima")).strftime("%H:%M")
        eval_seg = evaluar_seguridad_temporal(
            slugs_categorias=slugs_categorias,
            nombre_atractivo=atractivo.name,
            horas_pronostico=horas_pronostico or [],
        )
        seguridad_horaria_ctx = {
            "hora_actual_ica": hora_ica,
            "es_planificacion_manana": eval_seg.es_planificacion_manana,
            "hora_sugerida": eval_seg.hora_sugerida,
            "justificacion_seguridad": eval_seg.justificacion_seguridad,
            "justificacion_climatica_manana": eval_seg.justificacion_climatica_manana,
            "normativa_oficial": eval_seg.normativa_oficial,
            "restricciones_actividad": atractivo.official_recommendation or "",
        }

        pronostico_manana_ctx = None
        if horas_pronostico:
            temps = [getattr(h, "temperatura", None) for h in horas_pronostico if getattr(h, "temperatura", None) is not None]
            vientos = [getattr(h, "velocidad_viento", None) for h in horas_pronostico if getattr(h, "velocidad_viento", None) is not None]
            if temps:
                pronostico_manana_ctx = {
                    "temp_min": min(temps),
                    "temp_max": max(temps),
                    "viento_max": max(vientos) if vientos else None,
                    "condicion": getattr(horas_pronostico[0], "descripcion", clima.descripcion_clima),
                }

        # 7. Normalización de idioma del usuario (es, en, ja, zh)
        idioma_norm = (idioma or "es").strip().lower()
        if idioma_norm in ("jp", "jpn", "ja"):
            idioma_final = "ja"
        elif idioma_norm in ("zh", "zh-cn", "zh-tw", "cn"):
            idioma_final = "zh"
        elif idioma_norm.startswith("en"):
            idioma_final = "en"
        else:
            idioma_final = "es"

        # 8. ÚLTIMO PASO: Redacción estructurada con Gemini AI (incluye clima exacto,
        #    preferencias de categoría, seguridad horaria, pronóstico de mañana e idioma)
        texto, consejos_gemini = await redactar_con_gemini(
            nombre_atractivo=atractivo.name,
            resultado=resultado_evaluado,
            alertas_activas=mensajes_alertas,
            atractivos_alternativos=atractivos_alternativos or [],
            temperatura=clima.temperatura_actual,
            uv=clima.indice_uv,
            viento=clima.velocidad_viento,
            condicion=clima.descripcion_clima,
            preferencias_usuario=preferencias_usuario,
            estilo=estilo,
            presupuesto=presupuesto,
            compania=compania,
            directiva_estrategia=directiva_ia,
            idioma=idioma_final,
            presion_hpa=clima.presion_atmosferica,
            precipitacion_mm=clima.precipitacion_mm,
            temperatura_arena=clima.temperatura_suelo_arena,
            pm10=clima.calidad_aire_pm10,
            ventana_pico_uv=clima.ventana_pico_uv,
            horas_sol=clima.horas_sol_directo,
            altura_ola=clima.altura_ola_metros,
            narrativa_previa=narrativa_previa,
            pronostico_manana=pronostico_manana_ctx,
            seguridad_horaria=seguridad_horaria_ctx,
        )

        if texto:
            texto_recomendacion = texto
            consejos_finales = consejos_gemini or resultado_evaluado.consejos
        else:
            # Si Gemini no estuvo disponible, usar narrativa estructurada enriquecida
            # (evita devolver texto seco sin consejos en producción).
            fb = construir_fallback_enriquecido(
                nombre_atractivo=atractivo.name,
                resultado=resultado_evaluado,
                temperatura=clima.temperatura_actual,
                uv=clima.indice_uv,
                viento=clima.velocidad_viento,
                idioma=idioma_final,
                temperatura_arena=clima.temperatura_suelo_arena,
                ventana_pico_uv=clima.ventana_pico_uv,
                seguridad_horaria=seguridad_horaria_ctx,
            )
            texto_recomendacion = f"{fb.summary} {fb.climate_justification}"
            consejos_finales = fb.precautions or resultado_evaluado.consejos

        fecha_generacion = datetime.now(tz=timezone.utc)
        return RecomendacionResponse(
            atractivo_id=atractivo.id,
            atractivo_nombre=atractivo.name,
            score=round(score_final, 2),
            nivel=nivel_final,
            recommendation_text=texto_recomendacion,
            consejos=consejos_finales,
            generated_at=fecha_generacion,
            es_planificacion_manana=eval_seg.es_planificacion_manana,
            hora_sugerida=eval_seg.hora_sugerida,
            normativa_oficial=eval_seg.normativa_oficial,
        ), hay_peligro
