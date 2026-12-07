"""Orquestación del motor de IA (Gemini): narrativa enriquecida y fallback determinista."""

from __future__ import annotations

import logging

from src.core.config import configuracion
from src.modules.ai_engine.engine import MotorGeminiClima
from src.modules.ai_engine.prompts import generar_prompt_recomendacion_turistica
from src.modules.ai_engine.schemas import RecomendacionEnriquecida
from src.modules.weather.scoring import ResultadoRecomendacion

logger = logging.getLogger(__name__)

__all__ = [
    "generar_recomendacion_enriquecida",
    "redactar_con_gemini",
    "construir_fallback_enriquecido",
]


# Motor Gemini singleton / perezoso
_motor_gemini: MotorGeminiClima | None = None


def _obtener_motor_gemini() -> MotorGeminiClima:
    global _motor_gemini
    if _motor_gemini is None:
        _motor_gemini = MotorGeminiClima(
            api_key=configuracion.GEMINI_API_KEY,
            modelo=configuracion.GEMINI_MODELO,
            timeout_segundos=configuracion.GEMINI_TIMEOUT_SEGUNDOS,
        )
    return _motor_gemini


def construir_fallback_enriquecido(
    *,
    nombre_atractivo: str,
    resultado: ResultadoRecomendacion,
    temperatura: float,
    uv: float,
    viento: float,
    idioma: str = "es",
    temperatura_arena: float | None = None,
    ventana_pico_uv: str | None = None,
    seguridad_horaria: dict | None = None,
) -> RecomendacionEnriquecida:
    """Genera una narrativa estructurada y consejos sin I/O (< 150 ms) cuando Gemini no responde."""
    idioma_norm = (idioma or "es").strip().lower()
    if idioma_norm in ("jp", "jpn", "ja"):
        lang_code = "ja"
    elif idioma_norm in ("zh", "zh-cn", "zh-tw", "cn"):
        lang_code = "zh"
    elif idioma_norm.startswith("en"):
        lang_code = "en"
    else:
        lang_code = "es"

    if lang_code == "en":
        prendas = ["Light breathable clothing", "Sunglasses", "Sun hat"]
        if viento >= 30:
            prendas.append("Windbreaker jacket")
        if temperatura_arena and temperatura_arena >= 38:
            prendas.append("Closed-toe shoes for hot sand")
        precauciones = list(resultado.consejos) or [
            "Stay hydrated throughout the tour",
            "Use SPF 50+ sunscreen and choose DIRCETUR-registered agencies",
        ]
        if resultado.nivel == "no_recomendado":
            resumen = f"Visiting {nombre_atractivo} is not recommended right now due to weather or safety alerts."
            justificacion = (
                f"Adverse conditions ({temperatura:.0f} °C, wind {viento:.0f} km/h, UV {uv:.0f}). "
                "Consider indoor cultural or winery alternatives until conditions improve."
            )
        elif resultado.nivel == "regular":
            resumen = f"Visit {nombre_atractivo} with moderate precaution under current Ica weather."
            justificacion = (
                f"Current weather shows {temperatura:.0f} °C, wind {viento:.0f} km/h and UV {uv:.0f}. "
                f"Bring {', '.join(prendas[:3]).lower()} for a comfortable visit."
            )
        else:
            resumen = f"{nombre_atractivo} is your ideal pick right now under favorable Ica weather."
            justificacion = (
                f"With {temperatura:.0f} °C, {viento:.0f} km/h wind and UV index {uv:.0f}, "
                f"conditions fit its {resultado.perfil} profile well. Pack {', '.join(prendas[:3]).lower()}."
            )
    else:
        prendas = ["Ropa ligera y fresca", "Lentes de sol", "Sombrero o gorro"]
        if viento >= 30:
            prendas.append("Cortavientos ligero")
        if temperatura_arena and temperatura_arena >= 38:
            prendas.append("Calzado deportivo cerrado para arena")

        precauciones = list(resultado.consejos) or [
            "Lleva agua suficiente y protector solar SPF 50+",
            "Verifica horarios oficiales y contrata solo agencias formales DIRCETUR",
        ]
        if ventana_pico_uv:
            precauciones.append(f"Evita exposición solar directa entre {ventana_pico_uv}")

        hora_nota = ""
        if seguridad_horaria and seguridad_horaria.get("hora_sugerida"):
            hora_nota = f" Horario sugerido: {seguridad_horaria['hora_sugerida']}."

        if resultado.nivel == "no_recomendado":
            resumen = (
                f"No se recomienda visitar {nombre_atractivo} en este momento debido a "
                "condiciones climáticas o alertas de seguridad vigentes."
            )
            justificacion = (
                f"Se registran condiciones adversas ({temperatura:.0f} °C, viento {viento:.0f} km/h, UV {uv:.0f}). "
                "Prioriza actividades culturales o bodegas bajo techo hasta que mejore el clima."
            )
        elif resultado.nivel == "regular":
            resumen = f"Visita {nombre_atractivo} con precaución moderada aprovechando las ventanas climáticas más suaves."
            justificacion = (
                f"El clima actual marca {temperatura:.0f} °C, viento de {viento:.0f} km/h y radiación UV {uv:.0f}.{hora_nota} "
                f"Te sugerimos llevar {', '.join(prendas[:3]).lower()}."
            )
        else:
            resumen = (
                f"{nombre_atractivo} es una opción excelente para disfrutar ahora mismo "
                f"dentro del perfil {resultado.perfil}."
            )
            justificacion = (
                f"Con {temperatura:.0f} °C, viento de {viento:.0f} km/h e índice UV {uv:.0f}, "
                f"el clima acompaña muy bien el recorrido.{hora_nota} "
                f"Recuerda llevar {', '.join(prendas[:3]).lower()}."
            )

    return RecomendacionEnriquecida(
        summary=resumen,
        climate_justification=justificacion,
        clothing=prendas[:4],
        precautions=precauciones[:4],
        suitability_score=resultado.score,
        language=lang_code,
        source="fallback",
    )


