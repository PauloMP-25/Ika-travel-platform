# Pendientes del backend para cerrar el frontend móvil

Este documento lista lo que falta en la **API y la base de datos** para que la
app móvil deje de compensar con datos locales. El frontend ya está alineado al
contrato actual y funciona, pero con los respaldos que se indican en cada
punto.

Contexto del alineamiento ya hecho en el móvil:

- La galería (Actividades), el mapa, el planificador y la pantalla de Inicio
  consumen un único servicio, `ika_travel_mobile/lib/services/lugares_service.dart`,
  que pide los lugares a la BD.
- Cuando la API falla o devuelve vacío, se usa `lib/data/lugares_mock.dart`,
  que es **espejo exacto** de `ika-backend/src/modules/catalog/seed.py`
  (`ATRACTIVOS`). Esto es intencional: la app nunca debe mostrarse vacía
  durante las pruebas.

> ⚠️ Si se agregan o cambian atractivos en la BD, avisar al equipo móvil para
> actualizar `lugares_mock.dart`, o el modo sin conexión dejará de coincidir.

---

## 1. `AttractionListItem` no devuelve coordenadas (prioridad alta) - ✅ COMPLETADO

**Dónde:** `src/modules/catalog/schemas.py` → `class AttractionListItem`
**Endpoint:** `GET /api/v1/catalog/attractions`

**Estado:** Resuelto el 2026-11-15.
- Se agregaron los campos `latitude: float`, `longitude: float` y `description: str | None = None` en `AttractionListItem`.
- Se mapearon en `_a_list_item` en `src/modules/catalog/service.py`.
- Se actualizó el constructor `LugarIca.deListado` en `ika_travel_mobile/lib/models/lugar_modelo.dart`.
- Se agregó test unitario en `tests/modules/test_catalog.py` validando la entrega de coordenadas y descripción (7/7 tests pasando).

---

## 2. `/geo/nearby` no alcanza a cubrir toda la región de Ica - ✅ COMPLETADO

**Dónde:** `src/modules/geo/router.py` → `atractivos_cercanos`

**Estado:** Resuelto el 2026-11-15.
- Se elevó el tope de `radius_m` a 300,000 m (300 km) y `limit` a 100 en `src/modules/geo/router.py`.
- Se actualizaron los valores por defecto en `ApiConfig.geoNearby` (`radiusM: 300000`, `limit: 100`) en `ika_travel_mobile/lib/config/api_config.dart`.
- Se añadió prueba unitaria en `tests/modules/test_geo.py` verificando que `/geo/nearby` cubra atractivos lejanos (>140 km como Playa Hermosa de Marcona).

---

## 3. Las imágenes de los atractivos son de marcador de posición - ✅ COMPLETADO

**Dónde:** `src/modules/catalog/seed.py`
**Corrección N°5 de la lista del equipo:** Resuelto el 2026-11-15.
- Se configuró el diccionario `FOTOS_ATRACTIVOS` en `src/modules/catalog/seed.py` asociando cada uno de los 12 atractivos turísticos a sus fotografías reales alojadas en el repositorio (servidas vía CDN HTTPS con `display_order = 0` para la portada).
- Se ejecutó la sincronización del seed actualizando los registros existentes de `attraction_image` en la base de datos (eliminando los marcadores `placehold.co`).
- La aplicación móvil ahora recibe directamente las URLs reales de la BD sin necesidad de descartarlas ni recurrir al fallback local.

---

## 4. `attraction` no guarda la duración de la visita - [x] (COMPLETADO)

**Dónde:** `src/modules/catalog/models.py` → `class Attraction`

El planificador de itinerarios necesita saber cuánto dura la visita a cada
lugar para calcular los tiempos del día.

**Qué hace el móvil mientras tanto:** usa 90 minutos fijos para todos
(`DestinosService._minutosVisitaPorDefecto`), lo que descuadra los itinerarios
de lugares cortos (Plaza de Armas) y largos (Reserva de Paracas).

**Pedido concreto:** agregar la columna y exponerla en el detalle y el listado:

```python
visit_duration_minutes: Mapped[int | None] = mapped_column(Integer, nullable=True)
```

---

## 5. `FavoriteItemResponse` no trae datos del atractivo - [x] (COMPLETADO)

