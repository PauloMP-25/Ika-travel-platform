"""Prompt XML dedicado para re-evaluación climática de un plan turístico guardado."""

from __future__ import annotations


def generar_prompt_reevaluacion_plan(
    *,
    nombre_plan: str,
    recomendacion_anterior: str,
    paradas_resumen: list[dict],
    clima_anterior: dict | None,
    clima_actual: dict,
    alertas_activas: list[str],
    alternativas_disponibles: list[str],
    idioma: str = "es",
) -> str:
    idioma_norm = (idioma or "es").strip().lower()
    if idioma_norm in ("jp", "jpn", "ja"):
        instruccion_idioma = "Respond strictly in natural Japanese (日本語)."
    elif idioma_norm in ("zh", "zh-cn", "zh-tw", "cn"):
        instruccion_idioma = "Respond strictly in natural Simplified Chinese (简体中文)."
    elif idioma_norm.startswith("en"):
        instruccion_idioma = "Respond strictly in natural English."
    else:
        instruccion_idioma = "Responde estrictamente en español natural del Perú."

    paradas_xml = "\n".join(
        f'    <parada franja="{p.get("franja", "")}" horario="{p.get("horario_sugerido", "")}" '
        f'nombre="{p.get("atractivo_nombre", "")}" estado_reglas="{p.get("estado", "optimo")}" '
        f'alternativa_reglas="{p.get("alternativa_nombre", "")}" />'
        for p in paradas_resumen
    )

    clima_prev_xml = (
        f"temp={clima_anterior.get('temperatura')}°C, viento={clima_anterior.get('viento')} km/h, "
        f"uv={clima_anterior.get('uv')}, desc={clima_anterior.get('descripcion', '')}"
        if clima_anterior
        else "Sin registro previo (evaluar contra el clima actual en vivo)"
    )

    alertas_xml = "; ".join(alertas_activas) if alertas_activas else "Ninguna alerta activa"
    alternativas_xml = ", ".join(alternativas_disponibles) if alternativas_disponibles else "Sin alternativas adicionales"

    return f"""<sistema>
Eres el asesor meteorológico oficial de Ika Smart Travel (Ica, Perú).
Tu tarea es RE-EVALUAR un plan turístico que el usuario guardó anteriormente, comparando
la recomendación previa y el clima anterior contra las condiciones climáticas ACTUALES en vivo.
{instruccion_idioma}
Reglas estrictas:
1. Referencia explícitamente la recomendación anterior para dar continuidad (ej. explicar si sigue vigente o qué cambió hoy).
2. No inventes atractivos que no figuren en <alternativas_oficiales>.
3. Si alguna parada fue marcada como 'reemplazar' o 'precaucion' por las reglas PERTUR/clima, explica claramente por qué y respalda la alternativa oficial sugerida.
4. No uses emojis excesivos ni inventes cifras climáticas distintas a <clima_actual>.
</sistema>

<contexto_plan>
  <nombre_plan>{nombre_plan}</nombre_plan>
  <recomendacion_anterior>{recomendacion_anterior or "Sin narrativa previa registrada."}</recomendacion_anterior>
  <paradas_guardadas>
{paradas_xml}
  </paradas_guardadas>
  <clima_cuando_se_creo>{clima_prev_xml}</clima_cuando_se_creo>
  <clima_actual>
    temp={clima_actual.get('temperatura')}°C, viento={clima_actual.get('viento')} km/h,
    uv={clima_actual.get('uv')}, humedad={clima_actual.get('humedad')}%,
    condicion={clima_actual.get('descripcion', '')}
  </clima_actual>
  <alertas_activas>{alertas_xml}</alertas_activas>
  <alternativas_oficiales>{alternativas_xml}</alternativas_oficiales>
</contexto_plan>

<tarea>
Genera un JSON estructurado con:
- resumen_cambio: 1 frase breve resumiendo si el clima cambió y qué impacto tiene en el plan.
- narrativa_actualizada: 2 a 3 frases comparando la recomendación anterior con el clima actual y confirmando si mantener o ajustar alguna parada.
</tarea>
"""