async def generar_recomendacion_enriquecida(
    *,
    nombre_atractivo: str,
    resultado: ResultadoRecomendacion,
    temperatura: float,
    uv: float,
    viento: float,
    condicion: str,
    alertas_activas: list[str] | None = None,
    preferencias_usuario: list[str] | None = None,
    estilo: str | None = None,
    presupuesto: str | None = None,
    compania: str | None = None,
    directiva_estrategia: str | None = None,
    idioma: str = "es",
    # Variables ampliadas
    presion_hpa: float | None = None,
    precipitacion_mm: float | None = None,
    temperatura_arena: float | None = None,
    pm10: float | None = None,
    ventana_pico_uv: str | None = None,
    horas_sol: float | None = None,
    altura_ola: float | None = None,
    narrativa_previa: str | None = None,
    atractivos_alternativos: list[str] | None = None,
    pronostico_manana: dict | None = None,
    seguridad_horaria: dict | None = None,
) -> RecomendacionEnriquecida:
    """Genera la recomendación enriquecida utilizando Gemini (XML estructurado) o Fallback determinista."""
    motor = _obtener_motor_gemini()
    prompt_xml = generar_prompt_recomendacion_turistica(
        nombre_atractivo=nombre_atractivo,
        categoria_pertur=resultado.perfil,
        temperatura=temperatura,
        viento=viento,
        uv=uv,
        condicion_cielo=condicion,
        score_calculado=resultado.score,
        nivel_calculado=resultado.nivel,
        afinidad_preferencias=resultado.afinidad_preferencia > 0,
        alertas_activas=alertas_activas or [],
        consejos_base=resultado.consejos,
        intereses_turista=preferencias_usuario,
        estilo=estilo,
        presupuesto=presupuesto,
        compania=compania,
        directiva_estrategia=directiva_estrategia,
        idioma=idioma,
        presion_hpa=presion_hpa,
        precipitacion_mm=precipitacion_mm,
        temperatura_arena=temperatura_arena,
        pm10=pm10,
        ventana_pico_uv=ventana_pico_uv,
        horas_sol=horas_sol,
        altura_ola=altura_ola,
        narrativa_previa=narrativa_previa,
        atractivos_alternativos=atractivos_alternativos,
        pronostico_manana=pronostico_manana,
        seguridad_horaria=seguridad_horaria,
    )

    respuesta_gemini = await motor.generar_recomendacion_estructurada(prompt_xml, idioma=idioma)
    if respuesta_gemini is not None:
        return respuesta_gemini

    return construir_fallback_enriquecido(
        nombre_atractivo=nombre_atractivo,
        resultado=resultado,
        temperatura=temperatura,
        uv=uv,
        viento=viento,
        idioma=idioma,
        temperatura_arena=temperatura_arena,
        ventana_pico_uv=ventana_pico_uv,
        seguridad_horaria=seguridad_horaria,
    )


async def redactar_con_gemini(
    *,
    nombre_atractivo: str,
    resultado: ResultadoRecomendacion,
    temperatura: float,
    uv: float,
    viento: float,
    condicion: str,
    alertas_activas: list[str] | None = None,
    preferencias_usuario: list[str] | None = None,
    estilo: str | None = None,
    presupuesto: str | None = None,
    compania: str | None = None,
    directiva_estrategia: str | None = None,
    idioma: str = "es",
    # Nuevos kwargs opcionales para máxima flexibilidad
    presion_hpa: float | None = None,
    precipitacion_mm: float | None = None,
    temperatura_arena: float | None = None,
    pm10: float | None = None,
    ventana_pico_uv: str | None = None,
    horas_sol: float | None = None,
    altura_ola: float | None = None,
    narrativa_previa: str | None = None,
    atractivos_alternativos: list[str] | None = None,
    pronostico_manana: dict | None = None,
    seguridad_horaria: dict | None = None,
) -> tuple[str | None, list[str]]:
    """Devuelve texto narrativo y lista de consejos/precauciones estructurados por Gemini."""
    enriquecida = await generar_recomendacion_enriquecida(
        nombre_atractivo=nombre_atractivo,
        resultado=resultado,
        temperatura=temperatura,
        uv=uv,
        viento=viento,
        condicion=condicion,
        alertas_activas=alertas_activas,
        preferencias_usuario=preferencias_usuario,
        estilo=estilo,
        presupuesto=presupuesto,
        compania=compania,
        directiva_estrategia=directiva_estrategia,
        idioma=idioma,
        presion_hpa=presion_hpa,
        precipitacion_mm=precipitacion_mm,
        temperatura_arena=temperatura_arena,
        pm10=pm10,
        ventana_pico_uv=ventana_pico_uv,
        horas_sol=horas_sol,
        altura_ola=altura_ola,
        narrativa_previa=narrativa_previa,
        atractivos_alternativos=atractivos_alternativos,
        pronostico_manana=pronostico_manana,
        seguridad_horaria=seguridad_horaria,
    )
    if enriquecida.source == "gemini":
        texto = f"{enriquecida.summary} {enriquecida.climate_justification}"
        return texto, enriquecida.precautions
    return None, []