**Dónde:** `src/modules/reviews/schemas.py` → `class FavoriteItemResponse`
**Endpoint:** `GET /api/v1/users/me/favorites`

Devuelve solo `id, attraction_id, created_at`. Para pintar la lista de
favoritos el móvil tiene que cruzar cada `attraction_id` con el catálogo
cargado; si un favorito no está en la página de catálogo que se trajo, no se
puede mostrar.

**Pedido concreto:** incluir `name`, `district` y `cover_image_url` en la
respuesta (los datos ya están disponibles por el `join`).

Relacionado con la **Corrección N°8**. El móvil ya implementa la recuperación
de favoritos al iniciar sesión
(`lib/config/favoritos_manager.dart` → `sincronizarFavoritosDesdeServidor`).

---

## 6. Tablas creadas que ninguna pantalla puede llenar todavía - [x] (ANALIZADO Y RESUELTO)

Se realizó una auditoría completa en la base de datos y el código, confirmando el uso de cada tabla y resolviendo la falta de datos:

| Tabla | Estado Verificado en BD | Resolución y Decisión |
|---|---|---|
| `review` / `review_images` | **Eliminadas con migración Alembic** | Eliminadas definitivamente de la base de datos (`3b9988fe5517`), modelos y routers para erradicar deuda técnica y simplificar el despliegue al no formar parte del alcance de la versión actual. Se conserva intacta la funcionalidad de favoritos (`favorites`). |
| `usage_events` | **Activa con más de 100 registros** | Confirmado: se escribe en segundo plano de forma anónima desde `catalog` y `translation` (vistas, búsquedas y traducciones). Alimenta los endpoints de analítica de DIRCETUR (`/admin/analytics`). Se mantiene intacta. |
| `weather_snapshot` / `weather_alert` | **Pobladas y operativas** | Celery Beat ejecuta `weather.refrescar_cache_clima` cada 5h. Verificado con Open-Meteo y Gemini Flash Lite generando alertas de UV/viento y recomendaciones climáticas. El error 400 anterior se debía al túnel ngrok expirado. Se mantienen. |
| `tourist_incident_reports` | **Activa con reportes reales** | Confirmado: la app móvil envía reportes formales a `POST /api/v1/emergency/reports` desde `incidencias_service.dart`. El panel DIRCETUR ya puede fiscalizarlos vía `/emergency/admin/reports`. Se mantiene. |

---

## 7. El panel DIRCETUR necesita un usuario con rol admin - [x] (COMPLETADO)

**Credenciales del Administrador DIRCETUR creadas y verificadas:**
- **Email:** `admin@dircetur.gob.pe`
- **Contraseña:** `AdminDircetur2026!`
- **Rol:** `dircetur_admin` (ID: `22222222-2222-4222-8222-222222222222`)
- **Estado:** Activo e insertado en la base de datos por `seed.py`. Listo para autenticar en el panel y probar `/emergency/admin/reports`.

**Dónde:** `src/modules/users/dependencies.py` → `require_dircetur_admin`
**Endpoints:** `GET /api/v1/emergency/admin/reports` y
`PATCH /api/v1/emergency/admin/reports/{id}`

Ya se corrigió en el móvil un fallo que dejaba el panel siempre vacío: pedía
los reportes a `GET /emergency/reports` (que solo acepta `POST` para crear) y
mandaba la cabecera `X-Admin-Key`. La ruta correcta es
`/emergency/admin/reports` y se protege con el **JWT de un usuario cuyo
`users.role_id` apunte al rol de administrador DIRCETUR**, no con la clave de
admin que usa el resto del panel.

**Pedido concreto:** crear (o marcar) en la BD al menos un usuario con ese rol
y pasar sus credenciales al equipo, para poder comprobar de punta a punta que
un reporte enviado desde la app aparece en el panel. Hoy no hay forma de
verificarlo.

> Nota: conviene unificar la protección de todo el panel. Hoy conviven dos
> mecanismos (`X-Admin-Key` para catálogo y agencias, rol de usuario para
> reportes), lo que ya causó este fallo.

---

## 8. Cosas menores

- **`official_recommendation` vacío en varios atractivos.** ✅ RESUELTO: Se agregó recomendación oficial en `seed.py` y se actualizó la base de datos para la Plaza de Armas de Ica (*"Visita al atardecer para disfrutar de la iluminación de la plaza y degustar las tradicionales tejas y chocotejas iqueñas en los portales."*). Todos los atractivos cuentan ahora con recomendación oficial.
- **Nombres de categoría.** En la BD son `Cultural` y `Gastronomía y vino`; la
  interfaz en español dice "Cultura" y "Gastronomía". El móvil ya normaliza
  acentos y variantes al filtrar, así que n
  o hace falta cambiar la BD; se deja
  anotado para que nadie "corrija" un lado y rompa el otro.
- **El túnel de ngrok responde 400.** Durante estas pruebas,
  `https://dreary-flap-stole.ngrok-free.dev` devolvía `HTTP 400` en todos los
  endpoints, por lo que la app corrió con mocks. Hay que confirmar la URL
  vigente del backend y pasarla al móvil por `--dart-define=API_URL=...`.

---

## 9. Configuración que no es código (no está en git)

No se arregla con un `git pull`, porque no vive en el repositorio:

- **`GOOGLE_CLIENT_IDS` en el `.env` del backend** debe contener el mismo
  *Web Client ID* que la app recibe en `--dart-define=GOOGLE_WEB_CLIENT_ID`.
  Si no coinciden, el login con Google falla aunque Google autentique bien.
- **SHA-1 de cada máquina que compila la app** debe estar registrada en el
  cliente OAuth de tipo *Android* del proyecto de Google Cloud (paquete
  `com.example.ika_travel_mobile`). Si falta, sale `ApiException: 10`.

---

## 10. Sistema de Consenso Climático (3 APIs) y Notificaciones Móviles en Tiempo Real

### Backend: Confrontación de 3 APIs y Logging en Consola (Patrón Aggregator)
- **Consenso de 3 APIs Meteorológicas:** Se ejecutan en paralelo peticiones asíncronas a `Open-Meteo`, `OpenWeatherMap` y `WeatherAPI` normalizadas al esquema estándar `ClimaActual`.
- **Tabla Comparativa de 3 APIs x N Dimensiones:** Cada vez que se consulta o refresca el clima (`/api/v1/weather/current` o periodicidad de Celery), se imprime en la consola del backend una tabla ANSI formateada comparando:
  - Dimensiones: Temperatura (°C), Sensación Térmica (°C), Velocidad del Viento (km/h), Ráfagas (km/h), Humedad Relativa (%), Índice UV, Probabilidad de Precipitación (%), Presión Atmosférica (hPa) y Condición/Cielo.
  - Columnas: `Open-Meteo` | `OpenWeatherMap` | `WeatherAPI` | `Consenso Final`.
- **Fuerzo de Refresco:** Se habilitó el parámetro `force_refresh=true` en `/api/v1/weather/current` para pruebas en vivo sin esperar expiración de Redis.

### Frontend: Notificaciones Flotantes Heads-Up (Estilo WhatsApp) ante Alertas en Paracas
- **Monitoreo Proactivo:** `AlertasService` escucha cambios periódicos (cada 5 min y al arrancar). Al detectar una nueva alerta meteorológica activa que afecte a la **Reserva Nacional de Paracas** o a destinos/actividades seguidas:
  - Despliega automáticamente una notificación flotante emergente estilo WhatsApp (`NotificacionFlotanteAlerta`) en la parte superior de la pantalla.
  - Visualización: Banner con insignia de severidad (rojo/naranja), hora actual, título del fenómeno y mensaje explicativo.
  - Interacción táctil: Al pulsar el banner, emite vibración háptica y navega inmediatamente a `PantallaDetalleAlerta` para que el turista lea todas las recomendaciones oficiales de seguridad y alternativas terrestres.
  - Descarte intuitivo: Deslizable hacia arriba o cierre manual con botón (X), con auto-cierre a los 6.5 segundos.
  - Botón de prueba: Disponible en `PantallaConfigurarAlertas` para simular y validar la experiencia en caliente.

---

## 11. Coherencia Climática por Destino, Narrativa Gemini según Riesgo y Despliegue en VPS

### Coherencia Climática por Destino vs. Región
- **Resolución de Datos por Atractivo:** En `PantallaDetalleDia`, las métricas en tiempo real superiores ahora pasan `destino` y `attractionId` al servicio de clima (`WeatherService.obtenerClimaActual`), mostrando las condiciones meteorológicas exactas del destino seleccionado (ej. Islas Ballestas en Paracas: 27°C, 66% humedad, viento 8 km/h) en lugar de las estadísticas regionales genéricas de Ica ciudad (32°C).

### Eliminación de Falsos Positivos en Alertas de Seguridad (`hot_sand`)
- **Restricción Geográfica Estricta:** La regla de `hot_sand` (temperatura de arena/suelo > 45°C) en `rules.py` se restringió exclusivamente a zonas de dunas y desierto (`Huacachina`, `Dunas`, `Cañón de los Perdidos`, etc.). Se eliminó el falso positivo que catalogaba a atractivos marítimos/insulares (como Islas Ballestas) como `NO_RECOMENDADO` por temperatura de suelo del desierto.

### Alineación Estricta entre Scoring y Narrativa de Gemini AI
- **Prioridad de Evaluación de Riesgo:** En `service.py`, las alertas y el peligro se evalúan antes de redactar la recomendación con Gemini. Si un atractivo tiene alertas de riesgo alto o está catalogado como `no_recomendado`, el prompt estructurado en XML exige a Gemini emitir una advertencia formal y empática de DIRCETUR, justificar con rigor el riesgo meteorológico y orientar hacia alternativas seguras, prohibiendo de manera taxativa invitar o elogiar la visita en condiciones adversas.
- **Priorización en Ranking:** En `listar_recomendaciones`, los destinos con alertas críticas reciben penalización en su score para descender al final de la lista, garantizando que el `#1` de la recomendación del día sea siempre un destino seguro y propicio.

### Infraestructura y Guía de Despliegue en VPS (24/7)
- **Contenedores de Producción:** Configuración completa en `docker-compose.prod.yml` que orquesta PostgreSQL (con volumen persistente), Redis (con persistencia AOF), FastAPI (workers de producción), Celery Worker, Celery Beat y Caddy Reverse Proxy.
- **HTTPS Automático:** Caddy administra y renueva certificados SSL/TLS oficiales de Let's Encrypt de forma automática sin intervención manual.
- **Protección de Credenciales:** Plantilla `.env.production.example` con comentarios detallados y `.gitignore` reforzado para impedir la fuga de secretos.
- **Guía de Despliegue:** Documento detallado en `docs/despliegue_vps.md` con instrucciones paso a paso para el aprovisionamiento y mantenimiento en el VPS.


---

## 12. Patrones de Diseño (Facade & Strategy), Personalización TikTok-Style y Detalle Integral de Agencias DIRCETUR

### Patrones de Diseño GoF en la Lógica de Negocio
- **Strategy Pattern (`RecommendationStrategyFactory`):**
  - Implementación en `src/modules/weather/strategies.py` desacoplando los algoritmos de afinidad turística y ponderación climática según el perfil y la categoría:
    - `AventuraStrategy`: Premia actividades como tubulares, sandboarding y deportes extremos en dunas; castiga vientos superiores a 25 km/h.
    - `EnoturismoStrategy`: Especializada en rutas pisqueras, catas y bodegas tradicionales; prioriza clima templado y tours bajo sombra o en interior.
    - `NaturalezaMarinaStrategy`: Optimizada para avistamiento de fauna marina y navegación marítima en Paracas; sensible a oleaje y vientos Paracas.
    - `CulturalPatrimonialStrategy`: Diseñada para arqueología, museos y centros históricos (Líneas de Nasca, Cachiche, Tambo Colorado).
    - `BalancedGeneralStrategy`: Estrategia equilibrada multiactividad para perfiles generales o sin preferencias explícitas.
  - Cada estrategia genera dinámicamente directivas personalizadas inyectadas en `<directiva_estrategia>` dentro del prompt de Gemini AI.
- **Facade Pattern (`WeatherRecommendationFacade`):**
  - Implementación en `src/modules/weather/facade.py` unificando y orquestando:
    1. Agregador meteorológico consensuado (Open-Meteo, OpenWeatherMap, WeatherAPI).
    2. Evaluación georreferenciada de reglas de seguridad (`rules.py`).
    3. Selección e invocación de la estrategia de recomendación adecuada.
    4. Redacción estructurada con IA generativa (Gemini AI) y fallback determinista.
    5. Evaluación de seguridad horaria oficial (DIRCETUR, SERNANP, DICAPI).

### Personalización de Recomendaciones basada en Perfil de Turista (TikTok-Style)
- **Captura y Propagación de Preferencias:**
  - El backend (`/recommendation-of-the-day` y `/recommendations/{attraction_id}`) ahora recibe parámetros opcionales de consulta (`preferencias`, `estilo`, `presupuesto`, `compania`), combinándolos automáticamente con las preferencias del perfil persistidas en base de datos.
  - El frontend móvil sincroniza las preferencias del usuario (`PreferenciasService`) en las solicitudes HTTP hacia el backend, permitiendo que la IA adapte el tono, el tipo de actividades y los consejos a su perfil de viaje (ej. "Aventurero", "Económico", con amigos).

### Corrección de Discordancias Térmicas y Valores Residuales (Cero Hardcoding)
- **Eliminación del Fallback Residual de 26°C:**
  - Se identificó que la mención a 26°C se originaba por un timeout corto (8s) en el cliente móvil que activaba `GeminiService.generarRecomendacionDelDia()` con valores por defecto locales.
  - Se aumentó el timeout a 25 segundos para permitir la respuesta fluida del backend sobre ngrok.
  - En caso de desconexión u operación offline, `obtenerRecomendacionDelDia()` consulta el clima real dinámico del Oasis de Huacachina (28°C - 32°C) antes de invocar el motor de respaldo, erradicando cualquier temperatura fija.

### Padrón y Servicios de Agencias Formalizadas DIRCETUR
- **Migración de Base de Datos:**
  - Migración Alembic `4c8877ef9901_add_address_and_business_hours_to_agency.py` agregando columnas `address` (VARCHAR 250) y `business_hours` (VARCHAR 100) a la tabla `agency`.
- **Actualización de Schemas y Seed:**
  - `AgencyListItem` y `AgencyDetailResponse` exponen ahora `ruc`, `dircetur_registry_number`, `contact_phone`, `contact_email`, `address`, `business_hours` y `tours`.
  - El seed (`seed.py`) incorpora datos reales y verificados de agencias formales en Ica, Huacachina y Paracas.
- **Visualización Integral en Pantalla de Prestadores (`PantallaPrestadores`):**
  - Al presionar una agencia en la pestaña "Servicios", el modal emergente consulta dinámicamente el detalle del prestador vía `obtenerDetallePrestador(prestador.id)`.
  - Muestra datos institucionales completos: RUC, N° de Padrón DIRCETUR, Dirección física, Horarios de atención, insignia de estado formal validado y descargo de contratación directa sin intermediación de pagos.
  - Canales oficiales de contacto operativos: botones interactivos de WhatsApp (con mensaje preconfigurado), llamada directa y correo electrónico.
  - Listado completo de tours certificados con nombre, descripción, precio en Soles (S/.), duración en horas y destino asociado.

---

## 13. Política de dominios de correo permitidos (PENDIENTE DE DEFINIR)

**Estado:** el mecanismo está implementado, pero **no hay una lista aprobada**. El proyecto no tenía ninguna política previa, así que no se inventó una.

- **Backend:** variable `CORREO_DOMINIOS_PERMITIDOS` (separada por comas, ej. `gmail.com,outlook.com`) en `src/core/config.py`, `.env.example` y `docker-compose.dokploy.yml`. Se aplica solo al **crear** cuentas (`POST /auth/register` y primera entrada con Google) y responde 422 `DOMINIO_CORREO_NO_PERMITIDO`.
- **Frontend:** `--dart-define=CORREO_DOMINIOS_PERMITIDOS=...` (también en `Dockerfile.web`), leída por `lib/config/validadores.dart` (`ValidadorCorreo`). Se aplica en el formulario de registro; el login solo valida el formato.
- **Vacía = sin restricción** (solo formato). Las cuentas existentes nunca se bloquean ni se modifican.
- **Acción pendiente:** que el equipo defina la lista y la configure **igual** en el backend (Dokploy) y en las compilaciones del móvil/web.
